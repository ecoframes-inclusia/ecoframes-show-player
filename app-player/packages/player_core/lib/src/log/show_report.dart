// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The one-page report of a show day for the festival (the design notes of the player "The show log"): what
/// was planned and what happened, film by film, how many phones listened per language, and the
/// incidents. Made from the log alone: `show-YYYY-MM-DD.html` (printable) and `.csv` (UTF-8 with a
/// byte-order mark, so Excel reads Greek titles) next to the `.jsonl`.
library;

import 'dart:convert';
import 'dart:io';

import '../engine/show_event.dart';
import '../kit/kit_client.dart' show kitSlowAnswer;
import '../time/athens.dart';
import '../util/atomic_file.dart';
import 'show_log.dart';

/// One film start (or a missed timed start).
class ReportRow {
  ReportRow({required this.id, required this.title, this.planned, this.mode});

  final String id;
  final String title;

  /// Planned Athens time HH:MM:SS (timed starts only).
  final String? planned;
  String? mode;

  /// Athens time HH:MM:SS of the start; null for a missed start.
  String? started;

  /// Seconds late (negative: early), timed starts only.
  double? lateS;

  /// auto, go, play.
  String? how;
  String? ended;

  /// ended (its end), stopped, holding (to the holding picture), replaced (another film loaded),
  /// lost (mpv stopped), missed, running (the log ends while it plays).
  String result = 'running';
  String? endAction;
  double? startPos;
  double? endPos;
  int? phonesAtStart;
  int? phonesPeak;

  /// Phones per broadcast at the peak: "INT 14, EL 18".
  String? perLanguagePeak;
  int blackouts = 0;
  int pauses = 0;
  final notes = <String>[];

  /// An intermission (P11c), not a film: its real length is [playedS], planned [plannedS].
  bool intermission = false;
  int? plannedS;
  bool unplanned = false;

  /// Film time played (end position minus start position), when both are known.
  double? get playedS => startPos != null && endPos != null && endPos! >= startPos! ? endPos! - startPos! : null;
}

/// 0.45.1 (P12o, the Show Player video takes: "the day report's header shows the laptop's computer name"): what
/// the report's header names as the place it was made (Settings > Show day > The day report).
enum ReportOrigin {
  /// The laptop's computer name, as before (the default).
  computer('computer'),

  /// The venues the log names (the shows' venues), else nothing.
  venue('venue'),

  /// A name the operator typed (the festival's), else nothing.
  name('name'),

  /// Nothing.
  none('none');

  const ReportOrigin(this.json);
  final String json;

  static ReportOrigin fromJson(Object? v) => values.where((o) => o.json == v).firstOrNull ?? computer;
}

/// 0.45.1 (P12o): the report header's choice and its typed name.
class ReportHeader {
  const ReportHeader(this.origin, {this.name});

  static const computer = ReportHeader(ReportOrigin.computer);

  final ReportOrigin origin;

  /// The typed name for [ReportOrigin.name].
  final String? name;

  /// The place the header names for [d] (null = none; the computer's name is [ReportOrigin.computer]'s own).
  String? placeOf(ReportData d) => switch (origin) {
        ReportOrigin.venue => d.venues.isEmpty ? null : d.venues.join(', '),
        ReportOrigin.name => (name ?? '').trim().isEmpty ? null : name!.trim(),
        _ => null,
      };

  @override
  bool operator ==(Object other) => other is ReportHeader && other.origin == origin && other.name == name;

  @override
  int get hashCode => Object.hash(origin, name);
}

class ReportData {
  ReportData({
    required this.titles,
    required this.day,
    required this.computer,
    required this.rows,
    required this.incidents,
    required this.clock,
    required this.firstLocal,
    required this.lastLocal,
    required this.logName,
    this.powerPlan,
    this.venues = const [],
  });

  final List<String> titles;
  final String? day;
  final String? computer;
  final List<ReportRow> rows;

  /// "21:03:12  BLACKOUT on (sound on) during Opening".
  final List<String> incidents;

  /// The clock checks: "+0.12 s against gr.pool.ntp.org (3 checks, all within 1 s)".
  final String clock;
  final String? firstLocal;
  final String? lastLocal;
  final String logName;

  /// The Windows power plan at the last pre-show check, in words (0.12.0); null = not checked.
  final String? powerPlan;

