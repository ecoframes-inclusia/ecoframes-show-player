// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Windows power plan (0.12.0, the design notes of the player "Pre-show checks"): the switch with
/// powercfg, the check's action, and the show report's line.
library;

import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

void main() {
  test('the plans by GUID; the check\'s action names its plan', () {
    expect(PowerPlanIds.nameOf('8C5E7FDA-E8BF-4A96-9A85-A6E23A8C635C'), 'High performance');
    expect(PowerPlanIds.nameOf(PowerPlanIds.balanced), 'Balanced');
    expect(PowerPlanIds.nameOf('629394a1-8e30-42a0-a8e8-60d78235849e'), isNull);
    expect(powerPlanAction(PowerPlanIds.highPerformance), 'power_plan:8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c');
    expect(powerPlanOfAction(powerPlanAction(PowerPlanIds.ultimate)), PowerPlanIds.ultimate);
    expect(powerPlanOfAction('something_else'), isNull);
    expect(powerPlanOfAction(null), isNull);
  });

  test('switched with powercfg /setactive; its own words when it refuses; a missing powercfg said', () async {
    final calls = <List<String>>[];
    expect(
        await setActivePowerPlan(PowerPlanIds.highPerformance, run: (exe, args) async {
          calls.add([exe, ...args]);
          return ProcessResult(1, 0, '', '');
        }),
        isNull);
    expect(calls.single, ['powercfg', '/setactive', PowerPlanIds.highPerformance]);
    final refused = await setActivePowerPlan(PowerPlanIds.highPerformance,
        run: (exe, args) async => ProcessResult(1, 1, '', 'Your system administrator has set the power plan.\r\n'));
    expect(refused, 'powercfg /setactive ${PowerPlanIds.highPerformance}: exit 1: Your system administrator has set the power plan.');
    final missing = await setActivePowerPlan(PowerPlanIds.highPerformance,
        run: (exe, args) async => throw const ProcessException('powercfg', [], 'not found'));
    expect(missing, 'powercfg: not found');
  });

  group('the show report', () {
    Map<String, Object?> line(String type, String local, Map<String, Object?> data) => {'type': type, 'local': local, ...data};

    test('the last pre-show check\'s plan; a switch as an incident; not checked when no check ran', () {
      final d = ShowReport.build([
        line('app_start', '19:00:00', {'computer': 'FESTIVAL'}),
        line('checks', '19:01:00', {
          'fail': 0,
          'warn': 1,
          'power_plan': {'status': 'warn', 'plan': 'Balanced', 'guid': PowerPlanIds.balanced},
        }),
        line('power_plan_set', '19:02:00', {'from': PowerPlanIds.balanced, 'to': PowerPlanIds.highPerformance, 'to_name': 'High performance'}),
        line('checks', '19:02:01', {
          'fail': 0,
          'warn': 0,
          'power_plan': {'status': 'pass', 'plan': 'High performance', 'guid': PowerPlanIds.highPerformance},
        }),
      ]);
      expect(d.powerPlan, 'High performance (pre-show check at 19:02:01)');
      expect(d.incidents, contains('19:02:00  power plan switched to High performance by the operator'));
      final html = ShowReport.html(d);
      expect(html, contains('<h2>Laptop power plan</h2><p>High performance (pre-show check at 19:02:01)</p>'));

      final balanced = ShowReport.build([
        line('checks', '19:01:00', {
          'fail': 0,
          'warn': 1,
          'power_plan': {'status': 'warn', 'plan': 'Balanced', 'guid': PowerPlanIds.balanced},
        }),
        line('power_plan_set', '19:02:00', {'to': PowerPlanIds.highPerformance, 'to_name': 'High performance', 'error': 'exit 1'}),
      ]);
      expect(balanced.powerPlan, startsWith('Balanced, not High performance (pre-show check at 19:01:00)'));
      expect(balanced.incidents.last, '19:02:00  switching the power plan to High performance failed: exit 1');

      final none = ShowReport.build([line('app_start', '19:00:00', {})]);
      expect(none.powerPlan, isNull);
      expect(ShowReport.html(none), contains('not checked (no pre-show check of a Windows laptop in this log)'));
    });
  });
}
