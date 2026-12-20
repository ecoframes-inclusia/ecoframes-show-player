// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Captions on phones on the screen (0.36.0, P12c; ADR-0026): the Captions section of Sound and subtitles (every
/// text subtitle of a master on by default but the forced one, the hub's line, the lists' states, a choice turned
/// off written into the item at Confirm), the Preview (cues, warnings, only the warnings), Live text to phones
/// (the session of a list, Ctrl+Enter, Clear), the Spoken version window through a stand-in of media's script
/// (the voices, the samples, the render; no ffmpeg: said so), every word in Greek, goldens EN/EL. A fake kit
/// (no network); the script runs as a real process.
library;

import 'dart:convert';
import 'dart:io';

import 'package:ecoframes_show_player/src/features/captions/caption_preview.dart';
import 'package:ecoframes_show_player/src/features/captions/captions_controller.dart';
import 'package:ecoframes_show_player/src/features/captions/spoken_dialog.dart';
import 'package:ecoframes_show_player/src/features/editor/edit_commands.dart' show FilmTracksRead;
import 'package:ecoframes_show_player/src/features/editor/film_tracks_dialog.dart';
import 'package:ecoframes_show_player/src/l10n/captions_strings.dart';
import 'package:ecoframes_show_player/src/l10n/captions_strings_el.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart' show LanguageChoice;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

const _fixtures = 'packages/player_core/test/fixtures/tracks';
final _rules = TrackRules.load('$_fixtures/rules.json');

Set<String> _members(String source, String className) {
  final start = source.indexOf('class $className ');
  final body = source.substring(start);
  final end = body.indexOf('\n}\n');
  final re = RegExp(r'^  (?! |static|final|const|//|@)[A-Za-z_<>?,() ]+?\s(?:get\s+)?([a-zA-Z]\w*)\s*(?:\(|=>|\{)', multiLine: true);
  return {for (final m in re.allMatches(body.substring(0, end))) m[1]!};
}

Future<FilmTracksRead> _master() async {
  final fix = jsonDecode(File('$_fixtures/master_f1_full_8ch.json').readAsStringSync()) as Map<String, Object?>;
  final res = await Recogniser(_rules).recognise(r'D:\shows\main.mkv', ProbeInfo.fromFfprobe(fix['ffprobe']! as Map<String, Object?>), sidecars: false);
  final m = MasterTracks.fromJson(fix['tracks_json']! as Map<String, Object?>, path: r'D:\shows\main.tracks.json');
  return FilmTracksRead(buildProposal(r'D:\shows\main.mkv', res, _rules, master: m, channels: 8, hall: 'ell'), _rules);
}

/// A kit that takes every action (no network).
class _FakeKit extends KitClient {
  _FakeKit() : super(Uri.parse('http://127.0.0.1:9'));

  final actions = <(String, Map<String, String>)>[];
  var nextId = 3;

  @override
  Future<KitAnswer> action(String name, Map<String, String> fields, {String? pin, bool retryBusy = true}) async {
    actions.add((name, fields));
    return KitAnswer(200, {'ok': true, 'id': nextId++});
  }
}

const _srt = '1\n00:00:01,000 --> 00:00:02,000\nΓεια σας, αυτή η γραμμή διαβάζεται πολύ γρήγορα για όλους\n\n'
    '2\n00:00:03,000 --> 00:00:05,000\n[πόρτα κλείνει]\n';

CaptionsController _cc(PlayerState Function() st, KitClient kit, FilmTracksRead tracks, {List<Map<String, Object?>> sessions = const [], bool online = true}) =>
    CaptionsController(CaptionsHost(
      state: st,
      client: () => kit,
      online: () => online,
      hub: () => HubStatus.fromJson({
        'captions': {'on_air': true, 'sessions': sessions},
      }, {
        'captions': {'accepts': true, 'sessions': 8, 'on_air': true},
      }),
      readFilm: (p, {read = false, subFiles = const []}) async => tracks,
      log: (_, _) {},
      embedded: (p, s) async => _srt,
      rules: () => _rules,
      mediaTools: () async => MediaTools(python: Platform.isWindows ? r'C:\tools\python\python.exe' : 'python3', script: '$_fixtures/../captions/fake_spoken_subs.py'),
    ));

