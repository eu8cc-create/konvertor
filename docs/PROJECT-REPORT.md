# Подробный отчёт по проекту «Конвертер валют»

Дата отчёта: 02.12.2026

> **Исторический документ.** Это срез проекта на 02.12.2026 (версия 1.3.0).
> Актуальные версия, артефакты и структура — в `README.md`, `VERSION` и
> `docs/CHANGELOG.md`.

Репозиторий: https://github.com/eu8cc-create/konvertor

---

## Содержание

1. [Что представлял собой проект изначально](#1-что-представлял-собой-проект-изначально)
2. [Новая структура проекта](#2-новая-структура-проекта)
3. [Ведение версии](#3-ведение-версии)
4. [Снапшоты проекта](#4-снапшоты-проекта)
5. [Восстановление прошлой версии](#5-восстановление-прошлой-версии)
6. [Сборка](#6-сборка)
7. [Результат полной сборки](#7-результат-полной-сборки)
8. [KEYSTORE_PASS](#8-keystore_pass)
9. [Тесты](#9-тесты)
10. [Что удалено](#10-что-удалено)
11. [GitHub](#11-github)
12. [Как работать дальше](#12-как-работать-дальше)
13. [Итог](#13-итог)

---

## 1. Что представлял собой проект изначально

Изначально это было гибридное приложение «Конвертер валют»:

- один файл `index.html` со всей логикой, стилями и разметкой;
- PWA-режим: `manifest.json`, `sw.js`, иконки;
- Android-обёртка WebView в `android/`;
- сборка APK/AAB через PowerShell, `aapt2`, `javac`, `d8`, `apksigner`, `bundletool`;
- документация и changelog лежали в корне;
- рядом с исходниками находились 23 номерные папки `1/`…`23/` со старыми снапшотами;
- в корне дублировались APK/AAB и старый скриншот.

То есть проект работал, но структура была «плоской»: исходники, документация,
сборка, артефакты и старые копии лежали вперемешку.

---

## 2. Новая структура проекта

```text
D:\oupen_code\конвертор\
├── src\                 # исходники веб-приложения
│   ├── index.html       # вся логика, разметка и стили
│   ├── manifest.json    # PWA-манифест
│   ├── sw.js            # service worker
│   ├── ico.png
│   ├── ico-192.png
│   └── ico-maskable-512.png
├── android\             # Android-обёртка
│   ├── AndroidManifest.xml
│   ├── java\
│   └── res\
├── docs\                # документация
│   ├── CHANGELOG.md
│   ├── PLAY.md
│   ├── TEST-ANDROID15.md
│   ├── Справка.md
│   ├── Другому_агенту.md
│   └── PROJECT-REPORT.md
├── scripts\             # сервисные скрипты
│   ├── _common.ps1
│   ├── build.ps1
│   ├── version.ps1
│   ├── snapshot.ps1
│   └── restore.ps1
├── tests\
│   ├── test_app.py      # Playwright-тесты браузерной версии
│   └── test_project.py  # проверки структуры и версий
├── tools\
│   ├── check-device.ps1
│   ├── make_aab_module.py
│   └── rotate-keystore-password.ps1
├── snapshots\
│   ├── v1.2.11\
│   └── v1.3.0\
├── dist\                # готовые APK/AAB (не в git)
├── build\               # временные файлы и бэкапы (не в git)
├── VERSION
└── README.md
```

### Назначение папок

| Папка | Назначение |
|---|---|
| `src/` | Исходники веб-приложения, которые попадают в APK и PWA |
| `android/` | Манифест, Java-код и ресурсы Android-обёртки |
| `docs/` | Документация, changelog, чек-листы, отчёты |
| `scripts/` | Сборка, версионирование, снапшоты, восстановление |
| `tests/` | Быстрые и браузерные тесты |
| `tools/` | Вспомогательные скрипты для сборки и проверки устройства |
| `snapshots/` | Снапшоты исходников по версиям |
| `dist/` | Готовые APK/AAB и контрольные суммы |
| `build/` | Временные файлы и резервные копии перед восстановлением |

---

## 3. Ведение версии

Добавлен файл `VERSION` и скрипт `scripts/version.ps1`.

Текущая версия:

```text
VERSION      = 1.3.0
APP_VERSION  = 1.3.0
versionCode  = 15
versionName  = 1.3.0
```

Скрипт умеет:

```powershell
.\scripts\version.ps1 -Bump patch
.\scripts\version.ps1 -Bump minor
.\scripts\version.ps1 -Bump major
.\scripts\version.ps1 -Version 1.4.0
```

При запуске он синхронизирует:

- `VERSION`;
- `APP_VERSION` в `src/index.html`;
- `versionCode` и `versionName` в `android/AndroidManifest.xml`;
- версию кеша в `src/sw.js` (`conv-v4`);
- версию в `docs/PLAY.md`;
- добавляет новый раздел в `docs/CHANGELOG.md`.

Сборка проверяет, что все эти значения совпадают. Если версии расходятся —
`BUILD FAILED`.

---

## 4. Снапшоты проекта

Снапшоты лежат в `snapshots\` и содержат только исходники, без APK/AAB
и временных файлов.

Сейчас есть два снапшота:

| Снапшот | Версия | versionCode | Файлов |
|---|---|---:|---:|
| `snapshots\v1.2.11` | 1.2.11 | 14 | 33 |
| `snapshots\v1.3.0` | 1.3.0 | 15 | 34 |

В каждом есть `snapshot.json`:

```json
{
  "version": "1.3.0",
  "versionCode": 15,
  "versionName": "1.3.0",
  "createdAt": "2026-12-01T20:21:20+03:00",
  "gitCommit": "5b1a7ee",
  "files": 34
}
```

Создание снапшота:

```powershell
.\scripts\snapshot.ps1
.\scripts\snapshot.ps1 -Force
```

По умолчанию существующий снапшот не перезаписывается — чтобы случайно
не испортить историю. `-Force` перезаписывает принудительно.

---

## 5. Восстановление прошлой версии

Добавлен `scripts/restore.ps1`.

Список версий:

```powershell
.\scripts\restore.ps1 -List
```

Восстановление конкретной версии:

```powershell
.\scripts\restore.ps1 -Version 1.2.11
```

Или последней:

```powershell
.\scripts\restore.ps1 -Latest
```

Перед восстановлением текущее состояние автоматически копируется в:

```text
build\restore-backup-YYYYMMDD-HHMMSS\
```

Восстанавливаются:

- `src\`;
- `android\`;
- `docs\`;
- `tests\`;
- `VERSION`;
- `README.md`.

Скрипты в `scripts\` не откатываются — чтобы процесс восстановления не сломал
сам себя.

Это было проверено вручную:

1. Восстановили `1.2.11` — `VERSION`, `APP_VERSION`, `versionCode`
   и `versionName` стали `1.2.11` / `14`.
2. Вернули `1.3.0` — всё снова стало `1.3.0` / `15`.
3. После возврата тесты снова прошли.

---

## 6. Сборка

Основной скрипт: `scripts\build.ps1`.

Он умеет работать в двух режимах.

### Проверка без ключа подписи

```powershell
.\scripts\build.ps1 -CheckOnly -RunTests
```

В этом режиме выполняются:

- проверка структуры;
- проверка версий;
- проверка JS/CSS;
- проверка ID и функций;
- проверка ассетов;
- `pytest`;
- Playwright-тесты.

### Полная сборка

```powershell
$env:KEYSTORE_PASS = "<пароль>"
.\scripts\build.ps1 -RunTests
```

Полная сборка делает:

1. Синхронизацию `android\` в `D:\android-build\app`.
2. Копирование `src\index.html`, `sw.js`, `manifest.json` и иконок в ассеты.
3. `aapt2 compile` и `aapt2 link`.
4. `javac` + `d8`.
5. Вставку `classes.dex` в APK.
6. `zipalign`.
7. Подпись APK через `apksigner`.
8. Проверку подписи.
9. Сверку SHA-256 ассетов внутри APK.
10. Сборку AAB через `bundletool`.
11. Подпись AAB через `jarsigner`.
12. `bundletool validate`.
13. Сверку ассетов внутри AAB.
14. `aapt dump badging`.
15. Тесты.
16. Снапшот версии.

Успешная сборка заканчивается строкой:

```text
BUILD OK
```

---

## 7. Результат полной сборки

Полная сборка выполнена успешно.

```text
Version 1.3.0 (versionCode 15)
minSdk 24, targetSdk 36
BUILD OK
```

Проверки:

```text
10 passed
TESTS OK
```

Артефакты:

| Файл | Размер |
|---|---:|
| `dist\konvertor-rub-byn.apk` | 349 517 байт |
| `dist\konvertor-rub-byn-1.3.0.apk` | 349 517 байт |
| `dist\konvertor-rub-byn.aab` | 339 002 байта |
| `dist\konvertor-rub-byn-1.3.0.aab` | 339 002 байта |
| `dist\SHA256SUMS.txt` | 178 байт |

SHA-256:

```text
APK: 9929f7b5aa1150154b74b7f7dd5c5a00c019f8001ef9358c271fd1cd228c7f65
AAB: 24d7190bb83f96186b8daf345831b7a36fa015cde33f95bc8e07494045673e74
```

Подпись APK проверена:

```text
CN=Konvertor, OU=App, O=Home, L=Minsk, C=BY
```

Параметры APK:

```text
package: ru.konvertor.rubyn
versionCode: 15
versionName: 1.3.0
```

AAB прошёл `bundletool validate`.

---

## 8. KEYSTORE_PASS

Изначально переменная `KEYSTORE_PASS` отсутствовала.

Для сборки был использован пароль существующего `release.keystore`. Он сохранён
в пользовательские переменные окружения:

- `KEYSTORE_PASS`;
- `KEYSTORE_KEY_PASS`.

Новые терминалы смогут запускать сборку без ручного ввода пароля.

Важно: текущий пароль keystore старый и слабый. Его лучше сменить:

```powershell
.\tools\rotate-keystore-password.ps1
```

Смена пароля не меняет ключ подписи, поэтому обновления APK продолжат
устанавливаться поверх старых версий.

---

## 9. Тесты

Добавлен `tests\test_project.py` — 10 быстрых проверок:

- наличие всех ключевых файлов и папок;
- совпадение `VERSION`, `APP_VERSION`, `versionName`;
- наличие версии в changelog;
- корректность PWA-манифеста и иконок;
- баланс скобок в JS/CSS;
- отсутствие `async/await` и optional chaining;
- отсутствие дублирующихся функций;
- корректность `getElementById`;
- версионирование service worker;
- отсутствие старых номерных папок;
- отсутствие APK/AAB в корне;
- наличие метаданных у снапшотов;
- отсутствие пароля в документации.

`tests\test_app.py` проверяет браузерную версию через Playwright:

- заголовок и версию;
- поля валют и флаги;
- пересчёт сумм;
- очистку полей;
- источники курсов;
- ручные курсы;
- переключение темы и округления;
- настройки валют;
- ограничения списка валют;
- PWA-манифест;
- офлайн-режим.

Всё проходит:

```text
10 passed
TESTS OK
```

---

## 10. Что удалено

Удалены устаревшие и дублирующиеся файлы:

- папки `1\`…`23\` — 23 старых снапшота;
- `konvertor-rub-byn.apk` и `konvertor-rub-byn.aab` из корня;
- старый скриншот `2026-09-22_233036.png`;
- старые артефакты из `dist\`.

Документация перенесена в `docs\`, исходники — в `src\`, скрипты — в `scripts\`.

---

## 11. GitHub

Проект добавлен в аккаунт:

- Аккаунт: **eu8cc**
- Репозиторий: **https://github.com/eu8cc-create/konvertor**
- Видимость: **private**
- Ветка: **main**
- Remote: `origin`
- URL: `https://github.com/eu8cc-create/konvertor.git`

На GitHub загружено:

```text
README.md
VERSION
android/
docs/
scripts/
snapshots/
src/
tests/
tools/
```

Не загружено:

```text
dist/    # APK/AAB — сборочные артефакты
build/   # временные файлы и бэкапы
```

Эти папки исключены через `.gitignore`.

Статистика репозитория:

- 30 коммитов;
- 106 отслеживаемых файлов;
- последний коммит: `d2d8e3e`;
- GitHub CLI установлен в `D:\android-build\gh`;
- авторизация сохранена;
- `gh auth setup-git` настроен, `git push` работает.

---

## 12. Как работать дальше

Клонировать проект:

```powershell
git clone https://github.com/eu8cc-create/konvertor.git
cd konvertor
```

Проверить изменения:

```powershell
.\scripts\build.ps1 -CheckOnly -RunTests
```

Сделать новую версию:

```powershell
.\scripts\version.ps1 -Bump patch
```

Собрать:

```powershell
.\scripts\build.ps1 -RunTests
```

Запушить изменения:

```powershell
git add -A
git commit -m "Описание изменений"
git push
```

Сделать снапшот вручную:

```powershell
.\scripts\snapshot.ps1
```

Восстановить версию:

```powershell
.\scripts\restore.ps1 -Version 1.2.11
```

---

## 13. Итог

Проект приведён к нормальному виду:

- исходники, документация, скрипты и тесты разделены по папкам;
- версия ведётся централизованно;
- есть снапшоты и проверенное восстановление;
- есть быстрые тесты и браузерные тесты;
- сборка проверяет структуру, версии, код и ассеты;
- APK/AAB собраны и подписаны;
- старый мусор удалён;
- проект лежит в публичном GitHub-репозитории `eu8cc-create/konvertor`.
