// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, our items 26b and 26, 2026-10-27/28, after the screening test where DHCP gave the Epson the
/// hub's old address .7 and PJLink stayed silent): the Show Player finds the projector on the network by itself, as
/// it finds Inclusia (item 25, kit/hub_finder.dart):
///
///  1. the projector remembered (per venue, BY SERIAL: its last address asked first, the serial checked);
///  2. a PJLink class 2 search: `%2SRCH` broadcast on UDP 4352, answered `%2ACKN=<MAC>` by class 2 projectors;
///  3. the laptop's network(s) (at most 1022 addresses, else the /24) asked on TCP 4352 for the PJLink greeting.
///
/// Each answer is asked who it is (INF1 maker, INF2 model, NAME, CLSS; class 2 SNUM serial and the input's own name).
/// Identity = the serial (SNUM), else the MAC (ACKN), else NAME + INF1 + INF2. Pairing ([pairWithScreen]): the HDMI
/// display's maker (EDID `SEC` / `EPSON PJ`) against INF1 (`EPSON`). EXACTLY ONE MATCH = use it and tell, with Undo;
/// several or none = a list with Identify (a short AV mute blink). SWITCH AND TELL when the same projector answers at
/// a new address; a different one only after a click. Never a power or input command here, and no network scan and no
/// Identify while a film is loaded (only the remembered address and the class 2 search, which change nothing).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../kit/hub_finder.dart' show LocalNet, localNetworks, scanHosts;
import '../msg.dart';
import '../show/show.dart' show PjlinkConfig;
import 'pjlink.dart';
import 'screen_identity.dart';

/// How a projector was found.
enum ProjectorVia {
  /// The show file's own address.
  show,

  /// The address the remembered projector had last time (venue or laptop).
  last,

  /// It answered the class 2 search (SRCH).
  search,

  /// The scan of the laptop's network on TCP 4352.
  scan,
}

/// A projector that answered PJLink.
class FoundProjector {
  const FoundProjector({
    required this.host,
    this.port = 4352,
    this.maker = '',
    this.model = '',
    this.name = '',
    this.serial = '',
    this.mac = '',
    this.cls = '',
    this.input = '',
    this.inputName = '',
    this.needsPassword = false,
    this.via = ProjectorVia.scan,
  });

  final String host;
  final int port;

  /// PJLink INF1 (`EPSON`), INF2 (`EPSON L530U`), NAME (set by the venue), CLSS (`1`, `2`).
  final String maker;
  final String model;
  final String name;
  final String cls;

  /// Class 2 SNUM (`X9PX290156L`); empty from a class 1 projector.
  final String serial;

  /// From the class 2 search's ACKN (`00:26:ab:12:34:56`, lower case); empty when not known.
  final String mac;

  /// The input shown now (`32`) and its own name (class 2 INNM: `HDMI1`); empty when not known (standby).
  final String input;
  final String inputName;

  /// It greets with PJLINK 1 and the show's password is missing or wrong: who it is stays unknown.
  final bool needsPassword;
  final ProjectorVia via;

  String get address => port == 4352 ? host : '$host:$port';

  /// The identity: `sn:<serial>`, else `mac:<mac>`, else `id:<name>|<maker>|<model>` (empty when nothing is known).
  String get identityKey => projectorKey(serial: serial, mac: mac, name: name, maker: maker, model: model);

  /// `EPSON L530U` (the model already names the maker on most), else the maker, else the address.
  String get label {
    final m = model.trim(), k = maker.trim();
    if (m.isEmpty) return k.isEmpty ? address : k;
    return k.isEmpty || m.toLowerCase().startsWith(k.toLowerCase()) ? m : '$k $m';
  }

  FoundProjector copyWith({String? mac, ProjectorVia? via, String? host, int? port}) => FoundProjector(
      host: host ?? this.host,
      port: port ?? this.port,
      maker: maker,
      model: model,
      name: name,
      serial: serial,
      mac: mac ?? this.mac,
      cls: cls,
      input: input,
      inputName: inputName,
      needsPassword: needsPassword,
      via: via ?? this.via);

