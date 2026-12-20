// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.47.0 (P13, our Inclusia panel redesign of 2026-10-26, spec items 1-8, 10, 13, 14c, 14d): the Inclusia
/// panel. From the top:
/// - the verdict line: "Ready for the doors" / "All good: N languages playing, M phones listening", or how many
///   are left with the first in plain words and What to do (the pre-show checks and Inclusia's problems: one
///   answer, readiness.dart); a symbol, a word and a colour;
/// - the status lines: headphones (Auracast), phones (Wi-Fi), the speaker and the line out, the film sound (the USB
///   card), and 0.52.0 the caption sessions on air; plain words at the Operator level, codes and numbers at the
///   Technician level; a tooltip on each, a click for the whole line;
/// - the alarms line: "N alarms" in the warning colour (a problem shows once it lasted 3 s; a "recovered at HH:MM"
///   note stays), the list with what to do on click;
/// - 0.52.0 (P18, our card of 2026-11-01): one row per version, as the hub's new screen: its state symbol,
///   (Technician: USB n or the pair USB n+n+1), the name, its role tag, (Technician: the language code), Stereo or Mono,
///   the level (two bars, left and right, for stereo), and the route chips: headphones (Auracast A1..B4), a phone with
///   the phones on it, the speaker, the line out; CLIP and "silent N s" in place; a click opens the version's details;
///   the channels no version uses in one line (Technician);
/// - the controls (show mode; Stop broadcasts and Change T at the Technician level only).
/// With the room for it (1920 x 1080, or fewer versions) a row has two lines of 32..38 px, the meter across the whole
/// panel under the name and chips; else one line of 26 down to 20 px (1366 x 768); below that the status lines shrink
/// to one line of icons and numbers, and only then do the rows scroll (the lines above stay).
/// The verdict and the alarms are the words the hub's screen copies: inclusia_words_test.dart lists them.
/// Reads only the status the player already gets: no request of its own.
library;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../l10n/help_strings.dart' show HelpTopic;
import '../../l10n/usability_strings.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import '../../ui/chips.dart';
import '../checks/readiness.dart';
import '../help/help_layer.dart' show HelpTarget;
import '../safety/confirm.dart';
import 'follow_dialog.dart';
import 'inclusia_card.dart';
import 'kit_find.dart';
import 'kit_controls.dart';
import 'usb_meters.dart' show SegmentPainter, UsbMeters;

/// Row heights (spec item 7), and 0.52.0's rows of two lines.
const inclusiaRowMax = 26.0, inclusiaRowMin = 20.0, inclusiaTwoLineMin = 32.0, inclusiaTwoLineMax = 38.0;
const _lineH = 26.0, _scaleH = 14.0, _controlsH = 40.0, _wrapH = 16.0, _notUsedH = 18.0, _usbW = 48.0, _usbPairW = 68.0;

/// The right part of a row of one line (the route chips, CLIP, silent N s): one width for every row, so the meters
/// line up and the scale fits under them.
double _chipsW(bool tech) => tech ? 104 : 100;

/// The room after a meter for its arrived tick (always kept, so the scale stays under the bars with or without the tap).
const _tickW = 7.0;

/// A row of one line keeps the word Stereo or Mono from this width of the panel.
const _wordRowW = 420.0;

/// The name keeps at least this much when its role word and language code take the rest of its column.
const _nameMinW = 40.0;

/// A text's one-line width in [style].
double _textW(BuildContext context, String text, TextStyle style) {
  final p = TextPainter(text: TextSpan(text: text, style: style), maxLines: 1, textDirection: Directionality.of(context), textScaler: MediaQuery.textScalerOf(context))
    ..layout();
  final w = p.width;
  p.dispose();
  return w;
}

/// The columns of the rows: one film's rows keep them (versions change between films only, U16).
class _RowGeometry {
  const _RowGeometry({required this.twoLine, required this.tech, required this.usbW, required this.wordW});

  final bool twoLine;
  final bool tech;

  /// USB n, wide enough for a pair when a row has one (Technician).
  final double usbW;

  /// The word Stereo or Mono. A row of one line keeps it only in a wide panel with a version in stereo: at the default
  /// 340 px it would leave the name no room. There the two bars say stereo, and the tooltip and the details the word.
  final double wordW;

  /// Where the meter starts in the row, and its width in a row [width] wide.
  double meterLeft(Skin k, double width) => twoLine ? 16 + k.s.xs + wordW + k.s.xs : 16 + k.s.xs + (tech ? usbW : 0) + _nameW(k, width) + k.s.xs + wordW + (wordW > 0 ? k.s.xs : 0);
  double meterWidth(Skin k, double width) => twoLine ? width - meterLeft(k, width) - _tickW : _rest(k, width) * 5 / 9 - _tickW;

  double _rest(Skin k, double width) => width - 16 - k.s.xs - (tech ? usbW : 0) - k.s.xs - wordW - (wordW > 0 ? k.s.xs : 0) - k.s.s - _chipsW(tech);
  double _nameW(Skin k, double width) => _rest(k, width) * 4 / 9;
}

