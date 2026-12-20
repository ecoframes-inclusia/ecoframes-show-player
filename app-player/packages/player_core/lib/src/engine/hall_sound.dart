// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.45.0 (P12n, our choice of 2026-10-18: "finish sound without the hub"; the design notes of the player "Version
/// 0.45.0 (P12n)"): every sound the player makes goes to the hall output when the show plays without Inclusia
/// (`audio.output` "auto" without Inclusia's card, or "hall"): the films (0.43.0), the intermission's house
/// music, the pre-show music and a slide's music, the recorded announcements, the sound check and the sync test.
/// With Inclusia's card nothing here is used: everything stays as before.
///
/// How each kind is mixed for the hall device (stereo, 5.1 or 7.1, the layout Windows mixes for it):
/// - **music** (house music, pre-show, a slide's): 48 kHz float in the hall's layout, ffmpeg's standard remix
///   ([hallMusicFilter]): a stereo track on the front left and right (5.1 and 7.1: nothing on the centre, the LFE or
///   the surrounds, as cinemas play non-sync music), a mono one on both sides (5.1 and 7.1: the centre), a 5.1 one
///   folded to stereo with the ITU coefficients, not scaled down (as the films);
/// - **announcements**: the hall's choice (Greek, English, Greek then English) on both sides in stereo, on the
///   centre (the dialogue channel) in 5.1 and 7.1 ([hallSpeechChannels]); made in the hall's own layout, so mpv
///   plays it unconverted; over music the music ducks as with Inclusia ([hallDuck] in `duckFilter`);
/// - **the sound check**: the hall's own speakers by name (left, right, centre, LFE, the surrounds:
///   [hallChannelNames]), the voice, pink noise and the tone at the reference level; the idents (each broadcast
///   in its language) are Inclusia's only;
/// - **the sync test**: the beep on every channel of the hall's layout.
///
/// The venue's sound level (`audio.output_gain_db`, -60..20 dB) is applied to the hall output only, as mpv's
/// `volume-gain` (after every filter, for every sound); above 0 dB a limiter ([hallLimiterFilter]) before it holds
/// the peaks at [hallCeilingDb] after the gain, so the output never clips. Not to Inclusia's mix: the phones and
/// Auracast follow media's per-version loudness and the hub's own rules (the design notes of the player says why).
library;

import 'dart:math' as math;

import '../msg.dart';
import '../show/show.dart';
import '../testsignals/sound_check.dart' show ChannelName;

/// The number of channels of a hall layout (mpv's and ffmpeg's names: stereo, 5.1, 7.1).
int hallLayoutCount(String layout) => switch (layout) { '7.1' => 8, '5.1' => 6, _ => 2 };

/// The hall's speakers in ffmpeg's order (5.1 = FL FR FC LFE BL BR; 7.1 = FL FR FC LFE BL BR SL SR), as the sound
/// check names them; [ChannelName.usb] is the speaker's number in that order.
List<ChannelName> hallChannelNames(String layout) {
  const hall = 'Hall';
  final n = hallLayoutCount(layout);
  return [
    const ChannelName(0, hall, detail: 'Hall output', side: 'L'),
    const ChannelName(1, hall, detail: 'Hall output', side: 'R'),
    if (n >= 6) ...[
      const ChannelName(2, 'Hall centre', detail: 'Hall output'),
      const ChannelName(3, 'Hall LFE', detail: 'Hall output'),
      ChannelName(4, n == 8 ? 'Hall back' : 'Hall surround', detail: 'Hall output', side: 'L'),
      ChannelName(5, n == 8 ? 'Hall back' : 'Hall surround', detail: 'Hall output', side: 'R'),
    ],
    if (n == 8) ...[
      const ChannelName(6, 'Hall side', detail: 'Hall output', side: 'L'),
      const ChannelName(7, 'Hall side', detail: 'Hall output', side: 'R'),
    ],
  ];
}

