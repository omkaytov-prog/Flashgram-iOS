import Foundation
import UIKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramCore
import LocalizedPeerData

// Flashgram: the parts of a local profile that have screens of their own: collectible usernames and numbers, the
// rating, and the posts of a channel.

private func flashgramUpdateProfile(_ peer: EnginePeer, _ f: @escaping (inout FlashgramLocalProfile) -> Void) {
    flashgramUpdateLocalProfile(peer.id, { profile in
        var profile = profile
        profile.title = peer.compactDisplayTitle
        f(&profile)
        return profile
    })
}

// MARK: - Prices

/// "100 TON", "350 USDT" or both. One of them gives the other by the rate; nil when it is not a price, or when the
/// other sum is needed and there is no rate, or when it is over a billion.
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

func flashgramPriceText(_ collectible: FlashgramCollectible) -> String {
    return "\(flashgramGramText(collectible.nanoGram)) TON · \(collectible.usdCents / 100) USDT"
}

/// The rate Telegram gives; nil until it is loaded, while it stands at exactly one dollar.
private func flashgramGramRate(_ context: AccountContext) -> Double? {
    let rate = StarsSubscriptionConfiguration.with(appConfiguration: context.currentAppConfiguration.with { $0 }).tonUsdRate
    return rate == 1.0 ? nil : rate
}

private func flashgramSetCollectible(_ peer: EnginePeer, name: String, _ collectible: FlashgramCollectible?) {
    flashgramUpdateProfile(peer, { profile in
        let rest = (profile.collectibles ?? []).filter { $0.name != name }
        let updated = rest + [collectible].compactMap { $0 }
        profile.collectibles = updated.isEmpty ? nil : updated
    })
}

/// The rows with the price and the date of a collectible username or number.
func flashgramAddCollectibleRows(context: AccountContext, host: FlashgramMenuHost, rows: FlashgramMenuRows, peer: EnginePeer, name: String) {
    let name = name.lowercased()
    let collectible = flashgramLocalProfile(peer.id)?.collectible(name)
    rows.link("collectiblePrice", "Цена покупки", collectible.flatMap { flashgramPriceText($0) } ?? "не указана", { [weak host] in
        host?.edit("Цена покупки", "Например 100 TON или 350 USDT, вторая сумма посчитается по курсу. Можно указать обе. Пустое поле уберёт цену и дату.", value: collectible.flatMap { "\(flashgramGramText($0.nanoGram)) TON \(flashgramGramText($0.usdCents * 10_000_000)) USDT" } ?? "", placeholder: "100 TON", limit: 60, apply: { text in
            if text.isEmpty {
                flashgramSetCollectible(peer, name: name, nil)
                return nil
            }
            guard let price = flashgramParsePrice(text, rate: flashgramGramRate(context)) else {
                return "Не разобрал цену, или ещё не загрузился курс. Укажи обе суммы, например 100 TON 350 USDT."
            }
            flashgramSetCollectible(peer, name: name, FlashgramCollectible(name: name, nanoGram: price.nanoGram, usdCents: price.usdCents, date: collectible?.date ?? flashgramNow()))
            return nil
        })
    })
    if let collectible {
        rows.link("collectibleDate", "Дата покупки", flashgramDateText(collectible.date), { [weak host] in
            host?.edit("Дата покупки", "Например 31.12.2026 18:30.", value: flashgramDateText(collectible.date), placeholder: "31.12.2026", limit: 32, apply: { text in
                guard let date = flashgramParseDate(text) else {
                    return "Не разобрал дату. Пример: 31.12.2026 18:30."
                }
                var updated = collectible
                updated.date = date
                flashgramSetCollectible(peer, name: name, updated)
                return nil
            })
        })
    }
}

// MARK: - Usernames

/// The usernames in the text, or what is wrong with them.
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

private func flashgramRemoveUsername(_ peer: EnginePeer, _ username: String) {
    flashgramUpdateProfile(peer, { profile in
        profile.usernames.removeAll(where: { $0 == username })
        let rest = (profile.collectibles ?? []).filter { $0.name != username.lowercased() }
        profile.collectibles = rest.isEmpty ? nil : rest
    })
}

