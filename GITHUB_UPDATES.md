# GitHub Android updates

The app checks the latest stable release in the public repository
[`AMunasinghe2001/thalarana_pos`](https://github.com/AMunasinghe2001/thalarana_pos).
It downloads `app-release.apk`, checks its SHA-256 against both
`app-release.apk.sha256` and `thalarana-update.json`, then opens Android's
package installer after the user chooses Install. Android requires the user
to confirm the installation and allow installs from this app.

## Repository Actions secrets

In the existing public repository, open **Settings > Secrets and variables >
Actions > New repository secret**. Add these exact names; do not put secret
values in the repository:

| Secret name | Value |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | Base64-encoded release keystore file |
| `ANDROID_KEYSTORE_PASSWORD` | Keystore password |
| `ANDROID_KEY_ALIAS` | Release signing key alias |
| `ANDROID_KEY_PASSWORD` | Release signing key password |
| `SUPABASE_URL` | Supabase project root URL used to create the CI `.env` file (not the Data API URL ending in `/rest/v1`) |
| `SUPABASE_ANON_KEY` | Supabase anon/publishable key used to create the CI `.env` file |

The workflow uses GitHub's built-in `GITHUB_TOKEN` to publish releases in this
same repository. It does not require a personal access token or another repo.

## Create and encode the signing keystore

Create the Android upload keystore once and keep the keystore and both
passwords backed up privately. For example, from the project root in
PowerShell:

```powershell
keytool -genkeypair -v -keystore android/upload-keystore.jks -alias thalarana-pos-release -keyalg RSA -keysize 4096 -validity 10000
[Convert]::ToBase64String([IO.File]::ReadAllBytes('android/upload-keystore.jks')) | Set-Clipboard
```

Paste the clipboard value into `ANDROID_KEYSTORE_BASE64`. Add the password and
alias values to their matching secrets. Do not commit `android/upload-keystore.jks`
or `android/key.properties`.

The first release signed with this key cannot update an installation signed
with a different key (for example, a debug build). Install that first release
manually if Android reports a signing conflict. Later releases must keep using
the same keystore and alias.

## Publish version `1.0.2+3`

Set `version: 1.0.2+3` in `pubspec.yaml`, commit and push that change to `main`,
then run these commands from the project root:

```powershell
git tag -a v1.0.2+3 -m "Thal Arana POS 1.0.2+3"
git push origin main
git push origin v1.0.2+3
```

The `Publish Android update` workflow runs for `v*` tags and requires the tag
to exactly match the `pubspec.yaml` version. For this version it publishes a
stable GitHub Release with `app-release.apk`, `app-release.apk.sha256`, and
`thalarana-update.json`. Never replace a published tag or reuse an Android
version code. Increase both the version and build number for each update.