/// Tells [onHeight] its child's height after a layout that changed it (the controls: their buttons wrap by language and
/// level, and a line may come under them).
class _Measured extends SingleChildRenderObjectWidget {
  const _Measured({required this.onHeight, required super.child});

  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderMeasured(onHeight);

  @override
  void updateRenderObject(BuildContext context, _RenderMeasured renderObject) => renderObject.onHeight = onHeight;
}

class _RenderMeasured extends RenderProxyBox {
  _RenderMeasured(this.onHeight);

  ValueChanged<double> onHeight;
  double? _last;

  @override
  void performLayout() {
    super.performLayout();
    final h = size.height;
    if (h == _last) return;
    _last = h;
    SchedulerBinding.instance.addPostFrameCallback((_) => onHeight(h));
  }
}

class InclusiaPanel extends StatefulWidget {
  const InclusiaPanel({super.key});

  @override
  State<InclusiaPanel> createState() => _InclusiaPanelState();
}

/// 0.56.5 (F23): the Inclusia panel's height (its body) below which the introduction card folds to one line: the card
/// whole (its picture, line, four benefits, buttons, the line on what plays without it) and the search strip above it.
const inclusiaIntroFullH = 400.0;

class _InclusiaPanelState extends State<InclusiaPanel> {
  /// The controls' real height (null until the first layout: the usual one or two rows of buttons).
  double? _controlsMeasured;

  /// 0.56.5 (F23): the folded introduction opened by its More...
  var _introOpen = false;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([scope.kit, scope.checks, scope.workspace, scope.playback, ?scope.kit.finding]),
      builder: (context, _) {
        final kit = scope.kit;
        final v = kit.view;
        if (!v.configured) {
          // 0.49.0 (P15, item 25): Inclusia found by itself: searching, not found (Find now), or the question card
          return LayoutBuilder(
            builder: (context, box) => Padding(
                padding: EdgeInsets.all(k.s.xl),
                child: SingleChildScrollView(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const KitFindStrip(),
                  // 0.49.0 (P15, item 32): present Inclusia, do not complain. 0.56.5 (F23): folded to one line when the
                  // panel is short (another panel needs the room), More... opens it
                  InclusiaCard(
                    onConnect: kit.finding == null ? null : () => kit.finding!.findNow(),
                    folded: !_introOpen && box.maxHeight < inclusiaIntroFullH,
                    onUnfold: () => setState(() => _introOpen = true),
                  ),
                ]))),
          );
        }
        final tech = scope.workspace.state.userLevel.tech;
        final iv = kit.inclusia;
        final stale = !v.online;
        final controls = kit.commands != null;
        return Padding(
          padding: EdgeInsets.fromLTRB(k.s.l, k.s.s, k.s.l, k.s.s),
          child: LayoutBuilder(builder: (context, box) {
            final n = iv.rows.length;
            final notUsed = tech && iv.notUsed.isNotEmpty;
            final controlsH = controls ? (_controlsMeasured ?? (tech && box.maxWidth < 420 ? 2 * _controlsH : _controlsH)) : 0.0;
            final fixed = _lineH * 2 + (stale ? _lineH : 0) + controlsH + (n > 0 ? _scaleH : 0) + (notUsed ? _notUsedH : 0);
            final captions = iv.captions.present;
            final statusN = 4 + (captions ? 1 : 0);
            final room = box.maxHeight - fixed - _lineH * statusN;
            // The status lines in full when 20 px rows still fit under them, else one line of icons and numbers.
            final full = room >= n * inclusiaRowMin;
            // 0.52.0 (P18): rows of two lines when they fit under the status lines of one line.
            final twoLine = full && n > 0 && room >= n * inclusiaTwoLineMin;
            // With room to spare under the rows (a narrow column on a tall screen), the verdict and then the status
            // lines may take two lines rather than cut their words, those that need it, while the room lasts.
            var wraps = full ? ((room - n * (twoLine ? inclusiaTwoLineMin : inclusiaRowMax)) / _wrapH).floor() : 0;
            final verdict = verdictText(s, readinessOf(scope), filmLoaded: scope.playback.state.locked);
            final twoVerdict = wraps > 0 && _textW(context, verdict, k.text(k.t.body, k.c.textPrimary)) > box.maxWidth - 24;
            if (twoVerdict) wraps--;
            // (the status line's text: after its icon, its label and its symbol)
            bool twoFor(_Line l) {
              final two = wraps > 0 && _textW(context, _lineOf(s.us, l, iv, tech).text, k.text(k.t.bodySmall, k.c.textPrimary)) > box.maxWidth - 132;
              if (two) wraps--;
              return two;
            }

            final twoAuracast = twoFor(_Line.auracast), twoWifi = twoFor(_Line.wifi), twoUsb = twoFor(_Line.usb), twoSpeaker = twoFor(_Line.speaker);
            final twoCaptions = captions && twoFor(_Line.captions);
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              // 0.49.0 (P15, item 25): another box answers while ours is gone: the question card
              if (kit.finding?.state.ask.isNotEmpty ?? false) const KitFindStrip(),
              // (not const: they read the kit's state, which changes under the same scope)
              // ignore: prefer_const_constructors
              HelpTarget(topic: HelpTopic.verdict, child: _VerdictLine(two: twoVerdict)),
              if (stale)
                SizedBox(
                  height: _lineH,
                  child: Text(s.kitOfflineSince(v.offlineSince == null ? '-' : _hms(v.offlineSince!), v.error ?? ''),
                      key: const Key('kit-offline'), maxLines: 1, overflow: TextOverflow.ellipsis, style: k.text(k.t.bodySmall, k.c.warning)),
                ),
              if (full) ...[
                // 0.48.0 (P14, item 10d): each line says what it is in the ? help mode
                HelpTarget(topic: HelpTopic.statusAuracast, child: _StatusLine(kind: _Line.auracast, iv: iv, tech: tech, two: twoAuracast)),
                HelpTarget(
                  topic: HelpTopic.statusWifi,
                  child: _StatusLine(kind: _Line.wifi, iv: iv, tech: tech, two: twoWifi, extra: [
                    if (v.venue != null) '${s.audienceWifi}: ${v.venue!.wifiName}',
                    if (v.directSettingOn != null) s.directSetting(v),
                  ]),
                ),
                HelpTarget(topic: HelpTopic.statusSpeaker, child: _StatusLine(kind: _Line.speaker, iv: iv, tech: tech, two: twoSpeaker)),
                HelpTarget(topic: HelpTopic.statusUsb, child: _StatusLine(kind: _Line.usb, iv: iv, tech: tech, two: twoUsb)),
                if (captions) HelpTarget(topic: HelpTopic.statusCaptions, child: _StatusLine(kind: _Line.captions, iv: iv, tech: tech, two: twoCaptions)),
              ] else
                _CompactLines(iv: iv, tech: tech),
              // ignore: prefer_const_constructors
              HelpTarget(topic: HelpTopic.alarms, child: _AlarmsLine()),
              Expanded(child: HelpTarget(topic: HelpTopic.channelRow, child: _Rows(iv: iv, tech: tech, stale: stale, twoLine: twoLine))),
              if (controls)
                _Measured(
                  onHeight: (h) {
                    if (mounted && h != _controlsMeasured) setState(() => _controlsMeasured = h);
                  },
                  child: Padding(padding: EdgeInsets.only(top: k.s.xs), child: KitControls(compact: true, tech: tech)),
                ),
            ]);
          }),
        );
      },
    );
  }
}

