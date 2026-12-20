// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Preview panel's two viewers (P11b, the design notes of the player "Version 0.13.0 (P11b)"), Resolve's
/// dual viewer: SOURCE, a film of the list in the source viewer, never on the projector (its
/// picture, mpv's, in a native window over the panel; the scrubber with its in and out brackets, the
/// timecode, the in and out points, the transport, what the sound does), and PROGRAM, what the
/// audience sees (the confidence monitor, as before: off by default, M). Side by side when the panel
/// is wide enough, else two tabs. A border in the accent says which one has the Resolve keys.
/// 0.42.0 (P12i): both are built from the same rows (viewer_rows.dart); side by side, row by row, so the
/// two pictures have the same size and height and their texts and buttons the same lines.
library;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import '../../ui/chips.dart';
import '../../workspace/layout.dart';
import '../../workspace/workspace.dart';
import '../monitor/monitor_preview.dart';
import '../playback/timeline_bar.dart';
import '../shortcuts/viewer_keys.dart';
import 'program_transport.dart';
import 'source_controller.dart';
import 'source_surface.dart';
import 'viewer_rows.dart';

/// The width from which the two viewers stand side by side (else tabs).
const viewersSideBySide = 700.0;

/// 0.42.2 (P12k): below this width SOURCE draws In, Out, Clear, Undo and the sound as icons.
const viewerNarrowButtons = 400.0;

/// 0.42.2 (P12k): a Preview's body below this height: the same icons (the buttons take a row less).
const viewerShortPanel = 360.0;

/// The source viewer shows in the Preview panel while a film is open in it, and always in the Setup
/// layout (0.15.0: Show and Rehearsal keep the program alone until the operator opens one, T).
bool sourceShown(AppScope scope) => sourceShownIn(scope.source, scope.workspace);

bool sourceShownIn(SourceController source, WorkspaceController workspace) =>
    source.isOpen || workspace.state.active == NamedLayout.setup;

ViewerFocusFrame _sourceFrame(SourceController src) => src.isOpen
    ? ViewerFocusFrame(frameKey: const Key('source-panel'), focused: src.sourceFocused, onFocus: () => src.setFocus(ViewerFocus.source))
    : ViewerFocusFrame(frameKey: const Key('source-waiting'), focused: false, onFocus: () => src.say(null));

ViewerFocusFrame _programFrame(SourceController src) {
  final focused = src.isOpen && !src.sourceFocused;
  return ViewerFocusFrame(frameKey: const Key('program-viewer'), focused: focused, onFocus: () => src.setFocus(ViewerFocus.program));
}

