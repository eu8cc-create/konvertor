# Подготовка к Google Play

## Что уже готово

- `targetSdk 36`, `minSdk 24`, `versionCode 2`, `versionName 1.1.0`.
- Подписанный APK для проверки и sideload: `konvertor-rub-byn.apk`.
- Adaptive icon и round icon (Android 8+), legacy PNG для Android 7.
- Store-иконка 512×512: `ico.png`.
- `CHANGELOG.md` с версией 1.1.0.
- Приложение не собирает персональные данные и не содержит рекламы/аналитики;
  сеть используется только для запросов курсов.

## Что нужно сделать перед публикацией

1. Собрать **AAB**, а не APK: Google Play принимает новые приложения и
   обновления в формате Android App Bundle. `build.ps1` собирает APK для
   sideload; для AAB нужен bundletool или Android Studio/Gradle.
2. Создать приложение в Play Console, включить Play App Signing.
   Текущий `release.keystore` можно использовать как upload key.
3. Заполнить store listing: название, описание, скриншоты телефона,
   feature graphic, категория «Финансы», контактный e-mail.
4. Указать Data safety: данные не собираются; сетевые запросы к API курсов.
5. Добавить политику конфиденциальности (можно короткую страницу).
6. Пройти content rating и проверить ограничения для финансовых приложений.
7. Протестировать APK/AAB на Android 7, 14 и 15+ (edge-to-edge).
8. Поднимать `versionCode` перед каждой загрузкой в Play.
9. Не коммитить `release.keystore`, пароли и `local.properties`.

## Ограничения

- APK из `build.ps1` подписан самоподписанным ключом и предназначен для
  установки вручную. Для Play нужен AAB, подписанный upload key.
- Пароль keystore не хранится в репозитории; задаётся через `KEYSTORE_PASS`.
- Публикация в Play требует аккаунт разработчика и прохождения review.
