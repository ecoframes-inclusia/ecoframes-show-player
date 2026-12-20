// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.3 (Q3, a request of 2026-11-23): the pre-show checks see the projector now and the disks, each problem
/// with the fix the player makes at the operator's click: the window not full screen (projector:fullscreen), PJLink
/// standby (pjlink:power_on), the picture muted (pjlink:open; BLACKOUT's own mute is no problem), another input than the
/// venue's (pjlink:input:<code>), hard disks that turn off (prep:disk_idle via withFixActions), the clock saying why the
/// player never sets it.
library;

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'preshow_test.dart' show FakeSystem;

Venue _venue(String input) => VenueFile.fromJson({
      'format': Venue.format,
      'version': 1,
      'id': 'aegli',
      'name': 'Cine Aegli',
      'projector': {'input': input},
    });

void main() {
  final now = DateTime.utc(2026, 11, 23, 13);
  late FakeSystem sys;
  setUp(() => sys = FakeSystem()..os = 'linux'); // the projector part runs everywhere (no Windows reads)

  Future<Map<String, CheckResult>> run(PreShowInput i) async =>
      {for (final r in await PreShowChecks(system: sys).run(i)) r.id: r};

  test('the window in a window, not full screen: a warning with Full screen; full screen passes; one screen: no row', () async {
    var r = await run(PreShowInput(show: const Show(), now: now, projectorFullScreen: false));
    expect(r['projector_window']!.status, CheckStatus.warn);
    expect(r['projector_window']!.fixAction, projectorFullScreenAction);
    expect(r['projector_window']!.fixMsg!.en, contains('Shift+F11'));
    r = await run(PreShowInput(show: const Show(), now: now, projectorFullScreen: true));
    expect(r['projector_window']!.status, CheckStatus.pass);
    r = await run(PreShowInput(show: const Show(), now: now, projectorFullScreen: false, projectorOneScreen: true));
    expect(r.containsKey('projector_window'), isFalse, reason: 'one screen: the window is right');
    r = await run(PreShowInput(show: const Show(), now: now));
    expect(r.containsKey('projector_window'), isFalse, reason: 'not known (the Laptop Check)');
  });

  test('PJLink: standby -> Switch it on; the picture muted -> Open, unless BLACKOUT; another input -> the venue\'s', () async {
    const muted = AvMute(video: true, audio: true);
    final show = Show(venue: ShowVenue(id: 'aegli', venue: _venue('HDMI1')));
    var r = await run(PreShowInput(
        show: show, now: now, projectorView: const ProjectorView(configured: true, online: true, power: ProjectorPower.off, avMute: muted)));
    expect((r['projector_power']!.status, r['projector_power']!.fixAction), (CheckStatus.warn, pjlinkPowerOnAction));
    expect(r.containsKey('projector_mute'), isFalse, reason: 'in standby the mute means nothing yet');
    r = await run(PreShowInput(
        show: show,
        now: now,
        projectorView: const ProjectorView(configured: true, online: true, power: ProjectorPower.on, avMute: muted, input: PjlinkInput('32'))));
    expect(r['projector_power']!.status, CheckStatus.pass);
    expect((r['projector_mute']!.status, r['projector_mute']!.fixAction), (CheckStatus.warn, pjlinkOpenAction));
    final input = r['projector_input']!;
    expect((input.status, input.fixAction), (CheckStatus.warn, pjlinkInputAction('31')));
    expect(pjlinkInputOfAction(input.fixAction), '31');
    expect(input.detailMsg.args['want'], '31');
    r = await run(PreShowInput(
        show: show,
        now: now,
        blackout: true,
        projectorView: const ProjectorView(configured: true, online: true, power: ProjectorPower.on, avMute: muted, input: PjlinkInput('31'))));
    expect(r['projector_mute']!.status, CheckStatus.info, reason: "BLACKOUT's own mute");
    expect(r.containsKey('projector_input'), isFalse, reason: "the venue's input");
    r = await run(PreShowInput(show: show, now: now, projectorView: const ProjectorView(configured: true, online: false, power: ProjectorPower.off)));
    expect(r.keys.where((k) => k.startsWith('projector_') && k != 'projector_window'), isEmpty,
        reason: 'no answer: projector_found says so (with Find it now)');
  });

  test('hard disks that turn off: a warning with the reason, its fix from Prepare this laptop; never passes; not shown: no row',
      () async {
    sys.os = 'windows';
    sys.power_[PowerKey.diskIdle] = const PowerSetting(1200, 600);
    var r = await run(PreShowInput(show: const Show(), now: now));
    final d = r['disk_idle']!;
    expect(d.status, CheckStatus.warn);
    expect(d.detailMsg.en, contains('20 min on mains, 10 min on battery'));
    expect(d.detailMsg.en, contains('up to 4 s'));
    expect(withFixActions([d], prep: true, projectorFind: false).single.fixAction, 'prep:disk_idle');
    sys.power_[PowerKey.diskIdle] = const PowerSetting(0, 0);
    r = await run(PreShowInput(show: const Show(), now: now));
    expect(r['disk_idle']!.status, CheckStatus.pass);
    sys.power_.remove(PowerKey.diskIdle);
    r = await run(PreShowInput(show: const Show(), now: now));
    expect(r.containsKey('disk_idle'), isFalse);
  });

  test('the projector display at another size than the films (1920x1080): a warning, its fix from Prepare this laptop', () async {
    sys.os = 'windows';
    sys.displays_ = [
      sys.displays_[0],
      const DisplayInfo(index: 1, device: 'D2', left: 1920, top: 0, right: 3200, bottom: 720, primary: false, modeWidth: 1280, modeHeight: 720, refreshHz: 50),
    ];
    var r = await run(PreShowInput(show: const Show(projector: ProjectorConfig(screen: 1)), now: now));
    expect(r['resolution']!.status, CheckStatus.warn);
    expect(r['resolution']!.detailMsg.en, contains('1280x720'));
    expect(withFixActions([r['resolution']!], prep: true, projectorFind: false).single.fixAction, 'prep:resolution');
    sys.displays_ = FakeSystem().displays_;
    r = await run(PreShowInput(show: const Show(projector: ProjectorConfig(screen: 1)), now: now));
    expect(r['resolution']!.status, CheckStatus.pass);
  });

  test('no projector answered: the fix words name the cable and the standby network; Find it now', () async {
    final r = await run(PreShowInput(
        show: const Show(), now: now, projectorFound: const Msg('check.projector_found.none', 'no projector answered PJLink'), projectorFoundWarn: true));
    final f = r['projector_found']!;
    expect(f.fixMsg!.en, allOf(contains('network cable'), contains('standby')));
    expect(withFixActions([f], prep: false, projectorFind: true).single.fixAction, projectorFindAction);
  });
}
