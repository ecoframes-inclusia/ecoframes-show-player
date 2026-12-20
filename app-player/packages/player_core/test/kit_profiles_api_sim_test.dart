// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Profiles panel's requests (P9) against tools/api_sim: the library listed, a file read with the
/// PIN, a profile made with the ported rules (show_profile.dart) saved, applied on air with the hub's
/// question and impact, deleted; the hub's own refusals as they come: a bad file (`INVALID` with its
/// line, the same message as the port's), a file for the other USB card (the card check's text), a
/// card that cannot be written (`NO_CARD`), show mode (`SHOW_MODE`), a hub without the library.
library;

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/api_sim_process.dart';

void main() {
  final skip = apiSimSkip();
  late ApiSim sim;
  late KitClient client;
  late KitControl control;
  final asked = <KitQuestion>[];
  var pins = <String>[];

  Future<void> start(List<String> args) async {
    sim = await ApiSim.start(args);
    client = KitClient(sim.base);
    asked.clear();
    pins = [];
    control = KitControl(client, log: (t, d) {});
  }

  Future<void> stop() async {
    client.close();
    await control.dispose();
    await sim.stop();
  }

  Future<KitOutcome> run(KitRequest r) => control.run(r, ask: (q) async {
        asked.add(q);
        return true;
      }, askPin: (why) async => pins.isEmpty ? null : pins.removeAt(0));

  const t = Timeout(Duration(seconds: 90));

  test('the library: list, read with the PIN, save a profile made here, apply it on air, delete it', () async {
    await start([]); // the PIN 246810
    try {
      final lib = await client.profiles();
      expect(lib.files.map((f) => f.name), contains('cinema.ini'));
      // reading a file needs the PIN (a file may hold a broadcast code)
      pins = ['246810'];
      final r = await control.readProfile('cinema.ini', askPin: (why) async => pins.isEmpty ? null : pins.removeAt(0));
      expect(r.error, isNull, reason: '${r.error}');
      final parsed = parseProfile(r.text!);
      expect(parsed.ok, isTrue, reason: 'the hub\'s file parses with the port: ${parsed.message}');
      // a profile made with the port: the default for this card with another name
      final p = defaultProfile('Θερινό', 4)..extraDelayMs = 20;
      expect(validateProfile(p), '');
      final text = serializeProfile(p);
      final save = await run(KitRequest.profile(KitCommand.profileSave, 'p9-test.ini', text: text));
      expect(save.kind, KitOutcomeKind.done, reason: '$save');
      expect(save.body['bytes'], utf8Bytes(text));
      expect((await client.profiles()).files.map((f) => f.name), contains('p9-test.ini'));
      // apply on air: the hub asks with what it interrupts
      final apply = await run(KitRequest.profile(KitCommand.profileApply, 'p9-test.ini'));
      expect(apply.kind, KitOutcomeKind.done, reason: '$apply');
      expect(asked.single, isA<HubQuestion>());
      expect((asked.single as HubQuestion).impact, isNotEmpty);
      final h = await sim.status(client);
      expect(h.profile.source, 'p9-test.ini');
      expect(h.profile.name, 'Θερινό');
      // the hub's file is the text we sent, byte for byte
      final back = await control.readProfile('p9-test.ini');
      expect(back.text, text);
      final del = await run(KitRequest.profile(KitCommand.profileDelete, 'cinema.ini'));
      expect(del.kind, KitOutcomeKind.done, reason: '$del');
      expect((await client.profiles()).files.map((f) => f.name), isNot(contains('cinema.ini')));
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test('the hub refuses a bad file with the line and the same message as the port', () async {
    await start(['--lan-open']);
    try {
      const bad = '[show]\nname = X\n\n[broadcast.1]\nenabled = true\nname = AB\nlang = eng\n';
      final local = parseProfile(bad);
      final r = await run(KitRequest.profile(KitCommand.profileSave, 'bad.ini', text: bad));
      expect(r.kind, KitOutcomeKind.refused);
      expect(r.code, 'INVALID');
      expect(local.ok, isFalse);
      expect(local.line, greaterThan(0));
      expect(r.body['line'], local.line, reason: 'the port finds the same line');
      expect(r.body['message'], local.message, reason: 'the port says what the hub says');
      expect(r.msg.code, 'kit.invalid_line');
      expect(r.message, 'Line ${local.line}: ${local.message}');
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test('a file for the other card: the hub\'s card check on apply; a both-cards file is taken', () async {
    await start(['--lan-open']); // the 4-channel card
    try {
      final eight = defaultProfile('Eight', 8);
      expect(checkCard(eight, 4), isNotEmpty);
      expect((await run(KitRequest.profile(KitCommand.profileSave, 'eight.ini', text: serializeProfile(eight)))).ok, isTrue);
      final a = await run(KitRequest.profile(KitCommand.profileApply, 'eight.ini'));
      expect(a.kind, KitOutcomeKind.refused);
      // P11k: show_profile.c says "this Inclusia has" since profile/inclusia-naming; api_sim (p4-ctl's)
      // and the kits not yet flashed still say "this hub has": either is the hub's own.
      expect(a.message, anyOf(contains(checkCard(eight, 4)), contains(checkCard(eight, 4).replaceFirst('this Inclusia has', 'this hub has'))),
          reason: 'the same words as the port\'s card check');
      final both = setOtherCard(eight, 4)!;
      expect(forCard(both, 4).ok, isTrue);
      expect((await run(KitRequest.profile(KitCommand.profileSave, 'both.ini', text: serializeProfile(both)))).ok, isTrue);
      final b = await run(KitRequest.profile(KitCommand.profileApply, 'both.ini'));
      expect(b.kind, KitOutcomeKind.done, reason: '$b');
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test('a card that cannot be written; show mode; a hub without the library', () async {
    await start(['--microsd-read-only', '--lan-open']);
    try {
      final r = await run(KitRequest.profile(KitCommand.profileSave, 'x.ini', text: serializeProfile(defaultProfile())));
      expect(r.code, 'NO_CARD');
      expect(r.message, 'The microSD card cannot be written (faulty card?): nothing is saved on it; replace the card.');
      expect((await sim.status(client)).microsdReadOnly, isTrue);
    } finally {
      await stop();
    }
    await start(['--lan-open']);
    try {
      expect((await run(const KitRequest(KitCommand.showModeOn))).ok, isTrue);
      final r = await run(KitRequest.profile(KitCommand.profileSave, 'x.ini', text: serializeProfile(defaultProfile())));
      expect(r.code, 'SHOW_MODE');
    } finally {
      await stop();
    }
    await start(['--no-profiles', '--lan-open']);
    try {
      await expectLater(client.profiles(), throwsA(isA<KitException>().having((e) => e.code, 'code', 'NOT_SUPPORTED')));
      expect((await sim.status(client)).features.profiles, isFalse);
      final copy = profileFromStatus((await client.status())['profile']);
      expect(validateProfile(copy), '', reason: 'a copy of the live profile is a valid profile');
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test('the log: recent lines and the whole text', () async {
    await start(['--lan-open']);
    try {
      expect((await run(KitRequest.volume(33))).ok, isTrue);
      final lines = await client.logLines(n: 50);
      expect(lines, isNotEmpty);
      expect(lines.any((l) => l.msg.contains('speaker volume 33')), isTrue);
      final text = await client.logText();
      expect(text, contains('speaker volume 33'));
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);
}
