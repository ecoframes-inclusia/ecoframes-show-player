// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Dialogs of the operator screen: they take Enter and Esc, swallow the other keys, and let only
/// BLACKOUT through (it acts at once, even with a dialog open).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../l10n/strings.dart';
import '../../theme/skin.dart';
import '../../l10n/part_c_strings.dart' show KeyGroup;
import '../../ui/buttons.dart' show SkinButton, destructiveStyle;
import '../../ui/dialog_footer.dart';
import '../../ui/key_tooltip.dart';

// The dialogs' buttons with their keys in tooltips (0.17.0), for the dialogs built elsewhere.
export '../../ui/key_tooltip.dart' show keyedButton;
import '../../workspace/layout.dart';
import '../../workspace/workspace_keys.dart';
import '../editor/edit_panel.dart' show editTabKeysLabel;
import '../help/help_layer.dart' show helpModeKeyLabel;
import '../showmode/show_mode.dart' show operatorWindowToFront;
import '../shortcuts/key_map.dart';
import '../shortcuts/viewer_keys.dart';
import 'blackout_gate.dart' show isBlackoutAction;

/// Keys in a dialog: every shortcut but BLACKOUT stops here. With [cancelDefault] (P9) Enter and
/// Space are left to the focused button (Cancel first; Tab reaches the other).
Map<ShortcutActivator, Intent> _dialogKeys(VoidCallback onYes, VoidCallback onNo, {bool cancelDefault = false}) => {
      for (final k in keyMap)
        if (k.action != PlayerAction.blackout &&
            k.action != PlayerAction.blackoutSilent &&
            !(cancelDefault && (k.action == PlayerAction.cueSelected || k.action == PlayerAction.playPause)))
          for (final a in k.activators) a: const DoNothingAndStopPropagationIntent(),
      if (!cancelDefault) ...{
        const SingleActivator(LogicalKeyboardKey.enter): VoidCallbackIntent(onYes),
        const SingleActivator(LogicalKeyboardKey.numpadEnter): VoidCallbackIntent(onYes),
      },
      const SingleActivator(LogicalKeyboardKey.escape): VoidCallbackIntent(onNo),
    };

/// A dialog of the operator screen: Enter = [onYes], Esc = [onNo], other keys stop here, BLACKOUT
/// goes through. With [cancelDefault] (P9: the hub's on-air question, as op-app has it) the buttons
/// take the focus, Cancel first: Enter or Space presses the focused one, Tab moves to the other, Esc
/// is Cancel.
class KeyedDialog extends StatelessWidget {
  const KeyedDialog(
      {super.key,
      required this.title,
      required this.body,
      required this.onYes,
      required this.onNo,
      this.actions = const [],
      this.cancelDefault = false,
      this.footer});

  final String title;
  final Widget body;
  final VoidCallback onYes;
  final VoidCallback onNo;
  final List<Widget> actions;
  final bool cancelDefault;

  /// 0.49.0 (item 31, fix 2): the shared footer (ui/dialog_footer.dart: BLACKOUT, the secondary actions, Cancel and
  /// the Primary under a divider) in place of [actions].
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    if (footer != null) {
      return FrontOnOpen(
          child: Shortcuts(
        shortcuts: _dialogKeys(onYes, onNo, cancelDefault: cancelDefault),
        child: Actions(
          actions: {VoidCallbackIntent: VoidCallbackAction()},
          child: Focus(
            autofocus: !cancelDefault,
            child: AlertDialog(
              title: Text(title, style: k.text(k.t.heading, k.c.textPrimary)),
              content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Flexible(child: DefaultTextStyle.merge(style: k.text(k.t.bodyLarge, k.c.textPrimary), child: body)),
                SizedBox(height: k.s.l),
                cancelDefault ? footer! : ExcludeFocus(child: footer!),
              ]),
            ),
          ),
        ),
      ));
    }
    return FrontOnOpen(
        child: Shortcuts(
      shortcuts: _dialogKeys(onYes, onNo, cancelDefault: cancelDefault),
      child: Actions(
        actions: {VoidCallbackIntent: VoidCallbackAction()},
        child: Focus(
          autofocus: !cancelDefault,
          child: AlertDialog(
            title: Text(title, style: k.text(k.t.heading, k.c.textPrimary)),
            content: DefaultTextStyle.merge(style: k.text(k.t.bodyLarge, k.c.textPrimary), child: body),
            actions: cancelDefault ? actions : [for (final a in actions) ExcludeFocus(child: a)],
          ),
        ),
      ),
    ));
  }
}

