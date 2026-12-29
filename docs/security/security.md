# Security

| Threat | What stops it |
|---|---|
| Changing one's own credits or plan | No write access for users; server functions only; Apple's signature is checked to its root certificate, app id, environment and owner |
| Using one purchase twice, or on two accounts | Unique transaction ids that outlive the account; first account keeps it |
| Paying twice, or spending the same credits twice | Idempotency key, row lock, unique ledger references; tested with twenty requests at once |
| Reading someone else's project, job or video | Every query carries the person's id; answers 404; R2 keys hold the person's id; video links are signed and last an hour |
| Forged sign-in tokens | ES256/RS256 against Supabase's published keys, plus issuer, audience, role and expiry; the token doesn't choose the algorithm; anonymous sign-ins refused |
| Harmful templates | Rebuilt field by field from the schema; the phone checks again; links, phone numbers and the worst words refused; review before listing |
| Taking templates down with false reports | One report per network, more needed for approved and popular ones, every hiding is logged |
| Script injection on the web pages | Everything escaped, no scripts except with a nonce, strict content policy; the desk writes text only |
| Running up the AI bill | Limits per phone, network and day for everyone; credits held before a paid call |
| Secrets in the app | There are none. Supabase's public key is meant to be public. A person's own Gemini key and tokens are in the Keychain, on this device only |
| Secrets in the repository | `.env` files ignored; CI looks for known key shapes |
| Missing configuration | `HASH_SECRET` or `ADMIN_TOKEN` shorter than 32 characters: refused, never a fallback |

**Logs** hold the kind of failure and a status, never tokens, text, media or addresses. Worker observability is off.

## Known limits
- The administrator's key is one shared secret. Put `/admin*` and `/v1/admin/*` behind Cloudflare Access before more than one person uses it.
- Premium templates are marked, and the app asks for Premium, but their JSON can be fetched by anyone who knows the address.
- Large files (over 64 MB) are checked against their fingerprint by the phone that downloads them, not by the server.
- `STORE_SANDBOX=allow` is needed for TestFlight and App Review. A TestFlight tester can therefore get credits without paying; switch AI video on for testers with that in mind, or set `STORE_SANDBOX=no` once the app is approved and check review builds separately.
- The first check of descriptions for AI video is a short word list. The provider's own moderation is the real one.
- The country for music licences comes from the phone.