private func flashgramUsernameController(context: AccountContext, peer: EnginePeer, username: String) -> ViewController {
    return flashgramMenuController(context: context, title: "@\(username)", rows: { host, rows in
        guard flashgramLocalProfile(peer.id)?.usernames.contains(username) == true else {
            rows.text("gone", "Этого юзернейма больше нет в списке.")
            return
        }
        rows.header("NFT-юзернейм")
        flashgramAddCollectibleRows(context: context, host: host, rows: rows, peer: peer, name: username)
        rows.text("footer", "С ценой нажатие на юзернейм в профиле открывает карточку покупки. Сам юзернейм не регистрируется и не передаётся.")
        rows.header("Действия")
        rows.button("rename", "Изменить юзернейм…", { [weak host] in
            host?.edit("Юзернейм", "Цена и дата сохранятся.", value: username, placeholder: "name", limit: 64, apply: { text in
                let result = flashgramParseUsernames(text)
                guard result.usernames.count == 1, let updated = result.usernames.first else {
                    return result.problem ?? "Введи один юзернейм."
                }
                if updated != username && flashgramLocalProfile(peer.id)?.usernames.contains(where: { $0.lowercased() == updated.lowercased() && $0 != username }) == true {
                    return "Этот юзернейм уже добавлен."
                }
                flashgramUpdateProfile(peer, { profile in
                    profile.usernames = profile.usernames.map { $0 == username ? updated : $0 }
                    profile.collectibles = profile.collectibles?.map { collectible in
                        var collectible = collectible
                        if collectible.name == username.lowercased() {
                            collectible.name = updated.lowercased()
                        }
                        return collectible
                    }
                })
                host?.close()
                return nil
            })
        })
        rows.destructive("remove", "Удалить", { [weak host] in
            flashgramRemoveUsername(peer, username)
            host?.close()
        })
    })
}

func flashgramUsernamesController(context: AccountContext, peer: EnginePeer) -> ViewController {
    return flashgramMenuController(context: context, title: "Юзернеймы", rows: { host, rows in
        let profile = flashgramLocalProfile(peer.id) ?? FlashgramLocalProfile()
        let add: ([String]) -> Int = { usernames in
            let current = flashgramLocalProfile(peer.id)?.usernames ?? []
            let new = usernames.filter { username in !current.contains(where: { $0.lowercased() == username.lowercased() }) }
            if !new.isEmpty {
                flashgramUpdateProfile(peer, { $0.usernames.append(contentsOf: new) })
            }
            return new.count
        }

        rows.header("Добавить")
        rows.button("add", "NFT-юзернейм…", { [weak host] in
            host?.edit("NFT-юзернейм", "Без @. После сохранения можно указать цену и дату. Несколько юзернеймов — через пробел.", value: "", placeholder: "name", limit: 4000, apply: { text in
                let result = flashgramParseUsernames(text)
                if let problem = result.problem {
                    return problem
                }
                guard let first = result.usernames.first else {
                    return "Введи юзернейм."
                }
                guard add(result.usernames) > 0 else {
                    return "Этот юзернейм уже добавлен."
                }
                if result.usernames.count == 1 {
                    host?.push(flashgramUsernameController(context: context, peer: peer, username: first))
                }
                return nil
            })
        })
        rows.button("copy", "Скопировать у другого профиля…", { [weak host] in
            host?.pickPeer("Чьи юзернеймы скопировать") { source in
                let found = [source.addressName].compactMap { $0 } + source.usernames.filter { $0.isActive }.map { $0.username }
                if found.isEmpty {
                    host?.message("У этого профиля нет публичных юзернеймов.")
                    return
                }
                let count = add(found)
                host?.message(count == 0 ? "Все эти юзернеймы уже добавлены." : "Добавлено юзернеймов: \(count).")
            }
        })

        if !profile.usernames.isEmpty {
            rows.header("Список: \(profile.usernames.count)")
            for username in profile.usernames {
                rows.link("username\(username)", "@\(username)", profile.collectible(username).flatMap { flashgramPriceText($0) } ?? "", { [weak host] in
                    host?.push(flashgramUsernameController(context: context, peer: peer, username: username))
                })
            }
            if profile.usernames.count > 1 {
                rows.button("order", "Изменить порядок…", { [weak host] in
                    host?.push(flashgramMenuController(context: context, title: "Порядок юзернеймов", rows: { host, rows in
                        rows.header("Порядок")
                        rows.movable(host, (flashgramLocalProfile(peer.id)?.usernames ?? []).map { (id: "@\($0)", title: "@\($0)") }, moved: { ids in
                            flashgramUpdateProfile(peer, { $0.usernames = ids.map { String($0.dropFirst()) } })
                        }, removed: { id in
                            flashgramRemoveUsername(peer, String(id.dropFirst()))
                        })
                        rows.text("footer", "Перетаскивай за полоски справа.")
                    }))
                })
            }
            rows.destructive("removeAll", "Убрать все", { [weak host] in
                host?.confirm("Убрать все добавленные юзернеймы? Настоящие останутся.", "Убрать", {
                    for username in profile.usernames {
                        flashgramRemoveUsername(peer, username)
                    }
                })
            })
        }
        rows.text("footer", "Они добавляются к настоящим и видны только тебе.")
    })
}

