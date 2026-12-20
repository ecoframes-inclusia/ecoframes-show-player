// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Venue profiles (0.32.0, P11x, ADR-0027 point 1): the venue file (version 1), the precedence item >
/// venue > laptop defaults read through when a show loads (the show file never rewritten), the
/// library (new, duplicate, delete, import with a diff, export without secrets), the secrets in the
/// laptop's protected settings, the switch guard, the hall's pre-show checks and the report's line.
/// Files only in a temporary folder; no network, no mpv (busy-PC safe).
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/fake_mpv.dart';

Map<String, Object?> _aegli() => {
      'format': 'ecoframes-venue',
      'version': 1,
      'id': 'cine-aegli',
      'name': 'Cine Aegli',
      'place': 'Zappeion, Athens',
      'projector': {
        'screen': 1,
        'fullscreen': true,
        'lag_ms': 40,
        'resolution': '1920x1200',
        'colour_mode': 'Cinema',
        'aspect': '16:10',
        'pjlink': {'host': '192.168.1.60', 'port': 4352, 'power_on_at_arm': true},
      },
      'screen': {'ratio': '1.85', 'masking': 'none', 'scope_mode': 'letterbox'},
      'audio': {'pa': 'analogue', 'output_gain_db': -6, 'reference': 'mixer channel 3-4 at 0 dB'},
      'sound': {'via': 'none'},
      'lights': {'via': 'prompt'},
      'cue_targets': {
        'desk': {'address': '192.168.1.70', 'port': 8000},
      },
      'kit': {'url': 'http://192.168.1.50', 'presentation_ms': 120, 'names_venue': 'Aegli', 'hub_profile': 'aegli'},
      'house': {'intermission_min': 12, 'walk_in_holding': 'aegli-walk-in.png'},
      'contacts': [
        {'role': 'technician', 'name': 'N. P.', 'phone': '+30 210 000 0000', 'email': 'tech@example.org'},
      ],
      'measured': {'projector_lag': '2026-10-01', 'presentation': '2026-10-01'},
      'future_key': {'kept': true},
    };

String _showText(Map<String, Object?> extra) => jsonEncode({
      'format': 'ecoframes-show',
      'version': 1,
      'title': 'Opening night',
      ...extra,
      'items': [
        {'id': 'a', 'film': 'a.mkv', 'cues': []},
      ],
    });

/// A show file as the app writes a new one (every key present, at its default).
Map<String, Object?> _newShowRoot() => jsonDecode(ShowFile.encode(const Show(title: 'Opening night'))) as Map<String, Object?>;

class _Sys implements SystemProbe {
  @override
  String os = 'linux';
  @override
  Duration localOffset = const Duration(hours: 3);
  @override
  Future<PowerSetting?> power(PowerKey key) async => null;
  @override
  Future<bool?> hasLid() async => null;
  @override
  Future<PowerPlans?> powerPlans() async => null;
  @override
  Future<Map<String, String>?> registry(String key) async => null;
  @override
  Future<NotificationState?> notificationState() async => null;
  @override
  Future<List<DisplayInfo>> displays() async => const [];
  @override
  Future<List<AudioEndpoint>> audioEndpoints() async => const [];
}

