# Release checklist

**Code**
- [ ] `App` and `Server` workflows are green for the exact commit
- [ ] Looked at the pictures on the `ci-out-*` branch, in Sinhala and English
- [ ] `MARKETING_VERSION` raised in `project.yml`
- [ ] A project made by the previous release opens, saves and exports

**On a real iPhone** (nothing below can be tested by CI)
- [ ] Record, teleprompter, pick from Photos, save to Photos, 4K import, HDR clip from the camera
- [ ] 1080p60 and 4K export; leave the app while exporting; a call while playing
- [ ] Ten minutes of editing: heat, memory, battery
- [ ] VoiceOver through New project → Export
- [ ] Permission question before the first captions; refuse, then allow in Profile

**Services** (if switched on)
- [ ] `/v1/config` lists what it should; publish, approve and open a template by code
- [ ] Sign up, sync to a second phone, change on both, delete the account
- [ ] Buy, restore, expire, refund in the sandbox; one AI video per model

**App Store Connect**
- [ ] Privacy answers: audio, user content, photos and videos, email, user id, purchases, crash and performance data; none for tracking. Leave out what isn't switched on
- [ ] Privacy policy `https://cut.swiftlabslk.com/privacy`, support `/support`, terms link in the description if there are subscriptions
- [ ] Age rating: user-generated content yes, with reporting, blocking and review
- [ ] Notes for review: no account needed to edit; a test account if accounts are on; how to report and block
- [ ] Manual release

**Build:** the TestFlight job is in the Swift Akuru repository (`apps-testflight.yml`), run by hand with `swiftcut`.
