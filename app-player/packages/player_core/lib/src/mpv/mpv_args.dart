// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// mpv's command line for the projector: show.ps1's settings plus what a long-lived, IPC-driven
/// mpv needs (the design notes of the player "mpv arguments next to show.ps1").
library;

import '../show/show.dart';
import '../sound/sound_card.dart' show cardPatchFilter;

/// The mpv build shows use (tools/mpv/README.md: newer builds move USB 7+8 into 5+6).
const pinnedMpvVersion = 'mpv v0.40.0';

class MpvLaunchConfig {
  const MpvLaunchConfig({
    required this.ipcPath,
    this.logFile,
    this.projector = const ProjectorConfig(),
    this.audio = const AudioConfig(),
    this.leadMs = 0,
    this.extraArgs = const [],
    this.oneScreen = false,
    this.pcmTap,
  });

  final String ipcPath;
  final String? logFile;
  final ProjectorConfig projector;
  final AudioConfig audio;

  /// The audio lead at start (ms); the engine sets it again before each film.
  final int leadMs;

  /// Appended last (tests: --vo=null, --geometry=320x180).
  final List<String> extraArgs;

  /// P11b: the projector's display is not an extended second display (one screen): a window on the
  /// main display, not on top, with its window's keys on (the engine binds Esc and F11 only).
  final bool oneScreen;

  /// P11v (ADR-0023): the PCM tap's name for the laptop encoder service (`--wasapi-pcm-tap`; only the
  /// patched mpv with patch 0002 knows it, encoder_setup.dart `mpvHasPcmTap`); null = no tap.
  final String? pcmTap;
}

/// 0.57.7: the silence (s) mpv sends on Inclusia's USB output after opening it, before a film's sound
/// (`--audio-wait-open`): the hub's USB goes from idle to streaming in it.
const usbWaitOpenS = '1.0';

/// `--audio-delay` for a lead: minus the lead in seconds, three decimals (show.ps1: '0.000').
String audioDelayArg(int leadMs) => (-leadMs / 1000.0).toStringAsFixed(3);

/// 0.42.1: the label of the laptop output's filter in mpv's `af` (the audio check knows it).
const laptopFilterLabel = 'laptop';

/// 0.42.1: a laptop output plays the first USB channel (the first version, or a one-track film's mapping) on
/// both sides: a master's versions are separate languages, and a downmix would play them all at once.
const laptopFilter = '@$laptopFilterLabel:lavfi=[pan=stereo|c0=c0|c1=c0]';

/// 0.43.0 (P12l): the label of the hall output's filter for a prepared master (the audio check knows it).
const hallFilterLabel = 'hall';

/// 0.43.0: a prepared master on the hall output plays its first version (USB 1, the original) on both sides, as
/// the laptop output does: its channels are separate versions, and a downmix would play them all at once. Set per
/// film (mpv's `af` for that file only); every other film plays its own main track with mpv's standard downmix.
const hallMasterFilter = '@$hallFilterLabel:lavfi=[pan=stereo|c0=c0|c1=c0]';

