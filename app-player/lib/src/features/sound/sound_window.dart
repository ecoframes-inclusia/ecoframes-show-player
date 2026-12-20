// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Sound window of a venue (0.35.0, P12b; ADR-0027 point 6): the processor's address and model, the
/// reference, the ceiling, the rise per second, mute at intermission, the input per scene, the route's own
/// names (Companion's variable and buttons, Q-SYS's controls, the X32 strip), the technician's confirmation,
/// and the test: read the level, to the reference (a rise ramps; above the reference never from here), 3 dB
/// down, mute, unmute, "tested today". Opened from Settings > Halls; saved into the venue file. Refused
/// while a film is loaded.
library;

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/grouped_window.dart' show WindowSection;
import '../../ui/toggle_row.dart';
import '../editor/editor_frame.dart' show EditorFrame, FieldPair;
import '../safety/confirm.dart' show askYesNo;

/// Opens the Sound window for [venue]; true when it was saved. [driverFor] gives the test its driver
/// (the tests' simulators); null = the route's own.
Future<bool> showSoundWindow(BuildContext context, {required VenueLibrary library, required Venue venue}) async =>
    await showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => SoundWindow(library: library, venue: venue)) ?? false;

class SoundWindow extends StatefulWidget {
  const SoundWindow({super.key, required this.library, required this.venue});

  final VenueLibrary library;
  final Venue venue;

  @override
  State<SoundWindow> createState() => _SoundWindowState();
}

class _SoundWindowState extends State<SoundWindow> {
  late final Map<String, Object?> _orig = Map.of((widget.venue.json['sound'] as Map<String, Object?>?) ?? const {});
  final _t = <String, TextEditingController>{};
  late bool _cp850;
  late bool _intermissionMute;
  String? _confirmed;
  String? _tested;
  List<String> _problems = const [];
  String? _note;
  SoundEngine? _test;
  bool _busy = false;

  SoundVia get _via => SoundVia.fromJson(_orig['via']) ?? SoundVia.none;

  @override
  void initState() {
    super.initState();
    final c = SoundConfig.parse(_orig, []);
    String n(double? v) => v == null ? '' : (v == v.roundToDouble() ? v.toStringAsFixed(1) : '$v');
    _t['host'] = TextEditingController(text: c.host ?? '');
    _t['port'] = TextEditingController(text: c.port == null ? '' : '${c.port}');
    _t['reference'] = TextEditingController(text: n(c.reference));
    _t['ceiling'] = TextEditingController(text: n(c.ceiling));
    _t['ramp_per_s'] = TextEditingController(text: c.rampPerS == null ? '' : '${c.rampPerS}');
    for (final s in LightsScene.values) {
      _t['input.${s.json}'] = TextEditingController(text: c.inputs[s] ?? '');
    }
    _t['companion_variable'] = TextEditingController(text: c.companionFaderVariable);
    _t['companion_buttons'] = TextEditingController(text: [for (final e in c.companionButtons.entries) '${e.key} ${e.value}'].join('\n'));
    _t['qsys_controls'] = TextEditingController(text: [for (final e in c.qsysControls.entries) '${e.key} ${e.value}'].join('\n'));
    _t['x32_path'] = TextEditingController(text: c.x32Path);
    _t['set'] = TextEditingController();
    _cp850 = c.model == 'cp850';
    _intermissionMute = c.intermissionMute;
    _confirmed = c.confirmed;
    _tested = widget.venue.measured['sound'];
  }

  @override
  void dispose() {
    for (final c in _t.values) {
      c.dispose();
    }
    _test?.close();
    super.dispose();
  }

  static String _today() => AthensTime(DateTime.now().toUtc()).date.toString();

