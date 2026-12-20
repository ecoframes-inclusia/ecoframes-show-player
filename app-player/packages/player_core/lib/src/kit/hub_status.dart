// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The hub's whole status as the kit panels of P9 read it (the design notes of the player "The kit inside the
/// player (P9)"): the operator web app's tabs (app-operator/, docs/operator-app.md) as native panels,
/// over the same control API (docs/control-api.md "Status snapshot", `GET /api/v1/info`). Pure data,
/// parsed leniently: a field the hub does not write (an older firmware, the cable) is null or its
/// documented default, never an error. The words are the app's (two languages); the rules of what to
/// show are op-app's (src/lib/view.js, route.js), ported here so they are tested once.
library;

import 'dart:math' as math;

import '../captions/caption_hub.dart';
import '../laptop/laptop_proto.dart' show StreamSource, StreamHealth;
import '../tracks/stereo_plan.dart' show StereoRoom;
import 'kit_client.dart' show MeterView;
import 'show_profile.dart' show LineOut, qualityFromName;

T? _pick<T>(Object? m, String k) => m is Map && m[k] is T ? m[k] as T : null;
double? _num(Object? m, String k) => m is Map && m[k] is num ? (m[k] as num).toDouble() : null;
int _int(Object? m, String k, [int d = 0]) => m is Map && m[k] is int ? m[k] as int : d;
bool _bool(Object? m, String k, [bool d = false]) => m is Map && m[k] is bool ? m[k] as bool : d;
String _str(Object? m, String k, [String d = '']) => m is Map && m[k] is String ? m[k] as String : d;
List<Object?> _list(Object? m, String k) => m is Map && m[k] is List ? m[k] as List<Object?> : const [];

/// What one broadcast plays (control-api.md "Routing"): [ch] a USB channel (0-based) or -1 for
/// silence; [ch2] the second channel of a mono mix, or -1.
class HubRoute {
  const HubRoute(this.ch, [this.ch2 = -1]);

  static const off = HubRoute(-1);

  final int ch;
  final int ch2;

  bool get silent => ch < 0;
  bool get mix => ch >= 0 && ch2 >= 0;

  static HubRoute? fromJson(Object? r) => r is Map && r['ch'] is int ? HubRoute(r['ch'] as int, _int(r, 'ch2', -1)) : null;

  /// Two routes that sound the same: (a + b) / 2 is (b + a) / 2 (route.js `sameRoute`).
  bool sameAs(HubRoute o) {
    if (ch < 0 || o.ch < 0) return ch < 0 && o.ch < 0;
    if (ch2 < 0 || o.ch2 < 0) return ch == o.ch && ch2 == o.ch2;
    return math.min(ch, ch2) == math.min(o.ch, o.ch2) && math.max(ch, ch2) == math.max(o.ch, o.ch2);
  }

  /// Plays USB channel [c] (alone or in its mix).
  bool plays(int c) => ch >= 0 && (ch == c || ch2 == c);

  /// "USB 1", "USB 3+4" (with "mono mix" added by the words), as the hub numbers them from 1.
  String get usbLabel => ch < 0 ? '' : (ch2 < 0 ? 'USB ${ch + 1}' : 'USB ${math.min(ch, ch2) + 1}+${math.max(ch, ch2) + 1}');

  /// The hub's own words: "USB 1", "USB 3+4 (mono mix)", "silence" (route.js `routeText`).
  String get hubText => ch < 0 ? 'silence' : (ch2 < 0 ? usbLabel : '$usbLabel (mono mix)');

  /// The form fields of the `route` action (without the broadcast).
  Map<String, String> get fields => {'ch': '$ch', 'ch2': '${ch < 0 ? -1 : ch2}'};

  @override
  bool operator ==(Object other) => other is HubRoute && other.ch == ch && other.ch2 == ch2;

  @override
  int get hashCode => Object.hash(ch, ch2);

  @override
  String toString() => hubText;
}

/// The source picker's choices, as the touchscreen's (route.js `routeChoices`): off, every USB
/// channel, and the stereo pairs 1+2, 3+4, ... of the card. Any other pair: [HubRoute] by hand.
List<HubRoute> routeChoices(int channels) => [
      HubRoute.off,
      for (var c = 0; c < channels; c++) HubRoute(c),
      for (var c = 0; c + 1 < channels; c += 2) HubRoute(c, c + 1),
    ];

/// The 8-channel card's 7.1 order (op-app's routing tab).
const surroundNames = ['FL', 'FR', 'FC', 'LFE', 'BL', 'BR', 'SL', 'SR'];

/// A finding of the routing check (control-api.md "Routing check").
class HubFinding {
  const HubFinding({required this.kind, required this.text, this.ch = -1, this.ch2 = -1, this.other, this.suggest, this.dismissed = false});

  final String kind;

  /// What the broadcast plays (the finding's route): the words of a language of our own name it.
  final int ch;
  final int ch2;

  /// The hub's English sentence (what it plays, why it looks wrong, `Suggested: ...`).
  final String text;
  final int? other;
  final HubRoute? suggest;
  final bool dismissed;

  static HubFinding? fromJson(Object? f) => f is Map
      ? HubFinding(
          kind: _str(f, 'kind'),
          text: _str(f, 'text'),
          ch: _int(f, 'ch', -1),
          ch2: _int(f, 'ch2', -1),
          other: _pick<int>(f, 'other'),
          suggest: HubRoute.fromJson(f['suggest']),
          dismissed: _bool(f, 'dismissed'),
        )
      : null;
}

/// One broadcast as the Broadcasts and Routing panels show it (`status.broadcasts[]`).
class HubBroadcast {
  const HubBroadcast({
    required this.index,
    required this.enabled,
    required this.name,
    required this.lang,
    required this.programInfo,
    required this.board,
    required this.slot,
    required this.profileRoute,
    required this.route,
    required this.routeLive,
    required this.air,
    required this.meter,
    this.finding,
    this.encrypted = false,
    this.preset = '',
    this.stereo = false,
    this.airStereo = false,
    this.role = 'unknown',
    this.usbChannelR = -1,
  });

  /// 0.51.1 (P17b): `usb_channel_r`, the right channel (0-based) of a stereo version; -1 for a mono one.
  final int usbChannelR;

  /// 0.51.0 (P17, ADR-0036; control-api.md "Each version: stereo and usb_channel_r"): the plan asks for it in stereo
  /// (false from a hub without the field), and whether it is on air as a stereo BIG now (`air_stereo`).
  final bool stereo;
  final bool airStereo;

  /// 0.51.0 (P17): the version's role (`unknown` from a hub without it).
  final String role;

  /// 0.46.0 (P12q; the decision D1 of 2026-10-24: a layout may mix 48 kHz and 24 kHz per S31): the BAP preset
  /// as the status gives it (`48_2_1`, `24_2_1`); '' when it does not.
  final String preset;

  /// 1..4, the N of `[broadcast.N]`.
  final int index;
  final bool enabled;
  final String name;
  final String lang;
  final String programInfo;
  final String board;
  final int slot;
  final bool encrypted;

  /// The profile's route (`usb_channel`, and `mix_with` when it mixes) and what plays now.
  final HubRoute profileRoute;
  final HubRoute route;

  /// [route] differs from [profileRoute] (amber on the screens).
  final bool routeLive;

  /// off, starting, on_air, error, no_link
  final String air;

  /// What it carries after routing and mixing (`ch` = its index - 1).
  final MeterView meter;
  final HubFinding? finding;

  /// A finding the operator has not dismissed (view.js `openFinding`).
  HubFinding? get openFinding => finding != null && !finding!.dismissed ? finding : null;

  /// The tile's title: its name, else "Broadcast N" (the words add that).
  String get label => name;

  /// "board A L" (view.js `boardSide`): the side is the slot.
  /// L or R on a stereo I2S board; '' for slots 2..3 (Option A's TDM slots: the slot's number says it).
  String get side => slot == 0 ? 'L' : (slot == 1 ? 'R' : '');

