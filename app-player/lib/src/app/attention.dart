// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The attention strip over the workspace (P5, the design notes of the player "Workspace and skins",
/// "Safety"): what must be seen whatever panel is hidden. Always: the cue prompts. When Now playing
/// is out of sight (hidden, collapsed or behind a maximised panel): the start banner (GO, a missed
/// start, the resume offer) and the alarms. When the Kit panel is out of sight: the kit offline and
/// its alarms. Always during a timed start's pre-roll (P6): what is wrong with the projector (off,
/// cooling down, AV mute on, an error, no answer). Each banner says which key brings its panel back.
///
/// 0.56.2 (F01, our card of 2026-11-18): each warning line has a Dismiss (x) button, "until the player restarts"
/// ([attentionDismissals]). A dismissed line comes back by itself when a problem it did not hold appears (a new alarm), or
/// when its condition clears and then returns (the projector connected, then lost again): a new problem is never hidden.
/// The lines that stop a show have no Dismiss button: the start banner (GO, a missed start, the resume offer), Inclusia
/// lost while a film is on the projector, the projector's window minimized with a film. The pre-show checks still list
/// every warning (they never read the dismissals). The keyboard: Shift+Esc dismisses every line shown that can be (the
/// main screen's buttons take no focus: Space and Enter keep the key map's meaning).
library;

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart' show EngineRefused, Msg, Output;

import '../features/playback/prompt_banner.dart';
import '../features/schedule/schedule_card.dart';
import '../theme/skin.dart';
import '../ui/buttons.dart' show SkinButton;
import '../ui/chips.dart';
import '../workspace/arrange.dart' show announce;
import '../workspace/layout.dart';
import '../workspace/workspace_keys.dart';
import 'scope.dart';

/// 0.56.2 (F01): the warning lines the operator dismissed, until the player restarts (held for the process, never saved).
/// Each line is known by its id and the problems it showed when dismissed.
class AttentionDismissals extends ChangeNotifier {
  final _gone = <String, Set<String>>{};

  /// Line [id] with [problems] now stays hidden: it was dismissed and holds no problem it did not hold then.
  bool hidden(String id, Iterable<String> problems) {
    final gone = _gone[id];
    return gone != null && problems.every(gone.contains);
  }

  /// The operator dismissed line [id] showing [problems].
  void dismiss(String id, Iterable<String> problems) {
    _gone[id] = {...problems};
    notifyListeners();
  }

  /// Line [id]'s condition cleared: when it returns, the line shows again (no listener told: the strip calls it as it builds).
  void cleared(String id) => _gone.remove(id);

  /// The lines that can be dismissed, shown now (the strip writes them as it builds): what Shift+Esc dismisses.
  final _shown = <String, List<String>>{};
  void showing(Map<String, List<String>> lines) => _shown
    ..clear()
    ..addAll(lines);

  /// Shift+Esc (PlayerAction.dismissWarnings): every line shown that can be dismissed; false when there was none.
  bool dismissShown() {
    if (_shown.isEmpty) return false;
    for (final e in _shown.entries) {
      _gone[e.key] = {...e.value};
    }
    _shown.clear();
    notifyListeners();
    return true;
  }

  /// The lines dismissed now (for the tests).
  Set<String> get ids => {..._gone.keys};

  @visibleForTesting
  void reset() {
    _gone.clear();
    _shown.clear();
    notifyListeners();
  }
}

/// The player's dismissals (one per run of the player: "until the player restarts").
final attentionDismissals = AttentionDismissals();

/// A message's identity for [AttentionDismissals] (its code and English words, whatever the language on screen).
String _key(Msg m) => '${m.code}|${m.en}';

