// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The pre-show template editor (0.33.0, P11y; ADR-0027 point 3): the template's name, its length and its
/// entries in order (each: what it is, its title in Greek and English, its file, picture, announcement or
/// prompt, its duration, the one elastic entry, whether it waits for GO), moved up and down; the prompt
/// cues as lines ("end-1:00 Lights to half"); the placeholders named. Checked by the template file's own
/// rules (the problems by their field), saved to the library at once (shared, or the venue's own copy).
library;

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../l10n/programme_strings.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import '../../ui/grouped_window.dart' show WindowSection;
import '../editor/editor_frame.dart' show DropArrow, EditorFrame, FieldPair;

/// Opens the editor on [template] (null = a new one); saved in [venue]'s own copies when given.
Future<PreShowTemplate?> showPreShowEditor(BuildContext context, {required PreShowLibrary library, PreShowTemplate? template, String? venue}) =>
    showDialog<PreShowTemplate>(
        context: context, barrierDismissible: false, builder: (_) => PreShowEditor(library: library, template: template, venue: venue));

class PreShowEditor extends StatefulWidget {
  const PreShowEditor({super.key, required this.library, this.template, this.venue});

  final PreShowLibrary library;
  final PreShowTemplate? template;
  final String? venue;

  @override
  State<PreShowEditor> createState() => _PreShowEditorState();
}

/// One entry as the editor holds it (texts as typed).
class _Row {
  _Row(PreShowEntry? e)
      : kind = e?.kind ?? EntryKind.slide,
        elastic = e?.elastic ?? false,
        endGo = e?.endGo ?? false,
        extra = e?.extra ?? const {} {
    titleEn.text = e?.title.en ?? '';
    titleEl.text = e?.title.el ?? '';
    file.text = e?.file ?? '';
    picture.text = e?.picture ?? '';
    announce.text = e?.announce ?? '';
    textEn.text = e?.text.en ?? '';
    textEl.text = e?.text.el ?? '';
    duration.text = e?.durationS == null ? '' : '${e!.durationS}';
  }

  EntryKind kind;
  bool elastic;
  bool endGo;
  final Map<String, Object?> extra;
  final titleEn = TextEditingController(), titleEl = TextEditingController();
  final file = TextEditingController(), picture = TextEditingController(), announce = TextEditingController();
  final textEn = TextEditingController(), textEl = TextEditingController();
  final duration = TextEditingController();
  final key = UniqueKey();

  void dispose() {
    for (final c in [titleEn, titleEl, file, picture, announce, textEn, textEl, duration]) {
      c.dispose();
    }
  }

  Map<String, Object?> toJson() {
    String? t(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    Object? bi(TextEditingController en, TextEditingController el) {
      final a = en.text.trim(), b = el.text.trim();
      if (a.isEmpty && b.isEmpty) return null;
      return a == b || b.isEmpty ? (a.isEmpty ? b : a) : {'en': a.isEmpty ? b : a, 'el': b};
    }

    final d = duration.text.trim();
    return {
      'kind': kind.json,
      'title': ?bi(titleEn, titleEl),
      if (kind == EntryKind.film || kind == EntryKind.music) 'file': ?t(file),
      'picture': ?t(picture),
      if (kind == EntryKind.announcement) 'announce': ?t(announce),
      'text': ?bi(textEn, textEl),
      if (!elastic && d.isNotEmpty) 'duration_s': int.tryParse(d) ?? d,
      if (elastic) 'elastic': true,
      'end': endGo ? 'go' : 'auto',
      ...extra,
    };
  }
}

class _PreShowEditorState extends State<PreShowEditor> {
  final _name = TextEditingController();
  final _id = TextEditingController();
  final _length = TextEditingController();
  final _cues = TextEditingController();
  late final List<_Row> _rows;
  late final List<Map<String, Object?>> _oscCues;
  bool _idTouched = false;
  List<String> _problems = const [];

  bool get _isNew => widget.template == null;

  @override
  void initState() {
    super.initState();
    final t = widget.template;
    _name.text = t?.name ?? '';
    _id.text = t?.id ?? '';
    _length.text = '${t?.lengthMin ?? 20}';
    _rows = [for (final e in t?.entries ?? const <PreShowEntry>[]) _Row(e)];
    if (_rows.isEmpty) _rows.add(_Row(null)..kind = EntryKind.music..elastic = true);
    _cues.text = [for (final c in t?.cues ?? const <Map<String, Object?>>[]) if (c['prompt'] is String) '${c['at']} ${c['prompt']}'].join('\n');
    _oscCues = [for (final c in t?.cues ?? const <Map<String, Object?>>[]) if (c['prompt'] is! String) c];
  }

