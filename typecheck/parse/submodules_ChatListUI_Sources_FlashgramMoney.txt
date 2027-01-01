import Foundation
import UIKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramCore
import LocalizedPeerData
import PresentationDataUtils
import QrCodeUI
import WalletContext

// Flashgram: the balances shown instead of the real ones, with a history. Gifts and Premium bought with them appear on
// this device only.

private func flashgramAmountText(_ amount: Int64, ton: Bool) -> String {
    return ton ? "\(flashgramGramText(amount)) GRAM" : "\(amount) ⭐"
}

private func flashgramParseAmount(_ text: String, ton: Bool) -> Int64? {
    if ton {
        return flashgramParseGram(text)
    }
    guard let value = Int64(text), value >= 0, value <= 1_000_000_000_000 else {
        return nil
    }
    return value
}

private func flashgramReloadBalance(context: AccountContext, ton: Bool) {
    if ton {
        context.tonContext?.load(force: true)
    } else {
        context.starsContext?.load(force: true)
    }
}

/// Changes the local balance; false when it would become less than zero.
private func flashgramChangeBalance(context: AccountContext, ton: Bool, by amount: Int64) -> Bool {
    let accountPeerId = context.account.peerId
    let updated = (flashgramLocalBalance(accountPeerId: accountPeerId, ton: ton) ?? 0) + amount
    guard updated >= 0 else {
        return false
    }
    flashgramEnableLocalGifts()
    flashgramSetLocalBalance(accountPeerId: accountPeerId, ton: ton, value: updated)
    flashgramReloadBalance(context: context, ton: ton)
    return true
}

private func flashgramSignedAmountText(_ amount: Int64, ton: Bool) -> String {
    return (amount > 0 ? "+" : "") + flashgramAmountText(amount, ton: ton)
}

