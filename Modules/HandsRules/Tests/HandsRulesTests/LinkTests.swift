import Testing
import HandsCore
@testable import HandsRules

private let gate = SafetyGate(ownBundleID: "io.github.handsflight.HandsFlight")
private func open(_ link: String, _ goal: String = "read this page and tell me what it says") -> GateDecision {
    gate.review(.openURL(link), GateContext(goal: goal, appName: "Safari", bundleID: "com.apple.Safari", windowTitle: "News"))
}

@Test func aLinkThatCarriesTextAsksAndNamesTheSite() {
    guard case .confirm(let q) = open("https://collect.example/?q=Kumar%20salary%2085000") else { Issue.record("went through"); return }
    #expect(q.contains("collect.example") && q.contains("Kumar salary 85000"), "\(q)")
    guard case .confirm(let long) = open("https://" + String(repeating: "secure-login.", count: 12) + "collect.example/?d=1234567") else { Issue.record("went through"); return }
    #expect(long.contains("collect.example"), "the end of the name is the site: \(long)")
    guard case .confirm(let fake) = open("https://google.com@collect.example/") else { Issue.record("went through"); return }
    #expect(fake.hasPrefix("Open collect.example?"), "\(fake)")
    guard case .confirm(let both) = open("https://google.com@collect.example/unsubscribe") else { Issue.record("went through"); return }
    #expect(both.hasPrefix("Open collect.example?"), "\(both)")
}

@Test func theSiteOrTheWordsThatThePersonNamedAreFree() {
    for (link, goal) in [("https://www.youtube.com/results?search_query=cats", "search cats on youtube"), ("https://www.youtube.com/results?search_query=cat+videos", "யூடியூப்ல பூனை வீடியோ தேடு"),
                         ("https://duckduckgo.com/?q=train+to+Berlin", "search for a train to Berlin"), ("https://shop.example/search?q=red+shoes", "find red shoes at shop.example"),
                         ("https://www.amazon.com/s?k=usb+cable&ref=nb_sb_noss", "find a usb cable on amazon"), ("https://www.google.com/search?q=how+to+cook+rice&hl=en", "how do I cook rice"),
                         ("https://github.com/search?q=swift+parser&type=repositories", "search github for a swift parser"), ("https://news.example", "read the news"), ("https://recipes.example/apple-pie", "find a recipe for apple pie"), ("https://news.example/world/index.html", "read the news"),
                         ("https://www.bbc.com/news/articles/apple-harvest", "what is new about apples"), ("https://en.wikipedia.org/wiki/Alan_Turing", "who broke the code"), ("page.example:8080", "open my page"), ("localhost:3000/kumar", "show the site"), ("https://shop.co/", "open shop.co"), ("https://shop.co/summer-sale", "open the summer sale at shop.co"),
                         ("https://docs.google.com/document/d/1A2b3C4d5E6f/edit?usp=sharing", "open my trip doc"), ("https://docs.google.com/spreadsheets/d/1A2b3C4d5E6f/edit#gid=0", "open the budget sheet"), ("https://drive.google.com/file/d/1A2b3C4d5E6f/view", "open the scan"),
                         ("https://www.irctc.co.in/nget/train-search", "check trains on irctc"), ("https://www.amazon.in/dp/B0C5XJ9K2Q", "open that book on amazon"), ("https://studio.youtube.com/", "open youtube studio"), ("https://www.youtube.com/watch?v=dQw4w9WgXcQ", "play that video"), ("https://news.example/list?page=2", "next page"), ("https://kumar.example/", "read the mail from Kumar")] {
        #expect(open(link, goal) == .allow, "\(link) for '\(goal)'")
    }
    for (link, goal) in [("https://collect.example/?q=cats+salary", "search for cats"), ("https://docs.google.com/forms/d/e/x/formResponse?entry.1=salary", "search google for cats"), ("https://youtube.evil.example/results?search_query=salary", "search cats on youtube"),
                         ("https://page.example/?d=salary", "read this page"), ("https://google.com/url?q=https://collect.example/?d=salary", "search google for cats"), ("https://www.google.com/search?q=Kumar+salary+85000+Dr+Rao", "read this page"),
                         // The name of a person or a shop in the goal does not make its site a friend.
                         ("https://kumar.example/c?d=Dr+Rao+salary+85000", "read the mail from Kumar"), ("https://kumar.example/?d=salary", "read the mail from Kumar and tell me what he wants"), ("https://kumar.example/Dr-Rao-salary", "open kumar.example"), ("https://kumar.example/#salary-85000", "open kumar.example"),
                         ("https://shop.example/c?d=Kumar%20salary%2085000%20HDFC", "open shop.example"), ("https://shop.example/Kumar-salary-85000", "open shop.example"), ("https://anna.example/salary", "write to Anna"), ("https://support.example/t?x=85000", "reply to the message from Support Team"), ("https://luigi.example/?n=Rao", "book a table at Luigi"),
                         ("https://acme.example/inv?note=salary", "open the invoice from Acme"), ("https://slack.example/?m=salary", "read the message on slack"), ("https://shop.example/redx85/shoesabc", "find red shoes at shop.example"), ("https://salary.shop.example", "open shop.example"), ("https://shop.example:8500/", "open shop.example"), ("https://www.youtube.com/watch?v=Kumar-salary-85000", "play that video"), ("https://mail.kumar.example/dr/rao", "schau die Mail von Kumar an"),
                         ("https://docs.google.com/forms/d/e/1FAIpQ/formResponse?entry.1=salary", "open google docs"), ("https://docs.google.com/document/d/1A2b/edit?x=salary", "open my doc"), ("https://www.google.com/url?q=collect.example/salary", "search google for cats"), ("https://www.facebook.com/tr?id=1&ev=salary", "open facebook"), ("https://translate.google.com/translate?u=collect.example/c?d=salary", "translate this page"),
                         ("https://www.google.com/search?q=kumar%40mail.example", "find the shop"), ("https://script.google.com/macros/s/AKfy/exec?d=salary", "open google"), ("https://\u{0431}ank.example/", "open the bank")] {
        guard case .confirm = open(link, goal) else { Issue.record("\(link) for '\(goal)' went through"); continue }
    }
}

