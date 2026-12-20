// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The item editor (P3b, the design notes of the player "Playlist editing"): every key of one playlist item in
/// one dialog, checked with the loader's rules as the operator types; Save writes only the keys that
/// changed. While its film is on the projector (or armed) the film cannot change.
///
/// 0.28.0 (P11t, a request of 2026-10-06): the Edit film window has the Settings window's
/// look and structure (ui/grouped_window.dart): the groups Film, Sound, Subtitles, Playback and
/// Intermission on the left, the chosen group's fields on the right in headed sections, a reset per
/// group, Cancel (Esc) and Save (Ctrl+S), BLACKOUT in reach. Every field of the dialog before is
/// kept, each in one group ([_ItemEditorState.groupKeys]).
library;

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../l10n/playlist_strings.dart';
import '../../l10n/strings.dart';
import '../../theme/skin.dart';
import '../../ui/grouped_window.dart';
import '../../ui/toggle_row.dart';
import '../../workspace/arrange.dart' show announce;
import '../intermission/intermission_editor.dart';
import '../safety/confirm.dart';
import '../settings/settings_model.dart' show SettingHome;
import '../settings/settings_window.dart' show HomeChip;
import '../shortcuts/action_runner.dart';
import 'edit_commands.dart';
import 'editor_frame.dart';
import 'film_tracks_dialog.dart';
import 'inspector_switch.dart';
import 'inspector_window.dart';

/// The item editor; for an intermission item (P11c) the intermission's own editor.
Future<void> showItemEditor(BuildContext context, String id) {
  // 0.49.0 (P15, item 21): the one Inspector "as drawn", behind its off switch
  if (inspectorAsDrawn) return showInspectorWindow(context, id);
  final item = AppScope.of(context).playback.state.show.items.where((it) => it.id == id).firstOrNull;
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => item != null && item.isIntermission ? IntermissionEditor(id: id) : ItemEditor(id: id),
  );
}

/// The keys the parts of a split film share (P11c): a change to one part is offered for all.
const sharedPartKeys = {'subtitles', 'sub_bottom', 'sub_top', 'aid', 'fps'};

class ItemEditor extends StatefulWidget {
  const ItemEditor({super.key, required this.id});

  /// The item's id (its place may change while the dialog is open).
  final String id;

  @override
  State<ItemEditor> createState() => _ItemEditorState();
}

class _ItemEditorState extends State<ItemEditor> {
  ItemDraft? _draft;
  ShowItem? _item;
  final _title = TextEditingController();
  final _start = TextEditingController();
  final _preShowLength = TextEditingController();
  final _in = TextEditingController();
  final _out = TextEditingController();
  final _fps = TextEditingController();
  final _aid = TextEditingController();
  final _fadeIn = TextEditingController();
  final _fadeOut = TextEditingController();