private func flashgramAddBalanceRows(context: AccountContext, host: FlashgramMenuHost, rows: FlashgramMenuRows, ton: Bool) {
    let accountPeerId = context.account.peerId
    let id = ton ? "gram" : "stars"
    let name = ton ? "GRAM" : "звёзд"
    let kind: FlashgramOperation.Kind = ton ? .gram : .stars
    let balance = flashgramLocalBalance(accountPeerId: accountPeerId, ton: ton)

    rows.header(ton ? "GRAM" : "Звёзды")
    rows.link("\(id)Balance", "Баланс \(name)", balance.flatMap { flashgramAmountText($0, ton: ton) } ?? "настоящий", { [weak host] in
        host?.edit("Баланс \(name)", ton ? "До 9 знаков после запятой. Пустое поле вернёт настоящий баланс." : "Целое число. Пустое поле вернёт настоящий баланс.", value: balance.flatMap { ton ? flashgramGramText($0) : "\($0)" } ?? "", placeholder: ton ? "1,5" : "100000", limit: 24, apply: { text in
            if text.isEmpty {
                flashgramSetLocalBalance(accountPeerId: accountPeerId, ton: ton, value: nil)
                flashgramReloadBalance(context: context, ton: ton)
                return nil
            }
            guard let value = flashgramParseAmount(text, ton: ton) else {
                return ton ? "Введи число, например 1000 или 1,5." : "Введи целое число от нуля."
            }
            let difference = value - (flashgramLocalBalance(accountPeerId: accountPeerId, ton: ton) ?? 0)
            flashgramEnableLocalGifts()
            flashgramSetLocalBalance(accountPeerId: accountPeerId, ton: ton, value: value)
            if difference != 0 {
                flashgramAddOperation(FlashgramOperation(accountPeerId: accountPeerId, kind: kind, amount: difference, title: difference > 0 ? "Пополнение" : "Списание", date: flashgramNow()))
            }
            flashgramReloadBalance(context: context, ton: ton)
            return nil
        })
    })
    if ton {
        rows.link("gramAddress", "Адрес кошелька", flashgramStoredWalletAddress(accountPeerId: accountPeerId).flatMap { "\($0.prefix(4))…\($0.suffix(4))" } ?? "настоящий", { [weak host] in
            if let host {
                flashgramOpenAddressOptions(context: context, host: host)
            }
        })
        rows.button("gramTransfer", "Перевести GRAM…", { [weak host] in
            host?.push(flashgramTransferController(context: context, address: nil, openReal: nil))
        })
    }
    rows.button("\(id)Add", "Добавить операцию…", { [weak host] in
        host?.edit("Операция \(name)", "Сумма со знаком, затем дата и комментарий по желанию.", value: "", placeholder: ton ? "+1,5 31.12.2026 Подарок" : "+100 31.12.2026 Подарок", apply: { text in
            var words = text.components(separatedBy: " ").filter { !$0.isEmpty }
            guard let amountText = words.first, let sign = amountText.first, sign == "+" || sign == "-", let magnitude = flashgramParseAmount(String(amountText.dropFirst()), ton: ton), magnitude > 0 else {
                return ton ? "Начни с суммы: +1,5 или -2." : "Начни с суммы: +100 или -25."
            }
            words.removeFirst()
            var date = flashgramNow()
            for count in [2, 1] where words.count >= count {
                if let parsed = flashgramParseDate(words.prefix(count).joined(separator: " ")) {
                    date = parsed
                    words.removeFirst(count)
                    break
                }
            }
            let amount = sign == "-" ? -magnitude : magnitude
            guard flashgramChangeBalance(context: context, ton: ton, by: amount) else {
                return "Баланс не может стать меньше нуля."
            }
            flashgramAddOperation(FlashgramOperation(accountPeerId: accountPeerId, kind: kind, amount: amount, title: words.isEmpty ? (amount > 0 ? "Пополнение" : "Списание") : words.joined(separator: " "), date: date))
            return nil
        })
    })
    // Gifts are paid in stars when they were not paid in GRAM.
    let isShown: (FlashgramOperation) -> Bool = { operation in
        return operation.kind == kind || (!ton && operation.kind == .gifts && operation.amount != 0)
    }
    let operations = flashgramLoadOperations(accountPeerId: accountPeerId).filter(isShown)
    if operations.count > 1 {
        rows.button("\(id)Order", "Порядок операций…", { [weak host] in
            host?.push(flashgramOperationOrderController(context: context, contains: isShown))
        })
    }
    for operation in operations {
        let uid = operation.uid
        rows.link(uid, operation.title, "\(flashgramSignedAmountText(operation.amount, ton: ton)) · \(flashgramDateText(operation.date))", { [weak host] in
            host?.push(flashgramOperationController(context: context, uid: uid))
        })
    }
}

func flashgramMoneyController(context: AccountContext) -> ViewController {
    return flashgramMenuController(context: context, title: "Деньги", rows: { host, rows in
        flashgramAddBalanceRows(context: context, host: host, rows: rows, ton: false)
        flashgramAddBalanceRows(context: context, host: host, rows: rows, ton: true)
        rows.header("Потратить")
        rows.button("buyPremium", "Купить Telegram Premium…", { [weak host] in
            if let host {
                flashgramOfferPremium(context: context, host: host)
            }
        })
        rows.link("decorateCard", "Украсить карту GRAM", "", { [weak host] in
            flashgramEnableLocalGifts()
            host?.push(context.sharedContext.makeWalletScreen(context: context, opensCollectibles: true))
        })
        rows.text("footer", "Этими звёздами и GRAM можно купить подарки, NFT из маркета и Premium. Всё куплено только на этом устройстве: настоящие деньги не списываются, в Telegram ничего не отправляется. Карту украшают твои NFT: удержи NFT под картой или перетащи его на неё.")
    })
}

