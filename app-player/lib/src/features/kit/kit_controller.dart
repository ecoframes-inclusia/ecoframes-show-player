// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:player_core/player_core.dart';

/// The kit's controls (P4) as the screen sees them: AppServices runs them through the core's
/// [KitControl] (the design notes of the player "Kit controls").
abstract class KitCommands {
  /// Runs [r]; [ask] shows a question (the player's or the hub's) and answers it; [askPin] asks for
  /// the kit's PIN when the hub wants one.
  Future<KitOutcome> runKit(KitRequest r,
      {required Future<bool> Function(KitQuestion q) ask, Future<String?> Function(Msg reason)? askPin});

  /// The film on the projector (loaded, armed or held), or null: then every kit change asks first.
  String? get filmLoaded;
}

/// A profile file's text, or why it could not be read.
typedef KitProfileText = ({String? text, KitOutcome? error});

/// The kit's reads beyond the status (P9: the Profiles and Kit log panels), and saving a text the
/// operator downloads. AppServices reads the hub; the tests fake it. Every read is one request the
/// operator asked for (a panel opened, Refresh, Open): nothing here polls by itself.
abstract class KitReads {
  /// The profile library (`GET /api/v1/profiles`). Throws [KitException].
  Future<({List<({String name, int bytes})> files, String? liveSource})> profiles();

  /// A profile file (`GET /api/v1/profiles/<name>`), with the PIN when the hub asks for it.
  Future<KitProfileText> profileText(String name, {Future<String?> Function(Msg reason)? askPin});

  /// The hub's recent log lines, oldest first. Throws [KitException].
  Future<List<({int ms, String level, String tag, String msg})>> hubLogLines({int n = 300});

  /// The hub's whole log of this boot. Throws [KitException].
  Future<String> hubLogText();

  /// Saves [text] where the operator chooses (the system's Save dialog), [name] suggested; the path,
  /// or null when cancelled.
  Future<String?> saveText(String name, String text);

  /// api_sim only: the touchscreen's tap on a hub confirmation.
  Future<void> simHubConfirm(int id, {required bool confirm});
}

/// The kit panels' state: the core's [KitView]s, what they keep between snapshots (the meters' peak
/// holds, the transmitters' rates: P9), and the controls' last word.
/// 0.49.0 (P15, item 25): the show's Inclusia, found by itself (player_core's KitLocator behind it).
abstract class KitFinding implements Listenable {
  KitLocatorState get state;
  Future<void> findNow();
  void use(FoundHub hub);
  void dismiss();
}

class KitController extends ChangeNotifier {
  KitController(KitView initial, Stream<KitView>? views,
      {this.commands, this.reads, Stream<Msg>? notices, DateTime Function()? clock, this.finding, this.readInfo})
      : _view = initial,
        _clock = clock ?? DateTime.now {
    _derive(initial, settled: true);
    _sub = views?.listen((v) {
      _view = v;
      _derive(v);
      notifyListeners();
    });
    _noticeSub = notices?.listen((n) => note(n, ok: true));
  }

  StreamSubscription<KitView>? _sub;
  StreamSubscription<Msg>? _noticeSub;
  KitView _view;

  /// 0.51.1 (P17b, control-api.md "The hub's stereo capacity"): reads `info` again; a film's plan asks for it first.
  final Future<void> Function()? readInfo;
  Future<void> refreshInfo() async => readInfo?.call();

  /// Null: the controls are off (the tests of other features, `--smoke`).
  final KitCommands? commands;

  /// Null: no profile library or log reads (the tests of other features, `--smoke`).
  final KitReads? reads;

  KitView get view => _view;

  /// 0.49.0 (P15, item 28): the meters from the laptop's own PCM tap (about 30 a second), by USB channel; null without
  /// the tap (no mpv16, a laptop output, a rehearsal): the hub's meters then, as before.
  final localMeters = ValueNotifier<List<MeterView>?>(null);

  /// 0.49.0 (P15, spec item 6): the hub's listener reports (the phones per version), null without them.
  ListenersView? get listeners => _listeners;
  ListenersView? _listeners;
  set listeners(ListenersView? l) {
    _listeners = l;
    _derive(_view);
    notifyListeners();
  }

  /// 0.49.0 (P15, item 25): Inclusia found by itself (Find now, the question card); null = none (tests, --smoke).
  final KitFinding? finding;

  /// The meters' hold lines and the counters' rates, by the hub's clock (P9).
  final derived = HubDerived();

  final DateTime Function() _clock;

