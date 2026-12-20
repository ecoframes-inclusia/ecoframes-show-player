// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.56.2 (F02, our card of 2026-11-18; walkthrough findings F02 and F04): Sound and languages read a confirmed
/// record's Auracast places that hold no version of their own (`filled from INT`: the operator switched their version off)
/// as Headphones ON and Phones ON, counted them in the summary, and named them in the "same name" check. Our steps
/// on For the Hills and the Harbours (German original, Greek audio description, Greek dub, German clear dialogue):
/// only the German original stays on (the dub and the clear dialogue first off the headphones, then off the phones; the
/// audio description off the phones at once), Confirm, reopen, Confirm again. The places read back open with Headphones
/// and Phones off, keep "not used (off)", are not counted, and the second Confirm writes the same record and names. For
/// the Operator's switches and the Technician's patch grid, on the 16-channel card's hall16 and the 8-channel card (mono8).
/// What such a film sends to Inclusia between films: its empty places switched off outside show mode (0.52.1).
library;

import 'dart:convert';
import 'dart:io';

import 'package:ecoframes_show_player/src/features/editor/edit_commands.dart';
import 'package:ecoframes_show_player/src/features/editor/film_tracks_dialog.dart';
import 'package:ecoframes_show_player/src/l10n/tracks_strings.dart';
import 'package:ecoframes_show_player/src/l10n/tracks_strings_el.dart';
import 'package:ecoframes_show_player/src/ui/buttons.dart' show SkinButton;
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

const _fixtures = 'packages/player_core/test/fixtures/tracks';
final _rules = TrackRules.load('$_fixtures/rules.json');

/// Hills's four tracks in their order: German original, Greek audio description, Greek dub, German clear dialogue.
const _tracks = [
  ('deu', 'Original version', {'original': 1, 'default': 1}),
  ('ell', 'Audio description', {'visual_impaired': 1}),
  ('ell', 'Greek dub', {'dub': 1}),
  ('deu', 'Clear dialogue', {'hearing_impaired': 1}),
];

Future<FilmTracksRead> _rough(String layout, int channels, {bool repo = false, String hall = 'ell', List<(String, String, Map<String, int>)> tracks = _tracks}) async {
  final probe = {
    'format': {'format_name': 'matroska,webm', 'duration': '60.000000'},
    'streams': [
      {'index': 0, 'codec_name': 'h264', 'codec_type': 'video', 'width': 1920, 'height': 1080, 'r_frame_rate': '25/1', 'tags': <String, Object?>{}},
      for (final (i, (lang, title, disp)) in tracks.indexed)
        {
          'index': i + 1,
          'codec_name': 'flac',
          'codec_type': 'audio',
          'channels': 2,
          'channel_layout': 'stereo',
          'sample_rate': '48000',
          'tags': {'language': lang, 'title': title},
          'disposition': {'default': 0, 'original': 0, 'dub': 0, 'visual_impaired': 0, 'hearing_impaired': 0, ...disp},
        },
    ],
  };
  final rules = repo ? _repoRules : _rules;
  final res = await Recogniser(rules).recognise('rough.mkv', ProbeInfo.fromFfprobe(probe), sidecars: false);
  return FilmTracksRead(buildProposal(r'D:\shows\main.mkv', res, rules, channels: channels, layout: layout, hall: hall), rules);
}

/// 0.56.5 (D17): the repo's naming rules (today's names: DE - ORIG, DE - ORIG 2 for the Original's copies), as our.
final _repoRules = TrackRules.load('../tools/media/tracks_rules.json');

/// 0.56.5 (step A's leftover): a film with two versions (German original, Greek dub), never confirmed.
Future<FilmTracksRead> _two() async {
  final probe = {
    'format': {'format_name': 'matroska,webm', 'duration': '60.000000'},
    'streams': [
      {'index': 0, 'codec_name': 'h264', 'codec_type': 'video', 'width': 1920, 'height': 1080, 'r_frame_rate': '25/1', 'tags': <String, Object?>{}},
      for (final (i, (lang, title, disp)) in [_tracks[0], _tracks[2]].indexed)
        {
          'index': i + 1,
          'codec_name': 'flac',
          'codec_type': 'audio',
          'channels': 2,
          'channel_layout': 'stereo',
          'sample_rate': '48000',
          'tags': {'language': lang, 'title': title},
          'disposition': {'default': 0, 'original': 0, 'dub': 0, 'visual_impaired': 0, 'hearing_impaired': 0, ...disp},
        },
    ],
  };
  final res = await Recogniser(_rules).recognise('two.mkv', ProbeInfo.fromFfprobe(probe), sidecars: false);
  return FilmTracksRead(buildProposal(r'D:\shows\main.mkv', res, _rules, channels: 16, layout: 'hall16', hall: 'ell'), _rules);
}

