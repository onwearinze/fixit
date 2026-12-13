# FixIt 9ja service announcement broadcast

A dedicated Supabase Edge Function `announcement-broadcast` is deployed to the production `fixit` project. It is manually authenticated in-function so signed unsubscribe links and RFC one-click unsubscribe requests can be processed; all send/preview requests require a valid signed-in administrator JWT, `profiles.role = admin`, and AAL2.

The Admin workspace component `EmailAnnouncementAdmin` previews the audience and sends the service announcement in batches of 50. It reads the existing engagement preference state and excludes users who have disabled participation emails, unsubscribed, or completed account deletion. Each successful send is logged as `fixit_service_announcement_20261213`, and later runs skip logged recipients.

The announcement includes separate locality instructions for verified and unverified members, push notification opt-in guidance, referral rewards, the live 5-point daily visit award, community reporting, and a clearly non-committal note about possible future Solana token integration.

The function is deployed directly to Supabase production. The frontend component is included in this source update and must be built and pushed to the GitHub `main` branch before the Admin workspace exposes its controls.
