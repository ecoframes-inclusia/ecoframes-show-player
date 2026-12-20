// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// DCPs on the screen (0.37.0, P12d; ADR-0027 point 4): a dropped DCP folder becomes a DCP item (read by dcp.py, one
/// step of Ctrl+Z) with its line and poster in the playlist; Convert DCP… shows what is in it and how long a
/// conversion takes here, converts with its progress and puts the copy and its subtitles in the item; an encrypted
/// DCP is refused in plain words and never plays; a film on the projector keeps Convert off; the item's menu;
/// every word in Greek; goldens EN/EL. dcp.py is a stand-in (packages/player_core/test/fixtures/dcp/fake_dcp.py,
/// the real tool's answers), run as a real process.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ecoframes_show_player/src/features/dcp/dcp_controller.dart';
import 'package:ecoframes_show_player/src/features/dcp/dcp_window.dart';
import 'package:ecoframes_show_player/src/features/editor/edit_commands.dart' show PickKind;
import 'package:ecoframes_show_player/src/features/editor/editor_actions.dart';
import 'package:ecoframes_show_player/src/l10n/dcp_strings.dart';
import 'package:ecoframes_show_player/src/l10n/dcp_strings_el.dart';
import 'package:ecoframes_show_player/src/ui/buttons.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart' show LanguageChoice;
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

const _fake = 'packages/player_core/test/fixtures/dcp/fake_dcp.py';
final _python = Platform.environment['AURACAST_PY'] ?? (Platform.isWindows ? 'python' : 'python3');

Set<String> _members(String source, String className) {
  final start = source.indexOf('class $className ');
  final body = source.substring(start);
  final end = body.indexOf('\n}\n');
  final re = RegExp(r'^  (?! |static|final|const|//|@)[A-Za-z_<>?,() ]+?\s(?:get\s+)?([a-zA-Z]\w*)\s*(?:\(|=>|\{)', multiLine: true);
  return {for (final m in re.allMatches(body.substring(0, end))) m[1]!};
}

Map<String, Object?> _info() =>
    jsonDecode(File('packages/player_core/test/fixtures/dcp/info_interop_estimate.json').readAsStringSync()) as Map<String, Object?>;

Future<void> _settle(WidgetTester t) => t.pumpAndSettle();

