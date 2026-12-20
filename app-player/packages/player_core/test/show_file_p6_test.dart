// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The show file's P6 key `projector.pjlink` (the design notes of the player "Projector"): parsed with its
/// defaults, its problems, written back with unknown keys kept, not part of the projector's
/// equality (no mpv restart), and edited through Show settings (SettingsDraft).
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

String file(Map<String, Object?>? pjlink, {Map<String, Object?> projector = const {}}) => jsonEncode({
      'format': 'ecoframes-show',
      'version': 1,
      'projector': {...projector, 'pjlink': ?pjlink},
      'items': const <Object?>[],
    });

List<String> problems(Map<String, Object?> pjlink) {
  try {
    ShowFile.parse(file(pjlink));
    return const [];
  } on ShowFileException catch (e) {
    return e.problems;
  }
}

void main() {
  test('none by default', () {
    expect(ShowFile.parse(file(null)).projector.pjlink, isNull);
    expect(const Show().projector.pjlink, isNull);
  });

  test('the host alone: the defaults', () {
    final p = ShowFile.parse(file({'host': '192.168.1.50'})).projector.pjlink!;
    expect(p, const PjlinkConfig(host: '192.168.1.50'));
    expect((p.port, p.password, p.powerOnAtArm, p.timeoutMs, p.pollS), (4352, null, false, 5000, 10));
    expect(p.timeout, const Duration(seconds: 5));
    expect(p.pollInterval, const Duration(seconds: 10));
  });

  test('every key', () {
    final p = ShowFile.parse(file({
      'host': 'projector.hall',
      'port': 4353,
      'password': 'JBMIA-1',
      'power_on_at_arm': true,
      'timeout_ms': 1500,
      'poll_s': 30,
      'note': 'the Epson in hall 1',
    })).projector.pjlink!;
    expect(p, const PjlinkConfig(host: 'projector.hall', port: 4353, password: 'JBMIA-1', powerOnAtArm: true, timeoutMs: 1500, pollS: 30));
    expect(p.extra, {'note': 'the Epson in hall 1'});
    expect(p.toString(), isNot(contains('JBMIA-1')));
  });

  test('problems name the field, never the password', () {
    expect(problems({}), [contains('projector.pjlink.host: missing')]);
    expect(problems({'host': ''}), [contains('projector.pjlink.host: must not be empty')]);
    expect(problems({'host': '10.0.0.5:4352'}), isEmpty, reason: 'IPv6-style colons are allowed; the port is its own key');
    expect(problems({'host': 'hall 1'}), [contains('projector.pjlink.host: "hall 1" must be an IP address or a name')]);
    expect(problems({'host': 'h', 'port': 0}), [contains('projector.pjlink.port: 0 must be a whole number 1..65535')]);
    expect(problems({'host': 'h', 'power_on_at_arm': 'yes'}), [contains('projector.pjlink.power_on_at_arm')]);
    expect(problems({'host': 'h', 'timeout_ms': 100}), [contains('projector.pjlink.timeout_ms')]);
    expect(problems({'host': 'h', 'poll_s': 1}), [contains('projector.pjlink.poll_s')]);
    for (final bad in ['x' * 33, 'with space', '', 1234]) {
      final p = problems({'host': 'h', 'password': bad});
      expect(p, [contains('projector.pjlink.password: must be text of 1..32 plain characters')]);
      if (bad is String && bad.isNotEmpty) expect(p.single, isNot(contains(bad)));
    }
    expect(problems({'host': 'h', 'password': null}), isEmpty);
    expect(() => ShowFile.parse(jsonEncode({'format': 'ecoframes-show', 'version': 1, 'projector': {'pjlink': 'x'}})),
        throwsA(isA<ShowFileException>().having((e) => e.problems, 'problems', [contains('projector.pjlink: must be an object')])));
  });

  test('written back with its unknown keys; other projector keys kept', () {
    final show = ShowFile.parse(file({'host': '10.0.0.5', 'password': 'pw', 'note': 'n'}, projector: {'screen': 1, 'lens': 'x'}));
    final again = ShowFile.parse(ShowFile.encode(show));
    expect(again.projector.pjlink, show.projector.pjlink);
    expect(again.projector.pjlink!.extra, {'note': 'n'});
    expect(again.projector.extra, {'lens': 'x'});
    expect(again.projector.screen, 1);
    final json = jsonDecode(ShowFile.encode(show)) as Map<String, Object?>;
    expect((json['projector'] as Map)['pjlink'], {'note': 'n', 'host': '10.0.0.5', 'port': 4352, 'password': 'pw', //
      'power_on_at_arm': false, 'timeout_ms': 5000, 'poll_s': 10});
    expect((jsonDecode(ShowFile.encode(const Show())) as Map)['projector'], isNot(contains('pjlink')));
  });

  test('the projector\'s equality ignores pjlink (no mpv restart); a rehearsal keeps it', () {
    const a = ProjectorConfig(screen: 1);
    const b = ProjectorConfig(screen: 1, pjlink: PjlinkConfig(host: '10.0.0.5'));
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(b.copyWith(fullscreen: false).pjlink, b.pjlink);
    expect(b.copyWith(noPjlink: true).pjlink, isNull);
    final show = const Show(projector: b).forRehearsal();
    expect(show.projector.pjlink, b.pjlink);
    expect(show.projector.fullscreen, isFalse);
  });

  group('Show settings (SettingsDraft)', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('pjlink-settings'));
    tearDown(() => dir.deleteSync(recursive: true));

    String write(Map<String, Object?> root) {
      final f = File('${dir.path}${Platform.pathSeparator}s.show.json')..writeAsStringSync(ShowFile.encodeRaw(root));
      return f.path;
    }

    Map<String, Object?> base(Map<String, Object?>? pjlink) =>
        jsonDecode(file(pjlink, projector: {'screen': 1})) as Map<String, Object?>;

    test('none: nothing written until a host is given', () {
      final d = SettingsDraft.fromRoot(base(null));
      expect(d['projector.pjlink.host'], isNull);
      d.set('title', 'x');
      expect(d.changes, {'title': 'x'});
      expect(d.problems, isEmpty);
    });

    test('a host given: a new pjlink object; an empty password = none', () {
      final d = SettingsDraft.fromRoot(base(null))
        ..set('projector.pjlink.host', '10.0.0.5')
        ..set('projector.pjlink.password', '')
        ..set('projector.pjlink.power_on_at_arm', true);
      expect(d.problems, isEmpty);
      final root = EditSettings(d.changes).applyTo(base(null));
      final show = ShowFile.parse(jsonEncode(root));
      expect(show.projector.pjlink, const PjlinkConfig(host: '10.0.0.5', powerOnAtArm: true));
      expect(show.projector.screen, 1);
    });

    test('changed: the other keys of the object stay (timeout_ms, poll_s, unknown)', () {
      final orig = base({'host': '10.0.0.5', 'password': 'old', 'timeout_ms': 1500, 'poll_s': 30, 'note': 'n'});
      final d = SettingsDraft.fromRoot(orig);
      expect(d['projector.pjlink.host'], '10.0.0.5');
      expect(d['projector.pjlink.port'], 4352);
      expect(d['projector.pjlink.password'], 'old');
      expect(d['projector.pjlink.power_on_at_arm'], false);
      d.set('projector.pjlink.password', 'new1');
      expect(d.changes, {
        'projector': {
          'pjlink': {'password': 'new1'},
        },
      });
      final path = write(orig);
      final show = ShowEditor.editFileSync(path, EditSettings(d.changes)).after;
      expect(show.projector.pjlink,
          const PjlinkConfig(host: '10.0.0.5', password: 'new1', timeoutMs: 1500, pollS: 30));
      expect(show.projector.pjlink!.extra, {'note': 'n'});
      // An emptied password removes it.
      final d2 = SettingsDraft.fromRoot(ShowFile.readRawSync(path))..set('projector.pjlink.password', '');
      expect(ShowEditor.editFileSync(path, EditSettings(d2.changes)).after.projector.pjlink!.password, isNull);
    });

    test('the host emptied: the pjlink object goes', () {
      final orig = base({'host': '10.0.0.5', 'poll_s': 30});
      final d = SettingsDraft.fromRoot(orig)..set('projector.pjlink.host', '');
      final path = write(orig);
      final r = ShowEditor.editFileSync(path, EditSettings(d.changes));
      expect(r.after.projector.pjlink, isNull);
      expect(r.after.projector.screen, 1);
      expect((ShowFile.readRawSync(path)['projector'] as Map).containsKey('pjlink'), isFalse);
    });

    test('a bad port is a problem by its field', () {
      final d = SettingsDraft.fromRoot(base(null))
        ..set('projector.pjlink.host', '10.0.0.5')
        ..set('projector.pjlink.port', 70000);
      expect(d.problems, [contains('projector.pjlink.port')]);
    });
  });
}
