// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The grouped window (0.28.0, P11t): the frame of the Settings window (0.20.0, P11i: Resolve's
/// Preferences) for every window organised in groups: the groups listed on the left, the chosen
/// group's settings on the right, Reset for the group, Cancel and Save, BLACKOUT in reach. The
/// Settings window and (a request of 2026-10-06) the Edit film window use it, so both read
/// alike: the same header, list, pane, footer, widgets and spacing.
///
/// Keys: Up and Down in the group list choose a group (Home, End), Tab goes into the group, Ctrl+S
/// saves, Esc cancels. The widgets' keys start with [GroupedWindow.keyPrefix] (`settings-groups`,
/// `settings-group-<id>`, `settings-pane-<id>`, `settings-group-title`, `settings-note`,
/// `settings-problems`, `settings-reset`, `settings-cancel`, `settings-save`).
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/skin.dart';
import 'chips.dart' show CapsText;
import 'dialog_footer.dart';

/// One group of the list.
class WindowGroup {
  const WindowGroup({
    required this.id,
    required this.name,
    required this.icon,
    this.changed = false,
    this.problem = false,
    required this.semanticLabel,
    this.headingBefore,
    this.hidden = false,
  });

  /// Its keys' part (`<prefix>-group-<id>`, `<prefix>-pane-<id>`).
  final String id;
  final String name;
  final IconData icon;

  /// Something in it differs from what is saved (a dot).
  final bool changed;

  /// Something in it needs fixing before Save (a mark).
  final bool problem;
  final String semanticLabel;

  /// 0.50.0 (P16, item 23a): a small heading above it in the list (Settings' TECHNICIAN); null: none.
  final String? headingBefore;

  /// 0.50.0 (P16, item 23a): left out of the list (the Operator level, a search, Only what I changed); the arrow keys
  /// skip it.
  final bool hidden;
}

/// The words the frame says itself.
class GroupedWindowWords {
  const GroupedWindowWords({
    required this.groupsLabel,
    required this.changedTip,
    required this.problemTip,
    required this.resetTip,
    required this.keysHint,
    required this.cancel,
    required this.save,
    required this.blackout,
  });

  final String groupsLabel;
  final String changedTip;
  final String problemTip;
  final String resetTip;
  final String keysHint;
  final String cancel;
  final String save;
  final String blackout;
}

class GroupedWindow extends StatelessWidget {
  const GroupedWindow({
    super.key,
    required this.keyPrefix,
    required this.icon,
    required this.title,
    this.headerExtra = const [],
    required this.groups,
    required this.selected,
    required this.onSelect,
    required this.listFocus,
    required this.paneTitle,
    required this.paneHint,
    this.paneNotes = const [],
    required this.body,
    required this.scroll,
    this.problems = const [],
    required this.resetLabel,
    this.onReset,
    required this.onCancel,
    this.onSave,
    this.onSaveKey,
    required this.words,
    this.top,
    this.keysAsIcon = false,
    this.dirty = false,
    this.dirtyTip,
    this.listWidth = 236,
  });

  /// 0.49.0 (P15, item 21): over the list and the pane (the Inspector's summary).
  final Widget? top;

  /// 0.49.0 (item 21): the keys' line moves into the tooltip of a small keyboard icon.
  final bool keysAsIcon;

  /// 0.49.0 (item 21): something is changed and not saved: a dot beside Save ([dirtyTip] its tooltip).
  final bool dirty;

  /// 0.50.0 (P16): the group list's width (Settings: its plain Greek names whole).
  final double listWidth;
  final String? dirtyTip;

  /// `settings`, `edit-film`: the start of every key of the frame.
  final String keyPrefix;
  final IconData icon;
  final String title;

  /// Beside the title: chips and a legend.
  final List<Widget> headerExtra;
  final List<WindowGroup> groups;

  /// The chosen group's index.
  final int selected;

  /// A group chosen; [say]: by the keys (a screen reader hears its name and hint).
  final void Function(int index, {bool say}) onSelect;
  final FocusNode listFocus;
  final String paneTitle;
  final String paneHint;

  /// Lines under the hint ([GroupedWindow.note]).
  final List<Widget> paneNotes;
  final List<Widget> body;
  final ScrollController scroll;

  /// The last save's refusal, above the buttons.
  final List<String> problems;
  final String resetLabel;

  /// Null: the group has nothing to reset.
  final VoidCallback? onReset;
  final VoidCallback onCancel;

  /// Null: Save waits (a problem, or saving).
  final VoidCallback? onSave;

  /// Ctrl+S: checks for itself when it is pressed (a field typed a moment ago may not be built yet);
  /// null: [onSave].
  final VoidCallback? onSaveKey;
  final GroupedWindowWords words;

