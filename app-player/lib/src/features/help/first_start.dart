// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.50.0 (P16, our item 23b, as drawn): the FIRST START, about 3 minutes, every step skippable, again from Help
/// > First start: 1 the language and the user level; 2 Inclusia found on the network by itself (item 25), or rehearse
/// without it; 3 which screen is the projector (a test picture, pick the screen that shows it); 4 a sound test through
/// Inclusia (each language says what it is, or a tone without Inclusia) with a did-you-hear-it question; 5 the languages
/// for guests (the festival plan). It never writes a kit profile; the picture and the sound test only when no film is
/// loaded. The end offers the 2-minute tour.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../l10n/part_c_strings.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import '../../ui/chips.dart';
import '../../ui/dialog_footer.dart';
import '../../workspace/workspace.dart';
import '../kit/kit_find.dart' show KitFindStrip;
import '../projector/projector_find.dart' show ProjectorScreenChoice;
import '../safety/confirm.dart' show KeyedDialog;
import '../settings/festival_plan_editor.dart';
import '../settings/settings_window.dart' show ChoiceRow;

/// What became of a step.
enum StepState { next, now, done, skipped }

/// Opens the first start over the operator screen; [onTour] when the operator asks for the tour at its end. Resolves
/// when it closes (finished or skipped).
Future<void> showFirstStart(BuildContext context, {VoidCallback? onTour}) async {
  final tour = await showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => const FirstStartDialog());
  if (tour == true) onTour?.call();
}

class FirstStartDialog extends StatefulWidget {
  const FirstStartDialog({super.key});

  @override
  State<FirstStartDialog> createState() => _FirstStartDialogState();
}

class _FirstStartDialogState extends State<FirstStartDialog> {
  var _step = FirstStep.languageLevel;
  final _states = {for (final s in FirstStep.values) s: StepState.next};

  /// The answer to "did you see it / hear it?" (null: not asked yet).
  bool? _seen;
  bool? _heard;

  @override
  void initState() {
    super.initState();
    _states[_step] = StepState.now;
  }

  void _go(FirstStep to, {StepState leave = StepState.done}) {
    final pats = AppScope.of(context).patterns;
    // (a test picture or sound never stays behind a step)
    if (_step == FirstStep.screen || _step == FirstStep.sound) unawaited(pats.takeDown());
    setState(() {
      if (_states[_step] == StepState.now) _states[_step] = leave;
      _step = to;
      _states[to] = StepState.now;
    });
  }

  void _next({bool skip = false}) {
    final i = _step.index;
    if (i == FirstStep.values.length - 1) {
      if (_states[_step] == StepState.now) _states[_step] = skip ? StepState.skipped : StepState.done;
      return _finish(false);
    }
    _go(FirstStep.values[i + 1], leave: skip ? StepState.skipped : StepState.done);
  }

