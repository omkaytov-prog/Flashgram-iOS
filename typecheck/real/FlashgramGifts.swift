import Foundation
import UIKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramCore
import LocalizedPeerData

// Flashgram: local gifts and collectibles. They exist only on this device: nothing is bought, paid or sent.

private func flashgramGiftEmoji(_ gift: StarGift.Gift) -> String {
    for attribute in gift.file.attributes {
        if case let .Sticker(displayText, _, _) = attribute, !displayText.isEmpty {
            return displayText
        } else if case let .CustomEmoji(_, _, alt, _) = attribute, !alt.isEmpty {
            return alt
        }
    }
    return "🎁"
}

func flashgramGiftTitle(_ gift: StarGift) -> String {
    switch gift {
    case let .generic(gift):
        return "\(flashgramGiftEmoji(gift)) \(gift.title ?? "Подарок за \(gift.price) ⭐")"
    case let .unique(gift):
        return "💎 \(gift.title) #\(gift.number)"
    }
}

func flashgramEnableLocalGifts() {
    UserDefaults.standard.set(true, forKey: FlashgramSettings.localGiftsEnabledKey)
}

private func flashgramAttributeName(_ attribute: StarGift.UniqueGift.Attribute) -> String {
    switch attribute {
    case let .model(name, _, _, _):
        return name
    case let .pattern(name, _, _):
        return name
    case let .backdrop(name, _, _, _, _, _, _):
        return name
    case .originalInfo:
        return ""
    }
}

/// The collectible as the emoji status a profile wears.
private func flashgramEmojiStatus(_ gift: StarGift.UniqueGift) -> PeerEmojiStatus? {
    var fileId: Int64?
    var patternFileId: Int64?
    var colors: (inner: Int32, outer: Int32, pattern: Int32, text: Int32)?
    for attribute in gift.attributes {
        switch attribute {
        case let .model(_, file, _, _):
            fileId = file.fileId.id
        case let .pattern(_, file, _):
            patternFileId = file.fileId.id
        case let .backdrop(_, _, innerColor, outerColor, patternColor, textColor, _):
            colors = (inner: innerColor, outer: outerColor, pattern: patternColor, text: textColor)
        case .originalInfo:
            break
        }
    }
    guard let fileId, let patternFileId, let colors else {
        return nil
    }
    return PeerEmojiStatus(content: .starGift(id: gift.id, fileId: fileId, title: "\(gift.title) #\(gift.number)", slug: gift.slug, patternFileId: patternFileId, innerColor: colors.inner, outerColor: colors.outer, patternColor: colors.pattern, textColor: colors.text), expirationDate: nil)
}

private func flashgramCatalogue(_ context: AccountContext) -> Signal<[StarGift.Gift], NoError> {
    return context.engine.payments.cachedStarGifts()
    |> take(1)
    |> map { gifts -> [StarGift.Gift] in
        return (gifts ?? []).compactMap { item -> StarGift.Gift? in
            if case let .generic(gift) = item {
                return gift
            }
            return nil
        }.sorted(by: { $0.price < $1.price })
    }
}

private let flashgramCatalogueProblem = "Каталог подарков ещё не загрузился. Открой раздел подарков в Telegram и попробуй снова."

private func flashgramGiftPicker(context: AccountContext, title: String, gifts: [StarGift.Gift], completion: @escaping (StarGift.Gift) -> Void) -> ViewController {
    return flashgramMenuController(context: context, title: title, rows: { host, rows in
        rows.header("Каталог Telegram")
        for gift in gifts {
            rows.link("gift\(gift.id)", flashgramGiftTitle(.generic(gift)), "\(gift.price) ⭐", { [weak host] in
                host?.close()
                completion(gift)
            })
        }
    })
}

private func flashgramAttributePicker(context: AccountContext, title: String, attributes: [StarGift.UniqueGift.Attribute], completion: @escaping (StarGift.UniqueGift.Attribute) -> Void) -> ViewController {
    return flashgramMenuController(context: context, title: title, rows: { host, rows in
        rows.header("Варианты")
        for (index, attribute) in attributes.enumerated() {
            rows.link("attribute\(index)", flashgramAttributeName(attribute), "", { [weak host] in
                host?.close()
                completion(attribute)
            })
        }
    })
}

/// The collectibles behind links such as t.me/nft/PlushPepe-1; nil when any of them did not load.
private func flashgramLoadNfts(context: AccountContext, slugs: [String]) -> Signal<[StarGift.UniqueGift]?, NoError> {
    let requests = slugs.map { slug -> Signal<StarGift.UniqueGift?, NoError> in
        return context.engine.payments.getUniqueStarGift(slug: slug)
        |> map { gift -> StarGift.UniqueGift? in
            return gift
        }
        |> `catch` { _ -> Signal<StarGift.UniqueGift?, NoError> in
            return .single(nil)
        }
        |> take(1)
    }
    return combineLatest(requests)
    |> take(1)
    |> map { results -> [StarGift.UniqueGift]? in
        let gifts = results.compactMap { $0 }
        return gifts.count == slugs.count ? gifts : nil
    }
}

