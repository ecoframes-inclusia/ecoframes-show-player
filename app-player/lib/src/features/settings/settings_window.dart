// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Settings window (0.20.0, P11i; our words of 2026-10-04: "add a settings icon to pop up
/// a settings window organised in DaVinci Resolve style with groups"; the design notes of the player "Version
/// 0.20.0 (P11i)"). As Resolve's Preferences: the groups listed on the left, the chosen group's
/// settings on the right, Reset for the group, Cancel and Save. Each setting carries a small label
/// saying where it is kept: the laptop (`workspace.json`) or the show file.
///
/// Save and Cancel, not "at once with undo": the show file's settings are written in one checked,
/// atomic write (as Show settings, Ctrl+E, did), several settings move the projector or the sound,
/// and during a show a stray click must change nothing until Save; Cancel (Esc) leaves everything as
/// it was. Two buttons act at once and say so: Auto-play all (an edit of the open show, Ctrl+Z) and
/// Forget the PIN; importing or removing a skin file acts on the file at once, which skin is used
/// waits for Save.
///
/// Keys: Up and Down in the group list choose a group (Home, End), Tab goes into the group, Ctrl+S
/// saves, Esc cancels; B is BLACKOUT outside the text fields (the key map's rule in a dialog). Ctrl+,
/// (and the gear in the top bar, the Workspace menu) opens General; Ctrl+E (the Show file menu's Show
/// settings) opens General with the show's title in the keys, as the old dialog did.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../l10n/strings.dart';
import '../../l10n/strings_el.dart';
import '../../l10n/venue_strings.dart';
import '../../theme/skin.dart';
import '../../theme/skin_import.dart';
import '../../ui/buttons.dart';
import '../../ui/chips.dart';
import '../../ui/grouped_window.dart';
import '../../ui/search_field.dart';
import '../../ui/tech_only.dart';
import '../../ui/toggle_row.dart';
import '../../workspace/arrange.dart' show announce;
import '../../workspace/laptop_settings.dart';
import '../../workspace/workspace.dart';
import '../../workspace/workspace_keys.dart' show textSizeKeyLabel, textSizeResetKeyLabel;
import '../checks/checks_sheet.dart' show checkTone, showChecksSheet;
import '../checks/prepare_laptop.dart' show showPrepareLaptop;
import '../editor/edit_commands.dart';
import '../playback/playback_controller.dart';
import '../editor/editor_frame.dart' show DropArrow, FieldPair, PathField;
import '../editor/sound_output.dart';
import '../holding/slide_look_fields.dart';
import '../safety/confirm.dart';
import '../projector/projector_find.dart';
import '../lights/lights_window.dart';
import '../sound/card_routing.dart';
import '../spoken/spoken_dialog.dart' show showSpokenSettings;
import '../sound/sound_window.dart';
import 'festival_plan_editor.dart';
import 'preshow_editor.dart';
import 'venue_editor.dart';
import '../shortcuts/action_runner.dart';
import '../shortcuts/key_map.dart';
import 'settings_model.dart';

part 'settings_groups.dart';
part 'settings_preshow.dart';
part 'settings_venues.dart';

/// Opens the window on [group]; [focusTitle]: the show's title takes the keys (Ctrl+E).
Future<void> openSettings(BuildContext context, {SettingsGroup group = SettingsGroup.general, bool focusTitle = false}) async {
  final scope = AppScope.of(context);
  final st = scope.playback.state;
  final ed = scope.editor;
  SettingsDraft? show;
  List<String>? problem;
  if (ed != null && st.showPath != null) {
    try {
      show = await ed.settingsDraft();
    } on ShowFileException catch (e) {
      problem = e.problems;
    }
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => SettingsWindow(
      draft: SettingsWindowDraft(laptop: LaptopDraft.of(scope.workspace.state), show: show, showProblem: problem),
      group: group,
      focusTitle: focusTitle && show != null,
    ),
  );
}

class SettingsWindow extends StatefulWidget {
  const SettingsWindow({super.key, required this.draft, this.group = SettingsGroup.general, this.focusTitle = false});

  final SettingsWindowDraft draft;
  final SettingsGroup group;
  final bool focusTitle;

  @override
  State<SettingsWindow> createState() => _SettingsWindowState();
}

