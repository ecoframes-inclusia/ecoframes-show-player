// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, our item 25, 2026-10-27 after 0.48.0 could not reach the Hub at a new DHCP address): the
/// Show Player finds Inclusia by itself, as the admin app does (app-admin/lib/src/finder.dart, ADR-0013):
///
///  1. the address it used last on this laptop (or the show's own address);
///  2. the Hub's SAP announcements (docs/multicast.md, every 2 s while the phone streams are on): the originating
///     source is the Hub's address;
///  3. every address of the laptop's network(s) (at most 1022, else the /24) asked GET /api/v1/info.
///
/// An address counts only when the control API answers. SWITCH AND TELL ([decideMove]): when the address in use
/// stops answering and the SAME Hub answers at a new one, the player switches at once (also during a film) and says
/// so in one calm line; a DIFFERENT box is never used without asking. Same box = the same info.hub_id;
/// until the hubs send it, the only Inclusia that answers on the network.
///
/// 0.54.1 (P25): switch and tell is for a kit.url auto show only. A show with its own address talks to that address
/// alone: what the search finds elsewhere (even the same box) is offered, one button, never used by itself.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// How a hub was found.
enum FoundVia {
  /// The address of last time on this laptop.
  last,

  /// The show file's own address.
  show,

  /// Its SAP announcements.
  announcements,

  /// The scan of the laptop's network.
  scan,
}

/// A hub that answered GET /api/v1/info.
class FoundHub {
  const FoundHub({required this.host, this.port = 80, this.hubId, this.usbCard = '', this.firmware = '', this.via = FoundVia.scan, this.name});

  final String host;
  final int port;

  /// info.hub_id (a stable id per box), null from a hub that does not send it yet.
  final String? hubId;
  final String usbCard;
  final String firmware;
  final FoundVia via;

  /// The venue name it announces (SAP), when known.
  final String? name;

  Uri get url => Uri(scheme: 'http', host: host, port: port == 80 ? null : port);

  String get address => port == 80 ? host : '$host:$port';

  FoundHub withVia(FoundVia v, {String? name}) =>
      FoundHub(host: host, port: port, hubId: hubId, usbCard: usbCard, firmware: firmware, via: v, name: name ?? this.name);

  @override
  String toString() => '$address (${via.name}${hubId == null ? '' : ', $hubId'})';
}

/// The hub's info answer: null unless it is one ({"api": 1, "usb_channels": n, "features": {...}}).
FoundHub? hubFromInfo(String host, int port, Object? json) {
  if (json is! Map) return null;
  if (json['api'] != 1 || json['usb_channels'] is! int || json['features'] is! Map) return null;
  final id = json['hub_id'];
  return FoundHub(
    host: host,
    port: port,
    hubId: id is String && id.isNotEmpty ? id : null,
    usbCard: json['usb_card'] is String ? json['usb_card'] as String : '',
    firmware: json['firmware'] is String ? json['firmware'] as String : '',
  );
}

/// Asks one address.
abstract class HubInfoProbe {
  Future<FoundHub?> probe(String host, {int port = 80, Duration timeout = const Duration(seconds: 2)});
}

class HttpHubInfoProbe implements HubInfoProbe {
  HttpHubInfoProbe({HttpClient? client}) : _client = client ?? HttpClient();
  final HttpClient _client;

  @override
  Future<FoundHub?> probe(String host, {int port = 80, Duration timeout = const Duration(seconds: 2)}) async {
    try {
      return await _get(host, port).timeout(timeout);
    } on Object {
      return null; // refused, timed out, not HTTP, not JSON: not a hub
    }
  }

  Future<FoundHub?> _get(String host, int port) async {
    _client.connectionTimeout = const Duration(seconds: 2);
    final req = await _client.getUrl(Uri(scheme: 'http', host: host, port: port, path: '/api/v1/info'));
    req.headers.set(HttpHeaders.acceptHeader, 'application/json');
    req.followRedirects = false;
    final res = await req.close();
    if (res.statusCode != 200) {
      await res.drain<void>();
      return null;
    }
    final body = await res.transform(utf8.decoder).join();
    return hubFromInfo(host, port, jsonDecode(body));
  }

  void close() => _client.close(force: true);
}

// ---- SAP (docs/multicast.md "SAP"; app-admin/lib/src/sap.dart) --------------------------------------

final InternetAddress sapGroup = InternetAddress('239.255.255.255');
const int sapPort = 9875;

