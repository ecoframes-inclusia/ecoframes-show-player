// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15): item 25 (Inclusia found by itself: the panel's search line, Find now, the question card; Settings >
/// Show > Inclusia: Automatic) and the screening test's PJLink bug (a PJLink-only edit while a film is loaded kept
/// the old projector settings, so the control never started). Goldens EN/EL of the Inclusia panel's card.
/// `flutter test --update-goldens test/p15_find_test.dart`.
library;

import 'package:ecoframes_show_player/src/app/services.dart' show runShowAfterEdit;
import 'package:ecoframes_show_player/src/features/kit/kit_controller.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

class _Finding extends ChangeNotifier implements KitFinding {
  @override
  KitLocatorState state = const KitLocatorState(auto: true);
  final used = <FoundHub>[];
  var finds = 0;
  var dismissed = 0;

  void set(KitLocatorState s) {
    state = s;
    notifyListeners();
  }

  @override
  Future<void> findNow() async => finds++;
  @override
  void use(FoundHub hub) => used.add(hub);
  @override
  void dismiss() => dismissed++;
}

void main() {
  group('the edit of a running show (pure)', () {
    test('a PJLink-only edit while a film is loaded: the new PJLink, the old mpv outputs', () {
      const current = Show(projector: ProjectorConfig(screen: 2), audio: AudioConfig(output: AudioOutput.hub, channels: 16));
      const file = Show(projector: ProjectorConfig(screen: 2, pjlink: PjlinkConfig(host: '192.168.1.7')), audio: AudioConfig(output: AudioOutput.hub));
      final run = runShowAfterEdit(file, current, outputs: false);
      expect(run.projector.pjlink?.host, '192.168.1.7', reason: 'the bug: the old (none) was kept');
      expect(run.audio.channels, 16, reason: "this run's own card stays");
      final cleared = runShowAfterEdit(const Show(projector: ProjectorConfig(screen: 2)), run, outputs: false);
      expect(cleared.projector.pjlink, isNull, reason: 'clearing it stops the control');
    });

    test('Inclusia found by itself stays found through an edit (the file says auto)', () {
      final current = const Show(kitAuto: true).withKitUrl(Uri.parse('http://192.168.1.4'));
      final run = runShowAfterEdit(const Show(kitAuto: true, title: 'edited'), current, outputs: false);
      expect(run.kitUrl, Uri.parse('http://192.168.1.4'));
      expect(runShowAfterEdit(const Show(), current, outputs: false).kitUrl, isNull, reason: 'no Inclusia any more');
    });
  });

  Future<(Harness, _Finding)> pumpFind(WidgetTester t, KitLocatorState st,
      {LanguageChoice language = LanguageChoice.en, Size size = const Size(1920, 1080), KitView? kit}) async {
    final f = _Finding()..state = st;
    final h = await pumpScreen(t, idleState(), size: size, language: language, kitFinding: f, kit: kit);
    await t.pump(); // (a search's spinner never settles)
    return (h, f);
  }

  testWidgets('searching, then not found with Find now', (t) async {
    final (_, f) = await pumpFind(t, const KitLocatorState(auto: true, searching: true), kit: KitView.notConfigured);
    expect(find.byKey(const Key('kit-searching')), findsOneWidget);
    f.set(const KitLocatorState(auto: true, notFound: true));
    await t.pump();
    expect(find.byKey(const Key('kit-not-found')), findsOneWidget);
    await t.tap(find.byKey(const Key('kit-find-now')));
    expect(f.finds, 1);
  });

  for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
    testWidgets('${prefix}another box answers: the question card, never used by itself', (t) async {
      final (_, f) = await pumpFind(
          t,
          const KitLocatorState(auto: true, otherBox: true, ask: [
            FoundHub(host: '192.168.1.9', hubId: 'inclusia-ffffff', usbCard: 'Inclusia Hub 16ch', name: 'Cine Thission'),
          ]),
          language: lang);
      expect(find.byKey(const Key('kit-find-card')), findsOneWidget);
      await expectLater(find.byKey(const Key('kit-find-card')), matchesGoldenFile('goldens/p15_${prefix}kit_find_card.png'));
      expect(f.used, isEmpty);
      await t.tap(find.byKey(const Key('kit-use-192.168.1.9')));
      expect(f.used.single.host, '192.168.1.9');
      await t.tap(find.byKey(const Key('kit-not-now')));
      expect(f.dismissed, 1);
    });
  }
}
