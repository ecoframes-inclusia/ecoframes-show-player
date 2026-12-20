// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.46.0 (P12q; a request of 2026-10-24, bench series 3): Inclusia restarts (a firmware update, a power
/// cut, the hub's own watchdog) and the laptop's USB sound card vanishes for 10..60 s; mpv, playing to that card, can
/// end with it. [HubRestartWatch] follows the card on Windows' output list: gone (the device mpv plays to, else
/// Inclusia's card by its USB ID first, its name as the fallback, both brands, as [hubCardOf]), the film that was on
/// the projector kept, and when the card is back: mpv's sound opened on it again (its device id now), mpv started
/// again on it when it was lost, and the film resumed at its position when the rule allows it, else offered to the
/// operator. Pure Dart: the app feeds it Windows' outputs every 2 s and the engine's losses, and carries out the
/// steps it returns (the design notes of the player "Version 0.46.0 (P12q)").
///
/// 0.46.1 (P12r; our kit test S4 of 2026-10-25): mpv's `ao-reload` can find nothing to reload (mpv closed its
/// output on the lost device: "Could not open/initialize audio device -> no sound") and the film went on without
/// sound. Once the sound was reopened under a film, the watch asks mpv about its audio output ([MpvSoundNow]) at its
/// next look (about 2 s): no output, the film's audio is selected again ([HubRestartReinit]); still none 2 s later,
/// mpv starts again on the card ([HubRestartMpvAgain]) and the film resumes 5 s before where it was, from black with
/// the fade in, by the same rule as a film lost with mpv (else the resume offer). Each such look is a
/// `hub_sound_check` line (the design notes of the player "Version 0.46.1 (P12r)").
library;

import '../engine/player_state.dart';
import '../msg.dart';
import '../show/show.dart';
import 'hall_output.dart';
import 'hub_card.dart';
import 'probes.dart';

/// Where the watch is.
enum HubRestartPhase {
  /// The card is there (or the show does not play to it).
  idle,

  /// The card is gone.
  gone,

  /// The card is back: mpv's sound opens on it again, then the film resumes or is offered.
  back,
}

/// The film that was on the projector when the card went.
class HubLostFilm {
  const HubLostFilm({required this.index, required this.id, required this.title, required this.position, required this.playing});

  final int index;
  final String id;
  final String title;

  /// The film's position (s) when the card went.
  final double position;

  /// It was playing (not paused).
  final bool playing;

  Map<String, Object?> toJson() => {'item': index, 'id': id, 'position': position, 'playing': playing};
}

/// What the app does now.
sealed class HubRestartStep {
  const HubRestartStep();
}

/// The banner ([PlayerState.soundNote]); null = the watch's banner goes.
class HubRestartBanner extends HubRestartStep {
  const HubRestartBanner(this.msg);
  final Msg? msg;
}

/// mpv started again with [audio] (it was lost, or runs without the card's sound since): no film is loaded.
class HubRestartMpv extends HubRestartStep {
  const HubRestartMpv(this.audio);
  final AudioConfig audio;
}

/// mpv kept running with a film loaded: its sound opened again on [audio] (the film goes on; mpv's `audio-device`
/// and `ao-reload`).
class HubRestartReopen extends HubRestartStep {
  const HubRestartReopen(this.audio);
  final AudioConfig audio;
}

/// 0.46.1 (P12r): mpv has no audio output after the reopen ([MpvSoundNow.open] false): the film's audio is selected
/// again (the live mapping off and on, or `aid` no and back) on [audio]; the picture goes on.
class HubRestartReinit extends HubRestartStep {
  const HubRestartReinit(this.audio);
  final AudioConfig audio;
}

/// 0.46.1 (P12r): still no audio output after [HubRestartReinit]: the film stops to black and mpv starts again on
/// [audio] (unlike [HubRestartMpv], under a loaded film); the watch then resumes the film or offers it.
class HubRestartMpvAgain extends HubRestartStep {
  const HubRestartMpvAgain(this.audio);
  final AudioConfig audio;
}

