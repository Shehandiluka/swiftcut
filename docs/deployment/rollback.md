# Going back

1. **Switch it off first.** `OFF="studio"` (or `sync`, `store`, `ai`, `gallery`, a provider, a model) in `wrangler.jsonc` and deploy. Apps notice at their next launch.
2. **Server code:** `npx wrangler rollback`. The API only grows within v1, so an older app keeps working with a newer server.
3. **D1:** `npx wrangler d1 time-travel restore swiftcut --timestamp=…` brings back the last thirty days on a paid plan (seven on the free one). `server/rollback/0002_platform.sql` takes the second migration away; ratings, versions and claims are lost.
4. **Postgres:** `supabase/rollback/20261229000200_functions.sql` loses no data. `…000100_core.sql` deletes purchases, credits and projects: only for a project that nobody uses. For a live one, restore a backup.
5. **The app:** a released version can't be taken back from phones. Version 1.3 can't read projects saved by 2.0 (it shows them as unreadable or not at all), but `project.v1.json` in each folder is the file 1.3 wrote.

CI applies the migrations, undoes them and applies them again on every change.
