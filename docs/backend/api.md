# API v1

Base: `https://cut.swiftlabslk.com/v1`. JSON in and out, dates in ISO 8601 UTC. Errors are `{"error": "code"}` with a fitting status; no other detail is ever returned. `Authorization: Bearer` holds a Supabase access token (**A**) or the 64-character token a phone gets with a creator profile (**C**).

| Address | Who | |
|---|---|---|
| `GET /config` | | `{features, auth?, minApp?}`. A feature is listed only if its keys are really there |
| `POST /creators` `{handle, name, agreed}` | –/A | Makes a profile. Without A it answers with a `token` |
| `GET PATCH DELETE /me` | A/C | Own profile with all templates and their status |
| `POST /me/link` `{token}` | A | Moves a phone's profile to the account |
| `GET /creators/:handle` | | Public page |
| `GET /templates?sort=featured\|trending\|new&category&q&after` | | `{templates, next}`; only approved ones |
| `POST /templates` `{template, about, categories, list}` | A/C | `{code, version, status}` |
| `GET /templates/:code` · `PUT` · `DELETE` | –/A/C | Read, publish a new version, remove |
| `POST /templates/:code/use` | | Counts at most ten a day from one network |
| `PUT DELETE /templates/:code/favourite`, `PUT …/rating {stars}` | A/C | One per person; not for one's own |
| `POST /templates/:code/report {reason}` | | hate, sexual, violence, spam, stolen, other |
| `POST /claims` (also the form at `/copyright`) | | Copyright claim, read by a person |
| `GET PATCH DELETE /account`, `GET /account/credits` | A | Plan, credits, daily limit, everything deleted with `{confirm: "delete"}` |
| `GET /studio/models` | | What can be made, and the price in credits per second |
| `POST /studio/jobs` + `Idempotency-Key` | A | `{kind, model, seconds, aspect, prompt, image, credits}`; `credits` must equal the price |
| `GET /studio/jobs`, `GET DELETE /studio/jobs/:id` | A | Progress; cancelling works only before the provider starts |
| `GET /media/:job?e&s` | signed | The finished video, for an hour |
| `POST /ai/voice \| translate \| ai \| speak` | | Speech to text, translation, writing, text to speech |
| `GET /projects`, `GET PUT DELETE /projects/:id` | A | Versions; `PUT {name, base, manifest}`, 409 when out of date |
| `POST /assets/missing`, `PUT GET /assets/:sha256` | A | Files up to 64 MB in one go |
| `POST /assets/:sha/parts`, `PUT …/parts/:n?upload`, `POST …/complete?upload` | A | Larger ones in 32 MB pieces, up to 5 GB |
| `POST /store/transactions {jws}` | A | A purchase as StoreKit signed it |
| `POST /store/notifications` | Apple | App Store Server Notifications, version 2 |
| `POST /diagnostics` | | Crash and speed reports, only with permission |
| `/admin/*` | admin key | Queue, decisions, claims, blocked music, credit corrections, numbers |

Codes the app has words for: `unauthorized slow_down daily_limit handle_taken bad_handle not_allowed music_rights not_found too_many no_credits spending_limit unsafe too_large quota already_running price_changed other_account bad_receipt unavailable`.

Pages for people: `/`, `/t/:code`, `/@handle`, `/t/#data`, `/privacy`, `/terms`, `/support`, `/copyright`, `/admin`.

## The shared service
SwiftCut 1.x uses the Swift Akuru Worker for captions and translation. Version 2 uses it only while its own `ai` feature is off. It isn't changed by anything here.