/// One SAP announcement: the hub's address and the venue name it announces.
class SapAnnouncement {
  const SapAnnouncement({required this.delete, required this.origin, required this.sdp});
  final bool delete;
  final String origin;
  final String sdp;

  String? get venueName {
    for (final line in const LineSplitter().convert(sdp)) {
      if (line.startsWith('m=')) break;
      if (line.startsWith('a=x-venue-name:')) {
        final v = line.substring('a=x-venue-name:'.length).trim();
        return v.isEmpty ? null : v;
      }
    }
    return null;
  }
}

/// One SAP packet (np_sap_parse()); null when malformed.
SapAnnouncement? parseSap(Uint8List b) {
  if (b.length < 8) return null;
  final flags = b[0];
  if ((flags >> 5) != 1 || (flags & 0x10) != 0 || (flags & 0x03) != 0) return null;
  var off = 8 + 4 * b[1];
  if (off > b.length) return null;
  final origin = '${b[4]}.${b[5]}.${b[6]}.${b[7]}';
  final startsV0 = b.length - off >= 3 && b[off] == 0x76 && b[off + 1] == 0x3d && b[off + 2] == 0x30;
  if (!startsV0) {
    final nul = b.indexOf(0, off);
    if (nul < 0) return null;
    if (ascii.decode(b.sublist(off, nul), allowInvalid: true) != 'application/sdp') return null;
    off = nul + 1;
  }
  return SapAnnouncement(delete: (flags & 0x04) != 0, origin: origin, sdp: utf8.decode(b.sublist(off), allowMalformed: true));
}

/// A received SAP datagram and who sent it.
typedef SapPacket = ({Uint8List data, String source});

abstract class SapSource {
  /// The packets while listened to; cancelling closes the socket.
  Stream<SapPacket> packets();
}

class SocketSapSource implements SapSource {
  @override
  Stream<SapPacket> packets() {
    RawDatagramSocket? socket;
    late StreamController<SapPacket> out;
    out = StreamController<SapPacket>(
      onListen: () async {
        try {
          final s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, sapPort, reuseAddress: true);
          socket = s;
          s.multicastLoopback = false;
          var joined = 0;
          for (final iface in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
            try {
              s.joinMulticast(sapGroup, iface);
              joined++;
            } on SocketException {
              // an interface without multicast: skip it
            }
          }
          if (joined == 0) s.joinMulticast(sapGroup);
          s.listen((ev) {
            if (ev != RawSocketEvent.read) return;
            final d = s.receive();
            if (d != null) out.add((data: d.data, source: d.address.address));
          }, onError: out.addError);
        } on Object catch (e) {
          out.addError(e);
        }
      },
      onCancel: () {
        socket?.close();
        socket = null;
      },
    );
    return out.stream;
  }
}

// ---- the laptop's networks -----------------------------------------------------------------------------

/// The laptop's own IPv4 addresses with their prefix length.
typedef LocalNet = ({String address, int prefix});

/// The laptop's private IPv4 networks (loopback and link-local left out). Dart does not give the prefix length:
/// a /24 is assumed (the spec's fallback; a venue LAN of 192.168.x.0/24).
Future<List<LocalNet>> localNetworks() async {
  final out = <LocalNet>[];
  for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
    for (final a in i.addresses) {
      final p = a.address.split('.').map(int.parse).toList();
      if (p[0] == 127 || (p[0] == 169 && p[1] == 254)) continue;
      out.add((address: a.address, prefix: 24));
    }
  }
  return out;
}

/// Every address of [net] but the laptop's own (at most 1022: a bigger network gives its /24).
List<String> scanHosts(LocalNet net) {
  final parts = net.address.split('.').map(int.tryParse).toList();
  if (parts.length != 4 || parts.any((p) => p == null || p < 0 || p > 255)) return const [];
  final ip = (parts[0]! << 24) | (parts[1]! << 16) | (parts[2]! << 8) | parts[3]!;
  var prefix = net.prefix;
  if (prefix < 22) prefix = 24;
  if (prefix > 30) return const [];
  final mask = (0xffffffff << (32 - prefix)) & 0xffffffff;
  final n = ip & mask;
  final last = n | (~mask & 0xffffffff);
  return [
    for (var a = n + 1; a < last; a++)
      if (a != ip) '${(a >> 24) & 255}.${(a >> 16) & 255}.${(a >> 8) & 255}.${a & 255}',
  ];
}

