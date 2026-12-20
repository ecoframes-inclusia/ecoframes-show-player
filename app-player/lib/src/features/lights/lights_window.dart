// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Lights window of a venue (0.34.0, P12a; ADR-0027 point 5): the route's settings (as the venue editor
/// chose the route), each scene's level and fade (never under the hall's minimum), the venue technician's
/// confirmations (only house lighting; what the node does when the cable is pulled), and the test: each
/// scene sent as the show sends it, a test fade, the level now, "It works: tested today" (the pre-show check
/// shows the date). Opened from Settings > Halls; saved into the venue file (secrets into the laptop's
/// protected settings). Tests are refused while a film is loaded.
library;

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/grouped_window.dart' show WindowSection;
import '../editor/editor_frame.dart' show DropArrow, EditorFrame, FieldPair;

/// Opens the Lights window for [venue]; true when it was saved.
Future<bool> showLightsWindow(BuildContext context, {required VenueLibrary library, required Venue venue}) async =>
    await showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => LightsWindow(library: library, venue: venue)) ?? false;

class LightsWindow extends StatefulWidget {
  const LightsWindow({super.key, required this.library, required this.venue});

  final VenueLibrary library;
  final Venue venue;

  @override
  State<LightsWindow> createState() => _LightsWindowState();
}

class _LightsWindowState extends State<LightsWindow> {
  late final Map<String, Object?> _orig = Map.of((widget.venue.json['lights'] as Map<String, Object?>?) ?? const {});
  final _t = <String, TextEditingController>{};
  final _sceneLevel = <LightsScene, TextEditingController>{};
  final _sceneFade = <LightsScene, TextEditingController>{};
  late OscDesk _desk;
  late bool _auto;
  late bool _gen1;
  late String? _house;
  late String? _cable;
  late String? _tested;
  final _secret = TextEditingController();
  List<String> _problems = const [];
  String? _note;
  LightsEngine? _test;
  bool _busy = false;

  LightsVia get _via => LightsVia.fromJson(_orig['via']) ?? LightsVia.none;
  String get _secretKey => _via == LightsVia.hue ? LightsConfig.hueKeyKey : LightsConfig.tokenKey;

  TextEditingController _c(String k, String v) => _t[k] ??= TextEditingController(text: v);

  @override
  void initState() {
    super.initState();
    final c = LightsConfig.parse(_orig, []);
    _c('channels', [for (final x in c.channels) [x.address, if (x.bits != 8 || x.curve != DmxCurve.linear) x.bits, if (x.curve != DmxCurve.linear) x.curve.json].join(' ')].join('\n'));
    _c('universe', '${c.universe}');
    _c('priority', '${c.priority}');
    _c('host', c.host ?? '');
    _c('port', c.port == null ? '' : '${c.port}');
    _c('serial', c.serial ?? '');
    _c('rehearsal_host', c.rehearsalHost);
    _c('fade_min_s', c.fadeMinS.toStringAsFixed(0));
    _c('cable_behaviour', c.cableBehaviour);
    final osc = (_orig['osc'] as Map?) ?? const {};
    _c('osc.address', '${osc['address'] ?? ''}');
    _c('osc.port', '${osc['port'] ?? 8000}');
    _desk = c.oscDesk;
    final oscScenes = (osc['scenes'] as Map?) ?? const {};
    for (final s in LightsScene.values) {
      _c('osc.${s.json}', oscScenes[s.json] is int ? '${oscScenes[s.json]}' : '');
      final set = c.scene(s);
      _sceneLevel[s] = TextEditingController(text: '${set.level}');
      _sceneFade[s] = TextEditingController(text: set.fadeS.toStringAsFixed(set.fadeS == set.fadeS.roundToDouble() ? 0 : 1));
    }
    _c('shelly', [for (final d in c.shellyDevices) '${d.host} ${d.id}'].join('\n'));
    _gen1 = c.shellyGen == 1;
    _c('ha.url', c.haUrl ?? '');
    _c('ha.entities', c.haEntities.join('\n'));
    _c('hue.bridge', c.hueBridge ?? '');
    _c('hue.lights', c.hueLights.join('\n'));
    _auto = c.auto;
    _house = c.houseConfirmed;
    _cable = c.cableConfirmed;
    _tested = widget.venue.measured['lights'];
  }

  @override
  void dispose() {
    for (final c in [..._t.values, ..._sceneLevel.values, ..._sceneFade.values, _secret]) {
      c.dispose();
    }
    _test?.close();
    super.dispose();
  }

  static String _today() => AthensTime(DateTime.now().toUtc()).date.toString();

