import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import HandsCore

// Written before the rules. Change an expectation only with a reason next to it.

struct ReflexCase {
    var text: String
    var expected: ReflexResult
    var final = true
    var map: ScreenMap? = nil
}

let testApps = ["Safari", "Google Chrome", "Finder", "Mail", "Messages", "Notes", "Music", "WhatsApp", "Slack",
                "Terminal", "Calendar", "Photos", "System Settings", "Spotify", "Visual Studio Code", "Xcode",
                "Preview", "Calculator", "Zoom", "Microsoft Word", "Telegram"]
let testAliases = ["vs code": "Visual Studio Code", "settings": "System Settings", "கோப்பு": "Finder"]

private func el(_ id: Int, _ label: String, _ role: String = "button", enabled: Bool = true) -> UIElement {
    UIElement(id: id, role: role, label: label, frame: CGRect(x: 0, y: CGFloat(id * 20), width: 80, height: 18), enabled: enabled)
}

let testMap = ScreenMap(seq: 1, time: 0, appName: "Safari", bundleID: "com.apple.Safari", pid: 1, windowTitle: "Home",
                        windowFrame: CGRect(x: 0, y: 0, width: 800, height: 600),
                        elements: [el(1, "Downloads"), el(2, "Sign In", "link"), el(3, "Next"), el(4, "Next"),
                                   el(5, "Send"), el(6, "Delete"), el(7, "History", "tab"), el(8, "Refresh", enabled: false),
                                   el(9, "Search", "field"), el(10, "Close"), el(11, "New Folder…"), el(12, "Pay now"),
                                   el(13, "Library", "row")],
                        complete: true, ms: 1)

private func c(_ t: String, _ w: ControlWord) -> ReflexCase { ReflexCase(text: t, expected: .control(w)) }
private func n(_ t: String, final: Bool = true, map: ScreenMap? = nil) -> ReflexCase { ReflexCase(text: t, expected: .none, final: final, map: map) }
private func a(_ t: String, _ x: Action, map: ScreenMap? = nil) -> ReflexCase { ReflexCase(text: t, expected: .act([x]), map: map) }
private func open(_ t: String, _ app: String) -> ReflexCase { a(t, .openApp(app)) }
private func key(_ t: String, _ k: String) -> ReflexCase { a(t, .key(k)) }
private func scroll(_ t: String, _ d: ScrollDirection, _ amount: Int = 5) -> ReflexCase { a(t, .scroll(d, amount: amount, at: nil)) }
private func prep(_ t: String, _ x: Action, final: Bool = true) -> ReflexCase { ReflexCase(text: t, expected: .prepare([x]), final: final) }
private func url(_ t: String, _ u: String) -> ReflexCase { a(t, .openURL(u)) }
private func watch(_ t: String, _ label: String) -> ReflexCase { a(t, .watch(WatchRule(trigger: .label(label), response: .click))) }
private func partial(_ t: String, _ r: ReflexResult) -> ReflexCase { ReflexCase(text: t, expected: r, final: false) }

