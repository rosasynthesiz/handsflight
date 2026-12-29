import Foundation
import HandsCore

/// What kind of place an action lands in, from the app and window alone.
struct Surface {
    let bundleID: String
    let appName: String
    let windowTitle: String
    /// Where a browser is, or nil when it does not tell. A page chooses its title, but not this.
    let host: String?
    let titleWords: [String]
    private let hostWords: [String]
    private let bundle: String
    /// The shell of Windows writes "tool.exe#console" for a program in a console window. What is typed there can run, and the name of the program still counts.
    private let inConsole: Bool
    private let title: String

    init(bundleID: String, appName: String, windowTitle: String, host: String? = nil) {
        self.bundleID = bundleID
        self.appName = appName
        self.windowTitle = windowTitle
        inConsole = bundleID.lowercased().hasSuffix(Self.console)
        bundle = Self.program(bundleID)
        title = Text.clean(windowTitle)
        titleWords = Text.words(title)
        self.host = host?.lowercased()
        hostWords = self.host.map { $0.split { ".-".contains($0) }.map(String.init) } ?? []
    }

    private static let console = "#console"
    /// The program without the mark of a console window.
    static func program(_ bundleID: String) -> String { let b = bundleID.lowercased(); return b.hasSuffix(console) ? String(b.dropLast(console.count)) : b }

    private func bundleHas(_ parts: [String]) -> Bool { parts.contains { bundle.contains($0) } }
    /// The whole name of a program on Windows. "code.exe" is not "barcode.exe".
    private func isExe(_ names: Set<String>) -> Bool { names.contains(bundle) }
    /// "python3.12.exe" and "ubuntu2404.exe": the name says the version too.
    private func isExe(from families: [String]) -> Bool { bundle.hasSuffix(".exe") && families.contains(where: bundle.hasPrefix) }
    private func titleHas(_ words: Set<String>) -> Bool { titleWords.contains(where: words.contains) }
    private func eitherHas(_ words: Set<String>) -> Bool { titleHas(words) || hostWords.contains(where: words.contains) }
    private func titleSays(_ parts: [String]) -> Bool { parts.contains { Text.holds(title, $0) } }

    var isPasswordManager: Bool {
        bundleHas(["1password", "agilebits", "bitwarden", "lastpass", "dashlane", "keepass", "enpass", "nordpass", "proton.pass",
                   "keepersecurity", "com.apple.passwords", "keychainaccess", "strongbox"])
            || (isBrowser && isVaultPage)
            || isExe(["protonpass.exe", "keeperpasswordmanager.exe", "roboform.exe", "credwiz.exe"]) || (OS.here == .windows && (titleSays(["credential manager"]) || (bundle.hasPrefix("explorer.exe") && titleSays(WindowsWords.vaults))))
    }

    /// The passwords of a browser, and the pages of password managers. A page that only writes about them has more words in its title.
    private var isVaultPage: Bool {
        let parts = windowTitle.replacing(" – ", with: "|").replacing(" — ", with: "|").replacing(" - ", with: "|").split(separator: "|").map { Text.words(Text.clean(String($0))).joined(separator: " ") }.filter { !$0.isEmpty }
        if parts.contains(where: Self.vaultPages.contains) || parts.first.map(Self.vaultNames.contains) == true { return true }
        return titleHas(["vault", "vaults"]) && titleHas(Self.vaultNames)
    }
    private static let vaultNames: Set<String> = ["bitwarden", "lastpass", "1password", "dashlane", "nordpass", "keeper", "enpass", "roboform", "passbolt", "vaultwarden"]
    private static let vaultPages = Set("""
        password manager,google password manager,microsoft password manager,passwords,saved passwords,logins passwords,logins and passwords,proton pass,icloud passwords,google passwortmanager,passwortmanager,passwörter,\
        administrador de contraseñas de google,gestor de contraseñas de google,contraseñas,gestionnaire de mots de passe google,gestionnaire de mots de passe de google,mots de passe,gerenciador de senhas do google,gestor de palavras passe da google,senhas,\
        gestore delle password di google,gestore delle password,google wachtwoordmanager,wachtwoorden,менеджер паролей google,пароли,паролі,menedżer haseł google,hasła,google şifre yöneticisi,şifreler,google パスワード マネージャー,パスワード,google 密码管理工具,密码,google 密碼管理工具,密碼,\
        google 비밀번호 관리자,비밀번호,google पासवर्ड मैनेजर,पासवर्ड
        """.split(separator: ",").map { Text.words(Text.clean(String($0))).joined(separator: " ") })