  /// The lights block as typed.
  Map<String, Object?> _block() {
    String t(String k) => _t[k]!.text.trim();
    int? i(String k) => int.tryParse(t(k));
    List<String> lines(String k) => [for (final l in t(k).split('\n')) if (l.trim().isNotEmpty) l.trim()];
    final out = <String, Object?>{..._orig};
    void put(String k, Object? v) => v == null || (v is String && v.isEmpty) || (v is List && v.isEmpty) ? out.remove(k) : out[k] = v;
    put('fade_min_s', num.tryParse(t('fade_min_s')) ?? t('fade_min_s'));
    out['auto'] = _auto;
    out['scenes'] = {
      for (final s in LightsScene.values)
        s.json: {
          'level': int.tryParse(_sceneLevel[s]!.text.trim()) ?? _sceneLevel[s]!.text.trim(),
          'fade_s': num.tryParse(_sceneFade[s]!.text.trim()) ?? _sceneFade[s]!.text.trim(),
        },
    };
    switch (_via) {
      case LightsVia.sacn || LightsVia.artnet || LightsVia.usbDmx:
        put('channels', [
          for (final l in lines('channels'))
            () {
              final p = l.split(RegExp(r'[\s,;]+'));
              final a = int.tryParse(p[0]);
              return {
                'address': a ?? p[0],
                if (p.length > 1 && int.tryParse(p[1]) != null) 'bits': int.parse(p[1]),
                if (p.any((x) => x == 'square')) 'curve': 'square',
              };
            }(),
        ]);
        put('universe', i('universe') ?? t('universe'));
        put('priority', i('priority') ?? t('priority'));
        put('host', t('host'));
        put('port', i('port'));
        put('serial', t('serial'));
        put('rehearsal_host', t('rehearsal_host'));
      case LightsVia.oscDesk:
        out['osc'] = {
          'address': t('osc.address'),
          'port': i('osc.port') ?? t('osc.port'),
          'desk': _desk.json,
          'scenes': {for (final s in LightsScene.values) if (i('osc.${s.json}') != null) s.json: i('osc.${s.json}')},
        };
        put('rehearsal_host', t('rehearsal_host'));
      case LightsVia.shelly:
        out['shelly'] = {
          'gen': _gen1 ? 1 : 2,
          'devices': [
            for (final l in lines('shelly'))
              {'host': l.split(RegExp(r'\s+')).first, 'id': int.tryParse(l.split(RegExp(r'\s+')).skip(1).firstOrNull ?? '0') ?? 0},
          ],
        };
      case LightsVia.homeAssistant:
        out['home_assistant'] = {'url': t('ha.url'), 'entities': lines('ha.entities')};
      case LightsVia.hue:
        out['hue'] = {'bridge': t('hue.bridge'), 'lights': lines('hue.lights')};
      default:
        break;
    }
    put('house_confirmed', _house);
    put('cable_confirmed', _cable);
    put('cable_behaviour', t('cable_behaviour'));
    return out;
  }

  LightsConfig? _config() {
    final p = <String>[];
    final c = LightsConfig.parse(_block(), p);
    setState(() => _problems = p);
    return p.isEmpty ? c : null;
  }

  String? _secretNow() => _secret.text.isNotEmpty ? _secret.text : widget.library.secret(widget.venue.id, _secretKey);