  @override
  void dispose() {
    for (final c in [_name, _id, _length, _cues]) {
      c.dispose();
    }
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  void _changed() => setState(() => _problems = const []);

  void _nameChanged(String v) {
    if (_isNew && !_idTouched) _id.text = widget.library.freeId(VenueFile.idFrom(v));
    _changed();
  }

  PreShowTemplate? _build() {
    final cues = <Map<String, Object?>>[
      for (final l in _cues.text.split('\n'))
        if (l.trim().isNotEmpty) _cueOf(l.trim()),
      ..._oscCues,
    ];
    final json = {
      ...?widget.template?.extra,
      'format': PreShowTemplate.format,
      'version': PreShowTemplate.version,
      'id': _isNew ? _id.text.trim() : widget.template!.id,
      'name': _name.text.trim(),
      'length_min': int.tryParse(_length.text.trim()) ?? _length.text.trim(),
      if (widget.template?.startGo == false) 'start_mode': 'auto',
      'entries': [for (final r in _rows) r.toJson()],
      if (cues.isNotEmpty) 'cues': cues,
    };
    try {
      final t = PreShowTemplate.fromJson(json);
      if (_isNew && widget.library.template(t.id) != null && widget.venue == null) {
        setState(() => _problems = [AppScope.of(context).strings.pg.templateIdTaken(t.id)]);
        return null;
      }
      return t;
    } on PreShowException catch (e) {
      setState(() => _problems = e.problems);
      return null;
    }
  }

  /// "end-1:00 Lights to half" -> a prompt cue at end-1:00.
  static Map<String, Object?> _cueOf(String line) {
    final m = RegExp(r'^(\S+)\s+(.*)$').firstMatch(line);
    return m == null ? {'at': line, 'prompt': ''} : {'at': m[1], 'prompt': m[2]};
  }

  void _save() {
    final t = _build();
    if (t == null) return;
    widget.library.save(t, venue: widget.venue);
    Navigator.of(context).pop(t);
  }

  void _move(int i, int d) => setState(() {
        final j = i + d;
        if (j < 0 || j >= _rows.length) return;
        final r = _rows.removeAt(i);
        _rows.insert(j, r);
        _problems = const [];
      });

  String? _problemFor(String key) => _problems.where((p) => p.startsWith('$key:') || p.startsWith('$key.')).firstOrNull;

  Widget _text(String key, TextEditingController c, String label, {String hint = '', int lines = 1, ValueChanged<String>? onChanged}) => TextField(
        key: Key('preshow-$key'),
        controller: c,
        maxLines: lines,
        minLines: 1,
        decoration: InputDecoration(labelText: label, helperText: hint.isEmpty ? null : hint, helperMaxLines: 3, errorText: _problemFor(key), errorMaxLines: 3),
        onChanged: onChanged ?? (_) => _changed(),
      );

  Widget _entry(BuildContext context, ProgrammeText pg, int i) {
    final r = _rows[i];
    final k = Skin.of(context);
    final at = 'entries[$i]';
    return Container(
      key: r.key,
      margin: EdgeInsets.only(bottom: k.s.m),
      padding: EdgeInsets.all(k.s.m),
      decoration: BoxDecoration(
        color: r.elastic ? k.c.selection : k.c.panel,
        border: Border.all(color: _problems.any((p) => p.startsWith(at)) ? k.c.warning : k.c.border),
        borderRadius: BorderRadius.circular(k.r.m),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: k.s.m, children: [
        Row(children: [
          Text('${i + 1}.', style: k.text(k.t.body, k.c.textSecondary)),
          SizedBox(width: k.s.s),
          SizedBox(
            width: 220,
            child: DropdownButtonFormField<EntryKind>(
              key: Key('preshow-$at.kind'),
              initialValue: r.kind,
              icon: const DropArrow(),
              decoration: InputDecoration(labelText: pg.entryKind),
              items: [for (final x in EntryKind.values) DropdownMenuItem(value: x, child: Text(pg.kindName(x)))],
              onChanged: (x) => setState(() {
                r.kind = x ?? r.kind;
                if (r.elastic && r.kind != EntryKind.slide && r.kind != EntryKind.music) r.elastic = false;
                _problems = const [];
              }),
            ),
          ),
          SizedBox(width: k.s.m),
          SizedBox(width: 150, child: _text('$at.duration_s', r.duration, pg.durationS)),
          const Spacer(),
          if (r.kind == EntryKind.slide || r.kind == EntryKind.music)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Checkbox(
                  key: Key('preshow-$at.elastic'),
                  value: r.elastic,
                  onChanged: (v) => setState(() {
                        for (final o in _rows) {
                          o.elastic = false;
                        }
                        r.elastic = v ?? false;
                        _problems = const [];
                      })),
              Text(pg.elastic),
            ]),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Checkbox(key: Key('preshow-$at.go'), value: r.endGo, onChanged: (v) => setState(() => r.endGo = v ?? false)),
            Text(pg.waitsForGo),
          ]),
          // 0.49.0 (item 31, fix 3): icon buttons are square and framed like Secondary; the trash is Destructive.
          SizedBox(width: k.s.s),
          SkinButton(
              key: Key('preshow-$at.up'),
              label: '',
              tooltip: pg.moveUp,
              semanticLabel: pg.moveUp,
              focusable: true,
              minWidth: 32,
              padding: 0,
              icon: Icons.arrow_upward_rounded,
              onPressed: i == 0 ? null : () => _move(i, -1)),
          SizedBox(width: k.s.xs),
          SkinButton(
              key: Key('preshow-$at.down'),
              label: '',
              tooltip: pg.moveDown,
              semanticLabel: pg.moveDown,
              focusable: true,
              minWidth: 32,
              padding: 0,
              icon: Icons.arrow_downward_rounded,
              onPressed: i == _rows.length - 1 ? null : () => _move(i, 1)),
          SizedBox(width: k.s.xs),
          SkinButton(
              key: Key('preshow-$at.remove'),
              label: '',
              kind: ButtonKind.destructive,
              tooltip: pg.removeEntry,
              semanticLabel: pg.removeEntry,
              focusable: true,
              minWidth: 32,
              padding: 0,
              icon: Icons.delete_outline_rounded,
              onPressed: _rows.length == 1
                  ? null
                  : () => setState(() {
                        _rows.removeAt(i).dispose();
                        _problems = const [];
                      })),
        ]),
        FieldPair(_text('$at.title.en', r.titleEn, pg.titleEn), _text('$at.title.el', r.titleEl, pg.titleEl)),
        if (r.kind == EntryKind.film || r.kind == EntryKind.music)
          _text('$at.file', r.file, r.kind == EntryKind.film ? pg.filmFile : pg.musicFile, hint: pg.pathHint),
        if (r.kind != EntryKind.film) _text('$at.picture', r.picture, pg.picture, hint: pg.pictureHint),
        if (r.kind == EntryKind.announcement) _text('$at.announce', r.announce, pg.announcement, hint: pg.announcementHint),
        if (r.kind == EntryKind.prompt || r.textEn.text.isNotEmpty || r.textEl.text.isNotEmpty)
          FieldPair(_text('$at.text.en', r.textEn, pg.promptEn), _text('$at.text.el', r.textEl, pg.promptEl)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).strings;
    final pg = s.pg;
    final k = Skin.of(context);
    final t = _build0();
    return EditorFrame(
      title: _isNew ? pg.newTemplateTitle : pg.editTemplateTitle,
      subtitle: widget.venue == null ? widget.template?.name : pg.venueCopy(widget.venue!),
      onSave: _save,
      onCancel: () => Navigator.of(context).pop(),
      saveLabel: pg.saveTemplate,
      // (the entries' problems here too: some have no field of their own)
      problems: [for (final p in _problems) if (!p.startsWith('name') && !p.startsWith('id:') && !p.startsWith('length_min') && !p.startsWith('cues')) p],
      width: 980,
      children: [
        WindowSection(heading: pg.templateHeading, hint: pg.templateHint, children: [
          FieldPair(
            _text('name', _name, pg.templateName, onChanged: _nameChanged),
            TextField(
              key: const Key('preshow-id'),
              controller: _id,
              enabled: _isNew,
              decoration: InputDecoration(labelText: pg.templateId, errorText: _problemFor('id')),
              onChanged: (_) => setState(() {
                _idTouched = true;
                _problems = const [];
              }),
            ),
          ),
          _text('length_min', _length, pg.lengthMin, hint: pg.lengthMinHint),
          if (t != null) Text(pg.timing(t.lengthS, t.fixedS, t.elastic != null), key: const Key('preshow-timing'), style: k.text(k.t.bodySmall, t.fixedS > t.lengthS ? k.c.warning : k.c.textSecondary)),
        ]),
        WindowSection(heading: pg.entriesHeading, hint: pg.entriesHint, children: [
          for (var i = 0; i < _rows.length; i++) _entry(context, pg, i),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: const Key('preshow-add'),
              onPressed: () => setState(() => _rows.add(_Row(null))),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: Text(pg.addEntry),
            ),
          ),
        ]),
        WindowSection(heading: pg.cuesHeading, hint: pg.cuesHint, children: [
          _text('cues', _cues, pg.cues, lines: 4, hint: _oscCues.isEmpty ? '' : pg.oscKept(_oscCues.length)),
        ]),
        WindowSection(heading: pg.placeholdersHeading, children: [
          Text(preShowPlaceholders.map((p) => '{$p}').join('  '), style: k.text(k.t.bodySmall, k.c.textSecondary)),
          Text(pg.placeholdersHint, style: k.text(k.t.bodySmall, k.c.textSecondary)),
        ]),
      ],
    );
  }

  /// The template as typed for the timing line, without problems shown.
  PreShowTemplate? _build0() {
    try {
      return PreShowTemplate(
        id: 'x',
        name: 'x',
        lengthMin: int.tryParse(_length.text.trim()) ?? 0,
        entries: [
          for (final r in _rows)
            PreShowEntry(kind: r.kind, elastic: r.elastic, durationS: r.elastic ? null : int.tryParse(r.duration.text.trim())),
        ],
      );
    } catch (_) {
      return null;
    }
  }
}
