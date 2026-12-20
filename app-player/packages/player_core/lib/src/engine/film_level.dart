// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.51.0 (P17; media's rules 1.11, our festival level of 2026-10-29): every film evened out to -27 LUFS
/// integrated with its true peak at most -2 dBTP. ONE gain per film, on every output (the hall, Inclusia's card and so the
/// laptop encoder, which reads the same mpv): mpv's `volume-gain`, added to the venue's level. Capped by the loudest
/// version's true peak ("short by X dB" when the cap holds it back), never a limiter (the mix is never altered), and an
/// off switch per film (the item's `film_gain: false`). Shown in Check film and the Inspector.
library;

import '../show/show.dart';
import '../tracks/film_proposal.dart' show FilmTracksRecord;
import '../tracks/track_plan.dart' show filmGain;
import '../tracks/track_rules.dart';

/// The item's key: `false` = the film plays at its own level (the operator's off switch); absent = on.
const filmGainKey = 'film_gain';

/// The film's gain is on (absent or true).
bool filmGainOn(ShowItem item) => item.extra[filmGainKey] != false;

/// The film's gain to the festival level, as [filmGain] gives it from the record's measured loudness: the original's
/// integrated loudness and each version's true peak after its own gain to the film's level.
class FilmLevel {
  const FilmLevel({this.gainDb, this.shortDb = 0, this.why = '', this.on = true});

  /// The gain (dB); null = not known (the film's loudness was not measured: Check film measures it).
  final double? gainDb;

  /// How far the true-peak cap leaves the film under the festival level (dB, 0 = none).
  final double shortDb;

  /// The rules' words: "from the original -31.2 LUFS to -27 LUFS ...".
  final String why;

  /// The operator's switch.
  final bool on;

  /// What mpv applies: the gain while on and known, else 0.
  double get applied => on && gainDb != null ? gainDb! : 0;

  Map<String, Object?> toJson() => {'gain_db': gainDb, if (shortDb > 0) 'short_db': shortDb, 'why': why, if (!on) 'on': false};
}

/// [item]'s level by [rules] (rules 1.11 or later: the festival level; older rules: none). Null for an intermission,
/// a film never read, or rules before 1.11.
FilmLevel? filmLevelOf(ShowItem item, TrackRules? rules) {
  if (item.isIntermission || rules == null || !rules.since111) return null;
  final rec = FilmTracksRecord.of(item);
  if (rec == null) return null;
  final peaks = <double?>[
    for (final b in rec.broadcasts)
      if (b['stream'] is int)
        () {
          final m = rec.measured[(0, b['stream']! as int, b['channel'] is int ? b['channel'] as int : null)] ??
              rec.measured[(null, b['stream']! as int, b['channel'] is int ? b['channel'] as int : null)];
          final tp = m?.truePeak;
          return tp == null ? null : tp + ((b['gain_db'] as num?)?.toDouble() ?? 0);
        }(),
  ];
  final (g, short, why) = filmGain(rec.filmLufs, peaks, rules);
  return FilmLevel(gainDb: g, shortDb: short ?? 0, why: why, on: filmGainOn(item));
}
