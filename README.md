<p align="center"><img src="images/show-player-on-air.png" alt="A screen of the EcoFrames Show Player, the Show layout while a film plays, drawn with an invented show: on the left the day's playlist of five items, with the second, The River Remembers, playing; in the middle a large timecode 01:12:44:17 and the film's progress bar; on the right the Inclusia panel, all good, with 16 versions on air in 14 languages, each with a level meter and the number of smartphones listening; along the bottom the BLACKOUT, LIGHTS UP, Pause, Next, Holding picture and Stop the film buttons and the clock."></p>

# EcoFrames Show Player

**The Show Player Windows software plays the film at an accessible screening with the Inclusia Hub. The picture goes to the
projector, and up to 16 sound versions of the film go over USB to the hub. The hub sends them to Auracast™-ready earbuds
and hearing aids and to the audience's smartphones. The film plays once, and every person hears the version they need.**

By [EcoFrames non-profit organisation](https://ecoframes.gr), Greece. It belongs to the Inclusia Hub project:
- the hub's firmware: [inclusia-hub-firmware](https://github.com/ecoframes-inclusia/inclusia-hub-firmware);
- its boards and case: [inclusia-hub-hardware](https://github.com/ecoframes-inclusia/inclusia-hub-hardware);
- the audience's smartphone app: the EcoFrames Listen Android app, [ecoframes-listen](https://github.com/ecoframes-inclusia/ecoframes-listen).

> ## WARNING: alpha version, under development (version 0.57.8)
> - So far we have used the Show Player at festival screenings in Greece, on Windows laptops, with the Inclusia Hub
>   development prototype (Waveshare ESP32-P4-Module-DEV-KIT and Espressif ESP32-S31 boards). The Inclusia Hub boards
>   are **release candidates** (v1.0.0-rc.1; the HALL Board and the P4 Card v1.0.0-rc.2, the Motherboard v1.0.0-rc.3),
>   and their support is under development.
> - The show file format, the settings and the interfaces can still change.
> - Before every public screening, run a full rehearsal with the Hub, the projector and the sound of that venue.
> - It comes **without any warranty** (see the [licence](LICENSE)). Read [SECURITY.md](SECURITY.md) before a show.

## At a Glance

- **What it does:** plays a show, meaning a day's films, intermissions and announcements. The film's sound goes to the
  Inclusia Hub as a USB sound card: up to 16 channels at 24-bit, 48 kHz. The hub passes each version to a named
  broadcast for Auracast™-ready receivers and to a smartphone stream.
- **For whom:** the festival's operator, at one laptop. The audience uses the hub's broadcasts and the
  EcoFrames Listen Android app.
- **Runs on:** 64-bit Windows. Films play in [mpv](https://mpv.io), which the Show Player starts as a separate program.
- **Languages:** the operator's screens in English and Greek.
- **Open source:** MIT (see [Licences](#licences)).

## Screens

![Four more screens of the EcoFrames Show Player, each with a title and a short caption, drawn with an invented show. 1. Before the main film: a countdown of 0:12:57; the film starts by itself at 22:00 and the projector keeps the holding picture until then. 2. Sound and languages: a window that lists eight of the nine versions found in the film, from English original to German, each with its track, Auto, Mono or Stereo, and switches for headphones, smartphones and the speaker. 3. Setup: the playlist with a film in two parts and a 15-minute intermission, the source and programme previews, and the Inspector editing how part 2 starts. 4. High contrast: the Show layout in yellow and white on black while a film plays, with the controls for two subtitle files.](images/show-player-screens.png)

*EcoFrames Show Player 0.57.8 (alpha). The picture at the top of this page shows the Show layout while a film plays: the
day's playlist, the timecode and the Inclusia panel with 16 versions on air. All pictures on this page are drawn by the
app's own test program with an invented show and films and example numbers, with film icons or colour bars in place of
film pictures; they are not photographs. The operator's screens are also in Greek.*

## What the Show Player Does

- **Shows and programmes:** a show file holds a day's playlist: films, intermissions, holding slides, music between
  films, announcements and times. It can import a festival programme from a spreadsheet (CSV), a calendar (iCalendar)
  or a playlist (M3U, PLS, XSPF, ASX).
- **The film's versions:** it reads the film file's audio and subtitle tracks (original, dubbed, audio description,
  plain language and more) by their tags. The rules are in `tools/media/tracks_rules.json`. It routes each version to
  the hub's channels and names each broadcast after the film's versions.
- **Subtitles and description:** subtitles on the big screen; spoken subtitles, where a voice reads the translated
  subtitles; and audio description. The voice can run on the laptop, or come from Google Cloud Text-to-Speech or Azure
  Speech with your own key.
- **Before and during the show:** pre-show checks of the laptop, the sound card, the hub and the venue, a rehearsal
  mode, a training mode for new operators, a show log and a show report.
- **The venue:** projector control (PJLink and model profiles, each with a note on where its commands come from),
  lighting cues (sACN, Art-Net, ENTTEC DMX USB Pro, OSC, Shelly, Home Assistant and Hue bridges) and sound desks over
  the network.
- **DCP:** an unencrypted DCP is converted once into a file the Show Player plays (needs Python 3).

## Repository Layout

| Folder | What is there |
|---|---|
| `app-player/` | The Flutter app (`lib/`, `test/` with its screenshot tests, `windows/`, `macos/`) |
| `app-player/packages/player_core/` | The core in plain Dart: show files, the mpv client and supervisor, the show engine, the hub client, timing, tracks, lights, projectors |
| `app-player/projectors/` | Projector profiles |
| `app-player/tools/` | The Windows package script, the 16-channel mpv build (`mpv16/`), the laptop voice (`tts_worker/`), helper scripts |
| `app-player/packaging/` | What the Windows package adds: launchers, the installer script, mpv's licence texts and source offer |
| `tools/media/` | Our media tools that the Show Player runs and packs: the track rules (`tracks_rules.json`), the subtitle language profiles, spoken subtitles (`spoken_subs.py`), DCP conversion (`dcp.py`) and the laptop voices |
| `docs/show-profile.md`, `common/components/show_profile/`, `tools/ui_sim/profiles/` | The Inclusia Hub's show profile format, its C parser and sample profiles, copied from [inclusia-hub-firmware](https://github.com/ecoframes-inclusia/inclusia-hub-firmware): the Show Player writes profiles in this format, and its tests check them against the hub's parser |

## Build and Test

You need Flutter 3.47 (stable), and for the Windows app Visual Studio 2022 with "Desktop development with C++".

```powershell
cd app-player\packages\player_core
dart pub get
dart test                      # the core; tests that need mpv, ffmpeg or Python are skipped without them
cd ..\..
flutter pub get
flutter analyze
flutter test                   # widgets and screenshots (goldens)
flutter build windows --release
```

- **mpv:** the Show Player looks for mpv in this order: `--mpv <path>` on the command line, `mpv\mpv.exe` next to the
  app, the show file's `mpv`, the `AURACAST_MPV` variable, the folders `C:\tools\mpv-0.40.0` and `C:\mpv-0.40.0`, and
  last `mpv` on the PATH. We use mpv 0.40.0.
- **Python:** set `AURACAST_PY` to a Python 3 for the tests and tools that use it. The media tools need only
  Python's own library, ffmpeg and ffprobe; the optional local voice (`tts_chatterbox.py`) needs PyTorch and
  Chatterbox in a Python of its own.
- **The Windows package:** `app-player\tools\package.ps1` builds the app and puts mpv, the 16-channel mpv and the
  laptop voice next to it. Its parameters say where each one is.
- **The installer:** `app-player\packaging\installer\show-player.iss` (Inno Setup 6.5) also uses Inno Setup's Greek
  translation `Greek.isl`. It is not in this repository: copy it from Inno Setup's own repository
  (`Files/Languages/Unofficial/Greek.isl`) next to the script.
- **Announcements:** the recorded voice lines of our festival package are not in this repository. Record your own,
  then `app-player\tools\voice_assets.ps1` levels them and writes `app-player\assets\voice\voice.json`. Without them
  the Show Player works, and only the recorded announcements are missing.

## Authors

| Role | Who |
|---|---|
| Authors (creator) | Inclusia Hub design team (AI-assisted, see the statement below) |
| Reviewers | Sophia Papachristou, independent review (AI-assisted, see the statement below) |
| Approved by | Kyriakos Liarakos (project owner) |
| Legal owner | EcoFrames non-profit organisation (Greece) |

**Statement on AI assistance.** The design, testing, analysis and documentation of the Inclusia Hub were carried out with the help of generative AI models (Anthropic Claude; Google Gemini for some reviews), working as design, test, review and documentation assistants under the direction of Kyriakos Liarakos, who decided every design choice and takes responsibility for the content. This document was compiled with AI assistance from the project's own records. Bench measurements were made on the Inclusia Hub development prototype; each record says how.

## Licences

- Our code and documents: **MIT** ([LICENSE](LICENSE)). Every file says its licence in its SPDX lines or in
  [REUSE.toml](REUSE.toml). The texts are in [LICENSES/](LICENSES).
- `app-player/tools/mpv16/*.patch` change mpv's files and are under mpv's licence, LGPL-2.1-or-later.
- The hub's show profile files keep the firmware repository's licences: the C parser and the sample profiles
  Apache-2.0, `docs/show-profile.md` CC BY-SA 4.0 (see [NOTICE](NOTICE)).
- Noto Sans: SIL Open Font License 1.1.
- **mpv is not part of this repository.** The Show Player contains no mpv code. It starts mpv as a separate program
  and talks to it over mpv's JSON IPC. Whoever ships mpv with the app follows mpv's licence. More, and the list of
  Dart and Flutter packages with their licences: [THIRD_PARTY.md](THIRD_PARTY.md).

Bluetooth® and Auracast™ are trademarks of Bluetooth SIG, Inc. This open-source project is not qualified or licensed by
the Bluetooth SIG. "Inclusia", "EcoFrames" and their logos are ours: see [TRADEMARKS.md](TRADEMARKS.md).

## Contact

**info@ecoframes.gr**. Issues and pull requests are welcome: [CONTRIBUTING.md](CONTRIBUTING.md).
