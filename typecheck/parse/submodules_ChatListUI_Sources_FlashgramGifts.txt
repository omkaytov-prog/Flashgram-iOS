import Foundation
import UIKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramCore
import LocalizedPeerData
import WalletContext

// Flashgram: local gifts and collectibles. They exist only on this device: nothing is bought, paid or sent.

func flashgramEnableLocalGifts() {
    flashgramSetLocalGiftsEnabled(true)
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

private func flashgramCatalogue(_ context: AccountContext) -> Signal<[StarGift.Gift], NoError> {
    let payments = context.engine.payments
    let gifts = payments.cachedStarGifts()
    |> map { gifts -> [StarGift.Gift] in
        return (gifts ?? []).compactMap { item -> StarGift.Gift? in
            if case let .generic(gift) = item {
                return gift
            }
            return nil
        }.sorted(by: { $0.price < $1.price })
    }
    // Telegram keeps the catalogue only once it was asked for it.
    let loaded = Signal<[StarGift.Gift], NoError> { subscriber in
        let update = payments.keepStarGiftsUpdated().startStandalone()
        let disposable = (gifts
        |> filter { !$0.isEmpty }
        |> take(1)).start(next: { gifts in
            subscriber.putNext(gifts)
        }, completed: {
            subscriber.putCompletion()
        })
        return ActionDisposable {
            update.dispose()
            disposable.dispose()
        }
    }
    return flashgramTimed(loaded, [])
}

private let flashgramCatalogueProblem = "Каталог подарков не загрузился. Проверь интернет и попробуй ещё раз."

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
    return flashgramTimed(combineLatest(requests)
    |> take(1)
    |> map { results -> [StarGift.UniqueGift]? in
        let gifts = results.compactMap { $0 }
        return gifts.count == slugs.count ? gifts : nil
    }, nil)
}

