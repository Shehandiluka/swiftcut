# Project format 2 (`swiftcut.project`)

A project is a folder named by its UUID. Media files are copied in and never changed afterwards; edits only change `project.json`.

```json
{ "format": "swiftcut.project", "version": 2, "minReader": 2, "writer": "ios/2.0.0", "savedAt": "2026-12-29T10:00:00Z", "project": { … } }
```

| File | Meaning |
|---|---|
| `project.json` | The current project |
| `project.prev.json` | The last good one before it |
| `project.v1.json` | The original, untouched, if it was made by SwiftCut 1.x |
| `project.damaged.json` | What was unreadable when someone chose to recover |
| `*.beats.json` | A kept beat map ([beat-map.md](beat-map.md)); can always be made again |

**Reading.** `minReader` higher than this app's version: the project is shown as "needs a newer SwiftCut" and left alone. Unknown fields are ignored; new fields are optional. Numbers outside sane limits count as damage. A damaged project stays in the list with a Recover button; it never just disappears.

**Writing.** Write to a new file, read it back and compare, keep the last good one, then swap. Failure is shown in the editor with a Retry; the person is told before leaving with unsaved work.

**Migration 1 → 2.** Version 1 was the bare `project` object. Sounds get a `role`: `voice` if they carried the voice-over's fixed name, otherwise `music`. The original bytes are kept.

**Adding version 3.** Raise `version`; raise `minReader` only if older apps would do harm; add `Migration.from2`; add a stored version 2 file to the tests.

## Main fields
`clips`, `overlays` (media, source range, speed or `curve`, `pose` and `keys`, `crop`, `look`/`lookAmount`/`lookKeys`, `adjust`, `pro` {grade, mask}, `fx`, `chroma`, `cutout`, `blend`, `transition`, `volume`/`volumeKeys`), `texts`, `audios` (`role` music/voice/effect/clip, `origin` bundled/library/imported/recorded/generated, `library` id, `beats`, `strong`, `bpm`, `sure`), `effects`, `duck`, `hiddenTracks`, `lockedTracks`, `from` (template id, version, code, creator).

## In the cloud
A saved version is a manifest: `{format, version, files: [{name, sha256, bytes}]}`. Files are stored once per person by fingerprint. A save names the revision it is based on; if the server has moved on it answers 409 and both versions are kept until the person chooses. The ten newest versions can be brought back.
