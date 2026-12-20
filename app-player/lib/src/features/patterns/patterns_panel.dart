// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Setup patterns panel (0.18.0, P11g; the design notes of the player "Version 0.18.0 (P11g)"): test
/// patterns on the projector for the projectionist, made at the projector's real resolution, and the
/// sound check through the hub's card: a voice, pink noise and a 1 kHz tone per channel of the show's
/// card or a walk through them all, and the sync test. Two tabs (PATTERNS, SOUND CHECK) under one
/// line that says what the projector shows and takes it down (Take down, Esc). Nothing goes on the
/// projector while a film is loaded, an intermission runs, in show mode or in the Show layout: the
/// buttons are greyed and the line says why.
library;

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import '../../ui/chips.dart';
import '../../ui/panel_tabs.dart';
import '../../workspace/layout.dart';
import 'patterns_controller.dart';

/// The panel's header: what is on the projector, in amber.
class PatternsTrailing extends StatelessWidget {
  const PatternsTrailing({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: scope.playback,
      builder: (context, _) {
        final t = scope.playback.state.test;
        if (t == null) return const SizedBox.shrink();
        return StatusChip(scope.strings.onTheProjector.toUpperCase(), tone: Tone.warning, textKey: const Key('patterns-on'), tooltip: scope.strings.us.patternsChipTip);
      },
    );
  }
}

class PatternsPanel extends StatefulWidget {
  const PatternsPanel({super.key});

  @override
  State<PatternsPanel> createState() => _PatternsPanelState();
}

class _PatternsPanelState extends State<PatternsPanel> {
  bool _read = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The projector's mode, read when the panel opens.
    if (!_read) {
      _read = true;
      final c = AppScope.of(context).patterns;
      WidgetsBinding.instance.addPostFrameCallback((_) => c.readMode());
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const _StatusLines(),
      Expanded(
        child: PanelTabsBody(
          panel: PanelId.patterns,
          labels: [s.tabName(PanelId.patterns, PanelTabs.patterns), s.tabName(PanelId.patterns, PanelTabs.sound)],
          bodies: [() => const _PatternsTab(), () => const _SoundTab()],
        ),
      ),
    ]);
  }
}

/// The projector's mode, what it shows now (or why nothing can go on it) and Take down.
class _StatusLines extends StatelessWidget {
  const _StatusLines();

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final c = scope.patterns;
    return ListenableBuilder(
      listenable: Listenable.merge([c, scope.playback, scope.workspace]),
      builder: (context, _) {
        final st = scope.playback.state;
        final t = st.test;
        final no = c.refusal();
        final notice = c.notice;
        final line2 = t != null
            ? s.testOnProjector(t)
            : (notice != null ? s.msg(notice) : (no != null ? s.msg(no) : s.patternsTabHint));
        final warn = t != null || notice != null || no != null;
        return Container(
          padding: EdgeInsets.fromLTRB(k.s.l, k.s.s, k.s.l, k.s.s),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: k.c.border))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(s.projectorModeLine(c.mode),
                key: const Key('patterns-mode'), maxLines: 2, overflow: TextOverflow.ellipsis, style: k.text(k.t.label, k.c.textSecondary)),
            SizedBox(height: k.s.xs),
            Row(children: [
            Expanded(
              child: Tooltip(
                message: line2,
                waitDuration: const Duration(milliseconds: 600),
                child: Text(c.busy ? s.makingPattern : line2,
                    key: const Key('patterns-status'),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: k.text(k.t.bodySmall, warn ? k.c.warning : k.c.textSecondary)),
              ),
            ),
            SizedBox(width: k.s.s),
            SkinButton(
              key: const Key('patterns-take-down'),
              label: s.takeDown,
              icon: Icons.close_rounded,
              keyHint: 'Esc',
              tooltip: s.keyTooltip(s.takeDownTip, 'Esc'),
              kind: ButtonKind.secondary,
              onPressed: t == null || c.busy ? null : c.takeDown,
            ),
            ]),
          ]),
        );
      },
    );
  }
}