/// 0.45.2 (P12p): a dialog that brings the operator window to the front when it opens (once): a question must never
/// open unseen under another window (the projector's own window on the same screen, the rehearsal sandbox).
class FrontOnOpen extends StatefulWidget {
  const FrontOnOpen({super.key, required this.child});

  final Widget child;

  @override
  State<FrontOnOpen> createState() => _FrontOnOpenState();
}

class _FrontOnOpenState extends State<FrontOnOpen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) operatorWindowToFront(context);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The actions whose confirm button is Destructive (0.49.0, item 31, fix 3): they end the film.
const _destructiveActions = {PlayerAction.stopToBlack, PlayerAction.quit};

/// 0.56.4 (D3, F27, our card of 2026-11-18): the questions that stop the film that plays (cue the selected item,
/// the holding picture, Stop, Next, open a show): they open with Keep playing as the default. (Quit is not one: the film
/// keeps playing in the projector's window.)
const stopsFilmActions = {
  PlayerAction.cueSelected,
  PlayerAction.holding,
  PlayerAction.stopToBlack,
  PlayerAction.next,
  PlayerAction.openShow,
};

/// Asks before [a] interrupts a film: true = go ahead.
///
/// 0.56.4 (D3, F27): a question that stops the film ([stopsFilmActions]) opens with Keep playing focused: Enter, Space
/// and Esc keep playing (a second Enter, or one meant for something else, never stops the audience's film); stopping is
/// a click on its button (or Tab to it, then Enter). BLACKOUT still acts in the question. Pause keeps Enter = pause.
Future<bool> confirmAction(BuildContext context, PlayerAction a) async {
  final s = AppScope.of(context).strings;
  // 0.47.0 (P13): the buttons say what they do ("Stop the film" / "Keep playing"), not Yes and No.
  final yes = s.us.confirmYesFor(a) ?? s.confirmYes;
  final no = s.us.confirmYesFor(a) == null ? s.confirmNo : s.us.keepPlaying;
  final keep = stopsFilmActions.contains(a);
  final answer = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => KeyedDialog(
      title: s.confirmTitle(a),
      // 0.47.0 (P13, item 22): what will happen, with the film's name and where it is
      body: Text(s.us.confirmWhat(a, AppScope.of(context).playback.state) ?? s.confirmBody(a)),
      onYes: () => Navigator.of(ctx).pop(true),
      onNo: () => Navigator.of(ctx).pop(false),
      cancelDefault: keep,
      actions: [
        // 0.56.4 (D3): Keep playing is the default: filled and focused
        keyedButton(
            ctx,
            no,
            keep ? 'Enter / Esc' : 'Esc',
            keep
                ? FilledButton(key: const Key('confirm-no'), autofocus: true, onPressed: () => Navigator.of(ctx).pop(false), child: Text(no))
                : TextButton(key: const Key('confirm-no'), onPressed: () => Navigator.of(ctx).pop(false), child: Text(no))),
        // 0.49.0 (item 31, fix 3): stopping the film is Destructive (red outline, red words), not the normal blue; 0.56.4
        // (D3): every question that stops the film so
        keyedButton(
            ctx,
            yes,
            keep ? 'Tab, Enter' : 'Enter',
            FilledButton(
                key: const Key('confirm-yes'),
                style: keep || _destructiveActions.contains(a) ? destructiveStyle(Skin.of(ctx)) : null,
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(yes))),
      ],
    ),
  );
  return answer ?? false;
}

