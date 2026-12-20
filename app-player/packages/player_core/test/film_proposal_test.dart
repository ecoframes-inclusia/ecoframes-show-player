// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// P11l: what the player proposes when a film is added (the design notes of the player "Film sound and
/// subtitles"): a master's broadcasts from its tracks.json, an unprepared film's plan, the subtitle
/// proposal from the film's and the hall's languages, and the item's `film_tracks` changes.
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'tracks_support.dart';

Map<String, Object?> _fix(String name) => jsonDecode(File('test/fixtures/tracks/$name').readAsStringSync()) as Map<String, Object?>;

Future<FilmRecognition> _rec(TrackRules rules, String name) async {
  final fix = _fix('$name.json');
  final texts = (fix['subtitle_text'] as Map?)?.cast<String, Object?>() ?? const {};
  return Recogniser(rules, readSubtitleText: (p, n) async => texts['$n'] as String?)
      .recognise(name, ProbeInfo.fromFfprobe(fix['ffprobe']! as Map<String, Object?>), sidecars: false);
}

SubtitleOption _opt(String kind, String? lang, {String source = 'embedded', int stream = 0, String status = 'sure', String? path}) =>
    SubtitleOption(source: source, kind: kind, status: status, label: '$kind $lang', stream: source == 'embedded' ? stream : null, path: path, language: lang);

