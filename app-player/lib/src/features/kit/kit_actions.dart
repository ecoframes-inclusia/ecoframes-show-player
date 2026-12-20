// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The kit's controls from a key or a button (P4, the design notes of the player "Kit controls"): the
/// question while a film is loaded, the hub's question as the hub words it, the kit's PIN when it
/// needs one, and T in a small dialog.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../l10n/strings.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart' show destructiveStyle;
import '../editor/editor_frame.dart';
import '../safety/confirm.dart';

/// The actions this file runs.
const kitActions = {PlayerAction.kitOnAir, PlayerAction.kitShowMode, PlayerAction.kitPresentation};

/// What [a] asks the kit for now (from the kit's state), or null with the reason in the panel.
KitRequest? kitRequestFor(PlayerAction a, KitView v) => switch (a) {
      PlayerAction.kitOnAir => KitRequest(v.onAir ? KitCommand.stop : KitCommand.start),
      PlayerAction.kitShowMode => KitRequest(v.state == 'show' ? KitCommand.showModeOff : KitCommand.showModeOn),
      _ => null,
    };

Future<void> runKitAction(BuildContext context, PlayerAction a) async {
  final scope = AppScope.of(context);
  final s = scope.strings;
  final kit = scope.kit;
  final v = kit.view;
  if (kit.commands == null || !v.configured) {
    kit.note(s.kitNone, ok: false);
    return;
  }
  if (!v.online) {
    kit.note(s.kitControlOffline, ok: false);
    return;
  }
  if (kit.busy) return;
  // 0.47.0 (P13, spec item 11): the broadcasts on or off and T are the Technician level's (its keys say so here).
  if (!scope.workspace.state.userLevel.tech && (a == PlayerAction.kitOnAir || a == PlayerAction.kitPresentation)) {
    kit.note(s.us.refusedOperator, ok: false);
    return;
  }
  var r = kitRequestFor(a, v);
  if (a == PlayerAction.kitPresentation) {
    final t = await askPresentation(context, current: v.presentationMs ?? 0);
    if (t == null || !context.mounted) return;
    r = KitRequest(KitCommand.presentation, presentationMs: t);
  }
  if (r == null) return;
  await kit.run(r,
      ask: (q) async => context.mounted && await askKitQuestion(context, q),
      askPin: (why) async => context.mounted ? await askKitPin(context, why) : null);
}

/// Runs a kit request from a P9 panel ([from]: its id, where the result is shown): offline and busy
/// say so; [before] is the player's own question first (op-app asks by itself only before entering
/// show mode, deleting a file and overwriting one: Cancel is its default button); then the player's
/// film question, the hub's question and the PIN as [runKitAction]. Null when nothing was sent.
Future<KitOutcome?> runKitRequest(BuildContext context, KitRequest r,
    {String? from, ({String title, String body, String yes})? before}) async {
  final scope = AppScope.of(context);
  final s = scope.strings;
  final kit = scope.kit;
  final v = kit.view;
  if (kit.commands == null || !v.configured) {
    kit.note(s.kitNone, ok: false, from: from);
    return null;
  }
  if (!v.online) {
    kit.note(s.kitControlOffline, ok: false, from: from);
    return null;
  }
  if (kit.busy) return null;
  if (before != null && !await askCancelDefault(context, title: before.title, body: before.body, yes: before.yes)) return null;
  if (!context.mounted) return null;
  return kit.run(r,
      from: from,
      ask: (q) async => context.mounted && await askKitQuestion(context, q),
      askPin: (why) async => context.mounted ? await askKitPin(context, why) : null);
}

/// A question of the player's own before a kit change (P9): Cancel is the default button.
Future<bool> askCancelDefault(BuildContext context, {required String title, required String body, required String yes}) async {
  final s = AppScope.of(context).strings;
  final answer = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => KeyedDialog(
      title: title,
      cancelDefault: true,
      body: SizedBox(width: 560, child: Text(body, key: const Key('kit-ask-body'))),
      onYes: () => Navigator.of(ctx).pop(true),
      onNo: () => Navigator.of(ctx).pop(false),
      actions: [
        TextButton(key: const Key('kit-ask-no'), autofocus: true, onPressed: () => Navigator.of(ctx).pop(false), child: Text(s.kt.cancel)),
        FilledButton(key: const Key('kit-ask-yes'), onPressed: () => Navigator.of(ctx).pop(true), child: Text(yes)),
      ],
    ),
  );
  return answer ?? false;
}