/// The show file's typed settings and how the text becomes the file's value (as Show settings).
final _showText = <String, Object? Function(String)>{
  'title': (v) => v,
  'projector.screen': numberField,
  'sync.projector_lag_ms': (v) => numberField(v) ?? 0,
  'projector.pjlink.host': textField,
  'projector.pjlink.port': numberField,
  'projector.pjlink.password': (v) => v,
  'kit.url': textField,
  'names.venue': textField,
  'sync.presentation_ms': (v) => numberField(v) ?? 0,
  'schedule.date': textField,
  'schedule.arm_min': (v) => numberField(v) ?? 15,
  // 0.44.0 (P12m): the slides' look (the pictures' paths as chosen, the colours as typed)
  'slide_look.logo': textField,
  'slide_look.background_picture': textField,
  'slide_look.background': textField,
  'slide_look.text': textField,
  'slide_look.accent': textField,
  'slide_look.scrim': numberField,
};

/// The laptop's typed settings.
const _laptopText = [
  LaptopDraft.fadeOut, LaptopDraft.overlap, LaptopDraft.fadeIn, LaptopDraft.intermissionMinutes, //
  LaptopDraft.remotePort, LaptopDraft.remoteAllow, LaptopDraft.reportName,
];

class _SettingsWindowState extends State<SettingsWindow> {
  late SettingsGroup _group = widget.group;
  SettingsWindowDraft get d => widget.draft;
  final _text = <String, TextEditingController>{};
  final _listFocus = FocusNode(debugLabel: 'settings-groups');
  final _titleFocus = FocusNode(debugLabel: 'settings-title');
  final _scroll = ScrollController();
  final _keySearch = TextEditingController();

  /// 0.50.0 (P16, item 23a): the search over every group's settings, and Only what I changed.
  final _search = TextEditingController();
  bool _onlyChanged = false;
  bool _saving = false;
  List<String> _saveProblems = const [];

  /// A line under the group (Forget the PIN, a skin imported).
  String? _note;

  /// The laptop outputs found (Settings > Sound); null = not asked yet.
  List<String>? _outputs;
  bool _outputsLoading = false;