private func flashgramParseNftLinks(_ text: String) -> [String] {
    var slugs: [String] = []
    for word in flashgramWords(text) {
        var slug = word
        if let range = slug.range(of: "/nft/") {
            slug = String(slug[range.upperBound...])
        }
        if let end = slug.firstIndex(where: { $0 == "?" || $0 == "/" || $0 == "#" }) {
            slug = String(slug[..<end])
        }
        if !slug.isEmpty && !slugs.contains(slug) {
            slugs.append(slug)
        }
    }
    return slugs
}

// MARK: - New gift

private struct FlashgramGiftForm {
    enum Kind {
        case generic
        case links
        case nft
    }

    var kind: Kind = .generic
    var gift: StarGift.Gift?
    var nfts: [StarGift.UniqueGift] = []
    var attributes: [StarGift.UniqueGift.Attribute] = []
    var number: Int32?
    var sender: EnginePeer?
    var recipient: EnginePeer?
    var text: String = ""
    var date: Int32?
    var dateText: String = ""
    var quantity: Int = 1
    var interval: Int32 = 0
    var takesStars: Bool = false

    func attribute(_ type: StarGift.UniqueGift.Attribute.AttributeType) -> StarGift.UniqueGift.Attribute? {
        return self.attributes.first(where: { $0.attributeType == type })
    }
}

