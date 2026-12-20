// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.21.0 (P11j): the automatic announcements' schedule (the design notes of the player "Version 0.21.0
/// (P11j)"), on a fake host and a fake clock: before a timed start (5 and 2 minutes, just before it),
/// in an intermission (its start with the time left, 15/10/5 minutes, 2 minutes, before the next film
/// is armed; again after its end moved), after the last film (waiting for the projector to be free),
/// each once, those too late left out with a note, nothing when the show's switches are off.
library;

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

const _lead = LeadInfo(leadMs: 0, tMs: 0, tFromHub: false, lagMs: 0);
const _show = Show(items: [
  ShowItem(id: 'a', film: 'a.mkv', title: 'A'),
  ShowItem(id: 'i', film: '', kind: ItemKind.intermission, intermission: IntermissionConfig()),
  ShowItem(id: 'b', film: 'b.mkv', title: 'B'),
  ShowItem(id: 'c', film: '', kind: ItemKind.intermission, intermission: IntermissionConfig()),
]);

class _Host implements AutoAnnounceHost {
  PlayerState st = const PlayerState(engine: EngineStatus(EngineHealth.ready), show: _show, lead: _lead);
  ScheduleView sv = ScheduleView.empty;
  final played = <(String, List<String>)>[];
  final notes = <Map<String, Object?>>[];
  Msg? refuse;

  @override
  PlayerState get state => st;
  @override
  ScheduleView get schedule => sv;

  @override
  Future<void> announce(String slot, List<String> lines) async {
    final r = refuse;
    if (r != null) throw EngineRefused.of(r);
    played.add((slot, lines));
  }

  @override
  double estimateS(List<String> lines) => 2.0 * lines.length;

  @override
  void note(Map<String, Object?> data) => notes.add(data);
}

