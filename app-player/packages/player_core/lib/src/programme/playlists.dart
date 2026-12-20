// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Playlist files (ADR-0027 point 2; 0.33.0, P11y): M3U/M3U8 (with `#EXTINF` and VLC's
/// `#EXTVLCOPT:start-time` / `stop-time`) and XSPF (with our own extension, so a show's items come back
/// as they were) read and written; PLS and ASX read. The show file stays the source of truth: [lostIn]
/// names what a playlist cannot carry.
library;

import 'dart:convert';
import 'dart:io';

import '../show/show.dart';
import '../show/show_file.dart';
import 'text_files.dart';

/// Our XSPF extension's application (an item of the show file as JSON inside it).
const xspfApplication = 'https://ecoframes.gr/show-player/item';
const _vlcApplication = 'http://www.videolan.org/vlc/playlist/0';

/// One entry read from a playlist.
class PlaylistEntry {
  const PlaylistEntry({required this.path, this.title = '', this.inS, this.outS, this.durationS, this.item});

  /// The file (absolute, or as written when it is a URL other than file:).
  final String path;
  final String title;
  final double? inS;
  final double? outS;
  final double? durationS;

  /// Our XSPF extension's item (the show file's own JSON), when the playlist was written by this player.
  final Map<String, Object?>? item;

  /// The show file's item for it (a new id is given when it is added).
  Map<String, Object?> toItem({EndAction endAction = EndAction.next}) {
    if (item != null) return {...item!, if (path.isNotEmpty && item!['kind'] != 'intermission') 'film': path};
    var name = path.split(RegExp(r'[\\/]')).last;
    final dot = name.lastIndexOf('.');
    if (dot > 0) name = name.substring(0, dot);
    return {
      'id': '',
      'title': title.isEmpty ? name : title,
      'film': path,
      'subtitles': <Object?>[],
      'in_s': (inS ?? 0) > 0 ? inS : null,
      'out_s': outS,
      'end_action': endAction.json,
      'start_at': null,
    };
  }
}

/// A playlist as read: its entries and what was not understood.
class PlaylistRead {
  const PlaylistRead(this.entries, {this.problems = const [], this.format = ''});

  final List<PlaylistEntry> entries;
  final List<String> problems;
  final String format;
}

/// The playlist kinds by extension.
const playlistReadExtensions = ['m3u', 'm3u8', 'xspf', 'pls', 'asx', 'wax', 'wvx'];
const playlistWriteExtensions = ['m3u8', 'xspf'];