/// `owner` is the profile that gets the gift; nil to choose a recipient.
func flashgramGiftFormController(context: AccountContext, owner: EnginePeer?) -> ViewController {
    let accountPeerId = context.account.peerId
    let form = Atomic<FlashgramGiftForm>(value: {
        var form = FlashgramGiftForm()
        form.recipient = owner
        return form
    }())
    let isOwn = owner?.id == accountPeerId

    return flashgramMenuController(context: context, title: isOwn ? "Добавить себе" : "Отправить подарок", rows: { host, rows in
        let value = form.with { $0 }
        let change: (@escaping (inout FlashgramGiftForm) -> Void) -> Void = { [weak host] f in
            let _ = form.modify { form in
                var form = form
                f(&form)
                return form
            }
            host?.refresh()
        }
        let pickCatalogueGift: () -> Void = { [weak host] in
            host?.run(flashgramCatalogue(context), next: { gifts in
                if gifts.isEmpty {
                    host?.message(flashgramCatalogueProblem)
                    return
                }
                host?.push(flashgramGiftPicker(context: context, title: "Выбери подарок", gifts: gifts, completion: { gift in
                    change {
                        $0.gift = gift
                        $0.attributes = []
                    }
                }))
            })
        }

        rows.header("Подарок")
        let kindTitle: String
        switch value.kind {
        case .generic:
            kindTitle = "обычный"
        case .links:
            kindTitle = "NFT по ссылке"
        case .nft:
            kindTitle = "создать NFT"
        }
        rows.link("kind", "Вид", kindTitle, { [weak host] in
            host?.choose("Что добавить", [
                (title: "Обычный подарок", isDestructive: false, action: {
                    change { $0.kind = .generic }
                }),
                (title: "NFT по ссылке", isDestructive: false, action: {
                    change { $0.kind = .links }
                }),
                (title: "Создать NFT", isDestructive: false, action: {
                    change { $0.kind = .nft }
                })
            ])
        })
        switch value.kind {
        case .generic:
            rows.link("gift", "Подарок", value.gift.flatMap { flashgramGiftTitle(.generic($0)) } ?? "выбрать", pickCatalogueGift)
        case .links:
            rows.link("links", "Ссылки", value.nfts.isEmpty ? "вставить" : "\(value.nfts.count) NFT", { [weak host] in
                host?.edit("NFT по ссылке", "Ссылки t.me/nft/… или вида PlushPepe-1, до 100 штук через пробел.", value: value.nfts.map { $0.slug }.joined(separator: " "), placeholder: "https://t.me/nft/PlushPepe-1", limit: 6000, apply: { text in
                    let slugs = flashgramParseNftLinks(text)
                    guard !slugs.isEmpty, slugs.count <= 100 else {
                        return "Вставь от 1 до 100 ссылок."
                    }
                    host?.setStatus("Загрузка NFT: \(slugs.count)…")
                    host?.run(flashgramLoadNfts(context: context, slugs: slugs), next: { gifts in
                        host?.setStatus("")
                        guard let gifts else {
                            host?.message("Не все ссылки загрузились, поэтому набор не изменён. Проверь ссылки и интернет.")
                            return
                        }
                        change { $0.nfts = gifts }
                    })
                    return nil
                })
            })
        case .nft:
            rows.link("nftGift", "Подарок", value.gift.flatMap { flashgramGiftTitle(.generic($0)) } ?? "выбрать", pickCatalogueGift)
            if let gift = value.gift {
                let pickAttribute: (StarGift.UniqueGift.Attribute.AttributeType, String) -> Void = { [weak host] type, title in
                    host?.setStatus("Загрузка вариантов…")
                    host?.run(context.engine.payments.getStarGiftUpgradeAttributes(giftId: gift.id) |> take(1), next: { attributes in
                        host?.setStatus("")
                        let options = (attributes ?? []).filter { $0.attributeType == type }
                        if options.isEmpty {
                            host?.message("Telegram не дал вариантов для этого подарка. Выбери другой или оставь вид по умолчанию.")
                            return
                        }
                        host?.push(flashgramAttributePicker(context: context, title: title, attributes: options, completion: { attribute in
                            change { form in
                                form.attributes.removeAll(where: { $0.attributeType == type })
                                form.attributes.append(attribute)
                            }
                        }))
                    })
                }
                rows.link("model", "Модель", value.attribute(.model).flatMap(flashgramAttributeName) ?? "обычная", {
                    pickAttribute(.model, "Модель")
                })
                rows.link("backdrop", "Фон", value.attribute(.backdrop).flatMap(flashgramAttributeName) ?? "обычный", {
                    pickAttribute(.backdrop, "Фон")
                })
                rows.link("pattern", "Узор", value.attribute(.pattern).flatMap(flashgramAttributeName) ?? "обычный", {
                    pickAttribute(.pattern, "Узор")
                })
                rows.link("number", "Номер", value.number.flatMap { "#\($0)" } ?? "случайный", { [weak host] in
                    host?.edit("Номер NFT", "Пустое поле — случайный номер при каждой отправке.", value: value.number.flatMap { "\($0)" } ?? "", placeholder: "777", limit: 7, apply: { text in
                        if text.isEmpty {
                            change { $0.number = nil }
                            return nil
                        }
                        guard let number = Int32(text), number > 0 else {
                            return "Введи целое число больше нуля."
                        }
                        change { $0.number = number }
                        return nil
                    })
                })
            }
        }
        if !host.status.isEmpty {
            rows.text("status", host.status)
        }

        rows.header("Участники")
        if isOwn {
            rows.link("sender", "От кого", value.sender?.compactDisplayTitle ?? "не указан", { [weak host] in
                host?.choose("От кого", [
                    (title: "Выбрать…", isDestructive: false, action: {
                        host?.pickPeer("От кого подарок", filter: [.onlyPrivateChats]) { peer in
                            change { $0.sender = peer.id == accountPeerId ? nil : peer }
                        }
                    }),
                    (title: "Не указывать", isDestructive: false, action: {
                        change { $0.sender = nil }
                    })
                ])
            })
            rows.text("senderFooter", "С отправителем карточка появится ещё и в чате с ним, но только на этом устройстве.")
        } else {
            rows.link("recipient", "Кому", value.recipient?.compactDisplayTitle ?? "выбрать", { [weak host] in
                host?.pickPeer("Кому подарок", filter: [.onlyPrivateChats]) { peer in
                    change { $0.recipient = peer }
                }
            })
            rows.text("recipientFooter", "Карточка появится в чате и в профиле получателя только на этом устройстве. Сам человек ничего не получит.")
        }

        rows.header("Детали")
        rows.link("text", "Подпись", value.text.isEmpty ? "нет" : value.text, { [weak host] in
            host?.edit("Подпись", "Текст на карточке подарка.", value: value.text, placeholder: "Подпись", limit: 255, apply: { text in
                change { $0.text = text }
                return nil
            })
        })
        rows.link("date", "Дата и время", value.date == nil ? "сейчас" : value.dateText, { [weak host] in
            host?.edit("Дата и время", "\(flashgramDateHint) Будущая дата отложит подарок. Пустое поле — сейчас.", value: value.dateText, placeholder: "+10м", limit: 32, apply: { text in
                if text.isEmpty {
                    change {
                        $0.date = nil
                        $0.dateText = ""
                    }
                    return nil
                }
                guard let date = flashgramParseDate(text) else {
                    return "Не разобрал дату. \(flashgramDateHint)"
                }
                change {
                    $0.date = date
                    $0.dateText = flashgramDateText(date)
                }
                return nil
            })
        })
        if value.kind != .links {
            rows.link("quantity", "Количество", "\(value.quantity)", { [weak host] in
                host?.edit("Количество", "От 1 до 100.", value: "\(value.quantity)", placeholder: "1", limit: 3, apply: { text in
                    guard let quantity = Int(text), quantity >= 1, quantity <= 100 else {
                        return "Введи число от 1 до 100."
                    }
                    change { $0.quantity = quantity }
                    return nil
                })
            })
        }
        rows.link("interval", "Интервал", value.interval == 0 ? "сразу все" : "\(value.interval) с", { [weak host] in
            host?.edit("Интервал между подарками", "Например 30с, 10м, 2ч или 1д. 0 — все сразу.", value: value.interval == 0 ? "" : "\(value.interval)с", placeholder: "0", limit: 10, apply: { text in
                guard let interval = flashgramParseInterval(text.isEmpty ? "0" : text) else {
                    return "Введи интервал, например 30с или 10м."
                }
                change { $0.interval = interval }
                return nil
            })
        })
        if value.kind == .generic {
            rows.toggle("takesStars", "Списать локальные звёзды", value.takesStars, { takesStars in
                change { $0.takesStars = takesStars }
            })
        }

        rows.header("Готово")
        rows.button("submit", isOwn ? "Добавить в профиль" : "Отправить", { [weak host] in
            let form = form.with { $0 }
            guard let recipient = form.recipient else {
                host?.message("Выбери, кому подарок.")
                return
            }
            let now = flashgramNow()
            let firstDate = form.date ?? now
            var gifts: [StarGift] = []
            switch form.kind {
            case .generic:
                if let gift = form.gift {
                    gifts = Array(repeating: .generic(gift), count: form.quantity)
                }
            case .links:
                gifts = form.nfts.map { .unique(flashgramLocalCopy(of: $0, ownerPeerId: recipient.id)) }
            case .nft:
                if let gift = form.gift {
                    for index in 0 ..< form.quantity {
                        let number = form.number.flatMap { $0 + Int32(index) } ?? Int32.random(in: 1 ... 99999)
                        gifts.append(.unique(flashgramMakeLocalNft(from: gift, attributes: form.attributes, number: number, ownerPeerId: recipient.id)))
                    }
                }
            }
            guard let firstGift = gifts.first else {
                host?.message("Сначала выбери подарок.")
                return
            }
            let operationId = UUID().uuidString
            let title = gifts.count == 1 ? flashgramGiftTitle(firstGift) : "\(flashgramGiftTitle(firstGift)) ×\(gifts.count)"
            var amount: Int64 = 0
            if form.kind == .generic, form.takesStars, let gift = form.gift {
                let price = gift.price * Int64(form.quantity)
                guard let balance = flashgramLocalBalance(ton: false) else {
                    host?.message("Сначала задай локальный баланс звёзд в разделе «Деньги».")
                    return
                }
                guard balance >= price else {
                    host?.message("Не хватает локальных звёзд: нужно \(price), на балансе \(balance).")
                    return
                }
                amount = -price
                flashgramSetLocalBalance(ton: false, value: balance - price)
            }
            flashgramEnableLocalGifts()
            flashgramAddOperation(FlashgramOperation(uid: operationId, accountPeerId: accountPeerId, kind: .gifts, amount: amount, title: "\(title) → \(recipient.id == accountPeerId ? "мне" : recipient.compactDisplayTitle)", date: now))
            var deliveries: [Signal<Void, NoError>] = []
            var scheduled: [FlashgramGiftDelivery] = []
            for (index, gift) in gifts.enumerated() {
                let date = Int32(clamping: Int64(firstDate) + Int64(form.interval) * Int64(index))
                let delivery = FlashgramGiftDelivery(operationId: operationId, accountPeerId: accountPeerId, gift: gift, senderPeerId: isOwn ? form.sender?.id : accountPeerId, recipientPeerId: recipient.id, text: form.text.isEmpty ? nil : form.text, date: date, title: title)
                if date <= now {
                    deliveries.append(flashgramDeliverGift(postbox: context.account.postbox, accountPeerId: accountPeerId, delivery: delivery))
                } else {
                    scheduled.append(delivery)
                }
            }
            if !scheduled.isEmpty {
                flashgramScheduleGifts(scheduled)
            }
            if amount != 0 {
                context.starsContext?.load(force: true)
            }
            let finish: () -> Void = {
                if scheduled.isEmpty {
                    host?.message(isOwn ? "Готово. Открой свой профиль, вкладка «Подарки»." : "Готово. Карточка в чате и в профиле получателя видна только тебе.")
                } else {
                    host?.message("Готово. Отложено подарков: \(scheduled.count). Они появятся, пока приложение открыто, или сразу после запуска.")
                }
            }
            if deliveries.isEmpty {
                finish()
            } else {
                host?.run(combineLatest(deliveries) |> take(1), next: { _ in
                    finish()
                })
            }
        })
        rows.button("clear", "Очистить форму", {
            change { form in
                form = FlashgramGiftForm()
                form.recipient = owner
            }
        })
    })
}

