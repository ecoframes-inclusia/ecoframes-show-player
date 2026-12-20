// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, item 21): the docked Inspector "as drawn", a copy of the Edit panel (edit_panel.dart) behind the switch
/// [inspectorAsDrawn] (inspector_switch.dart; off: the Edit panel as in 0.48.0).
///
/// The Edit panel (0.16.0, P11e, the design notes of the player "Version 0.16.0 (P11e)"): our "a new
/// panel like edit under preview", Resolve's Inspector for the playlist. The selected item's
/// settings always in sight and changed in place, each change saved into the show file at once with
/// the item editor's rules (the loader's checks: a wrong value says what is wrong and nothing is
/// saved; the film on the projector or armed keeps its film) and Ctrl+Z (the same undo as the source
/// viewer's). Typed values are kept with Enter or Tab (or a click elsewhere) and put back with Esc;
/// Enter and Esc give the keys back to the screen. With several items selected: their end action at
/// once. Auto-play all at the top.
///
/// 0.17.0 (P11f, the design notes of the player "Version 0.17.0 (P11f)"): the fields in tabs as in Resolve's
/// Inspector (Film, Playback, Subtitles; an intermission's one tab), at most two rows each, so no tab
/// scrolls in Setup down to 1366 x 768; the tab kept for the session (WorkspaceController.editTab);
/// Ctrl+Tab / Ctrl+Shift+Tab and the arrows on the tab row switch tabs.
///
/// It follows the playlist's selection (the focus). The source viewer selects the film it opens (T,
/// a double click, Page Up/Down), so the two agree; when the operator then selects another row the
/// selection wins and the panel names the film SOURCE shows, with a button to edit that one.
///
/// 0.49.0 (P15, item 21; our choices of 2026-10-26 "as drawn"): ONE Inspector: the same content as the window
/// (item_editor.dart) and a button that moves it there. The summary under the tab row (the sentence of what this film
/// will do, the Ready chip, its problems with links to their tab); the tabs named in plain words (What plays, Start
/// and end, Subtitles); How does it start? and What happens at the end? as buttons with the playlist's words; easy
/// time typing (2200, 22.00, 22:00, 22:00:30; Write the time like 22:00); the fades as one sentence; the subtitles by
/// language with Earlier / Later (0.1 s, Shift 1 s) and the current shift. The Technician level adds the audio track
/// number, the frame rate and the typed offsets.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../l10n/strings.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import '../../ui/chips.dart';
import '../../ui/icons.dart';
import '../../ui/toggle_row.dart';
import '../../workspace/arrange.dart' show announce;
import '../../workspace/layout.dart';
import '../intermission/intermission_actions.dart';
import '../kit/kit_ui.dart' show KitZone;
import '../shortcuts/key_map.dart';
import '../shortcuts/viewer_keys.dart';
import 'edit_commands.dart';
import 'editor_actions.dart';
import 'editor_frame.dart';
import 'film_info_dialog.dart';
import 'film_tracks_dialog.dart';
import 'inspector_summary.dart';
import 'edit_panel.dart' show EditFields, EditTabs, setEndActions;
import 'inspector_window.dart' show showInspectorWindow;
import 'item_editor.dart' show sharedPartKeys, subChoiceItems;
import '../../l10n/day_strings.dart';

/// A typed field: its text, its focus, the text of the value saved, the reason it was not saved.
class _Field {
  _Field(this.key);

  final String key;
  final controller = TextEditingController();
  final focus = FocusNode();
  String saved = '';
  String? error;

  bool get dirty => controller.text != saved;

  void dispose() {
    controller.dispose();
    focus.dispose();
  }
}

class InspectorPanel extends StatefulWidget {
  const InspectorPanel({super.key});

  @override
  State<InspectorPanel> createState() => _InspectorPanelState();
}

class _InspectorPanelState extends State<InspectorPanel> {
  final _fields = <String, _Field>{};
  final _multiFocus = FocusNode();

  /// The tab row (0.17.0): one stop of Tab, where the arrows choose a tab.
  final _tabsFocus = FocusNode(debugLabel: 'edit-tabs');

  /// The item shown (its id) and its show file values as last drawn.
  String? _id;

  /// A refusal or file problem not tied to one field.
  String? _problem;

  /// A split film's shared keys go to every part (on by default: the parts play one film).
  bool _allParts = true;

  /// The film's own subtitle tracks (P10) for [_tracksFor].
  FilmTracks? _tracks;
  String? _tracksFor;
  bool _reading = false;

  int _seenFocusRequest = 0;
  AppScope? _scope;

  /// 0.49.0 (item 21): a timed start chosen with its time not typed yet (by the item's id).
  (String, StartChoice)? _pendingStart;

  /// 0.50.0 (P16): the panel's body is short (the compact Start and end).
  bool _tight = false;

