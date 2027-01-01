import Foundation
func flashgramCleanUsername(_ text: String) -> String {
    var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if let range = value.range(of: "t.me/") {
        value = String(value[range.upperBound...])
    }
    return value.replacingOccurrences(of: "@", with: "")
}

/// The words of a text, whatever separates them.
func flashgramWords(_ text: String) -> [String] {
    return text.components(separatedBy: CharacterSet(charactersIn: " ,;\n\t")).filter { !$0.isEmpty }
}

private func flashgramDateFormatter(_ format: String) -> DateFormatter {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = format
    formatter.isLenient = false
    return formatter
}

func flashgramNow() -> Int32 {
    return Int32(Date().timeIntervalSince1970)
}

func flashgramDateText(_ date: Int32) -> String {
    return flashgramDateFormatter("dd.MM.yyyy HH:mm").string(from: Date(timeIntervalSince1970: Double(date)))
}

/// A number of seconds from "30", "30с", "10м", "2ч" or "1д".
func flashgramParseInterval(_ text: String) -> Int32? {
    var digits = text.lowercased().replacingOccurrences(of: " ", with: "")
    var unit: Int64 = 1
    if let last = digits.last {
        switch last {
        case "с", "s":
            digits.removeLast()
        case "м", "m":
            unit = 60
            digits.removeLast()
        case "ч", "h":
            unit = 60 * 60
            digits.removeLast()
        case "д", "d":
            unit = 24 * 60 * 60
            digits.removeLast()
        default:
            break
        }
    }
    guard let value = Int64(digits), value >= 0, value <= 1_000_000, value * unit <= 366 * 24 * 60 * 60 else {
        return nil
    }
    return Int32(value * unit)
}

/// "31.12.2026 18:30", with or without seconds, or a delay from now such as "+10м".
func flashgramParseDate(_ text: String) -> Int32? {
    if text.hasPrefix("+") {
        return flashgramParseInterval(String(text.dropFirst())).flatMap { flashgramNow() + $0 }
    }
    for format in ["dd.MM.yyyy HH:mm:ss", "dd.MM.yyyy HH:mm", "dd.MM.yyyy"] {
        if let date = flashgramDateFormatter(format).date(from: text) {
            let value = date.timeIntervalSince1970
            if value > 0.0 && value < Double(Int32.max) {
                return Int32(value)
            }
        }
    }
    return nil
}

let flashgramDateHint = "Например 31.12.2026 18:30, или +10м, +2ч, +1д от этого момента."

private let flashgramNanoPerGram: Int64 = 1_000_000_000

/// "1,5" or "1.5" GRAM as nanotons, up to nine decimals; nil when it is not such a number.
func flashgramParseGram(_ text: String) -> Int64? {
    let parts = text.replacingOccurrences(of: ",", with: ".").components(separatedBy: ".")
    guard parts.count <= 2, let whole = Int64(parts[0]), whole >= 0, whole <= 1_000_000_000 else {
        return nil
    }
    var fraction: Int64 = 0
    if parts.count == 2 {
        let digits = parts[1]
        guard !digits.isEmpty, digits.count <= 9, digits.allSatisfy({ "0123456789".contains($0) }), let value = Int64(digits + String(repeating: "0", count: 9 - digits.count)) else {
            return nil
        }
        fraction = value
    }
    return whole * flashgramNanoPerGram + fraction
}

func flashgramGramText(_ nano: Int64) -> String {
    let magnitude = abs(nano)
    let whole = magnitude / flashgramNanoPerGram
    var fraction = String(magnitude % flashgramNanoPerGram)
    fraction = String(repeating: "0", count: 9 - fraction.count) + fraction
    while fraction.hasSuffix("0") {
        fraction.removeLast()
    }
    return (nano < 0 ? "-" : "") + (fraction.isEmpty ? "\(whole)" : "\(whole),\(fraction)")
}
