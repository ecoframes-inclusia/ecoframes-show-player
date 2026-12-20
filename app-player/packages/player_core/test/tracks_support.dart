// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Shared by the recogniser tests (P11l): the rules file of the repo, and a field-by-field comparison
/// of the Dart recogniser's answer with tools/media/tracks.py's JSON.
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';

/// tools/media/tracks_rules.json of this checkout.
TrackRules repoRules() {
  final p = findTrackRules(start: Directory.current.path, env: const {});
  if (p == null) throw StateError('tools/media/tracks_rules.json not found above ${Directory.current.path}');
  return TrackRules.load(p);
}

String repoRoot() {
  final p = findTrackRules(start: Directory.current.path, env: const {})!;
  return File(p).parent.parent.parent.path;
}

/// The keys of one track compared with tracks.py's answer (`file` is a path, compared apart).
const trackKeys = [
  'label', 'input', 'stream', 'index', 'codec', 'tags', 'flags', 'channels', 'layout', 'sample_rate', //
  'duration', 'role', 'source', 'kind', 'language', 'language_confidence', 'confidence', 'status',
  'language_reasons', 'reasons', 'candidates', 'conflicts', 'notes', 'quality', 'utf8',
  'channel', 'pick', 'source_channels', 'stem', 'cinema', // rules 1.2
  'language_variant', 'language_variant_reason', // rules 1.3
  'encoding', 'text_language', 'text_kind', // rules 1.9
  'sibling_kind', // rules 1.10
  'layout_slot', 'layout_split', 'speakers', 'events', 'for_version', 'tag_check', // rules 1.11 (0.51.0, P17)
  'rate_ok', 'foreign_cues', // rules 1.12 (0.52.1, P19)
];

/// Rules 1.2's additions: compared only when tracks.py wrote them (a tracks.py of rules 1.1 does not).
const _keys12 = {
  'channel', 'pick', 'source_channels', 'stem', 'cinema', 'language_variant', 'language_variant_reason', 'encoding', 'text_language', //
  'text_kind', 'sibling_kind', 'layout_slot', 'layout_split', 'speakers', 'events', 'for_version',
  'rate_ok', 'foreign_cues', // rules 1.12
};

/// The differences between the Dart answer [dart] and tracks.py's [py] (both as tracks.py's JSON);
/// empty = the same, `language_reasons` included (tracks.py lists them since media/mov-findings).
List<String> compareRecognition(Map<String, Object?> dart, Map<String, Object?> py, {String name = ''}) {
  final out = <String>[];
  String j(Object? v) => jsonEncode(_numbers(v));
  for (final k in ['container', 'duration', 'video', 'conflicts', if (py.containsKey('cinema')) 'cinema']) {
    if (j(dart[k]) != j(py[k])) out.add('$name $k: dart ${j(dart[k])} python ${j(py[k])}');
  }
  // rules 1.11 (0.51.0, P17): the files our import left out and the ignored copies, by file name
  for (final k in ['skipped_sidecars', 'ignored_copies']) {
    if (!py.containsKey(k)) continue;
    List<Object?> byName(Object? v) => [
          for (final x in (v as List? ?? const []).cast<Map<Object?, Object?>>()) {...x, 'file': _base(x['file'])},
        ];
    if (j(byName(dart[k])) != j(byName(py[k]))) out.add('$name $k: dart ${j(dart[k])} python ${j(py[k])}');
  }
  for (final kind in ['audio', 'subtitles']) {
    final a = (dart[kind]! as List).cast<Map<String, Object?>>();
    final b = (py[kind]! as List).cast<Map<String, Object?>>();
    if (a.length != b.length) {
      out.add('$name $kind: dart ${a.length} tracks, python ${b.length}');
      continue;
    }
    for (var i = 0; i < a.length; i++) {
      for (final k in trackKeys) {
        if (!a[i].containsKey(k) && !b[i].containsKey(k)) continue;
        if (_keys12.contains(k) && !b[i].containsKey(k)) continue;
        if (j(a[i][k]) != j(b[i][k])) out.add('$name $kind[$i].$k: dart ${j(a[i][k])} python ${j(b[i][k])}');
      }
    }
  }
  return out;
}

/// Whole numbers as integers (Python writes 1.0, Dart's jsonEncode 1.0 too, but 4 vs 4.0 differ).
Object? _numbers(Object? v) => switch (v) {
      final double d when d == d.roundToDouble() && d.abs() < 1e15 => d.toInt(),
      final Map<Object?, Object?> m => {for (final e in m.entries) '${e.key}': _numbers(e.value)},
      final List<Object?> l => [for (final x in l) _numbers(x)],
      _ => v,
    };

/// The Dart recogniser on a fixture's ffprobe JSON and subtitle text (sidecars off).
Future<FilmRecognition> recogniseFixture(TrackRules rules, Map<String, Object?> fix) {
  final texts = ((fix['subtitle_text'] as Map?) ?? const {}).cast<String, Object?>();
  return Recogniser(rules, readSubtitleText: (p, n) async => texts['$n'] as String?)
      .recognise(fix['film']! as String, ProbeInfo.fromFfprobe(fix['ffprobe']! as Map<String, Object?>), sidecars: false);
}

