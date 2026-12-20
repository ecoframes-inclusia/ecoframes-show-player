// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// A DCP in the playlist (0.37.0, P12d; ADR-0027 point 4): added from a dropped folder or the Show file menu (read
/// with dcp.py into the item's `dcp` record, one step of Ctrl+Z), and the Convert DCP… window: what is in it, how
/// long a conversion takes here (and the faster H.264 one), Convert with its progress and Stop, the plain refusal of
/// an encrypted DCP, a failure in the tool's words.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../l10n/dcp_strings.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import '../../ui/chips.dart';
import '../../ui/dialog_footer.dart';
import '../../workspace/arrange.dart' show announce;
import 'dcp_controller.dart';

/// Adds the DCP [folder] at [at] (null = the end), read first; selects it and says what to do next.
Future<void> addDcpFolder(BuildContext context, String folder, {int? at}) async {
  final scope = AppScope.of(context);
  final pb = scope.playback;
  final ed = scope.editor;
  final dcp = scope.dcp;
  if (ed == null) return;
  final t = scope.strings.dcp;
  pb.message = t.reading;
  final show = pb.state.show;
  final rel = showRelativePath(folder, show.baseDir);
  final rec = dcp == null ? DcpRecord(folder: rel, bytes: folderBytes(folder)) : await dcp.read(folder, rel);
  final r = await ed.apply(AddDcp(folder, rec.toJson(), at: at, endAction: scope.workspace.state.newItems.endAction));
  scope.source.rememberEdit(r, t.addFolder);
  final ids = r.addedIds;
  if (ids.isEmpty) return;
  final i = r.after.items.indexWhere((it) => it.id == ids.first);
  if (i >= 0) pb.commands.select(i);
  final name = i >= 0 ? r.after.items[i].displayTitle : fileName(folder);
  pb.message = rec.state == DcpState.notConverted ? t.added(name) : (rec.message ?? t.rowRefused);
  if (context.mounted) announce(context, pb.message!);
}

/// The item's DCP line in the playlist (null: not a DCP item).
String? dcpRowLine(DcpText t, ShowItem item, DcpJob? job) {
  final r = DcpRecord.of(item);
  if (r == null) return null;
  if (job != null) return t.rowConverting(job.stage == 'convert' ? job.percent : null, job.stage == 'convert' ? job.etaS : null);
  return switch (r.state) {
    DcpState.notConverted => t.rowNotConverted(r.estimateS),
    DcpState.converted => t.rowConverted,
    DcpState.failed => t.rowFailed,
    DcpState.encrypted => t.rowEncrypted,
    DcpState.refused => t.rowRefused,
  };
}

Future<void> showDcpWindow(BuildContext context, String itemId) => showDialog<void>(
      context: context,
      builder: (_) => DcpWindow(itemId: itemId),
    );

class DcpWindow extends StatefulWidget {
  const DcpWindow({super.key, required this.itemId});

  final String itemId;

  @override
  State<DcpWindow> createState() => _DcpWindowState();
}