/// Premium for the own profile or as a gift, paid from the balances of this device.
func flashgramOfferPremium(context: AccountContext, host: FlashgramMenuHost) {
    guard flashgramPaysLocally(context: context) else {
        host.message("Сначала задай баланс звёзд или GRAM в «Деньги».")
        return
    }
    let chooseTerm: (EnginePeer.Id) -> Void = { [weak host] recipientPeerId in
        host?.choose("На сколько", [(1, "1 месяц"), (3, "3 месяца"), (6, "6 месяцев"), (12, "1 год")].map { term in
            return (title: term.1, isDestructive: false, action: {
                flashgramPresentPremiumPurchase(context: context, recipientPeerId: recipientPeerId, months: Int32(term.0), stars: nil, text: nil, openReal: nil, present: { alert in
                    host?.present(alert)
                }, push: { screen in
                    host?.push(screen)
                }, started: {}, finished: { isBought in
                    if !isBought {
                        host?.message("Не получилось: баланс изменился. Попробуй ещё раз.")
                    } else if recipientPeerId == context.account.peerId {
                        host?.message("Готово. Значок Premium уже в твоём профиле на этом устройстве.")
                    } else {
                        host?.message("Готово. Карточка Premium появилась в чате только у тебя.")
                    }
                })
            })
        })
    }
    host.choose("Кому Premium", [
        (title: "Мне", isDestructive: false, action: {
            chooseTerm(context.account.peerId)
        }),
        (title: "Другому человеку…", isDestructive: false, action: { [weak host] in
            host?.pickPeer("Кому Premium", filter: [.onlyPrivateChats]) { peer in
                // The list of chats is closing.
                Queue.mainQueue().after(0.5) {
                    chooseTerm(peer.id)
                }
            }
        })
    ])
}

// MARK: - Address

/// Asks for a wallet address: typed, or from a QR code.
private func flashgramScanAddress(context: AccountContext, host: FlashgramMenuHost, completion: @escaping (String) -> Void) {
    let scanner = QrCodeScanScreen(context: context, subject: .customValidated(info: "Наведи камеру на QR-код кошелька", validate: { value in
        return WalletContext.transferAddress(from: value) != nil
    }))
    scanner.completion = { [weak scanner] value in
        guard let value, let address = WalletContext.transferAddress(from: value, preserveBounce: true) else {
            return
        }
        Queue.mainQueue().after(0.15) {
            scanner?.dismiss()
            completion(address)
        }
    }
    host.push(scanner)
}

private func flashgramOpenAddressOptions(context: AccountContext, host: FlashgramMenuHost) {
    let accountPeerId = context.account.peerId
    let stored = flashgramStoredWalletAddress(accountPeerId: accountPeerId)
    let apply: (String?) -> Void = { address in
        if address != nil {
            flashgramEnableLocalGifts()
        }
        flashgramSetWalletAddress(accountPeerId: accountPeerId, address: address)
    }
    var options: [(title: String, isDestructive: Bool, action: () -> Void)] = [
        (title: "Ввести адрес", isDestructive: false, action: { [weak host] in
            host?.edit("Адрес на карточке", "Адрес GRAM целиком, без имени .ton. Пустое поле вернёт настоящий.", value: stored ?? "", placeholder: "UQ…", limit: 200, apply: { text in
                if text.isEmpty {
                    apply(nil)
                    return nil
                }
                guard let address = WalletContext.transferAddress(from: text, preserveBounce: true) else {
                    return "Это не адрес GRAM. Он начинается с UQ или EQ, в нём 48 знаков."
                }
                apply(address)
                return nil
            })
        }),
        (title: "Сканировать QR-код", isDestructive: false, action: { [weak host] in
            if let host {
                flashgramScanAddress(context: context, host: host, completion: apply)
            }
        })
    ]
    if let stored {
        options.append((title: "Показать QR-код", isDestructive: false, action: { [weak host] in
            host?.push(context.sharedContext.makeWalletReceiveScreen(context: context, address: stored))
        }))
        options.append((title: "Вернуть настоящий", isDestructive: true, action: {
            apply(nil)
        }))
    }
    host.choose("Адрес видно на карточке кошелька и в её QR-коде только на этом устройстве. Покупка GRAM на такой QR-код отключена. Не давай этот адрес для настоящих переводов: деньги придут его владельцу, а не тебе.", options)
}

