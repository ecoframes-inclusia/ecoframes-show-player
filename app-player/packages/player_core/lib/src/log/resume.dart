// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Crash resume (the design notes of the player "Crash resume"): where the film was, read from the show log.
///
/// While a film plays the log gets its position every 5 s (`position` lines), and every pause,
/// blackout or loss of mpv (`engine_lost`) records it too. After a restart with no mpv to reattach
/// to, or after mpv was replaced, the last such line says which film was running and where: the app
/// offers to load it there, paused and under BLACKOUT.
library;

import '../engine/show_event.dart';
import '../show/show.dart';

/// A film to offer for resuming.
class ResumePoint {
  const ResumePoint({required this.index, required this.id, required this.title, required this.position, required this.at});

  /// Its index in the current show.
  final int index;
  final String id;
  final String title;

  /// The logged film position (s).
  final double position;

  /// When it was logged (UTC).
  final DateTime at;

  /// Offered only this long after the last logged position: later, the film would have ended
  /// anyway or the operator has moved on.
  static const window = Duration(minutes: 30);

  /// Lines that say "this film was running (or paused in the middle) at this position".
  static const _running = {
    ShowEvent.started, ShowEvent.resumed, ShowEvent.paused, ShowEvent.blackout, 'position', 'engine_lost', 'resume', //
  };

  /// Lines after which nothing runs any more.
  static const _over = {
    ShowEvent.ended, ShowEvent.stopped, ShowEvent.holding, ShowEvent.cued, ShowEvent.armed, 'resume_declined',
  };

  /// The point to offer from [lines] (a day's log) for [show] at [showPath], or null.
  static ResumePoint? fromLog(List<Map<String, Object?>> lines, {required Show show, required String? showPath, required DateTime now}) {
    for (var i = lines.length - 1; i >= 0; i--) {
      final l = lines[i];
      final type = l['type'];
      if (type == 'show_open') return null; // nothing ran since this show was opened
      if (_over.contains(type)) return null;
      if (!_running.contains(type)) continue;
      final pos = l['position'], id = l['id'];
      if (pos is! num || id is! String) {
        if (type == ShowEvent.blackout) continue; // a blackout without a film
        return null;
      }
      final at = DateTime.tryParse('${l['t']}');
      if (at == null || now.difference(at) > window) return null;
      if (_showOf(lines, i) != showPath) return null;
      final index = show.items.indexWhere((it) => it.id == id);
      if (index < 0) return null;
      return ResumePoint(index: index, id: id, title: show.items[index].displayTitle, position: pos.toDouble(), at: at);
    }
    return null;
  }

  static String? _showOf(List<Map<String, Object?>> lines, int before) {
    for (var i = before; i >= 0; i--) {
      if (lines[i]['type'] == 'show_open') return lines[i]['path'] as String?;
    }
    return null;
  }
}