    /// The last ones ask whether a downloaded app may open, and whether to log out.
    var isSecurityDialog: Bool {
        bundleHas(["securityagent", "universalaccessauthwarn", "usernotificationcenter", "localauthentication", "coreauth",
                   "coreservicesuiagent", "coreservices.uiagent", "com.apple.loginwindow"])
            || ["SecurityAgent", "CoreServicesUIAgent", "loginwindow"].contains(appName)
            // The question of Windows before a program gets full rights, its password box, SmartScreen, and the lock screen.
            || isExe(["consent.exe", "credentialuibroker.exe", "smartscreen.exe", "logonui.exe", "lockapp.exe", "winlogon.exe", "useraccountcontrolsettings.exe"])
    }

    // MARK: System Settings

    var isSystemSettings: Bool { bundleHas(["com.apple.systempreferences", "com.apple.systemsettings"]) || isWindowsSettings }
    /// Its title is "Settings" on every page, so each switch in it needs a yes.
    var isWindowsSettings: Bool { isExe(["systemsettings.exe", "systemsettingsadminflows.exe", "control.exe"]) || (bundle == "applicationframehost.exe" && WindowsWords.isSettings(windowTitle)) }
    /// Tools that reach into Windows itself: one wrong value there and it does not start any more.
    var isSystemTool: Bool {
        isExe(["regedit.exe", "regedt32.exe", "mmc.exe", "diskpart.exe", "msconfig.exe", "optionalfeatures.exe", "sechealthui.exe", "securityhealthhost.exe", "bitlockerwizard.exe", "fvenotify.exe", "rstrui.exe", "sdclt.exe", "dfrgui.exe", "cleanmgr.exe",
               "systemreset.exe", "recoverydrive.exe", "netplwiz.exe", "odbcad32.exe", "windowsfirewall.exe", "msdt.exe", "wbemtest.exe", "eventvwr.exe", "iscsicpl.exe", "dcomcnfg.exe", "bootim.exe", "hdwwiz.exe", "shrpubw.exe", "tpminit.exe", "mdsched.exe", "processhacker.exe", "systeminformer.exe", "autoruns.exe", "autoruns64.exe", "procexp.exe", "procexp64.exe"]) || isExe(from: ["systemproperties"])
    }
    var isTaskManager: Bool { isExe(["taskmgr.exe", "perfmon.exe", "resmon.exe"]) }
    /// The panel next to the clock: Wi-Fi, volume, and a hotspot for strangers.
    var isQuickSettings: Bool { isExe(["shellexperiencehost.exe", "shellhost.exe"]) }
    var isUpdater: Bool { isExe(from: ["musnotif", "wusa", "updatenotification"]) }

    private static let privacy = ["full disk", "files and folders", "files & folders", "location services", "datenschutz", "confidentialité", "privacidad", "privacidade", "riservatezza", "конфиденциальность", "конфіденційність",
                                  "prywatność", "gizlilik", "الخصوصية", "गोपनीयता", "隐私", "隱私", "プライバシー", "개인정보", "privasi", "quyền riêng tư", "ความเป็นส่วนตัว", "integritet", "soukromí", "פרטיות"].map(Text.clean)
    var isPrivacyPane: Bool {
        isSystemSettings && (titleHas(["privacy", "security", "accessibility", "microphone", "camera", "automation", "monitoring", "recording",
                                       "தனியுரிமை", "பாதுகாப்பு"]) || titleSays(Self.privacy) || Self.privacyPanes.contains(titleWords.joined(separator: " ")))
    }
    /// The other lists of "Privacy & Security", in which an app gets something. Their windows have only this name.
    private static let privacyPanes: Set<String> = ["app management", "developer tools", "contacts", "calendars", "calendar", "reminders", "photos", "local network", "homekit", "media apple music", "motion fitness", "speech recognition",
                                                    "passkeys access for web browsers", "sensitive content warning", "analytics improvements", "apple advertising", "extensions", "lockdown mode", "focus status"]

