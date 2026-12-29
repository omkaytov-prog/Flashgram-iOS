# Flashgram: лицензия и авторство

Flashgram — неофициальный клиент, использующий Telegram API. Это не продукт Telegram.

- Основа: исходный код Telegram for iOS, https://github.com/TelegramMessenger/Telegram-iOS
  (Telegram FZ-LLC и авторы проекта). Версия указана в `branding/branding.json` (`upstream_ref`),
  точный коммит каждой сборки лежит в архиве сборки (`upstream-commit.txt`).
- Изменения Flashgram: всё, что лежит в этом репозитории (`scripts/apply_branding.py`, `branding/`,
  `.github/workflows/build.yml`). Скрипт меняет название, иконку и тексты запросов разрешений.
- Лицензия Flashgram: GNU GPL v2 (как у Telegram for iOS). Полный текст — в файле `LICENSE`.
- Значок Flashgram нарисован с нуля и не использует логотип Telegram.

Исходники каждой опубликованной сборки = исходники Telegram-iOS на указанной версии + этот репозиторий.