Future<void> _settle(WidgetTester t) => t.pumpAndSettle();

/// Real time for a process, the screen pumped between.
Future<void> _realTime(WidgetTester t, bool Function() done, {int rounds = 200}) async {
  for (var i = 0; i < rounds && !done(); i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pump(const Duration(milliseconds: 50));
  }
  await _settle(t);
}

void main() {
  final show = demoShow.copyWith(baseDir: r'D:\shows');
  PlayerState idle() => withShow(idleState(), show);

  Future<(Harness, FakeEditor, _FakeKit, CaptionsController)> open(WidgetTester t,
      {LanguageChoice language = LanguageChoice.system, Size size = const Size(1440, 900), List<Map<String, Object?>> sessions = const []}) async {
    final read = await _master();
    final ed = FakeEditor(show)..filmProposals['main.mkv'] = read;
    final kit = _FakeKit();
    final cc = _cc(idle, kit, read, sessions: sessions);
    final h = await pumpScreen(t, idle(), editor: ed, language: language, size: size, captions: cc);
    return (h, ed, kit, cc);
  }

  test('every member of CaptionsText has its Greek', () {
    final en = _members(File('lib/src/l10n/captions_strings.dart').readAsStringSync(), 'CaptionsText');
    final el = _members(File('lib/src/l10n/captions_strings_el.dart').readAsStringSync(), 'CaptionsTextEl');
    expect(en.length, greaterThan(60));
    expect(en.difference(el), isEmpty, reason: 'members without Greek');
    expect(const CaptionsTextEl().heading, isNot(const CaptionsText().heading));
  });

  testWidgets('Sound and subtitles: the text subtitles to phones (not the forced one), their states; one off is written at Confirm', (t) async {
    final (_, ed, _, cc) = await open(t);
    // ignore: unawaited_futures
    showFilmTracks(t.element(find.byType(Scaffold).first), 'main');
    await _settle(t);
    expect(find.text('Captions on phones'.toUpperCase()), findsOneWidget);
    expect(find.text('Inclusia takes captions and sends them to the phones.'), findsOneWidget);
    for (final (id, on) in [('embedded:0', true), ('embedded:2', true), ('embedded:1', true), ('embedded:3', false)]) {
      expect(t.widget<Checkbox>(find.byKey(Key('captions-on-$id'))).value, on, reason: id);
    }
    expect(t.widget<TextField>(find.byKey(const Key('captions-label-embedded:2'))).controller!.text, 'Ελληνικά SDH');
    expect(find.text('Goes between films'), findsNWidgets(3));
    expect(find.text('2 warnings'), findsNWidgets(3), reason: 'the first line is too fast to read, and too long');
    expect(cc.of('main')!.film, captionFilmNumber(NowPlayingReport.filmKey(r'D:\shows\main.mkv')));
    // English off, its name in the phones' menu
    await t.ensureVisible(find.byKey(const Key('captions-on-embedded:1')));
    await t.tap(find.byKey(const Key('captions-on-embedded:1')));
    await _settle(t);
    await t.enterText(find.byKey(const Key('captions-label-embedded:0')), 'Ελληνικοί υπότιτλοι');
    await _settle(t);
    await t.tap(find.byKey(const Key('editor-save')));
    await _settle(t);
    final e = ed.applied.single as EditItem;
    final rec = CaptionsRecord.fromJson(e.changes[captionsKey])!;
    expect(rec.choices.map((c) => (c.id, c.on)), [('embedded:0', true), ('embedded:2', true), ('embedded:1', false), ('embedded:3', false)]);
    expect(rec.choices.first.label, 'Ελληνικοί υπότιτλοι');
  });

  testWidgets('the defaults untouched: nothing written; a list on the phones shows its session', (t) async {
    final read = await _master();
    final film = captionFilmNumber(NowPlayingReport.filmKey(r'D:\shows\main.mkv'));
    final ed = FakeEditor(show)..filmProposals['main.mkv'] = read;
    final kit = _FakeKit();
    final cc = _cc(idle, kit, read);
    await pumpScreen(t, idle(), editor: ed, captions: cc);
    final f = (await t.runAsync(() => cc.prepare(show.items[1], read: true)))!;
    final hash = f.prepared['embedded:0']!.hashHex;
    final cc2 = _cc(idle, kit, read, sessions: [
      {'session': 1, 'kind': 'subtitles', 'lang': 'ell', 'label': 'Ελληνικά', 'film': film, 'hash': hash, 'air': 'on_air'},
    ]);
    await pumpScreen(t, idle(), editor: ed, captions: cc2);
    await t.runAsync(() => cc2.prepare(show.items[1], read: true));
    // ignore: unawaited_futures
    showFilmTracks(t.element(find.byType(Scaffold).first), 'main');
    await _settle(t);
    expect(find.text('On the phones · session 1'), findsOneWidget);
    await t.tap(find.byKey(const Key('editor-save')));
    await _settle(t);
    expect((ed.applied.single as EditItem).changes.containsKey(captionsKey), isFalse);
  });

  testWidgets('the Preview: every cue with its time and kind, the warnings, only the cues with a warning', (t) async {
    final (_, _, _, _) = await open(t);
    final cues = captionCues(readCaptionText(_srt, CaptionFormat.srt));
    final list = CaptionList(lang: 'ell', kind: CaptionListKind.subtitles, film: 7, cues: cues);
    final b = list.encode();
    final p = PreparedCaption(
        choice: const CaptionChoice(source: 'embedded', stream: 0, lang: 'ell', label: 'Ελληνικά'), list: list, bytes: Uint8List.fromList(b), hash: 1, warnings: captionWarnings(cues));
    // ignore: unawaited_futures
    showDialog<void>(context: t.element(find.byType(Scaffold).first), builder: (_) => CaptionPreviewDialog(item: show.items[1], choice: p.choice, prepared: p));
    await _settle(t);
    expect(find.text('Captions: Ελληνικά'), findsOneWidget);
    expect(find.textContaining('2 cues'), findsOneWidget);
    expect(find.text('0:00:03.000 → 0:00:05.000'), findsOneWidget);
    expect(find.text('(sound)'), findsOneWidget);
    expect(find.textContaining('too fast to read: '), findsOneWidget);
    await t.tap(find.byKey(const Key('caption-preview-only')));
    await _settle(t);
    expect(find.text('0:00:03.000 → 0:00:05.000'), findsNothing);
    await t.tap(find.byKey(const Key('caption-preview-close')));
    await _settle(t);
  });

  testWidgets('Live text to phones: into the session of a list; Ctrl+Enter sends; Clear', (t) async {
    final (_, _, kit, _) = await open(t, sessions: [
      {'session': 1, 'kind': 'subtitles', 'lang': 'ell', 'label': 'Ελληνικά', 'film': 7, 'hash': '00000000000000aa', 'air': 'on_air'},
    ]);
    await t.tap(find.byKey(const Key('show-menu')));
    await _settle(t);
    await t.tap(find.byKey(const Key('show-menu-live-captions')));
    await _settle(t);
    expect(find.text('Live text to phones'), findsOneWidget);
    expect(find.text('Ελληνικά · session 1'), findsOneWidget);
    await t.enterText(find.byKey(const Key('live-line1')), 'Καλώς ήρθατε στο EcoFrames');
    await t.enterText(find.byKey(const Key('live-speaker')), 'Διευθυντής');
    await _settle(t);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await _realTime(t, () => kit.actions.isNotEmpty);
    expect(kit.actions.single.$1, 'caption_live');
    expect(kit.actions.single.$2, {'session': '1', 'line1': 'Καλώς ήρθατε στο EcoFrames', 'speaker': 'Διευθυντής', 'show_ms': '8000'});
    expect(find.text('Sent (live cue 3).'), findsOneWidget);
    await t.tap(find.byKey(const Key('live-clear')));
    await _realTime(t, () => kit.actions.length == 2);
    expect(kit.actions.last.$2, {'session': '1', 'clear': '1'});
    expect(find.text('Cleared.'), findsOneWidget);
    await t.tap(find.byKey(const Key('live-close')));
    await _settle(t);
  });

  testWidgets('the Spoken version: the voices of its language first, the samples, the render; without ffmpeg it says so', (t) async {
    final dir = Directory.systemTemp.createTempSync('captions_window_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final here = demoShow.copyWith(baseDir: dir.path);
    final read = await _master();
    await pumpScreen(t, withShow(idleState(), here), editor: FakeEditor(here), captions: _cc(() => withShow(idleState(), here), _FakeKit(), read));
    // ignore: unawaited_futures
    showSpokenDialog(t.element(find.byType(Scaffold).first), here.items[1], const CaptionChoice(source: 'embedded', stream: 0, lang: 'ell', label: 'Ελληνικά'));
    await _realTime(t, () => find.byKey(const Key('spoken-samples')).evaluate().isNotEmpty);
    expect(find.text('Spoken version: Ελληνικά'), findsOneWidget);
    expect(find.text('Microsoft Stefanos'), findsOneWidget, reason: 'the Greek voice chosen first');
    await t.tap(find.byKey(const Key('spoken-samples')));
    await _realTime(t, () => find.byKey(const Key('spoken-listen-onecore/Microsoft Stefanos')).evaluate().isNotEmpty);
    expect(find.text('Listen: onecore/Microsoft Stefanos'), findsOneWidget);
    await t.tap(find.byKey(const Key('spoken-make')));
    await _realTime(t, () => find.byKey(const Key('spoken-note')).evaluate().isNotEmpty);
    expect(find.textContaining('10 of 12 lines read'), findsWidgets);
    expect(find.text('ffmpeg was not found: the spoken version cannot be added to the film.'), findsOneWidget);
    expect(File(spokenNames(here.resolve('main.mkv'), 'ell').mka).existsSync(), isTrue, reason: 'next to the film');
    await t.tap(find.byKey(const Key('spoken-close')));
    await _settle(t);
  }, skip: !File(r'C:\tools\python\python.exe').existsSync() && Platform.isWindows);

  group('goldens', () {
    final desktop = TargetPlatformVariant.only(TargetPlatform.windows);
    for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
      testWidgets('$prefix the Captions section and Live text at 1440 x 900', (t) async {
        await open(t, language: lang, sessions: [
          {'session': 1, 'kind': 'subtitles', 'lang': 'ell', 'label': 'Ελληνικά', 'film': 7, 'hash': '00000000000000aa', 'air': 'on_air'},
        ]);
        // ignore: unawaited_futures
        showFilmTracks(t.element(find.byType(Scaffold).first), 'main');
        await _settle(t);
        await t.ensureVisible(find.byKey(const Key('captions-on-embedded:3')));
        await _settle(t);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/${prefix}captions_section_1440.png'));
        await t.tap(find.byKey(const Key('captions-live')));
        await _settle(t);
        await t.enterText(find.byKey(const Key('live-line1')), lang == LanguageChoice.el ? 'Καλώς ήρθατε στο EcoFrames' : 'Welcome to EcoFrames');
        await _settle(t);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/${prefix}live_captions_1440.png'));
      }, tags: ['golden'], variant: desktop);
    }
  });
}