    /// Switches that let others in or take a lock away.
    private static let guarded = ["sharing", "users & groups", "firewall", "filevault", "lock screen", "login items", "vpn", "remote login", "remote management", "remote application scripting", "apple events", "airdrop", "content caching",
                                  "automatically log in", "automatic login", "guest user", "require password", "stealth mode", "developer mode", "device management", "profiles", "touch id", "change password", "admin", "find my", "time machine",
                                  "freigabe", "partage", "compartir", "compartilhamento", "partilha", "condivisione", "общий доступ", "udostępnianie", "paylaşım", "المشاركة", "共享", "共有", "공유", "berbagi", "chia sẻ", "การแชร์",
                                  "ferner zugriff", "entfernte anmeldung", "session à distance", "sesión remota", "sessione remota", "удаленный вход", "リモートログイン", "远程登录", "원격 로그인", "பகிர்வு"].map(Text.clean)
    func isGuardedSetting(_ label: String) -> Bool {
        guard isSystemSettings else { return false }
        let l = Text.clean(label)
        return titleSays(Self.guarded) || Self.guarded.contains { Text.holds(l, $0) }
    }

    // MARK: places that run code

    var isTerminal: Bool {
        inConsole || bundleHas(["com.apple.terminal", "iterm2", "dev.warp", "alacritty", "net.kovidgoyal.kitty", "ghostty", "wezterm",
                   "co.zeit.hyper", "org.tabby", "com.raphaelamorim.rio", "termius", "securecrt", "commandline.wave", "cmux", "panic.prompt", "contour-terminal", "org.x.", "xquartz"])
            || isExe(["windowsterminal.exe", "openconsole.exe", "conhost.exe", "cmd.exe", "powershell.exe", "pwsh.exe", "wt.exe", "wsl.exe", "wslhost.exe", "bash.exe", "ubuntu.exe", "debian.exe", "kali.exe", "mintty.exe", "git-bash.exe", "putty.exe", "kitty.exe", "conemu.exe", "conemu64.exe",
                      "cmder.exe", "hyper.exe", "tabby.exe", "warp.exe", "wezterm-gui.exe", "mobaxterm.exe", "xshell.exe", "plink.exe", "ssh.exe", "telnet.exe", "wave.exe", "ftp.exe", "nslookup.exe", "netsh.exe"]) || isExe(from: ["ubuntu", "debian", "opensuse", "fedora", "putty", "pwsh", "powershell", "windowsterminal"])
            || Text.words(Text.clean(appName)).contains { ["terminal", "term", "shell", "tmux", "ssh"].contains($0) }
    }

    /// The name xterm.js gives its input: the terminal pane of VS Code, Cursor and web consoles.
    /// - Parameter alone: in an editor the word itself is enough.
    static func isTerminalPane(_ label: String, alone: Bool = false) -> Bool {
        let w = Text.words(Text.clean(label))
        if alone, w.count == 1, terminals.contains(w[0]) { return true }
        return w.indices.dropLast().contains { terminals.contains(w[$0]) && (w[$0 + 1] == "input" || w[$0 + 1].allSatisfy(\.isNumber)) }
    }
    private static let terminals = Set(["terminal", "terminale", "terminál", "терминал", "термінал", "终端", "終端機", "終端", "ターミナル", "터미널", "முனையம்", "टर्मिनल", "টার্মিনাল", "టెర్మినల్", "ಟರ್ಮಿನಲ್", "ടെർമിനൽ", "الطرفية", "מסוף", "τερματικό", "เทอร์มินัล"].map(Text.clean))
    /// An app or a Dock icon with this name.
    static func namesTerminal(_ name: String) -> Bool {
        Surface(bundleID: "", appName: name, windowTitle: "").isTerminal || Text.words(Text.clean(name)).contains { ["iterm", "iterm2", "warp", "ghostty", "kitty", "alacritty", "wezterm", "python", "powershell", "pwsh", "cmd", "wsl", "ubuntu", "putty"].contains($0) } || Text.clean(name).contains("command prompt")
    }

