# FixIt 9ja — Supabase Auth email branding

These templates extend the FixIt email identity to Supabase-managed authentication messages. They are separate from the Resend-backed engagement emails.

## Included templates

- `supabase/email-templates/confirm-signup.html` — Confirm signup
- `supabase/email-templates/invite-user.html` — Invite user
- `supabase/email-templates/magic-link.html` — Magic link
- `supabase/email-templates/change-email.html` — Change email address
- `supabase/email-templates/reset-password.html` — Reset password
- `supabase/email-templates/reauthentication.html` — Reauthentication code

## Apply in Supabase Dashboard

1. Open the FixIt Supabase project.
2. Go to **Authentication → Email Templates**.
3. Open each matching template type.
4. Copy the corresponding HTML file contents into its **Body** field.
5. Set the subject lines below.
6. Save and send test messages before enabling the release for all users.

| Template | Suggested subject |
|---|---|
| Confirm signup | Confirm your FixIt 9ja account |
| Invite user | You are invited to FixIt 9ja |
| Magic link | Your FixIt 9ja sign-in link |
| Change email address | Confirm your new FixIt 9ja email address |
| Reset password | Reset your FixIt 9ja password |
| Reauthentication | Your FixIt 9ja security code |

The templates use Supabase's standard variables: `{{ .ConfirmationURL }}`, `{{ .Email }}`, `{{ .NewEmail }}`, and `{{ .Token }}` as appropriate. Keep the confirmation and recovery redirect URLs configured in **Authentication → URL Configuration** and allow `https://fixit9ja.org/**`.

## Important delivery note

Changing template HTML does not configure a custom SMTP provider. Supabase Auth must have an appropriate email delivery provider configured for production volume and deliverability. The Resend-backed engagement function continues to use `noreply@fixit9ja.org` independently.