class AttentionStrip extends StatelessWidget {
  const AttentionStrip({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final gone = attentionDismissals;
    return ListenableBuilder(
      listenable: Listenable.merge([scope.playback, scope.schedule, scope.kit, scope.workspace, gone]),
      builder: (context, _) {
        final ws = scope.workspace.state;
        final st = scope.playback.state;
        final kit = scope.kit.view;
        final filmOn = st.output == Output.film;
        final children = <Widget>[];
        final dismissible = <String, List<String>>{};

        /// A warning line [id] showing [problems]: hidden while dismissed; [stops] (a line that stops a show) has no
        /// Dismiss button and is never hidden.
        void line(String id, Iterable<String> problems,
            {required Tone tone, required String text, required String hint, bool stops = false, (String, Key, VoidCallback)? action}) {
          final p = problems.toList();
          if (!stops && gone.hidden(id, p)) return;
          if (!stops) dismissible[id] = p;
          children.add(_Line(
            key: Key('attention-$id'),
            tone: tone,
            text: text,
            hint: hint,
            onDismiss: stops
                ? null
                : () {
                    gone.dismiss(id, p);
                    announce(context, s.stripDismissed);
                  },
            dismissKey: Key('attention-dismiss-$id'),
            dismissLabel: s.stripDismiss,
            action: action,
          ));
        }

        // a condition that cleared: its line shows again when it returns
        void clearedUnless(String id, bool present) {
          if (!present) gone.cleared(id);
        }

        if (scope.playback.prompts.isNotEmpty) children.add(PromptBanner(prompts: scope.playback.prompts));
        clearedUnless('alarms', st.alarms.isNotEmpty);
        if (!ws.inSight(PanelId.nowPlaying)) {
          final b = startBannerOf(context);
          if (b != null) {
            children.add(AlertBanner(key: const Key('attention-start'), compact: true, content: b));
          }
          if (st.alarms.isNotEmpty) {
            line('alarms', st.alarms.map(_key),
                tone: Tone.warning,
                text: s.attentionAlarms(st.alarms.length, st.alarms.last),
                hint: s.bringBack(s.panelName(PanelId.nowPlaying), panelKeyLabel(PanelId.nowPlaying)));
          }
        }
        final kitProblem = kit.configured && (!kit.online || kit.alarms.isNotEmpty);
        clearedUnless('kit', kitProblem);
        if (!ws.inSight(PanelId.kit) && kitProblem) {
          line('kit', !kit.online ? const ['offline'] : kit.alarmMsgs.map(_key),
              tone: Tone.warning,
              text: !kit.online ? s.attentionKitOffline(kit.error ?? '') : s.attentionKitAlarms(kit.alarmMsgs),
              hint: s.bringBack(s.panelName(PanelId.kit), panelKeyLabel(PanelId.kit)),
              // Inclusia lost during a film stops the show
              stops: !kit.online && filmOn);
        }
        final banners = scope.playback.projectorBanners;
        for (var i = 0; i < 8; i++) {
          clearedUnless('projector-$i', i < banners.length);
        }
        for (final (i, b) in banners.indexed) {
          line('projector-$i', [_key(b)],
              tone: b.code == 'projector.preroll_warming' || b.code == 'projector.preroll_powering' ? Tone.accent : Tone.warning,
              text: '${s.projectorPrerollTitle}: ${s.msg(b)}',
              hint: s.bringBack(s.panelName(PanelId.projector), panelKeyLabel(PanelId.projector)));
        }
        // 0.45.1 (P12o): the projector's window minimized: the audience may see the desktop (a warning with a film
        // loaded); Shift+F11 brings it back
        clearedUnless('projector-minimized', st.projectorMinimized);
        if (st.projectorMinimized) {
          line('projector-minimized', [filmOn ? 'film' : 'no film'],
              tone: filmOn ? Tone.danger : Tone.warning, text: s.projectorMinimized(filmLoaded: filmOn), hint: 'Shift+F11', stops: filmOn);
        }
        // P11b: the projector's display is not an extended second display: its window opened as a window.
        final note = st.projectorNote;
        final window = st.projectorOneScreen && note != null && !st.projectorFullScreen;
        clearedUnless('projector-window', window);
        if (window) {
          line('projector-window', [_key(note)], tone: Tone.accent, text: s.msg(note), hint: 'Shift+F11');
        }
        // 0.57.0 (E): the open show file changed on the disk (another tool wrote it): Reload takes it (a film on the projector
        // keeps playing); until then the player never writes over it
        final disk = scope.playback.showFileChanged && st.showPath != null;
        clearedUnless('show-disk', disk);
        if (disk) {
          line('show-disk', ['changed'],
              tone: Tone.warning,
              text: s.showFileChangedOnDisk(filmOn),
              hint: 'Ctrl+O',
              action: scope.editor == null
                  ? null
                  : (
                      s.showFileReload,
                      const Key('attention-show-reload'),
                      () async {
                        try {
                          await scope.editor!.reloadShow();
                        } on EngineRefused catch (e) {
                          scope.playback.message = s.msg(e.msg);
                        }
                        if (context.mounted && scope.playback.message != null) announce(context, scope.playback.message!);
                      },
                    ));
        }
        gone.showing(dismissible);
        if (children.isEmpty) return const SizedBox.shrink();
        return Padding(
          key: const Key('attention'),
          padding: EdgeInsets.fromLTRB(k.s.s, k.s.s, k.s.s, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) SizedBox(height: k.s.xs),
              children[i],
            ],
          ]),
        );
      },
    );
  }
}

