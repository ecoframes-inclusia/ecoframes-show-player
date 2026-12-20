// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// The film's formats (P3 strip; 0.15.0: Now playing's technical line, the Metadata panel before).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

String _text(WidgetTester t, String key) => t.widget<Text>(find.byKey(Key(key))).data!;

Future<void> _open(WidgetTester t) async {
  await t.tap(find.byKey(const Key('technical-toggle')));
  await t.pump();
}

void main() {
  testWidgets('one line in Now playing: size, rate, sound, dropped frames; a click shows the two full lines', (t) async {
    await pumpScreen(t, playingState());
    expect(find.descendant(of: find.byKey(const Key('panel-now_playing')), matching: find.byKey(const Key('technical'))),
        findsOneWidget);
    expect(_text(t, 'technical-summary'), '1998x1080  ·  24 fps  ·  48 kHz quad s16  ·  dropped 0');
    expect(find.byKey(const Key('metadata')), findsNothing, reason: 'closed at the start');
    await _open(t);
    expect(find.byKey(const Key('metadata')), findsOneWidget);
    expect(_text(t, 'strip-picture'),
        '1998x1080  ·  1.85:1  ·  24 fps  ·  bt.709 limited bt.709 primaries  ·  hw d3d11va');
    expect(_text(t, 'strip-sound'), '48 kHz quad s16 -> 48 kHz quad s16 (wasapi)  ·  dropped frames 0');
    expect(find.textContaining('dropped frames:'), findsNothing, reason: 'calm: no warning');
    await _open(t);
    expect(find.byKey(const Key('metadata')), findsNothing, reason: 'a second click closes it');
  });

  testWidgets('warnings: the line turns amber with the newest one; the full lines list them all', (t) async {
    const bad = MediaView(
      video: VideoInfo(width: 1998, height: 1080, aspect: 1.85),
      fps: 23.976,
      audioIn: AudioFormat(samplerate: 48000, channels: 'quad', channelCount: 4, format: 's16'),
      ao: 'wasapi',
      frameDrops: 12,
      decoderDrops: 2,
      warningMsgs: [
        Msg('media.drops', 'dropped frames: 14 so far (last at 00:41:12)', {'n': 14, 'at': '00:41:12'}),
        Msg('media.output_closed', 'the audio output closed at 00:50:00', {'at': '00:50:00'}),
      ],
    );
    await pumpScreen(t, playingState(media: bad));
    expect(_text(t, 'technical-summary'),
        '1998x1080  ·  23.976 fps  ·  48 kHz quad s16  ·  output closed  ·  dropped 14  ·  the audio output closed at 00:50:00');
    expect(t.widget<Text>(find.byKey(const Key('technical-summary'))).style!.color, const Color(0xFFE8A33D));
    await _open(t);
    expect(_text(t, 'strip-picture'), '1998x1080  ·  1.85:1  ·  23.976 fps');
    expect(_text(t, 'strip-sound'), '48 kHz quad s16 output closed  ·  dropped frames 12 + 2 by the decoder');
    final w = t.widget<Text>(find.text('dropped frames: 14 so far (last at 00:41:12)'));
    expect(w.style!.color, const Color(0xFFE8A33D));
    expect(find.text('the audio output closed at 00:50:00'), findsOneWidget);
  });

  testWidgets('armed: the picture at GO; under BLACKOUT it says so; no film: the line says so and does not open', (t) async {
    final h = await pumpScreen(t, armedState());
    expect(_text(t, 'technical-summary'), startsWith('picture at GO  ·  24 fps'));
    await _open(t);
    expect(_text(t, 'strip-picture'), 'shown at GO  ·  24 fps');
    await h.push(t, playingState(blackout: true, media: const MediaView(fps: 24, ao: 'wasapi')));
    expect(_text(t, 'strip-picture'), 'not shown (BLACKOUT)  ·  24 fps');
    expect(_text(t, 'technical-summary'), startsWith('picture hidden (BLACKOUT)'));
    await h.push(t, playingState(media: MediaView.none));
    expect(find.byKey(const Key('metadata')), findsNothing, reason: 'mpv has said nothing yet');
    expect(_text(t, 'technical-summary'), 'No film loaded: the picture and sound formats show when one is.');
  });
}
