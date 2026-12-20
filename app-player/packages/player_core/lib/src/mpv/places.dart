// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Where the player keeps its IPC endpoint and its state (the design notes of the player "Two processes").
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../checks/hub_card.dart' show hubCardOf;
import '../checks/probes.dart' show AudioEndpoint;
import '../show/show.dart' show AudioConfig, AudioOutput;

String _user() {
  final u = Platform.environment['USERNAME'] ?? Platform.environment['USER'] ?? 'user';
  final clean = u.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
  return clean.isEmpty ? 'user' : clean;
}

/// 0.49.0 (P15, item 14b): a `--training` run's own endpoints (set once at its start): it never finds, adopts or
/// commands a festival run's mpvs, and they never find its.
var trainingEndpoints = false;

/// The fixed, per-user IPC endpoint: a restarted app finds the running mpv here.
String defaultIpcPath() {
  final t = trainingEndpoints ? 'training-' : '';
  if (Platform.isWindows) return r'\\.\pipe\ecoframes-show-player-' + t + _user();
  final run = Platform.environment['XDG_RUNTIME_DIR'];
  if (run != null && run.isNotEmpty) return '$run/ecoframes-show-player${trainingEndpoints ? '-training' : ''}.sock';
  final tmp = Platform.environment['TMPDIR'] ?? '/tmp';
  return '${tmp.endsWith('/') ? tmp : '$tmp/'}ecoframes-show-player-$t${_user()}.sock';
}

/// The source viewer's own mpv (P11b): another per-user endpoint, never the projector's.
String defaultSourceIpcPath() {
  final p = defaultIpcPath();
  return Platform.isWindows ? p.replaceFirst('ecoframes-show-player-', 'ecoframes-show-player-source-') : p.replaceFirst('.sock', '-source.sock');
}

/// The RADIO / MUSIC panel's laptop preview (P11h): its own mpv on another per-user endpoint.
String defaultMusicIpcPath() {
  final p = defaultIpcPath();
  return Platform.isWindows ? p.replaceFirst('ecoframes-show-player-', 'ecoframes-show-player-music-') : p.replaceFirst('.sock', '-music.sock');
}

/// The folder for the engine record and mpv's logs.
String defaultStateDir() {
  final env = Platform.environment;
  if (Platform.isWindows) {
    return '${env['LOCALAPPDATA'] ?? env['APPDATA'] ?? r'C:\ProgramData'}\\EcoFramesShowPlayer';
  }
  final home = env['HOME'] ?? '/tmp';
  if (Platform.isMacOS) return '$home/Library/Application Support/EcoFramesShowPlayer';
  final state = env['XDG_STATE_HOME'];
  return '${state != null && state.isNotEmpty ? state : '$home/.local/state'}/ecoframes-show-player';
}

/// The pinned mpv: `$AURACAST_MPV`, else the development PC's and a show laptop's folders (as
/// show.ps1), else `mpv` on the PATH.
String defaultMpvPath() => chooseMpv().path;

/// Where the mpv the player starts came from (the design notes of the player "Festival build").
enum MpvSource {
  /// `--mpv PATH` on the command line.
  commandLine('command_line'),

  /// The festival package's copy next to the app (`mpv\mpv.exe` beside the exe, or `mpv.exe`).
  bundled('bundled'),

  /// The show file's `mpv`.
  showFile('show_file'),

  /// `$AURACAST_MPV`.
  environment('environment'),

  /// The pinned folders of show.ps1: `C:\tools\mpv-0.40.0` (the development PC), `C:\mpv-0.40.0`.
  pinned('pinned'),

  /// None of these: `mpv` from the PATH, whatever version it is.
  path('path');

  const MpvSource(this.json);

  final String json;
}

/// The mpv chosen and why.
class MpvChoice {
  const MpvChoice(this.path, this.source);

  final String path;
  final MpvSource source;

  Map<String, Object?> toJson() => {'path': path, 'source': source.json};

  @override
  String toString() => '$path (${source.json})';
}

