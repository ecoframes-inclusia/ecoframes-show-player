// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.51.0 (P17, media's rules 1.11): every film evened out to the festival level (-27 LUFS integrated, true peak at most
/// -2 dBTP): one gain per film from its record's measured loudness, capped by the loudest version's true peak ("short
/// by"), never with rules before 1.11, and the operator's off switch per film (`film_gain: false`).
library;

import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

TrackRules? _rules111() {
  final f = File('../../../tools/media/tracks_rules.json');
  if (!f.existsSync()) return null;
  final r = TrackRules.load(f.path);
  return r.since111 ? r : null;
}

ShowItem _film({double? lufs, double? peak, double gainDb = 0, bool? on}) => ShowItem(id: 'f', film: 'f.mkv', title: 'F', extra: {
      'film_tracks': {
        'confirmed': true,
        'read_by': 'ffprobe',
        'broadcasts': [
          {'slot': 'INT', 'usb': [1], 'stream': 1, 'gain_db': gainDb, 'status': 'ok'},
        ],
        if (lufs != null)
          'loudness': {
            'film_lufs': lufs,
            'tracks': [
              {'input': 0, 'stream': 1, 'lufs': lufs, 'true_peak': peak},
            ],
          },
      },
      'film_gain': ?on,
    });

void main() {
  final rules = _rules111();
  final skip = rules == null ? 'tools/media/tracks_rules.json is not rules 1.11 here' : false;

  test('a quiet film comes up to -27 LUFS; a peak that leaves no room holds it back ("short by"); no limiter', () {
    final up = filmLevelOf(_film(lufs: -31, peak: -10), rules)!;
    expect([up.gainDb, up.shortDb, up.applied], [4.0, 0.0, 4.0]);
    final held = filmLevelOf(_film(lufs: -31, peak: -5), rules)!;
    expect([held.gainDb, held.shortDb], [3.0, 1.0]);
    final down = filmLevelOf(_film(lufs: -20, peak: -1), rules)!;
    expect(down.gainDb, -7.0);
  }, skip: skip);

  test('the off switch, a film never measured, an intermission, rules before 1.11', () {
    final off = filmLevelOf(_film(lufs: -31, peak: -10, on: false), rules)!;
    expect([off.on, off.applied, off.gainDb], [false, 0.0, 4.0]);
    final none = filmLevelOf(_film(), rules)!;
    expect([none.gainDb, none.applied], [null, 0.0]);
    expect(filmLevelOf(const ShowItem(id: 'i', film: '', title: 'I', kind: ItemKind.intermission), rules), isNull);
    expect(filmLevelOf(_film(lufs: -31, peak: -10), TrackRules.load('test/fixtures/tracks/rules.json')), isNull);
  }, skip: skip);
}