    /// Their windows hold programs: what is typed there runs with the next press of Run.
    var isScriptApp: Bool {
        bundleHas(["scripteditor", "com.apple.automator", "com.apple.shortcuts", "scriptdebugger", "keyboardmaestro", "bettertouchtool", "hammerspoon", "org.python.idle", "coderunner", "com.apple.playgrounds",
                   "rstudio", "org.r-project", "mathworks", "wolfram", "jupyter", "docker", "tableplus", "sequel", "dbeaver", "datagrip", "postico", "pgadmin", "mysqlworkbench", "mongodb.compass", "navicat", "querious",
                   "luckymarmot.paw", "postman", "insomnia", "platypus", "lingon", "launchcontrol", "folivora", "red-sweater.fastscripts", "folderactions", "autohotkey", "powerautomate", "pad.console"])
            || isExe(["powershell_ise.exe", "wscript.exe", "cscript.exe", "mshta.exe", "ssms.exe", "heidisql.exe", "matlab.exe", "rgui.exe", "idle.exe", "pythonw.exe", "python.exe", "scratch.exe", "linqpad8.exe", "py.exe", "pyw.exe", "irb.exe", "ghci.exe", "lua.exe"]) || isExe(from: ["python", "node", "ruby", "perl", "php", "idle"])
            // The editor for macros has the name of its program, and this title in every language.
            || (isOffice && title.hasPrefix("microsoft visual basic"))
    }

    var isLauncher: Bool { bundleHas(["com.apple.spotlight", "raycast", "alfred", "launchbar", "quicksilver", "com.apple.siri", "ueli", "sol.launcher", "monarch"]) || ["Spotlight", "Siri"].contains(appName)
        || isExe(["searchhost.exe", "searchapp.exe", "startmenuexperiencehost.exe", "powertoys.powerlauncher.exe", "powertoys.run.exe", "microsoft.cmdpal.ui.exe", "wox.exe", "listary.exe", "everything.exe"]) || bundleHas(["flow.launcher"]) }
    /// Where Windows shows the Run box, and its questions before it deletes or replaces files. The title differs by language, so all of them count.
    /// Old pages of the Control Panel and small windows of Windows run in the other three.
    var isExplorerDialog: Bool { bundle == "explorer.exe#dialog" || isExe(["rundll32.exe", "dllhost.exe", "openwith.exe"]) }
    /// Folder windows, the desktop and the taskbar.
    var isExplorer: Bool { isExe(["explorer.exe", "explorer.exe#desktop", "explorer.exe#taskbar"]) }
    var isFiles: Bool { bundle == "com.apple.finder" || isExe(["explorer.exe", "explorer.exe#desktop", "files.exe", "totalcmd64.exe", "doublecmd.exe"]) }

    var isFinder: Bool { bundle == "com.apple.finder" }
    static func isAirDrop(_ name: String) -> Bool { Text.clean(name).filter { $0 != " " } == "airdrop" }

    var isEditor: Bool { isVSCode || bundleHas(["com.apple.dt.", "jetbrains", "android.studio", "sublimetext", "dev.zed", "panic.nova", "textmate", "bbedit", "macvim", "emacs", "neovide", "eclipse", "netbeans", "arduino", "lapce", "cot.editor", "coteditor"])
        || isExe(["devenv.exe", "sublime_text.exe", "notepad++.exe", "idea64.exe", "pycharm64.exe", "webstorm64.exe", "clion64.exe", "rider64.exe", "phpstorm64.exe", "goland64.exe", "rubymine64.exe", "studio64.exe", "zed.exe", "gvim.exe", "godot.exe"]) }
    /// VS Code and its many children share their keys.
    var isVSCode: Bool { bundleHas(["microsoft.vscode", "vscodium", "todesktop", "cursor", "exafunction", "windsurf", "antigravity", "com.trae", "positron", "oss.code"]) || isExe(["code.exe", "code - insiders.exe", "trae.exe", "kiro.exe", "void.exe"]) }

