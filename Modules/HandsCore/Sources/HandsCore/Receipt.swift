import Foundation

/// What a finished task took, in a few quiet words: "4.2 s · $0.0002", or "0.4 s · from memory".
public enum Receipt {
    /// - Parameter usd: 0 when nothing was paid, or when nobody told the price. Then it says nothing about money.
    /// - Parameter fromMemory: a remembered task that no model worked on.
    public static func words(seconds: Double, usd: Double, fromMemory: Bool = false) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "" }
        return [time(seconds), money(usd) ?? (fromMemory ? "from memory" : nil)].compactMap { $0 }.joined(separator: " · ")
    }

    private static func time(_ s: Double) -> String {
        if s < 9.95 { return String(format: "%.1f s", max(s, 0.1)) }
        let all = Int(s.rounded())
        return all < 60 ? "\(all) s" : "\(all / 60) min" + (all % 60 == 0 ? "" : " \(all % 60) s")
    }

    private static func money(_ usd: Double) -> String? {
        guard usd.isFinite, usd > 0 else { return nil }
        if usd < 0.00005 { return "under $0.0001" }
        return "$" + String(format: usd < 0.00095 ? "%.4f" : usd < 0.0095 ? "%.3f" : "%.2f", usd)
    }
}