// MARK: - Copying a collection

/// The public gifts of a profile, loaded to the end; an error text when they could not all be loaded.
private func flashgramLoadCollection(context: AccountContext, peerId: EnginePeer.Id, progress: @escaping (Int, Int) -> Void) -> Signal<(gifts: [ProfileGiftsContext.State.StarGift], problem: String?), NoError> {
    return Signal { subscriber in
        let source = ProfileGiftsContext(account: context.account, peerId: peerId, filter: .All)
        var expectedCount = 0
        var isFinished = false
        let finish: ([ProfileGiftsContext.State.StarGift], String?) -> Void = { gifts, problem in
            isFinished = true
            subscriber.putNext((gifts: gifts, problem: problem))
            subscriber.putCompletion()
        }
        return (source.state
        |> deliverOnMainQueue).start(next: { state in
            guard !isFinished else {
                return
            }
            expectedCount = max(expectedCount, Int(state.count ?? 0))
            guard case let .ready(canLoadMore, _) = state.dataState else {
                return
            }
            if expectedCount > flashgramProfileGiftsLimit {
                finish([], "В коллекции больше \(flashgramProfileGiftsLimit) подарков, это слишком много. Ничего не добавлено.")
            } else if canLoadMore {
                progress(state.gifts.count, expectedCount)
                source.loadMore()
            } else if state.gifts.isEmpty {
                finish([], "Публичных подарков нет, или они не загрузились. Ничего не добавлено.")
            } else if state.gifts.count < expectedCount {
                finish([], "Коллекция загрузилась не полностью. Попробуй ещё раз, ничего не добавлено.")
            } else {
                finish(state.gifts, nil)
            }
        })
    }
}

