# SwiftCut
A video editor for iPhone, Sinhala first. Swift Labs.

- `SwiftCut/Model` project data and storage, `Engine` composition, rendering, export and sound analysis, `Audio` beats, `Captions`, `Smart` (one-tap edit, vlog), `Templates`, `Library`, `Platform` (accounts, sync, AI video, shop, permissions), `UI`.
- `server/` is the Cloudflare Worker, `supabase/` the PostgreSQL database, `library/` the online music and templates, `spec/` the template schema. Everything is explained in [docs](docs/README.md).
- `project.yml` is the source of the Xcode project (`brew install xcodegen && xcodegen generate`). Pushing to `main` builds and tests on a GitHub Mac; results are on the `ci-out` branch.
- `Tools/make_assets.py` rebuilds the fonts (SIL OFL), the original music loops and the icon.
