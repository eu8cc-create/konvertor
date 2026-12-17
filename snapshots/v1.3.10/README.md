# Конвертер валют — RUB / BYN / USD / EUR / CNY / PLN / KZT / NOK / TRY

Гибридное приложение: один HTML-файл работает как PWA в браузере и внутри
нативного Android-приложения (WebView). Поддерживает рынок, НБРБ и ЦБ РФ,
ручные курсы, тёмную тему, настройки и полный офлайн-режим.

Текущая версия — **1.3.10** (см. `VERSION`).

Репозиторий: https://github.com/eu8cc-create/konvertor

## Структура проекта

```text
.
├── src/                  # исходники веб-приложения (то, что попадает в APK/PWA)
│   ├── index.html        # вся логика, разметка и стили
│   ├── manifest.json     # PWA-манифест
│   ├── sw.js             # service worker (офлайн-кеш)
│   └── ico*.png          # иконки приложения
├── android/              # исходники Android-обёртки (WebView + JS-мосты)
├── docs/                 # CHANGELOG, справка, чек-лист Play, заметки для агента
├── scripts/              # сборка, версии, снапшоты, восстановление
│   ├── build.ps1         # проверки + сборка APK/AAB
│   ├── version.ps1       # поднять/задать версию
│   ├── snapshot.ps1      # снапшот исходников
│   └── restore.ps1       # список и восстановление версий
├── tests/                # pytest + Playwright
├── tools/                # вспомогательные скрипты сборки и проверки устройства
├── snapshots/            # снапшоты vX.Y.Z (только исходники)
├── dist/                 # готовые APK/AAB и SHA256SUMS (не в git)
├── build/                # временные файлы и резервные копии (не в git)
├── VERSION
├── update.json           # публичный фид обновлений
└── README.md
```

## Быстрый старт

Проверить структуру, версии и код без Android SDK и ключа подписи:

```powershell
.\scripts\build.ps1 -CheckOnly -RunTests
```

Только быстрые тесты проекта:

```powershell
python -m pytest tests/test_project.py -q
```

Браузерные тесты (нужен Playwright):

```powershell
python -m pip install playwright
python -m playwright install chromium
python tests/test_app.py
```

Полная сборка APK/AAB (нужны JDK 17, Android SDK 36, `bundletool`,
`release.keystore` и переменная `KEYSTORE_PASS`):

```powershell
$env:KEYSTORE_PASS = "<пароль из менеджера паролей>"
.\scripts\build.ps1 -RunTests
```

Результат — в `dist/`:

- `konvertor-rub-byn.apk` и `konvertor-rub-byn-1.3.10.apk`;
- `konvertor-rub-byn.aab` и `konvertor-rub-byn-1.3.10.aab`;
- `SHA256SUMS.txt`.

Для Google Play собирается отдельный вариант без самообновления:

```powershell
$env:KEYSTORE_PASS = "<пароль из менеджера паролей>"
.\scripts\build.ps1 -PlayStore -RunTests
```

Play-сборка:

- не содержит `REQUEST_INSTALL_PACKAGES`;
- не содержит `UpdateManager` и `InstallResultReceiver`;
- не показывает баннер обновления и не скачивает APK;
- сохраняет артефакты отдельно: `konvertor-rub-byn-play.apk`,
  `konvertor-rub-byn-play.aab`, `SHA256SUMS-play.txt`;
- не перезаписывает sideload-артефакты и `update.json`.

Успешная сборка заканчивается строкой `BUILD OK` и автоматически создаёт
снапшот текущей версии.

## Ведение версии

Версия хранится в `VERSION` и синхронизируется скриптом:

```powershell
.\scripts\version.ps1 -Bump patch      # 1.3.10 -> 1.3.11
.\scripts\version.ps1 -Bump minor      # 1.3.10 -> 1.4.0
.\scripts\version.ps1 -Version 2.0.0   # задать явно
```

Скрипт обновляет `VERSION`, `APP_VERSION` в `src/index.html`,
`versionCode`/`versionName` в `android/AndroidManifest.xml`, кеш `src/sw.js`,
`docs/PLAY.md` и добавляет раздел в `docs/CHANGELOG.md`. После этого допишите
описание изменений в changelog.

## Обновления приложения

Приложение проверяет публичный фид:

```text
https://raw.githubusercontent.com/eu8cc-create/konvertor/main/update.json
```

`update.json` генерируется при полной сборке и содержит версию, `versionCode`,
ссылку на APK, SHA-256, размер и описание изменений.

- Android: баннер «Доступна версия X», скачивание APK, проверка SHA-256 и
  подписи, установка через `PackageInstaller`.
- PWA: кнопка обновления обновляет service worker и перезагружает страницу.

Для работы обновлений репозиторий и релизы должны быть публичными. В Play-сборке
`-PlayStore` проверка обновлений и установка APK отключены: обновления идут
через Google Play; Play In-App Updates API можно добавить отдельно.

## Снапшоты и восстановление

Снапшот — это копия исходников (`src/`, `android/`, `docs/`, `tests/`,
`scripts/`, `VERSION`, `README.md`) с метаданными в `snapshot.json`.
Артефакты `dist/` и временные файлы в снапшот не попадают.

```powershell
.\scripts\snapshot.ps1                  # сохранить текущую версию
.\scripts\snapshot.ps1 -Force           # перезаписать снапшот той же версии

.\scripts\restore.ps1 -List             # список доступных версий
.\scripts\restore.ps1 -Version 1.2.11   # восстановить конкретную версию
.\scripts\restore.ps1 -Latest           # восстановить самый свежий снапшот
```

Перед восстановлением текущее состояние автоматически копируется в
`build/restore-backup-<дата-время>`. Скрипты в `scripts/` не откатываются:
восстанавливаются исходники приложения, Android-обёртка, документация, тесты
и `VERSION`. После восстановления выполните:

```powershell
.\scripts\build.ps1 -CheckOnly -RunTests
```

## Важные правила

- Правьте только `src/index.html`, не ассеты в `D:\android-build\app\assets`.
- Версия в `VERSION`, `APP_VERSION`, `versionName` и changelog должна совпадать.
- Пароль keystore не хранится в репозитории и документации.
- Для Android 7 (minSdk 24) в `src/index.html` запрещены `async/await`
  и optional chaining (`?.`) — сборка это проверяет.
- Для Google Play используйте только `-PlayStore`; sideload-сборка с
  `REQUEST_INSTALL_PACKAGES` для Play не подходит.
- Подробная карта проекта и история граблей — в `docs/Другому_агенту.md`.