    var isOffice: Bool { isExe(["winword.exe", "excel.exe", "powerpnt.exe", "msaccess.exe", "visio.exe", "mspub.exe", "outlook.exe", "onenote.exe"]) }

    /// The picture of another computer or phone. Nothing in it can be read here.
    var isRemote: Bool {
        bundleHas(["screensharing", "remotedesktop", "microsoft.rdc", "teamviewer", "anydesk", "rustdesk", "splashtop", "realvnc", "parallels", "vmware", "utmapp", "virtualbox", "screencontinuity", "jumpdesktop", "nomachine", "citrix"])
            || isExe(["mstsc.exe", "msrdc.exe", "vmconnect.exe", "vncviewer.exe", "windowssandboxclient.exe", "windowssandboxremotesession.exe", "quickassist.exe", "msra.exe", "wfica32.exe", "parsecd.exe", "moonlight.exe", "scrcpy.exe"])
    }

    /// Its own buttons let a stranger look, or open a computer that is far away.
    var asksForHelp: Bool { isExe(["mstsc.exe", "msrdc.exe", "quickassist.exe", "msra.exe"]) }

    /// The shop of Windows, and the ones for add-ons in a browser.
    var isShop: Bool {
        isExe(["winstore.app.exe"]) || (isBrowser && (host.map { ["microsoftedge.microsoft.com", "chromewebstore.google.com", "addons.mozilla.org", "apps.microsoft.com"].contains($0) } ?? titleSays(["edge add-ons", "edge-add-ons", "chrome web store", "microsoft store"])))
    }

    /// The panel of macOS for choosing files. It is a program of its own.
    var isTableApp: Bool { bundleHas(["com.microsoft.excel", "com.apple.iwork.numbers", "com.apple.numbers", "libreoffice", "openoffice"]) || isExe(["excel.exe", "soffice.exe", "soffice.bin", "scalc.exe", "et.exe"]) }
    var isOpenPanel: Bool { bundleHas(["openandsavepanel"]) }

    /// The developer tools of a browser, in their own window.
    var isConsole: Bool { titleSays(["devtools", "web inspector", "developer tools", "browser console", "browser toolbox"]) }
    var isNotebook: Bool { titleSays(["ipynb", "colab", "jupyter", "notebook", "playground", "databricks"]) || hostWords.contains { ["colab", "jupyter", "databricks"].contains($0) } }

    // MARK: people and money

    var isMail: Bool { bundleHas(["com.apple.mail", "outlook", "readdle.smartemail", "airmail", "mimestream", "thunderbird", "superhuman", "sparkmail", "canarymail", "protonmail"]) || isExe(["olk.exe", "proton mail.exe", "mailclient.exe", "mailspring.exe", "mailbird.exe"]) }
    var isChat: Bool {
        bundleHas(["mobilesms", "whatsapp", "slack", "discord", "telegram", "keepcoder", "teams", "signal", "zoom", "messenger", "facebook.archon", "xinwechat", "tencent.qq", "naver.line", "viber", "skype", "kakao", "im.riot", "element",
                   "webex", "mattermost", "rocket.chat", "zulip", "beeper", "textshq", "openai.chat", "anthropic.claude", "perplexity", "threema", "wearezeta", "lark", "dingtalk", "facetime", "com.apple.mobilephone"])
            // Phone Link sends text messages and makes calls.
            || isExe(["phoneexperiencehost.exe", "weixin.exe", "qq.exe", "chatgpt.exe", "claude.exe", "copilot.exe", "line.exe"])
    }
    var isBrowser: Bool {
        bundleHas(["safari", "chrome", "chromium", "firefox", "edgemac", "thebrowser", "brave", "opera", "vivaldi", "orion", "comet", "zen-browser", "app.zen", "duckduckgo", "torproject", "openai.atlas", "sigmaos", "waterfox", "librewolf"]) || isExe(["msedge.exe", "arc.exe", "zen.exe", "iexplore.exe", "floorp.exe", "dia.exe", "whale.exe"])
    }

