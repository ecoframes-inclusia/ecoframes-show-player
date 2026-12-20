// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Settings > Halls (0.32.0, P11x; ADR-0027 point 1): the show's venue chosen and written at Save,
/// refused while a film is loaded or armed; the library's New, Edit, Duplicate, Delete, Import with a
/// diff and Export (each at once; the password in the protected settings, never in a file); the venue
/// in the operator line; every word in Greek. A venue library in a temporary folder; sync file
/// work only (busy-PC safe).
library;

import 'dart:convert';
import 'dart:io';

import 'package:ecoframes_show_player/src/features/settings/settings_model.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart' show LanguageChoice;
import 'package:ecoframes_show_player/src/l10n/venue_strings_el.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart' show UserLevel;
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'settings_window_test.dart' show FakeSettingsHost;
import 'support.dart';

/// The members a class declares at its top level (as l10n_test.dart reads them).
Set<String> _members(String source, String className) {
  final start = source.indexOf('class $className ');
  final body = source.substring(start);
  final end = body.indexOf('\n}\n');
  final re = RegExp(r'^  (?! |static|final|const|//|@)[A-Za-z_<>?,() ]+?\s(?:get\s+)?([a-zA-Z]\w*)\s*(?:\(|=>|\{)', multiLine: true);
  return {for (final m in re.allMatches(body.substring(0, end))) m[1]!};
}

Venue _aegli() => VenueFile.fromJson({
      'format': 'ecoframes-venue',
      'version': 1,
      'id': 'cine-aegli',
      'name': 'Cine Aegli',
      'place': 'Athens',
      'projector': {'lag_ms': 40},
      'kit': {'url': 'http://192.168.1.50', 'presentation_ms': 120},
      'house': {'intermission_min': 12},
      'lights': {'via': 'prompt'},
    });

Future<void> _settle(WidgetTester t) => t.pumpAndSettle();

Future<void> _tap(WidgetTester t, String key) async {
  await t.ensureVisible(find.byKey(Key(key)));
  await _settle(t);
  await t.tap(find.byKey(Key(key)));
  await _settle(t);
}

Future<void> _type(WidgetTester t, String key, String text) async {
  await t.ensureVisible(find.byKey(Key(key)));
  await t.enterText(find.byKey(Key(key)), text);
  await _settle(t);
}

Future<void> _openVenues(WidgetTester t) async {
  await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await t.sendKeyEvent(LogicalKeyboardKey.comma);
  await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await _settle(t);
  await t.tap(find.byKey(const Key('settings-group-venues')));
  await _settle(t);
}

