# Motion: photos that perform

`Clip.move` (`Model/Move.swift`) says how a picture performs: its scene, how it comes in and leaves, what it does in between, and what each beat does to it. While a clip has a move, its keyframes and transitions rest.

- `Engine/Moves.swift` works out where every plate is at a moment. `Engine/Stagehand.swift` draws the plates on the graphics chip: perspective, mirrored edges, and true motion blur (a picture is drawn along the path it travels while the shutter is open). The shader is compiled when first used.
- `Tools/motion/render.py` is the reference and draws the same thing on a computer. Change a number in both places. The bundled films come from it: `python3 Tools/motion/templates.py --film velocity out.mp4 photos SwiftCut/Resources/Music`.
- `Tools/motion/templates.py` holds the templates, in beats. `--json` writes `SwiftCut/Resources/motion.json`.
- `Tools/motion/make_drops.py` makes the five songs. Each holds back for eight beats, then drops.
- `BeatSync.follow` moves a template to another song: its beats become the song's, its drop falls on the song's drop, and a song at half or double pace is counted at the template's pace.

The photos in the bundled films are from the Kodak Lossless True Color Image Suite, which Kodak released for unrestricted use. None shows a recognisable person as its subject. Replace them with Swift Labs' own photos before a wide launch if possible.

Not done yet: neighbouring clips that are videos don't appear in the scenes with many pictures (wall, tunnel, carousel), only photos do.
