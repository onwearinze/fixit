# Fix AI — self-owned FixIt reasoning engine

This update removes Cloudflare Workers AI and all external model inference calls. The reasoning core is plain TypeScript in `src/engine.ts` and `src/knowledge.ts`; it has no Cloudflare imports or provider SDKs. The Worker file is only an HTTP/authentication adapter and can be moved to another standard TypeScript server runtime.

## What this version does
- Authenticates each request against Supabase Auth; anonymous sessions are rejected.
- Uses a local FixIt knowledge corpus, token normalisation, synonym expansion, weighted retrieval, contextual follow-up handling, intent classification and evidence-linked response composition.
- Returns the evidence entry IDs and a confidence estimate with each answer.
- Uses no generative model, no external AI API and no Cloudflare AI binding.
- Does not query private FixIt database tables or claim access to account-specific information.
- Keeps private chat storage and its existing owner-only RLS migration.

## Honest capability boundary
This is a domain-specific reasoning and retrieval engine, not a foundation language model. It can interpret common natural-language questions about the FixIt domain and compose grounded answers from its knowledge base. It will not have unrestricted generative reasoning or reliably answer arbitrary questions outside that corpus. The architecture keeps the core independent so a self-hosted inference engine could be added later only by explicit approval.

## Deploy configuration
The hosting adapter currently uses standard Fetch APIs and Supabase Auth token verification. `wrangler.toml` is only a deployment configuration; the intelligence implementation itself is platform-independent. Set the actual Supabase URL, public anon/publishable key and exact allowed origins before deployment. Never use a service-role key in this Worker.
