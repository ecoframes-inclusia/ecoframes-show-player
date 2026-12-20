// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import '../../ui/icons.dart';
import '../dcp/dcp_window.dart';
import '../schedule/day_strip.dart';
import '../editor/editor_actions.dart';
import '../shortcuts/action_runner.dart';
import '../shortcuts/key_map.dart';
import '../../l10n/playlist_strings.dart' show FilmCheckBadgeWords;
import '../../l10n/strings.dart';
import 'added_films.dart';
import 'film_checks.dart';
import 'item_actions.dart';
import 'item_readiness.dart';
import 'row_start_end.dart';

/// Each row's key, by item id: where a drop landed, where Shift+F10 opens the item's menu (P11t).
final playlistRowKeys = <String, GlobalKey>{};

/// The Playlist panel: the items in order with their poster thumbnails (P5); the selection
/// (Up/Down) and the loaded film marked. A click selects, a double click opens the film in the source
/// viewer. The editor (P3b): Add and Intermission at the top (they add to the show), a handle on each
/// row to drag it to another place, films dropped from File Explorer added after the row they land on
/// (at the end below the last row). 0.28.0 (P11t, a request): each item's own actions (Play
/// now, Cue, Edit, Remove ...) in its right-click menu (item_actions.dart), no longer as buttons.
class PlaylistPanel extends StatefulWidget {
  const PlaylistPanel({super.key});

  @override
  State<PlaylistPanel> createState() => _PlaylistPanelState();
}

class _PlaylistPanelState extends State<PlaylistPanel> {
  Map<String, GlobalKey> get _rows => playlistRowKeys;
  bool _dragOver = false;

  /// The place for files dropped at [global]: after the row under it; null = the end.
  int? _dropIndex(Offset global, List<ShowItem> items) {
    for (var i = 0; i < items.length; i++) {
      final box = _rows[items[i].id]?.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) continue;
      // (in the row's own space: the app's zoom, AppZoom, scales the window's)
      final y = box.globalToLocal(global).dy;
      if (y >= 0 && y < box.size.height) return i + 1;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([scope.playback, scope.schedule, scope.thumbs, scope.checks, ?scope.dcp, ?scope.filmChecks]),
      builder: (context, _) {
        final st = scope.playback.state;
        final sched = scope.schedule.view;
        final items = st.show.items;
        // 0.49.0 (item 18): each item's place in the day (how it starts, its length and end, what follows)
        final plan = dayPlanOf(scope);
        final canEdit = scope.editor != null && st.showPath != null;
        _rows.removeWhere((id, _) => !items.any((it) => it.id == id));
        final list = ReorderableListView.builder(
          buildDefaultDragHandles: false,
          padding: EdgeInsets.only(bottom: k.s.m),
          itemCount: items.length,
          // (its place after the move: the list without the item counted already)
          onReorderItem: (from, to) {
            if (to != from) moveItem(context, items[from].id, to);
          },
          itemBuilder: (context, i) => _Row(
            key: _rows.putIfAbsent(items[i].id, GlobalKey.new),
            index: i,
            item: items[i],
            state: st,
            timed: sched.startFor(i),
            block: i < plan.blocks.length ? plan.blocks[i] : null,
            ready: itemReadiness(scope, items[i]),
            draggable: canEdit && !(st.locked && st.itemIndex == i),
            editable: canEdit,
            thumb: items[i].isIntermission ? null : scope.thumbs.of(st.show.resolve(items[i].film)),
          ),
        );
        // 0.49.0 (item 18): the day strip only where the list keeps room for its rows (the Show layout's smallest
        // playlist at 125 % has 140 px: the strip would push the rows out)
        return LayoutBuilder(builder: (context, box) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (scope.editor != null)
              Padding(
                padding: EdgeInsets.fromLTRB(k.s.m, k.s.m, k.s.m, k.s.s),
                child: Wrap(spacing: k.s.xs, runSpacing: k.s.xs, children: [
                  _EditButton(PlayerAction.addFilms, s.add, enabled: canEdit),
                  // 0.42.2 (P12k, our report of 2026-10-15): Add DCP folder in sight, next to Add films.
                  _DcpButton(enabled: canEdit),
                  // P11c: an intermission after the selection. (P11t: Edit, Remove, Up, Down and Join
                  // are each item's: its right-click menu, their keys, the handle, Edit film.)
                  _EditButton(PlayerAction.addIntermission, s.intermissionButton, enabled: canEdit),
                ]),
              ),
            // 0.49.0 (item 18): the day strip (blocks, the day's end, on time or running late with its one suggestion)
            if (items.isNotEmpty && box.maxHeight >= 220) const DayStrip(),
            // 0.50.0 (P16, item 23c): the films just added, each with its result in plain words as it is checked
            if (items.isNotEmpty) AddedFilmsCard(maxHeight: box.maxHeight * 0.4),
            if (items.isEmpty)
              Padding(
                padding: EdgeInsets.all(k.s.xl),
                child: Text(st.showPath == null ? s.noShowHint : s.playlistEmpty, style: k.text(k.t.body, k.c.textSecondary)),
              ),
            Expanded(
              child: DropTarget(
                enable: scope.editor != null,
                onDragEntered: (_) => setState(() => _dragOver = true),
                onDragExited: (_) => setState(() => _dragOver = false),
                onDragDone: (d) {
                  setState(() => _dragOver = false);
                  addDroppedFiles(context, [for (final f in d.files) f.path], at: _dropIndex(d.globalPosition, items));
                },
                child: Container(
                  decoration: BoxDecoration(
                    border: Border.all(color: _dragOver ? k.c.focusRing : Colors.transparent, width: 2),
                  ),
                  child: _dragOver && items.isEmpty
                      ? Center(child: Text(s.dropHere, style: k.text(k.t.body, k.c.accentForeground)))
                      : list,
                ),
              ),
            ),
          ],
        ));
      },
    );
  }
}

