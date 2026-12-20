// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The editor of an intermission item (P11c, E or F2 on its row): its title (the playlist's and the
/// kit's), its length, how it ends, its house music. Save writes only what changed.
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../ui/chips.dart';
import '../editor/editor_frame.dart';
import 'intermission_fields.dart';

class IntermissionEditor extends StatefulWidget {
  const IntermissionEditor({super.key, required this.id});

  final String id;

  @override
  State<IntermissionEditor> createState() => _IntermissionEditorState();
}

class _IntermissionEditorState extends State<IntermissionEditor> {
  ShowItem? _item;
  IntermissionValues? _values;
  final _title = TextEditingController();
  List<String> _problems = const [];
  bool _saving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_item != null) return;
    final show = AppScope.of(context).playback.state.show;
    final item = show.items.where((it) => it.id == widget.id).firstOrNull;
    if (item == null) return;
    _item = item;
    final c = item.intermission ?? const IntermissionConfig();
    _values = IntermissionValues.of(c.music == null ? c : c.copyWith(music: show.resolve(c.music!)),
        picture: c.picture == null ? null : show.resolve(c.picture!));
    _title.text = item.title;
  }

  @override
  void dispose() {
    _title.dispose();
    _values?.dispose();
    super.dispose();
  }

  void _cancel() => Navigator.of(context).pop();

  Future<void> _save() async {
    final v = _values!;
    if (_saving || !v.valid) return;
    final scope = AppScope.of(context);
    final item = _item!;
    final now = v.config(baseDir: scope.playback.state.show.baseDir, extra: item.intermission?.extra ?? const {}).toJson();
    final was = (item.intermission ?? const IntermissionConfig()).toJson();
    final changes = <String, Object?>{
      if (_title.text.trim() != item.title) 'title': _title.text.trim(),
      if (jsonEncode(now) != jsonEncode(was)) 'intermission': now,
    };
    if (changes.isEmpty) return _cancel();
    setState(() {
      _saving = true;
      _problems = const [];
    });
    try {
      await scope.editor!.apply(EditItem(widget.id, changes));
      scope.playback.message = scope.strings.saved;
      if (mounted) Navigator.of(context).pop();
    } on EngineRefused catch (e) {
      if (mounted) setState(() => _problems = [scope.strings.msg(e.msg)]);
    } on ShowFileException catch (e) {
      if (mounted) setState(() => _problems = [for (final p in e.problems) scope.strings.showProblem(p)]);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).strings;
    final v = _values;
    if (v == null) {
      return EditorFrame(title: s.nothingSelected, onSave: _cancel, onCancel: _cancel, saveLabel: s.close, children: const []);
    }
    return EditorFrame(
      title: s.intermissionEditorTitle,
      subtitle: s.itemId(widget.id),
      onSave: _save,
      onCancel: _cancel,
      saveLabel: s.save,
      canSave: v.valid,
      saving: _saving,
      problems: _problems,
      width: 760,
      children: [
        // 0.17.0: one section, named as the Edit panel's one tab for an intermission.
        SectionLabel(s.caps(s.editTabName('intermission'))),
        TextField(
          key: const Key('intermission-title'),
          controller: _title,
          autofocus: true,
          decoration: InputDecoration(labelText: s.title, helperText: s.intermissionTitleHint),
          onChanged: (_) => setState(() {}),
        ),
        IntermissionFields(values: v, onChanged: () => setState(() {})),
        Text(s.intermissionEditorNote),
      ],
    );
  }
}
