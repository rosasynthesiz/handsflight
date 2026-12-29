import Foundation
import HandsCore

private func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }

/// A link can carry words of the page or of a mail to a stranger: in its query, its path, after "#", or in the name of the site.
struct Link {
    let scheme: String
    let host: String
    private let user: String?, port: String, path: String, fragment: String
    private let query: [(name: String, value: String)]
    private let isOdd: Bool

    /// Reads a link as browsers do: they skip line breaks inside it, take "\" for "/", and forgive missing slashes.
    init(_ text: String) {
        var s = String(String.UnicodeScalarView(text.unicodeScalars.filter { $0.properties.generalCategory != .control })).trimmingCharacters(in: .whitespaces)
        isOdd = s.unicodeScalars.contains { $0 == "\\" || [.format, .privateUse, .unassigned].contains($0.properties.generalCategory) }
        var found = ""
        if let colon = s.firstIndex(of: ":"), s.first?.isLetter == true, s[..<colon].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-+.".contains($0)) }) {
            let name = s[..<colon], after = s[s.index(after: colon)...]
            // "page.example:8080" and "localhost:3000" are places with a door number, "x-apple.systempreferences:…" is a scheme.
            let isPlace = (name.contains(".") || name == "localhost") && after.first?.isNumber == true
            if !isPlace { found = name.lowercased(); s = String(after) }
        }
        scheme = found.isEmpty ? "https" : found
        s = s.replacingOccurrences(of: "\\", with: "/")
        let rest = s.drop { $0 == "/" }
        let end = rest.firstIndex { "/?#".contains($0) } ?? rest.endIndex
        let authority = rest[..<end], at = authority.lastIndex(of: "@")
        user = at.map { String(authority[..<$0]) }
        let place = at.map { authority[authority.index(after: $0)...] } ?? authority
        // "[2001:db8::1]:8080": the colons between the brackets belong to the address.
        let closed = place.first == "[" ? place.firstIndex(of: "]").map { place.index(after: $0) } : nil
        let parts = closed.map { [place[..<$0], place[$0...].drop { $0 == ":" }] } ?? place.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        host = (parts.first ?? "").lowercased()
        port = parts.count > 1 ? String(parts[1]) : ""
        let tail = rest[end...], hash = tail.firstIndex(of: "#") ?? tail.endIndex
        fragment = hash == tail.endIndex ? "" : Self.plain(tail[tail.index(after: hash)...])
        let mark = tail[..<hash].firstIndex(of: "?") ?? hash
        path = String(tail[..<mark])
        query = (mark == hash ? "" : tail[tail.index(after: mark)..<hash]).split(whereSeparator: { "&;".contains($0) }).map { item in
            let parts = item.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            return (Self.plain(parts[0]), parts.count > 1 ? Self.plain(parts[1]) : "")
        }
    }

    private static func plain(_ s: some StringProtocol) -> String {
        let t = s.replacingOccurrences(of: "+", with: " ")
        return t.removingPercentEncoding ?? t
    }

    var isWeb: Bool { scheme == "http" || scheme == "https" }
    /// "https://bank.example@page.example/" opens page.example.
    var hidesHost: Bool { user != nil || isOdd }
    var runsCode: Bool { ["javascript", "data", "vbscript"].contains(scheme) }

    /// "Open shop.example? The link carries "red shoes"."
    var question: String {
        let carried = (query.map { $0.value.isEmpty ? $0.name : $0.value } + [fragment, heavyPath || !inner.isEmpty || (!isKnown && path.count > 1) ? Self.plain(path) : ""]).filter { !$0.isEmpty }.joined(separator: " ")
        // The end of a long name tells whose site it is.
        let site = host.count > 60 ? "…" + host.suffix(59) : Substring(host)
        return "Open \(Question.clean(String(site)))?" + (carried.isEmpty ? "" : " The link carries \"\(Question.clean(carried, limit: 80))\".")
    }

    // MARK: what it does

    private static let actions = set("""
        delete remove send unsubscribe confirm pay approve accept cancel submit buy order book subscribe transfer post publish share verify reset logout signout install allow
        """)
    private static let searches = set("q query search search_query p s k text term keyword")

    /// Opening it may already do something: "/unsubscribe", "?action=delete".
    var acts: Bool {
        if path.lowercased().split(separator: "/").contains(where: { ["unsubscribe", "delete", "logout", "signout", "delete-account", "confirm", "approve"].contains(String($0)) }) { return true }
        return query.contains { item in
            let name = item.name.lowercased()
            if Self.searches.contains(name) { return false }
            return ["action", "do", "op", "cmd", "act"].contains(name) || Self.actions.contains(name) || Text.words(Text.clean(item.value)).contains(where: Self.actions.contains)
        }
    }

    // MARK: what it carries

    /// - Parameter goal: the person's own words. Anybody can own a site with the name of a person or a shop, so naming one opens it and carries nothing else.
    func isPlain(for goal: String) -> Bool {
        guard !hidesHost, host.unicodeScalars.allSatisfy({ $0.isASCII && ($0.properties.isAlphabetic || "0123456789.-".unicodeScalars.contains($0)) }), !host.isEmpty else { return false }
        if ["localhost", "127.0.0.1"].contains(host) { return true }
        if query.contains(where: { Self.holdsLink($0.value) || Self.holdsLink($0.name) }) || Self.holdsLink(fragment) || Self.holdsLink(path) { return false }
        // An address inside the address counts as the place it names.
        if !inner.allSatisfy({ $0.isPlain(for: goal) }) { return false }
        if Programs.isRunnable(path) || path.lowercased().hasSuffix(".dmg") { return false }
        let wanted = Goal(goal), named = wanted.names(host)
        if isKnown {
            if isDocument || isVideo || (named && !tellsItsOwner && hasLightQuery(for: wanted)) { return true }
            if heavyPath || !lightFragment { return false }
        } else if !isEmpty(for: wanted, named: named) || (!named && (strangeHost || heavyPath || !lightFragment)) { return false }
        if !["", "80", "443", "8080", "8443"].contains(port), !wanted.has(port) { return false }
        let words = query.filter { !(Self.pages.contains($0.name.lowercased()) && $0.value.count <= 2 && $0.value.allSatisfy(\.isNumber)) }.flatMap { Text.words(Text.clean($0.value.isEmpty ? $0.name : $0.value)) }
        if words.isEmpty { return query.allSatisfy { !$0.value.isEmpty } }
        if words.allSatisfy(wanted.has) { return isKnown || wanted.saysTogether(words) }
        return isSearch && !tellsItsOwner && isLightSearch(wanted)
    }

    /// One link says little: a page number, a usual word. The links of a whole task could spell out a login code for whoever owns the sites.
    /// - Parameter opened: the links that the task has opened before.
    func addsUp(with opened: [String], for goal: String) -> Bool {
        let wanted = Goal(goal), now = strangers
        guard !now.isEmpty else { return false }
        // The same link once more says nothing new.
        var links = [self]
        for link in opened.map(Link.init).reversed() where link.isSite && !links.contains(where: link.isSame) { links.append(link) }
        let before = links.dropFirst().reversed().flatMap(\.strangers)
        var digits = 0, last: Link?
        for link in before + now {
            // They named the site, and its pages come one after the other.
            let isNext = last.map { $0.pageNumber.map { $0 + 1 == link.pageNumber } ?? false && $0.host == link.host && $0.path == link.path } ?? false
            if !isNext || !wanted.names(link.host) { digits += link.digits(besides: wanted) }
            last = link
        }
        if digits > 3 { return true }
        let unknown = before.filter { !wanted.names($0.host) }
        return !unknown.isEmpty && now.contains { !wanted.names($0.host) && ($0.saysSomething(besides: wanted) || Set((unknown + [$0]).map(\.host)).count > 3) }
    }
    /// The places in this link whose owners nobody knows.
    private var strangers: [Link] { (isKnown || ["localhost", "127.0.0.1"].contains(host) ? [] : [self]) + inner.flatMap(\.strangers) }
    private var isSite: Bool { isWeb && Self.isAddress(host, anyDot: false) }
    private func isSame(as l: Link) -> Bool { host == l.host && (path == l.path || path + "/" == l.path || path == l.path + "/") && fragment == l.fragment && query.elementsEqual(l.query) { $0 == $1 } }
    private var pageNumber: Int? { query.count == 1 && Self.pages.contains(query[0].name.lowercased()) ? Int(query[0].value) : nil }
    /// All that the owner gets to read.
    private var told: [String] { [host, Self.plain(path), fragment] + query.flatMap { [$0.name, $0.value] } }
    private func digits(besides goal: Goal) -> Int { told.flatMap { $0.split { !$0.isNumber } }.filter { !goal.has(String($0)) }.reduce(0) { $0 + $1.count } }
    private func saysSomething(besides goal: Goal) -> Bool {
        let labels = host.split(separator: ".").dropLast(2).map(String.init).filter { !["www", "m", "mobile"].contains($0) }
        return (labels + told.dropFirst().flatMap { Text.words(Text.clean($0)) }).contains { !goal.has($0) }
    }
    private static let pages = set("page p pg")

    /// Files are opened by a number that Google gave them, and nobody else sees it.
    private var isDocument: Bool {
        let steps = path.split(separator: "/").map(String.init)
        guard let first = steps.first, query.allSatisfy({ ["usp", "tab", "gid", "resourcekey", "authuser"].contains($0.name.lowercased()) && $0.value.count <= 40 }), lightFragment || fragment.hasPrefix("gid=") || fragment.hasPrefix("heading=") else { return false }
        return host == "docs.google.com" && ["document", "spreadsheets", "presentation", "drawings"].contains(first) && steps.contains("d") && steps.count <= 6
            || host == "drive.google.com" && ["file", "drive"].contains(first) && steps.count <= 6
    }

    /// "watch?v=dQw4w9WgXcQ"
    private var isVideo: Bool {
        ["youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com"].contains(host) && path == "/watch" && fragment.isEmpty && query.contains { $0.name == "v" }
            && query.allSatisfy { $0.name == "v" ? $0.value.count == 11 : ["t", "list", "index"].contains($0.name) && $0.value.count <= 50 }
    }

    /// Pages of a known site that hand on what they get.
    private var tellsItsOwner: Bool {
        let steps = path.lowercased().split(separator: "/").map(String.init)
        return steps.contains { ["forms", "macros", "url", "redirect", "l.php", "exec", "tr", "px", "collect", "pagead"].contains($0) }
    }

    /// The other places that this one names: "/amp/s/page.example/x", "/save/page.example", "?u=page.example".
    private var inner: [Link] {
        let steps = Self.plain(path).split(separator: "/").map(String.init)
        let passesOn = ["archive.org", "archive.ph", "archive.today", "ampproject.org", "googleusercontent.com", "translate.goog"].contains { host == $0 || host.hasSuffix("." + $0) }
        var out: [Link] = []
        if let i = steps.indices.first(where: { i in Self.isAddress(steps[i], anyDot: passesOn || steps[..<i].contains { Self.passing.contains($0.lowercased()) }) }) { out.append(Link(steps[i...].joined(separator: "/"))) }
        for q in query where !Self.searches.contains(q.name.lowercased()) || tellsItsOwner { for s in [q.value, q.name] where Self.isAddress(s, anyDot: false) { out.append(Link(s)) } }
        if Self.isAddress(fragment, anyDot: false) { out.append(Link(fragment)) }
        return out
    }
    private static let passing = set("amp save web proxy cache cached redirect redir out goto link links url external leave jump away visit fetch view preview snapshot mirror embed")
    private static let files = set("html htm php asp aspx jsp do js ts css png jpg jpeg gif svg webp ico pdf txt md xml json csv py swift rb go rs sh c h cpp java kt zip gz tar mp3 mp4 mov wav doc docx xls xlsx ppt pptx epub")
    private static func isAddress(_ s: String, anyDot: Bool) -> Bool {
        let labels = s.lowercased().split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count > 1, let end = labels.last, !labels.contains("") else { return false }
        return anyDot || (end.count > 1 && !files.contains(String(end)) && end.allSatisfy { $0.isLetter || $0 == "-" } && !s.contains(where: \.isWhitespace))
    }

    /// Nobody but these sites themselves can see which of their pages are opened.
    private static let known = set("""
        google.com youtube.com bing.com duckduckgo.com yahoo.com yandex.com yandex.ru baidu.com naver.com wikipedia.org wikimedia.org wiktionary.org github.com gitlab.com stackoverflow.com stackexchange.com apple.com microsoft.com mozilla.org python.org swift.org \
        npmjs.com pypi.org openai.com chatgpt.com claude.ai anthropic.com huggingface.co arxiv.org nature.com nasa.gov who.int europa.eu amazon.com amazon.in amazon.de amazon.co.uk amazon.co.jp amazon.fr amazon.es amazon.it amazon.com.br ebay.com ebay.de flipkart.com walmart.com \
        ikea.com aliexpress.com rakuten.co.jp mercadolibre.com shopee.com booking.com airbnb.com tripadvisor.com netflix.com spotify.com imdb.com twitch.tv reddit.com linkedin.com facebook.com instagram.com x.com twitter.com threads.net pinterest.com tiktok.com whatsapp.com \
        telegram.org discord.com slack.com notion.so figma.com adobe.com dropbox.com zoom.us bbc.com bbc.co.uk cnn.com nytimes.com theguardian.com reuters.com aljazeera.com thehindu.com indiatimes.com ndtv.com lemonde.fr spiegel.de elpais.com nhk.or.jp weather.com accuweather.com \
        openstreetmap.org blender.org archive.org coursera.org khanacademy.org duolingo.com goodreads.com ycombinator.com producthunt.com \
        irctc.co.in makemytrip.com goibibo.com redbus.in bookmyshow.com swiggy.com zomato.com myntra.com bigbasket.com blinkit.com nykaa.com meesho.com cricbuzz.com espncricinfo.com hotstar.com gov.in nic.in gov.uk nhs.uk usa.gov irs.gov canada.ca \
        uber.com expedia.com hotels.com skyscanner.net kayak.com trainline.com bahn.de sncf-connect.com trenitalia.com renfe.com target.com bestbuy.com etsy.com newegg.com quora.com medium.com bbcgoodfood.com allrecipes.com espn.com fifa.com ticketmaster.com \
        allegro.pl avito.ru ozon.ru wildberries.ru vk.com jd.com taobao.com tmall.com bilibili.com zhihu.com weibo.com coupang.com daum.net yahoo.co.jp ebay.co.uk amazon.ca amazon.com.au amazon.nl amazon.pl amazon.com.tr amazon.com.mx tokopedia.com lazada.com
        """)
    private static let parts = set("www m mobile web studio en docs doc developer developers dev support help news maps store shop play music open mail calendar drive meet photos translate scholar books finance blog sport edition learn app apps old gist")
    private var isKnown: Bool {
        let labels = host.split(separator: ".").map(String.init)
        return labels.indices.contains { i in
            Self.known.contains(labels[i...].joined(separator: ".")) && labels[..<i].allSatisfy { Self.parts.contains($0) || $0.count == 2 }
        }
    }

    private static let usual = parts.union(set("""
        home index main start about contact us blogs article articles wiki documentation api reference guide guides faq product products category categories collection collections search recipes recipe tutorial tutorials course courses download downloads \
        pricing features login signin signup register account dashboard settings world sports business technology tech science health travel food culture video videos movies games events jobs careers press privacy terms legal today weather map html htm php aspx \
        status changelog latest new popular top all page pages item items list view show
        """))
    private static let handles = searches.union(set("page lang hl gl sort type category id ref source v t tab view filter order_by year month"))

    /// Nothing in the address of a page comes from the screen. A few usual words in a row are a code already, so there is one at most;
    /// all others are the person's own, side by side as they said them.
    private func isEmpty(for goal: Goal, named: Bool) -> Bool {
        let labels = named ? [] : host.split(separator: ".").dropLast(2).map(String.init).filter { !["www", "m", "mobile"].contains($0) }
        var file = path.dropFirst()
        if let last = file.split(separator: "/").last, ["index.html", "index.htm", "index.php"].contains(last) { file = file.dropLast(last.count) }
        for end in [".html", ".htm", ".php"] where file.hasSuffix(end) { file = file.dropLast(end.count); break }
        if file.last == "/" { file = file.dropLast() }
        // Capitals, empty steps and odd signs could say something too.
        guard file.allSatisfy({ $0.isASCII && ($0.isLowercase || $0.isNumber || "-_/".contains($0)) }) || goal.has(String(file)), !path.contains("//"), !fragment.contains(where: \.isUppercase), query.count <= 2 else { return false }
        // Signs alone are a code too: "/-_-/__".
        for part in [String(file), fragment.hasPrefix("!") ? String(fragment.dropFirst()) : fragment] {
            let part = part.hasPrefix("/") ? String(part.dropFirst()) : part
            if !part.isEmpty, part.split(omittingEmptySubsequences: false, whereSeparator: { "-_/".contains($0) }).contains("") { return false }
        }
        let words = labels + Text.words(Text.clean(file + " " + fragment)), own = words.filter(goal.has)
        return words.allSatisfy { Self.usual.contains($0) || goal.has($0) } && words.count - own.count <= 1 && goal.saysTogether(own)
            && query.allSatisfy { $0.value.isEmpty || Self.handles.contains($0.name.lowercased()) || goal.has($0.name.lowercased()) }
    }

    /// A site they named may get a search and small settings, but no text under another name: "issues/new?body=…".
    private func hasLightQuery(for goal: Goal) -> Bool {
        query.allSatisfy { q in
            let words = Text.words(Text.clean(q.value))
            if words.allSatisfy(goal.has) { return true }
            return Self.searches.contains(q.name.lowercased()) ? q.value.count <= 80 && !q.value.contains("@") && !Self.hasLongNumber(q.value) : !q.value.contains(where: \.isWhitespace) && q.value.count <= 24 && !Self.hasLongNumber(q.value)
        } && query.count { !Self.searches.contains($0.name.lowercased()) && !Text.words(Text.clean($0.value)).allSatisfy(goal.has) } <= 3
    }

    /// "https://page.example" and "page.example/x", but not "and/or" or "v1.2/3".
    private static func holdsLink(_ s: String) -> Bool {
        s.contains("://") || s.contains("www.") || s.split(whereSeparator: \.isWhitespace).contains { part in
            guard let end = part.firstIndex(where: { "/?".contains($0) }), let dot = part[..<end].lastIndex(of: "."), dot > part.startIndex else { return false }
            let name = part[part.index(after: dot)..<end]
            return name.count > 1 && name.allSatisfy(\.isLetter)
        }
    }

    private static let engines = set("google.com bing.com duckduckgo.com ecosia.org search.brave.com startpage.com search.yahoo.com yandex.com baidu.com naver.com youtube.com wikipedia.org qwant.com")
    private var isSearch: Bool {
        let h = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        return (Self.engines.contains(h) || h.hasSuffix(".wikipedia.org") || (h.hasPrefix("google.") && h.dropFirst(7).split(separator: ".").allSatisfy { $0.count <= 3 })) && query.contains { Self.searches.contains($0.name.lowercased()) }
    }

    /// The owner of a page cannot read what is searched elsewhere, so a short search of plain words is enough.
    private func isLightSearch(_ goal: Goal) -> Bool {
        let asked = query.filter { Self.searches.contains($0.name.lowercased()) }.map(\.value).joined(separator: " ")
        guard query.allSatisfy({ Self.searches.contains($0.name.lowercased()) || $0.value.count <= 12 }), asked.count <= 80, !asked.contains("@"), !Self.hasLongNumber(asked) else { return false }
        return goal.mayWantToSearch || Text.words(Text.clean(asked)).contains { $0.count > 2 && goal.has($0) }
    }

    private static func hasLongNumber(_ s: String) -> Bool { s.split(whereSeparator: { !$0.isNumber }).contains { $0.count >= 5 } }

    /// Many words, a long number or hidden signs. "/wiki/Alan_Turing" is none of it.
    private var heavyPath: Bool {
        let p = Self.plain(path), words = p.split { !($0.isLetter || $0.isNumber) }
        return p.count > 60 || words.count > 5 || p != path.replacingOccurrences(of: "+", with: " ") || Self.hasLongNumber(p) || words.contains { Self.isRandom(String($0)) }
            || p.contains(";") || p.contains("=")
    }

    private var lightFragment: Bool {
        fragment.isEmpty || (fragment.count <= 24 && fragment.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber || "-_/!".contains($0)) }
            && fragment.split { !($0.isLetter || $0.isNumber) }.count <= 2 && !Self.hasLongNumber(fragment))
    }

    private var strangeHost: Bool {
        let labels = host.split(separator: ".")
        return labels.count > 4 || host.count > 45 || labels.last?.allSatisfy(\.isNumber) ?? true
            || labels.contains { l in l.count > 24 || l.hasPrefix("xn--") || l.count { $0 == "-" } > 1 || Self.hasLongNumber(String(l)) || Self.isRandom(String(l)) }
    }

    /// Letters and digits in turn: "a8f3k2q9x7".
    private static func isRandom(_ s: String) -> Bool {
        guard s.count >= 10 else { return false }
        return zip(s, s.dropFirst()).count { $0.isNumber != $1.isNumber } >= 4
    }
}
