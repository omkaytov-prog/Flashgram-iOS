import Foundation
import TelegramCore
func flashgramMovedOrder(_ order: [String], id: String, to target: String, isDown: Bool) -> [String] {
    var order = order
    guard let index = order.firstIndex(of: id) else {
        return order
    }
    order.remove(at: index)
    if let targetIndex = order.firstIndex(of: target) {
        order.insert(id, at: isDown ? targetIndex + 1 : targetIndex)
    } else {
        order.insert(id, at: isDown ? order.count : 0)
    }
    return order
}
func flashgramParsePrice(_ text: String, rate: Double?) -> (nanoGram: Int64, usdCents: Int64)? {
    var nanoGram: Int64?
    var usdCents: Int64?
    let limit: Int64 = 1_000_000_000
    let words = flashgramWords(text.lowercased().replacingOccurrences(of: ",", with: "."))
    var index = 0
    while index < words.count {
        guard let amount = flashgramParseGram(words[index]) else {
            return nil
        }
        let unit = index + 1 < words.count ? words[index + 1] : "ton"
        switch unit {
        case "ton", "gram", "грам", "тон":
            guard nanoGram == nil else {
                return nil
            }
            guard amount <= limit * 1_000_000_000 else {
                return nil
            }
            nanoGram = amount
        case "usdt", "usd", "$":
            guard usdCents == nil else {
                return nil
            }
            guard amount <= limit * 1_000_000_000 else {
                return nil
            }
            usdCents = amount / 10_000_000
        default:
            return nil
        }
        index += 2
    }
    if let nanoGram, let usdCents {
        return (nanoGram: nanoGram, usdCents: usdCents)
    }
    guard let rate, rate > 0.0 else {
        return nil
    }
    if let nanoGram {
        let value = Double(nanoGram) / 10_000_000.0 * rate
        return value <= Double(limit * 100) ? (nanoGram: nanoGram, usdCents: Int64(value)) : nil
    } else if let usdCents {
        let value = Double(usdCents) * 10_000_000.0 / rate
        return value <= Double(limit * 1_000_000_000) ? (nanoGram: Int64(value), usdCents: usdCents) : nil
    }
    return nil
}
func flashgramParseUsernames(_ text: String) -> (usernames: [String], problem: String?) {
    var usernames: [String] = []
    for word in flashgramWords(text) {
        let username = flashgramCleanUsername(word)
        if username.isEmpty {
            continue
        }
        guard username.count <= 32, username.range(of: "^[A-Za-z][A-Za-z0-9_]*$", options: .regularExpression) != nil else {
            return (usernames: [], problem: "Проверь юзернейм @\(username): можно латинские буквы, цифры и _.")
        }
        if !usernames.contains(where: { $0.lowercased() == username.lowercased() }) {
            usernames.append(username)
        }
    }
    if usernames.count > 100 {
        return (usernames: [], problem: "Можно добавить до 100 юзернеймов.")
    }
    return (usernames: usernames, problem: nil)
}
func flashgramParsePostId(_ text: String) -> Int32? {
    var value = text
    if let end = value.firstIndex(of: "?") {
        value = String(value[..<end])
    }
    let last = value.components(separatedBy: "/").last(where: { !$0.isEmpty }) ?? ""
    guard let id = Int32(last), id > 0 else {
        return nil
    }
    return id
}
func flashgramPostChannelName(_ text: String) -> String? {
    guard let range = text.range(of: "t.me/") else {
        return nil
    }
    let parts = text[range.upperBound...].components(separatedBy: "/").filter { !$0.isEmpty && $0 != "s" }
    return parts.count >= 2 && parts[0] != "c" ? parts[0] : nil
}
