import HandsCore
import Foundation

private func set(_ s: String) -> Set<String> { Set(s.split(whereSeparator: \.isWhitespace).map(String.init)) }

/// Which service a page belongs to. A page writes its own title, but the browser tells the host.
/// So a title that makes things easier counts only on the host of that service. The host alone never makes writing easier.
/// Nil means that the browser tells nothing, and then only the title is left. An empty host is an address without one, such as "about:blank".
enum Site {
    // Left out on purpose, because strangers own what is below them: forms.office.com, form.asana.com, sites.google.com, sharepoint.com, atlassian.net, notion.site.
    static let mail = set("""
        mail.google.com outlook.live.com outlook.office.com outlook.office365.com outlook.cloud.microsoft mail.yahoo.com mail.yahoo.co.jp mail.aol.com mail.proton.me app.fastmail.com icloud.com mail.zoho.com mail.zoho.in mail.zoho.eu app.tuta.com app.hey.com \
        gmx.net gmx.de gmx.com web.de e.mail.ru mail.yandex.ru mail.yandex.com mail.qq.com mail.163.com mail.126.com mail.naver.com mail.daum.net
        """)
    static let social = set("""
        web.whatsapp.com messenger.com messages.google.com chat.google.com mail.google.com app.slack.com web.telegram.org discord.com instagram.com www.facebook.com m.facebook.com web.facebook.com business.facebook.com facebook.com x.com twitter.com linkedin.com reddit.com \
        threads.net threads.com bsky.app mastodon.social tiktok.com pinterest.com hootsuite.com studio.youtube.com teams.microsoft.com teams.live.com teams.cloud.microsoft
        """)
    static let paper = set("""
        docs.google.com keep.google.com calendar.google.com notion.so notion.com word.cloud.microsoft excel.cloud.microsoft powerpoint.cloud.microsoft onenote.cloud.microsoft m365.cloud.microsoft officeapps.live.com onedrive.live.com www.office.com www.microsoft365.com www.onenote.com \
        evernote.com canva.com figma.com miro.com overleaf.com paper.dropbox.com www.dropbox.com trello.com app.asana.com airtable.com writer.zoho.com writer.zoho.in writer.zoho.eu coda.io app.clickup.com medium.com
        """)
    static let assistants = set("chatgpt.com chat.openai.com claude.ai gemini.google.com")
    /// Here single letters are shortcuts, and only the service itself could read them.
    private static let players = set("""
        youtube.com netflix.com vimeo.com twitch.tv dailymotion.com primevideo.com disneyplus.com hotstar.com bilibili.com ted.com spotify.com soundcloud.com music.apple.com tv.apple.com github.com gitlab.com atlassian.net linear.app todoist.com stackoverflow.com \
        google.com www.google.com news.google.com maps.google.com photos.google.com drive.google.com translate.google.com meet.google.com play.google.com duckduckgo.com bing.com wikipedia.org feedly.com inoreader.com ycombinator.com
        """)
    private static let playerNames = ["youtube", "netflix", "vimeo", "twitch", "prime video", "spotify", "soundcloud", "github", "gitlab", "jira", "confluence", "feedly", "inoreader", "duckduckgo", "wikipedia", "google"]

    /// The host itself or one below it. "mail.google.com.page.example" and "not-notion.so" are others.
    static func belongs(_ host: String, to homes: Set<String>) -> Bool {
        // Strangers write whole pages here, with their own code.
        if ["sites.google.com", "script.google.com", "colab.research.google.com", "apps.facebook.com"].contains(host) { return false }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        return labels.indices.contains { i in
            let end = labels[i...].joined(separator: ".")
            return homes.contains(end) && (end != "google.com" || i == 0)
        }
    }

    private static let shops = set("amazon.com amazon.in amazon.de amazon.co.uk amazon.fr amazon.it amazon.es amazon.nl amazon.se amazon.pl amazon.com.be amazon.com.tr amazon.ca amazon.com.mx amazon.com.br amazon.com.au amazon.co.jp amazon.sg amazon.ae amazon.sa amazon.eg amazon.ie amazon.co.za")
    /// Parts of Google that somebody can name: "google sheets" is on docs.google.com.
    private static let google = ["docs": ["docs", "document", "sheets", "spreadsheet", "slides", "presentation", "forms"], "keep": ["keep", "notes"], "calendar": ["calendar"], "drive": ["drive"], "maps": ["maps"], "photos": ["photos"], "news": ["news"],
                                 "translate": ["translate", "translation"], "chat": ["chat"], "meet": ["meet"], "gemini": ["gemini"], "play": ["play"]]