private func flashgramCopyCollection(context: AccountContext, host: FlashgramMenuHost, owner: EnginePeer) {
    let accountPeerId = context.account.peerId
    host.pickPeer("Чью коллекцию скопировать") { [weak host] source in
        guard source.id != owner.id else {
            host?.message("Выбери другой профиль.")
            return
        }
        host?.setStatus("Загрузка подарков…")
        host?.run(flashgramLoadCollection(context: context, peerId: source.id, progress: { [weak host] loaded, total in
            host?.setStatus("Загружено подарков: \(loaded) из \(total)")
        }), next: { [weak host] result in
            host?.setStatus("")
            if let problem = result.problem {
                host?.message(problem)
                return
            }
            // Only real gifts are copied, not the ones added to that profile on this device.
            let gifts = result.gifts.filter { $0.reference != nil }
            let stored = flashgramLoadProfileGifts(accountPeerId: accountPeerId, ownerPeerId: owner.id).count
            guard stored + gifts.count <= flashgramProfileGiftsLimit else {
                host?.message("Вместе с уже добавленными получится больше \(flashgramProfileGiftsLimit) подарков. Удали часть локальных подарков и попробуй снова.")
                return
            }
            host?.confirm("Найдено подарков: \(gifts.count). Добавить их на этом устройстве?", "Добавить", {
                let added = flashgramAppendProfileGifts(gifts.map { flashgramCopiedGift($0, from: source.id, accountPeerId: accountPeerId, ownerPeerId: owner.id) })
                if added.isEmpty {
                    host?.message("Все эти подарки уже добавлены.")
                    return
                }
                flashgramEnableLocalGifts()
                flashgramAddOperation(FlashgramOperation(accountPeerId: accountPeerId, kind: .gifts, amount: 0, title: "Копирование коллекции: \(source.compactDisplayTitle), \(added.count)", date: flashgramNow(), giftUids: added))
                host?.message("Добавлено подарков: \(added.count). Отменить можно в «Истории операций».")
            })
        })
    }
}

// MARK: - Gifts of a profile

func flashgramGiftListController(context: AccountContext, owner: EnginePeer) -> ViewController {
    let accountPeerId = context.account.peerId
    let isOwn = owner.id == accountPeerId

    return flashgramMenuController(context: context, title: isOwn ? "Мои подарки" : "Подарки профиля", rows: { host, rows in
        let gifts = flashgramLoadProfileGifts(accountPeerId: accountPeerId, ownerPeerId: owner.id)

        rows.header("Добавить")
        rows.button("add", isOwn ? "Добавить себе…" : "Отправить подарок…", { [weak host] in
            host?.push(flashgramGiftFormController(context: context, owner: owner))
        })
        rows.button("copy", "Скопировать коллекцию…", { [weak host] in
            if let host {
                flashgramCopyCollection(context: context, host: host, owner: owner)
            }
        })
        if !host.status.isEmpty {
            rows.text("status", host.status)
        }
        if isOwn {
            rows.toggle("hideReal", "Скрыть настоящие подарки", UserDefaults.standard.bool(forKey: "flashgram.hideRealGifts"), { [weak host] value in
                UserDefaults.standard.set(value, forKey: "flashgram.hideRealGifts")
                flashgramEnableLocalGifts()
                host?.refresh()
            })
            rows.text("hideRealFooter", "Скрываются только в твоём профиле на этом устройстве. Другие люди видят их как обычно.")
        }

        rows.header("Локальные: \(gifts.count)")
        if gifts.isEmpty {
            rows.text("empty", "Пока пусто.")
        }
        for gift in gifts.filter({ $0.isPinned }) + gifts.filter({ !$0.isPinned }) {
            let uid = gift.uid
            let title = (gift.isPinned ? "📌 " : "") + (gift.isHidden ? "🚫 " : "") + flashgramGiftTitle(gift.gift)
            rows.link(uid, title, flashgramDateText(gift.date), { [weak host] in
                guard let host, let gift = flashgramLoadProfileGifts(accountPeerId: accountPeerId, ownerPeerId: owner.id).first(where: { $0.uid == uid }) else {
                    return
                }
                flashgramOpenGiftActions(context: context, host: host, owner: owner, gift: gift)
            })
        }
        if !gifts.isEmpty {
            rows.header("Очистка")
            rows.destructive("removeAll", "Удалить все локальные подарки", { [weak host] in
                host?.confirm("Удалить все локальные подарки этого профиля? Настоящие не изменятся.", "Удалить", {
                    flashgramRemoveProfileGifts(uids: flashgramLoadProfileGifts(accountPeerId: accountPeerId, ownerPeerId: owner.id).map { $0.uid })
                })
            })
        }
    })
}