List<String> buildMpvArgs(MpvLaunchConfig c) {
  final a = <String>[
    '--no-config',
    if (c.logFile != null) '--log-file=${c.logFile}',
    '--input-ipc-server=${c.ipcPath}',
    // The sound: exactly show.ps1's (bit for bit to the hub's card). 0.42.1: a laptop output (rehearsals and
    // demos, never the kit) is shared and stereo, the first USB channel on both sides ([laptopFilter]).
    if (c.audio.output == AudioOutput.laptop) ...[
      '--audio-exclusive=no',
      '--audio-channels=stereo',
    ] else if (c.audio.output == AudioOutput.hall) ...[
      // 0.43.0 (P12l): the hall output without Inclusia: shared mode (any device, also one another program
      // uses; Windows mixes at the device's own rate and format), the layout Windows mixes for the device (stereo,
      // 5.1 or 7.1), mpv's standard downmix (ITU coefficients, the dialogue at its level, no LFE in stereo)
      '--audio-exclusive=no',
      '--audio-channels=${c.audio.hallLayout}',
      '--audio-normalize-downmix=no',
    ] else if (c.audio.isCard) ...[
      // 0.49.0 (P15, item 33): a multichannel sound card: exclusive, 48 kHz, the card's own layout and format; its
      // routes in the af ([cardPatchFilter]; none chosen: no sound, --ao=null below)
      '--audio-exclusive=yes',
      '--audio-channels=${c.audio.card?.mpvLayout ?? 'stereo'}',
      '--audio-format=${c.audio.card?.mpvFormat ?? 's32'}',
      '--audio-samplerate=48000',
    ] else ...[
      '--audio-exclusive=yes',
      '--audio-channels=${c.audio.layout}',
      '--audio-format=${c.audio.format}',
      '--audio-samplerate=48000',
    ],
    '--volume=100',
    '--volume-max=100',
    // 0.45.0 (P12n): the venue's level (audio.output_gain_db, -60..20 dB) on the hall output: the engine sets
    // volume-gain (0 at start, always 0 on Inclusia's card)
    '--volume-gain=0',
    '--volume-gain-max=20',
    '--mute=no',
    '--replaygain=no',
    c.audio.output == AudioOutput.laptop
        ? '--af=$laptopFilter'
        : c.audio.isCard && c.audio.card != null
            ? '--af=${cardPatchFilter(c.audio.card!, usbChannels: c.audio.channels)}'
            : '--af=',
    '--speed=1',
    '--audio-pitch-correction=no',
    '--audio-delay=${audioDelayArg(c.leadMs)}',
    '--video-sync=audio',
    '--audio-fallback-to-null=no',
    '--aid=1',
    '--audio-display=no',
    '--hwdec=auto-safe',
    // 0.39.0 (P12f): an interlaced film is deinterlaced (a progressive one is left alone); an HDR film on an SDR
    // projector is tone-mapped by mpv (vo=gpu: bt.2390 with the peak measured per scene), never sent as HDR. Only a
    // projector set to HDR gets the film's own colours (passthrough).
    '--deinterlace=auto',
    if (c.projector.hdr) '--target-colorspace-hint=yes' else ...[
      '--target-trc=bt.1886',
      '--target-prim=bt.709',
      '--tone-mapping=bt.2390',
      '--hdr-compute-peak=yes',
    ],
    // One long-lived mpv: keep the exclusive output open between items of one format (our
    // research, 2026-10-01).
    '--gapless-audio=yes',
    // The last frame stays and mpv never moves on by itself: the app decides what comes next.
    '--keep-open=always',
    // The projector: nothing but the picture.
    '--osc=no',
    '--osd-level=0',
    '--cursor-autohide=always',
    '--load-stats-overlay=no',
    '--load-console=no',
    '--ytdl=no',
    '--input-default-bindings=no',
    '--input-media-keys=no',
    '--input-vo-keyboard=${c.oneScreen ? 'yes' : 'no'}',
    '--input-cursor=no',
    '--media-controls=no',
    '--title=EcoFrames Show Player - projector',
    // Idle and black: the window stays open without a file, never the desktop, never tiles.
    '--idle=yes',
    '--force-window=yes',
    '--background=color',
    '--background-color=#000000',
    '--image-display-duration=inf',
    // Paused or at the end, the display must not blank (mpv's default releases the wake lock).
    '--stop-screensaver=always',
    '--terminal=no',
    '--pause',
    // (0.42.1: a laptop output without a device found plays nowhere: Windows' default may be Inclusia's card.
    // 0.43.0: the same for a hall output; the hall device is always named, so mpv never follows a new default)
    if (c.audio.output == AudioOutput.none ||
        c.audio.output == AudioOutput.auto ||
        ((c.audio.output == AudioOutput.laptop || c.audio.output == AudioOutput.hall || c.audio.isCard) && c.audio.device == null) ||
        (c.audio.isCard && c.audio.card == null))
      '--ao=null'
    else if (c.audio.output == AudioOutput.laptop || c.audio.output == AudioOutput.hall || c.audio.isCard) ...[
      '--ao=wasapi',
      '--audio-device=${c.audio.device}',
    ] else ...[
      '--ao=wasapi',
      if (c.audio.device != null) '--audio-device=${c.audio.device}',
      // P11v: the exact samples sent to the card, for the laptop encoder service
      if (c.pcmTap != null) '--wasapi-pcm-tap=${c.pcmTap}',
      // 0.57.7 (2026-11-25 14:1x, back-to-back spots lost their first word): Inclusia's USB never stops
      // inside a show run. Paused (an item's end, keep-open; a held start; a pause) mpv keeps the output open and sends
      // digital silence, so the next item starts on a running stream (gapless-audio keeps it open between files); an
      // output opened anew (the first film, a film after an image card, after a hub restart) gets [usbWaitOpenS] of
      // silence before the film starts, picture and sound together (video-sync=audio): the hub's "buffering" falls in
      // silence. Inclusia's output only: the hall, the laptop, a sound card and no output are as before.
      '--audio-stream-silence=yes',
      '--audio-wait-open=$usbWaitOpenS',
    ],
    if (c.oneScreen) ...[
      // A window on the main display (P11b): never on top, so the operator window stays reachable,
      // and it never takes the keyboard from the operator window when it opens.
      '--geometry=960x540+40+40',
      '--focus-on=never',
    ] else ...[
      if (c.projector.fullscreen) ...['--fullscreen', '--ontop', '--border=no', '--show-in-taskbar=no'],
      if (c.projector.screen != null) ...['--screen=${c.projector.screen}', '--fs-screen=${c.projector.screen}'],
    ],
    ...c.extraArgs,
  ];
  return a;
}
