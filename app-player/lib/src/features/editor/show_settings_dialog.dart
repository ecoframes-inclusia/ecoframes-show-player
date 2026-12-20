// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// A new show file's settings (P3b): New show (Ctrl+N) and Save as (Ctrl+Shift+S) share this dialog.
/// Every field is checked with the loader's rules as the operator types. P6: the projector's network
/// control (PJLink: address, port, password, power on at arm). 0.20.0 (P11i): Show settings (Ctrl+E)
/// moved into the Settings window (features/settings/settings_window.dart), its groups.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart' show ButtonSize;
import '../../ui/chips.dart' show CapsText;
import '../../ui/toggle_row.dart';
import 'edit_commands.dart';
import 'editor_frame.dart';
import '../kit/kit_find.dart';
import 'sound_output.dart';

/// [mode]: PlayerAction.newShow or saveShowAs.
Future<void> showShowSettings(BuildContext context, PlayerAction mode, SettingsDraft draft) => showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ShowSettingsDialog(mode: mode, draft: draft),
    );

class ShowSettingsDialog extends StatefulWidget {
  const ShowSettingsDialog({super.key, required this.mode, required this.draft});

  final PlayerAction mode;
  final SettingsDraft draft;

  @override
  State<ShowSettingsDialog> createState() => _ShowSettingsDialogState();
}

class _ShowSettingsDialogState extends State<ShowSettingsDialog> {
  late final SettingsDraft d = widget.draft;
  late final _text = <String, TextEditingController>{
    for (final f in const [
      'title', 'projector.screen', 'kit.url', 'sync.presentation_ms', 'sync.projector_lag_ms', 'schedule.arm_min', //
      'schedule.date', 'projector.pjlink.host', 'projector.pjlink.port', 'projector.pjlink.password',
    ])
      f: TextEditingController(text: d[f] == null ? '' : '${d[f]}'),
  };
  List<String> _saveProblems = const [];
  bool _saving = false;

  /// 0.42.1: the laptop's outputs for the Sound list (rehearsals), asked once when the dialog opens.
  List<String> _laptopOutputs = const [];
  bool _askedOutputs = false;

  Future<void> _lookForOutputs(Future<List<String>> Function() ask) async {
    try {
      final found = await ask().timeout(const Duration(seconds: 5));
      if (mounted) setState(() => _laptopOutputs = found);
    } catch (_) {
      // the list keeps Inclusia's card, no sound and "any laptop output"
    }
  }

