// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, items 26, 26b, 27): the app's [ProjectorFinding]: the core's [ProjectorLocator] (found by itself at
/// program start and whenever a show opens, followed by serial, a list with Identify), the profile library (shipped +
/// imported) and Test each function with its report. AppServices makes one and tells it the show ([start]), the
/// projector control's views ([viewChanged]) and the projector display ([screen]).
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:player_core/player_core.dart';

import 'projector_controller.dart';

class ProjectorFindingService extends ChangeNotifier implements ProjectorFinding {
  ProjectorFindingService({
    required this.library,
    required this.memory,
    required this.filmLoaded,
    required this.onUse,
    this.onRemember,
    this.log,
    this.reportDir,
    this.pickPack,
    this.readDisplays,
    ProjectorFinder? finder,
  }) : finder = finder ?? ProjectorFinder(probe: const PjlinkProjectorProbe(), srch: UdpSrchSource()) {
    locator = ProjectorLocator(
      finder: this.finder,
      memory: memory,
      onUse: onUse,
      onRemember: onRemember,
      log: log,
      filmLoaded: filmLoaded,
    );
    _sub = locator.states.listen((_) => notifyListeners());
  }

  final ProjectorLibrary library;
  final ProjectorMemory memory;
  final ProjectorFinder finder;
  final bool Function() filmLoaded;

  /// The projector to control now (null = none: Undo of a first automatic choice); [moved]: the same one elsewhere.
  final void Function(FoundProjector? p, {required bool moved}) onUse;
  final void Function(String venue, RememberedProjector r)? onRemember;
  final void Function(String type, Map<String, Object?> data)? log;

  /// Where Test each function's reports go (the show logs' folder).
  final String? reportDir;

  /// The Open dialog for a projector pack; null = cancelled.
  final Future<String?> Function()? pickPack;
  final Future<List<DisplayInfo>> Function()? readDisplays;

  late final ProjectorLocator locator;
  StreamSubscription<ProjectorLocatorState>? _sub;

  PjlinkConfig? _config;
  ProjectorView? _view;
  ScreenIdentity? _screen;
  ProjectorTestRun _test = ProjectorTestRun.none;

  @override
  ProjectorLocatorState get state => locator.state;

  @override
  bool get active => _config != null;

  /// A show opened (or the program started): its PJLink settings (null = no projector control), its venue and the
  /// venue preset's remembered projector, the projector display's identity.
  Future<void> start(PjlinkConfig? config, {String venue = '', RememberedProjector? venueRemembered, ScreenIdentity? screen}) {
    _config = config;
    _screen = screen;
    _test = ProjectorTestRun.none;
    notifyListeners();
    return locator.start(
      auto: config?.isAuto ?? false,
      explicit: config?.explicitAddress,
      password: config?.password,
      venue: venue,
      venueRemembered: venueRemembered,
      screen: screen,
      extraCodes: library.edidCodes,
    );
  }

  /// The projector display's identity changed (Windows renumbered, a new choice).
  set screen(ScreenIdentity? s) {
    _screen = s;
    locator.screen = s;
  }

  /// Each view of the projector control: offline starts the search for the same projector elsewhere.
  void viewChanged(ProjectorView v) {
    final was = _view;
    _view = v;
    if (v.configured && !v.connecting) unawaited(locator.onOnline(v.online));
    if (was?.model != v.model || was?.maker != v.maker) notifyListeners();
  }

  @override
  Future<void> findNow() => locator.findNow();
  @override
  void use(FoundProjector p) => locator.use(p);
  @override
  void undo() => locator.undo();
  @override
  void dismissTold() => locator.dismissTold();
  @override
  void dismiss() => locator.dismiss();
  @override
  Future<void> identify(FoundProjector p) => locator.identify(p);

  String? get _inf1 => _nonEmpty(_view?.maker) ?? _nonEmpty(state.current?.maker);
  String? get _inf2 => _nonEmpty(_view?.model) ?? _nonEmpty(state.current?.model);
  static String? _nonEmpty(String? s) => s == null || s.trim().isEmpty ? null : s.trim();

