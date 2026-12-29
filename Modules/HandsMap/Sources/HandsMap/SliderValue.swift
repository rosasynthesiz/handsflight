import Foundation

/// What a spoken number means on a slider. "80" on a 0...1 volume is 80 percent; on a 0...255 one it is 80.
func sliderValue(_ text: String, in range: ClosedRange<Double>) -> Double? {
    var t = text.trimmingCharacters(in: .whitespaces)
    let percent = t.hasSuffix("%")
    if percent { t = t.dropLast().trimmingCharacters(in: .whitespaces) }
    guard let n = Double(t), n.isFinite else { return nil }
    if !percent, range.contains(n) { return n }
    guard (0...100).contains(n) else { return nil }
    return range.lowerBound + (range.upperBound - range.lowerBound) * n / 100
}
