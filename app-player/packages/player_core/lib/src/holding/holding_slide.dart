// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The holding slide (P4, the design notes of the player "The holding slide"): the holding picture made from a
/// template when the show asks for it (`holding_slide` in the show file): the show's title, the next
/// film and its time, the audience Wi-Fi and the app link as QR codes (the kit's `info.venue`,
/// ADR-0012), and the line about phones, in Greek and English. Made again when what it says
/// changes, written as a PNG that mpv shows as the holding picture. A fixed `holding_picture` stays
/// possible (no `holding_slide`, or `"on": false`).
///
/// The core decides what the slide says and when it is made again; drawing it is the app's
/// ([SlideRenderer], Flutter's canvas), so this file stays pure Dart.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:qr/qr.dart';

import '../engine/player_state.dart';
import '../kit/kit_client.dart';
import '../msg.dart';
import '../schedule/scheduler.dart';
import '../text/caps.dart';
import '../time/athens.dart';
import '../util/atomic_file.dart';
import 'slide_config.dart';
import 'slide_look.dart';

export 'slide_config.dart';
export 'slide_look.dart';

/// A QR code's modules: [dark] row by row, [size] x [size], without the quiet zone.
class QrMatrix {
  const QrMatrix(this.size, this.dark, this.data);

  final int size;
  final List<bool> dark;

  /// What it encodes.
  final String data;

  bool isDark(int row, int col) => dark[row * size + col];

  /// Medium error correction (15 %): read from the back of a hall on a projected picture.
  factory QrMatrix.encode(String data) {
    final img = QrImage(QrCode(payload: QrPayload.fromString(data), errorCorrectLevel: QrErrorCorrectLevel.medium));
    final n = img.moduleCount;
    return QrMatrix(n, [for (var r = 0; r < n; r++) for (var c = 0; c < n; c++) img.isDark(r, c)], data);
  }
}

/// The Wi-Fi join code of an open network (ADR-0012, the seat cards' `WIFI:T:nopass;S:...;;`): a
/// backslash before `\ ; , : "` (the ZXing convention that Android and iOS cameras read).
String wifiQrPayload(String ssid) =>
    'WIFI:T:nopass;S:${ssid.split('').map((c) => '\\;,:"'.contains(c) ? '\\$c' : c).join()};;';

/// The next film for the slide: its title and, for a timed start, its time.
class SlideNext {
  const SlideNext({required this.id, required this.title, this.time, this.cover});

  final String id;
  final String title;

  /// Athens time, `21:00`; null without a start time.
  final String? time;

  /// 0.39.0 (P12f): the film's cover beside its title (a poster, its own cover), when it has one.
  final SlideCover? cover;

  SlideNext withCover(SlideCover? c) => SlideNext(id: id, title: title, time: time, cover: c);
}

/// 0.39.0 (P12f): a cover for the slide: [width] x [height] RGBA pixels (ffmpeg's `rawvideo`, the picture fitted
/// and centred on a transparent box), [key] naming it (the same key, the same picture).
class SlideCover {
  const SlideCover({required this.width, required this.height, required this.rgba, required this.key});

  /// The box on the slide's 1920 x 1080 layout: a poster's 2:3.
  static const boxWidth = 300, boxHeight = 450;

  final int width;
  final int height;
  final Uint8List rgba;
  final String key;
}

/// Everything the slide shows; equal contents make the same picture (so it is made only when one
/// of them changes).
class HoldingSlideContent {
  HoldingSlideContent({
    required this.title,
    required this.venueName,
    required this.wifiName,
    required this.appUrl,
    required this.next,
    required this.width,
    required this.height,
    this.style = SlideStyle.standard,
  })  : wifiQr = QrMatrix.encode(wifiQrPayload(wifiName)),
        appQr = QrMatrix.encode(appUrl);

  /// ADR-0012's defaults, used until the kit has been heard.
  static const defaultWifiName = 'Cinema Wi-Fi';
  static const defaultVenueName = 'EcoFrames';
  static const defaultUrl = 'http://ecoframes.gr';

  final String title;
  final String venueName;
  final String wifiName;
  final String appUrl;
  final SlideNext? next;
  final int width;
  final int height;
  final QrMatrix wifiQr;
  final QrMatrix appQr;

