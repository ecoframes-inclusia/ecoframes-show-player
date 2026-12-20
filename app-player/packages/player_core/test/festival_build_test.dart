// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The festival build (P7, the design notes of the player "Festival build"): which mpv the player starts (next
/// to the app, the show file's `mpv`, the pinned folders), the show file's `mpv` key, and the
/// pre-show check that it is the pinned show build.
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

void main() {
  group('chooseMpv', () {
    const exeDir = r'D:\ShowPlayer\app';
    bool none(String _) => false;

    test('the order: --mpv, next to the app, the show file, AURACAST_MPV, the pinned folders, the PATH', () {
      final all = {
        r'D:\ShowPlayer\app\mpv\mpv.exe',
        r'D:\ShowPlayer\app\mpv.exe',
        r'C:\tools\mpv-0.40.0\mpv.exe',
        r'C:\mpv-0.40.0\mpv.exe',
      };
      final env = {'AURACAST_MPV': r'E:\other\mpv.exe'};
      MpvChoice pick({String? cl, String? show, Set<String>? exists, Map<String, String>? e}) => chooseMpv(
          commandLine: cl, exeDir: exeDir, showFile: show, env: e ?? env, exists: (p) => (exists ?? all).contains(p), windows: true);

      expect(pick(cl: r'X:\mpv.exe', show: r'S:\mpv.exe').toJson(), {'path': r'X:\mpv.exe', 'source': 'command_line'});
      expect(pick(show: r'S:\mpv.exe').toJson(), {'path': r'D:\ShowPlayer\app\mpv\mpv.exe', 'source': 'bundled'});
      expect(pick(show: r'S:\mpv.exe', exists: all.difference({r'D:\ShowPlayer\app\mpv\mpv.exe'})).path, r'D:\ShowPlayer\app\mpv.exe');
      final noBundle = all.difference({r'D:\ShowPlayer\app\mpv\mpv.exe', r'D:\ShowPlayer\app\mpv.exe'});
      expect(pick(show: r'S:\mpv.exe', exists: noBundle).toJson(), {'path': r'S:\mpv.exe', 'source': 'show_file'});
      expect(pick(exists: noBundle).toJson(), {'path': r'E:\other\mpv.exe', 'source': 'environment'});
      expect(pick(exists: noBundle, e: const {}).toJson(), {'path': r'C:\tools\mpv-0.40.0\mpv.exe', 'source': 'pinned'});
      expect(pick(exists: {r'C:\mpv-0.40.0\mpv.exe'}, e: const {}).path, r'C:\mpv-0.40.0\mpv.exe');
      expect(pick(exists: const {}, e: const {}).toJson(), {'path': 'mpv.exe', 'source': 'path'});
    });

    test('empty values count as none; a trailing separator on the app folder; macOS and Linux names', () {
      expect(chooseMpv(commandLine: '', exeDir: '', showFile: '', env: const {'AURACAST_MPV': ''}, exists: none, windows: true).source,
          MpvSource.path);
      expect(chooseMpv(exeDir: '$exeDir\\', env: const {}, exists: (p) => p == r'D:\ShowPlayer\app\mpv\mpv.exe', windows: true).path,
          r'D:\ShowPlayer\app\mpv\mpv.exe');
      expect(chooseMpv(exeDir: '/opt/show-player', env: const {}, exists: (p) => p == '/opt/show-player/mpv/mpv', windows: false).toJson(),
          {'path': '/opt/show-player/mpv/mpv', 'source': 'bundled'});
      expect(chooseMpv(env: const {}, exists: none, windows: false).path, 'mpv');
    });

    test('defaultMpvPath stays what it was without a package (AURACAST_MPV, the pinned folders, the PATH)', () {
      final env = Platform.environment['AURACAST_MPV'];
      final want = env != null && env.isNotEmpty
          ? env
          : Platform.isWindows
              ? ([r'C:\tools\mpv-0.40.0\mpv.exe', r'C:\mpv-0.40.0\mpv.exe'].where((p) => File(p).existsSync()).firstOrNull ?? 'mpv.exe')
              : 'mpv';
      expect(defaultMpvPath(), want);
    });
  });

  group("the show file's mpv", () {
    String file(Object? mpv) => jsonEncode({'format': 'ecoframes-show', 'version': 1, 'mpv': ?mpv, 'items': const <Object?>[]});

    test('none by default; text as given; resolved against the show folder', () {
      expect(ShowFile.parse(file(null)).mpv, isNull);
      expect(ShowFile.parse(file(null)).mpvResolved, isNull);
      final abs = ShowFile.parse(file(r'C:\mpv-0.40.0\mpv.exe'), baseDir: r'D:\shows');
      expect(abs.mpv, r'C:\mpv-0.40.0\mpv.exe');
      expect(abs.mpvResolved, r'C:\mpv-0.40.0\mpv.exe');
      final rel = ShowFile.parse(file('mpv/mpv.exe'), baseDir: r'D:\shows');
      expect(rel.mpvResolved, 'D:\\shows${Platform.pathSeparator}mpv/mpv.exe');
    });

    test('its problems', () {
      List<String> problems(Object? v) {
        try {
          ShowFile.parse(file(v));
          return const [];
        } on ShowFileException catch (e) {
          return e.problems;
        }
      }

      expect(problems(''), ['mpv: must not be empty (use null for none)']);
      expect(problems(3), ['mpv: 3 must be text or null']);
    });

    test('written back, kept by copyWith and a rehearsal; an old file without it stays without it', () {
      final s = ShowFile.parse(file(r'C:\mpv-0.40.0\mpv.exe'));
      expect(jsonDecode(ShowFile.encode(s))['mpv'], r'C:\mpv-0.40.0\mpv.exe');
      expect(s.copyWith(title: 'x').mpv, s.mpv);
      expect(s.forRehearsal().mpv, s.mpv);
      expect((jsonDecode(ShowFile.encode(ShowFile.parse(file(null)))) as Map).containsKey('mpv'), isFalse);
    });

    test('Save as moves a relative mpv path with the show', () async {
      final dir = await Directory.systemTemp.createTemp('mpv_key');
      addTearDown(() => dir.delete(recursive: true));
      final sep = Platform.pathSeparator;
      final from = '${dir.path}${sep}a${sep}day.show.json';
      final to = '${dir.path}${sep}b${sep}day.show.json';
      await Directory('${dir.path}${sep}a').create();
      await Directory('${dir.path}${sep}b').create();
      File(from).writeAsStringSync(file('tools/mpv.exe'));
      final saved = ShowEditor.saveAsSync(from, to, const {});
      expect(saved.mpvResolved!.replaceAll('\\', '/'), '${dir.path}${sep}a${sep}tools/mpv.exe'.replaceAll('\\', '/'));
    });
  });

  group('the pre-show check of the mpv', () {
    final show = Show(title: 't', baseDir: Directory.systemTemp.path);
    Future<CheckResult> check(MpvChoice c, String? version) async {
      final r = await PreShowChecks(system: OtherSystemProbe('linux'), mpvVersion: (_) async => version)
          .run(PreShowInput(show: show, now: DateTime.utc(2026, 10, 1, 16), mpv: c));
      return r.singleWhere((x) => x.id == 'mpv');
    }

    test('the pinned build passes and says where it came from', () async {
      final r = await check(const MpvChoice(r'D:\ShowPlayer\app\mpv\mpv.exe', MpvSource.bundled), 'mpv v0.40.0 Copyright © 2000-2025');
      expect(r.status, CheckStatus.pass);
      expect(r.section, CheckSection.sound);
      expect(r.detail, r'mpv v0.40.0, next to the app: D:\ShowPlayer\app\mpv\mpv.exe');
      expect(r.detailMsg.code, 'check.mpv.ok');
      expect(r.detailMsg.args['source'], 'bundled');
    });

    test('another version fails with the fix; an mpv that does not start fails', () async {
      final other = await check(const MpvChoice('mpv.exe', MpvSource.path), 'mpv v0.41.0 Copyright © 2000-2025');
      expect(other.status, CheckStatus.fail);
      expect(other.detailMsg.code, 'check.mpv.other_version');
      expect(other.detail, contains('#18516'));
      expect(other.fix, contains('Start Show Player'));
      final none = await check(const MpvChoice(r'S:\missing\mpv.exe', MpvSource.showFile), null);
      expect(none.status, CheckStatus.fail);
      expect(none.detail, r'''mpv cannot be started: S:\missing\mpv.exe (the show file's "mpv")''');
    });

    test('P11r: a 16-channel show needs the patched build (PROVENANCE.txt next to its mpv.exe)', () async {
      final dir = await Directory.systemTemp.createTemp('mpv16');
      addTearDown(() => dir.delete(recursive: true));
      final sep = Platform.pathSeparator;
      final exe = '${dir.path}${sep}mpv.exe';
      final show16 = Show(title: 't', baseDir: dir.path, audio: const AudioConfig(channels: 16));
      Future<CheckResult> check16() async {
        final r = await PreShowChecks(system: OtherSystemProbe('linux'), mpvVersion: (_) async => 'mpv v0.40.0 Copyright')
            .run(PreShowInput(show: show16, now: DateTime.utc(2026, 10, 6, 16), mpv: MpvChoice(exe, MpvSource.showFile)));
        return r.singleWhere((x) => x.id == 'mpv');
      }

      final pinned = await check16();
      expect(pinned.status, CheckStatus.fail);
      // (0.46.1, P12r: one plain message for any card of more than 8 channels, p12r_mpv16_test.dart)
      expect(pinned.detailMsg.code, 'check.mpv.wide');
      expect(pinned.detail, contains('has 16 channels, but this mpv can open at most 8'));
      expect(pinned.fix, contains('tools/mpv16'));
      File('${dir.path}${sep}PROVENANCE.txt').writeAsStringSync('some other build\n');
      expect((await check16()).status, CheckStatus.fail);
      File('${dir.path}${sep}PROVENANCE.txt')
          .writeAsStringSync('mpv 0.40.0 patched for 16-channel WASAPI exclusive (app-player/tools/mpv16, P11r)\nbuilt: x\n');
      final patched = await check16();
      expect(patched.status, CheckStatus.pass);
      expect(patched.detailMsg.code, 'check.mpv.ok16');
      expect(patched.detail, contains('patched for 16 channels'));
      // The 4- and 8-channel shows do not ask for it.
      final r8 = await PreShowChecks(system: OtherSystemProbe('linux'), mpvVersion: (_) async => 'mpv v0.40.0 Copyright')
          .run(PreShowInput(show: show, now: DateTime.utc(2026, 10, 6, 16), mpv: MpvChoice(exe, MpvSource.showFile)));
      expect(r8.singleWhere((x) => x.id == 'mpv').detailMsg.code, 'check.mpv.ok');
    });

    test('no mpv given: no check (older callers)', () async {
      final r = await PreShowChecks(system: OtherSystemProbe('linux'), mpvVersion: (_) async => fail('not asked'))
          .run(PreShowInput(show: show, now: DateTime.utc(2026, 10, 1, 16)));
      expect(r.where((x) => x.id == 'mpv'), isEmpty);
    });
  });

  group('readMpvVersion', () {
    const pinned = r'C:\tools\mpv-0.40.0\mpv.exe';
    final have = Platform.isWindows && File(pinned).existsSync();

    test('the pinned mpv says mpv v0.40.0 (through mpv.com)', () async {
      expect(await readMpvVersion(pinned), startsWith('mpv v0.40.0 '));
    }, skip: have ? false : 'the pinned mpv is not installed', tags: ['mpv']);

    test('a missing mpv: null', () async {
      expect(await readMpvVersion(r'C:\nowhere\mpv.exe'), isNull);
    });
  });
}
