import Foundation

/// A formula works as soon as it stands in its cell. Most only count. Some load a link, and can carry the other cells along in it.
enum Formula {
    static func isOne(_ text: String) -> Bool { text.drop(while: \.isWhitespace).first == "=" }
    /// Tables also calculate what begins with one of these.
    private static func maybeOne(_ text: String) -> Bool { text.drop(while: \.isWhitespace).first.map { "+-@".contains($0) } ?? false }

    /// Every line and every step to the next cell can begin one. "＝" works like "=".
    static func reachesOut(_ text: String) -> Bool {
        text.folding(options: .widthInsensitive, locale: nil).split { $0.isNewline || $0 == "\t" }.contains { reaches(String($0)) }
    }
    /// Surely one, also where nobody knows if this is a table: "- read it (see page 3)" is a line of a letter.
    static func isSurely(_ text: String) -> Bool {
        text.folding(options: .widthInsensitive, locale: nil).split { $0.isNewline || $0 == "\t" }.contains { isOne(String($0)) || isPlain($0.lowercased()) }
    }
    private static func isPlain(_ t: String) -> Bool {
        t.range(of: #"\b((importdata|importxml|importhtml|importfeed|importrange|hyperlink|webservice|filterxml|encodeurl|googlefinance|googletranslate|stockhistory|query\.web|register\.id|rtd|dde)\s*|image)\("#, options: .regularExpression) != nil
    }

    /// A link, another program, or a function that is not known here to stay in the table.
    private static func reaches(_ text: String) -> Bool {
        let t = text.lowercased(), calls = names(in: t, spaced: isOne(text) || maybeOne(text))
        // No sentence has these before a bracket, so the "=" may come from anywhere.
        if isPlain(t) { return true }
        // "=cmd|' /C calc'!A0" starts a program, and a table on "\\\\server" is another computer.
        if maybeOne(text) || isOne(text), t.contains("\\\\") || t.range(of: #"\w\s*\|[^|]*!"#, options: .regularExpression) != nil { return true }
        let hasLink = ["://", "www.", "|", "mailto:"].contains(where: t.contains)
        if maybeOne(text) { return (hasLink && !calls.isEmpty) || !calls.isDisjoint(with: reaching) || (t.contains("&") && !calls.isSubset(of: counting)) }
        // The rest of one, typed after its beginning.
        guard isOne(text) else { return hasLink && !calls.isEmpty }
        return hasLink || !calls.isSubset(of: counting)
    }

    /// The whole cell, when a formula is typed in pieces.
    /// - Parameter before: what stands in it already.
    static func reachesOut(_ text: String, after before: String) -> Bool {
        reachesOut(text) || ((isOne(before) || maybeOne(before)) && reachesOut(before + text))
    }

    /// Only places in the table, plain functions and small numbers. No word and no long number of anybody fits in.
    static func onlyCounts(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isOne(t), t.count <= 200, !reachesOut(t), t.range(of: #"^=[A-Za-z0-9_.:$!(),;+*/^<>=% -]+$"#, options: .regularExpression) != nil else { return false }
        let calls = names(in: t.lowercased(), spaced: true)
        let place = #"^(\$?[A-Za-z]{1,2}\$?[0-9]{1,5}|\$?[A-Z]{1,2}|Sheet[0-9]{1,2})$"#
        let parts = t.split { !($0.isLetter || $0.isNumber || $0 == "." || $0 == "$" || $0 == "_") }.map(String.init)
        let others = parts.filter { !calls.contains($0.lowercased()) && $0.range(of: place, options: .regularExpression) == nil && !["true", "false"].contains($0.lowercased()) }
        return others.count < parts.count && others.allSatisfy { $0.allSatisfy { $0.isNumber || $0 == "." } } && others.joined().filter(\.isNumber).count <= 4
    }

    /// The words right before a bracket.
    /// - Parameter spaced: a space may stand between them.
    private static func names(in t: String, spaced: Bool) -> Set<String> {
        // A sheet can have a quotation mark in its name: 'x"'!A1.
        names(in: t, spaced: spaced, quoted: false).union(t.contains("'") ? names(in: t, spaced: spaced, quoted: true) : [])
    }
    private static func names(in t: String, spaced: Bool, quoted: Bool) -> Set<String> {
        var out: Set<String> = [], word = "", isText = false, isOver = false, isName = false
        for c in t {
            if quoted, c == "'", !isText { isName.toggle() }
            if c == "\"", !isName { isText.toggle(); word = "" }
            if isText { continue }
            if c == "(" { if !word.isEmpty { out.insert(word) }; word = "" }
            else if c.isLetter || c.isNumber || c == "." || c == "_" { if isOver { word = "" }; word.append(c) }
            else if !(spaced && c.isWhitespace) { word = "" }
            isOver = c.isWhitespace
        }
        return out
    }

    private static let reaching: Set<String> = ["importdata", "importxml", "importhtml", "importfeed", "importrange", "image", "hyperlink", "webservice", "filterxml", "encodeurl", "googlefinance", "googletranslate", "stockhistory", "ai", "gemini", "copilot", "call", "register", "register.id", "exec", "rtd", "dde", "query.web"]

    private static let counting = Set("""
        sum sumif sumifs sumproduct sumsq average averagea averageif averageifs min mina minifs max maxa maxifs count counta countif countifs countblank countunique median mode stdev stdevp stdev.s stdev.p var varp var.s var.p product quotient \
        round roundup rounddown mround int trunc abs sign mod power sqrt exp ln log log10 pi ceiling floor even odd gcd lcm fact rand randbetween sin cos tan asin acos atan atan2 radians degrees \
        if ifs iferror ifna and or not xor switch choose true false isblank isnumber istext iserror isna islogical n na \
        vlookup hlookup xlookup lookup index match xmatch offset row rows column columns address indirect transpose filter sort sortn unique query arrayformula sequence flatten tocol torow let lambda map reduce byrow bycol scan makearray \
        left right mid len lower upper proper trim clean concat concatenate join textjoin split substitute replace find search text value to_text to_date to_dollars dollar fixed rept exact char code unichar regexextract regexmatch regexreplace \
        date datevalue datedif day days days360 month year today now time timevalue hour minute second weekday weeknum isoweeknum workday networkdays edate eomonth yearfrac \
        pmt ipmt ppmt pv fv rate nper npv irr xnpv xirr sln db rank rank.eq rank.avg large small percentile percentile.inc quartile quartile.inc percentrank frequency correl slope intercept forecast trend growth subtotal aggregate sparkline convert roman \
        summe summewenn mittelwert anzahl anzahl2 zählenwenn wenn wennfehler runden heute sverweis und oder somme somme.si moyenne nb nb.si nbval si arrondi aujourdhui recherchev et ou suma sumar.si promedio contar contar.si redondear hoy buscarv y o \
        soma somase média cont.se cont.num se arred hoje procv somma somma.se media conta.se conta.numeri arrotonda oggi cerca.vert som som.als gemiddelde aantal als afronden vandaag vert.zoeken сумм суммесли срзнач счёт счёт.если если округл впр сегодня suma.jeżeli średnia jeżeli zaokr topla ortalama eğer yuvarla bugün
        """.split(whereSeparator: \.isWhitespace).map(String.init))
}