String _hms(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

/// The one-line verdict (spec items 10a, 14d): what the title bar's Checks chip says too.
class _VerdictLine extends StatelessWidget {
  const _VerdictLine({this.two = false});

  final bool two;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final r = readinessOf(scope);
    final text = verdictText(s, r, filmLoaded: scope.playback.state.locked);
    final tone = r.tone;
    final color = toneColor(k, tone);
    return SizedBox(
      height: two ? _lineH + _wrapH : _lineH,
      child: Semantics(
        key: const Key('kit-verdict'),
        liveRegion: true,
        button: !r.ready,
        label: text,
        excludeSemantics: true,
        child: InkWell(
          onTap: () => showReadiness(context),
          child: Row(children: [
            Icon(toneSymbol(tone) ?? Icons.remove_rounded, size: 16, color: color),
            SizedBox(width: k.s.s),
            Expanded(
              child: Text(text, maxLines: two ? 2 : 1, overflow: TextOverflow.ellipsis, style: k.text(k.t.body, r.ready ? k.c.textPrimary : color)),
            ),
            if (!r.ready) ...[
              SizedBox(width: k.s.s),
              // 0.50.0 (P16, item 31's leftover): an in-field button, not the player's only underlined link
              SkinButton(
                key: const Key('kit-verdict-todo'),
                label: s.us.whatToDo,
                icon: Icons.help_outline_rounded,
                size: ButtonSize.field,
                padding: k.s.s,
                focusable: false,
                onPressed: () => showReadiness(context),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}

enum _Line { auracast, wifi, speaker, usb, captions }

({IconData icon, String label, String text, String tip, Tone tone}) _lineOf(UsText us, _Line l, InclusiaView iv, bool tech) => switch (l) {
      _Line.auracast => (
          icon: Icons.headphones_rounded,
          label: tech ? us.auracastLabelTech : us.auracastLabel,
          text: tech ? us.auracastTech(iv.auracast) : us.auracastOp(iv.auracast),
          tip: us.auracastTip,
          tone: iv.auracast.boards.any((b) => b.fitted && !b.linkUp)
              ? Tone.danger
              : (iv.auracast.boards.any((b) => b.firmwareMismatch) || iv.auracast.onAir < iv.auracast.enabled ? Tone.warning : Tone.success),
        ),
      _Line.wifi => (
          icon: Icons.smartphone_rounded,
          label: tech ? us.wifiLabelTech : us.wifiLabel,
          text: tech
              ? [us.wifiTech(iv.wifi), ?iv.wifi.reception, if (iv.wifi.stereoSentMono.isNotEmpty) us.stereoSentMono(iv.wifi.stereoSentMono)].join(' · ')
              : us.wifiOp(iv.wifi),
          tip: us.wifiTip,
          tone: !iv.wifi.present
              ? Tone.neutral
              : ((iv.wifi.card?.lost ?? false) ? Tone.danger : (iv.wifi.full || iv.wifi.airOver || !iv.wifi.running ? Tone.warning : Tone.success)),
        ),
      _Line.speaker => (
          icon: Icons.volume_up_rounded,
          label: tech ? us.speakerLabelTech : us.speakerLabel,
          text: [tech ? us.speakerTech(iv.speaker) : us.speakerOp(iv.speaker), if (iv.speaker.lineOut != null) us.lineOutLine(iv.speaker)].join(' · '),
          tip: us.speakerTip,
          tone: iv.speaker.lineOut?.error ?? false ? Tone.warning : Tone.neutral,
        ),
      _Line.usb => (
          icon: Icons.usb_rounded,
          label: tech ? us.usbLabelTech : us.usbLabel,
          text: tech ? us.usbTech(iv.usb) : us.usbOp(iv.usb),
          tip: us.usbTip,
          tone: iv.usb.streaming ? Tone.success : Tone.neutral,
        ),
      _Line.captions => (
          icon: Icons.subtitles_outlined,
          label: us.captionsLabel,
          text: us.captionsLine(iv.captions),
          tip: us.captionsTip,
          tone: iv.captions.onAir.isEmpty ? Tone.neutral : Tone.success,
        ),
    };

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.kind, required this.iv, required this.tech, this.two = false, this.extra = const []});

  /// More for its details (the Wi-Fi's: the venue's network, the phone copies' setting).
  final List<String> extra;

  final _Line kind;
  final InclusiaView iv;
  final bool tech;
  final bool two;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).strings;
    final k = Skin.of(context);
    final l = _lineOf(s.us, kind, iv, tech);
    final color = toneColor(k, l.tone);
    return SizedBox(
      height: two ? _lineH + _wrapH : _lineH,
      child: Tooltip(
        message: l.tip,
        child: InkWell(
          key: Key('kit-line-${kind.name}'),
          onTap: () => showMessage(context, l.label, [l.text, ...extra, '', l.tip]),
          child: Semantics(
            label: '${l.label}: ${l.text}',
            excludeSemantics: true,
            child: Row(children: [
              Icon(l.icon, size: 15, color: k.c.textSecondary),
              SizedBox(width: k.s.s),
              SizedBox(width: 92, child: Text(l.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: k.text(k.t.label, k.c.textSecondary))),
              if (toneSymbol(l.tone) case final sym?) ...[
                Icon(sym, size: 13, color: color),
                SizedBox(width: k.s.xs),
              ],
              Expanded(
                child: Text(l.text, maxLines: two ? 2 : 1, overflow: TextOverflow.ellipsis, style: k.text(k.t.bodySmall, l.tone == Tone.danger || l.tone == Tone.warning ? color : k.c.textPrimary)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// The four lines as icons and numbers in one line (a short column, spec item 7); the whole text in each tooltip.
class _CompactLines extends StatelessWidget {
  const _CompactLines({required this.iv, required this.tech});

  final InclusiaView iv;
  final bool tech;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).strings;
    final k = Skin.of(context);
    String short(_Line l) => switch (l) {
          _Line.auracast => '${iv.auracast.onAir}/${iv.auracast.enabled}',
          _Line.wifi => iv.wifi.phones == null ? '-' : '${iv.wifi.phones}',
          _Line.speaker => iv.speaker.off ? '-' : (iv.speaker.plays.isEmpty ? '?' : iv.speaker.plays),
          _Line.usb => '${iv.usb.channels}',
          _Line.captions => '${iv.captions.onAir.length}',
        };
    return SizedBox(
      key: const Key('kit-lines-compact'),
      height: _lineH,
      child: Row(children: [
        for (final l in _Line.values)
          if (l != _Line.captions || iv.captions.present)
            Expanded(
              child: Builder(builder: (context) {
                final x = _lineOf(s.us, l, iv, tech);
                final color = toneColor(k, x.tone);
                return Tooltip(
                  message: '${x.label}: ${x.text}',
                  child: InkWell(
                    key: Key('kit-line-${l.name}'),
                    onTap: () => showMessage(context, x.label, [x.text, '', x.tip]),
                    child: Row(children: [
                      Icon(x.icon, size: 14, color: k.c.textSecondary),
                      SizedBox(width: k.s.xxs),
                      if (toneSymbol(x.tone) case final sym?) Icon(sym, size: 12, color: color),
                      Expanded(child: Text(short(l), maxLines: 1, overflow: TextOverflow.ellipsis, style: k.text(k.t.label, k.c.textPrimary))),
                    ]),
                  ),
                );
              }),
            ),
      ]),
    );
  }
}

/// "N alarms" in the warning colour (or none, with the last recovered note); the list on click.
class _AlarmsLine extends StatelessWidget {
  const _AlarmsLine();

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final us = scope.strings.us;
    final k = Skin.of(context);
    final calm = scope.kit.calm;
    final n = calm.shown.length;
    final rec = calm.lastRecovered;
    final tone = n == 0 ? Tone.neutral : (calm.shown.any((t) => t.danger) ? Tone.danger : Tone.warning);
    final color = n == 0 ? k.c.textSecondary : toneColor(k, tone);
    final text = n == 0 && rec != null
        ? '${us.alarms(0)} · ${us.recovered(us.troubleWhat(rec.trouble, hub: rec.trouble.hub == null ? '' : scope.strings.msg(rec.trouble.hub!)), rec.at)}'
        : us.alarms(n);
    return SizedBox(
      height: _lineH,
      child: Tooltip(
        message: us.alarmsTip,
        child: InkWell(
          key: const Key('kit-alarms'),
          onTap: () => showReadiness(context),
          child: Semantics(
            label: text,
            button: true,
            excludeSemantics: true,
            child: Row(children: [
              Icon(n == 0 ? Icons.notifications_none_rounded : (toneSymbol(tone) ?? Icons.priority_high_rounded), size: 15, color: color),
              SizedBox(width: k.s.s),
              Expanded(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: k.text(k.t.bodySmall, color))),
            ]),
          ),
        ),
      ),
    );
  }
}

/// The rows, as high as the room allows (two lines of 32..38 px, or one of 20..26), scrolling only below 20. The
/// channels no version uses: one line under them (Technician), never at the Operator level.
class _Rows extends StatelessWidget {
  const _Rows({required this.iv, required this.tech, required this.stale, required this.twoLine});

  final InclusiaView iv;
  final bool tech;
  final bool stale;
  final bool twoLine;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final us = scope.strings.us;
    final k = Skin.of(context);
    final rows = iv.rows;
    final notUsed = tech && iv.notUsed.isNotEmpty
        ? SizedBox(
            key: const Key('kit-not-used'),
            height: _notUsedH,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(us.notUsedLine(iv.notUsed), maxLines: 1, overflow: TextOverflow.ellipsis, style: k.text(k.t.label, k.c.textSecondary)),
            ),
          )
        : null;
    if (rows.isEmpty) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(iv.notUsed.isEmpty ? scope.strings.noMeters : us.noVersions, style: k.text(k.t.bodySmall, k.c.textSecondary)),
        ?notUsed,
      ]);
    }
    final silent = <int, int>{
      for (final t in scope.kit.calm.shown)
        if (t.kind == TroubleKind.silent) int.parse(t.key.split('-').last): t.seconds,
    };
    final pairs = rows.any((r) => r.pair);
    final anyStereo = rows.any((r) => r.stereo);
    final wordStyle = k.text(k.t.micro, k.c.textSecondary);
    return LayoutBuilder(builder: (context, box) {
      final h = ((box.maxHeight - _scaleH - (notUsed == null ? 0 : _notUsedH)) / rows.length).floorToDouble();
      // (the room as it really is: the lines above may have taken more than the panel reckoned, for a frame)
      final two = twoLine && h >= inclusiaTwoLineMin;
      final wordW = two || (anyStereo && box.maxWidth >= _wordRowW)
          ? [us.stereoWord, us.monoWord].map((w) => _textW(context, w, wordStyle)).reduce((a, b) => a > b ? a : b).ceilToDouble() + 2
          : 0.0;
      final geo = _RowGeometry(twoLine: two, tech: tech, usbW: pairs ? _usbPairW : _usbW, wordW: wordW);
      final scroll = h < inclusiaRowMin;
      final double rowH = scroll ? inclusiaRowMin : (two ? h.clamp(inclusiaTwoLineMin, inclusiaTwoLineMax) : h.clamp(inclusiaRowMin, inclusiaRowMax));
      final children = [for (final r in rows) _Row(row: r, height: rowH, width: box.maxWidth, geo: geo, stale: stale, silentS: silent[r.ch])];
      final scale = SizedBox(height: _scaleH, child: _Scale(geo: geo));
      return scroll
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(child: ListView(key: const Key('kit-rows'), padding: EdgeInsets.zero, children: children)),
              scale,
              ?notUsed,
            ])
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Column(key: const Key('kit-rows'), crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
              scale,
              ?notUsed,
            ]);
    });
  }
}

/// A row's state: a problem (danger, warning), all on air, or a version that carries nothing.
Tone _rowTone(VersionRow r, int? silentS) {
  if (!r.carries) return Tone.neutral;
  if (r.auracast.any((a) => a.state == AuracastState.noLink || a.state == AuracastState.error) ||
      r.wifi.any((w) => w.state == WifiState.stopped || w.state == WifiState.quiet)) {
    return Tone.danger;
  }
  if (r.clipping || silentS != null || r.wifi.any((w) => w.state == WifiState.waiting) || r.auracast.any((a) => a.state == AuracastState.starting)) {
    return Tone.warning;
  }
  return r.onAir ? Tone.success : Tone.neutral;
}

class _Row extends StatelessWidget {
  const _Row({required this.row, required this.height, required this.width, required this.geo, required this.stale, this.silentS});

  final VersionRow row;
  final double height;

  /// The row's width (the chips of a row of two lines take at most part of it).
  final double width;
  final _RowGeometry geo;
  final bool stale;
  final int? silentS;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final us = scope.strings.us;
    final k = Skin.of(context);
    final r = row;
    final tech = geo.tech;
    final tone = stale ? Tone.neutral : _rowTone(r, silentS);
    final symbol = SizedBox(
      width: 16,
      child: Icon(toneSymbol(tone) ?? Icons.remove_rounded, size: 13, color: r.carries ? toneColor(k, tone) : k.c.border),
    );
    final usb = tech
        ? SizedBox(width: geo.usbW, child: Text(rowUsb(r), maxLines: 1, softWrap: false, overflow: TextOverflow.clip, style: k.text(k.t.label, k.c.textSecondary)))
        : null;
    final chips = SingleChildScrollView(
      // 0.49.0 (item 31, the design audit's fix 9): never shrunk to fit ('no link', 'waiting' stay at 11 px):
      // a row too narrow for its chips clips them at the left
      scrollDirection: Axis.horizontal,
      reverse: true,
      physics: const NeverScrollableScrollPhysics(),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (!stale && r.clipping) _Tag(us.clip, tone: Tone.danger, key: Key('kit-row-clip-${r.ch}')),
        if (!stale && silentS != null) _Tag(us.silentFor(silentS!), tone: Tone.warning, key: Key('kit-row-silent-${r.ch}')),
        for (final a in r.auracast) _AuracastChip(a, tech: tech, stale: stale),
        for (final w in r.wifi) _WifiChip(w, stale: stale, tech: tech),
        if (r.speaker)
          Tooltip(
            message: us.speakerChipTip,
            child: Padding(
              padding: EdgeInsets.only(left: k.s.xs),
              child: Icon(Icons.volume_up_rounded, key: Key('kit-row-speaker-${r.ch}'), size: 15, color: k.c.accentForeground),
            ),
          ),
        if (r.lineOut case final l?) _LineOutChip(l, ch: r.ch, stale: stale),
      ]),
    );
    final word = geo.wordW > 0 ? SizedBox(width: geo.wordW, child: _StereoWord(r, stale: stale)) : null;
    final meter = _RowMeter(row: r, stale: stale, height: geo.twoLine ? 12 : (height >= 24 ? 10 : 8));
    return SizedBox(
      height: height,
      child: Tooltip(
        message: [
          if (r.heard.isNotEmpty) us.heardAs(r.heard, r.programInfo),
          // (a row without the word's column)
          if (geo.wordW == 0 && r.stereo) us.stereoTip(r),
          us.rowTip,
        ].join('\n'),
        waitDuration: const Duration(milliseconds: 600),
        child: InkWell(
          key: Key('kit-row-${r.ch}'),
          // 0.48.0 (P14, item 14a): the row click follows the language from the film to the guests
          onTap: () => showFollowLanguage(context, r),
          child: Semantics(
            button: true,
            label: us.rowSemantics(r, tech: tech),
            excludeSemantics: true,
            child: geo.twoLine
                ? Column(children: [
                    Expanded(
                      child: Row(children: [
                        symbol,
                        SizedBox(width: k.s.xs),
                        ?usb,
                        Expanded(child: _RowName(row: r, stale: stale, tech: tech, large: true)),
                        SizedBox(width: k.s.xs),
                        ConstrainedBox(constraints: BoxConstraints(maxWidth: width * 0.62), child: chips),
                      ]),
                    ),
                    // (the same height without a meter: offline, the rows do not move)
                    Container(
                      height: 12,
                      margin: const EdgeInsets.only(bottom: 3),
                      child: Row(children: [
                        SizedBox(width: 16 + k.s.xs),
                        ?word,
                        SizedBox(width: k.s.xs),
                        Expanded(child: meter),
                      ]),
                    ),
                  ])
                : Row(children: [
                    symbol,
                    SizedBox(width: k.s.xs),
                    ?usb,
                    Expanded(flex: 4, child: _RowName(row: r, stale: stale, tech: false, large: height >= 24)),
                    SizedBox(width: k.s.xs),
                    if (word != null) ...[word, SizedBox(width: k.s.xs)],
                    Expanded(flex: 5, child: meter),
                    SizedBox(width: k.s.s),
                    SizedBox(width: _chipsW(tech), child: Align(alignment: Alignment.centerRight, child: chips)),
                  ]),
          ),
        ),
      ),
    );
  }
}

