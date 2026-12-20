// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// "Does it answer?" for an entry of the music list (P11h): a stream is asked over HTTP for its first
/// bytes of sound (a .pls or .m3u link is followed once), a local playlist is looked at on the disk.
/// The panel's Test button; nothing is played.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../msg.dart';
import 'music_list.dart';
import 'music_tracks.dart';

/// The result of a test.
class MusicCheck {
  const MusicCheck({required this.ok, required this.msg, this.contentType, this.name, this.bitrateKbps, this.url, this.tracks, this.at});

  final bool ok;

  /// What was found, in words ("answers: audio/mpeg, 128 kbit/s", "12 tracks", "HTTP 404").
  final Msg msg;
  final String? contentType;

  /// The stream's own name (`icy-name`).
  final String? name;
  final int? bitrateKbps;

  /// The stream's address after the redirects and the playlist link.
  final String? url;

  /// A local playlist's playable tracks.
  final int? tracks;
  final DateTime? at;

  @override
  String toString() => 'MusicCheck(${ok ? 'ok' : 'failed'}: ${msg.en})';
}

const _playlistTypes = {
  'audio/x-scpls', 'audio/scpls', 'application/pls+xml', 'audio/x-mpegurl', 'audio/mpegurl', 'application/x-mpegurl', //
  'application/vnd.apple.mpegurl',
};

bool _isAudio(String type) =>
    type.startsWith('audio/') || type == 'application/ogg' || type == 'video/mp2t' || type == 'application/octet-stream';

/// Asks [url] for [minBytes] of sound within [timeout]. Never throws.
Future<MusicCheck> probeStream(String url,
    {Duration timeout = const Duration(seconds: 8), int minBytes = 4096, String userAgent = 'EcoFrames-Show-Player', int depth = 0}) async {
  final client = HttpClient()
    ..connectionTimeout = timeout
    ..userAgent = userAgent;
  final sw = Stopwatch()..start();
  Duration left() {
    final l = timeout - sw.elapsed;
    return l.isNegative ? Duration.zero : l;
  }

  try {
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      return MusicCheck(ok: false, msg: Msg('music.probe_url', 'Not an http or https address: $url', {'url': url}), at: DateTime.now());
    }
    final req = await client.getUrl(uri).timeout(left());
    req.headers.set('Icy-MetaData', '1');
    req.followRedirects = true;
    req.maxRedirects = 5;
    final res = await req.close().timeout(left());
    final finalUrl = res.redirects.isEmpty ? url : res.redirects.last.location.toString();
    if (res.statusCode != 200) {
      unawaited(res.drain<void>().catchError((Object _) {}));
      return MusicCheck(
          ok: false,
          msg: Msg('music.probe_status', 'The stream answered HTTP ${res.statusCode} ${res.reasonPhrase}', {'status': res.statusCode, 'reason': res.reasonPhrase}),
          url: finalUrl,
          at: DateTime.now());
    }
    final type = (res.headers.contentType?.mimeType ?? '').toLowerCase();
    final name = res.headers.value('icy-name');
    final br = int.tryParse((res.headers.value('icy-br') ?? '').split(',').first.trim());
    final path = Uri.tryParse(finalUrl)?.path.toLowerCase() ?? '';
    final isList = _playlistTypes.contains(type) || path.endsWith('.pls') || path.endsWith('.m3u') || path.endsWith('.m3u8');
    final bytes = <int>[];
    final done = Completer<void>();
    late StreamSubscription<List<int>> sub;
    final limit = isList ? 65536 : minBytes;
    sub = res.listen((b) {
      bytes.addAll(b);
      if (bytes.length >= limit && !done.isCompleted) done.complete();
    }, onDone: () {
      if (!done.isCompleted) done.complete();
    }, onError: (Object e) {
      if (!done.isCompleted) done.completeError(e);
    }, cancelOnError: true);
    try {
      await done.future.timeout(left());
    } on TimeoutException {
      // what came in time is judged below
    } finally {
      await sub.cancel();
    }
    if (isList) {
      final body = utf8.decode(bytes, allowMalformed: true);
      if (body.contains('#EXT-X-')) {
        // HLS: mpv plays it; its segments are not fetched here.
        return MusicCheck(ok: true, msg: const Msg('music.probe_hls', 'answers (an HLS stream)'), contentType: type, url: finalUrl, at: DateTime.now());
      }
      final next = firstStreamIn(body);
      if (next == null || depth > 0) {
        return MusicCheck(
            ok: false, msg: const Msg('music.probe_list_empty', 'The playlist link names no stream.'), contentType: type, url: finalUrl, at: DateTime.now());
      }
      client.close(force: true);
      return await probeStream(next, timeout: left() < const Duration(seconds: 2) ? const Duration(seconds: 2) : left(),
          minBytes: minBytes, userAgent: userAgent, depth: depth + 1);
    }
    if (!_isAudio(type) && name == null) {
      return MusicCheck(
          ok: false,
          msg: Msg('music.probe_type', 'The address answers with ${type.isEmpty ? 'something' : type}, not a sound stream.', {'type': type}),
          contentType: type,
          url: finalUrl,
          at: DateTime.now());
    }
    if (bytes.length < minBytes) {
      return MusicCheck(
          ok: false,
          msg: Msg('music.probe_slow', 'The stream sent only ${bytes.length} bytes in ${timeout.inSeconds} s.', {'bytes': bytes.length, 's': timeout.inSeconds}),
          contentType: type,
          name: name,
          bitrateKbps: br,
          url: finalUrl,
          at: DateTime.now());
    }
    final what = [if (type.isNotEmpty) type, if (br != null) '$br kbit/s', if (name != null && name.isNotEmpty) '"$name"'].join(', ');
    return MusicCheck(
        ok: true,
        msg: Msg('music.probe_ok', 'answers${what.isEmpty ? '' : ': $what'}', {'what': what}),
        contentType: type,
        name: name,
        bitrateKbps: br,
        url: finalUrl,
        at: DateTime.now());
  } on TimeoutException {
    return MusicCheck(
        ok: false, msg: Msg('music.probe_timeout', 'No answer within ${timeout.inSeconds} s.', {'s': timeout.inSeconds}), url: url, at: DateTime.now());
  } catch (e) {
    final why = e is SocketException ? (e.osError?.message ?? e.message) : (e is HttpException ? e.message : '$e');
    return MusicCheck(ok: false, msg: Msg('music.probe_error', 'No answer: $why', {'error': why}), url: url, at: DateTime.now());
  } finally {
    client.close(force: true);
  }
}

