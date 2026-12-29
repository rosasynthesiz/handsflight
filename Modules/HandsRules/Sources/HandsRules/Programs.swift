import Foundation
import HandsCore

private func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }

/// Tells names from commands: "Safari" in a launcher only opens an app, "empty trash" and "~/setup.command" do more.
enum Programs {
    private static let runnable = set("command sh bash zsh csh fish tool pkg mpkg scpt scptd applescript workflow action terminal jar jnlp mobileconfig shortcut osax prefpane kext inetloc fileloc webloc saver py pyw pyc rb pl php ahk vsix crx xpi xlsm xlsb xltm docm dotm pptm potm ppsm")

    private static let windows = set("""
        exe msi msp mst msix msixbundle appx appxbundle appinstaller bat cmd ps1 psm1 psd1 vbs vbe jse wsf wsh hta scr pif reg lnk url cpl msc jar gadget application chm inf dll sys iso img vhd vhdx settingcontent-ms library-ms search-ms \
        rdp diagcab diagpkg appref-ms wsc sct xll xla xlam wll iqy oqy rqy slk searchconnector-ms msu appcontent-ms mde accde ocx drv
        """)
    /// On a page these are also the names of sites and libraries: "example.com", "Node.js".
    private static let windowsInFolder = set("js com cab py pyw rb pl jnlp udl ws vb mht mhtml website ade adp theme themepack desktopthemepack deskthemepack")

    static func windowsEnding(_ e: String) -> Bool { windows.contains(e) || windowsInFolder.contains(e) || runnable.contains(e) }

    private static let papers = set("pdf doc docx xls xlsx ppt pptx txt rtf jpg jpeg png gif heic mp3 mp4 mov zip csv html pages numbers key")

    static func isRunnable(_ file: String) -> Bool {
        let parts = file.lowercased().trimmingCharacters(in: .whitespaces).split(separator: ".")
        // "invoice.pdf.app" is a program that looks like a letter.
        if parts.count > 1, OS.here == .windows, windows.contains(String(parts[parts.count - 1])) { return true }
        if parts.count > 2, parts[parts.count - 1] == "app", papers.contains(String(parts[parts.count - 2])) { return true }
        return parts.count > 1 && runnable.contains(String(parts[parts.count - 1]))
    }

    /// The label of a file in a list or on a button says more than its name: "setup.exe - Shortcut", "setup.exe Open file".
    static func namesRunnable(_ label: String, inFolder: Bool = true) -> Bool {
        Text.clean(label).split(separator: ".", omittingEmptySubsequences: false).dropFirst().contains {
            let end = String($0.prefix { $0.isLetter || $0.isNumber || $0 == "-" })
            return windows.contains(end) || (inFolder && windowsInFolder.contains(end))
        }
    }

    /// Apps are opened by name. A path outside the Applications folders could be anything.
    static func isAppName(_ name: String) -> Bool {
        let path = name.trimmingCharacters(in: .whitespaces)
        if isRunnable(path) { return false }
        if OS.here == .windows { return !path.contains { "\\/:%&|<>\"".contains($0) } && !WindowsWords.uninstalls(path) }
        guard path.contains("/") || path.hasPrefix("~") else { return true }
        return ["/Applications/", "/System/Applications/"].contains(where: path.hasPrefix) && path.hasSuffix(".app") && !path.contains("..")
    }

    private static let orders = set("""
        quit kill run execute exec uninstall delete remove send erase empty shutdown restart reboot logout lock sleep eject trash sudo su sh bash zsh python python3 perl ruby node curl wget osascript \
        defaults launchctl rm mv cp chmod kextload pkill killall say type paste call message mail email shortcut script
        """)

    private static let windowsOrders = set("""
        cmd powershell pwsh wsl regedit reg net netsh sc del rd ri format diskpart taskkill runas mshta rundll32 msiexec winget choco scoop start control mstsc explorer dism sfc bcdedit wmic certutil \
        wt conhost forfiles pcalua wscript cscript ssh scp sftp ftp telnet iexpress installutil regsvr32 regasm regsvcs odbcconf logoff tsdiscon msbuild cmstp ieexec bitsadmin npx npm pip msdt takeown icacls cipher fsutil vssadmin wbadmin wevtutil schtasks net1 sysprep systemreset extrac32 esentutl psexec
        """)
    /// Orders for the Mac's launcher. In the Start menu of Windows they are only words to look for.
    private static let onlyOnMac = set("mail email message call say type paste")

    /// What a launcher such as Spotlight would do with this text, seen without its list of hits.
    static func isCommand(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return false }
        if t.unicodeScalars.allSatisfy({ "0123456789 .,+-*/()%^×÷".unicodeScalars.contains($0) }) { return t.first == "/" }
        if t.unicodeScalars.contains(where: { "/~\\|;<>$`{}[]\"=!#@?*:^".unicodeScalars.contains($0) || $0.properties.generalCategory == .control }) || isRunnable(t) { return true }
        let w = Text.words(Text.clean(t))
        guard let first = w.first else { return true }
        let joined = " " + w.joined(separator: " ") + " "
        if OS.here == .windows {
            if onlyOnMac.contains(first) || w == ["control", "panel"], w.count <= 2, Acts.verb(in: w) == nil { return false }
            if windowsOrders.contains(first) { return true }
        }
        return orders.contains(first) || (first == "facetime" && w.count > 1) || [" shut down ", " log out ", " sign out ", " force quit ", " empty trash ", " empty bin ", " lock screen "].contains(where: joined.contains)
            || (w.count <= 4 && Acts.verb(in: w) != nil)
    }

    /// The Run box starts whatever stands there, so more than one plain name asks: "notepad" opens, "msedge --no-sandbox x" does more.
    static func hasArguments(_ text: String, anyWord: Bool) -> Bool {
        let parts = text.split(whereSeparator: \.isWhitespace)
        return anyWord ? parts.count > 1 : parts.dropFirst().contains { $0.count > 1 && $0.first == "-" }
    }

    /// The keys that build or run what is open in an editor.
    static func runs(_ k: KeyCombo, in surface: Surface) -> Bool {
        switch k.key {
        case "f5": true
        case "f10", "f9": k.shift
        case "b": k.command && (k.shift || !surface.isVSCode)
        case "r", "u": (k.command && !surface.isVSCode) || (k.control && !surface.isVSCode && k.key == "r")
        case "return": surface.isNotebook && (k.shift || k.option)
        default: false
        }
    }

    /// The keys that open the console of a browser.
    static func opensConsole(_ k: KeyCombo) -> Bool {
        k.key == "f12" || (OS.here == .windows && k.command && k.shift && ["i", "j", "k"].contains(k.key)) || (k.command && k.option && ["i", "j", "c", "k"].contains(k.key)) || (k.command && k.shift && k.key == "c")
    }
}
