// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, items 26, 26a, 26b, 27): the projector found by itself in the Projector panel and in Settings >
/// Projector: the search's line, the calm line of an automatic choice with Undo, the list with Identify (a different
/// projector only after a click), what to set on the projector when none answers; the screen by its name; the profiles
/// with Import; Test each function (Technician) with its report.
library;

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import 'projector_controller.dart';

/// The Projector panel's strip: searching, the calm line with Undo, the list, not found with the fixes.
class ProjectorFindStrip extends StatelessWidget {
  const ProjectorFindStrip({super.key});

  @override
  Widget build(BuildContext context) {
    final f = AppScope.of(context).projector.finding;
    if (f == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: f,
      builder: (context, _) {
        final scope = AppScope.of(context);
        final s = scope.strings.pf;
        final k = Skin.of(context);
        final st = f.state;
        final children = <Widget>[];
        final note = f.screenNote;
        if (note != null) {
          children.add(Row(key: const Key('projector-screen-note'), children: [
            Expanded(child: Text(scope.strings.msg(note), style: k.text(k.t.body, k.c.textPrimary))),
            TextButton(onPressed: f.dismissScreenNote, child: Text(s.gotIt)),
          ]));
        }
        if (st.told != null) {
          children.add(Container(
            key: const Key('projector-told'),
            padding: EdgeInsets.symmetric(horizontal: k.s.m, vertical: k.s.s),
            decoration: BoxDecoration(border: Border.all(color: k.c.accentBorder), borderRadius: BorderRadius.circular(k.r.m)),
            child: Row(children: [
              Expanded(child: Text(scope.strings.msg(st.told!), style: k.text(k.t.body, k.c.textPrimary))),
              SizedBox(width: k.s.s),
              Tooltip(
                message: s.undoTip,
                child: SkinButton(key: const Key('projector-undo'), label: s.undo, icon: Icons.undo_rounded, kind: ButtonKind.secondary, onPressed: f.undo),
              ),
              SizedBox(width: k.s.xs),
              TextButton(key: const Key('projector-told-ok'), onPressed: f.dismissTold, child: Text(s.gotIt)),
            ]),
          ));
        }
        if (st.ask.isNotEmpty) {
          children.add(Container(
            key: const Key('projector-find-card'),
            padding: EdgeInsets.all(k.s.m),
            decoration: BoxDecoration(border: Border.all(color: k.c.warning), borderRadius: BorderRadius.circular(k.r.m)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.askTitle(st.ask.length), style: k.text(k.t.bodyLarge, k.c.textPrimary)),
              Text(s.askBody, style: k.text(k.t.bodySmall, k.c.textSecondary)),
              if (st.byScreen) Text(s.askByScreen, style: k.text(k.t.bodySmall, k.c.textSecondary)),
              SizedBox(height: k.s.s),
              for (final p in st.ask)
                Padding(
                  padding: EdgeInsets.only(bottom: k.s.s),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text([p.label, if (p.name.isNotEmpty) p.name].join(' - '), style: k.text(k.t.body, k.c.textPrimary)),
                        Text(
                            [p.address, if (p.serial.isNotEmpty) s.serial(p.serial), if (p.needsPassword) s.needsPassword].join('  ·  '),
                            style: k.text(k.t.bodySmall, k.c.textSecondary)),
                      ]),
                    ),
                    Tooltip(
                      message: s.identifyTip,
                      child: SkinButton(
                        key: Key('projector-identify-${p.address}'),
                        label: st.blinking == p.address ? s.identifying : s.identify,
                        icon: Icons.flare_rounded,
                        kind: ButtonKind.secondary,
                        onPressed: st.blinking != null ? null : () => f.identify(p),
                      ),
                    ),
                    SizedBox(width: k.s.s),
                    SkinButton(key: Key('projector-use-${p.address}'), label: s.use, onPressed: () => f.use(p)),
                  ]),
                ),
              if (st.blinkProblem != null)
                Text(scope.strings.msg(st.blinkProblem!), key: const Key('projector-blink-problem'), style: k.text(k.t.bodySmall, k.c.warning)),
              TextButton(key: const Key('projector-not-now'), onPressed: f.dismiss, child: Text(s.notNow)),
            ]),
          ));
        } else if (st.searching) {
          children.add(Row(key: const Key('projector-searching'), children: [
            const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
            SizedBox(width: k.s.s),
            Flexible(child: Text(s.searching, style: k.text(k.t.bodySmall, k.c.textSecondary))),
          ]));
        } else if (st.notFound) {
          children.add(_NotFound(f: f));
        }
        if (children.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: EdgeInsets.only(bottom: k.s.s),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final c in children) Padding(padding: EdgeInsets.only(bottom: k.s.xs), child: c),
          ]),
        );
      },
    );
  }
}