  @override
  ProjectorProfile? get profile => library.match(inf1: _inf1, inf2: _inf2, edidMaker: _screen?.maker, edidName: _screen?.name);
  @override
  List<ProjectorProfile> get profiles => library.profiles;
  @override
  List<ProfileProblem> get problems => library.problems;

  @override
  List<Msg> get fixes => library.fixesFor(inf1: _inf1, inf2: _inf2, edidMaker: _screen?.maker, edidName: _screen?.name);

  /// The pre-show check's line (null = no projector control) and whether it warns (none answered).
  Msg? get checkLine => _config == null ? null : projectorFoundMsg(state, fixes: fixes);
  bool get checkWarn => _config != null && state.notFound;

  @override
  Future<ProfileFileResult?> importPack() async {
    final path = await pickPack?.call();
    if (path == null) return null;
    ProfileFileResult r;
    try {
      r = library.import(path);
    } on FileSystemException catch (e) {
      r = ProfileFileResult(const [], [ProfileProblem(path, 0, Msg('projector_profile.unreadable', 'cannot be read: ${e.message}', {'why': e.message}))]);
    }
    log?.call('projector_profiles_import', {
      'file': path,
      'profiles': [for (final p in r.profiles) p.id],
      'problems': [for (final p in r.problems) p.en],
    });
    notifyListeners();
    return r;
  }

  @override
  ProjectorTestRun get test => _test;

  @override
  Future<void> runTest({bool includePower = false, bool includeLens = false}) async {
    if (_test.running) return;
    final p = profile;
    final cur = state.current;
    final host = cur?.host ?? _view?.host;
    final port = cur?.port ?? _view?.port ?? PjlinkConfig.defaultPort;
    if (p == null || host == null || host == 'auto') {
      _test = const ProjectorTestRun(problem: Msg('projector_test.no_projector', 'no projector to test: none found or no profile fits it'));
      notifyListeners();
      return;
    }
    _test = ProjectorTestRun(running: true, profile: p, host: host);
    notifyListeners();
    final runner = ProfileRunner(p, host, password: _config?.password, portOverride: {
      for (final c in p.connections.values)
        if (c.engine == 'pjlink' && port != PjlinkConfig.defaultPort) c.id: port,
    });
    final results = <FunctionResult>[];
    await testProfileFunctions(runner,
        plan: ProfileTestPlan(includePower: includePower, includeLens: includeLens, filmLoaded: filmLoaded()), progress: (r) {
      results.add(r);
      _test = ProjectorTestRun(running: true, profile: p, host: host, results: List.of(results));
      notifyListeners();
    });
    String? path;
    final dir = reportDir;
    if (dir != null) {
      final now = DateTime.now();
      String two(int v) => v.toString().padLeft(2, '0');
      final stamp = '${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}${two(now.second)}';
      path = '$dir${Platform.pathSeparator}projector-test-${p.id}-$stamp.txt';
      try {
        Directory(dir).createSync(recursive: true);
        File(path).writeAsStringSync(profileTestReport(p, host, results, at: now, model: _inf2 ?? '', serial: cur?.serial ?? ''));
      } on FileSystemException {
        path = null;
      }
    }
    log?.call('projector_test', {
      'profile': p.id,
      'host': host,
      'ok': results.where((r) => r.ok).length,
      'of': results.length,
      'report': ?path,
      'results': [for (final r in results) {'function': r.function, 'outcome': r.outcome.name, 'ms': r.ms, if (r.answer != null) 'answer': r.answer}],
    });
    _test = ProjectorTestRun(profile: p, host: host, results: results, reportPath: path);
    notifyListeners();
  }

  Msg? _screenNote;

  /// Item 26a: Windows renumbered the screens and the projector display was found by its name.
  void tellScreen(Msg m) {
    _screenNote = m;
    notifyListeners();
  }

  @override
  Msg? get screenNote => _screenNote;

  @override
  void dismissScreenNote() {
    _screenNote = null;
    notifyListeners();
  }

  @override
  Future<List<DisplayInfo>> displays() async => await readDisplays?.call() ?? const [];

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    locator.dispose();
    super.dispose();
  }
}