/// 0.46.1 (P12r): what mpv says about its audio output (the app reads it while [HubRestartWatch.checksSound]).
class MpvSoundNow {
  const MpvSoundNow({this.ao, this.params, this.device});

  /// mpv's `current-ao` (null: unavailable, no output open).
  final String? ao;

  /// mpv's `audio-out-params` (null: unavailable).
  final Map<String, Object?>? params;

  /// mpv's `audio-device` (the device asked for).
  final String? device;

  /// An output is open (not mpv's `null` output) with a sample rate.
  bool get open => ao != null && ao!.isNotEmpty && ao != 'null' && ((params?['samplerate'] as num?) ?? 0) > 0;

  Map<String, Object?> toJson() => {
        'ao': ao,
        'device': device,
        if (params != null) 'out': {for (final k in const ['samplerate', 'channel-count', 'format']) k: params![k]},
      };
}

/// The film plays again from [position] with a fade in of [fadeInS].
class HubRestartResume extends HubRestartStep {
  const HubRestartResume(this.film, this.position, {this.fadeInS = 2});
  final HubLostFilm film;
  final double position;
  final double fadeInS;
}

/// The operator is asked (the resume offer, from [position]); [why] it was not resumed by itself.
class HubRestartOffer extends HubRestartStep {
  const HubRestartOffer(this.film, this.position, this.why);
  final HubLostFilm film;
  final double position;
  final Msg why;
}

/// A line for the show log.
class HubRestartLog extends HubRestartStep {
  const HubRestartLog(this.what, this.data);
  final String what;
  final Map<String, Object?> data;
}

/// The Inclusia card [audio] plays to among [endpoints]: the active one with its device id, else Inclusia's card by
/// its USB ID first and its name as the fallback (either brand), with [AudioConfig.channels] channels first, else the
/// one card of another count connected. Null when none is connected.
({AudioEndpoint endpoint, HubCard card})? hubCardNow(AudioConfig audio, List<AudioEndpoint> endpoints) {
  final active = endpoints.where((e) => e.active).toList();
  final dev = audio.device?.toLowerCase();
  if (dev != null) {
    final same = active.where((e) => e.id.toLowerCase() == dev).firstOrNull;
    final c = same == null ? null : hubCardOf(same);
    if (same != null && c != null) return (endpoint: same, card: c.card);
  }
  final h = findHubCard(active, audio.channels);
  if (h.endpoint != null) return (endpoint: h.endpoint!, card: h.card!);
  final cards = [
    for (final e in active)
      if (hubCardOf(e) case final c? when !c.card.wide) (endpoint: e, card: c.card),
  ];
  return cards.length == 1 ? cards.single : null;
}

/// The output once the card is back: an automatic show's choice now ([chooseSoundOutput]); a `hub` show the card's
/// device now, everything else as it was.
AudioConfig hubBackAudio(AudioConfig audio, List<AudioEndpoint> endpoints, ({AudioEndpoint endpoint, HubCard card}) card) {
  if (audio.isAuto) return chooseSoundOutput(audio, endpoints);
  return AudioConfig(
      output: AudioOutput.hub,
      device: card.endpoint.id,
      channels: audio.channels,
      extra: audio.extra,
      from: audio.from,
      deviceName: card.card.name,
      fileChannels: audio.fileChannels);
}

/// The watch (see the library comment).
class HubRestartWatch {
  HubRestartWatch(
      {this.autoResumeWithin = const Duration(minutes: 3),
      this.backS = 5,
      this.goneLooks = 2,
      this.soundWait = const Duration(milliseconds: 1500)});

  /// A card back later than this after it went: the film is offered, never resumed by itself.
  final Duration autoResumeWithin;

  /// The film resumes this much before where it was (as INTERMISSION NOW's return).
  final double backS;

  /// Looks in a row without the card before it counts as gone (a card Windows sets up again is not followed).
  final int goneLooks;