  Future<void> _testScene(LightsScene? s) async {
    final scope = AppScope.of(context);
    if (scope.playback.state.locked) {
      setState(() => _note = scope.strings.outputsLocked);
      return;
    }
    final c = _config();
    if (c == null) return;
    setState(() => _busy = true);
    try {
      if (_test == null || _test!.config.json.toString() != c.json.toString()) {
        await _test?.close();
        _test = LightsEngine(config: c, output: lightsOutputFor(c, secret: _secretNow()));
      }
      final r = s == null ? await _test!.lightsUp() : await _test!.cue(s);
      if (_test!.held) _test!.release();
      if (!mounted) return;
      final li = scope.strings.li;
      setState(() => _note = r.failed != null
          ? li.failed(s == null ? li.lightsUp : li.sceneName(s), r.level, scope.strings.msg(r.failed!))
          : (r.byHand ? li.byHand(s == null ? li.lightsUp : li.sceneName(s), r.level) : li.levelNow(_test!.level, s == null ? null : li.sceneName(s))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _testFade() async {
    for (final s in [LightsScene.end, LightsScene.film, LightsScene.end]) {
      await _testScene(s);
      if (!mounted || _problems.isNotEmpty) return;
    }
  }

  Future<void> _pair() async {
    final li = AppScope.of(context).strings.li;
    final bridge = _t['hue.bridge']!.text.trim();
    try {
      final key = await huePair(bridge);
      widget.library.secrets.set(widget.venue.id, LightsConfig.hueKeyKey, key);
      if (mounted) setState(() => _note = li.huePaired);
    } on LightsFailed catch (e) {
      if (mounted) setState(() => _note = li.hueNotPaired(AppScope.of(context).strings.msg(e.msg)));
    }
  }

  void _save() {
    final c = _config();
    if (c == null) return;
    try {
      final v = widget.venue.copyWith({'lights': _block(), 'measured.lights': _tested});
      widget.library.save(v);
      if (_secret.text.isNotEmpty) widget.library.secrets.set(widget.venue.id, _secretKey, _secret.text);
      Navigator.of(context).pop(true);
    } on VenueFileException catch (e) {
      setState(() => _problems = e.problems);
    }
  }

  Widget _field(String k, String label, {String hint = '', int lines = 1, double? width}) {
    final f = TextField(
      key: Key('lights-$k'),
      controller: _t[k],
      maxLines: lines,
      minLines: 1,
      decoration: InputDecoration(
          labelText: label,
          helperText: hint.isEmpty ? null : hint,
          helperMaxLines: 3,
          errorText: _problems.where((p) => p.startsWith('lights.$k')).firstOrNull,
          errorMaxLines: 3),
      onChanged: (_) => setState(() => _problems = const []),
    );
    return width == null ? f : SizedBox(width: width, child: f);
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final li = s.li;
    final k = Skin.of(context);
    final via = _via;
    final routeOk = via != LightsVia.none && via != LightsVia.prompt && via != LightsVia.kit;
    return EditorFrame(
      title: li.title(widget.venue.name),
      subtitle: via.json,
      onSave: _save,
      onCancel: () => Navigator.of(context).pop(false),
      saveLabel: li.save,
      problems: [for (final p in _problems) p, ?_note],
      width: 980,
      children: [
        WindowSection(heading: li.routeHeading, hint: li.routeHint(via.json), children: [
          if (via == LightsVia.none) Text(li.noRoute, key: const Key('lights-no-route')),
          if (via == LightsVia.prompt) Text(li.promptRoute),
          if (via == LightsVia.kit) Text(li.kitNotYet, style: k.text(k.t.body, k.c.warning)),
          if (via == LightsVia.sacn || via == LightsVia.artnet || via == LightsVia.usbDmx) ...[
            _field('channels', li.channels, hint: li.channelsHint, lines: 4),
            if (via == LightsVia.usbDmx)
              _field('serial', li.serial)
            else
              FieldPair(_field('universe', li.universe), via == LightsVia.sacn ? _field('priority', li.priority, hint: li.priorityHint) : const SizedBox()),
            if (via != LightsVia.usbDmx) FieldPair(_field('host', li.host), _field('rehearsal_host', li.rehearsalHost, hint: li.rehearsalHint)),
          ],
          if (via == LightsVia.oscDesk) ...[
            FieldPair(_field('osc.address', li.oscAddress), _field('osc.port', li.oscPort)),
            DropdownButtonFormField<OscDesk>(
              key: const Key('lights-desk'),
              initialValue: _desk,
              icon: const DropArrow(),
              decoration: InputDecoration(labelText: li.desk),
              items: [for (final d in OscDesk.values) DropdownMenuItem(value: d, child: Text(li.deskName(d)))],
              onChanged: (d) => setState(() => _desk = d ?? _desk),
            ),
            Wrap(spacing: k.s.m, runSpacing: k.s.s, children: [
              for (final sc in LightsScene.values) _field('osc.${sc.json}', '${li.deskCue}: ${li.sceneName(sc)}', width: 180),
            ]),
            _field('rehearsal_host', li.rehearsalHost, hint: li.rehearsalHint),
          ],
          if (via == LightsVia.shelly) ...[
            _field('shelly', li.shellyDevices, hint: li.shellyHint, lines: 3),
            CheckboxListTile(
                key: const Key('lights-shelly-gen1'),
                contentPadding: EdgeInsets.zero,
                value: _gen1,
                title: Text(li.shellyGen1),
                onChanged: (v) => setState(() => _gen1 = v ?? false)),
          ],
          if (via == LightsVia.homeAssistant) ...[
            FieldPair(_field('ha.url', li.haUrl), _field('ha.entities', li.haEntities, hint: li.haEntitiesHint, lines: 3)),
            TextField(
              key: const Key('lights-secret'),
              controller: _secret,
              obscureText: true,
              decoration: InputDecoration(labelText: li.haToken, helperText: li.tokenHint),
            ),
          ],
          if (via == LightsVia.hue) ...[
            FieldPair(_field('hue.bridge', li.hueBridge), _field('hue.lights', li.hueLights, hint: li.hueLightsHint, lines: 3)),
            Row(children: [
              OutlinedButton(key: const Key('lights-hue-pair'), onPressed: _pair, child: Text(li.huePair)),
              SizedBox(width: k.s.m),
              if (widget.library.secrets.has(widget.venue.id, LightsConfig.hueKeyKey)) Text(li.hueKeyKept, style: k.text(k.t.bodySmall, k.c.textSecondary)),
            ]),
          ],
        ]),
        if (via != LightsVia.none)
          WindowSection(heading: li.scenesHeading, hint: li.scenesHint(double.tryParse(_t['fade_min_s']!.text) ?? 3), children: [
            _field('fade_min_s', li.fadeMin, width: 220),
            Table(
              key: const Key('lights-scenes'),
              columnWidths: const {0: FlexColumnWidth(2), 1: FlexColumnWidth(1), 2: FlexColumnWidth(1)},
              children: [
                for (final sc in LightsScene.values)
                  TableRow(children: [
                    Padding(padding: EdgeInsets.only(top: k.s.m), child: Text(li.sceneName(sc), style: k.text(k.t.body, k.c.textPrimary))),
                    Padding(
                      padding: EdgeInsets.only(right: k.s.m, bottom: k.s.xs),
                      child: TextField(
                        key: Key('lights-level-${sc.json}'),
                        controller: _sceneLevel[sc],
                        decoration: InputDecoration(labelText: li.level, errorText: _problems.where((p) => p.startsWith('lights.scenes.${sc.json}.level')).firstOrNull),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.only(bottom: k.s.xs),
                      child: TextField(
                        key: Key('lights-fade-${sc.json}'),
                        controller: _sceneFade[sc],
                        decoration: InputDecoration(labelText: li.fade, errorText: _problems.where((p) => p.startsWith('lights.scenes.${sc.json}.fade_s')).firstOrNull),
                      ),
                    ),
                  ]),
              ],
            ),
            CheckboxListTile(
                key: const Key('lights-auto'), contentPadding: EdgeInsets.zero, value: _auto, title: Text(li.autoScenes), onChanged: (v) => setState(() => _auto = v ?? true)),
          ]),
        if (routeOk)
          WindowSection(heading: li.safetyHeading, children: [
            CheckboxListTile(
              key: const Key('lights-house'),
              contentPadding: EdgeInsets.zero,
              value: _house != null,
              title: Text(li.houseConfirm),
              subtitle: _house == null ? null : Text(li.confirmedOn(_house!)),
              onChanged: (v) => setState(() => _house = v == true ? _today() : null),
            ),
            CheckboxListTile(
              key: const Key('lights-cable'),
              contentPadding: EdgeInsets.zero,
              value: _cable != null,
              title: Text(li.cableConfirm),
              subtitle: _cable == null ? null : Text(li.confirmedOn(_cable!)),
              onChanged: (v) => setState(() => _cable = v == true ? _today() : null),
            ),
            _field('cable_behaviour', li.cableBehaviour),
          ]),
        if (routeOk)
          WindowSection(heading: li.testHeading, hint: li.testHint, children: [
            Wrap(spacing: k.s.s, runSpacing: k.s.s, children: [
              for (final sc in LightsScene.values)
                OutlinedButton(key: Key('lights-test-${sc.json}'), onPressed: _busy ? null : () => _testScene(sc), child: Text(li.sceneName(sc))),
              FilledButton(key: const Key('lights-test-up'), onPressed: _busy ? null : () => _testScene(null), child: Text(li.lightsUp)),
              OutlinedButton(key: const Key('lights-test-fade'), onPressed: _busy ? null : _testFade, child: Text(li.testFade)),
            ]),
            LinearProgressIndicator(key: const Key('lights-level-bar'), value: (_test?.level ?? 0) / 100, minHeight: 10),
            Text(li.levelNow(_test?.level, _test?.scene == null ? null : li.sceneName(_test!.scene!)),
                key: const Key('lights-level-now'), style: k.text(k.t.bodySmall, k.c.textSecondary)),
            Row(children: [
              Expanded(child: Text(_tested == null ? li.notTested : li.testedOn(_tested!), key: const Key('lights-tested'))),
              OutlinedButton(key: const Key('lights-mark-tested'), onPressed: () => setState(() => _tested = _today()), child: Text(li.markTested)),
            ]),
          ]),
      ],
    );
  }
}