class _DcpWindowState extends State<DcpWindow> {
  String? _note;
  Tone _tone = Tone.neutral;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final it = _item;
      final dcp = AppScope.of(context).dcp;
      final r = it == null ? null : DcpRecord.of(it);
      if (it != null && dcp != null && r != null && r.state == DcpState.notConverted && r.estimateS == null && dcp.whyNot(it) == null) {
        unawaited(dcp.estimate(it));
      }
    });
  }

  ShowItem? get _item => AppScope.of(context).playback.state.show.items.where((it) => it.id == widget.itemId).firstOrNull;

  String _why(DcpText t, DcpRefused w) => switch (w) {
        DcpRefused.filmOn => t.filmOn,
        DcpRefused.showMode => t.showMode,
        DcpRefused.noTools => t.noTools,
        _ => '',
      };

  Future<void> _convert({String? codec}) async {
    final scope = AppScope.of(context);
    final t = scope.strings.dcp;
    final it = _item;
    if (it == null || scope.dcp == null) return;
    setState(() => _note = null);
    final w = await scope.dcp!.convert(it, codec: codec);
    if (!mounted) return;
    setState(() {
      if (w == null) {
        _tone = Tone.success;
        _note = t.converted(it.displayTitle);
        scope.playback.message = _note;
      } else if (w == DcpRefused.stopped) {
        _tone = Tone.warning;
        _note = t.stoppedNote;
      } else {
        _tone = Tone.danger;
        _note = w == DcpRefused.cannot ? t.failed(scope.dcp!.notes[widget.itemId] ?? '') : _why(t, w);
      }
    });
    if (_note != null) announce(context, _note!);
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final t = scope.strings.dcp;
    final k = Skin.of(context);
    final c = k.c;
    final small = k.text(k.t.bodySmall, c.textSecondary);
    final dcp = scope.dcp;
    return ListenableBuilder(
      listenable: Listenable.merge([scope.playback, ?dcp]),
      builder: (context, _) {
        final it = _item;
        final r = it == null ? null : DcpRecord.of(it);
        final job = dcp?.jobOf(widget.itemId);
        final why = it == null || dcp == null ? null : dcp.whyNot(it);
        final canConvert = why == null && r != null && !r.plays;
        final convertible = r != null && !r.plays && r.state != DcpState.encrypted && r.state != DcpState.refused;
        return CallbackShortcuts(
          bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(context).pop()},
          child: Dialog(
            backgroundColor: c.panelRaised,
            insetPadding: EdgeInsets.all(k.s.xxl),
            child: SizedBox(
              width: 760,
              child: Padding(
                padding: EdgeInsets.all(k.s.xl),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Semantics(
                    header: true,
                    child: Text(t.title(it?.displayTitle ?? ''), overflow: TextOverflow.ellipsis, style: k.text(k.t.heading, c.textPrimary)),
                  ),
                  if (r != null) ...[
                    SizedBox(height: k.s.s),
                    if (r.title.isNotEmpty) SelectableText(r.title, style: k.text(k.t.body, c.textPrimary)),
                    SizedBox(height: k.s.xs),
                    for (final line in [
                      if (r.reels > 0) t.facts(r),
                      if (r.width > 0) t.picture(r),
                      if (r.channels > 0) t.sound(r),
                      if (r.reels > 0) t.subtitles(r),
                      t.size(r),
                      if (t.cplOf(r).isNotEmpty) t.cplOf(r),
                    ])
                      Text(line, style: small),
                    SizedBox(height: k.s.m),
                    if (r.state == DcpState.encrypted) ...[
                      Text(t.encryptedHeading, style: k.text(k.t.bodyLarge, c.danger)),
                      Text(r.message ?? t.rowEncrypted,
                          key: const Key('dcp-refusal'), style: k.text(k.t.body, c.textPrimary)),
                    ] else if (r.state == DcpState.refused)
                      Text(r.message ?? '', key: const Key('dcp-refusal'), style: k.text(k.t.body, c.danger))
                    else if (r.plays)
                      StatusChip(t.copyAt(r.copy ?? ''), tone: Tone.success, textKey: const Key('dcp-copy'))
                    else ...[
                      if (dcp != null && dcp.estimating(widget.itemId))
                        Text(t.estimating, key: const Key('dcp-estimating'), style: small)
                      else if (r.estimateS != null) ...[
                        Text(t.estimate(r.estimateS!, r.estimateEncoder), key: const Key('dcp-estimate'), style: k.text(k.t.body, c.textPrimary)),
                        if (r.altS != null) Text(t.alternative(r.altS!, r.altEncoder), key: const Key('dcp-alternative'), style: small),
                      ],
                      if (r.state == DcpState.failed && r.message != null)
                        Padding(padding: EdgeInsets.only(top: k.s.xs), child: Text(t.failed(r.message!), style: k.text(k.t.body, c.danger))),
                      if (why != null && why != DcpRefused.busy && _why(t, why).isNotEmpty)
                        Padding(padding: EdgeInsets.only(top: k.s.xs), child: StatusChip(_why(t, why), tone: Tone.warning, textKey: const Key('dcp-why'))),
                    ],
                  ],
                  if (job != null) ...[
                    SizedBox(height: k.s.m),
                    Text(t.progress(job.stage, job.percent, job.etaS), key: const Key('dcp-progress'), style: k.text(k.t.body, c.textPrimary)),
                    SizedBox(height: k.s.xs),
                    LinearProgressIndicator(value: job.percent == null ? null : (job.percent! / 100).clamp(0.0, 1.0)),
                    if (job.message != null) Text(job.message!, maxLines: 1, overflow: TextOverflow.ellipsis, style: small),
                  ],
                  if (_note != null) Padding(padding: EdgeInsets.only(top: k.s.m), child: StatusChip(_note!, tone: _tone, textKey: const Key('dcp-note'))),
                  // 0.49.0 (item 31, fix 2): the shared footer: BLACKOUT, the H.264 conversion or Stop, Close, Convert.
                  DialogFooter(
                    padding: DialogFooter.inside,
                    secondary: [
                      if (job != null)
                        SkinButton(
                            focusable: true, size: ButtonSize.dialog, key: const Key('dcp-stop'), label: t.stop, onPressed: () => dcp!.stop(widget.itemId))
                      else if (r != null && convertible && r.altCodec != null)
                        SkinButton(
                            focusable: true,
                            size: ButtonSize.dialog,
                            key: const Key('dcp-convert-h264'),
                            label: t.convertH264,
                            onPressed: canConvert ? () => _convert(codec: r.altCodec) : null),
                    ],
                    cancel: DialogFooter.cancelButton(context, t.close, () => Navigator.of(context).pop(), key: const Key('dcp-close')),
                    primary: job == null && convertible
                        ? SkinButton(
                            focusable: true,
                            kind: ButtonKind.primary,
                            size: ButtonSize.dialog,
                            key: const Key('dcp-convert'),
                            label: t.convert,
                            onPressed: canConvert ? () => _convert() : null)
                        : null,
                  ),
                ]),
              ),
            ),
          ),
        );
      },
    );
  }
}
