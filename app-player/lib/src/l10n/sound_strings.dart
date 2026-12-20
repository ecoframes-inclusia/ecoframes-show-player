// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The sound processor's words (0.35.0, P12b; ADR-0027 point 6): the Sound window (the route's settings, the
/// reference, the ceiling, the ramp, the inputs per scene, the technician's confirmation, the test) and the
/// operator line. English here, Greek in [SoundTextEl] (sound_strings_el.dart: every member overridden;
/// test/sound_window_test.dart checks it).
library;

import 'package:player_core/player_core.dart';

class SoundText {
  const SoundText();

  String title(String venue) => 'Sound: $venue';
  String get open => 'Sound…';
  String get routeHeading => 'The processor';
  String routeHint(String via) => 'The venue drives: $via (chosen in Edit venue). Its address and its levels here.';
  String get noRoute => 'This venue has no sound route: choose one in Edit venue (Sound processor), then set it up here.';
  String viaName(SoundVia v) => switch (v) {
        SoundVia.none => 'none',
        SoundVia.companion => 'Bitfocus Companion (OSC)',
        SoundVia.dolbyCp => 'Dolby CP750 / CP850 / CP950',
        SoundVia.datasat => 'Datasat AP2x',
        SoundVia.usl => 'USL JSD-100',
        SoundVia.qsys => 'Q-SYS (QRC)',
        SoundVia.x32 => 'Behringer X32 (OSC)',
        SoundVia.yamahaRcp => 'Yamaha (RCP)',
      };
  String get host => 'Address';
  String get port => 'Port (empty = the device\'s)';
  String get model => 'Model';
  String get modelCp750 => 'CP750';
  String get modelCp850 => 'CP850 / CP950';
  String get reference => 'Reference';
  String referenceHint(String units) => units == 'fader' ? 'The Dolby fader (7.0 = the Dolby reference) that sounds right here' : 'In dB: the level that sounds right here';
  String get ceiling => 'Ceiling';
  String get ceilingHint => 'Never above this (refused)';
  String get ramp => 'Rise per second';
  String rampHint(String units) => units == 'fader' ? 'About 0.15 (0.5 dB a second); a rise never jumps' : 'About 0.5 dB; a rise never jumps';
  String get intermissionMute => 'Muted during an intermission (unmuted when the next film starts)';
  String get inputsHeading => 'Inputs per scene';
  String get inputsHint => 'The processor\'s input for each scene (empty = leave it): the film, the intermission\'s music, ...';
  String get companionVariable => 'Companion variable for the level';
  String get companionButtons => 'Companion buttons';
  String get companionButtonsHint => 'One per line: mute 1/0/0, unmute 1/0/1, input:film 1/1/0 (page/row/column)';
  String get qsysControls => 'Q-SYS named controls';
  String get qsysHint => 'One per line: gain MainGain, mute MainMute, input InputSelect';
  String get x32Path => 'X32 strip';
  String get confirmHeading => 'The venue\'s technician confirms';
  String get confirm => 'The reference and the ceiling are right for this hall.';
  String confirmedOn(String date) => 'confirmed on $date';
  String get testHeading => 'Test';
  String get testHint => 'Read the level; set it to the reference (a rise ramps); mute and unmute.';
  String get read => 'Read the level';
  String get toReference => 'To the reference';
  String get down3 => '3 dB down';
  String get setLevel => 'Level';
  String get set => 'Set';
  String get muteIt => 'Mute';
  String get unmuteIt => 'Unmute';
  String levelNow(double? level, String units, bool muted) =>
      level == null ? 'Level not known yet' : 'Now: ${level.toStringAsFixed(1)} ${units == 'fader' ? '(fader)' : 'dB'}${muted ? ', muted' : ''}';
  String get markTested => 'It works: tested today';
  String testedOn(String date) => 'Tested in this hall on $date.';
  String get notTested => 'Not tested in this hall yet.';
  String get noReadBack => 'This route cannot read the level back (Companion): watch the device.';
  String get save => 'Save';
  String get saved => 'Sound saved for this venue.';
  String confirmRiseTitle(String to) => 'Raise the level to $to?';
  String get confirmRiseBody => 'It is above the reference for this hall. It rises slowly (about 0.5 dB a second); the ceiling still holds.';
  String get raise => 'Raise it';
  String failed(String what, String why) => 'Sound processor ($what): $why. Set it by hand.';
  String mismatch(String why) => 'Sound processor: $why. Check it by hand (it is not sent again).';
  String done(String what, double? level) => 'Sound: $what${level == null ? '' : ', ${level.toStringAsFixed(1)}'}';
}