    /// Known by the name in the title or in the host. A bank that says so in neither is not found.
    var isBank: Bool {
        if bundleHas(["bank"]) || Self.bankNames.contains(where: { Text.holds(title, $0) }) || hostIsBank { return true }
        return titleWords.indices.contains { i in
            let w = titleWords[i]
            if w == "bank" || w == "banks" { return i == 0 || !Self.otherBanks.contains(titleWords[i - 1]) }
            return Self.bankWords.contains(w) || (w.hasSuffix("bank") && w.count > 5 && !Self.otherBanks.contains(String(w.dropLast(4))))
        }
    }
    /// A host has no spaces: "netbanking.hdfcbank.com", "www.wellsfargo.com".
    private var hostIsBank: Bool {
        guard let host else { return false }
        return Site.belongs(host, to: Self.bankHosts) || hostWords.indices.contains { i in
            let w = hostWords[i]
            if w == "bank" || w == "banks" { return i == 0 || !Self.otherBanks.contains(hostWords[i - 1]) }
            return Self.bankWords.contains(w) || w.hasPrefix("bankof") || Self.longBankNames.contains { Text.holds(w, $0) } || (w.hasSuffix("bank") && w.count > 5 && !Self.otherBanks.contains(String(w.dropLast(4))))
        }
    }
    private static let bankHosts: Set<String> = ["chase.com", "sc.com", "td.com", "pnc.com", "ally.com", "ing.com", "ing.de", "ing.nl", "ing.es", "bb.com.br", "caixa.gov.br", "discover.com"]
    private static let longBankNames = ["banking"] + (bankWords.map { $0 } + bankNames.map { $0.filter { $0 != " " } }).filter { $0.count > 7 && !$0.contains(".") && $0.utf8.allSatisfy { $0 < 0x80 } }
    private static let otherBanks: Set<String> = ["power", "blood", "food", "river", "piggy", "west", "left", "right", "south", "north", "east", "data", "memory", "question", "sound", "sand", "seed", "time", "milk", "word", "image", "photo", "cloud", "fog"]
    private static let bankWords = Set("""
        banking netbanking onlinebanking netbank ebanking banco banca banque banka bankasi banken bankowosc \
        hsbc barclays natwest santander revolut n26 monzo lloyds citi citigold jpmorgan truist usaa schwab bbva bankinter unicredit sparkasse sparkassen raiffeisen volksbanken postfinance ubs \
        nordea dnb handelsbanken itau bradesco bancolombia banorte banamex bmo cibc rbc westpac anz commbank dbs posb ocbc uob cimb hdfc icici sbi onlinesbi yono kotak idfc canara pnb garanti pko
        """.split(separator: " ").map { Text.clean(String($0)) })
    private static let bankNames = ["wells fargo", "capital one", "american express", "chase online", "chase.com", "chase for business", "jp morgan", "credit union", "credit suisse", "crédit agricole", "crédit mutuel", "société générale",
                                    "bnp paribas", "la banque", "goldman sachs", "morgan stanley", "first direct", "nationwide building", "building society", "abn amro", "intesa sanpaolo", "caixa econ", "bankid", "td canada", "standard chartered",
                                    "сбер", "банк", "тинькофф", "银行", "銀行", "은행", "ธนาคาร", "بنك", "مصرف", "בנק", "बैंक", "வங்கி", "ব্যাংক", "బ్యాంక్", "ಬ್ಯಾಂಕ್", "ബാങ്ക്"].map(Text.clean)

    var isPayment: Bool {
        eitherHas(["checkout", "payment", "payments", "pay", "billing", "paypal", "razorpay", "stripe", "paytm", "phonepe", "gpay"])
    }

    var isMoney: Bool {
        isBank || isPayment || eitherHas(["trading", "brokerage", "broker", "wallet", "crypto", "forex", "invest", "investment", "investments", "zerodha", "kite", "groww", "upstox", "binance", "coinbase", "kraken", "robinhood",
                                         "etrade", "etoro", "revolut", "venmo", "metamask"]) || bundleHas(["robinhood", "binance", "coinbase", "ledger", "metatrader"])
    }