  static HubBroadcast fromJson(Object? b, int i) {
    final mix = _bool(b, 'mix');
    final profile = HubRoute(_int(b, 'usb_channel', -1), mix ? _int(b, 'mix_with', -1) : -1);
    return HubBroadcast(
      index: _int(b, 'index', i + 1),
      enabled: _bool(b, 'enabled'),
      name: _str(b, 'name'),
      lang: _str(b, 'lang'),
      programInfo: _str(b, 'program_info'),
      board: _str(b, 'board', i < 2 ? 'A' : 'B'),
      slot: _int(b, 'slot', i % 2),
      encrypted: _bool(b, 'encrypted'),
      preset: _str(b, 'preset'),
      profileRoute: profile,
      route: HubRoute.fromJson(b is Map ? b['route'] : null) ?? profile,
      routeLive: _bool(b, 'route_live'),
      air: _str(b, 'air', 'off'),
      meter: MeterView(
        ch: i,
        rmsDbfs: _num(b, 'rms_dbfs'),
        peakDbfs: _num(b, 'peak_dbfs'),
        holdDbfs: _num(b, 'hold_dbfs'),
        clips: _int(b, 'clips'),
        clipping: _bool(b, 'clipping'),
        silent: _bool(b, 'silent'),
      ),
      finding: HubFinding.fromJson(b is Map ? b['finding'] : null),
      stereo: _bool(b, 'stereo'),
      airStereo: _bool(b, 'air_stereo'),
      role: _str(b, 'role', 'unknown'),
      usbChannelR: _int(b, 'usb_channel_r', -1),
    );
  }
}

/// One phone-only stream (`status.phone_streams[]`, ADR-0019; control-api.md "Phone-only streams"):
/// a version the hub sends to phones only, the profile's `[phone.N]`.
class HubPhoneStream {
  const HubPhoneStream({
    required this.index,
    required this.stream,
    required this.enabled,
    required this.name,
    required this.lang,
    required this.programInfo,
    required this.route,
    required this.group,
    required this.air,
    required this.copies,
    this.stereo = false,
    this.role = 'unknown',
    this.usbChannelR = -1,
  });

  /// 0.51.1 (P17b): `usb_channel_r`, the right channel (0-based) of a stereo version; -1 for a mono one.
  final int usbChannelR;

  /// 0.51.0 (P17, ADR-0036): the plan asks for it in stereo (false from a hub without the field).
  final bool stereo;

  /// 0.51.0 (P17): the version's role (`unknown` from a hub without it).
  final String role;

  /// 1..12, the N of `[phone.N]` (1..4 before 2026-10-06).
  final int index;

  /// The hub's stream number, 5..16 (the phones' list order).
  final int stream;
  final bool enabled;
  final String name;
  final String lang;
  final String programInfo;

  /// Its USB route (`usb_channel`, and `mix_with` when it mixes).
  final HubRoute route;
  final String group;

  /// off, waiting (enabled but not sent to the phones now), on_air.
  final String air;

  /// The phones playing it with a direct copy now.
  final int copies;

  /// Enabled, or with a name, a language or a program info (the profile writes it).
  bool get inUse => enabled || name.isNotEmpty || lang.isNotEmpty || programInfo.isNotEmpty;

  static HubPhoneStream fromJson(Object? p, int i) {
    final mix = _bool(p, 'mix');
    return HubPhoneStream(
      index: _int(p, 'index', i + 1),
      stream: _int(p, 'stream', 5 + i),
      enabled: _bool(p, 'enabled'),
      name: _str(p, 'name'),
      lang: _str(p, 'lang'),
      programInfo: _str(p, 'program_info'),
      route: HubRoute(_int(p, 'usb_channel', 4 + i), mix ? _int(p, 'mix_with', -1) : -1),
      group: _str(p, 'group'),
      air: _str(p, 'air', 'off'),
      copies: _int(p, 'copies'),
      stereo: _bool(p, 'stereo'),
      role: _str(p, 'role', 'unknown'),
      usbChannelR: _int(p, 'usb_channel_r', -1),
    );
  }
}

/// 0.52.0 (P18): the analog line out now (`status.line_out`, control-api.md "The line out"); null from a hub without it.
class HubLineOut {
  const HubLineOut(
      {this.state = 'absent', this.source = 'none', this.stream = 0, this.name = '', this.ch = -1, this.chR = -1, this.mono = false, this.levelDb = 0, this.muted = false, this.text = ''});

  /// 0.53.1 (P21): the hub's own line (`hub_api_line_out_text()`): `Line out: USB 1+2 in stereo, -6 dB.`; '' when it
  /// writes none.
  final String text;

  /// 0.53.1 (P21): it plays USB channels as they come (the profile's `[line_out] source = usb`: the hall's own pair).
  bool get usb => source == 'usb' && ch >= 0;

  /// 0.53.1 (P21): what it plays now in the hub's words ([text]), else in the same words from the fields (a hub that
  /// writes no line), with the full stop: `Line out: USB 1+2 in stereo, -6 dB.`
  String get words {
    if (text.isNotEmpty) return text;
    final level = levelDb != 0 ? ', $levelDb dB' : '';
    final mute = muted ? ', muted' : '';
    return switch (state) {
      'absent' => 'No line out.',
      'off' => 'Line out: off.',
      'error' => 'Line out: the board does not answer.',
      _ => 'Line out: ${switch (source) {
          'usb' => chR >= 0 ? 'USB ${ch + 1}+${chR + 1}' : 'USB ${ch + 1}',
          _ => name.isEmpty ? 'stream $stream' : name,
        }}${mono ? ' (mono)' : ' in stereo'}$level$mute.',
    };
  }

  /// The fields as `status.line_out` has them (a message's values: the operator's language says it from them).
  Map<String, Object?> toJson() => {
        'state': state,
        'source': source,
        'stream': stream,
        'name': name,
        'usb_channel': ch,
        'usb_channel_r': chR,
        'mono': mono,
        'level_db': levelDb,
        'muted': muted,
        'text': text,
      };

  /// absent, off, on, error
  final String state;

  /// none, stream, usb
  final String source;

  /// With `stream`: the hub's stream number (1..16); 0 otherwise.
  final int stream;
  final String name;

  /// The USB channels it plays (0-based): left and right, or one channel ([chR] -1); -1 = none.
  final int ch;
  final int chR;

  /// Both outputs carry the same signal.
  final bool mono;
  final int levelDb;
  final bool muted;

  bool get present => state != 'absent';
  bool get on => state == 'on';
  bool get error => state == 'error';

  /// It plays this hub stream, or (source `usb`) one of these USB channels.
  bool carries({Iterable<int> streams = const [], Iterable<int> channels = const []}) => switch (source) {
        'stream' => streams.contains(stream),
        'usb' => channels.contains(ch) || (chR >= 0 && channels.contains(chR)),
        _ => false,
      };

  static HubLineOut? fromJson(Object? m) => m is Map
      ? HubLineOut(
          state: _str(m, 'state', 'absent'),
          source: _str(m, 'source', 'none'),
          stream: _int(m, 'stream'),
          name: _str(m, 'name'),
          ch: _int(m, 'usb_channel', -1),
          chR: _int(m, 'usb_channel_r', -1),
          mono: _bool(m, 'mono'),
          levelDb: _int(m, 'level_db'),
          muted: _bool(m, 'muted'),
          text: _str(m, 'text'),
        )
      : null;
}

/// The laptop's USB card and stream (`status.usb`).
class HubUsb {
  const HubUsb({
    this.mounted = false,
    this.state = 'idle',
    this.channels = 4,
    this.card,
    this.port,
    this.cardDecided,
    this.fifoMs,
    this.feedbackHz,
    this.underruns = 0,
    this.inputs = const [],
  });

  final bool mounted;

  /// idle, buffering, streaming
  final String state;
  final int channels;
  final String? card;

  /// `USB-A port 1` or `H2` (added 2026-09-29; null from an older hub).
  final String? port;

  /// false only in the usbauto build before a laptop talked (null from an older hub).
  final bool? cardDecided;
  final double? fifoMs;
  final double? feedbackHz;
  final int underruns;
  final List<MeterView> inputs;

  bool get waitingForLaptop => cardDecided == false;

  static HubUsb fromJson(Object? u) => HubUsb(
        mounted: _bool(u, 'mounted'),
        state: _str(u, 'state', 'idle'),
        channels: _int(u, 'channels', 4),
        card: _pick<String>(u, 'card'),
        port: _pick<String>(u, 'port'),
        cardDecided: _pick<bool>(u, 'card_decided'),
        fifoMs: _num(u, 'fifo_ms'),
        feedbackHz: _num(u, 'feedback_hz'),
        underruns: _int(u, 'underruns'),
        inputs: [for (final m in _list(u, 'inputs')) ?MeterView.fromJson(m)],
      );
}

