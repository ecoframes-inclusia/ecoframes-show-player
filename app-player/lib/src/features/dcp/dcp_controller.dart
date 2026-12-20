// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// DCPs as the screens see them (0.37.0, P12d; ADR-0027 point 4): a dropped folder read with media's dcp.py (the
/// item's `dcp` record), the estimate, the conversion in a process of its own with its progress (the stage, the
/// percent, the time left; never while a film is on or in show mode: a film that starts stops it, Convert again
/// resumes), and the copy put in the item's place with its subtitles when it is done.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:player_core/player_core.dart';

import '../editor/edit_commands.dart';

/// What the controller needs from the app.
class DcpHost {
  const DcpHost({required this.state, required this.editor, required this.log, this.showMode, this.tool, this.today});

  final PlayerState Function() state;
  final EditCommands? Function() editor;
  final void Function(String type, Map<String, Object?> data) log;
  final bool Function()? showMode;

  /// media's dcp.py ([DcpTool.find] by default).
  final Future<DcpTool?> Function()? tool;

  /// Athens' date for the record (`2026-10-07`).
  final String Function()? today;
}

/// One conversion now.
class DcpJob {
  DcpJob(this.itemId, this.tool);

  final String itemId;
  final DcpTool tool;
  String stage = 'hash';
  double? percent;
  double? etaS;
  String? message;
  bool get running => tool.running;
}

/// Why a conversion did not start or did not end with its copy ([stopped]: Stop, or a film started; it resumes).
enum DcpRefused { filmOn, showMode, noTools, busy, notDcp, cannot, stopped }

class DcpController extends ChangeNotifier {
  DcpController(this.host);

  final DcpHost host;
  final _jobs = <String, DcpJob>{};
  final _estimating = <String>{};
  var _disposed = false;

  /// The last word per item (a failure, a stop), for the window.
  final notes = <String, String>{};

  DcpJob? jobOf(String itemId) => _jobs[itemId];
  bool estimating(String itemId) => _estimating.contains(itemId);
  bool get busy => _jobs.isNotEmpty;