private func flashgramOpenGiftActions(context: AccountContext, host: FlashgramMenuHost, owner: EnginePeer, gift: FlashgramProfileGift) {
    let accountPeerId = context.account.peerId
    let uid = gift.uid
    var options: [(title: String, isDestructive: Bool, action: () -> Void)] = []

    options.append((title: gift.isPinned ? "Открепить" : "Закрепить", isDestructive: false, action: {
        flashgramUpdateProfileGift(uid: uid, { current in
            var current = current
            current.isPinned = !current.isPinned
            return current
        })
    }))
    options.append((title: gift.isHidden ? "Показать в профиле" : "Скрыть в профиле", isDestructive: false, action: {
        flashgramUpdateProfileGift(uid: uid, { current in
            var current = current
            current.isHidden = !current.isHidden
            return current
        })
    }))
    options.append((title: "Поднять выше", isDestructive: false, action: {
        flashgramMoveProfileGift(uid: uid, up: true)
    }))
    options.append((title: "Опустить ниже", isDestructive: false, action: {
        flashgramMoveProfileGift(uid: uid, up: false)
    }))
    options.append((title: "Изменить отправителя", isDestructive: false, action: { [weak host] in
        host?.pickPeer("От кого подарок", filter: [.onlyPrivateChats]) { peer in
            flashgramUpdateProfileGift(uid: uid, { current in
                var current = current
                current.senderId = peer.id.toInt64()
                return current
            })
        }
    }))
    options.append((title: "Изменить подпись", isDestructive: false, action: { [weak host] in
        host?.edit("Подпись", "Пустое поле уберёт подпись.", value: gift.text ?? "", placeholder: "Подпись", limit: 255, apply: { text in
            flashgramUpdateProfileGift(uid: uid, { current in
                var current = current
                current.text = text.isEmpty ? nil : text
                return current
            })
            return nil
        })
    }))
    options.append((title: "Изменить дату", isDestructive: false, action: { [weak host] in
        host?.edit("Дата подарка", "Например 31.12.2026 18:30.", value: flashgramDateText(gift.date), placeholder: "31.12.2026 18:30", limit: 32, apply: { text in
            guard let date = flashgramParseDate(text) else {
                return "Не разобрал дату. Пример: 31.12.2026 18:30."
            }
            flashgramUpdateProfileGift(uid: uid, { current in
                var current = current
                current.date = date
                return current
            })
            return nil
        })
    }))
    switch gift.gift {
    case let .generic(generic):
        options.append((title: "Улучшить до NFT", isDestructive: false, action: { [weak host] in
            host?.run(context.engine.payments.getStarGiftUpgradeAttributes(giftId: generic.id) |> take(1), next: { attributes in
                var chosen: [StarGift.UniqueGift.Attribute] = []
                for type in [StarGift.UniqueGift.Attribute.AttributeType.model, .pattern, .backdrop] {
                    if let attribute = (attributes ?? []).filter({ $0.attributeType == type }).randomElement() {
                        chosen.append(attribute)
                    }
                }
                let unique = flashgramMakeLocalNft(from: generic, attributes: chosen, number: Int32.random(in: 1 ... 99999), ownerPeerId: owner.id)
                let upgraded = FlashgramProfileGift(accountPeerId: accountPeerId, ownerPeerId: owner.id, gift: .unique(unique), date: flashgramNow(), senderPeerId: gift.senderId.flatMap { EnginePeer.Id($0) }, text: gift.text)
                flashgramRemoveProfileGifts(uids: [uid])
                let added = flashgramAppendProfileGifts([upgraded])
                flashgramAddOperation(FlashgramOperation(accountPeerId: accountPeerId, kind: .gifts, amount: 0, title: "Улучшение: \(flashgramGiftTitle(.unique(unique)))", date: flashgramNow(), giftUids: added, removedGifts: [gift]))
                host?.message("Готово: \(flashgramGiftTitle(.unique(unique))).")
            })
        }))
    case let .unique(unique):
        options.append((title: "Надеть как статус", isDestructive: false, action: { [weak host] in
            guard let emojiStatus = flashgramEmojiStatus(unique) else {
                host?.message("У этого NFT не хватает данных для статуса.")
                return
            }
            flashgramUpdateLocalProfile(owner.id, { profile in
                var profile = profile
                profile.title = owner.compactDisplayTitle
                profile.emojiStatus = emojiStatus
                return profile
            })
            host?.message("Готово. Снять можно в оформлении профиля: «Эмодзи-статус».")
        }))
    }
    options.append((title: "Передать…", isDestructive: false, action: { [weak host] in
        host?.pickPeer("Кому передать", filter: [.onlyPrivateChats]) { recipient in
            guard recipient.id != owner.id else {
                host?.message("Этот подарок уже у этого профиля.")
                return
            }
            var transferred = gift.gift
            if case let .unique(unique) = gift.gift {
                transferred = .unique(flashgramLocalCopy(of: unique, ownerPeerId: recipient.id))
            }
            let operationId = UUID().uuidString
            let title = "Передача: \(flashgramGiftTitle(gift.gift)) → \(recipient.compactDisplayTitle)"
            flashgramRemoveProfileGifts(uids: [uid])
            flashgramAddOperation(FlashgramOperation(uid: operationId, accountPeerId: accountPeerId, kind: .gifts, amount: 0, title: title, date: flashgramNow(), removedGifts: [gift]))
            let delivery = FlashgramGiftDelivery(operationId: operationId, accountPeerId: accountPeerId, gift: transferred, senderPeerId: owner.id, recipientPeerId: recipient.id, text: nil, date: flashgramNow(), title: title)
            host?.run(flashgramDeliverGift(postbox: context.account.postbox, accountPeerId: accountPeerId, delivery: delivery), next: { _ in
                host?.message("Готово. Передача видна только на этом устройстве, её можно отменить в «Истории операций».")
            })
        }
    }))
    options.append((title: "Удалить", isDestructive: true, action: { [weak host] in
        host?.confirm("Удалить локальный подарок?", "Удалить", {
            flashgramRemoveProfileGifts(uids: [uid])
        })
    }))
    host.choose(flashgramGiftTitle(gift.gift), options)
}

