// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The engine and the playlist editor (P3b): edits matched by item id, the lock's rules, the loaded
/// film's out point and the lead after an edit, on the fake mpv.
library;

import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/fake_mpv.dart';

void main() {
  late Directory dir;
  late FakeMpv mpv;
  late MpvIpc ipc;
  late ShowEngine engine;
  final events = <ShowEvent>[];
  final sep = Platform.pathSeparator;

  String f(String name) => '${dir.path}$sep$name';

  Show show([List<ShowItem>? items]) => Show(
        title: 'test',
        audio: const AudioConfig(output: AudioOutput.none, channels: 4),
        sync: const SyncConfig(presentationMs: 500, projectorLagMs: 60),
        holdingPicture: 'holding.png',
        baseDir: dir.path,
        items: items ??
            const [
              ShowItem(id: 'a', film: 'film0.mkv'),
              ShowItem(id: 'b', film: 'film1.mkv', endAction: EndAction.hold),
              ShowItem(id: 'c', film: 'film2.mkv'),
            ],
      );

  /// The show with its items in the order of [ids] (new ones get film0.mkv).
  Show reordered(List<String> ids) {
    final s = engine.show;
    return s.copyWith(items: [
      for (final id in ids) s.items.where((it) => it.id == id).firstOrNull ?? ShowItem(id: id, film: 'film0.mkv'),
    ]);
  }

  Future<void> start() async {
    engine = ShowEngine(show: show(), audioCheckTimeout: const Duration(milliseconds: 300));
    events.clear();
    engine.events.listen(events.add);
    await engine.bind(ipc, reattached: false);
    await settle();
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('engine_edit_test');
    for (final n in ['film0.mkv', 'film1.mkv', 'film2.mkv', 'holding.png']) {
      await File(f(n)).writeAsString('x');
    }
    mpv = FakeMpv();
    ipc = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
  });
  tearDown(() async {
    await engine.dispose();
    await ipc.close();
    await dir.delete(recursive: true);
  });

  test('the loaded, selected and last played items follow their ids; mpv remembers the new index', () async {
    await start();
    await engine.cue(1);
    await settle(20);
    expect(engine.state.itemIndex, 1);
    await engine.applyEdit(reordered(['new', 'c', 'a', 'b']));
    await settle();
    final s = engine.state;
    expect(s.itemIndex, 3);
    expect(s.item!.id, 'b');
    expect(s.selected, 3);
    expect(s.lastPlayed, 3);
    expect(s.nextIndex, isNull, reason: 'b is the last item now');
    expect(mpv.props['user-data/ecoframes/item'], '3');
    await engine.applyEdit(reordered(['b', 'a']));
    expect(engine.state.itemIndex, 0);
    expect(engine.state.nextIndex, 1);
  });

  test('a removed selection stays at its place in the list', () async {
    await start();
    engine.select(2);
    await engine.applyEdit(reordered(['a', 'b']));
    expect(engine.state.selected, 1);
    await engine.applyEdit(reordered([]));
    expect(engine.state.selected, 0);
  });

  test('the lock: the loaded film is not removed, keeps its film and its place; the outputs stay', () async {
    await start();
    await engine.cue(1);
    await settle(20);
    expect(engine.state.locked, isTrue);
    String refusal(ShowEdit e) {
      try {
        engine.checkEdit(e);
        return 'allowed';
      } on EngineRefused catch (r) {
        return r.reason;
      }
    }

    expect(refusal(const RemoveItem('b')), contains('cannot be removed'));
    expect(refusal(EditItem('b', {'film': f('film2.mkv')})), contains('film cannot change'));
    expect(refusal(const MoveItem('b', 0)), startsWith('OUTPUT LOCKED'));
    expect(refusal(const EditSettings({'projector': {'screen': 2}})), startsWith('OUTPUT LOCKED'));
    expect(refusal(const EditSettings({'audio': {'channels': 8}})), startsWith('OUTPUT LOCKED'));
    // Everything else can change during the show.
    expect(refusal(const RemoveItem('c')), 'allowed');
    expect(refusal(const MoveItem('c', 0)), 'allowed');
    expect(refusal(EditItem('b', {'title': 'New', 'end_action': 'black', 'start_at': '22:00'})), 'allowed');
    expect(refusal(EditItem('c', {'film': f('film0.mkv')})), 'allowed');
    expect(refusal(const AddFilms(['x.mkv'], at: 0)), 'allowed');
    expect(refusal(const EditSettings({'title': 'x', 'sync': {'presentation_ms': 0}})), 'allowed');
    // 0.50.0 (P16, item 23e): an undo is checked as the edit it reverses
    expect(refusal(const RestoreItems(top: {'projector': {'screen': 1}})), startsWith('OUTPUT LOCKED'));
    expect(refusal(const RestoreItems(top: {'audio': {'channels': 4}})), startsWith('OUTPUT LOCKED'));
    expect(refusal(const RestoreItems(top: {'title': 'Day 1'})), 'allowed');
    expect(refusal(const RestoreItems(order: ['a', 'c', 'b'])), startsWith('OUTPUT LOCKED'), reason: 'b would move');
    expect(refusal(const RestoreItems(order: ['a', 'b', 'c'])), 'allowed', reason: 'b keeps its place');
    // The engine itself never loses the loaded film.
    await expectLater(engine.applyEdit(reordered(['a', 'c'])), throwsA(isA<EngineRefused>()));
    final other = engine.show.withItem(1, const ShowItem(id: 'b', film: 'film2.mkv'));
    await expectLater(engine.applyEdit(other), throwsA(isA<EngineRefused>()));
    expect(engine.state.itemIndex, 1, reason: 'nothing changed');
  });

  test('a film held on its last frame: not locked, it can move but stays in the list', () async {
    await start();
    await engine.cue(1);
    await settle(20);
    await engine.play();
    await settle();
    mpv.advance(11);
    await settle(20);
    expect(engine.state.ended, isTrue);
    expect(engine.state.locked, isFalse);
    expect(() => engine.checkEdit(const MoveItem('b', 0)), returnsNormally);
    expect(() => engine.checkEdit(const RemoveItem('b')), throwsA(isA<EngineRefused>()));
  });

  test('an armed film: the same rules; GO starts it after an edit renumbered it', () async {
    await start();
    await engine.arm(1);
    await settle(20);
    expect(() => engine.checkEdit(const RemoveItem('b')), throwsA(isA<EngineRefused>().having((e) => e.reason, 'reason', contains('armed'))));
    await engine.applyEdit(reordered(['b', 'a', 'c']));
    expect(engine.state.armedIndex, 0);
    expect(mpv.props['user-data/ecoframes/armed'], '0');
    await engine.go();
    await settle(10);
    expect(engine.state.started, isTrue);
    expect(events.where((e) => e.type == ShowEvent.started).single.item, 0);
  });

  test('the loaded film\'s new out point reaches mpv at once; a new sync gives the next film its lead', () async {
    await start();
    await engine.cue(0);
    await settle(20);
    final item = engine.show.items[0].copyWith(outS: 8.0);
    await engine.applyEdit(engine.show.withItem(0, item));
    await settle();
    expect(mpv.props['end'], '8');
    expect(engine.state.outActive, 8.0);
    final s = engine.show;
    await engine.applyEdit(Show(
      title: s.title,
      audio: s.audio,
      sync: const SyncConfig(presentationMs: 1000, projectorLagMs: 60),
      holdingPicture: s.holdingPicture,
      baseDir: s.baseDir,
      items: s.items,
    ));
    expect(engine.state.lead.leadMs, 940);
    expect(engine.state.appliedLead?.leadMs, 440, reason: 'the film playing keeps its lead');
  });
}
