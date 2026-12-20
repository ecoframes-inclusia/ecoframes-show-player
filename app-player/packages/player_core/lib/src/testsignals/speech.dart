// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The sound check's voice on Windows (P11g): Windows' own speech (System.Speech, the desktop
/// voices every Windows 10 has: Zira, David, Hazel ...) through a hidden PowerShell 5.1, written
/// straight to a 48 kHz mono 16-bit WAV. English words (the channel's number and its broadcast's
/// name); a Greek voice later. Without a voice (macOS and Linux for now, or the speech failing) the
/// sound check says the channel's number with beeps instead.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'sound_check.dart';

class WindowsSpeech implements SpeechSource {
  WindowsSpeech({required this.dir, this.timeout = const Duration(seconds: 20), this.culture = 'en'});

  /// Where the spoken WAVs are kept (the state folder's `soundcheck\voice`).
  final String dir;
  final Duration timeout;

  /// The voice's language: the first installed voice whose culture starts with it, else the default.
  final String culture;

  /// The PowerShell script: the text from a UTF-8 file (no quoting through the command line).
  static const _script = r'''
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Speech
$text = [IO.File]::ReadAllText($env:ECOFRAMES_SPEAK_TEXT, [Text.Encoding]::UTF8)
$s = New-Object System.Speech.Synthesis.SpeechSynthesizer
try {
  $v = $s.GetInstalledVoices() | Where-Object { $_.Enabled -and $_.VoiceInfo.Culture.Name.StartsWith($env:ECOFRAMES_SPEAK_CULTURE) } | Select-Object -First 1
  if ($v) { $s.SelectVoice($v.VoiceInfo.Name) }
  $fmt = New-Object System.Speech.AudioFormat.SpeechAudioFormatInfo(48000, [System.Speech.AudioFormat.AudioBitsPerSample]::Sixteen, [System.Speech.AudioFormat.AudioChannel]::Mono)
  $s.Rate = -1
  $s.SetOutputToWaveFile($env:ECOFRAMES_SPEAK_OUT, $fmt)
  $s.Speak($text)
} finally { $s.Dispose() }
''';

  @override
  Future<({Int16List samples, int rate})?> speak(String text) async {
    if (!Platform.isWindows) return null;
    final key = sha256.convert(utf8.encode('1|$culture|$text')).toString().substring(0, 16);
    final out = '$dir${Platform.pathSeparator}voice-$key.wav';
    final f = File(out);
    if (!f.existsSync()) {
      await Directory(dir).create(recursive: true);
      final txt = '$out.txt', tmp = '$out.tmp.wav';
      await File(txt).writeAsString(text, encoding: utf8);
      try {
        final p = await Process.start(
          'powershell.exe',
          ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-Command', _script],
          environment: {'ECOFRAMES_SPEAK_TEXT': txt, 'ECOFRAMES_SPEAK_OUT': tmp, 'ECOFRAMES_SPEAK_CULTURE': culture},
          runInShell: false,
        );
        unawaited(p.stdout.drain<void>());
        unawaited(p.stderr.drain<void>());
        final code = await p.exitCode.timeout(timeout, onTimeout: () {
          p.kill();
          return -1;
        });
        if (code != 0 || !File(tmp).existsSync()) return null;
        await File(tmp).rename(out);
      } finally {
        for (final x in [txt, tmp]) {
          try {
            if (File(x).existsSync()) File(x).deleteSync();
          } catch (_) {}
        }
      }
    }
    final wav = readWavMono(await f.readAsBytes());
    return wav == null || wav.samples.isEmpty ? null : wav;
  }
}
