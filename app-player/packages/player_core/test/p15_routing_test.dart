// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// 0.49.0 (P15, a request 4 from our screening test of 2026-10-28): the 16-language test film on the
// 16-channel card went out with Greek on two channels (the original again for the hall's language) and Ukrainian (track
// 16) on none. Rule: never a version twice while another version of the film has no channel; the original again for
// the hall only while a channel is free.
import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'tracks_support.dart';

const _langs = ['gre', 'eng', 'fre', 'ita', 'jpn', 'ara', 'chi', 'hin', 'spa', 'por', 'rus', 'ger', 'tur', 'kor', 'pol', 'ukr'];

ProbeInfo _film(int n) => ProbeInfo.fromFfprobe({
      'format': {'format_name': 'matroska,webm', 'duration': '600'},
      'streams': [
        {'index': 0, 'codec_type': 'video', 'codec_name': 'h264'},
        for (var i = 0; i < n; i++)
          {
            'index': i + 1,
            'codec_type': 'audio',
            'codec_name': 'flac',
            'channels': 1,
            'channel_layout': 'mono',
            'sample_rate': '48000',
            'tags': {'language': _langs[i]},
            'disposition': {'default': i == 0 ? 1 : 0, 'original': i == 0 ? 1 : 0, 'dub': i == 0 ? 0 : 1},
          },
      ],
    });

void main() {
  final rules = repoRules();

  test('16 languages on 16 channels: each once, Ukrainian placed, Greek not twice', () async {
    final res = await Recogniser(rules).recognise('inclusia_multilang_16.mkv', _film(16), sidecars: false);
    final plan = makePlan(res, rules, channels: 16, layout: 'mono16', acceptProposals: true);
    final langs = [for (final v in plan.versions) v.track?.language];
    expect(langs.whereType<String>().length, 16, reason: 'every channel carries a version');
    expect(langs.where((l) => l == 'ell').length, 1, reason: 'Greek once');
    expect(langs, contains('ukr'), reason: 'the 16th language has its channel');
  });

  test('fewer versions than channels: the original again for the hall, as before', () async {
    final res = await Recogniser(rules).recognise('greek_and_english.mkv', _film(2), sidecars: false);
    final plan = makePlan(res, rules, channels: 4, layout: 'mono4');
    final langs = [for (final v in plan.versions) v.track?.language];
    expect(langs.where((l) => l == 'ell').length, 2, reason: 'a free channel: the original again for the Greek hall');
  });
}