  Map<String, Object?> toJson() => {
        'address': address,
        if (maker.isNotEmpty) 'maker': maker,
        if (model.isNotEmpty) 'model': model,
        if (name.isNotEmpty) 'name': name,
        if (serial.isNotEmpty) 'serial': serial,
        if (mac.isNotEmpty) 'mac': mac,
      };

  @override
  String toString() => '$label at $address (${via.name}${serial.isEmpty ? '' : ', $serial'})';
}

/// The identity key of [projectorKey]'s rule.
String projectorKey({String serial = '', String mac = '', String name = '', String maker = '', String model = ''}) {
  if (serial.trim().isNotEmpty) return 'sn:${serial.trim()}';
  if (mac.trim().isNotEmpty) return 'mac:${mac.trim().toLowerCase()}';
  if (name.isEmpty && maker.isEmpty && model.isEmpty) return '';
  return 'id:${name.trim()}|${maker.trim()}|${model.trim()}';
}

/// The projector remembered per venue (the venue preset's `projector.remembered`, else the laptop's
/// `projector-found.json`): its identity and the address it had.
class RememberedProjector {
  const RememberedProjector({this.address = '', this.serial = '', this.mac = '', this.name = '', this.maker = '', this.model = ''});

  final String address;
  final String serial;
  final String mac;
  final String name;
  final String maker;
  final String model;

  String get identityKey => projectorKey(serial: serial, mac: mac, name: name, maker: maker, model: model);

  factory RememberedProjector.of(FoundProjector p) =>
      RememberedProjector(address: p.address, serial: p.serial, mac: p.mac, name: p.name, maker: p.maker, model: p.model);

  static RememberedProjector? fromJson(Object? j) {
    if (j is! Map) return null;
    String s(String k) => j[k] is String ? j[k] as String : '';
    final r = RememberedProjector(address: s('address'), serial: s('serial'), mac: s('mac'), name: s('name'), maker: s('maker'), model: s('model'));
    return r.address.isEmpty && r.identityKey.isEmpty ? null : r;
  }

  Map<String, Object?> toJson() => {
        if (address.isNotEmpty) 'address': address,
        if (serial.isNotEmpty) 'serial': serial,
        if (mac.isNotEmpty) 'mac': mac,
        if (name.isNotEmpty) 'name': name,
        if (maker.isNotEmpty) 'maker': maker,
        if (model.isNotEmpty) 'model': model,
      };
}

// ---- asking one address ----------------------------------------------------------------------------------

/// Asks one address who it is (PJLink on TCP), and blinks it (Identify).
abstract class ProjectorProbe {
  /// Null when nothing PJLink answers there.
  Future<FoundProjector?> identify(String host, {int port = 4352, String? password, Duration timeout = const Duration(seconds: 2)});

  /// Identify: AV mute on, [hold], off (`AVMT 31`, `AVMT 30`); null = done, else why not (standby: ERR3).
  Future<Msg?> blink(FoundProjector p, {String? password, Duration hold = const Duration(milliseconds: 1500)});
}

/// The real one: a [PjlinkClient] per address (127.0.0.1 simulators in the tests).
class PjlinkProjectorProbe implements ProjectorProbe {
  const PjlinkProjectorProbe();

