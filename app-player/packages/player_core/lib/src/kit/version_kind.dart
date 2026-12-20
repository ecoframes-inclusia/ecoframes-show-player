// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.47.0 (P13, our item 16 of 2026-10-26): what kind of version a broadcast or phone stream carries, read
/// from the words of its name and program info (the ADR-0022 names carry a role word: "Ελληνικά - ακουστική
/// περιγραφή", "English AD", "Cinema KIDS"), so the operator's screen can name it in the operator's language
/// ("Greek audio description") whatever language the audience-facing name is in. A word not found: [unknown] (the
/// language name alone).
library;

enum VersionKind { unknown, original, dubbed, audioDescription, clearDialogue, kids }

/// The role words of the names the player and media write (tracks_rules.json role_words, EN and EL packs) and the
/// usual abbreviations, lowercase, accents folded.
const _words = <VersionKind, List<String>>{
  VersionKind.audioDescription: [
    'audio description', 'audiodescription', 'audio-description', 'described', 'ακουστικη περιγραφη', 'περιγραφη', //
    'audiodeskription', 'audiodescripcion', 'audiodescrizione', 'audiodescricao',
  ],
  VersionKind.clearDialogue: ['clear dialogue', 'clear dialog', 'clear', 'καθαρος διαλογος', 'καθαρος', 'dialogue+'],
  VersionKind.kids: ['kids', 'children', 'παιδικη', 'παιδικο', 'παιδια', 'kinder', 'enfants', 'ninos'],
  VersionKind.original: ['original', 'πρωτοτυπη', 'πρωτοτυπο', 'version originale', ' ov', 'vo'],
  VersionKind.dubbed: ['dubbed', 'dub', 'μεταγλωττισμενη', 'μεταγλωττιση', 'doublage', 'synchron'],
};

/// The abbreviations that stand alone as a word (`English AD`, `EL AD`).
const _alone = <String, VersionKind>{'ad': VersionKind.audioDescription, 'ov': VersionKind.original, 'vo': VersionKind.original};

String _fold(String s) {
  const from = 'άέήίόύώϊϋΐΰ';
  const to = 'αεηιουωιυιυ';
  final b = StringBuffer();
  for (final r in s.toLowerCase().runes) {
    final c = String.fromCharCode(r);
    final i = from.indexOf(c);
    b.write(i < 0 ? (c == 'ς' ? 'σ' : c) : to[i]);
  }
  return b.toString().replaceAll('ς', 'σ');
}

/// 0.52.0 (P18): the kind by the plan's `role` when it says one (control-api.md "Each version's role"), else by the
/// words of the name and program info (an older hub, `unknown`, a role without a kind of its own).
VersionKind versionKindFor(String role, String name, String info) => switch (role) {
      'original' => VersionKind.original,
      'dub' => VersionKind.dubbed,
      'ad' => VersionKind.audioDescription,
      'hoh' => VersionKind.clearDialogue,
      'kids' => VersionKind.kids,
      _ => versionKindOf(name, info),
    };

/// The kind of the version named [name] with program info [info].
VersionKind versionKindOf(String name, String info) {
  final text = _fold('$name $info');
  final tokens = text.split(RegExp(r'[^\p{L}\p{N}+]+', unicode: true)).where((t) => t.isNotEmpty).toSet();
  for (final e in _alone.entries) {
    if (tokens.contains(e.key)) return e.value;
  }
  for (final k in const [VersionKind.audioDescription, VersionKind.clearDialogue, VersionKind.kids, VersionKind.original, VersionKind.dubbed]) {
    for (final w in _words[k]!) {
      final f = _fold(w).trim();
      if (f.contains(' ') ? text.contains(f) : tokens.contains(f)) return k;
    }
  }
  return VersionKind.unknown;
}
