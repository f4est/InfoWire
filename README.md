# InfoWire

Мобильное приложение (Flutter / Android) и автоматический импорт из Google Таблицы в Firebase Firestore на **полностью бесплатном** стеке (Firebase Spark + GitHub Actions + Cloudinary Free).

## Что внутри
- `lib/` — Flutter-приложение (оффлайн-кэш в JSON для мгновенного старта, инкрементальная синхронизация с Firestore, поиск и фильтры, карточка модели, форма редактирования с фото, настройки с проверкой обновлений APK через GitHub Releases и логами импорта).
- `sync/` — Node.js скрипт импорта из Google Таблицы (`1jLMBTDSfWqem3b1jXc0EQZnjwGkroBJp9j3HPztCTNc`) с `fill-down` марки, выделением года, сохранением `raw` + нормализованных вариантов, детерминированным `docId` и защитой `photoUrl`, `notes` и ручных правок.
- `.github/workflows/daily-sheet-sync.yml` — автозапуск ежедневно в **06:00 `Asia/Almaty`** (`0 1 * * *` UTC).
- `.github/workflows/android-release.yml` — сборка `app-release.apk` и публикация в GitHub Releases при пуше тега `v*` (например `v1.0.1`).

## Настройка (100% бесплатно)
1. **Firebase (Spark)**:
   - Создайте проект в Firebase Console и включите **Cloud Firestore**.
   - Добавьте Android-приложение с `applicationId`: `com.infowire.infowire`.
   - Скачайте `google-services.json` и положите в `android/app/google-services.json`.
2. **Google Таблица + GitHub Actions**:
   - В Google Cloud / Firebase создайте Service Account JSON-ключ и дайте его email доступ **Читатель** к таблице `1jLMBTDSfWqem3b1jXc0EQZnjwGkroBJp9j3HPztCTNc`.
   - В настройках репозитория GitHub добавьте секрет `FIREBASE_SERVICE_ACCOUNT_JSON` (и при необходимости `GOOGLE_SERVICE_ACCOUNT_JSON`, если для таблицы используется отдельный аккаунт).
3. **Фото (Cloudinary Free)**:
   - В Cloudinary создайте **Unsigned Upload Preset**.
   - Укажите `Cloud Name` и `Upload Preset` в **Настройках** приложения.
4. **Обновление APK через Настройки**:
   - Укажите в **Настройках** ваш репозиторий в формате `owner/repo`.
   - При публикации тега `git tag v1.0.1 && git push origin v1.0.1` GitHub Actions соберёт APK, и приложение сможет скачать и установить его прямо из Настроек.
