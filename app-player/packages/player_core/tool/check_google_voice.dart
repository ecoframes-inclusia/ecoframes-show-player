// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// A real check of the Google voice (0.56.0): a few lines of a reader file read by two Chirp 3: HD voices through the
// player's own adapter, the clips written as WAV, the characters counted. The key is read from our key file by
// the adapter at each request; this tool never prints, logs or writes it.
//
//   dart run tool/check_google_voice.dart --key-file <google-tts-key.txt> --reader <film.ell.reader.srt> --out <dir>
//       [--lines 3] [--voices Callirrhoe,Enceladus] [--most 2000]
//
// One line more at 1.2x tells whether the voices take a speaking rate. Stops before --most characters. Exit 0 when
// every clip came back.
import 'dart:io';

import 'package:player_core/player_core.dart';

Future<void> main(List<String> argv) async {
  final a = <String, String>{};
  for (var i = 0; i + 1 < argv.length; i += 2) {
    a[argv[i].replaceFirst(RegExp('^--'), '')] = argv[i + 1];
  }
  final keyFile = a['key-file'], reader = a['reader'], out = a['out'];
  if (keyFile == null || reader == null || out == null) {
    stderr.writeln('usage: check_google_voice.dart --key-file <file> --reader <reader.srt> --out <dir>');
    exit(2);
  }
  final n = int.tryParse(a['lines'] ?? '') ?? 3;
  final most = int.tryParse(a['most'] ?? '') ?? 2000;
  final voices = (a['voices'] ?? 'Callirrhoe,Enceladus').split(',').map((v) => googleVoiceId(v.trim())).toList();
  final lines = parseReaderSrt(File(reader).readAsStringSync()).take(n).toList();
  Directory(out).createSync(recursive: true);
  final g = GoogleTts(keyFile: keyFile);
  var chars = 0, failed = 0;
  final asks = [
    for (final v in voices)
      for (final (i, l) in lines.indexed) (name: '${voiceWords('google', v)}-${i + 1}', ask: TtsAsk(text: l.text, voice: v)),
    if (lines.isNotEmpty) (name: '${voiceWords('google', voices.first)}-1-rate1.2', ask: TtsAsk(text: lines.first.text, voice: voices.first, rate: 1.2)),
  ];
  for (final x in asks) {
    if (chars + x.ask.text.length > most) {
      stdout.writeln('stopped: $most characters would be passed');
      break;
    }
    final t0 = DateTime.now();
    try {
      final c = await g.speak(x.ask);
      chars += x.ask.text.length;
      final f = '$out${Platform.pathSeparator}${x.name}.wav';
      File(f).writeAsBytesSync(wav16(toPcm16(c.samples), rate: c.rate));
      stdout.writeln('${x.name}: ${x.ask.text.length} chars, ${c.seconds.toStringAsFixed(2)} s at ${c.rate} Hz, '
          '${integratedLufs(c.samples, rate: c.rate).toStringAsFixed(1)} LUFS, ${DateTime.now().difference(t0).inMilliseconds} ms');
    } on TtsException catch (e) {
      failed++;
      chars += x.ask.text.length;
      stdout.writeln('${x.name}: FAILED ${e.code}: ${e.message}');
    }
    await Future<void>.delayed(g.spacing);
  }
  stdout.writeln('characters sent: $chars (${asks.length} requests, $failed failed)');
  exit(failed == 0 ? 0 : 1);
}
