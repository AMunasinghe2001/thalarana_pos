# Desktop password reset links

The Windows app redirects Supabase password recovery links to:

```text
thalarana-pos://auth-callback
```

Add that exact URI under **Supabase Dashboard → Authentication → URL
Configuration → Redirect URLs**. Keep the password recovery email template's
button/link pointed at `{{ .ConfirmationURL }}` so Supabase can verify the
recovery token before returning to the app.

The Windows runner registers the `thalarana-pos` URI scheme for the current
Windows user when the app starts. The recovery link must be opened on the same
Windows device that requested it so the Supabase PKCE verifier is available.