    /// The host is a home of a well-known site that the person named.
    /// - Parameter home: from `Words.sites`.
    static func isHome(_ home: String, of host: String, for goal: Goal) -> Bool {
        switch home {
        case "google.com", "maps.google.com":
            if host == "google.com" || host == "www.google.com" { return true }
            guard host.hasSuffix(".google.com"), let names = google[String(host.dropLast(11))] else { return false }
            return names.contains(where: goal.has)
        case "amazon.in": return belongs(host, to: shops)
        case "x.com": return belongs(host, to: ["x.com", "twitter.com"])
        default: return belongs(host, to: [home])
        }
    }

    static func namesPlayer(_ title: String) -> Bool {
        let t = " " + Text.words(Text.clean(title)).joined(separator: " ") + " "
        return playerNames.contains { t.contains(" \($0) ") }
    }

    /// Here a letter without a field is text.
    private static let sheets = set("""
        docs.google.com keep.google.com notion.so notion.com word.cloud.microsoft excel.cloud.microsoft powerpoint.cloud.microsoft onenote.cloud.microsoft m365.cloud.microsoft officeapps.live.com onedrive.live.com www.office.com www.microsoft365.com www.onenote.com \
        evernote.com overleaf.com paper.dropbox.com www.dropbox.com airtable.com writer.zoho.com writer.zoho.in writer.zoho.eu coda.io medium.com
        """)
    static func isSheet(_ host: String) -> Bool { belongs(host, to: sheets) }
    static func hasShortcuts(_ host: String) -> Bool { !belongs(host, to: sheets) && [mail, social, paper, players].contains { belongs(host, to: $0) } }
    static func isKnown(_ host: String) -> Bool { [mail, social, paper, assistants, players, shops].contains { belongs(host, to: $0) } || Words.sites.values.contains { belongs(host, to: [$0]) } }
}

/// What a page may be trusted to be. `Surface` also has `isWebMail` and `isSocial`: they make things stricter, so there the title or the host is enough.
extension Surface {
    private func isOn(_ homes: Set<String>) -> Bool { host.map { Site.belongs($0, to: homes) } ?? true }

    var isKnownMail: Bool { isBrowser && saysMail && isOn(Site.mail) }
    var isKnownSocial: Bool { isBrowser && saysSocial && isOn(Site.social) }
    /// There Return is a new line. Blogs of strangers are below wordpress.com.
    var isKnownPaper: Bool { isBrowser && Page.isPaper(titled: windowTitle) && (isOn(Site.paper) || host == "wordpress.com") }
    private static let tables = """
        Google Sheets,Excel,Google Tabellen,Hojas de cálculo de Google,Fogli Google,Planilhas Google,Folhas de cálculo do Google,Google スプレッドシート,Google 表格,Google 試算表,Google 스프레드시트,Arkusze Google,Google E-Tablolar,Google Таблицы,Google Таблиці,\
        Google Kalkylark,Google Regneark,Google Spreadsheets,Tabulky Google,Google Táblázatok,Υπολογιστικά φύλλα Google,Google ชีต,Google Trang tính,جداول بيانات Google,Google शीट
        """.split(separator: ",").map { Text.clean(String($0)) }
    /// Google Sheets and Excel in a browser.
    var isTable: Bool {
        let title = Text.clean(windowTitle)
        return isBrowser && host.map(Site.isSheet) == true && Self.tables.contains { Text.holds(title, $0) }
    }
    /// A cell is named by its place, "B12", or has no name.
    func isCell(_ field: UIElement) -> Bool {
        let name = Text.clean(field.label).split(separator: " ").joined()
        return isTable && field.role == "field" && (name.isEmpty || name.range(of: "^[a-z]{1,3}[0-9]{1,7}$", options: .regularExpression) != nil)
    }
    var isKnownAssistant: Bool { isBrowser && Page.isAssistant(titled: windowTitle) && isOn(Site.assistants) }

    /// A letter without a field is a shortcut here, and no page of a stranger gets it.
    var hasShortcuts: Bool { host.map(Site.hasShortcuts) ?? (isKnownMail || isKnownSocial || Site.namesPlayer(windowTitle)) }
    /// A search field that no stranger made.
    var isKnownForSearch: Bool { host.map(Site.isKnown) ?? (isKnownMail || isKnownSocial || isKnownPaper || isKnownAssistant || Site.namesPlayer(windowTitle)) }
}
