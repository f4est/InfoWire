# InfoWire

Мобильное приложение (Flutter / Android) и автоматический импорт из Google Таблицы в Firebase Firestore на **полностью бесплатном** стеке (Firebase Spark + GitHub Actions + Cloudinary Free).

Репозиторий обновлений по умолчанию: **`f4est/InfoWire`**.

---

## Основные возможности

1. **Авторизация, роли и привязка `1 логин = 1 устройство`**:
   - Вход по логину и паролю (пароли хранятся в Firestore в виде солёного SHA-256 хэша).
   - При первом входе логин привязывается к конкретному устройству; вход с другого телефона блокируется до сброса привязки администратором.
   - Роли:
     - **Главный админ (`Youxu`)** — полный доступ, назначение/снятие админов, настройка прав любого пользователя.
     - **Админ** — управление обычными пользователями, сброс устройств, одобрение/отклонение заявок, журнал контроля.
     - **Пользователь** — настраиваемый набор из 12 отдельных прав (просмотр авто, заявки на добавление/правку, прямое редактирование, удаление, фото, трекеры, синхронизация, логи).
   - **Модерация**: добавление и редактирование от обычных пользователей уходит в очередь заявок (`pending_changes`) и попадает в базу после одобрения админом.

2. **Каталог, подбор авто и провода**:
   - **Каталог**: мгновенный поиск по марке, модели, году, стороне и цвету проводов; сортировка (по имени и дате); фильтры с режимом «Оставить / Убрать» (марки, расположение, ползунок года, наличие фото).
   - **Подбор (как на `can.starline.ru`)**: сетка марок с логотипами и счётчиком моделей, отдельный блок «Незаполненные карточки», возможность загрузить свой логотип марки.
   - **Карточка авто**: основные провода (стартер, бензонасос, зажигание, плюс, минус) и свайпаемый блок **CAN** (CAN-H, CAN-L, плюс, минус). Визуальные капсулы цветов проводов (основной цвет + полоса).
   - **Мульти-фото**: загрузка нескольких общих фото с выбором **главного фото**, отдельные фото для каждого провода, полноэкранный зум.

3. **Инструкции трекеров**:
   - Отдельная вкладка **«Трекеры»**: текстовые инструкции (SMS-команды, распиновка) с кнопкой копирования и несколькими фото.

4. **Темы, обновления и ночной импорт**:
   - Переключатель оформления **Светлая / Тёмная / Авто** (шрифт Manrope).
   - Автообновление APK через GitHub Releases (без лимитов REST API) + ночная автопроверка (23:00–06:00).
   - Ежедневный ночной импорт из Google Таблицы в **00:23 `Asia/Almaty`** (`23 19 * * *` UTC) через [daily-sheet-sync.yml](file:///c:/Users/PC/Desktop/Projects/MyProjects/InfoWire/.github/workflows/daily-sheet-sync.yml).

---

## Настройка Firebase Firestore Rules

В **Firebase Console → Firestore Database → Rules** опубликуйте правила:

```javascript
rules_version = '2';
service cloud.firestore {
  match /databases/{database}/documents {
    match /car_models/{docId} { allow read, write: if true; }
    match /brand_logos/{docId} { allow read, write: if true; }
    match /tracker_guides/{docId} { allow read, write: if true; }
    match /app_users/{docId} { allow read, write: if true; }
    match /pending_changes/{docId} { allow read, write: if true; }
    match /audit_logs/{docId} { allow read, write: if true; }
    match /sync_logs/{docId} { allow read: if true; allow write: if false; }
  }
}
```

---

## Секреты GitHub Actions (`Settings → Secrets and variables → Actions`)

- `FIREBASE_SERVICE_ACCOUNT_JSON` — JSON-ключ Service Account (для импорта Google Таблицы в Firestore).
- `GOOGLE_SHEET_ID` — ID таблицы-зеркала (если исходная таблица доступна только личному аккаунту).
- `GOOGLE_SERVICES_JSON` — содержимое `android/app/google-services.json`.
- `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASS`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASS` — постоянный release-ключ для обновлений APK поверх установленного приложения.
