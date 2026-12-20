// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// P12s (0.46.2): the stream source `encoder` (4, contract/multicast-encoder-source, docs/multicast.md "The source rule",
/// control-api.md): read from the hub's status, shown as a plain line (never '?', a number or "not sent"), and the plan
/// text that does not say "No phone streams" while the encoder card sends them. tools/api_sim does not simulate source 4
/// (it is checked in a fixture of the status the contract describes).
library;

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

Map<String, Object?> _status({
  required List<Object?> streamSources,
  required List<Object?> phoneSources,
  Map<String, Object?>? plan,
}) =>
    {
      'state': 'show',
      'broadcasts': [
        for (var i = 0; i < 4; i++) {'index': i + 1, 'enabled': true, 'usb_channel': i},
      ],
      'phone_streams': [
        for (var i = 0; i < phoneSources.length; i++) {'index': i + 1, 'stream': 5 + i, 'enabled': true, 'usb_channel': 4 + i},
      ],
      'multicast': {
        'enabled': true,
        'running': true,
        'streams': [for (final s in streamSources) {'enabled': true, 'packets': 1, 'errors': 0, 'source': s, 'health': 'ok'}],
        'phone_streams': [for (final s in phoneSources) {'enabled': true, 'packets': 1, 'errors': 0, 'source': s, 'health': 'ok'}],
      },
      'plan': ?plan,
    };

HubStatus _hub(Map<String, Object?> m) => HubStatus.fromJson(m, const {});

void main() {
  const wrongPlan = {
    'streams': 0, 'planned': 16, 'hub_encoded': 0, 'laptop_encoded': 0, 'quiet': 0, 'bitrate_kbps': 64, 'reason': 'build',
    'laptop': 'off', 'text': 'No phone streams.',
  };

  test('source `encoder` is the fifth source: by name and by number, the laptop wire keeps its four', () {
    expect(StreamSource.named('encoder'), StreamSource.encoder);
    expect(StreamSource.encoder.index, 4);
    expect(StreamSource.ofStatus(4), StreamSource.encoder);
    expect(StreamSource.ofStatus(9), StreamSource.off);
    // the laptop protocol's STATUS byte: 0..3 only
    expect(StreamSource.of(3), StreamSource.none);
    expect(StreamSource.of(4), StreamSource.off);
    expect(HubStreamSource.fromJson({'source': 'encoder', 'health': 'late'}).source, StreamSource.encoder);
    expect(HubStreamSource.fromJson({'source': 4}).source, StreamSource.encoder);
    expect(HubStreamSource.fromJson({'source': 4}).known, isTrue);
  });

  test('sixteen streams from the encoder card: every line says so, in plain words', () {
    final h = _hub(_status(streamSources: List.filled(4, 'encoder'), phoneSources: List.filled(12, 'encoder')));
    final lines = phoneSources(h, null);
    expect(lines, hasLength(16));
    for (final l in lines) {
      expect(l.source, StreamSource.encoder);
      expect(l.msg!.en, 'phones: from the encoder card');
      expect(l.msg!.code, 'laptop.source.encoder');
      expect(l.trouble, isFalse);
      expect(l.quiet, isFalse);
    }
    expect(h.multicast!.encoderStreams, 16);
  });

  test('the card\'s health shows: late frames are trouble', () {
    final m = sourceMsg(StreamSource.encoder, StreamHealth.late);
    expect(m.en, 'phones: from the encoder card (late frames)');
    expect(m.code, 'laptop.source.encoder_health');
    final l = PhoneSourceLine(stream: 9, source: StreamSource.encoder, health: StreamHealth.late, byHub: true, msg: m);
    expect(l.trouble, isTrue);
  });

  test('hub streams 1..8 and the card\'s 9..16 side by side', () {
    final h = _hub(_status(streamSources: List.filled(4, 'hub'), phoneSources: [...List.filled(4, 'hub'), ...List.filled(8, 'encoder')]));
    final lines = {for (final l in phoneSources(h, null)) l.stream: l.source};
    expect([for (var s = 1; s <= 8; s++) lines[s]], everyElement(StreamSource.hub));
    expect([for (var s = 9; s <= 16; s++) lines[s]], everyElement(StreamSource.encoder));
    expect(h.multicast!.encoderStreams, 8);
  });

  group('the plan line', () {
    test('a hub plan that says "No phone streams." while the card sends them is not shown as it is', () {
      final h = _hub(_status(streamSources: List.filled(4, 'encoder'), phoneSources: List.filled(12, 'encoder'), plan: wrongPlan));
      expect(h.plan!.text, 'No phone streams.');
      expect(hubPlanTextOf(h), '16 phone streams, all from the encoder card.');
      final mixed = _hub(_status(streamSources: List.filled(4, 'hub'), phoneSources: [...List.filled(4, 'hub'), ...List.filled(8, 'encoder')], plan: wrongPlan));
      expect(hubPlanTextOf(mixed), '16 phone streams, 8 from the encoder card.');
    });

    test('a right plan text stays the hub\'s own words, and so does "No phone streams." without the card', () {
      const ok = {'streams': 16, 'planned': 16, 'hub_encoded': 0, 'laptop_encoded': 0, 'quiet': 0, 'bitrate_kbps': 64, 'reason': 'cpu', 'laptop': 'off',
        'text': '16 phone streams - 64 kbit/s (by stream count).'};
      final withCard = _hub(_status(streamSources: List.filled(4, 'encoder'), phoneSources: List.filled(12, 'encoder'), plan: ok));
      expect(hubPlanTextOf(withCard), '16 phone streams - 64 kbit/s (by stream count).');
      final none = _hub(_status(streamSources: List.filled(4, 'off'), phoneSources: const [], plan: wrongPlan));
      expect(hubPlanTextOf(none), 'No phone streams.');
      expect(hubPlanTextOf(_hub(_status(streamSources: const [], phoneSources: const []))), '');
    });

    test('the film\'s audio plan says the encoder card encodes, not "by Inclusia"', () {
      const change = PlanChange(streams: 16, k: 4, kbps: 64, laptop: false, encoder: true);
      expect(change.en, 'Film audio plan: 16 phone streams, encoded by the encoder card');
      expect(change.toJson()['encoder'], isTrue);
      const plain = PlanChange(streams: 9, k: 4, kbps: 64, laptop: false);
      expect(plain.en, startsWith('Film audio plan: 9 phone streams, 4 by Inclusia at 64 kbit/s'));
      expect(plain.toJson().containsKey('encoder'), isFalse);
      final h = _hub(_status(streamSources: List.filled(4, 'encoder'), phoneSources: List.filled(12, 'encoder')));
      expect(planSettingsOf(const Show(), h).encoderCard, isTrue);
      expect(planSettingsOf(const Show(), _hub(_status(streamSources: List.filled(4, 'hub'), phoneSources: const []))).encoderCard, isFalse);
    });
  });
}
