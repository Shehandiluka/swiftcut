# Vlog

Twenty or thirty clips of a day go in; a finished vlog comes out; the person says what should be different.

**Watching** (`Vlog.look`, on the phone). Six times a second each clip is judged for sharpness, light, movement and shaking; Apple's sound classifier and SwiftCut's listener find sentences; Vision finds a face; the file says when it was filmed and how many frames a second it has. Of clips longer than 40 seconds five stretches are watched. This runs while the person answers the questions.

**Asking.** Length (15 s to 10 min), shape (9:16, 16:9 or both), style (Travel, Daily, Energy, Calm), talking, subtitles and their language, real sound, music, slow motion, effects, title, place, closing words, and anything else in free words. Everything has a sensible answer already.

**Choosing** (`Vlog.choose`). Whole sentences first, shared between the clips where someone talks, up to 60% of the length (40% for Energy). Then the best moment of every clip, then second moments of the best ones. If there is less room than clips, the best stay, with the first and last of the day. The order is the order of filming.

**Building** (`Vlog.lay` → an ordinary project).
- Pictures change on the beat; sentences keep their own length.
- Slow motion only where the clip was filmed at 50 frames a second or more, because slowing others stutters.
- Slow pushes and pulls, speed ramps, transitions between pictures (never into a sentence), short light, mirror and blur accents.
- A clip of the wrong shape follows the face if someone talks, and otherwise lies over its own blurred copy.
- Colour by style, brightness evened out; a picture over sentences longer than six seconds; three glimpses at the start when the vlog is 40 seconds or longer.
- Music loops from its first strong beat, drops while someone talks and fades at the end.

**Changing.** Buttons, numbers under the shots, or words in Sinhala or English ("3 වෙනි clip එක අයින් කරන්න"). Usual requests are understood on the phone; others go to the writing AI, with permission, and only commands from a fixed list are accepted back. Everything can be undone. Changes need no second watching, and subtitles stay with their sentence.

The plan is kept as `vlog.json` in the project, so the vlog can be changed later from Projects. A change made there replaces what was done by hand in the editor, and the app says so.

**Limits.** Subtitles need a connection. It judges pictures by sharpness, light and movement and doesn't understand what is in them: it can't tell a birthday cake from a wall that is equally sharp. A clip with loud music from a shop behind the voice may not count as talking.
