# Audio analysis and beat synchronisation

## Beat map (`swiftcut.beatmap/1`)
```json
{ "schema": "swiftcut.beatmap/1", "analyser": "1.0.0", "source": {"sha256": "…", "duration": 41.2},
  "tempo": {"bpm": 124, "confidence": 0.71, "alternatives": [62]}, "beats": [{"t": 0.48, "strength": 0.9, "downbeat": true}],
  "onsets": [0.48], "sections": [{"start": 0, "end": 15.5, "energy": "low", "confidence": 0.6}] }
```
The analysis runs on the phone, on the imported file, read in pieces so long songs don't fill the memory.

1. 22 050 Hz mono, 1024-point FFT every 256 samples (11.6 ms).
2. Rise in log magnitude in three bands (below 180 Hz, to 2.5 kHz, above) is the onset strength, with the slow swell removed.
3. Autocorrelation with multiples 1, 2, 3 and 4 scores paces of 55 to 200 BPM, with a mild preference around 112. The score of the winner is the confidence.
4. Dynamic programming picks beats that are strong and evenly spaced (Ellis, 2007).
5. The place in the bar with most bass becomes the downbeat. Energy over time gives the sections.

**Confidence.** Below 0.25, or with fewer than eight beats, the app says that it isn't sure and asks the person to check. It assumes four beats in a bar, so a waltz gets wrong downbeats. Doubled or halved pace is the usual mistake; ×2 and ÷2 buttons fix it. Changing pace within a song isn't followed well.

**By hand.** Tap the pace, move the grid, add or remove single beats, halve or double.

## Laying pictures on beats
Modes: every beat, every 2nd, every 4th, strong beats (the top 35% and downbeats), custom, and auto (a bar per picture in calm parts, one or two beats in busy ones). Cuts are never closer than 0.24 s.
The **middle** of a transition falls on the beat, because that is when the picture is seen to change; a transition takes at most 40% of the gaps beside it. Videos are cut to length, or slowed when too short. Pictures left over when the song ends get the average length.

## Words are something else
Beats say nothing about lyrics. Sung or spoken words come from speech recognition (Captions), with timing per phrase and word, correction by hand and highlighting; how good the timing is depends on the recording, and singing over music is recognised much less well than speech.
