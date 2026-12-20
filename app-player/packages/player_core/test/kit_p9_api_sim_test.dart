// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The kit panels' actions (P9) against tools/api_sim: the hub stays the referee. The routing check's
/// suggestion on air (the hub's question, its own words; Cancel sends nothing), a route and Back to
/// the profile's routes, Dismiss (never asks), the routing test, local listening and the speaker's
/// volume, show mode's refusals (and what it still allows), the PIN with the tries left and the
/// lockout's wait, the features of a hub without a speaker, the kit settings from a control.ini with
/// a refused value, the usbauto card waiting for a laptop, T and phones listening.
library;

import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/api_sim_process.dart';

void main() {
  final skip = apiSimSkip();
  late ApiSim sim;
  late KitClient client;
  late KitControl control;
  late List<(String, Map<String, Object?>)> lines;
  final asked = <KitQuestion>[];
  var answer = true;
  var pins = <String>[];

  Future<void> start(List<String> args) async {
    sim = await ApiSim.start(args);
    client = KitClient(sim.base);
    lines = [];
    asked.clear();
    answer = true;
    pins = [];
    control = KitControl(client, log: (t, d) => lines.add((t, d)));
  }

  Future<void> stop() async {
    client.close();
    await control.dispose();
    await sim.stop();
  }

  Future<KitOutcome> run(KitRequest r, {String? film}) => control.run(r,
      filmLoaded: film,
      ask: (q) async {
        asked.add(q);
        return answer;
      },
      askPin: (why) async => pins.isEmpty ? null : pins.removeAt(0));

  const t = Timeout(Duration(seconds: 90));

  test('8 channels, mix-up: findings without a suggestion ("Choose a source"), a source chosen by hand on air', () async {
    await start(['--channels', '8', '--scenario', 'mixup', '--lan-open']);
    try {
      final h = await sim.until(client, (h) => h.openFindings == 4, timeout: const Duration(seconds: 40));
      expect(h.usb.channels, 8);
      expect(h.usb.inputs, hasLength(8));
      expect({for (final b in h.broadcasts) b.openFinding!.kind}, {'MIX_NOT_PAIR', 'SILENT'});
      expect(h.broadcasts.every((b) => b.openFinding!.suggest == null && b.openFinding!.text.endsWith('Choose a source.')), isTrue);
      final r = await run(KitRequest.route(1, const HubRoute(0), target: h.broadcasts[0].name));
      expect(r.kind, KitOutcomeKind.done, reason: '$r');
      expect(asked.single.text, '${h.broadcasts[0].name} will carry USB 1.');
      expect((await sim.status(client)).broadcasts[0].route, const HubRoute(0));
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test('4 channels, mix-up: the routing check\'s suggestion on air, the hub asks in its words; Cancel sends nothing', () async {
    await start(['--scenario', 'mixup', '--lan-open']);
    try {
      final h = await sim.until(client, (h) => h.broadcasts.any((b) => b.enabled && b.openFinding?.suggest != null),
          timeout: const Duration(seconds: 40));
      expect(h.usb.channels, 4);
      expect(h.state, 'on_air');
      final b = h.broadcasts.firstWhere((b) => b.enabled && b.openFinding?.suggest != null);
      final f = b.openFinding!;
      expect(f.text, contains('Suggested:'), reason: 'the hub\'s own sentence');
      // Cancel: nothing sent
      answer = false;
      final no = await run(KitRequest.suggestion(b.index, apply: true, target: b.name, suggest: f.suggest));
      expect(no.kind, KitOutcomeKind.declined);
      final q = asked.single as HubQuestion;
      expect(q.text, '${b.name} will carry ${f.suggest!.hubText}.', reason: 'the hub\'s confirm_text, as it is');
      expect((await sim.status(client)).broadcasts[b.index - 1].route, b.route, reason: 'nothing changed');
      // Yes: the suggested route plays
      answer = true;
      asked.clear();
      final yes = await run(KitRequest.suggestion(b.index, apply: true, target: b.name, suggest: f.suggest));
      expect(yes.kind, KitOutcomeKind.done, reason: '$yes');
      expect(yes.msg.code, 'kit.done_suggestion');
      final after = await sim.status(client);
      expect(after.broadcasts[b.index - 1].route.sameAs(f.suggest!), isTrue);
      expect(after.broadcasts[b.index - 1].routeLive, isTrue);
      // Back to the profile's routes, on air: asked, then done
      asked.clear();
      final reset = await run(const KitRequest(KitCommand.routeReset));
      expect(reset.kind, KitOutcomeKind.done, reason: '$reset');
      expect(asked.single, isA<HubQuestion>());
      expect(asked.single.text, contains("back to the profile's routes"));
      expect((await sim.status(client)).anyLiveRoute, isFalse);
      // Dismiss: never asks
      final again = await sim.until(client, (h) => h.broadcasts.any((x) => x.enabled && x.openFinding != null));
      final d = again.broadcasts.firstWhere((x) => x.enabled && x.openFinding != null);
      asked.clear();
      final dis = await run(KitRequest.suggestion(d.index, apply: false, target: d.name));
      expect(dis.kind, KitOutcomeKind.done, reason: '$dis');
      expect(asked, isEmpty);
      expect((await sim.status(client)).broadcasts[d.index - 1].finding!.dismissed, isTrue);
      // A route by hand on air: "<name> will carry USB 3+4 (mono mix)."
      asked.clear();
      final r = await run(KitRequest.route(1, const HubRoute(2, 3), target: again.broadcasts[0].name));
      expect(r.kind, KitOutcomeKind.done, reason: '$r');
      expect(asked.single.text, '${again.broadcasts[0].name} will carry USB 3+4 (mono mix).');
      expect((await sim.status(client)).broadcasts[0].route, const HubRoute(2, 3));
      // every step in the show log, the requests with their values
      expect(lines.where((l) => l.$1 == 'kit_request').map((l) => l.$2['command']),
          containsAllInOrder(['suggestionApply', 'suggestionApply', 'routeReset', 'suggestionDismiss', 'route']));
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test('routing test, local listening, the speaker; show mode refuses what it locks and keeps STOP, volume and Off', () async {
    await start(['--lan-open']);
    try {
      final rt = await run(const KitRequest(KitCommand.routingTestOn));
      expect(rt.kind, KitOutcomeKind.done);
      expect(asked.single.text, 'Routing test: every broadcast plays its identification beeps instead of the film.');
      expect((await sim.status(client)).routingTest, isTrue);
      asked.clear();
      expect((await run(const KitRequest(KitCommand.routingTestOff))).kind, KitOutcomeKind.done);
      expect(asked, isEmpty, reason: 'ending the test never asks');
      expect((await run(KitRequest.monitor(broadcast: 2, target: 'Cinema EL'))).kind, KitOutcomeKind.done);
      var h = await sim.status(client);
      expect(h.monitor.broadcast, 2);
      expect((await run(KitRequest.volume(40))).kind, KitOutcomeKind.done);
      expect((await sim.status(client)).monitor.volume, 40);
      // show mode
      expect((await run(const KitRequest(KitCommand.showModeOn))).kind, KitOutcomeKind.done);
      h = await sim.status(client);
      expect(h.showMode, isTrue);
      for (final r in [
        KitRequest.route(1, const HubRoute(1)),
        KitRequest.monitor(channel: 0),
        const KitRequest(KitCommand.routingTestOn),
        const KitRequest(KitCommand.reloadProfile),
        const KitRequest(KitCommand.routeReset),
      ]) {
        final o = await run(r);
        expect(o.kind, KitOutcomeKind.refused, reason: r.label);
        expect(o.code, 'SHOW_MODE', reason: r.label);
        // the hub's words follow its rule (U16, p4-ctl: names_only, film, sound for a profile; the
        // others "leave show mode first"): the code and that it says show mode, not the sentence
        expect(o.message, startsWith('Show mode is on'), reason: 'the hub\'s words');
        final rule = o.body['rule'];
        if (rule != null) expect(rule, isIn(const ['names_only', 'film', 'sound']), reason: r.label);
      }
      expect((await run(KitRequest.volume(55))).kind, KitOutcomeKind.done, reason: 'the speaker never touches a broadcast');
      expect((await run(KitRequest.monitor(channel: -1))).kind, KitOutcomeKind.done, reason: 'off stays allowed');
      h = await sim.status(client);
      expect(h.monitor.volume, 55);
      expect(h.monitor.off, isTrue);
      // leaving show mode waits for the tap; the simulated tap confirms it
      final off = await run(const KitRequest(KitCommand.showModeOff));
      expect(off.kind, KitOutcomeKind.pending);
      final pend = await client.status();
      final id = (pend['pending']! as Map)['id']! as int;
      expect((await client.simHubConfirm(id, confirm: true)).ok, isTrue);
      h = await sim.until(client, (h) => !h.showMode);
      expect(h.state, isNot('show'));
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test('the PIN: the tries left before the lockout, then the lockout\'s wait', () async {
    await start([]); // the default: PIN 246810
    try {
      Msg? why;
      final o = await control.run(KitRequest.volume(30), ask: (q) async => true, askPin: (m) async {
        why = m;
        return '111111';
      });
      expect(o.kind, KitOutcomeKind.refused);
      expect(o.code, 'PIN_WRONG');
      expect(why!.code, 'kit.pin_wrong_left');
      expect(why!.args['left'], isA<int>());
      // keep going wrong until the hub locks PIN checks
      KitOutcome last = o;
      for (var i = 0; i < 3 && last.code != 'LOCKED_OUT'; i++) {
        last = await control.run(KitRequest.volume(30), ask: (q) async => true, askPin: (m) async => '222222');
      }
      expect(last.code, 'LOCKED_OUT');
      expect(last.msg.code, 'kit.locked_out');
      expect(last.message, matches(RegExp(r'^Too many wrong PINs: wait and try again\. \(\d+ s\)$')));
      expect(lines.any((l) => '${l.$2}'.contains('111111') || '${l.$2}'.contains('222222')), isFalse,
          reason: 'a PIN is never logged');
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test('a hub without a speaker, the library and the log: the features say so', () async {
    await start(['--no-monitor', '--no-profiles', '--no-log', '--lan-open']);
    try {
      final h = await sim.status(client);
      expect(h.features.monitorOut, isFalse);
      expect(h.features.profiles, isFalse);
      expect(h.features.log, isFalse);
      final o = await run(KitRequest.monitor(channel: 1));
      expect(o.code, 'NOT_SUPPORTED', reason: 'sent anyway, the hub refuses it');
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test('the kit settings from control.ini (a refused value), direct copies with phones, T 500, the usbauto card', () async {
    final dir = await Directory.systemTemp.createTemp('p9-');
    final ini = File('${dir.path}${Platform.pathSeparator}control.ini');
    await ini.writeAsString('[venue]\nwifi_name = Σινέ Wi-Fi\nname = Θερινός Σινεμά\nurl = ftp://wrong\n\n[direct]\nmax_copies = 30\n');
    await start(['--control-ini', ini.path, '--direct', '--phones', '50', '--presentation-ms', '500', '--card', 'auto', '--lan-open']);
    try {
      final h = await sim.until(client, (h) => (h.direct?.copies ?? 0) >= 30 && h.usb.cardDecided == true);
      final rows = {for (final r in h.settings) r.key: r};
      expect(rows['venue.wifi_name']!.value, 'Σινέ Wi-Fi');
      expect(rows['venue.wifi_name']!.source, 'control.ini');
      expect(rows['venue.url']!.refused, isTrue);
      expect(rows['venue.url']!.value, 'http://ecoframes.gr', reason: 'the default is used');
      expect(rows['direct.max_copies']!.value, '30');
      expect(rows['lan_open']!.value, 'open');
      expect(h.direct!.full, isTrue, reason: '50 phones, room for 30');
      expect(h.direct!.refusedFull, greaterThan(0));
      expect(h.direct!.perBroadcast.fold(0, (a, b) => a + b), h.direct!.copies);
      expect(h.profile.presentationMs, 500);
      expect(h.profile.announcedMs, 468);
      expect(h.usb.port, 'USB-A port 1');
    } finally {
      await stop();
      await dir.delete(recursive: true);
    }
  }, skip: skip, timeout: t);

  test('the usbauto card before a laptop talked', () async {
    await start(['--card', 'auto', '--scenario', 'idle', '--lan-open']);
    try {
      final h = await sim.status(client);
      expect(h.usb.waitingForLaptop, isTrue);
      expect(h.usb.channels, 8, reason: 'provisionally the 8-channel card');
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);
}