  /// 0.46.1 (P12r): how long after the reopen (or the audio selected again) mpv may still have no output before the
  /// next step (the looks come every 2 s: the next look).
  final Duration soundWait;

  HubRestartPhase _phase = HubRestartPhase.idle;
  HubRestartPhase get phase => _phase;

  HubLostFilm? _film;

  /// The film kept for the card's return (null: none, or given up).
  HubLostFilm? get film => _film;

  DateTime? _goneAt;
  int _missing = 0;
  AudioConfig? _target;

  /// The operator did something with the projector while the card was gone: nothing resumes by itself.
  bool _operatorActed = false;
  bool _waitOverLogged = false;

  /// The film mpv was lost with ([engineLost]), kept for [lostKeep] while the card is still listed (Windows takes
  /// the card's output away a moment after mpv ends).
  HubLostFilm? _lostWith;
  DateTime? _lostAt;
  static const lostKeep = Duration(seconds: 10);

  /// 0.46.1 (P12r): when the sound was reopened under the film ([HubRestartReopen]), and when its audio was selected
  /// again ([HubRestartReinit]); null: not (any more).
  DateTime? _reopenedAt;
  DateTime? _reinitAt;

  /// mpv was started again under the film ([HubRestartMpvAgain]): its resume says so.
  bool _soundRestart = false;

  /// The app reads [MpvSoundNow] for the next [look]: the sound was reopened under a film and not yet confirmed.
  bool get checksSound => _phase == HubRestartPhase.back && _reopenedAt != null;

  /// The automatic show's own choice (0.43.0: the hall while the card is away) waits while this is true: a film
  /// lost with mpv and the card ([st] has nothing loaded) is resumed on the card when it comes back within
  /// [autoResumeWithin]. A film still playing ([PlayerState.locked]) moves to the hall as in 0.43.0.
  bool holdsAuto(DateTime now, PlayerState st) =>
      !st.locked && _phase != HubRestartPhase.idle && _film != null && _goneAt != null && now.difference(_goneAt!) <= autoResumeWithin;

  /// The engine lost mpv ([st] as it was just before): its film is kept for when the card is back.
  void engineLost(PlayerState st, DateTime now) {
    final f = _filmOf(st);
    if (f == null) return;
    _lostWith = f;
    _lostAt = now;
  }