// MARK: - Transfer

private struct FlashgramTransferForm {
    var peer: EnginePeer?
    var address: String?
    var amount: Int64?
    var comment: String = ""
}

/// A transfer of the balance shown on this device: it changes that balance and the history, nothing is sent.
func flashgramTransferController(context: AccountContext, address: String?, openReal: (() -> Void)?) -> ViewController {
    let accountPeerId = context.account.peerId
    let form = Atomic<FlashgramTransferForm>(value: FlashgramTransferForm(address: address.flatMap { WalletContext.transferAddress(from: $0, preserveBounce: true) ?? $0 }))

    return flashgramMenuController(context: context, title: "Перевод GRAM", rows: { host, rows in
        let value = form.with { $0 }
        let balance = flashgramLocalBalance(accountPeerId: accountPeerId, ton: true)
        let change: (@escaping (inout FlashgramTransferForm) -> Void) -> Void = { [weak host] f in
            let _ = form.modify { form in
                var form = form
                f(&form)
                return form
            }
            host?.refresh()
        }

        rows.header("Кому")
        rows.link("recipient", "Получатель", value.peer?.compactDisplayTitle ?? value.address.flatMap { "\($0.prefix(4))…\($0.suffix(4))" } ?? "выбрать", { [weak host] in
            host?.choose("Кому перевести", [
                (title: "Человек…", isDestructive: false, action: {
                    host?.pickPeer("Кому перевести", filter: [.onlyPrivateChats]) { peer in
                        guard peer.id != accountPeerId else {
                            host?.message("Выбери другого человека.")
                            return
                        }
                        change {
                            $0.peer = peer
                            $0.address = nil
                        }
                    }
                }),
                (title: "Адрес кошелька…", isDestructive: false, action: {
                    host?.edit("Адрес кошелька", "Адрес GRAM целиком.", value: value.address ?? "", placeholder: "UQ…", limit: 200, apply: { text in
                        guard let address = WalletContext.transferAddress(from: text, preserveBounce: true) else {
                            return "Это не адрес GRAM. Он начинается с UQ или EQ, в нём 48 знаков."
                        }
                        change {
                            $0.peer = nil
                            $0.address = address
                        }
                        return nil
                    })
                }),
                (title: "Сканировать QR-код", isDestructive: false, action: {
                    if let host {
                        flashgramScanAddress(context: context, host: host, completion: { address in
                            change {
                                $0.peer = nil
                                $0.address = address
                            }
                        })
                    }
                })
            ])
        })

        rows.header("Перевод")
        rows.link("amount", "Сумма", value.amount.flatMap { "\(flashgramGramText($0)) GRAM" } ?? "указать", { [weak host] in
            host?.edit("Сумма в GRAM", "На локальном балансе \(flashgramGramText(balance ?? 0)) GRAM.", value: value.amount.flatMap { flashgramGramText($0) } ?? "", placeholder: "1,5", limit: 24, apply: { text in
                guard let amount = flashgramParseGram(text), amount > 0 else {
                    return "Введи сумму больше нуля, например 1,5."
                }
                change { $0.amount = amount }
                return nil
            })
        })
        rows.link("comment", "Комментарий", value.comment.isEmpty ? "нет" : value.comment, { [weak host] in
            host?.edit("Комментарий", "Виден только в твоей истории.", value: value.comment, placeholder: "Комментарий", limit: 120, apply: { text in
                change { $0.comment = text }
                return nil
            })
        })
        rows.text("balance", balance.flatMap { "Локальный баланс: \(flashgramGramText($0)) GRAM." } ?? "Локальный баланс не задан. Укажи его в разделе «Деньги».")

        rows.header("Готово")
        rows.button("submit", "Перевести", { [weak host] in
            let value = form.with { $0 }
            guard let recipient = value.peer?.compactDisplayTitle ?? value.address else {
                host?.message("Выбери, кому перевести.")
                return
            }
            guard let amount = value.amount else {
                host?.message("Укажи сумму.")
                return
            }
            guard let balance = flashgramLocalBalance(accountPeerId: accountPeerId, ton: true), balance >= amount else {
                host?.message("Не хватает локального баланса: нужно \(flashgramGramText(amount)) GRAM, есть \(flashgramGramText(flashgramLocalBalance(accountPeerId: accountPeerId, ton: true) ?? 0)) GRAM.")
                return
            }
            host?.confirm("Перевести \(flashgramGramText(amount)) GRAM на этом устройстве?\n\nПолучатель: \(recipient)\n\nНастоящего перевода не будет, получатель ничего не увидит.", "Перевести", {
                guard flashgramChangeBalance(context: context, ton: true, by: -amount) else {
                    return
                }
                let operation = FlashgramOperation(accountPeerId: accountPeerId, kind: .gram, amount: -amount, title: value.peer.flatMap { "Перевод: \($0.compactDisplayTitle)" } ?? "Перевод на адрес", date: flashgramNow(), peerId: value.peer?.id, address: value.address, comment: value.comment.isEmpty ? nil : value.comment)
                flashgramAddOperation(operation)
                change { $0 = FlashgramTransferForm() }
                host?.push(flashgramOperationController(context: context, uid: operation.uid))
            })
        })
        rows.text("footer", "Это визуальный перевод с локального баланса. В блокчейн и в чат ничего не уходит.")

        if let openReal {
            rows.header("Настоящий кошелёк")
            rows.button("real", "Настоящий перевод…", { [weak host] in
                host?.close(then: openReal)
            })
            rows.text("realFooter", "Откроется обычный перевод Telegram с настоящего баланса.")
        }
    })
}

