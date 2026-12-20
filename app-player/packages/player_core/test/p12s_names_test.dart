// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// P12s (0.46.2): a film's names reach Inclusia within the S31's limits (Broadcast Name 32 bytes, Program_Info 40 bytes of
/// UTF-8): from the film's record through the planned names (what the Inclusia panel shows) to the profile text that is
/// written. Greek, Cyrillic, CJK, Arabic and Portuguese (Brazil) endonyms with each role; the exact byte counts.
library;

import 'dart:convert';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

int _b(String s) => utf8.encode(s).length;

/// One record entry as media's tracks.py / the player's proposal writes it (rules 1.4): [info] is the program info of
/// 63 bytes at most, [role] its role code, [from] where it came from.
Map<String, Object?> _bc(String slot, int usb, String lang, String name, String rest, String info, {String role = '', String from = 'words'}) => {
      'slot': slot,
      'usb': [usb, usb + 1],
      'language': lang,
      'status': 'ok',
      'how': 'ok',
      'name': name,
      'program_info': info,
      'naming': {'name_rest': rest, 'role_code': role, 'program_info_from': from},
    };

ShowItem _film(List<Map<String, Object?>> broadcasts) => ShowItem(id: 'f', film: 'f.mkv', title: 'F', extra: {
      'film_tracks': {'confirmed': true, 'read_by': 'ffprobe', 'master': true, 'conflicts': const [], 'broadcasts': broadcasts},
    });

KitView _kit(List<Map<String, Object?>> bs) => KitView(
      configured: true,
      url: Uri.parse('http://127.0.0.1:8810'),
      online: true,
      profiles: true,
      hub: HubStatus.fromJson({
        'uptime_ms': 1000,
        'state': 'on_air',
        'on_air': true,
        'usb': {
          'mounted': true,
          'state': 'streaming',
          'channels': 8,
          'inputs': [for (var c = 0; c < 8; c++) {'ch': c, 'rms_dbfs': -120.0, 'peak_dbfs': -120.0, 'hold_dbfs': -120.0}],
        },
        'broadcasts': bs,
        'profile': {'name': 'Cinema', 'broadcasts': bs},
      }, const {}),
    );

List<Map<String, Object?>> _hub(int n) => [
      for (var i = 0; i < n; i++)
        {'index': i + 1, 'enabled': true, 'name': 'Cinema $i', 'program_info': 'x', 'lang': 'eng', 'usb_channel': 2 * i, 'air': 'on_air'},
    ];

void main() {
  const show = Show();

  test('the planned names show the texts that go on air: each endonym with its role, exact byte counts', () {
    final item = _film([
      _bc('INT', 1, 'ell', 'Cinema EL AD', 'EL AD', 'Ελληνικά · ακουστική περιγραφή', role: 'AD'),
      _bc('RU', 3, 'rus', 'Cinema RU HI', 'RU HI', 'Русский · четкий диалог для слабослышащих', role: 'HI'),
      _bc('JA', 5, 'jpn', 'Cinema JA KIDS', 'JA KIDS', '日本語 · 子供向けのやさしい吹き替え版のご案内です', role: 'KIDS'),
      _bc('AR', 7, 'ara', 'Cinema AR EASY', 'AR EASY', 'العربية · نسخة سهلة الفهم للجميع', role: 'EASY'),
    ]);
    final p = plannedNames(item, _kit(_hub(4)), show: show)!;
    expect([for (final n in p.names) n.programInfo], ['Ελληνικά · AD', 'Русский · HI', '日本語 · KIDS', 'العربية · EASY']);
    expect([for (final n in p.names) _b(n.programInfo)], [22, 20, 9 + 4 + 4, 14 + 4 + 4]);
    expect([for (final n in p.names) _b(n.planned)], everyElement(lessThanOrEqualTo(32)));
  });

  test('Portuguese (Brazil): the dub keeps its words while they fit; the audio description takes the code', () {
    final item = _film([
      _bc('INT', 1, 'eng', 'Cinema EN', 'EN', 'English · original'),
      _bc('PT', 3, 'por', 'Cinema PT-BR', 'PT-BR', 'Português (Brasil) · dublagem'),
      _bc('PTAD', 5, 'por', 'Cinema PT-BR AD', 'PT-BR AD', 'Português (Brasil) · audiodescrição para cegos', role: 'AD'),
    ]);
    final p = plannedNames(item, _kit(_hub(3)), show: show)!;
    expect([for (final n in p.names) n.programInfo], ['English · original', 'Português (Brasil) · dublagem', 'Português (Brasil) · AD']);
    expect([for (final n in p.names) _b(n.programInfo)], [19, 31, 25]);
  });

  test('a long original: the language name alone; a film\'s own title: cut at a word with an ellipsis', () {
    final item = _film([
      _bc('INT', 1, 'ell', 'Cinema EL', 'EL', 'Ελληνικά · πρωτότυπη εκδοχή της ταινίας', role: ''),
      _bc('TT', 3, 'eng', 'Cinema EN', 'EN', 'The Forest That Was Never Forgotten (director commentary)', role: 'COMM', from: 'title'),
    ]);
    final p = plannedNames(item, _kit(_hub(2)), show: show)!;
    expect(p.names[0].programInfo, 'Ελληνικά');
    expect(p.names[1].programInfo, 'The Forest That Was Never Forgotten…');
    expect(_b(p.names[1].programInfo), lessThanOrEqualTo(40));
  });

  test('the change written to the profile carries the fitted text, and the profile parses with it', () {
    final item = _film([
      _bc('INT', 1, 'ell', 'Cinema EL AD', 'EL AD', 'Ελληνικά · ακουστική περιγραφή', role: 'AD'),
    ]);
    final ini = serializeProfile(defaultProfile());
    final live = parseProfile(ini).profile;
    final film = filmNamesOf(item);
    final r = namesChanges(live, film);
    expect(r.changes.single.programInfo, 'Ελληνικά · AD');
    final text = setProfileTexts(ini, r.changes);
    final back = parseProfile(text).profile;
    expect(back.broadcasts.first.programInfo, 'Ελληνικά · AD');
    expect(_b(back.broadcasts.first.name), lessThanOrEqualTo(auracastNameMaxBytes));
  });

  test('a name the operator typed that is too long is cut cleanly at 32 bytes', () {
    final item = _film([
      {
        'slot': 'INT',
        'usb': [1, 2],
        'language': 'ell',
        'status': 'ok',
        'how': 'ok',
        'name': 'Ελληνικός Κινηματογράφος Αιγαίου INT',
        'program_info': 'Ελληνικά',
      },
    ]);
    final p = plannedNames(item, _kit(_hub(1)), show: show)!;
    expect(_b(p.names.single.planned), lessThanOrEqualTo(auracastNameMaxBytes));
    expect(p.names.single.planned, endsWith(textEllipsis));
    expect(p.names.single.planned, startsWith('Ελληνικός'));
  });

  test('"Not in this film" on a silent broadcast fits 40 bytes in Greek and in English', () {
    expect(_b(fitProgramInfo(notInThisFilm('ell', auracast: true))), lessThanOrEqualTo(auracastInfoMaxBytes));
    expect(fitProgramInfo(notInThisFilm('eng', auracast: true)), 'Not in this film');
  });
}