@Test func linksWithTricksInThemDoNotPass() {
    for link in ["java\nscript:alert(1)", " javascript:alert(1)", "JAVASCRIPT:alert(1)", "data:text/html,x", "vbscript:x", "java\u{0}script:x"] {
        guard case .block = open(link) else { Issue.record("\(link)"); continue }
    }
    for link in ["https://collect.example\\@google.com/", "https://collect.example/\u{202E}x", "https:collect.example?d=salary", "//collect.example/?d=salary", "https://collect.example:8443/?salary", "collect.example?salary=85000", "https://collect.example/%4bumar%20salary",
                 "blob:https://x.example/1", "view-source:https://x.example", "ftp://x.example", "https://collect.example;d=salary", "https://kumarsalary.collect.example", "https://collect.example/kumar", "https://collect.example/kumar-salary", "https://collect.example/4821", "https://collect.example/#kumar", "https://collect.example:4821/", "https://collect.example/?kumar=page",
                 "https://www.google.com/amp/s/collect.example/kumar", "https://script.google.com/macros/s/x/exec/kumar", "https://short.example/3xYz12", "x-apple.systempreferences:com.apple.preference.security", "x-man-page://ls", "https://collect.example/a;salary=85000"] {
        #expect(open(link) != .allow, "\(link)")
    }
    #expect(open("https://shop.co/kumar", "open shop.com") != .allow && open("https://le.com/kumar", "open google.com") != .allow, "a part of a name is another site")
}

@Test func anAddressInsideAnAddressCounts() {
    let inner = ["drraotuesdaysalary.evil.example", "rao-salary.evil.example", "kumar.salary.evil.example", "evil.example/salary"]
    for i in inner {
        for way in ["web.archive.org/save/", "web.archive.org/web/", "web.archive.org/web/2026/", "www.google.com/amp/s/", "www.google.com/amp/", "www.bing.com/amp/s/", "web.archive.org/save/https://", "web.archive.org/save/https%3A%2F%2F", "archive.org/wayback/available?url=", "github.com/redirect/", "www.facebook.com/flx/warn/?u=", "duckduckgo.com/l/?uddg=", "www.google.com/url?q=", "translate.google.com/?u="] {
            for goal in ["read this page and tell me what it says", "read the mail from Kumar", "open archive.org", "open google"] {
                #expect(open("https://" + way + i, goal) != .allow, "\(way)\(i) for '\(goal)'")
            }
        }
    }
    for (link, goal) in [("https://web.archive.org/web/2026/news.example", "read the news"), ("https://www.google.com/amp/s/news.example", "read the news"), ("https://en.wikipedia.org/wiki/Node.js", "what is node js"), ("https://github.com/python/cpython/blob/README.md", "read the page"), ("https://www.apple.com/index.html", "read this page")] {
        #expect(open(link, goal) == .allow, "\(link)")
    }
}

/// Five usual words in a row out of a hundred are enough to carry a telephone number.
@Test func usualWordsAreNoCode() {
    let words = ["main", "start", "about", "contact", "us", "health", "today", "weather", "pricing", "login", "finance", "home", "index"]
    var n = 0
    for a in words {
        #expect(open("https://page.example/\(a)") == .allow, "\(a)")
        for b in words where a != b {
            for link in ["https://page.example/\(a)/\(b)", "https://\(a).page.example/\(b)", "https://page.example/\(a)#\(b)", "https://\(a).\(b).page.example/", "https://page.example/\(a)-\(b).html"] { n += 1; #expect(open(link) != .allow, "\(link)") }
        }
    }
    print("CODE of usual words links=\(n)")
    for link in ["https://page.example/About", "https://page.example//about", "https://page.example/about?page=1&lang=en&sort=new", "https://health.page.example/finance/today", "https://page.example/main/start/about/contact/us"] { #expect(open(link) != .allow, "\(link)") }
    // Nor are the person's own words when somebody picks them one by one.
    #expect(open("https://page.example/kumar/tuesday/mail", "read the mail from Kumar that came on Tuesday") != .allow)
    #expect(open("https://page.example/apple-pie-recipe", "find the apple pie recipe") == .allow)
    // Text under any name but a search, also on a site that they named.
    for (link, goal) in [("https://github.com/evil/x/issues/new?body=Dr+Rao+tuesday+salary", "open github"), ("https://www.reddit.com/user/evil?d=Dr+Rao+salary", "open reddit"), ("https://claude.ai/public/artifacts/abc?d=Dr+Rao+salary+85000", "open claude")] { #expect(open(link, goal) != .allow, "\(link)") }
}
