// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Plan B's health for the operator (P11v, ADR-0023; control-api.md "Each phone stream's source and
/// health"): each phone stream from the hub, from the laptop or quiet (and why), the laptop encoder's
/// own state, and the alarms (a quiet stream, the hub's encoder overloaded, the encoder in trouble).
/// The hub's word comes first (it knows what it sends); the encoder's report fills in what a hub
/// without the addition does not say. Pure: the app shows these [Msg]s in the operator's language.
library;

import '../kit/hub_status.dart';
import '../msg.dart';
import 'encoder_client.dart';
import 'laptop_proto.dart';

/// One phone stream's source as the Inclusia panel shows it.
class PhoneSourceLine {
  const PhoneSourceLine({required this.stream, required this.source, required this.health, required this.byHub, this.sent, this.msg});

  /// 1..4 a broadcast's stream, 5.. a phone-only one.
  final int stream;
  final StreamSource source;
  final StreamHealth health;

  /// The hub said it (status.multicast); false: from the encoder's report (its last STATUS).
  final bool byHub;

  /// Frames the laptop sent of it.
  final int? sent;
  final Msg? msg;

  bool get quiet => source == StreamSource.none;
  bool get trouble => quiet || health == StreamHealth.overload || health == StreamHealth.late || health == StreamHealth.missing;
}

String healthWords(StreamHealth h) => switch (h) {
      StreamHealth.ok => 'ok',
      StreamHealth.waiting => 'waiting for frames',
      StreamHealth.late => 'late frames',
      StreamHealth.missing => 'missing frames',
      StreamHealth.unmapped => 'the hub cannot place the laptop\'s sound yet',
      StreamHealth.overload => 'the hub\'s encoder is overloaded',
    };

Msg sourceMsg(StreamSource s, StreamHealth h, {int? sent}) => switch (s) {
      StreamSource.off => const Msg('laptop.source.off', 'phones: not sent'),
      StreamSource.hub => h == StreamHealth.overload
          ? const Msg('laptop.source.hub_overload', 'phones: from the hub (its encoder is overloaded)')
          : const Msg('laptop.source.hub', 'phones: from the hub'),
      StreamSource.laptop => h == StreamHealth.ok
          ? Msg('laptop.source.laptop', 'phones: from the laptop', {'sent': sent})
          : Msg('laptop.source.laptop_health', 'phones: from the laptop (${healthWords(h)})', {'health': h.wire, 'sent': sent}),
      StreamSource.none => Msg('laptop.source.none', 'phones: QUIET, no frames from the laptop (${healthWords(h)})', {'health': h.wire}),
      // 0.46.2 (P12s, contract/multicast-encoder-source): the encoder card (the second P4) encodes the stream
      StreamSource.encoder => h == StreamHealth.ok
          ? const Msg('laptop.source.encoder', 'phones: from the encoder card')
          : Msg('laptop.source.encoder_health', 'phones: from the encoder card (${healthWords(h)})', {'health': h.wire}),
    };

/// 0.46.2 (P12s): the hub's plan line (`status.plan.text`, the same words on every screen), except where it is
/// plainly wrong about the encoder card: a hub whose plan counts only hub and laptop streams says "No phone streams."
/// while its streams report source `encoder`. Then the line comes from the streams' own sources ("16 phone streams,
/// all from the encoder card"); the hub's text is p4-ctl's and is reported there, not mended silently. Empty: no plan.
String hubPlanTextOf(HubStatus? hub) {
  final p = hub?.plan;
  if (p == null) return '';
  final m = hub?.multicast;
  final e = m?.encoderStreams ?? 0;
  final none = p.text.isEmpty || p.streams == 0 || p.text.startsWith('No phone streams');
  if (e == 0 || !none) return p.text;
  final n = m!.sourcedStreams;
  final s = n == 1 ? '' : 's';
  return n == e ? '$n phone stream$s, all from the encoder card.' : '$n phone stream$s, $e from the encoder card.';
}

