// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import '../../ui/chips.dart';
import '../../workspace/arrange.dart' show announce;

/// The loaded film has a subtitle file or a film track (chosen, or mpv's own) to show (0.15.0: the
/// Subtitles panel opens by itself then, and stays collapsed to its header otherwise).
bool filmHasSubtitles(PlayerState st) {
  final item = st.item;
  if (st.output != Output.film || item == null) return false;
  return SubRole.values.any(item.hasSub) || st.subsLoaded.isNotEmpty || SubRole.values.any((r) => st.filmSub(r) != null);
}

/// The Subtitles panel (P3 controls, a panel in P5): the loaded film's two subtitle tracks, the
/// file or (P10) film track, the offset and on/off of each, with the buttons for the keys ([ ] S for the bottom track,
/// Shift+[ Shift+] Shift+S for the top one). Without a film with subtitles it says so.
class SubtitleControls extends StatelessWidget {
  const SubtitleControls({super.key, required this.state});

  final PlayerState state;

  static const _actions = {
    SubRole.bottom: (PlayerAction.subBottomEarlier, PlayerAction.subBottomLater, PlayerAction.subBottomToggle),
    SubRole.top: (PlayerAction.subTopEarlier, PlayerAction.subTopLater, PlayerAction.subTopToggle),
  };

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final st = state;
    if (!filmHasSubtitles(st)) {
      return Padding(
        padding: EdgeInsets.all(k.s.l),
        child: Text(s.subtitlesNone, style: k.text(k.t.bodySmall, k.c.textSecondary)),
      );
    }
    final item = st.item!;
    return Padding(
      key: const Key('subtitles'),
      padding: EdgeInsets.fromLTRB(k.s.l, k.s.s, k.s.l, k.s.m),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final r in SubRole.values) _row(context, r, item, st),
      ]),
    );
  }

  Widget _row(BuildContext context, SubRole r, ShowItem item, PlayerState st) {
    final s = AppScope.of(context).strings;
    final k = Skin.of(context);
    final c = k.c;
    final file = item.subFile(r);
    final t = item.sub(r);
    final (earlier, later, toggle) = _actions[r]!;
    // A file, a film track (P10), or the film track mpv chose by itself for an item that chooses none.
    final film = st.filmSub(r);
    final auto = !item.choosesSubs && film != null;
    final has = file != null || item.subEmbedded(r) != null || auto;
    final label = file != null
        ? file.split(RegExp(r'[\\/]')).last
        : item.subEmbedded(r) != null
            ? (film == null ? s.subFilmGone : s.subFilmTrack(film))
            : auto
                ? s.subFilmTrack(film, auto: true)
                : s.subNone;
    return Padding(
      padding: EdgeInsets.only(top: k.s.xs),
      child: Row(children: [
        SizedBox(width: 64, child: Text(s.subRole(r), style: k.text(k.t.body, c.textSecondary))),
        Expanded(
          child: Text(
            label,
            key: Key('sub-file-${r.name}'),
            overflow: TextOverflow.ellipsis,
            style: k.text(k.t.body, has ? c.textPrimary : c.textSecondary),
          ),
        ),
        if (has) ...[
          SizedBox(
            width: 84,
            child: Text(s.subDelay(t.delayS),
                key: Key('sub-delay-${r.name}'), textAlign: TextAlign.right, style: k.text(k.t.body, c.textPrimary)),
          ),
          SizedBox(width: k.s.m + 2),
          // 0.49.0 (item 31, fix 8): no ON/OFF chip beside the On/off toggle (one state, one control: the toggle is
          // filled when on); a chip only for what the toggle cannot say: on but hidden by BLACKOUT (0.47.0).
          if (t.on && st.blackout) ...[
            StatusChip(s.us.subHidden,
                textKey: Key('sub-hidden-${r.name}'), tone: Tone.warning, symbol: true, tooltip: s.us.subHiddenTip),
            SizedBox(width: k.s.s),
          ],
          SmallActionButton(earlier, s.earlier),
          SizedBox(width: k.s.s),
          SmallActionButton(later, s.later),
          SizedBox(width: k.s.s),
          ..._lookButtons(context, r, item, st),
          SmallActionButton(toggle, s.onOff, key: Key('sub-on-${r.name}'), selected: t.on),
        ],
      ]),
    );
  }

  /// 0.57.0 (B): Higher, Lower and Colour of [r]'s line (icons, the words in their tooltips): one change through the
  /// editor (the show file, show_edit, Ctrl+Z), which the engine puts on the film at once. 0.57.0 (G, our card
  /// "Each film its own size"): of the loaded film's own look (`sub_bottom.style` / `sub_top.style`), not the show's;
  /// the buttons show the look the audience sees (the show's with the film's own keys). Off, with the reason in the
  /// tooltip, where it cannot change what the audience sees.
  List<Widget> _lookButtons(BuildContext context, SubRole r, ShowItem item, PlayerState st) {
    final s = AppScope.of(context).strings;
    final k = Skin.of(context);
    final style = st.show.lookOf(item, r);
    final film = st.filmSub(r);
    // Why the look cannot change: mpv's own track (the item chooses none), or a picture-based track.
    final String? why = item.choosesSubs && item.hasSub(r)
        ? (item.subEmbedded(r) != null && film?.kind == SubKind.picture ? s.subLookPicture : null)
        : s.subLookAuto;
    // The top line's colour and size on a film's own track: mpv 0.40 draws it in the bottom line's text look
    final filmTop = r == SubRole.top && item.subEmbedded(r) != null;
    final colourWhy = why ?? (filmTop ? s.subColourFilmTop : null);
    final sizeWhy = why ?? (filmTop ? s.subSizeFilmTop : null);
    final bigger = subStyleSized(style, 1), smaller = subStyleSized(style, -1);
    // Higher = away from the bottom edge for the bottom line, towards the top edge for the top one
    final up = r == SubRole.bottom ? 1 : -1;
    final higher = subStyleMoved(style, up), lower = subStyleMoved(style, -up);
    final next = nextSubColour(style.color);
    Widget button(String key, IconData icon, String label, String tip, ({String what, SubStyle to})? change) => Padding(
          padding: EdgeInsets.only(right: k.s.s),
          child: SkinButton(
            key: Key('sub-$key-${r.name}'),
            label: '',
            icon: icon,
            tooltip: tip,
            semanticLabel: '${s.subLookTitle(r)}: $label',
            onPressed: change == null ? null : () => _setLook(context, r, change.to, change.what),
          ),
        );
    return [
      button('higher', Icons.arrow_upward_rounded, s.subHigher, why ?? (higher == style ? s.subLookEnd : s.subHigherTip(r)),
          why != null || higher == style ? null : (what: s.subHigher.toLowerCase(), to: higher)),
      button('lower', Icons.arrow_downward_rounded, s.subLower, why ?? (lower == style ? s.subLookEnd : s.subLowerTip(r)),
          why != null || lower == style ? null : (what: s.subLower.toLowerCase(), to: lower)),
      // 0.57.0 (B2, our 14:1x addition): the letters' size
      button('bigger', Icons.text_increase_rounded, s.subBigger, sizeWhy ?? (bigger == style ? s.subLookEnd : s.subBiggerTip(r, style.size)),
          sizeWhy != null || bigger == style ? null : (what: s.subBigger.toLowerCase(), to: bigger)),
      button('smaller', Icons.text_decrease_rounded, s.subSmaller,
          sizeWhy ?? (smaller == style ? s.subLookEnd : s.subSmallerTip(r, style.size)),
          sizeWhy != null || smaller == style ? null : (what: s.subSmaller.toLowerCase(), to: smaller)),
      // The colour now, as a small swatch beside its button
      Padding(
        padding: EdgeInsets.only(right: k.s.xs),
        child: Container(
          key: Key('sub-swatch-${r.name}'),
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: Color(int.parse('FF${style.color.substring(1)}', radix: 16)),
            border: Border.all(color: k.c.border),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
      button('colour', Icons.palette_outlined, s.subColour, colourWhy ?? s.subColourTip(r, style.color, next),
          colourWhy != null ? null : (what: s.subColourName(next), to: style.copyWith(color: next))),
    ];
  }

  /// [to] as [r]'s look of the loaded film in the show file (0.57.0 G: one item edit, its track's `style` with the keys
  /// that differ from the show's look; Ctrl+Z undoes it); the result in the status line.
  static Future<void> _setLook(BuildContext context, SubRole r, SubStyle to, String what) async {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final pb = scope.playback;
    final ed = scope.editor;
    if (ed == null || pb.state.showPath == null) {
      pb.message = ed == null ? s.editingOff : s.noShowToEdit;
      announce(context, pb.message!);
      return;
    }
    final item = pb.state.item;
    if (item == null) return;
    final track = item.sub(r);
    final look = SubLook.diff(pb.state.show.subtitleStyle.of(r), to, extra: track.style?.extra ?? const {});
    try {
      final res = await ed.apply(EditItem(item.id, {r.json: track.withStyle(look).toJson()}));
      scope.source.rememberEdit(res, s.subLookTitle(r));
      pb.message = s.subLookSet(r, what);
    } on EngineRefused catch (e) {
      pb.message = s.msg(e.msg);
    } on ShowFileException catch (e) {
      pb.message = s.editNotSaved(s.subLookTitle(r), e.problems.map(s.showProblem).join(' '));
    }
    if (context.mounted && pb.message != null) announce(context, pb.message!);
  }
}

/// The Subtitles panel's body.
class SubtitlesPanel extends StatelessWidget {
  const SubtitlesPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: scope.playback,
      builder: (context, _) => SingleChildScrollView(child: SubtitleControls(state: scope.playback.state)),
    );
  }
}
