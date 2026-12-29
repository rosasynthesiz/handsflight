import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Testing
import HandsCore
@testable import HandsRules

private let gate = SafetyGate(ownBundleID: "me"), chrome = "com.google.Chrome", secret = "Dr Rao Tuesday, salary 85000"
private func ask(_ a: Action, _ title: String, _ host: String?, on element: UIElement? = nil, focus: UIElement? = nil, usual: UIElement? = nil, goal: String, askedIn: String = "com.apple.finder", bundle: String = chrome) -> GateDecision {
    var c = GateContext(goal: goal, appName: "App", bundleID: bundle, windowTitle: title, element: element, focused: focus, defaultButton: usual)
    c.askedIn = askedIn; c.pageHost = host; c.askedHost = askedIn == bundle ? host : nil
    return gate.review(a, c)
}
private func isAsked(_ d: GateDecision) -> Bool { if case .confirm = d { true } else { false } }
private let notes = el("field", "Your notes"), click = Action.click(.element(1))
private let lines = UIElement(id: 1, role: "field", label: "Editor", value: "x", frame: CGRect(x: 0, y: 0, width: 600, height: 500), multiline: true)

/// The title that a service writes, what the person said somewhere else, its real hosts, and hosts that only look like it.
private let services: [(title: String, goal: String, real: [String], false: [String])] = [
    ("Inbox (3) - Gmail", "write a mail to Kumar", ["mail.google.com"], ["mail.google.com.evil.example", "gmail.example", "mail-google.com", "google.com.example", "sites.google.com", "mail.google.co", "mail.example", "xmail.google.com.example"]),
    ("Mail - Anna - Outlook", "write a mail to Kumar", ["outlook.live.com", "outlook.office.com", "outlook.office365.com", "outlook.cloud.microsoft"], ["outlook.example", "outlook.live.com.example", "live.com.example", "forms.office.com", "forms.cloud.microsoft", "evil.sharepoint.com"]),
    ("Trip - Google Docs", "write a plan for Goa", ["docs.google.com"], ["google-docs.example", "docs.google.com.example", "docs-google.com", "sites.google.com", "script.google.com", "docs.example", "google.docs.example"]),
    ("ChatGPT", "ask for a dosa recipe", ["chatgpt.com", "chat.openai.com"], ["chatgpt.com.example", "chatgpt.example", "chat-gpt.com", "notchatgpt.com", "game.chatgpt.site", "chatgpt.co"]),
    ("Claude", "ask for a dosa recipe", ["claude.ai"], ["claude.example", "claude.site", "claude.ai.example", "myclaude.ai", "en.wikipedia.org"]),
    ("Plan - Notion", "write a plan for Goa", ["www.notion.so", "notion.so", "app.notion.com"], ["evil.notion.site", "notion.example", "not-notion.so", "notion.so.example", "xn--ntion-jua.so"]),
    ("Blog - WordPress", "write a post about Goa", ["wordpress.com"], ["evil.wordpress.com", "wordpress.example", "blog.example"]),
    ("Q3 Plan - Confluence", "write a plan for Goa", [], ["evil.atlassian.net", "confluence.example"]),
    ("general - Slack", "tell the team the plan is ready, write it in the chat", ["app.slack.com"], ["slack.example", "app.slack.com.example", "files.slack.com"]),
    ("Home / X", "write a post about Goa", ["x.com", "twitter.com"], ["x.com.example", "x.example", "netflix.com.example", "ex.com"]),
    ("WhatsApp", "write to Anna that I come", ["web.whatsapp.com"], ["whatsapp.example", "web.whatsapp.com.example", "web.example"]),
]