class _PatternsTab extends StatelessWidget {
  const _PatternsTab();

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final c = scope.patterns;
    return ListenableBuilder(
      listenable: Listenable.merge([c, scope.playback, scope.workspace]),
      builder: (context, _) {
        final on = scope.playback.state.test?.pattern;
        final can = c.refusal() == null && !c.busy;
        return SingleChildScrollView(
          padding: EdgeInsets.all(k.s.m),
          child: Wrap(spacing: k.s.s, runSpacing: k.s.s, children: [
            for (final p in PatternId.values)
              SkinButton(
                key: Key('pattern-${p.json}'),
                label: s.patternName(p),
                kind: ButtonKind.toggle,
                selected: on == p,
                tooltip: s.patternHint(p),
                semanticLabel: [s.patternName(p), if (on == p) s.onTheProjector, s.patternHint(p)].join('. '),
                // A click on the pattern on the projector takes it down (the sound under it stays).
                onPressed: !can ? null : () => on == p ? _takePatternDown(c, scope.playback.state.test!) : c.showPattern(p),
              ),
          ]),
        );
      },
    );
  }

  static Future<void> _takePatternDown(PatternsController c, TestSignal t) => t.hasSound && !t.sync ? c.stopSound() : c.takeDown();
}

class _SoundTab extends StatelessWidget {
  const _SoundTab();

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final c = scope.patterns;
    return ListenableBuilder(
      listenable: Listenable.merge([c, scope.playback, scope.workspace, scope.kit]),
      builder: (context, _) {
        final t = scope.playback.state.test;
        final can = c.refusal() == null && !c.busy;
        final channels = c.channels;
        Widget kindButton(SoundKind kind, ChannelName? ch) {
          final choice = SoundChoice(kind, channel: ch?.index);
          final on = t?.sound == choice;
          return SizedBox(
            width: _soundColumn,
            child: SkinButton(
              key: Key('sound-${choice.id}'),
              label: '',
              icon: _soundIcon(kind),
              kind: ButtonKind.toggle,
              selected: on,
              minWidth: _soundColumn,
              padding: 0,
              tooltip: s.soundButtonHint(kind, ch),
              semanticLabel: [s.soundButtonHint(kind, ch), if (on) s.onTheProjector].join('. '),
              onPressed: !can ? null : () => on ? c.stopSound() : c.playSound(choice),
            ),
          );
        }

        // A channel's row: its number, its broadcast and, under it, the language; the walk's row its words.
        Widget row(String label, ChannelName? ch, {String? hint}) {
          final detail = ch == null ? null : s.channelDetail(ch);
          return Padding(
              padding: EdgeInsets.only(bottom: k.s.xs),
              child: Row(children: [
                if (ch != null)
                  SizedBox(
                      width: 22,
                      child: Text('${ch.usb}', key: Key('sound-usb-${ch.usb}'), style: k.text(k.t.body, k.c.textSecondary))),
                Expanded(
                  child: Tooltip(
                    message: hint ?? label,
                    waitDuration: const Duration(milliseconds: 600),
                    child: Semantics(
                      label: hint ?? label,
                      excludeSemantics: true,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text(ch == null ? label : s.channelName(ch),
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: k.text(k.t.bodySmall, k.c.textPrimary)),
                        if (detail != null)
                          Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: k.text(k.t.caption, k.c.textSecondary)),
                      ]),
                    ),
                  ),
                ),
                SizedBox(width: k.s.s),
                for (final kind in SoundKind.perChannel) ...[SizedBox(width: k.s.xs), kindButton(kind, ch)],
              ]),
            );
        }

        // 0.45.0: the show plays to the hall output (no Inclusia): its speakers, no idents
        final hall = channels.isNotEmpty && channels.first.detail == 'Hall output';
        // (a Column, not a lazy list: a few rows, all of them read by Narrator)
        return SingleChildScrollView(
            padding: EdgeInsets.all(k.s.m),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (!c.soundToCard)
            Padding(
              padding: EdgeInsets.only(bottom: k.s.s),
              child: Text(s.soundNoCard, key: const Key('sound-no-card'), style: k.text(k.t.bodySmall, k.c.warning)),
            )
          // 0.45.0 (P12n): the hall output's own speakers
          else if (hall)
            Padding(
              padding: EdgeInsets.only(bottom: k.s.s),
              child: Text(s.soundHallNote, key: const Key('sound-hall-note'), style: k.text(k.t.bodySmall, k.c.textSecondary)),
            ),
          // The columns' names over the icon buttons.
          Padding(
            padding: EdgeInsets.only(bottom: k.s.xxs),
            child: Row(children: [
              Expanded(child: Text(hall ? s.hallSpeakerColumn : s.usbColumn, style: k.text(k.t.caption, k.c.textSecondary))),
              for (final kind in SoundKind.perChannel) ...[
                SizedBox(width: k.s.xs),
                SizedBox(
                    width: _soundColumn,
                    child: Text(s.soundKindButton(kind),
                        textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.clip, style: k.text(k.t.caption, k.c.textSecondary))),
              ],
            ]),
          ),
          for (final ch in channels) row(s.channelLabel(ch), ch),
          row(s.walkLabel, null, hint: s.walkHint),
          SizedBox(height: k.s.s),
          Wrap(spacing: k.s.s, runSpacing: k.s.s, children: [
            // 0.21.0: every broadcast at once says what it is, in its own language.
            Builder(builder: (context) {
              const idents = SoundChoice(SoundKind.ident);
              final on = t?.sound == idents;
              return SkinButton(
                key: const Key('sound-idents'),
                label: s.vo.identsButton,
                icon: Icons.translate_rounded,
                kind: ButtonKind.toggle,
                selected: on,
                tooltip: s.vo.identsHint,
                semanticLabel: [s.vo.identsButton, if (on) s.onTheProjector, s.vo.identsHint].join('. '),
                onPressed: !can || hall ? null : () => on ? c.stopSound() : c.playSound(idents),
              );
            }),
            SkinButton(
              key: const Key('sound-sync'),
              label: s.syncTest,
              icon: Icons.flash_on_rounded,
              kind: ButtonKind.toggle,
              selected: t?.sync ?? false,
              tooltip: s.syncTestHint,
              semanticLabel: [s.syncTest, if (t?.sync ?? false) s.onTheProjector, s.syncTestHint].join('. '),
              onPressed: !can ? null : () => (t?.sync ?? false) ? c.takeDown() : c.syncTest(),
            ),
            SkinButton(
              key: const Key('sound-stop'),
              label: s.stopSound,
              icon: Icons.volume_off_rounded,
              kind: ButtonKind.secondary,
              onPressed: t == null || !t.hasSound || c.busy ? null : (t.sync ? c.takeDown : c.stopSound),
            ),
          ]),
          SizedBox(height: k.s.s),
          Text(s.soundLevels, key: const Key('sound-levels'), style: k.text(k.t.caption, k.c.textSecondary)),
          SizedBox(height: k.s.xxs),
          Text(s.vo.voiceNote(c.voiceLanguages), key: const Key('sound-voice-note'), style: k.text(k.t.caption, k.c.textSecondary)),
        ]));
      },
    );
  }
}

/// The width of a sound button's column (an icon; its name above the column).
const _soundColumn = 52.0;

IconData _soundIcon(SoundKind k) => switch (k) {
      SoundKind.voice => Icons.record_voice_over_rounded,
      SoundKind.noise => Icons.graphic_eq_rounded,
      SoundKind.tone => Icons.music_note_rounded,
      SoundKind.ident => Icons.translate_rounded,
    };