/// "5 items" in the Playlist's header.
class PlaylistTrailing extends StatelessWidget {
  const PlaylistTrailing({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final k = Skin.of(context);
    return ListenableBuilder(
      listenable: scope.playback,
      builder: (context, _) =>
          Text(scope.strings.itemCount(scope.playback.state.show.items.length), style: k.text(k.t.label, k.c.textSecondary)),
    );
  }
}

/// A small button of the editor with its icon; its key in the tooltip (and for screen readers).
/// Add DCP folder (0.42.2): a DCP folder, or a folder that holds several DCPs, after the selected item.
class _DcpButton extends StatelessWidget {
  const _DcpButton({required this.enabled});

  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final t = AppScope.of(context).strings.dcp;
    return Tooltip(
      message: t.addButtonTip,
      excludeFromSemantics: true,
      child: SkinButton(
        key: const Key('playlist-addDcp'),
        label: t.addButton,
        icon: Icons.folder_open_rounded,
        semanticLabel: t.addButtonTip,
        onPressed: enabled ? () => pickDcpFolder(context) : null,
      ),
    );
  }
}

class _EditButton extends StatelessWidget {
  const _EditButton(this.action, this.label, {required this.enabled});

  final PlayerAction action;
  final String label;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).strings;
    return Tooltip(
      message: '${s.actionLabel(action)} (${keyLabel(action)})',
      excludeFromSemantics: true,
      child: SkinButton(
        key: Key('playlist-${action.name}'),
        label: label,
        icon: actionIcon(action),
        semanticLabel: '${s.actionLabel(action)}, key ${keyLabel(action)}',
        onPressed: enabled ? () => runAction(context, action) : null,
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(
      {super.key,
      required this.index,
      required this.item,
      required this.state,
      this.timed,
      this.block,
      this.ready,
      this.draggable = false,
      this.editable = false,
      this.thumb});

  final int index;
  final ShowItem item;
  final PlayerState state;

  /// Its timed start, when it has one.
  final TimedStart? timed;

  /// 0.49.0 (item 18): its place in the day, and its readiness (the verdict's checks).
  final DayBlock? block;
  final ItemReady? ready;

  /// Its handle moves it (the editor is on, and it is not the film the output is locked on).
  final bool draggable;

  /// 0.56.8: its start and end words are buttons (the editor is on, a show file is open).
  final bool editable;

  /// Its poster thumbnail (JPEG), when there is one yet.
  final Uint8List? thumb;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final c = k.c;
    final loaded = state.itemIndex == index && state.output == Output.film;
    // P11e: one of several selected items (Shift+click, Ctrl+click, Shift+Up/Down, Ctrl+A).
    final selected = state.selected == index || (scope.playback.multiSelected && scope.playback.selection.ids.contains(item.id));
    // P11c: the intermission on the projector now.
    final running = item.isIntermission && state.intermission?.itemIndex == index;
    // 0.56.5 (F06, our card of 2026-11-18): one colour and one word per state, the same in every skin: PLAYING
    // green (edge and a light tint), CUED / PAUSED / ARMED amber, NEXT (starts by itself) a blue dashed edge with its
    // reason; the selection is a separate outline
    final playing = loaded && !state.ended && !state.paused && state.armedIndex != index;
    final cued = loaded && !state.ended && !playing;
    final auto = autoNextOf(state, scope.schedule.view);
    final next = !loaded && auto?.index == index;
    // 0.57.0 (J): the items that play by themselves after NEXT, one after the other: the same dashed edge, no words
    final chain = autoChainOf(state, scope.schedule.view);
    final at = loaded ? -1 : chain.indexOf(index);
    final inChain = at > 0;
    final dashed = next || inChain;
    final status = running
        ? s.intermissionRunningShort(state.intermission!)
        : !loaded
        ? ''
        : state.ended
            ? s.ended
            : state.startHeld != null
                ? s.pl.waitsForPlay
                : state.armedIndex == index
                ? s.startStatusWord(StartStatus.armed)
                : (state.paused ? (state.position <= (item.inS ?? 0) + 0.05 ? s.cued : s.paused) : s.playing);
    final statusColor = playing ? c.success : (cued ? c.warning : c.textSecondary);
    // 0.37.0 (P12d): a DCP item says its state (not converted, converting N %, encrypted ...)
    final dcp = DcpRecord.of(item);
    final dcpRaw = item.isIntermission ? null : dcpRowLine(s.dcp, item, scope.dcp?.jobOf(item.id));
    final dcpLine = dcpRaw == null ? null : (dcp!.plays ? '$dcpRaw · ${s.endActionShort(item.endAction)}' : dcpRaw);
    final t = timed;
    final timeColor = t == null
        ? c.accentForeground
        : switch (t.status) {
            StartStatus.missed || StartStatus.failed || StartStatus.blocked || StartStatus.disarmed => c.warning,
            StartStatus.started => c.textSecondary,
            _ => c.accentForeground,
          };
    // 0.56.8: the start and end words take the keyboard focus (Tab), nothing else of the row does
    return FocusTraversalGroup(
      policy: ReadingOrderTraversalPolicy(),
      // P11e: Shift and Ctrl as they are when the button goes down (the tap comes after the
      // double-click wait, when Ctrl may be up again).
      child: Listener(
        onPointerDown: (_) {
          _downShift = HardwareKeyboard.instance.isShiftPressed;
          _downCtrl = HardwareKeyboard.instance.isControlPressed;
        },
        child: GestureDetector(
        // P11t: the item's own actions.
        onSecondaryTapDown: (d) => showItemMenu(context, index, d.globalPosition),
        // P11e: Shift+click a range, Ctrl+click one more or one less; a plain click this one alone.
        onTap: () {
          if (_downShift) {
            scope.playback.selectRange(index);
          } else if (_downCtrl) {
            scope.playback.selectToggle(index);
          } else {
            scope.playback.selectOnly(index);
          }
        },
        // P11b: a double click opens the film in the source viewer (Resolve's media pool; never the
        // projector). Enter still cues the selected item to the projector.
        onDoubleTap: () {
          scope.playback.selectOnly(index);
          // P11c: an intermission has no film to open: its editor instead.
          if (item.isIntermission) {
            runAction(context, PlayerAction.editItem);
          } else {
            scope.source.openItem(index);
          }
        },
        child: CustomPaint(
          key: Key('row-state-${item.id}-${playing ? 'playing' : cued ? 'cued' : next ? 'next' : inChain ? 'chain' : 'none'}'),
          // 0.56.5 (F06): NEXT's dashed blue edge (the item that starts by itself after this film or at its time); 0.57.0
          // (J): it goes on through every row that plays by itself after it
          foregroundPainter: dashed
              ? _DashedEdge(c.accentForeground, inset: k.s.s, up: inChain, down: at >= 0 && at < chain.length - 1)
              : null,
          child: Container(
          margin: EdgeInsets.symmetric(horizontal: k.s.s, vertical: k.s.xxs),
          padding: EdgeInsets.fromLTRB(k.s.s, k.s.s, k.s.xs, k.s.s),
          decoration: BoxDecoration(
            color: playing ? c.success.withValues(alpha: 0.12) : Colors.transparent,
            border: Border(
                left: BorderSide(
                    color: playing ? c.success : (cued ? c.warning : (running ? c.accentForeground : Colors.transparent)), width: 4)),
            borderRadius: BorderRadius.circular(k.r.m),
          ),
          // the selection: an outline of its own (a selected row never looks cued or playing)
          foregroundDecoration: selected
              ? BoxDecoration(border: Border.all(color: c.selection, width: 2), borderRadius: BorderRadius.circular(k.r.m))
              : null,
          child: Row(children: [
            SizedBox(
              width: 24,
              child: Text('${index + 1}', textAlign: TextAlign.center, style: k.text(k.t.bodySmall, c.textSecondary)),
            ),
            SizedBox(width: k.s.xs),
            if (item.isIntermission)
              _IntermissionPoster(key: Key('poster-${item.id}'))
            else if (dcp != null && !dcp.plays)
              _DcpPoster(key: Key('poster-${item.id}'))
            else
              _Poster(bytes: thumb, key: Key('poster-${item.id}'), check: scope.filmChecks?.stateOf(state.show.resolve(item.film))),
            SizedBox(width: k.s.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 0.49.0 (item 18): the full title, two lines allowed (no early cut)
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                      child: Text(item.displayTitle,
                          key: Key('row-title-${item.id}'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: k.text(k.t.bodyLarge, c.textPrimary)),
                    ),
                    if (item.startAt != null) Text('${item.startAt}', style: k.text(k.t.body, timeColor)),
                  ]),
                  SizedBox(height: k.s.xxs),
                  // 0.17.0: the line gives way first, then the state (with an ellipsis), so a narrow
                  // column in Greek never overflows; the chips stay whole.
                  Row(children: [
                    Expanded(
                      // 0.50.0 (P16): three lines before a cut (a narrow Greek playlist), the whole line in the tooltip
                      child: Tooltip(
                        message: item.isIntermission ? s.intermissionRowLine(item.intermission!) : (dcpLine ?? _plainLine(s, item, block)),
                        excludeFromSemantics: true,
                        waitDuration: const Duration(milliseconds: 600),
                        child: _lineWords(context, s, item, block, dcpLine,
                            k.text(k.t.caption, dcpLine == null || (dcp?.plays ?? false) ? c.textSecondary : (dcp!.state == DcpState.notConverted ? c.accentForeground : c.warning))),
                      ),
                    ),
                    // P11c: a part of a split film (linked to its other parts).
                    if (item.split != null) ...[
                      SizedBox(width: k.s.xs),
                      Semantics(
                        label: s.partChipSemantics(item),
                        child: ExcludeSemantics(
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(Icons.link_rounded, size: 14, color: c.accentForeground),
                            SizedBox(width: k.s.xxs),
                            Text(s.partChip(item), key: Key('part-${item.id}'), style: k.text(k.t.caption, c.accentForeground)),
                          ]),
                        ),
                      ),
                    ],
                    // P11b: the film has an in or out point (trimmed).
                    if (item.inS != null || item.outS != null) ...[
                      SizedBox(width: k.s.xs),
                      Semantics(
                        label: s.inOutChipSemantics(item.inS, item.outS),
                        child: ExcludeSemantics(
                          child: Text(s.inOutChip, key: Key('inout-${item.id}'), style: k.text(k.t.caption, c.accentForeground)),
                        ),
                      ),
                    ],
                  ]),
                  // 0.49.0 (item 18): what happens after it in plain words, its timed start's and its loaded state, and
                  // its readiness (the verdict's checks); they wrap in a narrow playlist (line 2 keeps its room)
                  if (ready != null || status.isNotEmpty || t != null || (block != null && !item.isIntermission && dcpLine == null)) ...[
                    SizedBox(height: k.s.xxs),
                    // (the chip goes under the words when the playlist is narrow)
                    Wrap(spacing: k.s.s, runSpacing: k.s.xxs, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      if (block != null && !item.isIntermission && dcpLine == null)
                        // 0.56.8: the end words are a button (its menu: the five ends)
                        RowWords(
                          textKey: Key('row-after-${item.id}'),
                          buttonKey: Key('row-end-button-${item.id}'),
                          words: s.dy.after(block!.after),
                          style: k.text(k.t.caption, c.textSecondary),
                          question: s.dy.whatAtEnd,
                          onOpen: editable ? (at) => showRowEndMenu(context, item.id, at) : null,
                        ),
                      if (t != null && t.status != StartStatus.waiting && t.status != StartStatus.armed)
                        Text(s.timedRowStatus(t), style: k.text(k.t.caption, timeColor)),
                      if (status.isNotEmpty) Text(status, key: Key('row-status-${item.id}'), maxLines: 1, style: k.text(k.t.caption, statusColor)),
                      // 0.56.5 (F06): the item that starts by itself next, and why
                      if (next) Text(s.pl.nextByItself(auto!.at), key: Key('row-next-${item.id}'), maxLines: 1, style: k.text(k.t.caption, c.accentForeground)),
                      ?(ready == null ? null : ReadinessChip(ready: ready!, textKey: Key('row-ready-${item.id}'))),
                    ]),
                  ],
                ],
              ),
            ),
            if (draggable)
              ReorderableDragStartListener(
                index: index,
                child: Semantics(
                  label: s.dragToMove(item.displayTitle),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.grab,
                    child: SizedBox(width: 22, height: 36, child: Icon(Icons.drag_indicator_rounded, size: 18, color: c.textSecondary)),
                  ),
                ),
              )
            else
              const SizedBox(width: 22),
          ]),
        ),
        ),
        ),
      ),
    );
  }
}

