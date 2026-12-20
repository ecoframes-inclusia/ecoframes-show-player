// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.56.5 (our cards of 2026-11-18, words only): F16 Settings > Inclusia's Broadcast names help shows today's names
/// (EL - ORIG, EN - DUB; no venue word since 0.54.2) and the Venue field says it is not used in them; F18 with kit.url
/// "auto" and Inclusia not found yet the log, the captions and the checks say "looking for it", never "no Inclusia in this
/// show file", and the phone-only check says "not checked: Inclusia not found". F19: the pre-show words (a missing film, no
/// checksum, the name or the slot, the places not used) in Greek. EN + EL.
library;

import 'package:ecoframes_show_player/src/l10n/captions_strings.dart';
import 'package:ecoframes_show_player/src/l10n/captions_strings_el.dart';
import 'package:ecoframes_show_player/src/l10n/settings_strings.dart';
import 'package:ecoframes_show_player/src/l10n/settings_strings_el.dart';
import 'package:ecoframes_show_player/src/l10n/strings.dart';
import 'package:ecoframes_show_player/src/l10n/strings_el.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

void main() {
  test('F16: the names help shows EL - ORIG and no venue word; the Venue field is not used in the names', () {
    const en = SettingsText(), el = SettingsTextEl();
    expect(en.namesHint, contains('EL - ORIG'));
    expect(en.namesHint, isNot(contains('Cinema EN')));
    expect(en.venue, contains('not used in the Broadcast Names since 0.54.2'));
    expect(el.namesHint, contains('EL - ORIG'));
    expect(el.namesHint, isNot(contains('Cinema EN')));
    expect(el.venue, contains('0.54.2'));
  });

  test('F18: "auto" and not found: the log line, the captions, the checks', () {
    const en = AppStrings(), el = AppStringsEl();
    expect(en.logWords({'type': 'kit', 'configured': false, 'auto': true}), 'Inclusia: looking for it on this network (not found yet)');
    expect(en.logWords({'type': 'kit', 'configured': false}), 'No Inclusia in this show file', reason: 'a show without Inclusia');
    expect(el.logWords({'type': 'kit', 'configured': false, 'auto': true}), startsWith('Inclusia: το ψάχνει'));
    expect(const CaptionsText().kitLooking, startsWith('Captions go when Inclusia is found'));
    expect(const CaptionsTextEl().kitLooking, startsWith('Οι υπότιτλοι πηγαίνουν μόλις βρεθεί'));
    expect(el.msg(const Msg('check.kit.looking', 'looking for it on this network (not found yet)')), 'το ψάχνει σε αυτό το δίκτυο (δεν βρέθηκε ακόμα)');
    expect(el.msg(const Msg('check.phone_streams.no_hub', 'not checked: Inclusia not found', {'films': <String>[]})), 'δεν ελέγχθηκε: το Inclusia δεν βρέθηκε');
  });

  test('F19: the pre-show words in Greek: a missing film, no checksum, the name or the slot, the places not used', () {
    const el = AppStringsEl();
    expect(el.msg(const Msg('check.spoken.film_missing', 'x', {'title': 'Opening'})), 'δεν έγινε: η ταινία δεν βρέθηκε (δείτε «Opening: το αρχείο»)');
    expect(el.msg(const Msg('check.spoken.film_missing_fix', 'x', {'title': 'Opening'})), isNot(contains('Ρυθμίσεις')));
    final sha = el.msg(const Msg('check.film.no_sha', 'x', {'bytes': 2000000000, 'size_checked': true}));
    expect(sha, endsWith('κανένα checksum για σύγκριση'));
    expect(sha, isNot(contains('--fill-checksums')));
    final row = el.msg(const Msg('check.filmtracks.ok', 'x', {
      'broadcasts': [
        {'slot': 'INT', 'name': 'EN - ORIG', 'language': 'eng'},
        {'slot': 'EL', 'name': 'EL - DUB', 'language': 'ell'},
        {'slot': 'AD', 'name': 'EN - ORIG', 'language': 'eng', 'unused': true},
        {'slot': 'KIDS', 'language': 'ell'},
        {'slot': 'P1', 'name': 'EL - AD', 'language': 'ell', 'phone': 1},
      ],
      'choice': 'full',
      'language': 'ell',
      'way': 'live',
      'versions': 3,
    }));
    expect(row, startsWith('επιβεβαιωμένα: EN - ORIG (eng), EL - DUB (ell), AD: δεν χρησιμοποιείται, KIDS (ell), EL - AD (ell, μόνο κινητά), υπότιτλοι: πλήρεις ell'));
  });
}
