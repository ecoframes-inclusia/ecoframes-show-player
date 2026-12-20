// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Settings > Inclusia > Spoken subtitles (0.56.0): the voice (none, Supertonic on this laptop, Google, Azure), its key
/// (masked, this laptop only), the quality, the reading delay (0.56.1: Auto or a fixed value), the monthly allowance and
/// what was sent, the voice table with a listening sample per voice, the privacy note, the films' state and Prepare now.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../l10n/spoken_strings.dart';
import 'spoken_controller.dart';

Future<void> showSpokenSettings(BuildContext context, SpokenController c, SpokenText s, {required bool filmLoaded}) => showDialog<void>(
      context: context,
      builder: (_) => SpokenSettingsDialog(controller: c, s: s, filmLoaded: filmLoaded),
    );

class SpokenSettingsDialog extends StatefulWidget {
  const SpokenSettingsDialog({super.key, required this.controller, required this.s, required this.filmLoaded});

  final SpokenController controller;
  final SpokenText s;
  final bool filmLoaded;

  @override
  State<SpokenSettingsDialog> createState() => _SpokenSettingsDialogState();
}

class _SpokenSettingsDialogState extends State<SpokenSettingsDialog> {
  late SpokenSettings _d;
  late final TextEditingController _gKey, _gKeyFile, _aKey, _aRegion, _allow;
  String? _sampleNote;

  SpokenController get c => widget.controller;
  SpokenText get s => widget.s;

  @override
  void initState() {
    super.initState();
    _copy(c.settings);
    _gKey = TextEditingController(text: _d.googleKey);
    _gKeyFile = TextEditingController(text: _d.googleKeyFile);
    _aKey = TextEditingController(text: _d.azureKey);
    _aRegion = TextEditingController(text: _d.azureRegion);
    _allow = TextEditingController(text: _d.provider.isEmpty || _d.provider == 'supertonic' ? '' : '${_d.allowanceOf(_d.provider)}');
    c.addListener(_changed);
  }

  void _copy(SpokenSettings from) {
    _d = SpokenSettings(
      on: from.on,
      provider: from.provider,
      lang: from.lang,
      lang2: from.lang2,
      steps: from.steps,
      threads: from.threads,
      googleKey: from.googleKey,
      googleKeyFile: from.googleKeyFile,
      azureKey: from.azureKey,
      azureRegion: from.azureRegion,
      delayS: from.delayS,
      level: from.level,
      speed: from.speed,
      underOn: from.underOn,
      underLevel: from.underLevel,
      allowance: {...from.allowance},
      tables: {for (final e in from.tables.entries) e.key: {...e.value}},
    );
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    c.removeListener(_changed);
    _gKey.dispose();
    _gKeyFile.dispose();
    _aKey.dispose();
    _aRegion.dispose();
    _allow.dispose();
    super.dispose();
  }

  SpokenSettings _typed() {
    _d.googleKey = _gKey.text.trim();
    _d.googleKeyFile = _gKeyFile.text.trim();
    _d.azureKey = _aKey.text.trim();
    _d.azureRegion = _aRegion.text.trim().toLowerCase();
    final a = int.tryParse(_allow.text.replaceAll(RegExp(r'[ ,.]'), ''));
    if (_d.provider == 'google' || _d.provider == 'azure') {
      if (a != null && a > 0) {
        _d.allowance[_d.provider] = a;
      } else {
        _d.allowance.remove(_d.provider);
      }
    }
    return _d;
  }

  void _save() {
    c.apply(_typed());
    _copy(c.settings);
    setState(() {});
  }

