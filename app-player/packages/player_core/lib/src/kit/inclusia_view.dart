// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.47.0 (P13, our Inclusia panel redesign of 2026-10-26, spec a local folder):
/// what the Inclusia panel shows, from the hub's status alone (no request of its own, never a recomputed source):
/// - 0.52.0 (P18, our card of 2026-11-01): one row per VERSION (was: per USB channel), as the hub's new screen:
///   the source (USB n, or the pair USB n+n+1), the language the audience sees, its role, Stereo or Mono, the level(s),
///   and where the sound goes: the Auracast broadcasts (board and slot, on air or no link), the phone streams (on air,
///   waiting or stopped after an encoder-card loss, quiet; the phones on each from the direct copies), the hub's
///   speaker and the line out; the channels no version uses in one list;
/// - the status lines: Auracast, Wi-Fi, the speaker and the line out, the USB card, and the caption sessions on air;
/// - the problems ([Trouble]), each with what it concerns, for the verdict line and the alarms (the app's words say
///   what to do, in EN and EL);
/// - [CalmBoard]: a problem shows only once it lasts [CalmBoard.delay] (about 3 s), and a recovered one leaves a
///   "recovered at" note (the show log records every change at once, elsewhere).
library;

import '../captions/caption_hub.dart' show HubCaptions;
import 'hub_status.dart';
import 'version_kind.dart';
import 'kit_client.dart';
import '../laptop/laptop_proto.dart' show StreamSource;
import '../msg.dart';
import 'listeners.dart';
import '../spoken/spoken_version.dart' show spokenRole;

/// A broadcast's Auracast state as a route chip shows it.
enum AuracastState { onAir, starting, noLink, error, off }

/// A phone stream's state as a route chip shows it: [waiting] (the hub takes it back after an encoder-card loss, or
/// the plan's governor holds it: `sound` `not_sent`), [stopped] (enabled, but the hub ended it: source `off`),
/// [quiet] (it should come from the laptop and nothing comes), [off] (not sent now).
enum WifiState { onAir, waiting, stopped, quiet, off }

/// One Auracast broadcast fed by a channel: its board and slot (A1..A4, B1..B4) and its state.
class AuracastRoute {
  const AuracastRoute({required this.broadcast, required this.name, required this.board, required this.slot, required this.state, this.preset = ''});

  /// 1-based, as the hub numbers its broadcasts.
  final int broadcast;
  final String name;
  final String board;

  /// 0-based.
  final int slot;
  final AuracastState state;
  final String preset;

  /// "A1": the board and its slot from 1.
  String get code => '${board.isEmpty ? '?' : board}${slot + 1}';
}

/// One phone stream fed by a channel: the hub's stream number (1..4 the broadcasts' copies, 5..16 the phone-only
/// streams), its state and the phones on it now (null: the hub does not count them).
class WifiRoute {
  const WifiRoute({required this.stream, required this.name, required this.state, this.phones, this.source});

  final int stream;
  final String name;
  final WifiState state;
  final int? phones;

  /// Where its sound is encoded (the hub, the encoder card, the laptop); null when the hub does not say.
  final StreamSource? source;
}

/// 0.47.0 (P13, our item 16): how the operator's screen names a version: its language and kind in the
/// operator's language ("Greek audio description"), from its ISO 639-3 code, its audience-facing name and program
/// info (the app's words: language_names.dart); without one, the audience-facing name as it is.
typedef VersionLabel = String Function(String lang, VersionKind kind, String name);

String _asHeard(String lang, VersionKind kind, String name) => name;

/// 0.52.0 (P18): the line out on a row: it plays this version.
class LineOutRoute {
  const LineOutRoute({this.error = false, this.muted = false, this.mono = false, this.levelDb = 0, this.level = false, this.words = ''});

  /// 0.53.1 (P21): what the line out plays now in the hub's words ([HubLineOut.words]): `Line out: USB 1+2 in stereo,
  /// -6 dB.`
  final String words;

  /// The board stopped answering (silence).
  final bool error;
  final bool muted;
  final bool mono;
  final int levelDb;

  /// The hub sets its level ([levelDb] means something).
  final bool level;
}

/// The louder of two meters: the one bar of a mono mix of two USB channels (the hub meters each channel, not the mix).
MeterView? louderMeter(MeterView? a, MeterView? b) {
  if (a == null || b == null) return a ?? b;
  return (a.rmsDbfs ?? -999) >= (b.rmsDbfs ?? -999) ? a : b;
}

