// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.51.0 (P17, ADR-0036 points 1, 6 and 7): the Sound column of Sound and languages (the Operator's rows): Auto / Mono
/// / Stereo per version (toggles in a wide window, a chip menu at 1366 px), each row's result and why, the consequences
/// in plain words, the summary of stereo versions, USB channels and the encoder's room, the record Confirm writes, and
/// no change while this film is loaded. media's v2_nine film (nine stereo versions) on the 16-channel card (mono16).
library;

import 'dart:convert';
import 'dart:io';

import 'package:ecoframes_show_player/src/features/editor/edit_commands.dart';
import 'package:ecoframes_show_player/src/features/editor/film_tracks_dialog.dart';
import 'package:ecoframes_show_player/src/l10n/strings.dart';
import 'package:ecoframes_show_player/src/l10n/strings_el.dart';
import 'package:ecoframes_show_player/src/ui/buttons.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'kit_fixtures.dart';
import 'support.dart';

const _fixtures = 'packages/player_core/test/fixtures/tracks';

final _rules = TrackRules.load('$_fixtures/rules.json');

Map<String, Object?> _fix(String name) => jsonDecode(File('$_fixtures/$name').readAsStringSync()) as Map<String, Object?>;

/// v2_nine (nine stereo versions: original, dub, AD, kids, clear dialogue, easy, French, German, commentary) read for
/// the 16-channel card: four on Auracast, five to the phones only.
Future<FilmTracksRead> _nine() async {
  final fix = _fix('v2_nine.mkv.json');
  final res = await Recogniser(_rules).recognise('v2_nine.mkv', ProbeInfo.fromFfprobe(fix['ffprobe']! as Map<String, Object?>), sidecars: false);
  return FilmTracksRead(buildProposal(r'D:\shows\main.mkv', res, _rules, channels: 16), _rules);
}

/// Inclusia with [stereo] in its info (null: an older hub without the field).
KitView _kit({Map<String, Object?>? stereo}) => KitView(
      configured: true,
      url: kitOnline.url,
      online: true,
      updated: kitOnline.updated,
      state: 'on_air',
      onAir: true,
      card: 'Inclusia Hub 16ch',
      usbState: 'streaming',
      usbChannels: 16,
      broadcasts: kitOnline.broadcasts,
      hub: HubStatus.fromJson(demoStatusJson(), {...demoInfoJson(), 'stereo': ?stereo}),
    );

const _monoText = 'This firmware sends every version in mono.';