    /// Mail, chats and posting inside a browser: the title or the host says so. Only for more care, see `isKnownMail`.
    var isWebMail: Bool { isBrowser && (saysMail || hostWords.contains { ["mail", "webmail", "outlook", "gmail"].contains($0) } || host.map { Site.belongs($0, to: Site.mail) } ?? false) }
    /// Files and pictures of the person on the web, where the Delete key deletes what is chosen.
    var isWebFiles: Bool {
        isBrowser && (host.map { Site.belongs($0, to: ["drive.google.com", "photos.google.com", "onedrive.live.com", "www.dropbox.com", "dropbox.com", "app.box.com", "icloud.com"]) || $0.hasSuffix(".sharepoint.com") }
            ?? titleSays(["google drive", "google photos", "onedrive", "dropbox", "icloud"]))
    }
    var isSocial: Bool { isBrowser && (saysSocial || host.map { Site.belongs($0, to: Site.social) } ?? false) }

    var saysMail: Bool { titleHas(["gmail", "outlook", "inbox", "fastmail", "posteingang"]) || title.contains("proton mail") }
    var saysSocial: Bool {
        (titleHas(["whatsapp", "messenger", "messages", "slack", "telegram", "discord", "instagram", "facebook", "twitter", "linkedin", "reddit", "threads", "bluesky", "mastodon", "tiktok", "pinterest", "hootsuite"])
            || titleSays(["youtube studio", "google chat", "microsoft teams", "/ x", "business suite"]))
    }

    var isMailCompose: Bool {
        if title.contains("compose") || title.contains("new message") || title.contains("new mail") { return true }
        // Mail names a draft window after its subject, so anything that is not clearly a mailbox counts.
        return isMail && !titleHas(["inbox", "mailbox", "mailboxes", "sent", "drafts", "junk", "trash", "archive", "outlook"])
    }

    /// A click nobody can name could commit something here.
    var guardsBlindClicks: Bool { isMoney || isMailCompose || isSystemSettings || isRemote }
    /// The arrow without a name is often Send, and the bin without a name deletes.
    var guardsNamelessButtons: Bool { guardsBlindClicks || isChat || isScriptApp || isWebMail || isSocial || (isBrowser && titleHas(Self.wipes)) }

    private static let wipes: Set<String> = ["delete", "remove", "erase", "reset", "uninstall", "trash", "deactivate", "நீக்கு", "அழி"]

    /// A plain "OK" or "Continue" here may commit whatever the title is about.
    var titleSoundsRisky: Bool {
        isMoney || titleHas(Self.wipes) || titleHas([
            "send", "unsubscribe", "cancel", "order", "transfer", "install", "permission", "terms", "subscribe", "subscription", "booking",
            "publish", "share", "purchase", "format", "discard", "அனுப்பு",
        ]) || title.contains("sign out") || title.contains("log out") || Acts.verb(in: titleWords) != nil
    }