/// One transmitter slot's last report.
/// 0.46.0 (P12q, contract/hub-api-chain; control-api.md "The Auracast chain"): one path's figures at the end of
/// `status.presentation` (`auracast`, `local`): the latency the hub uses, where it comes from, the delay it adds.
class HubPath {
  const HubPath({required this.latencyUs, required this.source, this.stored, this.delayUs = 0, this.lateUs = 0});

  /// USB input to sound (µs).
  final int latencyUs;

  /// `estimate` (the built-in value), `measured` (auracast_latency or kit.ini), `reported` (the hub's own part).
  final String source;

  /// `auracast.stored`: kit.ini holds the value in use; null when the hub does not say (the local path).
  final bool? stored;

  /// The delay the hub adds now (`T - latency`; 0 while T is off or the path is slower than T).
  final int delayUs;

  /// How much later than T the path plays (its latency above T), else 0: a warning.
  final int lateUs;

  bool get late => lateUs > 0;

  static HubPath? fromJson(Object? m) {
    if (m is! Map || m['latency_us'] is! int) return null;
    return HubPath(
      latencyUs: m['latency_us'] as int,
      source: _str(m, 'source', 'estimate'),
      stored: _pick<bool>(m, 'stored'),
      delayUs: _int(m, 'delay_us'),
      lateUs: _int(m, 'late_us'),
    );
  }
}

/// 0.46.0 (P12q, contract/hub-api-chain): `status.chan_map`, the Bluetooth channel map setting.
class HubChanMap {
  const HubChanMap(
      {this.avoidWifi = const [], this.channels = 37, this.crowded = false, this.stored = false, this.applied = 'unknown', this.text = ''});

  /// The 2.4 GHz Wi-Fi channels avoided, ascending; [] = none.
  final List<int> avoidWifi;

  /// Bluetooth data channels left in use (15..37).
  final int channels;

  /// Fewer than 22 channels.
  final bool crowded;
  final bool stored;

  /// `all`, `waiting` (a transmitter takes it at its next start), `unknown`.
  final String applied;

  /// The hub's line ("Bluetooth channels: 16 of 37, avoiding Wi-Fi 1 and 6 ...").
  final String text;

  static HubChanMap? fromJson(Object? m) {
    if (m is! Map) return null;
    final a = m['avoid_wifi'];
    return HubChanMap(
      avoidWifi: [if (a is List) for (final x in a) if (x is int) x],
      channels: _int(m, 'channels', 37),
      crowded: _bool(m, 'crowded'),
      stored: _bool(m, 'stored'),
      applied: _str(m, 'applied', 'unknown'),
      text: _str(m, 'text'),
    );
  }
}

/// 0.46.0 (P12q, contract/hub-api-chain): one broadcast slot as its S31 receives it
/// (`transmitters[].status.health[]`).
class HubTxHealth {
  const HubTxHealth(
      {required this.slot, this.broadcast, this.source, this.input = '', this.state = 'ok', this.rmsDbfs, this.peakDbfs, this.clips = 0});

  final int slot;

  /// The profile's broadcast (1..4) on this board and slot, or null.
  final int? broadcast;

  /// The input channel feeding the slot (TDM slot 0..3 or I2S channel 0..1); null = not fed.
  final int? source;

  /// `no_clock`, `locking`, `locked`.
  final String input;

  /// `not_fed`, `no_input`, `silent`, `clipping`, `ok`.
  final String state;
  final double? rmsDbfs;
  final double? peakDbfs;
  final int clips;

  bool get ok => state == 'ok';

  static HubTxHealth fromJson(Object? m, int i) => HubTxHealth(
        slot: _pick<int>(m, 'slot') ?? i,
        broadcast: _pick<int>(m, 'broadcast'),
        source: _pick<int>(m, 'source'),
        input: _str(m, 'input'),
        state: _str(m, 'state', 'ok'),
        rmsDbfs: _num(m, 'rms_dbfs'),
        peakDbfs: _num(m, 'peak_dbfs'),
        clips: _int(m, 'clips'),
      );
}

class HubSlot {
  const HubSlot(this.state, this.sent, this.late);

  final String state;
  final int sent;
  final int late;
}

/// One S31 (`status.transmitters[]`).
class HubTransmitter {
  const HubTransmitter({
    required this.board,
    required this.state,
    required this.linkUp,
    this.versionMismatch = false,
    this.linkDowns = 0,
    this.retransmits = 0,
    this.rejected = 0,
    this.fw,
    this.role,
    this.chip,
    this.btAddr,
    this.hasStatus = false,
    this.ageMs = 0,
    this.input = '',
    this.ringMs,
    this.driftPpm,
    this.slips = 0,
    this.inserts = 0,
    this.resets = 0,
    this.cpuEncPct,
    this.cpuOtherPct,
    this.heapFree,
    this.txPowerDbm,
    this.slots = const [],
    this.lastEvent = '',
    this.health = const [],
  });

  /// 0.46.0 (P12q, contract/hub-api-chain): what this S31 receives per broadcast slot (`status.health[]`); [] from
  /// an older S31 or hub.
  final List<HubTxHealth> health;

  /// A or B (S31 #1, #2).
  final String board;

  /// offline, handshake, configuring, ready
  final String state;
  final bool linkUp;
  final bool versionMismatch;
  final int linkDowns;
  final int retransmits;
  final int rejected;

  /// From its HELLO (null before the handshake).
  final String? fw;
  final String? role;
  final String? chip;
  final String? btAddr;

  /// Its last STATUS (false: none yet).
  final bool hasStatus;
  final int ageMs;
  final String input;
  final double? ringMs;
  final double? driftPpm;
  final int slips;
  final int inserts;
  final int resets;
  final int? cpuEncPct;
  final int? cpuOtherPct;
  final int? heapFree;
  final int? txPowerDbm;
  final List<HubSlot> slots;
  final String lastEvent;

  int get number => board == 'B' ? 2 : 1;

  static HubTransmitter fromJson(Object? t) {
    final info = t is Map ? t['info'] : null;
    final st = t is Map ? t['status'] : null;
    return HubTransmitter(
      board: _str(t, 'board', '?'),
      state: _str(t, 'state', 'offline'),
      linkUp: _bool(t, 'link_up'),
      versionMismatch: _bool(t, 'version_mismatch'),
      linkDowns: _int(t, 'link_downs'),
      retransmits: _int(t, 'retransmits'),
      rejected: _int(t, 'rejected'),
      fw: _pick<String>(info, 'fw'),
      role: _pick<String>(info, 'role'),
      chip: _pick<String>(info, 'chip'),
      btAddr: _pick<String>(info, 'bt_addr'),
      hasStatus: st is Map,
      ageMs: _int(st, 'age_ms'),
      input: _str(st, 'input'),
      ringMs: _num(st, 'ring_ms'),
      driftPpm: _num(st, 'drift_ppm'),
      slips: _int(st, 'slips'),
      inserts: _int(st, 'inserts'),
      resets: _int(st, 'resets'),
      cpuEncPct: _pick<int>(st, 'cpu_enc_pct'),
      cpuOtherPct: _pick<int>(st, 'cpu_other_pct'),
      heapFree: _pick<int>(st, 'heap_free'),
      txPowerDbm: _pick<int>(st, 'tx_power_dbm'),
      slots: [for (final s in _list(st, 'slots')) HubSlot(_str(s, 'state', 'off'), _int(s, 'sent'), _int(s, 'late'))],
      lastEvent: _str(t, 'last_event'),
      health: [for (final (i, x) in _list(st, 'health').indexed) HubTxHealth.fromJson(x, i)],
    );
  }
}

/// P11v (ADR-0023, control-api.md "Each phone stream's source and health"): where a phone stream's
/// frames come from now and how they arrive. A hub without the addition writes neither: [known] false.
class HubStreamSource {
  const HubStreamSource({this.source = StreamSource.hub, this.health = StreamHealth.ok, this.known = false});

  final StreamSource source;
  final StreamHealth health;

  /// The hub wrote `source` (a hub with the laptop input's addition).
  final bool known;

  /// Quiet: it should come from the laptop and nothing usable came.
  bool get quiet => source == StreamSource.none;

  /// 0.46.2 (P12s): the name the hub writes (`encoder` for the encoder card, as for `hub` and `laptop`), or its number
  /// (0..4).
  static HubStreamSource fromJson(Object? s) => s is Map && (s['source'] is String || s['source'] is int)
      ? HubStreamSource(
          source: s['source'] is int ? StreamSource.ofStatus(s['source'] as int) : StreamSource.named(s['source'] as String),
          health: StreamHealth.named(_pick<String>(s, 'health')),
          known: true)
      : const HubStreamSource();
}

