// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// P11s (0.27.0, ADR-0022 / U20, media's rules 1.3 + 1.4): names from each film's languages, the
/// regional variants (PT-BR, ES-LA, ZH-HANT), the default-flag dub, prepare_film's remux played live,
/// the show's venue and festival language, the planned names and their state (our test of
/// 0.26.0). The vectors are tools/media/test_tracks.py's (section 8), on the fixtures' rules
/// (rules.json, made with media's 1.4): they pass on main's rules too. the design notes of the player "Version
/// 0.27.0 (P11s)".
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'tracks_support.dart';

final _rules = TrackRules.load('test/fixtures/tracks/rules.json');

Map<String, Object?> _fix(String name) => jsonDecode(File('test/fixtures/tracks/$name').readAsStringSync()) as Map<String, Object?>;

Future<FilmRecognition> _rec(String film) => recogniseFixture(_rules, _fix('$film.json'));

List<String?> _names(TrackPlan plan) => [for (final v in plan.versions) v.use == null ? null : v.broadcast?.name];

/// A film of [streams] (codec, tags, flags), as ffprobe would give it.
Future<FilmRecognition> _film(List<(Map<String, String>, List<String>)> streams, {String name = 'n.mkv'}) => Recogniser(_rules).recognise(
    name,
    ProbeInfo(formatName: 'matroska,webm', duration: '60', streams: [
      for (final (i, (tags, flags)) in streams.indexed)
        ProbeStream(index: i, type: 'audio', codec: 'aac', channels: 2, layout: 'stereo', sampleRate: 48000, tags: tags, flags: flags),
    ]),
    sidecars: false);