  /// A line under the group's hint: [warn] in the warning colour; [accent] (a live region) for what
  /// a button of the group just did.
  static Widget note(BuildContext context, String keyPrefix, String text, {bool warn = false, bool accent = false}) {
    final k = Skin.of(context);
    final child = accent
        ? Semantics(liveRegion: true, child: Text(text, style: k.text(k.t.bodySmall, k.c.accentForeground)))
        : Text(text, key: Key('$keyPrefix-note'), style: k.text(k.t.bodySmall, warn ? k.c.warning : k.c.textSecondary));
    return Padding(padding: EdgeInsets.only(top: k.s.m), child: child);
  }

  KeyEventResult _onListKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    // 0.50.0 (P16): only the groups in the list (hidden ones skipped)
    final shown = [for (var j = 0; j < groups.length; j++) if (!groups[j].hidden || j == selected) j];
    final n = shown.length;
    if (n == 0) return KeyEventResult.ignored;
    final i = shown.indexOf(selected);
    final step = switch (e.logicalKey) {
      LogicalKeyboardKey.arrowUp => (i - 1).clamp(0, n - 1),
      LogicalKeyboardKey.arrowDown => (i + 1).clamp(0, n - 1),
      LogicalKeyboardKey.home => 0,
      LogicalKeyboardKey.end => n - 1,
      _ => null,
    };
    if (step == null) return KeyEventResult.ignored;
    // (a group's index, compared with the selected group's index)
    final to = shown[step];
    if (to != selected) onSelect(to, say: true);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    final c = k.c;
    final size = MediaQuery.sizeOf(context);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): onCancel,
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): () => (onSaveKey ?? onSave)?.call(),
      },
      child: Dialog(
        key: Key('$keyPrefix-window'),
        backgroundColor: c.panelRaised,
        insetPadding: EdgeInsets.all(k.s.xl),
        child: SizedBox(
          width: (size.width - 2 * k.s.xl).clamp(640.0, 1180.0),
          height: (size.height - 2 * k.s.xl).clamp(480.0, 820.0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _header(context),
            Divider(height: 1, color: c.border),
            ?top,
            Expanded(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                SizedBox(width: listWidth, child: _groupList(context)),
                VerticalDivider(width: 1, color: c.border),
                Expanded(child: _groupPane(context)),
              ]),
            ),
            _footer(context),
          ]),
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    final k = Skin.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(k.s.xxl, k.s.l, k.s.xxl, k.s.m),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Icon(icon, size: 22, color: k.c.accentForeground),
        SizedBox(width: k.s.m),
        Flexible(
          flex: 0,
          child: Semantics(
            header: true,
            child: Text(title, key: Key('$keyPrefix-heading'), overflow: TextOverflow.ellipsis, style: k.text(k.t.heading, k.c.textPrimary)),
          ),
        ),
        SizedBox(width: k.s.xxl),
        Expanded(
          child: Wrap(spacing: k.s.m, runSpacing: k.s.xs, crossAxisAlignment: WrapCrossAlignment.center, children: headerExtra),
        ),
      ]),
    );
  }

  Widget _groupList(BuildContext context) {
    final k = Skin.of(context);
    final c = k.c;
    return Focus(
      focusNode: listFocus,
      onKeyEvent: _onListKey,
      child: Builder(builder: (context) {
        final focused = Focus.of(context).hasPrimaryFocus;
        return Semantics(
          container: true,
          label: words.groupsLabel,
          child: Container(
            key: Key('$keyPrefix-groups'),
            margin: EdgeInsets.all(k.s.s),
            decoration: BoxDecoration(
              border: Border.all(color: focused ? c.focusRing : Colors.transparent, width: 2),
              borderRadius: BorderRadius.circular(k.r.m),
            ),
            child: ListView(padding: EdgeInsets.symmetric(vertical: k.s.s), children: [
              for (var i = 0; i < groups.length; i++)
                if (!groups[i].hidden || i == selected) ...[
                if (groups[i].headingBefore != null)
                  Padding(
                    key: Key('$keyPrefix-heading-${groups[i].id}'),
                    padding: EdgeInsets.fromLTRB(k.s.m, k.s.l, k.s.m, k.s.xs),
                    child: Text(groups[i].headingBefore!, style: k.text(k.t.label, c.textSecondary)),
                  ),
                GroupRow(
                  rowKey: Key('$keyPrefix-group-${groups[i].id}'),
                  group: groups[i],
                  selected: i == selected,
                  changedTip: words.changedTip,
                  problemTip: words.problemTip,
                  onTap: () {
                    if (i != selected) onSelect(i);
                    listFocus.requestFocus();
                  },
                ),
                ],
            ]),
          ),
        );
      }),
    );
  }

  Widget _groupPane(BuildContext context) {
    final k = Skin.of(context);
    final g = groups[selected];
    return FocusTraversalGroup(
      child: Scrollbar(
        controller: scroll,
        thumbVisibility: true,
        child: SingleChildScrollView(
          key: Key('$keyPrefix-pane-${g.id}'),
          controller: scroll,
          padding: EdgeInsets.fromLTRB(k.s.xxl, k.s.xl, k.s.xxl, k.s.xl),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Semantics(
              header: true,
              liveRegion: true,
              child: Text(paneTitle, key: Key('$keyPrefix-group-title'), style: k.text(k.t.title, k.c.textPrimary)),
            ),
            SizedBox(height: k.s.xs),
            Text(paneHint, style: k.text(k.t.bodySmall, k.c.textSecondary)),
            ...paneNotes,
            SizedBox(height: k.s.l),
            ...body,
          ]),
        ),
      ),
    );
  }

  Widget _footer(BuildContext context) {
    final k = Skin.of(context);
    final c = k.c;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (problems.isNotEmpty)
        Semantics(
          liveRegion: true,
          child: Container(
            key: Key('$keyPrefix-problems'),
            margin: EdgeInsets.fromLTRB(k.s.xxl, k.s.m, k.s.xxl, k.s.m),
            padding: EdgeInsets.all(k.s.m),
            decoration: BoxDecoration(border: Border.all(color: c.danger), borderRadius: BorderRadius.circular(k.r.m)),
            child: Text(problems.join('\n'), style: k.text(k.t.bodySmall, c.danger)),
          ),
        ),
      // 0.49.0 (item 31, fix 2): the shared footer; Reset is a secondary action of the group.
      DialogFooter(
        secondary: [
          Tooltip(
            message: words.resetTip,
            child: OutlinedButton.icon(
              key: Key('$keyPrefix-reset'),
              onPressed: onReset,
              icon: const Icon(Icons.restart_alt_rounded, size: 18),
              label: Text(resetLabel),
            ),
          ),
          if (keysAsIcon)
            Tooltip(
              message: words.keysHint,
              child: Semantics(
                label: words.keysHint,
                child: Icon(Icons.keyboard_outlined, key: Key('$keyPrefix-keys'), size: 20, color: c.textSecondary),
              ),
            ),
        ],
        hint: keysAsIcon ? null : words.keysHint,
        cancel: DialogFooter.cancelButton(context, words.cancel, onCancel, key: Key('$keyPrefix-cancel')),
        primary: Row(mainAxisSize: MainAxisSize.min, children: [
          if (dirty) ...[
            Tooltip(
              message: dirtyTip ?? words.changedTip,
              child: Container(
                  key: Key('$keyPrefix-dirty'),
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: c.accentForeground, shape: BoxShape.circle)),
            ),
            SizedBox(width: k.s.s),
          ],
          DialogFooter.primaryButton(context, words.save, onSave, key: Key('$keyPrefix-save')),
        ]),
      ),
    ]);
  }
}