  /// 0.47.0 (P13): the Inclusia panel's content (rows, status lines, problems) of the last view.
  InclusiaView get inclusia => _inclusia;
  InclusiaView _inclusia = const InclusiaView();

  /// 0.47.0 (P13, spec item 14c): the problems shown (after 3 s) and the recovered notes.
  final calm = CalmBoard();
  final _silence = ChannelSilence();

  /// Set by the app: a film plays ("silent N s" counts only then).
  bool filmPlaying = false;

  /// 0.47.0 (P13, our item 16): how versions are named, in the operator's language (the app sets it with
  /// its words; a change takes effect at once, without telling the listeners: the screen is building anyway).
  VersionLabel get label => _label;
  VersionLabel _label = (lang, kind, name) => name;
  set label(VersionLabel l) {
    if (l == _label) return;
    _label = l;
    _derive(_view);
  }

  void _derive(KitView v, {bool settled = false}) {
    final h = v.hub;
    if (h != null && v.online) derived.update(h);
    if (!v.configured) {
      _inclusia = const InclusiaView();
      calm.update(const [], _clock());
      return;
    }
    final now = _clock();
    var iv = inclusiaViewOf(v, label: _label, listeners: _listeners);
    final silent = _silence.update(iv.rows, now, filmPlaying: filmPlaying && v.online);
    if (silent.values.any((d) => d >= silentAfter)) iv = inclusiaViewOf(v, silentFor: silent, label: _label, listeners: _listeners);
    _inclusia = iv;
    calm.update(iv.troubles, now, settled: settled);
  }

  /// 0.47.0 (P13): the problems again at [clock]'s time without a new view (a problem shows once it lasted 3 s
  /// even when the hub's status does not change: the screen's tick calls it).
  void tick() {
    final before = calm.shown.length;
    calm.update(_inclusia.troubles, _clock());
    if (calm.shown.length != before) notifyListeners();
  }

  /// P11s: the loaded film's planned names on the hub's broadcasts and their state (the Inclusia
  /// panel); null = none.
  NamesPlan? get planned => _planned;
  NamesPlan? _planned;
  String? _plannedKey;

  /// Keeps [p] (listeners hear only a change).
  void setPlanned(NamesPlan? p) {
    final key = p == null ? null : jsonEncode([p.title, for (final n in p.names) n.toJson(), p.unplaced, p.why?.code]);
    if (key == _plannedKey) return;
    _plannedKey = key;
    _planned = p;
    notifyListeners();
  }

  /// P11v (ADR-0023): the laptop encoder service's newest status (null = off or not running).
  EncoderReport? get encoder => _encoder;
  EncoderReport? _encoder;
  String? _encoderKey;

  /// Keeps [r] (listeners hear only a change the panel shows).
  void setEncoder(EncoderReport? r) {
    final key = r == null
        ? null
        : jsonEncode([r.state, r.why, r.hubPresent, r.hubCode, for (final s in r.streams) [s.stream, s.sending, s.want, s.standby, s.source.wire, s.health.wire, s.sent ~/ 50]]);
    if (key == _encoderKey) return;
    _encoderKey = key;
    _encoder = r;
    notifyListeners();
  }

  /// A request is on its way (the buttons wait).
  bool get busy => _busy;
  var _busy = false;

  /// The controls' last result for the operator (null = none; shown in the operator's language), and
  /// whether it went well.
  Msg? get notice => _notice;
  bool get noticeOk => _noticeOk;
  Msg? _notice;
  var _noticeOk = true;

  /// The panel the last result belongs to (P9: each kit panel shows its own; null = the Kit panel's).
  String? get noticeFrom => _noticeFrom;
  String? _noticeFrom;

  /// [text]: a [Msg], or a String already in the operator's language.
  void note(Object? text, {bool ok = true, String? from}) {
    _notice = text == null ? null : (text is Msg ? text : Msg('text', '$text'));
    _noticeOk = ok;
    _noticeFrom = from;
    notifyListeners();
  }

  /// Runs [r] (one at a time) and keeps its result as the [notice] of [from].
  Future<KitOutcome?> run(KitRequest r,
      {required Future<bool> Function(KitQuestion q) ask, Future<String?> Function(Msg reason)? askPin, String? from}) async {
    final c = commands;
    if (c == null || _busy) return null;
    _busy = true;
    _notice = null;
    _noticeFrom = from;
    notifyListeners();
    try {
      final o = await c.runKit(r, ask: ask, askPin: askPin);
      _notice = o.msg;
      _noticeOk = o.ok || o.kind == KitOutcomeKind.declined;
      _noticeFrom = from;
      return o;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    unawaited(_noticeSub?.cancel());
    super.dispose();
  }
}
