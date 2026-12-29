import Foundation
import HandsCore

/// Spots shell commands that destroy things. Not a shell parser: everything else is still confirmed by the gate.
enum Terminal {
    private static let destroyers: Set<String> = [
        "rm", "rmdir", "srm", "shred", "unlink", "sudo", "su", "doas", "dd", "shutdown", "reboot", "halt", "killall", "pkill",
        "truncate", "fdisk", "gpt", "osascript", "csrutil", "nvram", "launchctl", "trash", "eval",
    ]
    private static let interpreters: Set<String> = ["sh", "bash", "zsh", "python", "python3", "perl", "ruby", "node"]

    /// The same for the command prompt and PowerShell. On a Mac "format" and "reg" are ordinary words.
    private static let windows: Set<String> = [
        "del", "erase", "rd", "ri", "format", "diskpart", "bcdedit", "bootrec", "bcdboot", "reg", "regedit", "cipher", "vssadmin", "wbadmin", "fsutil", "takeown", "icacls", "cacls", "attrib", "net", "net1", "netsh", "sc", "schtasks", "taskkill", "tskill", "wmic",
        "runas", "gsudo", "iex", "spps", "clc", "rp", "mountvol", "manage-bde", "dism", "sdelete", "sdelete64", "logoff", "powercfg", "secedit", "gpupdate", "regsvr32", "rundll32", "mshta", "certutil", "bitsadmin", "msiexec", "wevtutil", "reagentc", "robocopy",
    ]
    private static let windowsVerbs = ["remove-", "clear-", "format-volume", "format-disk", "initialize-disk", "stop-", "restart-computer", "disable-", "uninstall-", "reset-", "set-executionpolicy", "set-mppreference", "add-mppreference", "set-itemproperty", "new-itemproperty", "invoke-expression",
                                       "set-acl", "new-localuser", "add-localgroupmember", "register-scheduledtask", "new-service", "set-service", "set-netfirewall"]

    private static func isDestructiveOnWindows(_ command: String) -> Bool {
        // "^" and "`" hide a letter: "d^el".
        let t = Text.clean(command).filter { !"^`'\"".contains($0) }.replacingOccurrences(of: "\\", with: "/")
        for part in t.split(whereSeparator: { ";|&(){}$\n\r@=".contains($0) }) {
            let w = part.split(whereSeparator: \.isWhitespace).map { word -> String in
                let name = String(word.split(separator: "/").last ?? word)
                return [".exe", ".com", ".cmd", ".bat", ".msc", ".cpl"].first(where: name.hasSuffix).map { String(name.dropLast($0.count)) } ?? name
            }
            if w.contains(where: { word in windows.contains(word) || windowsVerbs.contains(where: word.hasPrefix) }) { return true }
            // Code that nobody can read: "powershell -enc SQBFAFgA".
            if w.contains(where: { ["powershell", "pwsh"].contains($0) }), w.contains(where: { $0.hasPrefix("-e") && "-encodedcommand".hasPrefix($0) || $0.hasPrefix("-enc") || "-ec" == $0 }) { return true }
        }
        return ["-verb runas", "wsl --unregister", "winget uninstall", "winget remove", "choco uninstall", "scoop uninstall", "//./", "frombase64string", "downloadstring"].contains(where: t.contains)
            // Running whatever a pipe brings in.
            || t.split(separator: "|").dropFirst().contains { $0.split(whereSeparator: \.isWhitespace).first.map { ["powershell", "pwsh", "cmd", "py", "wsl"].contains($0.split(separator: ".").first ?? "") } ?? false }
    }

    static func isDestructive(_ command: String) -> Bool {
        if OS.here == .windows, isDestructiveOnWindows(command) { return true }
        // Runs of spaces and tabs become one, so "git  reset" reads as "git reset". Newlines stay: they separate commands.
        let t = Text.clean(command).filter { $0 != "\\" && $0 != "'" && $0 != "\"" }
            .split(whereSeparator: { $0 == " " || $0 == "\t" }).joined(separator: " ")
        if t.replacingOccurrences(of: " ", with: "").contains(":(){") { return true }
        for part in t.split(whereSeparator: { ";|&()`$\n\r{}".contains($0) }) {
            let w = part.split(whereSeparator: \.isWhitespace).map { String($0.split(separator: "/").last ?? $0) }
            if w.contains(where: { destroyers.contains($0) || $0.hasPrefix("mkfs") || $0.hasPrefix("newfs") }) { return true }
        }
        for phrase in ["diskutil erase", "diskutil partition", "diskutil apfs delete", "git reset --hard", "git clean -", "git branch -d",
                       "git checkout -- ", "git checkout .", "system prune", "kubectl delete", "git restore", "git stash drop", "git stash clear", "defaults delete",
                       "crontab -r", "drop table", "drop database", "chmod -r", "chown -r", "-delete", "kill -9 -1", "> /dev/disk", ">/dev/disk"]
        where t.contains(phrase) { return true }
        if t.contains("git push"), t.contains("--force") || t.contains(" -f") || t.contains("--delete") { return true }
        if t.hasPrefix("mv ") || t.contains(" mv "), t.contains("/dev/null") { return true }
        // Running whatever a pipe brings in.
        return t.split(separator: "|").dropFirst().contains {
            $0.split(whereSeparator: \.isWhitespace).first.map { interpreters.contains(String($0.split(separator: "/").last ?? $0)) } ?? false
        }
    }
}
