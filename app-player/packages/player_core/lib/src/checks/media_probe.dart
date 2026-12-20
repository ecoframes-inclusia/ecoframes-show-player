// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Films' formats and (P10) their own subtitle tracks, read by a short-lived mpv of its own
/// (the design notes of the player "Pre-show checks"): the pinned mpv, no sound, no picture, its own IPC pipe,
/// ended when the films are read. It never touches the projector's mpv.
library;

import 'dart:async';
import 'dart:io';

import '../mpv/probe_reaper.dart';
import '../mpv/ipc.dart';
import '../mpv/places.dart';
import '../mpv/transport.dart';
import '../subtitles/embedded.dart';
import 'probes.dart';

class MpvMediaProbe implements MediaProbe {
  MpvMediaProbe({required this.mpvPath, this.perFile = const Duration(seconds: 10), MpvConnector? connector})
      : _connector = connector ?? connectMpv;

  final String mpvPath;

  /// How long one film may take to open.
  final Duration perFile;
  final MpvConnector _connector;

  @override
  Future<List<MediaInfo>> probe(List<String> paths) async {
    if (paths.isEmpty) return const [];
    final endpoint = Platform.isWindows
        ? '${defaultIpcPath()}-probe-$pid'
        : '${Directory.systemTemp.path}/ecoframes-show-player-probe-$pid.sock';
    final proc = await Process.start(mpvPath, [
      '--no-config', '--idle=yes', '--vo=null', '--ao=null', '--terminal=no', '--pause=yes', //
      '--audio-display=no', '--ytdl=no', '--input-ipc-server=$endpoint',
    ]);
    ProbeJob.adopt(proc.pid); // 0.47.0 (P13): it ends with the app, whatever ends the app
    unawaited(proc.stdout.drain<void>());
    unawaited(proc.stderr.drain<void>());
    MpvIpc? ipc;
    try {
      ipc = MpvIpc(await _connector(endpoint, timeout: const Duration(seconds: 10)), timeout: perFile);
      final out = <MediaInfo>[];
      for (final p in paths) {
        out.add(await _one(ipc, p));
      }
      return out;
    } on MpvConnectException catch (e) {
      return [for (final p in paths) MediaInfo(path: p, error: 'the probe mpv did not start: ${e.reason}')];
    } finally {
      try {
        await ipc?.command(['quit'], timeout: const Duration(seconds: 2));
      } catch (_) {}
      await ipc?.close();
      final ended = await proc.exitCode.timeout(const Duration(seconds: 3), onTimeout: () {
        proc.kill(); // our own probe process
        return -1;
      });
      if (ended == -1) await proc.exitCode;
    }
  }

  Future<MediaInfo> _one(MpvIpc ipc, String path) async {
    if (!File(path).existsSync()) return MediaInfo(path: path, error: 'not found');
    final done = Completer<String?>();
    final sub = ipc.events.listen((e) {
      if (done.isCompleted) return;
      if (e.name == 'file-loaded') done.complete(null);
      if (e.name == 'end-file' && e.data['reason'] == 'error') done.complete('${e.data['file_error'] ?? 'cannot open'}');
    });
    try {
      await ipc.command(['loadfile', path, 'replace']);
      final err = await done.future.timeout(perFile, onTimeout: () => 'no answer within ${perFile.inSeconds} s');
      if (err != null) return MediaInfo(path: path, error: err);
      final tracks = await ipc.tryGet('track-list');
      final audio = <AudioTrackInfo>[];
      var video = false;
      if (tracks is List) {
        for (final t in tracks) {
          if (t is! Map) continue;
          if (t['type'] == 'video' && t['albumart'] != true) video = true;
          if (t['type'] == 'audio' && t['id'] is int) {
            audio.add(AudioTrackInfo(
              id: t['id'] as int,
              samplerate: t['demux-samplerate'] as int?,
              channelCount: t['demux-channel-count'] as int?,
              layout: t['demux-channels'] as String?,
              codec: t['codec'] as String?,
            ));
          }
        }
      }
      final fps = await ipc.tryGet('container-fps');
      final dur = await ipc.tryGet('duration');
      return MediaInfo(
        path: path,
        audio: audio,
        subs: FilmSubTrack.fromTrackList(tracks),
        hasVideo: video,
        fps: fps is num ? fps.toDouble() : null,
        duration: dur is num ? dur.toDouble() : null,
      );
    } on MpvError catch (e) {
      return MediaInfo(path: path, error: '$e');
    } on MpvTimeout catch (e) {
      return MediaInfo(path: path, error: '$e');
    } finally {
      await sub.cancel();
    }
  }
}