  @override
  Future<FoundProjector?> identify(String host, {int port = 4352, String? password, Duration timeout = const Duration(seconds: 2)}) async {
    final c = PjlinkClient(host, port: port, password: password, timeout: timeout);
    List<PjlinkReply> r;
    try {
      r = await c.run(const [PjlinkCommand.projectorClass, PjlinkCommand.maker, PjlinkCommand.model, PjlinkCommand.projectorName, PjlinkCommand.input]);
    } on PjlinkException catch (e) {
      // a PJLink projector that wants a password we do not have (or not this one)
      if (e.msg.code == 'projector.password_needed' || e.msg.code == 'projector.auth_failed') {
        return FoundProjector(host: host, port: port, needsPassword: true);
      }
      return null;
    }
    String v(String n) => r.where((x) => x.command.name == n).firstOrNull?.value?.trim() ?? '';
    final cls = v('CLSS');
    final input = PjlinkInput.valid(v('INPT')) ? v('INPT') : '';
    var serial = '', inputName = '';
    if (cls == '2') {
      try {
        final r2 = await c.run([PjlinkCommand.serialNumber, if (input.isNotEmpty) PjlinkCommand.inputName(input)]);
        for (final x in r2) {
          if (!x.ok) continue;
          if (x.command.name == 'SNUM') serial = (x.value ?? '').trim();
          if (x.command.name == 'INNM') inputName = (x.value ?? '').trim();
        }
      } on PjlinkException {
        // who it is stays the class 1 words
      }
    }
    return FoundProjector(
        host: host, port: port, cls: cls, maker: v('INF1'), model: v('INF2'), name: v('NAME'), input: input, inputName: inputName, serial: serial);
  }

  @override
  Future<Msg?> blink(FoundProjector p, {String? password, Duration hold = const Duration(milliseconds: 1500)}) async {
    final c = PjlinkClient(p.host, port: p.port, password: password, timeout: const Duration(seconds: 3));
    try {
      final on = await c.send(PjlinkCommand.avMuteSet(true));
      if (on.error == 3) {
        return Msg('projector.identify_standby', 'The projector at ${p.address} is in standby or warming up: it cannot blink now', {'address': p.address});
      }
      if (!on.ok) return on.problem;
      await Future<void>.delayed(hold);
      final off = await c.send(PjlinkCommand.avMuteSet(false));
      return off.ok ? null : off.problem;
    } on PjlinkException catch (e) {
      return e.msg;
    }
  }
}

// ---- the class 2 search (UDP 4352) -----------------------------------------------------------------------

/// One answer to `%2SRCH`: who sent it and its MAC.
typedef SrchAnswer = ({String host, String mac});

/// `%2ACKN=00:26:AB:12:34:56` -> the MAC in lower case; null when it is not an ACKN.
String? parseAckn(String text) {
  final m = RegExp(r'^%2ACKN=([0-9A-Fa-f]{2}(?:[:-][0-9A-Fa-f]{2}){5})\s*$').firstMatch(text.trim());
  return m?[1]!.replaceAll('-', ':').toLowerCase();
}

/// Sends the class 2 search and collects the answers.
abstract class SrchSource {
  Future<List<SrchAnswer>> search(Duration wait);
}

/// The real one: `%2SRCH\r` broadcast on UDP 4352 (255.255.255.255 and each network's /24 broadcast), the answers
/// collected for [search]'s wait. Bound to port 4352 where it can be (PJLink sends ACKN to the sender's port 4352,
/// UNCONFIRMED), else any port.
class UdpSrchSource implements SrchSource {
  UdpSrchSource({Future<List<LocalNet>> Function()? networks}) : networks = networks ?? localNetworks;

  final Future<List<LocalNet>> Function() networks;

  @override
  Future<List<SrchAnswer>> search(Duration wait) async {
    RawDatagramSocket s;
    try {
      s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 4352, reuseAddress: true);
    } on SocketException {
      try {
        s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      } on SocketException {
        return const [];
      }
    }
    final out = <String, SrchAnswer>{};
    try {
      s.broadcastEnabled = true;
      s.listen((ev) {
        if (ev != RawSocketEvent.read) return;
        final d = s.receive();
        if (d == null) return;
        final mac = parseAckn(latin1.decode(d.data, allowInvalid: true));
        if (mac != null) out[d.address.address] = (host: d.address.address, mac: mac);
      });
      final msg = latin1.encode('%2SRCH\r');
      final targets = <String>{'255.255.255.255'};
      for (final n in await networks()) {
        final p = n.address.split('.');
        if (p.length == 4) targets.add('${p[0]}.${p[1]}.${p[2]}.255');
      }
      for (final t in targets) {
        try {
          s.send(msg, InternetAddress(t), 4352);
        } on Object {
          // a network without broadcast: the others still go
        }
      }
      await Future<void>.delayed(wait);
    } finally {
      s.close();
    }
    return out.values.toList();
  }
}