/// A one-line banner: the icon and the words in the tone, which key brings the panel back, and (0.56.2, F01) the Dismiss
/// button unless the line stops a show ([onDismiss] null).
class _Line extends StatelessWidget {
  const _Line(
      {super.key,
      required this.tone,
      required this.text,
      required this.hint,
      this.onDismiss,
      required this.dismissKey,
      required this.dismissLabel,
      this.action});

  /// 0.57.0 (E): a button of the line's own (the show file's Reload): its words, key and what it does.
  final (String, Key, VoidCallback)? action;

  final Tone tone;
  final String text;
  final String hint;
  final VoidCallback? onDismiss;
  final Key dismissKey;
  final String dismissLabel;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    final color = toneColor(k, tone);
    return Container(
      padding: EdgeInsets.fromLTRB(k.s.l, k.s.s, onDismiss == null ? k.s.l : k.s.s, k.s.s),
      decoration: BoxDecoration(
        color: k.c.panelRaised,
        border: Border.all(color: color, width: 2),
        borderRadius: BorderRadius.circular(k.r.m),
      ),
      child: Row(children: [
        Icon(Icons.warning_amber_rounded, color: color, size: 20),
        SizedBox(width: k.s.m),
        Expanded(
          child: Semantics(
            liveRegion: true,
            child: Text(text, overflow: TextOverflow.ellipsis, maxLines: 2, style: k.text(k.t.bodyLarge, color)),
          ),
        ),
        SizedBox(width: k.s.l),
        if (action case (final label, final key, final onPressed)) ...[
          SkinButton(key: key, label: label, onPressed: onPressed),
          SizedBox(width: k.s.m),
        ],
        Text(hint, style: k.text(k.t.label, k.c.textSecondary)),
        if (onDismiss != null) ...[
          SizedBox(width: k.s.s),
          // the keyboard: Shift+Esc (PlayerAction.dismissWarnings); as every button of the main screen it takes no focus, so
          // Space and Enter keep the key map's meaning; the screen reader reads its name and can press it
          ExcludeFocus(
              child: IconButton(
            key: dismissKey,
            tooltip: dismissLabel,
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            // the line's own height: the strip takes no more room than before (no 48 px tap target around it)
            constraints: const BoxConstraints.tightFor(width: 28, height: 24),
            style: const ButtonStyle(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
            iconSize: 18,
            onPressed: onDismiss,
            icon: Icon(Icons.close_rounded, color: k.c.textSecondary, semanticLabel: dismissLabel),
          )),
        ],
      ]),
    );
  }
}