  Map<String, Object?> _block() {
    String t(String k) => _t[k]!.text.trim();
    Map<String, String> pairs(String k) => {
          for (final l in t(k).split('\n'))
            if (l.trim().contains(' ')) l.trim().split(RegExp(r'\s+')).first: l.trim().split(RegExp(r'\s+')).skip(1).join(' '),
        };
    final out = <String, Object?>{..._orig};
    void put(String k, Object? v) => v == null || (v is String && v.isEmpty) || (v is Map && v.isEmpty) ? out.remove(k) : out[k] = v;
    put('host', t('host'));
    put('port', int.tryParse(t('port')) ?? (t('port').isEmpty ? null : t('port')));
    put('reference', num.tryParse(t('reference').replaceAll(',', '.')) ?? (t('reference').isEmpty ? null : t('reference')));
    put('ceiling', num.tryParse(t('ceiling').replaceAll(',', '.')) ?? (t('ceiling').isEmpty ? null : t('ceiling')));
    put('ramp_per_s', num.tryParse(t('ramp_per_s').replaceAll(',', '.')) ?? (t('ramp_per_s').isEmpty ? null : t('ramp_per_s')));
    if (_via == SoundVia.dolbyCp) out['model'] = _cp850 ? 'cp850' : 'cp750';
    out['intermission_mute'] = _intermissionMute;
    put('inputs', {for (final s in LightsScene.values) if (t('input.${s.json}').isNotEmpty) s.json: t('input.${s.json}')});
    if (_via == SoundVia.companion) {
      put('companion_variable', t('companion_variable'));
      put('companion_buttons', pairs('companion_buttons'));
    }
    if (_via == SoundVia.qsys) put('qsys_controls', pairs('qsys_controls'));
    if (_via == SoundVia.x32) put('x32_path', t('x32_path'));
    put('confirmed', _confirmed);
    return out;
  }

  SoundConfig? _config() {
    final p = <String>[];
    final c = SoundConfig.parse(_block(), p);
    setState(() => _problems = p);
    return p.isEmpty ? c : null;
  }

