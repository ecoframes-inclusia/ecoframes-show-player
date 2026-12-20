// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:player_core/player_core.dart';

/// The playlist's poster thumbnails (P5): the pictures known so far, by the film's resolved path.
/// [fill] reads the cached ones and, while [mayGrab] says so (no film loaded), has the missing ones
/// grabbed, one film at a time.
class ThumbController extends ChangeNotifier {
  ThumbController({this.maker});

  /// Null: no grabbing (tests, --smoke); pictures come from [put].
  final ThumbnailMaker? maker;
  final _bytes = <String, Uint8List>{};

  /// 0.39.0 (P12f): the films whose picture is their cover (not a grabbed frame).
  final _covers = <String>{};

  /// 0.39.0 (P12f): ffmpeg for the covers (null: frames only).
  String? ffmpeg;
  bool _running = false;
  List<String>? _again;

  Uint8List? of(String film) => _bytes[film];

  void put(String film, Uint8List bytes) {
    _bytes[film] = bytes;
    notifyListeners();
  }

  /// The pictures of [films]: cached ones at once; missing ones grabbed while [mayGrab] is true (it
  /// is asked before each grab; a film loaded meanwhile stops the round, the next call goes on).
  /// 0.39.0 (P12f): [covers] by film: its poster beside it or its own cover stream (film metadata), used in place of
  /// a grabbed frame (a frame already shown gives way to the cover).
  Future<void> fill(List<String> films, bool Function() mayGrab, {Map<String, ({String? poster, int? stream})> covers = const {}}) async {
    final m = maker;
    if (m == null) return;
    if (_running) {
      _again = films;
      return;
    }
    _running = true;
    try {
      for (final f in films) {
        final cv = covers[f];
        if (cv != null && !_covers.contains(f) && mayGrab()) {
          final path = await m.cover(f, poster: cv.poster, stream: cv.stream, ffmpeg: ffmpeg);
          if (path != null) {
            try {
              _bytes[f] = await File(path).readAsBytes();
              _covers.add(f);
              notifyListeners();
              continue;
            } on FileSystemException {
              // gone meanwhile: the frame below
            }
          }
        }
        if (_bytes.containsKey(f)) continue;
        var path = m.cached(f);
        if (path == null) {
          if (!mayGrab()) continue;
          path = await m.thumbnail(f);
        }
        if (path == null) continue;
        try {
          _bytes[f] = await File(path).readAsBytes();
          notifyListeners();
        } on FileSystemException {
          // gone meanwhile: tried again next time
        }
      }
    } finally {
      _running = false;
    }
    final again = _again;
    _again = null;
    if (again != null) await fill(again, mayGrab);
  }
}
