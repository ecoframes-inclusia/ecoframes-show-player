// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.4 (S, we on 2026-11-24 listening to EL - SUB: "mix the original at the back"): the film's Original under
/// the voice in the spoken place only, 10 dB under its own level (Settings: off / low / medium), ducked by the voice
/// (sidechaincompress keyed by it); the Original's own place, the hall's pair and every other place untouched.
library;

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

/// A mono8 live graph of one version (the Original on USB 1) and the empty places, as track_plan's buildGraph writes it.
String _graph(String layout) {
  final places = usbPlaces[layout]!;
  return [
    if (places[0].contains('+'))
      '[aid1]aformat=sample_fmts=fltp:channel_layouts=stereo,aresample=48000,channelmap=map=0-FL|1-FR:channel_layout=FL+FR[a0]'
    else
      '[aid1]aformat=sample_fmts=fltp:channel_layouts=mono,aresample=48000,channelmap=map=0-${places[0]}:channel_layout=${places[0]}[a0]',
    for (var k = 1; k < places.length; k++) 'anullsrc=r=48000:cl=mono,channelmap=map=0-${places[k]}:channel_layout=${places[k]}[a$k]',
    '${[for (var k = 0; k < places.length; k++) '[a$k]'].join()}amerge=inputs=${places.length}[ao]',
  ].join(';');
}

Map<String, Object?> _raw(String layout) => {
      'confirmed': true,
      'live': {'usb_layout': layout, 'lavfi_complex': _graph(layout)},
      'broadcasts': [
        {'slot': 'INT', 'usb': layout == 'hall16' ? [1, 2] : [1], 'name': 'EL - ORIG', 'status': 'ok'},
      ],
    };

const _track = SpokenTrack(path: r'C:\state\spoken\tracks\f.ell.wav', lang: 'ell', provider: 'google', lines: 10, characters: 400, voices: ['x']);

void main() {
  for (final (layout, k, name, pan) in [('mono8', 5, 'BR', 'pan=mono|c0=c0'), ('hall16', 5, 'FLC', 'pan=mono|c0=0.5*c0+0.5*c1')]) {
    test('$layout: the voice and the Original under it, ducked by the voice; the Original\'s own place as it was', () {
      final raw = _raw(layout);
      final place = SpokenPlace(index: k, slot: 'V6', usb: k + 1, aid: 2);
      final out = withSpokenVersion(raw, place, _track, name: 'EL - SUB', programInfo: 'x', underDb: spokenUnderDb['medium']);
      final g = (out['live']! as Map)['lavfi_complex'] as String;
      final parts = g.split(';');
      // the Original's chain now ends in [a0sp], split into its own [a0] (unchanged for the merge and the hall) and the tap
      expect(parts.where((p) => p.endsWith('[a0sp]')), hasLength(1));
      expect(parts, contains('[a0sp]asplit=2[a0][sporig]'));
      expect(g, contains('[sporig]$pan,aformat=sample_fmts=fltp:channel_layouts=mono,volume=-10.0dB[spo]'));
      expect(g, contains('[spo][spk]sidechaincompress=threshold=0.008:ratio=2:attack=20:release=400:makeup=1[spd]'));
      expect(g, contains('[spd][spv]amix=inputs=2:duration=first:normalize=0,channelmap=map=0-$name:channel_layout=$name[a$k]'));
      expect(g, contains('[aid2]aformat=sample_fmts=fltp:channel_layouts=mono,aresample=48000,apad,asplit=2[spv][spk]'));
      expect(parts.last, _graph(layout).split(';').last, reason: 'the merge as before');
      // every other place as before
      for (final p in _graph(layout).split(';')) {
        if (p.endsWith('[a0]') || p.endsWith('[a$k]')) continue;
        expect(parts, contains(p));
      }
    });
  }

  test('off: the voice alone, as 0.57.3; low: 16 dB under; a graph split already: not twice', () {
    const place = SpokenPlace(index: 5, slot: 'V6', usb: 6, aid: 2);
    final off = withSpokenVersion(_raw('mono8'), place, _track, name: 'EL - SUB', programInfo: 'x');
    final g = (off['live']! as Map)['lavfi_complex'] as String;
    expect(g, isNot(contains('sporig')));
    expect(g, contains('[aid2]aformat=sample_fmts=fltp:channel_layouts=mono,aresample=48000,apad,channelmap=map=0-BR:channel_layout=BR[a5]'));
    final low = withSpokenVersion(_raw('mono8'), place, _track, name: 'EL - SUB', programInfo: 'x', underDb: spokenUnderDb['low']);
    expect((low['live']! as Map)['lavfi_complex'], contains('volume=-16.0dB'));
    expect(spokenUnderGraph('[x]anull[sporig]', usbPlaces['mono8']!, -10), isNull);
    expect(spokenUnderDb[spokenUnderDefault], -10.0);
    expect(SpokenVersions.instance.underDb, -10.0, reason: 'the default: medium');
  });
}