String _resolve(String p, String baseDir) {
  var s = p.trim();
  if (s.toLowerCase().startsWith('file:')) {
    try {
      s = Uri.parse(s).toFilePath(windows: Platform.isWindows);
    } catch (_) {
      s = Uri.decodeFull(s.replaceFirst(RegExp(r'^file:/*', caseSensitive: false), Platform.isWindows ? '' : '/'));
    }
    return s;
  }
  if (RegExp(r'^[a-z][a-z0-9+.-]+://', caseSensitive: false).hasMatch(s)) return s; // a URL: as it is
  if (s.startsWith('/') || s.startsWith(r'\') || RegExp(r'^[A-Za-z]:[\\/]').hasMatch(s)) return s;
  return '$baseDir${Platform.pathSeparator}${s.replaceAll('/', Platform.pathSeparator)}';
}

/// "1:02:03.5", "62.5", "00:01:02" (ASX) as seconds.
double? _seconds(String s) {
  final t = s.trim();
  final n = double.tryParse(t);
  if (n != null) return n;
  final parts = t.split(':');
  if (parts.length < 2 || parts.length > 3) return null;
  var x = 0.0;
  for (final p in parts) {
    final v = double.tryParse(p);
    if (v == null) return null;
    x = x * 60 + v;
  }
  return x;
}

/// Reads the playlist [text] of kind [ext] (m3u, m3u8, xspf, pls, asx); relative paths under [baseDir].
PlaylistRead parsePlaylist(String text, String ext, String baseDir) {
  final e = ext.toLowerCase();
  final t = text.startsWith('﻿') ? text.substring(1) : text;
  try {
    return switch (e) {
      'xspf' => _xspf(t, baseDir),
      'pls' => _pls(t, baseDir),
      'asx' || 'wax' || 'wvx' => _asx(t, baseDir),
      _ => _m3u(t, baseDir),
    };
  } on FormatException catch (x) {
    return PlaylistRead(const [], problems: ['not a $e playlist: ${x.message}'], format: e);
  }
}

PlaylistRead readPlaylistFile(String path) {
  final ext = path.split('.').last;
  return parsePlaylist(readTextFile(path), ext, File(path).absolute.parent.path);
}

PlaylistRead _m3u(String text, String baseDir) {
  final out = <PlaylistEntry>[];
  final problems = <String>[];
  String title = '';
  double? dur, start, stop;
  var n = 0;
  for (final raw in const LineSplitter().convert(text)) {
    n++;
    final l = raw.trim();
    if (l.isEmpty) continue;
    if (l.startsWith('#')) {
      if (l.toUpperCase().startsWith('#EXTINF:')) {
        final body = l.substring(8);
        final c = body.indexOf(',');
        final d = double.tryParse((c < 0 ? body : body.substring(0, c)).trim().split(' ').first);
        dur = d != null && d > 0 ? d : null;
        title = c < 0 ? '' : body.substring(c + 1).trim();
      } else if (l.toUpperCase().startsWith('#EXTVLCOPT:')) {
        final opt = l.substring(11).trim();
        final eq = opt.indexOf('=');
        if (eq > 0) {
          final k = opt.substring(0, eq).trim().toLowerCase(), v = _seconds(opt.substring(eq + 1));
          if (k == 'start-time') start = v;
          if (k == 'stop-time') stop = v;
        }
      }
      continue;
    }
    out.add(PlaylistEntry(path: _resolve(l, baseDir), title: title, durationS: dur, inS: start, outS: stop));
    title = '';
    dur = start = stop = null;
  }
  if (out.isEmpty) problems.add('no file in the playlist ($n lines)');
  return PlaylistRead(out, problems: problems, format: 'm3u');
}

PlaylistRead _pls(String text, String baseDir) {
  final files = <int, String>{}, titles = <int, String>{}, lengths = <int, double>{};
  for (final l in const LineSplitter().convert(text)) {
    final m = RegExp(r'^\s*(File|Title|Length)(\d+)\s*=\s*(.*)$', caseSensitive: false).firstMatch(l);
    if (m == null) continue;
    final i = int.parse(m[2]!);
    switch (m[1]!.toLowerCase()) {
      case 'file':
        files[i] = m[3]!.trim();
      case 'title':
        titles[i] = m[3]!.trim();
      case 'length':
        final d = double.tryParse(m[3]!.trim());
        if (d != null && d > 0) lengths[i] = d;
    }
  }
  final keys = files.keys.toList()..sort();
  return PlaylistRead([
    for (final k in keys) PlaylistEntry(path: _resolve(files[k]!, baseDir), title: titles[k] ?? '', durationS: lengths[k]),
  ], problems: keys.isEmpty ? const ['no File1= line'] : const [], format: 'pls');
}

PlaylistRead _xspf(String text, String baseDir) {
  final root = parseXml(text);
  final out = <PlaylistEntry>[];
  final problems = <String>[];
  for (final t in root.all('track')) {
    Map<String, Object?>? item;
    double? start, stop;
    for (final x in t.childrenNamed('extension')) {
      final app = x.attr('application');
      if (app == xspfApplication) {
        final j = x.child('item')?.allText ?? x.allText;
        try {
          final m = jsonDecode(j.trim());
          if (m is Map<String, Object?>) item = m;
        } catch (_) {
          problems.add('a track\'s Show Player item is not JSON');
        }
      } else if (app == _vlcApplication) {
        for (final o in x.childrenNamed('option')) {
          final opt = o.allText.trim();
          final eq = opt.indexOf('=');
          if (eq <= 0) continue;
          final k = opt.substring(0, eq).toLowerCase(), v = _seconds(opt.substring(eq + 1));
          if (k == 'start-time') start = v;
          if (k == 'stop-time') stop = v;
        }
      }
    }
    final loc = t.child('location')?.allText.trim() ?? '';
    if (loc.isEmpty && item == null) continue;
    final dur = double.tryParse(t.child('duration')?.allText.trim() ?? '');
    out.add(PlaylistEntry(
      // (an XSPF location is a URI: a relative one is percent-encoded too)
      path: loc.isEmpty ? '' : _resolve(loc.contains(':') ? loc : Uri.decodeFull(loc), baseDir),
      title: t.child('title')?.allText.trim() ?? '',
      durationS: dur == null ? null : dur / 1000,
      inS: start,
      outS: stop,
      item: item,
    ));
  }
  if (out.isEmpty) problems.add('no track in the playlist');
  return PlaylistRead(out, problems: problems, format: 'xspf');
}

PlaylistRead _asx(String text, String baseDir) {
  final root = parseXml(text);
  final out = <PlaylistEntry>[];
  for (final e in root.all('entry')) {
    final ref = e.child('ref')?.attr('href');
    if (ref == null || ref.trim().isEmpty) continue;
    final st = e.child('starttime')?.attr('value');
    final du = e.child('duration')?.attr('value');
    final start = st == null ? null : _seconds(st);
    final dur = du == null ? null : _seconds(du);
    out.add(PlaylistEntry(
      path: _resolve(ref, baseDir),
      title: e.child('title')?.allText.trim() ?? '',
      inS: start,
      outS: dur == null ? null : (start ?? 0) + dur,
      durationS: dur,
    ));
  }
  return PlaylistRead(out, problems: out.isEmpty ? const ['no entry with a ref in the playlist'] : const [], format: 'asx');
}

// ---- writing -------------------------------------------------------------------------------------------

String _pathFor(String film, Show show, String? playlistDir) {
  final abs = show.resolve(film);
  if (playlistDir == null) return abs;
  final base = playlistDir.endsWith(Platform.pathSeparator) ? playlistDir : '$playlistDir${Platform.pathSeparator}';
  return abs.toLowerCase().startsWith(base.toLowerCase()) ? abs.substring(base.length).replaceAll(r'\', '/') : abs;
}

String _num(double v) => v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(3).replaceAll(RegExp(r'0+$'), '');

/// The show's films as an M3U8 playlist (UTF-8): titles, lengths when known, VLC's start and stop for
/// in and out points; paths relative to [playlistDir] when inside it. Intermissions are left out.
String writeM3u8(Show show, {String? playlistDir}) {
  final b = StringBuffer('#EXTM3U\n');
  if (show.title.isNotEmpty) b.write('#PLAYLIST:${show.title}\n');
  for (final it in show.items) {
    if (it.isIntermission) continue;
    final len = it.outS == null ? -1 : (it.outS! - (it.inS ?? 0)).round();
    b.write('#EXTINF:$len,${it.displayTitle}\n');
    if ((it.inS ?? 0) > 0) b.write('#EXTVLCOPT:start-time=${_num(it.inS!)}\n');
    if (it.outS != null) b.write('#EXTVLCOPT:stop-time=${_num(it.outS!)}\n');
    b.write('${_pathFor(it.film, show, playlistDir)}\n');
  }
  return b.toString();
}

/// The show as an XSPF playlist: every film as a track (location as a file URI, title, VLC options for
/// in and out) and every item, intermissions too, in our extension as the show file has it, so the
/// Show Player reads it back as it was.
String writeXspf(Show show, {String? playlistDir}) {
  String uri(String film) {
    final p = _pathFor(film, show, playlistDir);
    final abs = RegExp(r'^[A-Za-z]:[\\/]').hasMatch(p) || p.startsWith('/') || p.startsWith(r'\');
    return abs ? Uri.file(p, windows: RegExp(r'^[A-Za-z]:').hasMatch(p)).toString() : Uri.encodeFull(p);
  }

  final b = StringBuffer()
    ..write('<?xml version="1.0" encoding="UTF-8"?>\n')
    ..write('<playlist version="1" xmlns="http://xspf.org/ns/0/" xmlns:vlc="$_vlcApplication">\n')
    ..write('  <title>${xmlEscape(show.title)}</title>\n')
    ..write('  <trackList>\n');
  for (final it in show.items) {
    b.write('    <track>\n');
    if (!it.isIntermission) b.write('      <location>${xmlEscape(uri(it.film))}</location>\n');
    b.write('      <title>${xmlEscape(it.displayTitle)}</title>\n');
    if (it.outS != null) b.write('      <duration>${((it.outS! - (it.inS ?? 0)) * 1000).round()}</duration>\n');
    if (!it.isIntermission && ((it.inS ?? 0) > 0 || it.outS != null)) {
      b.write('      <extension application="$_vlcApplication">\n');
      if ((it.inS ?? 0) > 0) b.write('        <vlc:option>start-time=${_num(it.inS!)}</vlc:option>\n');
      if (it.outS != null) b.write('        <vlc:option>stop-time=${_num(it.outS!)}</vlc:option>\n');
      b.write('      </extension>\n');
    }
    b
      ..write('      <extension application="$xspfApplication">\n')
      ..write('        <item>${xmlEscape(jsonEncode(ShowFile.encodeItem(it)))}</item>\n')
      ..write('      </extension>\n')
      ..write('    </track>\n');
  }
  b.write('  </trackList>\n</playlist>\n');
  return b.toString();
}

/// What a playlist of [format] (m3u8 or xspf) cannot carry of [show], each with the items concerned:
/// `timed_starts`, `cues`, `versions`, `intermissions`, `end_actions`, `subtitles`, `pre_shows`, `fades`.
/// XSPF keeps everything for the Show Player (our extension) but other players see only the films.
Map<String, List<String>> lostIn(Show show, String format) {
  final out = <String, List<String>>{};
  void add(String k, ShowItem it) => (out[k] ??= []).add(it.displayTitle);
  for (final it in show.items) {
    if (it.isIntermission) {
      add('intermissions', it);
      continue;
    }
    if (it.startAt != null) add('timed_starts', it);
    if (it.cues.isNotEmpty) add('cues', it);
    if (it.extra['film_tracks'] != null || it.aid != 1) add('versions', it);
    if (it.endAction != EndAction.next) add('end_actions', it);
    if (it.subtitles.isNotEmpty) add('subtitles', it);
    if (it.extra['pre_show'] != null) add('pre_shows', it);
    if (it.fadeInS > 0 || it.fadeOutS > 0) add('fades', it);
  }
  return out;
}