/// 0.56.5 (F06, our card of 2026-11-18): the item that will start by itself next, and when: after the loaded film
/// (its end action plays the next one: also Auto-play all), or at its time (a timed start by itself, waiting or armed);
/// null when the next start waits for GO or Enter. [at] = the clock time, null = after this film.
({int index, String? at})? autoNextOf(PlayerState st, ScheduleView? schedule) {
  final i = st.itemIndex;
  if (st.output == Output.film && i != null && !st.ended && i < st.show.items.length && st.show.items[i].endAction == EndAction.next) {
    return i + 1 < st.show.items.length ? (index: i + 1, at: null) : null;
  }
  final n = schedule?.next;
  if (n != null && n.mode == StartMode.auto && (n.status == StartStatus.waiting || n.status == StartStatus.armed)) {
    return (index: n.index, at: n.plannedLocal.hm);
  }
  return null;
}

/// 0.57.0 (J, our word of 2026-11-22): every item that will play by itself one after the other, in order: from
/// [autoNextOf]'s item, the next one joins while the one before it plays the next by itself (its end action is next, or
/// an intermission that ends by itself: [afterOf] nextPlays); the chain stops after the first item whose end leaves the
/// next one waiting for GO or Enter (holding, black, the last frame, cue next) or the last item. Empty when nothing starts
/// by itself. Never the loaded film.
List<int> autoChainOf(PlayerState st, ScheduleView? schedule) {
  final first = autoNextOf(st, schedule);
  if (first == null) return const [];
  final items = st.show.items;
  final chain = [first.index];
  var k = first.index;
  while (k < items.length && afterOf(items, k) == AfterIt.nextPlays && k + 1 < items.length) {
    k++;
    if (st.itemIndex == k && st.output == Output.film) break;
    chain.add(k);
  }
  return chain;
}