void main() {
  late Directory dir;
  final sep = Platform.pathSeparator;

  setUp(() async => dir = await Directory.systemTemp.createTemp('venue_test'));
  tearDown(() async {
    ShowFile.venueSource = null;
    await dir.delete(recursive: true);
  });

  group('the venue file (version 1)', () {
    test('read and written: the documented keys first, unknown keys kept, a byte-order mark allowed', () {
      final r = VenueFile.parse('﻿${jsonEncode(_aegli())}');
      final v = r.venue;
      expect(r.secrets, isEmpty);
      expect([v.id, v.name, v.place], ['cine-aegli', 'Cine Aegli', 'Zappeion, Athens']);
      expect([v.screen, v.lagMs, v.pjlinkHost, v.kitUrl, v.presentationMs, v.namesVenue, v.hubProfile],
          [1, 40, '192.168.1.60', 'http://192.168.1.50', 120, 'Aegli', 'aegli']);
      expect([v.intermissionMin, v.walkInHolding, v.lights, v.sound, v.pa], [12, 'aegli-walk-in.png', LightsVia.prompt, SoundVia.none, PaKind.analogue]);
      expect(v.contacts.single.line, 'technician; N. P.; +30 210 000 0000; tech@example.org');
      expect(v.measured, {'projector_lag': '2026-10-01', 'presentation': '2026-10-01'});
      final text = VenueFile.encode(v);
      final keys = (jsonDecode(text) as Map).keys.toList();
      expect(keys.first, 'format');
      expect(keys.last, 'future_key', reason: 'unknown keys kept, after the documented ones');
      expect(VenueFile.parse(text).venue.json, v.json, reason: 'a round trip changes nothing');
    });

    test('every problem named by its field; a newer version refused; not a venue file', () {
      final bad = _aegli()
        ..['id'] = 'Cine Aegli'
        ..['projector'] = {'lag_ms': 900, 'pjlink': {'host': 'a b'}}
        ..['lights'] = {'via': 'laser'}
        ..['kit'] = {'url': 'ftp://x', 'presentation_ms': 5000}
        ..['measured'] = {'lights': 'yesterday'};
      final e = expectThrows(() => VenueFile.fromJson(bad));
      expect(e.problems.map((p) => p.split(':').first).toList(),
          ['id', 'projector.lag_ms', 'projector.pjlink.host', 'lights.via', 'kit.url', 'kit.presentation_ms', 'measured.lights']);
      expect(expectThrows(() => VenueFile.fromJson(_aegli()..['version'] = 2)).problems.single, contains('newer Show Player'));
      expect(expectThrows(() => VenueFile.fromJson({'format': 'ecoframes-show', 'version': 1})).problems.single,
          contains('is this a venue file'));
    });

    test('a password in a venue file is taken out (a secret), never written back', () {
      final withPw = _aegli();
      ((withPw['projector']! as Map)['pjlink']! as Map)['password'] = 'JBMIAProjectorLink';
      final r = VenueFile.parse(jsonEncode(withPw));
      expect(r.secrets, {'pjlink_password': 'JBMIAProjectorLink'});
      expect(r.venue.pjlink!.containsKey('password'), isFalse);
      expect(VenueFile.encode(r.venue), isNot(contains('JBMIA')));
    });

    test('an id from a name, Greek too; a blank venue; a copy with changes (null removes, empty parts go)', () {
      expect(VenueFile.idFrom('Cine Aegli'), 'cine-aegli');
      expect(VenueFile.idFrom('Θερινός Κινηματογράφος Άνεσις'), 'therinos-kinimatografos-anesis');
      expect(VenueFile.idFrom('!!!'), 'venue');
      final b = VenueFile.blank(id: 'hall-2', name: 'Hall 2');
      expect(b.json.keys, ['format', 'version', 'id', 'name']);
      final c = b.copyWith({'projector.lag_ms': 30, 'kit.url': 'http://10.0.0.2'});
      expect([c.lagMs, c.kitUrl], [30, 'http://10.0.0.2']);
      final d = c.copyWith({'projector.lag_ms': null, 'kit.url': ''});
      expect(d.json.containsKey('projector'), isFalse);
      expect(d.json.containsKey('kit'), isFalse);
    });
  });

  group('the precedence: item > venue > laptop defaults (read through)', () {
    final venue = VenueFile.fromJson(_aegli());
    final venues = MemoryVenues([venue], secrets: {
      'cine-aegli': {'pjlink_password': 'secret1'},
    });

    test('a new show file (every key at its default) takes the venue\'s hall settings', () {
      final root = _newShowRoot()..['venue'] = 'cine-aegli';
      final s = ShowFile.parse(jsonEncode(root), venues: venues);
      expect(s.venue!.found, isTrue);
      expect(s.venue!.name, 'Cine Aegli');
      expect([s.projector.screen, s.sync.projectorLagMs, s.sync.presentationMs, s.kitUrl.toString()], [1, 40, 120, 'http://192.168.1.50']);
      expect(s.projector.pjlink!.host, '192.168.1.60');
      expect(s.projector.pjlink!.password, 'secret1', reason: "the venue's secret, from the protected settings");
      expect(s.projector.pjlink!.powerOnAtArm, isTrue);
      expect(showVenueOf(s), 'Aegli', reason: "the venue's word for the broadcast names");
      expect(s.cueTargets.keys, ['desk']);
      expect(s.holdingPicture, 'aegli-walk-in.png', reason: 'no venue folder in this source: as written');
      expect(s.venue!.fromVenue, [
        'projector.screen', 'sync.projector_lag_ms', 'projector.pjlink', 'kit.url', 'sync.presentation_ms', 'names.venue', //
        'holding_picture', 'cue_targets',
      ]);
    });

    test("the show file's own values win; today's keys keep working", () {
      final s = ShowFile.parse(
          _showText({
            'venue': 'cine-aegli',
            'projector': {'screen': 2, 'pjlink': {'host': '10.0.0.9'}},
            'sync': {'presentation_ms': 300, 'projector_lag_ms': 0},
            'kit': {'url': 'http://10.0.0.5'},
            'cue_targets': {'desk': {'address': '10.0.0.7', 'port': 9000}},
          }),
          venues: venues);
      expect([s.projector.screen, s.sync.presentationMs, s.kitUrl.toString()], [2, 300, 'http://10.0.0.5']);
      expect(s.sync.projectorLagMs, 40, reason: '0 is the value a new show is written with: not chosen');
      expect(s.projector.pjlink!.host, '10.0.0.9');
      expect(s.projector.pjlink!.password, isNull, reason: "the venue's password is for the venue's projector only");
      expect(s.cueTargets['desk']!.port, 9000, reason: 'a cue target of the show wins by name');
      expect(s.venue!.fromVenue, ['sync.projector_lag_ms', 'names.venue', 'holding_picture']);
    });

    test('a show without a venue is read as before; a venue this laptop lacks leaves the show\'s own settings', () {
      final none = ShowFile.parse(_showText({'sync': {'presentation_ms': 200}}), venues: venues);
      expect(none.venue, isNull);
      expect(none.sync.presentationMs, 200);
      final lacks = ShowFile.parse(_showText({'venue': 'elsewhere', 'sync': {'presentation_ms': 200}}), venues: venues);
      expect(lacks.venue!.found, isFalse);
      expect(lacks.venue!.name, 'elsewhere');
      expect(lacks.sync.presentationMs, 200);
      expect(() => ShowFile.parse(_showText({'venue': 'Bad Id'}), venues: venues),
          throwsA(isA<ShowFileException>().having((e) => e.problems.single, 'problem', startsWith('venue:'))));
    });

    test('the app-wide source (ShowFile.venueSource) is used by load; the file is never rewritten', () async {
      final path = '${dir.path}${sep}show.json';
      final text = _showText({'venue': 'cine-aegli'});
      await File(path).writeAsString(text);
      ShowFile.venueSource = venues;
      final s = await ShowFile.load(path);
      expect(s.sync.presentationMs, 120);
      // An edit of the playlist (raw JSON) keeps the file's own keys only.
      ShowEditor.editFileSync(path, EditItem('a', {'title': 'A'}));
      final raw = jsonDecode(await File(path).readAsString()) as Map<String, Object?>;
      expect(raw['venue'], 'cine-aegli');
      expect(raw.containsKey('sync'), isFalse, reason: "the venue's settings are not written into the show file");
      expect(jsonEncode(raw), isNot(contains('secret1')));
      // --fill reads with no venues (its write keeps the file's own values).
      final own = await ShowFile.load(path, venues: const NoVenues());
      expect(own.sync.presentationMs, 0);
      expect(own.venue!.found, isFalse);
    });

    test('a relative walk-in picture is under the venue folder', () {
      final lib = VenueLibrary('${dir.path}${sep}venues', secrets: VenueSecrets.memory())..save(venue);
      final s = ShowFile.parse(_showText({'venue': 'cine-aegli'}), venues: lib);
      expect(s.holdingPicture, '${lib.dir}/aegli-walk-in.png');
    });

    test('Settings: the venue key set and removed; a new show from a venue show names the venue, not its values', () {
      final root = _newShowRoot();
      final d = SettingsDraft.fromRoot(root);
      expect(d['venue'], isNull);
      d.set('venue', 'cine-aegli');
      expect(d.changes, {'venue': 'cine-aegli'});
      final withVenue = SettingsDraft.fromRoot({...root, 'venue': 'cine-aegli'})..set('venue', null);
      expect(identical(withVenue.changes['venue'], deleteKey), isTrue);
      final current = ShowFile.parse(jsonEncode({...root, 'venue': 'cine-aegli'}), venues: venues);
      final fresh = SettingsDraft.newShow(current: current).values;
      expect(fresh['venue'], 'cine-aegli');
      expect((fresh['sync'] as Map)['presentation_ms'], 0, reason: "T stays the venue's");
      expect((fresh['kit'] as Map)['url'], isNull);
      expect((fresh['projector'] as Map)['pjlink'], isNull);
    });
  });

  group('the library', () {
    late VenueLibrary lib;
    setUp(() => lib = VenueLibrary('${dir.path}${sep}venues', secrets: VenueSecrets('${dir.path}${sep}venues${sep}secrets.dat', cipher: const PlainCipher())));

    test('save, list by name, duplicate (with its secrets), delete (the file kept in deleted/)', () {
      lib.save(VenueFile.fromJson(_aegli()));
      lib.save(VenueFile.blank(id: 'anesis', name: 'Anesis'));
      lib.secrets.set('cine-aegli', 'pjlink_password', 'pw');
      expect(lib.venues.map((v) => v.name), ['Anesis', 'Cine Aegli']);
      expect(File(lib.pathOf('anesis')).existsSync(), isTrue);
      final copy = lib.duplicate('cine-aegli', name: 'Cine Aegli summer');
      expect(copy.id, 'cine-aegli-summer');
      expect(copy.lagMs, 40);
      expect(lib.secret('cine-aegli-summer', 'pjlink_password'), 'pw');
      expect(lib.freeId('anesis'), 'anesis-2');
      lib.delete('cine-aegli-summer');
      expect(lib.contains('cine-aegli-summer'), isFalse);
      expect(lib.secret('cine-aegli-summer', 'pjlink_password'), isNull);
      expect(Directory('${lib.dir}${sep}deleted').listSync().single.path, contains('cine-aegli-summer-'));
      // Read again from the disk.
      final again = VenueLibrary(lib.dir, secrets: VenueSecrets('${lib.dir}${sep}secrets.dat', cipher: const PlainCipher()));
      expect(again.venues.map((v) => v.id), ['anesis', 'cine-aegli']);
      expect(again.secret('cine-aegli', 'pjlink_password'), 'pw');
    });

    test('a bad file is listed, not used; a password typed into a file moves to the protected settings', () {
      Directory(lib.dir).createSync(recursive: true);
      File('${lib.dir}${sep}broken.venue.json').writeAsStringSync('{"format": "ecoframes-venue", "version": 1, "id": "x"}');
      File('${lib.dir}${sep}other.venue.json').writeAsStringSync(jsonEncode(_aegli()));
      final withPw = _aegli();
      ((withPw['projector']! as Map)['pjlink']! as Map)['password'] = 'typed';
      File(lib.pathOf('cine-aegli')).writeAsStringSync(jsonEncode(withPw));
      lib.reload();
      expect(lib.venues.map((v) => v.id), ['cine-aegli']);
      expect(lib.problems.map((p) => p.file.split(sep).last).toSet(), {'broken.venue.json', 'other.venue.json'});
      expect(lib.secret('cine-aegli', 'pjlink_password'), 'typed');
      expect(File(lib.pathOf('cine-aegli')).readAsStringSync(), isNot(contains('typed')));
    });

    test('import: new, the same, or changed with a diff key by key; replace or keep both', () {
      final file = '${dir.path}${sep}from-usb.venue.json';
      File(file).writeAsStringSync(jsonEncode(_aegli()));
      var i = lib.readImport(file);
      expect(i.isNew, isTrue);
      lib.commitImport(i);
      expect(lib.readImport(file).same, isTrue);
      final changed = _aegli()
        ..['name'] = 'Cine Aegli (2027)'
        ..['house'] = {'intermission_min': 15};
      ((changed['projector']! as Map)['pjlink']! as Map)['password'] = 'new-pw';
      File(file).writeAsStringSync(jsonEncode(changed));
      i = lib.readImport(file);
      expect(i.isNew, isFalse);
      expect(i.changes.map((c) => c.toString()), [
        'house.intermission_min: 12 -> 15',
        'house.walk_in_holding: "aegli-walk-in.png" -> (none)',
        'name: "Cine Aegli" -> "Cine Aegli (2027)"',
      ]);
      expect(i.secrets, {'pjlink_password': 'new-pw'}, reason: 'never shown in the diff');
      final both = lib.commitImport(i, asNew: true);
      expect(both.id, 'cine-aegli-2027');
      expect(lib.venue('cine-aegli')!.intermissionMin, 12, reason: 'kept');
      expect(lib.secret('cine-aegli-2027', 'pjlink_password'), 'new-pw');
      lib.commitImport(i);
      expect(lib.venue('cine-aegli')!.intermissionMin, 15, reason: 'replaced');
      File(file).writeAsStringSync('{"format": "ecoframes-venue"');
      expect(() => lib.readImport(file), throwsA(isA<VenueFileException>().having((e) => e.path, 'path', file)));
    });

    test('export: the venue file without its secrets, ready for another laptop', () {
      lib.save(VenueFile.fromJson(_aegli()));
      lib.secrets.set('cine-aegli', 'pjlink_password', 'never-exported');
      final out = '${dir.path}${sep}export.venue.json';
      lib.export('cine-aegli', out);
      final text = File(out).readAsStringSync();
      expect(text, isNot(contains('never-exported')));
      expect(VenueFile.parse(text).venue.json, lib.venue('cine-aegli')!.json);
    });
  });

  group("the laptop's protected settings", () {
    test('kept by venue, written at once; another cipher\'s file opens to nothing and says why', () {
      final path = '${dir.path}${sep}secrets.dat';
      final s = VenueSecrets(path, cipher: const PlainCipher())..set('a', 'pjlink_password', 'one');
      expect(VenueSecrets(path, cipher: const PlainCipher()).get('a', 'pjlink_password'), 'one');
      s.set('a', 'pjlink_password', null);
      expect(VenueSecrets(path, cipher: const PlainCipher()).has('a', 'pjlink_password'), isFalse);
      s.set('b', 'pjlink_password', 'two');
      final other = VenueSecrets(path, cipher: _Other());
      expect(other.get('b', 'pjlink_password'), isNull);
      expect(other.problem, contains('sealed with plain'));
    });

    test('Windows: sealed with DPAPI for this user (the file does not show the password)', () {
      final path = '${dir.path}${sep}secrets.dat';
      VenueSecrets(path).set('cine-aegli', 'pjlink_password', 'visible-if-plain');
      final raw = File(path).readAsStringSync();
      expect(raw, startsWith('ECOFRAMES-VENUE-SECRETS 1 dpapi'));
      expect(utf8.decode(base64.decode(raw.split('\n')[1]), allowMalformed: true), isNot(contains('visible-if-plain')));
      expect(VenueSecrets(path).get('cine-aegli', 'pjlink_password'), 'visible-if-plain');
    }, skip: Platform.isWindows ? false : 'DPAPI is Windows only');
  });

  group('the switch guard', () {
    late FakeMpv mpv;
    late MpvIpc ipc;
    late ShowEngine engine;
    setUp(() async {
      for (final n in ['film0.mkv', 'film1.mkv']) {
        File('${dir.path}$sep$n').writeAsStringSync('x');
      }
      mpv = FakeMpv();
      ipc = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
      engine = ShowEngine(
          show: Show(
              audio: const AudioConfig(output: AudioOutput.none),
              baseDir: dir.path,
              items: const [ShowItem(id: 'a', film: 'film0.mkv'), ShowItem(id: 'b', film: 'film1.mkv')]),
          audioCheckTimeout: const Duration(milliseconds: 300));
      await engine.bind(ipc, reattached: false);
      await settle();
    });
    tearDown(() async {
      await engine.dispose();
      await ipc.close();
    });

    test('the venue changes only when nothing is loaded, armed or playing', () async {
      expect(engine.venueSwitchBlocked(), isNull);
      engine.checkEdit(const EditSettings({'venue': 'cine-aegli'}));
      await engine.cue(1);
      await settle(20);
      final m = engine.venueSwitchBlocked()!;
      expect(m.code, 'engine.venue_blocked_loaded');
      expect(() => engine.checkEdit(const EditSettings({'venue': 'cine-aegli'})),
          throwsA(isA<EngineRefused>().having((e) => e.reason, 'reason', contains('the venue cannot change now'))));
      engine.checkEdit(const EditSettings({'title': 'x'}));
    });
  });

  group('the pre-show checks of the hall', () {
    Future<Map<String, CheckResult>> run(Show show, {KitView? kit}) async {
      final r = await PreShowChecks(system: _Sys()).run(PreShowInput(show: show, now: DateTime.utc(2026, 10, 7, 18), kit: kit));
      return {for (final x in r) x.id: x};
    }

    final venue = VenueFile.fromJson(_aegli());
    final venues = MemoryVenues([venue]);
    KitView hub(String profile) => KitView(
          configured: true,
          url: Uri.parse('http://192.168.1.50'),
          online: true,
          state: 'on_air',
          onAir: true,
          hub: HubStatus.fromJson({'state': 'on_air', 'on_air': true, 'profile': {'name': profile}}, const {}),
        );

    test('no venue: no hall checks; a missing venue warns with the way out', () async {
      expect((await run(const Show())).keys.where((k) => k.startsWith('venue')), isEmpty);
      final r = await run(ShowFile.parse(_showText({'venue': 'elsewhere'}), venues: venues));
      expect(r['venue']!.status, CheckStatus.warn);
      expect(r['venue']!.section, CheckSection.hall);
      expect(r['venue']!.fix, contains('Settings > Halls'));
    });

    test("the venue: what it gave, when it was measured, the hub's profile, lights and sound not yet checked here", () async {
      final show = ShowFile.parse(jsonEncode(_newShowRoot()..['venue'] = 'cine-aegli'), venues: venues);
      var r = await run(show);
      expect(r['venue']!.status, CheckStatus.pass);
      expect(r['venue']!.detail, startsWith('Cine Aegli: projector.screen, sync.projector_lag_ms'));
      expect(r['venue']!.detail, contains('measured projector_lag 2026-10-01'));
      expect(r['venue.hub_profile']!.status, CheckStatus.info);
      expect(r['venue.lights']!.detail, 'by hand: a banner says what to do at each scene', reason: 'the prompt route (0.34.0)');
      expect(r.containsKey('venue.sound'), isFalse, reason: 'sound.via none');
      r = await run(show, kit: hub('cinema'));
      expect(r['venue.hub_profile']!.status, CheckStatus.warn);
      expect(r['venue.hub_profile']!.detail, 'Inclusia plays "cinema"; the venue expects "aegli"');
      r = await run(show, kit: hub('aegli.ini'));
      expect(r['venue.hub_profile']!.status, CheckStatus.pass);
    });
  });

  test("the report names the day's venues", () {
    final d = ShowReport.build([
      {'type': 'show_open', 'local': '2026-10-07T20:00:00', 'title': 'Opening', 'venue': {'id': 'cine-aegli', 'name': 'Cine Aegli', 'found': true}, 'items': []},
      {'type': 'show_open', 'local': '2026-10-07T22:00:00', 'title': 'Late', 'venue': {'id': 'elsewhere', 'name': 'elsewhere', 'found': false}, 'items': []},
      {'type': 'show_open', 'local': '2026-10-07T23:00:00', 'title': 'Late', 'venue': {'id': 'cine-aegli', 'name': 'Cine Aegli', 'found': true}, 'items': []},
    ]);
    expect(d.venues, ['Cine Aegli (cine-aegli)', 'elsewhere (not in the venue library)']);
    expect(ShowReport.html(d), contains('Venue: Cine Aegli (cine-aegli), elsewhere (not in the venue library)'));
    expect(ShowReport.html(ShowReport.build(const [])), contains("Venue: none named: the show files&#39; own settings"));
  });
}

VenueFileException expectThrows(void Function() f) {
  try {
    f();
  } on VenueFileException catch (e) {
    return e;
  }
  fail('no VenueFileException');
}

class _Other implements SecretCipher {
  @override
  String get kind => 'other';
  @override
  List<int> seal(List<int> plain) => plain;
  @override
  List<int> open(List<int> sealed) => sealed;
}