/// 0.56.5 (F13, our card of 2026-11-18): the Quit question (Ctrl+Q, Alt+F4, the window's close button alike):
/// keep the Show Player open (Esc), "Quit, keep the projector as it is" ([PlayerAction.quit]: mpv stays, a restart takes
/// it over) or "Quit and close the projector" ([PlayerAction.quitCloseProjector]: mpv quits). The default (focused,
/// filled; Enter) keeps the projector while a film is on it or armed, and closes it otherwise. Null = stay open.
Future<PlayerAction?> askQuit(BuildContext context) async {
  final scope = AppScope.of(context);
  final s = scope.strings;
  final st = scope.playback.state;
  final filmOn = st.output == Output.film || st.armedIndex != null || st.intermission != null;
  final showMode = scope.showMode?.on ?? false;
  Widget way(BuildContext ctx, PlayerAction a, String label, Key key) {
    final isDefault = filmOn == (a == PlayerAction.quit);
    void go() => Navigator.of(ctx).pop(a);
    return isDefault
        ? FilledButton(key: key, autofocus: true, onPressed: go, child: Text(label))
        : OutlinedButton(key: key, onPressed: go, child: Text(label));
  }

  return showDialog<PlayerAction>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => KeyedDialog(
      title: s.confirmTitle(PlayerAction.quit),
      body: SizedBox(width: 600, child: Text(s.quitBody(filmOn: filmOn, title: st.item?.displayTitle, showMode: showMode), key: const Key('quit-body'))),
      onYes: () {},
      onNo: () => Navigator.of(ctx).pop(),
      cancelDefault: true,
      actions: [
        keyedButton(ctx, s.quitStay, 'Esc', TextButton(key: const Key('quit-stay'), onPressed: () => Navigator.of(ctx).pop(), child: Text(s.quitStay))),
        way(ctx, PlayerAction.quit, s.quitKeepProjector, const Key('quit-keep')),
        way(ctx, PlayerAction.quitCloseProjector, s.quitCloseProjector, const Key('quit-close')),
      ],
    ),
  );
}

/// A question with two answers (Enter = [yes], Esc = [no]): true = yes. [destructive] (0.49.0, item 31, fix 3): [yes]
/// deletes, removes or stops: red outline and red words instead of the blue fill.
///
/// 0.57.0 (C): [keepDefault]: a question that stops the audience's film, as D3's: [no] (Keep playing) filled and focused,
/// Enter, Space and Esc keep playing; [yes] is a click (or Tab, then Enter), in the Destructive look.
Future<bool> askYesNo(BuildContext context,
    {required String title,
    required String body,
    required String yes,
    required String no,
    bool destructive = false,
    bool keepDefault = false}) async {
  final answer = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => KeyedDialog(
      title: title,
      body: SizedBox(width: 560, child: Text(body)),
      onYes: () => Navigator.of(ctx).pop(true),
      onNo: () => Navigator.of(ctx).pop(false),
      cancelDefault: keepDefault,
      actions: [
        keyedButton(
            ctx,
            no,
            keepDefault ? 'Enter / Esc' : 'Esc',
            keepDefault
                ? FilledButton(key: const Key('ask-no'), autofocus: true, onPressed: () => Navigator.of(ctx).pop(false), child: Text(no))
                : TextButton(key: const Key('ask-no'), onPressed: () => Navigator.of(ctx).pop(false), child: Text(no))),
        keyedButton(
            ctx,
            yes,
            keepDefault ? 'Tab, Enter' : 'Enter',
            FilledButton(
                key: const Key('ask-yes'),
                style: destructive || keepDefault ? destructiveStyle(Skin.of(ctx)) : null,
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(yes))),
      ],
    ),
  );
  return answer ?? false;
}

/// A message the operator must read (a show file with problems).
Future<void> showMessage(BuildContext context, String title, List<String> lines) async {
  final s = AppScope.of(context).strings;
  await showDialog<void>(
    context: context,
    builder: (ctx) => KeyedDialog(
      title: title,
      body: SizedBox(
        width: 640,
        child: SingleChildScrollView(child: Text(lines.join('\n'))),
      ),
      onYes: () => Navigator.of(ctx).pop(),
      onNo: () => Navigator.of(ctx).pop(),
      actions: [keyedButton(ctx, s.ok, 'Enter', FilledButton(onPressed: () => Navigator.of(ctx).pop(), child: Text(s.ok)))],
    ),
  );
}

