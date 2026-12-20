// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, our items 14b and 12): TRAINING MODE and the timed tasks. The player starts a pretend
/// Inclusia (tools/api_sim, p4-ctl's simulated hub, never edited here) on 127.0.0.1 ONLY, sets up one fault per task
/// (its scenarios and `POST /api/v1/sim/...`), and records each task's time, mistakes and steps to a sheet (JSON, CSV
/// and a printable page in the state folder) that is also item 12's before/after measurement.
///
/// Never the kit (192.168.1.3) or any real hub: [SimHubLauncher] binds the loopback address and [trainingShow] points
/// the run at it; the show file is never changed. Training never writes Inclusia's profile ([trainingShow] sets the
/// show's own switches for this run: no profile writes, no broadcast names, no laptop encoder) and never opens the
/// 16-channel card (a `--training` run is a rehearsal: no sound, or the laptop's own output only).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../kit/film_names.dart' show autoNamesKey, noKitProfileWriteKey;
import '../kit/kit_client.dart' show showPlayerVersion;
import '../laptop/encoder_setup.dart' show laptopEncoderKey;
import '../show/show.dart';
import '../time/athens.dart';
import '../util/atomic_file.dart';

/// The only address a pretend Inclusia listens on.
const trainingHost = '127.0.0.1';

/// Why the pretend Inclusia did not start (the words: [TrainingWords.problem]).
enum SimHubProblem {
  /// No Python 3 on this laptop (api_sim is a Python program).
  noPython,

  /// api_sim.py is neither next to the app (`api_sim\`) nor in the repository's tools folder.
  noScript,

  /// It started but did not answer (its own words in the detail).
  didNotStart,

  /// An address that is not this laptop's own loopback (never used).
  notLoopback,
}

class SimHubException implements Exception {
  const SimHubException(this.problem, [this.detail = '']);

  final SimHubProblem problem;
  final String detail;

  @override
  String toString() => 'SimHubException(${problem.name}${detail.isEmpty ? '' : ': $detail'})';
}

/// A pretend Inclusia that runs.
abstract class SimHub {
  /// Its control API, always `http://127.0.0.1:<port>`.
  Uri get base;

  /// `POST /api/v1/sim/<what>` with [fields] (a fault: `encoder state=lost`, `scenario name=faults`, ...).
  Future<void> post(String what, Map<String, String> fields);

  /// Ends it (and waits for its end).
  Future<void> stop();
}

/// Starts pretend Inclusias; the app's is [ApiSimLauncher], the tests' a fake.
abstract class SimHubLauncher {
  /// A new pretend Inclusia with api_sim's options [args] (never `--host`; the launcher picks the loopback address and
  /// the port). Throws [SimHubException].
  Future<SimHub> start(List<String> args);
}

/// The options a launcher refuses in [SimHubLauncher.start]'s args: the address is always the launcher's.
const _refusedArgs = {'--host', '--port', '--lan-open', '--www', '--cors', '--selftest'};

/// [args] without the options only the launcher sets (a task can never move the pretend hub off the loopback).
List<String> simArgsChecked(List<String> args) {
  for (final a in args) {
    if (_refusedArgs.contains(a)) throw ArgumentError.value(a, 'args', 'set by the launcher only');
  }
  return args;
}

/// [u] is this laptop's loopback (127.0.0.1), else [SimHubException] (never a real hub).
Uri loopbackOnly(Uri u) {
  if (u.host != trainingHost) throw SimHubException(SimHubProblem.notLoopback, u.toString());
  return u;
}

/// tools/api_sim run by Python on this laptop: next to the app (`api_sim\api_sim.py`, the package) or the repository's
/// `tools\api_sim` (development), Python from `$AURACAST_PY`, the development PC's venv, `py -3` or `python`.
class ApiSimLauncher implements SimHubLauncher {
  ApiSimLauncher({this.script, this.python, this.exeDir, this.startTimeout = const Duration(seconds: 15)});

  /// api_sim.py; null = found ([findScript]).
  final String? script;

  /// The Python command (and its first arguments, e.g. `py -3`); null = found ([findPython]).
  final List<String>? python;

  /// The app's folder (the package's `api_sim\` is there).
  final String? exeDir;
  final Duration startTimeout;

  int? _port;

