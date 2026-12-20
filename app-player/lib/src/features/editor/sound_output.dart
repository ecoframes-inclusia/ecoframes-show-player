// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.42.1 (a request of 2026-10-10): the Sound list of Show settings and Settings > Sound: Inclusia's card,
/// no sound, and the laptop's own outputs (speakers, headphones) for rehearsals and demos, each marked as not
/// Inclusia. A laptop output's value in the list is `laptop:<its name>` (`laptop:` alone: headphones, else the
/// speakers); the show file gets `audio.output` "laptop" and `audio.laptop_output` its name.
///
/// 0.43.0 (P12l): first "Automatic" (`auto`: Inclusia when its card is connected, else the hall output), and "the
/// hall output only" (`hall`); for both, the Hall output list ([hallItems]) names the device (`audio.hall_output`,
/// absent = Windows' default output).
library;

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../l10n/strings.dart';

const _laptop = 'laptop:';

/// The list's value for the show file's [output] and [laptopName].
String soundValue(Object? output, Object? laptopName) {
  if (output == AudioOutput.none.json) return AudioOutput.none.json;
  if (output == AudioOutput.auto.json) return AudioOutput.auto.json;
  if (output == AudioOutput.hall.json) return AudioOutput.hall.json;
  if (output == AudioOutput.card.json) return AudioOutput.card.json;
  if (output == AudioOutput.laptop.json) return '$_laptop${laptopName is String ? laptopName : ''}';
  return AudioOutput.hub.json;
}

/// The list: automatic, Inclusia's card, the hall output only, no sound, any laptop output, then each one of
/// [laptopOutputs] (and the chosen one, [current], even when it is not connected now).
List<DropdownMenuItem<String>> soundItems(AppStrings s, String current, List<String> laptopOutputs) {
  final chosen = current.startsWith(_laptop) && current.length > _laptop.length ? current.substring(_laptop.length) : null;
  final names = <String>{...laptopOutputs, ?chosen};
  return [
    DropdownMenuItem(value: AudioOutput.auto.json, child: Text(s.soundAuto, overflow: TextOverflow.ellipsis)),
    DropdownMenuItem(value: AudioOutput.hub.json, child: Text(s.soundHub)),
    DropdownMenuItem(value: AudioOutput.hall.json, child: Text(s.soundHall, overflow: TextOverflow.ellipsis)),
    // 0.49.0 (P15, item 33): any multichannel sound card (chosen and routed in Settings > Sound)
    DropdownMenuItem(value: AudioOutput.card.json, child: Text(s.sc.soundCardItem, overflow: TextOverflow.ellipsis)),
    DropdownMenuItem(value: AudioOutput.none.json, child: Text(s.soundNone)),
    DropdownMenuItem(value: _laptop, child: Text(s.soundLaptopAny, overflow: TextOverflow.ellipsis)),
    for (final n in names) DropdownMenuItem(value: '$_laptop$n', child: Text(s.soundLaptop(n), overflow: TextOverflow.ellipsis)),
  ];
}

/// What a choice sets: `audio.output` and `audio.laptop_output` (null: removed).
(String output, String? laptopName) soundChoice(String value) => value.startsWith(_laptop)
    ? (AudioOutput.laptop.json, value.length > _laptop.length ? value.substring(_laptop.length) : null)
    : (value, null);

/// 0.43.0: the Sound list's value uses the Hall output list (automatic, or the hall output only).
bool usesHallOutput(String soundValue) => soundValue == AudioOutput.auto.json || soundValue == AudioOutput.hall.json;

/// 0.43.0: the Hall output list: Windows' default output (value ''), then each of [outputs] (never Inclusia's card)
/// and the chosen one ([current]) even when it is not connected now.
List<DropdownMenuItem<String>> hallItems(AppStrings s, String? current, List<String> outputs) {
  final names = <String>{...outputs, if (current != null && current.isNotEmpty) current};
  return [
    DropdownMenuItem(value: '', child: Text(s.hallDefault, overflow: TextOverflow.ellipsis)),
    for (final n in names)
      DropdownMenuItem(value: n, child: Text(outputs.contains(n) ? n : s.hallMissing(n), overflow: TextOverflow.ellipsis)),
  ];
}