  _Field _f(String key) => _fields.putIfAbsent(key, () {
    final f = _Field(key);
    f.focus.addListener(() {
      // Leaving a field (Tab, a click elsewhere, Enter) keeps what was typed.
      if (!f.focus.hasFocus && mounted) unawaited(_commitText(f));
    });
    return f;
  });

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = AppScope.of(context);
    if (!identical(scope, _scope)) {
      _scope?.workspace.removeListener(_onWorkspace);
      _scope?.workspace.editTab.removeListener(_onTab);
      _scope?.schedule.removeListener(_onSchedule);
      _scope = scope;
      scope.workspace.addListener(_onWorkspace);
      scope.workspace.editTab.addListener(_onTab);
      scope.schedule.addListener(_onSchedule);
      _seenFocusRequest = scope.workspace.focusRequest;
    }
  }

  @override
  void dispose() {
    _scope?.workspace.removeListener(_onWorkspace);
    _scope?.workspace.editTab.removeListener(_onTab);
    _scope?.schedule.removeListener(_onSchedule);
    for (final f in _fields.values) {
      f.dispose();
    }
    _multiFocus.dispose();
    _tabsFocus.dispose();
    super.dispose();
  }

  /// E (or a panel's key) asked for this panel: the first field takes the keys.
  void _onWorkspace() {
    final ws = _scope!.workspace;
    if (ws.focusRequest == _seenFocusRequest) return;
    _seenFocusRequest = ws.focusRequest;
    if (ws.focusPanel != PanelId.edit) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final pb = _scope!.playback;
      if (pb.multiSelected) {
        _multiFocus.requestFocus();
      } else {
        final item = _item(pb.state);
        if (item == null) return;
        // The first typed field of the tab in use (0.17.0).
        final f = _f(switch (_tabFor(item)) {
          EditTabs.playback => EditFields.startAt,
          EditTabs.subtitles => EditFields.bottomDelay,
          _ => EditFields.title,
        });
        f.focus.requestFocus();
        f.controller.selection = TextSelection(baseOffset: 0, extentOffset: f.controller.text.length);
      }
    });
  }

  /// Another tab (a click, Ctrl+Tab, the arrows): a field being typed in is left first, so what was
  /// typed is kept (or its problem said) before the field goes out of sight (0.17.0).
  void _onTab() {
    for (final f in _fields.values) {
      if (f.focus.hasFocus) f.focus.unfocus();
    }
  }

  /// A timed start comes within a minute (or waits for GO): a field typing in this panel hands the
  /// keys back (kept as typed when it is right), so Space is GO again.
  void _onSchedule() {
    if (!(_scope?.source.keysBlocked ?? false)) return;
    for (final f in _fields.values) {
      if (f.focus.hasFocus) f.focus.unfocus();
    }
    if (_multiFocus.hasFocus) _multiFocus.unfocus();
  }

  ShowItem? _item(PlayerState st) {
    final items = st.show.items;
    return st.showPath == null || st.selected < 0 || st.selected >= items.length ? null : items[st.selected];
  }

  /// The fields show [item]'s values; a field being typed in keeps its text.
  void _sync(ShowItem item, Show show) {
    final changed = item.id != _id;
    if (changed) {
      _id = item.id;
      _problem = null;
      for (final f in _fields.values) {
        f.error = null;
      }
      _tracks = null;
      _tracksFor = null;
      if (!item.isIntermission) Future.microtask(() => _readTracks(item));
    }
    final d = item.isIntermission ? null : ItemDraft(item);
    final values = <String, String>{
      EditFields.title: item.title,
      if (!item.isIntermission) ...{
        EditFields.startAt: item.startAt?.toString() ?? '',
        EditFields.inS: item.inS == null ? '' : FilmTime.format(item.inS!),
        EditFields.outS: item.outS == null ? '' : FilmTime.format(item.outS!),
        EditFields.fadeIn: item.fadeInS == 0 ? '' : _num(item.fadeInS),
        EditFields.fadeOut: item.fadeOutS == 0 ? '' : _num(item.fadeOutS),
        EditFields.fps: item.fps == null ? '' : _num(item.fps!),
        EditFields.aid: '${item.aid}',
        EditFields.bottomDelay: _num(d!.trackDelay(SubRole.bottom)),
        EditFields.topDelay: _num(d.trackDelay(SubRole.top)),
        if (partOverlap(item) != null) EditFields.overlap: _num(partOverlap(item)!),
      },
      if (item.isIntermission) ...{
        EditFields.minutes: _minutes(item.intermission!.lengthS),
        EditFields.level: '${item.intermission!.musicVolume}',
      },
    };
    for (final e in values.entries) {
      final f = _f(e.key);
      final typing = f.focus.hasFocus && f.dirty;
      f.saved = e.value;
      if (changed || (!typing && f.error == null)) {
        f.controller.text = e.value;
        if (changed) f.error = null;
      }
    }
  }

  static String _num(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : '${(v * 1000).round() / 1000}';
  static String _minutes(int s) => s % 60 == 0 ? '${s ~/ 60}' : (s / 60).toStringAsFixed(1);

  Future<void> _readTracks(ShowItem item, {bool ask = false}) async {
    final scope = _scope;
    final ed = scope?.editor;
    if (!mounted || ed == null || item.film.isEmpty) return;
    final path = scope!.playback.state.show.resolve(item.film);
    setState(() {
      _tracksFor = path;
      _reading = true;
    });
    FilmTracks r;
    try {
      r = await ed.filmTracks(path, read: ask);
    } catch (e) {
      r = FilmTracks.error('$e');
    }
    if (!mounted || _tracksFor != path) return;
    setState(() {
      _tracks = r;
      _reading = false;
    });
  }

  // ---- saving --------------------------------------------------------------------------------------

  /// A typed field left or Enter: its value saved when it is right, else the reason under it.
  Future<void> _commitText(_Field f) async {
    final scope = _scope!;
    final s = scope.strings;
    final item = _item(scope.playback.state);
    if (item == null || item.id != _id) return;
    if (!f.dirty) {
      if (f.error != null) setState(() => f.error = null);
      return;
    }
    final text = f.controller.text;
    final label = _label(s, f.key);
    switch (f.key) {
      case EditFields.title:
        await _commitDraft(item, label, 'title', (d) => d.set('title', text.trim()), f: f);
      case EditFields.startAt:
        // 0.49.0 (item 21): EASY TIME TYPING: 2200, 22.00, 22:00, 22:00:30 (the file gets 22:00)
        final t = parseEasyTime(text);
        if (text.trim().isEmpty) {
          await _commitDraft(item, label, 'start_at', (d) => d
            ..set('start_at', null)
            ..set('start_mode', deleteKey), f: f);
        } else if (t == null) {
          return _fail(f, label, s.dy.timeError);
        } else {
          final choice = _pendingStart?.$1 == item.id ? _pendingStart!.$2 : null;
          final ok = await _commitDraft(item, label, 'start_at', (d) {
            d.set('start_at', t.toString());
            if (choice == StartChoice.byItself) d.set('start_mode', StartMode.auto.json);
            if (choice == StartChoice.goAtTime) d.set('start_mode', deleteKey);
          }, f: f);
          if (ok && mounted) setState(() => _pendingStart = null);
        }
      case EditFields.inS || EditFields.outS:
        await _commitDraft(item, label, f.key, (d) => d.set(f.key, FilmTime.field(text)), f: f);
      case EditFields.fadeIn || EditFields.fadeOut:
        final n = numberField(text);
        await _commitDraft(item, label, f.key, (d) => d.set(f.key, n == null || n == 0 ? deleteKey : n), f: f);
      case EditFields.fps:
        await _commitDraft(item, label, 'fps', (d) => d.set('fps', numberField(text) ?? deleteKey), f: f);
      case EditFields.aid:
        final n = numberField(text);
        await _commitDraft(item, label, 'aid', (d) => d.set('aid', n == null || n == 1 ? deleteKey : n), f: f);
      case EditFields.bottomDelay || EditFields.topDelay:
        final r = f.key == EditFields.bottomDelay ? SubRole.bottom : SubRole.top;
        final n = double.tryParse(text.trim().replaceAll(',', '.'));
        if (n == null) return _fail(f, label, s.subOffsetProblem);
        await _commitDraft(item, label, r.json, (d) => d.setTrackDelay(r, n), f: f);
      case EditFields.overlap:
        final p = overlapProblem(text);
        if (p != null) return _fail(f, label, s.msg(p));
        final v = double.parse(text.trim().replaceAll(',', '.'));
        final inS = overlapInPoint(item.split!.cutS!, v);
        await _commitDraft(item, label, 'in_s', (d) => d.set('in_s', inS), f: f);
      case EditFields.minutes:
        final m = double.tryParse(text.trim().replaceAll(',', '.'));
        final sec = m == null ? null : (m * 60).round();
        if (sec == null || sec < IntermissionConfig.minLengthS || sec > IntermissionConfig.maxLengthS) {
          return _fail(f, label, s.intermissionMinutesProblem);
        }
        await _commitIntermission(item, label, (c) => c.copyWith(lengthS: sec), f: f);
      case EditFields.level:
        final v = int.tryParse(text.trim());
        if (v == null || v < 1 || v > 100) return _fail(f, label, s.intermissionLevelProblem);
        await _commitIntermission(item, label, (c) => c.copyWith(musicVolume: v), f: f);
    }
  }

  /// [change] on a working copy of [item]: checked with the loader's rules (the problem of [key]
  /// first), then written. False when not saved.
  Future<bool> _commitDraft(ShowItem item, String label, String key, void Function(ItemDraft d) change, {_Field? f}) async {
    final scope = _scope!;
    final d = ItemDraft(item, cueTargets: scope.playback.state.show.cueTargets);
    change(d);
    final p = d.problemFor(key) ?? d.problems.firstOrNull;
    if (p != null) {
      _fail(f, label, _fieldProblem(scope.strings, p));
      return false;
    }
    return _write(item, label, d.changes, f: f);
  }

  Future<bool> _commitIntermission(ShowItem item, String label, IntermissionConfig Function(IntermissionConfig) change, {_Field? f}) {
    final c = change(item.intermission ?? const IntermissionConfig());
    return _write(item, label, {'intermission': c.toJson()}, f: f);
  }

  /// [changes] of [item] into the show file (a split film's shared keys to every part while
  /// [_allParts]), kept for Ctrl+Z, announced.
  Future<bool> _write(ShowItem item, String label, Map<String, Object?> changes, {_Field? f}) async {
    final scope = _scope!;
    final s = scope.strings;
    final ed = scope.editor;
    if (ed == null) {
      _fail(f, label, s.editingOff);
      return false;
    }
    if (changes.isEmpty) {
      setState(() {
        f?.error = null;
        if (f != null) f.controller.text = f.saved;
      });
      return true;
    }
    ShowEdit edit = EditItem(item.id, changes);
    final split = item.split;
    if (split != null && _allParts) {
      final shared = {
        for (final e in changes.entries)
          if (sharedPartKeys.contains(e.key)) e.key: e.value,
      };
      final others = [
        for (final it in scope.playback.state.show.items)
          if (it.id != item.id && it.split?.group == split.group) it,
      ];
      if (shared.isNotEmpty && others.isNotEmpty) edit = EditItems({item.id: changes, for (final o in others) o.id: shared});
    }
    try {
      final r = await ed.apply(edit);
      scope.source.rememberEdit(r, item.displayTitle);
      if (!mounted) return true;
      setState(() {
        _problem = null;
        if (f != null) {
          f.error = null;
          f.saved = f.controller.text;
        }
      });
      announce(context, s.editSaved(label));
      return true;
    } on EngineRefused catch (e) {
      _fail(f, label, s.msg(e.msg));
    } on ShowFileException catch (e) {
      _fail(f, label, [for (final p in e.problems) _fieldProblem(s, p)].join(' '));
    }
    return false;
  }

  /// 0.49.0 (item 31, the design audit's fix 10): the start time's problem in words, never the file's key
  /// (`start_at: "21:7" must be ...`).
  static String _fieldProblem(AppStrings s, String p) =>
      RegExp(r'(^|\.)start_at:').hasMatch(p) ? s.dy.timeError : s.showProblem(p);

  void _fail(_Field? f, String label, String why) {
    if (!mounted) return;
    setState(() {
      if (f != null) {
        f.error = why;
      } else {
        _problem = why;
      }
    });
    announce(context, _scope!.strings.editNotSaved(label, why));
  }

  /// Esc in a field: the saved value back, the keys back to the screen.
  void _revert(_Field f) {
    setState(() {
      f.controller.text = f.saved;
      f.error = null;
    });
    f.focus.unfocus();
  }

  String _label(AppStrings s, String key) => switch (key) {
    EditFields.title => s.title,
    EditFields.startAt => s.startTime,
    EditFields.inS => s.inPoint,
    EditFields.outS => s.outPoint,
    EditFields.fadeIn => s.fadeInField,
    EditFields.fadeOut => s.fadeOutField,
    EditFields.fps => s.fps,
    EditFields.aid => s.audioTrack,
    EditFields.bottomDelay => s.subOffsetLabel(SubRole.bottom),
    EditFields.topDelay => s.subOffsetLabel(SubRole.top),
    EditFields.overlap => s.overlapLabel,
    EditFields.minutes => s.intermissionMinutes,
    EditFields.level => s.intermissionLevel,
    _ => key,
  };

  // ---- the choices (saved at once) --------------------------------------------------------------------

  Future<void> _pickFilm(ShowItem item) async {
    final scope = _scope!;
    final files = await scope.editor!.pickFiles(PickKind.films);
    if (files.isEmpty || !mounted) return;
    // Another film: its sound and subtitles are read again (P11l), the old film's record goes.
    if (await _commitDraft(item, scope.strings.film, 'film', (d) => d
      ..set('film', files.first)
      ..set('film_tracks', deleteKey))) {
      final now = _item(scope.playback.state);
      if (now != null && now.id == item.id) unawaited(_readTracks(now));
      if (mounted) await proposeForNewItems(context, [item.id]);
    }
  }

  Future<void> _addSubtitles(ShowItem item) async {
    final scope = _scope!;
    final files = await scope.editor!.pickFiles(PickKind.subtitles, multiple: true);
    if (files.isEmpty || !mounted) return;
    await _commitDraft(item, scope.strings.subtitleFilesLabel, 'subtitles', (d) => d.addSubtitles(files));
  }

  Future<void> _pickMusic(ShowItem item) async {
    final scope = _scope!;
    final files = await scope.editor?.pickFiles(PickKind.music) ?? const <String>[];
    if (files.isEmpty || !mounted) return;
    final rel = showRelativePath(files.first, scope.playback.state.show.baseDir);
    await _commitIntermission(item, scope.strings.intermissionMusicFor(scope.playback.state.show.audio), (c) => c.copyWith(music: rel));
  }

  /// 0.44.0 (P12m): the intermission's own picture instead of the intermission slide.
  Future<void> _pickPicture(ShowItem item) async {
    final scope = _scope!;
    final files = await scope.editor?.pickFiles(PickKind.picture) ?? const <String>[];
    if (files.isEmpty || !mounted) return;
    final rel = showRelativePath(files.first, scope.playback.state.show.baseDir);
    await _commitIntermission(item, scope.strings.intermissionPicture, (c) => c.copyWith(picture: rel));
  }

  // ---- drawing --------------------------------------------------------------------------------------

  /// The tabs [item] has: an intermission its own one, a film three (0.17.0).
  static List<String> _tabsOf(ShowItem item) => item.isIntermission ? const [EditTabs.intermission] : EditTabs.film3;

  /// The tab shown for [item]: the session's choice (a film's), or the intermission's.
  String _tabFor(ShowItem item) {
    final tabs = _tabsOf(item);
    final t = _scope!.workspace.editTab.value;
    return tabs.contains(t) ? t : tabs.first;
  }

  /// Another tab of the selected film, by a click, an arrow on the tab row or Ctrl+Tab.
  void _choose(String tab, {bool say = false}) {
    final scope = _scope!;
    if (scope.workspace.editTab.value == tab) return;
    scope.workspace.editTab.value = tab;
    if (say) announce(context, scope.strings.editTabShown(_tabName(scope.strings, tab)));
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final k = Skin.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([scope.playback, scope.source, scope.workspace.editTab]),
      builder: (context, _) {
        final s = scope.strings;
        final pb = scope.playback;
        final st = pb.state;
        final Widget body;
        ShowItem? shown;
        if (st.showPath == null || scope.editor == null) {
          body = _note(context, scope.editor == null ? s.editingOff : s.noShowToEdit);
        } else if (pb.multiSelected) {
          _id = null;
          body = _multi(context);
        } else {
          final item = _item(st);
          if (item == null) {
            body = _note(context, s.editPanelEmpty);
          } else {
            shown = item;
            _sync(item, st.show);
            body = switch (_tabFor(item)) {
              EditTabs.intermission => _intermission(context, item),
              EditTabs.playback => _playback(context, item),
              EditTabs.subtitles => _subtitlesTab(context, item),
              _ => _film(context, item),
            };
          }
        }
        return KitZone(
          // Ctrl+Tab and Ctrl+Shift+Tab also while a field of the panel has the keys (the screen's
          // own Ctrl+Tab is off in a text field).
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.tab, control: true): () => _step(1),
              const SingleActivator(LogicalKeyboardKey.tab, control: true, shift: true): () => _step(-1),
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 0.49.0 (item 21): the summary (the sentence, the Ready chip, the problems with links); 0.50.0: in the
                // tab row
                _tabRow(context, shown),
                ?_extra(context, shown),
                Expanded(
                  // Nothing scrolls in the Setup layout at 1366 x 768 and larger (layout_fit_test.dart);
                  // a panel made narrower or shorter than that scrolls rather than cuts.
                  // 0.50.0 (P16): a short panel (under 200 px: Setup at 1366 x 768 gives about 130) gets the compact
                  // Start and end ([ChoiceMenu] in place of the button rows).
                  child: LayoutBuilder(builder: (context, box) {
                    final tight = box.maxHeight < 200;
                    if (tight != _tight) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? setState(() => _tight = tight) : null);
                    return SingleChildScrollView(
                      key: const Key('edit-scroll'),
                      padding: EdgeInsets.fromLTRB(k.s.m, k.s.s, k.s.m, k.s.s),
                      child: KeyedSubtree(key: Key('edit-tab-body-${shown == null ? 'none' : _tabFor(shown)}'), child: body),
                    );
                  }),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// 0.49.0 (item 21): a problem's link: its tab here (Before the film is the window's: it opens there).
  void _goTo(ShowItem item, InspectorSection sec) {
    if (item.isIntermission) return _choose(EditTabs.intermission, say: true);
    switch (sec) {
      case InspectorSection.beforeFilm:
        unawaited(showInspectorWindow(context, item.id));
      case InspectorSection.subtitles:
        _choose(EditTabs.subtitles, say: true);
      case InspectorSection.startEnd || InspectorSection.intermission:
        _choose(EditTabs.playback, say: true);
      case InspectorSection.whatPlays || InspectorSection.sound:
        _choose(EditTabs.film, say: true);
    }
  }

  /// The next (+1) or previous (-1) tab, round.
  void _step(int delta) {
    final item = _item(_scope!.playback.state);
    if (item == null || _scope!.playback.multiSelected) return;
    final tabs = _tabsOf(item);
    final i = tabs.indexOf(_tabFor(item));
    _choose(tabs[(i + delta) % tabs.length], say: true);
  }

  Widget _note(BuildContext context, String text) {
    final k = Skin.of(context);
    return Padding(
      padding: EdgeInsets.all(k.s.xs),
      child: Text(text, key: const Key('edit-note'), style: k.text(k.t.body, k.c.textSecondary)),
    );
  }

  /// The row at the panel's top, as Resolve's Inspector: the item's name on the left, the tabs in the
  /// middle, Undo on the right. With several items selected: how many, no tabs.
  Widget _tabRow(BuildContext context, ShowItem? item) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final c = k.c;
    final pb = scope.playback;
    final src = scope.source;
    final heading = pb.multiSelected ? s.dy.several(pb.selectedIds.length) : (item == null ? '' : s.editingTitle(item));
    // SOURCE shows another film than the one edited: said in the heading's place, in amber, with a
    // button that selects SOURCE's film (0.17.0: in the tab row, so the tab keeps its room).
    final st = pb.state;
    final srcId = src.isOpen ? src.state.itemId : null;
    final srcIndex = srcId == null ? -1 : st.show.items.indexWhere((i) => i.id == srcId);
    final differs = item != null && !pb.multiSelected && srcIndex >= 0 && srcId != item.id;
    final tabs = item == null || pb.multiSelected ? const <String>[] : _tabsOf(item);
    return Container(
      height: 34,
      padding: EdgeInsets.symmetric(horizontal: k.s.m),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.border))),
      child: Row(
        children: [
          Expanded(
            child: differs
                ? Row(children: [
                    Expanded(
                      child: Tooltip(
                        message: s.editSourceShows(st.show.items[srcIndex].displayTitle),
                        excludeFromSemantics: true,
                        child: Semantics(
                          liveRegion: true,
                          label: s.editSourceShows(st.show.items[srcIndex].displayTitle),
                          child: Text(
                            s.editSourceShowsShort(st.show.items[srcIndex].displayTitle),
                            key: const Key('edit-source-differs'),
                            overflow: TextOverflow.ellipsis,
                            style: k.text(k.t.bodySmall, c.warning),
                          ),
                        ),
                      ),
                    ),
                    SkinButton(
                      focusable: true,
                      key: const Key('edit-source-film'),
                      label: '',
                      icon: Icons.swap_horiz_rounded,
                      tooltip: s.editSourceFilm,
                      semanticLabel: s.editSourceFilm,
                      size: ButtonSize.field,
                      padding: k.s.xs,
                      onPressed: () => pb.selectOnly(srcIndex),
                    ),
                  ])
                : item != null && !pb.multiSelected
                    // 0.50.0 (P16): the summary's line in the heading's place (the title is in its tooltip)
                    ? Semantics(
                        header: true,
                        label: heading,
                        child: InspectorSummary(item: item, compact: true, bare: true, onGoTo: (sec) => _goTo(item, sec)),
                      )
                    : Tooltip(
                    message: item != null && item.split != null ? '${s.partInfo(item)}\n${s.editPanelHint}' : s.editPanelHint,
                    excludeFromSemantics: true,
                    child: Semantics(
                      header: true,
                      liveRegion: true,
                      child: Text(
                        heading,
                        key: const Key('edit-heading'),
                        overflow: TextOverflow.ellipsis,
                        style: k.text(k.t.bodySmall, c.textSecondary),
                      ),
                    ),
                  ),
          ),
          if (tabs.isNotEmpty) _TabStrip(tabs: tabs, active: _tabFor(item!), onChoose: _choose, focusNode: _tabsFocus),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
              if (item != null && item.split != null && !pb.multiSelected) ...[
                Flexible(child: _allPartsToggle(item)),
                SizedBox(width: k.s.xs),
              ],
              // 0.49.0 (item 21): one Inspector: this button moves it to a window (the same content)
              if (item != null && !pb.multiSelected) ...[
                SkinButton(
                  focusable: true,
                  key: const Key('inspector-to-window'),
                  label: '',
                  icon: Icons.open_in_new_rounded,
                  tooltip: s.dy.toWindow,
                  semanticLabel: s.dy.toWindow,
                  padding: k.s.s,
                  onPressed: () => showInspectorWindow(context, item.id),
                ),
                SizedBox(width: k.s.xs),
              ],
              SkinButton(
                focusable: true,
                key: const Key('edit-undo'),
                label: '',
                icon: Icons.undo_rounded,
                keyHint: 'Ctrl+Z',
                tooltip: src.undoTitle == null ? s.undoEditHint(false) : '${s.pc.undoStep(src.undoTitle!)} (Ctrl+Z)',
                semanticLabel: src.undoTitle == null ? s.undoEditHint(false) : '${s.pc.undoStep(src.undoTitle!)} (Ctrl+Z)',
                padding: k.s.s,
                onPressed: src.canUndo ? () => runViewerAction(context, ViewerAction.undo) : null,
              ),
            ]),
          ),
        ],
      ),
    );
  }

  /// A problem not tied to a field (a refusal of a choice), under the tab row.
  Widget? _extra(BuildContext context, ShowItem? item) {
    final k = Skin.of(context);
    if (_problem == null) return null;
    return Padding(
      padding: EdgeInsets.fromLTRB(k.s.m, k.s.xs, k.s.m, 0),
      child: Semantics(
        liveRegion: true,
        child: Text(_problem!, key: const Key('edit-problem'), maxLines: 2, overflow: TextOverflow.ellipsis,
            style: k.text(k.t.bodySmall, k.c.danger)),
      ),
    );
  }

  /// [cells] in rows of six columns from 680 px (Setup's centre at 1366 px: every tab in two rows),
  /// else two, else one (a cell's span, in sixths, in its second value).
  Widget _grid(BuildContext context, List<(Widget, int)> cells) {
    final k = Skin.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        final cols = w >= 680 ? 6 : (w >= 400 ? 2 : 1);
        final gap = k.s.l;
        final cell = (w - gap * (cols - 1)) / cols;
        return Wrap(
          spacing: gap,
          runSpacing: k.s.s,
          children: [
            for (final (c, span) in cells)
              SizedBox(width: span >= cols ? w : (cols == 2 && span > 1 ? w : cell * span + gap * (span - 1)), child: c),
          ],
        );
      },
    );
  }

  InputDecoration _decoration(String label, _Field? f, {String? hint, String? helper, bool warn = false}) {
    final k = Skin.of(context);
    return InputDecoration(
      isDense: true,
      labelText: label,
      hintText: hint,
      helperText: helper,
      helperMaxLines: 1,
      helperStyle: warn ? k.text(k.t.label, k.c.warning) : null,
      errorText: f?.error,
      errorMaxLines: 3,
    );
  }

  /// A typed field: Enter keeps it (and gives the keys back), Esc puts the saved value back.
  Widget _text(String key, String label, {String? hint, String? tooltip, Widget? suffix, bool bare = false}) {
    final f = _f(key);
    final field = CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => _revert(f)},
      child: TextField(
        key: Key('edit-field-$key'),
        controller: f.controller,
        focusNode: f.focus,
        decoration: bare
            ? InputDecoration(isDense: true, hintText: hint, errorText: f.error, errorMaxLines: 3)
            : _decoration(label, f, hint: hint).copyWith(suffixIcon: suffix),
        onSubmitted: (_) => f.focus.unfocus(),
        onTapOutside: (_) {
          if (f.focus.hasFocus) f.focus.unfocus();
        },
        onChanged: (_) {
          if (f.error != null) setState(() => f.error = null);
        },
      ),
    );
    return tooltip == null ? field : Tooltip(message: tooltip, excludeFromSemantics: true, child: field);
  }

  /// GO or by itself, in a field's frame (a film's start, an intermission's end).
  Widget _goOrAuto<T>(String label, Key key, T go, T auto, T selected, String goWords, String autoWords, void Function(T) onChanged) {
    // 0.49.0 (item 31, fix 4): the shared toggles, in-field size, and the one wording of every window (Waits for GO /
    // Starts by itself).
    return InputDecorator(
      decoration: _decoration(label, null),
      child: ToggleRow<T>(
        key: key,
        size: ButtonSize.field,
        expand: true,
        segments: [
          ToggleSegment(value: go, label: goWords),
          ToggleSegment(value: auto, label: autoWords),
        ],
        selected: {selected},
        onSelectionChanged: (m) => onChanged(m.first),
      ),
    );
  }

  /// "Subtitles, sound and frame rate: for all N parts" (a part of a split film; on by default): a
  /// toggle in the tab row, so it shows on the Film and Subtitles tabs it acts on (0.17.0).
  Widget _allPartsToggle(ShowItem item) {
    final s = AppScope.of(context).strings;
    return SkinButton(
      focusable: true,
      key: const Key('edit-all-parts'),
      kind: ButtonKind.toggle,
      selected: _allParts,
      icon: Icons.link_rounded,
      label: s.partsAllShort(item.split!.of),
      tooltip: s.partsAll(item.split!.of),
      semanticLabel: s.partsAll(item.split!.of),
      size: ButtonSize.field,
      padding: Skin.of(context).s.s,
      onPressed: () => setState(() => _allParts = !_allParts),
    );
  }

  /// FILM: what plays and which part of it: the title, the film, the in and out points (typed or From
  /// SOURCE), the audio track and the frame rate.
  Widget _film(BuildContext context, ShowItem item) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final st = scope.playback.state;
    final onProjector = st.output == Output.film && st.item?.id == item.id;
    final src = scope.source;
    final inSource = src.isOpen && src.state.itemId == item.id;
    Widget fromSource(bool isIn) => SkinButton(
          focusable: true,
          key: Key('edit-from-source-${isIn ? 'in' : 'out'}'),
          label: s.setFromSourceShort,
          icon: Icons.input_rounded,
          size: ButtonSize.field,
          padding: Skin.of(context).s.s,
          tooltip: inSource ? s.setFromSourceHint(isIn) : s.setFromSourceOff,
          semanticLabel: inSource ? s.setFromSourceHint(isIn) : s.setFromSourceOff,
          onPressed: inSource ? () => isIn ? src.setIn() : src.setOut() : null,
        );
    // 0.39.0 (P12f): Film information (each field and where it came from, the credits, the intermission places)
    final from = titleAndSource(item);
    final info = item.film.isEmpty
        ? null
        : SkinButton(
            focusable: true,
            key: const Key('edit-film-info'),
            label: '',
            icon: Icons.info_outline_rounded,
            size: ButtonSize.field,
            padding: k.s.s,
            tooltip: from == null ? s.filmInfoButton : s.filmInfoTip(from.$1, from.$2),
            semanticLabel: from == null ? s.filmInfoButton : s.filmInfoTip(from.$1, from.$2),
            onPressed: () => showFilmInfo(context, item.id),
          );
    return _grid(context, [
      (_text(EditFields.title, s.title, hint: item.metaTitle ?? s.titleHint, suffix: info), 2),
      (
        InputDecorator(
          key: const Key('edit-film'),
          decoration: _decoration(s.film, null),
          child: Row(
            children: [
              // The film on the projector (or armed) cannot change: a lock in amber, the words in its
              // tooltip and for Narrator (0.17.0: no line under the field, so the tab keeps two rows).
              if (onProjector) ...[
                Tooltip(
                  key: const Key('edit-film-locked'),
                  message: s.filmLocked(st.armed),
                  excludeFromSemantics: true,
                  child: Semantics(label: s.filmLocked(st.armed), child: Icon(Icons.lock_rounded, size: 16, color: k.c.warning)),
                ),
                SizedBox(width: k.s.xs),
              ],
              Expanded(
                child: Tooltip(
                  message: onProjector ? '${s.filmLocked(st.armed)}\n${item.film}' : item.film,
                  child: Text(
                    item.film.isEmpty ? s.noFilmTitle : fileName(item.film),
                    overflow: TextOverflow.ellipsis,
                    style: k.text(k.t.body, onProjector ? k.c.warning : k.c.textPrimary),
                  ),
                ),
              ),
              SkinButton(
                  focusable: true,
                  key: const Key('edit-film-choose'),
                  label: s.choose,
                  size: ButtonSize.field,
                  onPressed: onProjector ? null : () => _pickFilm(item)),
            ],
          ),
        ),
        2,
      ),
      if (scope.workspace.state.userLevel.tech || _f(EditFields.aid).error != null) (_text(EditFields.aid, s.audioTrack, tooltip: s.audioTrackHint), 1),
      if (scope.workspace.state.userLevel.tech || _f(EditFields.fps).error != null) (_text(EditFields.fps, s.fps, hint: s.fpsHint, tooltip: s.fpsHint), 1),
      (_text(EditFields.inS, s.inPoint, hint: s.inNotSet, tooltip: s.timeHint, suffix: fromSource(true)), 2),
      (_text(EditFields.outS, s.outPoint, hint: s.outNotSet, tooltip: s.timeHint, suffix: fromSource(false)), 2),
      // 0.23.0 (P11l): the film's sound versions and subtitles (in the place of P11b's "no marks" note,
      // whose words stay in the From SOURCE buttons' tooltips: the tab keeps its two rows).
      (_tracksCell(context, item), 2),
    ]);
  }

  /// Sound and subtitles (P11l): the dialog's button and the item's state (not read, to confirm,
  /// confirmed, the film changed).
  Widget _tracksCell(BuildContext context, ShowItem item) {
    final scope = AppScope.of(context);
    final tk = scope.strings.tk;
    final k = Skin.of(context);
    final state = filmTracksState(tk, item, scope.playback.state.show);
    final rec = FilmTracksRecord.of(item);
    final tone = rec == null || !rec.confirmed || state == tk.stateChanged ? Tone.warning : Tone.success;
    final color = tone == Tone.success ? k.c.success : k.c.warning;
    // As the Film field: the frame named, the state inside, a button in the field (0.17.0's sizes).
    return InputDecorator(
      key: const Key('edit-film-tracks-field'),
      decoration: _decoration(tk.button, null),
      child: Row(children: [
        Expanded(
          child: Text(state ?? '', key: const Key('edit-film-tracks-state'), overflow: TextOverflow.ellipsis, style: k.text(k.t.body, color)),
        ),
        SkinButton(
          focusable: true,
          key: const Key('edit-film-tracks'),
          label: tk.open,
          tooltip: tk.buttonTip,
          semanticLabel: '${tk.button}: ${state ?? ''}. ${tk.buttonTip}',
          size: ButtonSize.field,
          onPressed: item.film.isEmpty ? null : () => showFilmTracks(context, item.id),
        ),
      ]),
    );
  }

  /// PLAYBACK: how it plays in the show: the end action, the start time with GO or by itself, the
  /// fades; a part's overlap and JOIN PARTS; Auto-play all (the whole list's end actions).
  Widget _playback(BuildContext context, ShowItem item) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final st = scope.playback.state;
    final overlap = partOverlap(item);
    final canEdit = scope.editor != null && st.showPath != null;
    final autoPlay = Padding(
      padding: EdgeInsetsDirectional.only(start: k.s.xl),
      child: SkinButton(
        focusable: true,
        key: const Key('edit-auto-play'),
        label: s.autoPlayButton,
        icon: actionIcon(PlayerAction.autoPlayAll),
        tooltip: s.autoPlayHint,
        semanticLabel: '${s.autoPlayButton}. ${s.autoPlayHint}',
        onPressed: canEdit && st.show.items.length > 1 ? () => runEditorAction(context, PlayerAction.autoPlayAll) : null,
      ),
    );
    // 0.49.0 (item 21): few choices as buttons with the playlist's words; easy time typing; the fades as one sentence
    final dy = s.dy;
    final tech = scope.workspace.state.userLevel.tech;
    final pending = _pendingStart?.$1 == item.id ? _pendingStart!.$2 : null;
    final choice = pending ?? startChoiceOf(item.startAt?.toString(), item.startMode.json);
    final at = item.startAt;
    final holding = st.show.holdingPicture != null || st.show.slideOn;
    Future<void> chooseStart(StartChoice c) async {
      if (c == StartChoice.byHand) {
        setState(() => _pendingStart = null);
        await _commitDraft(item, dy.howStarts, 'start_at', (d) => d
          ..set('start_at', null)
          ..set('start_mode', deleteKey));
      } else if (at == null) {
        // the time first: the field takes the keys
        setState(() => _pendingStart = (item.id, c));
        WidgetsBinding.instance.addPostFrameCallback((_) => _f(EditFields.startAt).focus.requestFocus());
      } else {
        await _commitDraft(item, dy.howStarts, 'start_mode', (d) => d.set('start_mode', c == StartChoice.byItself ? StartMode.auto.json : deleteKey));
      }
    }

    final end = item.endAction;
    // 0.56.4 (D5, F28, our card of 2026-11-18): the three ways at every level, the timed GO (armed on time, a
    // person starts it: the safest for a festival day) before "by itself"
    final startChoices = [
      (StartChoice.byHand, dy.byHand),
      (StartChoice.goAtTime, dy.goAtTime),
      (StartChoice.byItself, dy.byItself),
    ];
    final endChoices = [
      for (final a in const [EndAction.holding, EndAction.cueNext, EndAction.next, EndAction.black]) (a, dy.endChoice(a)),
      if (tech || end == EndAction.hold) (EndAction.hold, dy.endChoice(EndAction.hold)),
    ];
    if (_tight) {
      // 0.50.0 (P16): the short panel: each question a field with its choices in a menu, everything flowing in as few
      // rows as the width allows; the gets-ready sentence and a part's words in tooltips (the window has them in full).
      final ready = at == null ? null : dy.getsReadyAt(armClock(at, st.show.schedule.armMin).toString(), holding: holding);
      return Wrap(
        spacing: k.s.l,
        runSpacing: k.s.s,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ChoiceMenu<StartChoice>(key: const Key('edit-start-mode'), question: dy.howStarts, choices: startChoices, selected: choice, onChanged: chooseStart),
          if (choice != StartChoice.byHand)
            SizedBox(width: 150, child: _text(EditFields.startAt, dy.atTime, hint: dy.timeHint, tooltip: ready == null ? dy.timeHint : '${dy.timeHint}\n$ready')),
          ChoiceMenu<EndAction>(
            key: ValueKey('edit-end-action-${item.id}-${end.json}'),
            question: dy.whatAtEnd,
            choices: endChoices,
            selected: end,
            onChanged: (a) => _commitDraft(item, dy.whatAtEnd, 'end_action', (d) => d.set('end_action', a.json)),
          ),
          // (the fades as two short fields here; the sentence "Fade the picture in N s and out N s" in their tooltip)
          SizedBox(width: 120, child: _text(EditFields.fadeIn, s.fadeInField, tooltip: '${dy.fadeIn} ... ${dy.fadeOut} ... ${dy.seconds}\n${s.fadeHint}')),
          SizedBox(width: 120, child: _text(EditFields.fadeOut, s.fadeOutField, tooltip: '${dy.fadeIn} ... ${dy.fadeOut} ... ${dy.seconds}\n${s.fadeHint}')),
          if (overlap != null) SizedBox(width: 150, child: _text(EditFields.overlap, s.overlapLabel, tooltip: s.overlapHint)),
          if (_canJoin(st.show.items, item))
            SkinButton(
              focusable: true,
              key: const Key('edit-join'),
              label: s.joinButton,
              icon: actionIcon(PlayerAction.joinParts),
              keyHint: keyLabel(PlayerAction.joinParts),
              tooltip: item.split == null ? null : s.partInfo(item),
              onPressed: () => runIntermissionAction(context, PlayerAction.joinParts),
            ),
          SkinButton(
            focusable: true,
            key: const Key('edit-auto-play'),
            label: '',
            icon: actionIcon(PlayerAction.autoPlayAll),
            tooltip: '${s.autoPlayButton}: ${s.autoPlayHint}',
            semanticLabel: '${s.autoPlayButton}. ${s.autoPlayHint}',
            onPressed: canEdit && st.show.items.length > 1 ? () => runEditorAction(context, PlayerAction.autoPlayAll) : null,
          ),
        ],
      );
    }
    return _grid(context, [
      (
        ChoiceQuestion(
          question: dy.howStarts,
          child: ChoiceWrap<StartChoice>(
            key: const Key('edit-start-mode'),
            size: ButtonSize.field,
            focusable: true,
            choices: startChoices,
            selected: choice,
            onChanged: chooseStart,
          ),
        ),
        3,
      ),
      if (choice != StartChoice.byHand)
        (
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _text(EditFields.startAt, dy.atTime, hint: dy.timeHint, tooltip: dy.timeHint),
            if (at != null)
              Padding(
                padding: EdgeInsets.only(top: k.s.xxs),
                child: Text(dy.getsReadyAt(armClock(at, st.show.schedule.armMin).toString(), holding: holding),
                    key: const Key('edit-gets-ready'), maxLines: 2, overflow: TextOverflow.ellipsis, style: k.text(k.t.caption, k.c.textSecondary)),
              ),
          ]),
          3,
        ),
      (
        ChoiceQuestion(
          question: dy.whatAtEnd,
          child: ChoiceWrap<EndAction>(
            key: ValueKey('edit-end-action-${item.id}-${end.json}'),
            size: ButtonSize.field,
            focusable: true,
            choices: endChoices,
            selected: end,
            onChanged: (a) => _commitDraft(item, dy.whatAtEnd, 'end_action', (d) => d.set('end_action', a.json)),
          ),
        ),
        6,
      ),
      (
        Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: k.s.s, runSpacing: k.s.xs, children: [
          Text(dy.fadeIn, style: k.text(k.t.body, k.c.textPrimary)),
          SizedBox(width: 72, child: _text(EditFields.fadeIn, s.fadeInField, tooltip: s.fadeHint, bare: true)),
          Text(dy.fadeOut, style: k.text(k.t.body, k.c.textPrimary)),
          SizedBox(width: 72, child: _text(EditFields.fadeOut, s.fadeOutField, tooltip: s.fadeHint, bare: true)),
          Text(dy.seconds, style: k.text(k.t.body, k.c.textPrimary)),
          // 0.50.0 (P16): Auto-play all on the fades' line where it has room (one row less: nothing scrolls in Setup
          // at 1920 x 1080)
          autoPlay,
        ]),
        6,
      ),
      if (overlap != null) (_text(EditFields.overlap, s.overlapLabel, tooltip: s.overlapHint), 1),
      if (_canJoin(st.show.items, item))
        (
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: SkinButton(
              focusable: true,
              key: const Key('edit-join'),
              label: s.joinButton,
              icon: actionIcon(PlayerAction.joinParts),
              keyHint: keyLabel(PlayerAction.joinParts),
              onPressed: () => runIntermissionAction(context, PlayerAction.joinParts),
            ),
          ),
          1,
        ),
      if (item.split != null)
        (
          Tooltip(
            message: s.partInfo(item),
            excludeFromSemantics: true,
            child: Text(s.partInfo(item), key: const Key('edit-part-info'), maxLines: 2, overflow: TextOverflow.ellipsis,
                style: k.text(k.t.bodySmall, k.c.accentForeground)),
          ),
          2,
        ),
    ]);
  }

  bool _canJoin(List<ShowItem> items, ShowItem it) {
    final sp = it.split;
    return sp != null && items.any((x) => x.split?.group == sp.group && x.split?.part == sp.part + 1);
  }

  /// SUBTITLES: the files (add, remove), the film's own tracks, the bottom and top tracks with their
  /// offsets; the files on the left, the tracks on the right.
  Widget _subtitlesTab(BuildContext context, ShowItem item) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final d = ItemDraft(item, cueTargets: scope.playback.state.show.cueTargets);
    final subs = d.subtitles;
    final secondary = k.text(k.t.bodySmall, k.c.textSecondary);
    final t = _tracks;
    final tracks = t?.tracks ?? const <FilmSubTrack>[];
    Widget track(SubRole r) {
      final current = d.trackChoice(r);
      final items = subChoiceItems(s, d, r, current, tracks);
      return DropdownButtonFormField<SubChoice>(
        key: ValueKey('edit-${r.json}-${item.id}-${subs.length}-${tracks.length}-$current'),
        initialValue: current,
        isExpanded: true,
        icon: const DropArrow(),
        decoration: _decoration(s.trackLabel(r), null),
        items: items,
        onChanged: items.length < 2
            ? null
            : (v) => _commitDraft(item, s.trackLabel(r), r.json, (d) => d.setTrackChoice(r, v ?? const SubChoice.none())),
      );
    }

    final files = InputDecorator(
      decoration: _decoration(s.subtitleFilesLabel, null),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < subs.length; i++)
            SizedBox(
              height: 28,
              child: Row(
                children: [
                  SizedBox(width: 20, child: Text('${i + 1}', style: secondary)),
                  Expanded(
                    child: Tooltip(message: subs[i], child: Text(fileName(subs[i]), overflow: TextOverflow.ellipsis)),
                  ),
                  SkinButton(
                    focusable: true,
                    key: Key('edit-sub-remove-$i'),
                    label: '',
                    icon: Icons.close_rounded,
                    padding: k.s.xs,
                    size: ButtonSize.field,
                    tooltip: '${s.remove} ${fileName(subs[i])}',
                    semanticLabel: '${s.remove} ${fileName(subs[i])}',
                    onPressed: () => _commitDraft(item, s.subtitleFilesLabel, 'subtitles', (d) => d.removeSubtitle(i)),
                  ),
                ],
              ),
            ),
          Row(
            children: [
              Expanded(
                child: Text(
                  _reading
                      ? s.filmTracksReading
                      : [if (subs.isEmpty) s.noSubtitles, if (t != null && t.tracks.isNotEmpty) s.filmTracksCount(t.tracks.length)].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: secondary,
                ),
              ),
              if (t != null && (t.notRead || t.error != null))
                Padding(
                  padding: EdgeInsets.only(right: k.s.xs),
                  child: SkinButton(
                    focusable: true,
                    key: const Key('edit-read-tracks'),
                    label: s.readFilmTracks,
                    size: ButtonSize.field,
                    onPressed: _reading ? null : () => _readTracks(item, ask: true),
                  ),
                ),
              SkinButton(focusable: true, key: const Key('edit-sub-add'), label: s.addSubtitles, size: ButtonSize.field, onPressed: () => _addSubtitles(item)),
            ],
          ),
        ],
      ),
    );
    final gap = k.s.l;
    // 0.49.0 (item 21): the subtitles by language with Earlier / Later (0.1 s, Shift 1 s) and the current shift; the
    // typed offsets at the Technician level
    final tech = scope.workspace.state.userLevel.tech;
    String? lang(SubRole r) {
      final c = subtitleLanguageCode(d, r, item);
      return c == null ? null : languageWords(s, c);
    }

    Future<void> shift(SubRole r, double x) =>
        _commitDraft(item, s.subOffsetLabel(r), r.json, (dd) => dd.setTrackDelay(r, ((dd.trackDelay(r) + x) * 10).round() / 10));
    final trackRows = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final r in SubRole.values) ...[
          if (r != SubRole.values.first) SizedBox(height: k.s.s),
          if (tech || _f(r == SubRole.bottom ? EditFields.bottomDelay : EditFields.topDelay).error != null)
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(flex: 2, child: track(r)),
              SizedBox(width: gap),
              Expanded(
                child: _text(r == SubRole.bottom ? EditFields.bottomDelay : EditFields.topDelay, s.subOffsetLabel(r), tooltip: s.subOffsetHint),
              ),
            ])
          else ...[
            track(r),
            SizedBox(height: k.s.xxs),
            SubShiftRow(role: r, language: lang(r), shift: d.trackDelay(r), size: ButtonSize.field, onShift: (x) => shift(r, x)),
          ],
        ],
      ],
    );
    return LayoutBuilder(
      builder: (context, box) => box.maxWidth >= 680
          ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: files),
              SizedBox(width: gap),
              Expanded(child: trackRows),
            ])
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [files, SizedBox(height: k.s.s), trackRows]),
    );
  }

  /// INTERMISSION (P11c), an intermission's one tab: its title, length, how it ends, its house music
  /// and level.
  Widget _intermission(BuildContext context, ShowItem item) {
    final s = AppScope.of(context).strings;
    final k = Skin.of(context);
    final c = item.intermission ?? const IntermissionConfig();
    final music = c.music;
    final picture = c.picture;
    // 0.45.1 (P12o): the player's own holding slide (an example template's entry) is never missing
    final picMissing =
        picture != null && !isPlayerPicture(picture) && !File(AppScope.of(context).playback.state.show.resolve(picture)).existsSync();
    final audio = AppScope.of(context).playback.state.show.audio;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _grid(context, [
          (_text(EditFields.title, s.title, tooltip: s.intermissionTitleHint), 2),
          (_text(EditFields.minutes, s.intermissionMinutes, tooltip: s.intermissionMinutesHint), 1),
          (
            _goOrAuto<IntermissionEnd>(s.intermissionEndLabel, const Key('edit-intermission-end'), IntermissionEnd.go, IntermissionEnd.auto,
                c.end, s.intermissionEndGo, s.intermissionEndAuto, (e) => _commitIntermission(item, s.intermissionEndLabel, (c) => c.copyWith(end: e))),
            2,
          ),
          if (music != null) (_text(EditFields.level, s.intermissionLevel), 1),
          // 0.45.1 (P12o): worded by where the sound goes now; what happens to it in the tooltip
          (
            Tooltip(
              message: s.intermissionMusicHintFor(audio),
              child: InputDecorator(
                key: const Key('edit-music'),
                decoration: _decoration(s.intermissionMusicFor(audio), null),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        music == null ? s.intermissionSilence : fileName(music),
                        overflow: TextOverflow.ellipsis,
                        style: k.text(k.t.body, music == null ? k.c.textSecondary : k.c.textPrimary),
                      ),
                    ),
                    SkinButton(focusable: true, key: const Key('edit-music-choose'), label: s.choose, size: ButtonSize.field, onPressed: () => _pickMusic(item)),
                    if (music != null) ...[
                      SizedBox(width: k.s.xs),
                      SkinButton(
                        focusable: true,
                        key: const Key('edit-music-clear'),
                        label: s.intermissionSilenceButton,
                        size: ButtonSize.field,
                        onPressed: () => _commitIntermission(item, s.intermissionMusicFor(audio), (c) => c.copyWith(music: null)),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            3,
          ),
          // 0.44.0 (P12m): its own picture instead of the intermission slide ("Back at" and the countdown over it;
          // the slide's note in the tooltip)
          (
            Tooltip(
              message: '${s.intermissionPictureHint}.\n${s.intermissionEditorNote}',
              excludeFromSemantics: true,
              child: InputDecorator(
                key: const Key('edit-picture'),
                decoration: _decoration(s.intermissionPicture, null,
                    helper: picMissing ? s.intermissionPictureMissing : null, warn: picMissing),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        picture == null
                            ? s.intermissionPictureNone
                            : (isPlayerPicture(picture) ? s.intermissionPictureHolding : fileName(picture)),
                        overflow: TextOverflow.ellipsis,
                        style: k.text(k.t.body, picture == null ? k.c.textSecondary : (picMissing ? k.c.warning : k.c.textPrimary)),
                      ),
                    ),
                    SkinButton(
                        focusable: true, key: const Key('edit-picture-choose'), label: s.choose, size: ButtonSize.field, onPressed: () => _pickPicture(item)),
                    if (picture != null) ...[
                      SizedBox(width: k.s.xs),
                      SkinButton(
                        focusable: true,
                        key: const Key('edit-picture-clear'),
                        label: s.intermissionPictureSlideButton,
                        size: ButtonSize.field,
                        onPressed: () => _commitIntermission(item, s.intermissionPicture, (c) => c.copyWith(picture: null)),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            3,
          ),
        ]),
      ],
    );
  }

  /// Several items selected: their end action at once.
  Widget _multi(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final pb = scope.playback;
    final show = pb.state.show;
    final ids = pb.selectedIds.toSet();
    final chosen = [
      for (final it in show.items)
        if (ids.contains(it.id)) it,
    ];
    final films = [
      for (final it in chosen)
        if (!it.isIntermission) it,
    ];
    final inter = chosen.length - films.length;
    final actions = {for (final it in films) it.endAction};
    final common = actions.length == 1 ? actions.first : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          chosen.map((it) => it.displayTitle).join(' · '),
          key: const Key('edit-multi-titles'),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: k.text(k.t.bodySmall, k.c.textSecondary),
        ),
        SizedBox(height: k.s.s),
        if (films.isNotEmpty)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: SizedBox(
              width: 480,
              child: DropdownButtonFormField<EndAction>(
                key: ValueKey('edit-multi-end-${common?.json}-${ids.length}'),
                focusNode: _multiFocus,
                initialValue: common,
                isExpanded: true,
                icon: const DropArrow(),
                hint: Text(s.multiMixed),
                decoration: _decoration(s.multiEndAction, null),
                items: [
                  for (final a in EndAction.values)
                    DropdownMenuItem(
                      value: a,
                      child: Text(s.endActionLong(a), overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (a) {
                  if (a != null) unawaited(setEndActions(context, a));
                },
              ),
            ),
          ),
        if (inter > 0)
          Padding(
            padding: EdgeInsets.only(top: k.s.xs),
            child: Text(s.multiIntermissions(inter), style: k.text(k.t.bodySmall, k.c.textSecondary)),
          ),
        SizedBox(height: k.s.s),
        Text(s.multiHint, maxLines: 3, overflow: TextOverflow.ellipsis, style: k.text(k.t.bodySmall, k.c.textSecondary)),
      ],
    );
  }
}

