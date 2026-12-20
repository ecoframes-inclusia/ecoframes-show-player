// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

void main() {
  const show = Show(items: [
    ShowItem(id: 'opening', film: 'o.mkv', title: 'Opening'),
    ShowItem(id: 'main', film: 'm.mkv', title: 'The River Remembers'),
  ]);
  const path = r'D:\shows\day1.show.json';
  final now = DateTime.utc(2026, 10, 1, 19, 0);
  String t(int minAgo) => now.subtract(Duration(minutes: minAgo)).toIso8601String();
  Map<String, Object?> open() => {'type': 'show_open', 'path': path, 't': t(120)};

  ResumePoint? point(List<Map<String, Object?>> lines) => ResumePoint.fromLog(lines, show: show, showPath: path, now: now);

  test('the last logged position of a running film', () {
    final p = point([
      open(),
      {'type': 'started', 'id': 'main', 'item': 1, 'position': 0, 't': t(70)},
      {'type': 'position', 'id': 'main', 'item': 1, 'position': 3600.0, 't': t(10)},
      {'type': 'position', 'id': 'main', 'item': 1, 'position': 4364.7, 't': t(9)},
      {'type': 'kit', 'online': true, 't': t(9)},
      {'type': 'app_start', 't': t(1)},
    ])!;
    expect([p.index, p.id, p.title, p.position], [1, 'main', 'The River Remembers', 4364.7]);
  });

  test('mpv lost: the position it had; paused and blackout lines count too', () {
    expect(point([open(), {'type': 'engine_lost', 'id': 'opening', 'position': 61.5, 't': t(2)}])!.position, 61.5);
    expect(point([open(), {'type': 'paused', 'id': 'opening', 'position': 30.0, 't': t(2)}])!.position, 30.0);
    expect(point([
      open(),
      {'type': 'position', 'id': 'opening', 'position': 20.0, 't': t(3)},
      {'type': 'blackout', 'on': true, 'position': null, 't': t(2)},
    ])!.position, 20.0, reason: 'a blackout without a film position is skipped');
  });

  test('nothing to resume: the film ended, was stopped, the offer was declined, or nothing ran since the show opened', () {
    final running = {'type': 'position', 'id': 'main', 'position': 100.0, 't': t(5)};
    for (final last in ['ended', 'stopped', 'holding', 'cued', 'armed', 'resume_declined']) {
      expect(point([open(), running, {'type': last, 'id': 'main', 't': t(4)}]), isNull, reason: last);
    }
    expect(point([running, open()]), isNull);
    expect(point([]), isNull);
  });

  test('too old (over 30 min), another show file, an item no longer in the show: no offer', () {
    expect(point([open(), {'type': 'position', 'id': 'main', 'position': 100.0, 't': t(31)}]), isNull);
    expect(
        ResumePoint.fromLog([open(), {'type': 'position', 'id': 'main', 'position': 100.0, 't': t(5)}],
            show: show, showPath: r'D:\other.show.json', now: now),
        isNull);
    expect(point([open(), {'type': 'position', 'id': 'gone', 'position': 100.0, 't': t(5)}]), isNull);
  });

  test('resumed but stopped again before it played: the resume position', () {
    expect(point([open(), {'type': 'resume', 'id': 'main', 'position': 4364.7, 't': t(3)}])!.position, 4364.7);
  });
}