  /// 0.44.0 (P12m): the festival's look (the player's own by default).
  final SlideStyle style;

  // The fixed lines, Greek first (the festival's language), then English.
  static const nextEl = 'Επόμενη ταινία';
  static const nextEn = 'Next film';
  static const atEl = 'στις';
  static const atEn = 'at';
  String get wifiEl => '1. Συνδεθείτε στο Wi-Fi «$wifiName» (χωρίς κωδικό)';
  String get wifiEn => '1. Join the Wi-Fi “$wifiName” (no password)';
  String get appEl => '2. Η εφαρμογή ακρόασης: ${shortUrl(appUrl)}';
  String get appEn => '2. The listening app: ${shortUrl(appUrl)}';
  static const phonesEl = 'Κινητά ανοιχτά, στο αθόρυβο, με χαμηλή φωτεινότητα οθόνης';
  static const phonesEn = 'Phones on, on silent, screens dimmed';

  /// The address without `http://` and a trailing slash, as people type it.
  /// Capitals as Greek prints them ([printCaps]: no accent on a capital, "Σινέ Θησείο" -> "ΣΙΝΕ ΘΗΣΕΙΟ";
  /// a dialytika where the accent kept two vowels apart, "Μάιος" -> "ΜΑΪΟΣ"). Latin text as
  /// [String.toUpperCase].
  static String caps(String s) => printCaps(s);

  static String shortUrl(String url) => url.replaceFirst(RegExp(r'^https?://'), '').replaceFirst(RegExp(r'/$'), '');

  /// What decides the picture: the same key, the same PNG.
  String get key => sha256
      .convert(utf8.encode(jsonEncode([
        title, venueName, wifiName, appUrl, next?.title, next?.time, next?.cover?.key, width, height, _template, //
        if (!style.isStandard) style.key,
      ])))
      .toString();

  /// Changes when the drawing changes (a new app version may draw it otherwise).
  static const _template = 'slide-1';

  Map<String, Object?> toLog() => {
        'title': title,
        'venue': venueName,
        'wifi': wifiName,
        'url': appUrl,
        'next': next?.title,
        'next_id': next?.id,
        'time': next?.time,
        if (next?.cover != null) 'cover': true,
        if (!style.isStandard) 'look': style.toLog(),
      };

  /// What the slide says now: [config] over the kit's [venue] over ADR-0012's defaults; the next
  /// film from [state] and the timed starts ([starts]).
  factory HoldingSlideContent.of({
    required HoldingSlideConfig config,
    required PlayerState state,
    required List<TimedStart> starts,
    KitVenue? venue,
    SlideCover? Function(String itemId)? coverOf,
    SlideStyle style = SlideStyle.standard,
  }) =>
      HoldingSlideContent(
        title: config.title ?? (state.show.title.isEmpty ? (config.venueName ?? venue?.name ?? defaultVenueName) : state.show.title),
        venueName: config.venueName ?? venue?.name ?? defaultVenueName,
        wifiName: config.wifiName ?? venue?.wifiName ?? defaultWifiName,
        appUrl: config.appUrl ?? venue?.url ?? defaultUrl,
        next: _withCover(nextFilm(state, starts), config.nextCover ? coverOf : null),
        width: config.width,
        height: config.height,
        style: style,
      );

  static SlideNext? _withCover(SlideNext? n, SlideCover? Function(String)? coverOf) =>
      n == null || coverOf == null ? n : n.withCover(coverOf(n.id));

  /// The next film: the earliest timed start still to come (waiting, armed, due, ...); else the
  /// item after the one played last (what Next plays: it changes only when a film is played, never
  /// with the selection). Null when there is none.
  static SlideNext? nextFilm(PlayerState state, List<TimedStart> starts) {
    const ahead = {StartStatus.waiting, StartStatus.blocked, StartStatus.armed, StartStatus.due, StartStatus.disarmed, StartStatus.failed};
    final timed = [for (final t in starts) if (ahead.contains(t.status)) t]..sort((a, b) => a.planned.compareTo(b.planned));
    if (timed.isNotEmpty) {
      final t = timed.first;
      final i = state.show.items.indexWhere((it) => it.id == t.id);
      if (i >= 0) {
        final hm = AthensTime(t.planned).hms.substring(0, 5);
        return SlideNext(id: t.id, title: state.show.items[i].displayTitle, time: hm);
      }
    }
    var n = state.nextIndex;
    // P11c: an intermission item is not a film: the film after it.
    while (n != null && n < state.show.items.length && state.show.items[n].isIntermission) {
      n = n + 1 < state.show.items.length ? n + 1 : null;
    }
    if (n == null) return null;
    final it = state.show.items[n];
    return SlideNext(id: it.id, title: it.displayTitle);
  }
}

