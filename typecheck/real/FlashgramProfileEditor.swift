import Foundation
import UIKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramCore
import LocalizedPeerData

// Flashgram: how a profile looks on this device; the user's own one, another person's or a channel's.

private let flashgramWeekDays: [String] = ["пн", "вт", "ср", "чт", "пт", "сб", "вс"]

/// "пн-пт 09:00-18:00, сб 10:00-15:00" as the week's intervals.
private func flashgramParseBusinessHours(_ text: String) -> TelegramBusinessHours? {
    func minutes(_ text: String) -> Int? {
        let parts = text.components(separatedBy: ":")
        guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]), hour >= 0, hour <= 24, minute >= 0, minute < 60, hour * 60 + minute <= 24 * 60 else {
            return nil
        }
        return hour * 60 + minute
    }

    var intervals: [TelegramBusinessHours.WorkingTimeInterval] = []
    for part in text.lowercased().replacingOccurrences(of: "–", with: "-").replacingOccurrences(of: "—", with: "-").components(separatedBy: CharacterSet(charactersIn: ",;\n")) {
        let words = flashgramWords(part)
        if words.isEmpty {
            continue
        }
        guard words.count == 2 else {
            return nil
        }
        let days = words[0].components(separatedBy: "-")
        let hours = words[1].components(separatedBy: "-")
        guard days.count <= 2, let firstDay = flashgramWeekDays.firstIndex(of: days[0]), let lastDay = flashgramWeekDays.firstIndex(of: days[days.count - 1]), firstDay <= lastDay else {
            return nil
        }
        guard hours.count == 2, let start = minutes(hours[0]), let end = minutes(hours[1]), start < end else {
            return nil
        }
        for day in firstDay ... lastDay {
            intervals.append(TelegramBusinessHours.WorkingTimeInterval(startMinute: day * 24 * 60 + start, endMinute: day * 24 * 60 + end))
        }
    }
    if intervals.isEmpty {
        return nil
    }
    return TelegramBusinessHours(timezoneId: TimeZone.current.identifier, weeklyTimeIntervals: intervals.sorted(by: { $0.startMinute < $1.startMinute }))
}