  Future<void> _run(Future<SoundResult?> Function(SoundEngine e) f) async {
    final scope = AppScope.of(context);
    if (scope.playback.state.locked) {
      setState(() => _note = scope.strings.outputsLocked);
      return;
    }
    final c = _config();
    if (c == null) return;
    final so = scope.strings.so;
    setState(() => _busy = true);
    try {
      if (_test == null || _test!.config.json.toString() != c.json.toString()) {
        await _test?.close();
        final d = soundDriverFor(c);
        if (d == null) {
          setState(() => _note = so.noRoute);
          return;
        }
        _test = SoundEngine(config: c, driver: d);
      }
      final r = await f(_test!);
      if (!mounted) return;
      final s = scope.strings;
      setState(() => _note = r?.failed != null
          ? so.failed(_via.json, s.msg(r!.failed!))
          : (r?.mismatch != null
              ? so.mismatch(s.msg(r!.mismatch!))
              : (r?.refused != null ? s.msg(r!.refused!) : so.levelNow(_test!.level, c.units, _test!.muted))));
    } catch (e) {
      if (mounted) setState(() => _note = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The operator's level: a rise above the reference asks first; the ceiling still holds.
  Future<void> _setLevel() async {
    final v = double.tryParse(_t['set']!.text.trim().replaceAll(',', '.'));
    if (v == null) return;
    final so = AppScope.of(context).strings.so;
    final s = AppScope.of(context).strings;
    SoundResult? first;
    await _run((e) async => first = await e.setLevel(v));
    if (first?.needsConfirm != true || !mounted) return;
    final ok = await askYesNo(context, title: so.confirmRiseTitle(v.toStringAsFixed(1)), body: so.confirmRiseBody, yes: so.raise, no: s.cancel);
    if (ok && mounted) await _run((e) => e.setLevel(v, confirmed: true));
  }

  void _save() {
    final c = _config();
    if (c == null) return;
    try {
      final v = widget.venue.copyWith({'sound': _block(), 'measured.sound': _tested});
      widget.library.save(v);
      Navigator.of(context).pop(true);
    } on VenueFileException catch (e) {
      setState(() => _problems = e.problems);
    }
  }

  Widget _field(String k, String label, {String hint = '', int lines = 1, double? width}) {
    final key = k.startsWith('input.') ? 'inputs.${k.substring(6)}' : k;
    final f = TextField(
      key: Key('sound-$k'),
      controller: _t[k],
      maxLines: lines,
      minLines: 1,
      decoration: InputDecoration(
          labelText: label,
          helperText: hint.isEmpty ? null : hint,
          helperMaxLines: 3,
          errorText: _problems.where((p) => p.startsWith('sound.$key')).firstOrNull,
          errorMaxLines: 3),
      onChanged: (_) => setState(() => _problems = const []),
    );
    return width == null ? f : SizedBox(width: width, child: f);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).strings;
    final so = s.so;
    final li = s.li;
    final k = Skin.of(context);
    final via = _via;
    final c = SoundConfig.parse(_block(), []);
    final units = c.units;
    return EditorFrame(
      title: so.title(widget.venue.name),
      subtitle: so.viaName(via),
      onSave: _save,
      onCancel: () => Navigator.of(context).pop(false),
      saveLabel: so.save,
      problems: [for (final p in _problems) p, ?_note],
      width: 940,
      children: [
        WindowSection(heading: so.routeHeading, hint: so.routeHint(so.viaName(via)), children: [
          if (via == SoundVia.none) Text(so.noRoute, key: const Key('sound-no-route')),
          if (via != SoundVia.none) ...[
            FieldPair(_field('host', so.host), _field('port', so.port)),
            if (via == SoundVia.dolbyCp)
              Align(
                alignment: Alignment.centerLeft,
                child: ToggleRow<bool>(
                  key: const Key('sound-model'),
                  segments: [ToggleSegment(value: false, label: so.modelCp750), ToggleSegment(value: true, label: so.modelCp850)],
                  selected: {_cp850},
                  onSelectionChanged: (x) => setState(() => _cp850 = x.first),
                ),
              ),
            if (via == SoundVia.companion) ...[
              _field('companion_variable', so.companionVariable),
              _field('companion_buttons', so.companionButtons, hint: so.companionButtonsHint, lines: 3),
            ],
            if (via == SoundVia.qsys) _field('qsys_controls', so.qsysControls, hint: so.qsysHint, lines: 3),
            if (via == SoundVia.x32) _field('x32_path', so.x32Path),
          ],
        ]),
        if (via != SoundVia.none) ...[
          WindowSection(heading: so.reference, children: [
            FieldPair(_field('reference', '${so.reference} ($units)', hint: so.referenceHint(units)), _field('ceiling', '${so.ceiling} ($units)', hint: so.ceilingHint)),
            _field('ramp_per_s', so.ramp, hint: so.rampHint(units), width: 300),
            CheckboxListTile(
                key: const Key('sound-intermission-mute'),
                contentPadding: EdgeInsets.zero,
                value: _intermissionMute,
                title: Text(so.intermissionMute),
                onChanged: (v) => setState(() => _intermissionMute = v ?? true)),
          ]),
          WindowSection(heading: so.inputsHeading, hint: so.inputsHint, children: [
            Wrap(spacing: k.s.m, runSpacing: k.s.s, children: [
              for (final sc in LightsScene.values) _field('input.${sc.json}', li.sceneName(sc), width: 200),
            ]),
          ]),
          WindowSection(heading: so.confirmHeading, children: [
            CheckboxListTile(
              key: const Key('sound-confirm'),
              contentPadding: EdgeInsets.zero,
              value: _confirmed != null,
              title: Text(so.confirm),
              subtitle: _confirmed == null ? null : Text(so.confirmedOn(_confirmed!)),
              onChanged: (v) => setState(() => _confirmed = v == true ? _today() : null),
            ),
          ]),
          WindowSection(heading: so.testHeading, hint: so.testHint, children: [
            if (via == SoundVia.companion) Text(so.noReadBack, style: k.text(k.t.bodySmall, k.c.warning)),
            Wrap(spacing: k.s.s, runSpacing: k.s.s, children: [
              OutlinedButton(key: const Key('sound-read'), onPressed: _busy ? null : () => _run((e) async => SoundResult(level: await e.read())), child: Text(so.read)),
              FilledButton(
                key: const Key('sound-to-reference'),
                onPressed: _busy || c.reference == null ? null : () => _run((e) => e.setLevel(c.reference!, manual: false)),
                child: Text(so.toReference),
              ),
              OutlinedButton(
                key: const Key('sound-down'),
                onPressed: _busy || _test?.level == null ? null : () => _run((e) => e.setLevel(e.level! - (c.faderUnits ? 1 : 3))),
                child: Text(so.down3),
              ),
              SizedBox(width: 140, child: _field('set', so.setLevel)),
              OutlinedButton(key: const Key('sound-set-go'), onPressed: _busy ? null : _setLevel, child: Text(so.set)),
              OutlinedButton(key: const Key('sound-mute'), onPressed: _busy ? null : () => _run((e) => e.mute(true)), child: Text(so.muteIt)),
              OutlinedButton(key: const Key('sound-unmute'), onPressed: _busy ? null : () => _run((e) => e.mute(false)), child: Text(so.unmuteIt)),
            ]),
            Text(so.levelNow(_test?.level, units, _test?.muted ?? false), key: const Key('sound-level-now'), style: k.text(k.t.bodySmall, k.c.textSecondary)),
            Row(children: [
              Expanded(child: Text(_tested == null ? so.notTested : so.testedOn(_tested!), key: const Key('sound-tested'))),
              OutlinedButton(key: const Key('sound-mark-tested'), onPressed: () => setState(() => _tested = _today()), child: Text(so.markTested)),
            ]),
          ]),
        ],
      ],
    );
  }
}