/// The Preview panel's body: the source viewer and the program's confidence monitor.
class ViewersPanel extends StatelessWidget {
  const ViewersPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final c = k.c;
    return LayoutBuilder(
      builder: (context, box) => ListenableBuilder(
        listenable: Listenable.merge([scope.source, scope.workspace]),
        builder: (context, _) {
          final src = scope.source;
          final ws = scope.workspace;
          // 0.42.2 (P12k): the panel's body the viewers' rows need (their slack in this body) with the smallest and a
          // comfortable picture, for the workspace.
          void need(double slack) {
            final rows = box.maxHeight - slack;
            ws.reportBodyNeed(PanelId.preview, (must: rows + viewerMinPicture, want: rows + viewerTightPicture));
            // SPLIT HERE's strip in a Preview whose column has no room for it (the Show layout's narrow Preview, a
            // window at 150 %): the Preview is maximised while the split is prepared (after the column's new plan),
            // and given back when it ends.
            if (src.split == null || src.splitMaximised) return;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              final must = ws.bodyNeedOf(PanelId.preview)?.must;
              final h = context.mounted ? context.size?.height : null;
              if (src.split == null || src.splitMaximised || ws.state.maximised != null || must == null || h == null) return;
              if (h + 0.5 < must) {
                src.splitMaximised = true;
                ws.apply(const ToggleMaximised(PanelId.preview));
              }
            });
            WidgetsBinding.instance.scheduleFrame();
          }
          if (src.split == null && src.splitMaximised) {
            src.splitMaximised = false;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (ws.state.maximised == PanelId.preview) ws.apply(const ToggleMaximised(PanelId.preview));
            });
          }
          // 0.42.2: a short Preview draws SOURCE's In, Out, Clear, Undo and the sound as icons (one row less).
          final compact = box.maxHeight < viewerShortPanel;
          if (!sourceShown(scope)) {
            if (ws.bodyNeedOf(PanelId.preview) != null) {
              WidgetsBinding.instance.addPostFrameCallback((_) => ws.reportBodyNeed(PanelId.preview, null));
            }
            return const ProgramViewer();
          }
          if (box.maxWidth >= viewersSideBySide) {
            return DualViewer(
              source: sourceRows(context, compact: compact),
              program: programRows(focused: _programFrame(src).focused),
              sourceFrame: _sourceFrame(src),
              programFrame: _programFrame(src),
              onNeed: need,
            );
          }
          final tab = src.tab;
          Widget tabButton(ViewerFocus f, String label) => Semantics(
            button: true,
            selected: tab == f,
            label: label,
            child: GestureDetector(
              key: Key('viewer-tab-${f.name}'),
              onTap: () => src.setTab(f),
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: k.s.l, vertical: k.s.xs),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: tab == f ? c.accentForeground : Colors.transparent, width: 2)),
                ),
                child: ExcludeSemantics(child: Text(label, style: k.text(k.t.label, tab == f ? c.accentForeground : c.textSecondary))),
              ),
            ),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [tabButton(ViewerFocus.source, s.sourceLabel), tabButton(ViewerFocus.program, s.programLabel)]),
              Expanded(child: tab == ViewerFocus.source ? SourceViewer(onNeed: need, compact: compact) : const ProgramViewer()),
            ],
          );
        },
      ),
    );
  }
}

/// PROGRAM: the confidence monitor (what the projector showed about a second ago) with the program's rows, its
/// chip next to the source viewer and, while a film is open there, the border when it has the Resolve keys.
class ProgramViewer extends StatelessWidget {
  const ProgramViewer({super.key, this.onNeed});

  /// 0.42.2: in the Preview's tab, what its rows need (viewer_rows.dart).
  final ViewerNeed? onNeed;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: scope.source,
      builder: (context, _) {
        // Alone (the Show layout, no film in the source viewer): the confidence monitor as it always was,
        // 0.38.0 (P12e) with the program's transport under it.
        if (!sourceShown(scope)) return const _ProgramBody();
        final frame = _programFrame(scope.source);
        return ViewerColumn(rows: programRows(focused: frame.focused), frame: frame, onNeed: onNeed);
      },
    );
  }
}

/// The program alone (no header): the confidence picture and the rows under it, SOURCE's order (0.42.0: the
/// timecode's line under the bar, then the buttons); a short panel leaves out the bar, then the text line (the
/// timecode then follows the buttons).
class _ProgramBody extends StatelessWidget {
  const _ProgramBody();

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    return LayoutBuilder(
      builder: (context, box) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(height: k.s.s),
        const Expanded(child: MonitorPreview()),
        if (box.maxHeight >= 240) const ProgramBar(),
        if (box.maxHeight >= 150) const ProgramInfo(),
        if (box.maxHeight >= 120) ProgramTransport(timecode: box.maxHeight < 150),
      ]),
    );
  }
}

/// SOURCE: a film of the list in the source viewer.
class SourceViewer extends StatelessWidget {
  const SourceViewer({super.key, this.inSight = true, this.onNeed, this.compact = false});

  /// The panel's body shows (not collapsed, hidden or behind a maximised one).
  final bool inSight;

  /// 0.42.2: in the Preview's tab, what its rows need (viewer_rows.dart).
  final ViewerNeed? onNeed;

  /// 0.42.2: a short Preview: SOURCE's In, Out, Clear, Undo and the sound as icons.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final src = AppScope.of(context).source;
    return ListenableBuilder(
      listenable: src,
      builder: (context, _) => ViewerColumn(rows: sourceRows(context, inSight: inSight, compact: compact), frame: _sourceFrame(src), onNeed: onNeed),
    );
  }
}