/// The usernames in the text, or what is wrong with them.
private func flashgramParseUsernames(_ text: String) -> (usernames: [String], problem: String?) {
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

func flashgramProfileEditorController(context: AccountContext, peer: EnginePeer) -> ViewController {
    let peerId = peer.id
    let isOwn = peerId == context.account.peerId
    var isUser = false
    if case .user = peer {
        isUser = true
    }
    let peerTitle = peer.compactDisplayTitle

    let update: (@escaping (inout FlashgramLocalProfile) -> Void) -> Void = { f in
        flashgramUpdateLocalProfile(peerId, { profile in
            var profile = profile
            profile.title = peerTitle
            f(&profile)
            return profile
        })
    }

    return flashgramMenuController(context: context, title: isOwn ? "Мой профиль" : peerTitle, rows: { host, rows in
        let profile = flashgramLocalProfile(peerId) ?? FlashgramLocalProfile()
        let real = "как в Telegram"

        rows.header("Значки")
        if isUser {
            rows.toggle("premium", "Telegram Premium", profile.premiumBadge, { value in
                update { $0.premiumBadge = value }
            })
        }
        rows.toggle("verified", "Галочка Telegram", profile.verified, { value in
            update { $0.verified = value }
        })
        rows.link("status", "Эмодзи-статус", profile.emojiStatus == nil ? real : "изменён", { [weak host] in
            host?.choose("Эмодзи-статус", [
                (title: "Взять у другого профиля", isDestructive: false, action: {
                    host?.pickPeer("Чей статус взять") { source in
                        guard let emojiStatus = source.emojiStatus else {
                            host?.message("У этого профиля нет эмодзи-статуса.")
                            return
                        }
                        update { $0.emojiStatus = PeerEmojiStatus(content: emojiStatus.content, expirationDate: nil) }
                    }
                }),
                (title: "Вернуть настоящий", isDestructive: true, action: {
                    update { $0.emojiStatus = nil }
                })
            ])
        })
        rows.link("verification", "Верификация", profile.verificationIconFileId == nil ? real : "изменена", { [weak host] in
            host?.choose("Дополнительный значок верификации", [
                (title: "Взять у другого профиля", isDestructive: false, action: {
                    host?.pickPeer("Чей значок взять") { source in
                        guard let fileId = source.verificationIconFileId else {
                            host?.message("У этого профиля нет дополнительной верификации.")
                            return
                        }
                        update { $0.verificationIconFileId = fileId }
                    }
                }),
                (title: "Вернуть настоящую", isDestructive: true, action: {
                    update { $0.verificationIconFileId = nil }
                })
            ])
        })

        rows.header("Данные")
        rows.link("usernames", "Юзернеймы", profile.usernames.isEmpty ? "нет" : "\(profile.usernames.count)", { [weak host] in
            host?.edit("Юзернеймы", "Через пробел, в нужном порядке. Они добавляются к настоящим. Пустое поле уберёт все.", value: profile.usernames.map { "@\($0)" }.joined(separator: " "), placeholder: "@name @name2", limit: 4000, apply: { text in
                let result = flashgramParseUsernames(text)
                if let problem = result.problem {
                    return problem
                }
                update { $0.usernames = result.usernames }
                return nil
            })
        })
        rows.button("copyUsernames", "Скопировать юзернеймы…", { [weak host] in
            host?.pickPeer("Чьи юзернеймы скопировать") { source in
                let found = ([source.addressName].compactMap { $0 } + source.usernames.filter { $0.isActive }.map { $0.username })
                if found.isEmpty {
                    host?.message("У этого профиля нет публичных юзернеймов.")
                    return
                }
                update { profile in
                    for username in found where !profile.usernames.contains(where: { $0.lowercased() == username.lowercased() }) {
                        profile.usernames.append(username)
                    }
                }
            }
        })
        if isUser {
            rows.link("phone", "Номер профиля", profile.phone.isEmpty ? real : "+\(profile.phone)", { [weak host] in
                host?.edit("Номер профиля", "Номер для входа не меняется. Пустое поле вернёт настоящий.", value: profile.phone.isEmpty ? "" : "+\(profile.phone)", placeholder: "+888 0000 0000", limit: 24, apply: { text in
                    let digits = text.filter { "0123456789".contains($0) }
                    if !text.isEmpty && (digits.count < 5 || digits.count > 15) {
                        return "Проверь номер: нужно от 5 до 15 цифр."
                    }
                    update { $0.phone = digits }
                    return nil
                })
            })
            rows.link("level", "Уровень", profile.level.flatMap { "\($0)" } ?? real, { [weak host] in
                host?.edit("Уровень", "От 0 до 999. Пустое поле вернёт настоящий рейтинг.", value: profile.level.flatMap { "\($0)" } ?? "", placeholder: "25", limit: 3, apply: { text in
                    if text.isEmpty {
                        update { $0.ratingPoints = nil }
                        return nil
                    }
                    guard let value = Int64(text), value >= 0 else {
                        return "Введи целое число от 0 до 999."
                    }
                    update { $0.ratingPoints = FlashgramLocalProfile.points(level: value) }
                    return nil
                })
            })
            rows.link("points", "Баллы рейтинга", profile.ratingPoints.flatMap { "\($0)" } ?? real, { [weak host] in
                host?.edit("Баллы рейтинга", "Уровень посчитается сам. +500 добавит к текущим. Пустое поле вернёт настоящий рейтинг.", value: profile.ratingPoints.flatMap { "\($0)" } ?? "", placeholder: "10000", limit: 9, apply: { text in
                    if text.isEmpty {
                        update { $0.ratingPoints = nil }
                        return nil
                    }
                    let isAddition = text.hasPrefix("+")
                    guard let value = Int64(isAddition ? String(text.dropFirst()) : text), value >= 0 else {
                        return "Введи целое число от нуля."
                    }
                    let limit = FlashgramLocalProfile.points(level: 1000) - 1
                    update { $0.ratingPoints = min(limit, (isAddition ? ($0.ratingPoints ?? 0) : 0) + value) }
                    return nil
                })
            })
            rows.link("hours", "Часы работы", profile.businessHours == nil ? real : profile.businessHoursText, { [weak host] in
                host?.edit("Часы работы", "Дни и время через запятую. Пустое поле вернёт настоящие.", value: profile.businessHoursText, placeholder: "пн-пт 09:00-18:00, сб 10:00-15:00", apply: { text in
                    if text.isEmpty {
                        update {
                            $0.businessHours = nil
                            $0.businessHoursText = ""
                        }
                        return nil
                    }
                    guard let businessHours = flashgramParseBusinessHours(text) else {
                        return "Не разобрал расписание. Пример: пн-пт 09:00-18:00, сб 10:00-15:00."
                    }
                    update {
                        $0.businessHours = businessHours
                        $0.businessHoursText = text
                    }
                    return nil
                })
            })
            rows.link("address", "Адрес", profile.address.isEmpty ? real : profile.address, { [weak host] in
                host?.edit("Адрес", "Пустое поле вернёт настоящий.", value: profile.address, placeholder: "Город, улица, дом", apply: { text in
                    update { $0.address = text }
                    return nil
                })
            })
            rows.link("paidMessages", "Платные сообщения", profile.paidMessageStars.flatMap { "\($0) ⭐" } ?? "выключены", { [weak host] in
                host?.edit("Платные сообщения", "Звёзд за сообщение, 0 — выключить. Меняется только вид личных чатов, настоящей оплаты нет.", value: profile.paidMessageStars.flatMap { "\($0)" } ?? "", placeholder: "0", limit: 6, apply: { text in
                    guard let value = Int64(text.isEmpty ? "0" : text), value >= 0 else {
                        return "Введи целое число от нуля."
                    }
                    update { $0.paidMessageStars = value == 0 ? nil : value }
                    return nil
                })
            })
        } else {
            rows.link("subscribers", "Подписчики", profile.subscribers.flatMap { "\($0)" } ?? real, { [weak host] in
                host?.edit("Подписчики", "Пустое поле вернёт настоящее число.", value: profile.subscribers.flatMap { "\($0)" } ?? "", placeholder: "1000000", limit: 10, apply: { text in
                    if text.isEmpty {
                        update { $0.subscribers = nil }
                        return nil
                    }
                    guard let value = Int32(text), value > 0 else {
                        return "Введи целое число больше нуля."
                    }
                    update { $0.subscribers = value }
                    return nil
                })
            })
        }

        rows.header("Цвета и фон")
        let editColor: (String, Int32?, Int32, @escaping (Int32?) -> Void) -> Void = { [weak host] title, value, limit, apply in
            host?.edit(title, "Номер цвета Telegram от 0 до \(limit). Пустое поле вернёт настоящий.", value: value.flatMap { "\($0)" } ?? "", placeholder: "0", limit: 2, apply: { text in
                if text.isEmpty {
                    apply(nil)
                    return nil
                }
                guard let color = Int32(text), color >= 0, color <= limit else {
                    return "Введи номер от 0 до \(limit)."
                }
                apply(color)
                return nil
            })
        }
        rows.link("nameColor", "Цвет имени", profile.nameColor.flatMap { "№\($0)" } ?? real, {
            editColor("Цвет имени", profile.nameColor, 20, { color in
                update { $0.nameColor = color }
            })
        })
        rows.link("profileColor", "Цвет профиля", profile.profileColor.flatMap { "№\($0)" } ?? real, {
            editColor("Цвет профиля", profile.profileColor, 15, { color in
                update { $0.profileColor = color }
            })
        })
        rows.button("copyColors", "Скопировать цвета и фон…", { [weak host] in
            host?.pickPeer("Чьи цвета и фон скопировать") { source in
                update { profile in
                    if case let .preset(color) = source.nameColor {
                        profile.nameColor = color.rawValue
                    }
                    profile.backgroundEmojiId = source.backgroundEmojiId
                    profile.profileColor = source.effectiveProfileColor?.rawValue
                    profile.profileBackgroundEmojiId = source.profileBackgroundEmojiId
                }
            }
        })
        rows.button("resetColors", "Вернуть настоящие цвета", {
            update {
                $0.nameColor = nil
                $0.backgroundEmojiId = nil
                $0.profileColor = nil
                $0.profileBackgroundEmojiId = nil
            }
        })

        rows.header("Подарки")
        rows.link("gifts", "Подарки этого профиля", "\(flashgramLoadProfileGifts(accountPeerId: host.accountPeerId, ownerPeerId: peerId).count)", { [weak host] in
            host?.push(flashgramGiftListController(context: context, owner: peer))
        })

        rows.header("Сброс")
        rows.destructive("reset", "Сбросить оформление профиля", { [weak host] in
            host?.confirm("Вернуть настоящий вид профиля «\(peerTitle)»? Локальные подарки останутся.", "Сбросить", {
                flashgramUpdateLocalProfile(peerId, { _ in FlashgramLocalProfile() })
            })
        })
        rows.text("footer", "Меняется только то, что видишь ты на этом устройстве. Другие люди и сам Telegram видят настоящие данные, подписка и номер не меняются. Чтобы увидеть изменения, открой профиль заново.")
    })
}

func flashgramOtherProfilesController(context: AccountContext) -> ViewController {
    return flashgramMenuController(context: context, title: "Каналы и профили", rows: { host, rows in
        rows.header("Выбрать")
        rows.button("channel", "Канал…", { [weak host] in
            host?.pickPeer("Какой канал оформить", filter: [.onlyChannels]) { peer in
                host?.push(flashgramProfileEditorController(context: context, peer: peer))
            }
        })
        rows.button("person", "Человек…", { [weak host] in
            host?.pickPeer("Чей профиль оформить", filter: [.onlyPrivateChats]) { peer in
                host?.push(flashgramProfileEditorController(context: context, peer: peer))
            }
        })
        rows.text("pickFooter", "Просмотры и реакции поста меняются в самом канале: долгое нажатие на пост → «Локальная статистика».")

        let profiles = flashgramLocalProfiles().filter { $0.peerId != host.accountPeerId }
        if !profiles.isEmpty {
            rows.header("Изменённые")
            for item in profiles {
                let peerId = item.peerId
                rows.link("peer\(peerId.toInt64())", item.profile.title, "", { [weak host] in
                    host?.run(context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: peerId)), next: { peer in
                        guard let peer else {
                            host?.message("Этот профиль сейчас недоступен. Открой чат с ним и попробуй снова.")
                            return
                        }
                        host?.push(flashgramProfileEditorController(context: context, peer: peer))
                    })
                })
            }
        }
    })
}