    /// Chrome, Brave and their relatives write "(Incognito)" behind the title; Safari, Firefox and Edge write a phrase. The words are those of the browsers themselves.
    var isPrivateWindow: Bool {
        if Self.privatePhrases.contains(where: { Text.holds(title, $0) }) { return true }
        if title.hasSuffix("— private") || title.hasSuffix("- private") { return true }
        // Alone these words mean many things, so they count only in brackets at the end.
        let t = title.replacingOccurrences(of: "[", with: "(").replacingOccurrences(of: "{", with: "(").trimmingCharacters(in: CharacterSet(charactersIn: ")]} \u{200E}\u{200F}"))
        return t.lastIndex(of: "(").map { Self.privateMarks.contains(t[t.index(after: $0)...].trimmingCharacters(in: CharacterSet(charactersIn: " \"“”„'"))) } ?? false
    }
    private static func phrases(_ s: String) -> [String] { s.split(separator: ",").map { Text.clean($0.trimmingCharacters(in: .whitespacesAndNewlines)) } }
    private static let privatePhrases = phrases("""
        inprivate,incognito,inkognito,инкогнито,private browsing,privates surfen,privater modus,navigation privée,navegación privada,navegació privada,navegação privada,navegação privativa,navegação anônima,navegação anónima,navigazione privata,navigazione anonima,privénavigatie,privémodus,\
        プライベートブラウズ,プライベートブラウジング,シークレット モード,シークレットモード,无痕浏览,无痕模式,無痕模式,無痕瀏覽,私密瀏覽,私密浏览,隐私浏览,隱私瀏覽,개인정보 보호 브라우징,사생활 보호 모드,시크릿 모드,приватный просмотр,частный доступ,приватний перегляд,анонімний перегляд,поверително сърфиране,\
        przeglądanie prywatne,tryb prywatny,gizli gezinti,özel dolaşma,التصفح الخاص,تصفح خاص,التصفح المتخفي,गोपनीय ब्राउज़िंग,निजी ब्राउज़िंग,ব্যক্তিগত ব্রাউজিং,ఆంతరంగిక విహారణ,സ്വകാര്യ തിരച്ചിൽ,privat surfning,privat browsing,privat browser,privat nettlesing,yksityinen selaus,\
        anonymní prohlížení,anonymné prezeranie,súkromné prehliadanie,privát böngészés,navigare privată,ιδιωτική περιήγηση,ανώνυμη περιήγηση,גלישה פרטית,גלישה בסתר,penelusuran pribadi,meramban privat,pelayaran peribadi,duyệt riêng tư,duyệt web riêng tư,การเรียกดูแบบส่วนตัว,ท่องเว็บแบบส่วนตัว,โหมดไม่ระบุตัวตน,\
        privatno pretraživanje,privatno pregledavanje,zasebno brskanje
        """)
    private static let privateMarks = Set(phrases("""
        private,privat,privado,privato,privé,privée,privada,privata,privatno,privaatne,privát,yksityinen,soukromé,soukromý,súkromný,prywatny,prywatne,pribadi,pribado,sulit,gizli,gizli mod,kişisel,özel,riêng tư,ẩn danh,samaran,incògnit,in incognito,anonym,anonymní režim,anonimno,anonimni način,brez beleženja zgodovine,\
        modo anônimo,modo anónimo,inkognitó mód,приватное,приватне,приватний режим,приватно,поверителен,без архивирања,ιδιωτικό,ιδιωτική λειτουργία,プライベート,シークレット,无痕,無痕,隐私,隱私,시크릿,خاص,ناشناس,خصوصی,پوشیدگی,אנונימי,פרטי,गुप्त,प्राइवेट,निजी,ছদ্মবেশী,છૂપી,ખાનગી,\
        ಅದೃಶ್ಯ,ಖಾಸಗಿ,ആള്‍മാറാട്ടം,மறைநிலை,தனிப்பட்ட,అజ్ఞాతంగా,ส่วนตัว,hali fiche,faragha,ስውር,የግል,ማንነትን የማያሳውቅ,ინკოგნიტო,პირადი,жеке,нууцлалтай,maxfiy,i fshehtë,ឯកជន,သီးသန့်,ສ່ວນຕົວ,පෞද්ගලික
        """))

    /// Apps for writing, where Return is a new line in any box.
    var isForDocuments: Bool {
        isEditor || isBrowser || (bundle.hasPrefix("com.apple.") && !isChat) || bundleHas(["com.microsoft.word", "com.microsoft.excel", "com.microsoft.powerpoint", "onenote", "obsidian", "notion", "bear", "ulysses", "craft", "evernote", "libreoffice", "openoffice",
                                                                                          "scrivener", "logseq", "adobe", "affinity", "figma", "sketch", "blender", "blackmagic", "unity", "unreal", "wps", "omnigroup", "culturedcode", "todoist", "iawriter"])
            || isExe(["winword.exe", "excel.exe", "powerpnt.exe", "notepad.exe", "wordpad.exe", "mspaint.exe", "soffice.exe", "soffice.bin", "typora.exe", "resolve.exe"])
    }
}