/// SOURCE's rows (viewer_rows.dart); without a film the picture's place says how to open one.
///
/// 0.42.2 (P12k): [compact] (a short Preview), and a narrow viewer, draw In, Out, Clear, Undo and the sound as icons.
ViewerRows sourceRows(BuildContext context, {bool inSight = true, bool compact = false}) {
  final scope = AppScope.of(context);
  final src = scope.source;
  final s = scope.strings;
  final k = Skin.of(context);
  final c = k.c;
  final st = src.state;
  final focused = src.sourceFocused;
  final msg = src.message;
  final pad = EdgeInsets.symmetric(horizontal: k.s.l);
  final chip = StatusChip(
    focused && st.open ? s.keysSource : s.sourceLabel,
    tone: focused && st.open ? Tone.accent : Tone.neutral,
    textKey: const Key('source-keys'),
  );
  Widget? noteOf(String? note, {required bool warn}) => note == null
      ? null
      : Padding(
          padding: EdgeInsets.fromLTRB(k.s.l, 0, k.s.l, k.s.xs),
          child: Text(
            note,
            key: Key(warn ? 'source-message' : 'source-light'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: k.text(k.t.bodySmall, warn ? c.warning : c.textSecondary),
          ),
        );
  if (!st.open) {
    return ViewerRows(
      header: Padding(padding: viewerHeaderPadding(k), child: Row(children: [chip])),
      picture: Padding(
        padding: pad,
        child: ColoredBox(
          color: c.picture,
          child: Center(child: PictureWords(s.sourceEmpty, textKey: const Key('source-empty'), style: k.text(k.t.body, c.timecode))),
        ),
      ),
      bar: const SizedBox(height: 44),
      // PROGRAM's empty rows: no timecode, the transport there but off, so the two viewers keep the same lines.
      info: const ViewerInfoLine(timecode: '--:--:--:--', timecodeKey: Key('source-timecode'), remainingKey: Key('source-remaining')),
      buttons: Padding(
        padding: viewerButtonsPadding(k),
        child: Wrap(spacing: k.s.xs, runSpacing: k.s.xs, crossAxisAlignment: WrapCrossAlignment.center, children: [
          for (final (a, icon) in _transport) _ViewerButton(a, '', icon: icon, onPressed: null),
        ]),
      ),
      note: noteOf(msg == null ? null : s.msg(msg), warn: true),
    );
  }
  final marks = TimelineMarks.ofSource(st, item: scope.playback.state.show.items.where((i) => i.id == st.itemId).firstOrNull);
  final r = st.frameRate;
  String t(double? v, String none) => v == null ? none : s.inOutTime(v, r);
  final end = st.duration == null ? null : (st.outS ?? st.duration!);
  final plays = end == null ? null : end - (st.inS ?? 0);
  final left = end == null ? null : (end - st.position).clamp(0, end).toDouble();
  final noMarks = st.inS == null && st.outS == null;
  return ViewerRows(
    header: Padding(
      padding: viewerHeaderPadding(k),
      child: Row(
        children: [
          chip,
          SizedBox(width: k.s.m),
          Expanded(
            child: Text(
              st.title ?? '',
              key: const Key('source-title'),
              overflow: TextOverflow.ellipsis,
              style: k.text(k.t.bodyLarge, c.textPrimary),
            ),
          ),
          SizedBox(width: k.s.m),
          Text(
            st.loading ? s.sourceOpening : s.sourceSpeed(st.speed),
            key: const Key('source-speed'),
            style: k.text(k.t.bodySmall, st.playing ? c.success : c.textSecondary),
          ),
          SizedBox(width: k.s.xs),
          Tooltip(
            message: s.keyTooltip(s.sourceClose, 'Ctrl+W'),
            excludeFromSemantics: true,
            child: Semantics(
              button: true,
              label: s.keySemantics(s.sourceClose, 'Ctrl+W'),
              child: GestureDetector(
                key: const Key('source-close'),
                onTap: src.close,
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Padding(
                    padding: EdgeInsets.all(k.s.xxs),
                    child: Icon(Icons.close_rounded, size: 18, color: c.textSecondary),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
    // P11c: SPLIT HERE's strip above the picture, always in sight.
    strip: src.split != null ? const SplitStrip() : null,
    picture: Padding(
      padding: pad,
      child: SourceSurface(
        key: const Key('source-picture'),
        visible: inSight,
        onPlace: src.placeSurface,
        child: src.surface == null ? Text(s.sourceNoPicture, style: k.text(k.t.bodySmall, c.timecode)) : null,
      ),
    ),
    bar: Padding(
      padding: pad,
      child: marks == null
          ? const SizedBox(height: 44)
          : TimelineBar(
              barKey: const Key('source-scrubber'),
              marks: marks,
              semanticLabel: s.sourceScrubLabel,
              semanticValue: s.sourceScrubValue(st),
              labelFor: (x) => s.scrubLabel(x, st.rate),
              onSeek: (x, {required fast}) {
                src.setFocus(ViewerFocus.source);
                src.seekTo(x, fast: fast);
              },
              onFrames: (n) => src.step(n),
              onSeconds: (n) => src.seekBy(n.toDouble()),
              onMarkDrop: (isIn, x) => src.dragMark(isIn: isIn, t: x),
            ),
    ),
    info: ViewerInfoLine(
      timecode: st.timecode,
      timecodeKey: const Key('source-timecode'),
      pairs: [
        (s.inLabelShort, t(st.inS, s.inNotSet), const Key('source-in')),
        (s.outLabelShort, t(st.outS, s.outNotSet), const Key('source-out')),
        if (!noMarks && plays != null) (s.trimmedLabel, formatClock(plays), const Key('source-plays')),
      ],
      extra: noMarks ? Text(s.sourceNoMarks, key: const Key('source-no-marks'), style: k.text(k.t.bodySmall, c.textSecondary)) : null,
      remaining: left == null ? null : s.remaining(formatClock(left)),
      remainingKey: const Key('source-remaining'),
    ),
    buttons: Padding(
      padding: viewerButtonsPadding(k),
      // 0.42.2 (P12k): a narrow viewer (the Show layout's Preview, a window at 150 %) draws In, Out, Clear, Undo and
      // the sound as icons (their words in the tooltips and for screen readers), so the buttons take two rows.
      child: LayoutBuilder(builder: (context, box) {
        final narrow = compact || box.maxWidth < viewerNarrowButtons;
        final sound = st.soundName == null ? s.sourceSoundNone : (st.soundOn ? s.sourceSoundOn(st.soundName!) : s.sourceSoundOff);
        return Wrap(
          spacing: k.s.xs,
          runSpacing: k.s.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            // 0.17.0: J, K and L as Resolve draws them: the icon, the key in the tooltip; 0.42.0 (P12i): PROGRAM's
            // transport in its order, Play / Stop (Space) after J.
            _ViewerButton(ViewerAction.reverse, '', icon: Icons.fast_rewind_rounded, onPressed: src.reverse),
            _ViewerButton(ViewerAction.playStop, '',
                icon: st.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, onPressed: src.playStop),
            _ViewerButton(ViewerAction.stop, '', icon: Icons.stop_rounded, onPressed: src.stop),
            _ViewerButton(ViewerAction.forward, '', icon: Icons.fast_forward_rounded, onPressed: src.forward),
            _ViewerButton(ViewerAction.frameBack, '', icon: Icons.skip_previous_rounded, onPressed: () => src.step(-1)),
            _ViewerButton(ViewerAction.frameForward, '', icon: Icons.skip_next_rounded, onPressed: () => src.step(1)),
            _ViewerButton(ViewerAction.setIn, s.setIn, icon: narrow ? Icons.first_page_rounded : null, iconOnly: narrow, onPressed: src.setIn),
            _ViewerButton(ViewerAction.setOut, s.setOut, icon: narrow ? Icons.last_page_rounded : null, iconOnly: narrow, onPressed: src.setOut),
            _ViewerButton(ViewerAction.clearBoth, s.clearButton,
                icon: narrow ? Icons.backspace_outlined : null, iconOnly: narrow, onPressed: src.clearBoth),
            _ViewerButton(ViewerAction.undo, s.undoButton,
                icon: narrow ? Icons.undo_rounded : null, iconOnly: narrow, onPressed: src.canUndo ? src.undo : null),
            // P11c: SPLIT HERE (Resolve's blade).
            _ViewerButton(ViewerAction.split, '',
                icon: Icons.content_cut_rounded,
                onPressed: src.split == null ? () => runViewerAction(context, ViewerAction.split) : null),
            SkinButton(
              key: const Key('source-sound'),
              label: narrow ? '' : sound,
              kind: ButtonKind.toggle,
              selected: st.soundOn,
              icon: st.soundOn ? Icons.volume_up_rounded : Icons.volume_off_rounded,
              keyHint: 'Shift+M',
              tooltip: narrow ? s.keyTooltip(sound, 'Shift+M') : null,
              semanticLabel: narrow ? s.keySemantics(sound, 'Shift+M') : null,
              onPressed: st.soundName == null ? null : src.toggleSound,
            ),
          ],
        );
      }),
    ),
    note: msg != null ? noteOf(s.msg(msg), warn: true) : noteOf(st.light ? s.sourceLight : null, warn: false),
  );
}

/// The transport's actions and icons, PROGRAM's order (without a film: shown, off).
const _transport = [
  (ViewerAction.reverse, Icons.fast_rewind_rounded),
  (ViewerAction.playStop, Icons.play_arrow_rounded),
  (ViewerAction.stop, Icons.stop_rounded),
  (ViewerAction.forward, Icons.fast_forward_rounded),
  (ViewerAction.frameBack, Icons.skip_previous_rounded),
  (ViewerAction.frameForward, Icons.skip_next_rounded),
];

/// A button of the source viewer with its Resolve key, in the tooltip (0.17.0); an empty [label]:
/// the icon alone (J, K, L, the frame steps, SPLIT HERE), as Resolve draws them.
class _ViewerButton extends StatelessWidget {
  const _ViewerButton(this.action, this.label, {this.icon, this.iconOnly = false, required this.onPressed});

  final ViewerAction action;
  final String label;
  final IconData? icon;

  /// 0.42.2: the [icon] alone, [label] in the tooltip and for screen readers (a narrow viewer).
  final bool iconOnly;
  final Future<void> Function()? onPressed;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).strings;
    final key = viewerKeyLabel(action);
    final f = onPressed;
    final name = s.viewerActionLabel(action);
    return SkinButton(
      key: Key('source-${action.name}'),
      label: iconOnly ? '' : label,
      icon: icon,
      keyHint: key,
      tooltip: key.isEmpty ? name : s.keyTooltip(label.isEmpty ? name : label, key),
      semanticLabel: key.isEmpty ? name : s.keySemantics(name, key),
      onPressed: f == null ? null : () => f(),
    );
  }
}

/// SPLIT HERE being prepared (P11c): where it cuts (the frame on screen, or SMART CUT's choice, each
/// shown in the picture when chosen), what SMART CUT found, Enter for the dialog, Esc to cancel.
class SplitStrip extends StatelessWidget {
  const SplitStrip({super.key});

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: AppScope.of(context).source, builder: (context, _) => _strip(context));

  Widget _strip(BuildContext context) {
    final scope = AppScope.of(context);
    final src = scope.source;
    final s = scope.strings;
    final k = Skin.of(context);
    final c = k.c;
    final d = src.split;
    if (d == null) return const SizedBox.shrink();
    final r = src.state.frameRate;
    final cut = src.splitCut ?? d.exactCut;
    final a = d.analysis;
    final cands = a?.candidates ?? const <CutCandidate>[];
    // 0.39.0 (P12f): the places the film suggests (its chapters, its DCP's reels at 40-60 %)
    final item = scope.playback.state.show.items.where((i) => i.id == d.itemId).firstOrNull;
    final places = item == null ? const <FilmPlace>[] : intermissionPlacesOf(item, duration: src.state.duration);
    final status = d.looking
        ? s.smartCutLooking
        : a == null
            ? null
            : a.error != null
                ? s.smartCutFailed(a.error!)
                : cands.isEmpty
                    ? s.smartCutNothing
                    : s.smartCutFound(cands.length);
    return Container(
      key: const Key('split-strip'),
      margin: EdgeInsets.fromLTRB(k.s.l, 0, k.s.l, k.s.xs),
      padding: EdgeInsets.all(k.s.s),
      decoration: BoxDecoration(border: Border.all(color: c.accentForeground), borderRadius: BorderRadius.circular(k.r.m)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(
          liveRegion: true,
          child: Text(s.splitStripTitle(s.timecodeOf(cut, r)), key: const Key('split-strip-title'), style: k.text(k.t.body, c.textPrimary)),
        ),
        SizedBox(height: k.s.xs),
        Wrap(spacing: k.s.xs, runSpacing: k.s.xs, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SkinButton(
            key: const Key('cut-exact'),
            label: s.cutExact,
            kind: ButtonKind.toggle,
            selected: d.choice < 0,
            onPressed: () => src.chooseCut(-1),
          ),
          for (var i = 0; i < cands.length; i++)
            SkinButton(
              key: Key('cut-$i'),
              label: s.cutCandidate(cands[i], r),
              kind: ButtonKind.toggle,
              selected: d.choice == i,
              onPressed: () => src.chooseCut(i),
            ),
          if (places.isNotEmpty) Text(s.placesStrip, style: k.text(k.t.bodySmall, c.textSecondary)),
          for (final p in places)
            SkinButton(
              key: Key('cut-place-${p.at}'),
              label: s.place(p.kind, p.label, s.inOutTime(p.at, r)),
              tooltip: s.placeTip(p.kind, p.label),
              kind: ButtonKind.toggle,
              selected: d.choice < 0 && (cut - p.at).abs() < 1 / r.fps,
              onPressed: () => src.cutAtPlace(p.at),
            ),
          SizedBox(width: k.s.s),
          SkinButton(
            key: const Key('split-next'),
            label: s.splitNext,
            kind: ButtonKind.primary,
            icon: Icons.content_cut_rounded,
            keyHint: 'Enter',
            onPressed: () => runViewerAction(context, ViewerAction.split),
          ),
          SkinButton(key: const Key('split-cancel'), label: s.cancel, onPressed: src.cancelSplit),
        ]),
        if (status != null)
          Padding(
            padding: EdgeInsets.only(top: k.s.xs),
            child: Text(status, key: const Key('smart-cut-status'), style: k.text(k.t.bodySmall, c.textSecondary)),
          ),
      ]),
    );
  }
}

/// The header's indicator while the source viewer is open: which viewer has the Resolve keys (a click
/// switches, as Q). It also says to Narrator what the source viewer just did.
class KeysChip extends StatefulWidget {
  const KeysChip({super.key});

  @override
  State<KeysChip> createState() => _KeysChipState();
}

class _KeysChipState extends State<KeysChip> {
  SourceController? _src;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final src = AppScope.of(context).source;
    if (!identical(src, _src)) {
      _src?.removeListener(_announce);
      _src = src..addListener(_announce);
    }
  }

  @override
  void dispose() {
    _src?.removeListener(_announce);
    super.dispose();
  }

  void _announce() {
    final src = _src;
    final what = src?.pendingAnnouncement;
    if (src == null || what == null || !mounted) return;
    src.pendingAnnouncement = null;
    final scope = AppScope.of(context);
    final text = scope.strings.sourceAnnounce(what, src.state);
    if (text.isEmpty) return;
    SemanticsService.sendAnnouncement(View.of(context), text, Directionality.of(context));
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    return ListenableBuilder(
      listenable: scope.source,
      builder: (context, _) {
        final src = scope.source;
        if (!src.isOpen) return const SizedBox.shrink();
        final onSource = src.sourceFocused;
        return Padding(
          padding: EdgeInsets.only(left: k.s.l),
          child: Tooltip(
            message: s.keysHint,
            child: Semantics(
              button: true,
              label: s.keysChipSemantics,
              value: onSource ? s.keysSource : s.keysProgram,
              child: GestureDetector(
                onTap: () {
                  final m = src.toggleFocus();
                  if (m != null) scope.playback.message = s.msg(m);
                },
                child: StatusChip(
                  onSource ? s.keysSource : s.keysProgram,
                  textKey: const Key('keys-chip'),
                  tone: onSource ? Tone.accent : Tone.success,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
