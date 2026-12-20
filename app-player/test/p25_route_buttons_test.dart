// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.54.1 (P25, our report of 2026-11-12 ~01:45: "in film channel confirmation under inspector i cant deselect
/// auracast or streaming or dac buttons and select others ... i get a warning for duplicated name"). ep02's film as the
/// dialog reads it: fifteen stereo versions on the 16-channel card's hall16 layout (4 Auracast places, 11 phone-only
/// places; the proposal puts 4 on Auracast and 7 on the phones). A headphone version is switched off and another on,
/// Confirm writes it with no name warning (with the phones full too: film_tracks_test's mono8 case);
/// two versions that really share a name still warn, and say how to fix it.
library;

import 'package:ecoframes_show_player/src/features/editor/edit_commands.dart';
import 'package:ecoframes_show_player/src/features/editor/film_tracks_dialog.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

const _fixtures = 'packages/player_core/test/fixtures/tracks';
final _rules = TrackRules.load('$_fixtures/rules.json');

/// ep02's languages in its order (02-p4-16ch-e1.mkv): the Greek original, the Greek AD, then thirteen dubs.
const _langs = ['ell', 'ell', 'eng', 'fra', 'ita', 'spa', 'por', 'deu', 'tur', 'jpn', 'ara', 'zho', 'hin', 'rus', 'kor'];

Map<String, Object?> _audio(int i, String lang) => {
      'index': i + 1,
      'codec_name': 'flac',
      'codec_type': 'audio',
      'channels': 2,
      'channel_layout': 'stereo',
      'sample_rate': '48000',
      'tags': {
        'language': lang,
        'title': i == 0 ? 'Original version' : (i == 1 ? 'Audio description' : 'Dubbed ($lang)'),
      },
      'disposition': {'default': i == 0 ? 1 : 0, 'original': i == 0 ? 1 : 0, 'dub': i > 1 ? 1 : 0, 'visual_impaired': i == 1 ? 1 : 0},
    };

Future<FilmTracksRead> _ep02() async {
  final probe = {
    'format': {'format_name': 'matroska,webm', 'duration': '60.000000'},
    'streams': [
      {'index': 0, 'codec_name': 'h264', 'codec_type': 'video', 'width': 1920, 'height': 1080, 'r_frame_rate': '25/1', 'tags': <String, Object?>{}},
      for (final (i, l) in _langs.indexed) _audio(i, l),
    ],
  };
  final res = await Recogniser(_rules).recognise('ep02.mkv', ProbeInfo.fromFfprobe(probe), sidecars: false);
  return FilmTracksRead(buildProposal(r'D:\shows\main.mkv', res, _rules, channels: 16, layout: 'hall16', hall: 'ell'), _rules);
}

