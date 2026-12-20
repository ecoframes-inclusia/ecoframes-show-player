// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'dart:async';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;
  late String film;
  final sep = Platform.pathSeparator;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('thumbs-');
    film = '${dir.path}${sep}film.mkv';
    await File(film).writeAsBytes(List.filled(1000, 7));
  });
  tearDown(() => dir.delete(recursive: true));

  /// A stand-in for mpv: writes a "JPEG" where --vo-image-outdir says, counts its runs.
  ThumbProcess fakeMpv(List<List<String>> runs, {bool write = true, int code = 0, bool hang = false}) =>
      (exe, args, timeout) async {
        runs.add(args);
        if (hang) return null;
        final out = args.firstWhere((a) => a.startsWith('--vo-image-outdir=')).split('=').last;
        if (write) await File('$out${sep}00000001.jpg').writeAsBytes([0xFF, 0xD8, 0xFF, 0xD9]);
        return code;
      };

  test("mpv's arguments: one frame 10 % in, no sound, no window, no IPC pipe, no scripts, scaled", () {
    final m = ThumbnailMaker(mpvPath: 'mpv', dir: dir.path, width: 256);
    final a = m.args(film, 'OUT');
    for (final x in ['--no-config', '--audio=no', '--vo=image', '--frames=1', '--start=10%', '--input-ipc-server=', '--load-scripts=no', '--osc=no', '--vf=scale=256:-2', '--vo-image-outdir=OUT']) {
      expect(a, contains(x));
    }
    expect(a.sublist(a.length - 2), ['--', film], reason: 'a film name starting with - is still a file');
  });

  test('grabbed once, then from the cache', () async {
    final runs = <List<String>>[];
    final m = ThumbnailMaker(mpvPath: 'mpv', dir: '${dir.path}${sep}thumbs', process: fakeMpv(runs));
    final p = await m.thumbnail(film);
    expect(p, isNotNull);
    expect(File(p!).readAsBytesSync(), [0xFF, 0xD8, 0xFF, 0xD9]);
    expect(await m.thumbnail(film), p);
    expect(m.cached(film), p);
    expect(runs, hasLength(1));
    expect(Directory('${dir.path}${sep}thumbs').listSync().whereType<Directory>(), isEmpty, reason: 'its work folder removed');
  });

  test('a changed film (size or date) gets a new picture', () async {
    final runs = <List<String>>[];
    final m = ThumbnailMaker(mpvPath: 'mpv', dir: dir.path, process: fakeMpv(runs));
    final k1 = ThumbnailMaker.keyOf(film);
    await m.thumbnail(film);
    await File(film).writeAsBytes(List.filled(2000, 1));
    expect(ThumbnailMaker.keyOf(film), isNot(k1));
    expect(m.cached(film), isNull);
    await m.thumbnail(film);
    expect(runs, hasLength(2));
  });

  test('no picture: the reason kept, not tried again this run; a missing film; a hung mpv', () async {
    final runs = <List<String>>[];
    final m = ThumbnailMaker(mpvPath: 'mpv', dir: dir.path, process: fakeMpv(runs, write: false, code: 2));
    expect(await m.thumbnail(film), isNull);
    expect(m.failed[film], contains('no picture (exit code 2)'));
    expect(await m.thumbnail(film), isNull);
    expect(runs, hasLength(1));
    expect(await m.thumbnail('${dir.path}${sep}gone.mkv'), isNull);
    expect(m.failed['${dir.path}${sep}gone.mkv'], 'not found');
    final hung = ThumbnailMaker(mpvPath: 'mpv', dir: dir.path, timeout: const Duration(seconds: 1), process: fakeMpv([], hang: true));
    expect(await hung.thumbnail(film), isNull);
    expect(hung.failed[film], contains('longer than 1 s'));
  });

  test('the show log hands every line to its listeners as it writes it', () async {
    final log = ShowLog(dir: dir.path, clocks: SystemClocks())..open(const ShowDate(2026, 10, 1));
    final got = <Map<String, Object?>>[];
    final sub = log.lines.listen(got.add);
    log.write('started', {'title': 'Opening'});
    await Future<void>.delayed(Duration.zero);
    expect(got.single['type'], 'started');
    expect(got.single['title'], 'Opening');
    expect(got.single['local'], isA<String>());
    await sub.cancel();
  });
}