/// A version's name (its language in the UI language, else the name the audience sees), its role tag and, for the
/// Technician in a row of two lines, its language code. The name gives way first: the tag says what the version is.
class _RowName extends StatelessWidget {
  const _RowName({required this.row, required this.stale, required this.tech, required this.large});

  final VersionRow row;
  final bool stale;
  final bool tech;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final us = AppScope.of(context).strings.us;
    final k = Skin.of(context);
    final r = row;
    final known = us.language(r.lang);
    // 0.53.1 (P21): the hall's own pair is named for the speakers it feeds
    final name = known ?? (r.heard.isEmpty ? (r.name.isEmpty ? (r.hall ? us.hallRowOf(r) : us.noLanguage) : r.name) : r.heard);
    // (a name that says the role itself needs no tag: "Cinema KIDS")
    final tag = known == null && versionKindOf(name, '') != VersionKind.unknown ? '' : us.roleTag(r.role, r.kind);
    final small = k.text(k.t.micro, k.c.textSecondary);
    return LayoutBuilder(builder: (context, box) {
      // The name first: the word and the code show when they leave it room (a row of one line in a narrow panel: neither).
      final tagW = tag.isEmpty ? 0.0 : _textW(context, tag, small) + k.s.xs;
      final codeW = !tech || r.lang.isEmpty ? 0.0 : _textW(context, r.lang, small) + k.s.xs;
      final showTag = tagW > 0 && box.maxWidth - tagW >= _nameMinW;
      final showCode = codeW > 0 && box.maxWidth - tagW - codeW >= _nameMinW;
      return Row(children: [
        Flexible(
          child: Text(name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: k.text(large ? k.t.body : k.t.bodySmall, (r.name.isEmpty && !r.hall) || stale ? k.c.textSecondary : k.c.textPrimary, height: 1.1)),
        ),
        if (showTag) ...[
          SizedBox(width: k.s.xs),
          Tooltip(message: us.roleTip(tag), child: Text(tag, key: Key('kit-row-role-${r.ch}'), maxLines: 1, softWrap: false, style: small)),
        ],
        if (showCode) ...[
          SizedBox(width: k.s.xs),
          Text(r.lang, key: Key('kit-row-lang-${r.ch}'), maxLines: 1, softWrap: false, style: small.copyWith(color: k.c.textDisabled)),
        ],
      ]);
    });
  }
}

