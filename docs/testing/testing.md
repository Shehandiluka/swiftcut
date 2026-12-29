# Testing

| What | Run | Where |
|---|---|---|
| App: unit, rendering and screen tests | Push to `main` or `v2`; or `xcodegen generate && xcodebuild test -scheme SwiftCut …` on a Mac | GitHub `App` workflow; numbers and pictures on `ci-out-*` branches |
| Server, database, library | `cd server && npm ci && npm test` | GitHub `Server` workflow |
| The built server in Cloudflare's own runtime | `npx wrangler deploy --dry-run --outdir /tmp/swiftcut-out && node test/runtime.mjs` | the same |
| Library fingerprints and licences | `python3 Tools/index_library.py --check` | the same |

The database tests start a throw-away PostgreSQL (needs `initdb`, version 14 or later) and use the real migrations and roles. The server tests send real requests to the Worker's code with that database behind it; only Google, Runway, fal, Apple and R2 are stand-ins, and `runtime.mjs` repeats the important parts with the real D1 and R2 engines.

## What is covered
Project migration, damage, recovery and failed saves; cuts, layers, locks, volume and look over time; crop, looks, effects, masks, transitions by their pixels; export sizes, rates and codecs, stopping and missing files; pace and beats of all seventeen tracks; cuts on beats in every mode; licences; permission before sending; templates keeping every edit; the vlog planner over every length and style, and once from files to picture. On the server: sign-in tokens, other people's data, credits under twenty requests at once, Apple receipts with a forged chain, refunds, conflicts, quotas, limits, claims, deleting accounts, migrations forwards and backwards.

## What isn't
- A real iPhone: camera, microphone, Photos, heat, memory, battery, 4K and HDR clips, calls, VoiceOver by a person.
- The real services: Supabase Auth, Runway, fal, App Store purchases, email.
- Subtitle accuracy for Sinhala vlogs with noise.
- Load: how many people at once the service carries.