void main() {
  final rules = repoRules();

  group('a master made by prepare_film', () {
    late FilmRecognition res;
    late MasterTracks master;
    setUpAll(() async {
      final fix = _fix('master_f1_full_8ch.json');
      res = await Recogniser(rules).recognise('f1_full_8ch.mkv', ProbeInfo.fromFfprobe(fix['ffprobe']! as Map<String, Object?>), sidecars: false);
      master = MasterTracks.fromJson(fix['tracks_json']! as Map<String, Object?>, path: 'f1_full_8ch.tracks.json');
    });

    test('the tracks.json is read', () {
      expect(master.channels, 8);
      expect([for (final s in master.slots) (s.slot, s.role, s.language, s.how)],
          [('INT', 'original', 'eng', 'ok'), ('EL', 'dub', 'ell', 'ok'), ('AD', 'ad', 'ell', 'ok'), ('KIDS', 'kids', 'ell', 'ok')]);
      expect([for (final s in master.subs) (s.masterStream, s.language, s.kind)],
          [(0, 'ell', 'full'), (1, 'eng', 'full'), (2, 'ell', 'sdh'), (3, 'eng', 'forced')]);
      expect(master.unplaced, [
        'audio 5 (hoh, ell): no room: the pairs layout carries 4 versions (-Layout mono8 carries 8)',
        'audio 6 (easy, ell): no room: the pairs layout carries 4 versions (-Layout mono8 carries 8)',
      ]);
    });

    test('its broadcasts and names; Greek hall: full Greek subtitles, sure', () {
      final p = buildProposal('f1_full_8ch.mkv', res, rules, master: master, channels: 8);
      expect(p.isMaster, isTrue);
      expect(p.proposedAid, 1);
      expect(p.allDecided, isTrue);
      // the master's tracks.json of rules 1.4 (ADR-0022): the names from the versions' languages
      expect([for (final b in p.broadcasts) b.name!.name], ['Cinema EN', 'Cinema EL', 'Cinema EL AD', 'Cinema EL KIDS']);
      expect([for (final b in p.broadcasts) b.name!.nameRest], ['EN', 'EL', 'EL AD', 'EL KIDS']);
      expect(p.broadcasts[1].name!.el, 'Μεταγλώττιση (Ελληνικά)');
      expect(p.filmLanguage, 'eng');
      expect(p.proposedSubtitle!.label, 'subtitle 1');
      expect(p.subtitleSure, isTrue);
      expect(p.notes, isEmpty);
      expect(p.conflicts, isEmpty);
      expect(p.prepareCommand(), isNull);
    });

    test('an English hall hears its own language: the forced English track', () {
      final p = buildProposal('f1_full_8ch.mkv', res, rules, master: master, hall: 'eng');
      expect(p.proposedSubtitle!.kind, 'forced');
      expect(p.proposedSubtitle!.language, 'eng');
      expect(p.subtitleWhyCode, SubtitleWhy.hallForced);
      expect(p.subtitleWhy, contains('forced'));
    });

    test('a tracks.json that does not fit the film is a conflict', () {
      final m = MasterTracks.fromJson({...(_fix('master_f1_full_8ch.json')['tracks_json']! as Map<String, Object?>), 'channels': 4}, path: 'x.tracks.json');
      final p = buildProposal('f1_full_8ch.mkv', res, rules, master: m, channels: 4);
      expect(p.conflicts.single, contains('4-channel'));
      expect(p.allDecided, isFalse);
    });

    test('without its tracks.json: the channel map in the title, names to check', () {
      final p = buildProposal('f1_full_8ch.mkv', res, rules);
      expect(p.isMaster, isTrue);
      expect(p.broadcasts.map((b) => b.status), everyElement('guess'));
      expect(p.notes.last, contains('tracks.json'));
    });

    test('besideFilm / pathFor', () {
      expect(MasterTracks.pathFor(r'D:\films\Title_2026_8ch.mkv'), r'D:\films\Title_2026_8ch.tracks.json');
      expect(MasterTracks.besideFilm('${Directory.systemTemp.path}${Platform.pathSeparator}no-such-film.mkv'), isNull);
    });
  });

  group('an unprepared film', () {
    test('f1 (every version tagged): the plan, aid 1, a command for prepare_film', () async {
      final p = buildProposal('f1_full.mkv', await _rec(rules, 'f1_full.mkv'), rules, channels: 4);
      expect(p.isMaster, isFalse);
      expect([for (final b in p.broadcasts) (b.slot, b.stream, b.status)], [('INT', 0, 'ok'), ('EL', 1, 'ok'), ('AD', 2, 'ok'), ('KIDS', 3, 'ok')]);
      expect(p.broadcasts.first.usb, [1]);
      expect(p.proposedAid, 1);
      expect(p.unplaced, ['audio 5 (hoh, ell): no room: the mono4 layout carries 4 versions', 'audio 6 (easy, ell): no room: the mono4 layout carries 4 versions']);
      expect(p.notes.single, contains('not a master'));
      expect(p.prepareCommand(), '.\\tools\\media\\prepare_film.ps1 -Film "f1_full.mkv" -Auto');
      expect(p.prepareCommand(streams: {'KIDS': 4}), endsWith('-Auto -Kids 4'));
    });

    test('f6 (conflicting tags): nothing routed, the conflicts reported, no subtitle guess', () async {
      final p = buildProposal('f6_conflicting.mkv', await _rec(rules, 'f6_conflicting.mkv'), rules);
      expect(p.allDecided, isFalse);
      expect(p.proposedAid, isNull);
      expect(p.conflicts, isNotEmpty);
      expect(p.broadcasts.where((b) => b.status == 'conflict'), isNotEmpty);
      expect(p.filmLanguage, isNull);
      expect(p.proposedSubtitle, isNull);
      expect(p.subtitleSure, isFalse);
    });

    test('f7 (untagged): nothing decided', () async {
      final p = buildProposal('f7_untagged.mkv', await _rec(rules, 'f7_untagged.mkv'), rules);
      expect(p.broadcasts.where((b) => b.decided), isEmpty);
      expect(p.proposedAid, isNull);
    });

    test('f4 (MP4): INT sure, KIDS only a guess; the Greek default track proposed', () async {
      final p = buildProposal('f4_mp4.mp4', await _rec(rules, 'f4_mp4.mp4'), rules);
      expect(p.broadcasts.first.status, 'ok');
      expect(p.broadcasts.last.status, isNot('ok'));
      expect(p.proposedAid, 1);
      expect((p.proposedSubtitle!.language, p.proposedSubtitle!.kind), ('ell', 'full'));
    });
  });

  group("QuickTime in the rules file (tracks_rules.json 1.1, our findings of 2026-10-05)", () {
    ProbeInfo mov(List<Map<String, Object?>> streams) => ProbeInfo.fromFfprobe({
          'format': {'format_name': 'mov,mp4,m4a,3gp,3g2,mj2', 'duration': '10.0'},
          'streams': streams,
        });
    final info = mov([
      {'index': 0, 'codec_type': 'audio', 'codec_name': 'pcm_s16le', 'channels': 2, 'tags': {'language': 'eng', 'title': 'Ελληνικά', 'handler_name': 'Apple Ton Mediensteuerung'}, 'disposition': {'default': 1}},
      {'index': 1, 'codec_type': 'data', 'codec_name': 'unknown', 'tags': {'handler_name': 'Time Code Media Handler'}},
      {'index': 2, 'codec_type': 'subtitle', 'codec_name': 'eia_608', 'tags': {'language': 'eng'}, 'disposition': {'default': 1}},
    ]);
    // The rules of 1.0 (an older rules file next to the app): no weak tags, handler words or caption codecs.
    final old = TrackRules({
      for (final e in rules.r.entries)
        if (!const ['weak_language_tags', 'generic_handler_words'].contains(e.key)) e.key: e.value,
      'subtitle_kinds_rules': {
        for (final e in rules.subtitleKindsRules.entries)
          if (e.key != 'codecs') e.key: e.value,
      },
    });
    test('rules 1.0: eng and the Greek title disagree, the captions full', () async {
      final r = await Recogniser(old).recognise('film.mov', info, sidecars: false);
      expect(r.audio.single.conflicts.single, contains('languages disagree'));
      expect(r.subtitles.single.kind, 'full');
    });
    test('rules 1.1: the title wins without a conflict, the captions SDH, the timecode track not read', () async {
      final r = await Recogniser(rules).recognise('film.mov', info, sidecars: false);
      expect(r.audio.single.language, 'ell');
      expect(r.audio.single.conflicts, isEmpty);
      expect((r.subtitles.single.kind, r.subtitles.single.status), ('sdh', 'sure'));
      expect(r.subtitles.single.languageConfidence, rules.w('language_tag_weak'));
      expect(r.subtitles.single.languageReasons.single, contains('QuickTime writes eng for no language too'));
      expect(r.audio, hasLength(1));
      expect(r.subtitles, hasLength(1));
    });
    test("rules 1.1: a language that rests only on MOV's eng is no evidence about the other tracks", () async {
      final r = await Recogniser(rules).recognise('film.mov', mov([
        {'index': 0, 'codec_type': 'audio', 'codec_name': 'pcm_s16le', 'channels': 2, 'tags': {'language': 'eng'}, 'disposition': {'default': 1}},
        {'index': 1, 'codec_type': 'audio', 'codec_name': 'pcm_s16le', 'channels': 2, 'tags': {'language': 'gre'}},
      ]), sidecars: false);
      expect((r.audio[0].role, r.audio[0].language), ('original', 'eng'));
      expect((r.audio[1].role, r.audio[1].status), ('unknown', 'unknown'), reason: 'not a dub "in Greek while the original is in English"');
      final report = checkFilmReport(r, rules, lang: ReportLang.en);
      expect(report.lines.where((l) => l.contains('in MOV it also means "no language"')), hasLength(1));
    });
    test('rules 1.1, in MKV: eng is a language as before', () async {
      final mkv = ProbeInfo.fromFfprobe({
        'format': {'format_name': 'matroska,webm'},
        'streams': [
          {'index': 0, 'codec_type': 'audio', 'codec_name': 'flac', 'tags': {'language': 'eng', 'handler_name': 'Module de gestion sonore'}},
        ],
      });
      final r = await Recogniser(rules).recognise('film.mkv', mkv, sidecars: false);
      expect(r.audio.single.languageConfidence, greaterThan(0.9));
      expect(r.audio.single.notes.any((n) => n.contains('handler name')), isFalse);
    });
  });

  group('the subtitle rule', () {
    final greekFull = _opt('full', 'ell'), greekSdh = _opt('sdh', 'ell', stream: 1), greekForced = _opt('forced', 'ell', stream: 2);
    final engForced = _opt('forced', 'eng', stream: 3), engFull = _opt('full', 'eng', stream: 4);
    test('a foreign film: full in the hall language, then SDH, then forced, then its own forced', () {
      expect(proposeSubtitle([engFull, greekSdh, greekFull], 'eng', 'ell', rules).$1, greekFull);
      expect(proposeSubtitle([engFull, greekSdh], 'eng', 'ell', rules).$1, greekSdh);
      expect(proposeSubtitle([engFull, greekForced], 'eng', 'ell', rules).$1, greekForced);
      final (o, sure, why) = proposeSubtitle([engFull, engForced], 'eng', 'ell', rules);
      expect(o, engForced);
      expect(sure, isTrue);
      expect(why, SubtitleWhy.forcedOwn);
      expect(why.en('eng', 'ell', rules), contains('hears the original'));
      final none = proposeSubtitle([engFull], 'eng', 'ell', rules);
      expect(none.$1, isNull);
      expect(none.$2, isFalse);
    });
    test("a film in the hall's language: its forced subtitles, else none", () {
      expect(proposeSubtitle([greekFull, greekForced], 'ell', 'ell', rules).$1, greekForced);
      final none = proposeSubtitle([greekFull, engForced], 'ell', 'ell', rules);
      expect(none.$1, isNull);
      expect(none.$2, isTrue);
    });
    test('the language unknown: none, the operator decides', () {
      final r = proposeSubtitle([greekFull], null, 'ell', rules);
      expect(r.$1, isNull);
      expect(r.$2, isFalse);
    });
    test('a sure track before a probable one, a film track before a file', () {
      final file = _opt('full', 'ell', source: 'file', path: r'C:\f\film.ell.srt');
      final likely = _opt('full', 'ell', status: 'likely', stream: 5);
      expect(proposeSubtitle([file, likely, greekFull], 'eng', 'ell', rules).$1, greekFull);
      expect(proposeSubtitle([likely, file], 'eng', 'ell', rules).$1, file);
      expect(proposeSubtitle([likely], 'eng', 'ell', rules).$2, isFalse);
    });
    test("the show's hall_language", () {
      expect(hallLanguageOf(const Show()), 'ell');
      expect(hallLanguageOf(const Show(extra: {'hall_language': 'eng'})), 'eng');
      expect(hallLanguageOf(const Show(extra: {'hall_language': 'English'})), 'ell');
    });
  });

  group("the item's film_tracks", () {
    late FilmTracksProposal p;
    setUpAll(() async {
      final fix = _fix('master_f1_full_8ch.json');
      final res = await Recogniser(rules).recognise('f1_full_8ch.mkv', ProbeInfo.fromFfprobe(fix['ffprobe']! as Map<String, Object?>), sidecars: false);
      p = buildProposal('f1_full_8ch.mkv', res, rules, master: MasterTracks.fromJson(fix['tracks_json']! as Map<String, Object?>, path: 'x'));
    });
    final item = {'id': 'a', 'film': 'f.mkv', 'subtitles': <Object?>[]};

    test('the sure parts: the Greek film track at the bottom, not confirmed', () {
      final ch = filmTracksChanges(item, FilmTracksChoice.sureParts(p), size: 123);
      final sb = ch['sub_bottom']! as Map;
      expect(sb['file'], isNull);
      expect((sb['embedded']! as Map)['index'], 0);
      expect(ch.containsKey('aid'), isFalse);
      final rec = FilmTracksRecord.fromJson(ch['film_tracks'])!;
      expect(rec.confirmed, isFalse);
      expect(rec.size, 123);
      expect(rec.isMaster, isTrue);
      expect(rec.nameOf('AD')!.name, 'Cinema EL AD');
      expect(rec.nameOf('AD')!.nameRest, 'EL AD', reason: "the record keeps the name's code for the show's venue");
      expect(rec.subtitle!['choice'], 'full');
      expect(rec.subtitle!['how'], 'proposal');
    });

    test('the operator: none, a renamed broadcast, confirmed', () {
      final ch = filmTracksChanges(
          item,
          FilmTracksChoice(proposal: p, confirmed: true, names: {'EL': const BroadcastName(name: 'Cinema GR', programInfo: 'Greek')}, subtitleHow: 'operator'),
          size: 1);
      expect((ch['sub_bottom']! as Map)['embedded'], 'none');
      final rec = FilmTracksRecord.fromJson(ch['film_tracks'])!;
      expect(rec.confirmed, isTrue);
      expect(rec.nameOf('EL')!.name, 'Cinema GR');
      expect(rec.subtitle!['choice'], 'none');
      // The record survives the show file: an item key the loader keeps.
      final show = ShowFile.parse(jsonEncode({
        'format': Show.format,
        'version': 1,
        'items': [
          {...item, ...ch},
        ],
      }));
      expect(FilmTracksRecord.of(show.items.single)!.nameOf('EL')!.name, 'Cinema GR');
      expect(show.items.single.subBottom.explicitNone, isTrue);
    });

    test('a subtitle file is added to the list once, relative to the show', () {
      final dir = Directory.systemTemp.path;
      final sep = Platform.pathSeparator;
      final file = SubtitleOption(source: 'file', kind: 'forced', status: 'sure', label: 'film.eng.forced.srt', path: '$dir${sep}film.eng.forced.srt', language: 'eng');
      final c = FilmTracksChoice(proposal: p, confirmed: true, subtitle: file);
      final ch = filmTracksChanges(item, c, baseDir: dir);
      expect(ch['subtitles'], ['film.eng.forced.srt']);
      expect((ch['sub_bottom']! as Map)['file'], 0);
      final again = filmTracksChanges({...item, ...ch}, c, baseDir: dir);
      expect(again.containsKey('subtitles'), isFalse);
      expect((again['sub_bottom']! as Map)['file'], 0);
    });

    test('an unprepared film: the aid when the original is not the first track', () async {
      final res = await _rec(rules, 'f1_full.mkv');
      final q = buildProposal('f1_full.mkv', res, rules);
      final ch = filmTracksChanges({...item, 'aid': 2}, FilmTracksChoice(proposal: q, confirmed: true, aid: q.proposedAid));
      expect(ch['aid'], same(deleteKey)); // aid 1 is the default: the key goes
      final ch3 = filmTracksChanges(item, FilmTracksChoice(proposal: q, confirmed: true, aid: 3));
      expect(ch3['aid'], 3);
    });

    test("the names into a kit profile's broadcasts by their USB channel", () {
      final rec = FilmTracksRecord.fromJson(filmTracksChanges(item, FilmTracksChoice.sureParts(p))['film_tracks'])!;
      final prof = ShowProfile(broadcasts: [
        ProfileBroadcast(enabled: true, name: 'A', usbChannel: 0),
        ProfileBroadcast(enabled: true, name: 'B', usbChannel: 2),
        ProfileBroadcast(enabled: true, name: 'C', usbChannel: 4),
        ProfileBroadcast(enabled: true, name: 'D', usbChannel: 6),
      ]);
      expect(fillProfileNames(prof, rec), 4);
      expect([for (final b in prof.broadcasts) (b.name, b.lang)],
          [('Cinema EN', 'eng'), ('Cinema EL', 'ell'), ('Cinema EL AD', 'ell'), ('Cinema EL KIDS', 'ell')]);
      // P11o: the tracks' own titles are the program info (the names stay the rules' short ones)
      expect([for (final b in prof.broadcasts) b.programInfo],
          ['Original version (English)', 'Ελληνικά - μεταγλώττιση', 'Ακουστική περιγραφή / Audio description', 'Παιδικό / Kids']);
    });

    test('a record the code does not understand counts as none', () {
      expect(FilmTracksRecord.fromJson('x'), isNull);
      expect(FilmTracksRecord.fromJson({'confirmed': 'yes'}), isNull);
    });
  });
}
