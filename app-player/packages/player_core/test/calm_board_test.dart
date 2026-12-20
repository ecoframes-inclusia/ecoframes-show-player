// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.47.0 (P13, spec item 14c): calm alarms: a problem shows once it lasted 3 s, a short one never; a recovered one
/// leaves its note with the times; the danger ones first. And "silent N s": only while a film plays, only for a
/// channel that carries a language.
library;

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

void main() {
  final t0 = DateTime(2026, 10, 26, 20, 0);
  DateTime at(int ms) => t0.add(Duration(milliseconds: ms));
  const clip = Trouble(TroubleKind.clip, key: 'clip-1', names: ['Ελληνικά']);
  const noLink = Trouble(TroubleKind.boardNoLink, key: 'nolink-A', names: ['English AD'], board: 'A');

  test('a problem shows after 3 s, not before; a blip never shows', () {
    final b = CalmBoard();
    b.update([clip], at(0));
    expect(b.shown, isEmpty);
    b.update([clip], at(2900));
    expect(b.shown, isEmpty);
    b.update([clip], at(3000));
    expect(b.shown, [clip]);
    b.update([], at(3500));
    expect(b.history.single.trouble, clip);
    expect(b.history.single.since, at(0));
    expect(b.history.single.at, at(3500));
    expect(b.lastRecovered?.trouble, clip);

    b.update([noLink], at(10000));
    b.update([], at(11000)); // a blip of 1 s
    expect(b.history, hasLength(1), reason: 'never shown: no recovered note');
  });

  test('the recovered note stays until a new problem shows; the danger ones come first', () {
    final b = CalmBoard();
    b.update([clip], at(0));
    b.update([clip], at(4000));
    b.update([], at(5000));
    expect(b.lastRecovered, isNotNull);
    b.update([clip, noLink], at(6000));
    expect(b.lastRecovered, isNotNull, reason: 'nothing shown yet');
    b.update([clip, noLink], at(9000));
    expect(b.lastRecovered, isNull);
    expect(b.shown.first, noLink, reason: 'nobody hears English AD: first');
  });

  test('settled: what is wrong at start shows at once', () {
    final b = CalmBoard()..update([clip], at(0), settled: true);
    expect(b.shown, [clip]);
  });

  test('the history keeps the newest 20', () {
    final b = CalmBoard();
    for (var i = 0; i < 25; i++) {
      final t = Trouble(TroubleKind.clip, key: 'c$i');
      b.update([t], at(i * 10000));
      b.update([t], at(i * 10000 + 3000));
      b.update([], at(i * 10000 + 4000));
    }
    expect(b.history, hasLength(20));
    expect(b.history.first.trouble.key, 'c24');
  });

  test('silent N s: while a film plays, for a channel that carries a language', () {
    const carrying = VersionRow(
        ch: 2,
        name: 'English AD',
        meter: MeterView(ch: 2, rmsDbfs: -120, silent: true),
        wifi: [WifiRoute(stream: 3, name: 'English AD', state: WifiState.onAir)]);
    const spare = VersionRow(ch: 3, meter: MeterView(ch: 3, rmsDbfs: -120, silent: true));
    final s = ChannelSilence();
    expect(s.update([carrying, spare], at(0), filmPlaying: true), {2: Duration.zero});
    expect(s.update([carrying, spare], at(12000), filmPlaying: true), {2: const Duration(seconds: 12)});
    expect(s.update([carrying], at(13000), filmPlaying: false), isEmpty);
    expect(s.update([carrying], at(14000), filmPlaying: true), {2: Duration.zero}, reason: 'counted again from the next film');
  });

  test('0.56.5 (D19, F32): a spoken-subtitles version (EL - SUB) is never "silent N s": quiet between its lines', () {
    const meter = MeterView(ch: 6, rmsDbfs: -120, silent: true);
    const wifi = [WifiRoute(stream: 7, name: 'EL - SUB', state: WifiState.onAir)];
    const spoken = VersionRow(ch: 6, role: 'spoken', name: 'EL - SUB', meter: meter, wifi: wifi);
    const noRole = VersionRow(ch: 6, name: 'EL - SUB', meter: meter, wifi: wifi); // a hub without roles: by its name
    const dub = VersionRow(ch: 6, role: 'dub', name: 'EL - DUB', meter: meter, wifi: wifi);
    for (final r in [spoken, noRole]) {
      final s = ChannelSilence();
      s.update([r], at(0), filmPlaying: true);
      expect(s.update([r], at(24000), filmPlaying: true), isEmpty, reason: r.name);
    }
    final s = ChannelSilence();
    s.update([dub], at(0), filmPlaying: true);
    expect(s.update([dub], at(24000), filmPlaying: true), {6: const Duration(seconds: 24)}, reason: 'the other versions as before');
    expect([for (final r in [spoken, noRole, dub]) spokenRow(r)], [true, true, false]);
  });
}
