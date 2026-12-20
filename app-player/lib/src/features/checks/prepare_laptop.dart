// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, our items 30 and 30b): Prepare this laptop, from the Checks panel's button and the Start-menu
/// shortcut EcoFrames Laptop Check (`--laptop-check`). The list first: each problem with its value now -> the new
/// value, why it matters and its kind (no admin / needs administrator / Settings page), a tick each (the safe ones
/// ticked). Nothing changes before Fix selected, which applies every ticked no-admin item at once; Also fix these
/// (needs administrator) runs the bundled helper ONCE with one UAC question (it can be skipped without harming the
/// show); a Settings page opens with its one-line instruction. Restore my laptop puts the saved old values back. The
/// checks run again afterwards; every change is in the show log.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import '../../ui/chips.dart';
import '../../ui/dialog_footer.dart';
import '../safety/confirm.dart';

/// Opens the window ([quitOnClose]: the Start-menu shortcut, whose app ends with it).
Future<void> showPrepareLaptop(BuildContext context, {VoidCallback? onClosed}) async {
  await showDialog<void>(context: context, builder: (_) => const PrepareLaptopDialog());
  onClosed?.call();
}

class PrepareLaptopDialog extends StatefulWidget {
  const PrepareLaptopDialog({super.key});

  @override
  State<PrepareLaptopDialog> createState() => _PrepareLaptopDialogState();
}

class _PrepareLaptopDialogState extends State<PrepareLaptopDialog> {
  List<PrepItem>? _items;
  bool _busy = false;
  String? _result;
  bool _resultBad = false;

  LaptopPrep? get _prep => AppScope.of(context).checks.laptopPrep;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_items == null && !_busy) unawaited(_load());
  }

  Future<void> _load() async {
    final p = _prep;
    if (p == null) {
      setState(() => _items = const []);
      return;
    }
    setState(() => _busy = true);
    final ctx = AppScope.of(context).checks.prepContext?.call() ?? const PrepContext();
    final items = await p.plan(ctx);
    if (!mounted) return;
    setState(() {
      _items = items;
      _busy = false;
    });
  }

  Future<void> _do(Future<PrepOutcome> Function(List<PrepItem>) f) async {
    final s = AppScope.of(context).strings.us;
    final checks = AppScope.of(context).checks;
    setState(() => _busy = true);
    final r = await f(_items ?? const []);
    if (!mounted) return;
    setState(() {
      _result = s.prepOutcome(r.done.length, {for (final e in r.failed.entries) _titleOf(e.key): e.value});
      _resultBad = r.failed.isNotEmpty;
    });
    await _load();
    unawaited(checks.run());
  }

  String _titleOf(String id) {
    final s = AppScope.of(context).strings;
    final i = _items?.where((x) => x.id == id).firstOrNull;
    return i == null ? id : s.msg(i.title);
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final u = s.us;
    final k = Skin.of(context);
    final items = _items;
    final prep = _prep;
    final filmLoaded = scope.playback.state.locked;
    final noAdmin = items?.where((i) => i.kind == PrepKind.noAdmin && i.ticked).toList() ?? const [];
    final admin = items?.where((i) => i.kind == PrepKind.admin && i.ticked).toList() ?? const [];
    final canRestore = prep?.saved()?.isNotEmpty ?? false;
    void close() => Navigator.of(context).pop();
    return KeyedDialog(
      title: u.prepTitle,
      onYes: () {},
      onNo: close,
      body: SizedBox(
        width: 1000,
        height: 600,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(u.prepIntro, style: k.text(k.t.bodySmall, k.c.textSecondary)),
          SizedBox(height: k.s.m),
          if (prep == null) Text(u.prepNotHere, key: const Key('prep-not-here')),
          if (items == null || (_busy && items.isEmpty)) const LinearProgressIndicator(),
          if (items != null && items.isEmpty && prep != null && !_busy)
            Text(u.prepAllGood, key: const Key('prep-all-good'), style: k.text(k.t.bodyLarge, k.c.success)),
          if (items != null && items.isNotEmpty)
            Expanded(
              child: SingleChildScrollView(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (final i in items) _row(context, i, filmLoaded),
                ]),
              ),
            ),
          if (_result != null)
            Padding(
              padding: EdgeInsets.only(top: k.s.s),
              child: Text(_result!, key: const Key('prep-result'), style: k.text(k.t.bodySmall, _resultBad ? k.c.danger : k.c.success)),
            ),
        ]),
      ),
      // 0.49.0 (item 31, fix 2): the shared footer: Restore and the administrator step secondary, Close, Fix selected
      // the one Primary; every button 40 px.
      footer: DialogFooter(
        padding: DialogFooter.inside,
        secondary: [
          if (canRestore)
            SkinButton(
              key: const Key('prep-restore'),
              label: u.prepRestore,
              size: ButtonSize.dialog,
              icon: Icons.settings_backup_restore_rounded,
              onPressed: _busy || prep == null ? null : () => _do((_) => prep.restore(admin: true)),
            ),
          if (admin.isNotEmpty)
            SkinButton(
              key: const Key('prep-fix-admin'),
              label: u.prepFixAdmin(admin.length),
              size: ButtonSize.dialog,
              icon: Icons.admin_panel_settings_rounded,
              onPressed: _busy || prep == null ? null : () => _do(prep.fixAdmin),
            ),
        ],
        cancel: DialogFooter.cancelButton(context, s.close, close),
        primary: SkinButton(
          key: const Key('prep-fix'),
          label: u.prepFix(noAdmin.length),
          size: ButtonSize.dialog,
          icon: Icons.bolt_rounded,
          kind: ButtonKind.primary,
          onPressed: _busy || prep == null || noAdmin.isEmpty ? null : () => _do(prep.fix),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, PrepItem i, bool filmLoaded) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final u = s.us;
    final k = Skin.of(context);
    final c = k.c;
    final refreshLocked = i.id == 'refresh' && filmLoaded;
    return Container(
      key: Key('prep-${i.id}'),
      padding: EdgeInsets.symmetric(vertical: k.s.s),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.border))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 40,
          child: i.kind == PrepKind.settingsPage
              ? const SizedBox.shrink()
              : Checkbox(
                  key: Key('prep-tick-${i.id}'),
                  value: i.ticked && !refreshLocked,
                  onChanged: refreshLocked ? null : (v) => setState(() => i.ticked = v ?? false),
                ),
        ),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.msg(i.title), style: k.text(k.t.bodyLarge, c.textPrimary)),
            Text(u.prepChange(s.msg(i.current), s.msg(i.target)), style: k.text(k.t.bodySmall, c.accentForeground)),
            Text(s.msg(i.why), style: k.text(k.t.bodySmall, c.textSecondary)),
            if (refreshLocked) Text(s.checkFixNotDuringFilm, style: k.text(k.t.bodySmall, c.warning)),
          ]),
        ),
        SizedBox(width: k.s.l),
        SizedBox(
          width: 190,
          child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            StatusChip(u.prepKind(i.kind), tone: i.kind == PrepKind.noAdmin ? Tone.success : i.kind == PrepKind.admin ? Tone.warning : Tone.neutral),
            if (i.kind == PrepKind.settingsPage) ...[
              SizedBox(height: k.s.xs),
              SkinButton(
                key: Key('prep-open-${i.id}'),
                label: u.prepOpenSettings,
                icon: Icons.open_in_new_rounded,
                onPressed: () => _prep?.openPage(i),
              ),
            ],
          ]),
        ),
      ]),
    );
  }
}