  @override
  void initState() {
    super.initState();
    for (final f in _showText.keys) {
      final v = d.showValue(f);
      _text[f] = TextEditingController(text: v == null ? '' : '$v');
    }
    for (final f in _laptopText) {
      _text[f] = TextEditingController(text: '${d.laptop[f]}');
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      (widget.focusTitle ? _titleFocus : _listFocus).requestFocus();
    });
  }

  /// The playback controller the window watches: only the lock and the message redraw it (the film's
  /// position changes many times a second while it plays; the window must not follow it).
  PlaybackController? _pb;
  bool _locked = false;
  String? _message;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final pb = AppScope.of(context).playback;
    if (identical(pb, _pb)) return;
    _pb?.removeListener(_onPlayback);
    _pb = pb..addListener(_onPlayback);
    _locked = pb.state.locked;
    _message = pb.message;
  }

  void _onPlayback() {
    final pb = _pb!;
    if (pb.state.locked == _locked && pb.message == _message) return;
    setState(() {
      _locked = pb.state.locked;
      _message = pb.message;
    });
  }

  @override
  void dispose() {
    _pb?.removeListener(_onPlayback);
    for (final c in _text.values) {
      c.dispose();
    }
    _listFocus.dispose();
    _titleFocus.dispose();
    _scroll.dispose();
    _keySearch.dispose();
    _search.dispose();
    super.dispose();
  }

  /// The window's words: the language chosen in it, at once (the rest of the screen at Save).
  AppStrings _strings(AppScope scope) {
    final l = d.laptop[LaptopDraft.language]! as LanguageChoice;
    final code = switch (l) {
      LanguageChoice.system => scope.workspace.systemLanguage,
      LanguageChoice.en => 'en',
      LanguageChoice.el => 'el',
    };
    return stringsFor(code);
  }

  void _choose(SettingsGroup g, {bool say = false}) {
    if (g == _group) return;
    setState(() {
      _group = g;
      _note = null;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (g == SettingsGroup.audio) unawaited(_lookForOutputs());
    if (say) {
      final s = _strings(AppScope.of(context));
      announce(context, '${s.se.groupName(g)}. ${s.se.groupHint(g)}');
    }
  }

  /// A redraw from the groups' parts (the Venues group's library actions).
  void _refresh(VoidCallback f) => setState(f);

  void _setShow(String f, Object? v) => setState(() {
        d.show?.set(f, v);
        _saveProblems = const [];
      });

  void _setLaptop(String f, Object? v) => setState(() {
        d.laptop.set(f, v);
        _saveProblems = const [];
      });

  Future<void> _lookForOutputs() async {
    final host = AppScope.of(context).settings;
    if (host == null || _outputsLoading) return;
    setState(() => _outputsLoading = true);
    List<String> found;
    try {
      found = await host.laptopOutputs().timeout(const Duration(seconds: 5));
    } catch (_) {
      found = const [];
    }
    if (mounted) {
      setState(() {
        _outputs = found;
        _outputsLoading = false;
      });
    }
  }

  void _reset() {
    final scope = AppScope.of(context);
    setState(() {
      d.resetGroup(_group, outputsLocked: scope.playback.state.locked);
      for (final f in [...?laptopFieldsOf[_group], ...?showFieldsOf[_group]]) {
        final c = _text[f];
        if (c == null) continue;
        final v = _showText.containsKey(f) ? d.showValue(f) : d.laptop[f];
        c.text = v == null ? '' : '$v';
      }
      _saveProblems = const [];
    });
    final s = _strings(scope);
    announce(context, s.se.resetGroup(s.se.groupName(_group)));
  }

  void _cancel() => Navigator.of(context).pop();

  /// A skin file of the operator's own (P8), checked with the built-in skins' rules: in the list at
  /// once, chosen here (used at Save).
  Future<void> _importSkin(AppStrings s) async {
    final ws = AppScope.of(context).workspace;
    final path = await ws.pickSkinFile?.call();
    if (path == null || !mounted) return;
    try {
      final (k, replaced) = await ws.importSkin(path, use: false);
      if (!mounted) return;
      setState(() {
        d.laptop.set(LaptopDraft.skin, k.id);
        _note = s.skinImported(s.skinName(k), replaced);
      });
    } on SkinImportException catch (e) {
      if (mounted) await showMessage(context, s.skinImportRefused, [s.skinImportRefusedLead, for (final p in e.problems) s.skinProblem(p)]);
    }
  }

  /// An imported skin's file removed at once; Cinema chosen when it was the one.
  Future<void> _removeSkin(String id) async {
    await AppScope.of(context).workspace.removeSkin(id);
    if (!mounted) return;
    setState(() {
      if (d.laptop[LaptopDraft.skin] == id) d.laptop.set(LaptopDraft.skin, Skins.defaultId);
    });
  }

  void _forgetPin(AppStrings s) {
    AppScope.of(context).settings?.forgetPin();
    setState(() => _note = s.se.pinForgotten);
    announce(context, s.se.pinForgotten);
  }

  void _searchChanged() => setState(() {});

  Future<void> _save() async {
    if (_saving || d.hasProblems) return;
    final scope = AppScope.of(context);
    final ws = scope.workspace;
    final changed = d.dirty;
    setState(() {
      _saving = true;
      _saveProblems = const [];
    });
    try {
      // The show file first: it can be refused (the lock) or fail (the disk); then nothing is kept.
      final show = d.show;
      // 0.50.0 (P16, item 23e): the show file's settings are a step of the undo history (this laptop's are not)
      if (show != null && show.dirty) scope.source.rememberEdit(await scope.editor!.apply(EditSettings(show.changes)), _strings(scope).pc.stepSettings);
      if (d.laptop.dirty) ws.setSettings(d.laptop.applyTo);
      scope.playback.message = changed ? _strings(scope).se.saved : null;
      if (mounted) Navigator.of(context).pop();
    } on EngineRefused catch (e) {
      if (mounted) setState(() => _saveProblems = [_strings(scope).msg(e.msg)]);
    } on ShowFileException catch (e) {
      if (mounted) setState(() => _saveProblems = [for (final p in e.problems) _strings(scope).showProblem(p)]);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = _strings(scope);
    const all = SettingsGroup.values;
    final g = _group;
    final tech = (d.laptop[LaptopDraft.userLevel]! as UserLevel).tech;
    final hasShow = showFieldsOf.containsKey(g);
    final locked = scope.playback.state.locked && d.show != null && showFieldsOf[g]!.any(outputFields.contains);
    final notes = [
      if (hasShow && d.showProblem != null) (s.se.showUnreadable(d.showProblem!.join('; ')), true),
      if (hasShow && d.showProblem == null && d.show == null)
        (scope.editor == null ? s.se.noEditor : s.se.noShow, false),
      if (locked) (s.outputsLocked, true),
    ];
    return ListenableBuilder(
      // (Not the playback controller as a whole, nor the kit's: see [_onPlayback].)
      listenable: Listenable.merge([scope.workspace, scope.checks, if (scope.remote != null) scope.remote!]),
      // 0.28.0 (P11t): the frame is the grouped window's (ui/grouped_window.dart), as Edit film's.
      builder: (context, _) => GroupedWindow(
        keyPrefix: 'settings',
        icon: Icons.settings_rounded,
        title: s.se.title,
        headerExtra: [
          HomeChip(SettingHome.laptop, strings: s),
          HomeChip(SettingHome.show, strings: s),
          Text(s.se.legend, style: Skin.of(context).text(Skin.of(context).t.caption, Skin.of(context).c.textSecondary)),
        ],
        groups: [
          for (final x in all)
            WindowGroup(
              id: x.name,
              name: s.se.groupName(x),
              icon: _groupIcon(x),
              changed: d.groupChanged(x),
              problem: d.groupHasProblem(x),
              semanticLabel: s.se.groupRow(s.se.groupName(x), x.index + 1, all.length,
                  changed: d.groupChanged(x), problem: d.groupHasProblem(x)),
              // 0.50.0 (P16, item 23a): the Technician's groups under their heading, left out at the Operator level
              headingBefore: tech && x == technicianGroups.first ? s.caps(s.pc.technicianHeading) : null,
              hidden: !_inList(s, x, tech),
            ),
        ],
        selected: g.index,
        onSelect: (i, {say = false}) => _choose(all[i], say: say),
        listFocus: _listFocus,
        paneTitle: s.se.groupName(g),
        paneHint: s.se.groupHint(g),
        paneNotes: [
          for (final (text, warn) in notes) GroupedWindow.note(context, 'settings', text, warn: warn),
          if (_note != null) GroupedWindow.note(context, 'settings', _note!, accent: true),
        ],
        body: _groupBody(context, s, g),
        scroll: _scroll,
        problems: _saveProblems,
        resetLabel: s.se.resetGroup(s.se.groupName(g)),
        onReset: SettingsWindowDraft.canReset(g) ? _reset : null,
        onCancel: _cancel,
        // 0.50.0 (P16, item 23a; item 21's rule): Save always pressable; with a wrong field it goes there and says so
        onSave: _saving ? null : () => _saveOrGo(s),
        onSaveKey: () {
          if (!_saving) _saveOrGo(s);
        },
        dirty: d.dirty,
        dirtyTip: s.dy.changedDot,
        top: _searchRow(context, s),
        listWidth: 284,
        words: GroupedWindowWords(
          groupsLabel: s.se.groupsLabel,
          changedTip: s.se.changedMark,
          problemTip: s.se.problemMark,
          resetTip: s.se.resetTip,
          keysHint: s.se.keysHint,
          cancel: s.cancel,
          save: s.save,
          blackout: s.blackoutButton,
        ),
      ),
    );
  }

  /// 0.50.0 (P16, item 23a): [x] in the group list: the Technician's groups at that level only (an Operator who
  /// follows a link to one sees it while it is open), the search's matches, Only what I changed.
  bool _inList(AppStrings s, SettingsGroup x, bool tech) {
    if (x == _group) return true;
    if (!tech && technicianGroups.contains(x)) return false;
    if (_onlyChanged && !_changedFromDefault(x)) return false;
    final words = _words;
    return words.isEmpty || _matches(s, x).isNotEmpty || words.every(MusicList.fold('${s.se.groupName(x)} ${s.se.groupHint(x)}').contains);
  }

  List<String> get _words => [for (final w in MusicList.fold(_search.text).split(RegExp(r'\s+'))) if (w.isNotEmpty) w];

  /// The sections of [x] the search finds (each section's heading).
  List<String> _matches(AppStrings s, SettingsGroup x) {
    final words = _words;
    if (words.isEmpty) return const [];
    return [for (final h in _sectionsOf(s, x)) if (words.every(MusicList.fold('$h ${s.se.groupName(x)}').contains)) h];
  }

  /// A setting of [x] differs from what a new laptop has, or is changed in this window.
  bool _changedFromDefault(SettingsGroup x) {
    if (d.groupChanged(x)) return true;
    for (final f in laptopFieldsOf[x] ?? const <String>[]) {
      final v = d.laptop[f], o = LaptopDraft.defaultOf(f);
      if (v is FestivalPlan) {
        if (!v.isEmpty) return true;
      } else if (v != o && '$v' != '$o') {
        return true;
      }
    }
    return false;
  }

  /// Save, or (a wrong field) its group and what to fix.
  void _saveOrGo(AppStrings s) {
    if (!d.hasProblems) return unawaited(_save());
    final bad = SettingsGroup.values.firstWhere(d.groupHasProblem, orElse: () => _group);
    _choose(bad, say: true);
    setState(() => _saveProblems = [s.dy.fixFirst(s.se.groupName(bad), s.pc.fixTheMarked)]);
  }

  /// 0.50.0 (P16, item 23a): the search box, Only what I changed, and the sections found (a click opens the group).
  Widget _searchRow(BuildContext context, AppStrings s) {
    final k = Skin.of(context);
    final tech = (d.laptop[LaptopDraft.userLevel]! as UserLevel).tech;
    // 0.56.5 (F15, our card of 2026-11-18): every group is searched whatever the level; at the Operator level a
    // Technician group's find comes after the others, says where it is, and Switch to Technician is offered (a click on
    // the find opens the group as a link does)
    bool atTech((SettingsGroup, String) f) => !tech && technicianGroups.contains(f.$1);
    final all = [
      for (final x in SettingsGroup.values)
        for (final h in _matches(s, x)) (x, h),
    ];
    final found = [...all.where((f) => !atTech(f)), ...all.where(atTech)];
    final techFound = found.any(atTech);
    return Padding(
      padding: EdgeInsets.fromLTRB(k.s.xxl, k.s.s, k.s.xxl, k.s.s),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: SearchField(
              key: const Key('settings-search'),
              controller: _search,
              hint: s.pc.settingsSearchHint,
              clearTip: s.pc.clearSearch,
              onChanged: (_) => setState(() {}),
              onEscape: () => _listFocus.requestFocus(),
            ),
          ),
          SizedBox(width: k.s.m),
          SkinButton(
            key: const Key('settings-only-changed'),
            label: s.pc.onlyChanged,
            icon: Icons.filter_list_rounded,
            kind: ButtonKind.toggle,
            selected: _onlyChanged,
            size: ButtonSize.small,
            tooltip: s.pc.onlyChangedTip,
            onPressed: () => setState(() => _onlyChanged = !_onlyChanged),
          ),
        ]),
        if (_words.isNotEmpty) ...[
          SizedBox(height: k.s.s),
          Wrap(key: const Key('settings-found'), spacing: k.s.s, runSpacing: k.s.xs, crossAxisAlignment: WrapCrossAlignment.center, children: [
            if (found.isEmpty) Text(s.pc.settingsNone, style: k.text(k.t.bodySmall, k.c.textSecondary)),
            for (final (x, h) in found.take(12))
              SkinButton(
                key: Key('settings-found-${x.name}-${found.indexOf((x, h))}'),
                label: atTech((x, h)) ? s.pc.foundAtTechnician(h, s.se.groupName(x)) : s.pc.foundIn(h, s.se.groupName(x)),
                size: ButtonSize.small,
                onPressed: () => _choose(x, say: true),
              ),
            if (techFound)
              SkinButton(
                key: const Key('settings-switch-technician'),
                label: s.pc.switchToTechnician,
                tooltip: s.pc.switchToTechnicianTip,
                icon: Icons.engineering_outlined,
                size: ButtonSize.small,
                onPressed: () => _setLaptop(LaptopDraft.userLevel, UserLevel.technician),
              ),
          ]),
        ],
      ]),
    );
  }

  static IconData _groupIcon(SettingsGroup g) => switch (g) {
        SettingsGroup.general => Icons.tune_rounded,
        SettingsGroup.guests => Icons.translate_rounded,
        SettingsGroup.venues => Icons.location_city_outlined,
        SettingsGroup.projector => Icons.videocam_outlined,
        SettingsGroup.audio => Icons.speaker_outlined,
        SettingsGroup.kit => Icons.router_outlined,
        SettingsGroup.playback => Icons.playlist_play_rounded,
        SettingsGroup.showDay => Icons.event_outlined,
        SettingsGroup.preShow => Icons.view_timeline_outlined,
        SettingsGroup.files => Icons.folder_outlined,
        SettingsGroup.keyboard => Icons.keyboard_outlined,
      };
}

