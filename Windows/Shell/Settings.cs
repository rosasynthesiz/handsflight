using System;
using System.IO;

namespace HandsFlight
{
    /// What Setup has saved, as the core gets it. Keys are not among it: they are in the vault.
    static class Settings
    {
        /// Another one with `--folder`, so that a test never writes over what the person has chosen.
        public static string Folder = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "HandsFlight");
        static string FileName => Path.Combine(Folder, "settings.json");

        /// The settings of the core. Null when the file is there and cannot be used: then the core is told nothing, because
        /// without the person's list of private apps it must not look at anything.
        public static Obj? Load() => Read(FileName, out _)?.Set("folder", Folder);

        /// A file of settings. A missing one is empty. Null when it is there and cannot be used, with the reason in `why`.
        public static Obj? Read(string path, out string why)
        {
            why = "";
            try
            {
                var b = Bytes(path);
                // Notepad and other editors may begin a file with these three bytes.
                var skip = b.Length >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF ? 3 : 0;
                if (skip > 0) Array.Copy(b, skip, b, 0, b.Length - skip);
                return Json.Read(b, b.Length - skip);
            }
            // Before the first Setup there is none.
            catch (Exception e) when (e is FileNotFoundException or DirectoryNotFoundException) { return new Obj(); }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException) { why = "Windows does not let it be opened"; }
            catch (FormatException) { why = "it has a mistake in it"; }
            return null;
        }

        /// A backup or a virus scanner can have the file open for a moment.
        static byte[] Bytes(string path)
        {
            for (var i = 0; ; i++)
                try { return File.ReadAllBytes(path); }
                catch (IOException e) when (i < 8 && e is not (FileNotFoundException or DirectoryNotFoundException)) { System.Threading.Thread.Sleep(60); }
        }
    }
}