  @override
  void dispose() {
    _disposed = true;
    for (final j in _jobs.values) {
      j.tool.stop();
    }
    super.dispose();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<DcpTool?> _tool() => (host.tool ?? DcpTool.find).call();

  /// [folder] read: its record (an encrypted one or a refused one with the tool's words), or null without the
  /// tools (the record then says only where it is). [rel]: the folder as the show file writes it.
  Future<DcpRecord> read(String folder, String rel) async {
    final t = await _tool();
    if (t == null) return DcpRecord(folder: rel, bytes: folderBytes(folder));
    try {
      final j = await t.info(folder);
      return DcpRecord.fromInfo(rel, j, bytes: folderBytes(folder));
    } on DcpRefusal catch (e) {
      host.log('dcp_refused', {'folder': folder, 'code': e.code, 'message': e.message});
      return DcpRecord(folder: rel, state: e.state == DcpState.failed ? DcpState.refused : e.state, message: e.message, bytes: folderBytes(folder));
    }
  }

  /// How long a conversion of [item] takes here (`info --estimate`, a few seconds), written into its record.
  Future<DcpRecord?> estimate(ShowItem item) async {
    final rec = DcpRecord.of(item);
    if (rec == null || _estimating.contains(item.id)) return rec;
    final t = await _tool();
    if (t == null) return rec;
    _estimating.add(item.id);
    _changed();
    try {
      final folder = host.state().show.resolve(rec.folder);
      final j = await t.info(folder, estimate: true, cpl: rec.cplId, ov: rec.ov);
      final e = DcpRecord.fromInfo(rec.folder, j, bytes: rec.bytes);
      final next = rec.copyWith(estimateS: e.estimateS, estimateEncoder: e.estimateEncoder, altCodec: e.altCodec, altEncoder: e.altEncoder, altS: e.altS);
      await _write(item.id, {dcpKey: next.toJson()});
      return next;
    } on DcpRefusal catch (e) {
      notes[item.id] = e.message;
      return rec;
    } finally {
      _estimating.remove(item.id);
      _changed();
    }
  }

  Future<void> _write(String id, Map<String, Object?> changes) async {
    final ed = host.editor();
    if (ed == null) return;
    try {
      await ed.apply(EditItem(id, changes));
    } on EngineRefused catch (e) {
      host.log('dcp_edit_refused', {'item': id, 'code': e.msg.code});
    }
  }

  /// Why [item] cannot be converted now (null: it can).
  DcpRefused? whyNot(ShowItem item) {
    final rec = DcpRecord.of(item);
    if (rec == null) return DcpRefused.notDcp;
    if (rec.state == DcpState.encrypted || rec.state == DcpState.refused) return DcpRefused.cannot;
    if (_jobs.containsKey(item.id)) return DcpRefused.busy;
    if (host.state().output == Output.film) return DcpRefused.filmOn;
    if (host.showMode?.call() ?? false) return DcpRefused.showMode;
    return null;
  }

  /// Converts [item] ([codec] `h264` for the faster hardware H.264): hours; its progress in [jobOf]; when done the
  /// copy replaces the folder in the item, its SRT files join the item's subtitles. Resumes a stopped one. Null:
  /// converted.
  Future<DcpRefused?> convert(ShowItem item, {String? codec}) async {
    final why = whyNot(item);
    if (why != null) return why;
    final t = await _tool();
    if (t == null) return DcpRefused.noTools;
    final rec = DcpRecord.of(item)!;
    final show = host.state().show;
    final folder = show.resolve(rec.folder);
    final out = dcpCopyPath(folder);
    final job = DcpJob(item.id, t);
    _jobs[item.id] = job;
    notes.remove(item.id);
    _changed();
    host.log('dcp_convert', {'item': item.id, 'folder': folder, 'out': out, 'codec': ?codec});
    try {
      final done = await t.convert(folder, out, codec: codec, cpl: rec.cplId, ov: rec.ov, onEvent: (e) {
        if (e.event == 'stage') {
          job
            ..stage = e.stage
            ..percent = 0
            ..etaS = null;
        } else if (e.event == 'progress') {
          job
            ..stage = e.stage
            ..percent = e.percent
            ..etaS = e.etaS;
        } else if (e.event == 'message') {
          job.message = e.text;
        }
        _changed();
      });
      final base = host.state().show.baseDir;
      final now = host.state().show.items.where((it) => it.id == item.id).firstOrNull ?? item;
      await _write(item.id, {
        'film': showRelativePath(done.out, base),
        'subtitles': [...now.subtitles, for (final s in done.subtitles) showRelativePath(s.srt, base)],
        dcpKey: rec.copyWith(state: DcpState.converted, copy: showRelativePath(done.out, base), converted: host.today?.call(), clearMessage: true).toJson(),
      });
      host.log('dcp_converted', {'item': item.id, 'out': done.out, 'encoder': done.encoder, 'problems': done.problems});
      return null;
    } on DcpRefusal catch (e) {
      notes[item.id] = e.message;
      if (e.code != dcpExitInterrupted) {
        await _write(item.id, {dcpKey: rec.copyWith(state: e.state, message: e.message).toJson()});
      }
      host.log('dcp_convert_ended', {'item': item.id, 'code': e.code, 'message': e.message});
      return e.code == dcpExitInterrupted ? DcpRefused.stopped : DcpRefused.cannot;
    } finally {
      _jobs.remove(item.id);
      _changed();
    }
  }

  /// Stops [itemId]'s conversion (it resumes when converted again).
  void stop(String itemId) => _jobs[itemId]?.tool.stop();

  /// Stops every conversion ([why]: a film starts, show mode).
  void stopAll(String why) {
    if (_jobs.isEmpty) return;
    host.log('dcp_stopped', {'why': why, 'items': _jobs.keys.toList()});
    for (final j in _jobs.values) {
      j.tool.stop();
    }
  }
}