  /// The api_sim.py of this laptop, or null.
  static String? findScript({String? exeDir}) {
    final sep = Platform.pathSeparator;
    final env = Platform.environment['AURACAST_API_SIM'];
    if (env != null && File(env).existsSync()) return env;
    final starts = [if (exeDir != null) Directory(exeDir), Directory.current];
    for (final start in starts) {
      final own = File('${start.path}${sep}api_sim${sep}api_sim.py');
      if (own.existsSync()) return own.absolute.path;
      var d = start.absolute;
      for (var i = 0; i < 8; i++) {
        final f = File('${d.path}${sep}tools${sep}api_sim${sep}api_sim.py');
        if (f.existsSync()) return f.path;
        if (d.parent.path == d.path) break;
        d = d.parent;
      }
    }
    return null;
  }

  /// A Python 3 that answers `--version` (the Windows Store's python.exe stub does not), or null.
  static Future<List<String>?> findPython() async {
    final env = Platform.environment['AURACAST_PY'];
    final cands = <List<String>>[
      if (env != null && env.isNotEmpty) [env],
      if (Platform.isWindows) [r'C:\tools\python\python.exe'],
      if (Platform.isWindows) ['py', '-3'],
      if (!Platform.isWindows) ['python3'],
      ['python'],
    ];
    for (final c in cands) {
      if (c.first.contains(Platform.pathSeparator) && !File(c.first).existsSync()) continue;
      try {
        final r = await Process.run(c.first, [...c.skip(1), '--version']).timeout(const Duration(seconds: 5));
        if (r.exitCode == 0 && '${r.stdout}${r.stderr}'.trim().startsWith('Python 3')) return c;
      } catch (_) {}
    }
    return null;
  }

  @override
  Future<SimHub> start(List<String> args) async {
    simArgsChecked(args);
    final py = python ?? await findPython();
    if (py == null) throw const SimHubException(SimHubProblem.noPython);
    final sc = script ?? findScript(exeDir: exeDir);
    if (sc == null) throw const SimHubException(SimHubProblem.noScript);
    // The same port for every task of a run (the panels keep their address), a new one when it was taken meanwhile.
    var port = _port;
    if (port == null || !await _portFree(port)) port = await _freePort();
    _port = port;
    // api_sim ends with this app: a few lines of Python run it and end it when its input closes (the app ended, even
    // killed), so a pretend hub never outlives its player.
    const wrapper = 'import os,runpy,sys,threading\n'
        'threading.Thread(target=lambda:(sys.stdin.read(),os._exit(0)),daemon=True).start()\n'
        'sys.argv=sys.argv[1:]\n'
        "runpy.run_path(sys.argv[0],run_name='__main__')\n";
    final proc = await Process.start(py.first, [
      ...py.skip(1),
      '-c',
      wrapper,
      sc,
      '--host',
      trainingHost,
      '--port',
      '$port',
      '--quiet',
      ...args,
    ]);
    final out = StringBuffer();
    proc.stdout.transform(utf8.decoder).listen(out.write, onError: (Object _) {});
    proc.stderr.transform(utf8.decoder).listen(out.write, onError: (Object _) {});
    var ended = false;
    unawaited(proc.exitCode.then((_) => ended = true));
    final hub = _ApiSim(proc, loopbackOnly(Uri.parse('http://$trainingHost:$port')));
    final until = DateTime.now().add(startTimeout);
    while (DateTime.now().isBefore(until) && !ended) {
      if (await hub.answers()) return hub;
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    await hub.stop();
    throw SimHubException(SimHubProblem.didNotStart, out.toString().trim());
  }

  static Future<int> _freePort() async {
    final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final p = s.port;
    await s.close();
    return p;
  }

  static Future<bool> _portFree(int port) async {
    try {
      final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, port);
      await s.close();
      return true;
    } on SocketException {
      return false;
    }
  }
}

class _ApiSim implements SimHub {
  _ApiSim(this._proc, this.base);

  final Process _proc;
  @override
  final Uri base;
  bool _stopped = false;

  Future<bool> answers() async {
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 1);
    try {
      final req = await c.getUrl(base.resolve('/api/v1/info')).timeout(const Duration(seconds: 1));
      req.headers.set('X-Hub-Client', 'show-player-training/$showPlayerVersion');
      final res = await req.close().timeout(const Duration(seconds: 1));
      await res.drain<void>();
      return res.statusCode == 200;
    } catch (_) {
      return false;
    } finally {
      c.close(force: true);
    }
  }

  @override
  Future<void> post(String what, Map<String, String> fields) => simPost(base, what, fields);

  @override
  Future<void> stop() async {
    if (_stopped) return;
    _stopped = true;
    try {
      await _proc.stdin.close();
    } catch (_) {}
    _proc.kill();
    await _proc.exitCode.timeout(const Duration(seconds: 5), onTimeout: () {
      _proc.kill(ProcessSignal.sigkill);
      return -1;
    });
  }
}

