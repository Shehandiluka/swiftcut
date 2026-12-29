# Architecture

```mermaid
flowchart LR
  subgraph Phone
    UI[SwiftUI screens] --> Editor[Editor state] --> Engine[Composition, rendering, export]
    Editor --> Files[(Project folders)]
    UI --> Consent{Permission}
    Consent --> Net[API and Speech clients]
  end
  Net -->|v1 JSON over HTTPS| W[Cloudflare Worker]
  Net -->|sign-in only| Auth[Supabase Auth]
  W --> D1[(D1: public templates)]
  W --> PG[(Supabase Postgres: people, money, projects)]
  W --> R2[(R2: private files)]
  W --> G[Gemini]
  W --> V[Runway / fal]
  Apple[App Store] -->|signed notifications| W
  Phone -->|purchases| Apple
  Phone -->|catalogue, music| Pages[GitHub Pages: library/]
```

## The phone comes first
Editing, rendering, captions styling, beat analysis, templates, backup and export happen on the phone and need no account and no connection. A server feature that isn't switched on is shown as not started; nothing pretends.

| Folder | What it does |
|---|---|
| `Model` | Project values, storage, format versions, recovery |
| `Engine` | AVFoundation composition, Core Image compositor, export, Vision, sound clean-up |
| `Audio` | Streaming, fingerprints, beat map, beat synchronisation |
| `Captions`, `Smart` | Speech, translation, voice, one-tap edit, commands |
| `Templates`, `Library` | Template engine, catalogue, licences, favourites, folder backup |
| `Platform` | Consent, configuration, account, gallery, AI studio, sync, shop, diagnostics |
| `UI` | Five tabs (Home, Templates, Create, Projects, Profile) and the editor |

Third-party code in the app: none.

## Who owns which data
| Data | Lives in | Why there |
|---|---|---|
| Projects and media | The phone; R2 and Postgres when synced | Local first |
| Published templates, creators, ratings, reports | D1 | Public, read often, no money in it |
| Accounts, purchases, credits, AI jobs, project versions | Postgres | Needs transactions and row level security |
| Music and built-in templates | `library/`, served as static files | Versioned with the code, checked by fingerprint |
| Permission given, preferences, favourites | The phone (creator and account favourites also in D1) | Nobody else needs them |

There are two databases on purpose: a busy public catalogue can't slow down or endanger the one that holds money. The only link between them is `creators.user_id`.

## Contracts other platforms can use
The project format, template format, beat map and the `/v1` API are plain JSON and mention nothing from iOS. Times are seconds, places are shares of the canvas, looks and effects are names. An Android app would need its own renderer for those names; `requires` in a template tells it which. **There is no Android code in this repository.**

## Decisions worth knowing
- **HDR is converted to SDR.** The compositor works in 8-bit Rec. 709. HDR clips are tone-mapped on the way in and marked in the project; HDR export isn't offered.
- **Export can't go on for long in the background.** iOS doesn't let an app use the GPU there. SwiftCut finishes within the time it is given, or stops cleanly, removes the partial file and offers to start again.
- **Dark only.** Colour is judged against a dark neutral surround, as in other editors.
- **No queue service.** A clock in the Worker (every two minutes) and the phone's own polling move AI jobs forward. All state is in Postgres, so a queue can be added later without changing the API.