/// "192.168.1.37", "192.168.1.37:8080" or "http://192.168.1.37"; null when it is none of them.
({String host, int port})? parseHubAddress(String text) {
  final t = text.trim().replaceFirst(RegExp(r'^https?://'), '').replaceFirst(RegExp(r'/.*$'), '');
  final m = RegExp(r'^(\d{1,3}(?:\.\d{1,3}){3})(?::(\d{1,5}))?$').firstMatch(t);
  if (m == null || m.group(1)!.split('.').any((p) => int.parse(p) > 255)) return null;
  final port = m.group(2) == null ? 80 : int.parse(m.group(2)!);
  return port < 1 || port > 65535 ? null : (host: m.group(1)!, port: port);
}

// ---- the search ----------------------------------------------------------------------------------------

class FinderTimes {
  const FinderTimes({
    this.sapWait = const Duration(seconds: 5),
    this.sapAfterFirst = const Duration(milliseconds: 2500),
    this.probeTimeout = const Duration(seconds: 2),
    this.scanTimeout = const Duration(milliseconds: 1200),
    this.scanParallel = 24,
  });

  final Duration sapWait;
  final Duration sapAfterFirst;
  final Duration probeTimeout;
  final Duration scanTimeout;
  final int scanParallel;
}

/// One search: last address -> SAP -> scan; the hubs found and how.
class HubFinder {
  HubFinder({required this.probe, required this.sap, Future<List<LocalNet>> Function()? networks, this.times = const FinderTimes()})
      : networks = networks ?? localNetworks;

  final HubInfoProbe probe;
  final SapSource sap;
  final Future<List<LocalNet>> Function() networks;
  final FinderTimes times;

  /// The hubs that answer; [first] are tried before anything else (the address of last time, the show's own).
  /// [scan] false: stop after the announcements.
  Future<List<FoundHub>> search({List<(String, FoundVia)> first = const [], bool scan = true}) async {
    for (final (addr, via) in first) {
      final a = parseHubAddress(addr);
      if (a == null) continue;
      final h = await probe.probe(a.host, port: a.port, timeout: times.probeTimeout);
      if (h != null) return [h.withVia(via)];
    }
    final viaSap = await _listenSap();
    if (viaSap.isNotEmpty || !scan) return viaSap;
    final found = <FoundHub>[];
    for (final n in await networks()) {
      found.addAll(await _scan(scanHosts(n)));
    }
    found.sort((a, b) => a.host.compareTo(b.host));
    return found;
  }

  Future<List<FoundHub>> _listenSap() async {
    final found = <String, FoundHub>{};
    final probed = <String>{};
    final names = <String, String>{};
    final done = Completer<void>();
    Timer? after;
    void finish() {
      if (!done.isCompleted) done.complete();
    }

    final sub = sap.packets().listen((p) {
      final a = parseSap(p.data);
      if (a == null || a.delete) return;
      for (final c in <String>{if (a.origin != '0.0.0.0') a.origin, p.source}) {
        final n = a.venueName;
        if (n != null) names[c] = n;
        if (!probed.add(c)) continue;
        probe.probe(c, timeout: times.probeTimeout).then((h) {
          if (h == null || done.isCompleted) return;
          found[c] = h.withVia(FoundVia.announcements, name: names[c]);
          after ??= Timer(times.sapAfterFirst, finish);
        });
      }
    }, onError: (Object _) => finish());
    final wait = Timer(times.sapWait, finish);
    await done.future;
    wait.cancel();
    after?.cancel();
    unawaited(sub.cancel());
    return found.values.toList();
  }

  Future<List<FoundHub>> _scan(List<String> hosts) async {
    final found = <FoundHub>[];
    var next = 0;
    Future<void> worker() async {
      while (next < hosts.length) {
        final host = hosts[next++];
        final h = await probe.probe(host, timeout: times.scanTimeout);
        if (h != null) found.add(h.withVia(FoundVia.scan));
      }
    }

    await Future.wait(List.generate(times.scanParallel, (_) => worker()));
    return found;
  }
}

// ---- switch and tell -----------------------------------------------------------------------------------

/// What to do with the hubs a search found while the one in use stopped answering.
sealed class MoveDecision {
  const MoveDecision();
}

/// Use [hub] at once and tell (the same box at a new address).
class MoveSwitch extends MoveDecision {
  const MoveSwitch(this.hub);
  final FoundHub hub;
}

