// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// A message for the operator: a language-neutral [Msg.code], the values it names ([Msg.args]) and
/// its English text ([Msg.en]). The core speaks English; the app shows a message in the operator's
/// language by its code (the design notes of the player "Languages"), and falls back to [Msg.en] for a code it
/// does not know. The show log keeps the code and the values.
library;

class Msg {
  const Msg(this.code, this.en, [this.args = const {}]);

  /// Stable, snake case (`film_not_found`, `check.sleep.after`); never shown.
  final String code;

  /// The English text, as the core always wrote it.
  final String en;

  /// The values the text names (titles, paths, numbers), JSON-friendly: String, num, bool, null,
  /// or lists of them. Values that are already words (an OS error) stay as they came.
  final Map<String, Object?> args;

  /// A string value of [args] ('' when absent).
  String s(String key) => args[key] == null ? '' : '${args[key]}';

  /// An int value of [args] (0 when absent).
  int i(String key) => switch (args[key]) { final num n => n.toInt(), _ => 0 };

  Map<String, Object?> toJson() => {'code': code, if (args.isNotEmpty) 'args': args, 'en': en};

  static Msg? fromJson(Object? j) {
    if (j is! Map) return null;
    final code = j['code'];
    if (code is! String) return null;
    final args = j['args'];
    return Msg(code, j['en'] is String ? j['en'] as String : code,
        args is Map ? {for (final e in args.entries) '${e.key}': e.value} : const {});
  }

  @override
  bool operator ==(Object other) =>
      other is Msg && other.code == code && other.en == en && _sameArgs(other.args, args);

  @override
  int get hashCode => Object.hash(code, en);

  static bool _sameArgs(Map<String, Object?> a, Map<String, Object?> b) =>
      a.length == b.length && a.entries.every((e) => b.containsKey(e.key) && '${b[e.key]}' == '${e.value}');

  @override
  String toString() => en;
}