/// `status.multicast.laptop` (P11v): the laptop's input as the hub sees it.
class HubLaptop {
  const HubLaptop(
      {this.on = false,
      this.present = false,
      this.placed = false,
      this.hubEncodeMax = 0,
      this.capacity = 0,
      this.hubOverload = false,
      this.handoffs = 0,
      this.quietStreams = const []});

  final bool on;
  final bool present;
  final bool placed;
  final int hubEncodeMax;
  final int capacity;
  final bool hubOverload;
  final int handoffs;
  final List<int> quietStreams;

  static HubLaptop? fromJson(Object? m) => m is Map
      ? HubLaptop(
          on: _bool(m, 'on'),
          present: _bool(m, 'present'),
          placed: _bool(m, 'placed'),
          hubEncodeMax: _int(m, 'hub_encode_max'),
          capacity: _int(m, 'capacity'),
          hubOverload: _bool(m, 'hub_overload'),
          handoffs: _int(m, 'handoffs'),
          quietStreams: [for (final x in _list(m, 'quiet_streams')) if (x is int) x],
        )
      : null;
}

/// `status.plan` (P11v, ADR-0025): the phone streams in one line, the same words on every screen.
class HubPlan {
  const HubPlan(
      {this.streams = 0,
      this.planned = 0,
      this.hubEncoded = 0,
      this.laptopEncoded = 0,
      this.quiet = 0,
      this.bitrateKbps = 0,
      this.reason = '',
      this.laptop = 'off',
      this.text = '',
      this.cardEncoded = 0,
      this.cardKbps = 0,
      this.airRateMbps = 0,
      this.airPermille = 0,
      this.airOver = false,
      this.airSinceMs = 0});

  final int streams;
  final int planned;
  final int hubEncoded;
  final int laptopEncoded;
  final int quiet;
  final int bitrateKbps;

  /// cpu, airtime, forced, build
  final String reason;

  /// off, waiting, unmapped, ok
  final String laptop;

  /// "6 phone streams - 96 kbit/s (by stream count); 4 by the hub, 2 by the laptop."
  final String text;

  /// 0.46.3 (P12t, contract/hub-api-encoder-plan): of [streams], the encoder card's (source `encoder`), the bitrate
  /// asked of the card (0 = not reported) and the access points' multicast rate the airtime guard estimates at
  /// (0 = not reported); 0 from a hub without the addition.
  final int cardEncoded;
  final int cardKbps;
  final int airRateMbps;

  /// 0.46.3 (P12t, contract/hub-api-encoder-plan "The airtime guard in the plan", 2026-10-26): the plan's multicast
  /// airtime after the guard (per mille of the channel, 0 = not reported), the guard has nothing left to lower (OVER:
  /// nothing is dropped, the streams keep going) and the hub's uptime when that last changed (0 = not reported).
  final int airPermille;
  final bool airOver;
  final int airSinceMs;

  static HubPlan? fromJson(Object? m) => m is Map
      ? HubPlan(
          streams: _int(m, 'streams'),
          planned: _int(m, 'planned'),
          hubEncoded: _int(m, 'hub_encoded'),
          laptopEncoded: _int(m, 'laptop_encoded'),
          quiet: _int(m, 'quiet'),
          bitrateKbps: _int(m, 'bitrate_kbps'),
          reason: _str(m, 'reason'),
          laptop: _str(m, 'laptop', 'off'),
          text: _str(m, 'text'),
          cardEncoded: _int(m, 'card_encoded'),
          cardKbps: _int(m, 'card_kbps'),
          airRateMbps: _int(m, 'air_rate_mbps'),
          airPermille: _int(m, 'air_permille'),
          airOver: _bool(m, 'air_over'),
          airSinceMs: _int(m, 'air_since_ms'),
        )
      : null;
}

/// 0.46.3 (P12t): the most phone streams the encoder card carries (the 4 broadcasts' phone copies and `[phone.1..12]`).
const cardStreamsMost = 16;

/// 0.46.3 (P12t, contract/hub-api-encoder-plan, ADR-0035): `status.multicast.encoder`, the encoder card (the second
/// P4) as the hub sees it; written only by a hub with `info.features.encoder_card`.
class HubEncoderCard {
  const HubEncoderCard({this.state = 'absent', this.channels = 0, this.streams = 0, this.kbps = 0, this.loadPermille = 0, this.losses = 0});

  /// absent, identifying, up (adopted: it encodes every stream it has a feed for), lost
  final String state;

  /// The streams the card gets sound for: 16 or 8; 0 while absent.
  final int channels;

  /// Phone streams sent from the card now.
  final int streams;

  /// The Opus bitrate asked of the card; 0 = none.
  final int kbps;

  /// The card's CPU load of the last second (1000 = full); 0 while not up.
  final int loadPermille;

  /// Times the card went since the hub started.
  final int losses;

  bool get up => state == 'up';
  bool get lost => state == 'lost';

  static HubEncoderCard? fromJson(Object? m) => m is Map
      ? HubEncoderCard(
          state: _str(m, 'state', 'absent'),
          channels: _int(m, 'channels'),
          streams: _int(m, 'streams'),
          kbps: _int(m, 'kbps'),
          loadPermille: _int(m, 'load_permille'),
          losses: _int(m, 'losses'),
        )
      : null;
}

/// `info.laptop_input` (P11v): does this hub take laptop-encoded frames now, on which port, K.
class HubLaptopInput {
  const HubLaptopInput({this.accepts = false, this.port = 0, this.hubEncodeMax = 0});

  final bool accepts;
  final int port;
  final int hubEncodeMax;

  static HubLaptopInput? fromJson(Object? m) =>
      m is Map ? HubLaptopInput(accepts: _bool(m, 'accepts'), port: _int(m, 'port'), hubEncodeMax: _int(m, 'hub_encode_max')) : null;
}

/// The phone streams (`status.multicast`).
class HubMulticast {
  const HubMulticast(
      {this.enabled = false,
      this.ethUp = false,
      this.ip,
      this.running = false,
      this.droppedBlocks = 0,
      this.streams = const [],
      this.phoneStreams = const [],
      this.streamSources = const [],
      this.phoneSources = const [],
      this.laptop,
      this.streamSounds = const [],
      this.phoneSounds = const [],
      this.tapOverruns,
      this.lateBlocks,
      this.encoderCard,
      this.streamChannels = const [],
      this.phoneChannels = const []});

  /// 0.51.1 (P17b, control-api.md "What each path carries now"): `channels` of each stream, the channels of its Opus
  /// packets now (1 or 2; null from a hub without the field).
  final List<int?> streamChannels;
  final List<int?> phoneChannels;

  /// Stream [s] (1..4 a broadcast's, 5.. a phone-only one): the channels it sends now, or null when the hub does not say.
  int? channelsOf(int s) {
    final l = s <= 4 ? streamChannels : phoneChannels;
    final i = s <= 4 ? s - 1 : s - 5;
    return i >= 0 && i < l.length ? l[i] : null;
  }

  /// 0.46.3 (P12t): `status.multicast.encoder`, null from a hub without the encoder card's code.
  final HubEncoderCard? encoderCard;

  /// 0.40.0 (P12g, ADR-0028): each stream's `sound` (off, active, shared, asleep, not_sent) and the stream whose
  /// encode it sends (`shared_with`, 0 = none); empty lists from a hub without the load addition.
  final List<HubStreamSound> streamSounds;
  final List<HubStreamSound> phoneSounds;

  /// 0.40.0 (P12g): the sender's own counters (`tap_overruns`, `late_blocks`), null from an older hub.
  final int? tapOverruns;
  final int? lateBlocks;

  /// Stream [s]'s sound (1..4 a broadcast's, 5.. a phone-only one), or null when the hub does not say.
  HubStreamSound? soundOf(int s) {
    final l = s <= 4 ? streamSounds : phoneSounds;
    final i = s <= 4 ? s - 1 : s - 5;
    return i >= 0 && i < l.length && l[i].known ? l[i] : null;
  }

  /// The streams the governor shed (`sound` `not_sent`), by stream number.
  List<int> get notSent => [
        for (var i = 0; i < streamSounds.length; i++)
          if (streamSounds[i].sound == 'not_sent') i + 1,
        for (var i = 0; i < phoneSounds.length; i++)
          if (phoneSounds[i].sound == 'not_sent') i + 5,
      ];