/// One line of the key sheets: the key, what it does, a note ("asks first"); an empty key = a
/// heading line.
typedef KeyRow = ({String key, String what, String note});

/// Every key from the key map and the workspace, in the F1 sheet's order (0.20.0: also Settings >
/// Keyboard).
List<KeyRow> keyRows(AppScope scope, AppStrings s) {
  KeyRow row(String key, String what, String note) => (key: key, what: what, note: note);
  KeyRow player(KeyBinding b) =>
      row(b.label, s.actionLabel(b.action), _asks(b.action) ? s.shortcutsAsks : isBlackoutAction(b.action) ? s.us.blackoutHoldNote : '');
  // 0.50.0 (P16, item 23f): one page with every key, grouped (Show, Playlist, Subtitles, Workspaces, Panels, Undo, ...)
  List<KeyRow> group(KeyGroup g) => [for (final b in keyMap) if (keyGroupOf(b.action) == g) player(b)];
  const undoKeys = {ViewerAction.undo, ViewerAction.redo};
  return [
    row('', s.pc.keyGroup(KeyGroup.show), ''),
    ...group(KeyGroup.show),
    row('', s.pc.keyGroup(KeyGroup.playlist), ''),
    ...group(KeyGroup.playlist),
    // P11e: the multi-selection by mouse (its keys are in the key map above).
    row(s.multiSelectMouseKeys, s.multiSelectMouse, ''),
    row('', s.pc.keyGroup(KeyGroup.subtitles), ''),
    ...group(KeyGroup.subtitles),
    row('', s.pc.keyGroup(KeyGroup.inclusia), ''),
    ...group(KeyGroup.inclusia),
    row('', s.pc.keyGroup(KeyGroup.undo), ''),
    for (final b in viewerKeyMap)
      if (undoKeys.contains(b.action)) row(b.label, s.viewerActionLabel(b.action), ''),
    row('', s.pc.keyGroup(KeyGroup.workspaces), ''),
    for (final l in NamedLayout.values) row(layoutKeyLabel(l), s.useLayout(s.layoutName(l)), ''),
    row(settingsKeyLabel, s.settingsMenu, ''),
    // Moving panels (P11a).
    row(arrangeKeyLabel, s.arrangeAction, ''),
    row(s.arrangeMoveKeys, s.arrangeMoveAction, s.arrangeMoveNote),
    // Show mode's full-screen window (P7).
    if (scope.showMode != null) row(s.fullScreenKey, s.fullScreenAction, ''),
    // 0.50.0 (P16, item 23f): the text size
    row(textSizeKeyLabel, s.pc.textSizeKeys, ''),
    row(textSizeResetKeyLabel, s.pc.textSizeReset, ''),
    row('', s.pc.keyGroup(KeyGroup.panels), ''),
    // The workspace (P5): panels shown or hidden.
    for (final p in PanelId.values)
      if (panelKeyLabel(p) != null) row(panelKeyLabel(p)!, s.togglePanel(s.panelMenuName(p)), p == PanelId.nowPlaying ? s.shortcutsAsksFilm : ''),
    // 0.15.0: the keys of the panels merged into others, on the panel that has them now.
    for (final a in panelAliases) row(a.label, s.aliasAction(a.intent), ''),
    // 0.17.0 (P11f): the Edit panel's tabs.
    row(editTabKeysLabel, s.editTabsKeysAction, ''),
    row('', s.pc.keyGroup(KeyGroup.help), ''),
    ...group(KeyGroup.help),
    // 0.48.0 (P14): the ? help mode (help_layer.dart)
    row(helpModeKeyLabel, s.hp.helpKeyName, ''),
    // P11b: the Resolve keys, on the viewer that has them (Q); the note: on the projector.
    row('', s.viewerKeysHeading, ''),
    for (final b in viewerKeyMap)
      if (!undoKeys.contains(b.action)) row(b.label, s.viewerActionLabel(b.action), s.viewerProgramNote(b.action)),
    row('', s.viewerSharedKeys, ''),
    // 0.38.0 (P12e): the keys that changed to DaVinci Resolve's (old -> new)
    row('', s.resolveChangesHeading, ''),
    for (final (key, what, old) in resolveChanges(s)) row(key, what, s.resolveWas(old)),
  ];
}