/// `POST /api/v1/sim/<what>` to the pretend Inclusia at [base] (127.0.0.1 only). Throws [SimHubException] when it
/// refuses.
Future<void> simPost(Uri base, String what, Map<String, String> fields) async {
  loopbackOnly(base);
  final c = HttpClient()..connectionTimeout = const Duration(seconds: 2);
  try {
    final req = await c.postUrl(base.resolve('/api/v1/sim/$what')).timeout(const Duration(seconds: 2));
    req.headers.set('X-Hub-Client', 'show-player-training/$showPlayerVersion');
    req.headers.contentType = ContentType('application', 'x-www-form-urlencoded', charset: 'utf-8');
    final bytes = utf8.encode(Uri(queryParameters: fields).query);
    req.contentLength = bytes.length;
    req.add(bytes);
    final res = await req.close().timeout(const Duration(seconds: 2));
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) throw SimHubException(SimHubProblem.didNotStart, 'sim/$what: $body');
  } on SocketException catch (e) {
    throw SimHubException(SimHubProblem.didNotStart, 'sim/$what: ${e.message}');
  } on TimeoutException {
    throw SimHubException(SimHubProblem.didNotStart, 'sim/$what: no answer');
  } finally {
    c.close(force: true);
  }
}

/// The show as a training run plays it: Inclusia is the pretend one at [sim] (null until it answers: no Inclusia), no
/// projector control, and the show's own switches for this run only: no profile writes, no broadcast names, never the
/// laptop encoder. The file is never changed (the engine's copy only).
Show trainingShow(Show s, Uri? sim) {
  if (sim != null) loopbackOnly(sim);
  return s
      .copyWith(
        // never the hall's projector (its network control, BLACKOUT's AV mute) during a practice
        projector: s.projector.copyWith(noPjlink: true),
        extra: {...s.extra, noKitProfileWriteKey: true, autoNamesKey: false, laptopEncoderKey: 'never'},
      )
      .withKitUrl(sim);
}

// ---- the tasks --------------------------------------------------------------------------------------------------

/// One timed task: the pretend Inclusia's set-up (api_sim's options, then its `sim/` requests), the question and its
/// answers (ids; the words: [TrainingWords]), the one right answer.
class TrainingTask {
  const TrainingTask(this.id, {this.simArgs = const [], this.simPosts = const [], required this.answers, required this.right});

  final String id;
  final List<String> simArgs;
  final List<(String, Map<String, String>)> simPosts;
  final List<String> answers;
  final String right;
}

/// The pretend Inclusia between tasks: every language on air, 40 phones with a direct copy.
const trainingBaseline = ['--no-pin', '--no-profiles', '--direct', '--phones', '40'];

/// Our five tasks (spec item 14b), in order. api_sim's faults scenario: board B (S31 #2) has no link (its
/// broadcasts AD and KIDS reach no headphones), INT clips, KIDS is silent, the phone streams' Ethernet is down.
const trainingTasks = <TrainingTask>[
  TrainingTask('guest_hears_nothing',
      simArgs: ['--no-pin', '--no-profiles', '--scenario', 'faults'],
      answers: ['board_b', 'film_no_ad', 'phones_full', 'speaker'],
      right: 'board_b'),
  TrainingTask('silent_language',
      simArgs: ['--no-pin', '--no-profiles', '--scenario', 'faults'],
      answers: ['int', 'el', 'kids', 'none'],
      right: 'kids'),
  TrainingTask('encoder_lost',
      simArgs: ['--no-pin', '--no-profiles', '--mono16', '--enc-card'],
      simPosts: [
        ('encoder', {'state': 'lost'}),
      ],
      answers: ['wifi_busy', 'encoder', 'board_a', 'usb'],
      right: 'encoder'),
  TrainingTask('phones_full',
      simArgs: ['--no-pin', '--no-profiles', '--direct', '--phones', '300'],
      answers: ['ethernet', 'encoder', 'full', 'app'],
      right: 'full'),
  TrainingTask('ready',
      simArgs: trainingBaseline,
      answers: ['yes', 'board', 'silent', 'full'],
      right: 'yes'),
];

// ---- the record and the sheet -------------------------------------------------------------------------------

/// One step of a task: [ms] after its start, its kind (`answer`, `panel`, `action`), what (an answer's id, a panel's
/// name, the show log's type).
class TrainingStep {
  const TrainingStep(this.ms, this.kind, this.what, {this.right});

