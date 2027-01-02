import Foundation

// Flashgram: the access to the app. The owner's bot signs who may use it and until when; the app only reads that.

/// Signed by the bot: "FG1.<account>.<kind>.<until>.<issued>.<device>.<signature>".
public struct FlashgramLicense: Equatable {
    /// How long the app works without an answer from the bot.
    public static let offlineTime: Int64 = 14 * 24 * 60 * 60
    private static let refreshTime: Int64 = 6 * 60 * 60

    public let accountId: Int64
    public let kind: String
    /// 0 is forever.
    public let until: Int64
    public let issued: Int64
    public let device: String

    /// nil for a text that the bot did not sign.
    public init?(_ text: String, isSigned: (_ text: Data, _ signature: Data) -> Bool) {
        let parts = text.components(separatedBy: ".")
        guard parts.count == 7, parts[0] == "FG1", let accountId = Int64(parts[1]), let until = Int64(parts[3]), let issued = Int64(parts[4]), until >= 0, issued > 0 else {
            return nil
        }
        var encoded = parts[6].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while encoded.count % 4 != 0 {
            encoded += "="
        }
        guard let signature = Data(base64Encoded: encoded), isSigned(Data(parts[0 ..< 6].joined(separator: ".").utf8), signature) else {
            return nil
        }
        self.accountId = accountId
        self.kind = parts[2]
        self.until = until
        self.issued = issued
        self.device = parts[5]
    }

    /// A clock set back does not help: the time is never earlier than the signature.
    public func isValid(at time: Int64, accountId: Int64, device: String) -> Bool {
        let time = max(time, self.issued)
        return self.accountId == accountId && self.device == device && (self.until == 0 || time < self.until) && time < self.issued + FlashgramLicense.offlineTime
    }

    public func needsRefresh(at time: Int64) -> Bool {
        return time >= self.issued + FlashgramLicense.refreshTime
    }

    public var title: String {
        switch self.kind {
        case "trial":
            return "Пробный период"
        case "offer":
            return "Подарок"
        case "owner":
            return "Доступ владельца"
        default:
            return "Подписка"
        }
    }

    public var subtitle: String {
        guard self.until != 0 else {
            return "навсегда"
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "d MMMM yyyy, HH:mm"
        return "до \(formatter.string(from: Date(timeIntervalSince1970: TimeInterval(self.until))))"
    }
}

/// What the bot answers.
public struct FlashgramAccessReply: Decodable, Equatable {
    public let r: String
    public let license: String?
    public let trial: Int?
    public let offer: Int?
    public let review: Bool?
    public let error: String?

    public init?(_ text: String) {
        guard let reply = try? JSONDecoder().decode(FlashgramAccessReply.self, from: Data(text.utf8)) else {
            return nil
        }
        self = reply
    }

    public var title: String {
        switch self.r {
        case "expired":
            return "Доступ закончился"
        case "blocked":
            return "Доступ закрыт"
        case "devices", "moves":
            return "Слишком много устройств"
        default:
            return "Активируйте код"
        }
    }

    public var text: String {
        switch self.r {
        case "expired":
            return "Введите новый код, чтобы продолжить. Ваши чаты на месте."
        case "blocked":
            return "Владелец закрыл доступ этому аккаунту. Напишите ему, если это ошибка."
        case "devices":
            return "Доступ уже работает на двух устройствах. Его можно перенести сюда, тогда самое старое отключится."
        case "moves":
            return "В этом месяце доступ переносили слишком часто. Напишите владельцу."
        default:
            return self.review == true ? "Заявка на пробный период отправлена владельцу. Экран откроется сам, когда он ответит." : "Введите код, который вы получили у владельца Flashgram."
        }
    }

    public var errorText: String? {
        switch self.error {
        case "code":
            return "Такого кода нет. Проверьте, нет ли опечатки."
        case "used":
            return "Этот код уже использован или отозван."
        case "wait":
            return "Слишком много попыток. Попробуйте через час."
        case "trial":
            return "Пробный период уже был на этом аккаунте или устройстве."
        case "offer":
            return "Подарок уже получен или закончился."
        default:
            return nil
        }
    }
}

public let flashgramAccessCodeLength: Int = 12

/// The letters and digits of a code; anything else in the text is skipped.
public func flashgramCleanAccessCode(_ text: String) -> String {
    return String(text.uppercased().filter { "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ".contains($0) }.prefix(flashgramAccessCodeLength))
}

/// "ABCDEFGHJKMN" as "ABCD-EFGH-JKMN".
public func flashgramAccessCodeText(_ code: String) -> String {
    var result = ""
    for (index, character) in code.enumerated() {
        if index != 0 && index % 4 == 0 {
            result += "-"
        }
        result.append(character)
    }
    return result
}
