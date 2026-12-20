// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The as-run journal (the design notes of the player "The show log"): one file per show day,
/// `<state folder>/logs/show-YYYY-MM-DD.jsonl`, one JSON object per line, appended and flushed line
/// by line (a crash loses at most the line being written; [ShowLog.read] skips a broken last line).
///
/// Every line has `t` (UTC, ISO 8601), `local` (Athens time, HH:MM:SS) and `type`; the rest depends
/// on the type (the table in the doc). [ShowRecorder] turns what happens into lines.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../engine/show_engine.dart' show PlayerAction;
import '../engine/show_event.dart';
import '../kit/kit_client.dart';
import '../msg.dart';
import '../show/show.dart';
import '../show/show_editing.dart' show ShowEdit;
import '../time/athens.dart';
import '../time/clocks.dart';
import '../time/sntp.dart';
import '../venue/venue.dart';

class ShowLog {
  ShowLog({required this.dir, required this.clocks, this.onProblem});

  /// The logs folder.
  final String dir;
  final Clocks clocks;

  /// Called once when a line cannot be written (the show goes on; the operator is told).
  final void Function(Msg problem)? onProblem;

  /// The line in the operator's language (the design notes of the player "Languages"), written next to the
  /// language-neutral `type`, codes and values as `words`, with `lang`; null = none (P1-P5 lines).
  ({String lang, String words})? Function(Map<String, Object?> line)? describe;

  String? _path;
  bool _failed = false;
  final _lines = StreamController<Map<String, Object?>>.broadcast();

  /// Every line as it is written (the Show log panel, P5); also when the file cannot be written.
  Stream<Map<String, Object?>> get lines => _lines.stream;

  /// The file lines go to (null before [open]).
  String? get path => _path;

  static String fileName(ShowDate day) => 'show-$day.jsonl';

  /// From now on lines go to the file of [day] (created when the first line is written).
  void open(ShowDate day) {
    _path = '$dir${Platform.pathSeparator}${fileName(day)}';
    _failed = false;
  }

  /// Appends one line. Never throws.
  void write(String type, [Map<String, Object?> data = const {}]) {
    final p = _path;
    if (p == null) return;
    final now = clocks.nowUtc();
    // Through JSON once: the panel's lines are then the file's (codes as maps, not objects).
    final head = <String, Object?>{'t': now.toIso8601String(), 'local': AthensTime(now).hms, 'type': type};
    Map<String, Object?> line;
    try {
      line = jsonDecode(jsonEncode({...head, ...data})) as Map<String, Object?>;
    } catch (e) {
      line = {...head, 'unwritable': '$e'};
    }
    try {
      final d = describe?.call(line);
      if (d != null) line = {...line, 'lang': d.lang, 'words': d.words};
    } catch (_) {
      // the words are a help; the line is written without them
    }
    if (_lines.hasListener) _lines.add(line);
    try {
      Directory(dir).createSync(recursive: true);
      File(p).writeAsStringSync('${jsonEncode(line)}\n', mode: FileMode.append, flush: true);
      _failed = false;
    } catch (e) {
      if (!_failed) onProblem?.call(Msg('log.cannot_write', 'The show log cannot be written ($p): $e', {'path': p, 'error': '$e'}));
      _failed = true;
    }
  }

  /// The lines of a log file; a line that is not a JSON object (cut by a crash) is skipped.
  static List<Map<String, Object?>> read(String path) {
    final out = <Map<String, Object?>>[];
    final String text;
    try {
      text = File(path).readAsStringSync();
    } on FileSystemException {
      return out;
    }
    for (final l in const LineSplitter().convert(text)) {
      if (l.trim().isEmpty) continue;
      try {
        final j = jsonDecode(l);
        if (j is Map<String, Object?> && j['type'] is String) out.add(j);
      } on FormatException {
        // a line cut by a crash
      }
    }
    return out;
  }

  /// The items of the show at [showPath] that started according to [lines], by id, with when (the
  /// first start of each). A restarted app does not count them as missed. 0.57.0 (F): only after the show's last
  /// [ShowEvent.rehearsalReset]: the rehearsal's starts before it are not the show's (our 11-22 rehearsal kept
  /// Next and the timed starts after his last rehearsed film across a restart of the PC).
  static Map<String, DateTime> startedIds(List<Map<String, Object?>> lines, String? showPath) {
    final out = <String, DateTime>{};
    String? current;
    for (final l in lines) {
      if (l['type'] == 'show_open') current = l['path'] as String?;
      if (current != showPath) continue;
      if (l['type'] == ShowEvent.rehearsalReset) out.clear();
      if (l['type'] == ShowEvent.started && l['id'] is String) {
        final t = DateTime.tryParse('${l['t']}');
        if (t != null) out.putIfAbsent(l['id'] as String, () => t);
      }
    }
    return out;
  }

  /// 0.57.0 (F): when the show at [showPath] was last reset after a rehearsal according to [lines] (null: never today).
  static DateTime? rehearsalResetAt(List<Map<String, Object?>> lines, String? showPath) {
    DateTime? out;
    String? current;
    for (final l in lines) {
      if (l['type'] == 'show_open') current = l['path'] as String?;
      if (current == showPath && l['type'] == ShowEvent.rehearsalReset) out = DateTime.tryParse('${l['t']}') ?? out;
    }
    return out;
  }
}

