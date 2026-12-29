# AI providers

## AI video
| Model | Provider | Kinds | Provider's price | Credits per second |
|---|---|---|---|---|
| Gen-4 Turbo | Runway | picture | $0.05/s | 5 |
| Gen-4.5 | Runway | picture, text | $0.12/s | 12 |
| Kling 2.5 Turbo Pro | fal | picture, text | $0.07/s | 7 |

Prices were read from the providers' pages on 29 December 2026. **Check them before switching on**: one credit is meant to stand for one US cent of cost. They are in `server/src/providers.js`, and changing one there needs no new app; a phone that shows an old price gets `price_changed`.

How a job runs:
1. The phone asks permission (AI video), shows the price, and sends one request with a key of its own.
2. The Worker checks the sign-in, the words, the picture's type and size and the price. Postgres holds the credits, unless the balance, the daily limit or three open jobs stand in the way.
3. Only then is the provider called. If it refuses, the credits go back.
4. The phone, or the Worker's clock, asks how it is going. A finished video is copied to R2 **before** the job counts as done, and then the credits are used.
5. Failed, cancelled, lost or older than two hours: the credits go back. After thirty days the video is deleted.

A repeated request returns the first job. A finished job can't change again. If the Worker dies between the provider's answer and writing it down, the person gets the credits back and Swift Labs bears the cost.

**Adding a provider:** an object with `start`, `look`, `cancel` and `head`, its models in `MODELS`, and its key. Nothing else changes. Switch one off at once with `OFF="fal"` or a model's id.

**Not tested against the real services.** The adapters follow the published documentation and are tested with stand-ins; no key was available. Make one video with each model before opening the feature.

## Text and speech
Google Gemini: `gemini-flash-latest` for speech to text, translation and writing, `gemini-3.8-flash-lite-tts` for voice. Limits each day: per phone 300/300/60/40, per network fifteen times that, for everyone together `AI_DAILY_MAX`. Nothing is stored or logged. A person's own key bypasses the server.

## On the phone, without any provider
Background removal, object removal, tracking, skin and face, silence cutting, one-tap edit, beat analysis and stabilising use Apple's frameworks and SwiftCut's own code.