/// 0.56.5 (F06): NEXT's dashed edge on the row's left (blue: it starts by itself), inside the row's margin. 0.57.0 (J): a
/// row inside the chain of items that play by themselves draws it to its top ([up]) and bottom ([down]) edges, so the
/// rows of one chain show one dashed line.
class _DashedEdge extends CustomPainter {
  const _DashedEdge(this.color, {required this.inset, this.up = false, this.down = false});

  final Color color;
  final double inset;
  final bool up;
  final bool down;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 4;
    final x = inset + 2;
    final top = up ? 0.0 : 6.0;
    final bottom = down ? size.height : size.height - 6;
    for (var y = top; y < bottom; y += 10) {
      canvas.drawLine(Offset(x, y), Offset(x, (y + 6).clamp(0, bottom)), p);
    }
  }

  @override
  bool shouldRepaint(_DashedEdge old) => old.color != color || old.inset != inset || old.up != up || old.down != down;
}

/// 0.49.0 (item 18): a film's line in plain words: how it starts, its length and end time (Starts by itself at
/// 22:00 · 1:36:00, ends 23:36); what happens after it is the line under it.
String _plainLine(AppStrings s, ShowItem item, DayBlock? b) {
  final p = _plainParts(s, item, b);
  return p.start == null ? p.rest : '${p.start}${p.rest}';
}