  /// P11v: each broadcast's stream (1..4) and each phone-only stream (5..): source and health.
  final List<HubStreamSource> streamSources;
  final List<HubStreamSource> phoneSources;

  /// P11v: `status.multicast.laptop`, null from a hub without it.
  final HubLaptop? laptop;

  /// 0.46.2 (P12s): how many phone streams come from the encoder card now (source `encoder`).
  int get encoderStreams => [...streamSources, ...phoneSources].where((s) => s.known && s.source == StreamSource.encoder).length;

  /// 0.46.2 (P12s): how many streams the hub sends from any source (all but `off`); 0 from a hub that does not say.
  int get sourcedStreams => [...streamSources, ...phoneSources].where((s) => s.known && s.source != StreamSource.off).length;

  /// Stream [s] (1..4 a broadcast's, 5.. a phone-only one): its source, or null when unknown.
  HubStreamSource? sourceOf(int s) {
    final l = s <= 4 ? streamSources : phoneSources;
    final i = s <= 4 ? s - 1 : s - 5;
    return i >= 0 && i < l.length && l[i].known ? l[i] : null;
  }

  final bool enabled;
  final bool ethUp;
  final String? ip;
  final bool running;
  final int droppedBlocks;

  /// Per broadcast: (enabled, packets, errors).
  final List<({bool enabled, int packets, int errors})> streams;

  /// Per phone-only stream, the same (empty from a hub without them).
  final List<({bool enabled, int packets, int errors})> phoneStreams;

  static HubMulticast? fromJson(Object? m) => m is Map
      ? HubMulticast(
          enabled: _bool(m, 'enabled'),
          ethUp: _bool(m, 'eth_up'),
          ip: _pick<String>(m, 'ip'),
          running: _bool(m, 'running'),
          droppedBlocks: _int(m, 'dropped_blocks'),
          streams: [for (final s in _list(m, 'streams')) (enabled: _bool(s, 'enabled'), packets: _int(s, 'packets'), errors: _int(s, 'errors'))],
          phoneStreams: [
            for (final s in _list(m, 'phone_streams')) (enabled: _bool(s, 'enabled'), packets: _int(s, 'packets'), errors: _int(s, 'errors')),
          ],
          streamSources: [for (final s in _list(m, 'streams')) HubStreamSource.fromJson(s)],
          phoneSources: [for (final s in _list(m, 'phone_streams')) HubStreamSource.fromJson(s)],
          laptop: HubLaptop.fromJson(m['laptop']),
          streamSounds: [for (final s in _list(m, 'streams')) HubStreamSound.fromJson(s)],
          phoneSounds: [for (final s in _list(m, 'phone_streams')) HubStreamSound.fromJson(s)],
          tapOverruns: _pick<int>(m, 'tap_overruns'),
          lateBlocks: _pick<int>(m, 'late_blocks'),
          encoderCard: HubEncoderCard.fromJson(m['encoder']),
          streamChannels: [for (final s in _list(m, 'streams')) _pick<int>(s, 'channels')],
          phoneChannels: [for (final s in _list(m, 'phone_streams')) _pick<int>(s, 'channels')],
        )
      : null;
}

/// 0.40.0 (P12g, ADR-0028, control-api.md "The kit's load and each stream's sound"): a stream's `sound`
/// (`off`, `active`, `shared`, `asleep`, `not_sent`) and `shared_with` (the stream whose encode it sends).
class HubStreamSound {
  const HubStreamSound({this.sound = '', this.sharedWith = 0});

  final String sound;
  final int sharedWith;

  bool get known => sound.isNotEmpty;

  static HubStreamSound fromJson(Object? s) =>
      s is Map && s['sound'] is String ? HubStreamSound(sound: s['sound'] as String, sharedWith: _int(s, 'shared_with')) : const HubStreamSound();
}

/// 0.40.0 (P12g, ADR-0028 points 4-7): `status.load`, the kit's load and what the hub saves.
class HubLoad {
  const HubLoad({
    this.cyclePct = 0,
    this.marginPct = 70,
    this.streamsWithSound = 0,
    this.shared = 0,
    this.asleep = 0,
    this.notSent = 0,
    this.lost = 0,
    this.short = false,
    this.saving = false,
    this.text = '',
  });

  final int cyclePct;
  final int marginPct;
  final int streamsWithSound;
  final int shared;
  final int asleep;
  final int notSent;
  final int lost;

  /// The last second was above the margin (the governor pulls a lever).
  final bool short;
  final bool saving;

  /// "Kit load 35 %: 2 streams with sound, 1 shared, 1 asleep; 0 lost."
  final String text;

  Map<String, Object?> toArgs() => {
        'cycle_pct': cyclePct,
        'margin_pct': marginPct,
        'streams_with_sound': streamsWithSound,
        'shared': shared,
        'asleep': asleep,
        'not_sent': notSent,
        'lost': lost,
        'short': short,
      };

  static HubLoad? fromJson(Object? m) => m is Map
      ? HubLoad(
          cyclePct: _int(m, 'cycle_pct'),
          marginPct: _int(m, 'margin_pct', 70),
          streamsWithSound: _int(m, 'streams_with_sound'),
          shared: _int(m, 'shared'),
          asleep: _int(m, 'asleep'),
          notSent: _int(m, 'not_sent'),
          lost: _int(m, 'lost'),
          short: _bool(m, 'short'),
          saving: _bool(m, 'saving'),
          text: _str(m, 'text'),
        )
      : null;
}

/// 0.40.0 (P12g, ADR-0028 point 2, control-api.md "The audio task's health"): `status.audio.stall`.
class HubStall {
  const HubStall({
    this.blockMaxUs = 0,
    this.cause = 'none',
    this.tap = 'none',
    this.blocksPerS = 200,
    this.loadPct = 0,
    this.behindS = 0,
    this.nowBlockUs = 0,
    this.nowCause = 'none',
    this.text = '',
    this.lateBlocks = 0,
    this.alarm,
  });

  /// Real time is 200 blocks a second; below this the task was slow (0: nothing measured yet).
  static const behindBelow = 199;

  final int blockMaxUs;
  final String cause;
  final String tap;
  final int blocksPerS;
  final int loadPct;
  final int behindS;
  final int nowBlockUs;
  final String nowCause;

  /// "Audio: BEHIND real time (147 blocks a second): every output breaks up; cause taps: stream.", since 2026-11-05
  /// also the note "Audio: slow for a moment (198 blocks a second); the output buffers covered it; cause router."
  final String text;

  /// 0.53.2: blocks over 10 ms since start (the DMA cushion: the buses may have played silence).
  final int lateBlocks;

  /// 0.53.2 (control-api.md "When the line is an alarm", 2026-11-05): `status.audio.stall.alarm`, true only while the
  /// hub is really behind real time; null from a hub without the field.
  final bool? alarm;

  /// 1..198 blocks in the last second: the task was slow (whether anyone heard it is [behind]).
  bool get slow => blocksPerS > 0 && blocksPerS < behindBelow;

  /// The alarm "every output breaks up": the hub's `alarm`; a hub without it (before 2026-11-05) only while it has
  /// counted seconds behind (`behind_s`): its one slow second the output buffers covered (our all-channel test
  /// of 2026-11-05: 198 blocks, `behind_s` 0) is [dip].
  bool get behind => slow && (alarm ?? behindS > 0);

  /// 0.53.2: slow for a moment, covered by the output buffers: a calm note, not the alarm.
  bool get dip => slow && !behind;

  /// The cause as the hub names it ("taps: stream" for a tap, else the part).
  String get causeWords => cause == 'taps' && tap != 'none' ? 'taps: $tap' : cause;

  /// The cause of the BEHIND line and the note as hub_api_stall_text() names it: the last 10 s's, else the slowest
  /// block's.
  String get recentCauseWords => nowBlockUs != 0 ? (nowCause == 'taps' && cause == 'taps' && tap != 'none' ? 'taps: $tap' : nowCause) : causeWords;

  Map<String, Object?> toArgs() => {
        'blocks_per_s': blocksPerS,
        'cause': cause,
        'tap': tap,
        'block_max_us': blockMaxUs,
        'load_pct': loadPct,
        'behind_s': behindS,
      };