  void _finish(bool tour) {
    unawaited(AppScope.of(context).patterns.takeDown());
    AppScope.of(context).workspace.setTourDone();
    Navigator.of(context).pop(tour);
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final pc = s.pc;
    final k = Skin.of(context);
    final last = _step == FirstStep.values.last;
    return KeyedDialog(
      title: pc.firstStartTitle,
      onYes: () => _next(),
      onNo: () => _finish(false),
      body: SizedBox(
        key: const Key('first-start'),
        width: 860,
        height: 520,
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            width: 250,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(pc.firstStartIntro, style: k.text(k.t.bodySmall, k.c.textSecondary)),
              SizedBox(height: k.s.l),
              for (final st in FirstStep.values)
                Padding(
                  padding: EdgeInsets.only(bottom: k.s.s),
                  child: InkWell(
                    key: Key('first-step-${st.name}'),
                    onTap: () => _go(st, leave: _states[_step] == StepState.now ? StepState.next : _states[_step]!),
                    borderRadius: BorderRadius.circular(k.r.m),
                    child: Padding(
                      padding: EdgeInsets.all(k.s.xs),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        SizedBox(width: 22, child: Text('${st.index + 1}.', style: k.text(k.t.body, k.c.textSecondary))),
                        Expanded(child: Text(pc.stepName(st), style: k.text(k.t.body, st == _step ? k.c.accentForeground : k.c.textPrimary))),
                        SizedBox(width: k.s.s),
                        _chip(s.pc, _states[st]!),
                      ]),
                    ),
                  ),
                ),
              const Spacer(),
              Text(pc.firstStartNever, style: k.text(k.t.caption, k.c.textSecondary)),
            ]),
          ),
          VerticalDivider(width: k.s.xxl, color: k.c.border),
          Expanded(
            child: SingleChildScrollView(
              key: Key('first-pane-${_step.name}'),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Semantics(header: true, child: Text(pc.stepName(_step), style: k.text(k.t.title, k.c.textPrimary))),
                SizedBox(height: k.s.xs),
                Text(pc.stepHint(_step), style: k.text(k.t.bodySmall, k.c.textSecondary)),
                SizedBox(height: k.s.l),
                ..._pane(context),
              ]),
            ),
          ),
        ]),
      ),
      footer: DialogFooter(
        padding: DialogFooter.inside,
        secondary: [
          if (_step.index > 0)
            SkinButton(key: const Key('first-back'), label: pc.back, onPressed: () => _go(FirstStep.values[_step.index - 1], leave: _states[_step]!)),
          SkinButton(key: const Key('first-skip-step'), label: pc.skipStep, onPressed: () => _next(skip: true)),
          if (last) SkinButton(key: const Key('first-tour'), label: pc.finishWithTour, icon: Icons.tour_outlined, onPressed: () => _finish(true)),
        ],
        cancel: DialogFooter.cancelButton(context, pc.skipFirstStart, () => _finish(false)),
        primary: SkinButton(
          key: const Key('first-next'),
          label: last ? pc.finish : pc.next,
          kind: ButtonKind.primary,
          onPressed: () => _next(),
        ),
      ),
    );
  }

  Widget _chip(PartCText pc, StepState st) => switch (st) {
        StepState.done => StatusChip(pc.stepDone, tone: Tone.success, symbol: true),
        StepState.now => StatusChip(pc.stepNow, tone: Tone.accent),
        StepState.skipped => StatusChip(pc.stepSkipped, tone: Tone.neutral),
        StepState.next => const SizedBox.shrink(),
      };

  List<Widget> _pane(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final pc = s.pc;
    final k = Skin.of(context);
    final ws = scope.workspace;
    final st = ws.state;
    final pb = scope.playback.state;
    final filmOn = pb.output == Output.film;
    final small = k.text(k.t.bodySmall, k.c.textSecondary);
    switch (_step) {
      case FirstStep.languageLevel:
        return [
          Text(s.languageHeading, style: k.text(k.t.label, k.c.textSecondary)),
          SizedBox(height: k.s.xs),
          for (final l in const [LanguageChoice.en, LanguageChoice.el])
            ChoiceRow(
              key: Key('first-language-${l.json}'),
              label: s.languageName(l.json),
              selected: st.language == l,
              onTap: () => ws.setSettings((x) => x.copyWith(language: l)),
            ),
          SizedBox(height: k.s.l),
          Text(s.us.levelHeading, style: k.text(k.t.label, k.c.textSecondary)),
          SizedBox(height: k.s.xs),
          for (final l in UserLevel.values)
            ChoiceRow(
              key: Key('first-level-${l.json}'),
              label: s.us.levelDescription(l),
              selected: st.userLevel == l,
              onTap: () => ws.setSettings((x) => x.copyWith(userLevel: l)),
            ),
        ];
      case FirstStep.inclusia:
        return [
          // item 25's search and its line (found by name, or not on this network)
          const KitFindStrip(),
          SizedBox(height: k.s.m),
          Text(pc.inclusiaHint, style: small),
          SizedBox(height: k.s.m),
          Align(
            alignment: Alignment.centerLeft,
            child: SkinButton(key: const Key('first-rehearse'), label: pc.rehearseWithout, onPressed: () => _next(skip: true)),
          ),
        ];
      case FirstStep.screen:
        final show = pb.showPath == null ? null : pb.show;
        return [
          if (show == null) Text(pc.screenNeedsShow, style: small),
          if (show != null && scope.editor != null)
            ProjectorScreenChoice(
              number: show.projector.screen,
              identity: ScreenIdentity.fromJson(show.projector.extra['screen_id']),
              enabled: !filmOn,
              onChosen: (i, id) => unawaited(scope.editor!.apply(EditSettings({
                    // (no identity: the old one goes, as Settings does; it would win over the number)
                    'projector': {'screen': i, 'screen_id': id?.toJson() ?? deleteKey},
                  })).then((r) => scope.source.rememberEdit(r, pc.stepScreen), onError: (Object _) {})),
            ),
          SizedBox(height: k.s.m),
          Wrap(spacing: k.s.m, runSpacing: k.s.s, children: [
            SkinButton(
              key: const Key('first-test-picture'),
              label: pc.showTestPicture,
              icon: Icons.grid_on_rounded,
              onPressed: filmOn ? null : () => unawaited(scope.patterns.showPattern(PatternId.grid)),
            ),
            SkinButton(key: const Key('first-take-down'), label: pc.takeDown, onPressed: () => unawaited(scope.patterns.takeDown())),
          ]),
          if (filmOn) Padding(padding: EdgeInsets.only(top: k.s.s), child: Text(pc.notDuringFilm, style: k.text(k.t.bodySmall, k.c.warning))),
          SizedBox(height: k.s.l),
          _question(context, pc.seenQuestion, _seen, (v) => setState(() => _seen = v), pc.seenNo),
        ];
      case FirstStep.sound:
        final card = scope.patterns.soundToCard;
        return [
          Text(card ? pc.soundIdentHint : pc.soundToneHint, style: small),
          SizedBox(height: k.s.m),
          Wrap(spacing: k.s.m, runSpacing: k.s.s, children: [
            SkinButton(
              key: const Key('first-sound-test'),
              label: card ? pc.playIdent : pc.playTone,
              icon: Icons.volume_up_outlined,
              onPressed: filmOn ? null : () => unawaited(scope.patterns.playSound(SoundChoice(card ? SoundKind.ident : SoundKind.tone))),
            ),
            SkinButton(key: const Key('first-sound-stop'), label: pc.stopSound, onPressed: () => unawaited(scope.patterns.stopSound())),
          ]),
          if (filmOn) Padding(padding: EdgeInsets.only(top: k.s.s), child: Text(pc.notDuringFilm, style: k.text(k.t.bodySmall, k.c.warning))),
          SizedBox(height: k.s.l),
          _question(context, pc.heardQuestion, _heard, (v) => setState(() => _heard = v), pc.heardNo),
        ];
      case FirstStep.guests:
        return [
          FestivalPlanEditor(plan: st.festivalPlan, onChanged: (p) => ws.setSettings((x) => x.copyWith(festivalPlan: p))),
        ];
    }
  }

  /// "Did you see it / hear it?": Yes goes on; No says what to look at.
  Widget _question(BuildContext context, String q, bool? answer, void Function(bool) onAnswer, String whenNo) {
    final s = AppScope.of(context).strings.pc;
    final k = Skin.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(q, style: k.text(k.t.body, k.c.textPrimary)),
      SizedBox(height: k.s.s),
      Wrap(spacing: k.s.m, children: [
        SkinButton(key: const Key('first-yes'), label: s.yes, kind: ButtonKind.toggle, selected: answer == true, onPressed: () {
          onAnswer(true);
          _next();
        }),
        SkinButton(key: const Key('first-no'), label: s.no, kind: ButtonKind.toggle, selected: answer == false, onPressed: () => onAnswer(false)),
      ]),
      if (answer == false) Padding(padding: EdgeInsets.only(top: k.s.s), child: Text(whenNo, style: k.text(k.t.bodySmall, k.c.warning))),
    ]);
  }
}

