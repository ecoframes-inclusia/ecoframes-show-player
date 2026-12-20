// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.46.2 (P12s): the texts an Auracast broadcast really sends. The S31's limits are a Broadcast Name of 32 bytes and a
/// Program_Info of 40 bytes of UTF-8 (the hub cuts longer texts with a warning in its log: p4-link/text-fit); the
/// profile and the phone-only streams (the multicast SDP's `s=` and `i=`) take 32 and 63. The player fits the texts itself,
/// before they are written, so what the planned names show is what goes on air.
///
/// A Program_Info that is too long gets a shorter form instead of a hard cut, in this order: the language name with the
/// role's short code ("Ελληνικά · AD"), the same without the region in brackets, the language name alone, and only then a
/// clean cut at a word with an ellipsis. Never in the middle of a character: a cut never splits a UTF-8 sequence, a
/// surrogate pair, a base letter from its combining marks (Arabic vowel signs) or an emoji sequence.
library;

import 'show_profile.dart' show bcastNameMaxBytes, programInfoMaxBytes, utf8Bytes, utf8Prefix;

/// An Auracast broadcast's Broadcast Name on the S31 (the profile's own limit too).
const auracastNameMaxBytes = bcastNameMaxBytes;

/// An Auracast broadcast's Program_Info on the S31 (the profile takes 63; the phone-only streams keep that).
const auracastInfoMaxBytes = 40;

/// What a cut text ends with (3 bytes in UTF-8).
const textEllipsis = '…';

final _mark = RegExp(r'^\p{M}$', unicode: true);
final _bracketTail = RegExp(r'\s*[(（].*[)）]\s*$');
final _phraseTail = RegExp(r'^(.*\S)\s+(\([^()]*\))$');

bool _glue(int r) =>
    r == 0x200D || // zero width joiner (emoji sequences, Indic conjuncts)
    (r >= 0x1F3FB && r <= 0x1F3FF) || // emoji skin tones
    _mark.hasMatch(String.fromCharCode(r));

/// [text] within [max] UTF-8 bytes: unchanged when it fits, else cut at a word boundary (at a character when it has no
/// spaces, as Chinese and Japanese have none) with [textEllipsis] at the end; the result is never longer than [max].
String ellipsisCut(String text, int max) {
  if (utf8Bytes(text) <= max) return text;
  final room = max - utf8Bytes(textEllipsis);
  if (room <= 0) return utf8Prefix(text, max);
  final runes = text.runes.toList();
  var n = utf8Prefix(text, room).runes.length;
  // never between a letter and the marks or joiners that belong to it
  while (n > 0 && n < runes.length && (_glue(runes[n]) || runes[n - 1] == 0x200D)) {
    n--;
  }
  var head = String.fromCharCodes(runes.sublist(0, n));
  // at a word: back to the last space when the cut is inside a word and there is one
  final inWord = n < runes.length && String.fromCharCode(runes[n]).trim().isNotEmpty;
  final sp = head.lastIndexOf(RegExp(r'\s'));
  if (inWord && sp > 0) head = head.substring(0, sp);
  head = head.replaceFirst(RegExp(r'[\s·,;:\-–—/|(\[]+$'), '');
  if (head.isEmpty) head = String.fromCharCodes(runes.sublist(0, n)).trimRight();
  return head.isEmpty ? utf8Prefix(text, max) : '$head$textEllipsis';
}

/// A Broadcast Name within [max] bytes (an Auracast broadcast's and a phone-only stream's: 32): the rules' names
/// ("{venue} {CODE}[ {ROLE}]") are made to fit already (tracks.py `_name`: the venue is cut, never the code), so this
/// only meets a name the operator typed or an older record's.
String fitBroadcastName(String name, {int max = auracastNameMaxBytes}) => ellipsisCut(name, max);

/// [info] (a version's Program_Info as the rules make it: "`<language name> · <role word>`", the film's own track title,
/// the role word alone, or any of them with a trailing "(no own version)") within [max] bytes, by the order in the
/// library's text. [roleCode]: the role's short code (AD, HI, KIDS, EASY, COMM, SUB; empty for an original and a dub),
/// [from]: where the text came from (`title`: the film's own title, cut but never rearranged), [sep]: the rules'
/// separator.
String fitProgramInfo(String info, {int max = auracastInfoMaxBytes, String? roleCode, String? from, String sep = ' · '}) {
  if (utf8Bytes(info) <= max) return info;
  final code = (roleCode ?? '').trim();
  bool fits(String t) => utf8Bytes(t) <= max;
  // a trailing "(no own version)" stays while the rest can still be made to fit beside it
  final phrase = _phraseTail.firstMatch(info);
  if (phrase != null && from == 'filled') {
    final tail = ' ${phrase[2]}';
    final room = max - utf8Bytes(tail);
    if (room >= 16) {
      return '${fitProgramInfo(phrase[1]!, max: room, roleCode: roleCode, from: from, sep: sep)}$tail';
    }
    // no room for the words: they go before the text is cut
    return fitProgramInfo(phrase[1]!, max: max, roleCode: roleCode, from: from, sep: sep);
  }
  // the rules' separator, or (a record from the 1.3 days, a hand-written one) a spaced dash between language and role
  var at = from == 'title' ? -1 : info.indexOf(sep);
  if (at <= 0 && from != 'title') {
    for (final alt in const [' - ', ' – ']) {
      at = info.indexOf(alt);
      if (at > 0) {
        sep = alt;
        break;
      }
    }
  }
  if (at > 0) {
    final head = info.substring(0, at).trim();
    final plain = head.replaceFirst(_bracketTail, '').trim();
    final forms = <String>[
      if (code.isNotEmpty) '$head$sep$code',
      if (code.isNotEmpty && plain != head && plain.isNotEmpty) '$plain$sep$code',
      head,
      if (plain != head && plain.isNotEmpty) plain,
    ];
    for (final f in forms) {
      if (fits(f)) return f;
    }
    // even the language name alone is too long: cut it, keeping the code when there is room for a few letters
    final tail = code.isEmpty ? '' : '$sep$code';
    final room = max - utf8Bytes(tail);
    if (tail.isNotEmpty && room >= 10) return '${ellipsisCut(plain.isNotEmpty ? plain : head, room)}$tail';
    return ellipsisCut(plain.isNotEmpty ? plain : head, max);
  }
  // no separator: a role word alone gives its code, a title or a typed text is cut
  if ((from == 'festival' || from == 'words') && code.isNotEmpty && fits(code)) return code;
  return ellipsisCut(info, max);
}

/// A phone-only stream's Program_Info: the profile's 63 bytes ([programInfoMaxBytes]), cut cleanly.
String fitPhoneInfo(String info) => fitProgramInfo(info, max: programInfoMaxBytes);
