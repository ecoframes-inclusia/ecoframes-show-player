// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// How the engine plays an announcement (0.21.0, P11j; the design notes of the player "Version 0.21.0 (P11j)"):
/// when it may ([announceRefusalOf]: never over a film), the music ducked under it ([duckFilter]:
/// mpv mixes the announcement into the music with ffmpeg's `amovie`), and its captions on the
/// projector ([captionOverlay], mpv's OSD over the holding or intermission slide).
library;

import 'dart:math' as math;

import '../engine/intermission.dart' show OsdBox;
import '../engine/player_state.dart';
import '../msg.dart';
import 'announcement.dart';

/// What the engine reports while an announcement plays.
class AnnouncementView {
  const AnnouncementView({
    required this.announcement,
    required this.startedUtc,
    required this.nowUtc,
    this.ducking = false,
    this.rearmIndex,
    this.caption,
    this.lastLine,
  });

  final Announcement announcement;
  final DateTime startedUtc;
  final DateTime nowUtc;

  /// It plays over the music (the music ducked under it), not as a file of its own.
  final bool ducking;

  /// The film that was armed (a timed start, the next part behind the intermission slide): armed again
  /// when the announcement ends (GO arms it at once).
  final int? rearmIndex;

  /// Seconds since it started, on the announcement's own time (the duck's lead-in taken off).
  double get elapsedS => nowUtc.difference(startedUtc).inMilliseconds / 1000 - (ducking ? duckLeadS : 0);

  double get remainingS => math.max(0, announcement.durationS - elapsedS);

  /// The caption of the line that plays now (as on the projector), or null (between the lines).
  final CaptionCue? caption;

  /// The line heard last (the one that plays, or the one before a gap).
  final String? lastLine;

  /// The line that plays now (or the last one heard), for the panel.
  String? get lineNow => caption?.lineId ?? lastLine ?? announcement.lines.firstOrNull;
}

/// Why no announcement may play in [s] now, or null (0.21.0): **never over a film** (playing, paused,
/// cued on its first frame or held on its last frame: the audience sees it); a film armed for its
/// timed start or behind the intermission slide is taken out and armed again afterwards. Never over a
/// pattern or the sound check, nor under BLACKOUT with the sound stopped. Allowed on black, the
/// holding picture, in an intermission, over the music (ducked).
Msg? announceRefusalOf(PlayerState s) {
  if (s.output == Output.film && !s.armed) {
    final t = s.item?.displayTitle ?? '';
    return Msg('engine.announce_film',
        'OUTPUT LOCKED: a film is loaded ($t). Announcements never play over a film: Stop to black (Ctrl+.) or the holding picture (H) first.',
        {'title': t});
  }
  if (s.output == Output.test) {
    return const Msg('engine.announce_test', 'A pattern or the sound check is on the projector: take it down (Esc) first.');
  }
  if (s.blackout && s.blackoutSilent) {
    return const Msg('engine.announce_silent', 'BLACKOUT with the sound stopped is on: lift it (B) first.');
  }
  return null;
}

/// Over the music: the voice starts this long after the music begins to duck.
const duckLeadS = 0.6;

/// The music's level under the voice: -15 dB (0.18), reached in [duckAttackS], back in [duckReleaseS].
const duckGain = 0.18;
const duckAttackS = 0.5;
const duckReleaseS = 1.0;

/// The label of the engine's filter in mpv's `af` list.
const duckLabel = 'announce';

/// A path ffmpeg's `amovie` can read inside mpv's `lavfi=[...]` (no brackets or quotes in it).
bool lavfiPathOk(String path) => !RegExp(r"[\[\]'\n]").hasMatch(path);

/// mpv's `af` entry that mixes the announcement [wav] (the card's [channels]) into the music that
/// plays: the music at [musicGain] (its own level, since mpv's volume goes to 100 meanwhile) ducked
/// to [duckGain] of it while the voice ([voiceS] long, starting [duckLeadS] in) plays, then back.
/// 0.45.0 (P12n): on the hall output ([hallLayout]: stereo, 5.1, 7.1) both the music and the voice in that layout,
/// in float (the engine puts it first in the list, before the limiter: `af pre`).
String duckFilter(String wav, {required int channels, required double musicGain, required double voiceS, String? hallLayout}) {
  final layout = hallLayout ?? (channels == 8 ? '7.1' : 'quad');
  final fmt = hallLayout == null ? 's16' : 'flt';
  final music = hallLayout == null ? '' : 'aresample=48000,aformat=sample_fmts=$fmt:channel_layouts=$layout,';
  final path = wav.replaceAll(r'\', '/').replaceAll(':', r'\:');
  final end = duckLeadS + voiceS;
  String n(double v) => v.toStringAsFixed(4);
  // env: 1 at 0 s, down to the duck in the attack, held during the voice, up again in the release.
  final env = 'min(1\\,max(0\\,max(1-t/${n(duckAttackS)}\\,(t-${n(end)})/${n(duckReleaseS)})))';
  final gain = '${n(musicGain)}*(${n(duckGain)}+(1-${n(duckGain)})*$env)';
  return '@$duckLabel:lavfi=['
      'asetpts=PTS-STARTPTS,${music}volume=volume=\'$gain\':eval=frame[m];'
      "amovie='$path',aformat=sample_fmts=$fmt:sample_rates=48000:channel_layouts=$layout,"
      'adelay=${(duckLeadS * 1000).round()}:all=1[a];'
      '[m][a]amix=inputs=2:duration=longest:normalize=0]';
}

/// mpv's volume (0..100) as the gain it applies (mpv's volume curve is cubic).
double mpvVolumeGain(int volume) => math.pow(volume.clamp(0, 100) / 100, 3).toDouble();

/// The OSD overlay id of the captions (the countdown's is 7, the test's words 8).
const captionOverlayId = 9;

/// The caption on the projector: a dark band across the bottom of the picture, the Greek line in
/// white and the English line under it in a lighter grey (the slide's own words stay above it).
String captionOverlay(CaptionCue c, OsdBox box) {
  final vw = box.w - box.ml - box.mr, vh = box.h - box.mt - box.mb;
  final x = (box.ml + vw / 2).round();
  int px(double f) => (vh * f).round();
  String clean(String s) => s.replaceAll('\\', '/').replaceAll('{', '(').replaceAll('}', ')').replaceAll('\n', ' ');
  final top = box.mt + px(0.76), bottom = box.mt + vh;
  final band = '{\\an7\\pos(${box.ml},0)\\bord0\\shad0\\1c&H000000&\\1a&H50&\\p1}'
      'm 0 $top l $vw $top l $vw $bottom l 0 $bottom{\\p0}';
  final el = '{\\an2\\pos($x,${box.mt + px(0.865)})\\fnArial\\fs${px(0.046)}\\bord${(px(0.046) / 24).ceil()}\\shad0\\3c&H000000&\\1c&HFFFFFF&}${clean(c.el)}';
  final en = '{\\an8\\pos($x,${box.mt + px(0.885)})\\fnArial\\i1\\fs${px(0.04)}\\bord${(px(0.04) / 24).ceil()}\\shad0\\3c&H000000&\\1c&HDCE6F7&}${clean(c.en)}';
  return '$band\n$el\n$en';
}
