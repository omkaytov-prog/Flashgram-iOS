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

/// A colour of the user's own as #FF8A3D, one of Telegram's as its number.
private func flashgramColorText(_ number: Int32) -> String {
    guard let rgb = flashgramColorRgb(number: number) else {
        return "\(number)"
    }
    let digits = String(rgb, radix: 16, uppercase: true)
    return "#" + String(repeating: "0", count: 6 - digits.count) + digits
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

        rows.button("open", "Открыть профиль", { [weak host] in
            host?.openProfile(peer)
        })

        rows.header("Значки")
        if isUser {
            rows.toggle("premium", "Telegram Premium", profile.premiumBadge, { value in
                update { $0.premiumBadge = value }
            })
        }
        rows.toggle("verified", "Галочка Telegram", profile.verified, { value in
            update { $0.verified = value }
        })
        if peer.isVerified && !profile.verified || profile.hidesVerified == true {
            rows.toggle("hidesVerified", "Скрыть настоящую галочку", profile.hidesVerified == true, { value in
                update { $0.hidesVerified = value ? true : nil }
            })
        }
        rows.link("status", "Эмодзи-статус", profile.emojiStatus != nil ? "изменён" : (profile.hidesEmojiStatus == true ? "убран" : real), { [weak host] in
            host?.choose("Эмодзи-статус", [
                (title: "Взять у другого профиля", isDestructive: false, action: {
                    host?.pickPeer("Чей статус взять") { source in
                        guard let emojiStatus = source.emojiStatus else {
                            host?.message("У этого профиля нет эмодзи-статуса.")
                            return
                        }
                        update {
                            $0.emojiStatus = PeerEmojiStatus(content: emojiStatus.content, expirationDate: nil)
                            $0.hidesEmojiStatus = nil
                        }
                    }
                }),
                (title: "Убрать статус", isDestructive: false, action: {
                    update {
                        $0.emojiStatus = nil
                        $0.hidesEmojiStatus = true
                    }
                }),
                (title: "Вернуть настоящий", isDestructive: true, action: {
                    update {
                        $0.emojiStatus = nil
                        $0.hidesEmojiStatus = nil
                    }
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
            host?.push(flashgramUsernamesController(context: context, peer: peer))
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
            if profile.phone.hasPrefix("888") {
                flashgramAddCollectibleRows(context: context, host: host, rows: rows, peer: peer, name: profile.phone)
            }
            rows.link("rating", "Рейтинг", profile.level.flatMap { "уровень \($0)" } ?? real, { [weak host] in
                host?.push(flashgramRatingController(context: context, peer: peer))
            })
            rows.link("channel", "Канал в профиле", profile.personalChannelId.flatMap { $0 == 0 ? "скрыт" : "изменён" } ?? real, { [weak host] in
                host?.choose("Канал в профиле", [
                    (title: "Выбрать канал…", isDestructive: false, action: {
                        host?.pickPeer("Какой канал показать", filter: [.onlyChannels]) { channel in
                            guard case .channel = channel else {
                                host?.message("Это не канал.")
                                return
                            }
                            update { $0.personalChannelId = channel.id.toInt64() }
                        }
                    }),
                    (title: "Убрать из профиля", isDestructive: false, action: {
                        update { $0.personalChannelId = 0 }
                    }),
                    (title: "Вернуть настоящий", isDestructive: true, action: {
                        update { $0.personalChannelId = nil }
                    })
                ])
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
            let editBoosts: (String, String, Int32?, Int32, @escaping (Int32?) -> Void) -> Void = { [weak host] title, placeholder, value, limit, apply in
                host?.edit(title, "От 0 до \(limit). Пустое поле вернёт настоящее число. Возможности канала от этого не меняются.", value: value.flatMap { "\($0)" } ?? "", placeholder: placeholder, limit: 9, apply: { text in
                    if text.isEmpty {
                        apply(nil)
                        return nil
                    }
                    guard let value = Int32(text), value >= 0, value <= limit else {
                        return "Введи целое число от 0 до \(limit)."
                    }
                    apply(value)
                    return nil
                })
            }
            rows.link("boosts", "Бусты", profile.boosts.flatMap { "\($0)" } ?? real, {
                editBoosts("Бусты", "1000", profile.boosts, 1_000_000, { value in
                    update { $0.boosts = value }
                })
            })
            rows.link("boostLevel", "Уровень канала", profile.boostLevel.flatMap { "\($0)" } ?? real, {
                editBoosts("Уровень канала", "10", profile.boostLevel, 1000, { value in
                    update { $0.boostLevel = value }
                })
            })
            rows.link("posts", "Публикации", "\(flashgramChangedPosts(peerId: peerId).count)", { [weak host] in
                host?.push(flashgramPostsController(context: context, peer: peer))
            })
            let ownChannelId = flashgramLocalProfile(host.accountPeerId)?.personalChannelId
            rows.toggle("inMyProfile", "Показывать в моём профиле", ownChannelId == peerId.toInt64(), { [weak host] value in
                host?.openOwnPeer { own in
                    flashgramUpdateLocalProfile(own.id, { profile in
                        var profile = profile
                        profile.title = own.compactDisplayTitle
                        profile.personalChannelId = value ? peerId.toInt64() : nil
                        return profile
                    })
                }
            })
        }

        rows.header("Цвета и фон")
        let editColor: (String, Int32?, Int32, @escaping (Int32?) -> Void) -> Void = { [weak host] title, value, limit, apply in
            host?.edit(title, "Свой цвет вида #FF8A3D или номер цвета Telegram от 0 до \(limit). Пустое поле вернёт настоящий.", value: value.flatMap { flashgramColorText($0) } ?? "", placeholder: "#FF8A3D", limit: 7, apply: { text in
                if text.isEmpty {
                    apply(nil)
                    return nil
                }
                if text.hasPrefix("#") {
                    guard text.count == 7, let rgb = UInt32(text.dropFirst(), radix: 16) else {
                        return "Цвет состоит из # и шести знаков, например #FF8A3D."
                    }
                    apply(flashgramColorNumber(rgb: rgb))
                    return nil
                }
                guard let color = Int32(text), color >= 0, color <= limit else {
                    return "Введи номер от 0 до \(limit) или цвет вида #FF8A3D."
                }
                apply(color)
                return nil
            })
        }
        rows.link("nameColor", "Цвет имени", profile.nameColor.flatMap { flashgramColorText($0) } ?? real, {
            editColor("Цвет имени", profile.nameColor, 20, { color in
                update { $0.nameColor = color }
            })
        })
        rows.link("profileColor", "Цвет профиля", profile.profileColor.flatMap { flashgramColorText($0) } ?? real, {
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
        rows.text("pickFooter", "В карточке канала — подписчики, бусты, публикации и оформление. Просмотры и реакции поста можно менять и в самом канале: долгое нажатие на пост → «Локальная статистика».")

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