/// Stereo in the accent colour (dimmed while it goes out in mono, ADR-0036 rule 3), Mono calm; the tooltip says what it
/// means.
class _StereoWord extends StatelessWidget {
  const _StereoWord(this.row, {required this.stale});

  final VersionRow row;
  final bool stale;

  @override
  Widget build(BuildContext context) {
    final us = AppScope.of(context).strings.us;
    final k = Skin.of(context);
    final r = row;
    return Tooltip(
      message: r.stereo ? us.stereoTip(r) : us.monoTip(r),
      child: Text(r.stereo ? us.stereoWord : us.monoWord,
          key: Key('kit-row-word-${r.ch}'),
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.clip,
          style: k.text(k.t.micro, r.stereo && !r.sentMono && !stale ? k.c.accentForeground : k.c.textSecondary)),
    );
  }
}

/// A row's level. 0.49.0 (P15, item 28): the bars move with the laptop's own tap (about 30 a second, desk ballistics);
/// the hub's meter stays as the small tick (arrived at Inclusia) and its flags. Without the tap: the hub's meter as
/// before. 0.52.0 (P18): a stereo version has two thin bars, left on top; a mono mix one bar, the louder of its channels.
class _RowMeter extends StatelessWidget {
  const _RowMeter({required this.row, required this.stale, required this.height});

