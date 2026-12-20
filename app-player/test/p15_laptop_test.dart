// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, items 30 and 30b): the Prepare this laptop window with a FAKE system layer (nothing on the build PC
/// changes, the elevated helper never runs): the list with now -> new, why and the kind; Fix selected applies the
/// no-admin items at once; Also fix these runs ONE elevated step; a Settings page opens; Restore puts the old values
/// back. Goldens EN/EL at 1920 x 1080 and 1366 x 768. `flutter test --update-goldens test/p15_laptop_test.dart`.
library;

import 'dart:io';

import 'package:ecoframes_show_player/src/features/checks/checks_controller.dart';
import 'package:ecoframes_show_player/src/features/checks/prepare_laptop.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

class _Probe implements SystemProbe {
  @override
  String get os => 'windows';
  @override
  Duration get localOffset => const Duration(hours: 2);
  @override
  Future<PowerSetting?> power(PowerKey key) async => null;
  @override
  Future<bool?> hasLid() async => true;
  @override
  Future<PowerPlans?> powerPlans() async => const PowerPlans(active: PowerPlanIds.balanced, activeName: 'Balanced', highPerformance: true);
  @override
  Future<Map<String, String>?> registry(String key) async => const {'ScreenSaveActive': '0'};
  @override
  Future<NotificationState?> notificationState() async => null;
  @override
  Future<List<DisplayInfo>> displays() async => const [
        DisplayInfo(index: 1, device: r'\\.\DISPLAY2', left: 1920, top: 0, right: 3840, bottom: 1080, primary: false, modeWidth: 1920, modeHeight: 1080, refreshHz: 60),
      ];
  @override
  Future<List<AudioEndpoint>> audioEndpoints() async => const [];
}

class _Fake implements PrepSystem {
  @override
  final SystemProbe probe = _Probe();
  @override
  int? get windowsVersion => 11;
  final p = <PrepPower, PowerSetting>{
    PrepPower.sleep: const PowerSetting(1800, 900),
    PrepPower.displayOff: const PowerSetting(600, 300),
    PrepPower.lid: const PowerSetting(1, 1),
  };
  final applied = <PrepAction>[], elevated = <List<PrepAction>>[], opened = <String>[];
  @override
  Future<PowerSetting?> power(PrepPower key) async => p[key];
  @override
  Future<List<DisplayMode>> modes(String device) async => const [DisplayMode(1920, 1080, 60), DisplayMode(1920, 1080, 50)];
  @override
  Future<List<EndpointAudio>> audioSettings() async =>
      const [EndpointAudio(endpointId: 'render:{a}', name: 'Speakers (Inclusia Hub 16ch)', enhancementsOff: false, rate: 48000, bits: 16)];
  @override
  Future<bool?> hibernateEnabled() async => true;
  @override
  Future<DateTime?> updatePausedUntil() async => null;
  @override
  Future<void> apply(PrepAction a) async {
    applied.add(a);
    if (a.type == 'power') p[PrepPower.byName(a.args['key']! as String)!] = PowerSetting(a.args['ac']! as int, a.args['dc']! as int);
  }

  @override
  Map<int, String> get elevatedValues => const {};

  @override
  Future<Map<int, String>> applyElevated(List<PrepAction> actions) async {
    elevated.add(actions);
    return {};
  }

  @override
  Future<void> openSettings(String uri) async => opened.add(uri);
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('p15_laptop_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<(_Fake, ChecksController)> open(WidgetTester t, {Size size = const Size(1920, 1080), LanguageChoice language = LanguageChoice.en}) async {
    final fake = _Fake();
    final cc = ChecksController(
      laptopPrep: LaptopPrep(fake, restoreFile: '${tmp.path}/laptop-restore.json'),
      prepContext: () => const PrepContext(filmFps: [25], projectorDevice: r'\\.\DISPLAY2'),
    );
    await pumpScreen(t, idleState(), size: size, language: language, checks: cc);
    showPrepareLaptop(t.element(find.byType(Scaffold).first));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();
    return (fake, cc);
  }

  for (final size in const [Size(1920, 1080), Size(1366, 768)]) {
    for (final (lang, prefix) in [(LanguageChoice.en, ''), (LanguageChoice.el, 'el_')]) {
      testWidgets('${prefix}the list at ${size.width.round()}: now -> new, why, the kind', (t) async {
        await t.runAsync(() async {});
        await open(t, size: size, language: lang);
        for (final id in ['sleep', 'display_off', 'lid', 'power_plan', 'refresh', 'hibernate_off', 'update_pause', 'audio_card', 'quiet']) {
          expect(find.byKey(Key('prep-$id')), findsOneWidget, reason: id);
        }
        if (lang == LanguageChoice.en) {
          expect(find.text('now: mains 30 min, battery 15 min -> never'), findsOneWidget);
          expect(find.text('now: 60 Hz -> 50 Hz'), findsOneWidget);
          expect(find.text('needs administrator'), findsNWidgets(3));
          expect(find.text('Settings page'), findsOneWidget);
        }
        await expectLater(find.byType(Dialog), matchesGoldenFile('goldens/p15_${prefix}prepare_laptop_${size.width.round()}.png'));
      });
    }
  }

  testWidgets('Fix selected: the no-admin items at once; then the admin ones in ONE step; a Settings page opens', (t) async {
    final (fake, _) = await open(t);
    await t.tap(find.byKey(const Key('prep-fix')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();
    expect(fake.applied.map((a) => a.type), containsAll(['power', 'plan', 'refresh']));
    expect(fake.elevated, isEmpty);
    expect(find.byKey(const Key('prep-sleep')), findsNothing, reason: 'fixed: gone from the list');
    expect(find.byKey(const Key('prep-restore')), findsOneWidget);
    await t.tap(find.byKey(const Key('prep-fix-admin')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();
    expect(fake.elevated, hasLength(1));
    expect(fake.elevated.single.map((a) => a.type), ['hibernate', 'update_pause', 'audio_fx', 'audio_format']);
    await t.tap(find.byKey(const Key('prep-open-quiet')));
    await t.pump();
    expect(fake.opened, ['ms-settings:notifications']);
  });

  testWidgets('an unticked item stays as it is', (t) async {
    final (fake, _) = await open(t);
    await t.tap(find.byKey(const Key('prep-tick-lid')));
    await t.pump();
    await t.tap(find.byKey(const Key('prep-fix')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();
    expect(fake.applied.where((a) => a.key == 'power:lid'), isEmpty);
    expect(find.byKey(const Key('prep-lid')), findsOneWidget);
  });
}
