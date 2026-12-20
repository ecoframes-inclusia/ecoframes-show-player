// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.54.1 (P25, our card of 2026-11-12: "allow phones off"): a version switched off the phones is kept in the
/// film's record (`sent: false`, after the others) so the dialog shows it again, and never sent: every reader of
/// [FilmTracksRecord.broadcasts] (the names and the plan written to Inclusia, the pre-show check, the Inspector) leaves it
/// out. A phone-only place kept for it stays empty: the other phone-only versions keep their `[phone.N]`.
library;

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

Map<String, Object?> _v(String slot, int usb, String lang, {int? phone, bool sent = true}) => {
      'slot': slot,
      'usb': [usb],
      'role': 'dub',
      'language': lang,
      'stream': usb - 1,
      'status': 'ok',
      'how': 'ok',
      'name': 'Cinema ${lang.toUpperCase()}',
      'program_info': '$lang version',
      'el': '',
      if (phone != null) 'auracast': false,
      'phone': ?phone,
      if (!sent) 'sent': false,
    };

void main() {
  final json = {
    'confirmed': true,
    'read_by': 'ffprobe+tracks.json',
    'master': true,
    'broadcasts': [
      _v('INT', 1, 'ell'),
      _v('EL', 2, 'eng'),
      _v('V5', 5, 'ita', phone: 1),
      _v('V7', 7, 'deu', phone: 3),
      _v('V6', 6, 'spa', phone: 2, sent: false),
    ],
  };

  test('the record: a version not sent is kept apart, written back after the others', () {
    final rec = FilmTracksRecord.fromJson(json)!;
    expect([for (final b in rec.broadcasts) b['language']], ['ell', 'eng', 'ita', 'deu']);
    expect([for (final b in rec.notSent) (b['language'], b['phone'])], [('spa', 2)]);
    final back = rec.toJson()['broadcasts']! as List;
    expect(back, hasLength(5));
    expect((back.last as Map)['sent'], false);
    expect(FilmTracksRecord.fromJson(rec.toJson())!.notSent, hasLength(1));
  });

  test("the film's names leave it out: phone-only streams 1 and 3, the place of 2 stays empty", () {
    final item = ShowItem(id: 'f', film: 'f.mkv', title: 'F', extra: {'film_tracks': json});
    final slots = filmNamesOf(item).slots;
    expect([for (final s in slots) s.lang], isNot(contains('spa')));
    expect([for (final s in slots) if (!s.auracast) s.phone], [1, 3]);
  });

  test('a record without it reads as before (nothing not sent)', () {
    final rec = FilmTracksRecord.fromJson({...json, 'broadcasts': (json['broadcasts']! as List).take(4).toList()})!;
    expect(rec.notSent, isEmpty);
    expect(rec.toJson()['broadcasts'], hasLength(4));
  });
}