/// The kinds of a collectible's look Telegram has for the gift; empty when it does not answer.
private func flashgramAttributes(context: AccountContext, giftId: Int64) -> Signal<[StarGift.UniqueGift.Attribute], NoError> {
    return flashgramTimed(context.engine.payments.getStarGiftUpgradeAttributes(giftId: giftId)
    |> take(1)
    |> map { attributes -> [StarGift.UniqueGift.Attribute] in
        return attributes ?? []
    }, [])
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
    var price: Price = .none
    /// The wallet that owns the NFT instead of the recipient: an address or a .ton name.
    var ownerAddress: String = ""

    enum Price {
        case none
        /// What the gifts cost in the catalogue.
        case catalogue
        case stars(Int64)
        case gram(Int64)
    }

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
                    host?.run(flashgramAttributes(context: context, giftId: gift.id), next: { attributes in
                        host?.setStatus("")
                        let options = attributes.filter { $0.attributeType == type }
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
                host?.edit("Количество", "От 1 до 500.", value: "\(value.quantity)", placeholder: "1", limit: 3, apply: { text in
                    guard let quantity = Int(text), quantity >= 1, quantity <= 500 else {
                        return "Введи число от 1 до 500."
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
        let count = value.kind == .links ? value.nfts.count : value.quantity
        if value.interval > 0 && count > 1 {
            rows.text("seriesFooter", "Серия подарков: последний придёт \(flashgramDateText(Int32(clamping: Int64(value.date ?? flashgramNow()) + Int64(value.interval) * Int64(count - 1)))). Остановить её можно в «Истории операций».")
        }
        if value.kind != .generic {
            rows.link("owner", "Владелец NFT", value.ownerAddress.isEmpty ? "получатель" : value.ownerAddress, { [weak host] in
                host?.edit("Владелец NFT", "Адрес кошелька или имя вроде duck.ton. Пустое поле — получатель.", value: value.ownerAddress, placeholder: "duck.ton", limit: 200, apply: { text in
                    if !text.isEmpty && flashgramNftOwner(text) == nil {
                        return "Укажи адрес кошелька или имя, которое заканчивается на .ton."
                    }
                    change { $0.ownerAddress = text }
                    return nil
                })
            })
        }
        let priceText: String
        switch value.price {
        case .none:
            priceText = "ничего"
        case .catalogue:
            priceText = "цену подарка"
        case let .stars(amount):
            priceText = "\(amount) ⭐"
        case let .gram(amount):
            priceText = "\(flashgramGramText(amount)) GRAM"
        }
        rows.link("price", "Списать с баланса", priceText, { [weak host] in
            var options: [(title: String, isDestructive: Bool, action: () -> Void)] = []
            if value.kind == .generic {
                options.append((title: "Цену подарка в звёздах", isDestructive: false, action: {
                    change { $0.price = .catalogue }
                }))
            }
            options.append((title: "Сумму в звёздах…", isDestructive: false, action: {
                host?.edit("Сумма в звёздах", "За все подарки вместе.", value: "", placeholder: "100", limit: 12, apply: { text in
                    guard let amount = Int64(text), amount > 0 else {
                        return "Введи целое число больше нуля."
                    }
                    change { $0.price = .stars(amount) }
                    return nil
                })
            }))
            options.append((title: "Сумму в GRAM…", isDestructive: false, action: {
                host?.edit("Сумма в GRAM", "За все подарки вместе.", value: "", placeholder: "1,5", limit: 24, apply: { text in
                    guard let amount = flashgramParseGram(text), amount > 0 else {
                        return "Введи сумму больше нуля, например 1,5."
                    }
                    change { $0.price = .gram(amount) }
                    return nil
                })
            }))
            options.append((title: "Ничего не списывать", isDestructive: false, action: {
                change { $0.price = .none }
            }))
            host?.choose("Списать с локального баланса", options)
        })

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
            if let owner = flashgramNftOwner(form.ownerAddress) {
                gifts = gifts.map { flashgramGift($0, ownedBy: owner) }
            }
            guard let firstGift = gifts.first else {
                host?.message("Сначала выбери подарок.")
                return
            }
            let operationId = UUID().uuidString
            let title = gifts.count == 1 ? flashgramGiftTitle(firstGift) : "\(flashgramGiftTitle(firstGift)) ×\(gifts.count)"
            var price: Int64 = 0
            var isGram = false
            switch form.price {
            case .none:
                break
            case .catalogue:
                if form.kind == .generic, let gift = form.gift {
                    price = gift.price * Int64(form.quantity)
                }
            case let .stars(amount):
                price = amount
            case let .gram(amount):
                price = amount
                isGram = true
            }
            if let problem = flashgramSpend(context: context, amount: price, ton: isGram) {
                host?.message(problem)
                return
            }
            flashgramEnableLocalGifts()
            flashgramAddOperation(FlashgramOperation(uid: operationId, accountPeerId: accountPeerId, kind: isGram ? .gram : .gifts, amount: -price, title: "\(title) → \(recipient.id == accountPeerId ? "мне" : recipient.compactDisplayTitle)", date: now))
            var deliveries: [FlashgramGiftDelivery] = []
            var scheduled: [FlashgramGiftDelivery] = []
            for (index, gift) in gifts.enumerated() {
                let date = Int32(clamping: Int64(firstDate) + Int64(form.interval) * Int64(index))
                let delivery = FlashgramGiftDelivery(operationId: operationId, accountPeerId: accountPeerId, gift: gift, senderPeerId: isOwn ? form.sender?.id : accountPeerId, recipientPeerId: recipient.id, text: form.text.isEmpty ? nil : form.text, date: date, title: title)
                if date <= now {
                    deliveries.append(delivery)
                } else {
                    scheduled.append(delivery)
                }
            }
            if !scheduled.isEmpty {
                flashgramScheduleGifts(scheduled)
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
                host?.finish(flashgramDeliverGifts(account: context.account, deliveries: deliveries), next: { _ in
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
private func flashgramLoadCollection(context: AccountContext, peerId: EnginePeer.Id, isOwn: Bool = false, progress: @escaping (Int, Int) -> Void) -> Signal<(gifts: [ProfileGiftsContext.State.StarGift], problem: String?), NoError> {
    return Signal { subscriber in
        let source = ProfileGiftsContext(account: context.account, peerId: peerId, filter: .All)
        var expectedCount = 0
        var isFinished = false
        var step = 0
        let finish: ([ProfileGiftsContext.State.StarGift], String?) -> Void = { gifts, problem in
            isFinished = true
            subscriber.putNext((gifts: gifts, problem: problem))
            subscriber.putCompletion()
        }
        // Without a connection Telegram waits for it silently.
        let waitForAnswer: () -> Void = {
            step += 1
            let currentStep = step
            Queue.mainQueue().after(25.0) {
                if !isFinished && step == currentStep {
                    finish([], "Telegram не отвечает. Проверь интернет и попробуй ещё раз.")
                }
            }
        }
        waitForAnswer()
        return (source.state
        |> deliverOnMainQueue).start(next: { state in
            guard !isFinished else {
                return
            }
            waitForAnswer()
            // In the own collection the count follows what is hidden or added here, so it proves nothing.
            expectedCount = isOwn ? 0 : max(expectedCount, Int(state.count ?? 0))
            guard case let .ready(canLoadMore, _) = state.dataState else {
                return
            }
            if expectedCount > flashgramProfileGiftsLimit {
                finish([], "В коллекции больше \(flashgramProfileGiftsLimit) подарков, это слишком много. Ничего не добавлено.")
            } else if canLoadMore {
                progress(state.gifts.count, expectedCount)
                source.loadMore()
            } else if state.gifts.isEmpty && !isOwn {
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

// MARK: - Owners and prices

/// The owner of a collectible from a wallet address or a name such as duck.ton; nil when the text is neither.
func flashgramNftOwner(_ text: String) -> StarGift.UniqueGift.Owner? {
    let name = text.lowercased()
    if name.range(of: "^[a-z0-9-]+(\\.[a-z0-9-]+)*\\.ton$", options: .regularExpression) != nil {
        return .name(name)
    }
    return WalletContext.transferAddress(from: text, preserveBounce: true).flatMap { .address($0) }
}

private func flashgramGift(_ gift: StarGift, ownedBy owner: StarGift.UniqueGift.Owner) -> StarGift {
    if case let .unique(unique) = gift {
        return .unique(flashgramLocalCopy(of: unique, owner: owner))
    }
    return gift
}

private func flashgramOwnerText(_ gift: StarGift.UniqueGift) -> String {
    switch gift.owner {
    case let .name(name):
        return name
    case let .address(address):
        return "\(address.prefix(4))…\(address.suffix(4))"
    default:
        return "профиль"
    }
}

/// Takes the sum from the local balance; what is wrong when it cannot.
private func flashgramSpend(context: AccountContext, amount: Int64, ton: Bool) -> String? {
    if amount == 0 {
        return nil
    }
    let accountPeerId = context.account.peerId
    let text: (Int64) -> String = { ton ? "\(flashgramGramText($0)) GRAM" : "\($0) ⭐" }
    guard let balance = flashgramLocalBalance(accountPeerId: accountPeerId, ton: ton) else {
        return "Сначала задай локальный баланс \(ton ? "GRAM" : "звёзд") в разделе «Деньги»."
    }
    guard balance >= amount else {
        return "Не хватает локального баланса: нужно \(text(amount)), есть \(text(balance))."
    }
    flashgramSetLocalBalance(accountPeerId: accountPeerId, ton: ton, value: balance - amount)
    if ton {
        context.tonContext?.load(force: true)
    } else {
        context.starsContext?.load(force: true)
    }
    return nil
}

// MARK: - Gifts of a profile

private enum FlashgramGiftFilter: CaseIterable {
    case all
    case generic
    case nft
    case pinned
    case hidden

    var title: String {
        switch self {
        case .all:
            return "все"
        case .generic:
            return "обычные"
        case .nft:
            return "только NFT"
        case .pinned:
            return "закреплённые"
        case .hidden:
            return "скрытые"
        }
    }

    func contains(_ gift: FlashgramProfileGift) -> Bool {
        switch self {
        case .all:
            return true
        case .generic:
            if case .generic = gift.gift {
                return true
            }
            return false
        case .nft:
            if case .unique = gift.gift {
                return true
            }
            return false
        case .pinned:
            return gift.isPinned
        case .hidden:
            return gift.isHidden
        }
    }
}

private struct FlashgramGiftListState {
    var filter: FlashgramGiftFilter = .all
    /// The ticked gifts, nil when none are being chosen.
    var selection: [String]?
}

private func flashgramGiftRowTitle(_ gift: FlashgramProfileGift) -> String {
    return (gift.isPinned ? "📌 " : "") + (gift.isHidden ? "🚫 " : "") + flashgramGiftTitle(gift.gift)
}

/// The gifts as the profile shows them: the pinned ones first.
private func flashgramShownGifts(accountPeerId: EnginePeer.Id, ownerPeerId: EnginePeer.Id) -> [FlashgramProfileGift] {
    let gifts = flashgramLoadProfileGifts(accountPeerId: accountPeerId, ownerPeerId: ownerPeerId)
    return gifts.filter { $0.isPinned } + gifts.filter { !$0.isPinned }
}

func flashgramGiftListController(context: AccountContext, owner: EnginePeer) -> ViewController {
    let accountPeerId = context.account.peerId
    let isOwn = owner.id == accountPeerId
    let state = Atomic<FlashgramGiftListState>(value: FlashgramGiftListState())

    return flashgramMenuController(context: context, title: isOwn ? "Мои подарки" : "Подарки профиля", rows: { host, rows in
        let value = state.with { $0 }
        let change: (@escaping (inout FlashgramGiftListState) -> Void) -> Void = { [weak host] f in
            let _ = state.modify { state in
                var state = state
                f(&state)
                return state
            }
            host?.refresh()
        }
        let allGifts = flashgramShownGifts(accountPeerId: accountPeerId, ownerPeerId: owner.id)
        let gifts = allGifts.filter { value.filter.contains($0) }

        if let selection = value.selection {
            let selected = allGifts.filter { selection.contains($0.uid) }
            let run: (@escaping ([FlashgramProfileGift]) -> Void) -> Void = { [weak host] f in
                if selected.isEmpty {
                    host?.message("Сначала отметь подарки.")
                } else {
                    f(selected)
                }
            }
            rows.header("Выбрано: \(selected.count)")
            rows.button("selectAll", "Выбрать все", {
                change { $0.selection = gifts.map { $0.uid } }
            })
            rows.button("moveSelected", "Переместить…", { [weak host] in
                run { selected in
                    if let host {
                        flashgramMoveGifts(context: context, host: host, owner: owner, uids: selected.map { $0.uid }, completion: {
                            change { $0.selection = nil }
                        })
                    }
                }
            })
            rows.button("transferSelected", "Передать…", { [weak host] in
                run { selected in
                    if let host {
                        flashgramTransferGifts(context: context, host: host, owner: owner, gifts: selected, completion: {
                            change { $0.selection = nil }
                        })
                    }
                }
            })
            rows.destructive("removeSelected", "Удалить…", { [weak host] in
                run { selected in
                    host?.confirm("Удалить выбранные подарки (\(selected.count))? Настоящие подарки не изменятся.", "Удалить", {
                        flashgramRemoveProfileGifts(uids: selected.map { $0.uid })
                        change { $0.selection = nil }
                    })
                }
            })
            rows.button("endSelection", "Снять выбор", {
                change { $0.selection = nil }
            })
        } else {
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
                rows.link("real", "Подарки из Telegram", "", { [weak host] in
                    host?.push(flashgramRealGiftsController(context: context))
                })
            }
        }

        rows.header("Локальные: \(gifts.count)")
        rows.link("filter", "Показывать", value.filter.title, { [weak host] in
            host?.choose("Какие подарки показать", FlashgramGiftFilter.allCases.map { filter in
                return (title: filter.title.prefix(1).uppercased() + filter.title.dropFirst(), isDestructive: false, action: {
                    change { $0.filter = filter }
                })
            })
        })
        if value.selection == nil && !gifts.isEmpty {
            rows.button("select", "Выбрать несколько…", {
                change { $0.selection = [] }
            })
            if allGifts.count > 1 {
                rows.button("order", "Порядок подарков…", { [weak host] in
                    host?.push(flashgramGiftOrderController(context: context, owner: owner))
                })
            }
        }
        if gifts.isEmpty {
            rows.text("empty", allGifts.isEmpty ? "Пока пусто." : "По этому фильтру ничего нет.")
        }
        for gift in gifts {
            let uid = gift.uid
            if let selection = value.selection {
                rows.check(uid, flashgramGiftRowTitle(gift), selection.contains(uid), {
                    change { state in
                        var selection = state.selection ?? []
                        if let index = selection.firstIndex(of: uid) {
                            selection.remove(at: index)
                        } else {
                            selection.append(uid)
                        }
                        state.selection = selection
                    }
                })
            } else {
                rows.link(uid, flashgramGiftRowTitle(gift), flashgramDateText(gift.date), { [weak host] in
                    host?.push(flashgramGiftController(context: context, uid: uid))
                })
            }
        }
        if value.selection == nil && !allGifts.isEmpty {
            rows.header("Очистка")
            rows.destructive("removeAll", "Удалить все локальные подарки", { [weak host] in
                host?.confirm("Удалить все локальные подарки этого профиля? Настоящие не изменятся.", "Удалить", {
                    flashgramRemoveProfileGifts(uids: flashgramLoadProfileGifts(accountPeerId: accountPeerId, ownerPeerId: owner.id).map { $0.uid })
                })
            })
        }
    })
}

private func flashgramGiftOrderController(context: AccountContext, owner: EnginePeer) -> ViewController {
    let accountPeerId = context.account.peerId
    return flashgramMenuController(context: context, title: "Порядок подарков", rows: { host, rows in
        rows.header("Порядок")
        rows.movable(host, flashgramShownGifts(accountPeerId: accountPeerId, ownerPeerId: owner.id).map { (id: $0.uid, title: flashgramGiftRowTitle($0)) }, moved: { uids in
            flashgramOrderProfileGifts(uids: uids)
        }, removed: { uid in
            flashgramRemoveProfileGifts(uids: [uid])
        })
        rows.text("footer", "Перетаскивай за полоски справа. Закреплённые всегда остаются в начале.")
    })
}

/// Moves the gifts to the start, to the end or before another gift of the profile.
private func flashgramMoveGifts(context: AccountContext, host: FlashgramMenuHost, owner: EnginePeer, uids: [String], completion: @escaping () -> Void) {
    let accountPeerId = context.account.peerId
    let rest: () -> [FlashgramProfileGift] = {
        return flashgramShownGifts(accountPeerId: accountPeerId, ownerPeerId: owner.id).filter { !uids.contains($0.uid) }
    }
    let apply: (Int) -> Void = { index in
        var order = rest().map { $0.uid }
        order.insert(contentsOf: uids, at: min(index, order.count))
        flashgramOrderProfileGifts(uids: order)
        completion()
    }
    host.choose("Куда переместить? Закреплённые останутся в начале.", [
        (title: "В начало списка", isDestructive: false, action: {
            apply(0)
        }),
        (title: "В конец списка", isDestructive: false, action: {
            apply(Int.max)
        }),
        (title: "Перед подарком…", isDestructive: false, action: { [weak host] in
            host?.push(flashgramMenuController(context: context, title: "Перед каким подарком?", rows: { host, rows in
                rows.header("Подарки")
                for (index, gift) in rest().enumerated() {
                    rows.link(gift.uid, flashgramGiftRowTitle(gift), flashgramDateText(gift.date), { [weak host] in
                        apply(index)
                        host?.close()
                    })
                }
            }))
        })
    ])
}

/// Gives local gifts to another profile of this device, for local stars when the user wants it.
private func flashgramTransferGifts(context: AccountContext, host: FlashgramMenuHost, owner: EnginePeer, gifts: [FlashgramProfileGift], completion: @escaping () -> Void) {
    let accountPeerId = context.account.peerId
    host.pickPeer("Кому передать", filter: [.onlyPrivateChats]) { [weak host] recipient in
        guard recipient.id != owner.id else {
            host?.message("Эти подарки уже у этого профиля.")
            return
        }
        let title = "Передача: \(gifts.count == 1 ? flashgramGiftTitle(gifts[0].gift) : "подарков \(gifts.count)") → \(recipient.id == accountPeerId ? "мне" : recipient.compactDisplayTitle)"
        let transfer: (Int64) -> Void = { price in
            if let problem = flashgramSpend(context: context, amount: price, ton: false) {
                host?.message(problem)
                return
            }
            let operationId = UUID().uuidString
            flashgramRemoveProfileGifts(uids: gifts.map { $0.uid })
            flashgramAddOperation(FlashgramOperation(uid: operationId, accountPeerId: accountPeerId, kind: .gifts, amount: -price, title: title, date: flashgramNow(), removedGifts: gifts))
            let deliveries = gifts.map { gift in
                return FlashgramGiftDelivery(operationId: operationId, accountPeerId: accountPeerId, gift: flashgramGift(gift.gift, ownedBy: .peerId(recipient.id)), senderPeerId: owner.id, recipientPeerId: recipient.id, text: nil, date: flashgramNow(), title: title)
            }
            host?.finish(flashgramDeliverGifts(account: context.account, deliveries: deliveries), next: { _ in
                completion()
                host?.message("Готово. Передача видна только на этом устройстве, её можно отменить в «Истории операций».")
            })
        }
        host?.choose("Передать подарков: \(gifts.count)", [
            (title: "Бесплатно", isDestructive: false, action: {
                transfer(0)
            }),
            (title: "За локальные звёзды…", isDestructive: false, action: {
                host?.edit("Цена передачи", "Сколько звёзд списать с локального баланса за все подарки.", value: "\(25 * gifts.count)", placeholder: "25", limit: 9, apply: { text in
                    guard let price = Int64(text), price >= 0 else {
                        return "Введи целое число от нуля."
                    }
                    transfer(price)
                    return nil
                })
            })
        ])
    }
}

/// Turns a local gift into local stars or GRAM.
private func flashgramSellGift(context: AccountContext, host: FlashgramMenuHost, gift: FlashgramProfileGift, completion: @escaping () -> Void) {
    let accountPeerId = context.account.peerId
    let sell: (Int64, Bool) -> Void = { [weak host] amount, ton in
        flashgramEnableLocalGifts()
        flashgramSetLocalBalance(accountPeerId: accountPeerId, ton: ton, value: (flashgramLocalBalance(accountPeerId: accountPeerId, ton: ton) ?? 0) + amount)
        flashgramRemoveProfileGifts(uids: [gift.uid])
        flashgramAddOperation(FlashgramOperation(accountPeerId: accountPeerId, kind: ton ? .gram : .stars, amount: amount, title: "Продажа: \(flashgramGiftTitle(gift.gift))", date: flashgramNow(), removedGifts: [gift]))
        context.starsContext?.load(force: true)
        context.tonContext?.load(force: true)
        completion()
        host?.message("Готово. Сумма на локальном балансе, продажу можно отменить в «Истории операций».")
    }
    host.choose("Продать на этом устройстве", [
        (title: "За звёзды…", isDestructive: false, action: { [weak host] in
            host?.edit("Цена в звёздах", "Придёт на локальный баланс.", value: "", placeholder: "1000", limit: 12, apply: { text in
                guard let amount = Int64(text), amount > 0 else {
                    return "Введи целое число больше нуля."
                }
                sell(amount, false)
                return nil
            })
        }),
        (title: "За GRAM…", isDestructive: false, action: { [weak host] in
            host?.edit("Цена в GRAM", "Придёт на локальный баланс.", value: "", placeholder: "1,5", limit: 24, apply: { text in
                guard let amount = flashgramParseGram(text), amount > 0 else {
                    return "Введи сумму больше нуля, например 1,5."
                }
                sell(amount, true)
                return nil
            })
        })
    ])
}

/// What the card of a local gift asks for, with the same dialogs as the gift's own screen. `completion` closes the card
/// once the gift is gone and returns the screen under it. The result keeps the dialogs working and must be held.
public func flashgramPerformGiftAction(context: AccountContext, uid: String, action: FlashgramGiftAction, controller: ViewController, completion: @escaping () -> ViewController?) -> AnyObject {
    let host = FlashgramMenuHost(context: context)
    host.attach(controller)
    guard let gift = flashgramProfileGift(uid: uid) else {
        host.message("Этого подарка больше нет в профиле.")
        return host
    }
    let finished: () -> Void = { [weak host] in
        if let next = completion() {
            host?.attach(next)
        }
    }
    switch action {
    case .transfer:
        host.run(context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: EnginePeer.Id(gift.ownerId))), next: { [weak host] owner in
            guard let host, let owner else {
                host?.message("Профиль ещё не загрузился. Попробуй ещё раз.")
                return
            }
            flashgramTransferGifts(context: context, host: host, owner: owner, gifts: [gift], completion: finished)
        })
    case .sell:
        flashgramSellGift(context: context, host: host, gift: gift, completion: finished)
    }
    return host
}

/// One local gift with everything that can be done with it.
func flashgramGiftController(context: AccountContext, uid: String) -> ViewController {
    let accountPeerId = context.account.peerId
    let peers = Atomic<[EnginePeer.Id: EnginePeer]>(value: [:])
    // Each profile is asked for once; one that is not on this device would be asked for on every change.
    let asked = Atomic<Set<EnginePeer.Id>>(value: [])

    return flashgramMenuController(context: context, title: "Подарок", rows: { host, rows in
        guard let gift = flashgramProfileGift(uid: uid) else {
            rows.text("gone", "Этого подарка больше нет в профиле.")
            return
        }
        let ownerPeerId = EnginePeer.Id(gift.ownerId)
        let senderPeerId = gift.senderId.flatMap { EnginePeer.Id($0) }
        let known = peers.with { $0 }
        let missing = [ownerPeerId, senderPeerId].compactMap { $0 }.filter { peerId in
            return known[peerId] == nil && !asked.with({ $0.contains(peerId) })
        }
        if !missing.isEmpty {
            let _ = asked.modify { $0.union(missing) }
            host.finish(combineLatest(missing.map { context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: $0)) }) |> take(1), next: { [weak host] loaded in
                let found = loaded.compactMap { $0 }
                let _ = peers.modify { peers in
                    var peers = peers
                    for peer in found {
                        peers[peer.id] = peer
                    }
                    return peers
                }
                host?.refresh()
            })
        }
        let update: (@escaping (inout FlashgramProfileGift) -> Void) -> Void = { f in
            flashgramUpdateProfileGift(uid: uid, { current in
                var current = current
                f(&current)
                return current
            })
        }
        /// The actions that need the profile the gift is in.
        let withOwner: (@escaping (FlashgramMenuHost, EnginePeer) -> Void) -> Void = { [weak host] f in
            guard let host, let owner = known[ownerPeerId] else {
                host?.message("Профиль ещё не загрузился. Попробуй ещё раз.")
                return
            }
            f(host, owner)
        }

        rows.header(flashgramGiftTitle(gift.gift))
        rows.toggle("pinned", "Закреплён в профиле", gift.isPinned, { value in
            update { $0.isPinned = value }
        })
        rows.toggle("shown", "Показывать в профиле", !gift.isHidden, { value in
            update { $0.isHidden = !value }
        })
        rows.link("move", "Переместить", "", {
            withOwner { host, owner in
                flashgramMoveGifts(context: context, host: host, owner: owner, uids: [uid], completion: {})
            }
        })

        rows.header("Данные")
        rows.link("sender", "От кого", senderPeerId.flatMap { known[$0]?.compactDisplayTitle } ?? (senderPeerId == nil ? "не указан" : "…"), { [weak host] in
            host?.choose("От кого", [
                (title: "Выбрать…", isDestructive: false, action: {
                    host?.pickPeer("От кого подарок", filter: [.onlyPrivateChats]) { peer in
                        update { $0.senderId = peer.id.toInt64() }
                    }
                }),
                (title: "Не указывать", isDestructive: false, action: {
                    update { $0.senderId = nil }
                })
            ])
        })
        rows.link("text", "Подпись", gift.text ?? "нет", { [weak host] in
            host?.edit("Подпись", "Пустое поле уберёт подпись.", value: gift.text ?? "", placeholder: "Подпись", limit: 255, apply: { text in
                update { $0.text = text.isEmpty ? nil : text }
                return nil
            })
        })
        rows.link("date", "Дата", flashgramDateText(gift.date), { [weak host] in
            host?.edit("Дата подарка", "Например 31.12.2026 18:30.", value: flashgramDateText(gift.date), placeholder: "31.12.2026 18:30", limit: 32, apply: { text in
                guard let date = flashgramParseDate(text) else {
                    return "Не разобрал дату. Пример: 31.12.2026 18:30."
                }
                update { $0.date = date }
                return nil
            })
        })
        if case let .unique(unique) = gift.gift {
            rows.link("owner", "Владелец NFT", flashgramOwnerText(unique), { [weak host] in
                host?.edit("Владелец NFT", "Адрес кошелька или имя вроде duck.ton. Пустое поле — этот профиль.", value: "", placeholder: "duck.ton", limit: 200, apply: { text in
                    guard let owner = text.isEmpty ? .peerId(ownerPeerId) : flashgramNftOwner(text) else {
                        return "Укажи адрес кошелька или имя, которое заканчивается на .ton."
                    }
                    update { $0.gift = .unique(flashgramLocalCopy(of: unique, owner: owner)) }
                    return nil
                })
            })
        }

        rows.header("Действия")
        switch gift.gift {
        case let .generic(generic):
            rows.button("upgrade", "Улучшить до NFT", { [weak host] in
                host?.setStatus("Улучшаю…")
                host?.run(flashgramAttributes(context: context, giftId: generic.id), next: { attributes in
                    host?.setStatus("")
                    switch flashgramUpgradeGift(accountPeerId: accountPeerId, uid: uid, attributes: attributes, price: 0) {
                    case let .success(upgraded):
                        host?.message("Готово: \(flashgramGiftTitle(upgraded.gift)). Он в списке подарков этого профиля.")
                    case .failure:
                        host?.message("Этого подарка больше нет в профиле.")
                    }
                })
            })
        case let .unique(unique):
            rows.button("wear", "Надеть как статус", {
                withOwner { host, owner in
                    guard flashgramWearGift(unique, peerId: ownerPeerId, title: owner.compactDisplayTitle) else {
                        host.message("У этого NFT не хватает данных для статуса.")
                        return
                    }
                    host.message("Готово. Снять можно в оформлении профиля: «Эмодзи-статус».")
                }
            })
        }
        if !host.status.isEmpty {
            rows.text("status", host.status)
        }
        rows.button("transfer", "Передать…", {
            withOwner { host, owner in
                flashgramTransferGifts(context: context, host: host, owner: owner, gifts: [gift], completion: {})
            }
        })
        rows.button("sell", "Продать…", { [weak host] in
            if let host {
                flashgramSellGift(context: context, host: host, gift: gift, completion: {})
            }
        })
        rows.destructive("remove", "Удалить", { [weak host] in
            host?.confirm("Удалить локальный подарок?", "Удалить", {
                flashgramRemoveProfileGifts(uids: [uid])
                host?.close()
            })
        })
        rows.text("footer", "Подарок есть только на этом устройстве. Настоящие подарки и деньги не меняются.")
    })
}

// MARK: - Real gifts

private struct FlashgramRealGiftsState {
    var gifts: [ProfileGiftsContext.State.StarGift]?
    var problem: String?
    var selection: [String] = []
}

/// The account's own gifts in Telegram: they can be hidden on this device and copied to other profiles. The gifts
/// themselves do not change.
func flashgramRealGiftsController(context: AccountContext) -> ViewController {
    let accountPeerId = context.account.peerId
    let state = Atomic<FlashgramRealGiftsState>(value: FlashgramRealGiftsState())
    let isStarted = Atomic<Bool>(value: false)

    return flashgramMenuController(context: context, title: "Подарки из Telegram", rows: { host, rows in
        let change: (@escaping (inout FlashgramRealGiftsState) -> Void) -> Void = { [weak host] f in
            let _ = state.modify { state in
                var state = state
                f(&state)
                return state
            }
            host?.refresh()
        }
        let load: () -> Void = { [weak host] in
            host?.setStatus("Загрузка подарков…")
            host?.run(flashgramLoadCollection(context: context, peerId: accountPeerId, isOwn: true, progress: { [weak host] loaded, _ in
                host?.setStatus("Загружено подарков: \(loaded)")
            }), next: { [weak host] result in
                host?.setStatus("")
                change {
                    // The list can move between two of its pages, and then a gift comes twice.
                    var keys = Set<String>()
                    $0.gifts = result.gifts.filter { gift in
                        guard let key = flashgramGiftKey(gift) else {
                            return false
                        }
                        return keys.insert(key).inserted
                    }
                    $0.problem = result.problem
                    $0.selection = []
                }
            })
        }
        if !isStarted.swap(true) {
            Queue.mainQueue().justDispatch(load)
        }

        let value = state.with { $0 }
        let hidden = flashgramLoadHiddenGifts(accountPeerId: accountPeerId)
        let hiddenKeys = Set(hidden.map { $0.key })
        let shown = (value.gifts ?? []).filter { !hiddenKeys.contains(flashgramGiftKey($0) ?? "") }
        let hidesAll = flashgramHidesRealGifts(accountPeerId: accountPeerId)

        rows.header("Все сразу")
        rows.toggle("hideReal", "Скрыть настоящие подарки", hidesAll, { value in
            flashgramEnableLocalGifts()
            flashgramSetHidesRealGifts(accountPeerId: accountPeerId, value: value)
            load()
        })
        rows.text("hideRealFooter", "Скрываются только в твоём профиле на этом устройстве. Другие люди видят их как обычно.")

        if !value.selection.isEmpty {
            let selected = shown.filter { value.selection.contains(flashgramGiftKey($0) ?? "") }
            rows.header("Выбрано: \(selected.count)")
            rows.button("hideSelected", "Скрыть у себя", {
                flashgramEnableLocalGifts()
                flashgramHideGifts(selected.compactMap { gift in
                    return flashgramGiftKey(gift).flatMap { FlashgramHiddenGift(accountPeerId: accountPeerId, key: $0, title: flashgramGiftTitle(gift.gift)) }
                })
                change { $0.selection = [] }
            })
            rows.button("copySelected", "Передать копии…", { [weak host] in
                if let host {
                    flashgramTransferCopies(context: context, host: host, gifts: selected, completion: {
                        change { $0.selection = [] }
                    })
                }
            })
            rows.button("endSelection", "Снять выбор", {
                change { $0.selection = [] }
            })
        }

        rows.header("В профиле: \(shown.count)")
        rows.button("reload", "Обновить список", load)
        if !host.status.isEmpty {
            rows.text("status", host.status)
        } else if let problem = value.problem {
            rows.text("problem", problem)
        } else if hidesAll {
            rows.text("allHidden", "Сейчас скрыты все. Выключи переключатель выше, чтобы выбирать подарки по одному.")
        } else if value.gifts != nil && shown.isEmpty {
            rows.text("empty", hidden.isEmpty ? "В профиле Telegram нет подарков." : "Все подарки скрыты.")
        }
        for gift in shown {
            guard let key = flashgramGiftKey(gift) else {
                continue
            }
            rows.check(key, flashgramGiftTitle(gift.gift), value.selection.contains(key), {
                change { state in
                    if let index = state.selection.firstIndex(of: key) {
                        state.selection.remove(at: index)
                    } else {
                        state.selection.append(key)
                    }
                }
            })
        }
        rows.text("footer", "Отметь подарки, чтобы скрыть их у себя или передать копии. Оригиналы остаются у тебя в Telegram.")

        if !hidden.isEmpty {
            rows.header("Скрытые: \(hidden.count)")
            rows.button("returnAll", "Вернуть все", {
                flashgramUnhideGifts(accountPeerId: accountPeerId, keys: hidden.map { $0.key })
                load()
            })
            for gift in hidden {
                rows.link("hidden\(gift.key)", gift.title, "вернуть", {
                    flashgramUnhideGifts(accountPeerId: accountPeerId, keys: [gift.key])
                    load()
                })
            }
        }
    })
}

/// Copies of real gifts go to another profile of this device, and the originals are hidden on it.
private func flashgramTransferCopies(context: AccountContext, host: FlashgramMenuHost, gifts: [ProfileGiftsContext.State.StarGift], completion: @escaping () -> Void) {
    let accountPeerId = context.account.peerId
    host.pickPeer("Кому передать копии", filter: [.onlyPrivateChats]) { [weak host] recipient in
        guard recipient.id != accountPeerId else {
            host?.message("Выбери другого получателя.")
            return
        }
        host?.confirm("Передать копии (\(gifts.count)) профилю «\(recipient.compactDisplayTitle)»?\n\nЭто видно только на этом устройстве. Оригиналы скроются у тебя здесь, а в Telegram останутся на месте.", "Передать", {
            let operationId = UUID().uuidString
            let title = "Передача копий: \(gifts.count == 1 ? flashgramGiftTitle(gifts[0].gift) : "подарков \(gifts.count)") → \(recipient.compactDisplayTitle)"
            let hidden = gifts.compactMap { gift in
                return flashgramGiftKey(gift).flatMap { FlashgramHiddenGift(accountPeerId: accountPeerId, key: $0, title: flashgramGiftTitle(gift.gift)) }
            }
            flashgramEnableLocalGifts()
            flashgramHideGifts(hidden)
            flashgramAddOperation(FlashgramOperation(uid: operationId, accountPeerId: accountPeerId, kind: .gifts, amount: 0, title: title, date: flashgramNow(), hiddenGiftKeys: hidden.map { $0.key }))
            let deliveries = gifts.map { gift in
                return FlashgramGiftDelivery(operationId: operationId, accountPeerId: accountPeerId, gift: flashgramGift(gift.gift, ownedBy: .peerId(recipient.id)), senderPeerId: accountPeerId, recipientPeerId: recipient.id, text: nil, date: flashgramNow(), title: title)
            }
            host?.finish(flashgramDeliverGifts(account: context.account, deliveries: deliveries), next: { _ in
                completion()
                host?.message("Готово. Отменить можно в «Истории операций», тогда оригиналы снова появятся.")
            })
        })
    }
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
                host?.finish(flashgramDeliverGifts(account: context.account, deliveries: [delivery]), next: { _ in
                    host?.message("Готово! \(flashgramGiftTitle(.unique(unique))) добавлен в Избранное и в твой профиль.")
                })
            }))
        }))
    })
}

private let flashgramCraftChance = 20

/// Crafting from the gifts of the own profile: they are used up, and it can fail.
func flashgramCraftController(context: AccountContext) -> ViewController {
    let accountPeerId = context.account.peerId
    let chosen = Atomic<[String]>(value: [])

    return flashgramMenuController(context: context, title: "Крафт", rows: { host, rows in
        let gifts = flashgramShownGifts(accountPeerId: accountPeerId, ownerPeerId: accountPeerId)
        let uids = chosen.with { $0 }
        let selected = gifts.filter { uids.contains($0.uid) }
        let chance = selected.count * flashgramCraftChance

        rows.header("Крафт")
        rows.text("about", "Отметь от 2 до 4 своих локальных подарков. Каждый даёт \(flashgramCraftChance) % шанса. Подарки сгорают и при неудаче, но операцию можно отменить в «Истории операций».")
        rows.button("craft", selected.count < 2 ? "Скрафтить" : "Скрафтить, шанс \(chance) %", { [weak host] in
            guard selected.count >= 2 else {
                host?.message("Отметь от 2 до 4 подарков.")
                return
            }
            host?.confirm("Использовать подарков: \(selected.count)? Шанс успеха \(chance) %.", "Скрафтить", {
                host?.setStatus("Крафт…")
                let base: Signal<StarGift.Gift?, NoError> = flashgramCatalogue(context)
                |> map { catalogue -> StarGift.Gift? in
                    return selected.compactMap { item -> StarGift.Gift? in
                        switch item.gift {
                        case let .generic(gift):
                            return gift
                        case let .unique(unique):
                            return catalogue.first(where: { $0.id == unique.giftId })
                        }
                    }.max(by: { $0.price < $1.price })
                }
                host?.run(base
                |> mapToSignal { gift -> Signal<(StarGift.Gift, [StarGift.UniqueGift.Attribute])?, NoError> in
                    guard let gift else {
                        return .single(nil)
                    }
                    return flashgramAttributes(context: context, giftId: gift.id)
                    |> map { attributes -> (StarGift.Gift, [StarGift.UniqueGift.Attribute])? in
                        return (gift, attributes)
                    }
                }, next: { result in
                    host?.setStatus("")
                    guard let (gift, attributes) = result else {
                        host?.message("В каталоге Telegram нет данных об этих NFT. Добавь хотя бы один обычный подарок.")
                        return
                    }
                    let _ = chosen.swap([])
                    flashgramRemoveProfileGifts(uids: selected.map { $0.uid })
                    if Int.random(in: 1 ... 100) > chance {
                        flashgramAddOperation(FlashgramOperation(accountPeerId: accountPeerId, kind: .gifts, amount: 0, title: "Крафт — неудача", date: flashgramNow(), removedGifts: selected))
                        host?.message("Неудача: подарки сгорели. Вернуть их можно отменой в «Истории операций».")
                        return
                    }
                    let unique = flashgramMakeLocalNft(from: gift, attributes: flashgramRandomLook(attributes), number: Int32.random(in: 1 ... 99999), ownerPeerId: accountPeerId)
                    let title = flashgramGiftTitle(.unique(unique))
                    let added = flashgramAppendProfileGifts([FlashgramProfileGift(accountPeerId: accountPeerId, ownerPeerId: accountPeerId, gift: .unique(unique), date: flashgramNow())])
                    flashgramAddOperation(FlashgramOperation(accountPeerId: accountPeerId, kind: .gifts, amount: 0, title: "Крафт: \(title)", date: flashgramNow(), giftUids: added, removedGifts: selected))
                    host?.message("Готово! \(title) добавлен в твой профиль.")
                })
            })
        })
        if !host.status.isEmpty {
            rows.text("status", host.status)
        }

        rows.button("craftCatalogue", "Скрафтить из каталога: 2 подарка → NFT…", { [weak host] in
            if let host {
                flashgramCraft(context: context, host: host)
            }
        })
        rows.text("craftCatalogueFooter", "Свои подарки для этого не нужны, крафт из каталога всегда удачный.")

        rows.header("Мои подарки: \(selected.count) из 4")
        if gifts.isEmpty {
            rows.text("empty", "Пока пусто. Добавь себе подарки или купи их в маркете за локальный баланс.")
            rows.button("addOwn", "Добавить себе…", { [weak host] in
                host?.openOwnPeer { peer in
                    host?.push(flashgramGiftFormController(context: context, owner: peer))
                }
            })
        }
        for gift in gifts {
            let uid = gift.uid
            rows.check(uid, flashgramGiftRowTitle(gift), uids.contains(uid), { [weak host] in
                let _ = chosen.modify { uids in
                    if uids.contains(uid) {
                        return uids.filter { $0 != uid }
                    }
                    return uids.count < 4 ? uids + [uid] : uids
                }
                host?.refresh()
            })
        }
    })
}

// MARK: - Waiting gifts and history

extension FlashgramOperation {
    var concernsGifts: Bool {
        return self.kind == .gifts || !self.giftUids.isEmpty || !self.removedGifts.isEmpty
    }
}

private enum FlashgramHistoryFilter: CaseIterable {
    case all
    case scheduled
    case generic
    case nft
    case purchases
    case sales
    case transfers
    case upgrades
    case crafts
    case copies

    var title: String {
        switch self {
        case .all:
            return "Все операции"
        case .scheduled:
            return "Отложенные"
        case .generic:
            return "Обычные подарки"
        case .nft:
            return "Только NFT"
        case .purchases:
            return "Покупки"
        case .sales:
            return "Продажи"
        case .transfers:
            return "Передачи"
        case .upgrades:
            return "Улучшения"
        case .crafts:
            return "Крафт"
        case .copies:
            return "Копирование"
        }
    }

    // The titles are made here, and a collectible's always has its diamond.
    func contains(title: String) -> Bool {
        switch self {
        case .all:
            return true
        case .scheduled:
            return false
        case .generic:
            return !title.contains("💎") && !title.hasPrefix("Копирование")
        case .nft:
            return title.contains("💎")
        case .purchases:
            return title.hasPrefix("Покупка")
        case .sales:
            return title.hasPrefix("Продажа")
        case .transfers:
            return title.hasPrefix("Передача")
        case .upgrades:
            return title.hasPrefix("Улучшение")
        case .crafts:
            return title.hasPrefix("Крафт")
        case .copies:
            return title.hasPrefix("Копирование")
        }
    }
}

private func flashgramAddScheduledRow(context: AccountContext, host: FlashgramMenuHost, rows: FlashgramMenuRows, item: FlashgramGiftDelivery) {
    let accountPeerId = context.account.peerId
    let uid = item.uid
    let update: (@escaping (inout FlashgramGiftDelivery) -> Void) -> Void = { f in
        flashgramUpdateScheduledGift(uid: uid, { current in
            var current = current
            f(&current)
            return current
        })
    }
    rows.link("scheduled\(uid)", flashgramGiftTitle(item.gift), flashgramDateText(item.date), { [weak host] in
        var options: [(title: String, isDestructive: Bool, action: () -> Void)] = [
            (title: "Доставить сейчас", isDestructive: false, action: {
                flashgramRemoveScheduledGift(uid: uid)
                var delivery = item
                delivery.date = flashgramNow()
                host?.finish(flashgramDeliverGifts(account: context.account, deliveries: [delivery]), next: { _ in
                    host?.message("Готово.")
                })
            }),
            (title: "Изменить дату", isDestructive: false, action: {
                host?.edit("Дата и время", flashgramDateHint, value: flashgramDateText(item.date), placeholder: "+10м", limit: 32, apply: { text in
                    guard let date = flashgramParseDate(text), date > flashgramNow() else {
                        return "Нужна будущая дата. \(flashgramDateHint)"
                    }
                    update { $0.date = date }
                    return nil
                })
            }),
            (title: "Изменить получателя", isDestructive: false, action: {
                host?.pickPeer("Кому подарок", filter: [.onlyPrivateChats]) { peer in
                    update { delivery in
                        delivery.recipientId = peer.id.toInt64()
                        if peer.id != accountPeerId {
                            delivery.senderId = accountPeerId.toInt64()
                        } else if delivery.senderId == accountPeerId.toInt64() {
                            delivery.senderId = nil
                        }
                        if case let .unique(unique) = delivery.gift, case .peerId = unique.owner {
                            delivery.gift = .unique(flashgramLocalCopy(of: unique, ownerPeerId: peer.id))
                        }
                    }
                }
            })
        ]
        if item.recipientId == accountPeerId.toInt64() {
            options.append((title: "Изменить отправителя", isDestructive: false, action: {
                host?.pickPeer("От кого подарок", filter: [.onlyPrivateChats]) { peer in
                    update { $0.senderId = peer.id == accountPeerId ? nil : peer.id.toInt64() }
                }
            }))
        }
        options.append((title: "Изменить подпись", isDestructive: false, action: {
            host?.edit("Подпись", "Пустое поле уберёт подпись.", value: item.text ?? "", placeholder: "Подпись", limit: 255, apply: { text in
                update { $0.text = text.isEmpty ? nil : text }
                return nil
            })
        }))
        options.append((title: "Убрать из очереди", isDestructive: true, action: {
            flashgramRemoveScheduledGift(uid: uid)
        }))
        host?.choose(item.title, options)
    })
}

func flashgramHistoryController(context: AccountContext) -> ViewController {
    let accountPeerId = context.account.peerId
    let filter = Atomic<FlashgramHistoryFilter>(value: .all)
    return flashgramMenuController(context: context, title: "История операций", rows: { host, rows in
        let currentFilter = filter.with { $0 }
        rows.header("Показывать")
        rows.link("filter", currentFilter.title, "", { [weak host] in
            host?.choose("Какие операции показать", FlashgramHistoryFilter.allCases.map { value in
                return (title: value.title, isDestructive: false, action: {
                    let _ = filter.swap(value)
                    host?.refresh()
                })
            })
        })

        let scheduled = flashgramLoadScheduledGifts(accountPeerId: accountPeerId)
        if currentFilter == .all || currentFilter == .scheduled {
            if !scheduled.isEmpty {
                rows.header("Отложено: \(scheduled.count)")
                for item in scheduled {
                    flashgramAddScheduledRow(context: context, host: host, rows: rows, item: item)
                }
                rows.text("scheduledFooter", "Если приложение было закрыто, просроченные подарки появятся после запуска.")
            } else if currentFilter == .scheduled {
                rows.text("noScheduled", "Отложенных подарков нет.")
            }
        }
        if currentFilter != .scheduled {
            rows.header("Подарки")
            let operations = flashgramLoadOperations(accountPeerId: accountPeerId).filter { $0.concernsGifts && currentFilter.contains(title: $0.title) }
            if operations.count > 1 {
                rows.button("order", "Порядок операций…", { [weak host] in
                    host?.push(flashgramOperationOrderController(context: context, contains: { $0.concernsGifts }))
                })
            }
            if operations.isEmpty {
                rows.text("empty", currentFilter == .all ? "Пока пусто." : "По этому фильтру ничего нет.")
            }
            for operation in operations {
                let uid = operation.uid
                rows.link(uid, operation.title, flashgramDateText(operation.date), { [weak host] in
                    host?.push(flashgramGiftOperationController(context: context, uid: uid))
                })
            }
        }
    })
}

/// A gift operation: what it did, who took part, and its fields that can be changed.
private func flashgramGiftOperationController(context: AccountContext, uid: String) -> ViewController {
    let accountPeerId = context.account.peerId
    return flashgramMenuController(context: context, title: "Операция", rows: { host, rows in
        let operations = flashgramLoadOperations(accountPeerId: accountPeerId)
        guard let operation = operations.first(where: { $0.uid == uid }) else {
            rows.text("gone", "Этой операции больше нет.")
            return
        }
        let gifts = operation.giftUids.compactMap { flashgramProfileGift(uid: $0) }

        rows.header("Операция")
        rows.text("title", operation.title)
        if operation.amount != 0 {
            let amount = operation.kind == .gram ? "\(flashgramGramText(operation.amount)) GRAM" : "\(operation.amount) ⭐"
            rows.text("amount", operation.amount < 0 ? "Списано с локального баланса: \(amount.dropFirst())" : "Пришло на локальный баланс: \(amount)")
        }
        let waiting = flashgramLoadScheduledGifts(accountPeerId: accountPeerId).filter { $0.operationId == uid }
        if let next = waiting.first, let last = waiting.last {
            rows.header("Серия подарков")
            rows.text("series", "Пришло: \(operation.giftUids.count) из \(operation.giftUids.count + waiting.count). Следующий — \(flashgramDateText(next.date)), последний — \(flashgramDateText(last.date)).")
            rows.destructive("stop", "Остановить серию", { [weak host] in
                host?.confirm("Остановить серию? Пришедшие подарки останутся, остальных (\(waiting.count)) не будет.", "Остановить", {
                    flashgramStopSeries(accountPeerId: accountPeerId, operationId: uid)
                    context.starsContext?.load(force: true)
                    context.tonContext?.load(force: true)
                })
            })
        }
        if !gifts.isEmpty {
            rows.header("Результат: \(gifts.count)")
            for gift in gifts {
                let giftUid = gift.uid
                rows.link("gift\(giftUid)", flashgramGiftTitle(gift.gift), flashgramDateText(gift.date), { [weak host] in
                    host?.push(flashgramGiftController(context: context, uid: giftUid))
                })
            }
        }
        if !operation.removedGifts.isEmpty {
            rows.header("Использованы: \(operation.removedGifts.count)")
            rows.text("removed", operation.removedGifts.map { flashgramGiftTitle($0.gift) }.joined(separator: "\n"))
        }

        // A copied collection has many dates and no cards, so only its gifts are edited.
        if let first = gifts.first, gifts.count == operation.giftUids.count, !operation.title.hasPrefix("Копирование"), Set(gifts.map { $0.ownerId }).count == 1 {
            let recipientPeerId = EnginePeer.Id(first.ownerId)
            let senderPeerId = first.senderId.flatMap { EnginePeer.Id($0) }
            let apply: (EnginePeer.Id?, EnginePeer.Id, Int32, String?) -> Void = { [weak host] sender, recipient, date, text in
                host?.finish(flashgramChangeGifts(account: context.account, operation: operation, senderPeerId: sender, recipientPeerId: recipient, date: date, text: text), next: { _ in
                    host?.refresh()
                })
            }
            let firstDate = gifts.map { $0.date }.min() ?? first.date
            rows.header("Изменить")
            rows.button("recipient", "Получатель…", { [weak host] in
                host?.pickPeer("Кому подарок", filter: [.onlyPrivateChats]) { peer in
                    let sender = peer.id == accountPeerId && senderPeerId == accountPeerId ? nil : senderPeerId
                    apply(sender, peer.id, firstDate, first.text)
                }
            })
            if recipientPeerId == accountPeerId {
                rows.button("sender", "Отправитель…", { [weak host] in
                    host?.pickPeer("От кого подарок", filter: [.onlyPrivateChats]) { peer in
                        apply(peer.id == accountPeerId ? nil : peer.id, recipientPeerId, firstDate, first.text)
                    }
                })
            }
            rows.link("date", "Дата", flashgramDateText(firstDate), { [weak host] in
                host?.edit("Дата", "Например 31.12.2026 18:30.", value: flashgramDateText(firstDate), placeholder: "31.12.2026 18:30", limit: 32, apply: { text in
                    guard let date = flashgramParseDate(text) else {
                        return "Не разобрал дату. Пример: 31.12.2026 18:30."
                    }
                    apply(senderPeerId, recipientPeerId, date, first.text)
                    return nil
                })
            })
            rows.link("text", "Подпись", first.text ?? "нет", { [weak host] in
                host?.edit("Подпись", "Пустое поле уберёт подпись.", value: first.text ?? "", placeholder: "Подпись", limit: 255, apply: { text in
                    apply(senderPeerId, recipientPeerId, firstDate, text.isEmpty ? nil : text)
                    return nil
                })
            })
            rows.text("editFooter", "Карточка в чате и подарок в профиле меняются вместе.")
        }

        rows.header("Действия")
        rows.destructive("undo", "Отменить операцию", { [weak host] in
            // A gift that went further can only come back from the last operation with it.
            let isUsedLater = operations.contains(where: { other in
                return other.uid != uid && other.removedGifts.contains(where: { operation.giftUids.contains($0.uid) })
            })
            if isUsedLater {
                host?.message("Подарок из этой операции уже передан, продан или улучшен. Сначала отмени более позднюю операцию.")
                return
            }
            host?.confirm("Отменить эту операцию? Её подарки и карточки исчезнут, использованные подарки и списания вернутся.", "Отменить операцию", {
                host?.finish(flashgramUndoOperation(account: context.account, operation: operation), next: { _ in
                    context.starsContext?.load(force: true)
                    context.tonContext?.load(force: true)
                    host?.close()
                })
            })
        })
        rows.button("remove", "Убрать запись", { [weak host] in
            flashgramRemoveOperation(uid: uid)
            host?.close()
        })
    })
}

/// The user's own order of the operations that `contains` picks.
func flashgramOperationOrderController(context: AccountContext, contains: @escaping (FlashgramOperation) -> Bool) -> ViewController {
    let accountPeerId = context.account.peerId
    return flashgramMenuController(context: context, title: "Порядок операций", rows: { host, rows in
        rows.header("Порядок")
        rows.movable(host, flashgramLoadOperations(accountPeerId: accountPeerId).filter(contains).map { (id: $0.uid, title: $0.title) }, moved: { uids in
            flashgramOrderOperations(accountPeerId: accountPeerId, uids: uids)
        }, removed: { uid in
            flashgramRemoveOperation(uid: uid)
        })
        rows.text("footer", "Перетаскивай за полоски справа. Удаление убирает только запись. Новые операции встают в начало.")
        if flashgramHasOperationOrder(accountPeerId: accountPeerId) {
            rows.header("Сброс")
            rows.button("byDate", "Вернуть порядок по дате", {
                flashgramOrderOperations(accountPeerId: accountPeerId, uids: nil)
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
        rows.button("craftOwn", "Крафт подарков…", { [weak host] in
            host?.push(flashgramCraftController(context: context))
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
        rows.link("real", "Подарки из Telegram", flashgramLoadHiddenGifts(accountPeerId: host.accountPeerId).isEmpty ? "" : "скрыто \(flashgramLoadHiddenGifts(accountPeerId: host.accountPeerId).count)", { [weak host] in
            host?.push(flashgramRealGiftsController(context: context))
        })
        rows.link("history", "История операций", "\(flashgramLoadOperations(accountPeerId: host.accountPeerId).filter { $0.concernsGifts }.count)", { [weak host] in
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