/// A local operation with its details, every one of which can be changed.
func flashgramOperationController(context: AccountContext, uid: String) -> ViewController {
    let accountPeerId = context.account.peerId
    let peers = Atomic<[EnginePeer.Id: String]>(value: [:])

    return flashgramMenuController(context: context, title: "Операция", rows: { host, rows in
        guard let operation = flashgramLoadOperations(accountPeerId: accountPeerId).first(where: { $0.uid == uid }) else {
            rows.text("gone", "Этой операции больше нет.")
            return
        }
        let ton = operation.kind == .gram
        let update: (@escaping (inout FlashgramOperation) -> Void) -> Void = { f in
            flashgramUpdateOperation(uid: uid, { current in
                var current = current
                f(&current)
                return current
            })
        }

        rows.header("Детали")
        rows.link("amount", "Сумма", flashgramSignedAmountText(operation.amount, ton: ton), { [weak host] in
            host?.edit("Сумма", "Со знаком. Локальный баланс изменится на разницу.", value: (operation.amount > 0 ? "+" : "") + (ton ? flashgramGramText(operation.amount) : "\(operation.amount)"), placeholder: ton ? "-1,5" : "-100", limit: 24, apply: { text in
                let isNegative = text.hasPrefix("-")
                let digits = isNegative || text.hasPrefix("+") ? String(text.dropFirst()) : text
                guard let magnitude = flashgramParseAmount(digits, ton: ton), magnitude > 0 else {
                    return ton ? "Введи сумму, например +1,5 или -2." : "Введи сумму, например +100 или -25."
                }
                let amount = isNegative ? -magnitude : magnitude
                guard flashgramChangeBalance(context: context, ton: ton, by: amount - operation.amount) else {
                    return "Баланс не может стать меньше нуля."
                }
                update { $0.amount = amount }
                return nil
            })
        })
        rows.link("date", "Дата", flashgramDateText(operation.date), { [weak host] in
            host?.edit("Дата операции", "Например 31.12.2026 18:30.", value: flashgramDateText(operation.date), placeholder: "31.12.2026 18:30", limit: 32, apply: { text in
                guard let date = flashgramParseDate(text) else {
                    return "Не разобрал дату. Пример: 31.12.2026 18:30."
                }
                update { $0.date = date }
                return nil
            })
        })
        rows.link("title", "Название", operation.title, { [weak host] in
            host?.edit("Название", "Видно в истории операций.", value: operation.title, placeholder: "Пополнение", apply: { text in
                if text.isEmpty {
                    return "Введи название."
                }
                update { $0.title = text }
                return nil
            })
        })
        if ton {
            var partner = "не указан"
            if let peerId = operation.peerId.flatMap({ EnginePeer.Id($0) }) {
                if let name = peers.with({ $0[peerId] }) {
                    partner = name
                } else {
                    partner = "…"
                    host.run(context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: peerId)), next: { [weak host] peer in
                        let _ = peers.modify { names in
                            var names = names
                            names[peerId] = peer?.compactDisplayTitle ?? "профиль недоступен"
                            return names
                        }
                        host?.refresh()
                    })
                }
            } else if let address = operation.address {
                partner = "\(address.prefix(4))…\(address.suffix(4))"
            }
            rows.link("partner", operation.amount < 0 ? "Кому" : "От кого", partner, { [weak host] in
                host?.choose(operation.address ?? partner, [
                    (title: "Человек…", isDestructive: false, action: {
                        host?.pickPeer("С кем перевод", filter: [.onlyPrivateChats]) { peer in
                            update {
                                $0.peerId = peer.id.toInt64()
                                $0.address = nil
                            }
                        }
                    }),
                    (title: "Адрес кошелька…", isDestructive: false, action: {
                        host?.edit("Адрес кошелька", "Адрес GRAM целиком.", value: operation.address ?? "", placeholder: "UQ…", limit: 200, apply: { text in
                            guard let address = WalletContext.transferAddress(from: text, preserveBounce: true) else {
                                return "Это не адрес GRAM. Он начинается с UQ или EQ, в нём 48 знаков."
                            }
                            update {
                                $0.peerId = nil
                                $0.address = address
                            }
                            return nil
                        })
                    }),
                    (title: "Не указывать", isDestructive: false, action: {
                        update {
                            $0.peerId = nil
                            $0.address = nil
                        }
                    })
                ])
            })
            rows.link("comment", "Комментарий", operation.comment ?? "нет", { [weak host] in
                host?.edit("Комментарий", "Пустое поле уберёт комментарий.", value: operation.comment ?? "", placeholder: "Комментарий", limit: 120, apply: { text in
                    update { $0.comment = text.isEmpty ? nil : text }
                    return nil
                })
            })
        }
        rows.text("footer", "Локальная запись на этом устройстве. Это не подтверждение настоящего перевода.")

        rows.header("Действия")
        rows.destructive("undo", "Отменить и вернуть сумму", { [weak host] in
            host?.finish(flashgramUndoOperation(account: context.account, operation: operation), next: { _ in
                flashgramReloadBalance(context: context, ton: ton)
                host?.close()
            })
        })
        rows.button("remove", "Убрать только запись", { [weak host] in
            flashgramRemoveOperation(uid: uid)
            host?.close()
        })
    })
}