/// Real time for the script, the screen pumped between.
Future<void> _realTime(WidgetTester t, bool Function() done, {int rounds = 200}) async {
  for (var i = 0; i < rounds && !done(); i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pump(const Duration(milliseconds: 50));
  }
  // (no settle: a progress bar may be running)
  await t.pump();
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('dcp_window_test'));
  tearDown(() => dir.deleteSync(recursive: true));
  String at(String n) => '${dir.path}${Platform.pathSeparator}$n';

  String dcpFolder(String name) {
    final d = Directory(at(name))..createSync();
    File('${d.path}${Platform.pathSeparator}ASSETMAP').writeAsStringSync('<AssetMap/>');
    File('${d.path}${Platform.pathSeparator}picture_1.mxf').writeAsBytesSync(List.filled(2000, 0));
    return d.path;
  }

  Show showWith(List<ShowItem> extra) => demoShow.copyWith(baseDir: dir.path, items: [...demoShow.items.take(2), ...extra]);

  Future<(Harness, FakeEditor, DcpController)> open(WidgetTester t, Show show,
      {LanguageChoice language = LanguageChoice.system, Size size = const Size(1440, 900), Output output = Output.holding}) async {
    final ed = FakeEditor(show);
    late Harness h;
    final dcp = DcpController(DcpHost(
      state: () => h.playback.state,
      editor: () => ed,
      log: (_, _) {},
      tool: () async => DcpTool(python: _python, script: _fake),
      today: () => '2026-10-07',
    ));
    h = await pumpScreen(t, withShow(idleState(output: output), show), editor: ed, language: language, size: size, dcp: dcp);
    return (h, ed, dcp);
  }

  test('every member of DcpText has its Greek', () {
    final en = _members(File('lib/src/l10n/dcp_strings.dart').readAsStringSync(), 'DcpText');
    final el = _members(File('lib/src/l10n/dcp_strings_el.dart').readAsStringSync(), 'DcpTextEl');
    expect(en.length, greaterThan(35));
    expect(en.difference(el), isEmpty, reason: 'members without Greek');
    expect(const DcpTextEl().convert, isNot(const DcpText().convert));
  });

  testWidgets('a dropped DCP folder: read, one item with its record, its line and poster; Ctrl+Z takes it back', (t) async {
    final folder = dcpFolder('Tiny_FTR');
    final (h, ed, _) = await open(t, showWith(const []));
    final ctx = t.element(find.byType(Scaffold).first);
    await t.runAsync(() => addDroppedFiles(ctx, [folder], at: 1));
    await _settle(t);
    final e = ed.applied.single as AddDcp;
    expect(e.folder, folder);
    final it = h.playback.state.show.items[1];
    final r = DcpRecord.of(it)!;
    expect([r.state, r.folder, r.reels, r.channels, r.bytes], [DcpState.notConverted, 'Tiny_FTR', 2, 8, 2011]);
    expect(it.film, 'Tiny_FTR');
    expect(find.text('DCP · not converted'), findsOneWidget);
    expect(find.descendant(of: find.byKey(Key('poster-${it.id}')), matching: find.text('DCP')), findsOneWidget);
    expect(h.playback.message, startsWith('DCP added: Tiny_FTR. Convert it before the show day'));
  });

  testWidgets('Convert DCP…: the facts, the estimate and the faster H.264; Convert shows its progress; the copy and its subtitles go into the item',
      (t) async {
    dcpFolder('Tiny_slow');
    final rec = DcpRecord.fromInfo('Tiny_slow', _info()..remove('estimate'), bytes: 3567713);
    final (h, ed, dcp) = await open(t, showWith([ShowItem(id: 'tiny', film: 'Tiny_slow', extra: {dcpKey: rec.toJson()})]));
    // ignore: unawaited_futures
    showDcpWindow(t.element(find.byType(Scaffold).first), 'tiny');
    await _realTime(t, () => find.byKey(const Key('dcp-estimate')).evaluate().isNotEmpty);
    expect(find.text('DCP: Tiny_slow'), findsOneWidget);
    expect(find.text('Interop · 2 reels · 24 fps · 0:00:02 · feature'), findsOneWidget);
    expect(find.text('Sound: 8 channels (L R C LFE Ls Rs HI VI-N), eng'), findsOneWidget);
    expect(find.text('Subtitles: ell, 1 as pictures (not converted)'), findsOneWidget);
    expect(find.text('A conversion takes under a minute here (libx265), once, before the show day.'), findsOneWidget);
    expect(find.byKey(const Key('dcp-convert-h264')), findsOneWidget);
    await t.tap(find.byKey(const Key('dcp-convert')));
    await _realTime(t, () => find.textContaining('Converting the picture: ').evaluate().isNotEmpty);
    expect(find.byKey(const Key('dcp-progress')), findsOneWidget);
    expect(find.textContaining('DCP · converting '), findsOneWidget, reason: 'the playlist line too');
    expect(find.byKey(const Key('dcp-stop')), findsOneWidget);
    await _realTime(t, () => find.byKey(const Key('dcp-note')).evaluate().isNotEmpty);
    await _settle(t);
    expect(find.text('Converted: Tiny_slow now plays its copy. Confirm its Sound and languages.'), findsWidgets);
    final it = h.playback.state.show.items.last;
    expect(it.film, 'Tiny_slow.mkv');
    expect(it.subtitles, ['Tiny_slow.dcp-subtitles/Tiny_slow.gre.srt']);
    final done = DcpRecord.of(it)!;
    expect([done.state, done.copy, done.converted, done.estimateS], [DcpState.converted, 'Tiny_slow.mkv', '2026-10-07', 4.0]);
    expect(dcp.busy, isFalse);
    expect(ed.applied.whereType<EditItem>().length, 2, reason: 'the estimate, then the copy');
    await t.tap(find.byKey(const Key('dcp-close')));
    await _settle(t);
    expect(find.textContaining('DCP · converted · '), findsOneWidget);
  });

  testWidgets('an encrypted DCP: the plain refusal, no Convert; its menu cannot play it; a film on keeps Convert off', (t) async {
    const enc = DcpRecord(folder: 'Enc_FTR', state: DcpState.encrypted, message: 'This DCP is encrypted: its CPL gives a KeyId for 4 asset(s).');
    final rec = DcpRecord.fromInfo('Tiny_FTR', _info());
    await open(t,
        showWith([
          ShowItem(id: 'enc', film: 'Enc_FTR', extra: {dcpKey: enc.toJson()}),
          ShowItem(id: 'tiny', film: 'Tiny_FTR', extra: {dcpKey: rec.toJson()}),
        ]),
        output: Output.film);
    expect(find.text('DCP · encrypted: cannot play'), findsOneWidget);
    // ignore: unawaited_futures
    showDcpWindow(t.element(find.byType(Scaffold).first), 'enc');
    await _settle(t);
    expect(find.text('An encrypted DCP'), findsOneWidget);
    expect(find.byKey(const Key('dcp-refusal')), findsOneWidget);
    expect(find.byKey(const Key('dcp-convert')), findsNothing);
    await t.tap(find.byKey(const Key('dcp-close')));
    await _settle(t);
    // ignore: unawaited_futures
    showDcpWindow(t.element(find.byType(Scaffold).first), 'tiny');
    await _settle(t);
    expect(find.text('A film is on: a DCP is converted between shows, never during a film.'), findsOneWidget);
    expect(t.widget<SkinButton>(find.byKey(const Key('dcp-convert'))).onPressed, isNull);
    await t.tap(find.byKey(const Key('dcp-close')));
    await _settle(t);
    // the item's menu: its own entry first, the playing ones off
    await t.tap(find.text('Enc_FTR'), buttons: kSecondaryButton);
    await _settle(t);
    expect(find.byKey(const Key('item-menu-convertDcp')), findsOneWidget);
    expect(t.widget<PopupMenuItem<Object?>>(find.byKey(const Key('item-menu-playNow'))).enabled, isFalse);
    // 0.50.0 (P16, item 23d): Sound and languages is the Inspector's section, not a menu entry
    expect(find.byKey(const Key('item-menu-soundSubs')), findsNothing);
  });

  // 0.42.2 (P12k, our report of 2026-10-15: Add films on a DCP showed its MXF and XML files).
  group('Add films and Add DCP folder', () {
    String sub(String parent, String name) {
      Directory(at(parent)).createSync(recursive: true);
      return dcpFolder('$parent${Platform.pathSeparator}$name');
    }

    Future<void> waitFor(WidgetTester t, FakeEditor ed, int n) => _realTime(t, () => ed.applied.length >= n);

    testWidgets('a picked MXF, CPL or ASSETMAP inside a DCP folder adds that folder as one DCP item, never its files', (t) async {
      final folder = dcpFolder('Tiny_FTR');
      File('$folder${Platform.pathSeparator}CPL_tiny.xml').writeAsStringSync('<CompositionPlaylist/>');
      final film = at('short.mkv');
      File(film).writeAsBytesSync(List.filled(100, 0));
      final (h, ed, _) = await open(t, showWith(const []));
      ed.picks = [
        '$folder${Platform.pathSeparator}picture_1.mxf',
        '$folder${Platform.pathSeparator}CPL_tiny.xml',
        '$folder${Platform.pathSeparator}ASSETMAP',
        film,
      ];
      await t.tap(find.byKey(const Key('playlist-addFilms')));
      await waitFor(t, ed, 2);
      await _settle(t);
      expect(ed.picked.single, PickKind.films);
      final films = ed.applied.whereType<AddFilms>().single;
      expect(films.files, [film], reason: 'the film alone; the DCP\'s files are not films');
      final d = ed.applied.whereType<AddDcp>().single;
      expect(d.folder, folder, reason: 'one DCP item for the three files');
      expect(h.playback.state.show.items.where((i) => DcpRecord.of(i) != null), hasLength(1));
      expect(find.text('DCP · not converted'), findsOneWidget);
    });

    for (final (lang, label) in [(LanguageChoice.en, 'Add DCP folder'), (LanguageChoice.el, 'Προσθήκη DCP')]) {
      testWidgets('${lang.json}: Add DCP folder is in sight next to Add films and adds the chosen DCP folder', (t) async {
        final folder = dcpFolder('Tiny_FTR');
        final (h, ed, _) = await open(t, showWith(const []), language: lang);
        final add = find.byKey(const Key('playlist-addFilms')), dcp = find.byKey(const Key('playlist-addDcp'));
        expect(find.descendant(of: dcp, matching: find.text(label)), findsOneWidget);
        expect(t.getRect(dcp).top, t.getRect(add).top, reason: 'on Add films\' row');
        expect(t.getRect(dcp).left, greaterThan(t.getRect(add).right));
        ed.folderPicked = folder;
        await t.tap(dcp);
        await waitFor(t, ed, 1);
        await _settle(t);
        expect((ed.applied.single as AddDcp).folder, folder);
        expect(h.playback.state.show.items.where((i) => DcpRecord.of(i) != null), hasLength(1));
      });
    }

    testWidgets('a folder that holds several DCPs offers each as its own item (Add DCP folder, Add films and a drop)', (t) async {
      final a = sub('Festival', 'Film_A_FTR'), b = sub('Festival', 'Film_B_FTR');
      final (h, ed, _) = await open(t, showWith(const []));
      ed.folderPicked = at('Festival');
      await t.tap(find.byKey(const Key('playlist-addDcp')));
      await _settle(t);
      expect(find.text('DCPs in Festival'), findsOneWidget);
      expect(find.byKey(const Key('dcp-offer-Film_A_FTR')), findsOneWidget);
      expect(find.byKey(const Key('dcp-offer-Film_B_FTR')), findsOneWidget);
      expect(find.text('Add 2 DCPs'), findsOneWidget);
      await t.tap(find.byKey(const Key('dcp-offer-add')));
      await waitFor(t, ed, 2);
      await _settle(t);
      expect([for (final e in ed.applied.whereType<AddDcp>()) e.folder], [b, a], reason: 'each at the place, the last first');
      final items = h.playback.state.show.items.where((i) => DcpRecord.of(i) != null).toList();
      expect([for (final i in items) i.film], ['Festival/Film_A_FTR', 'Festival/Film_B_FTR']);
      // one unticked: only the other; a drop of the folder offers them too
      final ctx = t.element(find.byType(Scaffold).first);
      unawaited(addDroppedFiles(ctx, [at('Festival')]));
      await _settle(t);
      await t.tap(find.byKey(const Key('dcp-offer-Film_A_FTR')));
      await t.pump();
      expect(find.text('Add 1 DCP'), findsOneWidget);
      await t.tap(find.byKey(const Key('dcp-offer-add')));
      await waitFor(t, ed, 3);
      await _settle(t);
      expect(ed.applied.whereType<AddDcp>().last.folder, b);
    });

    testWidgets('a folder without a DCP is named, nothing added', (t) async {
      Directory(at('Empty')).createSync();
      final (h, ed, _) = await open(t, showWith(const []));
      ed.folderPicked = at('Empty');
      await t.tap(find.byKey(const Key('playlist-addDcp')));
      await _settle(t);
      expect(ed.applied, isEmpty);
      expect(h.playback.message, 'No DCP in Empty: a DCP folder has an ASSETMAP (or ASSETMAP.xml).');
    });
  });

  group('goldens', () {
    final desktop = TargetPlatformVariant.only(TargetPlatform.windows);
    for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
      testWidgets('$prefix DCPs in the playlist and Convert DCP… at 1440 x 900', (t) async {
        const enc = DcpRecord(folder: 'Encrypted_FTR', state: DcpState.encrypted, message: 'This DCP is encrypted.');
        final rec = DcpRecord.fromInfo('Tiny_FTR_F_EN-EL_51-HI-VI_2K', _info(), bytes: 1250000000);
        await open(
            t,
            showWith([
              ShowItem(id: 'tiny', film: 'Tiny_FTR_F_EN-EL_51-HI-VI_2K', extra: {dcpKey: rec.toJson()}),
              ShowItem(id: 'enc', film: 'Encrypted_FTR', extra: {dcpKey: enc.toJson()}),
            ]),
            language: lang);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/${prefix}dcp_playlist_1440.png'));
        // ignore: unawaited_futures
        showDcpWindow(t.element(find.byType(Scaffold).first), 'tiny');
        await _settle(t);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/${prefix}dcp_window_1440.png'));
      }, tags: ['golden'], variant: desktop);
    }
  });
}
