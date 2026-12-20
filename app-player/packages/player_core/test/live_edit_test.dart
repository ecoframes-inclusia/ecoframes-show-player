// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.5 (2026-11-25 02:0x: "all changes in setup or rehearsal applied without stopping the videos"): what an
/// edit changed and when it applies (the `live_edit` line), and a new holding picture while it shows replaces it at once.
library;

import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/fake_mpv.dart';

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 30));

void main() {
  const a = ShowItem(id: 'a', film: 'a.mkv', title: 'Film A', endAction: EndAction.holding, subtitles: ['a.el.srt']);
  const b = ShowItem(id: 'b', film: 'b.mkv', title: 'Film B');
  const show = Show(title: 'day', holdingPicture: 'h1.png', items: [a, b]);

  test('the loaded film: what happens next and its subtitles now; its start at its next cue; other items when they play',
      () {
    final now = show.withItem(
        0,
        a.copyWith(
          endAction: EndAction.next,
          subBottom: const SubTrack(file: 0, delayS: 0.5),
          inS: 12.0,
        ));
    final e = liveEditsOf(show, now.withItem(1, b.copyWith(outS: 90.0)), loadedId: 'a');
    expect([for (final x in e) (x.item, x.keys.join(','), x.applied)], [
      ('a', 'end_action,sub_bottom', 'live'),
      ('a', 'in_s', 'next_load'),
      ('b', 'out_s', 'next_item'),
    ]);
  });

  test("the show's settings: the subtitle look and the holding picture now; the order of the playlist now", () {
    final now = Show(
        title: 'day',
        holdingPicture: 'h2.png',
        subtitleStyle: SubtitleStyles(bottom: subStyleSized(SubStyle.bottomDefault, 2)),
        items: const [b, a]);
    final e = liveEditsOf(show, now, loadedId: 'a');
    expect([for (final x in e) (x.item, x.keys.join(','), x.applied)], [
      (null, 'order', 'live'),
      (null, 'holding_picture,subtitle_style', 'live'),
    ]);
    expect(liveEditsOf(show, show, loadedId: 'a'), isEmpty);
  });

  test('an armed film: its timed start is planned again now; added and removed items', () {
    const now = Show(title: 'day', holdingPicture: 'h1.png', items: [
      ShowItem(
          id: 'a',
          film: 'a.mkv',
          title: 'Film A',
          endAction: EndAction.holding,
          subtitles: ['a.el.srt'],
          startMode: StartMode.auto,
          startAt: ClockTime(21, 0)),
      ShowItem(id: 'c', film: 'c.mkv'),
    ]);
    final e = liveEditsOf(show, now, loadedId: 'a', armed: true);
    expect([for (final x in e) (x.item, x.keys.join(','), x.applied)], [
      ('a', 'start_at,start_mode', 'live'),
      ('c', 'added', 'next_item'),
      ('b', 'removed', 'next_item'),
    ]);
    final data = liveEditData(e, loadedId: 'a');
    expect(data['loaded'], 'a');
    expect((data['changes'] as List).first, {'item': 'a', 'title': 'Film A', 'keys': ['start_at', 'start_mode'], 'applied': 'live'});
  });

  test('a new holding picture while the holding picture shows: mpv shows it at once; during a film: the next time', () async {
    final tmp = Directory.systemTemp.createTempSync('live_edit_test');
    final mpv = FakeMpv();
    final ipc = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
    final sep = Platform.pathSeparator;
    for (final n in ['h1.png', 'h2.png', 'h3.png', 'a.mkv']) {
      File('${tmp.path}$sep$n').writeAsBytesSync(const [0]);
    }
    final s = Show(title: 'day', holdingPicture: 'h1.png', baseDir: tmp.path, items: const [a, b]);
    final engine = ShowEngine(show: s);
    await engine.bind(ipc, reattached: false);
    await settle();
    try {
      await engine.showHolding();
      await settle();
      expect(engine.state.output, Output.holding);
      expect(mpv.lastCommand('loadfile')![1], endsWith('h1.png'));
      await engine.applyEdit(Show(title: 'day', holdingPicture: 'h2.png', baseDir: tmp.path, items: const [a, b]));
      await settle();
      expect(engine.state.output, Output.holding);
      expect(mpv.lastCommand('loadfile')![1], endsWith('h2.png'), reason: 'replaced at once');
      // the same picture again: nothing sent
      final n = mpv.commands.where((c) => c.isNotEmpty && c.first == 'loadfile').length;
      await engine.applyEdit(Show(title: 'day 2', holdingPicture: 'h2.png', baseDir: tmp.path, items: const [a, b]));
      await settle();
      expect(mpv.commands.where((c) => c.isNotEmpty && c.first == 'loadfile').length, n);
    } finally {
      await engine.dispose();
      await ipc.close();
      tmp.deleteSync(recursive: true);
    }
  });
}
