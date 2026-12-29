using System;
using System.Collections.Generic;
using System.IO;
using System.Threading;

namespace HandsFlight
{
    /// Picture or sound behind a message. The array may be larger than what is sent of it.
    readonly struct Load
    {
        public readonly byte[] Data;
        public readonly int Count;
        public Load(byte[] data, int count) { Data = data; Count = count; }
        public Load(byte[] data) : this(data, data.Length) { }
        public static readonly Load None = new(new byte[0]);
    }

    /// One end of the pipe: see docs/WIRE.md. One thread reads, one thread writes, and nobody else touches the streams.
    sealed class Link
    {
        public const int MaxJson = 8 << 20, MaxLoad = 64 << 20;
        /// A core that no longer reads must not fill the memory. Sound is the first to be left out.
        const int MaxWaiting = 2000, MaxSound = 250;

        readonly Stream input, output;
        readonly LinkedList<(byte[] head, Load load, bool wish)> waiting = new();
        readonly Dictionary<long, Action<Obj?>> asked = new();
        readonly object gate = new();
        readonly Thread reader, writer;
        long lastId;
        bool ended;
        double heard = Clock.Now;

        /// A message of the other side that is no answer. Runs on the reading thread, in the order of arrival.
        public Action<Obj, Load> Received = delegate { };
        /// Once, with the reason. The last thing that happens here.
        public Action<string> Ended = delegate { };

        public Link(Stream input, Stream output)
        {
            this.input = input;
            this.output = output;
            reader = new Thread(Read) { IsBackground = true, Name = "hands.pipe.read", Priority = ThreadPriority.AboveNormal };
            writer = new Thread(Write) { IsBackground = true, Name = "hands.pipe.write", Priority = ThreadPriority.AboveNormal };
        }

        public void Start() { reader.Start(); writer.Start(); }

        /// When the other side last said anything.
        public double LastHeard => Volatile.Read(ref heard);

        /// `first`: before everything that still waits, except what the person asked for. That would look as if it came later.
        public void Tell(string kind, Obj? body = null, Load? load = null, bool first = false) => Send(Message("k", kind, body), load ?? Load.None, first);

        /// `answer` gets nil when the pipe closes first, and an object with `error` when it did not work.
        public void Ask(string kind, Obj body, Action<Obj?> answer)
        {
            long id;
            lock (gate)
            {
                id = ++lastId;
                if (!ended) asked[id] = answer;
            }
            if (ended) { answer(null); return; }
            Send(Message("k", kind, new Obj { ["id"] = id }, body), Load.None, false);
        }

        public void Answer(object id, Obj? body = null, Load? load = null) => Send(Message("re", id, body), load ?? Load.None, false);
        public void Fail(object id, string error) => Answer(id, new Obj { ["error"] = error });

        static Obj Message(string key, object value, params Obj?[] parts)
        {
            var all = new Obj { [key] = value };
            foreach (var part in parts) if (part != null) foreach (var p in part) all[p.Key] = p.Value;
            return all;
        }

        void Send(Obj message, Load load, bool first)
        {
            var json = Json.Bytes(message);
            var head = new byte[8 + json.Length];
            Put(head, 0, json.Length);
            Put(head, 4, load.Count);
            Buffer.BlockCopy(json, 0, head, 8, json.Length);
            lock (gate)
            {
                var kind = message.Text("k");
                if (ended || waiting.Count >= MaxWaiting && !first) return;
                if (waiting.Count >= MaxSound && kind == "sound") return;
                var place = waiting.Last;
                while (first && place != null && !place.Value.wish) place = place.Previous;
                var one = (head, load, kind is "do" or "session");
                if (place == null) waiting.AddFirst(one); else waiting.AddAfter(place, one);
                Monitor.PulseAll(gate);
            }
        }

        static void Put(byte[] to, int at, int n) { for (var i = 0; i < 4; i++) to[at + i] = (byte)(n >> (8 * i)); }
        static uint Get(byte[] from, int at) => (uint)(from[at] | from[at + 1] << 8 | from[at + 2] << 16 | from[at + 3] << 24);

        void Write()
        {
            try
            {
                while (true)
                {
                    (byte[] head, Load load, bool wish) next;
                    lock (gate)
                    {
                        while (waiting.Count == 0 && !ended) Monitor.Wait(gate);
                        if (waiting.Count == 0) break;
                        next = waiting.First.Value;
                        waiting.RemoveFirst();
                    }
                    output.Write(next.head, 0, next.head.Length);
                    if (next.load.Count > 0) output.Write(next.load.Data, 0, next.load.Count);
                    output.Flush();
                }
                output.Dispose();
            }
            catch (Exception e) when (e is IOException or ObjectDisposedException) { End("the pipe is closed"); }
        }

        void Read()
        {
            var why = "the pipe is closed";
            try
            {
                var head = new byte[8];
                var json = new byte[64 << 10];
                while (Fill(head, 8))
                {
                    uint n = Get(head, 0), m = Get(head, 4);
                    if (n > MaxJson || m > MaxLoad) { why = "a message is too large"; break; }
                    if (json.Length < n) json = new byte[n];
                    if (!Fill(json, (int)n)) break;
                    var data = m == 0 ? Load.None : new Load(new byte[m]);
                    if (!Fill(data.Data, (int)m)) break;
                    Volatile.Write(ref heard, Clock.Now);
                    var message = Json.Read(json, (int)n);
                    if (message.TryGetValue("re", out var re))
                    {
                        Action<Obj?>? answer = null;
                        if (re is double id) lock (gate) { if (asked.TryGetValue((long)id, out answer)) asked.Remove((long)id); }
                        answer?.Invoke(message);
                    }
                    else Received(message, data);
                }
            }
            catch (FormatException e) { why = "a message cannot be read: " + e.Message; }
            catch (Exception e) when (e is IOException or ObjectDisposedException) { }
            End(why);
        }

        bool Fill(byte[] into, int count)
        {
            for (var at = 0; at < count;)
            {
                var n = input.Read(into, at, count - at);
                if (n == 0) return false;
                at += n;
            }
            return true;
        }

        /// Writes what is still waiting and then closes. The other side sees the end of its input and ends too.
        public void Close() => End("closed");

        void End(string why)
        {
            List<Action<Obj?>> open;
            lock (gate)
            {
                if (ended) return;
                ended = true;
                open = new List<Action<Obj?>>(asked.Values);
                asked.Clear();
                Monitor.PulseAll(gate);
            }
            foreach (var answer in open) answer(null);
            Ended(why);
        }
    }
}
