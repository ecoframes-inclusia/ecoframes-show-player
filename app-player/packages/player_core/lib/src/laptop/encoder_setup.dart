// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// How the Show Player sets up plan B (ADR-0023, P11v): the show's switch (`laptop_encoder`, absent
/// = off), whether the projector mpv can tap (the patched build with patch 0002), and
/// where the encoder service and libopus are.
library;

import 'dart:io';

import '../kit/hub_status.dart';
import '../msg.dart';
import '../show/show.dart';

/// The show file's switch: true = the laptop encodes the phone streams the hub asks it for.
const laptopEncoderKey = 'laptop_encoder';

/// Always on (`"laptop_encoder": true`).
bool laptopEncoderOn(Show show) => show.extra[laptopEncoderKey] == true;

/// 0.40.0 (P12g, ADR-0028 point 6): the laptop encoder's three ways. [auto] (absent, or `false` as the Settings
/// switch wrote before): it turns itself on, between films, when the patched mpv is in use and Inclusia reports
/// a shortfall ([laptopShortfall]); [always] (`true`); [never] (`"never"`): never, whatever Inclusia says.
enum LaptopEncoderMode {
  auto('auto'),
  always('always'),
  never('never');

  const LaptopEncoderMode(this.json);
  final String json;
}

const laptopEncoderNever = 'never';

LaptopEncoderMode laptopEncoderModeOf(Show show) => switch (show.extra[laptopEncoderKey]) {
      true => LaptopEncoderMode.always,
      laptopEncoderNever => LaptopEncoderMode.never,
      _ => LaptopEncoderMode.auto,
    };

/// 0.40.0 (P12g): why Inclusia needs the laptop now (null: it does not): its load governor is short
/// (`status.load.short`), or a phone stream that should come from the laptop is quiet. Only a hub that takes
/// laptop frames (`info.laptop_input.accepts`) counts.
Msg? laptopShortfall(HubStatus? hub) {
  if (hub == null || hub.laptopInput?.accepts != true) return null;
  if (hub.load?.short ?? false) {
    return Msg('laptop.auto.short', 'Inclusia is short of time (load ${hub.load!.cyclePct} %)', {'cycle_pct': hub.load!.cyclePct});
  }
  final m = hub.multicast;
  final quiet = [
    for (var s = 1; s <= 16; s++)
      if (m?.sourceOf(s)?.quiet ?? false) s,
  ];
  if (quiet.isNotEmpty) {
    return Msg('laptop.auto.quiet', 'phone stream ${quiet.join(', ')} waits for the laptop', {'streams': quiet});
  }
  return null;
}

final _sep = Platform.pathSeparator;

/// The patched mpv with the PCM tap (app-player/tools/mpv16: its PROVENANCE.txt lists patch 0002).
bool mpvHasPcmTap(String mpvPath) {
  final f = File('${File(mpvPath).parent.path}${_sep}PROVENANCE.txt');
  try {
    return f.existsSync() && f.readAsStringSync().contains('0002-ao-pcm-tap');
  } on FileSystemException {
    return false;
  }
}

/// `inclusia_encoder.exe` next to the app (the package), else null.
String? encoderExeNextTo(String appExe) {
  final p = '${File(appExe).parent.path}${_sep}inclusia_encoder.exe';
  return File(p).existsSync() ? p : null;
}

/// libopus for the service: next to the service, else in the patched mpv's folder.
String? libopusFor({String? encoderExe, String? mpvPath}) {
  for (final dir in [if (encoderExe != null) File(encoderExe).parent.path, if (mpvPath != null) File(mpvPath).parent.path]) {
    final p = '$dir${_sep}libopus-0.dll';
    if (File(p).existsSync()) return p;
  }
  return null;
}