/// The mpv to start, first found of: [commandLine] (`--mpv`), the copy next to the app in
/// [exeDir] (the festival package: `mpv\mpv.exe`, then `mpv.exe`), the show file's `mpv`
/// ([showFile], already resolved against the show's folder), `$AURACAST_MPV`, the pinned folders
/// (`C:\tools\mpv-0.40.0`), else `mpv` on the PATH. A command line, a show
/// file's or an environment path is taken as given (a missing file then says so when mpv starts);
/// the others must exist. [env] and [exists] are for the tests.
///
/// 0.46.1 (P12r): [wide] (the show plays to a card of more than 8 channels, [needsMpv16]): the festival package's
/// patched 16-channel copy (`mpv16\mpv.exe` beside the exe) comes first. The show file's `mpv` stays after the
/// package's copies: the package's mpv is the one tested with it, and a show file carried from another laptop must
/// not point it at a path or a version that is not there (the design notes of the player "Version 0.46.1 (P12r)").
MpvChoice chooseMpv({
  String? commandLine,
  String? exeDir,
  String? showFile,
  bool wide = false,
  Map<String, String>? env,
  bool Function(String path)? exists,
  bool? windows,
}) {
  final e = env ?? Platform.environment;
  final ok = exists ?? (p) => File(p).existsSync();
  final win = windows ?? Platform.isWindows;
  final sep = win ? r'\' : '/';
  final exe = win ? 'mpv.exe' : 'mpv';
  if (commandLine != null && commandLine.isNotEmpty) return MpvChoice(commandLine, MpvSource.commandLine);
  if (exeDir != null && exeDir.isNotEmpty) {
    final dir = exeDir.endsWith(sep) ? exeDir.substring(0, exeDir.length - 1) : exeDir;
    for (final p in [if (wide) '$dir${sep}mpv16$sep$exe', '$dir${sep}mpv$sep$exe', '$dir$sep$exe']) {
      if (ok(p)) return MpvChoice(p, MpvSource.bundled);
    }
  }
  if (showFile != null && showFile.isNotEmpty) return MpvChoice(showFile, MpvSource.showFile);
  final fromEnv = e['AURACAST_MPV'];
  if (fromEnv != null && fromEnv.isNotEmpty) return MpvChoice(fromEnv, MpvSource.environment);
  if (win) {
    for (final p in [r'C:\tools\mpv-0.40.0\mpv.exe', r'C:\mpv-0.40.0\mpv.exe']) {
      if (ok(p)) return MpvChoice(p, MpvSource.pinned);
    }
  }
  return MpvChoice(exe, MpvSource.path);
}

/// The first line of `mpv --version` ("mpv v0.40.0 Copyright ..."); null when mpv cannot be run
/// or says nothing within [timeout]. On Windows `mpv.com` next to `mpv.exe` is asked when it is
/// there (mpv.exe is a window program; mpv.com prints to the console).
Future<String?> readMpvVersion(String mpvPath, {Duration timeout = const Duration(seconds: 10)}) async {
  var exe = mpvPath;
  if (Platform.isWindows && exe.toLowerCase().endsWith('.exe')) {
    final com = '${exe.substring(0, exe.length - 4)}.com';
    if (File(com).existsSync()) exe = com;
  }
  Process? p;
  try {
    p = await Process.start(exe, const ['--no-config', '--version']);
    final text = p.stdout.transform(utf8.decoder).join();
    unawaited(p.stderr.drain<void>());
    await p.exitCode.timeout(timeout);
    final out = (await text).split(RegExp(r'\r?\n')).map((l) => l.trim()).where((l) => l.isNotEmpty);
    return out.isEmpty ? null : out.first;
  } catch (_) {
    p?.kill();
    return null;
  }
}

/// P11r: the patched mpv 0.40.0 that opens 16 channels in WASAPI exclusive mode
/// (app-player/tools/mpv16): its build writes PROVENANCE.txt next to mpv.exe, first line
/// `mpv 0.40.0 patched for 16-channel WASAPI exclusive ...`.
bool isPatchedMpv16(String mpvPath) {
  final f = File('${File(mpvPath).parent.path}${Platform.pathSeparator}PROVENANCE.txt');
  try {
    if (!f.existsSync()) return false;
    final first = f.readAsLinesSync().firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
    return first.startsWith('mpv 0.40.0 patched for 16-channel WASAPI exclusive');
  } on FileSystemException {
    return false;
  }
}

/// 0.46.1 (P12r): the show needs the patched 16-channel mpv: it plays to Inclusia's card (or chooses it by itself)
/// and that card has more than 8 channels: the show's own count, or an Inclusia card of more on Windows' list
/// [endpoints] (the stock mpv finds no format for such a card: "No suitable audio format found").
bool needsMpv16(AudioConfig audio, List<AudioEndpoint> endpoints) {
  if (audio.output != AudioOutput.hub && !audio.isAuto) return false;
  if (audio.channels > 8) return true;
  return endpoints.any((e) => e.active && (hubCardOf(e)?.card.channels ?? 0) > 8);
}