  final VersionRow row;
  final bool stale;
  final double height;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final us = scope.strings.us;
    final k = Skin.of(context);
    final r = row;
    final hold = scope.kit.derived.inputHolds;
    MeterView? hub(MeterView? m) => m == null || stale
        ? null
        : MeterView(
            ch: m.ch,
            rmsDbfs: m.rmsDbfs,
            peakDbfs: m.peakDbfs,
            holdDbfs: m.ch < hold.length ? hold[m.ch] : m.holdDbfs,
            clips: m.clips,
            clipping: m.clipping,
            silent: m.silent);
    bool reached(MeterView? m) => m != null && (m.peakDbfs ?? -120) > UsbMeters.floorDb;
    return ValueListenableBuilder<List<MeterView>?>(
      valueListenable: scope.kit.localMeters,
      builder: (context, local, _) {
        MeterView? tap(int c) => local != null && c >= 0 && c < local.length ? local[c] : null;
        final mine = tap(r.ch) != null;
        final a = tap(r.ch) ?? hub(r.meter);
        final b = r.pair ? (tap(r.chR) ?? hub(r.meterR)) : null;
        if (a == null && b == null) return const SizedBox.shrink();
        Widget bar(MeterView m, double h, int ch) =>
            SizedBox(height: h, child: CustomPaint(key: Key(mine ? 'meter-local-$ch' : 'meter-$ch'), painter: SegmentPainter(m, k)));
        final arrived = !stale && (reached(r.meter) || reached(r.meterR));
        final thin = ((height - 2) / 2).floorToDouble();
        return Row(children: [
          Expanded(
            child: r.stereo && a != null && b != null
                ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    bar(a, thin, r.ch),
                    SizedBox(height: height - 2 * thin),
                    bar(b, thin, r.chR),
                  ])
                : bar(louderMeter(a, b)!, height, r.ch),
          ),
          const SizedBox(width: _tickW - 4),
          if (mine)
            Tooltip(
              message: arrived ? us.meterArrived : us.meterNotArrived,
              child: Container(
                key: Key('meter-arrived-${r.ch}'),
                width: 4,
                height: height,
                color: arrived ? k.c.success : k.c.border,
              ),
            )
          else
            const SizedBox(width: 4),
        ]);
      },
    );
  }
}

