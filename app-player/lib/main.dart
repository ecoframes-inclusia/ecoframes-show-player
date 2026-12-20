// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// EcoFrames Show Player (ADR-0017, the design notes of the player): the festival's film player.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:player_core/player_core.dart';

import 'src/app/app.dart';
import 'src/app/options.dart';
import 'src/app/services.dart';
import 'src/l10n/strings_el.dart';
import 'src/theme/theme.dart';
import 'src/workspace/workspace.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final options = AppOptions.parse(args);
  final fill = options.fillChecksums;
  if (fill != null) {
    // No window: size and sha256 of every film into the show file (the design notes of the player "Pre-show checks").
    try {
      // (no venues: the write keeps the show file's own settings, never a venue's)
      final show = await ShowFile.load(fill, venues: const NoVenues());
      final filled = await fillChecksums(show, CachedFileHasher(cacheFile: '${defaultStateDir()}${Platform.pathSeparator}checksums.json'),
          progress: (t) => stdout.writeln('sha256: $t'));
      await ShowFile.save(filled, fill);
      stdout.writeln('written: $fill');
      exit(0);
    } catch (e) {
      stderr.writeln('fill-checksums: $e');
      exit(1);
    }
  }
  final report = options.reportOf;
  if (report != null) {
    // No window: the report of a show log, then exit (the design notes of the player "The show log"), in the
    // language the operator chose (Settings; the default follows Windows).
    try {
      final ws = await WorkspaceController.load(
          skins: SkinLibrary.builtIn,
          store: FileWorkspaceStore('${defaultStateDir()}${Platform.pathSeparator}workspace.json'),
          systemLocale: windowsLanguage());
      stdout.writeln(await ShowReport.writeFor(report, text: stringsFor(ws.language).report, header: ws.state.reportHeader));
      exit(0);
    } catch (e) {
      stderr.writeln('report: $e');
      exit(1);
    }
  }
  final services = await AppServices.create(options);
  runApp(PlayerApp(
      playback: services.playback,
      kit: services.kit,
      schedule: services.schedule,
      checks: services.checks,
      monitor: services.monitorController,
      editor: services,
      workspace: services.workspace,
      log: services.logLines,
      thumbs: services.thumbs,
      projector: services.projector,
      showMode: services.showMode,
      remote: services.remoteView,
      source: services.source,
      patterns: services.patterns,
      music: services.music,
      announcements: services.announcements,
      settings: services,
      lights: services.lights,
      sound: services.sound,
      captions: services.captions,
      dcp: services.dcp,
      filmChecks: services.filmChecks,
      // 0.49.0 (P15, item 14b): a --training run's banner and tasks
      training: services.training,
      // 0.48.0 (P14, item 10d): the 2-minute tour once, on the first start (never in the build check)
      startTour: !options.smoke && !options.laptopCheck && !services.workspace.state.tourDone,
      // 0.49.0 (P15, item 30): the Start-menu shortcut EcoFrames Laptop Check
      laptopCheck: options.laptopCheck,
      guidePdf: _guidePdf()));
  if (options.smoke) {
    // Build check: the screen comes up without mpv and without the kit, then the app exits 0.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      stdout.writeln('smoke: the operator screen started');
      // The mpv a real start would use (P7: the festival package's own, next to the app) and its version.
      final mpv = services.mpv;
      final version = await readMpvVersion(mpv.path);
      stdout.writeln('smoke: mpv ${version ?? '(does not start)'}: $mpv');
      // 0.23.0 (P11l): media's track rules, read as a film is added (the package's data folder).
      final rules = services.trackRules;
      stdout.writeln('smoke: track rules ${rules?.version ?? '(not found)'}: ${rules?.path ?? '-'}');
      final out = options.smokeOut;
      if (out != null) {
        await File(out).writeAsString(jsonEncode({
          'app': showPlayerVersion,
          'screen': 'started',
          'mpv': {...mpv.toJson(), 'version': version},
          'track_rules': {'path': rules?.path, 'version': rules?.version},
        }));
      }
      await services.dispose();
      exit(0);
    });
    return;
  }
  await services.start();
}

/// The operator guide's PDF (0.48.0, the Help menu): the package's, next to its app folder; in a development build the
/// repository's app-player\docs one. Null: none found.
String? _guidePdf() {
  final exe = File(Platform.resolvedExecutable).parent;
  for (final p in [
    '${exe.parent.path}${Platform.pathSeparator}operator-guide.pdf',
    '${Directory.current.path}${Platform.pathSeparator}docs${Platform.pathSeparator}operator-guide.pdf',
  ]) {
    if (File(p).existsSync()) return p;
  }
  return null;
}
