// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The voice clips' rebuild (0.21.0, P11j; the design notes of the player "Version 0.21.0 (P11j)"): from the
/// recordings (C:\tools\voice: `el\el_01.wav` .. `el_46.wav`, later `en\en_01.wav` ..; ids.json;
/// script_el.txt and script_en.txt) to the app's `assets/voice`: each clip levelled to
/// [voiceTargetLufs] with one fixed gain (its true peak kept under [voiceTruePeakMax]), 16 bits with
/// TPDF dither, encoded as FLAC by the pinned mpv (lossless: the decoded FLAC must equal the 16-bit
/// samples bit for bit), measured again from the FLAC, and listed in voice.json. The same recordings
/// give the same files. `bin/voice_assets.dart` runs it (app-player/tools/voice_assets.ps1).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'flac.dart';
import 'loudness.dart';
import 'voice_library.dart';
import 'voice_lines.dart';
import 'wav_io.dart';

class VoiceBuildException implements Exception {
  VoiceBuildException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// What the rebuild did: a line per clip, the languages, the total size, and what is missing.
class VoiceBuildReport {
  VoiceBuildReport();

  final lines = <String>[];
  final missing = <VoiceLang, List<int>>{};
  final problems = <String>[];
  int bytes = 0;
  int clips = 0;
  final languages = <VoiceLang>{};

  bool get ok => problems.isEmpty;

