// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.23.0 (P11l): the Sound and subtitles dialog, the Check film report, the Film tab's line, the
/// proposals after a film is added, the profile's names from a film (the design notes of the player "Version
/// 0.23.0 (P11l)"), with media's fixtures (packages/player_core/test/fixtures/tracks) and rules.
library;

import 'dart:convert';
import 'dart:io';

import 'package:ecoframes_show_player/src/features/editor/edit_commands.dart';
import 'package:ecoframes_show_player/src/features/editor/editor_actions.dart';
import 'package:ecoframes_show_player/src/features/editor/film_tracks_dialog.dart';
import 'package:ecoframes_show_player/src/l10n/tracks_strings.dart';
import 'package:ecoframes_show_player/src/l10n/tracks_strings_el.dart';
import 'package:ecoframes_show_player/src/ui/toggle_row.dart';
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

const _fixtures = 'packages/player_core/test/fixtures/tracks';

/// The rules the fixtures were made with (P11s: media's 1.4, names from the films' languages), so the
/// dialog shows the same with the repo's rules of any version.
final _rules = TrackRules.load('$_fixtures/rules.json');

Map<String, Object?> _fix(String name) => jsonDecode(File('$_fixtures/$name').readAsStringSync()) as Map<String, Object?>;

/// main.mkv as a master made by prepare_film (f1_full.mkv's master and its tracks.json).
Future<FilmTracksRead> _master({String hall = 'ell'}) async {
  final fix = _fix('master_f1_full_8ch.json');
  final res = await Recogniser(_rules).recognise(r'D:\shows\main.mkv', ProbeInfo.fromFfprobe(fix['ffprobe']! as Map<String, Object?>), sidecars: false);
  final m = MasterTracks.fromJson(fix['tracks_json']! as Map<String, Object?>, path: r'D:\shows\main.tracks.json');
  return FilmTracksRead(buildProposal(r'D:\shows\main.mkv', res, _rules, master: m, channels: 8, hall: hall), _rules);
}

/// An unprepared film from media's tag films.
Future<FilmTracksRead> _film(String fixture) async {
  final fix = _fix('$fixture.json');
  final texts = (fix['subtitle_text']! as Map).cast<String, Object?>();
  final res = await Recogniser(_rules, readSubtitleText: (p, n) async => texts['$n'] as String?)
      .recognise(fixture, ProbeInfo.fromFfprobe(fix['ffprobe']! as Map<String, Object?>), sidecars: false);
  return FilmTracksRead(buildProposal(r'D:\shows\main.mkv', res, _rules, channels: 4), _rules);
}

/// The members a class declares at its top level (as l10n_test.dart's scan).
Set<String> _members(String source, String className) {
  final start = source.indexOf('class $className ');
  final body = source.substring(start);
  final end = body.indexOf('\n}\n');
  final re = RegExp(r'^  (?! |static|final|const|//|@)[A-Za-z_<>?,() ]+?\s(?:get\s+)?([a-zA-Z]\w*)\s*(?:\(|=>|\{)', multiLine: true);
  return {for (final m in re.allMatches(body.substring(0, end))) m[1]!};
}

