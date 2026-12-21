# Fix AI — self-owned reasoning engine

This package contains a portable TypeScript FixIt-domain reasoning engine. It does not call a foundation model, external AI API, Cloudflare AI binding, vector database, or third-party inference service. The Worker file is only an HTTP/authentication adapter; the engine and knowledge base are ordinary TypeScript.

## Privacy boundary

- The browser no longer submits personal memory to the reasoning endpoint.
- The adapter verifies the caller's Supabase access token, then reads only `memory_enabled` and `personal_memory` from `fix_ai_user_settings` using that same caller token. Supabase RLS enforces row ownership.
- If the settings read fails, memory is omitted. The request never falls back to browser-supplied memory.
- Conversation history remains client-supplied context in this version. The UI obtains it through the authenticated Supabase client and owner-only RLS; it is bounded and treated only as untrusted conversational context, never as platform policy.
- Account balances, reports, votes, referral status and other private account records are not queried by this engine.
- No user conversation or memory is sent to a public search service or model-training service.

## Reasoning improvements

- intent classification for procedures, eligibility, explanation, comparison, privacy and account-specific questions;
- follow-up resolution against the latest user turn;
- synonym normalization, fuzzy typo matching, phrase matching, coverage scoring and inverse-document-frequency weighting;
- multi-entry evidence retrieval, confidence scoring and clarification when evidence is weak;
- explicit security warnings and refusal to invent live account status or changing policy values.

## Limits

This is a domain-specific retrieval and reasoning system, not a general-purpose generative language model. Its answers are constrained by the curated knowledge base. Expand `src/knowledge.ts` only with verified FixIt rules and guides; include a caution where a rule is variable or sensitive.

## Deployment

The Worker requires only ordinary HTTP runtime support and the existing Supabase URL/publishable key. Configure those values as deployment secrets/variables in the hosting environment. Do not commit real keys. No migration is included in this update; the existing private-chat schema and owner-only RLS policies are retained.
