// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The profile editor of the Profiles panel (P9; op-app's Profiles tab, docs/show-profile.md): a
/// form and the INI text, checked as the operator types with the hub's own rules and messages (the
/// core's show_profile.dart, a port of op-app's profile.js, itself of show_profile.c); the USB card
/// it is for, moved with its routes, and "works on both cards"; Save to card, Save and apply, Download
/// .ini. The hub checks every file again: its refusal (`INVALID` with the line) opens the INI text at
/// that line's words. A dialog: the key map is off in it but BLACKOUT (B outside the text fields, and
/// the button); Esc closes (asks when unsaved), Ctrl+S saves to the card.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../l10n/kit_strings.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import '../../ui/chips.dart' show CapsText;
import '../../ui/dialog_footer.dart';
import '../../ui/toggle_row.dart';
import '../editor/editor_frame.dart' show DropArrow;
import 'kit_actions.dart';

/// What the editor starts from: a file's name and its profile (parsed, or made here), and its text
/// when it came from the card.
class ProfileDraft {
  ProfileDraft({required this.name, required this.profile, this.text, this.parseError = '', this.isNew = false, this.langNotes = ''});

  /// A file read from the card: parsed with the hub's rules; a file the parser stops in opens as text.
  factory ProfileDraft.fromText(String name, String text) {
    final r = parseProfile(text);
    return ProfileDraft(
      name: name,
      profile: r.profile,
      text: text,
      parseError: r.ok ? '' : (r.line > 0 ? 'line ${r.line}: ${r.message}' : r.message),
      langNotes: r.notes,
    );
  }

  final String name;
  final ShowProfile profile;
  final String? text;
  final String parseError;

  /// 0.46.0 (P12q): the file's language codes the hub's rules rewrite to ISO 639-3 (`broadcast.2.lang gre -> ell`;
  /// docs/show-profile.md "Language codes"); '' when none.
  final String langNotes;

  /// Not on the card yet (new, or a copy of the live profile): unsaved from the start.
  final bool isNew;
}

Future<void> showProfileEditor(BuildContext context, ProfileDraft d, {Set<String> existing = const {}}) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => ProfileEditor(draft: d, existing: existing),
);

class ProfileEditor extends StatefulWidget {
  const ProfileEditor({super.key, required this.draft, this.existing = const {}});

  final ProfileDraft draft;

  /// The library's file names (to ask before one is replaced).
  final Set<String> existing;

  @override
  State<ProfileEditor> createState() => _ProfileEditorState();
}

class _ProfileEditorState extends State<ProfileEditor> {
  late final _file = TextEditingController(text: widget.draft.name);
  late ShowProfile _p = widget.draft.profile;
  late var _textMode = widget.draft.parseError.isNotEmpty;
  late final _text = TextEditingController(text: widget.draft.text ?? serializeProfile(widget.draft.profile));
  late var _textErr = widget.draft.parseError;
  late var _dirty = widget.draft.isNew;

  /// The form's fields are made again from the profile when it changes as a whole (the text, the card).
  var _gen = 0;

  /// Numbers typed that are not whole numbers, by field: the profile keeps its last good value.
  final _fieldErr = <String, String>{};
  /// 0.46.0 (P12q): a file whose language codes the hub rewrites says so when it opens (the save writes ISO 639-3).
  late Msg? _note = widget.draft.langNotes.isEmpty ? null : Msg('text', kt.langsRewritten(widget.draft.langNotes));
  var _noteOk = true;

  @override
  void dispose() {
    _file.dispose();
    _text.dispose();
    super.dispose();
  }

  KitText get kt => AppScope.of(context).strings.kt;
  HubStatus? get _hub => AppScope.of(context).kit.view.hub;
  int get _hubChannels => _hub?.channels ?? _p.inputChannels;
  bool get _library => _hub?.features.profiles ?? false;
  bool get _locked => _hub?.showMode ?? false;

  String get _currentText => _textMode ? _text.text : serializeProfile(_p);

  /// 0.46.3 (P12t, our bench finding of 2026-10-25): every profile the player writes (saved on the kit or to a
  /// file) carries `[show] presentation_ms`: the show's T, else 800 ([defaultPresentationMs], 0.54.2;
  /// [ensurePresentationMs]); a profile without it boots "presentation time off". The editor shows the T it added; null = the profile had one.
  int? _ensureT() {
    final t = ensurePresentationMs(_currentText, AppScope.of(context).playback.state.show.sync.presentationMs);
    if (t.added == null) return null;
    setState(() {
      if (_textMode) {
        _text.text = t.text;
      } else {
        _p = parseProfile(t.text).profile;
        _gen++;
      }
    });
    return t.added;
  }

