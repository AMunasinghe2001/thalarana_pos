# Thalarana POS

Android tablet point-of-sale app for a Rice & Koththu restaurant.

## Run locally

Obtain the **anon/public** key from Supabase Dashboard > Project Settings > API,
then replace the placeholder SUPABASE_ANON_KEY in the root `.env` file.
For a fresh checkout, copy `.env.example` to `.env` first. Then run:

```powershell
flutter pub get
flutter run
```

`main.dart` loads `.env` before initializing Supabase. Missing values and the
placeholder key stop startup with a configuration error. Restart the app after
editing `.env`. CI must create `.env` before building, because it is ignored by Git.
The file is bundled as an app asset, so use only a Supabase public/anon key;
never place service-role keys or other server secrets in it.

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