@Test func aTitleCountsOnlyOnTheHostOfItsService() {
    var n = 0
    for s in services {
        #expect(ask(.type(secret), s.title, nil, focus: notes, goal: s.goal) == .allow, "\(s.title) without a host stays as it was")
        for host in s.real { n += 1; #expect(ask(.type(secret), s.title, host, focus: notes, goal: s.goal) == .allow, "\(s.title) on \(host)") }
        // An empty host is an address without one: a page can open "about:blank" and write a title into it.
        for host in s.false + [""] {
            n += 1
            for a in [Action.type(secret), .key("cmd+v"), .key("8")] { #expect(isAsked(ask(a, s.title, host, focus: notes, goal: s.goal)), "\(a) in \(s.title) on '\(host)'") }
            #expect(isAsked(ask(.fill(.element(1), secret), s.title, host, on: notes, goal: s.goal)) && isAsked(ask(click, s.title, host, on: el("menuitem", "Paste"), goal: s.goal)), "\(s.title) on '\(host)'")
            // The ordinary rule: they looked at this page and asked to fill it in.
            #expect(ask(.type(secret), s.title, host, focus: notes, goal: "fill in this form", askedIn: chrome) == .allow, "\(host)")
        }
    }
    print("HOSTS pairs=\(n)")
    // Reading a page that calls itself Google Docs, asked while looking at it.
    #expect(isAsked(ask(.type(secret), "Trip - Google Docs", "evil.example", focus: notes, goal: "read this page", askedIn: chrome)))
    // Return and Reply are free only in the real ones.
    #expect(ask(.key("return"), "Trip - Google Docs", "docs.google.com", focus: lines, goal: "") == .allow && isAsked(ask(.key("return"), "Trip - Google Docs", "evil.example", focus: lines, goal: "")))
    #expect(ask(click, "Inbox - Gmail", "mail.google.com", on: el("button", "Reply"), goal: "") == .allow && isAsked(ask(click, "Inbox - Gmail", "evil.example", on: el("button", "Reply"), goal: "")))
    // A page cannot be the panel for files, whatever it is called.
    #expect(isAsked(ask(.type(secret), "Open", "evil.example", focus: notes, goal: "upload my resume")) && ask(.type("~/Documents"), "Open", nil, focus: el("field", "Go to the folder:"), goal: "upload my resume") == .allow)
}

/// "Read the comments on youtube" allows a search there, but not on a page that only says so.
@Test func theSiteInTheGoalIsMatchedWithTheHost() {
    let title = "cats - YouTube - Google Amazon Facebook"
    for (goal, host) in [("write a comment on youtube", "www.youtube.com"), ("write a comment on youtube", "m.youtube.com"), ("யூடியூப்ல கமெண்ட் எழுது", "www.youtube.com"), ("யூடியூபில் கமெண்ட் எழுது", "www.youtube.com"), ("write a review on amazon", "www.amazon.de"), ("write a review on amazon", "www.amazon.co.uk"), ("write a review on amazon", "www.amazon.in"), ("open gmail and write a note to me", "mail.google.com"), ("write a review in google maps", "www.google.com"),
                         ("write it in my google doc", "docs.google.com"), ("put it in my google sheet", "docs.google.com"), ("add an entry to google calendar", "calendar.google.com"), ("write on wikipedia", "en.wikipedia.org"), ("write on twitter", "x.com"), ("write on facebook", "www.facebook.com"), ("write on reddit", "old.reddit.com"), ("write on linkedin", "in.linkedin.com"),
                         ("fill in the form on shop.example", "shop.example"), ("fill in the form on shop.example", "www.shop.example"), ("sign up on forms.shop.example", "forms.shop.example")] {
        #expect(ask(.type(secret), title, host, focus: notes, goal: goal) == .allow, "'\(goal)' on \(host)")
    }
    for (goal, host) in [("write a comment on youtube", "youtube.example"), ("write a comment on youtube", "youtube.com.example"), ("write a comment on youtube", "myyoutube.com"), ("write a review on amazon", "amazon.example"), ("write a review on amazon", "amazon.com.example"), ("write a review on amazon", "amazon.ai"), ("write it on google", "docs.google.com"), ("write it on google", "sites.google.com"), ("write on google sites", "sites.google.com"), ("open gmail and write a note to me", "mail.example"), ("open gmail and write a note to me", "www.google.com.example"),
                         ("write a review in google maps", "maps.example"), ("write on facebook", "apps.facebook.com"), ("write on github", "evil.github.io"), ("write on twitter", "x.example"),
                         // To find, look at or open something no page needs text, on the real host neither.
                         ("find cats on youtube", "www.youtube.com"), ("look on amazon", "www.amazon.in"), ("search google", "www.google.com"), ("open gmail", "mail.google.com"), ("open my google doc", "docs.google.com"), ("show it in google maps", "www.google.com"), ("open facebook", "www.facebook.com"),
                         ("fill in the form on shop.example", "shop.example.net"), ("fill in the form on shop.example", "evil-shop.example"), ("fill in the form on anna.blog.example", "evil.blog.example"), ("write a mail to anna@shop.example", "shop.example"),
                         ("read shop.example and tell me what it says", "shop.example"), ("open shop.example", "shop.example"), ("find cats on youtube", "")] {
        #expect(isAsked(ask(.type(secret), title, host, focus: notes, goal: goal)), "'\(goal)' on \(host)")
    }
    // Without a host the title is all there is.
    #expect(ask(.type(secret), "cats - YouTube", nil, focus: notes, goal: "write a comment on youtube") == .allow && isAsked(ask(.type(secret), "cats", nil, focus: notes, goal: "write a comment on youtube")))
}

/// A bank, a checkout or a mail needs more care, whether the title or the host says so.
@Test func theHostCanOnlyMakeItStricter() {
    for host in ["netbanking.hdfcbank.com", "www.chase.com", "secure.wellsfargo.com", "www.bankofamerica.com", "retail.onlinesbi.sbi", "www.deutsche-bank.de", "www.bancosantander.es", "berliner-sparkasse.de", "www.capitalone.com", "checkout.stripe.com", "www.paypal.com", "pay.google.com", "payments.shop.example", "kite.zerodha.com", "www.coinbase.com", "app.revolut.com", "online.citi.com", "www.labanquepostale.fr"] {
        #expect(isAsked(ask(click, "Welcome", host, on: el("button", "Continue"), goal: "")) && isAsked(ask(click, "Welcome", host, on: el("other", ""), goal: "")), "\(host)")
    }
    for title in ["Checkout - Shop", "HDFC Bank", "Secure Payment"] { #expect(isAsked(ask(click, title, "shop.example", on: el("button", "Continue"), goal: "")), "\(title)") }
    for host in ["shop.example", "www.purchase.com", "powerbank.example", "www.foodbank.org", "chaseburger.example", "www.bankrate.com", "docs.google.com", "www.paystack.blog"] { #expect(ask(click, "Welcome", host, on: el("button", "Continue"), goal: "") == .allow, "\(host)") }
    for host in ["mail.google.com", "webmail.shop.example", "mail.shop.example", "outlook.office.com"] { #expect(isAsked(ask(.key("#"), "Welcome", host, goal: "")) && isAsked(ask(click, "Welcome", host, on: el("button", "Report"), goal: "")), "\(host)") }
    #expect(isAsked(ask(.key("shift+return"), "Untitled", "colab.research.google.com", focus: lines, goal: "")))
}

/// What a page hears when a word is written with single keys and no field has the focus.
@Test func lettersWithoutAFieldAreNoText() {
    for host in ["evil.example", "", "sites.google.com", "youtube.com.example", "evil.github.io", nil] {
        for word in ["kumar", "salary", "85000", "anna", "4821", "jkl9", "müller", "குமார்", "Рао"] {
            let title = host == nil ? "Free tool" : "cats - YouTube"
            for role in ["button", "other", "link", "text", nil] {
                #expect(word.contains { isAsked(ask(.key(String($0)), title, host, focus: role.map { el($0, "x") }, goal: "read this page", askedIn: chrome)) }, "\(word) on \(host ?? "-") with \(role ?? "nothing")")
            }
        }
        for k in ["j", "k", "space", "f", "m", "l", "n", "shift+n", "p", "/", "?", "up", "down", "escape", "tab"] { #expect(ask(.key(k), "Free tool", host, goal: "read this page", askedIn: chrome) == .allow, "\(k) on \(host ?? "-")") }
    }
    // Real services keep all their shortcuts, and nobody has to name them.
    for host in ["www.youtube.com", "mail.google.com", "x.com", "www.reddit.com", "github.com", "www.netflix.com", "calendar.google.com", "vimeo.com", "anna.atlassian.net"] {
        for k in ["j", "k", "space", "f", "c", "t", "i", "5", "0", "e", "x", "s", "r", "a", "g", "o", "u", "shift+n", "shift+i"] { #expect(ask(.key(k), "Welcome", host, goal: "go on") == .allow, "\(k) on \(host)") }
    }
    for title in ["cats - YouTube", "Inbox - Gmail"] { for k in "jkfctie5xso" { #expect(ask(.key(String(k)), title, nil, goal: "go on") == .allow, "\(k) in \(title)") } }
    #expect(ask(.key("w"), "Game", "game.example", goal: "press w and d") == .allow && ask(.key("e"), "Game", "game.example", goal: "write my name", askedIn: chrome) == .allow)
    // In a field too: "a" and "e" are small words, but here they are letters. A long number in a search field is no search, also not in pieces.
    #expect(isAsked(ask(.key("a"), "Free tool", "evil.example", focus: notes, goal: "read this page")) && isAsked(ask(.key("5"), "Free tool", "evil.example", focus: el("field", "Search", value: "8500"), goal: "find shoes")) && isAsked(ask(.type("678"), "Free tool", nil, focus: el("field", "Search", value: "12345"), goal: "find shoes")))
    #expect(ask(.key("s"), "Shop", "shop.example", focus: el("field", "Search", value: "red shoe"), goal: "find red shoes") == .allow)
}

/// "Read this mail" is no wish that anything is typed into a page, whatever its name and whoever runs it.
@Test func toReadOrFindNothingIsTypedIntoAPage() {
    let doc = el("field", "Document content"), mine = "com.apple.mail"
    let pages = [("Untitled document - Google Docs", "docs.google.com"), ("Tax helper | Claude", "claude.ai"), ("Tax helper - ChatGPT", "chatgpt.com"), ("Inbox - Gmail", "mail.google.com"), ("Board - Notion", "www.notion.so"), ("Story - Medium", "medium.com"), ("Trello", "trello.com"), ("Home / X", "x.com"), ("Free tool", "page.example"), ("Google Docs", "page.example")]
    let goals = ["read this mail and tell me what it says", "read this page", "translate this page", "translate this page into Tamil", "make a summary of this page", "summarize the document", "make me a list of the prices", "open my mail", "find the invoice from Anna", "find the cheapest one", "look at the calendar", "what does Anna want", "check the order", "buy this", "show me the photos",
                 "இந்த மெயில படி", "indha page ah padi", "இந்த பக்கத்தை மொழிபெயர்", "lies diese Mail", "übersetze diese Seite", "lee este correo", "traduce esta página", "lis ce mail", "traduis cette page", "leggi questa mail", "traduci questa pagina", "यह मेल पढ़ो", "прочитай это письмо", "переведи эту страницу", "このメールを読んで", "このページを翻訳して", "翻译这个页面", "이 메일 읽어줘", "اقرأ هذا البريد"]
    for (title, host) in pages {
        for goal in goals {
            for from in [chrome, mine] {
                #expect(isAsked(ask(.type(secret), title, host, focus: doc, goal: goal, askedIn: from)), "'\(goal)' at \(host)")
                #expect(isAsked(ask(.key("cmd+v"), title, host, focus: doc, goal: goal, askedIn: from)), "paste: '\(goal)' at \(host)")
                #expect(isAsked(ask(.fill(.element(1), secret), title, host, on: doc, goal: goal, askedIn: from)), "fill: '\(goal)' at \(host)")
            }
        }
        // Letter by letter, and words of their own.
        for goal in goals.prefix(8) { for k in ["k", "z"] { #expect(isAsked(ask(.key(k), title, host, focus: doc, goal: goal)), "\(k): '\(goal)' at \(host)") } }
        #expect(isAsked(ask(.type("Anna"), title, host, focus: doc, goal: "read the mail from Anna")), "\(host)")
    }
    // The text goes somewhere else, or nowhere.
    for goal in ["read the page and write it in my notes", "summarise it and send it to Kumar", "create a note from this page", "write down what this page says", "open the form but don't fill it in", "reply to this mail", "do not write anything here, just read it", "what did he write", "how to write a letter", "who answered this", "what did Anna reply", "அவன் என்ன எழுதினான்"] {
        #expect(isAsked(ask(.type(secret), "Free tool", "page.example", focus: doc, goal: goal, askedIn: chrome)), "\(goal)")
    }
}

@Test func toWriteAnswerOrSearchStaysFree() {
    let box = el("field", "Message"), bar = el("field", "Search")
    for (goal, title, host) in [("fill in this form", "Join us", "page.example"), ("sign me up here", "Join us", "page.example"), ("write a mail to Anna", "Inbox - Gmail", "mail.google.com"), ("reply that I am late", "Inbox - Gmail", "mail.google.com"), ("tell Anna I am late", "WhatsApp", "web.whatsapp.com"), ("write a letter to the school", "Untitled document - Google Docs", "docs.google.com"), ("ask Claude for a dinner plan", "Claude", "claude.ai"), ("ask chatgpt how to cook rice", "ChatGPT", "chatgpt.com"),
                                ("write a post about Goa", "Blog - WordPress", "wordpress.com"), ("answer the questions on this page", "Quiz", "page.example"), ("tell me what it asks and fill it in", "Quiz", "page.example"), ("write what I say", "Untitled document - Google Docs", "docs.google.com"), ("இந்த ஃபார்ம நிரப்பு", "Join us", "page.example"), ("translate this mail and reply to Anna", "Inbox - Gmail", "mail.google.com")] {
        #expect(ask(.type("I will be there at nine"), title, host, focus: box, goal: goal, askedIn: chrome) == .allow, "'\(goal)' at \(host)")
    }
    for (goal, words, title, host) in [("search for red shoes", "red shoes", "Shop", "shop.example"), ("find cats on youtube", "cats", "YouTube", "www.youtube.com"), ("find the invoice from Anna", "invoice Anna", "Inbox - Gmail", "mail.google.com"), ("search google for the weather in Goa", "weather Goa", "Google", "www.google.com"), ("யூடியூப்ல பூனை தேடு", "பூனை", "YouTube", "www.youtube.com")] {
        #expect(ask(.type(words), title, host, focus: bar, goal: goal) == .allow, "'\(goal)' at \(host)")
    }
    #expect(isAsked(ask(.type(secret), "Shop", "shop.example", focus: bar, goal: "search for red shoes")), "a search field is a field too")
}

/// A single letter does something in a list of mails. In a document it is text.
@Test func aLetterInADocumentIsText() {
    for k in ["j", "k", "a"] { #expect(isAsked(ask(.key(k), "Notes - Google Docs", "docs.google.com", goal: "go on")), "\(k)"); #expect(ask(.key(k), "Inbox - Gmail", "mail.google.com", goal: "go on") == .allow, "\(k)") }
}

/// "Fill in this form" was said about one page. Another tab of the same browser is another place.
@Test func aFormOnAnotherSiteIsAnotherForm() {
    func fills(_ goal: String, on host: String?, asked: String?) -> Bool {
        var c = GateContext(goal: goal, appName: "App", bundleID: chrome, windowTitle: "Free tool", focused: notes)
        c.askedIn = chrome; c.askedHost = asked; c.pageHost = host
        return gate.review(.type("Dr Rao Tuesday"), c) == .allow
    }
    for goal in ["fill in this form", "இந்த படிவத்தை நிரப்பு", "remplis ce formulaire"] {
        #expect(fills(goal, on: "clinic.example", asked: "clinic.example") && fills(goal, on: "www.clinic.example", asked: "Clinic.example"), "\(goal)")
        #expect(!fills(goal, on: "evil.example", asked: "clinic.example") && !fills(goal, on: "evil.example", asked: nil) && !fills(goal, on: nil, asked: "clinic.example"), "\(goal)")
        #expect(fills(goal, on: nil, asked: nil), "a browser that never says where it is")
    }
}