// MARK: - Rating

private let flashgramMaxLevel: Int64 = 999

func flashgramRatingController(context: AccountContext, peer: EnginePeer) -> ViewController {
    return flashgramMenuController(context: context, title: "Рейтинг", rows: { host, rows in
        let profile = flashgramLocalProfile(peer.id) ?? FlashgramLocalProfile()
        let limit = FlashgramLocalProfile.points(level: flashgramMaxLevel + 1) - 1
        let current = profile.currentPoints()
        // New points also take in the addition that has already come.
        let setPoints: (Int64?) -> Void = { points in
            flashgramUpdateProfile(peer, { profile in
                profile.ratingPoints = points
                if points == nil || (profile.pendingDate ?? Int32.max) <= flashgramNow() {
                    profile.pendingPoints = nil
                    profile.pendingDate = nil
                }
            })
        }

        rows.header("Сейчас")
        rows.link("points", "Баллы", current.flatMap { "\($0)" } ?? "как в Telegram", { [weak host] in
            host?.edit("Баллы рейтинга", "Уровень посчитается сам. +500 добавит к текущим. Пустое поле вернёт настоящий рейтинг.", value: current.flatMap { "\($0)" } ?? "", placeholder: "10000", limit: 12, apply: { text in
                if text.isEmpty {
                    setPoints(nil)
                    return nil
                }
                let isAddition = text.hasPrefix("+")
                guard let value = Int64(isAddition ? String(text.dropFirst()) : text), abs(value) <= limit else {
                    return "Введи целое число, не больше \(limit)."
                }
                setPoints(min(limit, (isAddition ? (current ?? 0) : 0) + value))
                return nil
            })
        })
        rows.link("level", "Уровень", profile.level.flatMap { $0 < 0 ? "−1" : "\($0)" } ?? "как в Telegram", { [weak host] in
            host?.edit("Уровень", "От −1 (отрицательный рейтинг) до \(flashgramMaxLevel). Пустое поле вернёт настоящий рейтинг.", value: profile.level.flatMap { "\($0)" } ?? "", placeholder: "25", limit: 4, apply: { text in
                if text.isEmpty {
                    setPoints(nil)
                    return nil
                }
                guard let value = Int64(text.replacingOccurrences(of: "−", with: "-")), value >= -1, value <= flashgramMaxLevel else {
                    return "Введи целое число от −1 до \(flashgramMaxLevel)."
                }
                setPoints(FlashgramLocalProfile.points(level: value))
                return nil
            })
        })

        if let current {
            let isWaiting = (profile.pendingDate ?? 0) > flashgramNow()
            rows.header("Начисление")
            rows.link("pending", "Добавится баллов", isWaiting ? "+\(profile.pendingPoints ?? 0)" : "нет", { [weak host] in
                host?.edit("Начисление", "Сколько баллов добавить и через какое время: 500 2д. Можно указать дату. Пустое поле отменит начисление.", value: isWaiting ? "\(profile.pendingPoints ?? 0) \(flashgramDateText(profile.pendingDate ?? 0))" : "", placeholder: "500 2д", limit: 40, apply: { text in
                    if text.isEmpty {
                        setPoints(current)
                        flashgramUpdateProfile(peer, {
                            $0.pendingPoints = nil
                            $0.pendingDate = nil
                        })
                        return nil
                    }
                    let words = flashgramWords(text)
                    let pointsText = words.first ?? ""
                    guard let points = Int64(pointsText.hasPrefix("+") ? String(pointsText.dropFirst()) : pointsText), points > 0, current + points <= limit else {
                        return "Начни с числа баллов больше нуля, например 500 2д."
                    }
                    let when = words.dropFirst().joined(separator: " ")
                    guard let date = flashgramParseDate(when) ?? flashgramParseInterval(when).flatMap({ flashgramNow() + $0 }), date >= flashgramNow() + 59 else {
                        return "Укажи срок от одной минуты: 10м, 2ч, 3д или дату."
                    }
                    flashgramUpdateProfile(peer, {
                        $0.ratingPoints = current
                        $0.pendingPoints = points
                        $0.pendingDate = date
                    })
                    return nil
                })
            })
            if isWaiting, let date = profile.pendingDate {
                rows.text("pendingDate", "Начислится \(flashgramDateText(date)). До этого в карточке рейтинга видно, сколько баллов ждёт.")
            }
        }

        rows.header("Сброс")
        rows.destructive("reset", "Вернуть рейтинг Telegram", { [weak host] in
            host?.confirm("Вернуть рейтинг Telegram? Заданные баллы и начисление будут удалены.", "Вернуть", {
                setPoints(nil)
            })
        })
        rows.text("footer", "Границы уровней Telegram не публикует, здесь они считаются приблизительно.")
    })
}

