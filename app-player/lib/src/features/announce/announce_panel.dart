// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Announcements panel (0.21.0, P11j; the design notes of the player "Version 0.21.0 (P11j)"): the
/// festival's recorded voice lines, grouped (Before the show, Intermission, End, Technical, Tests),
/// each with Play and Stop; two sequences (Welcome, Goodbye). Every broadcast hears a line at the same
/// time in its own language (Greek on the Greek broadcasts, English on the others); the kit's speaker
/// (the hall) hears the choice made here; the captions show both on the projector; the Radio / Music
/// panel's music ducks under it; never over a film (the line at the top says why).
library;

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../l10n/strings.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import '../../ui/chips.dart';

/// The panel's header: ANNOUNCING while one plays.
class AnnouncementsTrailing extends StatelessWidget {
  const AnnouncementsTrailing({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: scope.playback,
      builder: (context, _) {
        final a = scope.playback.state.announcement;
        if (a == null) return const SizedBox.shrink();
        return StatusChip(scope.strings.vo.headerOn, tone: Tone.accent, textKey: const Key('announce-on'), tooltip: scope.strings.us.announceChipTip);
      },
    );
  }
}

/// The operator's language as the voice's.
VoiceLang screenLang(AppStrings s) => s.code == 'el' ? VoiceLang.el : VoiceLang.en;

/// How the panel names what plays: a sequence's name, else its first line's words.
String announcementName(AppStrings s, Announcement a, VoiceLibrary voice) {
  final seq = a.id.startsWith('seq:') ? voiceSequence(a.id.substring(4)) : null;
  if (seq != null) return s.vo.sequenceName(seq.id, seq.lines.length);
  return a.lines.isEmpty ? a.id : voice.text(a.lines.first, screenLang(s));
}

class AnnouncementsPanel extends StatelessWidget {
  const AnnouncementsPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final k = Skin.of(context);
    final c = scope.announcements;
    return ListenableBuilder(
      listenable: Listenable.merge([c, scope.playback]),
      builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const _NowBlock(),
        Expanded(
          // (a Column, not a lazy list: some forty lines, all of them read by Narrator)
          child: SingleChildScrollView(
            key: const Key('announce-list'),
            padding: EdgeInsets.fromLTRB(k.s.m, k.s.s, k.s.m, k.s.m),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final g in VoiceGroup.panel) _Group(group: g),
              // The kit speaker's choice and the automatic ones: set once, so after the lines.
              const _HallBlock(),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// What plays (with Stop and its caption), or that nothing plays; why the last request was refused;
/// the notes (a language missing, a silent run).
class _NowBlock extends StatelessWidget {
  const _NowBlock();

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(listenable: Listenable.merge([scope.announcements, scope.playback]), builder: (context, _) => _build(context, scope));
  }

  Widget _build(BuildContext context, AppScope scope) {
    final s = scope.strings;
    final k = Skin.of(context);
    final c = scope.announcements;
    final st = scope.playback.state;
    final v = st.announcement;
    final voice = c.voice;
    final no = c.refusal();
    final notice = c.notice;
    Widget line(String text, Key key, Color color, {int lines = 1, TextStyle? style, String? tip}) => Padding(
          padding: EdgeInsets.only(top: k.s.xxs),
          child: Tooltip(
            message: tip ?? text,
            waitDuration: const Duration(milliseconds: 600),
            child: Text(text, key: key, maxLines: lines, overflow: TextOverflow.ellipsis, style: style ?? k.text(k.t.caption, color)),
          ),
        );
    // The line that plays (or, between two lines, the one heard last).
    CaptionCue? lastHeard(AnnouncementView a) => a.announcement.captions.where((x) => x.lineId == a.lineNow).firstOrNull;
    final caption = v == null ? null : (v.caption ?? lastHeard(v));
    return Container(
      padding: EdgeInsets.fromLTRB(k.s.l, k.s.s, k.s.l, k.s.s),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: k.c.border))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (v != null)
          Row(children: [
            Icon(Icons.campaign_rounded, size: 16, color: k.c.accent),
            SizedBox(width: k.s.xs),
            Expanded(
              child: Tooltip(
                message: s.vo.playing(v, announcementName(s, v.announcement, voice)),
                waitDuration: const Duration(milliseconds: 600),
                child: Text(s.vo.playing(v, announcementName(s, v.announcement, voice)),
                    key: const Key('announce-playing'), maxLines: 1, overflow: TextOverflow.ellipsis, style: k.text(k.t.bodySmall, k.c.textPrimary)),
              ),
            ),
            SizedBox(width: k.s.s),
            SkinButton(
              key: const Key('announce-stop'),
              label: s.vo.stop,
              icon: Icons.stop_rounded,
              tooltip: s.vo.stopTip,
              semanticLabel: '${s.vo.stop}: ${announcementName(s, v.announcement, voice)}',
              kind: ButtonKind.secondary,
              onPressed: c.busy ? null : c.stop,
            ),
          ])
        else
          Text(s.vo.nothing, key: const Key('announce-nothing'), maxLines: 2, overflow: TextOverflow.ellipsis, style: k.text(k.t.bodySmall, k.c.textSecondary)),
        if (caption != null) ...[
          line(caption.el, const Key('announce-caption-el'), k.c.textPrimary, style: k.text(k.t.bodySmall, k.c.textPrimary)),
          line(caption.en, const Key('announce-caption-en'), k.c.textSecondary),
        ],
        if (notice != null)
          line(s.msg(notice), const Key('announce-notice'), k.c.warning, lines: 2)
        else if (v == null && no != null)
          line(s.msg(no), const Key('announce-refusal'), k.c.warning, lines: 2),
        if (voice.lines.isEmpty)
          line(s.vo.noVoice, const Key('announce-no-voice'), k.c.danger, lines: 2)
        else if (!voice.complete(VoiceLang.en))
          line(s.vo.enMissingShort, const Key('announce-en-missing'), k.c.warning, tip: s.vo.enMissing)
        else if (!voice.complete(VoiceLang.el))
          line(s.vo.elMissing, const Key('announce-el-missing'), k.c.warning),
        if (!c.soundToCard) line(s.vo.noCard, const Key('announce-no-card'), k.c.warning, lines: 2),
      ]),
    );
  }
}

