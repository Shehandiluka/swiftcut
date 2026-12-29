# Privacy

Nothing leaves the phone before its own permission has been given. The check is in the network layer, so no screen can forget it. Permissions are reviewed and withdrawn in Profile → Privacy; a change of wording or receiver raises `Consent.version` and everyone is asked again.

| Permission | What is sent | To whom | Kept |
|---|---|---|---|
| Speech into text | Sound of the parts with speech | Swift Labs server → Google Gemini | no |
| …with one's own key | The same, and up to 80 corrected spellings | Google directly | by Google's terms |
| Translation and writing | Text | Swift Labs server → Google | no |
| AI voice | Text | Google | no |
| AI video | One picture without location data, the description | Swift Labs server → Runway or fal | description and video, 30 days |
| Cloud projects | The chosen projects with their media | Swift Labs (Cloudflare R2, Supabase) | until removed |
| Problem reports | Apple's crash and speed reports, a few counters | Swift Labs (R2) | 90 days |

Without a permission question, because they are the thing asked for: publishing a template, reporting one, opening one by code, signing in, buying. The app also fetches the public library and `/v1/config`, which tells the server an address and nothing else.

`PrivacyInfo.xcprivacy` lists the same data types, no tracking, and the reasons for user defaults (CA92.1), disk space (E174.1) and file times (C617.1). The App Store privacy answers must say the same; see [release/checklist.md](../release/checklist.md).

**Deleting.** Deleting the account removes the profile, templates, ratings, projects, files, videos, credits and the sign-in at once. What stays: transaction numbers without a name, and an audit line that an account was deleted. Deleting the app removes everything on the phone.

The public policy is at `/privacy` (`server/src/pages.js`). Change both together.