void main() {
  late DateTime now;
  late _Host host;
  late AutoAnnouncer auto;
  setUp(() {
    now = DateTime.utc(2026, 10, 4, 18, 0);
    host = _Host();
    auto = AutoAnnouncer(host, clock: () => now);
  });

  TimedStart start(Duration remaining, {StartStatus status = StartStatus.armed}) => TimedStart(
      index: 0, id: 'a', title: 'A', planned: now.add(remaining), mode: StartMode.auto, status: status, remaining: remaining);

  Future<void> at(Duration remaining, AnnouncementsConfig c) async {
    // the start stays at its planned time; the clock moves
    final planned = host.sv.starts.isEmpty ? now.add(remaining) : host.sv.starts.first.planned;
    now = planned.subtract(remaining);
    host.sv = ScheduleView(starts: [
      TimedStart(index: 0, id: 'a', title: 'A', planned: planned, mode: StartMode.auto, status: StartStatus.armed, remaining: remaining)
    ]);
    await auto.tick(c);
  }

  group('before a timed start', () {
    const on = AnnouncementsConfig(beforeStart: true);

    test('5 minutes, 2 minutes and just before it; each once', () async {
      host.sv = ScheduleView(starts: [start(const Duration(minutes: 10))]);
      for (final s in [600, 301, 300, 290, 250, 121, 119, 100, 30, 15, 14, 13, 12, 5, 0]) {
        await at(Duration(seconds: s), on);
      }
      expect([for (final p in host.played) p.$1], ['pre_start_5min', 'pre_start_2min', 'pre_start_now']);
      expect([for (final p in host.played) p.$2], [['pre_start_5min'], ['pre_start_2min'], ['pre_start_now']]);
      expect(host.notes.where((n) => n['played'] == true).length, 3);
    });

    test('the "now" line ends about 10 s before the start: inside its length plus 3 to 12 s', () async {
      host.sv = ScheduleView(starts: [start(const Duration(seconds: 20))]);
      await at(const Duration(seconds: 15), on);
      expect(host.played, isEmpty, reason: 'its length 2 s + 12 s = 14 s: not yet');
      await at(const Duration(seconds: 13), on);
      expect(host.played.single.$1, 'pre_start_now');
    });

    test('opened late: the passed ones are left out with a note, the next one plays', () async {
      host.sv = ScheduleView(starts: [start(const Duration(minutes: 3))]);
      await at(const Duration(minutes: 3), on);
      expect(host.played, isEmpty);
      expect(host.notes.single, {'slot': 'pre_start_5min', 'played': false, 'reason': 'its moment had passed (180 s before the start)'});
      await at(const Duration(seconds: 115), on);
      expect(host.played.single.$1, 'pre_start_2min');
    });

    test('off in the show file: nothing; a start disarmed or missed: nothing', () async {
      host.sv = ScheduleView(starts: [start(const Duration(minutes: 5))]);
      await auto.tick(const AnnouncementsConfig());
      await auto.tick(const AnnouncementsConfig(intermission: true, end: true));
      expect(host.played, isEmpty);
      host.sv = ScheduleView(starts: [start(const Duration(minutes: 5), status: StartStatus.disarmed)]);
      await auto.tick(on);
      expect(host.played, isEmpty);
    });

    test('refused (a film plays): a note with the reason, not again', () async {
      host.refuse = const Msg('engine.announce_film', 'OUTPUT LOCKED: a film is loaded (X).');
      host.sv = ScheduleView(starts: [start(const Duration(minutes: 5))]);
      await auto.tick(on);
      await auto.tick(on);
      expect(host.played, isEmpty);
      expect(host.notes.single['played'], false);
      expect(host.notes.single['reason'], contains('OUTPUT LOCKED'));
    });

    test('another announcement plays: it waits for its end (inside its window)', () async {
      host.sv = ScheduleView(starts: [start(const Duration(minutes: 5))]);
      host.st = PlayerState(
          engine: const EngineStatus(EngineHealth.ready),
          show: _show,
          lead: _lead,
          announcement: AnnouncementView(
              announcement: const Announcement(id: 'x', lines: ['pre_welcome'], path: 'x.wav', durationS: 5, captions: []),
              startedUtc: now,
              nowUtc: now));
      await auto.tick(const AnnouncementsConfig(beforeStart: true));
      expect(host.played, isEmpty);
      host.st = PlayerState(engine: const EngineStatus(EngineHealth.ready), show: _show, lead: _lead);
      await auto.tick(const AnnouncementsConfig(beforeStart: true));
      expect(host.played.single.$1, 'pre_start_5min');
    });
  });

  group('in an intermission', () {
    const on = AnnouncementsConfig(intermission: true);
    late DateTime began;
    IntermissionView view({required int lengthS, DateTime? ends, int? next = 2}) => IntermissionView(
        title: 'Intermission',
        startedUtc: began,
        endsUtc: ends ?? began.add(Duration(seconds: lengthS)),
        nowUtc: now,
        lengthS: lengthS,
        nextIndex: next);
    void during(IntermissionView v) =>
        host.st = PlayerState(engine: const EngineStatus(EngineHealth.ready), show: _show, lead: _lead, intermission: v);
    Future<void> tickAt(int second, IntermissionView Function() v) async {
      now = began.add(Duration(seconds: second));
      during(v());
      await auto.tick(on);
    }

    test('15 minutes: its start says the 15 minutes; then 10, 5, 2 and the return just before the next film is armed', () async {
      began = now;
      for (var s = 0; s <= 900; s++) {
        await tickAt(s, () => view(lengthS: 900));
      }
      expect([for (final p in host.played) p.$2], [
        ['int_start', 'int_15min'],
        ['int_10min'],
        ['int_5min'],
        ['int_2min_return'],
        ['int_resume'],
      ]);
      expect(host.notes.where((n) => n['played'] == false), isEmpty);
    });

    test('8 minutes: the start alone (no round time), then 5, 2 and the return', () async {
      began = now;
      for (var s = 0; s <= 480; s += 1) {
        await tickAt(s, () => view(lengthS: 480));
      }
      expect([for (final p in host.played) p.$1], ['int_start', 'int_5min', 'int_2min_return', 'int_resume']);
    });

    test('nothing follows it (the end of the programme): no "the film continues now"', () async {
      began = now;
      for (var s = 0; s <= 60; s++) {
        await tickAt(s, () => view(lengthS: 60, next: null));
      }
      expect([for (final p in host.played) p.$1], ['int_start']);
    });

    test('the operator moves its end: the time lines come again at the new times', () async {
      began = now;
      for (var s = 0; s <= 200; s++) {
        await tickAt(s, () => view(lengthS: 300));
      }
      expect([for (final p in host.played) p.$1], ['int_start', 'int_2min_return']);
      final later = began.add(const Duration(seconds: 600));
      for (var s = 200; s <= 600; s++) {
        await tickAt(s, () => view(lengthS: 300, ends: later));
      }
      expect([for (final p in host.played) p.$1], ['int_start', 'int_2min_return', 'int_5min', 'int_2min_return', 'int_resume']);
    });

    test('the app opened in the middle of it: its start is left out with a note', () async {
      began = now.subtract(const Duration(minutes: 3));
      now = began.add(const Duration(minutes: 3));
      during(view(lengthS: 900));
      await auto.tick(on);
      expect(host.played, isEmpty);
      expect(host.notes.single['slot'], 'int_start');
    });
  });

  group('after the last film', () {
    const on = AnnouncementsConfig(end: true);

    test('the last film (not the last item) ends: thanks and belongings, a few seconds later; once', () async {
      auto.onEvent(const ShowEvent(ShowEvent.ended, item: 0), _show);
      await auto.tick(on);
      expect(host.played, isEmpty, reason: 'item 0 is not the last film');
      auto.onEvent(const ShowEvent(ShowEvent.ended, item: 2), _show);
      await auto.tick(on);
      expect(host.played, isEmpty, reason: 'the end action first');
      now = now.add(AutoAnnouncer.endDelay);
      await auto.tick(on);
      expect(host.played.single.$1, 'end');
      expect(host.played.single.$2, ['end_thanks', 'end_belongings']);
      now = now.add(const Duration(seconds: 5));
      await auto.tick(on);
      expect(host.played, hasLength(1));
    });

    test('its last frame held (a film loaded): it waits, then plays when the projector is free; gives up after 10 minutes', () async {
      auto.onEvent(const ShowEvent(ShowEvent.ended, item: 2), _show);
      host.refuse = const Msg('engine.announce_film', 'OUTPUT LOCKED');
      now = now.add(const Duration(seconds: 5));
      await auto.tick(on);
      await auto.tick(on);
      expect(host.played, isEmpty);
      expect(host.notes, isEmpty, reason: 'waiting is not a failure');
      host.refuse = null;
      now = now.add(const Duration(minutes: 1));
      await auto.tick(on);
      expect(host.played.single.$1, 'end');
      // Another last film that never frees the projector: given up with a note.
      final auto2 = AutoAnnouncer(host, clock: () => now);
      auto2.onEvent(const ShowEvent(ShowEvent.ended, item: 2), _show);
      host.refuse = const Msg('engine.announce_film', 'OUTPUT LOCKED');
      now = now.add(const Duration(minutes: 11));
      await auto2.tick(on);
      expect(host.notes.last['played'], false);
      expect('${host.notes.last['reason']}', contains('10 minutes'));
    });
  });
}