/// Draws [HoldingSlideContent] as a PNG (the app: Flutter's canvas).
abstract interface class SlideRenderer {
  Future<Uint8List> render(HoldingSlideContent content);
}

/// Makes the slide when its content changes and hands mpv the new file: `slide-<key>.png` in [dir]
/// (written atomically; the last few kept, so the one on the projector is never deleted under it).
class HoldingSlideMaker {
  HoldingSlideMaker({required this.dir, required this.renderer, required this.onPicture, this.log, this.onProblem, this.keep = 3});

  static const prefix = slidePrefix;

  final String dir;
  final SlideRenderer renderer;

  /// The new picture's path (null: no slide, the show's own holding picture).
  final Future<void> Function(String? path) onPicture;
  final void Function(String type, Map<String, Object?> data)? log;
  final void Function(Msg problem)? onProblem;
  final int keep;

  String? _key;
  String? _path;
  HoldingSlideContent? _want;
  var _busy = false;
  final _done = <Completer<void>>[];

  /// The picture made last (null = none).
  String? get path => _path;

  /// True when [path] is a slide this maker writes (a restarted app sees it in mpv).
  static bool isSlide(String path) => isSlidePath(path);

  /// The slide should say [c]; null = no slide. Made at once when it differs from the last one; a
  /// change while one is being made is made after it (only the latest).
  Future<void> update(HoldingSlideContent? c) {
    if (c == null) {
      _want = null;
      if (_key == null) return Future.value();
      _key = null;
      _path = null;
      return onPicture(null);
    }
    if (c.key == _key && !_busy) return Future.value();
    _want = c;
    final done = Completer<void>();
    _done.add(done);
    if (!_busy) unawaited(_run());
    return done.future;
  }

  Future<void> _run() async {
    _busy = true;
    try {
      while (_want != null && _want!.key != _key) {
        final c = _want!;
        try {
          final png = await renderer.render(c);
          final p = '$dir${Platform.pathSeparator}$prefix${c.key.substring(0, 16)}.png';
          await Directory(dir).create(recursive: true);
          await writeBytesAtomic(p, png);
          _key = c.key;
          _path = p;
          log?.call('holding_slide', {...c.toLog(), 'path': p, 'bytes': png.length});
          await onPicture(p);
          _prune(p);
        } catch (e) {
          _key = c.key; // not again for the same content
          onProblem?.call(Msg('slide.failed', 'The holding slide could not be made: $e', {'error': '$e'}));
          log?.call('holding_slide_failed', {...c.toLog(), 'error': '$e'});
        }
      }
    } finally {
      _busy = false;
      for (final d in _done) {
        if (!d.isCompleted) d.complete();
      }
      _done.clear();
    }
  }

  /// The slides this maker wrote, oldest first (0.46.0: the order of writing, not the file times: on an exFAT
  /// folder two slides written within its timestamp step looked the same age and the wrong one could go).
  final _written = <String>[];

  /// Keeps the newest [keep] slides: this run's by the order they were written, an earlier run's by their file times
  /// (older than any of this run's).
  void _prune(String current) {
    _written
      ..remove(current)
      ..add(current);
    int rank(File f) => _written.indexOf(f.path);
    try {
      final files = Directory(dir)
          .listSync()
          .whereType<File>()
          .where((f) => isSlide(f.path) && f.path != current)
          .toList()
        ..sort((a, b) {
          final ra = rank(a), rb = rank(b);
          if (ra != rb) return rb.compareTo(ra);
          return b.statSync().modified.compareTo(a.statSync().modified);
        });
      for (final f in files.skip(keep - 1)) {
        f.deleteSync();
        _written.remove(f.path);
      }
    } catch (_) {
      // old slides are only clutter
    }
  }
}
