# How HandsFlight hears

HandsFlight brings no speech model. You choose who turns your voice into words, in Setup. There are three ways, and you can change at any time. With **Only typing** the microphone stays closed.

| | Where the sound goes | Costs | Good for |
|---|---|---|---|
| **The speech recognition of macOS** | stays on this Mac | nothing | starting at once |
| **A speech server or program of your own** | stays on your computers | nothing, inside your home network | other languages, your own model |
| **A service with your key** | to the company you choose | a little per minute | many languages without a model at home |

On Windows there are two so far: a speech server of your own and a service with your key. The recognition of macOS and a program of your own are only for a Mac.

Only sound with a voice in it is handed on. HandsFlight never saves sound or spoken words.

## The speech recognition of macOS

Choose a language and speak. No permission is needed besides the microphone. A language that is not on this Mac yet is downloaded once by macOS; after that it works without the internet.

HandsFlight also tells this recognition the names of your apps and what the title, buttons, links, tabs and menus of the window in front say, so that names are right at the end of a sentence; this works when the dictation of macOS for your language is on this Mac.

Tip: choose the English of your own country. "English (India)" and "English (US)" are different models.

## A speech server of your own

Any server with the OpenAI format works: `POST <address>/audio/transcriptions`. In Setup, enter the address up to `/v1`, and the model name. Choose the language next to it when you always speak the same one; short requests are understood better then. **Test** sends one second of sound and tells whether the server answers.

- `http://` works for this Mac and your home network: `localhost`, `127.x`, `10.x`, `172.16.x` to `172.31.x`, `192.168.x` and names that end in `.local`. Everything else needs `https://`.
- A key travels over `http://` only inside this Mac. Setup shows the row for the key when the address starts with `https://` or the server asks for one.
- An address outside your home network counts as a service that may cost something: $0.03 for each minute of speech counts toward your daily limit.
- When the server is on another computer at home, macOS asks once whether HandsFlight may use the local network. Choose Allow.
- A server that answers one second of sound in less than 0.3 s shows the words while you speak. A slower one is asked once, when you have finished the sentence.

### whisper.cpp

Tried with version 1.9.1.

```sh
brew install whisper.cpp
curl -L -o ggml-small.bin https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small.bin
whisper-server -m ggml-small.bin -l auto --port 8080 --inference-path /v1/audio/transcriptions
```

Address: `http://localhost:8080/v1`. The model name can stay empty. `-l auto` finds the language; without it whisper.cpp expects English, unless you choose a language in Setup. `ggml-large-v3-turbo.bin` makes fewer mistakes and needs more memory.

### Speaches

From its documentation, not tried here. Needs Docker.

```sh
docker run --rm --detach --publish 127.0.0.1:8000:8000 --name speaches \
  --volume hf-hub-cache:/home/ubuntu/.cache/huggingface/hub ghcr.io/speaches-ai/speaches:latest-cpu
export SPEACHES_BASE_URL="http://localhost:8000"
uvx speaches-cli model download Systran/faster-distil-whisper-small.en
```

Address: `http://localhost:8000/v1`. Model: `Systran/faster-distil-whisper-small.en` (English only).

### LocalAI

From its documentation, not tried here.

```sh
curl -sSL https://localai.io/install.sh | sh
local-ai run whisper-base
```

Address: `http://localhost:8080/v1`. Model: `whisper-base`. `local-ai models list` shows the others.

## A service with your key

Example with OpenRouter:

- Address: `https://openrouter.ai/api/v1`
- Model: `openai/whisper-large-v3-turbo`
- Key: from your account there

OpenAI (`https://api.openai.com/v1`) and Groq (`https://api.groq.com/openai/v1`) use the same format.

- A sentence is sent when you pause. If you go on after a short pause, the whole sentence is sent again, up to four times in all. Nothing is sent before you speak or while you are silent.
- Each time counts for the bill. A sentence of five seconds sent four times costs about $0.0002 with the model above (December 2026).
- The key is read right before each question, goes only to the address you entered, and Setup shows only its last four letters.
- At OpenRouter, HandsFlight asks for companies that keep nothing and do not learn from your voice. When a model has none, it tells you, and you choose another one. Of these companies it asks for Groq first, because that one answered quickest when we measured it. When Groq does not have the model or does not answer, OpenRouter takes another one.
- What it costs counts toward your daily limit.

## A program of your own

In Setup, choose **Your own model** and then **Use a program**. Any file that can be started will do. HandsFlight talks to it over its pipes: no port, no files. It is started when listening begins.

1. When it is ready, it writes one line: `{"type":"ready"}`. It has 2 minutes to load. If it cannot work, it writes `{"type":"error","message":"what to do"}`; this message is shown to you.
2. For each question it gets one line, such as `{"id":7,"segment":3,"bytes":32000,"last":false}`, and then that many bytes of sound: 16 kHz, mono, 16-bit, little-endian.
3. It answers with one line within 20 seconds: `{"type":"result","id":7,"text":"open the notes app"}`. When something goes wrong: `{"type":"error","id":7}`. The program is then started once more and asked again. A second error in a row ends listening and shows a message.

