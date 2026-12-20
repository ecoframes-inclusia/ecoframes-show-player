// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.0 (E, our 14:19 request): the show file read again while a film plays, and never written over when
/// another tool changed it. On the disk ([ShowDisk], [ShowEditWriter] with its guard), the plan of a reload
/// ([reloadWhileLoaded]) and the engine on the fake mpv: a reload during play keeps the film, its position and mpv
/// untouched, takes every other item from the file, applies the film's subtitle change live and marks its sound change
/// for Apply now.
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/fake_mpv.dart';

void main() {
  late Directory dir;
  final sep = Platform.pathSeparator;
  String f(String name) => '${dir.path}$sep$name';

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('show_disk_test');
    for (final n in ['film0.mkv', 'film1.mkv', 'film2.mkv', 'holding.png']) {
      await File(f(n)).writeAsString('x');
    }
    await File(f('a.en.srt')).writeAsString('1\n00:00:00,000 --> 00:00:01,000\nTop\n');
  });
  tearDown(() async => dir.delete(recursive: true));

  Show show({List<ShowItem>? items, Map<String, Object?> extra = const {}, AudioConfig? audio}) => Show(
        title: 'day 1',
        audio: audio ?? const AudioConfig(output: AudioOutput.none, channels: 4),
        holdingPicture: 'holding.png',
        baseDir: dir.path,
        extra: extra,
        items: items ?? const [ShowItem(id: 'a', film: 'film0.mkv'), ShowItem(id: 'b', film: 'film1.mkv')],
      );

  Future<String> write(Show s, [String name = 'day1.show.json']) async {
    await ShowFile.save(s, f(name));
    return f(name);
  }

  test('changedOnDisk: the same bytes written again are no change; other bytes are', () async {
    final p = await write(show());
    final d = ShowDisk()..remember(p);
    expect(d.changedOnDisk(), isFalse);
    final text = await File(p).readAsString();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await File(p).writeAsString(text);
    expect(d.changedOnDisk(), isFalse, reason: 'touched, not changed');
    await write(show(items: const [ShowItem(id: 'a', film: 'film0.mkv')]));
    expect(d.changedOnDisk(), isTrue);
    d.remember(p);
    expect(d.changedOnDisk(), isFalse);
    expect(ShowDisk.asidePath(r'D:\shows\day1.show.json', DateTime(2026, 11, 21, 14, 35, 12)), r'D:\shows\day1.show.player-143512.json');
  });

  test("the edit writer never writes over a newer file: the player's version goes next to it, the operator is told", () async {
    final p = await write(show());
    final disk = ShowDisk()..remember(p);
    final problems = <Msg>[];
    final w = ShowEditWriter(path: () => p, onProblem: problems.add, disk: disk, now: () => DateTime(2026, 11, 21, 14, 40, 5));
    const edited = ShowEvent(ShowEvent.edited, item: 0, data: {'key': 'sub_bottom', 'value': {'file': null, 'delay_s': 0.3, 'on': true}});
    // not changed on the disk: written into the file, and the file is known again
    w.add(edited, show());
    await w.flush();
    expect(problems, isEmpty);
    expect((ShowFile.readRawSync(p)['items']! as List).first, containsPair('sub_bottom', containsPair('delay_s', 0.3)));
    expect(disk.changedOnDisk(), isFalse, reason: "the player's own write");
    // another tool writes the file: the next edit goes aside
    final other = show(items: const [ShowItem(id: 'a', film: 'film0.mkv'), ShowItem(id: 'b', film: 'film1.mkv'), ShowItem(id: 'c', film: 'film2.mkv')]);
    await write(other);
    final otherText = await File(p).readAsString();
    w.add(const ShowEvent(ShowEvent.edited, item: 0, data: {'key': 'in_s', 'value': 12.5}), show());
    await w.flush();
    expect(await File(p).readAsString(), otherText, reason: 'the newer file is untouched');
    final aside = f('day1.show.player-144005.json');
    expect(File(aside).existsSync(), isTrue);
    final mine = jsonDecode(await File(aside).readAsString()) as Map<String, Object?>;
    expect((mine['items']! as List).first, containsPair('in_s', 12.5));
    expect(mine['items'], hasLength(2), reason: 'the file the player knew, with its change');
    expect(problems.single.code, 'show.disk_changed_aside');
    expect(problems.single.en, contains('day1.show.player-144005.json'));
  });

  test('reloadWhileLoaded: the film on the projector keeps its item; gone or another film: refused; outputs wait', () {
    final now = show();
    expect(reloadWhileLoaded(now, show(items: const [ShowItem(id: 'b', film: 'film1.mkv')]), loadedId: 'a').refused?.code,
        'show.reload_item_gone');
    expect(reloadWhileLoaded(now, show(items: const [ShowItem(id: 'a', film: 'film2.mkv')]), loadedId: 'a').refused?.code,
        'show.reload_film_changed');
    final card = show(audio: const AudioConfig(output: AudioOutput.none, channels: 8));
    final r = reloadWhileLoaded(now, card, loadedId: 'a');
    expect(r.refused, isNull);
    expect(r.outputsKept, isTrue);
    expect(r.show!.audio.channels, 4, reason: 'never another output under a film');
    final free = reloadWhileLoaded(now, card);
    expect(free.show!.audio.channels, 8, reason: 'nothing loaded: the file as it is');
    expect(free.outputsKept, isFalse);
  });

  test('a reload during play: the film, its position and mpv untouched; the rest from the file; subtitles live, sound for Apply now',
      () async {
    final mpv = FakeMpv()..durations[f('film0.mkv')] = 600;
    final ipc = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
    final events = <ShowEvent>[];
    final engine = ShowEngine(
        show: show(), audioCheckTimeout: const Duration(milliseconds: 300), subtitles: SubtitlePreparer(cacheDir: f('cache')));
    engine.events.listen(events.add);
    await engine.bind(ipc, reattached: false);
    await settle();
    try {
      await engine.cue(0);
      await waitFor(() => events.any((e) => e.type == ShowEvent.audioCheck));
      await engine.playPause();
      await settle();
      mpv.advance(30);
      await settle();
      final n = mpv.commands.length;
      // the playlists session's file: a new item, the next film's end action, the playing film with a top subtitle file
      // and another hall language
      final file = show(extra: {'hall_language': 'eng'}, items: const [
        ShowItem(id: 'a', film: 'film0.mkv', subtitles: ['a.en.srt'], subBottom: SubTrack.none, subTop: SubTrack(file: 0)),
        ShowItem(id: 'n', film: 'film2.mkv'),
        ShowItem(id: 'b', film: 'film1.mkv', endAction: EndAction.black),
      ]);
      final plan = reloadWhileLoaded(engine.show, file, loadedId: engine.state.item?.id);
      await engine.applyEdit(plan.show!);
      await waitFor(() => events.any((e) => e.type == ShowEvent.subsApplied));
      final sent = mpv.commands.skip(n).map((c) => c.isEmpty ? '' : '${c[0]}').toSet();
      expect(sent.intersection({'loadfile', 'stop', 'seek'}), isEmpty, reason: 'the film is never loaded again, stopped or moved');
      expect(mpv.playing, isTrue);
      expect(engine.state.itemIndex, 0);
      expect(engine.state.position, closeTo(30, 0.01));
      expect([for (final it in engine.show.items) it.id], ['a', 'n', 'b']);
      expect(engine.show.items[2].endAction, EndAction.black);
      expect(mpv.props['secondary-sid'], isA<int>(), reason: 'the top file shows at once (A)');
      expect(engine.state.soundChanged, isTrue, reason: 'the hall language waits for Apply now (C)');
    } finally {
      await engine.dispose();
      await ipc.close();
    }
  });
}