  static HubStall? fromJson(Object? m) {
    final s = m is Map ? m['stall'] : null;
    if (s is! Map) return null;
    final now = s['now'];
    return HubStall(
      blockMaxUs: _int(s, 'block_max_us'),
      cause: _str(s, 'cause', 'none'),
      tap: _str(s, 'tap', 'none'),
      blocksPerS: _int(s, 'blocks_per_s', 200),
      loadPct: _int(s, 'load_pct'),
      behindS: _int(s, 'behind_s'),
      nowBlockUs: _int(now, 'block_us'),
      nowCause: _str(now, 'cause', 'none'),
      text: _str(s, 'text'),
      lateBlocks: _int(s, 'late_blocks'),
      alarm: s['alarm'] is bool ? s['alarm'] as bool : null,
    );
  }
}

/// The phones listening with a direct copy (`status.direct`, ADR-0014).
class HubDirect {
  const HubDirect({
    this.on = false,
    this.port = 0,
    this.copies = 0,
    this.peak = 0,
    this.cap = 0,
    this.full = false,
    this.perBroadcast = const [],
    this.perPhoneStream = const [],
    this.accepted = 0,
    this.refused = 0,
    this.refusedFull = 0,
    this.expired = 0,
    this.sendErrors = 0,
  });

  final bool on;
  final int port;
  final int copies;
  final int peak;
  final int cap;
  final bool full;

  /// Four numbers in profile order (per language).
  final List<int> perBroadcast;

  /// Four numbers, one per phone-only stream (ADR-0019; empty from a hub without them).
  final List<int> perPhoneStream;
  final int accepted;
  final int refused;
  final int refusedFull;
  final int expired;
  final int sendErrors;

  int phonesOf(int i) => i < perBroadcast.length ? perBroadcast[i] : 0;

  /// The phones on phone-only stream [i] (0-based), or null when the hub does not say.
  int? phonesOfPhoneStream(int i) => i < perPhoneStream.length ? perPhoneStream[i] : null;

  static HubDirect? fromJson(Object? d) => d is Map
      ? HubDirect(
          on: _bool(d, 'on'),
          port: _int(d, 'port'),
          copies: _int(d, 'copies'),
          peak: _int(d, 'peak'),
          cap: _int(d, 'cap'),
          full: _bool(d, 'full'),
          perBroadcast: [for (final n in _list(d, 'per_broadcast')) if (n is int) n],
          perPhoneStream: [for (final n in _list(d, 'per_phone_stream')) if (n is int) n],
          accepted: _int(d, 'accepted'),
          refused: _int(d, 'refused'),
          refusedFull: _int(d, 'refused_full'),
          expired: _int(d, 'expired'),
          sendErrors: _int(d, 'send_errors'),
        )
      : null;
}

/// The hub's speaker (`status.monitor`, else the older `tools` fields).
class HubMonitor {
  const HubMonitor({this.ready = true, this.channel = -1, this.broadcast = 0, this.noSource = false, this.volume});

  final bool ready;

  /// A raw USB channel (-1 = none) or a broadcast as it is sent (1..4, 0 = none).
  final int channel;
  final int broadcast;
  final bool noSource;

  /// 0..100; null from a hub without `status.monitor`.
  final int? volume;

  bool get off => broadcast <= 0 && channel < 0;

  static HubMonitor fromJson(Object? m, Object? tools) => m is Map
      ? HubMonitor(
          ready: _bool(m, 'ready', true),
          channel: _int(m, 'channel', -1),
          broadcast: _int(m, 'broadcast'),
          noSource: _bool(m, 'no_source'),
          volume: _pick<int>(m, 'volume'),
        )
      : HubMonitor(channel: _int(tools, 'monitor_channel', -1), broadcast: _int(tools, 'monitor_broadcast'));
}

/// A push of the profile to the S31s (`status.apply`).
class HubApply {
  const HubApply({required this.id, required this.what, required this.startedMs, required this.finishedMs, required this.boards});

  final int id;
  final String what;
  final int startedMs;

  /// 0 while it runs.
  final int finishedMs;

  /// (board, state): waiting, sending, done, rejected
  final List<({String board, String state})> boards;

  bool get finished => finishedMs > 0;

  /// Shown while it runs and for 8 s after (app.js `ApplyBar`).
  bool shownAt(int uptimeMs) => !finished || uptimeMs - finishedMs <= 8000;

  static HubApply? fromJson(Object? a) => a is Map && a['id'] is int
      ? HubApply(
          id: a['id'] as int,
          what: _str(a, 'what'),
          startedMs: _int(a, 'started_ms'),
          finishedMs: _int(a, 'finished_ms'),
          boards: [for (final b in _list(a, 'boards')) (board: _str(b, 'board', '?'), state: _str(b, 'state'))],
        )
      : null;
}

/// What a hub of this build can do (`info.features`), with op-app's rules for an older hub that does
/// not name a feature: the speaker, the library and the log count as there unless the hub says
/// `false`; listening to a broadcast as it is sent only when the hub says `true`.
class HubFeatures {
  const HubFeatures({
    this.monitorOut = true,
    this.monitorBroadcast = false,
    this.multicast = true,
    this.routingCheck = true,
    this.events = true,
    this.profiles = true,
    this.log = true,
    this.showPlan = false,
    this.encoderCard = false,
  });

  final bool monitorOut;
  final bool monitorBroadcast;
  final bool multicast;
  final bool routingCheck;
  final bool events;
  final bool profiles;
  final bool log;

  /// The hub takes the film's audio plan in show mode (`features.show_plan`, ADR-0025; control-api.md
  /// "The plan rule in show mode"): phone-only streams on or off and `[multicast] hub_encode_max` /
  /// `quality` between films with the names. Only when the hub says `true`; an older hub refuses such
  /// an apply (rule names_only).
  final bool showPlan;

  /// 0.46.3 (P12t, contract/hub-api-encoder-plan): this firmware has the encoder card's code
  /// (`features.encoder_card`); whether a card is there is `status.multicast.encoder.state`.
  final bool encoderCard;

  static HubFeatures fromJson(Object? f) => HubFeatures(
        monitorOut: _pick<bool>(f, 'monitor_out') != false,
        monitorBroadcast: _pick<bool>(f, 'monitor_broadcast') == true,
        multicast: _pick<bool>(f, 'multicast') != false,
        routingCheck: _pick<bool>(f, 'routing_check') != false,
        events: _pick<bool>(f, 'events') != false,
        profiles: _pick<bool>(f, 'profiles') != false,
        log: _pick<bool>(f, 'log') != false,
        showPlan: _pick<bool>(f, 'show_plan') == true,
        encoderCard: _pick<bool>(f, 'encoder_card') == true,
      );
}

/// One read-only kit setting from `control.ini` (`info.venue`, `info.direct`, `info.lan_open`), with
/// where it came from (view.js `kitSettings`): [source] `control.ini`, `default`, `invalid`, or
/// `build` (the lan_open row: a property of the build, ADR-0013).
class KitSettingRow {
  const KitSettingRow({required this.key, required this.value, required this.source, this.line = 0, this.notSentNow});

  /// venue.wifi_name, venue.name, venue.url, direct.on, direct.max_copies, direct.frames, lan_open
  final String key;

  /// The value as the hub reports it (`on`/`off` for booleans; lan_open: `open`, `pin`, `read_only`).
  final String value;
  final String source;
  final int line;

  /// direct.on only: the setting and `status.direct.on` differ: true = not sent now, false = sent
  /// now although the setting is off; null = they agree.
  final bool? notSentNow;

  bool get refused => source == 'invalid';
}

/// The live profile in one line (`status.profile`, `profile_source`, `status.presentation`).
class HubProfileLine {
  const HubProfileLine({
    required this.name,
    required this.source,
    this.extraDelayMs = 0,
    this.presentationMs,
    this.appliedMs,
    this.announcedMs,
    this.inputChannels,
    this.uiLang,
    this.hubEncodeMax,
    this.qualityKbps,
    this.lineOut,
  });

  /// 0.53.1 (P21): `status.profile.line_out`, the live profile's `[line_out]` as this card plays it (the hall row reads
  /// back what it wrote); null from a hub that does not write it (an older one, api_sim without `--hall`).
  final LineOut? lineOut;

  final String name;
  final String source;
  final int extraDelayMs;

  /// The live profile's T (`profile.presentation_ms`), what the hub applies now and what it
  /// announces to the phones (`status.presentation`); null when the hub does not report it.
  final int? presentationMs;
  final int? appliedMs;
  final int? announcedMs;
  final int? inputChannels;