/// The group of a key of the key map.
KeyGroup keyGroupOf(PlayerAction a) => switch (a) {
      PlayerAction.subBottomEarlier ||
      PlayerAction.subBottomLater ||
      PlayerAction.subBottomToggle ||
      PlayerAction.subTopEarlier ||
      PlayerAction.subTopLater ||
      PlayerAction.subTopToggle =>
        KeyGroup.subtitles,
      PlayerAction.selectUp ||
      PlayerAction.selectDown ||
      PlayerAction.selectExtendUp ||
      PlayerAction.selectExtendDown ||
      PlayerAction.selectAll ||
      PlayerAction.itemMenu ||
      PlayerAction.addFilms ||
      PlayerAction.editItem ||
      PlayerAction.removeItem ||
      PlayerAction.moveUp ||
      PlayerAction.moveDown ||
      PlayerAction.joinParts ||
      PlayerAction.addIntermission ||
      PlayerAction.openShow ||
      PlayerAction.newShow ||
      PlayerAction.saveShowAs ||
      PlayerAction.showSettings ||
      PlayerAction.report ||
      PlayerAction.quit =>
        KeyGroup.playlist,
      PlayerAction.openKit || PlayerAction.kitOnAir || PlayerAction.kitShowMode || PlayerAction.kitPresentation => KeyGroup.inclusia,
      PlayerAction.help => KeyGroup.help,
      _ => KeyGroup.show,
    };

/// 0.38.0 (P12e): the keys that changed to DaVinci Resolve's defaults: (the key now, what it does, the key before:
/// '' = none). Every other key already was Resolve's (0.13.0) or is the player's own (BLACKOUT B, stop to black
/// Ctrl+., PLAY NOW Shift+Enter twice in show mode, kept as they were).
List<(String, String, String)> resolveChanges(AppStrings s) => [
      (viewerKeyLabel(ViewerAction.redo), s.viewerActionLabel(ViewerAction.redo), ''),
      (viewerKeyLabel(ViewerAction.cinemaViewer), s.viewerActionLabel(ViewerAction.cinemaViewer), ''),
      ('Esc', s.cinemaViewerEsc, ''),
      ('Backspace', s.actionLabel(PlayerAction.removeItem), 'Delete'),
    ];

/// The F1 sheet: every key from the key map.
Future<void> showShortcutSheet(BuildContext context) async {
  final scope = AppScope.of(context);
  final s = scope.strings;
  final pb = scope.playback;
  await showDialog<void>(
    context: context,
    builder: (ctx) {
      void close() => Navigator.of(ctx).pop();
      final k = Skin.of(ctx);
      // 0.50.0 (P16, item 23f): a group's heading spans the row, in the section labels' look
      TableRow keyRow(String key, String what, String note) => key.isEmpty
          ? TableRow(children: [
              Padding(padding: EdgeInsets.only(top: k.s.l, bottom: k.s.xs), child: Text(s.caps(what), style: k.text(k.t.label, k.c.textSecondary))),
              const SizedBox.shrink(),
              const SizedBox.shrink(),
            ])
          : TableRow(children: [
              Padding(padding: EdgeInsets.symmetric(vertical: k.s.xs), child: Text(key, style: k.text(k.t.bodyLarge, k.c.accentForeground))),
              Padding(padding: EdgeInsets.symmetric(vertical: k.s.xs), child: Text(what)),
              Padding(padding: EdgeInsets.symmetric(vertical: k.s.xs), child: Text(note, style: k.text(k.t.bodySmall, k.c.textSecondary))),
            ]);
      return Shortcuts(
        shortcuts: {const SingleActivator(LogicalKeyboardKey.f1): VoidCallbackIntent(close)},
        child: KeyedDialog(
          title: s.shortcutsTitle,
          onYes: close,
          onNo: close,
          body: SizedBox(
            width: 720,
            height: 560,
            child: SingleChildScrollView(child: Table(
              key: const Key('keys-sheet'),
              columnWidths: const {0: FixedColumnWidth(150), 1: FlexColumnWidth(), 2: FixedColumnWidth(220)},
              children: [for (final r in keyRows(scope, s)) keyRow(r.key, r.what, r.note)],
            )),
          ),
          footer: DialogFooter(
            padding: DialogFooter.inside,
            secondary: [
              if (scope.settings != null)
                SkinButton(
                  key: const Key('keys-print'),
                  label: s.pc.keysPrint,
                  icon: Icons.print_outlined,
                  tooltip: s.pc.keysPrintTip,
                  onPressed: () => unawaited(saveKeysSheet(ctx)),
                ),
            ],
            cancel: DialogFooter.cancelButton(ctx, s.close, close),
          ),
        ),
      );
    },
  );
  pb.message = null;
}