// ---- the search --------------------------------------------------------------------------------------------

class ProjectorFinderTimes {
  const ProjectorFinderTimes({
    this.srchWait = const Duration(seconds: 2),
    this.probeTimeout = const Duration(seconds: 2),
    this.scanTimeout = const Duration(milliseconds: 600),
    this.scanParallel = 64,
  });

  /// How long the class 2 search's answers are collected (the spec's 30 s window is too long for a 5-10 s search:
  /// a projector on the same network answers at once).
  final Duration srchWait;
  final Duration probeTimeout;
  final Duration scanTimeout;
  final int scanParallel;
}

/// One search: the given addresses first, then the class 2 search, then the scan.
class ProjectorFinder {
  ProjectorFinder({required this.probe, required this.srch, Future<List<LocalNet>> Function()? networks, this.times = const ProjectorFinderTimes()})
      : networks = networks ?? localNetworks;

  final ProjectorProbe probe;
  final SrchSource srch;
  final Future<List<LocalNet>> Function() networks;
  final ProjectorFinderTimes times;

  /// The projectors that answer. [first]: addresses tried before anything else (the show's, the remembered one's);
  /// [wanted]: the identity looked for (a first address that answers with another identity does not stop the search);
  /// [scan] false: no scan of the network (a film is loaded). [password]: the show's PJLink password.
  Future<List<FoundProjector>> search(
      {List<(String, ProjectorVia)> first = const [], String wanted = '', String? password, bool scan = true}) async {
    final found = <String, FoundProjector>{};
    for (final (addr, via) in first) {
      final a = _hostPort(addr);
      if (a == null || found.containsKey(a.$1)) continue;
      final p = await probe.identify(a.$1, port: a.$2, password: password, timeout: times.probeTimeout);
      if (p == null) continue;
      found[a.$1] = p.copyWith(via: via);
      if (wanted.isEmpty || p.identityKey == wanted) return found.values.toList();
    }
    final answers = await srch.search(times.srchWait);
    for (final a in answers) {
      if (found.containsKey(a.host)) {
        found[a.host] = found[a.host]!.copyWith(mac: a.mac);
        continue;
      }
      final p = await probe.identify(a.host, password: password, timeout: times.probeTimeout);
      found[a.host] = (p ?? FoundProjector(host: a.host)).copyWith(mac: a.mac, via: ProjectorVia.search);
    }
    if (answers.isNotEmpty || !scan) return _sorted(found.values);
    for (final n in await networks()) {
      for (final p in await _scan([for (final h in scanHosts(n)) if (!found.containsKey(h)) h], password)) {
        found[p.host] = p;
      }
    }
    return _sorted(found.values);
  }

  static List<FoundProjector> _sorted(Iterable<FoundProjector> l) => l.toList()..sort((a, b) => _ipOrder(a.host).compareTo(_ipOrder(b.host)));

  static int _ipOrder(String h) {
    final p = h.split('.').map(int.tryParse).toList();
    if (p.length != 4 || p.any((x) => x == null)) return 0;
    return (p[0]! << 24) | (p[1]! << 16) | (p[2]! << 8) | p[3]!;
  }

  Future<List<FoundProjector>> _scan(List<String> hosts, String? password) async {
    final found = <FoundProjector>[];
    var next = 0;
    Future<void> worker() async {
      while (next < hosts.length) {
        final host = hosts[next++];
        final p = await probe.identify(host, password: password, timeout: times.scanTimeout);
        if (p != null) found.add(p.copyWith(via: ProjectorVia.scan));
      }
    }

    await Future.wait(List.generate(times.scanParallel, (_) => worker()));
    return found;
  }
}

