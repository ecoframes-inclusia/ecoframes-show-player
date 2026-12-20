// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The laptop's own settings that came with the Settings window (0.20.0, P11i; the design notes of the player
/// "Version 0.20.0 (P11i)"): how new items are made. Kept in `workspace.json` with the language and
/// the skin; used only while editing (the show file holds what plays, each item with its own values).
library;

import 'package:player_core/player_core.dart';

/// Settings > Playing films: the end action of films added to the playlist, the gentle stop and restart
/// of a split film (fade out, overlap, fade in), and a new intermission's length and end. Before
/// 0.20.0 these were fixed: holding, 2 s, 5 s, 2 s, 15 min, GO (still the defaults).
class NewItemDefaults {
  const NewItemDefaults({
    this.endAction = EndAction.holding,
    this.fadeOutS = 2.0,
    this.overlapS = 5.0,
    this.fadeInS = 2.0,
    this.intermissionLengthS = IntermissionConfig.defaultLengthS,
    this.intermissionEnd = IntermissionEnd.go,
  });

  /// The split dialog's limits (s): a fade 0..10, the overlap 0..60 (the Edit panel's).
  static const maxFadeS = 10.0;
  static const maxOverlapS = 60.0;

  final EndAction endAction;
  final double fadeOutS;
  final double overlapS;
  final double fadeInS;
  final int intermissionLengthS;
  final IntermissionEnd intermissionEnd;

  NewItemDefaults copyWith(
          {EndAction? endAction,
          double? fadeOutS,
          double? overlapS,
          double? fadeInS,
          int? intermissionLengthS,
          IntermissionEnd? intermissionEnd}) =>
      NewItemDefaults(
        endAction: endAction ?? this.endAction,
        fadeOutS: fadeOutS ?? this.fadeOutS,
        overlapS: overlapS ?? this.overlapS,
        fadeInS: fadeInS ?? this.fadeInS,
        intermissionLengthS: intermissionLengthS ?? this.intermissionLengthS,
        intermissionEnd: intermissionEnd ?? this.intermissionEnd,
      );

  /// A new intermission's settings (the playlist's button, Ctrl+Shift+I, SPLIT HERE, INTERMISSION NOW).
  IntermissionConfig get intermission => IntermissionConfig(lengthS: intermissionLengthS, end: intermissionEnd);

  Map<String, Object?> toJson() => {
        'end_action': endAction.json,
        'fade_out_s': fadeOutS,
        'overlap_s': overlapS,
        'fade_in_s': fadeInS,
        'intermission_length_s': intermissionLengthS,
        'intermission_end': intermissionEnd.json,
      };

  /// From `workspace.json`; a missing or broken value is its default (never throws).
  static NewItemDefaults fromJson(Object? j) {
    const d = NewItemDefaults();
    if (j is! Map<String, Object?>) return d;
    double secs(Object? v, double max, double def) => v is num && v >= 0 && v <= max ? v.toDouble() : def;
    final len = j['intermission_length_s'];
    return NewItemDefaults(
      endAction: j['end_action'] is String ? EndAction.fromJson(j['end_action']! as String) ?? d.endAction : d.endAction,
      fadeOutS: secs(j['fade_out_s'], maxFadeS, d.fadeOutS),
      overlapS: secs(j['overlap_s'], maxOverlapS, d.overlapS),
      fadeInS: secs(j['fade_in_s'], maxFadeS, d.fadeInS),
      intermissionLengthS: len is int && len >= IntermissionConfig.minLengthS && len <= IntermissionConfig.maxLengthS
          ? len
          : d.intermissionLengthS,
      intermissionEnd: j['intermission_end'] is String
          ? IntermissionEnd.fromJson(j['intermission_end']! as String) ?? d.intermissionEnd
          : d.intermissionEnd,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is NewItemDefaults &&
      other.endAction == endAction &&
      other.fadeOutS == fadeOutS &&
      other.overlapS == overlapS &&
      other.fadeInS == fadeInS &&
      other.intermissionLengthS == intermissionLengthS &&
      other.intermissionEnd == intermissionEnd;

  @override
  int get hashCode => Object.hash(endAction, fadeOutS, overlapS, fadeInS, intermissionLengthS, intermissionEnd);
}