  /// Windows' outputs now ([endpoints]); [audio] is the output the show plays to (the engine's), [st] the engine's
  /// state, [mpvReady] mpv answers and the engine is bound to it, [mpvAudio] the output mpv was started with (null:
  /// unknown), [mpvSound] what mpv says about its output (read while [checksSound]; null: no film with sound to ask
  /// about, [ShowEngine.soundNow]). Returns what the
  /// app does now (often nothing).
  List<HubRestartStep> look(List<AudioEndpoint> endpoints,
      {required AudioConfig audio,
      required PlayerState st,
      required bool mpvReady,
      required AudioConfig? mpvAudio,
      required DateTime now,
      MpvSoundNow? mpvSound}) {
    final out = <HubRestartStep>[];
    if (_lostAt != null && now.difference(_lostAt!) > lostKeep) _lostWith = _lostAt = null;
    final lostWith = _lostWith;
    if (audio.output != AudioOutput.hub) {
      // (an automatic show moved to the hall: its own note says so; a show changed to another output)
      if (_phase != HubRestartPhase.idle) out.add(const HubRestartBanner(null));
      _reset();
      return out;
    }
    final card = hubCardNow(audio, endpoints);
    if (card == null) _lostWith = _lostAt = null; // (taken below as the gone card's film)
    switch (_phase) {
      case HubRestartPhase.idle:
        if (card != null) {
          _missing = 0;
          _film = null;
          return out;
        }
        _film ??= lostWith ?? _filmOf(st);
        if (++_missing < goneLooks) return out;
        _phase = HubRestartPhase.gone;
        _goneAt = now;
        _operatorActed = false;
        out
          ..add(HubRestartBanner(hubGoneBanner(_film)))
          ..add(HubRestartLog('hub_card_gone', {'device': audio.device, 'name': audio.deviceName, if (_film != null) ..._film!.toJson()}));
      case HubRestartPhase.gone:
        _film ??= lostWith;
        if (_film != null && _operatorUsed(st)) _operatorActed = true;
        if (_film != null && now.difference(_goneAt!) > autoResumeWithin && !_waitOverLogged) {
          // too long away: the operator decides (an automatic show may move to the hall now)
          out.add(HubRestartLog('hub_restart_wait_over', {..._film!.toJson(), 'after_s': now.difference(_goneAt!).inSeconds}));
          _waitOverLogged = true;
        }
        if (card == null) return out;
        _phase = HubRestartPhase.back;
        _target = hubBackAudio(audio, endpoints, card);
        out
          ..add(HubRestartLog('hub_card_back',
              {'device': card.endpoint.id, 'name': card.card.name, 'after_s': now.difference(_goneAt!).inMilliseconds / 1000}))
          ..add(HubRestartBanner(hubBackBanner(card.card.name, _film)));
        out.addAll(_open(st, mpvReady, mpvAudio, now));
      case HubRestartPhase.back:
        if (card == null) {
          // gone again before mpv's sound was on it
          _phase = HubRestartPhase.gone;
          _reopenedAt = _reinitAt = null;
          out.add(HubRestartBanner(hubGoneBanner(_film)));
          return out;
        }
        if (!mpvReady) return out;
        if (_reopenedAt != null) {
          out.addAll(_checkSound(st, mpvSound, now));
          return out;
        }
        if (mpvAudio != null && mpvAudio.output != AudioOutput.hub && !st.locked) {
          // mpv runs without the card's sound (started while it was away): started again on it first
          out.addAll(_open(st, mpvReady, mpvAudio, now));
          return out;
        }
        out.addAll(_finish(st, now));
    }
    return out;
  }

  /// mpv's sound onto the card ([_target]): a film still loaded keeps playing (reopen); else mpv starts again on it
  /// unless it already plays to it.
  List<HubRestartStep> _open(PlayerState st, bool mpvReady, AudioConfig? mpvAudio, DateTime now) {
    final t = _target!;
    if (mpvReady && st.locked) {
      _reopenedAt = now;
      return [HubRestartReopen(t)];
    }
    if (mpvReady && mpvAudio != null && sameSoundOutput(mpvAudio, t)) return const [];
    return [HubRestartMpv(t)];
  }

  /// 0.46.1 (P12r): after the reopen under a film: mpv's output is there (the film goes on), else the film's audio is
  /// selected again, else mpv starts again on the card and [_finish]'s rule resumes the film or offers it.
  List<HubRestartStep> _checkSound(PlayerState st, MpvSoundNow? sound, DateTime now) {
    final step = _reinitAt == null ? 'ao_reload' : 'reinit';
    final since = _reinitAt ?? _reopenedAt!;
    final after = now.difference(since).inMilliseconds / 1000;
    if (!st.locked) {
      // the film ended or was stopped meanwhile: nothing left to hear (the next film opens its own output), and
      // nothing to resume (it was not lost)
      _reopenedAt = _reinitAt = null;
      _film = null;
      return _finish(st, now);
    }
    if (sound == null || sound.open) {
      // (null: the engine has no film with sound to ask about, e.g. one without a sound track)
      _reopenedAt = _reinitAt = null;
      return [
        if (sound != null) HubRestartLog('hub_sound_check', {'step': step, 'sound': true, 'after_s': after, ...sound.toJson()}),
        ..._finish(st, now),
      ];
    }
    // (a paused film may open its output only when it plays: wait for that)
    if (st.paused) {
      if (_reinitAt != null) {
        _reinitAt = now;
      } else {
        _reopenedAt = now;
      }
      return const [];
    }
    if (now.difference(since) < soundWait) return const [];
    final seen = {'step': step, 'sound': false, 'after_s': after, ...sound.toJson()};
    if (_reinitAt == null) {
      _reinitAt = now;
      return [HubRestartReinit(_target!), HubRestartLog('hub_sound_check', {...seen, 'then': 'reinit'})];
    }
    // no output after the reinit either: the film from 5 s before where it is now, on a new mpv. It was on the
    // projector all along (nothing else was put up): the rule is whether it played and the time away.
    _film = _filmOf(st) ?? _film;
    _operatorActed = false;
    _reopenedAt = _reinitAt = null;
    _soundRestart = true;
    return [
      HubRestartMpvAgain(_target!),
      HubRestartLog('hub_sound_check', {...seen, 'then': 'restart', if (_film != null) ..._film!.toJson()}),
    ];
  }