let reflexCases: [ReflexCase] = [
    // stop
    c("stop", .stop), c("Stop.", .stop), c("STOP!", .stop), c("niruthu", .stop), c("nirutthu", .stop), c("Niruthunga", .stop),
    c("நிறுத்து", .stop), c("நிறுத்துங்க", .stop), c("ஸ்டாப்", .stop), c("stop pannu", .stop), c("stop it", .stop),
    c("ஸ்டாப் பண்ணு", .stop), c("please stop", .stop), c("ok stop", .stop), c("stop stop", .stop), c("no no stop", .stop),
    c("wait wait stop", .stop), c("hey stop", .stop), c("konjam niruthu", .stop), c("stop now", .stop), c("stop scrolling", .stop),
    c("scroll niruthu", .stop), c("open safari. stop", .stop), c("ஐயோ நிறுத்து", .stop), c("pothum niruthu", .stop),
    partial("stop", .control(.stop)), partial("niruthu", .control(.stop)), partial("நிறுத்து", .control(.stop)),
    partial("no stop", .control(.stop)),
    n("stop the music"), n("stop the music", final: false), n("bus stop search pannu"), n("bus stop"), n("bus stop", final: false),
    n("type stop"), n("type stop", final: false), n("search for stop"), n("stop watch open pannu"), n("non stop"),
    n("the stop button"), n("don't stop"), n("stop the"),
    c("stop right there", .stop), c("stop right now", .stop),
    c("stop pannu pa", .stop), c("aama da", .yes), c("seri da", .yes),

    // the moment something shows
    watch("press Go the moment it shows", "Go"), watch("Click the Join now button as soon as it appears.", "Join now"),
    watch("when Skip Ad shows up, click it", "Skip Ad"), watch("Go vandhadhum press pannu", "Go"), watch("Join button vandha udane click pannu", "Join"),
    watch("Go வந்ததும் அழுத்து", "Go"), watch("கோ வந்த உடனே கிளிக் பண்ணு", "கோ"),
    n("press Go the moment it shows", final: false), n("press Go when I say so"), n("press it when it shows"), n("don't press Go when it shows"),
    n("press Go when it shows and then close the window"),

    // taken back
    open("open Notes, no, Mail", "Mail"), open("open Notes no Mail", "Mail"), open("Notes open pannu, illa, Mail open pannu", "Mail"),
    open("open Safari, sorry, Notes", "Notes"), n("open Notes, no"), n("open Notes, no, delete everything"), n("open Notes no Mail", final: false),
    n("open Notes, no, don't open Mail"),

    // pause, resume
    c("pause", .pause), c("Pause pannu", .pause), c("பாஸ் பண்ணு", .pause), c("wait", .pause), c("konjam iru", .pause),
    partial("pause", .control(.pause)),
    c("resume", .resume), c("continue", .resume), c("thodaru", .resume), c("தொடரு", .resume), c("resume pannu", .resume),
    c("கண்டினியூ", .resume),
    partial("resume", .none),
    n("pause the video"), n("resume builder open pannu"),
    // yes
    c("yes", .yes), c("Yes.", .yes), c("yeah", .yes), c("yep", .yes), c("aama", .yes), c("aamaa", .yes), c("ஆமா", .yes),
    c("ஆமாம்", .yes), c("ஆம்", .yes), c("seri", .yes), c("sari", .yes), c("சரி", .yes), c("ok", .yes), c("okay", .yes),
    c("ஓகே", .yes), c("yes please", .yes), c("yes do it", .yes), c("seri pannu", .yes),
    n("yes but"), n("aama aana"), n("ஆமா ஆனா"), n("hmm"), n("um"), c("seri seri wait", .pause), n("seri seri"), n("yes no"),
    c("yes wait", .pause), n("ok but not that"), n("sari illa"), n("yesterday"), n("yes send it to him"), n("aama illa"),
    n("yes", final: false), n("aama", final: false), n("maybe"), n("ok google"),
    // no
    c("no", .no), c("No!", .no), c("nope", .no), c("illa", .no), c("illai", .no), c("இல்லை", .no), c("இல்ல", .no),
    c("வேண்டாம்", .no), c("venda", .no), c("vendam", .no), c("vendaam", .no), c("no no", .no), c("நோ", .no), c("cancel", .no),
    n("no problem open it later"), n("no", final: false), n("illa da adhu illa"),
    // remember
    c("Remember that.", .remember), c("remember this", .remember), c("please remember this task", .remember), c("Remember how you did that!", .remember),
    c("forget that", .forget), n("remember that", final: false),
    n("remember that I have a meeting"), n("remember"), n("remember the milk"), n("forget that I said it"), n("forget it"), n("don't remember that"),
    // undo
    c("undo", .undo), c("undo pannu", .undo), c("அன்டூ", .undo), c("அன்டூ பண்ணு", .undo), c("undo that", .undo),

    // open apps
    open("open Safari", "Safari"), open("Safari open pannu", "Safari"), open("Safari-a thira", "Safari"),
    open("சஃபாரி ஓபன் பண்ணு", "Safari"), open("safari opan pannunga", "Safari"), open("Safari-ai open panu", "Safari"),
    open("சஃபாரியைத் திற", "Safari"), open("மெயில் ஆப்பைத் திற", "Mail"), open("மெயில் ஆப் ஓபன் பண்ணு", "Mail"),
    open("safaria open pannu", "Safari"), open("சஃபாரியை திற", "Safari"), open("open பண்ணு safari", "Safari"),
    open("please open safari", "Safari"), open("konjam Safari open pannunga please", "Safari"),
    open("ippo safari open pannu", "Safari"), open("open the Safari app", "Safari"), open("can you open safari", "Safari"),
    open("saffari open pannu", "Safari"), open("launch safari", "Safari"), open("switch to Safari", "Safari"),
    open("safari ku po", "Safari"), open("open chrome", "Google Chrome"), open("Google Chrome open pannu", "Google Chrome"),
    open("குரோம் ஓபன் பண்ணு", "Google Chrome"), open("கூகுள் குரோம் திற", "Google Chrome"), open("finder open pannu", "Finder"),
    open("ஃபைண்டர் ஓபன் பண்ணு", "Finder"), open("open mail", "Mail"), open("மெயில் ஓபன் பண்ணு", "Mail"),
    open("notes open pannu", "Notes"), open("நோட்ஸ் திற", "Notes"), open("open music", "Music"),
    open("மியூசிக் ஓபன் பண்ணு", "Music"), open("வாட்ஸ்அப் ஓபன் பண்ணு", "WhatsApp"), open("whats app open pannu", "WhatsApp"),
    open("watsapp open pannu", "WhatsApp"), open("ஸ்லாக் ஓபன் பண்ணு", "Slack"), open("டெர்மினல் திற", "Terminal"),
    open("calendar open pannu", "Calendar"), open("காலண்டர் ஓபன் பண்ணு", "Calendar"), open("open settings", "System Settings"),
    open("vs code open pannu", "Visual Studio Code"), open("ஸ்பாட்டிஃபை ஓபன் பண்ணு", "Spotify"),
    open("கால்குலேட்டர் திற", "Calculator"), open("ஜூம் ஓபன் பண்ணு", "Zoom"), open("word open pannu", "Microsoft Word"),
    open("டெலிகிராம் ஓபன் பண்ணு", "Telegram"), open("xcode open pannu", "Xcode"),
    open("போட்டோஸ் ஓபன் பண்ணு", "Photos"), open("switch pannu finder", "Finder"), open("messages-a open pannu", "Messages"),
    n("open the door"), n("open sofa"), n("open something"), n("open"), n("safari"), n("open safari?  no dont"),
    n("don't open safari"), n("safari open panna vendam"), n("safari open pannadha"), n("how to open safari"),
    n("open my heart"), n("zzz open pannu"),
    prep("open Safari and search for flights", .openApp("Safari")),
    prep("Safari open pannu apparam youtube search pannu", .openApp("Safari")),
    prep("safari open panni flight search pannu", .openApp("Safari")),
    prep("சஃபாரி ஓபன் பண்ணி பாட்டு தேடு", .openApp("Safari")),
    prep("open mail and send a message to Kumar", .openApp("Mail")),
    prep("open notes then type hello", .openApp("Notes")),
    n("type hello and send"), n("search for flights and book one"),
    partial("open safari", .prepare([.openApp("Safari")])), partial("safari open pannu", .prepare([.openApp("Safari")])),
    partial("open", .none), partial("open saf", .none),
    partial("scroll down", .prepare([.scroll(.down, amount: 5, at: nil)])), partial("copy", .none), partial("new tab", .none),
    partial("open youtube", .none), partial("click Downloads", .none),

    // scroll
    scroll("scroll down", .down), scroll("keela scroll pannu", .down), scroll("scroll keela", .down), scroll("keezha scroll pannu", .down),
    scroll("kila scroll panu", .down), scroll("கீழே ஸ்க்ரோல் பண்ணு", .down), scroll("கீழ ஸ்க்ரோல் பண்ணு", .down),
    scroll("ஸ்க்ரோல் டவுன்", .down), scroll("scroll pannu keela", .down), scroll("keela po", .down), scroll("scroll up", .up),
    scroll("mela scroll pannu", .up), scroll("மேலே ஸ்க்ரோல் பண்ணு", .up), scroll("mela po", .up), scroll("scroll left", .left),
    scroll("scroll right", .right), scroll("valathu pakkam scroll pannu", .right), scroll("scroll down a little", .down, 2),
    scroll("konjam keela scroll pannu", .down), scroll("scroll down a lot", .down, 15), scroll("romba keela po", .down, 15),
    scroll("scroll down 3", .down, 3), scroll("please scroll down", .down),
    n("scroll"), n("keela"), n("down"),
    // Was written as .none; a second clause gives the safe head, as the task says.
    prep("scroll down and click the link", .scroll(.down, amount: 5, at: nil)),

    // keys
    key("page down", "pagedown"), key("page up", "pageup"), key("பேஜ் டவுன்", "pagedown"), key("back", "cmd+["), key("go back", "cmd+["),
    key("back po", "cmd+["), key("pinnadi po", "cmd+["), key("பின்னாடி போ", "cmd+["), key("forward", "cmd+]"), key("go forward", "cmd+]"),
    key("new tab", "cmd+t"), key("new tab open pannu", "cmd+t"), key("puthu tab", "cmd+t"), key("புது டேப் ஓபன் பண்ணு", "cmd+t"),
    key("close tab", "cmd+w"), key("tab close pannu", "cmd+w"), key("டேப் க்ளோஸ் பண்ணு", "cmd+w"), key("close this tab", "cmd+w"),
    key("reload", "cmd+r"), key("refresh pannu", "cmd+r"), key("ரீலோட் பண்ணு", "cmd+r"), key("copy", "cmd+c"), key("copy pannu", "cmd+c"),
    key("காப்பி பண்ணு", "cmd+c"), key("paste", "cmd+v"), key("paste pannu", "cmd+v"), key("பேஸ்ட் பண்ணு", "cmd+v"), key("cut pannu", "cmd+x"),
    key("select all", "cmd+a"), key("ellam select pannu", "cmd+a"), key("redo", "cmd+shift+z"), key("save", "cmd+s"),
    key("save pannu", "cmd+s"), key("சேவ் பண்ணு", "cmd+s"), key("find", "cmd+f"), key("minimise", "cmd+m"), key("minimize pannu", "cmd+m"),
    key("zoom in", "cmd+="), key("zoom out", "cmd+-"), key("ஜூம் இன் பண்ணு", "cmd+="), key("next tab", "ctrl+tab"),
    key("previous tab", "ctrl+shift+tab"), key("aduththa tab", "ctrl+tab"),
    n("close window"), n("close the window"), n("window close pannu"), n("quit safari"), n("safari quit pannu"), n("close safari"),
    n("delete"), n("delete pannu"), n("delete this file"), n("send"), n("send pannu"), n("அனுப்பு"), n("submit"), n("close"),
    n("empty trash"), n("shut down"), n("log out"), n("copy the file to desktop"), n("save it as report"), n("volume up"),

    // websites
    url("open youtube", "https://youtube.com"), url("youtube open pannu", "https://youtube.com"),
    url("யூடியூப் ஓபன் பண்ணு", "https://youtube.com"), url("open gmail", "https://mail.google.com"), url("open google", "https://google.com"),
    url("go to example.com", "https://example.com"), url("open github dot com", "https://github.com"),
    n("open unknownsite"),

    // click
    a("click Downloads", .click(.element(1)), map: testMap), a("Downloads click pannu", .click(.element(1)), map: testMap),
    a("Downloads-a click pannu", .click(.element(1)), map: testMap), a("click on sign in", .click(.element(2)), map: testMap),
    a("press History", .click(.element(7)), map: testMap), a("click new folder", .click(.element(11)), map: testMap),
    a("Library அழுத்து", .click(.element(13)), map: testMap),
    n("click Next", map: testMap), n("click send", map: testMap), n("click delete", map: testMap), n("click refresh", map: testMap),
    n("click close", map: testMap), n("click pay now", map: testMap), n("click banana", map: testMap), n("click Downloads"),
    n("click down", map: testMap),
]