void main() {
  final show = demoShow.copyWith(baseDir: r'D:\shows');
  PlayerState idle() => withShow(idleState(), show);

  Future<(Harness, FakeEditor)> open(WidgetTester t, FilmTracksRead read,
      {LanguageChoice language = LanguageChoice.system, Size size = const Size(1440, 900)}) async {
    final ed = FakeEditor(show)..filmProposals['main.mkv'] = read;
    final h = await pumpScreen(t, level: UserLevel.technician, idle(), editor: ed, language: language, size: size);
    final ctx = t.element(find.byType(Scaffold).first);
    // ignore: unawaited_futures
    showFilmTracks(ctx, 'main');
    await t.pumpAndSettle();
    return (h, ed);
  }

  test('every member of TracksText has its Greek', () {
    final en = _members(File('lib/src/l10n/tracks_strings.dart').readAsStringSync(), 'TracksText');
    final el = _members(File('lib/src/l10n/tracks_strings_el.dart').readAsStringSync(), 'TracksTextEl');
    expect(en.length, greaterThan(50));
    expect(en.difference(el), isEmpty);
    expect(const TracksTextEl().button, isNot(const TracksText().button));
  });

  testWidgets('a master: its four broadcasts and names, the Greek subtitles proposed; Confirm writes them', (t) async {
    final (_, ed) = await open(t, await _master());
    expect(ed.tracksRead, [(r'D:\shows\main.mkv', false)]);
    expect(find.text('Sound and languages: The River Remembers'), findsOneWidget);
    expect(find.textContaining('A master made by prepare_film'), findsOneWidget);
    // 0.24.0 (P11o): the names go to Inclusia by themselves between films; program info from the tracks' titles
    expect(find.byKey(const Key('tracks-auto-names')), findsOneWidget);
    expect(t.widget<TextField>(find.byKey(const Key('tracks-info-EL'))).controller!.text, isNotEmpty);
    // the master's tracks.json of rules 1.4 (ADR-0022): the names from the versions' languages
    for (final (slot, version, name) in [
      ('INT', 'original version, English (eng)', 'Cinema EN'),
      ('EL', 'dub, Greek (ell)', 'Cinema EL'),
      ('AD', 'audio description, Greek (ell)', 'Cinema EL AD'),
      ('KIDS', 'kids version, Greek (ell)', 'Cinema EL KIDS'),
    ]) {
      expect(find.byKey(Key('tracks-version-$slot')), findsOneWidget);
      expect((t.widget<Text>(find.byKey(Key('tracks-version-$slot')))).data, version);
      expect(t.widget<Text>(find.byKey(Key('tracks-status-$slot'))).data, 'sure');
      expect(t.widget<TextField>(find.byKey(Key('tracks-name-$slot'))).controller!.text, name);
    }
    expect(find.text('The film is in English: full Greek subtitles.'), findsOneWidget);
    expect(find.byKey(const Key('tracks-proposed-embedded:0')), findsOneWidget);
    await t.enterText(find.byKey(const Key('tracks-name-EL')), 'Cinema GR');
    await t.tap(find.byKey(const Key('editor-save')));
    await t.pumpAndSettle();
    final e = ed.applied.single as EditItem;
    expect(e.id, 'main');
    expect((e.changes['sub_bottom']! as Map)['embedded'], containsPair('index', 0));
    final rec = FilmTracksRecord.fromJson(e.changes['film_tracks'])!;
    expect(rec.confirmed, isTrue);
    expect(rec.nameOf('EL')!.name, 'Cinema GR');
    expect(rec.nameOf('EL')!.nameRest, isNull, reason: "typed: the operator's own name, the venue stays out of it");
    expect(rec.nameOf('AD')!.nameRest, 'EL AD', reason: "the rules' name keeps its code for the show's venue");
    expect(rec.subtitle!['how'], 'proposal');
    expect(find.byType(FilmTracksDialog), findsNothing);
  });

  testWidgets('the operator chooses no subtitles: saved as none, by the operator', (t) async {
    final (_, ed) = await open(t, await _master());
    await t.tap(find.byKey(const Key('tracks-sub-none')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('editor-save')));
    await t.pumpAndSettle();
    final e = ed.applied.single as EditItem;
    expect((e.changes['sub_bottom']! as Map)['embedded'], 'none');
    expect(FilmTracksRecord.fromJson(e.changes['film_tracks'])!.subtitle!['how'], 'operator');
  });

  testWidgets('conflicting tags: the conflicts shown, nothing routed, the prepare_film command', (t) async {
    final (_, ed) = await open(t, await _film('f6_conflicting.mkv'));
    expect(find.textContaining('Not a master'), findsOneWidget);
    expect(find.byKey(const Key('tracks-conflict')), findsWidgets);
    expect(t.widget<Text>(find.byKey(const Key('tracks-status-INT'))).data, 'conflict');
    expect(find.byKey(const Key('tracks-command')), findsOneWidget);
    expect(find.text("The film's language is not known: choose the subtitles."), findsOneWidget);
    // The operator gives INT the first track: chosen, the played track follows.
    final field = find.byWidgetPredicate((w) => w is DropdownButtonFormField<int?> && '${w.key}'.contains('tracks-track-INT'));
    await t.tap(field);
    await t.pumpAndSettle();
    await t.tap(find.textContaining('audio 1:').last);
    await t.pumpAndSettle();
    expect(t.widget<Text>(find.byKey(const Key('tracks-status-INT'))).data, 'chosen');
    expect((t.widget<SelectableText>(find.byKey(const Key('tracks-command')))).data, contains('-Int 0'));
    await t.tap(find.byKey(const Key('editor-save')));
    await t.pumpAndSettle();
    final e = ed.applied.single as EditItem;
    final rec = FilmTracksRecord.fromJson(e.changes['film_tracks'])!;
    expect(rec.broadcasts.first['status'], 'operator');
    expect(rec.conflicts, isNotEmpty);
  });

  testWidgets('Check film: media\'s report in English, Greek and both', (t) async {
    await open(t, await _film('f6_conflicting.mkv'));
    await t.tap(find.byKey(const Key('tracks-check-film')));
    await t.pumpAndSettle();
    String report() => t.widget<SelectableText>(find.byKey(const Key('check-report'))).data!;
    expect(report(), contains('NEEDS FIXING'));
    expect(t.widget<Text>(find.byKey(const Key('check-result'))).data, startsWith('Needs fixing'));
    await t.tap(find.text('Ελληνικά').last);
    await t.pumpAndSettle();
    expect(report(), contains('ΧΡΕΙΑΖΕΤΑΙ ΔΙΟΡΘΩΣΗ'));
    expect(report(), isNot(contains('NEEDS FIXING')));
    await t.tap(find.text('Both'));
    await t.pumpAndSettle();
    expect(report(), contains('ΧΡΕΙΑΖΕΤΑΙ ΔΙΟΡΘΩΣΗ (X: '));
    expect(report(), contains(' / NEEDS FIXING'));
    await t.tap(find.byKey(const Key('check-close')));
    await t.pumpAndSettle();
    expect(find.byType(FilmCheckDialog), findsNothing);
  });

  testWidgets('in Greek', (t) async {
    await open(t, await _master(), language: LanguageChoice.el);
    expect(find.text('Ήχος και γλώσσες: The River Remembers'), findsOneWidget);
    expect(t.widget<Text>(find.byKey(const Key('tracks-version-EL'))).data, 'μεταγλώττιση, Ελληνικά (ell)');
    expect(find.text('Η ταινία είναι στα Αγγλικά: πλήρεις υπότιτλοι στα Ελληνικά.'), findsOneWidget);
    expect(find.text('Επιβεβαίωση'), findsOneWidget);
  });

  testWidgets('a film on the projector: not read until asked', (t) async {
    final ed = FakeEditor(show)..filmProposals['main.mkv'] = const FilmTracksRead.notRead();
    await pumpScreen(t, level: UserLevel.technician, idle(), editor: ed);
    // ignore: unawaited_futures
    showFilmTracks(t.element(find.byType(Scaffold).first), 'main');
    await t.pumpAndSettle();
    expect(find.byKey(const Key('tracks-not-read')), findsOneWidget);
    ed.filmProposals['main.mkv'] = await _master();
    await t.tap(find.byKey(const Key('tracks-read-now')));
    await t.pumpAndSettle();
    expect(ed.tracksRead.last, (r'D:\shows\main.mkv', true));
    expect(find.byKey(const Key('tracks-version-INT')), findsOneWidget);
  });

  testWidgets('the Film tab: the button and the state; a film added: proposed, the dialog opens', (t) async {
    final ed = FakeEditor(show)
      ..picks = [r'D:\shows\new.mkv']
      ..filmProposals['new.mkv'] = await _master();
    await pumpScreen(t, level: UserLevel.technician, idle(), editor: ed, layout: NamedLayout.setup, size: const Size(1920, 1080));
    expect(find.byKey(const Key('edit-film-tracks')), findsOneWidget);
    expect(t.widget<Text>(find.byKey(const Key('edit-film-tracks-state'))).data, 'not read');
    // (the dialog stays open: addFilms completes when it closes)
    // ignore: unawaited_futures
    addFilms(t.element(find.byType(Scaffold).first), [r'D:\shows\new.mkv'], at: 0);
    await t.pumpAndSettle();
    expect(ed.applied.length, 2);
    expect(ed.applied.first, isA<AddFilms>());
    final e = ed.applied[1] as EditItem;
    final rec = FilmTracksRecord.fromJson(e.changes['film_tracks'])!;
    expect(rec.confirmed, isFalse);
    expect((e.changes['sub_bottom']! as Map)['embedded'], containsPair('index', 0));
    expect(find.byType(FilmTracksDialog), findsOneWidget);
  });

  // ---- 0.25.0 (P11p): a delivery file played live ----------------------------------------------------

  /// v1_three (an original, a dub 6 dB under it, an AD) on the 8-channel card.
  Future<FilmTracksRead> three() async {
    final fix = _fix('v1_three.mkv.json');
    final res = await Recogniser(_rules).recognise('v1_three.mkv', ProbeInfo.fromFfprobe(fix['ffprobe']! as Map<String, Object?>), sidecars: false);
    return FilmTracksRead(buildProposal(r'D:\shows\main.mkv', res, _rules, channels: 8), _rules);
  }

  Future<void> pick(WidgetTester t, String slot, String text) async {
    final field = find.byWidgetPredicate((w) => w is DropdownButtonFormField<int> && '${w.key}'.contains('tracks-live-$slot-'));
    await t.ensureVisible(field);
    await t.pumpAndSettle();
    await t.tap(field);
    await t.pumpAndSettle();
    await t.tap(find.textContaining(text).last);
    await t.pumpAndSettle();
  }

  testWidgets('an unprepared film plays live: any version on any broadcast, the loudness measured; Confirm writes the mapping',
      (t) async {
    final read = await three();
    final (_, ed) = await open(t, read);
    ed.loudnessLog = (((_fix('v1_three.mkv.json')['plans']! as Map)['mono8_fill']! as Map)['loudness_log']) as String;
    expect(t.widget<ToggleRow<SoundWay>>(find.byKey(const Key('tracks-way'))).selected, {SoundWay.live});
    expect(find.textContaining('Plays live'), findsOneWidget);
    expect(t.widget<Text>(find.byKey(const Key('tracks-version-KIDS'))).data, 'no own version');
    expect(t.widget<Text>(find.byKey(const Key('tracks-gain-EL'))).data, '-');
    expect(find.text('Not measured: no gains.'), findsOneWidget);
    // the loudness: the dub is raised to the film's level (0.48.0: under the patch grid)
    await t.ensureVisible(find.byKey(const Key('tracks-measure')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('tracks-measure')));
    await t.pumpAndSettle();
    expect(ed.loudnessAsked, hasLength(1));
    expect(t.widget<Text>(find.byKey(const Key('tracks-gain-EL'))).data, startsWith('+5.'));
    expect(t.widget<Text>(find.byKey(const Key('tracks-gain-INT'))).data, '+0.0 dB');
    expect(t.widget<Text>(find.byKey(const Key('tracks-loudness-note'))).data, startsWith("Measured: the film's level"));
    // any version to any broadcast: the AD on KIDS too; its name and program info follow
    await pick(t, 'KIDS', 'audio 3: audio description, ell');
    expect(t.widget<Text>(find.byKey(const Key('tracks-status-KIDS'))).data, 'chosen');
    // rules 1.4 (ADR-0022): the same version twice gets a number; the same program info
    expect(t.widget<TextField>(find.byKey(const Key('tracks-name-KIDS'))).controller!.text, 'Cinema EL AD 2');
    expect(t.widget<TextField>(find.byKey(const Key('tracks-info-KIDS'))).controller!.text,
        t.widget<TextField>(find.byKey(const Key('tracks-info-AD'))).controller!.text);
    await t.tap(find.byKey(const Key('editor-save')));
    await t.pumpAndSettle();
    final e = ed.applied.single as EditItem;
    final rec = FilmTracksRecord.fromJson(e.changes['film_tracks'])!;
    expect(rec.playsLive, isTrue);
    expect([for (final b in rec.broadcasts) (b['slot'], b['stream'], b['how'])],
        [('INT', 0, 'operator'), ('EL', 1, 'operator'), ('AD', 2, 'operator'), ('KIDS', 2, 'operator')]);
    final res = read.proposal!.recognition!;
    final want = livePlan(res, _rules, channels: 8, hall: 'ell', choice: [res.audio[0], res.audio[1], res.audio[2], res.audio[2]], measured: rec.measured);
    expect(rec.live!.graph, want.live!.lavfiComplex);
    expect(rec.live!.gains, isTrue);
    expect(rec.broadcasts[1]['gain_db'], closeTo(5.9, 0.6));
  });

  testWidgets('one track on every broadcast, as before; the gains switched off; the original needed for live', (t) async {
    final (_, ed) = await open(t, await three());
    await t.tap(find.text('One track on the first broadcast'));
    await t.pumpAndSettle();
    expect(find.textContaining('Not a master'), findsOneWidget);
    expect(find.byKey(const Key('tracks-measure')), findsNothing);
    await t.tap(find.text('Each broadcast its own version'));
    await t.pumpAndSettle();
    expect(t.widget<Switch>(find.byKey(const Key('tracks-gains'))).onChanged, isNull, reason: 'nothing measured yet');
    await t.tap(find.text('One track on the first broadcast'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('editor-save')));
    await t.pumpAndSettle();
    final rec = FilmTracksRecord.fromJson((ed.applied.single as EditItem).changes['film_tracks'])!;
    expect((rec.play, rec.live, rec.playsLive), (SoundWay.track, null, false));
  });

  testWidgets('a conflict is not chosen by itself: live needs the original first', (t) async {
    final (_, ed) = await open(t, await _film('f6_conflicting.mkv'));
    expect(t.widget<ToggleRow<SoundWay>>(find.byKey(const Key('tracks-way'))).selected, {SoundWay.track});
    await t.tap(find.text('Each broadcast its own version'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('tracks-live-needs-int')), findsOneWidget);
    await t.tap(find.byKey(const Key('editor-save')));
    await t.pumpAndSettle();
    expect(ed.applied, isEmpty);
    expect(find.textContaining("Choose the original's track"), findsWidgets);
    await pick(t, 'INT', 'audio 1:');
    expect(find.byKey(const Key('tracks-live-needs-int')), findsNothing);
  });

  // ---- 0.26.0 (P11q): eight mono versions, four on Auracast, the others to the phones only -------------

  final show8 = show.copyWith(audio: const AudioConfig(channels: 8), extra: {...show.extra, 'usb_layout': 'mono8'});

  /// v2_nine (nine versions) in a mono8 show.
  Future<FilmTracksRead> nine() async {
    final fix = _fix('v2_nine.mkv.json');
    final res = await Recogniser(_rules).recognise('v2_nine.mkv', ProbeInfo.fromFfprobe(fix['ffprobe']! as Map<String, Object?>), sidecars: false);
    return FilmTracksRead(buildProposal(r'D:\shows\main.mkv', res, _rules, channels: 8, layout: 'mono8'), _rules);
  }

  Future<(Harness, FakeEditor)> open8(WidgetTester t, FilmTracksRead read, {LanguageChoice language = LanguageChoice.system}) async {
    final ed = FakeEditor(show8)..filmProposals['main.mkv'] = read;
    final h = await pumpScreen(t, level: UserLevel.technician, withShow(idleState(), show8), editor: ed, language: language, size: const Size(1600, 1000));
    // ignore: unawaited_futures
    showFilmTracks(t.element(find.byType(Scaffold).first), 'main');
    await t.pumpAndSettle();
    return (h, ed);
  }

  String place(WidgetTester t, String id) => t.widget<Text>(find.byKey(Key('tracks-place-$id'))).data!;

  testWidgets('mono8: eight rows, four on Auracast and the phone-only versions; the Auracast tick moves a version; Confirm writes it',
      (t) async {
    final read = await nine();
    final (_, ed) = await open8(t, read);
    expect(find.text('Eight mono versions (4 Auracast + 4 phones only)'), findsOneWidget);
    expect(find.textContaining('Plays live, eight mono versions'), findsOneWidget);
    for (final (id, want) in [('INT', 'Auracast 1\nUSB 1'), ('KIDS', 'Auracast 4\nUSB 4'), ('P1', 'Phones only 1\nUSB 5')]) {
      expect(place(t, id), want);
    }
    final p = read.proposal!;
    expect(p.phones, isNotEmpty);
    expect(t.widget<TextField>(find.byKey(const Key('tracks-name-P1'))).controller!.text, p.phones.first.name!.name);
    // four ticked: a phone row cannot join Auracast; four phone-only versions: an Auracast one can still leave
    // (0.54.1, P25: one too many on the phones until another row is ticked)
    expect(t.widget<Checkbox>(find.byKey(const Key('tracks-aur-P1'))).onChanged, isNull);
    expect(p.phones, hasLength(4));
    expect(t.widget<Checkbox>(find.byKey(const Key('tracks-aur-EL'))).onChanged, isNotNull);
    await pick(t, 'P4', 'none (not used)');
    expect(place(t, 'P4'), 'not used');
    // the dub goes to the phones only: Auracast 2 is now the AD, the dub the first phone-only stream
    await t.tap(find.byKey(const Key('tracks-aur-EL')));
    await t.pumpAndSettle();
    expect(place(t, 'EL'), 'Phones only 1\nUSB 5');
    expect(place(t, 'AD'), 'Auracast 2\nUSB 2');
    expect(t.widget<Text>(find.byKey(const Key('tracks-version-EL'))).data, endsWith(' · phones only'));
    expect(t.widget<Text>(find.byKey(const Key('tracks-filled-4'))).data, 'Auracast 4 · USB 4: not used in this film (no row goes there): off between films; Inclusia keeps it on air in show mode.');
    // a phone row joins Auracast (three ticked now)
    await t.tap(find.byKey(const Key('tracks-aur-P1')));
    await t.pumpAndSettle();
    expect(place(t, 'P1'), 'Auracast 4\nUSB 4');
    expect(find.byKey(const Key('tracks-filled-4')), findsNothing);
    await t.tap(find.byKey(const Key('editor-save')));
    await t.pumpAndSettle();
    final e = ed.applied.single as EditItem;
    final rec = FilmTracksRecord.fromJson(e.changes['film_tracks'])!;
    expect(rec.live!.usbLayout, 'mono8');
    final aur = [for (final b in rec.broadcasts) if (b['auracast'] != false) b['name']];
    final phones = [for (final b in rec.broadcasts) if (b['auracast'] == false) (b['phone'], b['usb'], b['name'])];
    expect(aur, hasLength(4));
    expect(phones.first.$1, 1);
    expect('${phones.first.$2}', '[5]');
    expect(phones.first.$3, p.broadcasts[1].name!.name, reason: "the dub keeps its words on the phones");
    // eight mono places in the graph
    expect(rec.live!.graph, contains('amerge=inputs=8[ao]'));
    expect(rec.live!.graph, contains('channel_layout=BL['));
  });

  testWidgets('mono8: an Auracast row without its own version unticked: the others move up, each keeps its words', (t) async {
    final (_, ed) = await open8(t, await nine());
    await pick(t, 'EL', 'not used: off');
    expect(t.widget<Checkbox>(find.byKey(const Key('tracks-aur-EL'))).onChanged, isNotNull);
    await t.tap(find.byKey(const Key('tracks-aur-EL')));
    await t.pumpAndSettle();
    expect(place(t, 'EL'), 'not used');
    expect(place(t, 'AD'), 'Auracast 2\nUSB 2');
    final ad = t.widget<TextField>(find.byKey(const Key('tracks-name-AD'))).controller!.text;
    await t.tap(find.byKey(const Key('editor-save')));
    await t.pumpAndSettle();
    final rec = FilmTracksRecord.fromJson((ed.applied.single as EditItem).changes['film_tracks'])!;
    final second = rec.broadcasts.firstWhere((b) => b['slot'] == 'EL');
    expect((second['usb'] as List).single, 2);
    expect(second['name'], ad, reason: "position 2 carries the AD row's version and words");
    final fourth = rec.broadcasts.firstWhere((b) => b['slot'] == 'KIDS');
    expect(fourth['how'], 'filled from INT');
    expect(fourth['name'], 'Cinema EN 2', reason: 'rules 1.4: named after the original it carries');
  });

  testWidgets('mono8: two versions with the same name are refused before anything is written', (t) async {
    final (_, ed) = await open8(t, await nine());
    await t.enterText(find.byKey(const Key('tracks-name-P1')), 'Cinema EL');
    await t.enterText(find.byKey(const Key('tracks-name-EL')), 'Cinema EL');
    await t.tap(find.byKey(const Key('editor-save')));
    await t.pumpAndSettle();
    expect(ed.applied, isEmpty);
    expect(find.textContaining('Two versions have the same name (Cinema EL)'), findsWidgets);
    expect(find.textContaining('Rename one, or take one off.'), findsWidgets, reason: '0.54.1 (P25): how to fix it');
  });

  testWidgets('0.54.1 (P25): mono8: a version another row carries, picked on a row: the two rows change versions, no name twice', (t) async {
    final (_, ed) = await open8(t, await nine());
    int vOf(String id) {
      final w = t.widget<DropdownButtonFormField<int>>(
          find.byWidgetPredicate((w) => w is DropdownButtonFormField<int> && '${w.key}'.contains('tracks-live-$id-')));
      final k = (w.key! as ValueKey<String>).value;
      return int.parse(k.substring('tracks-live-$id-'.length));
    }

    final ad = vOf('AD'), p1 = vOf('P1');
    final p1Name = t.widget<TextField>(find.byKey(const Key('tracks-name-P1'))).controller!.text;
    // the AD row (Auracast 3) takes the first phone-only version
    final field = find.byWidgetPredicate((w) => w is DropdownButtonFormField<int> && '${w.key}'.contains('tracks-live-AD-'));
    await t.ensureVisible(field);
    await t.pumpAndSettle();
    await t.tap(field);
    await t.pumpAndSettle();
    await t.tap(find.byWidgetPredicate((w) => w is DropdownMenuItem<int> && w.value == p1).last);
    await t.pumpAndSettle();
    expect((vOf('AD'), vOf('P1')), (p1, ad), reason: 'the versions changed rows');
    expect(t.widget<TextField>(find.byKey(const Key('tracks-name-AD'))).controller!.text, p1Name);
    await t.tap(find.byKey(const Key('editor-save')));
    await t.pumpAndSettle();
    expect(find.textContaining('Two versions have the same name'), findsNothing);
    final rec = FilmTracksRecord.fromJson((ed.applied.single as EditItem).changes['film_tracks'])!;
    final names = [for (final b in rec.broadcasts) b['name']];
    expect(names.toSet(), hasLength(names.length));
  });

  // ---- 0.48.0 (P14, our item 15): Sound and languages ------------------------------------------------

  Future<(Harness, FakeEditor)> openOp(WidgetTester t, FilmTracksRead read,
      {LanguageChoice language = LanguageChoice.en, FestivalPlan plan = const FestivalPlan(), Size size = const Size(1920, 1080)}) async {
    final ed = FakeEditor(show8)..filmProposals['main.mkv'] = read;
    final ws = WorkspaceController(
        skins: testSkins, initial: WorkspaceState.initial().copyWith(active: NamedLayout.show, language: language, festivalPlan: plan));
    final h = await pumpScreen(t, withShow(idleState(), show8), editor: ed, language: language, size: size, workspace: ws);
    // ignore: unawaited_futures
    showFilmTracks(t.element(find.byType(Scaffold).first), 'main');
    await t.pumpAndSettle();
    return (h, ed);
  }

  Set<String> onHeadphones(WidgetTester t) => {
        for (final id in ['INT', 'EL', 'AD', 'KIDS', 'P1', 'P2', 'P3', 'P4'])
          if (t.widget<Switch>(find.byKey(Key('sound-aur-$id'))).value) id,
      };

  for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
    testWidgets('${prefix}Operator: one row per version with Headphones, Phones and Speaker; the summary and the limits', (t) async {
      await openOp(t, await nine(), language: lang);
      expect(find.byKey(const Key('sound-summary')), findsOneWidget);
      expect(find.byKey(const Key('tracks-name-INT')), findsNothing, reason: 'the names and codes are for the Technician');
      expect(onHeadphones(t), {'INT', 'EL', 'AD', 'KIDS'});
      expect(t.widget<Switch>(find.byKey(const Key('sound-aur-P1'))).onChanged, isNotNull, reason: 'both full: a switch swaps');
      expect(find.byKey(const Key('sound-limit-aur')), findsOneWidget);
      expect(t.widget<Switch>(find.byKey(const Key('sound-phones-INT'))).value, isTrue);
      if (lang == LanguageChoice.en) {
        expect(find.text('4 of 4 headphone slots used: switching another version on moves the last one to the phones.'), findsOneWidget);
        expect(find.descendant(of: find.byKey(const Key('sound-row-AD')), matching: find.text('Greek audio description')), findsOneWidget);
      }
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/p14_${prefix}sound_operator.png'));
    });
  }

  testWidgets('0.49.0 (item 15): Listen per version: the film in the source viewer with that track, playing; again: it stops', (t) async {
    final (h, _) = await openOp(t, await nine());
    await t.tap(find.byKey(const Key('sound-listen-AD')));
    await t.pumpAndSettle();
    final se = h.sourceEngine;
    expect(se.calls.where((c) => c.startsWith('open main')), hasLength(1), reason: 'the film opened in the viewer');
    expect(se.listened, hasLength(1));
    expect(se.listened.single, greaterThanOrEqualTo(1), reason: "mpv's aid, from 1");
    expect(se.state.soundOn, isTrue);
    expect(se.speeds.last, 1, reason: 'it plays');
    // another version: the same film, its track
    await t.tap(find.byKey(const Key('sound-listen-EL')));
    await t.pumpAndSettle();
    expect(se.calls.where((c) => c.startsWith('open main')), hasLength(1), reason: 'not opened again');
    expect(se.listened, hasLength(2));
    expect(se.listened[1], isNot(se.listened[0]));
    await t.tap(find.byKey(const Key('sound-listen-EL')));
    await t.pumpAndSettle();
    expect(se.speeds.last, 0, reason: 'again on the same row: it stops');
    expect(se.state.soundOn, isFalse);
  });

  testWidgets('Operator: phones full too: both limits in plain words; Confirm writes it', (t) async {
    final (_, ed) = await openOp(t, await nine());
    expect(find.text('Phones 4 of 4: the most this plan carries.'), findsOneWidget);
    await t.tap(find.byKey(const Key('editor-save')));
    await t.pumpAndSettle();
    final rec = FilmTracksRecord.fromJson((ed.applied.single as EditItem).changes['film_tracks'])!;
    expect([for (final b in rec.broadcasts) if (b['auracast'] != false) b], hasLength(4));
  });

  testWidgets("0.54.1 (P25, our report): phones full: a headphone version is switched off, another on; Confirm waits for it", (t) async {
    final (_, ed) = await openOp(t, await nine());
    expect(t.widget<Switch>(find.byKey(const Key('sound-aur-EL'))).onChanged, isNotNull);
    await t.tap(find.byKey(const Key('sound-aur-EL')));
    await t.pumpAndSettle();
    expect(onHeadphones(t), {'INT', 'AD', 'KIDS'});
    const over = 'Phones 5 of 4: switch another version on for the headphones, or set one to none, before Confirm.';
    expect(find.text(over), findsOneWidget);
    await t.tap(find.byKey(const Key('editor-save')));
    await t.pumpAndSettle();
    expect(ed.applied, isEmpty, reason: 'one too many on the phones');
    // another version on: three on the headphones, so no swap
    await t.tap(find.byKey(const Key('sound-aur-P1')));
    await t.pumpAndSettle();
    expect(onHeadphones(t), {'INT', 'AD', 'KIDS', 'P1'});
    expect(find.byKey(const Key('sound-swapped')), findsNothing);
    expect(t.widget<Text>(find.byKey(const Key('sound-limit-phones'))).data, 'Phones 4 of 4: the most this plan carries.');
    await t.tap(find.byKey(const Key('editor-save')));
    await t.pumpAndSettle();
    expect(find.textContaining('Two versions have the same name'), findsNothing);
    final rec = FilmTracksRecord.fromJson((ed.applied.single as EditItem).changes['film_tracks'])!;
    expect([for (final b in rec.broadcasts) if (b['auracast'] != false) b], hasLength(4));
    final names = [for (final b in rec.broadcasts) b['name']];
    expect(names.toSet(), hasLength(names.length));
  });

  testWidgets('the festival plan: a new film follows it; a change is marked; Use the festival plan applies it again', (t) async {
    const plan = FestivalPlan(headphones: [PlanLanguage('ell', role: 'ad'), PlanLanguage('fra'), PlanLanguage('deu')]);
    await openOp(t, await nine(), plan: plan);
    final first = onHeadphones(t);
    expect(first, hasLength(4));
    expect(first, containsAll(['INT', 'AD']), reason: 'the original stays on position 1; then the plan: Greek AD, French, German');
    expect(first, isNot(contains('EL')));
    expect(t.widget<Text>(find.descendant(of: find.byKey(const Key('sound-plan-state')), matching: find.byType(Text))).data, 'as the festival plan');
    // both full: a phone version switched on swaps with the last headphone version
    await t.tap(find.byKey(const Key('sound-aur-EL')));
    await t.pumpAndSettle();
    expect(onHeadphones(t), contains('EL'));
    expect(onHeadphones(t), hasLength(4));
    expect(find.byKey(const Key('sound-swapped')), findsOneWidget);
    expect(find.text('changed from the festival plan'), findsOneWidget);
    await t.tap(find.byKey(const Key('sound-use-plan')));
    await t.pumpAndSettle();
    expect(onHeadphones(t), first);
    expect(find.text('as the festival plan'), findsOneWidget);
  });

  testWidgets('Technician: the patch grid over the table; the names count their bytes (32 and 40)', (t) async {
    await open8(t, await nine());
    expect(find.byKey(const Key('patch-row-INT')), findsOneWidget);
    expect(find.byKey(const Key('patch-INT-A1')), findsOneWidget);
    await t.enterText(find.byKey(const Key('tracks-name-P1')), 'Ελληνικά');
    await t.pump();
    expect(find.text('16/32 bytes'), findsOneWidget, reason: 'a Greek letter takes two bytes');
    expect(find.textContaining('/40 bytes'), findsWidgets);
    // with room on the phones, a click on an Auracast cell takes a version off the headphones
    await pick(t, 'P4', 'none (not used)');
    await t.ensureVisible(find.byKey(const Key('patch-EL-A2')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('patch-EL-A2')));
    await t.pumpAndSettle();
    expect(place(t, 'EL'), 'Phones only 1\nUSB 5');
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/p14_sound_patch.png'));
  });

  testWidgets('the USB layout is chosen in the dialog (8-channel card) and saved in the show file', (t) async {
    final eight = show.copyWith(audio: const AudioConfig(channels: 8));
    final ed = FakeEditor(eight)..filmProposals['main.mkv'] = await three();
    await pumpScreen(t, level: UserLevel.technician, withShow(idleState(), eight), editor: ed, size: const Size(1600, 1000));
    // ignore: unawaited_futures
    showFilmTracks(t.element(find.byType(Scaffold).first), 'main');
    await t.pumpAndSettle();
    expect(find.text('Four stereo pairs (4 versions)'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('tracks-layout-pairs')));
    await t.pumpAndSettle();
    await t.tap(find.text('Eight mono versions (4 Auracast + 4 phones only)').last);
    await t.pumpAndSettle();
    expect(ed.applied.whereType<EditSettings>().single.changes, {'usb_layout': 'mono8'});
    expect(ed.show.extra['usb_layout'], 'mono8');
  });

  // The guide's pictures (section 19): the dialog of a film played live, measured, in both languages.
  // ---- 0.29.0 (P11u): two or more sure versions play live by themselves; the downmix of 5.1 versions -------

  /// c1_commercial (like our film: PT-BR 5.1 dub, English 5.1 original) on the 8-channel card.
  Future<FilmTracksRead> c1() async {
    final fix = _fix('c1_commercial.mkv.json');
    final res = await Recogniser(_rules).recognise('c1.mkv', ProbeInfo.fromFfprobe(fix['ffprobe']! as Map<String, Object?>), sidecars: false);
    return FilmTracksRead(buildProposal(r'D:\shows\main.mkv', res, _rules, channels: 8), _rules);
  }

  /// The demo show on the 8-channel card, its main feature with the record [rec] (none: never read).
  Show showWith(Map<String, Object?>? rec) => show.copyWith(audio: const AudioConfig(channels: 8), items: [
        for (final it in show.items)
          it.id == 'main'
              ? ShowItem(id: 'main', title: it.title, film: it.film, endAction: it.endAction, extra: {'film_tracks': ?rec})
              : it,
      ]);

  Future<(Harness, FakeEditor)> openIn(WidgetTester t, Show s, FilmTracksRead read, {LanguageChoice language = LanguageChoice.system}) async {
    final ed = FakeEditor(s)..filmProposals['main.mkv'] = read;
    final h = await pumpScreen(t, level: UserLevel.technician, withShow(idleState(), s), editor: ed, language: language);
    // ignore: unawaited_futures
    showFilmTracks(t.element(find.byType(Scaffold).first), 'main');
    await t.pumpAndSettle();
    return (h, ed);
  }

  Future<void> downmix(WidgetTester t, String slot, String text) async {
    final field = find.byWidgetPredicate((w) => w is DropdownButtonFormField<String> && '${w.key}'.contains('tracks-downmix-$slot-'));
    await t.ensureVisible(field);
    await t.pumpAndSettle();
    await t.tap(field);
    await t.pumpAndSettle();
    await t.tap(find.text(text).last);
    await t.pumpAndSettle();
  }

  testWidgets("our film read again: an older record of one track (never picked) opens live; the downmix per 5.1 version", (t) async {
    // his record of 0.28.0: confirmed, one track, no play_by
    final old = {'confirmed': true, 'read_by': 'ffprobe', 'master': false, 'size': null, 'broadcasts': const [], 'play': 'track'};
    final read = await c1();
    final dubRow = read.proposal!.broadcasts[1].slot;
    expect(read.proposal!.broadcasts[1].role, 'dub');
    final (_, ed) = await openIn(t, showWith(old), read);
    expect(t.widget<ToggleRow<SoundWay>>(find.byKey(const Key('tracks-way'))).selected, {SoundWay.live});
    expect(find.byKey(const Key('tracks-way-auto')), findsNothing, reason: 'the player did not choose it: the dialog proposes it');
    // each 5.1 version: Standard by default; the KIDS row (the original again) has no choice of its own
    final dm = t.widget<DropdownButtonFormField<String>>(
        find.byWidgetPredicate((w) => w is DropdownButtonFormField<String> && '${w.key}'.contains('tracks-downmix-INT-')));
    expect(dm.initialValue, 'standard');
    expect(find.byWidgetPredicate((w) => w is DropdownButtonFormField<String> && '${w.key}'.contains('tracks-downmix-KIDS-')), findsNothing);
    await downmix(t, dubRow, 'Dialogue boost (centre +3 dB, the rest -3 dB)');
    await t.tap(find.byKey(const Key('editor-save')));
    await t.pumpAndSettle();
    final rec = FilmTracksRecord.fromJson((ed.applied.single as EditItem).changes['film_tracks'])!;
    expect((rec.play, rec.playsLive, rec.playBy, rec.confirmed), (SoundWay.live, true, null, true));
    expect(rec.downmixByTrack.values.toList()..sort(), ['dialogue', 'standard']);
    expect(rec.live!.graph, contains(downmixPan(6, 'dialogue')));
  });

  testWidgets('one track picked by hand is kept (play_by operator); a film with two sure versions added: live by itself, the note says so',
      (t) async {
    final (_, ed) = await openIn(t, showWith(null), await c1());
    await t.tap(find.text('One track on the first broadcast'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('editor-save')));
    await t.pumpAndSettle();
    final rec = FilmTracksRecord.fromJson((ed.applied.single as EditItem).changes['film_tracks'])!;
    expect((rec.play, rec.playBy, rec.playChosen), (SoundWay.track, 'operator', true));
  });

  testWidgets('a film added with two sure versions: the record plays live (play_by auto), the dialog opens with the note', (t) async {
    final s = showWith(null);
    final ed = FakeEditor(s)
      ..picks = [r'D:\shows\new.mkv']
      ..filmProposals['new.mkv'] = await c1();
    await pumpScreen(t, level: UserLevel.technician, withShow(idleState(), s), editor: ed, layout: NamedLayout.setup, size: const Size(1920, 1080));
    // ignore: unawaited_futures
    addFilms(t.element(find.byType(Scaffold).first), [r'D:\shows\new.mkv'], at: 0);
    await t.pumpAndSettle();
    final e = ed.applied[1] as EditItem;
    final rec = FilmTracksRecord.fromJson(e.changes['film_tracks'])!;
    expect((rec.confirmed, rec.play, rec.playBy, rec.liveAuto), (false, SoundWay.live, 'auto', true));
    expect(rec.broadcasts.where((b) => b['downmix'] == 'standard'), hasLength(4));
  });

  group('goldens', () {
    final desktop = TargetPlatformVariant.only(TargetPlatform.windows);
    // P11u: our kind of film (two 5.1 versions), the dub with the dialogue boost
    for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
      testWidgets('$prefix two 5.1 versions with their downmix at 1440 x 900', (t) async {
        final read = await c1();
        final dubRow = read.proposal!.broadcasts[1].slot;
        await openIn(t, showWith(null), read, language: lang);
        await downmix(t, dubRow, lang == LanguageChoice.el ? 'Ενίσχυση διαλόγων (κέντρο +3 dB, τα υπόλοιπα −3 dB)' : 'Dialogue boost (centre +3 dB, the rest -3 dB)');
        await t.ensureVisible(find.byKey(const Key('tracks-way')));
        await t.pumpAndSettle();
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/${prefix}film_tracks_downmix_1440.png'));
      }, tags: ['golden'], variant: desktop);
    }
    for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
      testWidgets('$prefix the live mapping of an unprepared film at 1440 x 900', (t) async {
        final (_, ed) = await open(t, await three(), language: lang, size: const Size(1440, 900));
        ed.loudnessLog = (((_fix('v1_three.mkv.json')['plans']! as Map)['mono8_fill']! as Map)['loudness_log']) as String;
        await t.tap(find.byKey(const Key('tracks-measure')));
        await t.pumpAndSettle();
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/${prefix}film_tracks_live_1440.png'));
      }, tags: ['golden'], variant: desktop);
      // P11q (section 20): eight mono versions, the dub moved to the phones only
      testWidgets('$prefix eight mono versions at 1600 x 1000', (t) async {
        await open8(t, await nine(), language: lang);
        await pick(t, 'P4', lang == LanguageChoice.el ? 'καμία (δεν χρησιμοποιείται)' : 'none (not used)');
        await t.ensureVisible(find.byKey(const Key('tracks-aur-KIDS')));
        await t.tap(find.byKey(const Key('tracks-aur-KIDS')));
        await t.pumpAndSettle();
        // the picture shows the dialog from its top
        await t.ensureVisible(find.byKey(const ValueKey('tracks-layout-mono8')));
        await t.pumpAndSettle();
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/${prefix}film_tracks_mono8_1600.png'));
      }, tags: ['golden'], variant: desktop);
    }
  });
}