void main() {
  test('the fixtures are made with the rules 1.4 (media/names-1-4)', () {
    expect(_rules.version, startsWith('1.4'));
    expect(namingOf(_rules), isNotNull);
  });

  group("the commercial Portuguese-dub film (fixtures.commercial_film, our MKV of 2026-10-05)", () {
    test('the default PT-BR track is a dub, the flagged English one the original; the region from the title', () async {
      final res = await _rec('c1_commercial.mkv');
      final pt = res.audio[0], en = res.audio[1];
      expect((pt.role, pt.language, pt.languageVariant), ('dub', 'por', 'pt-BR'));
      expect(pt.notes, contains(contains('the default flag is not read as the original')));
      expect((en.role, en.language, en.status), ('original', 'eng', 'sure'));
    });

    test('Cinema EN and Cinema PT-BR, the program info in their own languages, the 1.3 names kept', () async {
      final plan = makePlan(await _rec('c1_commercial.mkv'), _rules, layout: 'mono8');
      final en = plan.versions[0].broadcast!, pt = plan.versions[1].broadcast!;
      expect((en.name, en.programInfo, en.code, en.languageTag), ('Cinema EN', 'English · original', 'EN', 'en'));
      expect((pt.name, pt.programInfo, pt.code, pt.languageTag), ('Cinema PT-BR', 'Português (Brasil) · dublagem', 'PT-BR', 'pt-BR'));
      expect((pt.endonym, pt.script, pt.programInfoFrom, pt.programInfoLanguage), ('Português (Brasil)', 'latn', 'words', 'por'));
      expect((pt.festivalProgramInfo, pt.name13, pt.programInfo13), ('Πορτογαλικά · μεταγλώττιση', 'Cinema PT', 'Portuguese version'));
      expect(plan.naming!.toJson(),
          {'rules': '1.4', 'venue': 'Cinema', 'venue_given': 'Cinema', 'festival_language': 'ell', 'template': '{venue} {CODE}[ {ROLE}]'});
    });

    test("the festival's venue and language", () async {
      final plan = makePlan(await _rec('c1_commercial.mkv'), _rules, layout: 'mono8', venue: 'Aegean', festival: 'eng');
      expect(_names(plan).take(2), ['Aegean EN', 'Aegean PT-BR']);
      expect(plan.versions[1].broadcast!.festivalProgramInfo, 'Portuguese (Brazil) · dubbed');
      expect(plan.versions[1].broadcast!.nameRest, 'PT-BR');
    });

    test("0.54.2 (our naming rule of 2026-11-13): '<LANG> - <ROLE>', no venue word; the hub gets it as it is", () async {
      final nm = Map<String, Object?>.from(_rules.naming);
      final rules = TrackRules({
        ..._rules.r,
        'naming': {
          ...nm,
          'name_role_codes': {'original': 'ORIG', 'dub': 'DUB', 'ad': 'AD', 'narration': 'AD', 'hoh': 'CLEAR', 'kids': 'KIDS', 'easy': 'EASY'},
          'role_join': ' - ',
          'venue_in_name': false,
        },
      });
      final plan = makePlan(await _rec('c1_commercial.mkv'), rules, layout: 'mono8', venue: 'EcoFrames');
      expect(_names(plan).take(2), ['EN - ORIG', 'PT-BR - DUB']);
      final pt = plan.versions[1].broadcast!;
      expect((pt.nameRest, pt.programInfo), ('PT-BR - DUB', 'Português (Brasil) · dublagem'), reason: 'program info unchanged');
      expect(renameForVenue(pt, 'Aegean', rules), isNull, reason: 'a name without a venue takes none');
      const named = FilmBroadcastName(slot: 'EL', usbChannel: 1, name: 'PT-BR - DUB', programInfo: '', lang: 'por', rest: 'PT-BR - DUB');
      expect(hubNameOf(named, venue: 'EcoFrames', prefix: 'Cinema '), 'PT-BR - DUB');
      const short = FilmBroadcastName(slot: 'EL', usbChannel: 1, name: 'EL', programInfo: '', lang: 'ell', rest: 'EL');
      expect(hubNameOf(short), 'Cinema EL', reason: 'under the hub\'s 4 bytes: never bare, the name as before');
      expect(hubNameOf(const FilmBroadcastName(slot: 'EL', usbChannel: 1, name: 'Cinema EL', programInfo: '', lang: 'ell', rest: 'EL'),
          venue: 'Aegean'), 'Aegean EL', reason: 'a record made before keeps the venue');
    });

    test("check film: 'language por (pt-BR)', the sizes, the names, the remux line", () async {
      final fix = _fix('c1_commercial.mkv.json');
      final r = checkFilmReport(await _rec('c1_commercial.mkv'), _rules,
          lang: ReportLang.en, sizes: FileSizes.fromJson(fix['sizes']! as Map<String, Object?>));
      expect(r.lines, contains(contains('language por (pt-BR)')));
      expect(r.lines, contains(matches(RegExp(r'^ +size \d'))));
      expect(r.lines, contains(contains('name "Cinema PT-BR", program info "Português (Brasil) · dublagem"')));
      expect(r.lines, contains(contains('the file plays as it is')));
    });
  });

  group("the test set's synthetic films (D:, test_tracks.py test_d_t1_to_t6_names)", () {
    test('t1: every version named from its language', () async {
      final plan = makePlan(await _rec('t1_full_tags.mkv'), _rules, layout: 'mono8');
      expect(_names(plan).take(6), ['Cinema EN', 'Cinema EL', 'Cinema EL AD', 'Cinema EL KIDS', 'Cinema EL HI', 'Cinema EL EASY']);
      final named = [for (final n in _names(plan)) ?n];
      expect(named.toSet().length, named.length);
      expect(named.every((n) => n.codeUnits.every((c) => c < 128) && utf8.encode(n).length <= 32), isTrue);
    });

    test('t3 (MP4): the undecided kids version gets no name; the program info in the versions\' own words', () async {
      final plan = makePlan(await _rec('t3_mp4_aac.mp4'), _rules, layout: 'mono8');
      expect(_names(plan).take(4), ['Cinema EN', 'Cinema EL', 'Cinema EL AD', null]);
      expect([for (final v in plan.versions.take(3)) v.broadcast!.programInfo],
          ['English · original', 'Ελληνικά · μεταγλώττιση', 'Ελληνικά · ακουστική περιγραφή']);
    });

    test('t4 (titles only) and t6 (conflicts)', () async {
      expect(_names(makePlan(await _rec('t4_titles_only.mkv'), _rules, layout: 'mono8')).take(6),
          ['Cinema EN', 'Cinema EL', 'Cinema EL AD', 'Cinema EL KIDS', 'Cinema HI', 'Cinema EL EASY']);
      expect(_names(makePlan(await _rec('t6_conflicting.mkv'), _rules, layout: 'mono8')).take(4), [null, null, null, null]);
    });
  });

  group("the rules 1.4's words (test_tracks.py section 8)", () {
    test('the venue in Latin letters', () {
      for (final (venue, latin) in const [
        ('Σινεμά Αιγαίου', 'Sinema Aigaiou'),
        ('Θερινό Ψυχικού', 'Therino Psychikou'),
        ('Кино Москва', 'Kino Moskva'),
        ('Café Ölmühle', 'Cafe Olmuhle'),
        ('東京', ''),
        ("Ciné-Club d'Été", "Cine-Club d'Ete"),
      ]) {
        expect(latinText(venue, _rules), latin, reason: venue);
      }
    });

    test('the program info words', () {
      (String, String, String?) pi(String role, String? lang, {String? variant, String fest = 'ell', String? title}) =>
          programInfoOf(role, languageNaming(lang, variant, _rules), title, fest, _rules);
      expect(pi('dub', 'por', variant: 'pt-BR'), ('Português (Brasil) · dublagem', 'words', 'por'));
      expect(pi('dub', 'por', variant: 'pt-PT').$1, 'Português (Portugal) · dobragem');
      expect(pi('ad', 'ell').$1, 'Ελληνικά · ακουστική περιγραφή');
      expect(pi('original', 'eng').$1, 'English · original');
      expect(pi('hoh', 'spa', variant: 'es-419').$1, 'Español (Latinoamérica) · diálogos claros');
      expect(pi('dub', 'jpn'), ('Ιαπωνικά · μεταγλώττιση', 'festival', 'ell'));
      expect(pi('dub', 'jpn', fest: 'eng').$1, 'Japanese · dubbed');
      expect(pi('dub', 'jpn', fest: 'jpn').$1, 'Japanese · dubbed');
      expect(pi('dub', 'jpn', fest: 'spa').$1, '日本語 · doblaje');
      expect(pi('ad', null), ('Ακουστική περιγραφή', 'festival', 'ell'));
      expect(pi('dub', 'por', variant: 'pt-BR', title: 'Dublagem brasileira (Rio)').$2, 'title');
      expect(pi('dub', 'por', variant: 'pt-BR', title: 'PT-BR 5.1').$2, 'words');
      final long = festivalInfo('ad', languageNaming('spa', 'es-419', _rules), 'ell', _rules);
      expect(long, 'Ισπανικά · ακουστική περιγραφή');
      final text = 'Πολύ μεγάλος τίτλος ' * 5;
      final t = cutWords(text, 63);
      expect(utf8.encode(t).length, lessThanOrEqualTo(63));
      expect(text.startsWith('$t '), isTrue);
    });

    test("P11o's usable title, rules 1.4: language codes and regional words say no more than the language", () {
      for (final (title, usable) in const [
        ('PT-BR 5.1', false), ('Ingles 5.1', false), ('English', false), ('Ελληνικά 5.1', false), ('Track 3', false), //
        ('es-419', false), ('Stereo', false), ('Apple Sound Media Handler', false), ('', false),
        ('Audio description', true), ('Ελληνικά - μεταγλώττιση', true), ('Original version (English)', true),
      ]) {
        expect(_rules.usableTitle(title) != null, usable, reason: title);
      }
    });

    test('English regions only when the file says so; Traditional Chinese from its words', () async {
      for (final (title, variant) in const [
        ('English (UK)', 'en-GB'), ('British English', 'en-GB'), ('American English', 'en-US'), ('English', null), //
        ('中文（台灣）', 'zh-Hant-TW'),
      ]) {
        final lang = title.contains('中文') ? 'chi' : 'eng';
        final res = await _film([({'language': lang, 'title': title}, ['default'])]);
        expect(res.audio[0].languageVariant, variant, reason: title);
      }
    });

    test('Latin American is Spanish es-419, never the Latin language', () async {
      final res = await _film([
        ({'language': 'eng'}, ['default', 'original']),
        ({'title': 'Latin American Spanish'}, ['dub']),
        ({'title': 'Latin'}, ['dub']),
      ]);
      expect((res.audio[1].language, res.audio[1].languageVariant), ('spa', 'es-419'));
      expect(res.audio[2].language, 'lat');
    });

    test('names cut to 32 bytes at the venue, never the code or the role; duplicates numbered', () async {
      final res = await _film([
        ({'language': 'eng'}, ['default', 'original']),
        ({'language': 'gre'}, ['dub']),
        ({'language': 'gre'}, ['visual_impaired']),
        ({'language': 'gre', 'title': 'Παιδικό'}, []),
        ({'language': 'chi', 'title': 'Traditional'}, ['dub']),
        ({'language': 'spa', 'title': 'Latin American'}, ['dub']),
      ]);
      var plan = makePlan(res, _rules, layout: 'mono8', venue: 'International Film Festival of the Aegean Islands');
      expect(_names(plan).take(6), [
        'International Film Festival EN', 'International Film Festival EL', 'International Film EL AD', //
        'International Film EL KIDS', 'International Film ZH-HANT', 'International Film ES-LA',
      ]);
      plan = makePlan(res, _rules, layout: 'mono8', venue: 'Kinimatografoskaitheatrotisdimotikisenotitas');
      expect([for (final n in _names(plan).take(6)) n!.split(' ').skip(1).join(' ')], ['EN', 'EL', 'EL AD', 'EL KIDS', 'ZH-HANT', 'ES-LA']);
      plan = makePlan(res, _rules, layout: 'mono8', venue: 'Σινεμά Αιγαίου', festival: 'eng');
      expect(_names(plan).take(2), ['Sinema Aigaiou EN', 'Sinema Aigaiou EL']);
      expect(plan.warnings, contains(contains('Latin letters')));
      expect(plan.versions[1].broadcast!.festivalProgramInfo, 'Greek · dubbed');
      plan = makePlan(res, _rules, layout: 'mono8', venue: '東京');
      expect(_names(plan).take(2), ['Cinema EN', 'Cinema EL']);
    });

    test('a version without a language: its role code, its program info the role word', () async {
      final res = await _film([
        ({'language': 'eng'}, ['default', 'original']),
        ({'language': 'gre'}, ['dub']),
        (<String, String>{}, ['hearing_impaired']),
        (<String, String>{}, ['visual_impaired']),
      ]);
      final plan = makePlan(res, _rules, layout: 'mono8', acceptProposals: true);
      expect(_names(plan).take(4), ['Cinema EN', 'Cinema EL', 'Cinema AD', 'Cinema HI']);
      expect([for (final v in plan.versions.skip(2).take(2)) v.broadcast!.programInfo], ['Ακουστική περιγραφή', 'Καθαρός διάλογος']);
    });

    test("a rules file before 1.4 keeps the 1.3 names (the repo's rules on main)", () async {
      final old = TrackRules({..._rules.r}..remove('naming'));
      final plan = makePlan(await _rec('c1_commercial.mkv'), old, layout: 'mono8');
      // the original's name from the rules file's broadcast_names (these 1.4 rules: Cinema INT; media's 1.14: Cinema ORIG)
      expect(_names(plan).take(2), ['Cinema INT', 'Cinema PT']);
      expect(plan.naming, isNull);
    });
  });

  group("prepare_film's remux (rules 1.3, our small files rule)", () {
    MasterTracks remuxOf(String name) {
      final f = _fix(name);
      return MasterTracks.fromJson((f['tracks_json']! as Map).cast<String, Object?>(), path: '${f['film']}'.replaceAll('.mkv', '.tracks.json'));
    }

    test('its tracks.json is never read as a master', () {
      final rx = remuxOf('remux_v1_three_remux.json');
      expect(rx.isRemux, isTrue);
      expect(rx.master, isNull);
      expect(rx.codedAgain, isEmpty);
      expect(rx.naming!.venue, 'Cinema');
      expect(rx.slot('INT')!.broadcast!.nameRest, 'EN');
    });

    for (final name in ['remux_v1_three_remux.json', 'remux_c1_commercial_remux.json']) {
      test('$name: planned as an unprepared film, it plays live with the graph prepare_film wrote', () async {
        final f = _fix(name);
        final rx = remuxOf(name);
        final res = await recogniseFixture(_rules, {...f, 'subtitle_text': const {}});
        final p = buildProposal('${f['film']}', res, _rules, master: rx, channels: 8, layout: 'mono8');
        expect(p.isMaster, isFalse);
        expect(p.remux, same(rx));
        expect(p.notes, contains(startsWith("prepare_film's remux (stream copy, nothing coded again)")));
        final live = remuxLivePlan(p, _rules);
        expect(live, isNotNull);
        final tj = (f['tracks_json']! as Map).cast<String, Object?>();
        // The player's explicit cinema downmix of the 5.1 versions (P11u), which tracks.py makes too since
        // media/wavpack-16: the same graph as tracks.py made for the remux, string for string
        final explicit = 'aformat=sample_fmts=fltp,${downmixPan(6, 'standard')},$downmixLimiter,pan=mono';
        expect(live!.live!.lavfiComplex.contains(explicit), name.contains('c1_commercial'), reason: 'the 5.1 versions downmixed explicitly');
        expect(live.live!.lavfiComplex, (tj['live']! as Map)['lavfi_complex'], reason: 'the same graph as tracks.py made for the remux');
        // tracks.json's versions[].downmix (media/wavpack-16): what the live plan chose, by track
        expect(rx.downmixByTrack.isNotEmpty, name.contains('c1_commercial'));
        for (final v in live.versions) {
          final t = v.track;
          if (t == null || !rx.downmixByTrack.containsKey((0, t.stream, t.channel))) continue;
          expect(v.downmix, rx.downmixByTrack[(0, t.stream, t.channel)], reason: v.slot);
        }
        expect([for (final v in live.versions) v.broadcast?.name], [for (final v in (tj['versions']! as List).cast<Map<String, Object?>>()) (v['broadcast'] as Map?)?['name']]);
        // added to a show: the sure parts play it live at once
        final ch = filmTracksChanges({'id': 'r', 'film': '${f['film']}'}, FilmTracksChoice.sureParts(p, rules: _rules));
        final rec = FilmTracksRecord.fromJson(ch['film_tracks'])!;
        expect((rec.confirmed, rec.play, rec.playsLive), (true, SoundWay.live, true));
        expect(rec.live!.graph, live.live!.lavfiComplex);
      });
    }
  });

  group("the show's names settings and the record", () {
    test('names.venue and names.festival_language in the show file', () {
      final ok = ShowFile.parse(jsonEncode({'format': Show.format, 'version': 1, 'names': {'venue': 'Αιγαίο', 'festival_language': 'eng'}, 'items': []}));
      expect((showVenueOf(ok), festivalLanguageOf(ok)), ('Αιγαίο', 'eng'));
      expect(() => ShowFile.parse(jsonEncode({'format': Show.format, 'version': 1, 'names': {'festival_language': 'english'}, 'items': []})),
          throwsA(isA<ShowFileException>()));
      final d = SettingsDraft.fromRoot({'names': {'venue': 'X'}})..set('names.venue', '')..set('names.festival_language', 'spa');
      expect(d.changes, {
        'names': {'venue': deleteKey, 'festival_language': 'spa'},
      });
    });

    test("the record keeps the 1.4 details apart from the track's language; the name takes the show's venue", () async {
      final res = await _rec('c1_commercial.mkv');
      final p = buildProposal('c1.mkv', res, _rules, channels: 8, layout: 'mono8', venue: 'Aegean');
      expect(p.broadcasts[1].name!.name, 'Aegean PT-BR');
      final live = remuxLess(p);
      final ch = filmTracksChanges({'id': 'c', 'film': 'c1.mkv'},
          FilmTracksChoice(proposal: p, confirmed: true, play: SoundWay.live, livePlan: live, names: {
            // mono8: the record by the plan's positions
            for (final v in live.versions) v.slot: v.broadcast!,
          }));
      final rec = FilmTracksRecord.fromJson(ch['film_tracks'])!;
      final b1 = rec.broadcasts[1];
      expect((b1['language'], (b1['naming']! as Map)['name_rest']), ('por', 'PT-BR'));
      expect(rec.nameOf(live.versions[1].slot)!.nameRest, 'PT-BR');
      final item = ShowItem(id: 'c', film: 'c1.mkv', extra: {'film_tracks': ch['film_tracks']});
      final film = filmNamesOf(item);
      expect(film.ready, isTrue);
      expect([for (final s in film.slots.take(2)) s.rest], ['EN', 'PT-BR']);
      expect(hubNameOf(film.slots[1], venue: 'Sinema Aigaiou'), 'Sinema Aigaiou PT-BR');
      expect(hubNameOf(film.slots[1]), 'Cinema PT-BR');
      // a typed name stays as typed
      expect(hubNameOf(const FilmBroadcastName(slot: 'EL', usbChannel: 2, name: 'Hall B GR', programInfo: '', lang: 'ell'), venue: 'Aegean'),
          'Hall B GR');
      expect(nameWithVenue('International Film Festival of the Aegean Islands', 'PT-BR'), 'International Film PT-BR', reason: '32 bytes: cut at a word');
    });
  });

  group('the planned names on the hub and their state (our test of 0.26.0)', () {
    ShowItem film({bool confirmed = true, List<String> conflicts = const [], String status = 'ok'}) => ShowItem(id: 'f', film: 'f.mkv', title: 'F', extra: {
          'film_tracks': {
            'confirmed': confirmed,
            'read_by': 'ffprobe',
            'master': true,
            'conflicts': conflicts,
            'broadcasts': [
              {'slot': 'INT', 'usb': [1, 2], 'role': 'original', 'language': 'eng', 'status': status, 'how': 'ok', 'name': 'Cinema EN', 'program_info': 'English · original'},
              {'slot': 'PT', 'usb': [3, 4], 'role': 'dub', 'language': 'por', 'status': status, 'how': 'ok', 'name': 'Cinema PT-BR', 'program_info': 'Português (Brasil) · dublagem'},
            ],
          },
        });
    KitView kit(List<(String, String, String)> names, {double usb = -120}) {
      final bs = [
        for (final (i, (n, info, lang)) in names.indexed)
          {'index': i + 1, 'enabled': true, 'name': n, 'program_info': info, 'lang': lang, 'usb_channel': 2 * i, 'air': 'on_air'},
      ];
      return KitView(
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
            'inputs': [for (var c = 0; c < 8; c++) {'ch': c, 'rms_dbfs': -120.0, 'peak_dbfs': usb, 'hold_dbfs': usb}],
          },
          'broadcasts': bs,
          'profile': {'name': 'Cinema', 'broadcasts': bs},
        }, const {}),
      );
    }

    const show = Show();
    final hub = [('Cinema INT', 'Original version', 'eng'), ('Cinema EL', 'Ελληνικά', 'ell')];

    test('waiting for silence, then applied', () {
      var p = plannedNames(film(), kit(hub), show: show, gate: const NamesDecision(NamesGate.go))!;
      expect([for (final n in p.names) (n.index, n.live, n.planned, n.state)],
          [(1, 'Cinema INT', 'Cinema EN', PlannedState.waiting), (2, 'Cinema EL', 'Cinema PT-BR', PlannedState.waiting)]);
      expect(p.names.first.why!.code, 'names.plan.quiet');
      final wait = decideNames(
          PlayerState(engine: const EngineStatus(EngineHealth.ready), show: Show(items: [film()]), lead: const LeadInfo(leadMs: 0, tMs: 0, tFromHub: false, lagMs: 0),
              output: Output.film, itemIndex: 0, paused: true),
          kit(hub, usb: -20),
          auto: true);
      p = plannedNames(film(), kit(hub, usb: -20), show: show, gate: wait)!;
      expect(p.names.first.why!.code, 'names.gate.usb_sound');
      p = plannedNames(film(), kit([('Cinema EN', 'English · original', 'eng'), ('Cinema PT-BR', 'Português (Brasil) · dublagem', 'por')]), show: show)!;
      expect([for (final n in p.names) n.state], [PlannedState.applied, PlannedState.applied]);
    });

    test('not confirmed, conflict, not applied (with why)', () {
      expect(plannedNames(film(confirmed: false, status: 'proposal'), kit(hub), show: show)!.names.first.state, PlannedState.notConfirmed);
      expect(plannedNames(film(confirmed: false, conflicts: ['two originals']), kit(hub), show: show)!.names.first.state, PlannedState.conflict);
      final r = NamesResult(NamesResultKind.notApplied, why: const Msg('names.gate.playing', 'the film has started'));
      final p = plannedNames(film(), kit(hub), show: show, result: r)!;
      expect((p.names.first.state, p.names.first.why!.code), (PlannedState.notApplied, 'names.gate.playing'));
      expect(plannedNames(const ShowItem(id: 'x', film: 'x.mkv'), kit(hub), show: show)!.why!.code, 'names.why.not_read');
      final off = Show(extra: {autoNamesKey: false});
      expect(plannedNames(film(), kit(hub), show: off)!.names.first.why!.code, 'names.plan.off');
    });
  });
}

/// The live plan of a proposal's decided broadcasts (the original again where none).
TrackPlan remuxLess(FilmTracksProposal p) {
  final res = p.recognition!;
  final choice = [
    for (final b in p.broadcasts)
      (track: b.decided ? res.audio.where((t) => t.stream == b.stream && t.channel == b.channel).firstOrNull : null, auracast: true),
  ];
  return livePlan(res, _rules,
      channels: p.channels, hall: p.hallLanguage, choice: livePositions(choice, layout: p.usbLayout), layout: p.usbLayout, venue: 'Aegean');
}