  /// 0.32.0 (P11x): the venues the day's shows named, in words ("Cine Aegli (cine-aegli)").
  final List<String> venues;
}

/// The report's words (P6, the design notes of the player "Languages"): English here; the app gives the
/// operator's language. The log keeps its codes and values; the report is made in words from them.
class ReportText {
  const ReportText();

  /// The HTML `lang`.
  String get lang => 'en';

  /// A message from the log (`msg`: its code and values) in words; [en] when there is none.
  String msg(Object? json, String en) => en;

  /// An operator action's name from the log (`blackout`, `next`, ...).
  String action(String name) => name;

  String get theFilm => 'the film';

  // P11c: intermissions.
  String get intermissionTitle => 'Intermission';
  String intermissionNow(String title, String at, String planned) => 'INTERMISSION NOW during $title at $at ($planned planned)';
  /// 0.28.0 (P11t): PLAY NOW interrupted [title] at [at] for [to].
  String playNow(String title, String at, String to) => 'PLAY NOW during $title at $at: $to started';
  String intermissionResult(String planned, {required bool unplanned}) =>
      'intermission, $planned planned${unplanned ? ' (unplanned)' : ''}';
  String intermissionMoved(int deltaS, String ends) =>
      '${deltaS >= 0 ? '+' : '-'}${_mins(deltaS.abs())} (back at ${ends.length >= 5 ? ends.substring(0, 5) : ends})';
  String intermissionEndNote(String how) => switch (how) {
        'go' => 'ended with GO',
        'auto' => 'the film started by itself',
        'play' => 'ended by hand (Resume now)',
        'stopped' => 'stopped to black',
        'holding' => 'ended with the holding picture',
        _ => 'ended: another item loaded',
      };
  static String _mins(int s) => s % 60 == 0 ? '${s ~/ 60} min' : '${s ~/ 60} min ${s % 60} s';
  String get reportTitle => 'Show report';

  // 0.32.0 (P11x): the venue.
  String get venueHeading => 'Venue';
  String get venueNone => "none named: the show files' own settings";
  String venue(String name, String id, {required bool found}) => found ? '$name ($id)' : '$id (not in the venue library)';
  String titleSuffix(String title) => '$title: report';
  String appRestarted(String title) => 'the Show Player started again while $title was running';
  String engineLost(String what, String at) => 'mpv stopped while $what was at $at';
  String blackoutOn({required bool silent, String? during}) =>
      'BLACKOUT (${silent ? 'sound stopped' : 'sound on'})${during != null ? ' during $during' : ''}';
  String get blackoutLifted => 'BLACKOUT lifted';
  String alarm(String text) => 'ALARM: $text';
  String audioCheck(String what, List<String> problems) => 'audio check ($what): ${problems.join('; ')}';
  String missedStart(String title, String planned, String reason) => 'MISSED START: $title ($planned): $reason';
  String disarmed(String what, String reason) => 'timed start disarmed: $what: $reason';
  String get clockJumped => 'the clock jumped';
  String armFailed(String what, String reason) => 'arming failed: $what: $reason';
  String kitOffline(String error) =>
      kitSlowAnswer(error) ? 'INCLUSIA DID NOT ANSWER: $error (its status may be busy)' : 'INCLUSIA OFFLINE: $error';
  String refused(String action, String reason) => 'refused $action: $reason';
  String checks(Object? fails, Object? warns) => 'pre-show checks: $fails to fix, $warns to look at';
  String resumed(String what, String at) => 'resumed $what at $at (paused, BLACKOUT on)';
  String resumedNote(String at) => 'resumed at $at';
  String get monitorOff => 'the confidence monitor turned itself off';
  String kitResult(String command, int? t, String result, String message) =>
      'Inclusia: $command${t == null ? '' : ' (T $t ms)'}: ${result == 'done' ? 'done' : '$result: $message'}';
  String kitPending(String what, String result) => 'Inclusia: "$what" $result on its touchscreen';
  String cueFailed(String name, String title, String error) => 'cue "$name" of $title failed: $error';
  String cueSkipped(String name, String title, String reason) => 'cue "$name" of $title not sent: $reason';