/// Ask the operator first (another box, or several Inclusias).
class MoveAsk extends MoveDecision {
  const MoveAsk(this.hubs, {required this.otherBox});
  final List<FoundHub> hubs;

  /// The box answers with another hub_id than the one in use.
  final bool otherBox;
}

/// Nothing found (or only the address in use, still silent): keep looking.
class MoveNone extends MoveDecision {
  const MoveNone();
}

/// Our rule (item 25b): the SAME box (the same info.hub_id; while the hubs do not send one, the only
/// Inclusia that answers on the network) is used at once; a DIFFERENT box, or a choice of several, only after a
/// question. [inUse] is the address that stopped answering, [hubId] the id it had (null: unknown).
MoveDecision decideMove({required String? inUse, required String? hubId, required List<FoundHub> found}) {
  final others = [for (final h in found) if (h.address != inUse) h];
  if (others.isEmpty) return const MoveNone();
  if (hubId != null) {
    final same = others.where((h) => h.hubId == hubId).toList();
    if (same.length == 1) return MoveSwitch(same.single);
    return MoveAsk(others, otherBox: same.isEmpty);
  }
  // no id to compare: the only Inclusia on the network (our rule until p4-ctl's hub_id lands)
  if (others.length == 1 && found.length == 1) return MoveSwitch(others.single);
  return MoveAsk(others, otherBox: false);
}

// ---- the address of last time, per laptop ----------------------------------------------------------------

/// `<state>/inclusia-last.json`: the address and the hub_id of the Inclusia used last on this laptop.
class LastHubStore {
  LastHubStore(this.file);
  final String file;

  ({String address, String? hubId})? read() {
    try {
      final j = jsonDecode(File(file).readAsStringSync()) as Map<String, Object?>;
      final a = j['address'];
      return a is String ? (address: a, hubId: j['hub_id'] as String?) : null;
    } on Object {
      return null;
    }
  }

  void write(FoundHub h) {
    try {
      File(file)
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(jsonEncode({'address': h.address, 'hub_id': h.hubId, 'card': h.usbCard}));
    } on FileSystemException {
      // not remembered: the next start searches a little longer
    }
  }
}

// ---- the locator: the show's Inclusia, found and followed ------------------------------------------------

/// What the locator knows now (the Inclusia panel's line, Settings > Show > Inclusia, the question card).
class KitLocatorState {
  const KitLocatorState({this.searching = false, this.current, this.ask = const [], this.otherBox = false, this.notFound = false, this.auto = false});

  final bool searching;

  /// The Inclusia in use and how it was found.
  final FoundHub? current;

  /// Inclusias to choose from (another box, or several): the question card.
  final List<FoundHub> ask;
  final bool otherBox;

  /// The last search found nothing.
  final bool notFound;

  /// The show's kit.url is auto.
  final bool auto;

  KitLocatorState copy({bool? searching, FoundHub? current, bool clearCurrent = false, List<FoundHub>? ask, bool? otherBox, bool? notFound}) =>
      KitLocatorState(
          searching: searching ?? this.searching,
          current: clearCurrent ? null : current ?? this.current,
          ask: ask ?? this.ask,
          otherBox: otherBox ?? this.otherBox,
          notFound: notFound ?? this.notFound,
          auto: auto);
}