  List<HubRestartStep> _finish(PlayerState st, DateTime now) {
    final out = <HubRestartStep>[const HubRestartBanner(null)];
    final f = _film;
    final gone = now.difference(_goneAt!);
    final acted = _operatorActed || _operatorUsed(st);
    final how = _soundRestart ? 'hub_restart' : 'mpv_lost';
    _reset();
    if (f == null || st.locked) return out; // nothing lost, or the film went on (its sound reopened)
    final at = (f.position - backS).clamp(0, double.infinity).toDouble();
    final why = !f.playing
        ? const Msg('hub_restart.why.paused', 'the film was paused when the card went')
        : gone > autoResumeWithin
            ? Msg('hub_restart.why.long', 'the card was away ${gone.inSeconds} s (more than ${autoResumeWithin.inSeconds} s)',
                {'s': gone.inSeconds, 'max': autoResumeWithin.inSeconds})
            : acted
                ? const Msg('hub_restart.why.operator', 'the projector was used meanwhile')
                : null;
    if (why == null) {
      out
        ..add(HubRestartResume(f, at))
        ..add(HubRestartLog('hub_restart_resume', {...f.toJson(), 'from': at, 'after_s': gone.inMilliseconds / 1000, 'how': how}));
    } else {
      out
        ..add(HubRestartOffer(f, at, why))
        ..add(HubRestartLog('hub_restart_offer', {...f.toJson(), 'from': at, 'why': why.en, 'why_code': why.code, 'how': how}));
    }
    return out;
  }

  /// A film, a slide, a test or music the operator put up (the black or the holding picture are mpv's own after a
  /// loss): nothing resumes by itself then.
  bool _operatorUsed(PlayerState st) =>
      st.output == Output.film || st.intermission != null || st.test != null || st.music != null || st.announcement != null;

  void _reset() {
    _phase = HubRestartPhase.idle;
    _film = null;
    _goneAt = null;
    _missing = 0;
    _target = null;
    _operatorActed = false;
    _waitOverLogged = false;
    _reopenedAt = _reinitAt = null;
    _soundRestart = false;
  }

  static HubLostFilm? _filmOf(PlayerState st) {
    final i = st.itemIndex;
    if (st.output != Output.film || i == null || i < 0 || i >= st.show.items.length || !st.started || st.ended) return null;
    final item = st.show.items[i];
    return HubLostFilm(index: i, id: item.id, title: item.displayTitle, position: st.position, playing: !st.paused);
  }
}

/// The banner while the card is gone.
Msg hubGoneBanner(HubLostFilm? f) => f == null
    ? const Msg('hub_restart.gone', "Inclusia's USB sound card is gone (Inclusia restarting?): the player waits for it and opens it again")
    : Msg(
        'hub_restart.gone_film',
        "Inclusia's USB sound card is gone (Inclusia restarting?) during ${f.title}: the player waits for it, then opens it again "
            'and the film goes on from where it stopped',
        {'title': f.title});

/// The banner once it is back (until mpv's sound is on it).
Msg hubBackBanner(String name, HubLostFilm? f) => Msg(
    'hub_restart.back', '$name is back: the player opens it again${f == null ? '' : ', then ${f.title}'}', {'name': name, 'title': f?.title});