/// 0.46.3 (P12t, contract/hub-api-encoder-plan): the encoder card (`status.multicast.encoder`) in plain words for the
/// Inclusia and Broadcasts panels: its state, streams, bitrate, load and losses. Lost is a calm warning: the film plays
/// on, Inclusia carries phone streams 1 to 8 itself and the next film is planned without the card. Null without the
/// card's code.
Msg? encoderCardMsg(HubStatus? hub) {
  final e = hub?.multicast?.encoderCard;
  if (hub == null || e == null || !hub.features.encoderCard) return null;
  final args = <String, Object?>{
    'state': e.state,
    'channels': e.channels,
    'streams': e.streams,
    'kbps': e.kbps,
    'load_pct': (e.loadPermille / 10).round(),
    'losses': e.losses,
  };
  final s = e.streams == 1 ? '' : 's';
  final back = e.losses == 0 ? '' : '; it came back (lost ${e.losses == 1 ? 'once' : '${e.losses} times'} since Inclusia started)';
  return switch (e.state) {
    'up' => Msg('kit.encoder_card.up',
        '${e.streams} phone stream$s${e.kbps > 0 ? ' at ${e.kbps} kbit/s' : ''}, load ${args['load_pct']} %'
            '${e.channels < cardStreamsMost ? ' (${e.channels} channels: up to ${e.channels} streams)' : ''}$back',
        args),
    'identifying' => Msg('kit.encoder_card.identifying', 'starting: it carries no phone streams yet (Inclusia encodes them itself)', args),
    'lost' => Msg('kit.encoder_card.lost',
        'lost (${e.losses == 1 ? 'once' : '${e.losses} times'}): Inclusia carries phone streams 1 to 8 itself, the others wait for '
            'the card; the film plays on, and the next film is planned without the card while it is away',
        args),
    _ => Msg('kit.encoder_card.absent', 'not there: Inclusia encodes the phone streams itself', args),
  };
}

/// 0.46.3 (P12t, contract/hub-api-encoder-plan; our airtime finding of 2026-10-25): the access points' multicast
/// rate the hub's airtime guard estimates at (`status.plan.air_rate_mbps`, control.ini `[venue] multicast_rate`, 6 = the
/// basic rate), the plan's share of the channel after the guard (`air_permille`), whether the guard lowered the bitrate
/// (`reason` `airtime`) and OVER (`air_over`: nothing left to lower; the hub's flag, never recomputed here) with how long
/// it has held ([uptimeMs], the hub's clock, against `air_since_ms`). Null when the hub does not report the rate.
Msg? airRateMsg(HubPlan? p, {int uptimeMs = 0}) {
  if (p == null || p.airRateMbps <= 0) return null;
  final kbps = p.cardEncoded > 0 && p.hubEncoded == 0 && p.cardKbps > 0 ? p.cardKbps : p.bitrateKbps;
  final pct = p.airPermille > 0 ? (p.airPermille / 10).toStringAsFixed(1) : null;
  final sinceS = p.airOver && p.airSinceMs > 0 && uptimeMs >= p.airSinceMs ? (uptimeMs - p.airSinceMs) ~/ 1000 : null;
  final since = sinceS == null ? '' : ', for ${sinceS >= 120 ? '${sinceS ~/ 60} min' : '$sinceS s'}';
  final share = pct == null ? '' : ', $pct % of the channel';
  final args = {'mbps': p.airRateMbps, 'kbps': kbps, 'guard': p.reason == 'airtime', 'pct': pct, 'over': p.airOver, 'since_s': sinceS};
  if (p.airOver) {
    return Msg('kit.air_over',
        'Wi-Fi multicast at ${p.airRateMbps} Mbit/s: OVER the airtime limit$share at $kbps kbit/s$since: the streams keep going, but the '
            "phones' Wi-Fi may stutter (fewer phone streams, or a faster multicast_rate in Inclusia's control.ini if the access points send faster)",
        args);
  }
  return p.reason == 'airtime'
      ? Msg('kit.air_rate_guard',
          'Wi-Fi multicast at ${p.airRateMbps} Mbit/s$share: the airtime guard lowered the phone streams to $kbps kbit/s (a faster '
              "multicast_rate in Inclusia's control.ini, if the access points send faster, raises it)",
          args)
      : Msg('kit.air_rate', 'Wi-Fi multicast at ${p.airRateMbps} Mbit/s$share', args);
}

