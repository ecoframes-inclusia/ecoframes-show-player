// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// P12d (0.37.0, ADR-0027 point 4): DCPs. A folder with an ASSETMAP; dcp.py's info (and its estimate) as the item's
// record, a version file without its original version and an encrypted DCP refused in the tool's words; the
// conversion's progress, its copy and subtitles, a failure and a stop, through a stand-in of the script
// (test/fixtures/dcp/fake_dcp.py, whose answers are the real tool's on its tiny DCP); the engine and the pre-show
// check never let a DCP that is not converted play. With AURACAST_MEDIA_TOOLS set to media's tools/media, the real
// dcp.py reads, refuses and converts media's generated tiny DCPs (seconds each).
import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/api_sim_process.dart' show apiSimPython;
import 'fakes/fake_mpv.dart';
import 'tracks_support.dart' show compareRecognition, recogniseFixture;

const _fake = 'test/fixtures/dcp/fake_dcp.py';

Map<String, Object?> _fix(String n) => jsonDecode(File('test/fixtures/dcp/$n').readAsStringSync()) as Map<String, Object?>;

void main() {
  final py = apiSimPython();
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('dcp_test'));
  tearDown(() => dir.deleteSync(recursive: true));
  String at(String n) => '${dir.path}${Platform.pathSeparator}$n';

  test("rules 1.5: dcp.py's copy, its sound titled 'DCP channels ...', read as tracks.py reads it (HI on 7, VI-N on 8, never a name)", () async {
    final rules = TrackRules.load('test/fixtures/dcp/rules_1_5.json');
    final fix = _fix('dcp_copy_interop.mkv.json');
    final res = await recogniseFixture(rules, fix);
    expect(compareRecognition(res.toJson(), fix['expected']! as Map<String, Object?>, name: 'dcp copy'), isEmpty);
    expect([for (final t in res.audio) (t.role, t.channel)], [('original', null), ('hoh', 7), ('ad', 8)]);
    expect(res.audio.first.notes, contains(startsWith("title 'DCP channels L,R,C,LFE,Ls,Rs,HI,VI-N' lists the DCP's channels")));
    expect(rules.usableTitle('DCP channels L,R,C,LFE,Ls,Rs,HI,VI-N'), isNull);
    expect(rules.channelListTitle('DCP channels L,R,C'), ['L', 'R', 'C']);
  });

  test('a DCP folder; its bytes; where its copy goes', () {
    final d = Directory(at('Film_FTR'))..createSync();
    expect(isDcpFolder(d.path), isFalse);
    File('${d.path}${Platform.pathSeparator}ASSETMAP.xml').writeAsStringSync('<AssetMap/>');
    File('${d.path}${Platform.pathSeparator}picture.mxf').writeAsBytesSync(List.filled(1000, 0));
    expect(isDcpFolder(d.path), isTrue);
    expect(folderBytes(d.path), 1011);
    expect(dcpCopyPath(r'D:\dcp\Film_FTR\'), r'D:\dcp\Film_FTR.mkv');
    expect(isDcpFolder(at('none')), isFalse);
  });

  test('the record from dcp.py info: title, reels, rate, picture, sound, subtitles, the estimate; a VF without its OV', () {
    final r = DcpRecord.fromInfo(r'D:\dcp\interop', _fix('info_interop_estimate.json'), bytes: 3567713);
    expect([r.state, r.title, r.standard, r.kind, r.reels, r.fps, r.seconds, r.width, r.height, r.container, r.channels, r.audioLanguage],
        [DcpState.notConverted, 'Tiny_FTR_F_EN-EL_51-HI-VI_2K_DI_20261007_EF_IOP_OV', 'Interop', 'feature', 2, 24.0, 2.25, 400, 216, 'flat', 8, 'eng']);
    expect(r.labels, ['L', 'R', 'C', 'LFE', 'Ls', 'Rs', 'HI', 'VI-N']);
    expect([r.subtitles.single.language, r.subtitles.single.images], ['ell', 1]);
    expect([r.estimateS, r.estimateEncoder, r.altCodec, r.altEncoder, r.altS], [4.0, 'libx265', 'h264', 'h264_nvenc', 3.0]);
    expect(r.plays, isFalse);
    // 0.39.0 (P12f): the reels' lengths, for the intermission places at a reel boundary
    expect([r.reelFrames, r.reelStarts], [[24, 30], [1.0]]);
    final back = DcpRecord.fromJson(jsonDecode(jsonEncode(r.toJson())))!;
    expect(back.toJson(), r.toJson());
    expect(back.reelStarts, [1.0]);
    final done = r.copyWith(state: DcpState.converted, copy: 'interop.mkv', converted: '2026-10-07');
    expect([done.plays, DcpRecord.fromJson(done.toJson())!.copy], [true, 'interop.mkv']);
    final vf = DcpRecord.fromInfo(r'D:\dcp\vf', _fix('info_smpte_vf_alone.json'));
    expect(vf.state, DcpState.refused);
    expect(vf.message, startsWith('This DCP is a version file (VF): 1 of its assets (picture)'));
  });

  group('through the script', () {
    test('info; the encrypted DCP refused in its words', () async {
      final t = DcpTool(python: py!, script: _fake);
      final j = await t.info(at('Film_FTR'), estimate: true);
      expect((j['estimate']! as Map)['seconds'], 4);
      await expectLater(
          t.info(at('Film_encrypted')),
          throwsA(isA<DcpRefusal>()
              .having((e) => e.code, 'code', 4)
              .having((e) => e.state, 'state', DcpState.encrypted)
              .having((e) => e.message, 'message', startsWith('This DCP is encrypted'))));
    });

    test('convert: the progress, the copy and its subtitles; a failure; a VF; a stop (it resumes when run again)', () async {
      final t = DcpTool(python: py!, script: _fake);
      final events = <DcpEvent>[];
      final c = await t.convert(at('Film_FTR'), at('Film_FTR.mkv'), codec: 'h264', onEvent: events.add);
      expect(c.out, at('Film_FTR.mkv'));
      expect(File(c.tracksJson!).existsSync(), isTrue);
      expect([c.subtitles.single.language, File(c.subtitles.single.srt).existsSync()], ['ell', true]);
      final pc = [for (final e in events) if (e.event == 'progress' && e.stage == 'convert') e.percent];
      expect(pc.first, 10);
      expect(pc.last, 100);
      expect(events.where((e) => e.event == 'progress' && e.stage == 'convert').first.json['codec'], 'h264');
      await expectLater(t.convert(at('Film_fail'), at('x.mkv')), throwsA(isA<DcpRefusal>().having((e) => e.code, 'code', 1).having((e) => e.message, 'm', contains('JPEG 2000'))));
      await expectLater(t.convert(at('Film_vf'), at('y.mkv')), throwsA(isA<DcpRefusal>().having((e) => e.state, 'state', DcpState.refused)));
      // a stop: the run ends, said as interrupted
      final slow = DcpTool(python: py, script: _fake);
      final run = slow.convert(at('Film_slow'), at('z.mkv'), onEvent: (e) {
        if (e.event == 'progress' && e.stage == 'convert') slow.stop();
      });
      await expectLater(run, throwsA(isA<DcpRefusal>().having((e) => e.code, 'code', dcpExitInterrupted)));
      expect(slow.running, isFalse);
    });
  }, skip: py == null ? 'no Python' : false);

  test('the engine never loads a DCP folder (not converted, encrypted); its converted copy plays', () async {
    Directory(at('Film_FTR')).createSync();
    File(at('Film_FTR.mkv')).writeAsStringSync('x');
    final rec = DcpRecord.fromInfo('Film_FTR', _fix('info_interop_estimate.json'));
    final show = Show(title: 't', baseDir: dir.path, audio: const AudioConfig(output: AudioOutput.none, channels: 4), items: [
      ShowItem(id: 'a', film: 'Film_FTR', extra: {dcpKey: rec.toJson()}),
      ShowItem(id: 'b', film: 'Film_enc', extra: {dcpKey: const DcpRecord(folder: 'Film_enc', state: DcpState.encrypted).toJson()}),
      ShowItem(id: 'c', film: 'Film_FTR.mkv', extra: {dcpKey: rec.copyWith(state: DcpState.converted, copy: 'Film_FTR.mkv').toJson()}),
    ]);
    final mpv = FakeMpv();
    final ipc = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
    final engine = ShowEngine(show: show, audioCheckTimeout: const Duration(milliseconds: 300));
    addTearDown(() async {
      await engine.dispose();
      await ipc.close();
    });
    await engine.bind(ipc, reattached: false);
    await expectLater(engine.cue(0), throwsA(isA<EngineRefused>().having((e) => e.msg.code, 'code', 'engine.dcp_not_converted')));
    await expectLater(engine.cue(1), throwsA(isA<EngineRefused>().having((e) => e.msg.code, 'code', 'engine.dcp_encrypted')));
    await engine.cue(2);
    expect(mpv.props['path'], at('Film_FTR.mkv'));
  });

  test('the pre-show check fails a DCP that is not converted, and an encrypted one', () async {
    final show = ShowFile.parse(jsonEncode({
      'format': 'ecoframes-show',
      'version': 1,
      'title': 'Day 1',
      'items': [
        {'id': 'dcp', 'film': 'Film_FTR', 'dcp': DcpRecord.fromInfo('Film_FTR', _fix('info_interop_estimate.json')).toJson()},
        {'id': 'enc', 'film': 'Film_enc', 'dcp': const DcpRecord(folder: 'Film_enc', state: DcpState.encrypted).toJson()},
      ],
    }));
    expect(DcpRecord.of(show.items[0])!.estimateS, 4.0);
    final r = await PreShowChecks(system: OtherSystemProbe('linux'), mpvVersion: (_) async => null)
        .run(PreShowInput(show: show, now: DateTime.utc(2026, 10, 7, 12)));
    final dcp = r.where((x) => x.id == 'film:dcp').single;
    expect([dcp.status, dcp.detailMsg.code], [CheckStatus.fail, 'check.film.dcp']);
    expect(dcp.detailMsg.en, 'a DCP, not converted yet: about 0.0 h here');
    expect(r.where((x) => x.id == 'film:enc').single.detailMsg.code, 'check.film.dcp_encrypted');
  });

  test("media's dcp.py itself (AURACAST_MEDIA_TOOLS): its tiny DCPs read, the encrypted one refused, the Interop one converted", () async {
    final tool = (await DcpTool.find())!;
    final media = File(tool.script).parent.path;
    final made = await Process.run(tool.python, ['-I', '$media${Platform.pathSeparator}dcp_fixtures.py', dir.path]);
    expect(made.exitCode, 0, reason: '${made.stderr}');
    final interop = at('interop');
    expect(isDcpFolder(interop), isTrue);
    final j = await tool.info(interop, estimate: true);
    final r = DcpRecord.fromInfo(interop, j, bytes: folderBytes(interop));
    expect([r.standard, r.reels, r.channels, r.subtitles.single.language], ['Interop', 2, 8, 'ell']);
    expect(r.estimateS, greaterThan(0));
    await expectLater(tool.info(at('encrypted')), throwsA(isA<DcpRefusal>().having((e) => e.code, 'code', 4)));
    final events = <DcpEvent>[];
    final c = await tool.convert(interop, dcpCopyPath(interop), onEvent: events.add);
    expect(File(c.out).existsSync(), isTrue);
    expect(File(c.tracksJson!).existsSync(), isTrue);
    expect(c.subtitles.single.language, 'ell');
    expect(events.any((e) => e.event == 'stage' && e.stage == 'hash'), isTrue);
  },
      skip: Platform.environment['AURACAST_MEDIA_TOOLS'] == null || findMediaScript('dcp.py') == null || findFfmpegTool('ffmpeg') == null
          ? "set AURACAST_MEDIA_TOOLS to media's tools/media with dcp.py (and ffmpeg)"
          : false,
      timeout: const Timeout(Duration(minutes: 5)));
}
