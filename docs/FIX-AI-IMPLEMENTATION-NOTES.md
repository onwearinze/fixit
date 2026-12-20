# Fix AI implementation notes

The intelligence core is provider-independent TypeScript: `src/engine.ts` and `src/knowledge.ts`. No model SDK, Cloudflare AI binding, hosted inference endpoint or third-party search service is used. The Worker is a replaceable HTTP adapter that validates the signed-in Supabase identity and invokes the local engine.

The current engine performs query normalisation, synonym expansion, weighted lexical retrieval, lightweight intent classification, contextual follow-up rewriting and evidence-based response composition. Its source corpus is the authority for its answers. It is deliberately transparent about unsupported questions and private account information.

The existing React assistant and per-user Supabase chat tables remain in place. RLS must be tested with two separate accounts before production use. The browser's user-supplied memory note is private context, not shared knowledge or training data.

This is not a foundation model and should not be marketed as one. Advanced free-form reasoning requires a separately hosted model runtime; none is included or called by this release.
