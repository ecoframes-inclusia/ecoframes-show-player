// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.8: the lead's hold ([LeadHold]): mpv's per-file `vf`, `start` and the seek that starts it again.
library;

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

void main() {
  test('no lead: no hold', () {
    expect(leadHoldFor(0, 0), isNull);
    expect(leadHoldFor(12.5, 0), isNull);
  });

  test('a start at 0: from the first frame (no start), a keyframe seek to 0, the first frame shown 0.8 s earlier', () {
    final h = leadHoldFor(0, 800)!;
    expect(h.start, isNull);
    expect(h.seek, ['seek', 0, 'absolute+keyframes']);
    expect(h.vf, r'lavfi=[select=gte(t\,-0.001),setpts=if(eq(PTS\,STARTPTS)\,PTS-0.800/TB\,PTS)]');
    expect(h.position(0), 0);
    expect(h.position(0.04), 0.04);
  });

  test('an in point or resume point past the lead: mpv starts the lead before it (an exact seek); shown as the point', () {
    final h = leadHoldFor(5, 440)!;
    expect(h.start, 4.56);
    expect(h.seek, ['seek', 4.56, 'absolute+exact']);
    expect(h.vf, r'lavfi=[select=gte(t\,4.999),setpts=if(eq(PTS\,STARTPTS)\,PTS-0.440/TB\,PTS)]');
    expect(h.position(4.56), 5, reason: 'the held frame has the earlier time');
    expect(h.position(5.04), 5.04);
    expect(leadHoldFor(1234.5, 800)!.start, 1233.7);
  });

  test('a point inside the lead: from the first frame (mpv cannot start before 0), select drops what comes before it', () {
    final h = leadHoldFor(0.5, 800)!;
    expect(h.start, isNull);
    expect(h.seek, ['seek', 0, 'absolute+keyframes']);
    expect(h.vf, contains(r'gte(t\,0.499)'));
    expect(h.position(0), 0.5);
    expect(leadHoldFor(0.8, 800)!.start, 0.0, reason: 'exactly the lead: from 0, exact');
    expect(leadHoldFor(-1, 800)!.fromS, 0);
  });

  test('the show file can turn it off', () {
    expect(const SyncConfig(presentationMs: 800).leadHold, isTrue);
    expect(const SyncConfig(presentationMs: 800, extra: {'lead_hold': false}).leadHold, isFalse);
    expect(const SyncConfig(presentationMs: 800, extra: {'lead_hold': true}).leadHold, isTrue);
  });
}