  final int ms;
  final String kind;
  final String what;

  /// An answer: right or not.
  final bool? right;

  Map<String, Object?> toJson() => {'ms': ms, 'kind': kind, 'what': what, 'right': ?right};

  static TrainingStep fromJson(Map<String, Object?> j) =>
      TrainingStep((j['ms'] as num?)?.toInt() ?? 0, '${j['kind'] ?? ''}', '${j['what'] ?? ''}', right: j['right'] as bool?);
}

/// How a task ended.
enum TrainingResult {
  /// The right answer (after [TrainingRecord.mistakes] wrong ones).
  right,

  /// The trainee gave up (or training ended during the task).
  gaveUp,
}

class TrainingRecord {
  TrainingRecord({required this.task, required this.number, required this.started, this.ms = 0, this.mistakes = 0, this.result, List<TrainingStep>? steps})
      : steps = steps ?? [];

  final String task;

  /// 1..5 in the set.
  final int number;
  final DateTime started;
  int ms;
  int mistakes;

  /// Null while it runs.
  TrainingResult? result;
  final List<TrainingStep> steps;

  double get seconds => ms / 1000;

  Map<String, Object?> toJson() => {
        'task': task,
        'number': number,
        'started': started.toUtc().toIso8601String(),
        'ms': ms,
        'seconds': double.parse(seconds.toStringAsFixed(1)),
        'mistakes': mistakes,
        'result': result?.name,
        'steps': [for (final s in steps) s.toJson()],
      };
}

/// What the run is for (item 12: the same tasks before and after the change).
enum TrainingRun {
  practice,
  before,
  after;

  String get json => name;
  static TrainingRun of(Object? v) => values.where((x) => x.name == v).firstOrNull ?? practice;
}

/// A training run's sheet: who, what for, which player, the tasks done.
class TrainingSheet {
  TrainingSheet({this.participant = '', this.run = TrainingRun.practice, required this.started, this.version = showPlayerVersion, this.computer, List<TrainingRecord>? records})
      : records = records ?? [];

  String participant;
  TrainingRun run;
  final DateTime started;
  final String version;
  final String? computer;
  final List<TrainingRecord> records;

  /// The tasks finished (right or given up).
  Iterable<TrainingRecord> get done => records.where((r) => r.result != null);

  Map<String, Object?> toJson() => {
        'kind': 'show_player_training',
        'format': 1,
        'participant': participant,
        'run': run.json,
        'version': version,
        'computer': ?computer,
        'started': started.toUtc().toIso8601String(),
        'tasks': [for (final r in done) r.toJson()],
      };

  /// The CSV columns (one row per task; also the rows of the all-runs file).
  static List<String> csvColumns(TrainingWords w) => w.csvColumns;

  List<List<String>> csvRows(TrainingWords w) {
    final day = AthensTime(started);
    return [
      for (final r in done)
        [
          day.date.toString(),
          AthensTime(r.started).hms,
          participant,
          w.runName(run),
          version,
          '${r.number}',
          w.taskTitle(r.task),
          r.seconds.toStringAsFixed(1),
          '${r.mistakes}',
          w.resultName(r.result!),
          '${r.steps.length}',
          r.steps.map((s) => w.stepText(r.task, s)).join(' | '),
        ],
    ];
  }

  String csv(TrainingWords w, {bool header = true}) {
    final b = StringBuffer();
    if (header) b.writeln(csvLine(csvColumns(w)));
    for (final row in csvRows(w)) {
      b.writeln(csvLine(row));
    }
    return b.toString();
  }