/// Finds the show's Inclusia at start (kit.url auto, or the show's address) and follows the SAME box when its
/// address changes, even during a film; another box only after the operator's yes ([use]).
///
/// 0.57.5 (our card of 11-25; 0.57.0's log of 11-23: searches at 11:20:49, 11:38:07, 11:40:30, then none until a
/// restart, the laptop on the Cinema Wi-Fi late): an auto show not found at start had no poller, so nothing searched
/// again. Now [tick] (every [tickEvery]) keeps searching while Inclusia is not found or offline, with a gentle back-off
/// ([backoff]: 20 s, 30 s, 45 s, then every 60 s), at once when the laptop's networks change (a new address, another
/// Wi-Fi). A search only asks GET /api/v1/info and listens to the announcements; what it finds is used as a find at start
/// is (an auto show) or offered (a show with its own address): nothing is sent to Inclusia by the search.
class KitLocator {
  KitLocator(
      {required this.finder,
      required this.last,
      required this.onUse,
      this.log,
      this.retry = const Duration(seconds: 20),
      this.tickEvery,
      DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  /// 0.57.5: the waits between searches while Inclusia is not found or offline ([retry] first), the last one repeated.
  List<Duration> get backoff => [retry, retry * 1.5, retry * 2.25, const Duration(seconds: 60)]
    ..sort((a, b) => a.compareTo(b));

  /// 0.57.5: how often [tick] runs by itself (the app: 5 s; null: only when called, as the tests do).
  final Duration? tickEvery;

  final HubFinder finder;
  final LastHubStore last;

  /// Use [hub]: [moved] = the same box at a new address (switch and tell), else found or chosen.
  final void Function(FoundHub hub, {required bool moved}) onUse;
  final void Function(String type, Map<String, Object?> data)? log;

  /// No search sooner than this after the last one.
  final Duration retry;
  final DateTime Function() _clock;

  final _states = StreamController<KitLocatorState>.broadcast();
  Stream<KitLocatorState> get states => _states.stream;
  KitLocatorState _state = const KitLocatorState();
  KitLocatorState get state => _state;

  bool _auto = false;
  Uri? _explicit;
  DateTime? _lastSearch;
  int _run = 0;
  bool _disposed = false;

  /// 0.57.5: searches in a row that found nothing (the back-off's step), the poller's last word, the laptop's networks
  /// as last seen, and the timer of [tick].
  int _misses = 0;
  bool _online = false;
  String? _nets;
  Timer? _timer;

  /// The wait before the next background search now.
  Duration get nextWait => backoff[(_misses - 1).clamp(0, backoff.length - 1)];

  void _set(KitLocatorState s) {
    if (_disposed) return;
    _state = s;
    _states.add(s);
  }

  /// A show opened: [auto] (kit.url auto) or [explicit] (its own address; null and not auto = no Inclusia).
  Future<void> start({required bool auto, Uri? explicit}) async {
    _run++;
    _auto = auto;
    _explicit = explicit;
    _misses = 0;
    _online = false;
    _set(KitLocatorState(auto: auto));
    _timer?.cancel();
    _timer = null;
    if (!auto && explicit == null) return;
    final every = tickEvery;
    if (auto && every != null) _timer = Timer.periodic(every, (_) => unawaited(tick()));
    try {
      _nets = _netsKey(await finder.networks());
    } on Object {
      _nets = null;
    }
    if (!auto) {
      // the show's own address: its hub_id remembered for the same-box rule
      final h = await finder.probe.probe(explicit!.host, port: explicit.hasPort ? explicit.port : 80, timeout: finder.times.probeTimeout);
      if (h != null) {
        _set(_state.copy(current: h.withVia(FoundVia.show)));
        last.write(h);
      }
      return;
    }
    await findNow();
  }

  /// Settings' Find now and the start of an auto show: last address -> announcements -> scan.
  Future<void> findNow({String why = 'find'}) async {
    if (_state.searching) return;
    final run = ++_run;
    _lastSearch = _clock();
    _set(_state.copy(searching: true, notFound: false));
    final l = last.read();
    final found = await finder.search(first: [
      if (_explicit != null) (_explicit!.authority, FoundVia.show),
      if (l != null) (l.address, FoundVia.last),
    ]);
    if (run != _run || _disposed) return;
    if (found.isEmpty) _misses++;
    log?.call('kit_search', {
      'found': [for (final h in found) h.address],
      'via': [for (final h in found) h.via.name],
      if (why != 'find') 'why': why,
      if (found.isEmpty && _auto) 'next_s': nextWait.inSeconds,
    });
    if (found.isEmpty) {
      _set(_state.copy(searching: false, notFound: true));
      return;
    }
    FoundHub? pick;
    if (found.length == 1) {
      pick = found.single;
    } else if (l?.hubId != null) {
      final same = found.where((h) => h.hubId == l!.hubId).toList();
      if (same.length == 1) pick = same.single;
    }
    // 0.54.1 (P25): a show with its own address uses only that address; any other Inclusia is offered ([use])
    if (!_auto && pick != null && pick.address != _explicit!.authority) pick = null;
    if (pick == null) {
      _set(_state.copy(searching: false, ask: found, otherBox: false));
      return;
    }
    _use(pick, moved: false);
  }

  void _use(FoundHub h, {required bool moved}) {
    _misses = 0;
    _online = true; // it just answered; the poller's views say otherwise when it stops
    last.write(h);
    _set(_state.copy(searching: false, current: h, ask: const [], otherBox: false, notFound: false));
    log?.call(moved ? 'kit_moved' : 'kit_found', {'address': h.address, 'via': h.via.name, 'hub_id': h.hubId});
    onUse(h, moved: moved);
  }

  /// The operator's yes on the question card.
  void use(FoundHub h) => _use(h, moved: false);

  /// The operator's no: the card goes; the search goes on later (0.57.5: after the longest wait, not at once).
  void dismiss() {
    _misses = backoff.length;
    _lastSearch = _clock();
    _set(_state.copy(ask: const []));
  }

  static String _netsKey(List<LocalNet> nets) => ([for (final n in nets) '${n.address}/${n.prefix}']..sort()).join(',');

  /// 0.57.5: the background search (every [tickEvery] in the app). An auto show whose Inclusia is not found, or offline
  /// (the poller's word through [onOnline]), searches again once the back-off's wait ([nextWait]) has passed since the
  /// last search, and at once when the laptop's networks changed. Found and online: nothing.
  Future<void> tick() async {
    if (_disposed || !_auto) return;
    String? nets;
    try {
      nets = _netsKey(await finder.networks());
    } on Object {
      nets = _nets;
    }
    if (_disposed || !_auto) return;
    final changed = nets != null && _nets != null && nets != _nets;
    if (nets != null) _nets = nets;
    final lost = _state.current == null || !_online;
    if (changed) {
      log?.call('kit_network_changed', {'networks': nets, 'searching': lost});
      _misses = 0;
    }
    if (!lost || _state.searching || _state.ask.isNotEmpty) return;
    final t = _lastSearch;
    if (!changed && t != null && _clock().difference(t) < nextWait) return;
    if (_state.current == null) {
      await findNow(why: changed ? 'network' : 'retry');
    } else {
      await _searchElsewhere(why: changed ? 'network' : 'offline');
    }
  }

  /// Each view of the poller: offline (its own 30 s rule) starts a search for the box elsewhere, at most once every
  /// [retry]; the same box is switched to at once, another asks. 0.54.1 (P25, bench 2026-11-11 21:33: a show at
  /// 127.0.0.1:8812 with api_sim down moved to the real hub and sent it now playing and caption lists): a show with its
  /// own address (kit.url) never moves by itself; what the search finds is only offered (one button, the operator's
  /// choice), and the offer goes when the show's own address answers again. Only a kit.url auto show switches and tells.
  Future<void> onOnline(bool online) async {
    if (_disposed) return;
    _online = online;
    if (online) {
      _misses = 0;
      if (!_auto && _state.ask.isNotEmpty) _set(_state.copy(ask: const [], otherBox: false));
      return;
    }
    if (!_auto && _explicit == null) return;
    if (_state.searching || _state.ask.isNotEmpty) return;
    final t = _lastSearch;
    if (t != null && _clock().difference(t) < nextWait) return;
    await _searchElsewhere(why: 'offline');
  }

  /// The box in use is silent: a search for it (or another) elsewhere; the same box switched to at once (auto), else
  /// offered.
  Future<void> _searchElsewhere({required String why}) async {
    final inUse = _state.current;
    final run = ++_run;
    _lastSearch = _clock();
    _set(_state.copy(searching: true));
    final found = await finder.search();
    if (run != _run || _disposed) return;
    if (found.isEmpty) _misses++;
    log?.call('kit_search', {
      'found': [for (final h in found) h.address],
      'via': [for (final h in found) h.via.name],
      'why': why,
      if (found.isEmpty) 'next_s': nextWait.inSeconds,
    });
    final d = decideMove(inUse: inUse?.address ?? _explicit?.authority, hubId: inUse?.hubId ?? last.read()?.hubId, found: found);
    switch (d) {
      case MoveSwitch(:final hub) when !_auto:
        log?.call('kit_found_other', {'found': [hub.address], 'other_box': false, 'offered': true});
        _set(_state.copy(searching: false, ask: [hub], otherBox: false));
      case MoveSwitch(:final hub):
        _use(hub, moved: true);
      case MoveAsk(:final hubs, :final otherBox):
        log?.call('kit_found_other', {'found': [for (final h in hubs) h.address], 'other_box': otherBox});
        _set(_state.copy(searching: false, ask: hubs, otherBox: otherBox));
      case MoveNone():
        _set(_state.copy(searching: false));
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    _run++;
    unawaited(_states.close());
  }
}
