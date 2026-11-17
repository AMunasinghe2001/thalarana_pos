# Thalarana POS

Android tablet point-of-sale app for a Rice & Koththu restaurant.

## Run locally

Obtain the **anon/public** key from Supabase Dashboard > Project Settings > API,
then run without committing it:

```powershell
flutter pub get
flutter run --dart-define=SUPABASE_ANON_KEY="your-supabase-anon-key"
```

For Android release builds, pass the same value to `flutter build apk` or store
it in your CI secret manager. The Supabase URL is in
`lib/core/config/supabase_config.dart`.

## Project structure

```text
lib/
  core/       # shared config, theme, reusable widgets
  features/
    auth/     # staff authentication
    pos/      # tablet order entry
    orders/   # active and historical orders
    printer/  # Bluetooth receipt printing
```