  @override
  String toString() => [
        ...lines,
        for (final e in missing.entries)
          if (e.value.length == voiceLineDefs.length)
            '${e.key.code}: no recordings yet (the app falls back for this language)'
          else if (e.value.isNotEmpty)
            '${e.key.code}: missing ${e.value.map((n) => n.toString().padLeft(2, '0')).join(', ')}',
        '$clips clips, ${(bytes / 1048576).toStringAsFixed(2)} MB of FLAC'
            '${languages.isEmpty ? '' : ' (${languages.map((l) => l.code).join(', ')})'}',
        for (final p in problems) 'PROBLEM: $p',
      ].join('\n');
}

/// Rebuilds [outDir] from [srcDir] with [mpv] (the pinned mpv.com or mpv.exe). Old clips in
/// [outDir] that the recordings no longer give are removed. Throws [VoiceBuildException] when the
/// recordings' ids or scripts do not match the app's lines.
Future<VoiceBuildReport> buildVoiceAssets({
  required String srcDir,
  required String outDir,
  required String mpv,
  double target = voiceTargetLufs,
  double peakMax = voiceTruePeakMax,
  void Function(String line)? progress,
}) async {
  final sep = Platform.pathSeparator;
  final report = VoiceBuildReport();
  final ids = _readIds('$srcDir${sep}ids.json');
  final texts = {
    for (final l in VoiceLang.values)
      if (File('$srcDir${sep}script_${l.code}.txt').existsSync()) l: _readScript('$srcDir${sep}script_${l.code}.txt'),
  };
  if (texts[VoiceLang.el] == null && texts[VoiceLang.en] == null) throw VoiceBuildException('no script_el.txt or script_en.txt in $srcDir');
  await Directory(outDir).create(recursive: true);
  final tmp = await Directory.systemTemp.createTemp('ecoframes-voice-');
  final lines = <VoiceLine>[];
  final keep = <String>{voiceManifestName};
  try {
    for (final d in voiceLineDefs) {
      if (ids[d.n] != d.id) throw VoiceBuildException('ids.json: line ${d.n} is "${ids[d.n]}", the app knows it as "${d.id}"');
      final clips = <VoiceLang, VoiceClip>{};
      for (final l in VoiceLang.values) {
        final src = File('$srcDir$sep${l.code}$sep${l.code}_${d.n.toString().padLeft(2, '0')}.wav');
        if (!src.existsSync()) {
          (report.missing[l] ??= []).add(d.n);
          continue;
        }
        final name = '${l.code}_${d.n.toString().padLeft(2, '0')}_${d.id}.flac';
        try {
          final c = await _buildClip(src, '$outDir$sep$name', tmp.path, mpv: mpv, target: target, peakMax: peakMax);
          clips[l] = c;
          keep.add(name);
          report.clips++;
          report.languages.add(l);
          report.bytes += File('$outDir$sep$name').lengthSync();
          final line = '${l.code}_${d.n.toString().padLeft(2, '0')} ${d.id.padRight(22)} gain ${_db(c.gainDb)} dB -> '
              '${c.lufs.toStringAsFixed(1)} LUFS, true peak ${c.truePeakDbtp.toStringAsFixed(1)} dBTP, ${c.seconds.toStringAsFixed(2)} s';
          report.lines.add(line);
          progress?.call(line);
        } on VoiceBuildException catch (e) {
          report.problems.add('${src.path}: ${e.message}');
        }
      }
      lines.add(VoiceLine(def: d, texts: {for (final e in texts.entries) e.key: e.value[d.n - 1]}, clips: clips));
    }
  } finally {
    try {
      await tmp.delete(recursive: true);
    } catch (_) {}
  }
  // Clips the recordings no longer give (a language withdrawn, a renamed line).
  for (final f in Directory(outDir).listSync().whereType<File>()) {
    final n = f.uri.pathSegments.last;
    if (n.endsWith('.flac') && !keep.contains(n)) f.deleteSync();
  }
  final manifest = {
    'format': voiceManifestFormat,
    'version': 1,
    'about': 'The Show Player\'s voice clips (docs/show-player.md "Version 0.21.0 (P11j)"): made by '
        'app-player/tools/voice_assets.ps1 from the recordings; do not edit by hand.',
    'target_lufs': target,
    'true_peak_max_dbtp': peakMax,
    'codec': 'flac',
    'sample_rate': 48000,
    'bits': 16,
    'lines': [for (final l in lines) l.toJson()],
  };
  await File('$outDir$sep$voiceManifestName').writeAsString('${const JsonEncoder.withIndent(' ').convert(manifest)}\n');
  return report;
}

String _db(double v) => '${v >= 0 ? '+' : ''}${v.toStringAsFixed(2)}';

Map<int, String> _readIds(String path) {
  final f = File(path);
  if (!f.existsSync()) throw VoiceBuildException('$path not found');
  final j = jsonDecode(_noBom(f.readAsStringSync()));
  if (j is! List) throw VoiceBuildException('$path: not a list');
  return {
    for (final e in j)
      if (e is Map && e['n'] is int && e['id'] is String) e['n'] as int: e['id'] as String,
  };
}

List<String> _readScript(String path) {
  final ls = [for (final l in const LineSplitter().convert(_noBom(File(path).readAsStringSync()))) if (l.trim().isNotEmpty) l.trim()];
  if (ls.length != voiceLineDefs.length) {
    throw VoiceBuildException('$path has ${ls.length} lines, the recordings ${voiceLineDefs.length}');
  }
  return ls;
}

String _noBom(String s) => s.startsWith('\uFEFF') ? s.substring(1) : s;

Future<VoiceClip> _buildClip(File src, String out, String tmp,
    {required String mpv, required double target, required double peakMax}) async {
  final bytes = src.readAsBytesSync();
  var clip = readPcmWav(bytes);
  if (clip == null) throw VoiceBuildException('not a PCM or float WAV');
  if (clip.rate != 48000) {
    // A recording at another rate: mpv makes it 48 kHz first (float, nothing lost).
    final f48 = '$tmp${Platform.pathSeparator}r48.wav';
    await _mpv(mpv, [src.path, '--o=$f48', '--of=wav', '--oac=pcm_f32le', '--audio-samplerate=48000', '--audio-channels=mono']);
    final want = (clip.samples.length * 48000 / clip.rate).round();
    clip = readPcmWav(File(f48).readAsBytesSync());
    if (clip == null || clip.rate != 48000) throw VoiceBuildException('mpv could not make it 48 kHz');
    // (mpv's encoder pads its last frames with silence: the recording's own length)
    if (clip.samples.length > want) clip = PcmClip(Float64List.sublistView(clip.samples, 0, want), rate: 48000, bits: clip.bits, channels: 1);
  }
  final x = clip.samples;
  final lufs = integratedLufs(x);
  if (!lufs.isFinite) throw VoiceBuildException('silent');
  final peak = truePeakDbtp(x);
  var gain = target - lufs;
  if (peak + gain > peakMax) gain = peakMax - peak;
  final g = math.pow(10, gain / 20).toDouble();
  final levelled = Float64List.fromList([for (final v in x) v * g]);
  final pcm = toPcm16(levelled);
  final wav = '$tmp${Platform.pathSeparator}clip.wav';
  File(wav).writeAsBytesSync(wav16(pcm));
  final part = '$out.part';
  await _mpv(mpv, [
    wav, '--o=$part', '--of=flac', '--oac=flac', '--oacopts=compression_level=8', //
    '--audio-format=s16', '--audio-samplerate=48000', '--audio-channels=mono',
  ]);
  // Lossless: the FLAC gives back exactly the 16-bit samples (and our decoder reads it).
  final flac = File(part).readAsBytesSync();
  final FlacAudio dec;
  try {
    dec = decodeFlac(flac);
  } on FlacException catch (e) {
    throw VoiceBuildException('the FLAC mpv wrote cannot be read: $e');
  }
  if (dec.sampleRate != 48000 || dec.channels.length != 1 || dec.bitsPerSample != 16 || dec.frames < pcm.length) {
    throw VoiceBuildException('mpv wrote ${dec.sampleRate} Hz, ${dec.channels.length} channel(s), ${dec.bitsPerSample} bits, ${dec.frames} samples');
  }
  final got = dec.channels.first;
  for (var i = 0; i < pcm.length; i++) {
    if (got[i] != pcm[i]) throw VoiceBuildException('the FLAC differs from its samples at sample $i');
  }
  final back = Float64List.fromList([for (var i = 0; i < pcm.length; i++) pcm[i] / 32768]);
  final lufsOut = integratedLufs(back);
  final peakOut = truePeakDbtp(back);
  final peakLimited = peak + (target - lufs) > peakMax;
  if (!peakLimited && (lufsOut - target).abs() > voiceLufsTolerance) {
    throw VoiceBuildException('${lufsOut.toStringAsFixed(2)} LUFS after encoding (want $target)');
  }
  if (peakOut > peakMax + 0.1) throw VoiceBuildException('true peak ${peakOut.toStringAsFixed(2)} dBTP (max $peakMax)');
  await File(part).rename(out);
  return VoiceClip(
    file: out.split(RegExp(r'[\\/]')).last,
    frames: pcm.length,
    lufs: lufsOut,
    truePeakDbtp: peakOut,
    gainDb: gain,
    sha256: sha256.convert(flac).toString(),
    sourceSha256: sha256.convert(bytes).toString(),
  );
}

/// One mpv run of the rebuild. P11k: on a loaded PC an mpv.com encoding a 1 s clip was seen hanging
/// for minutes; so no terminal input (stdin closed at once), a limit per run, and one more try after
/// a hung one is ended.
Future<void> _mpv(String mpv, List<String> args, {Duration limit = const Duration(seconds: 60)}) async {
  for (var attempt = 1;; attempt++) {
    final p = await Process.start(mpv, ['--no-config', '--really-quiet', '--input-terminal=no', ...args]);
    unawaited(p.stdin.close().catchError((Object _) {}));
    final err = StringBuffer();
    final drained = Future.wait([
      p.stdout.drain<void>(),
      p.stderr.transform(const SystemEncoding().decoder).forEach(err.write),
    ]);
    final code = await p.exitCode.timeout(limit, onTimeout: () async {
      // mpv.com starts mpv.exe: ending the wrapper alone left the hung mpv.exe running.
      if (Platform.isWindows) {
        await Process.run('taskkill', ['/T', '/F', '/PID', '${p.pid}']).catchError((Object _) => ProcessResult(0, 1, '', ''));
      }
      p.kill();
      return -1;
    });
    await drained.timeout(const Duration(seconds: 5), onTimeout: () => const []);
    if (code == 0) return;
    if (code == -1 && attempt < 2) continue;
    throw VoiceBuildException(
        code == -1 ? 'mpv did not finish within ${limit.inSeconds} s (twice)' : 'mpv failed ($code): $err'.trim());
  }
}
