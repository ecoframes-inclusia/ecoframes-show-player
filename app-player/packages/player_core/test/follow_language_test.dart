// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.48.0 (P14, item 14a): a language's path from the film to the guests, and the break first.
library;

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

void main() {
  const usbOn = UsbLine(channels: 16, state: 'streaming');
  final meter = MeterView(ch: 0, rmsDbfs: -20, peakDbfs: -10);
  VersionRow row({List<AuracastRoute> a = const [], List<WifiRoute> w = const [], bool speaker = false, MeterView? m}) =>
      VersionRow(ch: 0, name: 'English', lang: 'eng', meter: m ?? meter, auracast: a, wifi: w, speaker: speaker);
  const onAir = AuracastRoute(broadcast: 1, name: 'EN', board: 'A', slot: 0, state: AuracastState.onAir);
  const noLink = AuracastRoute(broadcast: 2, name: 'EN', board: 'B', slot: 0, state: AuracastState.noLink);
  const phones = WifiRoute(stream: 1, name: 'EN', state: WifiState.onAir, phones: 12);

  test('all ok: film, USB, headphones, phones, speaker', () {
    final p = followLanguage(row(a: [onAir], w: [phones], speaker: true), online: true, filmPlaying: true, usb: usbOn);
    expect([for (final s in p.steps) s.kind], [StepKind.film, StepKind.usb, StepKind.headphones, StepKind.phones, StepKind.speaker]);
    expect(p.steps.every((s) => s.state == PathState.ok), isTrue);
    expect(p.firstBreak, isNull);
    expect(p.reachesGuests, isTrue);
    expect(p.steps[3].phones, 12);
  });

  test('a board without a link breaks the headphones; the phones still reach guests', () {
    final p = followLanguage(row(a: [noLink], w: [phones]), online: true, filmPlaying: true, usb: usbOn);
    expect(p.firstBreak!.kind, StepKind.headphones);
    expect(p.firstBreak!.why, StepWhy.noLink);
    expect(p.reachesGuests, isTrue);
    expect(p.steps.last.state, PathState.unused, reason: 'not on the speaker');
  });

  test('Inclusia offline breaks the path at the laptop', () {
    final p = followLanguage(row(a: [onAir]), online: false, filmPlaying: true, usb: usbOn);
    expect(p.firstBreak!.kind, StepKind.usb);
    expect(p.firstBreak!.why, StepWhy.kitOffline);
    expect(p.reachesGuests, isFalse);
  });

  test('the card not streaming during a film; a silent film track; no film', () {
    expect(followLanguage(row(a: [onAir]), online: true, filmPlaying: true, usb: const UsbLine(state: 'idle')).firstBreak!.why,
        StepWhy.usbNotStreaming);
    final silent = MeterView(ch: 0, rmsDbfs: -90, peakDbfs: -90, silent: true);
    expect(followLanguage(row(a: [onAir], m: silent), online: true, filmPlaying: true, usb: usbOn).firstBreak!.why, StepWhy.filmSilent);
    final idle = followLanguage(row(a: [onAir]), online: true, filmPlaying: false, usb: const UsbLine(state: 'idle'));
    expect(idle.steps.first.state, PathState.unused);
    expect(idle.firstBreak, isNull);
  });

  test('the waiting and stopped phone streams after an encoder-card loss', () {
    const waiting = WifiRoute(stream: 5, name: 'EN', state: WifiState.waiting);
    const stopped = WifiRoute(stream: 6, name: 'EN', state: WifiState.stopped);
    expect(followLanguage(row(w: [waiting]), online: true, filmPlaying: true, usb: usbOn).firstBreak!.why, StepWhy.waiting);
    expect(followLanguage(row(w: [stopped]), online: true, filmPlaying: true, usb: usbOn).firstBreak!.why, StepWhy.stopped);
  });

  test("the film's track on a USB channel from film_tracks.broadcasts", () {
    final b = [
      {'slot': 'INT', 'usb': 1, 'stream': 0, 'language': 'eng'},
      {'slot': 'EL', 'usb': [3, 4], 'stream': 2, 'language': 'ell'},
    ];
    expect(trackOnUsb(b, 0)!.stream, 0);
    expect(trackOnUsb(b, 2)!.language, 'ell');
    expect(trackOnUsb(b, 2, aidOf: (s) => s + 1)!.aid, 3);
    expect(trackOnUsb(b, 5), isNull);
  });
}