/// 0.52.0 (P18, plan 3.2): the line out plays this version.
class _LineOutChip extends StatelessWidget {
  const _LineOutChip(this.l, {required this.ch, required this.stale});

  final LineOutRoute l;
  final int ch;
  final bool stale;

  @override
  Widget build(BuildContext context) {
    final us = AppScope.of(context).strings.us;
    return _Chip(
      key: Key('kit-chip-line-$ch'),
      icon: Icons.cable_rounded,
      text: us.lineOutChip(l),
      tone: stale || l.muted ? Tone.neutral : (l.error ? Tone.danger : Tone.success),
      tip: us.lineOutChipTip(l),
    );
  }
}

/// A small word in a frame (CLIP, silent N s).
class _Tag extends StatelessWidget {
  const _Tag(this.text, {super.key, required this.tone});

  final String text;
  final Tone tone;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    final color = toneColor(k, tone);
    return Padding(
      padding: EdgeInsets.only(right: k.s.xs),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(border: Border.all(color: color), borderRadius: BorderRadius.circular(k.r.s)),
        child: Text(text, style: k.text(k.t.micro, color)),
      ),
    );
  }
}

/// A route chip: an icon and a short word or number, in the state's colour (never colour alone: the word, or the
/// tick of a chip on the air).
class _Chip extends StatelessWidget {
  const _Chip({super.key, required this.icon, required this.text, required this.tone, required this.tip, this.tick = false, this.symbol = false});

