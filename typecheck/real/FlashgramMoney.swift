import Foundation
import UIKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramCore

// Flashgram: the balances shown instead of the real ones, with a history. Nothing can be paid with them.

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

private func flashgramAddBalanceRows(context: AccountContext, host: FlashgramMenuHost, rows: FlashgramMenuRows, ton: Bool) {
    let accountPeerId = context.account.peerId
    let id = ton ? "gram" : "stars"
    let name = ton ? "GRAM" : "звёзд"
    let kind: FlashgramOperation.Kind = ton ? .gram : .stars
    let balance = flashgramLocalBalance(ton: ton)

    rows.header(ton ? "GRAM" : "Звёзды")
    rows.link("\(id)Balance", "Баланс \(name)", balance.flatMap { flashgramAmountText($0, ton: ton) } ?? "настоящий", { [weak host] in
        host?.edit("Баланс \(name)", ton ? "До 9 знаков после запятой. Пустое поле вернёт настоящий баланс." : "Целое число. Пустое поле вернёт настоящий баланс.", value: balance.flatMap { ton ? flashgramGramText($0) : "\($0)" } ?? "", placeholder: ton ? "1,5" : "100000", limit: 24, apply: { text in
            if text.isEmpty {
                flashgramSetLocalBalance(ton: ton, value: nil)
                flashgramReloadBalance(context: context, ton: ton)
                return nil
            }
            guard let value = flashgramParseAmount(text, ton: ton) else {
                return ton ? "Введи число, например 1000 или 1,5." : "Введи целое число от нуля."
            }
            let difference = value - (flashgramLocalBalance(ton: ton) ?? 0)
            flashgramEnableLocalGifts()
            flashgramSetLocalBalance(ton: ton, value: value)
            if difference != 0 {
                flashgramAddOperation(FlashgramOperation(accountPeerId: accountPeerId, kind: kind, amount: difference, title: difference > 0 ? "Пополнение" : "Списание", date: flashgramNow()))
            }
            flashgramReloadBalance(context: context, ton: ton)
            return nil
        })
    })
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
            let updated = (flashgramLocalBalance(ton: ton) ?? 0) + amount
            guard updated >= 0 else {
                return "Баланс не может стать меньше нуля."
            }
            flashgramEnableLocalGifts()
            flashgramSetLocalBalance(ton: ton, value: updated)
            flashgramAddOperation(FlashgramOperation(accountPeerId: accountPeerId, kind: kind, amount: amount, title: words.isEmpty ? (amount > 0 ? "Пополнение" : "Списание") : words.joined(separator: " "), date: date))
            flashgramReloadBalance(context: context, ton: ton)
            return nil
        })
    })
    for operation in flashgramLoadOperations(accountPeerId: accountPeerId).filter({ $0.kind == kind }) {
        let uid = operation.uid
        let amountText = (operation.amount > 0 ? "+" : "") + flashgramAmountText(operation.amount, ton: ton)
        rows.link(uid, operation.title, "\(amountText) · \(flashgramDateText(operation.date))", { [weak host] in
            host?.choose("\(operation.title), \(amountText)", [
                (title: "Изменить комментарий", isDestructive: false, action: {
                    host?.edit("Комментарий", "Виден в истории операций.", value: operation.title, placeholder: "Комментарий", apply: { text in
                        if text.isEmpty {
                            return "Введи комментарий."
                        }
                        flashgramUpdateOperation(uid: uid, { current in
                            var current = current
                            current.title = text
                            return current
                        })
                        return nil
                    })
                }),
                (title: "Изменить дату", isDestructive: false, action: {
                    host?.edit("Дата операции", "Например 31.12.2026 18:30.", value: flashgramDateText(operation.date), placeholder: "31.12.2026 18:30", limit: 32, apply: { text in
                        guard let date = flashgramParseDate(text) else {
                            return "Не разобрал дату. Пример: 31.12.2026 18:30."
                        }
                        flashgramUpdateOperation(uid: uid, { current in
                            var current = current
                            current.date = date
                            return current
                        })
                        return nil
                    })
                }),
                (title: "Отменить и вернуть сумму", isDestructive: true, action: {
                    host?.run(flashgramUndoOperation(postbox: context.account.postbox, operation: operation), next: { _ in
                        flashgramReloadBalance(context: context, ton: ton)
                    })
                }),
                (title: "Убрать только запись", isDestructive: false, action: {
                    flashgramRemoveOperation(uid: uid)
                })
            ])
        })
    }
}

func flashgramMoneyController(context: AccountContext) -> ViewController {
    return flashgramMenuController(context: context, title: "Деньги", rows: { host, rows in
        flashgramAddBalanceRows(context: context, host: host, rows: rows, ton: false)
        flashgramAddBalanceRows(context: context, host: host, rows: rows, ton: true)
        rows.text("footer", "Меняется только показ баланса на этом устройстве. Настоящие звёзды и GRAM не меняются, оплатить локальным балансом ничего нельзя.")
    })
}

// MARK: - Posts

/// The counters of a post as they are shown on this device; opened from the post's menu.
public func flashgramPostStatsController(context: AccountContext, messageId: EngineMessage.Id) -> ViewController {
    return flashgramMenuController(context: context, title: "Статистика поста", rows: { host, rows in
        let stats = flashgramPostStats(messageId) ?? FlashgramPostStats()
        let update: (@escaping (inout FlashgramPostStats) -> Void) -> Void = { [weak host] f in
            var stats = flashgramPostStats(messageId) ?? FlashgramPostStats()
            f(&stats)
            host?.run(flashgramSetPostStats(postbox: context.account.postbox, id: messageId, stats: stats), next: { _ in })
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