/// Where a setting is kept, as a small label: Laptop or Show file (its tooltip and a screen reader
/// say more).
class HomeChip extends StatelessWidget {
  const HomeChip(this.home, {super.key, required this.strings});

  final SettingHome home;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    final c = k.c;
    final laptop = home == SettingHome.laptop;
    final se = strings.se;
    return Tooltip(
      message: laptop ? se.homeLaptopTip : se.homeShowTip,
      excludeFromSemantics: true,
      child: Semantics(
        label: '${laptop ? se.homeLaptop : se.homeShow}: ${laptop ? se.homeLaptopTip : se.homeShowTip}',
        excludeSemantics: true,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: k.s.s, vertical: 2),
          decoration: BoxDecoration(
            border: Border.all(color: laptop ? c.borderStrong : c.accentBorder),
            borderRadius: BorderRadius.circular(k.r.s),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(laptop ? Icons.laptop_rounded : Icons.description_outlined, size: 13, color: laptop ? c.textSecondary : c.accentForeground),
            SizedBox(width: k.s.xs),
            Text(laptop ? se.homeLaptop : se.homeShow, style: k.text(k.t.caption, laptop ? c.textSecondary : c.accentForeground)),
          ]),
        ),
      ),
    );
  }
}

/// One choice of a short list (the language, show mode, the monitor): its words, the chosen one
/// framed in the accent. A focus stop: Space or Enter chooses it.
/// 0.50.0 (P16, item 31's leftover): the focus ring of [SkinOption] (the two radio cards look and act alike).
class ChoiceRow extends StatefulWidget {
  const ChoiceRow({super.key, required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  State<ChoiceRow> createState() => _ChoiceRowState();
}

class _ChoiceRowState extends State<ChoiceRow> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    final c = k.c;
    final label = widget.label;
    final selected = widget.selected;
    final onTap = widget.onTap;
    final off = onTap == null;
    return Padding(
      padding: EdgeInsets.only(bottom: k.s.xs),
      child: Semantics(
        selected: selected,
        inMutuallyExclusiveGroup: true,
        button: true,
        enabled: !off,
        label: label,
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          onFocusChange: (f) => setState(() => _focused = f),
          borderRadius: BorderRadius.circular(k.r.m),
          focusColor: Colors.transparent,
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: k.s.m + 2, vertical: k.s.s),
            decoration: BoxDecoration(
              color: selected ? c.selection : c.panel,
              border: Border.all(color: _focused ? c.focusRing : (selected ? c.accentBorder : c.border), width: _focused || selected ? 2 : 1),
              borderRadius: BorderRadius.circular(k.r.m),
            ),
            child: Row(children: [
              Expanded(child: Text(label, style: k.text(k.t.body, off ? c.textDisabled : c.textPrimary))),
              Icon(selected ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
                  color: selected ? c.accentForeground : c.textSecondary, size: 20),
            ]),
          ),
        ),
      ),
    );
  }
}