/// The player's or the hub's question; BLACKOUT goes through. The player's own (a film is loaded):
/// Enter = yes, Esc = no. The hub's on-air question (`CONFIRM_REQUIRED`, its own words): Cancel is
/// the default button (P9, as op-app): Enter presses the focused button, Cancel first; Tab moves to
/// the other; Esc is Cancel.
Future<bool> askKitQuestion(BuildContext context, KitQuestion q) async {
  final scope = AppScope.of(context);
  final s = scope.strings;
  final k = Skin.of(context);
  final hub = q is HubQuestion;
  // 0.47.0 (P13, spec item 14c): Stop broadcasts says first, in plain words, who loses the sound (the hub on air asks
  // anyway, and a film loaded makes the player ask: one question, never two); every question's buttons name the action.
  final stop = q.request.command == KitCommand.stop;
  final answer = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => KeyedDialog(
      cancelDefault: hub,
      title: q is HubQuestion ? s.hubAsks : s.filmLoadedAsks,
      body: SizedBox(
        width: 560,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s.kitRequestLabel(q.request), style: k.text(k.t.bodySmall, k.c.textSecondary)),
          SizedBox(height: k.s.m + k.s.xxs),
          if (stop) ...[
            Text(s.us.stopBody(scope.kit.inclusia.wifi.phones), key: const Key('kit-question-stop'), style: k.text(k.t.bodyLarge + 1, k.c.warning)),
            SizedBox(height: k.s.s),
          ],
          // The hub's words exactly as it sent them; the player's own question in the operator's language.
          Text(s.kitQuestion(q), key: const Key('kit-question'), style: k.text(k.t.bodyLarge + 1, k.c.textPrimary)),
          if (q is HubQuestion && q.impact.isNotEmpty) ...[
            SizedBox(height: k.s.m + k.s.xxs),
            Text(s.hubImpact(q.impact, q.restarts), style: k.text(k.t.bodySmall, k.c.textSecondary)),
          ],
        ]),
      ),
      onYes: () => Navigator.of(ctx).pop(true),
      onNo: () => Navigator.of(ctx).pop(false),
      actions: [
        keyedButton(
            ctx,
            hub || stop ? s.kt.cancel : s.confirmNo,
            'Esc',
            TextButton(
                key: const Key('kit-q-no'),
                autofocus: hub,
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(hub || stop ? s.kt.cancel : s.confirmNo))),
        keyedButton(
            ctx,
            hub || stop ? s.kt.confirmLabel(q.request.command) : s.confirmYes,
            'Enter',
            FilledButton(
                key: const Key('kit-q-yes'),
                // 0.49.0 (item 31, fix 3): Stop broadcasts is Destructive (red outline, red words)
                style: stop ? destructiveStyle(k) : null,
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(hub || stop ? s.kt.confirmLabel(q.request.command) : s.confirmYes))),
      ],
    ),
  );
  return answer ?? false;
}

/// The kit's PIN (only when the hub asks for one); never saved, kept for this session.
Future<String?> askKitPin(BuildContext context, Msg reason) => showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PinDialog(reason: reason),
    );

/// The new T: 0 (off) or 100..2000 ms; null = cancelled.
Future<int?> askPresentation(BuildContext context, {required int current}) => showDialog<int>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PresentationDialog(current: current),
    );

/// The problem of a T typed by the operator, or null.
String? presentationProblem(String text, AppStrings s) {
  final t = int.tryParse(text.trim());
  if (t == null) return s.tNotANumber;
  if (t != 0 && (t < 100 || t > 2000)) return s.tOutOfRange(t);
  return null;
}

class _PresentationDialog extends StatefulWidget {
  const _PresentationDialog({required this.current});

  final int current;

  @override
  State<_PresentationDialog> createState() => _PresentationDialogState();
}

class _PresentationDialogState extends State<_PresentationDialog> {
  late final _field = TextEditingController(text: '${widget.current}');

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _save() {
    if (presentationProblem(_field.text, AppScope.of(context).strings) != null) return;
    Navigator.of(context).pop(int.parse(_field.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).strings;
    final problem = presentationProblem(_field.text, s);
    return EditorFrame(
      title: s.presentationTitle,
      width: 600,
      saveLabel: s.presentationApply,
      saveKey: 'Enter',
      canSave: problem == null,
      onSave: _save,
      onCancel: () => Navigator.of(context).pop(),
      children: [
        Text(s.presentationExplain(widget.current), style: TextStyle(fontSize: Skin.of(context).t.body)),
        TextField(
          key: const Key('kit-t-field'),
          controller: _field,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(labelText: s.presentationMs, errorText: problem, helperText: s.presentationRange),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _save(),
        ),
      ],
    );
  }
}

class _PinDialog extends StatefulWidget {
  const _PinDialog({required this.reason});

  final Msg reason;

  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  final _field = TextEditingController();

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _save() {
    if (_field.text.length < 6) return;
    Navigator.of(context).pop(_field.text);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).strings;
    return EditorFrame(
      title: s.kitPinTitle,
      width: 520,
      saveLabel: s.kitPinSend,
      saveKey: 'Enter',
      canSave: _field.text.length >= 6,
      onSave: _save,
      onCancel: () => Navigator.of(context).pop(),
      children: [
        Text(s.msg(widget.reason), style: TextStyle(fontSize: Skin.of(context).t.body)),
        TextField(
          key: const Key('kit-pin-field'),
          controller: _field,
          autofocus: true,
          obscureText: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(12)],
          decoration: InputDecoration(labelText: s.kitPin, helperText: s.kitPinHint),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _save(),
        ),
      ],
    );
  }
}