  /// The printable page: the run's times, mistakes and steps; [blank] = the empty sheet an observer fills by hand (an
  /// older player, item 12's run before the change).
  String html(TrainingWords w, {bool blank = false}) {
    String e(String s) => const HtmlEscape().convert(s);
    final day = AthensTime(started);
    final b = StringBuffer()
      ..writeln('<!doctype html><html lang="${w.lang}"><head><meta charset="utf-8">')
      ..writeln('<meta name="viewport" content="width=device-width, initial-scale=1">')
      ..writeln('<title>${e(w.sheetTitle)}</title>')
      ..writeln('<style>'
          'body{font-family:"Noto Sans","Segoe UI",Arial,sans-serif;color:#111;background:#fff;margin:24px;font-size:13px}'
          'h1{font-size:20px;margin:0 0 4px}h2{font-size:15px;margin:18px 0 6px}.meta{color:#444;margin-bottom:10px}'
          'table{border-collapse:collapse;width:100%}th,td{border:1px solid #bbb;padding:4px 6px;text-align:left;vertical-align:top}'
          'th{background:#eee}td.n{text-align:right;font-variant-numeric:tabular-nums}td.blank{height:28px}'
          'ol{margin:0;padding-left:18px}@media print{body{margin:10mm}h2{break-after:avoid}}'
          '</style></head><body>')
      ..writeln('<h1>${e(w.sheetTitle)}</h1>');
    if (blank) {
      b
        ..writeln('<p class="meta">${e(w.blankMeta)}</p>')
        ..writeln('<p>${e(w.blankHow)}</p>');
    } else {
      b.writeln('<p class="meta">${e(w.sheetMeta(participant: participant, run: w.runName(run), version: version, day: day.date.toString(), from: day.hm, computer: computer))}</p>');
    }
    b.writeln('<table><thead><tr>${w.sheetColumns.map((c) => '<th>${e(c)}</th>').join()}</tr></thead><tbody>');
    final byTask = {for (final r in done) r.task: r};
    for (final (i, t) in trainingTasks.indexed) {
      final r = blank ? null : byTask[t.id];
      final cells = <(String, bool)>[
        ('${i + 1}', true),
        (w.taskTitle(t.id), false),
        (w.question(t.id), false),
        (r == null ? '' : r.seconds.toStringAsFixed(1), true),
        (r == null ? '' : '${r.mistakes}', true),
        (r == null ? (blank ? '' : w.notDone) : w.resultName(r.result!), false),
      ];
      String cls((String, bool) c) {
        final k = [if (c.$2) 'n', if (blank && c.$1.isEmpty) 'blank'];
        return k.isEmpty ? '' : ' class="${k.join(' ')}"';
      }

      b.writeln('<tr>${cells.map((c) => '<td${cls(c)}>${e(c.$1)}</td>').join()}</tr>');
    }
    b.writeln('</tbody></table>');
    if (!blank) {
      final total = done.fold<int>(0, (a, r) => a + r.ms);
      final mistakes = done.fold<int>(0, (a, r) => a + r.mistakes);
      b.writeln('<p class="meta">${e(w.sheetTotal((total / 1000).toStringAsFixed(1), mistakes, done.length))}</p>');
      for (final r in done) {
        b.writeln('<h2>${e('${r.number}. ${w.taskTitle(r.task)}')}</h2>');
        if (r.steps.isEmpty) {
          b.writeln('<p class="meta">${e(w.noSteps)}</p>');
          continue;
        }
        b.writeln('<ol>');
        for (final s in r.steps) {
          b.writeln('<li>${e('${(s.ms / 1000).toStringAsFixed(1)} s: ${w.stepText(r.task, s)}')}</li>');
        }
        b.writeln('</ol>');
      }
    } else {
      b.writeln('<h2>${e(w.answersHeading)}</h2><ol>');
      for (final t in trainingTasks) {
        b.writeln('<li>${e(w.taskTitle(t.id))}: ${e(w.answer(t.id, t.right))}</li>');
      }
      b.writeln('</ol>');
    }
    b.writeln('<p class="meta">${e(w.sheetFoot)}</p></body></html>');
    return b.toString();
  }
}