/// 0.52.0 (P18): one version of the film (one route of the USB channels, `usb_channel` and `mix_with`) and everything
/// it feeds: a broadcast and its phone copy, the phone streams on the same route. A stereo version is one row on its
/// pair; so is a mono mix of two channels. Before 0.52.0 this was one row per USB channel.
class VersionRow {
  const VersionRow({
    required this.ch,
    this.chR = -1,
    this.stereo = false,
    this.sentMono = false,
    this.role = 'unknown',
    this.kind = VersionKind.unknown,
    this.name = '',
    this.heard = '',
    this.programInfo = '',
    this.lang = '',
    this.meter,
    this.meterR,
    this.auracast = const [],
    this.wifi = const [],
    this.speaker = false,
    this.lineOut,
    this.hall = false,
  });

  /// 0.53.1 (P21): the hall's own pair: USB channels the line out plays (`[line_out] source = usb`) that no broadcast
  /// or phone stream carries; its only chip is the line out's.
  final bool hall;

  /// 0-based (the hub's USB n = [ch] + 1): the version's channel, the left one of a pair.
  final int ch;

  /// The pair's second channel (the right one of a stereo version), -1 for one channel.
  final int chR;

  /// The plan keeps its left and right apart (ADR-0036): two bars and the word Stereo. A pair without it is a mono
  /// mix: one bar.
  final bool stereo;

  /// Planned in stereo, sent in mono now ([HubStatus.stereoSentMono], ADR-0036 rule 3).
  final bool sentMono;

  /// The plan's role (`unknown` from a hub without it).
  final String role;

  /// Its kind by the role, else by the words of its name ([versionKindFor]).
  final VersionKind kind;

  /// The version in the operator's language ([VersionLabel]), '' when it feeds nothing.
  final String name;

  /// 0.47.0 (item 16): what the audience sees and hears announced: the broadcast's (else the phone stream's) name
  /// and program info, as the hub has them (a secondary detail on the operator's screen).
  final String heard;
  final String programInfo;

  /// Its language (ISO 639-3 as the hub has it), ''.
  final String lang;
  final MeterView? meter;

  /// The meter of [chR].
  final MeterView? meterR;
  final List<AuracastRoute> auracast;
  final List<WifiRoute> wifi;

  /// The hub's speaker plays it (this channel alone, or the broadcast it feeds).
  final bool speaker;

  /// The line out plays it (null: it does not).
  final LineOutRoute? lineOut;

  /// On two USB channels.
  bool get pair => chR >= 0;

  /// The same version: the same USB channels (the row of a dialog that stays open follows it by this).
  bool sameAs(VersionRow o) => o.ch == ch && o.chR == chR;

  /// It carries a language somewhere (a broadcast or a phone stream).
  bool get carries => auracast.isNotEmpty || wifi.isNotEmpty;

  bool get clipping => (meter?.clipping ?? false) || (meterR?.clipping ?? false);

  static bool _quiet(MeterView m) => m.silent || (m.rmsDbfs ?? -999) <= -60;

  /// No sound now on any of its channels (the hub's silent flag, or the level at the floor).
  bool get quietNow => meter != null && _quiet(meter!) && (meterR == null || _quiet(meterR!));

  /// The phones on it in all (null: none counted).
  int? get phones {
    final n = [for (final w in wifi) if (w.phones != null) w.phones!];
    return n.isEmpty ? null : n.fold<int>(0, (a, b) => a + b);
  }

  /// Something about it is on the air (a broadcast or a phone stream).
  bool get onAir => auracast.any((a) => a.state == AuracastState.onAir) || wifi.any((w) => w.state == WifiState.onAir);
}

/// One Auracast board (S31) for the Auracast line and panel.
class BoardLine {
  const BoardLine({required this.board, required this.fitted, this.tx, this.broadcasts = const []});

  final String board;

  /// The hub reports this board (a board not there says "not fitted").
  final bool fitted;
  final HubTransmitter? tx;
  final List<HubBroadcast> broadcasts;

  bool get linkUp => tx?.linkUp ?? false;
  bool get firmwareMismatch => tx?.versionMismatch ?? false;
  bool get ready => linkUp && (tx?.state == 'ready') && !firmwareMismatch;

  /// The encoder's and the rest's CPU share, when it reports them.
  int? get cpuPct => tx?.cpuEncPct == null ? null : tx!.cpuEncPct! + (tx!.cpuOtherPct ?? 0);
}

/// 0.52.0 (P18): one caption session on air: its kind (`subtitles`, `sdh`, `live`, `ad`), language and label.
class CaptionOnAir {
  const CaptionOnAir({required this.kind, this.lang = '', this.label = ''});

  final String kind;
  final String lang;
  final String label;
}