  @override
  void dispose() {
    for (final c in _text.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _set(String field, Object? v) => setState(() {
        d.set(field, v);
        _saveProblems = const [];
      });

  String? _problem(String field) {
    final p = d.problemFor(field);
    return p == null ? null : AppScope.of(context).strings.showProblem(p);
  }

  void _cancel() => Navigator.of(context).pop();

  Future<void> _pickPicture() async {
    final files = await AppScope.of(context).editor!.pickFiles(PickKind.picture);
    if (files.isNotEmpty) _set('holding_picture', files.first.replaceAll(r'\', '/'));
  }

  Future<void> _save() async {
    if (_saving || d.problems.isNotEmpty) return;
    final scope = AppScope.of(context);
    final ed = scope.editor!;
    setState(() {
      _saving = true;
      _saveProblems = const [];
    });
    try {
      switch (widget.mode) {
        case PlayerAction.newShow || PlayerAction.saveShowAs:
          final path = await ed.pickShowLocation(scope.strings.suggestedShowName('${d['title'] ?? ''}'));
          if (path == null) return;
          if (widget.mode == PlayerAction.newShow) {
            await ed.createShow(path, d.values);
          } else {
            await ed.saveShowAs(path, d.changes);
          }
        default:
          return;
      }
      if (mounted) Navigator.of(context).pop();
    } on EngineRefused catch (e) {
      if (mounted) setState(() => _saveProblems = [scope.strings.msg(e.msg)]);
    } on ShowFileException catch (e) {
      if (mounted) setState(() => _saveProblems = e.problems);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _field(String f, String label, String hint, Object? Function(String) parse,
      {double? width, bool autofocus = false, bool obscure = false}) {
    final t = TextField(
      key: Key('settings-$f'),
      controller: _text[f],
      autofocus: autofocus,
      obscureText: obscure,
      decoration: InputDecoration(labelText: label, helperText: hint, errorText: _problem(f)),
      onChanged: (v) => _set(f, parse(v)),
    );
    return width == null ? t : SizedBox(width: width, child: t);
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    return ListenableBuilder(
      listenable: scope.playback,
      builder: (context, _) {
        // (New show and Save as are refused while a film is loaded: nothing is locked here.)
        final ch = d['audio.channels'];
        final out = soundValue(d['audio.output'], d['audio.laptop_output']);
        final host = scope.settings;
        if (!_askedOutputs && host != null) {
          _askedOutputs = true;
          unawaited(_lookForOutputs(host.laptopOutputs));
        }
        return EditorFrame(
          title: s.settingsTitle(widget.mode),
          onSave: _save,
          onCancel: _cancel,
          saveLabel: s.settingsSave(widget.mode),
          canSave: d.problems.isEmpty,
          saving: _saving,
          problems: [for (final p in _saveProblems) s.showProblem(p)],
          width: 760,
          children: [
            _field('title', s.showTitle, '', (v) => v, autofocus: true),
            FieldPair(
              _field('projector.screen', s.projectorDisplay, s.projectorDisplayHint, numberField),
              CheckboxListTile(
                key: const Key('settings-fullscreen'),
                contentPadding: EdgeInsets.zero,
                value: d['projector.fullscreen'] != false,
                title: Text(s.fullscreen),
                onChanged: (v) => _set('projector.fullscreen', v ?? true),
              ),
            ),
            FieldPair(
              DropdownButtonFormField<String>(
                key: const Key('settings-output'),
                initialValue: out,
                isExpanded: true,
                icon: const DropArrow(),
                decoration: InputDecoration(labelText: s.soundOutput, errorText: _problem('audio.output')),
                items: soundItems(s, out, _laptopOutputs),
                onChanged: (v) {
                  if (v == null) return;
                  final (output, name) = soundChoice(v);
                  _set('audio.output', output);
                  _set('audio.laptop_output', name);
                },
              ),
              InputDecorator(
                decoration: InputDecoration(labelText: s.channels, errorText: _problem('audio.channels')),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: ToggleRow<int>(
                    key: const Key('settings-channels'),
                    size: ButtonSize.field,
                    segments: [for (final n in [4, 8, if (ch == 16) 16]) ToggleSegment(value: n, label: s.channelsLabel(n))],
                    selected: {ch == 16 ? 16 : (ch == 8 ? 8 : 4)},
                    onSelectionChanged: (v) => _set('audio.channels', v.first),
                  ),
                ),
              ),
            ),
            // 0.43.0 (P12l): the hall output for Automatic and the hall output only
            if (usesHallOutput(out))
              DropdownButtonFormField<String>(
                key: const Key('settings-hall-output'),
                initialValue: (d['audio.hall_output'] as String?) ?? '',
                isExpanded: true,
                icon: const DropArrow(),
                decoration: InputDecoration(labelText: s.hallOutput, errorText: _problem('audio.hall_output')),
                items: hallItems(s, d['audio.hall_output'] as String?, _laptopOutputs),
                onChanged: (v) => _set('audio.hall_output', v == null || v.isEmpty ? null : v),
              ),
            // 0.49.0 (P15, item 25): Inclusia found by itself (kit.url auto), or an address
            CheckboxListTile(
              key: const Key('settings-kit-auto'),
              contentPadding: EdgeInsets.zero,
              value: d['kit.url'] == 'auto',
              title: Text(s.us.kitAuto),
              onChanged: (v) {
                _text['kit.url']?.text = v == true ? 'auto' : '';
                _set('kit.url', v == true ? 'auto' : null);
              },
            ),
            if (d['kit.url'] != 'auto') _field('kit.url', s.kitAddress, s.kitAddressHint, textField),
            const KitFoundLine(),
            Padding(padding: const EdgeInsets.only(top: 6), child: CapsText(s.pjlinkHeading, header: true)),
            FieldPair(
              _field('projector.pjlink.host', s.pjlinkHost, s.pjlinkHostHint, textField),
              _field('projector.pjlink.port', s.pjlinkPort, s.pjlinkPortHint, numberField),
            ),
            FieldPair(
              _field('projector.pjlink.password', s.pjlinkPassword, s.pjlinkPasswordHint, (v) => v, obscure: true),
              CheckboxListTile(
                key: const Key('settings-pjlink-power'),
                contentPadding: EdgeInsets.zero,
                value: d['projector.pjlink.power_on_at_arm'] == true,
                title: Text(s.pjlinkPowerOnAtArm),
                subtitle: Text(s.pjlinkPowerOnAtArmHint, style: TextStyle(fontSize: Skin.of(context).t.label)),
                onChanged: d['projector.pjlink.host'] == null ? null : (v) => _set('projector.pjlink.power_on_at_arm', v ?? false),
              ),
            ),
            FieldPair(
              _field('sync.presentation_ms', s.presentationMs, s.presentationHint, (v) => numberField(v) ?? 0),
              _field('sync.projector_lag_ms', s.projectorLag, s.projectorLagHint, (v) => numberField(v) ?? 0),
            ),
            PathField(
              key: const Key('settings-holding'),
              label: s.holdingPicture,
              path: d['holding_picture'] as String?,
              empty: s.holdingNone,
              error: _problem('holding_picture'),
              buttons: [
                OutlinedButton(onPressed: _pickPicture, child: Text(s.choose)),
                TextButton(onPressed: d['holding_picture'] == null ? null : () => _set('holding_picture', null), child: Text(s.clear)),
              ],
            ),
            CheckboxListTile(
              key: const Key('settings-slide'),
              contentPadding: EdgeInsets.zero,
              value: d['holding_slide.on'] == true,
              title: Text(s.holdingSlide),
              subtitle: Text(s.holdingSlideHint, style: TextStyle(fontSize: Skin.of(context).t.label)),
              onChanged: (v) => _set('holding_slide.on', v ?? false),
            ),
            FieldPair(
              _field('schedule.arm_min', s.armMinutes, s.armMinutesHint, (v) => numberField(v) ?? 15),
              _field('schedule.date', s.showDay, s.showDayHint, textField),
            ),
          ],
        );
      },
    );
  }
}
