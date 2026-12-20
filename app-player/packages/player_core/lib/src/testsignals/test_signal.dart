// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// What the setup patterns panel puts on the projector (P11g): a pattern, a sound, both (the pattern
/// stays the picture while the sound plays), or the sync test. The engine loads it as it loads the
/// holding picture; it never goes on the projector while a film is loaded.
library;

import '../engine/player_state.dart';
import '../msg.dart';
import 'patterns.dart';
import 'sound_check.dart';

class TestSignal {
  const TestSignal({this.pattern, this.picture, this.sound, this.audio, this.sync = false, this.osd, this.mode, this.channel, this.cardOutput});

  /// The pattern on the projector, and its PNG; null = black (a sound alone) or the sync test's own picture.
  final PatternId? pattern;
  final String? picture;

  /// The sound (one channel or a walk) and its WAV; null = none.
  final SoundChoice? sound;

  /// The WAV of [sound], or the sync test's source ([syncTestUrl]).
  final String? audio;

  /// The sync test: a flash and a beep every 2 s.
  final bool sync;

  /// Words mpv draws on the projector over black (the sync test); null = none. 0.57.0 (H): a sound alone keeps the
  /// screen as it was, without them ([ShowEngine.soundOnlyTest]); they stay for the log and a restarted app.
  final String? osd;

  /// The output mode the pattern was made for (the log).
  final ProjectorMode? mode;

  /// The channel the sound plays (one channel), for the words and the log.
  final ChannelName? channel;

  /// 0.49.0 (P15, item 33): the multichannel sound card's output (1-based) the tone plays on alone (its number in
  /// beeps, then a 1 kHz tone: sound_card.dart [cardToneWav]); null = not a card's tone.
  final int? cardOutput;

  bool get hasSound => audio != null;

  /// The pattern stays, the sound changes ([sound] null: the pattern alone).
  TestSignal withSound({SoundChoice? sound, String? audio, String? osd, ChannelName? channel}) => TestSignal(
      pattern: pattern, picture: picture, sound: sound, audio: audio, osd: pattern == null ? osd : null, mode: mode, channel: channel);

  /// The pattern [p] (its file [picture]); a sound that plays goes on under it, the sync test ends.
  TestSignal withPattern(PatternId p, String picture, ProjectorMode mode) => TestSignal(
      pattern: p, picture: picture, sound: sync ? null : sound, audio: sync ? null : audio, mode: mode, channel: sync ? null : channel);

  /// For the show log and a restarted app (`user-data/ecoframes/test`).
  Map<String, Object?> toJson() => {
        'pattern': ?pattern?.json,
        'picture': ?picture,
        'sound': ?sound?.id,
        'audio': ?audio,
        if (sync) 'sync': true,
        'osd': ?osd,
        if (mode != null) 'mode': mode!.label,
        if (mode != null) 'width': mode!.width,
        if (mode != null) 'height': mode!.height,
        if (channel != null) ...channel!.toJson(),
        'card_output': ?cardOutput,
      };

  /// What the show log keeps (no paths).
  Map<String, Object?> get logData => {
        'pattern': ?pattern?.json,
        'sound': ?sound?.id,
        if (sync) 'sync': true,
        if (mode != null) 'mode': mode!.label,
        if (channel != null) 'channel_name': channel!.name,
        'card_output': ?cardOutput,
      };

  static TestSignal? fromJson(Object? j) {
    if (j is! Map) return null;
    final w = j['width'], h = j['height'];
    final ch = j['channel'];
    return TestSignal(
      pattern: PatternId.fromJson(j['pattern']),
      picture: j['picture'] is String ? j['picture'] as String : null,
      sound: SoundChoice.fromId(j['sound'] as String?),
      audio: j['audio'] is String ? j['audio'] as String : null,
      sync: j['sync'] == true,
      osd: j['osd'] is String ? j['osd'] as String : null,
      mode: w is int && h is int ? ProjectorMode(w, h) : null,
      channel: ch is int && j['name'] is String
          ? ChannelName(ch - 1, j['name'] as String,
              detail: j['detail'] as String?, side: j['side'] as String?, lang: j['lang'] as String?)
          : null,
      cardOutput: j['card_output'] is int ? j['card_output'] as int : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TestSignal &&
      other.pattern == pattern &&
      other.picture == picture &&
      other.sound == sound &&
      other.audio == audio &&
      other.sync == sync &&
      other.osd == osd &&
      other.mode == mode &&
      other.channel == channel &&
      other.cardOutput == cardOutput;

  @override
  int get hashCode => Object.hash(pattern, picture, sound, audio, sync, osd, mode, channel, cardOutput);

  @override
  String toString() => 'TestSignal(${pattern?.json ?? (sync ? 'sync' : 'black')}${sound == null ? '' : ' + ${sound!.id}'})';
}

/// Why no test may go on the projector in [s] (P11g), or null: never while a film is loaded (playing,
/// paused, armed or held on its last frame: the output lock, and the audience may see it) or an
/// intermission runs.
Msg? testRefusalOf(PlayerState s) {
  if (s.output == Output.film) {
    final t = s.item?.displayTitle ?? '';
    return Msg('engine.test_film',
        'OUTPUT LOCKED: a film is loaded ($t). Stop to black (Ctrl+.) first: patterns and the sound check never cover a film.',
        {'title': t});
  }
  if (s.intermission != null) {
    return const Msg('engine.test_intermission', 'The intermission is on the projector: patterns and the sound check wait until it ends.');
  }
  return null;
}
