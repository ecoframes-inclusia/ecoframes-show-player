// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Windows probe on this computer: every read works and gives values of the right shape. Read
/// only; prints what it found (the values differ from PC to PC).
@TestOn('windows')
library;

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

void main() {
  final p = WindowsProbe();

  test('power: sleep, display off and USB suspend read; a missing setting is null, not an error', () async {
    final sleep = await p.power(PowerKey.sleep);
    final disp = await p.power(PowerKey.displayOff);
    final usb = await p.power(PowerKey.usbSuspend);
    final lid = await p.power(PowerKey.lid);
    print('sleep ${sleep?.ac}/${sleep?.dc}  display ${disp?.ac}/${disp?.dc}  usb ${usb?.ac}/${usb?.dc}  lid ${lid?.ac}/${lid?.dc}'
        '  has a lid: ${await p.hasLid()}');
    expect(sleep, isNotNull);
    expect(disp, isNotNull);
  });

  test('the power plans (0.12.0): the active one as a GUID with its name; High performance there or not', () async {
    final plans = await p.powerPlans();
    print('active ${plans?.active} (${plans?.activeName})  high performance: ${plans?.highPerformance}  ultimate: ${plans?.ultimate}');
    expect(plans, isNotNull);
    expect(plans!.active, matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')));
    expect(plans.activeName, isNotNull);
  });

  test('registry: a user key, a machine key, a missing key', () async {
    final desk = await p.registry(r'HKCU\Control Panel\Desktop');
    expect(desk, isNotNull);
    expect(desk!.keys, isNotEmpty);
    print('ScreenSaveActive=${desk['ScreenSaveActive']} SCRNSAVE.EXE=${desk['SCRNSAVE.EXE']}');
    final cv = await p.registry(r'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion');
    expect(cv?['ProductName'], isNotNull);
    expect(await p.registry(r'HKCU\Software\EcoFramesShowPlayer\NoSuchKey'), isNull);
  });

  test('notification state and displays', () async {
    print('notifications: ${await p.notificationState()}');
    final ds = await p.displays();
    for (final d in ds) {
      print('display ${d.index} ${d.device} ${d.mode} primary=${d.primary} rect ${d.left},${d.top},${d.right},${d.bottom}');
    }
    expect(ds, isNotEmpty);
    expect(ds.where((d) => d.primary), hasLength(1));
    expect(ds.first.modeWidth, greaterThan(0));
  });

  test('audio outputs: ids as mpv writes them', () async {
    final eps = await p.audioEndpoints();
    for (final e in eps.where((e) => e.active)) {
      print('${e.id}  ${e.name}  usb=${e.usbId} (${e.usbName})  hub=${hubCardOf(e)?.card.name}');
    }
    expect(eps.every((e) => RegExp(r'^wasapi/\{[0-9A-Fa-f-]{36}\}$').hasMatch(e.id)), isTrue);
  });
}
