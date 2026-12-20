// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Projector panel (P6, the design notes of the player "Projector"): the projector over the network with
/// PJLink class 1. Its power with the warm-up and cool-down states, AV mute, the input, the lamp
/// hours and the errors when the projector reports them, and every command with its answer. While a
/// film is loaded every command asks first; turning the projector off and AV mute on always ask.
library;

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../l10n/strings.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import '../../ui/chips.dart';
import '../safety/confirm.dart';
import 'projector_find.dart';

/// Sends [k] after the operator's yes when one is needed (a film is loaded; or it darkens the
/// screen: off, AV mute on). The answer shows in the panel's list.
Future<void> runProjectorCommand(BuildContext context, ProjectorCommandKind k, {String? input}) async {
  final scope = AppScope.of(context);
  final s = scope.strings;
  final cmds = scope.projector.commands;
  if (cmds == null) return;
  final film = cmds.projectorFilmLoaded;
  final darkens = k == ProjectorCommandKind.powerOff || k == ProjectorCommandKind.muteOn;
  final label = input == null ? null : s.inputLabel(PjlinkInput(input), name: scope.projector.view.inputNames[input]);
  if (film || darkens) {
    final yes = await askYesNo(context,
        title: s.projectorAskTitle,
        body: s.projectorAskBody(k, film: film, input: label),
        yes: s.projectorSend,
        no: s.confirmNo);
    if (!yes) return;
  }
  await cmds.projectorCommand(k, input: input, confirmed: film);
}

/// The projector's power in the panel's header (and its colour).
(String, Tone) projectorChip(AppStrings s, ProjectorView v) {
  final text = s.projectorPower(v);
  if (!v.online) return (text, v.connecting ? Tone.neutral : Tone.warning);
  return (
    text,
    switch (v.power) {
      ProjectorPower.on => (v.avMute?.any ?? false) ? Tone.warning : Tone.success,
      ProjectorPower.warming || ProjectorPower.cooling => Tone.warning,
      _ => Tone.neutral,
    }
  );
}

class ProjectorTrailing extends StatelessWidget {
  const ProjectorTrailing({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: scope.projector,
      builder: (context, _) {
        final v = scope.projector.view;
        if (!v.configured) return const SizedBox.shrink();
        final (text, tone) = projectorChip(scope.strings, v);
        return StatusChip(text, tone: tone, textKey: const Key('projector-power'));
      },
    );
  }
}

