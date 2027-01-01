import Foundation
import UIKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramCore

// Flashgram: previews of the Premium and Business settings. What is set here is a draft on this device: Telegram does
// not get it and goes on working by the account's real settings.

/// One setting: a choice, a switch or a text kept as a draft.
private struct FlashgramDraftRows {
    let context: AccountContext
    let host: FlashgramMenuHost
    let rows: FlashgramMenuRows

    private func value(_ key: String) -> String? {
        return flashgramDraft(accountPeerId: self.context.account.peerId, key)
    }

    private func set(_ key: String, _ value: String?) {
        flashgramSetDraft(accountPeerId: self.context.account.peerId, key, value)
    }

    func toggle(_ key: String, _ title: String) {
        self.rows.toggle(key, title, self.value(key) != nil, { value in
            self.set(key, value ? "1" : nil)
        })
    }

    func text(_ key: String, _ title: String, hint: String, placeholder: String) {
        let current = self.value(key)
        self.rows.link(key, title, current ?? "нет", { [weak host = self.host] in
            host?.edit(title, hint, value: current ?? "", placeholder: placeholder, limit: 1000, apply: { text in
                self.set(key, text.isEmpty ? nil : text)
                return nil
            })
        })
    }

    /// The first option is the one that holds until another is chosen.
    func choice(_ key: String, _ title: String, _ options: [String]) {
        self.rows.link(key, title, self.value(key) ?? options[0], { [weak host = self.host] in
            host?.choose(title, options.map { option in
                return (title: option, isDestructive: false, action: {
                    self.set(key, option == options[0] ? nil : option)
                })
            })
        })
    }

    func copyButton(_ key: String) {
        guard let text = self.value(key) else {
            return
        }
        self.rows.button("\(key)Copy", "Скопировать текст", { [weak host = self.host] in
            UIPasteboard.general.string = text
            host?.message("Текст скопирован.")
        })
    }
}

private func flashgramDraftController(context: AccountContext, title: String, rows: @escaping (FlashgramDraftRows) -> Void) -> ViewController {
    return flashgramMenuController(context: context, title: title, rows: { host, menuRows in
        rows(FlashgramDraftRows(context: context, host: host, rows: menuRows))
    })
}

/// A list of named texts that the user adds, changes and puts in order.
private func flashgramDraftListController(context: AccountContext, key: String, title: String, namePlaceholder: String, footer: String) -> ViewController {
    let accountPeerId = context.account.peerId
    return flashgramMenuController(context: context, title: title, rows: { host, rows in
        let entries = flashgramDraftEntries(accountPeerId: accountPeerId, key)
        let save: ([FlashgramDraftEntry]) -> Void = { entries in
            flashgramSetDraftEntries(accountPeerId: accountPeerId, key, entries)
        }
        let isTaken: (String, String?) -> Bool = { name, current in
            return name != current && entries.contains(where: { $0.name == name })
        }
        rows.header("Добавить")
        rows.button("add", "Новая запись…", { [weak host] in
            host?.edit("Название", "Потом откроется текст сообщения.", value: "", placeholder: namePlaceholder, limit: 32, apply: { name in
                guard !name.isEmpty else {
                    return "Введи название."
                }
                guard !isTaken(name, nil) else {
                    return "Запись с таким названием уже есть."
                }
                Queue.mainQueue().after(0.3) {
                    host?.edit("Сообщение", "Текст для «\(name)».", value: "", placeholder: "Привет! Спасибо за сообщение.", limit: 1000, apply: { text in
                        guard !text.isEmpty else {
                            return "Введи текст."
                        }
                        save(entries + [FlashgramDraftEntry(name: name, text: text)])
                        return nil
                    })
                }
                return nil
            })
        })
        rows.text("footer", footer)

        if !entries.isEmpty {
            rows.header("Записи: \(entries.count)")
            for entry in entries {
                rows.link("entry\(entry.name)", entry.name, entry.text, { [weak host] in
                    host?.choose(entry.name, [
                        (title: "Скопировать текст", isDestructive: false, action: {
                            UIPasteboard.general.string = entry.text
                            host?.message("Текст скопирован.")
                        }),
                        (title: "Изменить текст", isDestructive: false, action: {
                            host?.edit("Сообщение", "Текст для «\(entry.name)».", value: entry.text, placeholder: "Сообщение", limit: 1000, apply: { text in
                                guard !text.isEmpty else {
                                    return "Введи текст."
                                }
                                save(entries.map { $0.name == entry.name ? FlashgramDraftEntry(name: entry.name, text: text) : $0 })
                                return nil
                            })
                        }),
                        (title: "Переименовать", isDestructive: false, action: {
                            host?.edit("Название", "", value: entry.name, placeholder: namePlaceholder, limit: 32, apply: { name in
                                guard !name.isEmpty, !isTaken(name, entry.name) else {
                                    return "Нужно другое название."
                                }
                                save(entries.map { $0.name == entry.name ? FlashgramDraftEntry(name: name, text: entry.text) : $0 })
                                return nil
                            })
                        }),
                        (title: "Удалить", isDestructive: true, action: {
                            save(entries.filter { $0.name != entry.name })
                        })
                    ])
                })
            }
        }
    })
}