/// One CSV line (RFC 4180 quoting).
String csvLine(List<String> cells) => cells.map((c) => c.contains(RegExp('[",\r\n]')) ? '"${c.replaceAll('"', '""')}"' : c).join(',');

/// The sheets in the training state folder: each run as `training-<date>-<time>[-<who>].json`, `.csv` and `.html`, and
/// every run's rows in `training-all.csv` (the before/after comparison of item 12).
class TrainingStore {
  TrainingStore(this.dir);

  final String dir;

  static String _safe(String s) => s.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_').replaceAll(RegExp('_+'), '_');

  String baseOf(TrainingSheet s) {
    final t = AthensTime(s.started);
    String two(int v) => v.toString().padLeft(2, '0');
    final who = _safe(s.participant.trim());
    return '$dir${Platform.pathSeparator}training-${t.date}-${two(t.hour)}${two(t.minute)}${two(t.second)}${who.isEmpty ? '' : '-$who'}';
  }

  /// Writes [s] (again: the same files) and adds its rows to the all-runs file once; the HTML's path.
  Future<String> save(TrainingSheet s, TrainingWords w) async {
    await Directory(dir).create(recursive: true);
    final base = baseOf(s);
    await writeFileAtomic('$base.json', const JsonEncoder.withIndent('  ').convert(s.toJson()));
    await writeFileAtomic('$base.csv', '\uFEFF${s.csv(w)}');
    await writeFileAtomic('$base.html', s.html(w));
    await _all(s, w, base);
    return '$base.html';
  }

  /// The printable empty sheet (item 12's run on an older player); its path.
  Future<String> saveBlank(TrainingWords w, DateTime now) async {
    await Directory(dir).create(recursive: true);
    final p = '$dir${Platform.pathSeparator}training-blank-sheet.html';
    await writeFileAtomic(p, TrainingSheet(started: now).html(w, blank: true));
    return p;
  }

  /// `training-all.csv`: the rows of every run, each run's once (replaced when saved again).
  Future<void> _all(TrainingSheet s, TrainingWords w, String base) async {
    final f = File('$dir${Platform.pathSeparator}training-all.csv');
    final mark = base.split(Platform.pathSeparator).last;
    final keep = <String>[];
    if (f.existsSync()) {
      final lines = const LineSplitter().convert(f.readAsStringSync().replaceFirst('\uFEFF', ''));
      for (final l in lines.skip(1)) {
        if (l.isNotEmpty && !l.startsWith('$mark,')) keep.add(l);
      }
    }
    final rows = [for (final r in s.csvRows(w)) csvLine([mark, ...r])];
    final head = csvLine([w.runColumn, ...w.csvColumns]);
    await writeFileAtomic(f.path, '\uFEFF${[head, ...keep, ...rows].join('\n')}\n');
  }
}

// ---- the session ------------------------------------------------------------------------------------------------

/// Where a training run is.
enum TrainingPhase {
  /// The pretend Inclusia starts (the first one, or a task's).
  starting,

  /// Between tasks (the baseline or the last task's fault stays).
  between,

  /// A task runs: its time counts.
  task,

  /// The pretend Inclusia could not start ([TrainingSession.problem]).
  failed,

  /// Ended (the pretend Inclusia stopped).
  ended,
}

/// A training run: the pretend Inclusia, the task under way, the sheet. [onHub] gets the pretend Inclusia's address
/// each time one answers (null when none runs): the app points its Inclusia panels at it.
class TrainingSession {
  TrainingSession({required this.launcher, this.tasks = trainingTasks, this.onHub, DateTime Function()? clock, String? computer})
      : _clock = clock ?? DateTime.now {
    sheet = TrainingSheet(started: _clock(), computer: computer);
  }

  final SimHubLauncher launcher;
  final List<TrainingTask> tasks;
  final void Function(Uri? base)? onHub;
  final DateTime Function() _clock;
  late final TrainingSheet sheet;

  final _changes = StreamController<void>.broadcast();

  /// Something changed (the phase, a task, a step).
  Stream<void> get changes => _changes.stream;

  TrainingPhase get phase => _phase;
  TrainingPhase _phase = TrainingPhase.starting;

  SimHubException? get problem => _problem;
  SimHubException? _problem;

  SimHub? _hub;

  /// The pretend Inclusia's address (null: none runs).
  Uri? get base => _hub?.base;

  /// The task under way (null between tasks).
  TrainingRecord? get current => _current;
  TrainingRecord? _current;

  /// The next task's index in [tasks] (== tasks.length: all done).
  int get next => _next;
  int _next = 0;

  TrainingTask taskOf(String id) => tasks.firstWhere((t) => t.id == id);

  /// The time of the task under way.
  Duration get elapsed => _current == null ? Duration.zero : _clock().difference(_current!.started);

  void _changed() {
    if (!_changes.isClosed) _changes.add(null);
  }

  Future<bool> _run(List<String> args, [List<(String, Map<String, String>)> posts = const []]) async {
    _phase = TrainingPhase.starting;
    _problem = null;
    _changed();
    final old = _hub;
    _hub = null;
    if (old != null) {
      onHub?.call(null);
      await old.stop();
    }
    try {
      final h = await launcher.start(args);
      if (_phase == TrainingPhase.ended || h.base.host != trainingHost) {
        await h.stop();
        if (_phase == TrainingPhase.ended) return false;
        throw SimHubException(SimHubProblem.notLoopback, '${h.base}');
      }
      _hub = h;
      for (final (what, fields) in posts) {
        await h.post(what, fields);
      }
      onHub?.call(h.base);
      return true;
    } on SimHubException catch (e) {
      if (_phase == TrainingPhase.ended) return false;
      _problem = e;
      _phase = TrainingPhase.failed;
      _changed();
      return false;
    }
  }

  /// Starts the baseline pretend Inclusia (every language on air).
  Future<void> start() async {
    if (await _run(trainingBaseline)) {
      _phase = TrainingPhase.between;
      _changed();
    }
  }

  /// Starts task [index] (default: the next): its pretend Inclusia, then its time counts. A task under way ends as
  /// given up first.
  Future<void> begin([int? index]) async {
    if (_phase == TrainingPhase.ended) return;
    final i = index ?? _next;
    if (i < 0 || i >= tasks.length) return;
    if (_current != null) giveUp();
    final t = tasks[i];
    if (!await _run(t.simArgs, t.simPosts)) return;
    _current = TrainingRecord(task: t.id, number: i + 1, started: _clock());
    sheet.records.removeWhere((r) => r.task == t.id);
    sheet.records.add(_current!);
    _next = i;
    _phase = TrainingPhase.task;
    _changed();
  }

  /// A step of the trainee during a task (a panel opened, an action from the show log); nothing between tasks.
  void step(String kind, String what) {
    final r = _current;
    if (r == null || _phase != TrainingPhase.task) return;
    r.steps.add(TrainingStep(_ms(r), kind, what));
    _changed();
  }

  int _ms(TrainingRecord r) => _clock().difference(r.started).inMilliseconds;

  /// The trainee's answer [id]: right ends the task (true); wrong counts a mistake and the task goes on.
  bool answer(String id) {
    final r = _current;
    if (r == null) return false;
    final right = taskOf(r.task).right == id;
    r.steps.add(TrainingStep(_ms(r), 'answer', id, right: right));
    if (!right) {
      r.mistakes++;
      _changed();
      return false;
    }
    _finish(r, TrainingResult.right);
    return true;
  }

  /// The task under way ends without its answer.
  void giveUp() {
    final r = _current;
    if (r == null) return;
    _finish(r, TrainingResult.gaveUp);
  }

  void _finish(TrainingRecord r, TrainingResult result) {
    r.ms = _ms(r);
    r.result = result;
    _current = null;
    _next = tasks.indexWhere((t) => t.id == r.task) + 1;
    _phase = TrainingPhase.between;
    _changed();
  }

  /// Ends the run: a task under way as given up, the pretend Inclusia stopped.
  Future<void> end() async {
    if (_current != null) giveUp();
    _phase = TrainingPhase.ended;
    final h = _hub;
    _hub = null;
    _changed();
    if (h != null) {
      onHub?.call(null);
      await h.stop();
    }
  }

  Future<void> dispose() async {
    await end();
    await _changes.close();
  }
}

// ---- the words --------------------------------------------------------------------------------------------------

/// The training words in English (the tasks, their answers, the sheet); the app's Greek overrides every member
/// (lib/src/l10n/training_strings_el.dart).
class TrainingWords {
  const TrainingWords();

  String get lang => 'en';

  String taskTitle(String id) => switch (id) {
        'guest_hears_nothing' => 'A guest hears nothing on the audio description',
        'silent_language' => 'Which language is silent?',
        'encoder_lost' => 'The encoder card is lost',
        'phones_full' => 'The phones are full',
        'ready' => 'Is everything ready?',
        _ => id,
      };

  String question(String id) => switch (id) {
        'guest_hears_nothing' => 'A guest with headphones says: "I hear nothing on the audio description (AD)." Find why, '
            'and choose what you do.',
        'silent_language' => 'One language has no sound at all. Which one?',
        'encoder_lost' => 'Guests with phones say that some languages stopped. What happened, and what do you do?',
        'phones_full' => 'New guests say their phones cannot get the sound. Why, and what do you tell them?',
        'ready' => 'The doors open in five minutes. Is Inclusia ready: every language on air and nothing to fix?',
        _ => id,
      };

  String answer(String task, String id) => switch ((task, id)) {
        ('guest_hears_nothing', 'board_b') => "Board B has no link: check board B's cable and power",
        ('guest_hears_nothing', 'film_no_ad') => 'The film has no audio description: nothing to do',
        ('guest_hears_nothing', 'phones_full') => 'The phones are full: offer headphones',
        ('guest_hears_nothing', 'speaker') => "Inclusia's speaker is off: turn its volume up",
        ('silent_language', 'int') => 'The Original version',
        ('silent_language', 'el') => 'Greek (EL)',
        ('silent_language', 'kids') => "The children's version (KIDS)",
        ('silent_language', 'none') => 'None: every language has sound',
        ('encoder_lost', 'wifi_busy') => "The Wi-Fi is too busy: set the access point's multicast rate higher",
        ('encoder_lost', 'encoder') => "The encoder card is lost: check its cable and power; Inclusia takes a few phone "
            'streams back',
        ('encoder_lost', 'board_a') => "Board A has no link: check board A's cable",
        ('encoder_lost', 'usb') => 'The laptop sends no sound: check the USB cable',
        ('phones_full', 'ethernet') => "The phone streams' network cable is out",
        ('phones_full', 'encoder') => 'The encoder card is lost',
        ('phones_full', 'full') => 'The phones are full (250 of 250): offer headphones to the next guests',
        ('phones_full', 'app') => 'Their app is old: they must update it',
        ('ready', 'yes') => 'Yes: every language is on air and nothing needs fixing',
        ('ready', 'board') => 'No: a board has no link',
        ('ready', 'silent') => 'No: a language has no sound',
        ('ready', 'full') => 'No: the phones are full',
        _ => id,
      };

  /// After the right answer: where the screen showed it.
  String explain(String id) => switch (id) {
        'guest_hears_nothing' => "The Inclusia panel's verdict line and the AD row say board B has no link; the Auracast "
            'panel shows board B without a link. Phones still get every language.',
        'silent_language' => "The KIDS row's meter stays at the bottom (and board B has no link). The Original is too loud (CLIP), "
            'not silent.',
        'encoder_lost' => "The Wi-Fi line and the problem say the encoder card is lost; the rows show which phone streams "
            'wait or stopped. Headphones are not affected.',
        'phones_full' => 'The Wi-Fi line and the problem say the phones are full: 250 of 250; new phones cannot join.',
        'ready' => 'The verdict line says All good: every language on air, no problem.',
        _ => '',
      };

  String runName(TrainingRun r) => switch (r) {
        TrainingRun.practice => 'Practice',
        TrainingRun.before => 'Before the change',
        TrainingRun.after => 'After the change',
      };

  String resultName(TrainingResult r) => switch (r) {
        TrainingResult.right => 'right',
        TrainingResult.gaveUp => 'gave up',
      };

  /// A step in words.
  String stepText(String task, TrainingStep s) => switch (s.kind) {
        'answer' => '${s.right == true ? 'answered (right)' : 'answered (wrong)'}: ${answer(task, s.what)}',
        'panel' => 'opened ${s.what}',
        _ => s.what,
      };

  String problem(SimHubException e) => switch (e.problem) {
        SimHubProblem.noPython => 'Training needs Python 3 on this laptop (python.org; the pretend Inclusia is a Python '
            'program).',
        SimHubProblem.noScript => "The pretend Inclusia (api_sim) is not next to the app: use the festival package's "
            'own folder.',
        SimHubProblem.didNotStart => 'The pretend Inclusia did not start${e.detail.isEmpty ? '' : ': ${e.detail}'}',
        SimHubProblem.notLoopback => 'Training uses only a pretend Inclusia on this laptop.',
      };

  String get sheetTitle => 'Show Player training: timed tasks';
  String sheetMeta({required String participant, required String run, required String version, required String day, required String from, String? computer}) =>
      '${participant.isEmpty ? 'Trainee not named' : 'Trainee: $participant'} - $run - Show Player $version - $day from $from'
      '${computer == null ? '' : ' - $computer'}';
  List<String> get sheetColumns => const ['#', 'Task', 'Question', 'Time (s)', 'Mistakes', 'Result'];
  List<String> get csvColumns => const ['date', 'time', 'trainee', 'run', 'version', 'task_no', 'task', 'seconds', 'mistakes', 'result', 'steps', 'step_list'];
  String get runColumn => 'sheet';
  String sheetTotal(String seconds, int mistakes, int tasks) => 'Total: $seconds s, $mistakes mistakes, $tasks tasks.';
  String get notDone => 'not done';
  String get noSteps => 'No steps recorded.';
  String get blankMeta => 'Trainee: ______________   Run: before / after   Show Player version: ______   Date: __________';
  String get blankHow => 'For a player without training mode (the run before the change): start the pretend Inclusia for '
      'each task by hand (the docs list the commands), read the question aloud, start a stopwatch, stop it at the right '
      'answer, and count every wrong answer as a mistake.';
  String get answersHeading => 'The right answers (for the observer)';
  String get sheetFoot => 'Made by the EcoFrames Show Player in training mode, on a pretend Inclusia (nothing reached the '
      'guests). Compare the runs before and after a change in training-all.csv.';
}