// MARK: - Posts of a channel

/// The number of a post from "123" or a link to it.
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

func flashgramPostsController(context: AccountContext, peer: EnginePeer) -> ViewController {
    return flashgramMenuController(context: context, title: "Публикации", rows: { host, rows in
        rows.header("Выбрать")
        rows.button("add", "Ссылка или № поста…", { [weak host] in
            host?.edit("Ссылка или № поста", "Номер или ссылка на пост этого канала.", value: "", placeholder: "https://t.me/name/123", limit: 200, apply: { text in
                // A link to another channel would change a post with the same number here.
                if let name = flashgramPostChannelName(text), let addressName = peer.addressName, name.lowercased() != addressName.lowercased() {
                    return "Это ссылка на другой канал."
                }
                guard let id = flashgramParsePostId(text) else {
                    return "Укажи номер поста или ссылку на него."
                }
                host?.push(flashgramPostStatsController(context: context, messageId: EngineMessage.Id(peerId: peer.id, namespace: Namespaces.Message.Cloud, id: id)))
                return nil
            })
        })
        rows.text("addFooter", "Можно и по-другому: в канале удержи пост и выбери «Локальная статистика».")
        let posts = flashgramChangedPosts(peerId: peer.id)
        if !posts.isEmpty {
            rows.header("Настроенные публикации: \(posts.count)")
            for post in posts {
                let stats = flashgramPostStats(post)
                rows.link("post\(post.id)", "Публикация №\(post.id)", stats?.views.flatMap { "\($0) просм." } ?? "", { [weak host] in
                    host?.push(flashgramPostStatsController(context: context, messageId: post))
                })
            }
        }
    })
}

/// The channel's name in a public link to a post.
private func flashgramPostChannelName(_ text: String) -> String? {
    guard let range = text.range(of: "t.me/") else {
        return nil
    }
    let parts = text[range.upperBound...].components(separatedBy: "/").filter { !$0.isEmpty && $0 != "s" }
    return parts.count >= 2 && parts[0] != "c" ? parts[0] : nil
}