/// One group in the list: its icon and name, a dot when changed, a mark when something needs fixing.
/// Not a focus stop of its own: the list takes the keys as one (Up, Down, then Tab into the group).
class GroupRow extends StatelessWidget {
  const GroupRow({
    super.key,
    required this.rowKey,
    required this.group,
    required this.selected,
    required this.changedTip,
    required this.problemTip,
    required this.onTap,
  });

  final Key rowKey;
  final WindowGroup group;
  final bool selected;
  final String changedTip;
  final String problemTip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    final c = k.c;
    return Semantics(
      selected: selected,
      button: true,
      inMutuallyExclusiveGroup: true,
      label: group.semanticLabel,
      excludeSemantics: true,
      child: InkWell(
        key: rowKey,
        canRequestFocus: false,
        onTap: onTap,
        child: Container(
          height: 40,
          padding: EdgeInsets.symmetric(horizontal: k.s.m),
          decoration: BoxDecoration(
            color: selected ? c.selection : null,
            border: Border(left: BorderSide(color: selected ? c.accent : Colors.transparent, width: 3)),
          ),
          child: Row(children: [
            Icon(group.icon, size: 18, color: selected ? c.accentForeground : c.textSecondary),
            SizedBox(width: k.s.m),
            Expanded(
              child: Text(group.name,
                  overflow: TextOverflow.ellipsis, style: k.text(k.t.body, selected ? c.textPrimary : c.textSecondary)),
            ),
            if (group.problem)
              Tooltip(message: problemTip, child: Icon(Icons.error_outline_rounded, size: 16, color: c.danger))
            else if (group.changed)
              Tooltip(
                message: changedTip,
                child: Container(width: 8, height: 8, decoration: BoxDecoration(color: c.accentForeground, shape: BoxShape.circle)),
              ),
          ]),
        ),
      ),
    );
  }
}

/// A heading of a group's pane, its hint, then its settings (the Settings window's sections).
class WindowSection extends StatelessWidget {
  const WindowSection({super.key, required this.heading, this.hint, required this.children});

  final String heading;
  final String? hint;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: k.s.xl),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // 0.49.0 (item 31, fix 6): the capitals made by the widget
        CapsText(heading, header: true),
        if (hint != null) ...[
          SizedBox(height: k.s.xs),
          Text(hint!, style: k.text(k.t.bodySmall, k.c.textSecondary)),
        ],
        SizedBox(height: k.s.m),
        // 0.49.0 (item 31, the design audit's fix 10): 12 px between field rows (helper texts no longer touch the next label)
        for (final c in children) Padding(padding: EdgeInsets.only(bottom: k.s.l), child: c),
      ]),
    );
  }
}