// MARK: - Crafting

func flashgramCraft(context: AccountContext, host: FlashgramMenuHost) {
    let accountPeerId = context.account.peerId
    host.run(flashgramCatalogue(context), next: { [weak host] gifts in
        guard gifts.count >= 2 else {
            host?.message(flashgramCatalogueProblem)
            return
        }
        host?.push(flashgramGiftPicker(context: context, title: "Первый подарок", gifts: gifts, completion: { first in
            host?.push(flashgramGiftPicker(context: context, title: "Второй подарок", gifts: gifts, completion: { second in
                let result = first.price >= second.price ? first : second
                let number = max(Int32(truncatingIfNeeded: (first.id ^ second.id) & 0x7fff), 1)
                let unique = flashgramMakeLocalNft(from: result, attributes: [], number: number, ownerPeerId: accountPeerId)
                let text = "Скрафчено из 2 подарков: \(first.price)⭐ + \(second.price)⭐ = \(first.price + second.price)⭐"
                flashgramEnableLocalGifts()
                // From the account to itself: the card goes to Saved Messages, the gift to the profile.
                let delivery = FlashgramGiftDelivery(operationId: UUID().uuidString, accountPeerId: accountPeerId, gift: .unique(unique), senderPeerId: accountPeerId, recipientPeerId: accountPeerId, text: text, date: flashgramNow(), title: "Крафт: \(flashgramGiftTitle(.unique(unique)))")
                host?.run(flashgramDeliverGift(postbox: context.account.postbox, accountPeerId: accountPeerId, delivery: delivery), next: { _ in
                    host?.message("Готово! \(flashgramGiftTitle(.unique(unique))) добавлен в Избранное и в твой профиль.")
                })
            }))
        }))
    })
}

// MARK: - Waiting gifts and history