void main() {
  final show16 =
      demoShow.copyWith(baseDir: r'D:\shows', audio: AudioConfig(output: demoShow.audio.output, device: demoShow.audio.device, channels: 16));

  Future<FakeEditor> open(WidgetTester t,
      {KitView? kit,
      PlayerState? state,
      Size size = const Size(1920, 1080),
      LanguageChoice language = LanguageChoice.en,
      UserLevel level = UserLevel.operator,
      Future<void> Function()? readInfo,
      void Function(Harness h)? harness}) async {
    final ed = FakeEditor(show16)..filmProposals['main.mkv'] = await _nine();
    final h = await pumpScreen(t, withShow(state ?? idleState(), show16),
        editor: ed, kit: kit ?? _kit(), size: size, language: language, level: level, kitReadInfo: readInfo);
    harness?.call(h);
    // ignore: unawaited_futures
    showFilmTracks(t.element(find.byType(Scaffold).first), 'main');
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    return ed;
  }

  const rows = ['INT', 'EL', 'AD', 'KIDS', 'P1', 'P2', 'P3', 'P4', 'P5', 'P6', 'P7', 'P8', 'P9', 'P10', 'P11', 'P12'];

  /// The rows with a version (each says its Sound result).
  List<String> withWhy(WidgetTester t) => [for (final id in rows) if (find.byKey(Key('sound-why-$id')).evaluate().isNotEmpty) id];
  String why(WidgetTester t, String id) => t.widget<Text>(find.byKey(Key('sound-why-$id'))).data!;
  String summary(WidgetTester t) => t.widget<Text>(find.byKey(const Key('sound-stereo-summary'))).data!;

  /// The phone-only row of the clear dialogue / hard of hearing version: Mono by its kind.
  String hohRow(WidgetTester t) {
    final mono = [for (final id in withWhy(t)) if (why(t, id) == 'Mono') id];
    expect(mono, hasLength(1), reason: 'only the clear dialogue starts Mono');
    expect(mono.single, startsWith('P'), reason: 'v2_nine on mono16: the clear dialogue goes to the phones only');
    return mono.single;
  }

  Future<void> chooseToggle(WidgetTester t, String id, SoundSwitch v) async {
    final b = find.descendant(of: find.byKey(Key('sound-switch-$id')), matching: find.byKey(ValueKey('toggle-$v')));
    await t.ensureVisible(b);
    await t.tap(b);
    await t.pumpAndSettle();
  }

  testWidgets('the Sound column: Auto by default, Mono for the clear dialogue (its kind); a chip menu at 1366 px', (t) async {
    await open(t, size: const Size(1366, 768), kit: _kit(stereo: {'phone_streams': 8, 'broadcasts': 0, 'text': 'Stereo: 8 phone streams'}));
    expect(find.text('Sound'), findsWidgets, reason: "the column's heading");
    final hoh = hohRow(t);
    // the chip shows the choice (the menu at 1366: a button, not the toggles)
    expect(t.widget<SkinButton>(find.byKey(const Key('sound-switch-INT'))).label, 'Auto');
    expect(t.widget<SkinButton>(find.byKey(Key('sound-switch-$hoh'))).label, 'Mono');
    expect(why(t, 'INT'), 'Auto: mono (on Auracast; stereo works on phone-only versions)');
    for (final id in withWhy(t).where((id) => id.startsWith('P') && id != hoh)) {
      expect(why(t, id), 'Auto: stereo', reason: '$id: a stereo track with room');
    }
    // the menu: Stereo for the clear dialogue
    await t.ensureVisible(find.byKey(Key('sound-switch-$hoh')));
    await t.tap(find.byKey(Key('sound-switch-$hoh')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(ValueKey('sound-choice-$hoh-stereo')).last);
    await t.pumpAndSettle();
    expect(t.widget<SkinButton>(find.byKey(Key('sound-switch-$hoh'))).label, 'Stereo');
    expect(why(t, hoh), 'Stereo (chosen)');
    expect(t.widget<Text>(find.byKey(Key('sound-note-$hoh-0'))).data, 'HOH in stereo: many hearing aids take only mono standard quality');
    expect(t.takeException(), isNull);
  });

  testWidgets('Stereo on a phone-only row: it goes in stereo and the summary counts it, live; Confirm writes the pair', (t) async {
    final ed = await open(t, kit: _kit(stereo: {'phone_streams': 8, 'broadcasts': 0, 'text': 'Stereo: 8 phone streams'}));
    final hoh = hohRow(t);
    final phones = withWhy(t).where((id) => id.startsWith('P')).length;
    final before = phones - 1;
    // 0.51.1: the USB channels limit before the encoder's 8 here, and the summary says so
    expect(summary(t), '$before in stereo, USB channels ${4 + phones + before} of 16: room for ${12 - phones - before} more stereo phone streams');
    await chooseToggle(t, hoh, SoundSwitch.stereo);
    expect(why(t, hoh), 'Stereo (chosen)');
    expect(find.byKey(Key('sound-note-$hoh-0')), findsOneWidget);
    expect(summary(t), '$phones in stereo, USB channels ${4 + 2 * phones} of 16: room for ${12 - 2 * phones} more stereo phone streams');
    // an Auracast row set to Stereo without the hub's stereo broadcasts: mono, said why in plain words (never blocked)
    await chooseToggle(t, 'AD', SoundSwitch.stereo);
    expect(why(t, 'AD'), allOf(startsWith('Mono on Auracast: '), contains('untick Auracast to send it in stereo to phones')));
    await chooseToggle(t, 'AD', SoundSwitch.auto);
    await t.ensureVisible(find.byKey(const Key('editor-save')));
    await t.tap(find.byKey(const Key('editor-save')));
    await t.pumpAndSettle();
    final rec = FilmTracksRecord.fromJson((ed.applied.single as EditItem).changes['film_tracks'])!;
    final stereo = [for (final b in rec.broadcasts) if (b['stereo'] == true) b];
    expect(stereo, hasLength(phones));
    for (final b in stereo) {
      final usb = [for (final c in b['usb']! as List) c as int];
      expect(usb, hasLength(2), reason: '${b['slot']}: a pair');
      expect(usb.first.isOdd && usb[1] == usb.first + 1, isTrue, reason: '${b['slot']}: on an odd channel and the next one');
      expect(b['auracast'], isFalse);
    }
    // the operator's choices are kept (the rows left on their kind's value write none)
    final chosen = [for (final b in rec.broadcasts) if (b['sound'] != null) b];
    expect(chosen, hasLength(2), reason: 'the clear dialogue (Stereo) and AD (Auto, changed back)');
    expect(chosen.where((b) => b['sound'] == 'stereo').single['stereo'], isTrue);
    expect(rec.live!.graph, contains('channelsplit=channel_layout=stereo'));
    expect(rec.live!.graph, endsWith('amerge=inputs=16[ao]'));
  });

  testWidgets("Technician: the patch grid's USB places follow the Sound plan (a stereo version holds its pair)", (t) async {
    await open(t, level: UserLevel.technician, kit: _kit(stereo: {'phone_streams': 8, 'broadcasts': 0, 'text': 'Stereo: 8 phone streams'}));
    String usbOf(String id) =>
        t.widget<Text>(find.descendant(of: find.byKey(Key('patch-row-$id')), matching: find.byType(Text)).first).data!.split('  ').first;
    final ids = [for (final id in rows) if (find.byKey(Key('patch-row-$id')).evaluate().isNotEmpty) id];
    expect(usbOf('INT'), 'USB 1', reason: 'Auracast: mono unless chosen');
    final pairs = [for (final id in ids) if (usbOf(id).contains('+')) usbOf(id)];
    expect(pairs, isNotEmpty);
    expect(pairs.first, 'USB 5+6', reason: 'the stereo phone versions come first after the four Auracast places');
    for (final u in pairs) {
      final a = u.substring(4).split('+').map(int.parse).toList();
      expect(a.first.isOdd && a[1] == a.first + 1, isTrue, reason: u);
    }
    expect(t.takeException(), isNull);
  });

  testWidgets("no stereo room: every row says mono in the hub's words; nothing in stereo is written", (t) async {
    final ed = await open(t, kit: _kit(stereo: {'phone_streams': 0, 'broadcasts': 0, 'text': _monoText}));
    final hoh = hohRow(t);
    final ids = withWhy(t);
    for (final id in ids.where((id) => id != hoh)) {
      expect(why(t, id), 'Auto: mono ($_monoText)', reason: id);
    }
    expect(summary(t), 'Every version in mono: $_monoText (USB channels ${ids.length} of 16)');
    // Stereo chosen: still mono, with the hub's words
    await chooseToggle(t, hoh, SoundSwitch.stereo);
    expect(why(t, hoh), 'Mono: $_monoText');
    await t.ensureVisible(find.byKey(const Key('editor-save')));
    await t.tap(find.byKey(const Key('editor-save')));
    await t.pumpAndSettle();
    final rec = FilmTracksRecord.fromJson((ed.applied.single as EditItem).changes['film_tracks'])!;
    expect(rec.broadcasts.where((b) => b['stereo'] == true), isEmpty);
    expect(rec.broadcasts.where((b) => b['sound'] == 'stereo'), hasLength(1), reason: "the operator's choice is kept for a hub with room");
    expect(rec.live!.graph, isNot(contains('channelsplit')));
  });

  testWidgets("0.51.1: the hub's room is read when the dialog opens and before it saves; a new room shows while it is open", (t) async {
    var reads = 0;
    late Harness h;
    await open(t, kit: _kit(stereo: {'phone_streams': 0, 'broadcasts': 0, 'text': _monoText}), readInfo: () async => reads++, harness: (x) => h = x);
    expect(reads, 1, reason: 'on opening');
    expect(why(t, 'INT'), 'Auto: mono ($_monoText)');
    // the encoder card adopted while the dialog is open: the rows follow without a touch
    h.kitViews.add(_kit(stereo: {'phone_streams': 8, 'broadcasts': 0, 'text': 'Stereo: 8 phone streams'}));
    await t.pumpAndSettle();
    expect(why(t, 'INT'), 'Auto: mono (on Auracast; stereo works on phone-only versions)');
    await t.ensureVisible(find.byKey(const Key('editor-save')));
    await t.tap(find.byKey(const Key('editor-save')));
    await t.pumpAndSettle();
    expect(reads, 2, reason: 'before the plan is saved');
  });

  testWidgets('0.51.1 in Greek: an Auracast row, and the USB channels as the limit', (t) async {
    await open(t, kit: _kit(stereo: {'phone_streams': 8, 'broadcasts': 0, 'text': 'Stereo: 8'}), language: LanguageChoice.el);
    expect(why(t, 'INT'), 'Αυτόματο: μονοφωνικό (στο Auracast· το στερεοφωνικό δουλεύει στις εκδοχές μόνο για κινητά)');
    expect(summary(t), contains('από 16: χώρος για ακόμη 3 στερεοφωνικές ροές κινητών'));
    await chooseToggle(t, 'AD', SoundSwitch.stereo);
    expect(why(t, 'AD'), startsWith('Μονοφωνικό στο Auracast: '));
    expect(t.takeException(), isNull);
  });

  test('0.51.1: the other new words, in both languages', () {
    const el = AppStringsEl();
    const en = AppStrings();
    expect(en.us.stereoSentMono(['Cinema EL']), 'Cinema EL: planned in stereo, sent in mono now (both sides mixed)');
    expect(el.us.stereoSentMono(['Cinema EL']), contains('στέλνονται τώρα μονοφωνικά'));
    expect(el.msg(const Msg('sound.summary', '', {'stereo': 6, 'usb': 16, 'places': 16, 'room': 0, 'limit': 'usb'})), '6 σε στερεοφωνικό, κανάλια USB 16 από 16: όλα σε χρήση, δεν χωρά άλλο στερεοφωνικό');
    expect(el.msg(const Msg('sound.summary', '', {'stereo': 1, 'usb': 9, 'places': 16, 'room': 7, 'limit': 'encoder'})), contains('· ο κωδικοποιητής: χώρος για ακόμη 7'));
    expect(el.msg(const Msg('check.stereo.title', '', {'title': 'Film'})), contains('Film'));
    expect(el.msg(const Msg('check.stereo.mono', '', {'names': 'Cinema EL', 'room': 0})), contains('κάθε εκδοχή μονοφωνικά'));
    expect(el.msg(const Msg('check.stereo.mono', '', {'names': 'Cinema EL', 'room': 2})), contains('έως 2 στερεοφωνικά'));
    expect(el.msg(const Msg('check.stereo.fix', '')), contains('κάρτα κωδικοποίησης'));
    final refused = el.msg(const Msg('names.not_applied', '', {
      'title': 'Film',
      'why': {'code': 'text', 'en': 'within 10 s.', 'args': <String, Object?>{}},
      'kept': ['Cinema EL'],
    }));
    expect(refused, isNot(contains('..')));
  });

  testWidgets('an older hub (no info.stereo): every version mono; in Greek', (t) async {
    await open(t, kit: _kit(), language: LanguageChoice.el);
    expect(find.text('Ήχος'), findsWidgets);
    expect(why(t, 'INT'), 'Αυτόματο: μονοφωνικό (αυτό το Inclusia στέλνει κάθε εκδοχή μονοφωνικά)');
    expect(summary(t), startsWith('Κάθε εκδοχή μονοφωνικά'));
  });

  testWidgets('this film loaded: the Sound switches cannot change (chosen before it starts, never during it)', (t) async {
    await open(t, state: playingState(), size: const Size(1366, 768), kit: _kit(stereo: {'phone_streams': 8, 'broadcasts': 0}));
    expect(find.byKey(const Key('sound-locked')), findsOneWidget);
    expect(t.widget<Text>(find.byKey(const Key('sound-locked'))).data, 'Not while a film is loaded: switch after it.');
    for (final id in withWhy(t)) {
      expect(t.widget<SkinButton>(find.byKey(Key('sound-switch-$id'))).onPressed, isNull, reason: id);
    }
  });

  testWidgets('another film loaded: this one can still change', (t) async {
    final playingOther = withShow(playingState(), show16);
    // (playingState plays item 1, "main"; a state on another item: the opening film)
    final other = PlayerState(
        engine: playingOther.engine, show: show16, showPath: playingOther.showPath, output: Output.film, itemIndex: 0, selected: 0, duration: 600, lead: playingOther.lead);
    await open(t, state: other, size: const Size(1366, 768), kit: _kit(stereo: {'phone_streams': 8, 'broadcasts': 0}));
    expect(find.byKey(const Key('sound-locked')), findsNothing);
    expect(t.widget<SkinButton>(find.byKey(const Key('sound-switch-INT'))).onPressed, isNotNull);
  });
}
