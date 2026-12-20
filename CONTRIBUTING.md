# Contributing

Thank you for helping. EcoFrames non-profit organisation runs this project for accessible film screenings. It is under
development, so please read the note at the top of the [README](README.md) first.

- **Questions, bugs, ideas:** open an issue. Say the Show Player's version, Windows' version and the sound card or hub
  you used, and add the show log without private details.
- **Changes:** open a pull request with one topic. Run `flutter analyze` and `flutter test` in `app-player`, and
  `dart test` in `app-player/packages/player_core`, first.
- **Security problems:** not in a public issue; see [SECURITY.md](SECURITY.md).

## Rules
- English in code, comments and documents; the operator's texts in English and Greek.
- Logic that needs no window goes into `packages/player_core` (plain Dart) with a test.
- Nothing may interrupt a film that is playing.
- New source files start with the two SPDX lines (copy them from a file beside it).
- No files you may not share: film clips, voices, music, keys, passwords. No personal data.

## Licence of your contribution
You keep your copyright. Your contribution comes under the licence of the files you change (MIT for our own files), and
you confirm the [Developer Certificate of Origin 1.1](https://developercertificate.org/) with a sign-off in each commit:

```
git commit -s -m "playlist: keep the next film's subtitles"
```

This adds the line `Signed-off-by: Your Name <you@example.org>`.

Be kind: [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md).
