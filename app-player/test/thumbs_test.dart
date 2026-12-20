// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'dart:io';
import 'dart:typed_data';

import 'package:ecoframes_show_player/src/features/playlist/thumb_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

void main() {
  test('fill: cached pictures read, missing ones grabbed only while allowed, one round at a time', () async {
    final dir = await Directory.systemTemp.createTemp('thumbs-app-');
    addTearDown(() => dir.delete(recursive: true));
    final sep = Platform.pathSeparator;
    final films = [for (final n in ['a', 'b']) '${dir.path}$sep$n.mkv'];
    for (final f in films) {
      File(f).writeAsStringSync(f);
    }
    var runs = 0;
    final maker = ThumbnailMaker(
      mpvPath: 'mpv',
      dir: '${dir.path}${sep}thumbs',
      process: (exe, args, timeout) async {
        runs++;
        final out = args.firstWhere((a) => a.startsWith('--vo-image-outdir=')).split('=').last;
        File('$out${sep}00000001.jpg').writeAsBytesSync([1, 2, 3]);
        return 0;
      },
    );
    final c = ThumbController(maker: maker);
    var notified = 0;
    c.addListener(() => notified++);
    await c.fill(films, () => false);
    expect(runs, 0, reason: 'a film is loaded: nothing grabbed');
    expect(c.of(films[0]), isNull);
    await c.fill(films, () => true);
    expect(runs, 2);
    expect(c.of(films[1]), Uint8List.fromList([1, 2, 3]));
    expect(notified, 2);
    final again = ThumbController(maker: maker);
    await again.fill(films, () => false);
    expect(runs, 2, reason: 'from the cache, even while a film is loaded');
    expect(again.of(films[0]), isNotNull);
  });

  testWidgets('the playlist shows a poster where there is one, a film icon elsewhere', (t) async {
    final thumbs = ThumbController();
    final h = await pumpScreen(t, idleState(), thumbs: thumbs);
    expect(find.descendant(of: find.byKey(const Key('poster-main')), matching: find.byType(Image)), findsNothing);
    expect(find.descendant(of: find.byKey(const Key('poster-main')), matching: find.byIcon(Icons.movie_outlined)), findsOneWidget);
    final bytes = File('test/assets/monitor_frame.jpg').readAsBytesSync();
    thumbs.put(h.playback.state.show.resolve('main.mkv'), bytes);
    await t.pump();
    expect(find.descendant(of: find.byKey(const Key('poster-main')), matching: find.byType(Image)), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('poster-opening')), matching: find.byType(Image)), findsNothing);
  });
}
