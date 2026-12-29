// Plays WAV files into the real ears and prints numbers only, never words.
// Usage: ears-bench <list.tsv> <engine> [speed], where each line of the list is: id <tab> wav path <tab> reference text
// Engine: --built-in en-IN | --program path | --service http://localhost:8080/v1 [--model name] [--language en]
// A service that needs a key gets it from HANDS_EARS_KEY.
#if canImport(Speech)
import Foundation
import HandsCore
import HandsEars

func words(_ text: String) -> [String] {
    String(text.precomposedStringWithCanonicalMapping.lowercased().unicodeScalars.map {
        CharacterSet.punctuationCharacters.union(.symbols).contains($0) ? " " : Character($0)
    }).split(separator: " ").map(String.init)
}

func errors(_ a: [String], _ b: [String]) -> Int {
    var row = Array(0...b.count)
    for i in 0..<a.count {
        var diagonal = row[0]
        row[0] = i + 1
        for j in 0..<b.count {
            let next = min(row[j + 1] + 1, row[j] + 1, diagonal + (a[i] == b[j] ? 0 : 1))
            diagonal = row[j + 1]
            row[j + 1] = next
        }
    }
    return row[b.count]
}

func stats(_ values: [Double]) -> String {
    let s = values.sorted()
    guard !s.isEmpty else { return "n=0" }
    return String(format: "median %.0f p90 %.0f n=%d", s[s.count / 2], s[min(s.count - 1, Int(Double(s.count) * 0.9))], s.count)
}

actor Log {
    var events: [(EarEvent, Double)] = []
    func add(_ e: EarEvent) { events.append((e, Mono.now)) }
    func take() -> [(EarEvent, Double)] {
        defer { events = [] }
        return events
    }
}

var plain: [String] = [], options: [String: String] = [:]
var rest = CommandLine.arguments.dropFirst()
while let word = rest.popFirst() {
    if word.hasPrefix("--") { options[word] = rest.popFirst() } else { plain.append(word) }
}
let environment = ProcessInfo.processInfo.environment
var engine: EarsEngine?
if let language = options["--built-in"] {
    engine = .builtIn(language: language)
} else if let base = options["--service"].flatMap(URL.init(string:)) {
    engine = .service(EarsService(base: base, model: options["--model"] ?? "", language: options["--language"], key: { environment["HANDS_EARS_KEY"] }))
} else if let program = options["--program"] ?? environment["HANDS_EARS"] {
    engine = .program(URL(filePath: program))
}
guard let engine, let path = plain.first else {
    print("ears-bench <list.tsv> --built-in en-IN | --program path | --service address [--model name] [--language en]   [speed]")
    exit(1)
}
let list = try String(contentsOfFile: path, encoding: .utf8)
let feed = FileFeed(speed: plain.count > 1 ? Double(plain[1]) ?? 1 : 1)
let ears = LocalEars(feed: feed, engine: engine)
let log = Log()
let stream = ears.events()
Task { for await e in stream { if case .level = e {} else { await log.add(e) } } }
var mark = Mono.now
do { try await ears.start() } catch {
    print(error)
    exit(1)
}
print(String(format: "ready in %.1f s", Mono.now - mark))

var first: [Double] = [], gaps: [Double] = [], finals: [Double] = []
var wrong = 0, total = 0, seen = 0
for line in list.split(separator: "\n") {
    let part = line.split(separator: "\t").map(String.init)
    guard part.count == 3 else { continue }
    mark = Mono.now
    try await feed.play(URL(filePath: part[1]), tail: 2.5)
    try await Task.sleep(for: .seconds(1.5))
    var started = 0.0, last = 0.0, text: [String] = [], mine: [Double] = [], done: [Double] = [], partials = 0, failed = false, at: [String] = []
    for (event, time) in await log.take() {
        switch event {
        case .speechStarted(_, let t):
            started = t
            last = 0
        case .partial:
            partials += 1
            // From the moment speech was detected.
            if last == 0 { first.append((time - started) * 1000) } else { mine.append((time - last) * 1000) }
            last = time
        case .final(let heard):
            done.append((heard.time - heard.speechEnd) * 1000)
            text += words(heard.text)
            at.append(String(format: "%.1f", time - mark))
        case .failed: failed = true
        default: break
        }
    }
    let begun = first.count > seen ? String(format: " first partial ms %.0f", first[seen]) : ""
    seen = first.count
    let reference = words(part[2])
    let e = errors(reference, text)
    wrong += e
    total += reference.count
    gaps += mine
    finals += done
    print(String(format: "%@: utterances %d (at second %@) partials %d final ms %@ word errors %d/%d%@%@", part[0], done.count, at.joined(separator: ","), partials,
                 done.map { String(format: "%.0f", $0) }.joined(separator: ","), e, reference.count, failed ? " FAILED" : "", begun))
}
print("first partial ms: \(stats(first))")
print("partial interval ms: \(stats(gaps))")
print("speech end to final ms: \(stats(finals))")
print(String(format: "word error %.1f%% (%d/%d)", Double(wrong) * 100 / Double(max(total, 1)), wrong, total))
await ears.stop()
#endif