  /// A projector line of the log (P6, PJLink) in words: a command and its answer, offline, back,
  /// the power; null = not for the report.
  String? projector(Map<String, Object?> l) {
    if (l['command'] != null) {
      final answer = l['sent'] == false ? 'not sent' : '${l['answer'] ?? l['code'] ?? '?'}';
      return 'projector: ${l['command']} -> $answer';
    }
    if (l['online'] == false) return 'PROJECTOR OFFLINE: ${msg(l['msg'], '${l['code'] ?? ''}')}';
    if (l['online'] == true) return 'the projector answers again';
    if (l['power'] != null) return 'projector: ${l['power']}';
    return null;
  }

  String get clockNotChecked => 'not checked';
  String clockNotCheckedBecause(String problem) => 'not checked: $problem';
  String clockSummary(int count, double worst, int problems) =>
      '$count check(s); the largest offset ${worst >= 0 ? '+' : ''}${worst.toStringAsFixed(2)} s'
      '${worst.abs() > 1 ? ' (more than 1 s)' : ' (within 1 s)'}'
      '${problems == 0 ? '' : '; $problems without an answer'}';
  List<String> get columns => const [
        'Film', 'Planned', 'Started', 'Late', 'Start', 'Ended', 'Played', 'How it ended', //
        'Phones at start', 'Phones at peak', 'Per language at peak', 'Notes',
      ];
  String how(String? mode) => switch (mode) { 'auto' => 'by itself', 'go' => 'GO', 'play' => 'by hand', 'play_now' => 'PLAY NOW', _ => '' };
  String result(String result, String? endAction) => switch (result) {
        'ended' => 'its end${endAction == null ? '' : ' (then ${endAction.replaceAll('_', ' ')})'}',
        'stopped' => 'stopped to black',
        'holding' => 'stopped, holding picture',
        'replaced' => 'another film loaded',
        'intermission' => 'stopped for an intermission (INTERMISSION NOW)',
        'play_now' => 'stopped by PLAY NOW',
        'lost' => 'mpv stopped',
        'missed' => 'MISSED',
        _ => 'running when the log ends',
      };
  String late(double s) {
    if (s.abs() < 1) return 'on time';
    final a = s.abs().round();
    final t = a < 60 ? '$a s' : '${a ~/ 60} min ${(a % 60).toString().padLeft(2, '0')} s';
    return s < 0 ? '$t early' : t;
  }

  /// 0.56.4 (D4, F29): a start that was to start by itself, held by the sound check (or BLACKOUT), started by GO.
  String heldStart(double lateS, String? code) =>
      '${switch (code) {'engine.audio_failed' => 'held by the sound check', 'engine.blackout_silent' => 'held by BLACKOUT without sound', _ => 'did not start by itself'}}, '
      'started by hand ${lateS.abs() < 1 ? 'on time' : '${late(lateS)} late'}';
  String blackouts(int n) => '$n blackout(s)';
  String pauses(int n) => '$n pause(s)';
  String meta(
          {required String day,
          required String from,
          required String to,
          required int played,
          required int missed,
          int? peak,
          String? computer,
          String? place,
          required String logName}) =>
      'Show day $day · log $from to $to (Athens time) · $played film start(s), $missed missed'
      '${peak == null ? '' : ' · most phones at once: $peak'}${computer == null ? '' : ' · laptop $computer'}'
      '${place == null ? '' : ' · $place'} · $logName';
  String get noFilm => 'No film was started.';

  /// A command from a remote (OSC in, P8): done, nothing to do, or refused with the reason.
  String remote(String command, String from, String result, String reason) => switch (result) {
        'done' => 'Remote control: $command ($from)',
        'nothing' => 'Remote control: $command ($from): $reason',
        'unreadable' => 'Remote control: an unreadable message from $from',
        _ => 'Remote control refused: $command ($from): $reason',
      };
  String remoteCommand(String word, Object? on) => '${switch (word) {
        'blackout' => 'BLACKOUT',
        'go' => 'GO',
        'next' => 'next item',
        'previous' => 'previous item',
        'holding' => 'holding picture',
        _ => word,
      }}${on == null ? '' : on == true ? ' on' : ' off'}';
  String remoteSender(String from) => 'OSC from $from ignored: not an allowed address';
  String get incidents => 'Incidents';
  String get none => 'None.';
  String get laptopClock => 'Laptop clock';

  /// The Windows power plan at the last pre-show check (0.12.0, the design notes of the player "Pre-show
  /// checks"): [plan] is the English name the log keeps, [guid] its GUID (for other languages).
  String get powerPlanHeading => 'Laptop power plan';
  String planName(String? guid, String plan) => plan;
  String powerPlan(String plan, bool ok, String at) => ok
      ? '$plan (pre-show check at $at)'
      : '$plan, not High performance (pre-show check at $at): Windows may leave USB audio slots to Inclusia empty '
          'while the laptop is busy';
  String get powerPlanNotChecked => 'not checked (no pre-show check of a Windows laptop in this log)';
  /// 0.49.0 (P15): mpv's sound clock lost [ms] at [film] (the streams got silence, the film runs later since).
  String soundStall(int ms, String film) => 'the sound stalled for about $ms ms at $film (the laptop side): the film runs '
      '$ms ms later since';
  String powerPlanSet(String plan, String? error) =>
      error == null ? 'power plan switched to $plan by the operator' : 'switching the power plan to $plan failed: $error';
  String madeBy(String logName) =>
      'Made by the EcoFrames Show Player from $logName. Phones: listeners with a direct copy (ADR-0014); '
      'Auracast listeners are not counted.';
}

