// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The recogniser (P11l) with the real tools: ffprobe and ffmpeg (C:\Program Files\ffmpeg, or the
/// PATH) and the pinned mpv (C:\tools\mpv, read only), against tools/media/tracks.py itself
/// (a local folder Python) on media's test set on D: (read only; skipped when the USB drive is not
/// there, as the chain simulation is) and on small films made here with ffmpeg in the build root.
///
/// - Dart (ffprobe + ffmpeg) = tracks.py `probe --sound off` on every synthetic film, the sidecar
///   folder and IETF's test5.mkv: every field of every track (tracks_support.dart).
/// - media's own truth checks of test_tracks.py section 3, on the Dart answer.
/// - The mpv fallback (no ffprobe on the laptop): the same roles, kinds and languages as ffprobe on a
///   fully tagged MKV and an MP4, and a note that mpv cannot see some flags.
@Tags(['mpv'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import '../tracks_support.dart';

String? _mpv() {
  final env = Platform.environment['AURACAST_MPV'];
  if (env != null && File(env).existsSync()) return env;
  const pinned = r'C:\tools\mpv-0.40.0\mpv.exe';
  return File(pinned).existsSync() ? pinned : null;
}

String? _python() {
  final env = Platform.environment['AURACAST_PYTHON'];
  if (env != null && File(env).existsSync()) return env;
  const p = r'C:\tools\python\python.exe';
  return File(p).existsSync() ? p : null;
}

const _syn = r'D:\test-films\synthetic';
const _dl = r'D:\test-films\downloads';
final _sep = Platform.pathSeparator;

/// tools/media of this checkout, or AURACAST_MEDIA_TOOLS (another copy, e.g. media's branch from git
/// archive, to check a train before it is merged; make_track_fixtures.py reads the same variable).
String _mediaTools() {
  final env = Platform.environment['AURACAST_MEDIA_TOOLS'];
  if (env != null && File('$env${_sep}tracks.py').existsSync()) return env;
  return '${repoRoot()}${_sep}tools${_sep}media';
}

/// tracks.py's JSON for [args] (`probe FILM --sound off --json ...`).
Future<Map<String, Object?>> _tracksPy(String python, List<String> args) async {
  final script = '${_mediaTools()}${_sep}tracks.py';
  final r = await Process.run(python, [script, 'probe', ...args, '--sound', 'off', '--json'],
      environment: {'PYTHONIOENCODING': 'utf-8', 'AURACAST_LID_PYTHON': ''}, stdoutEncoding: utf8, stderrEncoding: utf8);
  if (r.exitCode != 0) throw StateError('tracks.py ${args.join(' ')}: ${r.stderr}');
  return jsonDecode('${r.stdout}') as Map<String, Object?>;
}

/// The rules the Dart port computes (player_core's recogniser = tracks_rules.json 1.11, lang_text.dart,
/// owner_files.dart; 0.51.0, P17).
const _portRules = (1, 11);

/// Against a tracks.py of rules newer than the port, the subtitles' text evidence the port may not
/// compute (`language_reasons`, `notes`, the `language_confidence` the text raises; and where the newer
/// rules read another kind from the text, that kind's evidence, printed) is left out; roles, languages,
/// statuses, the other kinds and every older field are still compared.
const _textEvidence19 = {'language_reasons', 'notes', 'language_confidence'};

(int, int) _rulesVersion(TrackRules r) {
  final m = RegExp(r'^(\d+)\.(\d+)').firstMatch(r.version);
  return m == null ? _portRules : (int.parse(m.group(1)!), int.parse(m.group(2)!));
}

bool _newerThanPort(TrackRules r) {
  final (a, b) = _rulesVersion(r);
  return a > _portRules.$1 || (a == _portRules.$1 && b > _portRules.$2);
}

/// [compareRecognition], without the subtitles' 1.9 text evidence when [rules] are newer than the port.
List<String> _comparePort(Map<String, Object?> dart, Map<String, Object?> py, TrackRules rules, {String name = ''}) {
  if (!_newerThanPort(rules)) return compareRecognition(dart, py, name: name);
  final ds = (dart['subtitles']! as List).cast<Map<String, Object?>>();
  final ps = (py['subtitles']! as List).cast<Map<String, Object?>>();
  // 1.9 also reads the kind from the text (SDH by its own share of sound tags and speaker labels): where
  // the kind differs, its evidence is left out too, and said.
  final kindFromText = <int>{
    for (var i = 0; i < ds.length && i < ps.length; i++)
      if (ds[i]['kind'] != ps[i]['kind'])
        if (_note('$name subtitles[$i]: kind ${ds[i]['kind']} (port) vs ${ps[i]['kind']} (tracks.py ${rules.version}), not compared')) i,
  };
  Map<String, Object?> strip(Map<String, Object?> m) => {
        ...m,
        'subtitles': [
          for (final (i, s) in (m['subtitles']! as List).cast<Map<String, Object?>>().indexed)
            {
              for (final e in s.entries)
                if (!_textEvidence19.contains(e.key) && !(kindFromText.contains(i) && _kindEvidence19.contains(e.key))) e.key: e.value
            },
        ],
      };
  return compareRecognition(strip(dart), strip(py), name: name);
}

const _kindEvidence19 = {'kind', 'confidence', 'reasons', 'candidates'};

bool _note(String s) {
  // ignore: avoid_print
  print(s);
  return true;
}

/// The tag sets of tools/media/fixtures.py (FULL and its MP4 cut): (language, title, disposition).
const _full = [
  ('eng', 'Original version (English)', 'default+original'),
  ('ell', 'Ελληνικά - μεταγλώττιση', 'dub'),
  ('ell', 'Ακουστική περιγραφή / Audio description', 'visual_impaired'),
  ('ell', 'Παιδικό / Kids', '0'),
  ('ell', 'Hard of hearing - clear dialogue', 'hearing_impaired'),
  ('ell', 'Εύληπτη εκδοχή / Easy to understand', '0'),
];
const _subs = [
  ('ell', 'Ελληνικά', 'default', ['Καλησπέρα σας.', 'Αυτοί είναι ελληνικοί υπότιτλοι.']),
  ('eng', 'English', '0', ['Good evening.', 'These are English subtitles.']),
  ('ell', 'Ελληνικά SDH', 'hearing_impaired', ['[ΑΠΑΛΗ ΜΟΥΣΙΚΗ]', 'ΓΙΑΝΝΗΣ: Καλησπέρα σας. [ΠΟΡΤΑ ΚΛΕΙΝΕΙ]']),
  ('eng', 'English (forced)', 'forced', ['[Sign: EXIT]', '(speaking Italian) Where is the station?']),
];

/// A 4 s film tagged as fixtures.py's tag_films does, in the build root.
Future<String> _tagFilm(String ffmpeg, String name, int audioTracks) async {
  final root = Platform.environment['AURACAST_BUILD_ROOT'];
  final dir = Directory(root != null ? '$root${_sep}media${_sep}player-it-p11l' : '${Directory.systemTemp.path}${_sep}player-it-p11l');
  await dir.create(recursive: true);
  final path = '${dir.path}$_sep$name';
  if (File(path).existsSync()) return path;
  final mp4 = name.endsWith('.mp4');
  final args = <String>['-f', 'lavfi', '-i', 'testsrc2=size=160x90:rate=24:duration=4'];
  for (var k = 0; k < audioTracks; k++) {
    args.addAll(['-f', 'lavfi', '-i', 'sine=f=${300 + 100 * k}:r=48000:d=4']);
  }
  for (var k = 0; k < _subs.length; k++) {
    final srt = File('${dir.path}$_sep$name.sub$k.srt');
    final b = StringBuffer();
    for (var i = 0; i < _subs[k].$4.length; i++) {
      b.write('${i + 1}\n00:00:0${i + 1},000 --> 00:00:0${i + 1},500\n${_subs[k].$4[i]}\n\n');
    }
    srt.writeAsStringSync(b.toString());
    args.addAll(['-i', srt.path]);
  }
  args.addAll(['-map', '0:v']);
  for (var k = 0; k < audioTracks; k++) {
    args.addAll(['-map', '${k + 1}:a']);
  }
  for (var k = 0; k < _subs.length; k++) {
    args.addAll(['-map', '${audioTracks + 1 + k}:s']);
  }
  args.addAll(['-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', mp4 ? 'aac' : 'flac', '-ac', '2', '-c:s', mp4 ? 'mov_text' : 'srt']);
  for (var k = 0; k < _subs.length; k++) {
    args.addAll(['-metadata:s:s:$k', 'language=${_subs[k].$1}', '-metadata:s:s:$k', 'title=${_subs[k].$2}', '-disposition:s:$k', _subs[k].$3]);
  }
  for (var k = 0; k < audioTracks; k++) {
    final (lang, title, disp) = _full[k];
    args.addAll(['-metadata:s:a:$k', 'language=$lang', '-metadata:s:a:$k', 'title=$title', '-disposition:a:$k', disp]);
  }
  final r = await Process.run(ffmpeg, ['-v', 'error', '-nostdin', '-y', ...args, path]);
  if (r.exitCode != 0) throw StateError('ffmpeg $name: ${r.stderr}');
  return path;
}

void main() {
  final tools = Platform.environment['AURACAST_MEDIA_TOOLS'];
  final rules = tools != null && File('$tools${_sep}tracks_rules.json').existsSync()
      ? TrackRules.load('$tools${_sep}tracks_rules.json')
      : repoRules();
  final ffprobe = findFfmpegTool('ffprobe');
  final ffmpeg = findFfmpegTool('ffmpeg');
  final mpv = _mpv();
  final python = _python();
  final haveD = Directory(_syn).existsSync();
  final noTools = ffprobe == null || ffmpeg == null ? 'ffprobe/ffmpeg not found' : null;
  final dSkip = noTools ?? (haveD ? null : 'the test set on D: is not there (USB drive)');
  // tracks.py's rules exactly, as the app reads films (the parity tests).
  final ff = FilmTrackReader(rules: rules, ffprobe: ffprobe, ffmpeg: ffmpeg);

  /// tracks.py's answer for [path] and check_film.py's report (both languages), line for line.
  Future<void> sameAsTracksPy(String path) async {
    final name = baseName(path);
    final dart = await ff.read(path);
    final py = await _tracksPy(python!, [path]);
    expect(_comparePort(dart.toJson(), py, rules, name: name), isEmpty);
    // Rules newer than the port (see _textEvidence19): where tracks.py's text evidence changed a subtitle
    // (a confidence the text raised drops a "please confirm" line), its report is not the port's to match.
    if (_newerThanPort(rules) && compareRecognition(dart.toJson(), py, name: name).isNotEmpty) {
      // ignore: avoid_print
      print('$name: tracks.py is rules ${rules.version}, its text evidence differs from the port: report not compared');
      return;
    }
    final r = await Process.run(python, ['${_mediaTools()}${_sep}tracks.py', 'check', path, '--sound', 'off', '--lang', 'both'],
        environment: {'PYTHONIOENCODING': 'utf-8', 'AURACAST_LID_PYTHON': ''}, stdoutEncoding: utf8);
    final lines = '${r.stdout}'.replaceAll('\r\n', '\n').trimRight().split('\n');
    // The player writes check_film.py 1.2's report (P11p): a checkout whose media tools are still 1.1
    // (the rules without version_priority) is compared on the recognition only.
    if (rules.r['version_priority'] == null) {
      // ignore: avoid_print
      print('$name: the repo\'s check_film.py is rules ${rules.version}: its report is not compared (P11p writes 1.2\'s)');
      return;
    }
    // check_film.py 1.2 measures every version's loudness (ffmpeg): the player measures the same plan
    // with the same graph and reads its log (a tracks.py of rules 1.1 does not).
    final loud = lines.any((l) => l.contains('loudness as heard'));
    final log = loud ? await measureLoudnessLog(ffmpeg!, checkPlan(dart, rules), rules) : null;
    // check_film.py 1.3 says the file's sizes (ffprobe, the packets where the file does not say them)
    final sizes = lines.any((l) => l.contains('/ size ')) ? await readFileSizes(ffprobe!, path, dart.probe!) : null;
    final report = checkFilmReport(dart, rules, loudnessLog: log, sizes: sizes);
    expect(report.lines, lines, reason: name);
    expect(report.ready, r.exitCode == 0, reason: name);
  }

  group("media's test set on D: (read only)", () {
    const films = [
      't1_full_tags.mkv', 't2_mov_pcm.mov', 't3_mp4_aac.mp4', 't4_titles_only.mkv', 't5_untagged_shuffled.mkv', //
      't6_conflicting.mkv', 's1_subs.mkv', 's2_subs.mp4', 's3_subs.mov',
    ];
    for (final f in films) {
      test('$f: the same answer as tracks.py', () async {
        await sameAsTracksPy('$_syn$_sep$f');
      }, skip: dSkip ?? (python == null ? 'no Python for tracks.py' : null));
    }
    test('the sidecar folder: the same answer as tracks.py', () async {
      final side = Directory('$_syn${_sep}sidecar').listSync().whereType<File>().map((f) => f.path).toList()..sort();
      final path = '$_syn${_sep}s1_subs.mkv';
      final dart = await Recogniser(rules, readSubtitleText: ffmpegSubtitleReader(ffmpeg!))
          .recognise(path, await ffprobeInfo(ffprobe!, path), subFiles: side, sidecars: false);
      final py = await _tracksPy(python!, [path, '--no-sidecars', for (final s in side) ...['--sub', s]]);
      expect(_comparePort(dart.toJson(), py, rules, name: 'sidecars'), isEmpty);
      final got = {for (final s in dart.subtitles) if (s.source == 'sidecar') baseName(s.file): (s.language, s.kind)};
      expect(got, {
        's4_film.ell.sdh.srt': ('ell', 'sdh'),
        's4_film.ell.srt': ('ell', 'full'),
        's4_film.eng.forced.srt': ('eng', 'forced'),
        's4_film.eng.srt': ('eng', 'full'),
      });
    }, skip: dSkip ?? (python == null ? 'no Python for tracks.py' : null));
    test("IETF's test5.mkv: the same answer as tracks.py", () async {
      final path = '$_dl${_sep}ietf-test5.mkv';
      final dart = await ff.read(path);
      expect([for (final a in dart.audio) (a.role, a.status)], [('original', 'sure'), ('commentary', 'sure')]);
      expect([for (final s in dart.subtitles) s.language], ['eng', 'hun', 'deu', 'fra', 'spa', 'ita', 'jpn', null]);
      if (python != null) expect(_comparePort(dart.toJson(), await _tracksPy(python, [path]), rules, name: 'test5'), isEmpty);
    }, skip: dSkip ?? (File('$_dl${_sep}ietf-test5.mkv').existsSync() ? null : 'ietf-test5.mkv not on D:'));

    List<String> truth(String name) {
      final t = jsonDecode(File('$_syn$_sep$name').readAsStringSync()) as Map<String, Object?>;
      return [for (final a in (t['audio']! as List).cast<Map<String, Object?>>()) a['role'] == 'greek' ? 'dub' : a['role']! as String];
    }

    test('t1: every role sure and right, the subtitles', () async {
      final r = await ff.read('$_syn${_sep}t1_full_tags.mkv');
      expect([for (final a in r.audio) a.role], truth('t1_full_tags.truth.json'));
      expect(r.audio.every((a) => a.status == 'sure'), isTrue);
      expect([for (final a in r.audio.skip(1)) a.language], List.filled(5, 'ell'));
      expect([for (final s in r.subtitles) (s.language, s.kind)], [('ell', 'full'), ('eng', 'full'), ('ell', 'sdh')]);
    }, skip: dSkip);
    test('t4: all six roles from the titles', () async {
      final r = await ff.read('$_syn${_sep}t4_titles_only.mkv');
      expect([for (final a in r.audio) a.role], truth('t4_titles_only.truth.json'));
    }, skip: dSkip);
    test('t3: MP4 keeps tags; kids only a hint', () async {
      final r = await ff.read('$_syn${_sep}t3_mp4_aac.mp4');
      final got = [for (final a in r.audio) (a.role, a.status)];
      expect(got.sublist(0, 3), [('original', 'sure'), ('dub', 'sure'), ('ad', 'sure')]);
      expect(['guess', 'likely', 'unknown'], contains(got[3].$2));
    }, skip: dSkip);
    test('t2: MOV never wrong with confidence', () async {
      final r = await ff.read('$_syn${_sep}t2_mov_pcm.mov');
      final t = truth('t2_mov_pcm.truth.json');
      for (var i = 0; i < r.audio.length; i++) {
        expect(r.audio[i].status != 'sure' || r.audio[i].role == t[i], isTrue, reason: r.audio[i].label);
      }
    }, skip: dSkip);
    test('t5: untagged and shuffled: proposed or unknown, never decided', () async {
      final r = await ff.read('$_syn${_sep}t5_untagged_shuffled.mkv');
      for (final a in r.audio) {
        expect(['unknown', 'guess'], contains(a.status));
        expect(a.role == 'unknown' || a.reasons.isNotEmpty, isTrue);
      }
      expect(makePlan(r, rules).ok, isFalse);
    }, skip: dSkip);
    test('t6: every conflict reported, nothing routed', () async {
      final r = await ff.read('$_syn${_sep}t6_conflicting.mkv');
      final t = truth('t6_conflicting.truth.json');
      for (var i = 0; i < r.audio.length; i++) {
        expect(r.audio[i].role == t[i] || r.audio[i].status == 'conflict', isTrue);
      }
      expect(r.audio.where((a) => a.conflicts.isNotEmpty).length, 4);
      expect(makePlan(r, rules).ok, isFalse);
    }, skip: dSkip);
    test('s1, s2: subtitle kinds sure; s3 (MOV): languages from the text, never sure', () async {
      final s1 = await ff.read('$_syn${_sep}s1_subs.mkv');
      expect([for (final s in s1.subtitles) (s.language, s.kind)],
          [('ell', 'full'), ('eng', 'full'), ('ell', 'sdh'), ('eng', 'forced'), ('ell', 'full'), ('eng', 'full')]);
      expect(s1.subtitles.every((s) => s.status == 'sure'), isTrue);
      final s2 = await ff.read('$_syn${_sep}s2_subs.mp4');
      expect([for (final s in s2.subtitles) (s.language, s.kind)], [('ell', 'full'), ('eng', 'full'), ('ell', 'sdh'), ('eng', 'forced')]);
      final s3 = await ff.read('$_syn${_sep}s3_subs.mov');
      expect([for (final s in s3.subtitles) s.language], ['ell', 'eng', 'ell', 'eng']);
      expect(s3.subtitles.every((s) => s.status != 'sure'), isTrue);
    }, skip: dSkip);
  });

  group("our real QuickTime samples on D: (2026-10-05, read only): tracks_rules.json 1.1", () {
    const mov = r'D:\test-films\downloads\ffmpeg-samples-mov';
    final movSkip = noTools ?? (Directory(mov).existsSync() ? null : 'the QuickTime samples on D: are not there');
    final samples = movSkip != null
        ? const <String>[]
        : ([for (final f in Directory(mov).listSync().whereType<File>()) if (f.path.toLowerCase().endsWith('.mov')) f.path]..sort());
    test('every sample: the same answer as tracks.py', () async {
      expect(samples, isNotEmpty);
      for (final path in samples) {
        await sameAsTracksPy(path);
      }
    }, skip: movSkip ?? (python == null ? 'no Python for tracks.py' : null));
    test("Final Cut exports: eng only a guess, the timecode tracks ignored, French handler names say nothing", () async {
      for (final f in ['FCP_IMX50.mov', 'fate_fcp_export8-236.mov', 'FCP_DVCPRO50_PCM_24BE.mov']) {
        final r = await ff.read('$mov$_sep$f', sidecars: false);
        expect(r.container, 'mov', reason: f);
        expect(r.audio, hasLength(1), reason: f);
        expect(r.subtitles, isEmpty, reason: '$f: the timecode tracks are data');
        final a = r.audio.single;
        expect((a.role, a.status), ('original', 'sure'), reason: f);
        expect(a.language, 'eng');
        expect(a.languageConfidence, rules.w('language_tag_weak'));
        expect(a.reasons.any((x) => x.contains('handler name')), isFalse, reason: f);
        expect(a.notes.any((x) => x.contains('handler name')), isFalse, reason: f);
        // The film's language is not taken from it: the subtitles are the operator's choice.
        final p = buildProposal('$mov$_sep$f', r, rules);
        expect(p.filmLanguage, isNull);
        expect(p.subtitleWhyCode, SubtitleWhy.languageUnknown);
      }
    }, skip: movSkip);
    test('CEA-608 closed captions are SDH, never full subtitles', () async {
      final r = await ff.read('$mov${_sep}subtitles-embedded_cpcdemo.mov', sidecars: false);
      final c = r.subtitles.single;
      expect(c.codec, 'eia_608');
      expect((c.kind, c.status), ('sdh', 'sure'));
      expect(c.reasons.single, contains('closed captions'));
      final p = buildProposal('cpcdemo.mov', r, rules);
      expect(p.subtitles.single.sure, isFalse, reason: 'eng from a MOV tag is a guess');
    }, skip: movSkip);
    test('two unnamed audio tracks: nothing more than tracks.py says; a mov_text track in eng: a guess', () async {
      final r = await ff.read('$mov${_sep}multitrack_multitrack.mov', sidecars: false);
      expect([for (final a in r.audio) a.status], ['likely', 'unknown']);
      final s = await ff.read('$mov${_sep}subtitles-embedded_subtitlemovie.mov', sidecars: false);
      // 0.49.0 (rules 1.9): the track's English text is read too; tracks.py 1.9 says 0.78 (likely) for this file
      // (probe --sound off --no-sidecars, 2026-10-29), no longer the tag's language_tag_weak alone
      expect(s.subtitles.single.languageConfidence, closeTo(0.78, 0.005));
    }, skip: movSkip);
  });

  group('films made here', () {
    test('ffprobe: the same answer as tracks.py on a fully tagged MKV and an MP4', () async {
      for (final (name, n) in [('p11l_full.mkv', 6), ('p11l_full.mp4', 4)]) {
        final path = await _tagFilm(ffmpeg!, name, n);
        final dart = await ff.read(path, sidecars: false);
        expect(_comparePort(dart.toJson(), await _tracksPy(python!, [path, '--no-sidecars']), rules, name: name), isEmpty);
      }
    }, skip: noTools ?? (python == null ? 'no Python for tracks.py' : null));

    test('mpv (no ffprobe): the same roles, kinds and languages as ffprobe, and a note', () async {
      final viaMpv = FilmTrackReader(rules: rules, mpvPath: mpv, ffmpeg: ffmpeg);
      expect(viaMpv.via, 'mpv');
      for (final (name, n) in [('p11l_full.mkv', 6), ('p11l_full.mp4', 4)]) {
        final path = await _tagFilm(ffmpeg!, name, n);
        final a = await ff.read(path, sidecars: false);
        final b = await viaMpv.read(path, sidecars: false);
        expect(b.source, 'mpv');
        expect([for (final t in b.audio) t.language], [for (final t in a.audio) t.language], reason: name);
        if (name.endsWith('.mkv')) {
          expect([for (final t in b.audio) t.role], [for (final t in a.audio) t.role], reason: name);
        } else {
          // MP4 without the dub flag (mpv cannot see it): the 4th track is "probably a dub" by mpv,
          // "a guess: kids" by ffprobe; neither is used without the operator. mpv is never sure of
          // a role ffprobe contradicts.
          for (var i = 0; i < b.audio.length; i++) {
            if (b.audio[i].status == 'sure') expect(b.audio[i].role, a.audio[i].role, reason: '$name ${b.audio[i].label}');
          }
          expect((b.audio[3].role, b.audio[3].status), ('dub', 'likely'));
        }
        expect([for (final t in b.subtitles) (t.kind, t.language)], [for (final t in a.subtitles) (t.kind, t.language)], reason: name);
        expect(b.notes.single, contains('read by mpv'));
        expect(b.audio.map((t) => t.status), everyElement(isNot('conflict')));
      }
    }, skip: noTools ?? (mpv == null ? 'the pinned mpv is not there' : null));

    test('a film that is not there', () async {
      expect(() => ff.read('${Directory.systemTemp.path}${_sep}no-such-film.mkv'), throwsA(isA<FilmReadException>()));
    }, skip: noTools);
  });
}