void main() {
  late Directory dir;
  late VenueLibrary lib;
  late FakeSettingsHost host;
  final sep = Platform.pathSeparator;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('venue_settings_test');
    lib = VenueLibrary('${dir.path}${sep}venues', secrets: VenueSecrets('${dir.path}${sep}venues${sep}secrets.dat', cipher: const PlainCipher()));
    lib.save(_aegli());
    lib.save(VenueFile.blank(id: 'anesis', name: 'Anesis'));
    ShowFile.venueSource = lib;
    host = FakeSettingsHost()..library = lib;
  });
  tearDown(() {
    ShowFile.venueSource = null;
    dir.deleteSync(recursive: true);
  });

  test('every member of VenueText has its Greek', () {
    final en = _members(File('lib/src/l10n/venue_strings.dart').readAsStringSync(), 'VenueText');
    final el = _members(File('lib/src/l10n/venue_strings_el.dart').readAsStringSync(), 'VenueTextEl');
    expect(en.length, greaterThan(100), reason: 'the scan finds the members');
    expect(en.difference(el), isEmpty, reason: 'members without Greek');
    expect(const VenueTextEl().noVenue, isNot(contains('show file')));
  });

  testWidgets("the show's venue: chosen, what it gives, written at Save; the operator line names it", (t) async {
    final ed = FakeEditor(demoShow);
    final h = await pumpScreen(t, level: UserLevel.technician, withShow(idleState(), demoShow), editor: ed, settings: host);
    expect(find.byKey(const Key('operator-venue')), findsNothing);
    await _openVenues(t);
    expect(find.byKey(const Key('settings-venue-cine-aegli')), findsOneWidget);
    expect(find.byKey(const Key('settings-venue-anesis')), findsOneWidget);
    await _tap(t, 'settings-venue-use-cine-aegli');
    expect(find.textContaining('This venue gives: projector lag 40 ms; Inclusia http://192.168.1.50; T 120 ms; intermissions of 12 min'),
        findsOneWidget);
    expect(find.textContaining('The venue changes at Save'), findsOneWidget);
    await _tap(t, 'settings-save');
    expect((ed.applied.single as EditSettings).changes, {'venue': 'cine-aegli'});
    expect(h.playback.state.show.venue!.found, isTrue);
    expect(h.playback.state.show.sync.presentationMs, 500, reason: "the show file's own T wins over the venue's 120");
    expect(h.playback.state.show.venue!.fromVenue, isEmpty, reason: 'this show sets every hall setting itself');
    expect(t.widget<Text>(find.byKey(const Key('operator-venue'))).data, 'Venue: Cine Aegli');
    // No venue again: the key removed.
    await _openVenues(t);
    await _tap(t, 'settings-venue-none');
    await _tap(t, 'settings-save');
    expect(identical((ed.applied.last as EditSettings).changes['venue'], deleteKey), isTrue);
    expect(find.byKey(const Key('operator-venue')), findsNothing);
  });

  testWidgets('a venue this laptop lacks: named in amber in the operator line and in the group', (t) async {
    final show = ShowFile.parse(jsonEncode(jsonDecode(ShowFile.encode(demoShow)) as Map<String, Object?>..['venue'] = 'elsewhere'));
    await pumpScreen(t, level: UserLevel.technician, withShow(idleState(), show), editor: FakeEditor(show), settings: host);
    expect(t.widget<Text>(find.byKey(const Key('operator-venue'))).data, 'Venue: elsewhere (not on this laptop)');
    await _openVenues(t);
    expect(find.byKey(const Key('settings-venue-missing')), findsOneWidget);
  });

  testWidgets('while a film is loaded: the venue cannot change, and its venue cannot be edited or deleted', (t) async {
    final show = ShowFile.parse(jsonEncode(jsonDecode(ShowFile.encode(demoShow)) as Map<String, Object?>..['venue'] = 'cine-aegli'));
    host.blocked = const Msg('engine.venue_blocked_loaded', 'Opening is loaded: the venue cannot change now. Stop it first (Ctrl+.).');
    await pumpScreen(t, level: UserLevel.technician, withShow(playingState(), show), editor: FakeEditor(show), settings: host);
    await _openVenues(t);
    expect(find.byKey(const Key('settings-venue-blocked')), findsOneWidget);
    expect(find.text('THIS SHOW'), findsWidgets, reason: '0.49.0 (item 31): the section label and its group make their own capitals');
    InkWell ink(String key) => t.widget<InkWell>(find.descendant(of: find.byKey(Key(key)), matching: find.byType(InkWell)));
    expect(ink('settings-venue-use-anesis').onTap, isNull);
    expect(t.widget<OutlinedButton>(find.byKey(const Key('settings-venue-edit-cine-aegli'))).onPressed, isNull);
    expect(t.widget<OutlinedButton>(find.byKey(const Key('settings-venue-delete-cine-aegli'))).onPressed, isNull, reason: '0.49.0 (item 31): Delete is a Destructive button');
    expect(t.widget<OutlinedButton>(find.byKey(const Key('settings-venue-edit-anesis'))).onPressed, isNotNull, reason: 'other venues can');
  });

  testWidgets('New venue: the id follows the name; the password to the protected settings; a changed lag dated today', (t) async {
    await pumpScreen(t, level: UserLevel.technician, withShow(idleState(), demoShow), editor: FakeEditor(demoShow), settings: host);
    await _openVenues(t);
    await _tap(t, 'settings-venue-new');
    await _type(t, 'venue-name', 'Θερινό Αθηνά');
    expect(t.widget<TextField>(find.byKey(const Key('venue-id'))).controller!.text, 'therino-athina');
    await _type(t, 'venue-projector.lag_ms', '900');
    await _type(t, 'venue-projector.pjlink.host', '192.168.1.60');
    await _type(t, 'venue-pjlink-password', 'JBMIA');
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyS);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await _settle(t);
    expect(find.textContaining('projector.lag_ms: 900 must be a whole number 0..500'), findsOneWidget, reason: 'named by its field');
    await _type(t, 'venue-projector.lag_ms', '35');
    await _type(t, 'venue-contacts', 'technician; N. P.; +30 210 000 0000; tech@example.org');
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyS);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await _settle(t);
    final v = lib.venue('therino-athina')!;
    expect([v.name, v.lagMs, v.pjlinkHost, v.contacts.single.name], ['Θερινό Αθηνά', 35, '192.168.1.60', 'N. P.']);
    expect(v.measured['projector_lag'], AthensTime(DateTime.now().toUtc()).date.toString());
    expect(lib.secret('therino-athina', 'pjlink_password'), 'JBMIA');
    expect(File(lib.pathOf('therino-athina')).readAsStringSync(), isNot(contains('JBMIA')));
    expect(host.changedVenues, ['saved therino-athina']);
    expect(find.textContaining('Venue "Θερινό Αθηνά" saved.'), findsOneWidget);
  });

  testWidgets('Edit, Duplicate, Export (no password), Delete (asks; the file kept in deleted)', (t) async {
    host.exportPath = '${dir.path}${sep}out.venue.json';
    await pumpScreen(t, level: UserLevel.technician, withShow(idleState(), demoShow), editor: FakeEditor(demoShow), settings: host);
    await _openVenues(t);
    await _tap(t, 'settings-venue-edit-cine-aegli');
    expect(t.widget<TextField>(find.byKey(const Key('venue-id'))).enabled, isFalse, reason: 'an id never changes');
    await _type(t, 'venue-house.intermission_min', '15');
    await _tap(t, 'editor-save');
    expect(lib.venue('cine-aegli')!.intermissionMin, 15);
    lib.save(lib.venue('cine-aegli')!.copyWith({'projector.pjlink.host': '192.168.1.60'}));
    lib.secrets.set('cine-aegli', 'pjlink_password', 'secret-pw');
    await _tap(t, 'settings-venue-duplicate-cine-aegli');
    expect(lib.venue('cine-aegli-copy')!.name, 'Cine Aegli (copy)');
    expect(lib.secret('cine-aegli-copy', 'pjlink_password'), 'secret-pw');
    await _tap(t, 'settings-venue-export-cine-aegli');
    expect(File(host.exportPath!).readAsStringSync(), isNot(contains('secret-pw')));
    expect(VenueFile.parse(File(host.exportPath!).readAsStringSync()).venue.id, 'cine-aegli');
    await _tap(t, 'settings-venue-delete-cine-aegli-copy');
    await _tap(t, 'ask-yes');
    expect(lib.contains('cine-aegli-copy'), isFalse);
    expect(Directory('${lib.dir}${sep}deleted').listSync(), hasLength(1));
    expect(host.changedVenues, ['saved cine-aegli', 'duplicated cine-aegli-copy', 'deleted cine-aegli-copy']);
  });

  testWidgets('Import: a new venue at once; a changed one shows the diff first (Keep both, Replace)', (t) async {
    final file = File('${dir.path}${sep}usb.venue.json');
    host.importPath = file.path;
    await pumpScreen(t, level: UserLevel.technician, withShow(idleState(), demoShow), editor: FakeEditor(demoShow), settings: host);
    await _openVenues(t);
    file.writeAsStringSync(jsonEncode({'format': 'ecoframes-venue', 'version': 1, 'id': 'gazi', 'name': 'Gazi'}));
    await _tap(t, 'settings-venue-import');
    expect(lib.contains('gazi'), isTrue);
    expect(find.textContaining('Venue "Gazi" imported.'), findsOneWidget);
    final changed = _aegli().copyWith({'projector.lag_ms': 55});
    file.writeAsStringSync(VenueFile.encode(changed));
    await _tap(t, 'settings-venue-import');
    expect(find.byKey(const Key('venue-import-diff')), findsOneWidget);
    expect(find.text('projector.lag_ms'), findsOneWidget);
    expect(find.text('40'), findsOneWidget);
    expect(find.text('55'), findsOneWidget);
    await _tap(t, 'venue-import-both');
    expect(lib.venue('cine-aegli')!.lagMs, 40, reason: 'kept');
    expect(lib.venues.where((v) => v.lagMs == 55), hasLength(1));
    await _tap(t, 'settings-venue-import');
    await _tap(t, 'venue-import-replace');
    expect(lib.venue('cine-aegli')!.lagMs, 55);
    // A file that is not a venue: its problems, nothing changed.
    file.writeAsStringSync('{"format": "ecoframes-show", "version": 1}');
    await _tap(t, 'settings-venue-import');
    expect(find.text('This venue file cannot be used'), findsOneWidget);
  });

  group('goldens', () {
    final desktop = TargetPlatformVariant.only(TargetPlatform.windows);
    const laptop = Size(1440, 900);
    for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
      testWidgets('$prefix Venues at 1440 x 900: the show in Cine Aegli, the library', (t) async {
        // (a fixed folder in the words, the venues in memory: the picture never names a temporary folder)
        host.library = ShownVenues([lib.venue('cine-aegli')!.copyWith({'projector.pjlink.host': '192.168.1.60'}), lib.venue('anesis')!]);
        final show = ShowFile.parse(jsonEncode(jsonDecode(ShowFile.encode(demoShow)) as Map<String, Object?>..['venue'] = 'cine-aegli'),
            venues: host.library);
        await pumpScreen(t, level: UserLevel.technician, withShow(idleState(), show), editor: FakeEditor(show), language: lang, size: laptop, settings: host);
        await _openVenues(t);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/${prefix}settings_venues_1440.png'));
        await _tap(t, 'settings-venue-edit-cine-aegli');
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/${prefix}venue_editor_1440.png'));
      }, tags: ['golden'], variant: desktop);
    }
  });

  test('the Venues group keeps the show field "venue" (Reset clears it)', () {
    expect(showFieldsOf[SettingsGroup.venues], ['venue']);
    expect(SettingsWindowDraft.showDefault('venue'), isNull);
  });
}

/// A library shown with a fixed folder (the goldens): its venues in memory, nothing on the disk.
class ShownVenues extends VenueLibrary {
  ShownVenues(this._list) : super(r'C:\Users\op\AppData\Local\EcoFrames\ShowPlayer\venues', secrets: VenueSecrets.memory());

  final List<Venue> _list;

  @override
  List<Venue> get venues => _list;
  @override
  Venue? venue(String id) => _list.where((v) => v.id == id).firstOrNull;
  @override
  bool contains(String id) => venue(id) != null;
}