/// 0.52.0 (P18): the caption sessions (`status.captions`), as the hub screen's PHONES and FILM pages say them. Absent
/// ([present] false) while the hub keeps no list and no live session.
class CaptionsLine {
  const CaptionsLine({this.present = false, this.stored = 0, this.onAir = const []});

  final bool present;

  /// The sessions the hub keeps (on air or not).
  final int stored;

  /// What phones get now: of the film that plays when one plays, each kind and language once.
  final List<CaptionOnAir> onAir;
}

/// The status lines.
class AuracastLine {
  const AuracastLine({this.onAir = 0, this.enabled = 0, this.boards = const [], this.delayMs, this.path});

  final int onAir;
  final int enabled;
  final List<BoardLine> boards;

  /// The presentation time T (ms), null when the hub does not say; 0 = off.
  final int? delayMs;

  /// The Auracast path's latency and source (control-api.md "The Auracast chain").
  final HubPath? path;
}

class WifiLine {
  const WifiLine(
      {this.present = false, this.running = false, this.ethUp = false, this.phones, this.cap, this.full = false, this.airPermille, this.airOver = false, this.card, this.reception, this.stereoSentMono = const []});

  /// 0.51.1 (P17b): the versions planned in stereo that go out in mono now ([HubStatus.stereoSentMono]), for the Technician.
  final List<String> stereoSentMono;

  /// 0.49.0 (P15, spec item 6): the hub's listener line ("Listeners: 37 phones (30 direct copy, 7 shared stream); 1
  /// stopped reporting."), for the Technician; null without listener reports.
  final String? reception;

  /// The hub sends phone streams at all (`features.multicast`).
  final bool present;
  final bool running;
  final bool ethUp;

  /// The phones listening now (the direct copies), null when the hub does not count them.
  final int? phones;
  final int? cap;
  final bool full;
  final int? airPermille;
  final bool airOver;
  final HubEncoderCard? card;
}

class SpeakerLine {
  const SpeakerLine({this.ready = true, this.channel = -1, this.broadcast = 0, this.plays = '', this.volume, this.lineOut, this.lineOutPlays = '', this.lineOutLevel = false});

  final bool ready;
  final int channel;
  final int broadcast;

  /// The name of what it plays ('' = nothing or a channel without a language).
  final String plays;
  final int? volume;

  /// 0.52.0 (P18): the line out, when the hub has one ([HubLineOut.present]); null without.
  final HubLineOut? lineOut;

  /// The name of what the line out plays, in the operator's language ('' = its USB channels, or nothing).
  final String lineOutPlays;

  /// The hub sets the line's level (`level_db` means something).
  final bool lineOutLevel;

  bool get off => broadcast <= 0 && channel < 0;
}

class UsbLine {
  const UsbLine({this.channels = 0, this.state = '', this.underruns = 0, this.card});

  final int channels;
  final String state;
  final int underruns;
  final String? card;

  bool get streaming => state == 'streaming';
}

/// What kind of problem a [Trouble] is (the app words each one, with what to do).
enum TroubleKind {
  /// No answer from Inclusia (the last view is kept).
  kitOffline,

  /// An Auracast board has no link: its broadcasts reach no headphones.
  boardNoLink,

  /// A board's firmware does not match the hub's.
  firmware,

  /// A channel clips.
  clip,

  /// A channel that carries a language has had no sound for a while during a film.
  silent,

  /// The phones are full (new phones cannot join).
  phonesFull,

  /// The Wi-Fi airtime is over the limit.
  airOver,

  /// The encoder card is lost: streams wait or stopped.
  encoderLost,

  /// A phone stream should come from the laptop and nothing comes.
  wifiQuiet,

  /// The phone streams' Ethernet is down.
  ethDown,

  /// Inclusia hears no sound from the laptop while a film plays.
  usbIdle,

  /// Any other alarm of the hub (its words; the details say more).
  hubAlarm,
}

/// One problem, with the names it concerns.
class Trouble {
  const Trouble(this.kind, {required this.key, this.names = const [], this.fine = const [], this.board = '', this.seconds = 0, this.count = 0, this.cap = 0, this.waiting = const [], this.stopped = const [], this.hub});

  final TroubleKind kind;

  /// Stable while the same problem lasts (the calm board follows it by this).
  final String key;

  /// The languages (names) it concerns.
  final List<String> names;

  /// The other languages of the same board that are fine.
  final List<String> fine;
  final String board;
  final int seconds;
  final int count;
  final int cap;

  /// After an encoder-card loss: the streams waiting for the hub and the ones that stopped (names).
  final List<String> waiting;
  final List<String> stopped;

  /// The hub's own alarm ([TroubleKind.hubAlarm]).
  final Msg? hub;