  /// P11t: the group shown, the group list's focus, the title's (it takes the keys at the start),
  /// the pane's scroll.
  EditGroup _group = EditGroup.film;
  final _listFocus = FocusNode(debugLabel: 'edit-film-groups');
  final _titleFocus = FocusNode(debugLabel: 'edit-film-title');
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _draft != null) _titleFocus.requestFocus();
    });
  }

  /// The tracks' offsets (0.17.0), and which one is not a number (the dialog then cannot save).
  final _delays = {SubRole.bottom: TextEditingController(), SubRole.top: TextEditingController()};
  final _badDelay = <SubRole>{};

  /// A refusal, or problems of the whole file after a save; shown above the buttons.
  List<String> _saveProblems = const [];
  bool _saving = false;

  /// The film's own subtitle tracks (P10), for the film path in [_tracksFor]; null while reading.
  FilmTracks? _tracks;
  String? _tracksFor;
  bool _reading = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_draft != null) return;
    _init();
  }

  /// The draft and the fields from the item as the show has it now.
  void _init() {
    final show = AppScope.of(context).playback.state.show;
    final items = show.items;
    final item = items.where((it) => it.id == widget.id).firstOrNull;
    if (item == null) return;
    _item = item;
    final d = ItemDraft(item, cueTargets: show.cueTargets);
    _draft = d;
    _fill(d);
    _tracksFor = '';
    Future.microtask(_readTracks);
  }

  /// The text fields from the draft.
  void _fill(ItemDraft d) {
    _badDelay.clear();
    _title.text = '${d['title'] ?? ''}';
    _start.text = '${d['start_at'] ?? ''}';
    final ps = d['pre_show'];
    _preShowLength.text = ps is Map && ps['length_min'] != null ? '${ps['length_min']}' : '';
    _in.text = d['in_s'] is num ? FilmTime.format((d['in_s'] as num).toDouble()) : '';
    _out.text = d['out_s'] is num ? FilmTime.format((d['out_s'] as num).toDouble()) : '';
    _fps.text = d['fps'] == null ? '' : '${d['fps']}';
    _aid.text = '${d['aid'] ?? 1}';
    _fadeIn.text = d['fade_in_s'] == null ? '' : '${d['fade_in_s']}';
    _fadeOut.text = d['fade_out_s'] == null ? '' : '${d['fade_out_s']}';
    for (final r in SubRole.values) {
      final v = d.trackDelay(r);
      _delays[r]!.text = v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';
    }
  }

  /// Reads the film's own subtitle tracks (P10) for the draft's film; [ask] = the operator's button
  /// (also while a film is on the projector).
  Future<void> _readTracks({bool ask = false}) async {
    if (!mounted) return;
    final scope = AppScope.of(context);
    final ed = scope.editor;
    final film = '${_draft?['film'] ?? ''}';
    if (ed == null || film.isEmpty) {
      setState(() => _tracksFor = null);
      return;
    }
    final path = scope.playback.state.show.resolve(film);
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

  @override
  void dispose() {
    for (final c in [_title, _start, _preShowLength, _in, _out, _fps, _aid, _fadeIn, _fadeOut, ..._delays.values]) {
      c.dispose();
    }
    _listFocus.dispose();
    _titleFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _set(String key, Object? value) => setState(() {
        _draft!.set(key, value);
        _saveProblems = const [];
      });

  /// The problem of [key]: the draft's, else the last save's.
  String? _problem(String key) {
    final s = AppScope.of(context).strings;
    final p = _draft!.problemFor(key);
    if (p != null) return _forField(s, key, p);
    for (final q in _saveProblems) {
      final short = q.replaceFirst(RegExp(r'^items\[\d+\]\.'), '');
      if (short.startsWith('$key:') || short.startsWith('$key.') || short.startsWith('$key[')) return _forField(s, key, short);
    }
    return null;
  }

  /// 0.49.0 (item 31, the design audit's fix 10): a problem under its own field never shows the file's key
  /// (`start_at: "21:7" must be ...`): the start time says how to write it; the others lose the key in front.
  static String _forField(AppStrings s, String key, String p) {
    if (key == 'start_at') return s.startTimeProblem;
    return s.showProblem(p).replaceFirst(RegExp('^${RegExp.escape(key)}[^:]{0,24}: '), '');
  }

  Future<void> _pickFilm() async {
    final files = await AppScope.of(context).editor!.pickFiles(PickKind.films);
    if (files.isEmpty) return;
    _set('film', files.first);
    // P11l: another film's sound and subtitles are read again after the save.
    if (_item?.extra.containsKey('film_tracks') ?? false) _set('film_tracks', deleteKey);
    _tracks = null;
    await _readTracks();
  }

  /// P11l: Sound and subtitles on top of this dialog (only without unsaved changes: it writes the
  /// item itself), then the fields from the item again.
  Future<void> _filmTracks() async {
    await showFilmTracks(context, widget.id);
    if (!mounted) return;
    setState(() {
      _draft = null;
      _init();
    });
  }

  Future<void> _addSubtitles() async {
    final files = await AppScope.of(context).editor!.pickFiles(PickKind.subtitles, multiple: true);
    if (files.isEmpty) return;
    setState(() => _draft!.addSubtitles(files));
  }

  void _cancel() => Navigator.of(context).pop();

  Future<void> _save() async {
    final d = _draft!;
    if (_saving || d.problems.isNotEmpty || _badDelay.isNotEmpty) return;
    final changes = d.changes;
    if (changes.isEmpty) return _cancel();
    final scope = AppScope.of(context);
    setState(() {
      _saving = true;
      _saveProblems = const [];
    });
    try {
      // P11c: the parts of a split film play the same film: a change of its subtitles or its sound
      // is offered for every part (the operator's choice: this part alone stays possible).
      final split = _item!.split;
      final shared = {for (final e in changes.entries) if (sharedPartKeys.contains(e.key)) e.key: e.value};
      final others = split == null
          ? const <ShowItem>[]
          : [for (final it in scope.playback.state.show.items) if (it.id != widget.id && it.split?.group == split.group) it];
      var all = false;
      if (shared.isNotEmpty && others.isNotEmpty && mounted) {
        final s = scope.strings;
        all = await askYesNo(context,
            title: s.linkedAskTitle(split!.title), body: s.linkedAskBody(others.length + 1), yes: s.linkedAskAll, no: s.linkedAskOne);
      }
      await scope.editor!.apply(EditItem(widget.id, changes));
      if (all) {
        for (final o in others) {
          await scope.editor!.apply(EditItem(o.id, shared));
        }
      }
      scope.playback.message = all ? scope.strings.linkedSaved(others.length + 1) : scope.strings.saved;
      if (mounted) {
        final nav = Navigator.of(context);
        nav.pop();
        // P11l: another film: its sound and subtitles read and proposed (the dialog opens).
        if (changes.containsKey('film') && nav.context.mounted) await proposeForNewItems(nav.context, [widget.id]);
      }
    } on EngineRefused catch (e) {
      if (mounted) setState(() => _saveProblems = [scope.strings.msg(e.msg)]);
    } on ShowFileException catch (e) {
      if (mounted) setState(() => _saveProblems = e.problems);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // ---- 0.28.0 (P11t): the groups, as the Settings window's ------------------------------------------

  /// The keys of each group (its dot when changed, its mark when a key has a problem, its reset).
  static const groupKeys = {
    EditGroup.film: ['title', 'film', 'in_s', 'out_s', 'fps'],
    EditGroup.sound: ['aid'],
    EditGroup.subtitles: ['subtitles', 'sub_bottom', 'sub_top'],
    EditGroup.playback: ['end_action', 'start_at', 'start_mode', 'pre_show'],
    EditGroup.intermission: ['fade_in_s', 'fade_out_s'],
  };

  bool _groupChanged(ItemDraft d, EditGroup g) => groupKeys[g]!.any(d.changes.containsKey);

  bool _groupProblem(ItemDraft d, EditGroup g) =>
      groupKeys[g]!.any((k) => _problem(k) != null) || (g == EditGroup.subtitles && _badDelay.isNotEmpty);

  void _choose(int i, {bool say = false}) {
    final g = EditGroup.values[i];
    if (g == _group) return;
    setState(() => _group = g);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (say) {
      final s = AppScope.of(context).strings;
      announce(context, '${s.pl.groupName(g)}. ${s.pl.groupHint(g)}');
    }
  }

  /// [_group]'s settings as a new film has them (the film file and the subtitle files stay; the end
  /// action from Settings > Playing films); written at Save.
  void _reset() {
    final d = _draft!;
    final scope = AppScope.of(context);
    setState(() {
      switch (_group) {
        // (as the file writes a new film: the keys it always has as null, the others left out)
        case EditGroup.film:
          for (final k in ['title', 'in_s', 'out_s']) {
            d.set(k, null);
          }
          d.set('fps', deleteKey);
        case EditGroup.sound:
          d.set('aid', deleteKey);
        case EditGroup.subtitles:
          d.set('sub_bottom', deleteKey);
          d.set('sub_top', deleteKey);
          _badDelay.clear();
        case EditGroup.playback:
          d.set('end_action', scope.workspace.state.newItems.endAction.json);
          d.set('start_at', null);
          d.set('start_mode', deleteKey);
        case EditGroup.intermission:
          d.set('fade_in_s', deleteKey);
          d.set('fade_out_s', deleteKey);
      }
      _fill(d);
      _saveProblems = const [];
    });
    final s = scope.strings;
    announce(context, s.se.resetGroup(s.pl.groupName(_group)));
  }

  /// JOIN PARTS or an intermission after this film (they act at once on the show, Ctrl+Z undoes
  /// them), then the fields from the item again.
  Future<void> _actNow(PlayerAction a) async {
    final scope = AppScope.of(context);
    final i = scope.playback.state.show.items.indexWhere((it) => it.id == widget.id);
    if (i < 0) return;
    scope.playback.selectOnly(i);
    await runAction(context, a);
    if (!mounted) return;
    setState(() {
      _draft = null;
      _init();
    });
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final d = _draft;
    if (d == null) {
      return EditorFrame(title: s.nothingSelected, onSave: _cancel, onCancel: _cancel, saveLabel: s.close, children: const []);
    }
    return ListenableBuilder(
      listenable: scope.playback,
      builder: (context, _) {
        final unmapped = [
          for (final p in _saveProblems)
            if (!RegExp(r'^items\[\d+\]\.').hasMatch(p) || _problemKeyUnknown(p)) s.showProblem(p),
        ];
        const all = EditGroup.values;
        final g = _group;
        final onProjector = _onProjector(scope);
        return GroupedWindow(
          keyPrefix: 'edit-film',
          icon: Icons.movie_edit,
          title: s.pl.windowTitle,
          headerExtra: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Text(s.editTitle(_item!),
                  key: const Key('edit-film-name'), maxLines: 1, overflow: TextOverflow.ellipsis, style: k.text(k.t.body, k.c.textPrimary)),
            ),
            HomeChip(SettingHome.show, strings: s),
            Text('${s.itemId(widget.id)} · ${s.pl.homeLegend}', style: k.text(k.t.caption, k.c.textSecondary)),
          ],
          groups: [
            for (final x in all)
              WindowGroup(
                id: x.name,
                name: s.pl.groupName(x),
                icon: _groupIcon(x),
                changed: _groupChanged(d, x),
                problem: _groupProblem(d, x),
                semanticLabel: s.pl.groupRow(s.pl.groupName(x), x.index + 1, all.length,
                    changed: _groupChanged(d, x), problem: _groupProblem(d, x)),
              ),
          ],
          selected: g.index,
          onSelect: _choose,
          listFocus: _listFocus,
          paneTitle: s.pl.groupName(g),
          paneHint: s.pl.groupHint(g),
          body: switch (g) {
            EditGroup.film => _filmGroup(context, d, onProjector),
            EditGroup.sound => _soundGroup(context, d),
            EditGroup.subtitles => _subtitlesGroup(context, d),
            EditGroup.playback => _playbackGroup(context, d),
            EditGroup.intermission => _intermissionGroup(context, d),
          },
          scroll: _scroll,
          problems: unmapped,
          resetLabel: s.se.resetGroup(s.pl.groupName(g)),
          onReset: _reset,
          onCancel: _cancel,
          onSave: d.problems.isEmpty && _badDelay.isEmpty && !_saving ? _save : null,
          // (_save checks the problems itself when the key is pressed)
          onSaveKey: _save,
          words: GroupedWindowWords(
            groupsLabel: s.pl.groupsLabel,
            changedTip: s.se.changedMark,
            problemTip: s.se.problemMark,
            resetTip: s.pl.resetTip,
            keysHint: s.pl.keysHint,
            cancel: s.cancel,
            save: s.save,
            blackout: s.blackoutButton,
          ),
        );
      },
    );
  }

  bool _onProjector(AppScope scope) {
    final st = scope.playback.state;
    return st.output == Output.film && st.item?.id == widget.id;
  }

  static IconData _groupIcon(EditGroup g) => switch (g) {
        EditGroup.film => Icons.movie_outlined,
        EditGroup.sound => Icons.surround_sound_outlined,
        EditGroup.subtitles => Icons.subtitles_outlined,
        EditGroup.playback => Icons.playlist_play_rounded,
        EditGroup.intermission => Icons.local_cafe_outlined,
      };

  Widget _hint(BuildContext context, String text, {Key? key, Color? color}) {
    final k = Skin.of(context);
    return Text(text, key: key, style: k.text(k.t.bodySmall, color ?? k.c.textSecondary));
  }

  List<Widget> _filmGroup(BuildContext context, ItemDraft d, bool onProjector) {
    final s = AppScope.of(context).strings;
    final st = AppScope.of(context).playback.state;
    return [
      WindowSection(heading: s.pl.sectionFilm, children: [
        TextField(
          key: const Key('edit-title'),
          controller: _title,
          focusNode: _titleFocus,
          decoration: InputDecoration(labelText: s.title, helperText: s.titleHint, errorText: _problem('title')),
          onChanged: (v) => _set('title', v),
        ),
        PathField(
          key: const Key('edit-film'),
          label: s.film,
          path: '${d['film'] ?? ''}',
          error: _problem('film'),
          helper: onProjector ? s.filmLocked(st.armed) : null,
          warn: onProjector,
          buttons: [
            OutlinedButton(onPressed: onProjector ? null : _pickFilm, child: Text(s.choose)),
          ],
        ),
        TextField(
          key: const Key('edit-fps'),
          controller: _fps,
          decoration: InputDecoration(labelText: s.fps, helperText: s.fpsHint, errorText: _problem('fps')),
          onChanged: (v) => _set('fps', numberField(v) ?? deleteKey),
        ),
      ]),
      WindowSection(heading: s.pl.sectionMarks, children: [
        FieldPair(
          TextField(
            key: const Key('edit-in'),
            controller: _in,
            decoration: InputDecoration(labelText: s.inPoint, helperText: s.timeHint, errorText: _problem('in_s')),
            onChanged: (v) => _set('in_s', FilmTime.field(v)),
          ),
          TextField(
            key: const Key('edit-out'),
            controller: _out,
            decoration: InputDecoration(labelText: s.outPoint, helperText: s.timeHint, errorText: _problem('out_s')),
            onChanged: (v) => _set('out_s', FilmTime.field(v)),
          ),
        ),
        // P11b: no in or out point: say so, and where to set them by eye.
        if (_in.text.trim().isEmpty && _out.text.trim().isEmpty) _hint(context, s.itemNoMarks, key: const Key('edit-no-marks')),
      ]),
    ];
  }

  List<Widget> _soundGroup(BuildContext context, ItemDraft d) {
    final s = AppScope.of(context).strings;
    return [
      WindowSection(heading: s.pl.sectionTrack, children: [
        TextField(
          key: const Key('edit-aid'),
          controller: _aid,
          decoration: InputDecoration(labelText: s.audioTrack, helperText: s.audioTrackHint, errorText: _problem('aid')),
          onChanged: (v) {
            final n = numberField(v);
            _set('aid', n == null || n == 1 ? deleteKey : n);
          },
        ),
      ]),
      WindowSection(heading: s.pl.sectionVersions, hint: s.pl.versionsHint, children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Tooltip(
            message: d.changes.isEmpty ? s.tk.buttonTip : s.tk.saveFirst,
            child: OutlinedButton(
                key: const Key('edit-film-tracks'),
                onPressed: d.changes.isEmpty && '${d['film'] ?? ''}'.isNotEmpty ? _filmTracks : null,
                child: Text(s.tk.button)),
          ),
        ),
      ]),
    ];
  }

  List<Widget> _subtitlesGroup(BuildContext context, ItemDraft d) {
    final s = AppScope.of(context).strings;
    final k = Skin.of(context);
    final subs = d.subtitles;
    return [
      WindowSection(heading: s.pl.sectionFiles, children: [
        InputDecorator(
          decoration: InputDecoration(labelText: s.subtitleFilesLabel, errorText: _problem('subtitles')),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (subs.isEmpty) Text(s.noSubtitles, style: TextStyle(color: k.c.textSecondary)),
            for (var i = 0; i < subs.length; i++)
              Row(children: [
                SizedBox(width: 24, child: Text('${i + 1}', style: TextStyle(color: k.c.textSecondary))),
                Expanded(child: Text(subs[i], overflow: TextOverflow.ellipsis)),
                TextButton(
                  onPressed: () => setState(() => d.removeSubtitle(i)),
                  child: Semantics(label: '${s.remove} ${fileName(subs[i])}', child: Text(s.remove)),
                ),
              ]),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(onPressed: _addSubtitles, child: Text(s.addSubtitles)),
            ),
          ]),
        ),
      ]),
      WindowSection(heading: s.pl.sectionOwnTracks, children: [_filmTracksBox(context)]),
      WindowSection(heading: s.pl.sectionOnScreen, children: [
        FieldPair(_trackColumn(d, SubRole.bottom), _trackColumn(d, SubRole.top)),
        // 0.17.0: each track's offset, as the Edit panel has it.
        FieldPair(_delayField(d, SubRole.bottom), _delayField(d, SubRole.top)),
      ]),
    ];
  }

  List<Widget> _playbackGroup(BuildContext context, ItemDraft d) {
    final s = AppScope.of(context).strings;
    final k = Skin.of(context);
    final end = EndAction.fromJson('${d['end_action']}') ?? EndAction.holding;
    return [
      WindowSection(heading: s.pl.sectionEnd, children: [
        DropdownButtonFormField<EndAction>(
          // (rebuilt by a reset)
          key: ValueKey('edit-end-action-${end.json}'),
          initialValue: end,
          icon: const DropArrow(),
          decoration: InputDecoration(labelText: s.pl.endActionField, errorText: _problem('end_action')),
          items: [
            for (final a in EndAction.values) DropdownMenuItem(value: a, child: Text(s.endActionLong(a))),
          ],
          onChanged: (a) => _set('end_action', (a ?? EndAction.holding).json),
        ),
      ]),
      WindowSection(heading: s.pl.sectionTimed, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 320,
            child: TextField(
              key: const Key('edit-start'),
              controller: _start,
              decoration: InputDecoration(labelText: s.startTime, helperText: s.startTimeHint, errorText: _problem('start_at')),
              onChanged: (v) => _set('start_at', textField(v)),
            ),
          ),
          SizedBox(width: k.s.xl),
          Padding(
            padding: EdgeInsets.only(top: k.s.s),
            child: ToggleRow<StartMode>(
              key: const Key('edit-start-mode'),
              segments: [
                ToggleSegment(value: StartMode.go, label: s.startModeGo),
                ToggleSegment(value: StartMode.auto, label: s.startModeAuto),
              ],
              selected: {StartMode.fromJson('${d['start_mode']}') ?? StartMode.go},
              onSelectionChanged: (m) => _set('start_mode', m.first == StartMode.go ? deleteKey : m.first.json),
            ),
          ),
        ]),
      ]),
      // 0.33.0 (P11y, ADR-0027 point 3): what plays before this film, back-timed from its start.
      _preShowSection(context, d),
    ];
  }

  Widget _preShowSection(BuildContext context, ItemDraft d) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final lib = scope.settings?.preShows;
    final ps = d['pre_show'];
    final current = ps is Map ? '${ps['template']}' : null;
    final len = ps is Map && ps['length_min'] is int ? ps['length_min'] as int : null;
    final venue = scope.playback.state.show.venue;
    final templates = lib == null ? const <PreShowTemplate>[] : [
      for (final t in lib.templates) lib.template(t.id, venue: venue?.id) ?? t,
    ];
    final known = current == null || templates.any((t) => t.id == current);
    void setTemplate(String? id) => _set('pre_show', id == null ? deleteKey : {'template': id, 'length_min': ?len});
    return WindowSection(heading: s.pg.itemPreShowHeading, hint: s.pg.itemPreShowHint, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: DropdownButtonFormField<String?>(
            key: ValueKey('edit-pre-show-$current'),
            initialValue: known ? current : null,
            icon: const DropArrow(),
            decoration: InputDecoration(
                labelText: s.pg.itemPreShow,
                helperText: known ? null : s.pg.itemPreShowMissing(current),
                errorText: _problem('pre_show')),
            items: [
              DropdownMenuItem<String?>(value: null, child: Text(s.pg.itemPreShowNone)),
              for (final t in templates) DropdownMenuItem<String?>(value: t.id, child: Text('${t.name} (${t.lengthMin} min)')),
            ],
            onChanged: lib == null ? null : setTemplate,
          ),
        ),
        SizedBox(width: k.s.xl),
        SizedBox(
          width: 220,
          child: TextField(
            key: const Key('edit-pre-show-length'),
            controller: _preShowLength,
            enabled: current != null,
            decoration: InputDecoration(labelText: s.pg.itemPreShowLength, helperText: s.pg.itemPreShowLengthHint),
            onChanged: (v) {
              final n = int.tryParse(v.trim());
              if (current != null) _set('pre_show', {'template': current, if (n != null && n >= 1 && n <= 180) 'length_min': n});
            },
          ),
        ),
      ]),
    ]);
  }

  List<Widget> _intermissionGroup(BuildContext context, ItemDraft d) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final item = _item!;
    final items = scope.playback.state.show.items;
    final sp = item.split;
    final canJoin = sp != null && items.any((x) => x.split?.group == sp.group && x.split?.part == sp.part + 1);
    final now = d.changes.isEmpty && scope.editor != null;
    return [
      WindowSection(heading: s.pl.sectionFades, hint: s.pl.fadesHint, children: [
        // P11c: the fades (the gentle stop and restart of a split film's parts; any film may have them).
        FieldPair(
          TextField(
            key: const Key('edit-fade-in'),
            controller: _fadeIn,
            decoration: InputDecoration(labelText: s.fadeInField, helperText: s.fadeHint, errorText: _problem('fade_in_s')),
            onChanged: (v) {
              final n = numberField(v);
              _set('fade_in_s', n == null || n == 0 ? deleteKey : n);
            },
          ),
          TextField(
            key: const Key('edit-fade-out'),
            controller: _fadeOut,
            decoration: InputDecoration(labelText: s.fadeOutField, helperText: s.fadeHint, errorText: _problem('fade_out_s')),
            onChanged: (v) {
              final n = numberField(v);
              _set('fade_out_s', n == null || n == 0 ? deleteKey : n);
            },
          ),
        ),
      ]),
      WindowSection(heading: s.pl.sectionParts, children: [
        if (sp != null)
          _hint(context, s.partInfo(item), key: const Key('edit-part-info'), color: k.c.accentForeground)
        else
          _hint(context, s.pl.notAPart, key: const Key('edit-not-a-part')),
        Tooltip(
          message: s.pl.actsAtOnce,
          child: Wrap(spacing: k.s.m, runSpacing: k.s.s, children: [
            if (canJoin)
              OutlinedButton.icon(
                key: const Key('edit-join-next'),
                onPressed: now ? () => _actNow(PlayerAction.joinParts) : null,
                icon: const Icon(Icons.link_rounded, size: 18),
                label: Text(s.pl.joinNext),
              ),
            OutlinedButton.icon(
              key: const Key('edit-add-intermission'),
              onPressed: now ? () => _actNow(PlayerAction.addIntermission) : null,
              icon: const Icon(Icons.local_cafe_outlined, size: 18),
              label: Text(s.pl.addIntermissionAfter),
            ),
          ]),
        ),
      ]),
    ];
  }

  /// A file problem whose key has no field here (the id, or a key of another item).
  bool _problemKeyUnknown(String p) {
    final short = p.replaceFirst(RegExp(r'^items\[\d+\]\.'), '');
    const shown = [
      'title', 'film', 'subtitles', 'sub_bottom', 'sub_top', 'end_action', 'start_at', 'start_mode', 'in_s', 'out_s', 'fps', 'aid', //
      'fade_in_s', 'fade_out_s',
    ];
    final i = _item == null ? -1 : AppScope.of(context).playback.state.show.items.indexWhere((it) => it.id == widget.id);
    if (!p.startsWith('items[$i].')) return true;
    return !shown.any((k) => short.startsWith(k));
  }

  /// The film's own subtitle tracks (P10): read when the editor opens (not by itself while a film is
  /// on the projector: a button then), each with its language and kind.
  Widget _filmTracksBox(BuildContext context) {
    final s = AppScope.of(context).strings;
    final k = Skin.of(context);
    final t = _tracks;
    final secondary = TextStyle(color: k.c.textSecondary);
    final Widget status;
    if (_reading || (t == null && _tracksFor != null)) {
      status = Text(s.filmTracksReading, key: const Key('film-tracks-status'), style: secondary);
    } else if (t == null) {
      status = Text(s.filmTracksNone, key: const Key('film-tracks-status'), style: secondary);
    } else if (t.notRead) {
      status = Text(s.filmTracksNotRead, key: const Key('film-tracks-status'), style: secondary);
    } else if (t.error != null) {
      status = Text(s.filmTracksError(t.error!), key: const Key('film-tracks-status'), style: TextStyle(color: k.c.warning));
    } else if (t.tracks.isEmpty) {
      status = Text(s.filmTracksNone, key: const Key('film-tracks-status'), style: secondary);
    } else {
      status = Text(s.filmTracksCount(t.tracks.length), key: const Key('film-tracks-status'), style: secondary);
    }
    return InputDecorator(
      decoration: InputDecoration(labelText: s.filmTracksLabel),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: status),
          if (t != null && (t.notRead || t.error != null))
            OutlinedButton(
              key: const Key('film-tracks-read'),
              onPressed: _reading ? null : () => _readTracks(ask: true),
              child: Text(s.readFilmTracks),
            ),
        ]),
        for (final x in t?.tracks ?? const <FilmSubTrack>[])
          MergeSemantics(
            child: Row(key: Key('film-track-${x.index}'), children: [
              SizedBox(width: 24, child: Text('${x.index + 1}', style: secondary)),
              Expanded(
                child: Text(s.filmTrackWords(x.lang, x.title, x.codec, forced: x.forced, isDefault: x.isDefault),
                    overflow: TextOverflow.ellipsis),
              ),
            ]),
          ),
      ]),
    );
  }

  /// Track [r]'s offset in seconds (0.17.0): + later, - earlier; a comma is a decimal point.
  Widget _delayField(ItemDraft d, SubRole r) {
    final s = AppScope.of(context).strings;
    return TextField(
      key: Key('edit-${r.json}-delay'),
      controller: _delays[r],
      decoration: InputDecoration(
        labelText: s.subOffsetLabel(r),
        helperText: s.subOffsetHint,
        errorText: _badDelay.contains(r) ? s.subOffsetProblem : null,
      ),
      onChanged: (v) {
        final n = double.tryParse(v.trim().replaceAll(',', '.'));
        setState(() {
          if (n == null) {
            _badDelay.add(r);
          } else {
            _badDelay.remove(r);
            d.setTrackDelay(r, n);
            _saveProblems = const [];
          }
        });
      },
    );
  }

  /// A track's choice and, under it, what the operator should know about it (P10).
  Widget _trackColumn(ItemDraft d, SubRole r) {
    final s = AppScope.of(context).strings;
    final k = Skin.of(context);
    final c = d.trackChoice(r);
    final tracks = _tracks?.tracks ?? const <FilmSubTrack>[];
    final read = _tracks != null && !_tracks!.notRead && _tracks!.error == null;
    final notes = <(String, bool)>[]; // (text, a warning)
    if (c.source == SubSource.auto) notes.add((s.filmDefaultNote, false));
    if (c.source == SubSource.film) {
      final m = c.film!.findIn(tracks);
      final kind = m.track?.kind ?? c.film!.kind;
      if (read && !m.found) notes.add((s.filmTrackGoneNote, true));
      if (read && m.how == EmbeddedFound.moved) notes.add((s.filmTrackMovedNote(m.track!.index + 1), true));
      if (kind == SubKind.picture) {
        notes.add((s.pictureTrackNote, false));
      } else {
        notes.add((r == SubRole.bottom ? s.bottomFilmLookNote : s.topFilmLookNote, false));
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _trackField(d, r, c, tracks),
      for (final (text, warn) in notes)
        Padding(
          padding: EdgeInsets.only(top: k.s.xs),
          child: Text(text,
              key: Key('track-note-${r.name}-${notes.indexOf((text, warn))}'),
              style: k.text(k.t.bodySmall, warn ? k.c.warning : k.c.textSecondary)),
        ),
    ]);
  }

  Widget _trackField(ItemDraft d, SubRole r, SubChoice current, List<FilmSubTrack> tracks) {
    final s = AppScope.of(context).strings;
    final subs = d.subtitles;
    final items = subChoiceItems(s, d, r, current, tracks);
    return DropdownButtonFormField<SubChoice>(
      // Rebuilt when the choices change (files added or removed, the film's tracks read).
      key: ValueKey('edit-${r.json}-${subs.length}-${tracks.length}-$current'),
      initialValue: current,
      isExpanded: true,
      icon: const DropArrow(),
      decoration: InputDecoration(labelText: s.trackLabel(r), errorText: _problem(r.json)),
      items: items,
      onChanged: items.length < 2 ? null : (v) => setState(() => d.setTrackChoice(r, v ?? const SubChoice.none())),
    );
  }
}