/// makePlan with make_track_fixtures.py's keyword arguments.
TrackPlan planFromArgs(FilmRecognition res, TrackRules rules, Map<String, Object?> a) {
  final over = <String, TrackPin>{
    for (final e in ((a['overrides'] as Map?) ?? const {}).entries)
      '${e.key}': (
        input: ((e.value as List)[0] as num).toInt(),
        stream: ((e.value as List)[1] as num).toInt(),
        channel: (e.value as List).length > 2 ? ((e.value as List)[2] as num).toInt() : null,
      ),
  };
  return makePlan(res, rules,
      channels: (a['channels'] as num?)?.toInt() ?? 8,
      layout: a['layout'] as String?,
      hall: a['hall'] as String?,
      fillMissing: a['fill_missing'] == true,
      acceptProposals: a['accept_proposals'] == true,
      onlySet: a['only_set'] == true,
      compress: a['compress'] != false,
      master: a['master'] as String?,
      venue: a['venue'] as String?,
      festival: a['festival'] as String?,
      overrides: over,
      // 0.49.0 (P15): tracks.py repeats the original for the hall even with no channel free until its rules carry
      // version_priority.repeat_only_with_room (rules 1.10, absent = on): its answers are compared as it made them
      repeatOnlyWithRoom: rules.versionPriority['repeat_only_with_room'] as bool? ?? false);
}

const _versionKeys = [
  'n', 'slot', 'usb', 'status', 'track', 'stem_over', 'reasons', 'broadcast', 'use', 'refusal', 'auracast', 'phone', //
  'usb_channel', 'priority', 'same_as', 'source', 'bed', 'compress', 'loudness', 'gain_db', 'gain_applied',
];

String _base(Object? p) => '$p'.split(RegExp(r'[\\/]')).last;

/// The differences between the Dart plan and tracks.py's make_plan JSON (rules 1.2): every field of
/// every version, the unplaced tracks and why, the layout, the loudness and the live mapping.
List<String> comparePlan(TrackPlan d, Map<String, Object?> py) {
  final out = <String>[];
  String j(Object? v) => jsonEncode(_numbers(v));
  void cmp(String what, Object? a, Object? b) {
    if (j(a) != j(b)) out.add('$what: dart ${j(a)} python ${j(b)}');
  }

  cmp('ok', d.ok, py['ok']);
  cmp('channels', d.channels, py['channels']);
  cmp('usb_layout', d.usbLayout, py['usb_layout']);
  cmp('hall_language', d.hallLanguage, py['hall_language']);
  cmp('priority', d.priority, py['priority']);
  cmp('problems', d.problems, py['problems']);
  cmp('conflicts', d.conflicts, py['conflicts']);
  cmp('warnings', d.warnings, py['warnings']);
  cmp('loudness', d.loudness.toJson(), py['loudness']);
  cmp('cinema', d.cinema, py['cinema']);
  cmp('inputs', [for (final p in d.inputs) _base(p)], [for (final p in py['inputs']! as List) _base(p)]);
  // rules 1.12 (0.52.1, P19): audio_files_info and the track refs' rates, compared when tracks.py wrote them
  Object? as12(Object? dart, Object? python, List<String> keys) =>
      dart is Map && python is Map && !keys.any(python.containsKey) ? ({...dart}..removeWhere((k, _) => keys.contains(k))) : dart;
  const rate12 = ['sample_rate', 'channels', 'rate_ok'];
  cmp('live', as12(d.live?.toJson(), py['live'], const ['audio_files_info']), py['live']);
  if (py.containsKey('naming')) cmp('naming', d.naming?.toJson(), py['naming']);
  cmp('layout', d.layout, py['layout']);
  final versions = (py['versions']! as List).cast<Map<String, Object?>>();
  cmp('versions', d.versions.length, versions.length);
  cmp('slots', d.slots.length, (py['slots']! as List).length);
  for (var i = 0; i < versions.length && i < d.versions.length; i++) {
    final a = d.versions[i].toJson(), b = versions[i];
    final bb = b['broadcast'] as Map?;
    final want = {
      ...b,
      'broadcast': bb == null
          ? null
          : {
              'name': bb['name'] ?? '',
              'program_info': bb['program_info'] ?? '',
              'el': bb['el'] ?? '',
              // rules 1.4 (ADR-0022): what the name was made from
              if (bb.containsKey('program_info_from')) for (final k in BroadcastName.keys14) k: bb[k],
            },
    };
    // the player's own key (the name after the venue) is not tracks.py's
    final ab = a['broadcast'];
    if (ab is Map) a['broadcast'] = {...ab}..remove('name_rest');
    a['track'] = as12(a['track'], want['track'], rate12);
    for (final k in _versionKeys) {
      cmp('${d.versions[i].slot}.$k', a[k], want[k]);
    }
  }
  final unplaced = [for (final u in (py['unplaced']! as List).cast<Map<String, Object?>>()) [u['label'], u['role'], u['language'], u['reason']]];
  cmp('unplaced', [for (final (i, u) in d.unplaced.indexed) [u.label, u.role, u.language, d.unplacedReasons[i]]], unplaced);
  return out;
}