class ShowReport {
  ShowReport._();

  /// Reads the log at [jsonlPath], writes the `.html` and `.csv` next to it in [text]'s words;
  /// returns the HTML path.
  static Future<String> writeFor(String jsonlPath, {ReportText text = const ReportText(), ReportHeader header = ReportHeader.computer}) async {
    final data = build(ShowLog.read(jsonlPath), logName: File(jsonlPath).uri.pathSegments.last, text: text);
    final base = jsonlPath.endsWith('.jsonl') ? jsonlPath.substring(0, jsonlPath.length - 6) : jsonlPath;
    await writeFileAtomic('$base.html', html(data, text: text, header: header));
    await writeFileAtomic('$base.csv', '﻿${csv(data, text: text)}');
    return '$base.html';
  }

  static ReportData build(List<Map<String, Object?>> lines, {String logName = '', ReportText text = const ReportText()}) {
    final t = text;
    final rows = <ReportRow>[];
    final incidents = <String>[];
    final titles = <String>[];
    String? day, computer, firstLocal, lastLocal;
    final planned = <String, Map<String, Object?>>{}; // id -> its item in the last show_open
    ReportRow? open; // the film that runs now
    ReportRow? inter; // the intermission that runs now (P11c)
    Map<String, Object?>? kit; // the latest kit snapshot
    String? powerPlan;
    final venues = <String>[];
    final clockOffsets = <double>[];
    final clockProblems = <String>[];
    final resumedAt = <String, String>{}; // id -> the position it was resumed at
    // The scheduler writes timed_started just before the engine's started line.
    final lateById = <String, ({double? late, String? mode, String? held})>{};

    String loc(Map<String, Object?> l) => '${l['local'] ?? ''}';
    String what(Map<String, Object?> l) => '${l['title'] ?? l['id'] ?? t.theFilm}';
    String why(Map<String, Object?> l, [String key = 'reason']) => t.msg(l['msg'], '${l[key] ?? ''}');

    void peak(Map<String, Object?>? snap) {
      final r = open;
      if (r == null || snap == null || snap['online'] != true) return;
      final p = snap['phones'];
      if (p is! int) return;
      if (r.phonesPeak == null || p > r.phonesPeak!) {
        r.phonesPeak = p;
        r.perLanguagePeak = _perLanguage(snap);
      }
    }

    void close(String result, Map<String, Object?> l) {
      final r = open;
      if (r == null) return;
      r.result = result;
      r.ended = loc(l);
      final pos = l['position'];
      if (pos is num) r.endPos = pos.toDouble();
      peak(l['kit'] as Map<String, Object?>?);
      open = null;
    }

    for (final l in lines) {
      firstLocal ??= loc(l);
      lastLocal = loc(l);
      final type = l['type'];
      switch (type) {
        case 'app_start':
          computer ??= l['computer'] as String?;
          if (open != null) {
            incidents.add('${loc(l)}  ${t.appRestarted(open!.title)}');
            close('lost', l);
          }
        case 'engine_lost':
          incidents.add('${loc(l)}  ${t.engineLost(what(l), _clock(l['position']))}');
          if (open != null) close('lost', l);
        case 'show_open':
          final t = '${l['title'] ?? ''}';
          if (t.isNotEmpty && !titles.contains(t)) titles.add(t);
          final ven = l['venue'];
          if (ven is Map) {
            final w = text.venue('${ven['name'] ?? ven['id']}', '${ven['id']}', found: ven['found'] != false);
            if (!venues.contains(w)) venues.add(w);
          }
          day = (l['day'] as String?) ?? day;
          planned.clear();
          final items = l['items'];
          if (items is List) {
            for (final it in items) {
              if (it is Map<String, Object?> && it['id'] is String) planned[it['id'] as String] = it;
            }
          }
        case 'venue_switch':
          // 0.32.0 (P11x): the show's venue changed in the Settings.
          final ven = l['venue'];
          if (ven is Map) {
            final w = text.venue('${ven['name'] ?? ven['id']}', '${ven['id']}', found: ven['found'] != false);
            if (!venues.contains(w)) venues.add(w);
          }
        case 'show_edit':
          // The playlist editor (P3b): the planned times as they are now.
          final items = l['items'];
          if (items is List) {
            planned.clear();
            for (final it in items) {
              if (it is Map<String, Object?> && it['id'] is String) planned[it['id'] as String] = it;
            }
          }
        // P11c: an intermission is a row of its own with its real length; INTERMISSION NOW an incident.
        case ShowEvent.intermissionNow:
          incidents.add('${loc(l)}  ${t.intermissionNow(what(l), _clock(l['position']), _clock(l['planned_s']))}');
          close('intermission', l);
        // P11t: PLAY NOW cut a film: an incident; the film it started is a row of its own.
        case ShowEvent.playNow:
          incidents.add('${loc(l)}  ${t.playNow(what(l), _clock(l['position']), '${l['to_title'] ?? ''}')}');
          close('play_now', l);
        case ShowEvent.intermission:
          if (open != null) close('replaced', l);
          final r = ReportRow(id: '${l['id'] ?? 'intermission'}', title: l['id'] == null ? t.intermissionTitle : what(l))
            ..intermission = true
            ..unplanned = l['unplanned'] == true
            ..plannedS = (l['planned_s'] as num?)?.round()
            ..started = loc(l)
            ..startPos = 0;
          rows.add(r);
          inter = r;
        case ShowEvent.intermissionChanged:
          final d = l['delta_s'];
          if (d is num && d != 0) inter?.notes.add(t.intermissionMoved(d.round(), '${l['ends'] ?? ''}'));
        case ShowEvent.intermissionEnd:
          final r = inter;
          if (r != null) {
            r.ended = loc(l);
            final len = l['length_s'];
            if (len is num) r.endPos = len.toDouble();
            r.result = 'intermission_end';
            r.how = '${l['how'] ?? ''}';
            r.notes.add(t.intermissionEndNote(r.how!));
            inter = null;
          }
        case ShowEvent.started:
          if (open != null) close('replaced', l);
          final id = '${l['id'] ?? ''}';
          final p = planned[id];
          final r = ReportRow(id: id, title: what(l), planned: _hms(p?['start_at']), mode: p?['start_mode'] as String?);
          r.started = loc(l);
          r.how = l['mode'] as String?;
          final pos = l['position'];
          if (pos is num) r.startPos = pos.toDouble();
          final k = l['kit'];
          if (k is Map<String, Object?> && k['online'] == true && k['phones'] is int) r.phonesAtStart = k['phones'] as int;
          final res = resumedAt.remove(id);
          if (res != null) r.notes.add(t.resumedNote(res));
          final late = lateById.remove(id);
          if (late != null) {
            r.lateS = late.late;
            r.mode ??= late.mode;
            if (late.held != null) r.notes.add(t.heldStart(late.late ?? 0, late.held!.isEmpty ? null : late.held));
          }
          rows.add(r);
          open = r;
          peak(k is Map<String, Object?> ? k : kit);
        case ShowEvent.timedStarted:
          final late = l['late_s'];
          final r = open;
          // 0.56.4 (D4, F29): held by the sound check and started by GO: said in the row, once
          final held = l['held_by'] is String ? '${l['held_code'] ?? ''}' : null;
          if (r != null && r.id == l['id'] && r.lateS == null) {
            if (late is num) r.lateS = late.toDouble();
            r.mode ??= l['mode'] as String?;
            if (held != null) r.notes.add(t.heldStart(late is num ? late.toDouble() : 0, held.isEmpty ? null : held));
          } else {
            lateById['${l['id']}'] = (late: late is num ? late.toDouble() : null, mode: l['mode'] as String?, held: held);
          }
        case ShowEvent.ended:
          if (open != null) {
            open!.endAction = l['end_action'] as String?;
            close('ended', l);
          }
        case ShowEvent.stopped:
          close('stopped', l);
        case ShowEvent.holding:
          close('holding', l);
        case ShowEvent.cued || ShowEvent.armed:
          if (open != null) close('replaced', l);
        case ShowEvent.paused:
          open?.pauses++;
        case ShowEvent.blackout:
          if (l['on'] == true) {
            open?.blackouts++;
            incidents.add('${loc(l)}  ${t.blackoutOn(silent: l['sound'] == false, during: open?.title)}');
          } else {
            incidents.add('${loc(l)}  ${t.blackoutLifted}');
          }
        case ShowEvent.alarm:
          final en = '${l['text'] ?? ''}';
          final words = why(l, 'text');
          incidents.add('${loc(l)}  ${t.alarm(words)}');
          open?.notes.add(words);
          if (en.contains('ENGINE STOPPED') && open != null) close('lost', l);
        case ShowEvent.audioCheck:
          final p = l['problems'];
          final ms = l['msgs'];
          if (p is List && p.isNotEmpty) {
            final words = [for (var i = 0; i < p.length; i++) t.msg(ms is List && i < ms.length ? ms[i] : null, '${p[i]}')];
            incidents.add('${loc(l)}  ${t.audioCheck(what(l), words)}');
          }
        case ShowEvent.timedMissed:
          final id = '${l['id'] ?? ''}';
          final p = planned[id];
          final r = ReportRow(id: id, title: what(l), planned: _hms(p?['start_at']) ?? _plannedLocal(l), mode: l['mode'] as String?)
            ..result = 'missed'
            ..notes.add(why(l));
          rows.add(r);
          incidents.add('${loc(l)}  ${t.missedStart(r.title, r.planned ?? '?', why(l))}');
        case ShowEvent.timedDisarmed:
          incidents.add('${loc(l)}  ${t.disarmed(what(l), why(l))}');
        case ShowEvent.clockJump:
          incidents.add('${loc(l)}  ${l['reason'] == null ? t.clockJumped : why(l)}');
        case ShowEvent.timedArmFailed:
          incidents.add('${loc(l)}  ${t.armFailed(what(l), why(l))}');
        case 'kit':
          final was = kit;
          kit = l;
          if (was != null && was['online'] == true && l['online'] == false) {
            incidents.add('${loc(l)}  ${t.kitOffline('${l['error'] ?? ''}')}');
          }
          peak(l);
        case 'clock':
          final o = l['offset_s'];
          if (o is num) {
            clockOffsets.add(o.toDouble());
          } else {
            clockProblems.add('${loc(l)} ${l['error'] ?? t.clockNotChecked}');
          }
        case 'refused':
          incidents.add('${loc(l)}  ${t.refused(t.action('${l['action']}'), why(l))}');
        case 'checks':
          final fails = l['fail'], warns = l['warn'];
          if ((fails is int && fails > 0) || (warns is int && warns > 0)) {
            incidents.add('${loc(l)}  ${t.checks(fails, warns)}');
          }
          // 0.12.0: the power plan, whatever its state (the results list keeps only the others).
          final pp = l['power_plan'];
          if (pp is Map) {
            final guid = pp['guid'] is String ? pp['guid'] as String : null;
            powerPlan = t.powerPlan(t.planName(guid, '${pp['plan'] ?? guid ?? '?'}'), pp['status'] == 'pass', loc(l));
          }
        // 0.49.0 (P15, a request 5): a sound stall of the laptop's mpv
        case 'sound_stall':
          incidents.add('${loc(l)}  ${t.soundStall((l['ms'] as num?)?.toInt() ?? 0, _clock(l['position']))}');
        case 'power_plan_set':
          final to = l['to'] is String ? l['to'] as String : null;
          incidents.add('${loc(l)}  ${t.powerPlanSet(t.planName(to, '${l['to_name'] ?? to ?? '?'}'), l['error'] as String?)}');
        case 'resume':
          incidents.add('${loc(l)}  ${t.resumed(what(l), _clock(l['position']))}');
          resumedAt['${l['id']}'] = _clock(l['position']);
        case 'monitor_off':
          incidents.add('${loc(l)}  ${l['reason'] == null ? t.monitorOff : why(l)}');
        // P4: what the player asked the kit, and the cues that did not go out
        case 'kit_result':
          final r = l['result'];
          if (r == 'done' || r == 'pending' || r == 'refused' || r == 'failed') {
            final tMs = l['presentation_ms'];
            incidents.add('${loc(l)}  ${t.kitResult('${l['command']}', tMs is int ? tMs : null, '$r', why(l, 'message'))}');
          }
        case 'kit_pending_result':
          incidents.add('${loc(l)}  ${t.kitPending('${l['what']}', '${l['result']}')}');
        case 'cue_failed':
          incidents.add('${loc(l)}  ${t.cueFailed('${l['name']}', '${l['title']}', why(l, 'error'))}');
        // OSC in (P8): every command a remote sent, and every refusal.
        case 'remote':
          final cmd = l['command'] == null ? '${l['path'] ?? ''}' : t.remoteCommand('${l['command']}', l['on']);
          final r = l['reason'];
          final en = r is Map ? '${r['en'] ?? ''}' : '${r ?? ''}';
          incidents.add('${loc(l)}  ${t.remote(cmd, '${l['from'] ?? ''}', '${l['result'] ?? ''}', t.msg(r, en))}');
        case 'remote_refused_sender':
          incidents.add('${loc(l)}  ${t.remoteSender('${l['from'] ?? ''}')}');
        case 'cue_skipped' when l['kind'] == 'osc':
          incidents.add('${loc(l)}  ${t.cueSkipped('${l['name']}', '${l['title']}', why(l))}');
        case 'projector':
          final p = t.projector(l);
          if (p != null) incidents.add('${loc(l)}  $p');
      }
    }

    String clock;
    if (clockOffsets.isEmpty) {
      clock = clockProblems.isEmpty ? t.clockNotChecked : t.clockNotCheckedBecause(clockProblems.last);
    } else {
      final worst = clockOffsets.reduce((a, b) => a.abs() >= b.abs() ? a : b);
      clock = t.clockSummary(clockOffsets.length, worst, clockProblems.length);
    }
    return ReportData(
      titles: titles,
      day: day,
      computer: computer,
      rows: rows,
      incidents: incidents,
      clock: clock,
      firstLocal: firstLocal,
      lastLocal: lastLocal,
      logName: logName,
      powerPlan: powerPlan,
      venues: venues,
    );
  }