/// The line's start words (null: none) and the rest (  ·  1:36:00, ends 23:36).
({String? start, String rest}) _plainParts(AppStrings s, ShowItem item, DayBlock? b) {
  final dy = s.dy;
  if (b == null) return (start: null, rest: s.endActionShort(item.endAction));
  final len = b.lengthS == null ? dy.lengthUnknown : dy.lengthEnds(lengthWords(b.lengthS!), b.endClock?.toString());
  return (start: dy.startHow(b.how, item.startAt?.toString()), rest: '  ·  $len');
}

/// 0.56.8: the row's line, its start words a button (a film's: how it starts) or its end words (an intermission's:
/// then GO / then by itself); a DCP's line and a line without a plan stay plain words. The same text as before.
Widget _lineWords(BuildContext context, AppStrings s, ShowItem item, DayBlock? b, String? dcpLine, TextStyle style) {
  final scope = AppScope.of(context);
  final editable = rowCanEdit(scope);
  final key = Key('row-line-${item.id}');
  // 0.49.0 (item 18): two lines in a narrow playlist (how it starts, its length and end)
  Widget plain(String text) => Text(text, key: key, maxLines: 3, overflow: TextOverflow.ellipsis, style: style);
  if (item.isIntermission) {
    final c = item.intermission!;
    final line = s.intermissionRowLine(c);
    final then = s.dy.interThen(c.end);
    final at = line.indexOf(then);
    if (at < 0) return plain(line);
    return RowWords(
      textKey: key,
      buttonKey: Key('row-end-button-${item.id}'),
      before: line.substring(0, at),
      words: then,
      after: line.substring(at + then.length),
      style: style,
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
      question: s.dy.whatAtEnd,
      onOpen: editable ? (p) => showRowEndMenu(context, item.id, p) : null,
    );
  }
  if (dcpLine != null) return plain(dcpLine);
  final p = _plainParts(s, item, b);
  if (p.start == null) return plain(p.rest);
  return RowWords(
    textKey: key,
    buttonKey: Key('row-start-button-${item.id}'),
    words: p.start!,
    after: p.rest,
    style: style,
    maxLines: 3,
    overflow: TextOverflow.ellipsis,
    question: s.dy.howStarts,
    onOpen: editable ? (at) => showRowStartMenu(context, item.id, at) : null,
  );
}

