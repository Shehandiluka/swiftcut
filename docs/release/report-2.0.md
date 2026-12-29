# SwiftCut 2.0: what was done, and what wasn't

29 December 2026, branch `v2`. "Works" means that a test or a picture from the simulator shows it. Nothing here has been tried on a real iPhone or against a live server.

1. **Features implemented.** Five-tab app; vlog maker; photos on the beat; music studio; template platform; AI studio; accounts, cloud projects, purchases and credits (app and server code); export centre; permission centre.
2. **Preserved.** Every 1.3 tool: captions, tracking, stabilising, retouch, object removal, ad maker, teleprompter, one-tap edit, word editing, translation, voice, backup. Their tests still run.
3. **Audit findings fixed.** F-01 permission before sending; F-02 privacy manifest and policy; F-03 no recordings in shared templates; F-04 versioned projects with recovery; F-05 failed saves are shown and retried. Also: stable sound ids, templates that keep all edits, streamed audio, export interruption, safer reports, hash-checked library, tidy-up of left-over media, cached Vision work, real beat maps, better backups, CI for server and library, crash reports with permission, preview quality setting. **HDR only partly**: converted to SDR, no HDR export.
4. **New screens.** Home, Templates, Create, Projects, Profile, Vlog (questions and review), Photos to music, Music studio, AI video, Premium, Creator, Account, Privacy, Storage, the `/admin` desk and `/copyright` form on the web.
5. **Video engine.** Crop, volume and look over time, track lock, hide and order, frame steps, new exporter (720p to 4K, 24 to 60 fps, H.264 and HEVC, quality).
6. **Music.** Library with licences, imported songs, favourites, search. 17 tracks, all Swift Labs' own instrumentals.
7. **Beats.** 16 of 17 tracks at the right pace; the other is heard at double pace, which a button corrects.
8. **Templates.** One schema for app and server, versions, codes, review before listing, ratings, reports, takedown.
9. **AI studio.** Two providers, jobs, held credits, cancel, thirty-day storage. Tested with stand-ins only.
10. **Backend.** Cloudflare Worker, also run in Cloudflare's own runtime.
11. **Migrations.** D1 `0002`, PostgreSQL two files, each with a tested way back. **Not applied anywhere.**
12. **Accounts.** Sign up, in, out, recovery, deletion. Email only; no Sign in with Apple.
13. **Subscriptions and credits.** StoreKit 2, Apple signatures checked on the server, ledger, refunds, limits.
14. **Creators.** Profiles, publishing, versions, attribution, moderation. No payouts.
15. **Security and privacy.** See `docs/security`. Row level security on every table.
16. **Performance.** Long audio is streamed; masks are cached; only the visible vlog shape is loaded. No measurements on a phone.
17. **Tests.** Server and database: 37 passed, and the runtime check. App: 61 unit tests and 7 screen tests, all passed on run 38 (commit 60a7766, iOS 26 simulator).
18. **Build.** 2.0.0 (1019) was archived and uploaded to TestFlight.
19. **Still needed from outside.** Cloudflare sign-in and deployment; a new Supabase project; an R2 bucket; Gemini, Runway or fal keys; App Store products and the Paid Apps agreement; licensed Sinhala songs; an email sender; real iPhones.
20. **Incomplete.** HDR export; export in the background beyond the time iOS gives; light appearance; Sign in with Apple; universal links; payouts; server-side lock on premium templates; administrators with their own accounts; preferences and permissions synced between phones. AI scenes, AI transitions, AI effects and AI music suggestions don't exist as separate generators. Android: contracts only.
21. **Switching things on.** `docs/deployment/deploy.md`, five steps, each independent.
22. **Readiness.** Ready for TestFlight. Not ready for the App Store until the checklist in `checklist.md` has been gone through on a real iPhone. The features without a server show as not started.
