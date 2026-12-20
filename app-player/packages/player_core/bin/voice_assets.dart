// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// The voice clips' rebuild (0.21.0, P11j): app-player/tools/voice_assets.ps1 runs it.
//   dart run bin/voice_assets.dart --src C:\tools\voice --out ..\..\assets\voice --mpv C:\tools\mpv-0.40.0\mpv.com
import 'dart:io';

import 'package:player_core/player_core.dart';

Future<void> main(List<String> args) async {
  String? arg(String name) {
    final i = args.indexOf(name);
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  final src = arg('--src'), out = arg('--out'), mpv = arg('--mpv');
  if (src == null || out == null || mpv == null) {
    stderr.writeln('usage: voice_assets --src <recordings folder> --out <assets/voice> --mpv <mpv.com>');
    exit(2);
  }
  try {
    final r = await buildVoiceAssets(srcDir: src, outDir: out, mpv: mpv, progress: stdout.writeln);
    stdout.writeln(r.toString().split('\n').where((l) => !r.lines.contains(l)).join('\n'));
    exit(r.ok ? 0 : 1);
  } on VoiceBuildException catch (e) {
    stderr.writeln('voice_assets: $e');
    exit(1);
  }
}