void main() {
  // ---- 0.56.5 (step A's leftover): a film opened before it is confirmed: its missing places off and not counted ----------
  testWidgets('a two-version film never confirmed: the two missing places "not used (off)", off, not counted; Confirm works', (t) async {
    final show = demoShow.copyWith(
        baseDir: r'D:\shows',
        audio: AudioConfig(output: demoShow.audio.output, device: demoShow.audio.device, channels: 16),
        extra: {...demoShow.extra, 'hall_line_out': {'pair': 'shared'}, 'hall_language': 'ell'});
    final ed = FakeEditor(show)..filmProposals['main.mkv'] = await _two();
    await pumpScreen(t, withShow(idleState(), show), editor: ed, language: LanguageChoice.en, size: const Size(1920, 1400));
    // ignore: unawaited_futures
    showFilmTracks(t.element(find.byType(Scaffold).first), 'main');
    await t.pumpAndSettle();
    final ids = [
      for (final e in find.byWidgetPredicate((w) => w is SizedBox && '${w.key}'.contains("'sound-row-")).evaluate())
        (e.widget.key! as ValueKey<String>).value.substring('sound-row-'.length),
    ];
    final unused = [for (final id in ids) if (t.widget<Text>(find.byKey(Key('sound-name-$id'))).data == 'not used (off)') id];
    expect(unused, hasLength(2), reason: 'four Auracast places, two versions');
    for (final id in unused) {
      expect(t.widget<Switch>(find.byKey(Key('sound-aur-$id'))).value, isFalse, reason: '$id off (was on before 0.56.5)');
      expect(t.widget<Switch>(find.byKey(Key('sound-phones-$id'))).value, isFalse);
    }
    expect(t.widget<Text>(find.byKey(const Key('sound-summary'))).data, contains('2 to headphones (2 of 4 slots used); 2 to phones'));
    final f = find.byKey(const Key('editor-save'));
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('editor-problems')), findsNothing);
    final rec = FilmTracksRecord.fromJson((ed.applied.single as EditItem).changes['film_tracks'])!;
    expect([for (final b in rec.broadcasts) if (b['how'] == 'filled from INT') b], hasLength(2), reason: 'the plan fills them as before');
  });

  // ---- 0.56.2 (F04, "the same fix as F02"): our case at 15:52-15:56: German original and Greek audio description
  // confirmed, reopened, changed again: "Two versions have the same name (DE - ORIG 2)" blocked Confirm, for the copies
  // of the original on the empty places (read back as switched on) that we never chose
  // 0.56.5 (D17, F04b, the re-check of 2026-11-18 21:09): the same with the film loaded (playing): the name check skips
  // the empty places there too
  for (final (layout, channels, loaded) in [('hall16', 16, false), ('mono8', 8, false), ('hall16', 16, true), ('mono8', 8, true)]) {
    testWidgets('F04 $layout${loaded ? ', the film loaded (D17)' : ''}: original + audio description confirmed, reopened, the Greek dub on the headphones: Confirm, no name warning',
        (t) async {
      final show = demoShow.copyWith(
          baseDir: r'D:\shows',
          audio: AudioConfig(output: demoShow.audio.output, device: demoShow.audio.device, channels: channels),
          extra: {
            ...demoShow.extra,
            if (layout == 'hall16') 'hall_line_out': {'pair': 'shared'},
            if (layout == 'mono8') usbLayoutKey: 'mono8',
            // (D17: our show: German in the hall, today's names, so the Original's copies are DE - ORIG 2)
            'hall_language': loaded ? 'deu' : 'ell',
          });
      final ed = FakeEditor(show)
        ..filmProposals['main.mkv'] = await _rough(layout, channels, repo: loaded, hall: loaded ? 'deu' : 'ell');
      await pumpScreen(t, withShow(loaded ? playingState() : idleState(), show), editor: ed, language: LanguageChoice.en, size: const Size(1920, 1400));
      Future<void> open() async {
        // ignore: unawaited_futures
        showFilmTracks(t.element(find.byType(Scaffold).first), 'main');
        await t.pumpAndSettle();
      }

      Future<void> tap(String key) async {
        final f = find.byKey(Key(key));
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      List<String> ids() => [
            for (final e in find.byWidgetPredicate((w) => w is SizedBox && '${w.key}'.contains("'sound-row-")).evaluate())
              (e.widget.key! as ValueKey<String>).value.substring('sound-row-'.length),
          ];
      String row(String name) => ids().firstWhere((id) => t.widget<Text>(find.byKey(Key('sound-name-$id'))).data == name);
      bool aur(String id) => t.widget<Switch>(find.byKey(Key('sound-aur-$id'))).value;

      // the German original and the Greek audio description on the headphones; the dub and the clear dialogue off
      await open();
      for (final name in ['Greek', 'German clear dialogue']) {
        if (aur(row(name))) await tap('sound-aur-${row(name)}');
        await tap('sound-phones-${row(name)}');
      }
      // (D17: with German in the hall the proposal puts the German original on a second place too: off, as we had)
      final kept = <String>{};
      for (final id in ids()) {
        if (aur(id) && !kept.add(t.widget<Text>(find.byKey(Key('sound-name-$id'))).data!)) await tap('sound-aur-$id');
      }
      expect([for (final id in ids()) if (aur(id)) t.widget<Text>(find.byKey(Key('sound-name-$id'))).data], ['German original', 'Greek audio description']);
      await tap('editor-save');
      expect(ed.applied, hasLength(1));
      // reopen: the two empty places off
      await open();
      expect([for (final id in ids()) if (aur(id)) t.widget<Text>(find.byKey(Key('sound-name-$id'))).data], ['German original', 'Greek audio description'],
          reason: 'the empty places read back off (were on: four on the headphones)');
      // our way on: "4 of 4 headphone slots used: turn one off first" (0.56.1 read the copies back as on): a
      // "not used (off)" place off, then the Greek dub on the headphones; 0.56.2 has the places off already
      for (final id in ids()) {
        if (aur(id) && t.widget<Text>(find.byKey(Key('sound-name-$id'))).data == 'not used (off)') {
          await tap('sound-aur-$id');
          break;
        }
      }
      await tap('sound-aur-${row('Greek')}');
      expect(aur(row('Greek')), isTrue);
      await tap('editor-save');
      // (0.56.1 refused here: "Not possible: Invalid value" with this film's names, our "Two versions have the same
      // name (DE - ORIG 2)" with his)
      expect(find.byKey(const Key('editor-problems')), findsNothing);
      expect(find.textContaining('Two versions have the same name'), findsNothing);
      expect(ed.applied, hasLength(2), reason: 'Confirm went through');
      final rec = FilmTracksRecord.fromJson((ed.applied.last as EditItem).changes['film_tracks'])!;
      final names = [for (final b in rec.broadcasts) if (b['how'] != 'filled from INT') b['name']];
      expect(names.toSet(), hasLength(names.length), reason: 'every version its own name: $names');
      if (loaded) {
        // our case: the Original's copies on the empty places carry the Original's numbered name
        expect([for (final b in rec.broadcasts) if (b['how'] == 'filled from INT') b['name']], isNotEmpty);
        // (the copies as our record has them: DE - ORIG 2, DE - ORIG 3)
        expect([for (final b in rec.broadcasts) if (b['how'] == 'filled from INT') b['name']], everyElement(startsWith('DE - ORIG ')));
      }
    });
  }

  // ---- 0.56.2 (F03, the player's small part): Confirm while this film is loaded says what applies now and what waits ------
  for (final el in [false, true]) {
    testWidgets('${el ? 'Greek' : 'English'}: this film loaded: the dialog and the Confirm message say every change waits for the next film',
        (t) async {
      final show = demoShow.copyWith(
          baseDir: r'D:\shows',
          audio: AudioConfig(output: demoShow.audio.output, device: demoShow.audio.device, channels: 16),
          extra: {...demoShow.extra, 'hall_line_out': {'pair': 'shared'}, 'hall_language': 'ell'});
      final ed = FakeEditor(show)..filmProposals['main.mkv'] = await _rough('hall16', 16);
      final h = await pumpScreen(t, withShow(playingState(), show),
          editor: ed, language: el ? LanguageChoice.el : LanguageChoice.en, size: const Size(1920, 1400));
      expect(h.playback.state.item?.id, 'main', reason: 'the film of the dialog is loaded');
      final tk = el ? const TracksTextEl() : const TracksText();
      // ignore: unawaited_futures
      showFilmTracks(t.element(find.byType(Scaffold).first), 'main');
      await t.pumpAndSettle();
      expect(t.widget<Text>(find.byKey(const Key('tracks-when-applies'))).data, tk.whenApplies(hallNow: false));
      expect(tk.whenApplies(hallNow: false), el ? contains('επόμενη ταινία') : contains('change at the next film'));
      final f = find.byKey(const Key('editor-save'));
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
      expect(ed.applied, hasLength(1), reason: 'Confirm saves while the film plays');
      expect(h.playback.message, tk.confirmedLoaded('The River Remembers', hallNow: false));
      // the hall's words when the hub takes the line out live (0.57.0)
      expect(tk.whenApplies(hallNow: true), el ? contains('αλλάζει τώρα') : contains('the hall (Speaker, Mono/Stereo) changes now'));
    });
  }

  testWidgets('no film loaded: no note, the plain Confirm message', (t) async {
    final show = demoShow.copyWith(
        baseDir: r'D:\shows',
        audio: AudioConfig(output: demoShow.audio.output, device: demoShow.audio.device, channels: 16),
        extra: {...demoShow.extra, 'hall_line_out': {'pair': 'shared'}, 'hall_language': 'ell'});
    final ed = FakeEditor(show)..filmProposals['main.mkv'] = await _rough('hall16', 16);
    final h = await pumpScreen(t, withShow(idleState(), show), editor: ed, language: LanguageChoice.en, size: const Size(1920, 1400));
    // ignore: unawaited_futures
    showFilmTracks(t.element(find.byType(Scaffold).first), 'main');
    await t.pumpAndSettle();
    expect(find.byKey(const Key('tracks-when-applies')), findsNothing);
    final f = find.byKey(const Key('editor-save'));
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
    expect(h.playback.message, const TracksText().confirmed('The River Remembers'));
    expect(find.byKey(const Key('tracks-apply-now')), findsNothing, reason: 'Apply now only for the film on the projector');
  });

  // ---- 0.57.0 (C, our 11-20 request): Apply now for the film that plays ----------------------------------------
  Future<(FakeEditor, Harness)> openLoaded(WidgetTester t, {Show? on, bool soundChanged = false}) async {
    final show = on ??
        demoShow.copyWith(
            baseDir: r'D:\shows',
            audio: AudioConfig(output: demoShow.audio.output, device: demoShow.audio.device, channels: 16),
            extra: {...demoShow.extra, 'hall_line_out': {'pair': 'shared'}, 'hall_language': 'ell'});
    final ed = FakeEditor(show)..filmProposals['main.mkv'] = await _rough('hall16', 16);
    final h = await pumpScreen(t, withShow(playingState(), show, soundChanged: soundChanged),
        editor: ed, language: LanguageChoice.en, size: const Size(1920, 1400));
    // ignore: unawaited_futures
    showFilmTracks(t.element(find.byType(Scaffold).first), 'main');
    await t.pumpAndSettle();
    return (ed, h);
  }

  SkinButton applyNow(WidgetTester t) => t.widget<SkinButton>(find.byKey(const Key('tracks-apply-now')));

  testWidgets('0.57.0 Apply now: asks first (Keep playing is the default), then Confirm and the film again at its place',
      (t) async {
    const tk = TracksText();
    final (ed, h) = await openLoaded(t);
    expect(applyNow(t).onPressed, isNotNull, reason: 'a film never confirmed: something to apply');
    expect(applyNow(t).tooltip, tk.applyNowTip);
    await t.tap(find.byKey(const Key('tracks-apply-now')));
    await t.pumpAndSettle();
    expect(find.text(tk.applyNowTitle), findsOneWidget);
    expect(find.textContaining('lose sound for about 2-3 s'), findsOneWidget);
    // Enter keeps playing (D3's rule for every question that stops the film)
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(find.text(tk.applyNowTitle), findsNothing);
    expect(ed.applied, isEmpty);
    expect(ed.soundAppliedNow, 0);
    await t.tap(find.byKey(const Key('tracks-apply-now')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('ask-yes')));
    await t.pumpAndSettle();
    expect(ed.applied, hasLength(1), reason: 'what the dialog shows is confirmed first');
    expect(ed.soundAppliedNow, 1);
    expect(h.playback.message, tk.applyNowDone('The River Remembers'));
    expect(find.byKey(const Key('tracks-apply-now')), findsNothing, reason: 'the dialog closed');
  });

  testWidgets('0.57.0 Apply now: off when nothing changed; on when the film plays with an older choice, or a field is typed',
      (t) async {
    const tk = TracksText();
    // a confirmed film first
    final (ed0, _) = await openLoaded(t);
    final f = find.byKey(const Key('editor-save'));
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
    final confirmed = ed0.show;
    // nothing changed: off, the tooltip says why
    var (ed, _) = await openLoaded(t, on: confirmed);
    expect(applyNow(t).onPressed, isNull);
    expect(applyNow(t).tooltip, tk.applyNowNothing);
    // a version's phones switched here: on
    final phones = find.byWidgetPredicate((w) => w is Switch && '${w.key}'.contains('sound-phones-')).first;
    await t.ensureVisible(phones);
    await t.pumpAndSettle();
    await t.tap(phones);
    await t.pumpAndSettle();
    expect(applyNow(t).onPressed, isNotNull);
    await t.tap(find.text('Cancel').last);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('tracks-apply-now')), findsNothing);
    // confirmed, but the film plays with an older choice: on, and Apply now does not save again
    (ed, _) = await openLoaded(t, on: confirmed, soundChanged: true);
    expect(applyNow(t).onPressed, isNotNull);
    await t.tap(find.byKey(const Key('tracks-apply-now')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('ask-yes')));
    await t.pumpAndSettle();
    expect(ed.applied, isEmpty);
    expect(ed.soundAppliedNow, 1);
  });

  testWidgets('0.57.0 Apply now refused (the engine): the reason in the status line', (t) async {
    final (ed, h) = await openLoaded(t, soundChanged: true);
    ed.applyNowRefusal = 'No film is loaded.';
    await t.tap(find.byKey(const Key('tracks-apply-now')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('ask-yes')));
    await t.pumpAndSettle();
    expect(h.playback.message, 'No film is loaded.');
  });

  testWidgets('0.57.0 Apply now in Greek', (t) async {
    const tk = TracksTextEl();
    expect(tk.applyNow, 'Εφαρμογή τώρα');
    expect(tk.applyNowBody('Naza', '0:41:12'), contains('2-3 δευτερόλεπτα'));
    expect(tk.applyNowNothing, isNot(const TracksText().applyNowNothing));
  });

  for (final (layout, channels) in [('hall16', 16), ('mono8', 8)]) {
    for (final level in [UserLevel.operator, UserLevel.technician]) {
      final tech = level == UserLevel.technician;
      testWidgets('$layout, ${level.name}: one version on, Confirm, reopen: the empty places off, not counted; Confirm again: the same record',
          (t) async {
        final show = demoShow.copyWith(
            baseDir: r'D:\shows',
            audio: AudioConfig(output: demoShow.audio.output, device: demoShow.audio.device, channels: channels),
            extra: {
              ...demoShow.extra,
              if (layout == 'hall16') 'hall_line_out': {'pair': 'shared'},
              if (layout == 'mono8') usbLayoutKey: 'mono8',
              'hall_language': 'ell',
            });
        final ed = FakeEditor(show)..filmProposals['main.mkv'] = await _rough(layout, channels);
        await pumpScreen(t, withShow(idleState(), show), editor: ed, language: LanguageChoice.en, size: const Size(1920, 1400), level: level);

        Future<void> open() async {
          // ignore: unawaited_futures
          showFilmTracks(t.element(find.byType(Scaffold).first), 'main');
          await t.pumpAndSettle();
        }

        Future<void> tap(Finder f) async {
          await t.ensureVisible(f);
          await t.pumpAndSettle();
          await t.tap(f);
          await t.pumpAndSettle();
        }

        Future<Map<String, Object?>> save() async {
          final before = ed.applied.length;
          await tap(find.byKey(const Key('editor-save')));
          expect(find.textContaining('Two versions have the same name'), findsNothing);
          expect(ed.applied, hasLength(before + 1), reason: 'Confirm saved');
          return (ed.applied.last as EditItem).changes['film_tracks']! as Map<String, Object?>;
        }

        // The rows: the Operator's sound rows, the Technician's patch rows; each row's version (the track's index, -1 none).
        List<String> ids() {
          final key = tech ? "'patch-row-" : "'sound-row-";
          return [
            for (final e in find.byWidgetPredicate((w) => (w is Row || w is SizedBox) && '${w.key}'.contains(key)).evaluate())
              (e.widget.key! as ValueKey<String>).value.substring(key.length - 1),
          ];
        }

        int versionOf(String id) {
          if (!tech) {
            final name = t.widget<Text>(find.byKey(Key('sound-name-$id'))).data!;
            return switch (name) {
              'German original' => 0,
              'Greek audio description' => 1,
              'Greek' => 2,
              'German clear dialogue' => 3,
              _ => -1,
            };
          }
          final f = find.byWidgetPredicate((w) => '${w.key}'.startsWith("[<'tracks-live-$id-"));
          final k = (t.widget(f).key! as ValueKey<String>).value;
          return int.parse(k.substring('tracks-live-$id-'.length));
        }

        String rowFor(int v) => ids().firstWhere((id) => versionOf(id) == v);
        bool on(String key) => find.descendant(of: find.byKey(Key(key)), matching: find.byIcon(Icons.check_rounded)).evaluate().isNotEmpty;
        bool headphones(String id) => tech ? [for (var s = 1; s <= 4; s++) on('patch-$id-A$s')].any((x) => x) : t.widget<Switch>(find.byKey(Key('sound-aur-$id'))).value;
        bool phones(String id) => tech ? on('patch-$id-wifi') : t.widget<Switch>(find.byKey(Key('sound-phones-$id'))).value;
        Future<void> headphonesOff(String id) async {
          if (tech) {
            final s = [for (var s = 1; s <= 4; s++) if (on('patch-$id-A$s')) s].single;
            await tap(find.byKey(Key('patch-$id-A$s')));
          } else {
            await tap(find.byKey(Key('sound-aur-$id')));
          }
        }

        Future<void> phonesOff(String id) => tap(find.byKey(Key(tech ? 'patch-$id-wifi' : 'sound-phones-$id')));

        // ---- our steps: only the German original stays on --------------------------------------------------------
        await open();
        expect(headphones(rowFor(0)), isTrue, reason: 'the German original on the headphones');
        // the audio description on the headphones (as on Hills), the dub and the clear dialogue to the phones only
        if (!headphones(rowFor(1))) {
          if (tech) {
            await tap(find.byKey(Key('patch-${rowFor(1)}-A${[for (var s = 1; s <= 4; s++) if (!ids().any((id) => on('patch-$id-A$s'))) s].first}')));
          } else {
            await tap(find.byKey(Key('sound-aur-${rowFor(1)}')));
          }
          expect(headphones(rowFor(1)), isTrue);
        }
        for (final v in [2, 3]) {
          if (headphones(rowFor(v))) await headphonesOff(rowFor(v));
          expect((headphones(rowFor(v)), phones(rowFor(v))), (false, true), reason: 'version $v: phones only');
          await phonesOff(rowFor(v));
        }
        await phonesOff(rowFor(1));
        for (final v in [1, 2, 3]) {
          expect((headphones(rowFor(v)), phones(rowFor(v))), (false, false), reason: 'version $v off');
        }
        final first = await save();
        final rec1 = FilmTracksRecord.fromJson(first)!;
        bool filled(Map<String, Object?> b) => b['how'] == 'filled from INT';
        expect([for (final b in rec1.broadcasts) if (b['auracast'] != false && !filled(b) && b['silent'] != true) b['language']], ['deu'],
            reason: 'one version of its own on Auracast');
        expect([for (final b in rec1.broadcasts) if (filled(b)) b], hasLength(3), reason: 'the three other Auracast places carry the original');
        expect(rec1.notSent, hasLength(3));

        // ---- reopen ---------------------------------------------------------------------------------------------------------
        await open();
        final unused = [for (final id in ids()) if (versionOf(id) < 0 && !id.startsWith('P')) id];
        expect(unused, hasLength(2), reason: "the Auracast places the AD's row does not take: two (our 02b screenshot)");
        for (final id in unused) {
          expect((headphones(id), phones(id)), (false, false), reason: '$id: read back off (was ON, ON)');
          if (tech) {
            expect(t.widget<Text>(find.descendant(of: find.byKey(Key('patch-row-$id')), matching: find.byType(Text)).first).data, endsWith('not used: off (no own version)'));
          } else {
            expect(t.widget<Text>(find.byKey(Key('sound-name-$id'))).data, 'not used (off)', reason: 'the label as before');
            expect(t.widget<Switch>(find.byKey(Key('sound-aur-$id'))).onChanged, isNull, reason: 'a place without a version never goes on the headphones');
            expect(find.byKey(Key('sound-why-$id')), findsNothing, reason: 'no Sound choice on a place without a version');
          }
        }
        if (!tech) {
          expect(t.widget<Text>(find.byKey(const Key('sound-summary'))).data, contains('1 to headphones (1 of 4 slots used); 1 to phones'),
              reason: 'the empty places are not counted (was "3 to headphones (3 of 4 slots used); 3 to phones")');
        }
        for (final v in [1, 2, 3]) {
          expect((headphones(rowFor(v)), phones(rowFor(v))), (false, false), reason: 'version $v still off');
        }
        expect(headphones(rowFor(0)), isTrue);

        // ---- Confirm again: the same record, the same names -------------------------------------------------------------
        final second = await save();
        final rec2 = FilmTracksRecord.fromJson(second)!;
        expect(jsonEncode(rec2.broadcasts), jsonEncode(rec1.broadcasts), reason: 'the places, versions and names unchanged');
        expect(jsonEncode(rec2.notSent), jsonEncode(rec1.notSent));
        expect(jsonEncode(second['live']), jsonEncode(first['live']));

        // ---- what the film sends to Inclusia between films: its empty places switched off outside show mode (0.52.1) ------
        final item = ed.show.items.firstWhere((it) => it.id == 'main');
        final names = filmNamesOf(item, show: ed.show);
        expect(names.ready, isTrue, reason: '${names.why?.en}');
        final aur = [for (final s in names.slots) if (s.auracast) s];
        expect([for (final s in aur) if (!s.emptyPlace) s.lang], ['deu'], reason: 'one real version on Auracast');
        expect([for (final s in aur) if (s.emptyPlace) s], isNotEmpty, reason: 'the empty places are switched off between films (nameTargets)');
      });
    }
  }

  // ---- 0.56.5 (D17, F04b): our own record of Hills (the walkthrough copy, 21:10): the German original in
  // stereo on USB 1+2, the Greek AD, the Original's copies DE - ORIG 2 and DE - ORIG 3 on the empty places, the dub and
  // the clear dialogue not sent; Sound and languages opened with the film loaded (and not), Confirm with no change
  for (final loaded in [true, false]) {
    testWidgets("D17: our record of Hills, ${loaded ? 'the film loaded' : 'no film loaded'}: Confirm with no change, no name warning",
        (t) async {
      final rec = jsonDecode(File('test/assets/d17_rough_record.json').readAsStringSync()) as Map<String, Object?>;
      final show = demoShow.copyWith(
          baseDir: r'D:\shows',
          audio: AudioConfig(output: demoShow.audio.output, device: demoShow.audio.device, channels: 16),
          items: [
            for (final it in demoShow.items)
              it.id == 'main' ? ShowItem(id: 'main', title: it.title, film: it.film, endAction: it.endAction, extra: {'film_tracks': rec}) : it,
          ],
          extra: {
            ...demoShow.extra,
            'hall_line_out': {'pair': 'shared'},
            'hall_language': 'deu',
            'names': {'venue': 'EcoFrames', 'festival_language': 'ell'},
          });
      // the film's four tracks in its own order (record streams 0..3): German original, Greek dub, Greek AD, German clear
      const order = [
        ('deu', 'Original version', {'original': 1, 'default': 1}),
        ('ell', 'Greek dub', {'dub': 1}),
        ('ell', 'Audio description', {'visual_impaired': 1}),
        ('deu', 'Clear dialogue', {'hearing_impaired': 1}),
      ];
      final ed = FakeEditor(show)..filmProposals['main.mkv'] = await _rough('hall16', 16, repo: true, hall: 'deu', tracks: order);
      await pumpScreen(t, withShow(loaded ? playingState() : idleState(), show), editor: ed, language: LanguageChoice.en, size: const Size(1920, 1400));
      // ignore: unawaited_futures
      showFilmTracks(t.element(find.byType(Scaffold).first), 'main');
      await t.pumpAndSettle();
      final f = find.byKey(const Key('editor-save'));
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
      expect(find.textContaining('Two versions have the same name'), findsNothing);
      expect(ed.applied, hasLength(1), reason: 'Confirm went through');
    });
  }
}
