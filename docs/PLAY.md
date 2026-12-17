# Подготовка к Google Play

> Подробная инструкция по Play Protect, установке и прохождению review:
> [`GOOGLE-PLAY-INSTALL.md`](GOOGLE-PLAY-INSTALL.md).

## Что уже готово

- `targetSdk 36`, `minSdk 24`, `versionCode 25`, `versionName 1.3.10`.
- Подписанный APK для проверки и sideload: `dist/konvertor-rub-byn.apk`
  (версия с номером — `dist/konvertor-rub-byn-1.3.10.apk`).
- Подписанный sideload-AAB: `dist/konvertor-rub-byn.aab`
  (он же `dist/konvertor-rub-byn-1.3.10.aab`).
- Отдельная Play-сборка: `dist/konvertor-rub-byn-play.aab`
  (он же `dist/konvertor-rub-byn-play-1.3.10.aab`), собирается командой
  `scripts/build.ps1 -PlayStore`. В ней нет `REQUEST_INSTALL_PACKAGES`,
  `UpdateManager`, `InstallResultReceiver` и баннера обновления.
- Adaptive icon и round icon (Android 8+), legacy PNG для Android 7.
- Store-иконка 512×512: `src/ico.png`.
- `docs/CHANGELOG.md` с версией 1.3.10.
- Playwright-тесты: `python tests/test_app.py`; быстрые проверки проекта —
  `python -m pytest tests/test_project.py`; всё вместе — `scripts/build.ps1 -RunTests`.
- Встроенная проверка обновлений только в sideload-APK. В Play-сборке
  самообновление отключено: политика Play не разрешает устанавливать APK
  в обход Play; обновления идут через Google Play, Play In-App Updates API
  можно добавить отдельно.

- Приложение не собирает персональные данные и не содержит рекламы/аналитики;
  сеть используется только для запросов курсов.

## Сборка для Play

```powershell
$env:KEYSTORE_PASS = "<пароль из менеджера паролей>"
.\scripts\build.ps1 -PlayStore -RunTests
```

Результат:

```text
dist\konvertor-rub-byn-play.aab
dist\konvertor-rub-byn-play-1.3.10.aab
dist\SHA256SUMS-play.txt
```

В Play Console загружайте именно `konvertor-rub-byn-play.aab`, а не
sideload-вариант `konvertor-rub-byn.aab`.

## Что нужно сделать перед публикацией

1. Загрузить AAB в Play Console, включить Play App Signing.
   Текущий `release.keystore` используется как upload key.
2. Заполнить store listing: название, описание, скриншоты телефона,
   feature graphic, категория «Финансы», контактный e-mail.
3. Указать Data safety: данные не собираются; сетевые запросы к API курсов.
4. Добавить политику конфиденциальности (можно короткую страницу).
5. Пройти content rating и проверить ограничения для финансовых приложений.
6. Протестировать AAB/APK на Android 7, 14 и 15+ (edge-to-edge);
   для подключённого устройства — `tools/check-device.ps1`, сценарий —
   `docs/TEST-ANDROID15.md`.
7. Поднимать `versionCode` перед каждой загрузкой в Play.
8. Не коммитить `release.keystore`, пароли и `local.properties`.

## Ограничения

- APK подписан самоподписанным ключом и предназначен для установки вручную.
- Пароль keystore не хранится в репозитории; задаётся через `KEYSTORE_PASS`.
  Сменить старый слабый пароль можно через `tools/rotate-keystore-password.ps1`,
  новый пароль хранить в менеджере паролей.
- Публикация в Play требует аккаунт разработчика и прохождения review.