class _NotFound extends StatelessWidget {
  const _NotFound({required this.f});
  final ProjectorFinding f;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings.pf;
    final k = Skin.of(context);
    final fixes = f.fixes;
    return Column(key: const Key('projector-not-found'), crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text(s.notFound, style: k.text(k.t.bodySmall, k.c.warning))),
        SizedBox(width: k.s.s),
        Tooltip(
          message: s.findNowTip,
          child: SkinButton(key: const Key('projector-find-now'), label: s.findNow, icon: Icons.search_rounded, onPressed: f.findNow),
        ),
      ]),
      if (fixes.isNotEmpty) ...[
        Text(s.fixHead, style: k.text(k.t.bodySmall, k.c.textSecondary)),
        for (final m in fixes) Text('•  ${scope.strings.msg(m)}', style: k.text(k.t.bodySmall, k.c.textSecondary)),
      ],
    ]);
  }
}

/// Settings > Picture and projector: the projector in use and how it was found, Find now.
class ProjectorFoundLine extends StatelessWidget {
  const ProjectorFoundLine({super.key});

  @override
  Widget build(BuildContext context) {
    final f = AppScope.of(context).projector.finding;
    if (f == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: f,
      builder: (context, _) {
        final s = AppScope.of(context).strings.pf;
        final k = Skin.of(context);
        final st = f.state;
        final cur = st.current;
        final line = !f.active
            ? s.notActive
            : st.searching
                ? s.searching
                : cur != null
                    ? s.foundLine(cur)
                    : st.notFound
                        ? s.notFound
                        : '';
        return Row(children: [
          Expanded(child: Text(line, key: const Key('projector-found-line'), style: k.text(k.t.bodySmall, k.c.textSecondary))),
          Tooltip(
            message: s.findNowTip,
            child: SkinButton(
                key: const Key('settings-projector-find-now'),
                label: s.findNow,
                icon: Icons.search_rounded,
                onPressed: st.searching || !f.active ? null : f.findNow),
          ),
        ]);
      },
    );
  }
}

/// Settings > Picture and projector: the display by its name and number; choosing one records both ([onChosen]).
class ProjectorScreenChoice extends StatefulWidget {
  const ProjectorScreenChoice({super.key, required this.number, required this.identity, required this.onChosen, this.enabled = true});

  final int? number;
  final ScreenIdentity? identity;
  final void Function(int index, ScreenIdentity? id) onChosen;
  final bool enabled;

  @override
  State<ProjectorScreenChoice> createState() => _ProjectorScreenChoiceState();
}

class _ProjectorScreenChoiceState extends State<ProjectorScreenChoice> {
  List<DisplayInfo>? _displays;
  var _reading = false;

  Future<void> _read() async {
    final f = AppScope.of(context).projector.finding;
    if (f == null || _reading) return;
    setState(() => _reading = true);
    List<DisplayInfo> ds;
    try {
      ds = await f.displays();
    } on Object {
      ds = const [];
    }
    if (mounted) {
      setState(() {
        _displays = ds;
        _reading = false;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _read();
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).strings.pf;
    final k = Skin.of(context);
    final ds = _displays ?? const <DisplayInfo>[];
    final choice = chooseScreen(number: widget.number, identity: widget.identity, displays: ds);
    final value = ds.any((d) => d.index == choice.index) ? choice.index : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DropdownButtonFormField<int>(
        key: const Key('settings-projector-screen-choice'),
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(labelText: s.screenLabel, helperText: s.screenHint, helperMaxLines: 2),
        hint: Text(s.screenNone),
        items: [for (final d in ds) DropdownMenuItem(value: d.index, child: Text(s.screenItem(d), overflow: TextOverflow.ellipsis))],
        onChanged: !widget.enabled
            ? null
            : (i) {
                if (i == null) return;
                final d = ds.firstWhere((x) => x.index == i);
                widget.onChosen(i, d.identity == null || d.identity!.isEmpty ? null : d.identity);
              },
      ),
      if (widget.identity != null)
        Padding(
          padding: EdgeInsets.only(top: k.s.xs),
          child: Text(s.screenRecorded(widget.identity!, widget.number),
              key: const Key('settings-projector-screen-id'), style: k.text(k.t.bodySmall, k.c.textSecondary)),
        ),
    ]);
  }
}

/// Settings > Picture and projector: the profiles (shipped, imported), the one in use, the files left out, Import.
class ProjectorProfilesSection extends StatefulWidget {
  const ProjectorProfilesSection({super.key});

  @override
  State<ProjectorProfilesSection> createState() => _ProjectorProfilesSectionState();
}

class _ProjectorProfilesSectionState extends State<ProjectorProfilesSection> {
  ProfileFileResult? _last;

