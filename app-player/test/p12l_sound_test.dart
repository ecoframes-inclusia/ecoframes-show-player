// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.43.0 (P12l): the operator sees which sound output is active and why, in the safety bar (always in sight):
/// "Sound: Inclusia Hub 16ch" when an automatic show found Inclusia's card, "Sound (no Inclusia): `device`" on the
/// hall output (in the warning colour), what waits for the next film after it, the whole why on hover; in English
/// and Greek. A show for Inclusia only keeps its line as before.
library;

import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

const _jack = AudioEndpoint(id: 'wasapi/{jack}', name: 'Speakers (Realtek(R) Audio)', active: true, isDefault: true, mixChannels: 2);
const _hub16 = AudioEndpoint(id: 'wasapi/{hub16}', name: 'Speakers (Inclusia Hub 16ch)', usbId: '303A:8206', active: true);
const _auto = AudioConfig(output: AudioOutput.auto, channels: 16);

PlayerState _state(AudioConfig audio, {Msg? note}) {
  final s = withShow(idleState(), demoShow.copyWith(audio: audio));
  return PlayerState(engine: s.engine, show: s.show, output: s.output, lead: s.lead, soundNote: note);
}

// 0.47.0 (P13, item 22): the devices are the Technician's words (the Operator reads Sound to Inclusia / the hall)
String _outputs(WidgetTester t) => t.widget<Text>(find.byKey(const Key('outputs'))).textSpan!.toPlainText();

void main() {
  testWidgets("automatic with Inclusia's card: Sound: Inclusia Hub 16ch", (t) async {
    await pumpScreen(t, _state(chooseSoundOutput(_auto, const [_hub16, _jack])), size: const Size(1920, 1080), level: UserLevel.technician);
    expect(_outputs(t), contains('Sound: Inclusia Hub 16ch'));
  });

  testWidgets('automatic without Inclusia: Sound (no Inclusia): <device>, in the warning colour; the why on hover', (t) async {
    await pumpScreen(t, _state(chooseSoundOutput(_auto, const [_jack])), size: const Size(1920, 1080), level: UserLevel.technician);
    expect(_outputs(t), contains('Sound (no Inclusia): Speakers (Realtek(R) Audio)'));
    final tip = t.widget<Tooltip>(find.ancestor(of: find.byKey(const Key('outputs')), matching: find.byType(Tooltip)).first);
    expect(tip.message, contains("Automatic: Inclusia's USB card is not connected"));
    expect(tip.message, contains("Windows' default output"));
    expect(tip.message, contains('The phones and Auracast get nothing.'));
  });

  testWidgets('a switch that waits for the next film is said after the output', (t) async {
    final hall = chooseSoundOutput(_auto, const [_jack]);
    final hub = chooseSoundOutput(_auto, const [_hub16, _jack]);
    await pumpScreen(t, _state(hall, note: soundPendingNote(hub)), size: const Size(1920, 1080), level: UserLevel.technician);
    expect(_outputs(t), contains('Sound (no Inclusia): Speakers (Realtek(R) Audio) - Inclusia Hub 16ch is connected: the sound goes to it from the next film'));
  });

  testWidgets('in Greek', (t) async {
    await pumpScreen(t, _state(chooseSoundOutput(_auto, const [_jack])), size: const Size(1920, 1080), level: UserLevel.technician, language: LanguageChoice.el);
    expect(_outputs(t), contains('Ήχος (χωρίς Inclusia): Speakers (Realtek(R) Audio)'));
  });

  testWidgets('a show for Inclusia only keeps its line', (t) async {
    await pumpScreen(t, _state(const AudioConfig(output: AudioOutput.hub, channels: 4)), size: const Size(1920, 1080), level: UserLevel.technician);
    expect(_outputs(t), contains('audio: Inclusia 4ch exclusive'));
  });
}
