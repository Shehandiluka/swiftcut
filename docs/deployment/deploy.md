# Deployment

Each step says what it switches on; the app notices by itself through `/v1/config`.

**Before you start:** Node 22, the repository, a Cloudflare account that holds `swiftlabslk.com`, and for steps 3 to 5 a Supabase account. Run `cd server && npm ci && npm test`.

## 1. Templates, codes and web pages
```sh
cd server
npx wrangler login
npx wrangler d1 migrations apply swiftcut --remote     # the tables from 0001 are there and empty; it is safe to run
openssl rand -hex 32 | tee /dev/tty | npx wrangler secret put ADMIN_TOKEN    # keep this one in a password manager; it opens /admin
npm run deploy                                         # also makes HASH_SECRET the first time
curl https://cut.swiftlabslk.com/v1/config             # {"features":["gallery"]}
```
## 2. Own AI for captions, translation and voice
`npx wrangler secret put GEMINI_API_KEY`. Set a budget alert at Google first. `AI_DAILY_MAX` in `wrangler.jsonc` caps the whole service.

## 3. Accounts and cloud projects
1. Make a **new** Supabase project only for SwiftCut (not SmartPOS). Region: Mumbai or Singapore.
2. `npx supabase link --project-ref REF && npx supabase db push` from the repository's root, or run the two files in `supabase/migrations` in order in the SQL editor.
3. Authentication → turn on email confirmation; Site URL `https://cut.swiftlabslk.com`; minimum password length 8; leaked password protection on; set up your own SMTP, because the built-in mail sends only a few an hour.
4. `npx wrangler r2 bucket create swiftcut-media`, then remove the comment marks before `r2_buckets` in `wrangler.jsonc`.
5. Secrets: `SUPABASE_URL`, `SUPABASE_ANON_KEY` (publishable), `SUPABASE_SERVICE_KEY` (secret). Deploy.
6. Check with the Supabase advisors that no table is without row level security.

## 4. Purchases
1. App Store Connect → Business: the Paid Apps agreement, bank and tax details have to be active.
2. Make a subscription group "SwiftCut Premium" with `com.swiftlabslk.swiftcut.premium.monthly` and `.yearly`, and consumables `com.swiftlabslk.swiftcut.credits.100` and `.500`. Prices must cover the provider's cost, Apple's share and tax.
3. App information → App Store Server Notifications, version 2, both addresses: `https://cut.swiftlabslk.com/v1/store/notifications`.
4. Buy each one in the sandbox, restore, let one expire, refund one.

## 5. AI video
Secrets `RUNWAY_API_KEY` and/or `FAL_KEY`, with a spending limit at the provider. Make one short video with each model. See [ai-providers.md](../backend/ai-providers.md).

## Environment variables
Secrets: `HASH_SECRET`*, `ADMIN_TOKEN`*, `GEMINI_API_KEY`, `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_KEY`, `SUPABASE_JWT_SECRET` (old projects), `RUNWAY_API_KEY`, `FAL_KEY` (* always needed). Plain, in `wrangler.jsonc`: `BUNDLE_ID`, `STORE_SANDBOX`, `AI_DAILY_MAX`, `OFF` (features, models or providers to switch off), `MIN_APP`. App: `SWIFTCUT_API` in `project.yml`. For local work copy `server/.env.example` to `server/.dev.vars`.

## Day to day
Cloudflare builds and deploys the server by itself on every push to the branch chosen under the Worker's Settings, Builds (now `v2`), from the folder `/server` with `npm run deploy`.
Look at `/admin` daily: Apple expects reports to be answered within 24 hours. Watch the `jobs` numbers for failures and `cloudBytes` for cost.
