# Flashgram для iOS

Неофициальный клиент на основе открытого Telegram-iOS. Первая версия: обычный Telegram 13.5
со своим названием и значком, без новых функций.

Сборка идёт в GitHub Actions на Mac-машине GitHub, свой Mac не нужен.

## Что лежит в репозитории

- `branding/branding.json` — название (`app_name`), версия Telegram-iOS (`upstream_ref`), цвета значка.
- `branding/icon/` — значок: `Glyph.svg` (белый знак) и `Background.svg` (форма фона). Можно заменить своими SVG 1024×1024.
- `scripts/apply_branding.py` — меняет название, значок и тексты разрешений в исходниках Telegram-iOS.
- `scripts/make_config.py` — подставляет твои api_id и api_hash из секретов GitHub.
- `.github/workflows/build.yml` — сборка IPA.
- `patches/` — функции Flashgram, каждая отдельным патчем.

## Шаги

1. **Сделай репозиторий публичным:** github.com/omkaytov-prog/Flashgram-iOS → Settings → General →
   внизу Danger Zone → Change visibility → Public. Публичный нужен по лицензии GPL,
   и только у публичных репозиториев сборка на Mac у GitHub бесплатная и без лимита минут.
2. Файлы уже загружены, лицензия GPL v2 добавлена.
3. **Добавь ключи:** Settings → Secrets and variables → Actions → New repository secret.
   - `TG_API_ID` — число с my.telegram.org/apps
   - `TG_API_HASH` — строка из 32 символов оттуда же

   Ключи никому не пересылай. В логах сборки они скрыты.
4. **Запусти сборку:** вкладка Actions → Build Flashgram IPA → Run workflow.
   Галочка `test_keys` — только проверка, что всё собирается; такой IPA не войдёт в аккаунт.
5. **Скачай IPA:** когда сборка станет зелёной, внизу страницы сборки будет архив `Flashgram-unsigned`. Он хранится 1 день: в IPA вшиты твои ключи, а репозиторий публичный.

## Запасной вариант: Codemagic

Если сборка на GitHub долго ждёт машину, можно собрать на codemagic.io (бесплатно 250 минут в месяц,
одна сборка не дольше 120 минут). Файл `codemagic.yaml` уже в репозитории.

1. Войди на codemagic.io через GitHub и добавь репозиторий Flashgram-iOS.
2. В настройках приложения → Environment variables создай группу `telegram_keys`
   с двумя секретными переменными `TG_API_ID` и `TG_API_HASH`.
3. Запусти workflow «Flashgram IPA (unsigned)». IPA будет в артефактах сборки.

## Установка на iPhone без Mac

IPA собран без настоящей подписи. Подписать его можно своим Apple ID на компьютере с Windows или Mac:

- **Sideloadly** (sideloadly.io): подключи iPhone кабелем, выбери IPA, введи Apple ID.
  В дополнительных настройках поменяй Bundle ID на свой, например `com.omkaytov.flashgram`,
  чтобы Flashgram не конфликтовал с обычным Telegram.
- С бесплатным Apple ID приложение работает 7 дней, потом его надо переподписать.
  С платным Apple Developer (99 долларов в год) подпись держится год.
- У бесплатного Apple ID лимит 10 App ID в неделю, а у Telegram есть расширения (поделиться, уведомления, виджеты).
  Если Sideloadly ругается на лимит, убери расширения в его настройках.
- На iPhone: Настройки → Основные → VPN и управление устройством → доверять своему Apple ID.
  На iOS 16 и новее ещё нужно включить «Режим разработчика».

## Обновление на новую версию Telegram

Поменяй `upstream_ref` в `branding/branding.json` на новый тег (например `release-13.6`) и запусти сборку.
Если скрипт оформления остановится с ошибкой, значит Telegram поменял файлы и скрипт надо поправить.

## Важно

- В названии нельзя слово Telegram, нельзя официальный логотип (правила Telegram API). Скрипт это проверяет.
- Пуш-уведомления в боковой установке скорее всего работать не будут: им нужна подпись с правами Apple на пуши.
- Лицензия и авторство: см. `NOTICE.md`.
