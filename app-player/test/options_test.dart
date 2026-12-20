// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:ecoframes_show_player/src/app/options.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the command line: --show, --rehearsal, --mpv, --smoke, --report', () {
    final o = AppOptions.parse(['--show', r'D:\day1.show.json', '--rehearsal', '--mpv', r'C:\mpv\mpv.exe']);
    expect(o.showPath, r'D:\day1.show.json');
    expect(o.rehearsal, isTrue);
    expect(o.mpvPath, r'C:\mpv\mpv.exe');
    expect(o.reportOf, isNull);
    expect(AppOptions.parse([r'D:\x.show.json']).showPath, r'D:\x.show.json');
    expect(AppOptions.parse(['--report', r'C:\logs\show-2026-10-01.jsonl']).reportOf, r'C:\logs\show-2026-10-01.jsonl');
    expect(AppOptions.parse(['--smoke']).smoke, isTrue);
    // P7: the festival package's check writes what the smoke start found.
    final s = AppOptions.parse(['--smoke', '--smoke-out', r'C:\t\smoke.json']);
    expect((s.smoke, s.smokeOut), (true, r'C:\t\smoke.json'));
    expect(AppOptions.parse(['--smoke']).smokeOut, isNull);
    // P11b: --source N opens item N (1 = the first) in the source viewer at start.
    expect(AppOptions.parse(['--source', '2']).sourceItem, 1);
    expect(AppOptions.parse(['--source', '0']).sourceItem, isNull);
    expect(AppOptions.parse(['--source', 'x']).sourceItem, isNull);
    expect(AppOptions.parse([]).sourceItem, isNull);
  });
}