/// The first http(s) address of a .pls (`File1=`) or .m3u body, or null.
String? firstStreamIn(String body) {
  for (var l in body.split(RegExp(r'\r?\n'))) {
    l = l.trim();
    if (l.isEmpty || l.startsWith('#') || l.startsWith('[')) continue;
    final eq = l.indexOf('=');
    if (eq > 0 && RegExp(r'^File\d+$', caseSensitive: false).hasMatch(l.substring(0, eq))) l = l.substring(eq + 1).trim();
    if (l.startsWith('http://') || l.startsWith('https://')) return l;
  }
  return null;
}

/// Tests [entry]: a stream as [probeStream]; a folder or M3U by its tracks on the disk ([baseDir]: the
/// list's folder).
Future<MusicCheck> checkMusicEntry(MusicEntry entry, String baseDir, {Duration timeout = const Duration(seconds: 8)}) async {
  if (entry.kind == MusicKind.stream) return probeStream(entry.location, timeout: timeout);
  final t = await musicTracks(entry, baseDir);
  if (!t.playable) return MusicCheck(ok: false, msg: t.problem!, tracks: 0, at: DateTime.now());
  final n = t.files.length;
  return MusicCheck(
    ok: true,
    msg: t.missing.isEmpty
        ? Msg('music.tracks', n == 1 ? '1 track' : '$n tracks', {'n': n})
        : Msg('music.tracks_missing', '$n tracks (${t.missing.length} of the playlist not found)', {'n': n, 'missing': t.missing.length}),
    tracks: n,
    at: DateTime.now(),
  );
}