  /// 0.46.0 (P12q): a language typed as the hub stores it (`el`, `gre`, `pt-BR` -> ISO 639-3), else as typed (the
  /// field's check then says what is wrong).
  static String _lang(String v) {
    final code = profileLang(v);
    return code.isNotEmpty ? code : v.trim().toLowerCase();
  }

  /// The profile the editor holds: the form's, or the INI text's when it parses to the end.
  ShowProfile? get _held {
    if (!_textMode) return _p;
    final r = parseProfile(_text.text);
    return r.line > 0 ? null : r.profile;
  }

  /// The hub's card check (show_profile_for_card()): a file with routes for this hub's card is taken.
  String get _cardErr {
    final h = _held;
    return h == null ? '' : (forCard(h, _hubChannels).message ?? '');
  }

  String get _problem {
    final p = _textMode ? _textErr : (_fieldErr.values.isNotEmpty ? _fieldErr.values.first : validateProfile(_p));
    return p.isNotEmpty ? p : sizeError(_currentText);
  }

  void _set(void Function(ShowProfile d) f) {
    setState(() {
      final n = _p.copy();
      f(n);
      _p = n;
      _dirty = true;
    });
  }

  /// 0.23.0 (P11l): the selected film's broadcast names (Sound and subtitles) into the broadcasts on
  /// the same USB channels; the operator checks them and saves. Null when no film is selected.
  Widget? _namesFromFilm(BuildContext context) {
    final scope = AppScope.of(context);
    final tk = scope.strings.tk;
    final st = scope.playback.state;
    final items = st.show.items;
    final item = st.selected >= 0 && st.selected < items.length ? items[st.selected] : null;
    if (item == null || item.isIntermission) return null;
    final rec = FilmTracksRecord.of(item);
    final k = Skin.of(context);
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: k.s.xs),
        child: Tooltip(
          message: rec == null ? tk.namesFromFilmNone : tk.namesFromFilmTip,
          child: OutlinedButton.icon(
            key: const Key('pe-names-from-film'),
            icon: const Icon(Icons.subtitles_outlined, size: 16),
            label: Text(tk.namesFromFilm(item.displayTitle)),
            onPressed: rec == null || _textMode || _locked
                ? null
                : () {
                    var n = 0;
                    _set((d) => n = fillProfileNames(d, rec));
                    setState(() {
                      _gen++;
                      _note = Msg('text', tk.namesFilled(n));
                      _noteOk = n > 0;
                    });
                  },
          ),
        ),
      ),
    );
  }

  void _toText() => setState(() {
    _text.text = serializeProfile(_p);
    _textErr = '';
    _textMode = true;
  });

  void _toForm() {
    final r = parseProfile(_text.text);
    if (r.line > 0) {
      setState(() => _textErr = 'line ${r.line}: ${r.message}');
      return;
    }
    setState(() {
      _p = r.profile;
      _fieldErr.clear();
      _textMode = false;
      _gen++;
    });
  }

  void _onText(String t) {
    final r = parseProfile(t);
    setState(() {
      _dirty = true;
      _textErr = r.ok ? '' : (r.line > 0 ? 'line ${r.line}: ${r.message}' : r.message);
    });
  }

  void _note2(Msg m, {bool ok = true}) => setState(() {
    _note = m;
    _noteOk = ok;
  });

  /// The USB card and the routes change together (show-profile.md "The USB card").
  void _onCard(int n) {
    // P11w: the 16-channel card has one layout, sixteen mono versions (Mono 16); back to the 8-channel
    // card its mono layout (the phone streams above 4 then have no channel and say so)
    final r = n == maxStreams
        ? CardProfile.of(mono16Layout(_p))
        : (_p.inputChannels == maxStreams && n == 2 * maxBroadcasts ? CardProfile.of(mono8Layout(_p)) : moveToCard(_p, n));
    if (r.profile == null) {
      _note2(Msg('text', kt.moveFailed(n, r.message ?? '')), ok: false);
      return;
    }
    setState(() {
      final changed = n != _p.inputChannels;
      _p = r.profile!;
      _dirty = true;
      _gen++;
      if (changed) {
        _note = Msg('text', kt.movedToCard(n));
        _noteOk = true;
      }
    });
  }

  /// Routes for the other card too (that card's default layout), or none (0).
  void _onOther(int n) {
    final q = setOtherCard(_p, n);
    if (q == null) return;
    setState(() {
      _p = q;
      _dirty = true;
      _gen++;
      if (n != 0) {
        _note = Msg('text', kt.addedOtherCard(n));
        _noteOk = true;
      }
    });
  }

  Future<KitOutcome?> _save() async {
    final added = _ensureT();
    final name = _file.text.trim();
    final exists = widget.existing.contains(name);
    final cardErr = _cardErr;
    ({String title, String body, String yes})? before;
    if (cardErr.isNotEmpty) {
      before = (
        title: kt.saveOtherCardTitle(_held!.inputChannels),
        body: kt.saveOtherCardBody(cardErr, exists ? name : null),
        yes: kt.saveAnyway,
      );
    } else if (exists && _dirty) {
      before = (title: kt.overwriteTitle(name), body: kt.overwriteBody, yes: kt.overwrite);
    }
    final r = await runKitRequest(
      context,
      KitRequest.profile(KitCommand.profileSave, name, text: _currentText),
      from: 'profiles',
      before: before,
    );
    if (r == null || !mounted) return r;
    _note2(added == null || !r.ok ? r.msg : Msg('text', '${AppScope.of(context).strings.msg(r.msg)} ${kt.presentationAdded(added)}'), ok: r.ok);
    if (r.ok) {
      setState(() => _dirty = false);
    } else if (r.code == 'INVALID') {
      if (!_textMode) _toText();
      final line = r.body['line'];
      final m = r.body['message'] is String ? r.body['message'] as String : r.message;
      setState(() => _textErr = line is int && line > 0 ? 'line $line: $m' : m);
    }
    return r;
  }

  Future<void> _saveAndApply() async {
    final r = await _save();
    if (r == null || !r.ok || !mounted) return;
    final a = await runKitRequest(context, KitRequest.profile(KitCommand.profileApply, _file.text.trim()), from: 'profiles');
    if (a != null && mounted) _note2(a.msg, ok: a.ok);
  }

  Future<void> _download() async {
    final reads = AppScope.of(context).kit.reads;
    if (reads == null) return;
    final name = _file.text.trim().isEmpty ? 'profile.ini' : _file.text.trim();
    final added = _ensureT();
    final path = await reads.saveText(name, _currentText);
    if (path != null && mounted) _note2(Msg('text', '${kt.savedTo(path)}${added == null ? '' : ' ${kt.presentationAdded(added)}'}'));
  }

  Future<void> _close() async {
    if (_dirty && !await askCancelDefault(context, title: kt.closeUnsavedTitle, body: kt.closeUnsavedBody, yes: kt.closeAnyway)) {
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final c = k.c;
    final problem = _problem;
    final cardErr = _cardErr;
    final online = scope.kit.view.online && scope.kit.commands != null;
    final canSave = problem.isEmpty && _file.text.trim().isNotEmpty && online && !_locked && !scope.kit.busy;
    final size = MediaQuery.sizeOf(context);
    final viaRoutes = cardErr.isEmpty && _held != null && _held!.inputChannels != _hubChannels;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): _close,
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): () {
          if (canSave && _library) _save();
        },
      },
      // The focus in the dialog from the start, so Esc and Ctrl+S reach it before a field is touched.
      child: Focus(
        autofocus: true,
        child: Dialog(
          backgroundColor: c.panelRaised,
          insetPadding: EdgeInsets.all(k.s.xl),
          child: SizedBox(
            width: 1000,
            height: size.height * 0.9,
            child: Padding(
              padding: EdgeInsets.fromLTRB(k.s.xxl, k.s.xl, k.s.xxl, k.s.l),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Semantics(header: true, child: Text(kt.editorTitle, style: k.text(k.t.heading, c.textPrimary))),
                      SizedBox(width: k.s.xl),
                      SizedBox(
                        width: 280,
                        child: TextField(
                          key: const Key('pe-file'),
                          controller: _file,
                          decoration: InputDecoration(labelText: kt.fileLabel, isDense: true),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      const Spacer(),
                      ToggleRow<bool>(
                        key: const Key('pe-mode'),
                        segments: [
                          ToggleSegment(value: false, label: kt.formMode),
                          ToggleSegment(value: true, label: kt.iniMode),
                        ],
                        selected: {_textMode},
                        onSelectionChanged: (v) => v.first ? _toText() : _toForm(),
                      ),
                    ],
                  ),
                  SizedBox(height: k.s.m),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      problem.isNotEmpty ? kt.notValid(problem) : (_dirty ? kt.validUnsaved : kt.valid),
                      key: const Key('pe-valid'),
                      style: k.text(k.t.body, problem.isNotEmpty ? c.danger : c.success),
                    ),
                  ),
                  if (cardErr.isNotEmpty) ...[
                    SizedBox(height: k.s.xs),
                    Wrap(
                      spacing: k.s.s,
                      runSpacing: k.s.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(kt.cardRefused(cardErr), key: const Key('pe-card'), style: k.text(k.t.bodySmall, c.warning)),
                        if (!_textMode)
                          SkinButton(
                            key: const Key('pe-move'),
                            label: kt.moveToCard(_hubChannels),
                            focusable: true,
                            onPressed: () => _onCard(_hubChannels),
                          ),
                        if (!_textMode && _otherOf(_p.inputChannels) == _hubChannels)
                          SkinButton(
                            key: const Key('pe-both'),
                            label: kt.makeBoth,
                            focusable: true,
                            onPressed: () => _onOther(_hubChannels),
                          ),
                      ],
                    ),
                  ],
                  if (viaRoutes) Text(kt.viaRoutes(_hubChannels), style: k.text(k.t.caption, c.textSecondary)),
                  if (_locked && _library) Text(scope.strings.kt.profilesLocked, style: k.text(k.t.bodySmall, c.warning)),
                  SizedBox(height: k.s.m),
                  Expanded(
                    child: _textMode
                        ? TextField(
                            key: const Key('pe-text'),
                            controller: _text,
                            expands: true,
                            maxLines: null,
                            textAlignVertical: TextAlignVertical.top,
                            style: k
                                .text(k.t.bodySmall, c.textPrimary)
                                .copyWith(fontFamily: 'Consolas', fontFamilyFallback: const ['Courier New', 'monospace']),
                            decoration: InputDecoration(border: const OutlineInputBorder(), labelText: kt.iniMode),
                            onChanged: _onText,
                          )
                        : SingleChildScrollView(child: _form(context)),
                  ),
                  if (_note != null)
                    Padding(
                      padding: EdgeInsets.only(top: k.s.s),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          s.msg(_note!),
                          key: const Key('pe-note'),
                          style: k.text(k.t.bodySmall, _noteOk ? c.textPrimary : c.warning),
                        ),
                      ),
                    ),
                  SizedBox(height: k.s.m),
                  // 0.49.0 (item 31, fix 2): the shared footer: Download and Save to card secondary, Close, Save and
                  // apply the one Primary; every button 40 px.
                  DialogFooter(
                    padding: DialogFooter.inside,
                    secondary: [
                      OutlinedButton(
                        key: const Key('pe-download'),
                        onPressed: problem.isEmpty ? _download : null,
                        child: Text(kt.downloadIni),
                      ),
                      if (_library)
                        OutlinedButton(key: const Key('pe-save'), onPressed: canSave ? _save : null, child: Text(kt.saveToCard)),
                    ],
                    hint: kt.editorKeys,
                    cancel: TextButton(key: const Key('pe-close'), onPressed: _close, child: Text(kt.closeEditor)),
                    primary: !_library
                        ? null
                        : Tooltip(
                            message: cardErr.isNotEmpty ? kt.cannotApplyOther : '',
                            child: FilledButton(
                              key: const Key('pe-save-apply'),
                              onPressed: canSave && cardErr.isEmpty ? _saveAndApply : null,
                              child: Text(kt.saveAndApply),
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static int _otherOf(int n) => n == 4 ? 8 : (n == 8 ? 4 : 0);

  // ---- the form ------------------------------------------------------------------------------------

  Widget _form(BuildContext context) {
    final k = Skin.of(context);
    final p = _p;
    final cards = <int>{4, 8, if (_hubChannels == maxStreams) maxStreams, p.inputChannels};
    final other = p.other.inputChannels != 0 ? p.other.inputChannels : _otherOf(p.inputChannels);
    final both = p.other.inputChannels != 0;
    final gap = SizedBox(width: k.s.l);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Legend(kt.showSection),
        Wrap(
          spacing: k.s.l,
          runSpacing: k.s.s,
          children: [
            _text2('name', kt.showName, p.name, (v) => _set((d) => d.name = v), max: nameMaxBytes, width: 460),
            _num(
              'presentation',
              kt.presentationLabel,
              p.presentationMs,
              (v) => _set((d) {
                d.presentationMs = v;
                if (v != 0) d.extraDelayMs = 0; // T decides every delay (show-profile.md "Presentation time")
              }),
              help: kt.presentationHelp,
              empty: 0,
              width: 460,
            ),
            _num(
              'delay',
              kt.extraDelay,
              p.extraDelayMs,
              (v) => _set((d) => d.extraDelayMs = v),
              help: p.presentationMs != 0 ? kt.extraDelayWithT : '0..$delayMaxMs ms',
              enabled: !(p.presentationMs != 0 && p.extraDelayMs == 0),
              keyExtra: '${p.presentationMs != 0}-${p.extraDelayMs}',
            ),
            _num(
              'power',
              kt.txPowerLabel,
              p.txPowerDbm,
              (v) => _set((d) => d.txPowerDbm = v),
              help: '$txPowerMinDbm..$txPowerMaxDbm dBm',
            ),
            SizedBox(
              width: 420,
              child: DropdownButtonFormField<int>(
                key: ValueKey('pe-card-$_gen-${p.inputChannels}'),
                initialValue: p.inputChannels,
                isExpanded: true,
                icon: const DropArrow(),
                decoration: InputDecoration(labelText: kt.usbCardLabel),
                items: [for (final n in cards) DropdownMenuItem(value: n, child: Text(kt.cardChoice(n, n == _hubChannels)))],
                onChanged: (n) => n == null ? null : _onCard(n),
              ),
            ),
          ],
        ),
        if (other != 0)
          CheckboxListTile(
            key: const Key('pe-both-check'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: both,
            title: Text(kt.worksOnBoth(other)),
            subtitle: Text(kt.worksOnBothHelp),
            onChanged: (v) => _onOther(v == true ? other : 0),
          ),
        ?_namesFromFilm(context),
        for (var i = 0; i < p.broadcasts.length; i++) _broadcast(context, i),
        ..._phones(context),
        _Legend(kt.multicastLegend),
        CheckboxListTile(
          key: const Key('pe-mcast'),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: p.multicast.enabled,
          title: Text(kt.multicastLegend),
          onChanged: (v) => _set((d) => d.multicast.enabled = v == true),
        ),
        if (p.multicast.enabled)
          Wrap(
            spacing: k.s.l,
            runSpacing: k.s.s,
            children: [
              for (var i = 0; i < p.multicast.groups.length; i++)
                _text2(
                  'group$i',
                  kt.group(i + 1),
                  p.multicast.groups[i],
                  (v) => _set((d) => d.multicast.groups[i] = v.trim()),
                  width: 220,
                ),
              for (var i = 0; i < p.phones.length; i++)
                if (p.phoneInUse(i))
                  _text2(
                    'pgroup$i',
                    kt.phoneGroup(i + 1),
                    p.multicast.phoneGroups[i],
                    (v) => _set((d) => d.multicast.phoneGroups[i] = v.trim()),
                    width: 260,
                  ),
              SizedBox(
                width: 260,
                child: CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: p.multicast.sap,
                  title: Text(kt.sap),
                  onChanged: (v) => _set((d) => d.multicast.sap = v == true),
                ),
              ),
              SizedBox(
                width: 300,
                child: CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: p.multicast.doubleSend,
                  title: Text(kt.doubleSend),
                  onChanged: (v) => _set((d) => d.multicast.doubleSend = v == true),
                ),
              ),
            ],
          ),
        ..._plan(context),
        gap,
      ],
    );
  }

  /// P11w (ADR-0025, ADR-0022): the film plan's keys, `[multicast] hub_encode_max` and `quality` (they
  /// also describe the laptop encoder's share, so they show whether multicast is on or not), and the
  /// touchscreen's language `[show] ui_lang`.
  List<Widget> _plan(BuildContext context) {
    final k = Skin.of(context);
    final p = _p;
    return [
      _Legend(kt.planLegend),
      Wrap(spacing: k.s.l, runSpacing: k.s.s, children: [
        _drop<int>('hub-encode-max', kt.hubEncodeMaxLabel, p.hubEncodeMax,
            [(0, kt.hubEncodeMaxDefault), for (var n = 1; n <= hubEncodeMaxLimit; n++) (n, '$n')], (v) => _set((d) => d.hubEncodeMax = v)),
        _drop<int>('quality', kt.qualityLabel, p.qualityKbps, [for (final q in [qualityAuto, ...qualityValues]) (q, kt.qualityChoice(q))],
            (v) => _set((d) => d.qualityKbps = v)),
        _text2('ui-lang', kt.uiLangLabel, p.uiLang, (v) => _set((d) => d.uiLang = v.trim()), width: 300, help: kt.uiLangHelp),
      ]),
      Padding(
        padding: EdgeInsets.only(top: k.s.xs),
        child: Text(kt.planHelp, style: k.text(k.t.bodySmall, k.c.textSecondary)),
      ),
    ];
  }

  /// The phone-only streams the form shows: as many as the card has channels beyond the four
  /// broadcasts (four at least, twelve on the 16-channel card), and any other one the file uses.
  static bool _phoneShown(ShowProfile p, int i) =>
      i < (p.inputChannels - maxBroadcasts).clamp(maxPhoneStreams, maxPhoneStreamsAll) || p.phoneInUse(i);

  /// P11q: the phone-only streams ([phone.1..4], ADR-0019): a switch each (switchPhone: its own route
  /// when free, else the first free channel), its name, language, program info and route when on, a
  /// way to remove one that is off but named; the Mono 8 layout on the 8-channel card. P11w: up to
  /// twelve ([phone.1..12]) and the Mono 16 layout on the 16-channel card (ADR-0020).
  List<Widget> _phones(BuildContext context) {
    final k = Skin.of(context);
    final p = _p;
    final both = p.other.inputChannels != 0;
    final mono8 = isMono8Layout(p);
    final sixteen = p.inputChannels == maxStreams || _hubChannels == maxStreams;
    final mono16 = isMono16Layout(p);
    // 0.54.0 (P24): the 16-channel layout the profile routes (the hall's pair, shared or with a copy, or mono 16)
    final layout16 = sixteenLayoutOf(p);
    Widget layoutButton(String id, String tip, String label, ShowProfile Function(ShowProfile) to, String done) => Tooltip(
          message: tip,
          child: OutlinedButton.icon(
            key: Key('pe-$id'),
            icon: const Icon(Icons.view_week_outlined, size: 18),
            label: Text(label),
            onPressed: layout16 == id
                ? null
                : () {
                    _set((d) {
                      final m = to(d);
                      d
                        ..inputChannels = m.inputChannels
                        ..broadcasts = m.broadcasts
                        ..phones = m.phones
                        ..other = m.other
                        ..lineOut = m.lineOut;
                    });
                    setState(() {
                      _gen++;
                      _note = Msg('text', done);
                      _noteOk = true;
                    });
                  },
          ),
        );
    return [
      _Legend(kt.phonesLegend),
      Text(sixteen ? kt.phonesHelp16 : kt.phonesHelp, style: k.text(k.t.bodySmall, k.c.textSecondary)),
      if (sixteen)
        Padding(
          padding: EdgeInsets.only(top: k.s.s, bottom: k.s.s),
          child: Row(children: [
            Tooltip(
              message: kt.mono16Tip,
              child: OutlinedButton.icon(
                key: const Key('pe-mono16'),
                icon: const Icon(Icons.view_week_outlined, size: 18),
                label: Text(kt.mono16Button),
                onPressed: mono16
                    ? null
                    : () {
                        _set((d) {
                          final m = mono16Layout(d);
                          d
                            ..inputChannels = m.inputChannels
                            ..broadcasts = m.broadcasts
                            ..phones = m.phones
                            ..other = m.other;
                        });
                        setState(() {
                          _gen++;
                          _note = Msg('text', kt.mono16Done);
                          _noteOk = true;
                        });
                      },
              ),
            ),
            SizedBox(width: k.s.m),
            if (mono16) Expanded(child: Text(kt.mono16Already, key: const Key('pe-mono16-already'), style: k.text(k.t.bodySmall, k.c.textSecondary))),
          ]),
        ),
      // 0.54.0 (P24): the layouts with the hall's own stereo pair (the film's Original on USB 1+2)
      if (sixteen)
        Padding(
          padding: EdgeInsets.only(bottom: k.s.s),
          child: Wrap(spacing: k.s.m, runSpacing: k.s.s, crossAxisAlignment: WrapCrossAlignment.center, children: [
            layoutButton('hall16', kt.hallSharedTip, kt.hallSharedButton, (d) => hallLayout(d, shared: true), kt.hallSharedDone),
            layoutButton('hall16c', kt.hallCopyTip, kt.hallCopyButton, (d) => hallLayout(d, shared: false), kt.hallCopyDone),
            if (layout16 != null && layout16 != 'mono16')
              Text(kt.layoutAlready(layout16), key: Key('pe-$layout16-already'), style: k.text(k.t.bodySmall, k.c.textSecondary)),
          ]),
        )
      else if (p.inputChannels == 8 || p.inputChannels == 4)
        Padding(
          padding: EdgeInsets.only(top: k.s.s, bottom: k.s.s),
          child: Row(children: [
            Tooltip(
              message: kt.mono8Tip,
              child: OutlinedButton.icon(
                key: const Key('pe-mono8'),
                icon: const Icon(Icons.view_week_outlined, size: 18),
                label: Text(kt.mono8Button),
                onPressed: mono8
                    ? null
                    : () {
                        _set((d) {
                          final m = mono8Layout(d);
                          d
                            ..inputChannels = m.inputChannels
                            ..broadcasts = m.broadcasts
                            ..phones = m.phones
                            ..other = m.other;
                        });
                        setState(() {
                          _note = Msg('text', kt.mono8Done);
                          _noteOk = true;
                        });
                      },
              ),
            ),
            SizedBox(width: k.s.m),
            if (mono8) Expanded(child: Text(kt.mono8Already, key: const Key('pe-mono8-already'), style: k.text(k.t.bodySmall, k.c.textSecondary))),
          ]),
        ),
      for (var i = 0; i < p.phones.length; i++)
        if (_phoneShown(p, i)) _phone(context, i, both),
    ];
  }

  Widget _phone(BuildContext context, int i, bool both) {
    final k = Skin.of(context);
    final p = _p;
    final ph = p.phones[i];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      CheckboxListTile(
        key: Key('pe-p$i-enabled'),
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: ph.enabled,
        title: Text('${kt.phoneLegend(i + 1)}${ph.name.isEmpty ? '' : ': ${ph.name}'}', style: k.sectionLabel),
        onChanged: (v) => _set((d) => switchPhone(d, i, v == true)),
      ),
      if (!ph.enabled && ph.inUse)
        Padding(
          padding: EdgeInsets.only(left: k.s.xl, bottom: k.s.s),
          child: Row(children: [
            Text(kt.phoneKeptOff, style: k.text(k.t.bodySmall, k.c.textSecondary)),
            SizedBox(width: k.s.m),
            TextButton(
              key: Key('pe-p$i-remove'),
              onPressed: () => _set((d) => d.phones[i]
                ..name = ''
                ..lang = ''
                ..programInfo = ''),
              child: Text(kt.phoneRemove),
            ),
          ]),
        ),
      if (ph.enabled)
        Padding(
          padding: EdgeInsets.only(left: k.s.xl, bottom: k.s.m),
          child: Wrap(spacing: k.s.l, runSpacing: k.s.s, children: [
            _text2('p$i-name', kt.bcName, ph.name, (v) => _set((d) => d.phones[i].name = v), max: bcastNameMaxBytes, width: 360),
            _text2('p$i-lang', kt.language, ph.lang, (v) => _set((d) => d.phones[i].lang = _lang(v)), width: 200, help: kt.langHelp(ph.lang)),
            _text2('p$i-info', kt.programInfo, ph.programInfo, (v) => _set((d) => d.phones[i].programInfo = v), max: programInfoMaxBytes, width: 360),
            ..._route('p$i', ph.route, p.inputChannels, both ? p.inputChannels : 0, (r) => _set((d) => d.phones[i].route = r)),
            if (both)
              ..._route('p$i-other', p.other.phoneRoutes[i], p.other.inputChannels, p.other.inputChannels,
                  (r) => _set((d) => d.other.phoneRoutes[i] = r)),
          ]),
        ),
    ]);
  }

  Widget _broadcast(BuildContext context, int i) {
    final k = Skin.of(context);
    final p = _p;
    final b = p.broadcasts[i];
    final both = p.other.inputChannels != 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CheckboxListTile(
          key: Key('pe-b$i-enabled'),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: b.enabled,
          title: Text(kt.broadcastLegend(i + 1), style: k.sectionLabel),
          onChanged: (v) => _set((d) => d.broadcasts[i].enabled = v == true),
        ),
        if (b.enabled)
          Padding(
            padding: EdgeInsets.only(left: k.s.xl, bottom: k.s.m),
            child: Wrap(
              spacing: k.s.l,
              runSpacing: k.s.s,
              children: [
                _text2(
                  'b$i-name',
                  kt.bcName,
                  b.name,
                  (v) => _set((d) => d.broadcasts[i].name = v),
                  max: bcastNameMaxBytes,
                  width: 360,
                  hint: kt.bcNameHint,
                ),
                _text2(
                  'b$i-lang',
                  kt.language,
                  b.lang,
                  (v) => _set((d) => d.broadcasts[i].lang = _lang(v)),
                  width: 200,
                  help: kt.langHelp(b.lang),
                ),
                _text2(
                  'b$i-info',
                  kt.programInfo,
                  b.programInfo,
                  (v) => _set((d) => d.broadcasts[i].programInfo = v),
                  max: programInfoMaxBytes,
                  width: 360,
                ),
                _drop<String>('b$i-preset', kt.preset, b.preset, [
                  for (final x in presets) (x, x),
                ], (v) => _set((d) => d.broadcasts[i].preset = v)),
                _num('b$i-rtn', kt.rtn, b.rtn, (v) => _set((d) => d.broadcasts[i].rtn = v), help: '0..15'),
                _drop<String>('b$i-board', kt.board, b.board, [
                  ('A', kt.boardA),
                  ('B', kt.boardB),
                ], (v) => _set((d) => d.broadcasts[i].board = v)),
                // 0.46.0 (P12q): four slots per board (Option A; 2..3 only on Inclusia's TDM builds)
                _drop<int>('b$i-slot', kt.slotField, b.slot, [
                  (0, kt.slotL),
                  (1, kt.slotR),
                  (2, kt.slotTdm(2)),
                  (3, kt.slotTdm(3)),
                ], (v) => _set((d) => d.broadcasts[i].slot = v)),
                ..._route(
                  'b$i',
                  b.route,
                  p.inputChannels,
                  both ? p.inputChannels : 0,
                  (r) => _set((d) => d.broadcasts[i].route = r),
                ),
                if (both)
                  ..._route(
                    'b$i-other',
                    p.other.routes[i],
                    p.other.inputChannels,
                    p.other.inputChannels,
                    (r) => _set((d) => d.other.routes[i] = r),
                  ),
                _text2(
                  'b$i-id',
                  kt.broadcastId,
                  b.broadcastId == 0 ? '0' : '0x${b.broadcastId.toRadixString(16).toUpperCase().padLeft(6, '0')}',
                  (v) {
                    final t = v.trim();
                    final n = RegExp(r'^0[xX][0-9a-fA-F]+$').hasMatch(t)
                        ? int.tryParse(t.substring(2), radix: 16)
                        : (RegExp(r'^\d+$').hasMatch(t) ? int.tryParse(t) : null);
                    if (n == null) {
                      setState(() => _fieldErr['b$i-id'] = kt.broadcastIdBad);
                    } else {
                      _fieldErr.remove('b$i-id');
                      _set((d) => d.broadcasts[i].broadcastId = n);
                    }
                  },
                  width: 220,
                  help: kt.broadcastIdHelp,
                ),
                SizedBox(
                  width: 380,
                  child: CheckboxListTile(
                    key: Key('pe-b$i-enc'),
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: b.encrypted,
                    title: Text(kt.encrypted),
                    onChanged: (v) => _set((d) => d.broadcasts[i].encrypted = v == true),
                  ),
                ),
                if (b.encrypted)
                  _text2(
                    'b$i-code',
                    kt.code,
                    b.broadcastCode,
                    (v) => _set((d) => d.broadcasts[i].broadcastCode = v),
                    max: bcastCodeMaxBytes,
                  ),
              ],
            ),
          ),
      ],
    );
  }

  /// One route: a USB channel and the channel it is mixed to mono with (none = mono); [card] names
  /// the card when the profile has routes for both.
  List<Widget> _route(String key, ProfileRoute r, int channels, int card, void Function(ProfileRoute r) set) {
    final chans = [for (var c = 0; c < channels; c++) (c, 'USB ${c + 1}')];
    return [
      _drop<int>(
        '$key-usb',
        kt.usbChannelField(card),
        r.usbChannel.clamp(0, channels - 1),
        chans,
        (v) => set(ProfileRoute(usbChannel: v, mix: r.mix && r.mixWith != v, mixWith: r.mixWith)),
      ),
      _drop<int>('$key-mix', kt.mixedWith(card), r.mix ? r.mixWith : -1, [
        (-1, kt.mixNone),
        for (final c in chans)
          if (c.$1 != r.usbChannel) c,
      ], (v) => set(ProfileRoute(usbChannel: r.usbChannel, mix: v >= 0, mixWith: v < 0 ? 0 : v))),
    ];
  }

  Widget _drop<T>(String key, String label, T value, List<(T, String)> items, void Function(T v) onChanged) {
    final has = items.any((x) => x.$1 == value);
    return SizedBox(
      width: 220,
      child: DropdownButtonFormField<T>(
        key: ValueKey('pe-$key-$_gen-$value'),
        initialValue: has ? value : null,
        icon: const DropArrow(),
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        items: [
          for (final (v, t) in items)
            DropdownMenuItem(
              value: v,
              child: Text(t, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) {
          if (v != null) onChanged(v);
        },
      ),
    );
  }

  Widget _text2(
    String key,
    String label,
    String value,
    void Function(String v) onChanged, {
    int? max,
    double width = 300,
    String? hint,
    String? help,
  }) {
    final n = utf8Bytes(value);
    return SizedBox(
      width: width,
      child: TextFormField(
        key: ValueKey('pe-$key-$_gen'),
        initialValue: value,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          helperText: max != null ? kt.bytesOf(n, max) : help,
          errorText: _fieldErr[key] ?? (max != null && n > max ? kt.bytesOf(n, max) : null),
        ),
        onChanged: onChanged,
      ),
    );
  }

  Widget _num(
    String key,
    String label,
    int value,
    void Function(int v) onChanged, {
    String? help,
    int? empty,
    double width = 220,
    bool enabled = true,
    String keyExtra = '',
  }) {
    return SizedBox(
      width: width,
      child: TextFormField(
        key: ValueKey('pe-$key-$_gen-$keyExtra'),
        initialValue: '$value',
        enabled: enabled,
        keyboardType: const TextInputType.numberWithOptions(signed: true),
        decoration: InputDecoration(labelText: label, helperText: help, helperMaxLines: 3, errorText: _fieldErr[key]),
        onChanged: (t) {
          final v = t.trim().isEmpty && empty != null ? empty : int.tryParse(t.trim());
          if (v == null) {
            setState(() => _fieldErr[key] = kt.wholeNumber);
          } else {
            _fieldErr.remove(key);
            onChanged(v);
          }
        },
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    return Padding(
      padding: EdgeInsets.only(top: k.s.l, bottom: k.s.xs),
      child: CapsText(text, header: true),
    );
  }
}