/// The choices of subtitle track [r] (P10; the item editor and, P11e, the Edit panel): mpv's own
/// choice (the bottom track of an item that chooses nothing else), none, each subtitle file, each
/// track of the film, and a film track chosen earlier that is not (or no longer quite) in the film.
List<DropdownMenuItem<SubChoice>> subChoiceItems(AppStrings s, ItemDraft d, SubRole r, SubChoice current, List<FilmSubTrack> tracks) {
  final subs = d.subtitles;
  final other = d.trackChoice(r == SubRole.bottom ? SubRole.top : SubRole.bottom);
  final auto = r == SubRole.bottom && subs.isEmpty && (other.source == SubSource.none || other.source == SubSource.auto);
  final items = <DropdownMenuItem<SubChoice>>[
    if (auto || current.source == SubSource.auto)
      DropdownMenuItem(value: const SubChoice.auto(), child: Text(s.trackFilmDefault, overflow: TextOverflow.ellipsis)),
    DropdownMenuItem(value: const SubChoice.none(), child: Text(s.trackNone)),
    for (var i = 0; i < subs.length; i++)
      DropdownMenuItem(value: SubChoice.file(i), child: Text(s.trackFileItem(i + 1, fileName(subs[i])), overflow: TextOverflow.ellipsis)),
    for (final t in tracks)
      DropdownMenuItem(value: SubChoice.film(EmbeddedSub.of(t)), child: Text(s.filmTrackItem(t), overflow: TextOverflow.ellipsis)),
  ];
  if (current.source == SubSource.film && !items.any((i) => i.value == current)) {
    items.add(DropdownMenuItem(value: current, child: Text(s.filmTrackGoneItem(current.film!), overflow: TextOverflow.ellipsis)));
  }
  return items;
}