func flashgramHistoryController(context: AccountContext) -> ViewController {
    let accountPeerId = context.account.peerId
    return flashgramMenuController(context: context, title: "История операций", rows: { host, rows in
        let scheduled = flashgramLoadScheduledGifts(accountPeerId: accountPeerId)
        if !scheduled.isEmpty {
            rows.header("Отложено: \(scheduled.count)")
            for item in scheduled {
                let uid = item.uid
                rows.link("scheduled\(uid)", flashgramGiftTitle(item.gift), flashgramDateText(item.date), { [weak host] in
                    host?.choose(item.title, [
                        (title: "Доставить сейчас", isDestructive: false, action: {
                            flashgramRemoveScheduledGift(uid: uid)
                            var delivery = item
                            delivery.date = flashgramNow()
                            host?.run(flashgramDeliverGift(postbox: context.account.postbox, accountPeerId: accountPeerId, delivery: delivery), next: { _ in
                                host?.message("Готово.")
                            })
                        }),
                        (title: "Изменить дату", isDestructive: false, action: {
                            host?.edit("Дата и время", flashgramDateHint, value: flashgramDateText(item.date), placeholder: "+10м", limit: 32, apply: { text in
                                guard let date = flashgramParseDate(text), date > flashgramNow() else {
                                    return "Нужна будущая дата. \(flashgramDateHint)"
                                }
                                flashgramUpdateScheduledGift(uid: uid, { current in
                                    var current = current
                                    current.date = date
                                    return current
                                })
                                return nil
                            })
                        }),
                        (title: "Изменить подпись", isDestructive: false, action: {
                            host?.edit("Подпись", "Пустое поле уберёт подпись.", value: item.text ?? "", placeholder: "Подпись", limit: 255, apply: { text in
                                flashgramUpdateScheduledGift(uid: uid, { current in
                                    var current = current
                                    current.text = text.isEmpty ? nil : text
                                    return current
                                })
                                return nil
                            })
                        }),
                        (title: "Убрать из очереди", isDestructive: true, action: {
                            flashgramRemoveScheduledGift(uid: uid)
                        })
                    ])
                })
            }
            rows.text("scheduledFooter", "Если приложение было закрыто, просроченные подарки появятся после запуска.")
        }

        rows.header("Подарки")
        let operations = flashgramLoadOperations(accountPeerId: accountPeerId).filter { $0.kind == .gifts }
        if operations.isEmpty {
            rows.text("empty", "Пока пусто.")
        }
        for operation in operations {
            let uid = operation.uid
            rows.link(uid, operation.title, flashgramDateText(operation.date), { [weak host] in
                host?.choose(operation.title, [
                    (title: "Отменить операцию", isDestructive: true, action: {
                        host?.confirm("Отменить эту операцию? Её подарки и карточки исчезнут, списанные локальные звёзды вернутся.", "Отменить операцию", {
                            guard let current = flashgramLoadOperations(accountPeerId: accountPeerId).first(where: { $0.uid == uid }) else {
                                return
                            }
                            host?.run(flashgramUndoOperation(postbox: context.account.postbox, operation: current), next: { _ in
                                context.starsContext?.load(force: true)
                            })
                        })
                    }),
                    (title: "Убрать запись", isDestructive: false, action: {
                        flashgramRemoveOperation(uid: uid)
                    })
                ])
            })
        }
    })
}

func flashgramGiftsMenuController(context: AccountContext) -> ViewController {
    return flashgramMenuController(context: context, title: "Подарки и NFT", rows: { host, rows in
        rows.header("Добавить")
        rows.button("addOwn", "Добавить себе…", { [weak host] in
            host?.openOwnPeer { peer in
                host?.push(flashgramGiftFormController(context: context, owner: peer))
            }
        })
        rows.button("send", "Отправить подарок…", { [weak host] in
            host?.push(flashgramGiftFormController(context: context, owner: nil))
        })
        rows.button("copy", "Скопировать коллекцию…", { [weak host] in
            host?.openOwnPeer { peer in
                if let host {
                    flashgramCopyCollection(context: context, host: host, owner: peer)
                }
            }
        })
        rows.button("craft", "Крафт: 2 подарка → NFT…", { [weak host] in
            if let host {
                flashgramCraft(context: context, host: host)
            }
        })
        if !host.status.isEmpty {
            rows.text("status", host.status)
        }

        rows.header("Управление")
        rows.link("own", "Мои подарки", "\(flashgramLoadProfileGifts(accountPeerId: host.accountPeerId, ownerPeerId: host.accountPeerId).count)", { [weak host] in
            host?.openOwnPeer { peer in
                host?.push(flashgramGiftListController(context: context, owner: peer))
            }
        })
        rows.link("history", "История операций", "\(flashgramLoadOperations(accountPeerId: host.accountPeerId).filter { $0.kind == .gifts }.count)", { [weak host] in
            host?.push(flashgramHistoryController(context: context))
        })
        rows.text("footer", "Всё локально: подарки видны только тебе, ничего не покупается и никому не отправляется.")
    })
}

extension FlashgramMenuHost {
    func openOwnPeer(_ completion: @escaping (EnginePeer) -> Void) {
        self.run(self.context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: self.accountPeerId)), next: { peer in
            if let peer {
                completion(peer)
            }
        })
    }
}