/// One skin: its swatches, name and description; the chosen one framed in the accent. An imported
/// skin has a remove button (P8).
class SkinOption extends StatefulWidget {
  const SkinOption(
      {super.key,
      required this.skin,
      required this.name,
      required this.description,
      required this.selected,
      required this.onTap,
      this.onRemove,
      this.removeLabel = ''});

  final Skin skin;
  final String name;
  final String description;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onRemove;
  final String removeLabel;

  @override
  State<SkinOption> createState() => _SkinOptionState();
}

class _SkinOptionState extends State<SkinOption> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    final c = k.c;
    final sw = widget.skin.c;
    final selected = widget.selected;
    return Padding(
      padding: EdgeInsets.only(bottom: k.s.s),
      child: Semantics(
        selected: selected,
        inMutuallyExclusiveGroup: true,
        button: true,
        label: '${widget.name}. ${widget.description}',
        excludeSemantics: true,
        child: InkWell(
          key: Key('skin-${widget.skin.id}'),
          onTap: widget.onTap,
          onFocusChange: (f) => setState(() => _focused = f),
          borderRadius: BorderRadius.circular(k.r.m),
          focusColor: Colors.transparent,
          child: Container(
            padding: EdgeInsets.all(k.s.m),
            decoration: BoxDecoration(
              color: selected ? c.selection : c.panel,
              border: Border.all(
                color: _focused ? c.focusRing : (selected ? c.accentBorder : c.border),
                width: _focused || selected ? 2 : 1,
              ),
              borderRadius: BorderRadius.circular(k.r.m),
            ),
            child: Row(children: [
              // The skin's own colours: background, panel, accent, text, warning, BLACKOUT.
              Container(
                width: 96,
                height: 32,
                decoration: BoxDecoration(
                  color: sw.background,
                  border: Border.all(color: c.borderStrong),
                  borderRadius: BorderRadius.circular(k.r.s),
                ),
                padding: const EdgeInsets.all(4),
                child: Row(children: [
                  for (final col in [sw.panel, sw.accent, sw.textPrimary, sw.warning, sw.blackout])
                    Expanded(child: Container(margin: const EdgeInsets.symmetric(horizontal: 1.5), color: col)),
                ]),
              ),
              SizedBox(width: k.s.l),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(widget.name, style: k.text(k.t.body, c.textPrimary)),
                  Text(widget.description, style: k.text(k.t.bodySmall, c.textSecondary)),
                ]),
              ),
              if (widget.onRemove != null)
                // 0.49.0 (item 31, fix 3): a square Destructive icon button
                Padding(
                  padding: EdgeInsets.only(right: k.s.m),
                  child: SkinButton(
                    key: Key('skin-remove-${widget.skin.id}'),
                    label: '',
                    kind: ButtonKind.destructive,
                    tooltip: widget.removeLabel,
                    semanticLabel: widget.removeLabel,
                    focusable: true,
                    minWidth: 32,
                    padding: 0,
                    icon: Icons.delete_outline_rounded,
                    onPressed: widget.onRemove,
                  ),
                ),
              Icon(selected ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
                  color: selected ? c.accentForeground : c.textSecondary, size: 20),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A check's line from the pre-show checks (its state, finding and fix), in a group that it belongs
/// to: the projector, the hub's card, the time zone, the power plan (with its Switch button).
class CheckLine extends StatelessWidget {
  const CheckLine({super.key, required this.result, required this.strings});

  final CheckResult result;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    final scope = AppScope.of(context);
    final checks = scope.checks;
    final s = strings;
    final r = result;
    final canFix = r.fixAction != null && checks.fixer != null;
    final filmLoaded = scope.playback.state.locked;
    return Padding(
      padding: EdgeInsets.only(bottom: k.s.s),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 104, child: Align(alignment: Alignment.centerLeft, child: StatusChip(s.checkStatus(r.status), tone: checkTone(r.status)))),
        SizedBox(width: k.s.m),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.msg(r.titleMsg), style: k.text(k.t.body, k.c.textPrimary)),
            Text(s.msg(r.detailMsg), style: k.text(k.t.bodySmall, k.c.textSecondary)),
            if (r.fixMsg != null) Text(s.checkFix(s.msg(r.fixMsg!)), style: k.text(k.t.bodySmall, k.c.accentForeground)),
          ]),
        ),
        if (canFix)
          Padding(
            padding: EdgeInsets.only(left: k.s.m),
            child: SkinButton(
              key: Key('settings-fix-${r.id}'),
              label: s.checkFixButton(r.fixAction!),
              onPressed: filmLoaded || checks.fixing || checks.running ? null : () => checks.fix(r),
              focusable: true,
            ),
          ),
      ]),
    );
  }
}