  static List<String> _cells(ReportRow r, ReportText t) => [
        r.title,
        r.planned ?? '',
        r.started ?? '',
        r.lateS == null ? '' : t.late(r.lateS!),
        r.intermission ? '' : t.how(r.how),
        r.ended ?? '',
        r.playedS == null ? '' : _clock(r.playedS),
        r.intermission ? t.intermissionResult(_clock(r.plannedS), unplanned: r.unplanned) : t.result(r.result, r.endAction),
        r.phonesAtStart?.toString() ?? '',
        r.phonesPeak?.toString() ?? '',
        r.perLanguagePeak ?? '',
        [
          if (r.blackouts > 0) t.blackouts(r.blackouts),
          if (r.pauses > 0) t.pauses(r.pauses),
          ...r.notes,
        ].join('; '),
      ];

  static String csv(ReportData d, {ReportText text = const ReportText()}) {
    String q(String s) => s.contains(RegExp(r'[",\r\n]')) ? '"${s.replaceAll('"', '""')}"' : s;
    final b = StringBuffer()..write('${text.columns.map(q).join(',')}\r\n');
    for (final r in d.rows) {
      b.write('${_cells(r, text).map(q).join(',')}\r\n');
    }
    return b.toString();
  }

  static String html(ReportData d, {ReportText text = const ReportText(), ReportHeader header = ReportHeader.computer}) {
    final t = text;
    String e(String s) => const HtmlEscape().convert(s);
    final title = d.titles.isEmpty ? t.reportTitle : d.titles.join(' / ');
    final played = d.rows.where((r) => r.result != 'missed' && !r.intermission).length;
    final missed = d.rows.where((r) => r.result == 'missed').length;
    final peaks = d.rows.map((r) => r.phonesPeak).whereType<int>();
    final b = StringBuffer()
      ..writeln('<!doctype html><html lang="${t.lang}"><head><meta charset="utf-8">')
      ..writeln('<meta name="viewport" content="width=device-width, initial-scale=1">')
      ..writeln('<title>${e(t.titleSuffix(title))}</title>')
      ..writeln('<style>'
          'body{font-family:"Noto Sans","Segoe UI",Arial,sans-serif;color:#111;background:#fff;margin:24px;font-size:13px}'
          'h1{font-size:20px;margin:0 0 4px}h2{font-size:15px;margin:18px 0 6px}'
          '.meta{color:#444;margin-bottom:10px}table{border-collapse:collapse;width:100%}'
          'th,td{border:1px solid #bbb;padding:4px 6px;text-align:left;vertical-align:top}'
          'th{background:#eee}td.n{text-align:right;font-variant-numeric:tabular-nums}'
          'tr.missed td{background:#fdecea}tr.intermission td{background:#f1f3f7;font-style:italic}ul{margin:0;padding-left:18px}'
          '@media print{body{margin:10mm}h2{break-after:avoid}}'
          '</style></head><body>')
      ..writeln('<h1>${e(title)}</h1>')
      ..writeln('<div class="meta">${e(t.meta(
            day: d.day ?? '?',
            from: d.firstLocal ?? '',
            to: d.lastLocal ?? '',
            played: played,
            missed: missed,
            peak: peaks.isEmpty ? null : peaks.reduce((a, b) => a > b ? a : b),
            computer: header.origin == ReportOrigin.computer ? d.computer ?? '?' : null,
            place: header.placeOf(d),
            logName: d.logName,
          ))}</div>')
      ..writeln('<p class="meta">${e(t.venueHeading)}: ${e(d.venues.isEmpty ? t.venueNone : d.venues.join(', '))}</p>')
      ..writeln('<table><thead><tr>${t.columns.map((c) => '<th>${e(c)}</th>').join()}</tr></thead><tbody>');
    for (final r in d.rows) {
      final c = _cells(r, t);
      b.writeln('<tr${r.result == 'missed' ? ' class="missed"' : (r.intermission ? ' class="intermission"' : '')}>'
          '${[for (var i = 0; i < c.length; i++) '<td${i >= 1 && i <= 9 ? ' class="n"' : ''}>${e(c[i])}</td>'].join()}</tr>');
    }
    if (d.rows.isEmpty) b.writeln('<tr><td colspan="${t.columns.length}">${e(t.noFilm)}</td></tr>');
    b
      ..writeln('</tbody></table>')
      ..writeln('<h2>${e(t.incidents)}</h2>')
      ..writeln(d.incidents.isEmpty
          ? '<p>${e(t.none)}</p>'
          : '<ul>${d.incidents.map((i) => '<li>${e(i)}</li>').join()}</ul>')
      ..writeln('<h2>${e(t.laptopClock)}</h2><p>${e(d.clock)}</p>')
      ..writeln('<h2>${e(t.powerPlanHeading)}</h2><p>${e(d.powerPlan ?? t.powerPlanNotChecked)}</p>')

      ..writeln('<p class="meta">${e(t.madeBy(d.logName))}</p>')
      ..writeln('</body></html>');
    return b.toString();
  }

  /// "1:23:45" or "4:05".
  static String _clock(Object? secs) {
    if (secs is! num) return '';
    final s = secs.round();
    final h = s ~/ 3600, m = s ~/ 60 % 60, x = s % 60;
    return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:${x.toString().padLeft(2, '0')}' : '$m:${x.toString().padLeft(2, '0')}';
  }

  static String? _hms(Object? startAt) {
    if (startAt is! String) return null;
    return startAt.length == 5 ? '$startAt:00' : startAt;
  }

  static String? _plannedLocal(Map<String, Object?> l) {
    final p = DateTime.tryParse('${l['planned']}');
    return p == null ? null : AthensTime(p).hms;
  }

  static String? _perLanguage(Map<String, Object?> snap) {
    final b = snap['broadcasts'];
    if (b is! List) return null;
    final parts = <String>[];
    for (final x in b) {
      if (x is Map && x['phones'] is int && (x['phones'] as int) > 0) {
        parts.add('${x['name'] ?? x['lang'] ?? '?'} ${x['phones']}');
      }
    }
    return parts.isEmpty ? null : parts.join(', ');
  }
}
