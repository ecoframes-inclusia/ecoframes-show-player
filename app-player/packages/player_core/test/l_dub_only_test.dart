// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.1 (L, found by festival-playlists 2026-11-23 01:10): a film whose only audio is a dub (PaperKite_2024 and
/// RoseLeaf_2022 masters: one FLAC stereo track, Greek, "Greek dub", no original) made buildProposal throw "Bad state: No
/// element" at TrackPlan.slot('INT'). It never throws now: when the usual plan has no INT, the default (else the first)
/// audio track takes the INT place, named as the original in its language (EL - ORIG, as the operator confirmed these
/// films on 11-15), and the proposal says it is only a dub that plays as the film's sound.
library;

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'tracks_support.dart';

/// ffprobe's answer for a master of [audio] (language, title, dispositions), FLAC stereo, as on F:.
Map<String, Object?> _probe(List<(String, String, List<String>)> audio) => {
      'format': {'format_name': 'matroska,webm', 'duration': '600.0'},
      'streams': [
        {'index': 0, 'codec_type': 'video', 'codec_name': 'h264', 'disposition': {'default': 1}},
        for (final (i, (lang, title, flags)) in audio.indexed)
          {
            'index': i + 1,
            'codec_type': 'audio',
            'codec_name': 'flac',
            'sample_fmt': 's32',
            'sample_rate': '48000',
            'channels': 2,
            'channel_layout': 'stereo',
            'tags': {'language': lang, 'title': title},
            'disposition': {for (final f in flags) f: 1},
          },
      ],
    };

void main() {
  final rules = repoRules();
  Future<FilmRecognition> read(String film, List<(String, String, List<String>)> audio) =>
      Recogniser(rules).recognise(film, ProbeInfo.fromFfprobe(_probe(audio)), sidecars: false);

  final layouts = <(int, String?)>[(8, null), (8, 'mono8'), (4, null), (16, 'hall16'), (16, 'mono16')];

  group('one Greek dub, no original (PaperKite_2024, RoseLeaf_2022)', () {
    for (final (ch, layout) in layouts) {
      test('$ch channels, ${layout ?? 'the default layout'}: no throw; the dub on INT as EL - ORIG; the note', () async {
        const film = r'F:\Festival 2026\PaperKite_2024.master.mkv';
        final res = await read(film, [('ell', 'Greek dub', ['default'])]);
        final p = buildProposal(film, res, rules, channels: ch, layout: layout, hall: 'ell');
        final int0 = p.broadcasts.firstWhere((b) => b.slot == 'INT');
        expect(int0.stream, 0, reason: 'the only track plays as the film sound');
        expect(int0.language, 'ell');
        expect(int0.decided, isTrue);
        expect(int0.name?.name, 'EL - ORIG', reason: 'named as the original in its language (the 11-15 records)');
        expect(p.proposedAid, 1);
        expect(p.notes.join(' '), contains('only a dub'));
      });
    }
  });

  test("the app's next steps take it without a throw: one dub plays its one track (no live plan, as any one-track film)",
      () async {
    const film = r'F:\Festival 2026\RoseLeaf_2022.master.mkv';
    final res = await read(film, [('ell', 'Greek dub', ['default'])]);
    final p = buildProposal(film, res, rules, channels: 16, layout: 'hall16', hall: 'ell');
    expect(sureLivePlan(p, rules), isNull, reason: 'fewer than two versions: the film plays one track (aid 1)');
    FilmTracksChoice.sureParts(p, rules: rules);
  });

  test("two dubs, no original: the app's live plan puts the default dub on position 1, the other after it", () async {
    final res = await read('two.mkv', [('eng', 'English dub', []), ('ell', 'Greek dub', ['default'])]);
    final p = buildProposal('two.mkv', res, rules, channels: 16, layout: 'hall16', hall: 'ell');
    final plan = sureLivePlan(p, rules);
    expect(plan, isNotNull);
    expect(plan!.at(1)!.track?.stream, 1);
    expect([for (final v in plan.versions) if (v.track != null && !v.filled) v.track!.stream], containsAll([0, 1]));
    FilmTracksChoice.sureParts(p, rules: rules);
  });

  test('two dubs, no original: the default one on INT, the other one placed after it; no throw', () async {
    final res = await read('two.mkv', [('eng', 'English dub', []), ('ell', 'Greek dub', ['default'])]);
    final p = buildProposal('two.mkv', res, rules, channels: 8, hall: 'ell');
    expect(p.broadcasts.firstWhere((b) => b.slot == 'INT').stream, 1, reason: 'the default track');
    expect(p.proposedAid, 2);
    expect([for (final b in p.broadcasts) if (b.decided) b.stream], containsAll([0, 1]), reason: 'nothing lost');
  });

  test('two dubs, none default: the first one on INT', () async {
    final res = await read('two.mkv', [('eng', 'English dub', []), ('ell', 'Greek dub', [])]);
    final p = buildProposal('two.mkv', res, rules, channels: 8, hall: 'ell');
    expect(p.broadcasts.firstWhere((b) => b.slot == 'INT').stream, 0);
  });

  test('a film with an original is planned as before (no pin, no note)', () async {
    final res = await read('orig.mkv', [('eng', 'English', ['default', 'original']), ('ell', 'Greek dub', ['dub'])]);
    final p = buildProposal('orig.mkv', res, rules, channels: 8, hall: 'ell');
    expect(p.broadcasts.firstWhere((b) => b.slot == 'INT').stream, 0);
    expect(p.notes.join(' '), isNot(contains('only a dub')));
  });

  test('TrackPlan.slot: null for a name the plan does not have (never throws)', () async {
    final res = await read('orig.mkv', [('eng', 'English', ['default', 'original'])]);
    final plan = makePlan(res, rules, channels: 8);
    expect(plan.slot('INT'), isNotNull);
    expect(plan.slot('NOPE'), isNull);
  });
}