void main() {
  final show16 = demoShow.copyWith(
      baseDir: r'D:\shows',
      audio: AudioConfig(output: demoShow.audio.output, device: demoShow.audio.device, channels: 16),
      extra: {...demoShow.extra, 'hall_line_out': {'pair': 'shared'}});

  Future<FakeEditor> open(WidgetTester t, {UserLevel? level}) async {
    final ed = FakeEditor(show16)..filmProposals['main.mkv'] = await _ep02();
    await pumpScreen(t, withShow(idleState(), show16),
        editor: ed, language: LanguageChoice.en, size: const Size(1920, 1400), level: level ?? UserLevel.operator);
    // ignore: unawaited_futures
    showFilmTracks(t.element(find.byType(Scaffold).first), 'main');
    await t.pumpAndSettle();
    return ed;
  }

  List<String> rows(WidgetTester t) => [
        for (final e in find.byWidgetPredicate((w) => w is SizedBox && '${w.key}'.contains("'sound-row-")).evaluate())
          (e.widget.key! as ValueKey<String>).value.substring('sound-row-'.length),
      ];
  String nameOf(WidgetTester t, String id) => t.widget<Text>(find.byKey(Key('sound-name-$id'))).data!;
  bool aur(WidgetTester t, String id) => t.widget<Switch>(find.byKey(Key('sound-aur-$id'))).value;
  String rowOf(WidgetTester t, String words) => rows(t).firstWhere((id) => nameOf(t, id).contains(words));

  Future<void> tapSwitch(WidgetTester t, String id) async {
    final f = find.byKey(Key('sound-aur-$id'));
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<void> save(WidgetTester t) async {
    final f = find.byKey(const Key('editor-save'));
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  testWidgets("ep02's fifteen versions: English off the headphones, Italian on; Confirm writes it with no name warning", (t) async {
    final ed = await open(t);
    final all = rows(t);
    expect(all, hasLength(15), reason: '4 Auracast rows + 11 phone rows (the proposal fills 7 of them)');
    final en = rowOf(t, 'English'), it = rowOf(t, 'Italian');
    expect((aur(t, en), aur(t, it)), (true, false), reason: "the plan: English on Auracast, Italian on the phones (ep02's record)");
    expect(all.where((id) => aur(t, id)), hasLength(4));
    expect(t.widget<Text>(find.byKey(const Key('sound-limit-aur'))).data, '4 of 4 headphone slots used: turn one off first.');
    // the headphones full: English can leave, Italian take its place (the phones full too: film_tracks_test's mono8 case)
    await tapSwitch(t, en);
    expect(aur(t, en), isFalse);
    expect(find.byKey(const Key('sound-limit-aur')), findsNothing);
    await tapSwitch(t, it);
    expect(aur(t, it), isTrue);
    expect(find.byKey(const Key('sound-swapped')), findsNothing, reason: 'three on the headphones: Italian takes the free place, nothing swapped');
    await save(t);
    expect(find.textContaining('Two versions have the same name'), findsNothing);
    final rec = FilmTracksRecord.fromJson((ed.applied.single as EditItem).changes['film_tracks'])!;
    final names = [for (final b in rec.broadcasts) b['name']];
    expect(names.toSet(), hasLength(names.length), reason: 'every version its own name');
    String langOf(Map<String, Object?> b) => '${b['language']}';
    expect([for (final b in rec.broadcasts) if (b['auracast'] != false && b['silent'] != true) langOf(b)], contains('ita'));
    expect([for (final b in rec.broadcasts) if (b['auracast'] == false) langOf(b)], contains('eng'));
  });

  testWidgets("Technician's patch grid: English's Auracast cell off with the phones full, Italian's on; the speaker cell moves", (t) async {
    final ed = await open(t, level: UserLevel.technician);
    final ids = [
      for (final e in find.byWidgetPredicate((w) => w is Row && '${w.key}'.contains("'patch-row-")).evaluate())
        (e.widget.key! as ValueKey<String>).value.substring('patch-row-'.length),
    ];
    expect(ids, hasLength(15));
    String line(String id) => t.widget<Text>(find.descendant(of: find.byKey(Key('patch-row-$id')), matching: find.byType(Text)).first).data!;
    final en = ids.firstWhere((id) => line(id).contains('English'));
    final it = ids.firstWhere((id) => line(id).contains('Italian'));
    bool on(String key) => find.descendant(of: find.byKey(Key(key)), matching: find.byIcon(Icons.check_rounded)).evaluate().isNotEmpty;
    final enSlot = [for (var s = 1; s <= 4; s++) if (on('patch-$en-A$s')) s].single;
    Future<void> tap(String key) async {
      await t.ensureVisible(find.byKey(Key(key)));
      await t.pumpAndSettle();
      await t.tap(find.byKey(Key(key)));
      await t.pumpAndSettle();
    }

    await tap('patch-$en-A$enSlot');
    expect([for (var s = 1; s <= 4; s++) on('patch-$en-A$s')], everyElement(isFalse), reason: 'English off the headphones');
    await tap('patch-$it-A1');
    expect([for (var s = 1; s <= 4; s++) if (on('patch-$it-A$s')) s], hasLength(1), reason: 'Italian on the headphones');
    // the speaker: 0.56.6 (our report of 2026-11-19), per version: English goes to the first row (position 1, what
    // the hall plays), and the first row's cell shows it (0.56.5 moved the hall's language to English's row while the
    // hall kept playing the first row)
    expect(on('patch-$en-speaker'), isFalse);
    await tap('patch-$en-speaker');
    expect(line(ids.first), contains('English'));
    expect([for (final id in ids) if (on('patch-$id-speaker')) id], [ids.first]);
    await save(t);
    expect(find.textContaining('Two versions have the same name'), findsNothing);
    expect(ed.applied, isNotEmpty);
  });

  // ---- (5d) our card of 2026-11-12: "allow phones off" ----------------------------------------------------------

  bool phones(WidgetTester t, String id) => t.widget<Switch>(find.byKey(Key('sound-phones-$id'))).value;
  Future<void> tapPhones(WidgetTester t, String id) async {
    final f = find.byKey(Key('sound-phones-$id'));
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  bool real(Map<String, Object?> b) => b['how'] != 'filled from INT' && b['silent'] != true && b['stream'] != null;

  testWidgets('(5d) English (on the headphones) off the phones: it leaves both; one version fewer sent (10 of 11 proposed), no name warning', (t) async {
    final ed = await open(t);
    final en = rowOf(t, 'English');
    expect((aur(t, en), phones(t, en)), (true, true));
    expect(t.widget<Switch>(find.byKey(Key('sound-phones-$en'))).onChanged, isNotNull);
    await tapPhones(t, en);
    expect((aur(t, en), phones(t, en)), (false, false), reason: 'an Auracast version cannot stay on the headphones without its phone stream');
    expect(find.byKey(const Key('sound-not-sent')), findsOneWidget);
    expect(t.widget<Text>(find.byKey(const Key('sound-not-sent'))).data, '1 not sent to the phones: fewer phone streams, less Wi-Fi airtime for the others.');
    await save(t);
    expect(find.textContaining('Two versions have the same name'), findsNothing);
    final rec = FilmTracksRecord.fromJson((ed.applied.single as EditItem).changes['film_tracks'])!;
    expect([for (final b in rec.broadcasts) if (real(b)) b], hasLength(10), reason: 'three on Auracast and the seven phone-only versions the proposal placed');
    expect([for (final b in rec.notSent) (b['language'], b['phone'])], [('eng', null)]);
    final phoneNs = [for (final b in rec.broadcasts) if (b['auracast'] == false) b['phone']];
    expect(phoneNs, [for (var n = 1; n <= 7; n++) n], reason: 'the phone-only streams keep their numbers');
  });

  testWidgets('(5d) Italian (phones only) off: its place stays empty, the others keep their numbers; on again', (t) async {
    final ed = await open(t);
    final it = rowOf(t, 'Italian');
    expect((aur(t, it), phones(t, it)), (false, true));
    await tapPhones(t, it);
    expect(phones(t, it), isFalse);
    await save(t);
    final rec = FilmTracksRecord.fromJson((ed.applied.last as EditItem).changes['film_tracks'])!;
    final gap = (rec.notSent.single['phone']! as num).toInt();
    final phoneNs = [for (final b in rec.broadcasts) if (b['auracast'] == false) b['phone']];
    expect(phoneNs, [for (var n = 1; n <= 7; n++) if (n != gap) n], reason: 'no renumbering: [phone.$gap] is switched off, the others stay');
    expect(rec.notSent.single['language'], 'ita');
  });

  testWidgets('(5d) the last version on the headphones cannot come off the phones; the switch says why', (t) async {
    await open(t);
    final on = [for (final id in rows(t)) if (aur(t, id)) id];
    for (final id in on.skip(1)) {
      await tapPhones(t, id);
    }
    final last = on.first;
    expect(aur(t, last), isTrue);
    expect(t.widget<Switch>(find.byKey(Key('sound-phones-$last'))).onChanged, isNull);
    expect(find.byTooltip('The last version on the headphones stays on: Inclusia needs one broadcast.'), findsOneWidget);
  });

  testWidgets('two versions that really go out under one name still warn, with how to fix it', (t) async {
    final ed = await open(t, level: UserLevel.technician);
    final names = find.byWidgetPredicate((w) => w is TextField && '${w.key}'.contains("'tracks-name-"));
    final keys = [for (final e in names.evaluate()) (e.widget.key! as ValueKey<String>).value];
    await t.enterText(find.byKey(Key(keys[2])), 'Cinema SAME');
    await t.enterText(find.byKey(Key(keys[6])), 'Cinema SAME');
    await save(t);
    expect(ed.applied, isEmpty);
    expect(find.textContaining('Two versions have the same name (Cinema SAME)'), findsWidgets);
    expect(find.textContaining('Rename one, or take one off.'), findsWidgets);
    // 0.56.5 (F04): the message names the two rows (what the audience hears)
    final words = t.widget<Text>(find.descendant(of: find.byKey(const Key('editor-problems')), matching: find.byType(Text))).data!;
    expect(words, matches(RegExp(r'Cinema SAME\): .+ and .+\. Inclusia needs')), reason: words);
  });
}