  /// The film plan's keys (2026-10-06, `status.profile.ui_lang`, `status.profile.multicast.hub_encode_max`
  /// and `.quality`); null when the hub does not report them. [uiLang] '' = the touchscreen's built-in
  /// language; [hubEncodeMax] 0 = the hub's build default; [qualityKbps] 0 = auto, else 64, 96 or 128.
  final String? uiLang;
  final int? hubEncodeMax;
  final int? qualityKbps;

  /// T as op-app shows it: the profile's, else the applied one; null = the hub reports neither.
  int? get t => presentationMs ?? appliedMs;

  /// The hub holds another T than the profile's (view.js `presentationInfo`).
  bool get tDiffers => presentationMs != null && appliedMs != null && presentationMs != appliedMs;
}

/// The whole status, as the P9 panels show it.
class HubStatus {
  const HubStatus({
    required this.uptimeMs,
    required this.state,
    required this.onAir,
    required this.usb,
    required this.broadcasts,
    required this.transmitters,
    required this.features,
    required this.monitor,
    required this.profile,
    this.simulated = false,
    this.routingCheckRunning = false,
    this.routingCheckWindows = 0,
    this.routingTest = false,
    this.multicast,
    this.direct,
    this.apply,
    this.microsdMounted,
    this.microsdReadOnly = false,
    this.usbChannelsInfo,
    this.settings = const [],
    this.scenario,
    this.scenarios = const {},
    this.profileJson,
    this.phoneStreams,
    this.plan,
    this.laptopInput,
    this.captionsInfo,
    this.stereoRoom = StereoRoom.none,
    this.captions,
    this.load,
    this.stall,
    this.auracastPath,
    this.chanMap,
    this.lineOut,
    this.lineOutLevel = false,
  });

  /// 0.52.0 (P18): `status.line_out`, null from a hub without it; `info.line_out.level`: the hub sets its level.
  final HubLineOut? lineOut;
  final bool lineOutLevel;

  /// 0.46.0 (P12q, contract/hub-api-chain): `status.presentation.auracast` and `status.chan_map`; null from a hub
  /// without them.
  final HubPath? auracastPath;
  final HubChanMap? chanMap;

  /// 0.40.0 (P12g, ADR-0028): `status.load` and `status.audio.stall`, null from a hub without them.
  final HubLoad? load;
  final HubStall? stall;

  /// 0.36.0 (P12c): `info.captions` and `status.captions` (ADR-0026), null from a hub without them.
  final HubCaptionsInfo? captionsInfo;
  final HubCaptions? captions;

  /// 0.51.0 (P17, ADR-0036): `info.stereo`, how many phone streams and broadcasts the firmware sends in stereo
  /// ([StereoRoom.none] from a hub without it: every version mono).
  final StereoRoom stereoRoom;

  /// 0.51.0 (P17): the hub's profile has the stereo keys (`status.profile`'s versions say `stereo`), and the roles
  /// (`role`, `original_lang`): only then does the player write them.
  bool get profileStereoKeys => _versionKey('stereo');
  bool get profileRoleKeys => _versionKey('role') || profileJson?.containsKey('original_lang') == true;

  bool _versionKey(String key) {
    final p = profileJson;
    if (p == null) return false;
    for (final list in [p['broadcasts'], p['phone_streams']]) {
      if (list is List && list.any((b) => b is Map && b.containsKey(key))) return true;
    }
    return false;
  }

  /// 0.51.1 (P17b, ADR-0036 rule 3): the versions planned in stereo that go out in mono now: sending sound with
  /// `channels` 1 (the hub's own encoders, no card, beyond the encoder's room). A stream that sends nothing now (off,
  /// asleep, not sent) reads 1 too and is no finding; neither is a hub without the field.
  List<String> get stereoSentMono {
    final mc = multicast;
    if (mc == null) return const [];
    bool mono(int stream) => mc.channelsOf(stream) == 1 && (mc.soundOf(stream) == null || mc.soundOf(stream)!.sound == 'active');
    return [
      for (final b in broadcasts)
        if (b.enabled && b.stereo && mono(b.index)) b.name,
      for (final p in phoneStreams ?? const <HubPhoneStream>[])
        if (p.enabled && p.stereo && p.air == 'on_air' && mono(p.stream)) p.name,
    ];
  }

  /// P11v: `status.plan` (ADR-0025), null from a hub without it.
  final HubPlan? plan;

  /// P11v: `info.laptop_input` (ADR-0023), null from a hub without it.
  final HubLaptopInput? laptopInput;

  /// `status.phone_streams` (ADR-0019): one per possible phone-only stream (4, or 12 since 2026-10-06), only while the live profile has
  /// one in use; null = none, or a hub (or transport) that does not know them.
  final List<HubPhoneStream>? phoneStreams;

  /// The phone-only streams in use (enabled, or named).
  List<HubPhoneStream> get phoneStreamsInUse => [for (final p in phoneStreams ?? const <HubPhoneStream>[]) if (p.inUse) p];

  /// `status.profile` as the hub wrote it (without broadcast codes): "Edit a copy of the live
  /// profile" on a hub without the library.
  final Map<String, Object?>? profileJson;

  final int uptimeMs;

  /// setup, on_air, show
  final String state;
  final bool onAir;
  final bool simulated;
  final HubUsb usb;
  final List<HubBroadcast> broadcasts;
  final List<HubTransmitter> transmitters;
  final HubFeatures features;
  final HubMonitor monitor;
  final HubProfileLine profile;
  final bool routingCheckRunning;
  final int routingCheckWindows;
  final bool routingTest;
  final HubMulticast? multicast;
  final HubDirect? direct;
  final HubApply? apply;
  final bool? microsdMounted;
  final bool microsdReadOnly;

  /// `info.usb_channels`: the card of this boot (a new profile is for it).
  final int? usbChannelsInfo;

  /// The kit settings (Kit tools, read-only); empty from a hub that reports none.
  final List<KitSettingRow> settings;

  /// api_sim only (`info.simulated`): the scenario now and the ones it offers (name -> words).
  final String? scenario;
  final Map<String, String> scenarios;

  bool get showMode => state == 'show';

  /// 0.46.3 (P12t, the decision of 2026-10-25, control-api.md "What an app may plan with"): the encoder card
  /// carries the phone streams, so a film may plan up to [cardStreamsMost] of them and K (`hub_encode_max`) is not used:
  /// `features.encoder_card` true and the card `up` with 16 channels. Absent, identifying, lost or 8 wide: false.
  bool get encoderCardPlan {
    final e = multicast?.encoderCard;
    return features.encoderCard && e != null && e.up && e.channels >= cardStreamsMost;
  }

  /// The card's channel count for a new profile and the pickers.
  int get channels => usbChannelsInfo ?? usb.channels;

  /// The broadcasts that play USB channel [c] now (enabled ones).
  List<HubBroadcast> playersOf(int c) => [for (final b in broadcasts) if (b.enabled && b.route.plays(c)) b];

  /// Some enabled broadcast plays another route than its profile's (Back to the profile's routes).
  bool get anyLiveRoute => broadcasts.any((b) => b.enabled && b.routeLive);

  /// The number of open routing-check findings (the Routing panel's dot).
  int get openFindings => broadcasts.where((b) => b.enabled && b.openFinding != null).length;