/// Shift and Ctrl as they were when a row's button went down (P11e).
bool _downShift = false;
bool _downCtrl = false;

/// An intermission's place in the poster column (P11c): a cup, framed in the accent.
class _IntermissionPoster extends StatelessWidget {
  const _IntermissionPoster({super.key});

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    return Container(
      width: 64,
      height: 36,
      decoration: BoxDecoration(
        color: k.c.picture,
        border: Border.all(color: k.c.accentForeground),
        borderRadius: BorderRadius.circular(k.r.s),
      ),
      child: Icon(Icons.local_cafe_outlined, size: 18, color: k.c.accentForeground),
    );
  }
}

/// A DCP's place in the poster column before its copy (0.37.0, P12d): its film reel in the accent.
class _DcpPoster extends StatelessWidget {
  const _DcpPoster({super.key});

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    return Container(
      width: 64,
      height: 36,
      decoration: BoxDecoration(color: k.c.picture, border: Border.all(color: k.c.accentForeground), borderRadius: BorderRadius.circular(k.r.s)),
      child: Center(child: Text('DCP', style: k.text(k.t.label, k.c.accentForeground))),
    );
  }
}

/// A film's poster: the frame grabbed for it (thumb_controller.dart), else a film icon, 16:9 on the
/// projector's black.
class _Poster extends StatelessWidget {
  const _Poster({super.key, required this.bytes, this.check});