  /// Red rather than amber: nobody hears it.
  bool get danger => switch (kind) {
        TroubleKind.kitOffline || TroubleKind.boardNoLink || TroubleKind.usbIdle || TroubleKind.wifiQuiet => true,
        TroubleKind.encoderLost => stopped.isNotEmpty,
        _ => false,
      };
}

/// The whole Inclusia panel's content.
class InclusiaView {
  const InclusiaView({
    this.rows = const [],
    this.auracast = const AuracastLine(),
    this.wifi = const WifiLine(),
    this.speaker = const SpeakerLine(),
    this.usb = const UsbLine(),
    this.troubles = const [],
    this.notUsed = const [],
    this.captions = const CaptionsLine(),
  });

  /// One per version, by its first USB channel.
  final List<VersionRow> rows;

  /// 0.52.0 (P18): the card's USB channels no version plays (0-based).
  final List<int> notUsed;
  final CaptionsLine captions;
  final AuracastLine auracast;
  final WifiLine wifi;
  final SpeakerLine speaker;
  final UsbLine usb;

  /// Every problem now (before the calm board's delay).
  final List<Trouble> troubles;

  /// The languages playing now (distinct names on the air).
  int get languagesPlaying => {for (final r in rows) if (r.onAir && r.name.isNotEmpty) r.name}.length;
}

/// The boards a kit can have (one S31 today, two later).
const boards = ['A', 'B'];

/// How long a channel that carries a language may be silent during a film before it is a problem.
const silentAfter = Duration(seconds: 10);

