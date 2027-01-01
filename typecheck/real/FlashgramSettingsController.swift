import Foundation
import UIKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramCore

// Flashgram: the menu, opened by three taps on the Chats tab or from its long-press menu.

private let flashgramSourceUrl = "https://github.com/omkaytov-prog/Flashgram-iOS"

public struct FlashgramSettings {
    public static let showSecondsKey = "flashgram.showSeconds"
    public static let hideStoriesKey = "flashgram.hideStories"
    public static let ghostModeKey = "flashgram.ghostMode"
    public static let localGiftsEnabledKey = "flashgram.localGiftsEnabled"
}

private func flashgramVersionString() -> String {
    let infoDictionary = Bundle.main.infoDictionary
    let version = (infoDictionary?["CFBundleShortVersionString"] as? String) ?? "?"
    let build = (infoDictionary?["CFBundleVersion"] as? String) ?? "?"
    return "\(version) (\(build))"
}

public func flashgramSettingsController(context: AccountContext) -> ViewController {
    return flashgramMenuController(context: context, title: "Flashgram", rows: { host, rows in
        let defaults = UserDefaults.standard
        let settingToggle: (String, String) -> Void = { [weak host] key, title in
            rows.toggle(key, title, defaults.bool(forKey: key), { value in
                defaults.set(value, forKey: key)
                host?.refresh()
            })
        }

        rows.header("Внешний вид")
        settingToggle(FlashgramSettings.showSecondsKey, "Секунды во времени сообщений")
        settingToggle(FlashgramSettings.hideStoriesKey, "Скрыть истории над чатами")
        rows.text("appearanceFooter", "Изменения применяются к новым экранам. Если что-то не обновилось, перезапусти приложение.")

        rows.header("Приватность")
        settingToggle(FlashgramSettings.ghostModeKey, "Режим призрака")
        rows.text("ghostFooter", "Пока включено: собеседники не видят, что ты прочитал сообщение или смотришь историю, и не видят статусы «печатает» и «в сети». Когда ты сам отправляешь сообщение, Telegram может ненадолго показать тебя в сети. Непрочитанные чаты у тебя остаются как есть — выключи режим, чтобы отметки прочтения снова отправлялись.")

        rows.header("Оформление")
        rows.link("profile", "Мой профиль", "", { [weak host] in
            host?.openOwnPeer { peer in
                host?.push(flashgramProfileEditorController(context: context, peer: peer))
            }
        })
        rows.link("gifts", "Подарки и NFT", "", { [weak host] in
            host?.push(flashgramGiftsMenuController(context: context))
        })
        rows.link("money", "Деньги", "", { [weak host] in
            host?.push(flashgramMoneyController(context: context))
        })
        rows.link("others", "Каналы и другие профили", "", { [weak host] in
            host?.push(flashgramOtherProfilesController(context: context))
        })
        rows.toggle(FlashgramSettings.localGiftsEnabledKey, "Показывать локальные подарки и балансы", defaults.bool(forKey: FlashgramSettings.localGiftsEnabledKey), { [weak host] value in
            defaults.set(value, forKey: FlashgramSettings.localGiftsEnabledKey)
            // The balances the switch starts with the first time it is turned on.
            let initializedKey = "flashgram.balancesInitialized"
            if value && !defaults.bool(forKey: initializedKey) {
                defaults.set(true, forKey: initializedKey)
                if flashgramLocalBalance(ton: false) == nil && flashgramLocalBalance(ton: true) == nil {
                    flashgramSetLocalBalance(ton: false, value: 100000)
                    flashgramSetLocalBalance(ton: true, value: flashgramParseGram("1000"))
                }
            }
            context.starsContext?.load(force: true)
            context.tonContext?.load(force: true)
            host?.refresh()
        })
        rows.text("localFooter", "Всё локально: оформление, подарки и балансы видны только тебе, ничего не покупается и никому не отправляется.")

        rows.header("Ещё")
        rows.link("guide", "Руководство", "", { [weak host] in
            host?.push(flashgramGuideController(context: context))
        })
        rows.destructive("clear", "Очистить всё оформление", { [weak host] in
            host?.confirm("Удалить все локальные профили, подарки, балансы, статистику постов и историю? Отложенные подарки будут отменены. Настоящие данные Telegram не изменятся.", "Очистить", {
                flashgramClearLocalData(accountPeerId: context.account.peerId)
                defaults.removeObject(forKey: "flashgram.hideRealGifts")
                context.starsContext?.load(force: true)
                context.tonContext?.load(force: true)
            })
        })

        rows.header("О приложении")
        rows.text("about", "Версия \(flashgramVersionString()). Неофициальный клиент на основе открытого кода Telegram for iOS, работает через Telegram API.")
        rows.button("source", "Исходный код", {
            context.sharedContext.applicationBindings.openUrl(flashgramSourceUrl)
        })
        rows.text("license", "Flashgram распространяется по лицензии GNU GPL v2. Исходный код каждой версии открыт.")
    })
}

private func flashgramGuideController(context: AccountContext) -> ViewController {
    let sections: [(title: String, text: String)] = [
        ("Как открыть меню", "Три раза подряд нажми на вкладку «Чаты» или удерживай её и выбери «Flashgram»."),
        ("Мой профиль", "Значок Premium, галочка, верификация, эмодзи-статус, юзернеймы, номер, рейтинг, часы работы, адрес, цвета и фон. Пустое поле всегда возвращает настоящее значение."),
        ("Подарки себе и другим", "«Подарки и NFT» → «Добавить себе» или «Отправить подарок». Выбери обычный подарок, NFT по ссылке или создай NFT с моделью, фоном, узором и номером. Можно указать отправителя, подпись, дату, количество и интервал."),
        ("Отложенные подарки", "Будущая дата откладывает подарок. Он появится, пока приложение открыто, или сразу после следующего запуска. Очередь видна в «Истории операций»: там можно доставить сейчас, изменить дату и подпись или убрать."),
        ("Мои подарки", "Нажми на подарок, чтобы закрепить, скрыть, переместить, изменить, улучшить до NFT, надеть как статус, передать или удалить."),
        ("Копирование коллекции", "Копируются публичные подарки выбранного профиля. Уже скопированные пропускаются. Если загрузилось не всё, ничего не добавляется. Отменить можно в «Истории операций»."),
        ("Деньги", "Задай баланс звёзд или GRAM либо добавь операцию со знаком: +100 или -25. История хранится на этом устройстве."),
        ("Каналы и посты", "Подписчиков, галочку и юзернеймы канала меняй в «Каналы и другие профили». Просмотры, пересылки и реакции поста — долгим нажатием на пост → «Локальная статистика»."),
        ("Что видят другие", "Ничего из этого. Всё оформление существует только на этом устройстве и никуда не отправляется.")
    ]
    return flashgramMenuController(context: context, title: "Руководство", rows: { _, rows in
        for (index, section) in sections.enumerated() {
            rows.header(section.title)
            rows.text("text\(index)", section.text)
        }
    })
}