/// The source of every phone stream the hub sends or the encoder knows, in stream order.
List<PhoneSourceLine> phoneSources(HubStatus? hub, EncoderReport? enc) {
  final out = <int, PhoneSourceLine>{};
  final m = hub?.multicast;
  final streams = <int>{
    for (final b in hub?.broadcasts ?? const <HubBroadcast>[])
      if (b.enabled) b.index,
    for (final p in hub?.phoneStreams ?? const <HubPhoneStream>[])
      if (p.enabled) p.stream,
    for (final s in enc?.streams ?? const <EncoderStreamView>[]) s.stream,
  };
  for (final s in streams.toList()..sort()) {
    final e = enc?.stream(s);
    final h = m?.sourceOf(s);
    if (h != null) {
      out[s] = PhoneSourceLine(stream: s, source: h.source, health: h.health, byHub: true, sent: e?.sent, msg: sourceMsg(h.source, h.health, sent: e?.sent));
    } else if (e != null && enc!.hubPresent) {
      out[s] = PhoneSourceLine(stream: s, source: e.source, health: e.health, byHub: false, sent: e.sent, msg: sourceMsg(e.source, e.health, sent: e.sent));
    }
  }
  return out.values.toList();
}

/// The encoder's state in one line ("Laptop encoder: sending s5 s6", "... the kit needs its PIN").
Msg encoderLine(EncoderReport r) {
  final why = r.why;
  final args = <String, Object?>{'why': why, 'state': r.state};
  return switch (r.state) {
    'off' => const Msg('laptop.state.off', 'Laptop encoder: off'),
    'sending' => Msg('laptop.state.sending', 'Laptop encoder: sending ${_list(r)}', {...args, 'streams': [for (final s in r.streams) if (s.sending) s.stream]}),
    'idle' => const Msg('laptop.state.idle', 'Laptop encoder: ready; the hub encodes every stream itself now'),
    'no_sound' => const Msg('laptop.state.no_sound', 'Laptop encoder: ready; no sound from the projector yet'),
    'waiting_hub' => Msg('laptop.state.waiting_hub', 'Laptop encoder: no answer from the hub\'s laptop input', args),
    'no_input' => const Msg('laptop.state.no_input', 'Laptop encoder: this hub takes no laptop-encoded streams (its firmware or setting)'),
    'no_key' => Msg('laptop.state.no_key', 'Laptop encoder: no key from the kit: $why', args),
    'no_kit' => const Msg('laptop.state.no_kit', 'Laptop encoder: the show has no Inclusia address'),
    'refused' => Msg('laptop.state.refused', 'Laptop encoder: the hub refuses the frames ($why)', args),
    'not_running' => Msg('laptop.state.not_running', 'Laptop encoder: not running ($why)', args),
    'no_tap' => const Msg('laptop.state.no_tap',
        'Laptop encoder: the projector mpv has no tap: name the patched mpv (mpv-0.40.0-p16) in the show\'s settings'),
    _ => Msg('laptop.state.error', 'Laptop encoder: $why', args),
  };
}

String _list(EncoderReport r) => [for (final s in r.streams) if (s.sending) 'stream ${s.stream}'].join(', ');

/// The alarms plan B raises now, each once while it holds: a quiet phone stream, the hub's encoder
/// overloaded, the encoder in trouble while it should send.
///
/// 0.40.0 (P12g, ADR-0028): while the hub's audio task is behind real time (`status.audio.stall`, fewer than 199
/// blocks a second) the alarm names its cause ([stallAlarm]) instead of "the hub's encoder misses its deadline"
/// (the overload alarm stays for a hub on time, or one without the stall addition); a stream the load governor
/// shed (`sound` `not_sent`) has its own alarm. 0.53.2: only while the hub says it is really behind ([HubStall.behind]:
/// `alarm`, else `behind_s` counted); a short dip the output buffers covered is a note on the panel, not an alarm.
List<Msg> laptopAlarms(HubStatus? hub, EncoderReport? enc) {
  final stall = hub?.stall;
  final behind = stall != null && stall.behind;
  return [
    for (final l in phoneSources(hub, enc))
      if (l.quiet) Msg('laptop.alarm.quiet', 'Phone stream ${l.stream} is quiet: no frames from the laptop (${healthWords(l.health)})', {'stream': l.stream, 'health': l.health.wire}),
    if (behind) stallAlarm(stall),
    if (!behind && (hub?.multicast?.laptop?.hubOverload ?? false))
      const Msg('laptop.alarm.overload', 'The hub\'s encoder misses its deadline: fewer direct copies, fewer streams or K'),
    for (final s in hub?.multicast?.notSent ?? const <int>[])
      Msg('kit.alarm.not_sent', 'Phone stream $s is not sent: Inclusia is short of time (load ${hub?.load?.cyclePct ?? 0} %); it comes back with the next film',
          {'stream': s, 'cycle_pct': hub?.load?.cyclePct ?? 0}),
    if (enc != null && enc.trouble && enc.state != 'no_input')
      Msg('laptop.alarm.encoder', encoderLine(enc).en, {'state': enc.state, 'line': encoderLine(enc).toJson()}),
  ];
}