/// The panel's content from [v]; [silentFor] says since when each channel is silent (ChannelSilence).
///
/// 0.49.0 (P15, spec item 6): [listeners] (GET /api/v1/listeners) give the phones per version and in all when the hub
/// has them; else the direct-copy counts as before.
InclusiaView inclusiaViewOf(KitView v,
    {Map<int, Duration> silentFor = const {}, VersionLabel label = _asHeard, ListenersView? listeners}) {
  final lsn = listeners != null && listeners.on && listeners.unsupported == null ? listeners : null;
  final h = v.hub;
  if (h == null) {
    // A view without the whole status (an older hub's fields only): the rows from its meters and broadcasts.
    AuracastState st(BroadcastView b) => switch (b.air) {
          'on_air' => AuracastState.onAir,
          'no_link' => AuracastState.noLink,
          'error' => AuracastState.error,
          'starting' => AuracastState.starting,
          _ => AuracastState.off,
        };
    final byCh = {for (final m in v.online ? v.inputs : const <MeterView>[]) m.ch: m};
    final routed = <(int, int), List<BroadcastView>>{};
    for (final b in v.broadcasts) {
      final ch = b.routeCh;
      if (b.enabled && ch != null && byCh.containsKey(ch)) routed.putIfAbsent(_routeKey(ch, b.routeCh2 ?? -1), () => []).add(b);
    }
    final rows = [
      for (final e in routed.entries.toList()..sort((a, b) => _compareRoute(a.key, b.key)))
        VersionRow(
          ch: e.key.$1,
          chR: e.key.$2,
          name: label(e.value.first.lang, versionKindOf(e.value.first.name, ''), e.value.first.name),
          heard: e.value.first.name,
          lang: e.value.first.lang,
          kind: versionKindOf(e.value.first.name, ''),
          meter: byCh[e.key.$1],
          meterR: byCh[e.key.$2],
          auracast: [for (final b in e.value) AuracastRoute(broadcast: b.index, name: b.name, board: '', slot: b.index - 1, state: st(b))],
        ),
    ];
    final enabled = v.broadcasts.where((b) => b.enabled);
    return InclusiaView(
      rows: rows,
      notUsed: _notUsed(byCh.keys.toList()..sort(), rows),
      auracast: AuracastLine(onAir: enabled.where((b) => b.air == 'on_air').length, enabled: enabled.length, delayMs: v.presentationMs),
      wifi: WifiLine(present: v.directOn, running: v.directOn, phones: v.directOn ? v.phones : null),
      usb: UsbLine(channels: v.usbChannels ?? v.inputs.length, state: v.usbState ?? '', underruns: v.underruns ?? 0, card: v.card),
      troubles: [
        if (v.configured && !v.online) const Trouble(TroubleKind.kitOffline, key: 'offline'),
        if (v.online)
          for (final a in v.alarmMsgs)
            a.code == 'kit.usb_idle'
                ? const Trouble(TroubleKind.usbIdle, key: 'usb-idle')
                : Trouble(TroubleKind.hubAlarm, key: 'hub-${a.code}-${a.en}', hub: a),
      ],
    );
  }
  final mc = h.multicast;
  final d = h.direct;
  final card = mc?.encoderCard;
  final txOf = {for (final t in h.transmitters) t.board: t};

  AuracastState aState(HubBroadcast b) {
    final t = txOf[b.board];
    if (!b.enabled) return AuracastState.off;
    if (b.air == 'no_link' || (t != null && !t.linkUp)) return AuracastState.noLink;
    return switch (b.air) {
      'on_air' => AuracastState.onAir,
      'error' => AuracastState.error,
      'starting' => AuracastState.starting,
      _ => AuracastState.off,
    };
  }

  WifiState wState(int stream, {required bool enabled, String air = ''}) {
    if (mc == null || !enabled) return WifiState.off;
    final src = mc.sourceOf(stream);
    final sound = mc.soundOf(stream);
    if (src != null && src.source == StreamSource.off) return (card?.lost ?? false) ? WifiState.stopped : WifiState.off;
    if (src != null && src.quiet) return WifiState.quiet;
    if (sound?.sound == 'not_sent') return WifiState.waiting;
    if (air == 'waiting') return WifiState.waiting;
    if (!mc.running) return WifiState.off;
    return WifiState.onAir;
  }

  final channels = h.usb.channels > 0 ? h.usb.channels : (h.usb.inputs.isNotEmpty ? h.usb.inputs.length : (v.usbChannels ?? 0));
  final meters = {for (final m in h.usb.inputs) m.ch: m};
  final mon = h.monitor;
  final lo = h.lineOut;
  final lineLevel = h.lineOutLevel;
  final rows = <VersionRow>[];
  // One row per route: the versions on the same USB channels are one row with all their chips (a broadcast with a
  // phone stream of the same language), as the hub's screen shows one column.
  final routes = <(int, int)>{
    for (final b in h.broadcasts)
      if (b.enabled && b.route.ch >= 0 && b.route.ch < channels) _routeKey(b.route.ch, b.route.ch2),
    for (final p in h.phoneStreamsInUse)
      if (p.enabled && p.route.ch >= 0 && p.route.ch < channels) _routeKey(p.route.ch, p.route.ch2),
  }.toList()
    ..sort(_compareRoute);
  for (final (ch, chR) in routes) {
    final bs = [for (final b in h.broadcasts) if (b.enabled && _routeKey(b.route.ch, b.route.ch2) == (ch, chR)) b];
    final ps = [for (final p in h.phoneStreamsInUse) if (p.enabled && _routeKey(p.route.ch, p.route.ch2) == (ch, chR)) p];
    final heard = bs.isNotEmpty ? bs.first.name : (ps.isNotEmpty ? ps.first.name : '');
    final info = bs.isNotEmpty ? bs.first.programInfo : (ps.isNotEmpty ? ps.first.programInfo : '');
    final lang = bs.isNotEmpty ? bs.first.lang : (ps.isNotEmpty ? ps.first.lang : '');
    final role = bs.isNotEmpty ? bs.first.role : (ps.isNotEmpty ? ps.first.role : 'unknown');
    final kind = versionKindFor(role, heard, info);
    final name = heard.isEmpty && lang.isEmpty ? '' : label(lang, kind, heard);
    final wifi = <WifiRoute>[
      if (mc != null && (h.features.multicast || mc.enabled))
        for (final b in bs)
          if (b.index - 1 < mc.streams.length && mc.streams[b.index - 1].enabled)
            WifiRoute(
                stream: b.index,
                name: b.name,
                state: wState(b.index, enabled: true),
                phones: lsn?.phonesOf(b.index) ?? (d != null && d.on ? d.phonesOf(b.index - 1) : null),
                source: mc.sourceOf(b.index)?.source),
      for (final p in ps)
        WifiRoute(
            stream: p.stream,
            name: p.name,
            state: wState(p.stream, enabled: p.enabled, air: p.air),
            phones: lsn?.phonesOf(p.stream) ?? (d != null && d.on ? (d.phonesOfPhoneStream(p.index - 1) ?? p.copies) : null),
            source: mc?.sourceOf(p.stream)?.source),
    ];
    final speaker = (mon.channel >= 0 && (mon.channel == ch || mon.channel == chR)) ||
        (mon.broadcast > 0 && h.broadcasts.any((b) => b.index == mon.broadcast && _routeKey(b.route.ch, b.route.ch2) == (ch, chR)));
    final stereo = chR >= 0 && (bs.any((b) => b.stereo) || ps.any((p) => p.stereo));
    final sentMonoNames = h.stereoSentMono;
    rows.add(VersionRow(
      ch: ch,
      chR: chR,
      stereo: stereo,
      sentMono: stereo && (bs.any((b) => sentMonoNames.contains(b.name)) || ps.any((p) => sentMonoNames.contains(p.name))),
      role: role,
      kind: kind,
      name: name,
      heard: heard,
      programInfo: info,
      lang: lang,
      meter: meters[ch],
      meterR: chR < 0 ? null : meters[chR],
      auracast: [
        for (final b in bs) AuracastRoute(broadcast: b.index, name: b.name, board: b.board, slot: b.slot, state: aState(b), preset: b.preset),
      ],
      wifi: wifi,
      speaker: speaker,
      lineOut: lo != null &&
              (lo.on || lo.error) &&
              lo.carries(streams: [...bs.map((b) => b.index), ...ps.map((p) => p.stream)], channels: [ch, if (chR >= 0) chR])
          ? LineOutRoute(error: lo.error, muted: lo.muted, mono: lo.mono, levelDb: lo.levelDb, level: lineLevel, words: lo.words)
          : null,
    ));
  }
  // 0.53.1 (P21): the hall's own pair (USB 1+2 while the broadcasts carry USB 3..6): a row of its own with its meter and
  // the line out's chip, so the line out shows where it plays
  if (lo != null && lo.usb && (lo.on || lo.error) && lo.ch < channels && lo.chR < channels && !rows.any((r) => r.lineOut != null)) {
    final (ch, chR) = _routeKey(lo.ch, lo.chR);
    rows
      ..add(VersionRow(
        ch: ch,
        chR: chR,
        stereo: chR >= 0 && !lo.mono,
        meter: meters[ch],
        meterR: chR < 0 ? null : meters[chR],
        speaker: mon.channel >= 0 && (mon.channel == ch || mon.channel == chR),
        lineOut: LineOutRoute(error: lo.error, muted: lo.muted, mono: lo.mono, levelDb: lo.levelDb, level: lineLevel, words: lo.words),
        hall: true,
      ))
      ..sort((a, b) => _compareRoute((a.ch, a.chR), (b.ch, b.chR)));
  }

  final boardLines = [
    for (final id in boards)
      if (txOf.containsKey(id) || h.broadcasts.any((b) => b.board == id))
        BoardLine(board: id, fitted: txOf.containsKey(id), tx: txOf[id], broadcasts: [for (final b in h.broadcasts) if (b.board == id) b]),
  ];
  final enabled = h.broadcasts.where((b) => b.enabled).toList();
  final aur = AuracastLine(
    onAir: enabled.where((b) => aState(b) == AuracastState.onAir).length,
    enabled: enabled.length,
    boards: boardLines,
    delayMs: h.profile.presentationMs ?? v.presentationMs,
    path: h.auracastPath,
  );
  final wifi = WifiLine(
    present: h.features.multicast || mc != null,
    running: mc?.running ?? false,
    ethUp: mc?.ethUp ?? false,
    phones: lsn?.phones ?? (d != null && d.on ? d.copies : null),
    cap: d != null && d.on ? d.cap : null,
    reception: lsn?.text,
    full: d != null && d.on && d.full,
    airPermille: h.plan?.airPermille,
    airOver: h.plan?.airOver ?? false,
    card: card,
    stereoSentMono: h.stereoSentMono,
  );
  final playsB = mon.broadcast > 0 ? h.broadcasts.where((b) => b.index == mon.broadcast).firstOrNull : null;
  final plays = playsB != null
      ? label(playsB.lang, versionKindFor(playsB.role, playsB.name, playsB.programInfo), playsB.name)
      : (rows.where((r) => mon.channel >= 0 && (r.ch == mon.channel || r.chR == mon.channel)).firstOrNull?.name ?? '');
  final lineRow = lo == null ? null : rows.where((r) => r.lineOut != null).firstOrNull;
  final speakerLine = SpeakerLine(
    ready: mon.ready,
    channel: mon.channel,
    broadcast: mon.broadcast,
    plays: plays,
    volume: mon.volume,
    lineOut: lo != null && lo.present ? lo : null,
    lineOutPlays: lineRow?.name ?? lo?.name ?? '',
    lineOutLevel: lineLevel,
  );
  final usb = UsbLine(channels: channels, state: h.usb.state, underruns: h.usb.underruns, card: h.usb.card);

  // ---- the problems ----
  final t = <Trouble>[];
  if (!v.online) t.add(const Trouble(TroubleKind.kitOffline, key: 'offline'));
  final covered = <String>{'kit.bcast_no_link', 'kit.alarm.encoder_lost', 'kit.usb_idle'};
  String bl(HubBroadcast b) => label(b.lang, versionKindFor(b.role, b.name, b.programInfo), b.name);
  final byStream = {for (final r in rows) for (final w in r.wifi) w.stream: r.name};
  for (final bl_ in boardLines) {
    final names = [for (final b in bl_.broadcasts) if (b.enabled) bl(b)];
    if (bl_.fitted && !bl_.linkUp && names.isNotEmpty) {
      final fine = [for (final b in h.broadcasts) if (b.enabled && b.board != bl_.board && aState(b) == AuracastState.onAir) bl(b)];
      t.add(Trouble(TroubleKind.boardNoLink, key: 'nolink-${bl_.board}', names: names, fine: fine, board: bl_.board));
      covered.add('kit.transmitter');
    }
    if (bl_.firmwareMismatch) t.add(Trouble(TroubleKind.firmware, key: 'fw-${bl_.board}', board: bl_.board, names: names));
  }
  for (final r in rows) {
    if (r.clipping && r.carries) t.add(Trouble(TroubleKind.clip, key: 'clip-${r.ch}', names: [_nameOf(r)]));
    final s = silentFor[r.ch];
    if (s != null && s >= silentAfter && r.carries) {
      t.add(Trouble(TroubleKind.silent, key: 'silent-${r.ch}', names: [_nameOf(r)], seconds: s.inSeconds));
    }
  }
  if (d != null && d.on && d.full) t.add(Trouble(TroubleKind.phonesFull, key: 'full', count: d.copies, cap: d.cap));
  if (h.plan?.airOver ?? false) t.add(Trouble(TroubleKind.airOver, key: 'air', count: h.plan!.airPermille));
  if (card != null && card.lost) {
    final waiting = <String>{}, stopped = <String>{};
    for (final r in rows) {
      for (final w in r.wifi) {
        if (w.state == WifiState.waiting) waiting.add(byStream[w.stream] ?? w.name);
        if (w.state == WifiState.stopped) stopped.add(byStream[w.stream] ?? w.name);
      }
    }
    t.add(Trouble(TroubleKind.encoderLost, key: 'card', waiting: waiting.toList(), stopped: stopped.toList(), count: card.losses));
  }
  final quiet = {for (final r in rows) for (final w in r.wifi) if (w.state == WifiState.quiet) r.name};
  if (quiet.isNotEmpty) t.add(Trouble(TroubleKind.wifiQuiet, key: 'quiet', names: quiet.toList()));
  if (mc != null && mc.enabled && !mc.ethUp) t.add(const Trouble(TroubleKind.ethDown, key: 'eth'));
  for (final a in v.alarmMsgs) {
    if (a.code == 'kit.usb_idle') t.add(const Trouble(TroubleKind.usbIdle, key: 'usb-idle'));
    if (covered.contains(a.code) || a.code == 'kit.underruns') continue; // the underruns: in the USB line and the log
    t.add(Trouble(TroubleKind.hubAlarm, key: 'hub-${a.code}-${a.en}', hub: a));
  }
  return InclusiaView(
    rows: rows,
    notUsed: _notUsed([for (var c = 0; c < channels; c++) c], rows),
    captions: _captionsOf(h.captions),
    auracast: aur,
    wifi: wifi,
    speaker: speakerLine,
    usb: usb,
    troubles: t,
  );
}

