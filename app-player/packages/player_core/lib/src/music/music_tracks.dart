// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The tracks of a local entry of the music list (P11h): a folder's audio files in name order, or an
/// M3U's lines (relative paths against the M3U's folder), and what is wrong with them.
library;

import 'dart:convert';
import 'dart:io';

import '../msg.dart';
import '../show/show_editing.dart' show musicExtensions;
import 'music_list.dart';

/// A folder's file the panel plays: the intermission's music files' kinds ([musicExtensions]).
bool isMusicFile(String path) {
  final dot = path.lastIndexOf('.');
  return dot > 0 && musicExtensions.contains(path.substring(dot + 1).toLowerCase());
}

/// A local entry's tracks: the files to play, and the M3U lines that were not found.
class MusicTracks {
  const MusicTracks(this.files, {this.missing = const [], this.problem});

  final List<String> files;
  final List<String> missing;

  /// Why there is nothing to play (no folder, an empty one, an unreadable M3U), or null.
  final Msg? problem;

  bool get playable => files.isNotEmpty;
}

/// [entry]'s location as a full path: absolute as written, else against [baseDir] (the list's folder).
String musicPath(MusicEntry entry, String baseDir) => resolveMusicPath(entry.location, baseDir);

String resolveMusicPath(String p, String baseDir) {
  if (_absolute(p)) return p;
  final sep = Platform.pathSeparator;
  final b = baseDir.endsWith('/') || baseDir.endsWith(r'\') ? baseDir.substring(0, baseDir.length - 1) : baseDir;
  return '$b$sep${p.replaceAll(Platform.isWindows ? '/' : r'\', sep)}';
}

bool _absolute(String p) =>
    p.startsWith('/') || p.startsWith(r'\\') || RegExp(r'^[A-Za-z]:[\\/]').hasMatch(p) || RegExp(r'^[a-z]+://').hasMatch(p);

/// The tracks of a folder or M3U [entry] (a stream has none). A folder's files in name order (its
/// subfolders too, each after the files above it); an M3U's entries in its order, URLs kept.
Future<MusicTracks> musicTracks(MusicEntry entry, String baseDir) async {
  final path = musicPath(entry, baseDir);
  switch (entry.kind) {
    case MusicKind.stream:
      return MusicTracks([entry.location]);
    case MusicKind.folder:
      final d = Directory(path);
      if (!await d.exists()) {
        return MusicTracks(const [], problem: Msg('music.folder_missing', 'The folder is not there yet: $path', {'path': path}));
      }
      final files = <String>[];
      try {
        await for (final f in d.list(recursive: true, followLinks: false)) {
          if (f is File && isMusicFile(f.path)) files.add(f.path);
        }
      } on FileSystemException catch (e) {
        return MusicTracks(const [], problem: Msg('music.folder_unreadable', 'The folder cannot be read: ${e.message}', {'path': path, 'error': e.message}));
      }
      files.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      if (files.isEmpty) {
        return MusicTracks(const [],
            problem: Msg('music.folder_empty', 'The folder has no music files yet (mp3, flac, ogg, opus, m4a, wav): $path', {'path': path}));
      }
      return MusicTracks(files);
    case MusicKind.playlist:
      final f = File(path);
      if (!await f.exists()) return MusicTracks(const [], problem: Msg('music.m3u_missing', 'The playlist file is not there: $path', {'path': path}));
      List<int> bytes;
      try {
        bytes = await f.readAsBytes();
      } on FileSystemException catch (e) {
        return MusicTracks(const [], problem: Msg('music.m3u_unreadable', 'The playlist cannot be read: ${e.message}', {'path': path, 'error': e.message}));
      }
      String text;
      try {
        text = utf8.decode(bytes);
      } on FormatException {
        // An M3U (not M3U8) in the Windows code page: read as Latin-1, as players do.
        text = latin1.decode(bytes);
      }
      final lines = parseM3u(text, f.parent.path);
      final files = <String>[], missing = <String>[];
      for (final l in lines) {
        if (RegExp(r'^[a-z]+://').hasMatch(l) || await File(l).exists()) {
          files.add(l);
        } else {
          missing.add(l);
        }
      }
      if (files.isEmpty) {
        return MusicTracks(const [], missing: missing, problem: Msg('music.m3u_empty', 'None of the playlist\'s files was found: $path', {'path': path}));
      }
      return MusicTracks(files, missing: missing);
  }
}

/// An M3U's entries: every line that is not empty or a `#` comment, a relative path made full against
/// [dir], a `file:///` URL made a path.
List<String> parseM3u(String text, String dir) {
  final out = <String>[];
  for (var l in text.split(RegExp(r'\r?\n'))) {
    l = l.trim();
    if (l.startsWith('﻿')) l = l.substring(1);
    if (l.isEmpty || l.startsWith('#')) continue;
    if (l.toLowerCase().startsWith('file:///')) {
      try {
        l = Uri.parse(l).toFilePath();
      } catch (_) {}
    }
    out.add(resolveMusicPath(l, dir));
  }
  return out;
}

/// The words a track is shown with: its file's name without the folder and the extension (a URL as it is).
String trackTitle(String path) {
  if (RegExp(r'^[a-z]+://').hasMatch(path)) return path;
  final i = path.lastIndexOf(RegExp(r'[\\/]'));
  final name = i >= 0 ? path.substring(i + 1) : path;
  final dot = name.lastIndexOf('.');
  return dot > 0 ? name.substring(0, dot) : name;
}