  final Uint8List? bytes;

  /// 0.38.0 (P12e): its film's check: a spinner (with the percent) while it is read, then a small badge.
  final FilmCheckState? check;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    final s = AppScope.of(context).strings.pl;
    final b = bytes;
    final c = check;
    final poster = _box(k, b);
    if (c == null || c.phase == FilmCheckPhase.waiting) return poster;
    if (c.phase == FilmCheckPhase.reading) {
      final pct = c.fraction == null ? null : (c.fraction! * 100).floor();
      return Tooltip(
        message: s.checkingPct(pct),
        child: Stack(alignment: Alignment.center, children: [
          poster,
          Container(width: 64, height: 36, color: k.c.picture.withValues(alpha: 0.55)),
          SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, value: c.fraction)),
          if (pct != null) Text('$pct', key: const Key('poster-check-pct'), style: k.text(k.t.caption, k.c.textPrimary)),
        ]),
      );
    }
    final (icon, color, words) = switch (c.badge) {
      FilmCheckBadge.ok => (Icons.check_circle_rounded, k.c.success, s.checkBadge(FilmCheckBadgeWords.ok, 0, 0)),
      FilmCheckBadge.warnings => (Icons.error_rounded, k.c.warning, s.checkBadge(FilmCheckBadgeWords.warnings, c.errors, c.warnings)),
      FilmCheckBadge.problems => (Icons.cancel_rounded, k.c.danger, s.checkBadge(FilmCheckBadgeWords.problems, c.errors, c.warnings)),
      null => (Icons.help_rounded, k.c.textSecondary, s.checkFailed),
    };
    return Tooltip(
      message: c.slowDrive ? '$words. ${s.slowDrive(c.mbPerS)}' : words,
      child: Stack(clipBehavior: Clip.none, children: [
        poster,
        Positioned(
          right: -4,
          bottom: -4,
          child: Container(
            decoration: BoxDecoration(color: k.c.panel, shape: BoxShape.circle),
            child: Icon(icon, key: Key('poster-check-${c.badge?.name ?? 'failed'}'), size: 15, color: color, semanticLabel: words),
          ),
        ),
      ]),
    );
  }

  Widget _box(Skin k, Uint8List? b) {
    return Container(
      width: 64,
      height: 36,
      decoration: BoxDecoration(
        color: k.c.picture,
        border: Border.all(color: k.c.border),
        borderRadius: BorderRadius.circular(k.r.s),
      ),
      clipBehavior: Clip.antiAlias,
      child: b == null
          ? Icon(Icons.movie_outlined, size: 18, color: k.c.textDisabled)
          : Image.memory(b,
              fit: BoxFit.cover, gaplessPlayback: true, cacheWidth: 128, excludeFromSemantics: true),
    );
  }
}