/// The tab row's tabs, as Resolve's Inspector draws them: the names side by side, the one in use
/// bright and underlined. A click chooses a tab (it never keeps the focus); Tab reaches the row as
/// one stop of the panel, where Left and Right (Home, End) choose and Space or Enter do nothing else.
/// Narrator reads each tab's name, its place and which one is selected.
class _TabStrip extends StatelessWidget {
  const _TabStrip({required this.tabs, required this.active, required this.onChoose, required this.focusNode});

  final List<String> tabs;
  final String active;
  final void Function(String tab, {bool say}) onChoose;
  final FocusNode focusNode;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).strings;
    final k = Skin.of(context);
    final c = k.c;
    final i = tabs.indexOf(active);
    return Focus(
      focusNode: focusNode,
      onKeyEvent: (node, e) {
        if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
        final key = e.logicalKey;
        String? to;
        if (key == LogicalKeyboardKey.arrowRight) to = tabs[(i + 1) % tabs.length];
        if (key == LogicalKeyboardKey.arrowLeft) to = tabs[(i - 1 + tabs.length) % tabs.length];
        if (key == LogicalKeyboardKey.home) to = tabs.first;
        if (key == LogicalKeyboardKey.end) to = tabs.last;
        if (to != null) {
          onChoose(to, say: true);
          return KeyEventResult.handled;
        }
        // Space and Enter on the row: nothing (never GO or a cue from here).
        if (key == LogicalKeyboardKey.space || key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) {
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: ListenableBuilder(
        listenable: focusNode,
        builder: (context, _) => Semantics(
          container: true,
          label: s.editTabsLabel,
          hint: s.editTabsHint,
          explicitChildNodes: true,
          child: Container(
            key: const Key('edit-tabs'),
            decoration: BoxDecoration(
              border: focusNode.hasFocus ? Border.all(color: c.focusRing, width: 2) : null,
              borderRadius: BorderRadius.circular(k.r.s),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var j = 0; j < tabs.length; j++)
                  Semantics(
                    button: true,
                    selected: j == i,
                    label: s.editTabSemantics(_tabName(s, tabs[j]), j + 1, tabs.length),
                    excludeSemantics: true,
                    child: InkWell(
                      key: Key('edit-tab-${tabs[j]}'),
                      canRequestFocus: false,
                      onTap: j == i ? null : () => onChoose(tabs[j]),
                      child: Container(
                        height: 32,
                        alignment: Alignment.center,
                        padding: EdgeInsets.symmetric(horizontal: k.s.l),
                        decoration: BoxDecoration(
                          border: Border(bottom: BorderSide(color: j == i ? c.accentForeground : Colors.transparent, width: 2)),
                        ),
                        child: Text(
                          _tabName(s, tabs[j]),
                          style: k.text(k.t.body, j == i ? c.textPrimary : c.textSecondary),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}


/// 0.49.0 (item 21): a tab's name in plain words (What plays, Start and end, Subtitles, Intermission).
String _tabName(AppStrings s, String tab) => switch (tab) {
      EditTabs.playback => s.dy.section(InspectorSection.startEnd),
      EditTabs.subtitles => s.dy.section(InspectorSection.subtitles),
      EditTabs.intermission => s.dy.section(InspectorSection.intermission),
      _ => s.dy.section(InspectorSection.whatPlays),
    };