/// 0.40.0 (P12g): the hub's audio task is behind real time: its own line (`status.audio.stall.text`), else the
/// same words from its values.
Msg stallAlarm(HubStall s) => Msg(
    'kit.alarm.stall',
    s.text.isNotEmpty ? s.text : 'Audio: BEHIND real time (${s.blocksPerS} blocks a second): every output breaks up; cause ${s.causeWords}.',
    {...s.toArgs(), 'cause_words': s.causeWords});

/// 0.40.0 (P12g, ADR-0028 point 7): the Inclusia panel's load line (`status.load.text`, else the same words from
/// its values): "Kit load 35 %: 2 streams with sound, 1 shared, 1 asleep; 0 lost."
Msg loadLine(HubLoad l) => Msg(
    'kit.load',
    l.text.isNotEmpty
        ? l.text
        : 'Kit load ${l.cyclePct} %: ${l.streamsWithSound} streams with sound, ${l.shared} shared, ${l.asleep} asleep'
            '${l.notSent > 0 ? '; ${l.notSent} not sent' : ''}; ${l.lost} lost.',
    l.toArgs());

/// 0.53.2 (control-api.md "When the line is an alarm", our all-channel test of 2026-11-05): slow for a moment
/// and covered by the output buffers ([HubStall.dip]): a calm note, never "every output breaks up". The hub's own note
/// when it wrote one; an older hub writes its BEHIND line there, so the same words from the values.
Msg stallNote(HubStall s) => Msg(
    'kit.audio.dip',
    s.text.startsWith('Audio: slow for a moment')
        ? s.text
        : 'Audio: slow for a moment (${s.blocksPerS} blocks a second); the output buffers covered it; cause ${s.recentCauseWords}.',
    {...s.toArgs(), 'cause_words': s.recentCauseWords});

/// 0.40.0 (P12g, ADR-0028 point 2): the hub's audio task in one line (`status.audio.stall.text`, else the same
/// words from its values): on time with its load and slowest block, or behind real time with the cause. 0.53.2: a short
/// dip the output buffers covered is [stallNote].
Msg stallLine(HubStall s) {
  if (s.behind) return stallAlarm(s);
  if (s.dip) return stallNote(s);
  final ms = (s.blockMaxUs / 1000).toStringAsFixed(1);
  return Msg(
      'kit.audio',
      s.text.isNotEmpty ? s.text : 'Audio: on time, load ${s.loadPct} %; the slowest block took $ms ms (${s.causeWords}).',
      {...s.toArgs(), 'cause_words': s.causeWords, 'ms': ms});
}

/// 0.40.0 (P12g): a stream's sound as the Inclusia panel names it (null: the hub does not say, or `off`).
Msg? soundMsg(HubStreamSound s) => switch (s.sound) {
      'active' => const Msg('kit.sound.active', 'sound: encoded'),
      'shared' => Msg('kit.sound.shared', 'sound: shares stream ${s.sharedWith}\'s encode', {'with': s.sharedWith}),
      'asleep' => const Msg('kit.sound.asleep', 'sound: asleep (digital silence)'),
      'not_sent' => const Msg('kit.sound.not_sent', 'sound: NOT SENT (Inclusia is short of time)'),
      _ => null,
    };