/// "192.168.1.61" or "192.168.1.61:4352" (a name too); null when empty or "auto".
(String, int)? _hostPort(String text) {
  final t = text.trim();
  if (t.isEmpty || t == 'auto') return null;
  final m = RegExp(r'^(.+?)(?::(\d{1,5}))?$').firstMatch(t)!;
  final port = m[2] == null ? 4352 : int.parse(m[2]!);
  return port < 1 || port > 65535 ? null : (m[1]!, port);
}

/// The found projectors that pair with the HDMI display [screen] by maker (EDID `SEC`/`EPSON PJ` against INF1
/// `EPSON`); all of them when the display is not known or none pairs.
({List<FoundProjector> paired, bool byScreen}) pairWithScreen(List<FoundProjector> found, ScreenIdentity? screen,
    {Map<String, String> extraCodes = const {}}) {
  if (screen == null || screen.isEmpty) return (paired: found, byScreen: false);
  final same = [for (final p in found) if (sameMaker(screen, p.maker, extraCodes: extraCodes)) p];
  return same.isEmpty ? (paired: found, byScreen: false) : (paired: same, byScreen: true);
}

// ---- remembered, per venue on this laptop -------------------------------------------------------------------

/// `<state>/projector-found.json`: the projector used last per venue (`""` = a show without a venue).
class ProjectorMemory {
  ProjectorMemory(this.file);
  final String file;

  Map<String, Object?> _all() {
    try {
      final j = jsonDecode(File(file).readAsStringSync());
      return j is Map<String, Object?> && j['venues'] is Map<String, Object?> ? j['venues'] as Map<String, Object?> : {};
    } on Object {
      return {};
    }
  }

  RememberedProjector? read(String venue) => RememberedProjector.fromJson(_all()[venue]);

  void write(String venue, RememberedProjector r) {
    final all = _all()..[venue] = r.toJson();
    try {
      File(file)
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(const JsonEncoder.withIndent('  ').convert({'venues': all}));
    } on FileSystemException {
      // not remembered: the next start searches a little longer
    }
  }
}

// ---- the locator: the show's projector, found and followed ------------------------------------------------

/// What the locator knows now (the Projector panel's line, Settings > Picture and projector, the list with Identify).
class ProjectorLocatorState {
  const ProjectorLocatorState({
    this.searching = false,
    this.current,
    this.previous,
    this.told,
    this.ask = const [],
    this.notFound = false,
    this.auto = false,
    this.byScreen = false,
    this.blinking,
    this.blinkProblem,
  });

  final bool searching;

  /// The projector in use and how it was found.
  final FoundProjector? current;

  /// The projector (or none: an empty host) before the last automatic choice: what Undo goes back to.
  final FoundProjector? previous;

  /// The calm line about the last automatic choice (found and used, moved); null = nothing to tell (or told and
  /// dismissed).
  final Msg? told;

  /// Projectors to choose from (several, or none paired with the HDMI display, or a different one).
  final List<FoundProjector> ask;

  /// The last search found no projector.
  final bool notFound;

  /// The show's PJLink host is auto.
  final bool auto;

  /// [ask] was narrowed to the HDMI display's maker.
  final bool byScreen;

  /// The address blinking now (Identify) and the last Identify's problem.
  final String? blinking;
  final Msg? blinkProblem;

  bool get canUndo => told != null;

  ProjectorLocatorState copy({
    bool? searching,
    FoundProjector? current,
    bool clearCurrent = false,
    FoundProjector? previous,
    bool clearPrevious = false,
    Msg? told,
    bool clearTold = false,
    List<FoundProjector>? ask,
    bool? notFound,
    bool? byScreen,
    String? blinking,
    bool clearBlinking = false,
    Msg? blinkProblem,
    bool clearBlinkProblem = false,
  }) =>
      ProjectorLocatorState(
        searching: searching ?? this.searching,
        current: clearCurrent ? null : current ?? this.current,
        previous: clearPrevious ? null : previous ?? this.previous,
        told: clearTold ? null : told ?? this.told,
        ask: ask ?? this.ask,
        notFound: notFound ?? this.notFound,
        auto: auto,
        byScreen: byScreen ?? this.byScreen,
        blinking: clearBlinking ? null : blinking ?? this.blinking,
        blinkProblem: clearBlinkProblem ? null : blinkProblem ?? this.blinkProblem,
      );
}

