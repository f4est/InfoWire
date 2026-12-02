# InfoWire

Мобильное приложение (Flutter / Android) и автоматический импорт из Google Таблицы в Firebase Firestore на **полностью бесплатном** стеке (Firebase Spark + GitHub Actions + Cloudinary Free).

Репозиторий обновлений по умолчанию в приложении: **`f4est/InfoWire`**.

---

## Как работают автоматические релизы, обновления и импорт

1. **Авто-релиз APK (`.github/workflows/android-release.yml`)**:
   - Запускается автоматически при каждом `push` в `main`/`master` (или вручную во вкладке **Actions**).
   - Генерирует версию `1.0.<номер_запуска>` (например `v1.0.1`, `v1.0.2`, ...), собирает `app-release.apk` и публикует его в **GitHub Releases**.
   - В приложении: **Настройки → Проверить обновление** сравнивает установленную версию с последним релизом в `f4est/InfoWire`, скачивает APK и запускает установщик Android.
2. **Авто-импорт из Google Таблицы (`.github/workflows/daily-sheet-sync.yml`)**:
   - Запускается **сразу при `push` в `main`/`master`**, а также **ежедневно в 06:00 `Asia/Almaty`** (`0 1 * * *` UTC) и вручную через **Actions**.
   - Изменения из Firestore автоматически подтягиваются в приложение при его открытии/возврате из фона или по кнопке обновления.

---

## Где всё взять для подключения (пошагово)

### 1. Firebase (бесплатный тариф Spark)
1. Откройте [Firebase Console](https://console.firebase.google.com/) → **Add project** (создайте проект, Google Analytics можно отключить).
2. В левом меню: **Build → Firestore Database → Create database** → выберите регион (например `eur3` или `asia-south1`) → **Start in production mode** (или test mode на время отладки).
3. В **Project settings (шестерёнка) → General → Your apps** нажмите иконку **Android**:
   - **Android package name**: `com.infowire.infowire`
   - Скачайте файл **`google-services.json`**.
   - Либо положите его в `android/app/google-services.json` локально, либо добавьте его содержимое как секрет **`GOOGLE_SERVICES_JSON`** в GitHub (чтобы не светить в публичном репо).

### 2. Сервисный ключ для импорта (Firestore + Google Таблица)
1. В Firebase Console: **Project settings → Service accounts → Generate new private key** → скачается `.json` файл.
2. Откройте этот `.json` файл, скопируйте поле `"client_email"` (выглядит как `firebase-adminsdk-xxxx@....iam.gserviceaccount.com`).
3. Откройте вашу Google Таблицу (`1jLMBTDSfWqem3b1jXc0EQZnjwGkroBJp9j3HPztCTNc`) → кнопка **Настройки доступа (Share)** → вставьте этот `client_email` с правами **Читатель (Viewer)**.
4. В [Google Cloud Console](https://console.cloud.google.com/apis/library/sheets.googleapis.com) (выберите ваш Firebase-проект сверху) нажмите **Enable** для **Google Sheets API**.
5. Весь текст скачанного `.json` файла вставьте в секрет GitHub **`FIREBASE_SERVICE_ACCOUNT_JSON`**.

### 3. Куда вставить секреты в GitHub
Откройте `https://github.com/f4est/InfoWire/settings/secrets/actions` → **New repository secret**:
- `FIREBASE_SERVICE_ACCOUNT_JSON` — содержимое JSON-ключа Service Account (обязательно для импорта таблицы).
- `GOOGLE_SERVICES_JSON` — содержимое файла `google-services.json` (обязательно для сборки APK в GitHub Actions, если файла нет в git).

### 4. Cloudinary (бесплатное хранение сжатых фото)
1. Зарегистрируйтесь на [cloudinary.com](https://cloudinary.com/) (Free план).
2. На главной панели (**Dashboard**) скопируйте **Cloud Name**.
3. Перейдите в **Settings (шестерёнка) → Upload → Upload presets → Add upload preset**:
   - **Signing Mode**: выберите **`Unsigned`** (обязательно!).
   - Сохраните и скопируйте имя пресета.
4. В мобильном приложении откройте **Настройки → Фото (Cloudinary Free)**, впишите `Cloud Name` и `Unsigned Upload Preset` и нажмите **Сохранить настройки**.