  static HubStatus fromJson(Map<String, Object?> s, Map<String, Object?>? info) {
    final prof = s['profile'];
    final pres = s['presentation'];
    final tools = s['tools'];
    final rc = s['routing_check'];
    final sd = s['microsd'];
    final direct = HubDirect.fromJson(s['direct']);
    final bs = _list(s, 'broadcasts');
    final ps = s['phone_streams'];
    final sc = info?['scenarios'];
    return HubStatus(
      uptimeMs: _int(s, 'uptime_ms'),
      state: _str(s, 'state', 'setup'),
      onAir: _bool(s, 'on_air'),
      simulated: _bool(s, 'simulated'),
      usb: HubUsb.fromJson(s['usb']),
      broadcasts: [for (var i = 0; i < bs.length; i++) HubBroadcast.fromJson(bs[i], i)],
      phoneStreams: ps is List ? [for (var i = 0; i < ps.length; i++) HubPhoneStream.fromJson(ps[i], i)] : null,
      transmitters: [for (final t in _list(s, 'transmitters')) HubTransmitter.fromJson(t)],
      features: HubFeatures.fromJson(info?['features']),
      monitor: HubMonitor.fromJson(s['monitor'], tools),
      profile: HubProfileLine(
        name: _str(prof, 'name'),
        source: _str(s, 'profile_source'),
        extraDelayMs: _int(prof, 'extra_delay_ms'),
        presentationMs: _pick<int>(prof, 'presentation_ms'),
        appliedMs: _pick<int>(pres, 'presentation_ms'),
        announcedMs: _pick<int>(pres, 'announced_ms'),
        inputChannels: _pick<int>(prof, 'input_channels'),
        uiLang: _pick<String>(prof, 'ui_lang'),
        hubEncodeMax: _pick<int>(prof is Map ? prof['multicast'] : null, 'hub_encode_max'),
        qualityKbps: qualityFromName(_pick<Object>(prof is Map ? prof['multicast'] : null, 'quality')),
        lineOut: LineOut.fromStatus(prof is Map ? prof['line_out'] : null),
      ),
      routingCheckRunning: _bool(rc, 'running'),
      routingCheckWindows: _int(rc, 'windows'),
      routingTest: _bool(tools, 'routing_test'),
      multicast: HubMulticast.fromJson(s['multicast']),
      direct: direct,
      apply: HubApply.fromJson(s['apply']),
      microsdMounted: _pick<bool>(sd, 'mounted'),
      microsdReadOnly: _bool(sd, 'read_only'),
      usbChannelsInfo: _pick<int>(info, 'usb_channels'),
      settings: kitSettingRows(info, direct),
      scenario: _pick<String>(s, 'scenario'),
      profileJson: prof is Map<String, Object?> ? prof : null,
      scenarios: sc is Map ? {for (final e in sc.entries) if (e.key is String && e.value is String) e.key as String: e.value as String} : const {},
      plan: HubPlan.fromJson(s['plan']),
      laptopInput: HubLaptopInput.fromJson(info?['laptop_input']),
      captionsInfo: HubCaptionsInfo.fromJson(info?['captions']),
      stereoRoom: StereoRoom.fromInfo(info),
      captions: HubCaptions.fromJson(s['captions']),
      load: HubLoad.fromJson(s['load']),
      stall: HubStall.fromJson(s['audio']),
      auracastPath: HubPath.fromJson(pres is Map ? pres['auracast'] : null),
      chanMap: HubChanMap.fromJson(s['chan_map']),
      lineOut: HubLineOut.fromJson(s['line_out']),
      lineOutLevel: _bool(info?['line_out'], 'level'),
    );
  }
}

/// The kit's settings as the hub read them at start (view.js `kitSettings`): the venue details
/// (ADR-0012), direct copies (ADR-0014; with what runs now from [now]) and whether the Wi-Fi may
/// control the hub (ADR-0013). A hub that does not report a group gives no rows for it.
List<KitSettingRow> kitSettingRows(Map<String, Object?>? info, HubDirect? now) {
  final rows = <KitSettingRow>[];
  final v = info?['venue'];
  if (v is Map) {
    for (final k in const ['wifi_name', 'name', 'url']) {
      rows.add(KitSettingRow(key: 'venue.$k', value: _str(v, k), source: _str(v['source'], k, 'default'), line: _int(v['line'], k)));
    }
  }
  final d = info?['direct'];
  if (d is Map) {
    final on = _bool(d, 'on');
    rows.add(KitSettingRow(
      key: 'direct.on',
      value: on ? 'on' : 'off',
      source: _str(d['source'], 'on', 'default'),
      line: _int(d['line'], 'on'),
      notSentNow: now == null || now.on == on ? null : !now.on,
    ));
    rows.add(KitSettingRow(
        key: 'direct.max_copies', value: '${_int(d, 'max_copies')}', source: _str(d['source'], 'max_copies', 'default'), line: _int(d['line'], 'max_copies')));
    rows.add(KitSettingRow(
        key: 'direct.frames', value: '${_int(d, 'frames')}', source: _str(d['source'], 'frames', 'default'), line: _int(d['line'], 'frames')));
  }
  final lan = info?['lan_open'];
  if (lan is bool) {
    rows.add(KitSettingRow(key: 'lan_open', value: lan ? 'open' : (_bool(info, 'pin_set') ? 'pin' : 'read_only'), source: 'build'));
  }
  return rows;
}

/// The peak line under a meter, fed with `hold_dbfs` at every snapshot (view.js `createPeakHold`):
/// holds 1.5 s, then falls at 20 dB/s. The clip light is the hub's (`clipping`).
class PeakHold {
  static const holdMs = 1500;
  static const fallDbPerS = 20.0;

  double _hold = double.negativeInfinity;
  int _until = 0;
  int? _last;

  double update(int nowMs, double holdDb) {
    final dt = _last == null ? 0.0 : (nowMs - _last!) / 1000;
    _last = nowMs;
    if (holdDb >= _hold) {
      _hold = holdDb;
      _until = nowMs + holdMs;
    } else if (nowMs > _until) {
      _hold = math.max(holdDb, _hold - fallDbPerS * dt);
    }
    return _hold;
  }
}

/// The rate of a counter over a sliding window (view.js `createRate`): per [perMs] (60000 = per
/// minute), null until two samples span a fifth of the window, or after the counter went back.
class CounterRate {
  CounterRate(this.windowMs, this.perMs);

  final int windowMs;
  final int perMs;
  final _samples = <(int, int)>[];

  double? update(int nowMs, int value) {
    if (_samples.isEmpty || _samples.last.$1 != nowMs) {
      _samples.add((nowMs, value));
      while (_samples.length > 2 && nowMs - _samples[1].$1 >= windowMs) {
        _samples.removeAt(0);
      }
    }
    final (t0, v0) = _samples.first;
    if (nowMs - t0 < windowMs / 5 || value < v0) return null;
    return (value - v0) / (nowMs - t0) * perMs;
  }
}

/// The history the panels keep between snapshots (op-app's `createDeriver`): each broadcast's and
/// each USB input's peak hold, each transmitter's slips and inserts per minute, each phone stream's
/// packets per second. Fed once per snapshot, by the hub's own clock (`uptime_ms`).
class HubDerived {
  final _bc = List.generate(4, (_) => PeakHold());
  final _in = List.generate(16, (_) => PeakHold()); // up to the 16-channel card (ADR-0020)
  final _slips = List.generate(2, (_) => CounterRate(60000, 60000));
  final _inserts = List.generate(2, (_) => CounterRate(60000, 60000));
  final _pkts = List.generate(4, (_) => CounterRate(2000, 1000));
  int? _uptime;

  /// The broadcasts' and inputs' hold lines (dBFS), the transmitters' (slips, inserts) per minute,
  /// the streams' packets per second.
  List<double> holds = const [];
  List<double> inputHolds = const [];
  List<({double? slips, double? inserts})> txRates = const [];
  List<double?> packetRates = const [];

  void update(HubStatus s) {
    // A restarted hub counts from 0 again: start the history over.
    if (_uptime != null && s.uptimeMs < _uptime!) {
      for (final l in [_bc, _in]) {
        for (var i = 0; i < l.length; i++) {
          l[i] = PeakHold();
        }
      }
      for (var i = 0; i < 2; i++) {
        _slips[i] = CounterRate(60000, 60000);
        _inserts[i] = CounterRate(60000, 60000);
      }
      for (var i = 0; i < 4; i++) {
        _pkts[i] = CounterRate(2000, 1000);
      }
    }
    _uptime = s.uptimeMs;
    final t = s.uptimeMs;
    holds = [
      for (final (i, b) in s.broadcasts.indexed) i < _bc.length ? _bc[i].update(t, b.meter.holdDbfs ?? -120) : (b.meter.holdDbfs ?? -120),
    ];
    inputHolds = [
      for (final (i, m) in s.usb.inputs.indexed) i < _in.length ? _in[i].update(t, m.holdDbfs ?? -120) : (m.holdDbfs ?? -120),
    ];
    txRates = [
      for (final (i, x) in s.transmitters.indexed)
        i < 2 && x.hasStatus ? (slips: _slips[i].update(t, x.slips), inserts: _inserts[i].update(t, x.inserts)) : (slips: null, inserts: null),
    ];
    final streams = s.multicast?.streams ?? const [];
    packetRates = [for (final (i, x) in streams.indexed) i < 4 ? _pkts[i].update(t, x.packets) : null];
  }
}