/// Finds the show's projector at program start and whenever a show opens (never a scan while a film is loaded),
/// follows the SAME projector (by serial) to a new address, uses a different one only after the operator's click.
class ProjectorLocator {
  ProjectorLocator({
    required this.finder,
    required this.memory,
    required this.onUse,
    this.onRemember,
    this.log,
    this.filmLoaded,
    this.retry = const Duration(seconds: 30),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final ProjectorFinder finder;
  final ProjectorMemory memory;

  /// Use [p] (null = none: Undo of a first automatic choice): [moved] = the same projector at a new address.
  final void Function(FoundProjector? p, {required bool moved}) onUse;

  /// The projector used for [venue] (the venue preset keeps it too, when the show has one).
  final void Function(String venue, RememberedProjector r)? onRemember;
  final void Function(String type, Map<String, Object?> data)? log;

  /// A film is loaded (playing, paused or armed): no scan, no Identify, no new choice offered.
  final bool Function()? filmLoaded;
  final Duration retry;
  final DateTime Function() _clock;

  final _states = StreamController<ProjectorLocatorState>.broadcast();
  Stream<ProjectorLocatorState> get states => _states.stream;
  ProjectorLocatorState _state = const ProjectorLocatorState();
  ProjectorLocatorState get state => _state;

  bool _auto = false;
  String? _explicit;
  String? _password;
  String _venue = '';
  RememberedProjector? _venueRemembered;
  ScreenIdentity? _screen;
  Map<String, String> _extraCodes = const {};
  DateTime? _lastSearch;
  int _run = 0;
  bool _disposed = false;

  bool get _film => filmLoaded?.call() ?? false;

  void _set(ProjectorLocatorState s) {
    if (_disposed) return;
    _state = s;
    _states.add(s);
  }

  RememberedProjector? get _remembered => _venueRemembered ?? memory.read(_venue);

  /// A show opened (or the program started): [auto] (projector.pjlink.host auto) or [explicit] (its own address;
  /// null and not auto = no projector control: nothing is searched). [venue]: the venue's id ('' = none) and
  /// [venueRemembered] its preset's projector; [screen]: the projector display's EDID identity (for the pairing);
  /// [extraCodes]: the profiles' EDID maker codes.
  Future<void> start({
    required bool auto,
    String? explicit,
    String? password,
    String venue = '',
    RememberedProjector? venueRemembered,
    ScreenIdentity? screen,
    Map<String, String> extraCodes = const {},
  }) async {
    _run++;
    _auto = auto;
    _explicit = explicit;
    _password = password;
    _venue = venue;
    _venueRemembered = venueRemembered;
    _screen = screen;
    _extraCodes = extraCodes;
    _set(ProjectorLocatorState(auto: auto));
    if (!auto && explicit == null) return;
    await findNow();
  }

  /// The projector display changed (a renumbering, a new screen_id).
  set screen(ScreenIdentity? s) => _screen = s;

  /// Settings' and the panel's Find now, and the start: remembered -> class 2 search -> scan (no scan during a film).
  Future<void> findNow() async {
    if (_state.searching || (!_auto && _explicit == null)) return;
    final run = ++_run;
    _lastSearch = _clock();
    _set(_state.copy(searching: true, notFound: false, clearBlinkProblem: true));
    final r = _remembered;
    final wanted = r?.identityKey ?? '';
    final found = await finder.search(first: [
      if (_explicit != null) (_explicit!, ProjectorVia.show),
      if (r != null && r.address.isNotEmpty) (r.address, ProjectorVia.last),
    ], wanted: wanted, password: _password, scan: !_film);
    if (run != _run || _disposed) return;
    log?.call('projector_search', {
      'found': [for (final p in found) p.address],
      'via': [for (final p in found) p.via.name],
      if (wanted.isNotEmpty) 'wanted': wanted,
    });
    if (found.isEmpty) {
      _set(_state.copy(searching: false, notFound: true, ask: const []));
      return;
    }
    // the show's own address answering: used as it is (its identity remembered)
    final own = found.where((p) => p.via == ProjectorVia.show).firstOrNull;
    if (own != null && (wanted.isEmpty || own.identityKey == wanted || own.identityKey.isEmpty)) {
      _use(own, moved: false, tell: false);
      return;
    }
    // the remembered projector (by serial), wherever it is now
    if (wanted.isNotEmpty) {
      final same = found.where((p) => p.identityKey == wanted).toList();
      if (same.length == 1) {
        final moved = r!.address.isNotEmpty && same.single.address != r.address;
        _use(same.single, moved: moved, tell: true);
        return;
      }
    }
    if (_film) {
      // a choice is offered only when no film is loaded
      _set(_state.copy(searching: false));
      return;
    }
    final pair = pairWithScreen(found, _screen, extraCodes: _extraCodes);
    final usable = [for (final p in pair.paired) if (!p.needsPassword || p.identityKey.isNotEmpty) p];
    if (usable.length == 1 && found.length == 1 || (pair.byScreen && pair.paired.length == 1)) {
      _use(pair.paired.single, moved: false, tell: true, byScreen: pair.byScreen);
      return;
    }
    _set(_state.copy(searching: false, ask: pair.paired, byScreen: pair.byScreen));
  }

  void _use(FoundProjector p, {required bool moved, required bool tell, bool? byScreen}) {
    final prev = _state.current;
    final r = RememberedProjector.of(p);
    if (p.identityKey.isNotEmpty) {
      memory.write(_venue, r);
      onRemember?.call(_venue, r);
      _venueRemembered = _venueRemembered == null ? null : r;
    }
    final told = !tell
        ? null
        : moved
            ? Msg('projector.moved', 'Projector moved to ${p.address}', {'address': p.address, 'label': p.label})
            : Msg('projector.found_using', 'Projector found: ${p.label} at ${p.address}${p.inputName.isEmpty ? '' : ' (${p.inputName})'}, using it',
                {'label': p.label, 'address': p.address, 'input': p.inputName});
    _set(ProjectorLocatorState(
      auto: _auto,
      current: p,
      previous: prev,
      told: told,
      byScreen: byScreen ?? _state.byScreen,
    ));
    log?.call(moved ? 'projector_moved' : 'projector_found', {'address': p.address, 'via': p.via.name, ...p.toJson()});
    onUse(p, moved: moved);
  }

  /// The operator's click on the list (a different projector included).
  void use(FoundProjector p) => _use(p, moved: false, tell: false);

  /// Undo of the last automatic choice: the projector before it (or none).
  void undo() {
    if (!_state.canUndo) return;
    final back = _state.previous;
    log?.call('projector_undo', {'from': _state.current?.address, 'to': back?.address});
    _set(ProjectorLocatorState(auto: _auto, current: back, byScreen: _state.byScreen));
    onUse(back, moved: false);
  }

  /// The calm line read: it goes (Undo with it).
  void dismissTold() => _set(_state.copy(clearTold: true, clearPrevious: true));

  /// The operator's no on the list: it goes; the search goes on at the next start or Find now.
  void dismiss() => _set(_state.copy(ask: const []));

  /// Identify: a short AV mute blink on [p]; never while a film is loaded.
  Future<void> identify(FoundProjector p) async {
    if (_film) {
      _set(_state.copy(blinkProblem: const Msg('projector.identify_film', 'Identify waits: a film is loaded (it would darken a projector)')));
      return;
    }
    if (_state.blinking != null) return;
    _set(_state.copy(blinking: p.address, clearBlinkProblem: true));
    final why = await finder.probe.blink(p, password: _password);
    log?.call('projector_identify', {'address': p.address, if (why != null) 'code': why.code});
    if (why == null) {
      _set(_state.copy(clearBlinking: true));
    } else {
      _set(_state.copy(clearBlinking: true, blinkProblem: why));
    }
  }

  /// Each view of the control: the projector in use stopped answering (the control's own offline rule) starts a search
  /// for the SAME projector elsewhere, at most once every [retry]; during a film only its last address and the class 2
  /// search (nothing is scanned, nothing else offered); it is switched to at once (switch and tell), another one is
  /// offered only after the film.
  Future<void> onOnline(bool online) async {
    if (online || _disposed || _state.searching) return;
    final inUse = _state.current;
    if (inUse == null || inUse.identityKey.isEmpty) return;
    final t = _lastSearch;
    if (t != null && _clock().difference(t) < retry) return;
    final run = ++_run;
    _lastSearch = _clock();
    _set(_state.copy(searching: true));
    final film = _film;
    final found = await finder.search(wanted: inUse.identityKey, password: _password, scan: !film);
    if (run != _run || _disposed) return;
    final same = [for (final p in found) if (p.identityKey == inUse.identityKey && p.address != inUse.address) p];
    if (same.length == 1) {
      _use(same.single, moved: true, tell: true);
      return;
    }
    final others = [for (final p in found) if (p.identityKey != inUse.identityKey) p];
    _set(_state.copy(searching: false, ask: film || others.isEmpty ? _state.ask : others));
  }

  void dispose() {
    _disposed = true;
    _run++;
    unawaited(_states.close());
  }
}

/// How the pre-show check says the projector was found (or how to fix it when it was not).
Msg? projectorFoundMsg(ProjectorLocatorState s, {List<Msg> fixes = const []}) {
  final c = s.current;
  if (c != null) {
    final how = switch (c.via) {
      ProjectorVia.show => "the show's address",
      ProjectorVia.last => 'the address of last time',
      ProjectorVia.search => 'the PJLink search',
      ProjectorVia.scan => 'a search of the network',
    };
    return Msg('check.projector_found.ok', '${c.label} at ${c.address}${c.serial.isEmpty ? '' : ' (serial ${c.serial})'}, found by $how',
        {'label': c.label, 'address': c.address, 'serial': c.serial, 'via': c.via.name});
  }
  if (s.notFound) {
    return Msg(
        'check.projector_found.none',
        'no projector answered PJLink on this network${fixes.isEmpty ? '' : ': ${fixes.map((f) => f.en).join('; ')}'}',
        {'fixes': [for (final f in fixes) f.toJson()]});
  }
  if (s.ask.isNotEmpty) {
    return Msg('check.projector_found.choose', '${s.ask.length} projectors answer: choose one in the Projector panel', {'n': s.ask.length});
  }
  return null;
}

/// 0.49.0 (P15, item 26): `projector.pjlink.host` "auto" (an addition, like kit.url auto): the projector is found by
/// itself; an older player reads it as a name that does not resolve (the panel says the projector does not answer).
extension PjlinkAuto on PjlinkConfig {
  bool get isAuto => host.trim().toLowerCase() == 'auto';

  /// The show's explicit address as the finder takes it (`host` or `host:port`); null when auto.
  String? get explicitAddress => isAuto ? null : (port == PjlinkConfig.defaultPort ? host : '$host:$port');

  /// The same settings for the projector found at [host]:[port].
  PjlinkConfig at(String host, int port) =>
      PjlinkConfig(host: host, port: port, password: password, powerOnAtArm: powerOnAtArm, timeoutMs: timeoutMs, pollS: pollS, extra: extra);
}

/// The venue preset's remembered projector (`projector.remembered`, an addition to venue files version 1).
const venueRememberedKey = 'projector.remembered';
