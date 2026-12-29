# Databases

## PostgreSQL (Supabase): `supabase/migrations`
| Table | Holds | Read by its owner |
|---|---|---|
| `profiles` | Daily limit | yes |
| `products` | What can be bought and the credits it gives | everyone |
| `subscriptions` | One row per Apple original transaction | yes |
| `store_transactions` | Each Apple transaction ever counted; kept without a name after deletion | no |
| `credit_wallets` | Available and held credits, never below zero | yes |
| `credit_transactions` | The ledger; can only be added to | yes |
| `ai_generation_jobs` | Jobs; the provider's reference is hidden | yes, except two columns |
| `assets`, `user_projects`, `user_project_versions` | Cloud projects | yes |
| `audit_log` | Refunds, corrections, deletions; can only be added to | no |

### Row level security
It is on, and forced, for every table. `anon` may read `products`. `authenticated` may read its own rows and **write nothing**. All changes go through the `api_*` functions, which only `service_role` may call, and that key exists only in the Worker. So a stolen public key or a changed app can't add credits.

### The ledger
`available + reserved` changes only together with a ledger line, in one transaction, with the wallet row locked. Each line has a unique `ref` (`reserve:job`, `settle:job`, `release:job`, `store:transaction`, `refund:transaction`, `admin:ref`), so doing something twice changes nothing.

| Event | available | reserved |
|---|---|---|
| Purchase or paid period | +n | |
| Job starts | −c | +c |
| Job succeeds | | −c |
| Job fails or is cancelled | +c | −c |
| Apple refunds | −min(n, available) | |

Plans: free 512 MB of cloud space; Premium 50 GB and 100 credits a month (1200 a year). To change them: `products`, and `private.cloud_limit`.

## D1 (SQLite): `server/migrations`
`creators`, `templates`, `template_versions` (ten newest), `template_uses` (per day, sixty days), `template_ratings`, `template_favourites`, `reports`, `claims`, `moderation`, `music_blocks`, `counters`. Tokens are stored as SHA-256; network addresses only as keyed hashes.

Tables the plan mentioned that don't exist, and why: `music_tracks`, `music_licenses` and `music_analysis` are `library/index.json` and the phone's beat maps; `user_consents` stays on the phone, which is where sending is stopped; `template_assets` isn't needed because templates hold no files.