class ProjectorPanel extends StatelessWidget {
  const ProjectorPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final c = k.c;
    return ListenableBuilder(
      listenable: Listenable.merge([scope.projector, scope.workspace]), // (0.47.0: the user level)
      builder: (context, _) {
        final v = scope.projector.view;
        if (!v.configured) {
          // 0.49.0 (P15, items 26 and 26b): the search's line (auto, not found yet) above the panel's words
          return Padding(
              padding: EdgeInsets.all(k.s.xl),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                const ProjectorFindStrip(),
                Text(s.projectorNone, style: k.text(k.t.body, c.textSecondary)),
              ]));
        }
        final can = scope.projector.commands != null && v.online && !v.busy;
        final power = v.power;
        String hhmmss(DateTime t) => AthensTime(t).hms;
        final model = s.projectorModel(v);
        return DefaultTextStyle.merge(
          style: k.text(k.t.body, v.online ? c.textPrimary : c.textSecondary),
          child: ListView(
            padding: EdgeInsets.fromLTRB(k.s.xl, k.s.m, k.s.xl, k.s.m),
            children: [
              // 0.49.0 (P15, items 26 and 26b): found by itself, moved, a choice with Identify
              const ProjectorFindStrip(),
              Text([if (model.isNotEmpty) model, s.projectorAt(v)].join('  ·  '),
                  key: const Key('projector-name'), style: k.text(k.t.label, c.textSecondary)),
              if (!v.online && !v.connecting)
                Padding(
                  padding: EdgeInsets.only(top: k.s.xs),
                  child: Text(
                    [
                      s.projectorOfflineSince(v.offlineSince == null ? '-' : hhmmss(v.offlineSince!)),
                      if (v.lastProblem != null) s.msg(v.lastProblem!),
                    ].join(': '),
                    key: const Key('projector-offline'),
                    style: k.text(k.t.body, c.warning),
                  ),
                ),
              SizedBox(height: k.s.s),
              _Row(
                s.projectorPowerLabel,
                Wrap(spacing: k.s.s, runSpacing: k.s.xs, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  SkinButton(
                    key: const Key('projector-on'),
                    label: s.projectorOn,
                    icon: Icons.power_settings_new_rounded,
                    kind: ButtonKind.toggle,
                    selected: power == ProjectorPower.on || power == ProjectorPower.warming,
                    onPressed: can && power == ProjectorPower.off
                        ? () => runProjectorCommand(context, ProjectorCommandKind.powerOn)
                        : null,
                  ),
                  SkinButton(
                    key: const Key('projector-off'),
                    label: s.projectorOff,
                    kind: ButtonKind.secondary,
                    onPressed: can && (power == ProjectorPower.on || power == ProjectorPower.warming)
                        ? () => runProjectorCommand(context, ProjectorCommandKind.powerOff)
                        : null,
                  ),
                ]),
              ),
              _Row(
                s.projectorAvMute,
                Wrap(spacing: k.s.s, runSpacing: k.s.xs, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(s.avMuteState(v.avMute),
                      key: const Key('projector-mute'),
                      style: k.text(k.t.body, (v.avMute?.any ?? false) ? c.warning : c.textPrimary)),
                  SkinButton(
                    key: const Key('projector-mute-on'),
                    label: s.muteOn,
                    onPressed: can && power == ProjectorPower.on && !(v.avMute?.video ?? false)
                        ? () => runProjectorCommand(context, ProjectorCommandKind.muteOn)
                        : null,
                  ),
                  SkinButton(
                    key: const Key('projector-mute-off'),
                    label: s.muteOff,
                    onPressed: can && power == ProjectorPower.on && (v.avMute?.any ?? false)
                        ? () => runProjectorCommand(context, ProjectorCommandKind.muteOff)
                        : null,
                  ),
                ]),
              ),
              _Row(
                s.projectorInput,
                v.inputs.isEmpty
                    ? Text(v.input == null ? '-' : s.inputLabel(v.input!, name: v.inputNames[v.input!.code]), key: const Key('projector-input'))
                    : _InputChoice(v: v, enabled: can && power == ProjectorPower.on),
              ),
              _Row(s.projectorLamp, Text(s.lampLine(v.lamps), key: const Key('projector-lamp'))),
              _Row(
                s.projectorErrors,
                Text(s.errorsLine(v.errors),
                    key: const Key('projector-errors'),
                    style: k.text(k.t.body, (v.errors?.allOk ?? true) ? c.textPrimary : (v.errors!.errors.isNotEmpty ? c.danger : c.warning))),
              ),
              SizedBox(height: k.s.m),
              SectionLabel(s.caps(s.projectorCommands)),
              if (v.busy) Text(s.projectorBusy, style: k.text(k.t.bodySmall, c.textSecondary)),
              if (v.exchanges.isEmpty && !v.busy) Text(s.projectorNoCommands, style: k.text(k.t.bodySmall, c.textSecondary)),
              // 0.47.0 (P13): PJLink's exchanges at the Technician level; the Operator sees the ones that went wrong
              for (final x in v.exchanges.reversed.take(6).where((x) => AppScope.of(context).workspace.state.userLevel.tech || x.problem != null || !x.ok))
                Padding(
                  padding: EdgeInsets.only(top: k.s.xxs),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      SizedBox(width: 70, child: Text(hhmmss(x.at), style: k.text(k.t.label, c.textSecondary))),
                      Expanded(
                        child: Text(s.exchangeLine(x),
                            style: k.text(k.t.bodySmall, x.ok && x.sent ? c.textPrimary : c.warning)),
                      ),
                    ]),
                    if (x.problem != null)
                      Padding(
                        padding: const EdgeInsets.only(left: 70),
                        child: Text(s.exchangeProblem(x), style: k.text(k.t.label, c.warning)),
                      ),
                  ]),
                ),
              // 0.49.0 (P15, item 27c): Test each function of the projector's profile (Setup, Technician)
              if (scope.projector.finding != null && scope.workspace.state.userLevel.tech) ...[
                SizedBox(height: k.s.m),
                SectionLabel(s.caps(s.pf.testHeading)),
                const ProjectorTestSection(),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// The input: the projector's own list (`INST ?`); choosing one sends it (asks first during a film).
class _InputChoice extends StatelessWidget {
  const _InputChoice({required this.v, required this.enabled});

  final ProjectorView v;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).strings;
    final k = Skin.of(context);
    final current = v.input?.code;
    return Align(
      alignment: Alignment.centerLeft,
      child: DropdownButton<String>(
        key: const Key('projector-input'),
        value: v.inputs.any((i) => i.code == current) ? current : null,
        hint: Text(current == null ? '-' : s.inputLabel(PjlinkInput(current), name: v.inputNames[current])),
        isDense: true,
        focusColor: Colors.transparent,
        style: k.text(k.t.body, k.c.textPrimary),
        dropdownColor: k.c.panelRaised,
        onChanged: enabled
            ? (code) {
                if (code != null && code != current) runProjectorCommand(context, ProjectorCommandKind.input, input: code);
              }
            : null,
        items: [for (final i in v.inputs) DropdownMenuItem(value: i.code, child: Text(s.inputLabel(i, name: v.inputNames[i.code])))],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.child);

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: k.s.xxs + 1),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        SizedBox(width: 120, child: Text(label, style: k.text(k.t.label, k.c.textSecondary))),
        Expanded(child: child),
      ]),
    );
  }
}