  @override
  Widget build(BuildContext context) {
    final f = AppScope.of(context).projector.finding;
    if (f == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: f,
      builder: (context, _) {
        final scope = AppScope.of(context);
        final s = scope.strings.pf;
        final k = Skin.of(context);
        final all = f.profiles;
        final user = all.where((p) => p.user).length;
        final last = _last;
        TextStyle small([Color? c]) => k.text(k.t.bodySmall, c ?? k.c.textSecondary);
        return Column(key: const Key('settings-projector-profiles'), crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s.profileInUse(f.profile), key: const Key('projector-profile-in-use'), style: k.text(k.t.body, k.c.textPrimary)),
          Text(s.profilesCount(all.length - user, user), style: small()),
          SizedBox(height: k.s.s),
          Tooltip(
            message: s.importTip,
            child: SkinButton(
              key: const Key('settings-projector-import'),
              label: s.importButton,
              icon: Icons.file_open_rounded,
              kind: ButtonKind.secondary,
              onPressed: () async {
                final r = await f.importPack();
                if (r != null && mounted) setState(() => _last = r);
              },
            ),
          ),
          if (last != null) ...[
            SizedBox(height: k.s.xs),
            Text(last.profiles.isEmpty ? s.importedNothing : s.imported([for (final p in last.profiles) p.id]),
                key: const Key('projector-import-result'), style: small(last.profiles.isEmpty ? k.c.warning : null)),
          ],
          if (f.problems.isNotEmpty) ...[
            SizedBox(height: k.s.s),
            Text(s.problemsHead, style: small(k.c.warning)),
            for (final p in f.problems) Text('•  ${s.problemLine(p, scope.strings.msg(p.msg))}', style: small(k.c.warning)),
          ],
        ]);
      },
    );
  }
}

/// The Projector panel (Technician): Test each function, its results and the report.
class ProjectorTestSection extends StatefulWidget {
  const ProjectorTestSection({super.key});

  @override
  State<ProjectorTestSection> createState() => _ProjectorTestSectionState();
}

class _ProjectorTestSectionState extends State<ProjectorTestSection> {
  var _power = false;
  var _lens = false;

  @override
  Widget build(BuildContext context) {
    final f = AppScope.of(context).projector.finding;
    if (f == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: f,
      builder: (context, _) {
        final scope = AppScope.of(context);
        final s = scope.strings.pf;
        final k = Skin.of(context);
        final t = f.test;
        TextStyle small([Color? c]) => k.text(k.t.bodySmall, c ?? k.c.textSecondary);
        final ok = t.results.where((r) => r.ok).length;
        return Column(key: const Key('projector-test'), crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s.profileInUse(f.profile), style: small()),
          Text(s.testHint, style: small()),
          Wrap(spacing: k.s.m, crossAxisAlignment: WrapCrossAlignment.center, children: [
            SkinButton(
              key: const Key('projector-test-run'),
              label: t.running ? s.testRunning : s.testButton,
              icon: Icons.checklist_rounded,
              onPressed: t.running ? null : () => f.runTest(includePower: _power, includeLens: _lens),
            ),
            Row(mainAxisSize: MainAxisSize.min, children: [
              Checkbox(key: const Key('projector-test-power'), value: _power, onChanged: t.running ? null : (v) => setState(() => _power = v ?? false)),
              Text(s.includePower, style: small()),
            ]),
            Row(mainAxisSize: MainAxisSize.min, children: [
              Checkbox(key: const Key('projector-test-lens'), value: _lens, onChanged: t.running ? null : (v) => setState(() => _lens = v ?? false)),
              Text(s.includeLens, style: small()),
            ]),
          ]),
          if (t.problem != null) Text(scope.strings.msg(t.problem!), style: small(k.c.warning)),
          if (t.results.isNotEmpty) ...[
            SizedBox(height: k.s.xs),
            Text(s.testSummary(ok, t.results.length), key: const Key('projector-test-summary'), style: k.text(k.t.body, k.c.textPrimary)),
            for (final r in t.results)
              Padding(
                padding: EdgeInsets.only(top: k.s.xxs),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 170, child: Text(s.function(r.function), style: small(k.c.textPrimary))),
                  SizedBox(
                      width: 130,
                      child: Text(s.outcome(r.outcome),
                          style: small(switch (r.outcome) {
                            FunctionOutcome.ok => k.c.success,
                            FunctionOutcome.error || FunctionOutcome.unexpected || FunctionOutcome.failed => k.c.warning,
                            _ => k.c.textSecondary,
                          }))),
                  SizedBox(width: 70, child: Text(r.outcome == FunctionOutcome.skipped || r.outcome == FunctionOutcome.unsupported ? '' : '${r.ms} ms', style: small())),
                  Expanded(
                    child: Text(
                      [
                        if (r.answer != null) '"${r.answer!.trim()}"${r.word == null ? '' : ' = ${r.word}'}',
                        if (r.problem != null && r.outcome != FunctionOutcome.ok) scope.strings.msg(r.problem!),
                        if (!r.confirmed) s.notChecked,
                      ].join('  ·  '),
                      style: small(),
                    ),
                  ),
                ]),
              ),
          ],
          if (t.reportPath != null) Text(s.reportSaved(t.reportPath!), key: const Key('projector-test-report'), style: small()),
        ]);
      },
    );
  }
}
