// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.3 (Q1): the fixes the player makes itself at the operator's click: which checks get a fix action (a warning or a
/// failure with a Prepare-this-laptop item, the projector's search), which keep their own (the power plan), and the
/// actions' words parsed back.
library;

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

CheckResult _r(String id, CheckStatus st, {String? action}) => CheckResult.of(
      id: id,
      section: CheckSection.laptop,
      title: Msg('check.$id.title', id),
      status: st,
      detail: Msg('check.$id.detail', '$id detail', {'n': 2}),
      fix: Msg('check.$id.fix', '$id by hand'),
      fixAction: action,
    );

void main() {
  test('a warning or a failure with a Prepare-this-laptop item gets its fix; a pass, an info or another check none', () {
    final out = withFixActions([
      _r('sleep', CheckStatus.fail),
      _r('display_off', CheckStatus.warn),
      _r('refresh', CheckStatus.warn),
      _r('usb_suspend', CheckStatus.pass),
      _r('lid', CheckStatus.info),
      _r('clock', CheckStatus.warn),
      _r('power_plan', CheckStatus.warn, action: powerPlanAction(PowerPlanIds.highPerformance)),
      _r('projector_found', CheckStatus.warn),
    ], prep: true, projectorFind: true);
    final by = {for (final r in out) r.id: r.fixAction};
    expect(by['sleep'], 'prep:sleep,hibernate');
    expect(by['display_off'], 'prep:display_off');
    expect(by['refresh'], 'prep:refresh');
    expect(by['usb_suspend'], isNull, reason: 'it passes');
    expect(by['lid'], isNull, reason: 'info');
    expect(by['clock'], isNull, reason: 'the clock needs administrator rights: the player never sets it');
    expect(by['power_plan'], 'power_plan:${PowerPlanIds.highPerformance}', reason: 'its own action kept');
    expect(by['projector_found'], projectorFindAction);
  });

  test('without Prepare this laptop (not Windows, --smoke) or the finder: no such fixes', () {
    final out = withFixActions([_r('sleep', CheckStatus.fail), _r('projector_found', CheckStatus.warn)], prep: false, projectorFind: false);
    expect(out.map((r) => r.fixAction), [null, null]);
  });

  test('the result keeps its words and values; the action reads back', () {
    final r = _r('sleep', CheckStatus.fail).withFixAction(prepFixAction(['sleep', 'hibernate']));
    expect((r.id, r.status, r.titleMsg.code, r.detailMsg.args['n'], r.fixMsg!.code), ('sleep', CheckStatus.fail, 'check.sleep.title', 2, 'check.sleep.fix'));
    expect(r.toJson()['fix_action'], 'prep:sleep,hibernate');
    expect(prepItemsOfAction(r.fixAction), ['sleep', 'hibernate']);
    expect(prepItemsOfAction('power_plan:x'), isNull);
    expect(prepItemsOfAction(null), isNull);
    expect(prepItemsOfCheck.values.expand((x) => x), everyElement(isIn(['sleep', 'hibernate', 'display_off', 'lid', 'usb_suspend', 'screensaver', 'refresh', 'disk_idle', 'resolution'])));
  });
}