  Future<void> _listen(String voice) async {
    setState(() => _sampleNote = null);
    final why = await c.sample(_d.provider, voice);
    if (mounted) setState(() => _sampleNote = why == null ? null : s.sampleProblem(why));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final p = _d.provider;
    final cloud = p == 'google' || p == 'azure';
    final v = c.view;
    final saved = c.settings.provider == p;
    return AlertDialog(
      key: const Key('spoken-settings'),
      title: Text(s.title),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(s.intro, style: t.bodySmall),
            const SizedBox(height: 8),
            SwitchListTile(
              key: const Key('spoken-on'),
              contentPadding: EdgeInsets.zero,
              title: Text(s.on),
              value: _d.on,
              onChanged: (x) => setState(() => _d.on = x),
            ),
            _row(
                s.provider,
                DropdownButton<String>(
                  key: const Key('spoken-provider'),
                  value: p,
                  isExpanded: true,
                  items: [for (final id in ['', ...ttsProviderIds]) DropdownMenuItem(value: id, child: Text(s.providerName(id)))],
                  onChanged: (x) => setState(() {
                    _d.provider = x ?? '';
                    _allow.text = _d.provider == 'google' || _d.provider == 'azure' ? '${_d.allowanceOf(_d.provider)}' : '';
                  }),
                )),
            _row(
                s.language,
                DropdownButton<String>(
                  value: spokenRegion.containsKey(_d.lang) ? _d.lang : 'ell',
                  items: [for (final l in spokenRegion.keys) DropdownMenuItem(value: l, child: Text('$l (${spokenRegion[l]})'))],
                  onChanged: (x) => setState(() => _d.lang = x ?? 'ell'),
                )),
            // 0.57.8 (our card "Player change: two languages"): a second language on its own phone place
            _row(
                s.language2,
                DropdownButton<String>(
                  key: const Key('spoken-lang2'),
                  value: spokenRegion.containsKey(_d.lang2) && _d.lang2 != _d.lang ? _d.lang2 : '',
                  items: [
                    DropdownMenuItem(value: '', child: Text(s.language2None)),
                    for (final l in spokenRegion.keys)
                      if (l != _d.lang) DropdownMenuItem(value: l, child: Text('$l (${spokenRegion[l]})')),
                  ],
                  onChanged: (x) => setState(() => _d.lang2 = x ?? ''),
                )),
            if (_d.second != null) Text(s.language2Help, style: t.bodySmall),
            _delayRow(t),
            // 0.57.4 (S): the level, the pace and the Original under the voice
            _row(
                s.level,
                DropdownButton<double>(
                  key: const Key('spoken-level'),
                  value: spokenLevels.contains(_d.level) ? _d.level : spokenTargetLufs,
                  isExpanded: true,
                  items: [for (final l in spokenLevels) DropdownMenuItem(value: l, child: Text(s.levelName(l)))],
                  onChanged: (x) => setState(() => _d.level = x ?? spokenTargetLufs),
                )),
            _row(
                s.speed,
                DropdownButton<double>(
                  key: const Key('spoken-speed'),
                  value: spokenSpeeds.contains(_d.speed) ? _d.speed : spokenBaseRate,
                  isExpanded: true,
                  items: [for (final v in spokenSpeeds) DropdownMenuItem(value: v, child: Text(s.speedName(v)))],
                  onChanged: (x) => setState(() => _d.speed = x ?? spokenBaseRate),
                )),
            SwitchListTile(
              key: const Key('spoken-under-on'),
              contentPadding: EdgeInsets.zero,
              title: Text(s.under),
              value: _d.underOn,
              onChanged: (x) => setState(() => _d.underOn = x),
            ),
            _row(
                s.underLevel,
                DropdownButton<String>(
                  key: const Key('spoken-under-level'),
                  value: _d.underLevel == 'low' ? 'low' : 'medium',
                  isExpanded: true,
                  items: [for (final u in const ['low', 'medium']) DropdownMenuItem(value: u, child: Text(s.underName(u)))],
                  onChanged: _d.underOn ? (x) => setState(() => _d.underLevel = x ?? spokenUnderDefault) : null,
                )),
            Text(s.soundHint, style: t.bodySmall),
            Text(s.nextFilm, key: const Key('spoken-next-film'), style: t.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
            if (p == 'supertonic') ...[
              Text(findLaptopVoice() == null ? s.notInstalled : s.installed, style: t.bodySmall),
              _row(
                  s.steps,
                  DropdownButton<int>(
                    value: _d.steps,
                    items: [for (final n in supertonicSteps) DropdownMenuItem(value: n, child: Text(s.stepsName(n)))],
                    onChanged: (x) => setState(() => _d.steps = x ?? 16),
                  )),
              _row(
                  s.threads,
                  DropdownButton<int>(
                    value: const [2, 4, 8].contains(_d.threads) ? _d.threads : 4,
                    items: [for (final n in const [2, 4, 8]) DropdownMenuItem(value: n, child: Text('$n'))],
                    onChanged: (x) => setState(() => _d.threads = x ?? 4),
                  )),
              Text(s.credit, style: t.bodySmall),
            ],
            if (p == 'google') ...[
              _row(s.key, _secret(_gKey, const Key('spoken-google-key'))),
              _row(
                  s.keyFile,
                  TextField(
                      key: const Key('spoken-google-key-file'),
                      controller: _gKeyFile,
                      decoration: InputDecoration(hintText: s.keyFileHint, isDense: true),
                      onChanged: (_) => setState(() {}))),
              if (_gKeyFile.text.trim().isNotEmpty)
                Text(s.keyFileState(_shortPath(_gKeyFile.text.trim()), File(_gKeyFile.text.trim()).existsSync()),
                    key: const Key('spoken-key-file-state'), style: t.bodySmall),
            ],
            if (p == 'azure') ...[
              _row(s.key, _secret(_aKey, const Key('spoken-azure-key'))),
              _row(s.region, TextField(controller: _aRegion, decoration: InputDecoration(hintText: s.regionHint, isDense: true))),
            ],
            if (cloud) ...[
              _row(s.allowance, TextField(controller: _allow, keyboardType: TextInputType.number, decoration: const InputDecoration(isDense: true))),
              Text(s.sent(c.meter.sent(p), _d.allowanceOf(p)), key: const Key('spoken-meter'), style: t.bodySmall),
              if (c.meter.warns(p, _d.allowanceOf(p))) Text(s.nearLimit, style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error)),
              Text(s.privacy, style: t.bodySmall),
            ],
            if (p.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(s.voices, style: t.titleSmall),
              Text(s.voicesHint, style: t.bodySmall),
              for (final slot in voiceSlots) _voiceRow(slot, p, saved),
              if (_sampleNote != null) Text(_sampleNote!, style: t.bodySmall),
            ],
            const SizedBox(height: 12),
            if (v.busy) ...[
              Text(v.paused ? s.paused : s.working(v.film ?? '', v.done, v.total), key: const Key('spoken-progress')),
              LinearProgressIndicator(value: v.total == 0 ? null : v.done / v.total),
              if (v.estimateS != null) Text(s.about((v.estimateS! / 60).round()), style: t.bodySmall),
            ],
            if (c.statuses.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(s.films, style: t.titleSmall),
              for (final it in c.host.state().show.items)
                if (c.statuses[it.id] != null) Text('${it.displayTitle}: ${s.statusLine(c.statuses[it.id]!)}', style: t.bodySmall),
            ],
          ]),
        ),
      ),
      actions: [
        if (widget.filmLoaded) Text(s.notWhileFilm),
        TextButton(
          key: const Key('spoken-prepare'),
          onPressed: widget.filmLoaded || !c.settings.on ? null : () => unawaited(c.prepareAll()),
          child: Text(s.prepareNow),
        ),
        TextButton(key: const Key('spoken-save'), onPressed: widget.filmLoaded ? null : _save, child: Text(s.save)),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(s.close)),
      ],
    );
  }

  /// `Desktop\google-tts-key.txt` for a file in a user's Desktop, else the path.
  static String _shortPath(String p) {
    final m = RegExp(r'[\/](Desktop[\/][^\/]+)$', caseSensitive: false).firstMatch(p);
    return m != null ? m[1]!.replaceAll('/', r'\') : p;
  }

  Widget _secret(TextEditingController ctl, Key key) => TextField(
        key: key,
        controller: ctl,
        obscureText: true,
        enableSuggestions: false,
        autocorrect: false,
        decoration: InputDecoration(hintText: s.keyHint, isDense: true),
      );

  /// The list's value for Auto (the others: hundredths of a second, -50..150).
  static const _auto = -1000;

  /// 0.56.1: Reading delay: Auto (measured per film, the default) or a fixed value -0.50..+1.50 s in steps of 0.05;
  /// a screen reader hears the row's name, the value in words and the hint.
  Widget _delayRow(TextTheme t) {
    final cur = _d.delayS == null ? _auto : (_d.delayS! * 100).round();
    String spoken(int c) => c == _auto ? s.delayAuto : s.delaySpoken(c);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _row(
          s.delay,
          // one node for a screen reader: the row's name, the value in words (the item below), the hint, the button
          MergeSemantics(
              child: Semantics(
            key: const Key('spoken-delay-semantics'),
            label: s.delay,
            hint: s.delayHint,
            child: DropdownButton<int>(
              key: const Key('spoken-delay'),
              value: cur == _auto || readingDelayChoices.contains(cur) ? cur : _auto,
              isExpanded: true,
              items: [
                for (final c in [_auto, ...readingDelayChoices])
                  DropdownMenuItem(
                    value: c,
                    child: Semantics(label: spoken(c), excludeSemantics: true, child: Text(c == _auto ? s.delayAuto : s.delayValue(c))),
                  ),
              ],
              onChanged: (x) => setState(() => _d.delayS = x == null || x == _auto ? null : x / 100),
            ),
          ))),
      Text(s.delayHint, style: t.bodySmall),
    ]);
  }

  Widget _row(String label, Widget w) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [SizedBox(width: 200, child: Text(label)), Expanded(child: w)]),
      );

  Widget _voiceRow(String slot, String p, bool saved) {
    final table = _d.tableOf(p);
    final choices = voiceChoices(p);
    final cur = table[slot] ?? '';
    final items = <DropdownMenuItem<String>>[
      if (slot == 'narrator') DropdownMenuItem(value: '', child: Text(s.ownSlot)),
      for (final x in {...choices, if (cur.isNotEmpty) cur}) DropdownMenuItem(value: x, child: Text(voiceWords(p, x))),
    ];
    return Row(children: [
      SizedBox(width: 120, child: Text(s.slotName(slot))),
      Expanded(
        child: DropdownButton<String>(
          key: Key('spoken-voice-$slot'),
          value: cur,
          isExpanded: true,
          items: items,
          onChanged: (x) => setState(() => (_d.tables[p] ??= {})[slot] = x ?? ''),
        ),
      ),
      IconButton(
        tooltip: s.listen,
        icon: const Icon(Icons.play_arrow),
        // a sample needs the saved provider (and its key)
        onPressed: !saved || cur.isEmpty || widget.filmLoaded ? null : () => unawaited(_listen(cur)),
      ),
    ]);
  }
}