func flashgramPremiumController(context: AccountContext) -> ViewController {
    let accountPeerId = context.account.peerId
    return flashgramMenuController(context: context, title: "Функции Premium", rows: { host, rows in
        rows.text("intro", "Предпросмотр: настройки сохраняются как черновик на этом устройстве. Telegram их не получает и работает по настоящим настройкам аккаунта.")

        rows.header("Чаты")
        rows.toggle("folderTags", "Цветные теги папок", flashgramShowsFolderTags(accountPeerId: accountPeerId), { value in
            flashgramSetDraft(accountPeerId: accountPeerId, "folderTags", value ? "1" : nil)
        })
        rows.text("folderTagsFooter", "Показываются в списке чатов у тебя и без подписки.")

        rows.header("Сообщения для бизнеса")
        rows.link("greeting", "Приветствие", "", { [weak host] in
            host?.push(flashgramDraftController(context: context, title: "Приветствие", rows: { draft in
                draft.rows.header("Сообщение")
                draft.toggle("greetingOn", "Отправлять приветствие")
                draft.text("greetingText", "Текст", hint: "Пустое поле уберёт текст.", placeholder: "Привет! Чем помочь?")
                draft.copyButton("greetingText")
                draft.rows.header("Кому")
                draft.choice("greetingWho", "Получатели", ["Новые чаты", "Все, кроме контактов", "Только контакты"])
                draft.choice("greetingPause", "После перерыва", ["7 дней", "14 дней", "21 день", "28 дней"])
                draft.rows.text("footer", "Черновик. Автоматическая отправка отключена.")
            }))
        })
        rows.link("away", "Сообщение об отсутствии", "", { [weak host] in
            host?.push(flashgramDraftController(context: context, title: "Отсутствие", rows: { draft in
                draft.rows.header("Сообщение")
                draft.toggle("awayOn", "Отвечать, когда меня нет")
                draft.text("awayText", "Текст", hint: "Пустое поле уберёт текст.", placeholder: "Сейчас меня нет, отвечу позже.")
                draft.copyButton("awayText")
                draft.rows.header("Когда и кому")
                draft.choice("awayWhen", "Расписание", ["Всегда", "Вне часов работы", "Только когда не в сети"])
                draft.choice("awayWho", "Получатели", ["Все чаты", "Все, кроме контактов", "Только контакты"])
                draft.rows.text("footer", "Черновик. Автоматическая отправка отключена.")
            }))
        })
        rows.link("replies", "Быстрые ответы", "\(flashgramDraftEntries(accountPeerId: accountPeerId, "replies").count)", { [weak host] in
            host?.push(flashgramDraftListController(context: context, key: "replies", title: "Быстрые ответы", namePlaceholder: "привет", footer: "Сохрани текст, чтобы потом вставить его в чат. Сам он никуда не отправляется."))
        })
        rows.link("links", "Ссылки на чат", "\(flashgramDraftEntries(accountPeerId: accountPeerId, "links").count)", { [weak host] in
            host?.push(flashgramDraftListController(context: context, key: "links", title: "Ссылки на чат", namePlaceholder: "Заказ", footer: "Черновики сообщений. Публичные ссылки Telegram не создаются, можно скопировать текст."))
        })
        rows.link("chatbot", "Чат-бот", flashgramDraft(accountPeerId: accountPeerId, "chatbotName") ?? "", { [weak host] in
            host?.push(flashgramDraftController(context: context, title: "Чат-бот", rows: { draft in
                draft.rows.header("Бот")
                draft.text("chatbotName", "Юзернейм бота", hint: "Пустое поле уберёт бота.", placeholder: "@bot")
                draft.choice("chatbotWho", "Чаты", ["Все, кроме контактов", "Все чаты", "Только новые"])
                draft.rows.header("Разрешения")
                draft.toggle("chatbotRead", "Читать сообщения")
                draft.toggle("chatbotReply", "Отвечать на сообщения")
                draft.toggle("chatbotMark", "Отмечать прочитанными")
                draft.toggle("chatbotDelete", "Удалять сообщения")
                draft.rows.text("footer", "Черновик. Бот не получает доступ к чатам.")
            }))
        })

        rows.header("Приватность")
        rows.link("archive", "Архивация новых чатов", "", { [weak host] in
            host?.push(flashgramDraftController(context: context, title: "Архивация", rows: { draft in
                draft.rows.header("Новые чаты")
                draft.toggle("archiveUnknown", "Убирать чаты от незнакомых в архив")
                draft.toggle("archiveKeepUnmuted", "Оставлять в архиве чаты со звуком")
                draft.toggle("archiveKeepFolders", "Оставлять в архиве чаты из папок")
                draft.rows.text("footer", "Предпросмотр. Telegram не будет сам убирать чаты в архив.")
            }))
        })
        rows.link("messages", "Кто может писать", "", { [weak host] in
            host?.push(flashgramDraftController(context: context, title: "Сообщения", rows: { draft in
                draft.rows.header("Кто может писать")
                draft.choice("messagesWho", "Сообщения", ["Все", "Контакты и Premium", "Платно"])
                draft.text("messagesPrice", "Цена сообщения", hint: "Звёзд за сообщение.", placeholder: "100")
                draft.rows.text("footer", "Только предпросмотр. Telegram по-прежнему принимает сообщения по настройкам аккаунта.")
            }))
        })
        rows.link("readTime", "Время прочтения", "", { [weak host] in
            host?.push(flashgramDraftController(context: context, title: "Время прочтения", rows: { draft in
                draft.rows.header("Время прочтения")
                draft.toggle("readTimeHidden", "Скрывать время прочтения")
                draft.rows.text("footer", "Переключатель сохраняется только здесь, Telegram применяет свои правила. Чтобы собеседники не видели, что ты прочитал сообщение, включи «Режим призрака».")
            }))
        })
        rows.link("giftsPrivacy", "Получение подарков", "", { [weak host] in
            host?.push(flashgramDraftController(context: context, title: "Подарки", rows: { draft in
                draft.rows.header("Кто может дарить")
                draft.choice("giftsWho", "Подарки в профиле", ["Все", "Контакты", "Никто"])
                draft.rows.header("Не принимать")
                draft.toggle("giftsNoUnlimited", "Обычные")
                draft.toggle("giftsNoLimited", "Ограниченные")
                draft.toggle("giftsNoUnique", "Коллекционные")
                draft.toggle("giftsNoPremium", "Подписку Premium")
                draft.rows.text("footer", "Предпросмотр. Получение подарков в Telegram не меняется.")
            }))
        })
        rows.link("voice", "Голосовые сообщения", "", { [weak host] in
            host?.push(flashgramDraftController(context: context, title: "Голосовые", rows: { draft in
                draft.rows.header("Кто может присылать")
                draft.choice("voiceWho", "Голосовые и кружки", ["Все", "Контакты", "Никто"])
                draft.rows.text("footer", "Предпросмотр. Получение голосовых сообщений в Telegram не меняется.")
            }))
        })
    })
}
