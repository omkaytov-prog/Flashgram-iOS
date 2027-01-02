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
        let accountPeerId = context.account.peerId
        let settingToggle: (String, String) -> Void = { [weak host] key, title in
            rows.toggle(key, title, defaults.bool(forKey: key), { value in
                defaults.set(value, forKey: key)
                host?.refresh()
            })
        }

        flashgramAccessRows(context: context, host: host, rows: rows)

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
        rows.link("craft", "Крафт подарков", "", { [weak host] in
            host?.push(flashgramCraftController(context: context))
        })
        rows.link("money", "Деньги", "", { [weak host] in
            host?.push(flashgramMoneyController(context: context))
        })
        rows.link("buyPremium", "Купить Telegram Premium", "", { [weak host] in
            if let host {
                flashgramOfferPremium(context: context, host: host)
            }
        })
        rows.link("others", "Каналы и другие профили", "", { [weak host] in
            host?.push(flashgramOtherProfilesController(context: context))
        })
        rows.link("premium", "Функции Premium", "", { [weak host] in
            host?.push(flashgramPremiumController(context: context))
        })
        rows.toggle(FlashgramSettings.localGiftsEnabledKey, "Показывать локальные подарки и балансы", flashgramLocalGiftsEnabled(), { [weak host] value in
            flashgramSetLocalGiftsEnabled(value)
            // The balances the switch starts with the first time it is turned on.
            let initializedKey = "flashgram.balancesInitialized"
            if value && !defaults.bool(forKey: initializedKey) {
                defaults.set(true, forKey: initializedKey)
                if flashgramLocalBalance(accountPeerId: accountPeerId, ton: false) == nil && flashgramLocalBalance(accountPeerId: accountPeerId, ton: true) == nil {
                    flashgramSetLocalBalance(accountPeerId: accountPeerId, ton: false, value: 100000)
                    flashgramSetLocalBalance(accountPeerId: accountPeerId, ton: true, value: flashgramParseGram("1000"))
                }
            }
            context.starsContext?.load(force: true)
            context.tonContext?.load(force: true)
            host?.refresh()
        })
        rows.text("localFooter", "Всё локально: оформление, подарки и балансы видны только тебе, настоящие деньги не списываются, никому ничего не отправляется.")

        rows.header("Ещё")
        rows.link("guide", "Руководство", "", { [weak host] in
            host?.push(flashgramGuideController(context: context))
        })
        rows.destructive("clear", "Очистить всё оформление", { [weak host] in
            host?.confirm("Удалить все локальные профили, подарки, балансы, адрес кошелька, черновики, статистику постов и историю этого аккаунта? Отложенные подарки будут отменены. Настоящие данные Telegram не изменятся.", "Очистить", {
                flashgramClearLocalData(accountPeerId: context.account.peerId)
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
        ("Мой профиль", "Значок Premium, галочка, верификация, эмодзи-статус, NFT-юзернеймы с ценой и датой, номер, рейтинг, канал, часы работы, адрес, цвета и фон. Пустое поле всегда возвращает настоящее значение. Каждый аккаунт хранит своё оформление отдельно."),
        ("Рейтинг", "Задай баллы или уровень от −1, границы посчитаются сами. Начисление добавит баллы позже: укажи их число и срок. «Вернуть рейтинг Telegram» убирает всё сразу."),
        ("Подарки себе и другим", "«Подарки и NFT» → «Добавить себе» или «Отправить подарок». Выбери обычный подарок, NFT по ссылке или создай NFT с моделью, фоном, узором и номером. Можно указать отправителя, подпись, дату, количество, интервал, владельца NFT и сумму, которая спишется с локального баланса."),
        ("Отложенные подарки", "Будущая дата откладывает подарок. Он появится, пока приложение открыто, или сразу после следующего запуска. Очередь видна в «Истории операций»: там можно доставить сейчас, изменить получателя, отправителя, дату и подпись или убрать."),
        ("Карточка подарка", "Нажми на локальный подарок в профиле или в чате. В карточке работают «Улучшить» за локальные звёзды, «Передать», «Надеть», «Продать», скрытие, а в меню «…» — закрепление, изменение и удаление."),
        ("Эффекты Premium", "Долгое нажатие на кнопку отправки открывает эффекты, в том числе Premium. Без подписки Premium-эффект видишь только ты, собеседник получит обычное сообщение."),
        ("Серия подарков", "Задай количество до 500 и интервал. В «Истории операций» видно, сколько пришло и когда следующий, там же серию можно остановить."),
        ("Покупки за звёзды и GRAM", "Пока задан локальный баланс, подарки, NFT из маркета и Telegram Premium покупаются за него и появляются только у тебя. Для NFT можно выбрать звёзды или GRAM: вторая цена считается по курсу. Если баланса нет, покупка настоящая. Остальные оплаты в Telegram всегда настоящие."),
        ("Крафт", "«Крафт подарков» в меню Flashgram, в меню подарка в профиле и в его карточке. Из 2–4 своих локальных подарков получается NFT или неудача: каждый подарок даёт 20 % шанса. Из каталога крафт всегда удачный."),
        ("Мои подарки", "Долгое нажатие на локальный подарок прямо в профиле открывает его действия. Нажми на подарок, чтобы закрепить, скрыть, переместить, изменить, улучшить до NFT, надеть как статус, передать, продать или удалить. «Выбрать несколько» переносит, передаёт и удаляет сразу много. «Порядок подарков» — перетаскивание за полоски справа."),
        ("Подарки из Telegram", "Свои настоящие подарки можно скрыть у себя по одному или передать их копии. В Telegram они остаются на месте. Вернуть скрытый подарок можно там же, в разделе «Скрытые»."),
        ("Копирование коллекции", "Копируются публичные подарки выбранного профиля. Уже скопированные пропускаются. Если загрузилось не всё, ничего не добавляется. Отменить можно в «Истории операций»."),
        ("История операций", "Нажми на запись, чтобы увидеть подарки и списания, изменить участников, дату и подпись или отменить операцию. Если подарок потом передан или продан, сначала отмени более позднюю запись."),
        ("Деньги", "Задай баланс звёзд или GRAM либо добавь операцию со знаком: +100 или -25. Нажатие на операцию открывает все её поля. История хранится на этом устройстве и видна в «Моих звёздах» и в кошельке."),
        ("Иконка приложения", "Настройки → «Оформление» → «Иконка приложения». Все варианты открыты без подписки."),
        ("Кошелёк GRAM", "«Деньги» → «Адрес кошелька» меняет адрес на карточке и в QR-коде только у тебя, покупка на таком QR-коде отключена. Не давай этот адрес для настоящих переводов: деньги придут его владельцу. Пока задан локальный баланс, «Отправить» в кошельке открывает локальный перевод, а настоящий доступен внизу этого экрана. Чтобы украсить карту: «Деньги» → «Украсить карту GRAM», затем удержи NFT под картой и выбери «На карту» или цвет, либо перетащи его."),
        ("Каналы и посты", "Подписчиков, бусты, уровень, галочку, юзернеймы и публикации канала меняй в «Каналы и другие профили». Там же канал можно показать в своём профиле. Просмотры, пересылки и реакции поста — ещё и долгим нажатием на пост → «Локальная статистика»."),
        ("Функции Premium", "Предпросмотр бизнес-сообщений, быстрых ответов, чат-бота и приватности. Это черновики: Telegram их не получает, сам ничего не отправляет и не меняет. Цветные теги папок работают у тебя и без подписки."),
        ("Что видят другие", "Ничего из этого. Всё оформление существует только на этом устройстве и никуда не отправляется.")
    ]
    return flashgramMenuController(context: context, title: "Руководство", rows: { _, rows in
        for (index, section) in sections.enumerated() {
            rows.header(section.title)
            rows.text("text\(index)", section.text)
        }
    })
}