/// 0.50.0 (P16, item 23f): the keys sheet to print: a page (HTML) where the operator chooses, and its PDF where
/// Microsoft Edge makes one (as the run sheet); the status line names the files.
Future<void> saveKeysSheet(BuildContext context) async {
  final scope = AppScope.of(context);
  final s = scope.strings;
  final host = scope.settings;
  if (host == null) return;
  final path = await host.pickSaveFile('${s.pc.keysFileName}.html', const ['html', 'htm']);
  if (path == null) return;
  await host.writeTextFile(path, keysSheetHtml(keyRows(scope, s), title: s.shortcutsTitle, lang: s.code, caps: s.caps));
  final pdf = await host.pdfOf(path);
  scope.playback.message = s.pg.exported([path, ?pdf], pdf == null ? host.pdfProblem : null);
}

/// The keys sheet as a printable page (A4, two columns of groups, no colours that need ink).
String keysSheetHtml(List<KeyRow> rows, {required String title, required String lang, required String Function(String) caps}) {
  String esc(String t) => t.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
  final b = StringBuffer()
    ..writeln('<!doctype html><html lang="$lang"><head><meta charset="utf-8"><title>${esc(title)}</title><style>')
    ..writeln('@page{size:A4;margin:12mm}body{font:10pt "Segoe UI",Arial,sans-serif;color:#000;columns:2;column-gap:10mm}')
    ..writeln('h1{font-size:14pt;column-span:all;margin:0 0 6pt}h2{font-size:9pt;letter-spacing:.08em;margin:10pt 0 3pt;'
        'break-after:avoid}table{width:100%;border-collapse:collapse}td{padding:1.5pt 4pt;vertical-align:top;'
        'border-bottom:.5pt solid #ccc}td.k{white-space:nowrap;font-weight:600;width:30%}td.n{color:#444;font-size:8.5pt}')
    ..writeln('</style></head><body>')
    ..writeln('<h1>${esc(title)}</h1>');
  var open = false;
  for (final r in rows) {
    if (r.key.isEmpty) {
      if (open) b.writeln('</table>');
      b.writeln('<h2>${esc(caps(r.what))}</h2><table>');
      open = true;
    } else {
      if (!open) {
        b.writeln('<table>');
        open = true;
      }
      b.writeln('<tr><td class="k">${esc(r.key)}</td><td>${esc(r.what)}${r.note.isEmpty ? '' : '<div class="n">${esc(r.note)}</div>'}</td></tr>');
    }
  }
  if (open) b.writeln('</table>');
  b.writeln('</body></html>');
  return b.toString();
}

// (the engine's needsConfirmation while a film plays; 0.49.0, our item 29: Pause asks again)
bool _asks(PlayerAction a) => const {
      PlayerAction.playPause,
      PlayerAction.stopToBlack,
      PlayerAction.holding,
      PlayerAction.next,
      PlayerAction.cueSelected,
      PlayerAction.openShow,
      PlayerAction.quit,
      PlayerAction.jumpOut10,
      PlayerAction.jumpOut20,
      PlayerAction.jumpOut30,
    }.contains(a);