String _nameOf(VersionRow r) => r.name.isEmpty ? 'USB ${r.ch + 1}' : r.name;

/// A route as a row's key: the lower channel first, -1 for one channel (the hub's mix is the same either way round).
(int, int) _routeKey(int ch, int ch2) => ch2 < 0 ? (ch, -1) : (ch < ch2 ? (ch, ch2) : (ch2, ch));

int _compareRoute((int, int) a, (int, int) b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2;

List<int> _notUsed(List<int> channels, List<VersionRow> rows) {
  final used = {for (final r in rows) ...[r.ch, if (r.pair) r.chR]};
  return [for (final c in channels) if (!used.contains(c)) c];
}

/// 0.52.0 (P18): what phones get now: while a film plays its own lists and the live sessions (the hub may announce the
/// next film's lists as well), each kind and language once.
CaptionsLine _captionsOf(HubCaptions? c) {
  if (c == null || c.sessions.isEmpty) return const CaptionsLine();
  final air = c.sessions.where((s) => s.air == 'on_air').toList();
  final films = air.any((s) => s.plays);
  final seen = <(String, String)>{};
  return CaptionsLine(present: true, stored: c.sessions.length, onAir: [
    for (final s in air)
      if ((!films || s.plays || s.kind == 'live') && seen.add((s.kind, s.lang.isEmpty ? s.label : s.lang))) CaptionOnAir(kind: s.kind, lang: s.lang, label: s.label),
  ]);
}

/// 0.56.5 (D19, F32): [r] carries the laptop's spoken subtitles: its plan's role `spoken`, or (a hub without roles) its
/// name with the spoken role's word ("EL - SUB").
bool spokenRow(VersionRow r) => r.role == spokenRole || (r.role == 'unknown' && RegExp(r'(^|[\s-])SUB$').hasMatch(r.name.trim()));

/// Since when each version that carries a language (by its first USB channel) has been silent while a film plays (for
/// "silent N s"). 0.56.5 (D19, F32): never a spoken-subtitles version ([spokenRow]).
class ChannelSilence {
  final _since = <int, DateTime>{};

  /// The silences now, after [rows] seen at [now] ([filmPlaying] false: none, and forgotten).
  Map<int, Duration> update(List<VersionRow> rows, DateTime now, {required bool filmPlaying}) {
    if (!filmPlaying) {
      _since.clear();
      return const {};
    }
    final out = <int, Duration>{};
    for (final r in rows) {
      // (a spoken-subtitles version is silent between its lines by nature: Hills, 58 lines in 7 minutes)
      if (r.carries && r.quietNow && !spokenRow(r)) {
        final s = _since.putIfAbsent(r.ch, () => now);
        out[r.ch] = now.difference(s);
      } else {
        _since.remove(r.ch);
      }
    }
    return out;
  }
}

/// A problem that went away.
class Recovered {
  const Recovered(this.trouble, this.since, this.at);

  final Trouble trouble;
  final DateTime since;
  final DateTime at;
}

/// Calm alarms (spec item 14c): a problem shows once it has lasted [delay]; one that clears after it showed leaves a
/// [Recovered] note ([history], newest first, at most [keep]). Nothing here blinks: a problem that comes and goes
/// within [delay] never shows (the show log has it).
class CalmBoard {
  CalmBoard({this.delay = const Duration(seconds: 3), this.keep = 20});

  final Duration delay;
  final int keep;
  final _since = <String, DateTime>{};
  final _now = <String, Trouble>{};
  final _shown = <String>{};
  final history = <Recovered>[];
  DateTime? _at;

  /// Takes the problems of [at]. [settled]: they count as lasting already (the first view at start: what is wrong
  /// when the player opens shows at once).
  void update(List<Trouble> troubles, DateTime at, {bool settled = false}) {
    _at = at;
    final keys = {for (final t in troubles) t.key};
    for (final k in [..._since.keys]) {
      if (keys.contains(k)) continue;
      if (_shown.remove(k)) {
        history.insert(0, Recovered(_now[k]!, _since[k]!, at));
        if (history.length > keep) history.removeLast();
      }
      _since.remove(k);
      _now.remove(k);
    }
    for (final t in troubles) {
      _since.putIfAbsent(t.key, () => settled ? at.subtract(delay) : at);
      _now[t.key] = t;
      if (!at.isBefore(_since[t.key]!.add(delay))) _shown.add(t.key);
    }
  }

  /// The problems shown now (they lasted [delay]), in the order they came, the danger ones first.
  List<Trouble> get shown {
    final out = [for (final e in _now.entries) if (_shown.contains(e.key)) e.value];
    out.sort((a, b) => (b.danger ? 1 : 0) - (a.danger ? 1 : 0));
    return out;
  }

  /// When problem [key] began.
  DateTime? since(String key) => _since[key];

  /// The newest recovery, while nothing is shown (it stays until a new problem shows).
  Recovered? get lastRecovered => shown.isEmpty ? history.firstOrNull : null;

  DateTime? get at => _at;
}

/// 0.49.0 (P15, item 15): the codes of the Auracast positions 1..[slots] (the profile's broadcasts in order) as the
/// film's sound dialog shows them: each broadcast's board and slot as Inclusia reports them (A1..A4 on one board; A1,
/// A2, B1, B2 when the profile puts two on a second board), else A1..A[slots] (no Inclusia, or one not answering).
List<String> auracastSlotCodes(HubStatus? hub, int slots) => [
      for (var n = 1; n <= slots; n++)
        switch (hub?.broadcasts.where((b) => b.index == n).firstOrNull) {
          final b? when b.board.isNotEmpty => '${b.board}${b.slot + 1}',
          _ => 'A$n',
        },
    ];

/// 0.49.0 (P15, item 15): Inclusia reports a second Auracast board (its transmitter, or a broadcast placed on it).
bool secondBoard(HubStatus? hub) =>
    hub != null && (hub.transmitters.any((t) => t.board == 'B') || hub.broadcasts.any((b) => b.board == 'B'));
