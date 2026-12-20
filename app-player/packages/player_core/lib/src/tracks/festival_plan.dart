// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.48.0 (P14, our item 15): THE FESTIVAL PLAN, Settings > Languages for guests: which languages go to the
/// headphones, in order (for example Greek AD, English AD, French, Italian), and the hall's language on the speaker.
/// Phones get every language found. Every new film follows it; a film's own changes are kept and marked; Use the
/// festival plan in the film's sound dialog applies it again. A remux's pinned order (tracks.json) still wins.
/// Kept on this laptop (workspace.json `festival_plan`).
library;

import '../kit/lang_codes.dart';
import 'live_audio.dart' show LiveChoice, layoutPlaces;

/// One headphone language of the plan: an ISO 639 code and the version's role ('' any, `original`, `ad`, `hoh`,
/// `kids`, `easy`, `dub`, ...: the recogniser's roles).
class PlanLanguage {
  const PlanLanguage(this.lang, {this.role = ''});

  final String lang;
  final String role;

  /// `ell:ad`, `fra`.
  String get key => role.isEmpty ? lang : '$lang:$role';

  static PlanLanguage? parse(Object? v) {
    if (v is! String || v.trim().isEmpty) return null;
    final p = v.trim().split(':');
    final l = profileLang(p.first);
    if (l.isEmpty) return null;
    return PlanLanguage(l, role: p.length > 1 ? p[1].trim() : '');
  }

  /// A version of language [lang] and role [role] is this entry.
  bool matches(String lang, String role) =>
      profileLang(lang) == this.lang && (this.role.isEmpty ? role != 'ad' && role != 'commentary' && role != 'spoken' : role == this.role);

  @override
  bool operator ==(Object other) => other is PlanLanguage && other.lang == lang && other.role == role;

  @override
  int get hashCode => Object.hash(lang, role);
}

class FestivalPlan {
  const FestivalPlan({this.headphones = const [], this.speaker = '', this.soundDefaults = const {}});

  /// The headphone languages in order (the first ones get the Auracast slots).
  final List<PlanLanguage> headphones;

  /// The hall's language on Inclusia's speaker (ISO 639-3), '' = the show's hall language.
  final String speaker;

  /// Room for later (2026-10-26, spec item 19, ADR-0036): a per-kind Auto / Mono default (`ad`: `mono`);
  /// kept and written back, not used before Inclusia reports stereo.
  final Map<String, String> soundDefaults;

  bool get isEmpty => headphones.isEmpty && speaker.isEmpty;

  /// Which of [rows] (each version's language and role, in the dialog's order) go to the headphones: at most [slots],
  /// in the plan's order; the indexes into [rows]. A language the plan names twice, or a row matched once, is taken
  /// once.
  List<int> headphonesFor(List<(String, String)> rows, int slots) {
    final out = <int>[];
    for (final e in headphones) {
      if (out.length >= slots) break;
      for (final (i, r) in rows.indexed) {
        if (!out.contains(i) && e.matches(r.$1, r.$2)) {
          out.add(i);
          break;
        }
      }
    }
    return out;
  }

  Map<String, Object?> toJson() => {
        'headphones': [for (final h in headphones) h.key],
        if (speaker.isNotEmpty) 'speaker': speaker,
        if (soundDefaults.isNotEmpty) 'sound_defaults': soundDefaults,
      };

  static FestivalPlan fromJson(Object? v) {
    if (v is! Map) return const FestivalPlan();
    final h = v['headphones'];
    final sd = v['sound_defaults'];
    return FestivalPlan(
      headphones: [for (final x in (h is List ? h : const [])) ?PlanLanguage.parse(x)],
      speaker: v['speaker'] is String ? profileLang(v['speaker'] as String) : '',
      soundDefaults: sd is Map ? {for (final e in sd.entries) if (e.value is String) '${e.key}': e.value as String} : const {},
    );
  }

  FestivalPlan copyWith({List<PlanLanguage>? headphones, String? speaker}) =>
      FestivalPlan(headphones: headphones ?? this.headphones, speaker: speaker ?? this.speaker, soundDefaults: soundDefaults);

  @override
  bool operator ==(Object other) =>
      other is FestivalPlan && other.speaker == speaker && _sameList(other.headphones, headphones) && _sameMap(other.soundDefaults, soundDefaults);

  @override
  int get hashCode => Object.hash(speaker, Object.hashAll(headphones), soundDefaults.length);

  static bool _sameList(List<PlanLanguage> a, List<PlanLanguage> b) =>
      a.length == b.length && [for (var i = 0; i < a.length; i++) a[i] == b[i]].every((x) => x);
  static bool _sameMap(Map<String, String> a, Map<String, String> b) => a.length == b.length && a.entries.every((e) => b[e.key] == e.value);
}

/// 0.49.0 (P15, item 15): the festival plan for a film never opened in its dialog (the player's own plan of its sure
/// versions, [sureLivePlan]): the same rule as the dialog's Use the festival plan. [choice]: the sure versions, the
/// Auracast ones first (the original on position 1), then the phone-only ones. The result: the original stays first,
/// the plan's headphone languages take the other headphone places (in the film's order), every other version goes to
/// the phones, and when the phones would overflow the next versions in order fill free headphone places. [choice]
/// unchanged when the plan names no headphone language, the layout has no phone places (four versions on four
/// broadcasts: no choice), the original is not known, nothing of the plan is in the film, or it cannot fit.
List<LiveChoice> festivalChoice(List<LiveChoice> choice, FestivalPlan plan, {required String layout}) {
  final places = layoutPlaces(layout);
  if (plan.headphones.isEmpty || places.phones == 0 || choice.isEmpty || choice.first.track == null) return choice;
  // the versions of the film in the plan's rows (the original first); an Auracast place without one carried the
  // original again, which the positions fill again ([livePositions])
  final rows = [for (final c in choice) if (c.track != null) c.track!];
  final picks = plan.headphonesFor([for (final t in rows) (t.language ?? '', t.role)], places.auracast);
  if (picks.isEmpty) return choice;
  final aur = <int>{0, ...picks};
  while (aur.length > places.auracast) {
    aur.remove(aur.lastWhere((i) => i != 0));
  }
  List<int> left() => [for (var i = 0; i < rows.length; i++) if (!aur.contains(i)) i];
  while (left().length > places.phones && aur.length < places.auracast) {
    aur.add(left().first);
  }
  if (left().length > places.phones) return choice;
  final on = aur.toList()..sort();
  return [
    for (final i in on) (track: rows[i], auracast: true),
    for (final i in left()) (track: rows[i], auracast: false),
  ];
}