`segment` names a piece of speech that grows. Each question has all of its sound so far, and the answer has all of its words. `last` is true when nothing will be added. The program can ignore both. Fields it adds to its answers are ignored too.

Only these lines may go to the standard output. Everything else belongs on the standard error output. When listening ends, the program and all that it started are ended.

This example hands the sound to `whisper-cli`. Save it, make it startable with `chmod +x ears.py`, and choose it in Setup.

```python
#!/usr/bin/env python3
import json, os, subprocess, sys, tempfile, wave

MODEL = os.path.expanduser("~/models/ggml-small.bin")
CLI = "/opt/homebrew/bin/whisper-cli"

def say(**line):
    print(json.dumps(line), flush=True)

def words(sound):
    with tempfile.NamedTemporaryFile(suffix=".wav") as file:
        with wave.open(file.name, "wb") as w:
            w.setnchannels(1); w.setsampwidth(2); w.setframerate(16000)
            w.writeframes(sound)
        out = subprocess.run([CLI, "-m", MODEL, "-l", "auto", "-nt", "-np", file.name], capture_output=True, text=True, check=True)
    return " ".join(out.stdout.split())

if not os.path.exists(MODEL):
    sys.exit(say(type="error", message=f"The speech model is not at {MODEL}."))
say(type="ready")
while line := sys.stdin.buffer.readline():
    ask = json.loads(line)
    sound = sys.stdin.buffer.read(ask["bytes"])
    try: say(type="result", id=ask["id"], text=words(sound))
    except Exception: say(type="error", id=ask["id"])
```

It loads the model for every question, so it is only for trying things out. A program that keeps the model loaded is much faster.

## How it finds your sentences

- A request ends when you pause. After a word that needs more, such as "and" or "to", the pause may be longer.
- After about 45 seconds without a longer pause, the request ends at the next short pause and the next one begins. Your words are kept. If it is not clear that the voice is yours, only two such pieces are kept.
- When a service writes your words only after a pause, a sentence that sounds unfinished waits up to 1.6 seconds for the rest. "Send a message to", a pause, "Priya" is one request. "Open Notes", the same pause, "and write a list" is two, because the first part is already complete.
- When you move away from the microphone, the app follows your voice as it gets quieter, until a television in the room is about as loud as you are.
- It works best when your voice is the loudest one in the room. The app tells voices apart only by how loud they are. It does not know whose voice it is, so a television or a person as loud as you can be taken for you. Turn listening off while they talk.
- A sentence that is much quieter than your last requests is marked as faint: it may be a television, or you from further away. To compare, the app keeps one number in memory, how loud you were. It is gone when you quit the app or change the microphone, and it says nothing about your voice itself.
- In the first 20 seconds of listening, and after each task, words that sound like a command can become a request at once. At other times the model is asked first whether you meant the app, unless you name an app or speak only about things on the computer.
- After you pause a task, and for 30 seconds after you stop one, you may be talking to somebody else, and faint words may be a television's. Then only small steps, such as scrolling or "open Notes", words that begin with "HandsFlight" and a clear "continue" count at once. The model is asked about all others.
- "Stop", "wait", "no" and "cancel" count at once, also when they are faint.
- "Just a second" pauses at once too. When the whole sentence was for somebody else, such as "just a second, I am coming", the work goes on by itself. When you give a reason to wait, such as "pause, I need to answer the phone", it waits until you say "continue". What you said behind "wait" or "pause" is kept with the task and goes to the model when the work goes on, so "wait, I need to add my name" is not lost.
- "Stop, make it blue" stops the hands at the first word. Then the model is asked whether the rest was for the app, and if so it is done. "Stop, close the window" only stops. "Wait, make it blue" is handled the same way. "Wait, close it" only waits, and "no, close it" ends the task: to close something, name it, such as the tab, the file, the menu or the app. Words that are also things in a room, such as "picture" or "letter", do not count as a name.
- Before your first request there is nothing to compare with, so a television can still become a request then. Risky steps still wait for your yes.

## Measuring

`ears-bench` plays WAV files into the ears, without a sound, and prints times and word errors, never the words. Each line of the list has a name, the path of a WAV file and the right text, with tabs between them.

```sh
cd Modules/HandsEars
swift run -c release ears-bench list.tsv --built-in en-IN
swift run -c release ears-bench list.tsv --service http://localhost:8080/v1 --language en
swift run -c release ears-bench list.tsv --program /path/to/ears.py
```

A service that needs a key gets it from the environment variable `HANDS_EARS_KEY`.

## For developers

All three stand behind `Transcriber` in `Modules/HandsEars`: `BuiltInTranscriber`, `ServiceTranscriber` and `ProcessTranscriber`. The ears find the voice and the end of a sentence themselves; a `Transcriber` only turns a piece of sound into words. Each problem is an `EarsError` with a sentence for the person. Its `mayPass` is true when asking again can help, and false when the person has to do something first.
