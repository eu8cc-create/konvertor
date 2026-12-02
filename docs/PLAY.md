# Подготовка к Google Play

> Подробная инструкция по Play Protect, установке и прохождению review:
> [`GOOGLE-PLAY-INSTALL.md`](GOOGLE-PLAY-INSTALL.md).

## Что уже готово

- `targetSdk 36`, `minSdk 24`, `versionCode 22`, `versionName 1.3.7`.
- Подписанный APK для проверки и sideload: `dist/konvertor-rub-byn.apk`
  (версия с номером — `dist/konvertor-rub-byn-1.3.0.apk`).
- Подписанный AAB для Play: `dist/konvertor-rub-byn.aab` (он же
  `dist/konvertor-rub-byn-1.3.0.aab`), собран через `bundletool`
  в `scripts/build.ps1`.
- Adaptive icon и round icon (Android 8+), legacy PNG для Android 7.
- Store-иконка 512×512: `src/ico.png`.
- `docs/CHANGELOG.md` с версией 1.3.7.
- Playwright-тесты: `python tests/test_app.py`; быстрые проверки проекта —
  `python -m pytest tests/test_project.py`; всё вместе — `scripts/build.ps1 -RunTests`.
- Встроенная проверка обновлений для sideload-APK. Для сборки в Google Play
  используйте Play In-App Updates и отключите собственный установщик APK:
  политика Play не разрешает самообновление в обход Play.

- Приложение не собирает персональные данные и не содержит рекламы/аналитики;
  сеть используется только для запросов курсов.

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