  final IconData icon;
  final String text;
  final Tone tone;
  final String tip;
  final bool tick;

  /// The tone's symbol after the text (the Technician's short chips: A1 ✓, B1 ✕).
  final bool symbol;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    final color = toneColor(k, tone);
    return Tooltip(
      message: tip,
      child: Padding(
        padding: EdgeInsets.only(left: k.s.xs),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 14, color: color),
          if (tick) Icon(Icons.check_rounded, size: 11, color: color),
          if (text.isNotEmpty) ...[
            const SizedBox(width: 2),
            Text(text, style: k.text(k.t.label, color)),
          ],
          if (symbol && toneSymbol(tone) != null) Icon(toneSymbol(tone), size: 11, color: color),
        ]),
      ),
    );
  }
}

class _AuracastChip extends StatelessWidget {
  const _AuracastChip(this.a, {required this.tech, required this.stale});

  final AuracastRoute a;
  final bool tech;
  final bool stale;

  @override
  Widget build(BuildContext context) {
    final us = AppScope.of(context).strings.us;
    final on = a.state == AuracastState.onAir;
    final tone = stale
        ? Tone.neutral
        : switch (a.state) {
            AuracastState.onAir => Tone.success,
            AuracastState.noLink || AuracastState.error => Tone.danger,
            AuracastState.starting => Tone.warning,
            AuracastState.off => Tone.neutral,
          };
    final word = on ? '' : us.auracastState(a.state);
    return _Chip(
      key: Key('kit-chip-aur-${a.broadcast}'),
      icon: Icons.headphones_rounded,
      text: tech ? a.code : word,
      tick: on && !stale && !tech,
      symbol: tech && !stale,
      tone: tone,
      tip: us.auracastChipTip(a),
    );
  }
}

class _WifiChip extends StatelessWidget {
  const _WifiChip(this.w, {required this.stale, required this.tech});

  final WifiRoute w;
  final bool stale;
  final bool tech;

  @override
  Widget build(BuildContext context) {
    final us = AppScope.of(context).strings.us;
    final tone = stale
        ? Tone.neutral
        : switch (w.state) {
            WifiState.onAir => (w.phones ?? 1) == 0 ? Tone.neutral : Tone.success,
            WifiState.waiting => Tone.warning,
            WifiState.stopped || WifiState.quiet => Tone.danger,
            WifiState.off => Tone.neutral,
          };
    final on = w.state == WifiState.onAir;
    final text = on ? (w.phones == null ? '' : '${w.phones}') : (tech ? 's${w.stream}' : us.wifiState(w.state));
    return _Chip(
      key: Key('kit-chip-wifi-${w.stream}'),
      icon: Icons.smartphone_rounded,
      text: text,
      tick: on && w.phones == null && !stale,
      symbol: tech && !on && !stale,
      tone: tone,
      tip: us.wifiChipTip(w),
    );
  }
}

/// The scale under the bars: -60, -18, -6, 0, under the meters' column of [_Row].
class _Scale extends StatelessWidget {
  const _Scale({required this.geo});

  final _RowGeometry geo;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    final style = k.text(k.t.micro, k.c.textSecondary);
    return ExcludeSemantics(
      child: LayoutBuilder(builder: (context, box) {
        final left = geo.meterLeft(k, box.maxWidth);
        final w = geo.meterWidth(k, box.maxWidth);
        double x(double db) => left + (db - UsbMeters.floorDb) / -UsbMeters.floorDb * w;
        return Stack(clipBehavior: Clip.none, children: [
          for (final db in w >= 140 ? const [-60.0, -18.0, -6.0, 0.0] : (w >= 80 ? const [-60.0, -18.0, 0.0] : const [-60.0, 0.0]))
            Positioned(left: x(db) - (db == -60 ? 0 : (db == 0 ? 6 : 8)), top: 0, child: Text(db.round().toString(), style: style)),
        ]);
      }),
    );
  }
}