/// "Hall L", "Hall centre": a hall speaker's short name (the announcement's routing, the log).
String hallSpeakerLabel(ChannelName c) => c.side == null ? c.name : '${c.name} ${c.side}';

/// The hall's speakers an announcement speaks on: both sides in stereo, the centre in 5.1 and 7.1.
Set<int> hallSpeechChannels(String layout) => hallLayoutCount(layout) >= 6 ? const {2} : const {0, 1};

/// The music (house music, pre-show music, a slide's music) on the hall output: 48 kHz float in the hall's layout
/// (ffmpeg's remix, not normalised: see the library comment).
String hallMusicFilter(String layout) => 'lavfi=[aresample=48000,aformat=sample_fmts=flt:channel_layouts=$layout]';

/// The label of the limiter in mpv's `af` (the audio check knows it).
const hallLimiterLabel = 'hall-limit';

/// The peak the hall output never passes when the venue's level is above 0 dB (dBFS, after the gain).
const hallCeilingDb = -1.0;

/// The venue's level range (the venue file's rule) and mpv's `--volume-gain-max` for it.
const hallGainMinDb = -60.0;
const hallGainMaxDb = 20.0;

/// The limiter before mpv's gain when the venue's level [gainDb] is above 0 dB (null otherwise): ffmpeg's
/// `alimiter`, its ceiling at [hallCeilingDb] minus the gain (so the peaks after the gain stay at -1 dBFS), 5 ms
/// look-ahead with its delay compensated (`latency`), never levelling up (`level=disabled`).
String? hallLimiterFilter(double gainDb) {
  if (gainDb <= 0) return null;
  final limit = math.max(0.0625, math.pow(10, (hallCeilingDb - gainDb) / 20).toDouble());
  return '@$hallLimiterLabel:lavfi=[alimiter=limit=${limit.toStringAsFixed(5)}:attack=5:release=50:level=disabled:latency=enabled]';
}

/// mpv's per-file `af` on the hall output: [own] (a master's `@hall`, the music's format) then the limiter when
/// the level needs it; '' = none (a file's own empty list, so nothing stale stays).
String hallAf(double gainDb, [String? own]) => [?own, ?hallLimiterFilter(gainDb)].where((s) => s.isNotEmpty).join(',');

/// The venue's level as the hall output applies it: [gainDb] (0 = none) within the venue file's range.
double hallGainOf(Show show) => show.audio.isHall ? show.hallGainDb.clamp(hallGainMinDb, hallGainMaxDb).toDouble() : 0;

/// "-6 dB", "+4.5 dB", "0 dB".
String gainText(double db) {
  final r = (db * 10).round() / 10;
  final s = r == r.roundToDouble() ? r.toStringAsFixed(0) : r.toStringAsFixed(1);
  return r > 0 ? '+$s dB' : '$s dB';
}

/// What the venue's level does now (the Settings, the venue editor, the safety bar's tooltip, the pre-show check).
Msg hallLevelMsg(double gainDb, {required bool hall, bool silent = false}) {
  final g = gainText(gainDb);
  // 0.45.1 (P12o): audio "null" (a rehearsal): no sound anywhere, so neither Inclusia's card nor the hall output
  if (silent) {
    return Msg('sound.level.silent', "The venue's level ($g) is for the hall output: this show plays without sound (audio \"null\", "
        'a rehearsal)', {'gain': g});
  }
  if (!hall) {
    return Msg('sound.level.hub', "The venue's level ($g) is for the hall output: Inclusia's card plays as before "
        "(the phones and Auracast keep their own loudness)", {'gain': g});
  }
  if (gainDb > 0) {
    return Msg('sound.level.limited', 'The hall output plays $g louder; a limiter keeps its peaks at ${gainText(hallCeilingDb)}FS so it never clips',
        {'gain': g});
  }
  if (gainDb == 0) return const Msg('sound.level.zero', 'The hall output plays at its own level (0 dB)');
  return Msg('sound.level.applied', "The hall output plays at $g (the venue's level)", {'gain': g});
}
