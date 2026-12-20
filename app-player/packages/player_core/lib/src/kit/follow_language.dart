// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.48.0 (P14, our item 14a): FOLLOW A LANGUAGE. A channel row's path from the film to the guests, as
/// steps: the film (which track, sounding), the laptop to Inclusia (the USB channel, its level), then each way out:
/// headphones (an Auracast slot on air), phones (on air, how many listen), the speaker. Each step is ok, a warning,
/// broken or not used, with the break's reason so the screen can say what to do. Read only from what the player
/// already has (the Inclusia view, the film's track record): no request of its own.
library;

import 'inclusia_view.dart';

enum StepKind { film, usb, headphones, phones, speaker }

enum PathState { ok, warn, broken, unused }

/// Why a step is not ok (the screen says what to do for each).
enum StepWhy {
  noFilm,
  filmSilent,
  kitOffline,
  usbNotStreaming,
  noLink,
  starting,
  error,
  off,
  waiting,
  stopped,
  quiet,
  notRouted,
  noListeners,
}

class FollowStep {
  const FollowStep(this.kind, this.state, {this.why, this.auracast, this.wifi, this.phones});

  final StepKind kind;
  final PathState state;
  final StepWhy? why;

  /// The headphone route of this step (one step per Auracast slot).
  final AuracastRoute? auracast;

  /// The phone route of this step (one step per phone stream).
  final WifiRoute? wifi;

  /// The phones listening (a phones step), null when not counted.
  final int? phones;
}

/// The film's track that feeds the channel (film_tracks.broadcasts: usb, stream, language), when known.
class FollowTrack {
  const FollowTrack({required this.stream, this.language = '', this.aid});

  /// The film's audio stream index (0-based, as ffprobe numbers the audio streams).
  final int stream;
  final String language;

  /// mpv's track id (Technician).
  final int? aid;
}

class FollowPath {
  const FollowPath(this.row, this.steps, {this.track});

  final VersionRow row;
  final List<FollowStep> steps;
  final FollowTrack? track;

  /// The first broken step (else the first warning), null when every used step is ok.
  FollowStep? get firstBreak =>
      steps.where((s) => s.state == PathState.broken).firstOrNull ?? steps.where((s) => s.state == PathState.warn).firstOrNull;

  /// The guests can hear it somewhere now.
  bool get reachesGuests => steps.any((s) => s.kind.index >= StepKind.headphones.index && s.state == PathState.ok) &&
      !steps.any((s) => s.kind.index < StepKind.headphones.index && s.state == PathState.broken);
}

/// The path of [r]. [online]: Inclusia answers; [filmPlaying]: a film plays now (else the film step is unused);
/// [usb]: the USB card's line.
FollowPath followLanguage(VersionRow r, {required bool online, required bool filmPlaying, required UsbLine usb, FollowTrack? track}) {
  final steps = <FollowStep>[];
  // the film
  if (!filmPlaying) {
    steps.add(const FollowStep(StepKind.film, PathState.unused, why: StepWhy.noFilm));
  } else if (online && r.quietNow) {
    steps.add(const FollowStep(StepKind.film, PathState.warn, why: StepWhy.filmSilent));
  } else {
    steps.add(const FollowStep(StepKind.film, PathState.ok));
  }
  // the laptop to Inclusia
  if (!online) {
    steps.add(const FollowStep(StepKind.usb, PathState.broken, why: StepWhy.kitOffline));
  } else if (filmPlaying && !usb.streaming) {
    steps.add(const FollowStep(StepKind.usb, PathState.broken, why: StepWhy.usbNotStreaming));
  } else {
    // (the underruns are a count since the card started: the Technician's detail, never a break)
    steps.add(FollowStep(StepKind.usb, filmPlaying || usb.streaming ? PathState.ok : PathState.unused));
  }
  final upstream = !online;
  // headphones
  if (r.auracast.isEmpty) {
    steps.add(const FollowStep(StepKind.headphones, PathState.unused, why: StepWhy.notRouted));
  }
  for (final a in r.auracast) {
    final (st, why) = upstream
        ? (PathState.broken, StepWhy.kitOffline)
        : switch (a.state) {
            AuracastState.onAir => (PathState.ok, null),
            AuracastState.starting => (PathState.warn, StepWhy.starting),
            AuracastState.noLink => (PathState.broken, StepWhy.noLink),
            AuracastState.error => (PathState.broken, StepWhy.error),
            AuracastState.off => (PathState.unused, StepWhy.off),
          };
    steps.add(FollowStep(StepKind.headphones, st, why: why, auracast: a));
  }
  // phones
  if (r.wifi.isEmpty) {
    steps.add(const FollowStep(StepKind.phones, PathState.unused, why: StepWhy.notRouted));
  }
  for (final w in r.wifi) {
    final (st, why) = upstream
        ? (PathState.broken, StepWhy.kitOffline)
        : switch (w.state) {
            WifiState.onAir => (PathState.ok, null),
            WifiState.waiting => (PathState.warn, StepWhy.waiting),
            WifiState.stopped => (PathState.broken, StepWhy.stopped),
            WifiState.quiet => (PathState.broken, StepWhy.quiet),
            WifiState.off => (PathState.unused, StepWhy.off),
          };
    steps.add(FollowStep(StepKind.phones, st, why: why, wifi: w, phones: w.phones));
  }
  // the speaker
  steps.add(FollowStep(StepKind.speaker, r.speaker ? (upstream ? PathState.broken : PathState.ok) : PathState.unused,
      why: r.speaker ? (upstream ? StepWhy.kitOffline : null) : StepWhy.notRouted));
  return FollowPath(r, steps, track: track);
}

/// The film's track on USB channel [ch] (0-based) from an item's `film_tracks.broadcasts` (each: `usb` 1-based,
/// `stream`, `language`), null when the record does not say.
FollowTrack? trackOnUsb(List<Map<String, Object?>> broadcasts, int ch, {int? Function(int stream)? aidOf}) {
  for (final b in broadcasts) {
    final usb = b['usb'];
    final first = usb is int ? usb : (usb is List && usb.isNotEmpty && usb.first is int ? usb.first as int : null);
    final stream = b['stream'];
    if (first == ch + 1 && stream is int) {
      return FollowTrack(stream: stream, language: b['language'] is String ? b['language']! as String : '', aid: aidOf?.call(stream));
    }
  }
  return null;
}
