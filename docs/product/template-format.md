# Template format 1 (`swiftcut.template/1`)

The exact description, with every field and limit, is [`spec/template.schema.json`](../../spec/template.schema.json) (JSON Schema 2020-12). The server checks published templates with that same file, so the two can't drift apart.

- `slots`: the main pictures in order. `length` in seconds, `transition`, and `clip`: everything that was done to the clip, with `"file": "-"` where its media was. `accepts` is `any`, `photo` or `video`.
- `overlays`: the same, for pictures on top; `clip.start` says when.
- `texts`, `effects`, `duck`, `aspect`, `background`, `tint`.
- `music` (one track by catalogue id, SwiftCut 1.x) or `sounds` (tracks with exact placing). **Only catalogue ids, never a recording.**
- `requires`: names such as `fx.vhs` or `mask.heart`. An app that lacks one says "needs a newer SwiftCut" and doesn't open it half-right.
- `version` rises with each published update; `id` and code stay. A project remembers which version it came from.

## What a template can't hold
Captions of one particular speech, voice-overs, the person's own sound files, LUT files, stabilising data and processed voices. The save screen lists the ones a project has before saving. A template saved **on the phone** may keep the person's own song; sharing or publishing always leaves it out.

## Life of a published template
`code_only` (works by code) → `in_review` (asked for the lists) → `listed` or `rejected` (the code still works). An update goes through review again. Three reports from different networks hide one nobody has looked at; an approved one needs six, or one per hundred uses if that is more. Administrators see both at `/admin`.
Upheld copyright claims and blocked music hide a template at once.