/// The Flashgram screens that Telegram's own screens open.
public func flashgramScreen(context: AccountContext, screen: FlashgramScreen) -> ViewController {
    switch screen {
    case let .transfer(address, openReal):
        return flashgramTransferController(context: context, address: address, openReal: openReal)
    case let .operation(uid):
        return flashgramOperationController(context: context, uid: uid)
    case let .gift(uid):
        return flashgramGiftController(context: context, uid: uid)
    case .money:
        return flashgramMoneyController(context: context)
    case .craft:
        return flashgramCraftController(context: context)
    }
}

// MARK: - Posts

/// The counters of a post as they are shown on this device; opened from the post's menu.
public func flashgramPostStatsController(context: AccountContext, messageId: EngineMessage.Id) -> ViewController {
    return flashgramMenuController(context: context, title: "Статистика поста", rows: { host, rows in
        let stats = flashgramPostStats(messageId) ?? FlashgramPostStats()
        let update: (@escaping (inout FlashgramPostStats) -> Void) -> Void = { [weak host] f in
            var stats = flashgramPostStats(messageId) ?? FlashgramPostStats()
            f(&stats)
            host?.run(flashgramSetPostStats(account: context.account, id: messageId, stats: stats), next: { _ in })
        }
        let editCounter: (String, Int64?, @escaping (Int64?) -> Void) -> Void = { [weak host] title, value, apply in
            host?.edit(title, "До 1 000 000 000. Пустое поле вернёт настоящее число.", value: value.flatMap { "\($0)" } ?? "", placeholder: "1000", limit: 10, apply: { text in
                if text.isEmpty {
                    apply(nil)
                    return nil
                }
                guard let value = Int64(text), value >= 0, value <= 1_000_000_000 else {
                    return "Введи целое число от 0 до 1 000 000 000."
                }
                apply(value)
                return nil
            })
        }

        rows.header("Счётчики")
        rows.link("views", "Просмотры", stats.views.flatMap { "\($0)" } ?? "настоящие", {
            editCounter("Просмотры", stats.views, { value in
                update { $0.views = value }
            })
        })
        rows.link("forwards", "Пересылки", stats.forwards.flatMap { "\($0)" } ?? "настоящие", {
            editCounter("Пересылки", stats.forwards, { value in
                update { $0.forwards = value }
            })
        })

        rows.header("Реакции")
        for (index, reaction) in stats.reactions.enumerated() {
            let value = reaction.value
            let title: String
            switch value {
            case let .builtin(emoji):
                title = emoji
            case .custom:
                title = "Эмодзи"
            case .stars:
                title = "⭐ Звёзды"
            }
            rows.link("reaction\(index)", title, "\(reaction.count)", {
                editCounter(title, Int64(reaction.count), { count in
                    update { stats in
                        guard let index = stats.reactions.firstIndex(where: { $0.value == value }) else {
                            return
                        }
                        if let count, count > 0 {
                            stats.reactions[index].count = Int32(clamping: count)
                        } else {
                            stats.reactions.remove(at: index)
                        }
                    }
                })
            })
        }
        rows.button("addReaction", "Добавить реакцию…", { [weak host] in
            host?.edit("Реакция", "Один эмодзи и количество. ⭐ добавит платную реакцию звёздами.", value: "", placeholder: "🔥 1000", limit: 24, apply: { text in
                let words = flashgramWords(text)
                guard words.count == 2, words[0].count == 1, Int64(words[0]) == nil, let count = Int64(words[1]), count > 0, count <= 1_000_000_000 else {
                    return "Введи один эмодзи и число через пробел, например 🔥 1000."
                }
                // Telegram names the heart reaction without the variation selector.
                let emoji = words[0].replacingOccurrences(of: "\u{fe0f}", with: "")
                let value: MessageReaction.Reaction = emoji == "⭐" ? .stars : .builtin(emoji)
                update { stats in
                    stats.reactions.removeAll(where: { $0.value == value })
                    stats.reactions.append(MessageReaction(value: value, count: Int32(clamping: count), chosenOrder: nil))
                }
                return nil
            })
        })
        rows.text("reactionsFooter", "Если добавлена хотя бы одна реакция, на посте показываются только эти. Нажатие на локальные звёзды ничего не оплачивает, а нажатие на обычную реакцию ставит её в Telegram по-настоящему.")

        rows.header("Сброс")
        rows.destructive("reset", "Вернуть настоящую статистику", {
            update { $0 = FlashgramPostStats() }
        })
        rows.text("footer", "Цифры видны только на этом устройстве.")
    })
}