/// A kit snapshot for the log: on air, the state, the card, phones in all and per language.
Map<String, Object?> kitSnapshot(KitView k) {
  if (!k.configured) return {'configured': false};
  if (!k.online) return {'online': false, 'error': k.error};
  final per = <Map<String, Object?>>[];
  for (var i = 0; i < k.broadcasts.length; i++) {
    final b = k.broadcasts[i];
    per.add({
      'name': b.name,
      'lang': b.lang,
      'air': b.air,
      if (k.directOn && i < k.phonesPerBroadcast.length) 'phones': k.phonesPerBroadcast[i],
    });
  }
  return {
    'online': true,
    'state': k.state,
    'on_air': k.onAir,
    'usb': k.usbState,
    'underruns': k.underruns,
    'phones': k.directOn ? (k.phones ?? 0) : null,
    'broadcasts': per,
  };
}

/// Writes what happens into a [ShowLog]: the engine's events, the scheduler's notes, the
/// operator's actions, the kit (on change, at most every [kitEvery], and with every start and
/// end), the clock checks.
class ShowRecorder {
  ShowRecorder(this.log, {this.kitEvery = const Duration(seconds: 10)});

  final ShowLog log;
  final Duration kitEvery;
  final _subs = <StreamSubscription<Object?>>[];
  Show _show = const Show();
  KitView _kit = KitView.notConfigured;
  String? _kitKey;
  String? _kitShape;
  DateTime? _kitAt;

  /// Listens to the engine's [events], the scheduler's [notes] and the kit's [kit] views.
  void attach({Stream<ShowEvent>? events, Stream<ShowEvent>? notes, Stream<KitView>? kit}) {
    if (events != null) _subs.add(events.listen(_onEvent));
    if (notes != null) _subs.add(notes.listen(_onNote));
    if (kit != null) _subs.add(kit.listen(_onKit));
  }

  void appStart({required String version, bool rehearsal = false}) => log.write('app_start', {
        'version': version,
        'computer': Platform.environment['COMPUTERNAME'] ?? Platform.localHostname,
        'os': Platform.operatingSystemVersion,
        'pid': pid,
        'rehearsal': rehearsal,
      });

  void appExit() => log.write('app_exit');

  /// A show was opened: its playlist and its planned starts.
  void showOpened(Show show, {String? path, ShowDate? day}) {
    _show = show;
    log.write('show_open', {
      'path': path,
      'title': show.title,
      'day': day?.toString(),
      // 0.32.0 (P11x): the venue the show names, for the report.
      if (show.venue != null) 'venue': venueJson(show.venue!),
      'items': _items(show),
    });
  }

  /// The venue as the log keeps it (no secret: the venue's settings are named, not their values).
  static Map<String, Object?> venueJson(ShowVenue v) =>
      {'id': v.id, 'name': v.name, 'found': v.found, 'from': v.fromVenue};

  /// An edit from the playlist editor (P3b): what changed, and the playlist after it (as in
  /// `show_open`, so the report knows the planned times).
  void showEdited(Show show, ShowEdit edit, {String? path}) {
    _show = show;
    log.write('show_edit', {'path': path, 'edit': edit.kind, ...edit.toLog(), 'items': _items(show)});
  }

  static List<Map<String, Object?>> _items(Show show) => [
        for (var i = 0; i < show.items.length; i++)
          {
            'index': i,
            'id': show.items[i].id,
            'title': show.items[i].displayTitle,
            'film': show.items[i].film,
            'start_at': show.items[i].startAt?.toString(),
            if (show.items[i].startAt != null) 'start_mode': show.items[i].startMode.json,
            'end_action': show.items[i].endAction.json,
          },
      ];

  /// An operator action (a key or a button), after any confirmation.
  void action(PlayerAction a, {int? item}) => log.write('action', {'action': a.name, ..._item(item)});

  /// The engine or the scheduler refused an action.
  void refused(PlayerAction a, Msg reason) => log.write('refused', {'action': a.name, 'reason': reason.en, 'msg': reason});

  void clock(ClockStatus c) => log.write('clock', {
        'offset_s': c.offset?.seconds,
        'server': c.offset?.server,
        'round_trip_ms': c.offset?.roundTrip.inMilliseconds,
        'error': c.error,
        'warn': c.warn,
      });

  /// Any other line (the pre-show checks, the resume offer).
  void note(String type, Map<String, Object?> data) => log.write(type, data);

  /// A line about item [item] (`position` every 5 s while a film plays, `engine_lost`, `resume`).
  void itemNote(String type, int item, Map<String, Object?> data) => log.write(type, {..._item(item), ...data});

  void _onEvent(ShowEvent e) {
    final withKit = e.type == ShowEvent.started || e.type == ShowEvent.ended;
    log.write(e.type, {..._item(e.item), ...e.data, if (withKit) 'kit': kitSnapshot(_kit)});
  }

  void _onNote(ShowEvent e) => log.write(e.type, {..._item(e.item), ...e.data});

  void _onKit(KitView k) {
    _kit = k;
    // 0.56.5 (F18): the show finds Inclusia by itself (kit.url "auto") and has not found it yet: said, not "no Inclusia"
    final snap = {...kitSnapshot(k), if (!k.configured && _show.kitAuto) 'auto': true};
    final key = jsonEncode(snap);
    if (key == _kitKey) return;
    // The shape (online, state, on air) is written at once; phone counts at most every kitEvery.
    final shape = jsonEncode([snap['online'], snap['state'], snap['on_air'], snap['configured']]);
    final now = log.clocks.nowUtc();
    if (shape == _kitShape && _kitAt != null && now.difference(_kitAt!) < kitEvery) return;
    _kitKey = key;
    _kitShape = shape;
    _kitAt = now;
    log.write('kit', snap);
  }

  Map<String, Object?> _item(int? i) {
    if (i == null || i < 0 || i >= _show.items.length) return const {};
    return {'item': i, 'id': _show.items[i].id, 'title': _show.items[i].displayTitle};
  }

  Future<void> dispose() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
  }
}