/// The kit speaker's choice, which channel it plays, how the broadcasts hear it, the automatic ones.
class _HallBlock extends StatelessWidget {
  const _HallBlock();

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final c = scope.announcements;
    return ListenableBuilder(
      listenable: Listenable.merge([c, scope.kit]),
      builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(height: k.s.l),
        CapsText(s.vo.hallHeading, textKey: const Key('announce-hall-heading'), header: true),
        SizedBox(height: k.s.xs),
        Wrap(spacing: k.s.xs, runSpacing: k.s.xs, children: [
          for (final h in HallVoice.values)
            SkinButton(
              key: Key('announce-hall-${h.json}'),
              label: s.vo.hallChoice(h),
              kind: ButtonKind.toggle,
              selected: c.hall == h,
              tooltip: s.vo.hallChoiceTip(h),
              semanticLabel: '${s.vo.hallHeading}: ${s.vo.hallChoice(h)}. ${s.vo.hallChoiceTip(h)}',
              onPressed: () => c.setHall(h),
            ),
        ]),
        SizedBox(height: k.s.xxs),
        Text(s.vo.hallLine(c.hallChannels, c.channels), key: const Key('announce-hall-line'), style: k.text(k.t.caption, k.c.textSecondary)),
        SizedBox(height: k.s.xxs),
        Text(s.vo.routingLine, style: k.text(k.t.caption, k.c.textSecondary)),
        SizedBox(height: k.s.xxs),
        Text(s.vo.autoLine(c.auto), key: const Key('announce-auto'), style: k.text(k.t.caption, c.auto.any ? k.c.accent : k.c.textSecondary)),
      ]),
    );
  }
}

/// A group: its heading, its sequence (if any), its lines.
class _Group extends StatelessWidget {
  const _Group({required this.group});

  final VoiceGroup group;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final c = scope.announcements;
    return Padding(
      padding: EdgeInsets.only(top: k.s.m),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        CapsText(s.vo.groupName(group), textKey: Key('announce-group-${group.json}'), header: true),
        for (final q in voiceSequences)
          if (q.group == group) _Row(id: 'seq:${q.id}', lines: q.lines, sequence: q),
        for (final d in c.linesOf(group)) _Row(id: d.id, lines: [d.id]),
      ]),
    );
  }
}

/// One line (or a sequence): Play / Stop, its words in the screen's language, its length.
class _Row extends StatelessWidget {
  const _Row({required this.id, required this.lines, this.sequence});

  final String id;
  final List<String> lines;
  final VoiceSequence? sequence;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final c = scope.announcements;
    final voice = c.voice;
    final lang = screenLang(s);
    final v = scope.playback.state.announcement;
    final playing = v != null && v.announcement.id == id;
    final hasClip = lines.every((l) => voice.has(l, VoiceLang.el) || voice.has(l, VoiceLang.en));
    final can = c.refusal() == null && !c.busy && hasClip;
    final text = sequence != null ? s.vo.sequenceName(sequence!.id, lines.length) : voice.text(id, lang);
    final secs = lines.fold<double>(0, (a, l) {
      final line = voice.line(l);
      final clip = line?.clips[lang] ?? line?.clips[lang.other];
      return a + (clip?.seconds ?? 0);
    });
    final hint = sequence != null ? s.vo.sequenceHint(text) : s.vo.lineHint(voice.text(id, VoiceLang.el), voice.text(id, VoiceLang.en));
    return Padding(
      padding: EdgeInsets.only(top: k.s.xs),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(k.r.s),
          border: Border.all(color: playing ? k.c.accent : k.c.border),
          color: playing ? k.c.selection.withValues(alpha: 0.35) : null,
        ),
        padding: EdgeInsets.fromLTRB(k.s.xs, k.s.xxs, k.s.s, k.s.xxs),
        child: Row(children: [
          SkinButton(
            key: Key('announce-play-$id'),
            label: '',
            icon: playing ? Icons.stop_rounded : (sequence != null ? Icons.playlist_play_rounded : Icons.play_arrow_rounded),
            kind: ButtonKind.toggle,
            selected: playing,
            minWidth: 32,
            padding: 0,
            tooltip: playing ? s.vo.stopTip : hint,
            semanticLabel: playing ? s.vo.stopLabel(text) : '${s.vo.playLabel(text)}. ${s.vo.seconds(secs)}. $hint',
            onPressed: playing ? (c.busy ? null : c.stop) : (can ? () => c.play(id, lines) : null),
          ),
          SizedBox(width: k.s.s),
          Expanded(
            child: ExcludeSemantics(
              child: Tooltip(
                message: hint,
                waitDuration: const Duration(milliseconds: 800),
                child: Text(text,
                    key: Key('announce-text-$id'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: k.text(k.t.bodySmall, hasClip ? k.c.textPrimary : k.c.textSecondary)
                        .copyWith(fontWeight: sequence != null ? FontWeight.w600 : null)),
              ),
            ),
          ),
          SizedBox(width: k.s.s),
          ExcludeSemantics(child: Text(s.vo.seconds(secs), style: k.text(k.t.caption, k.c.textSecondary))),
        ]),
      ),
    );
  }
}
