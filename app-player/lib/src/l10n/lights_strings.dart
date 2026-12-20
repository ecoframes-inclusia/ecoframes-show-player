// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The lights' words (0.34.0, P12a; ADR-0027 point 5): LIGHTS UP, the prompts, the Lights window (the
/// route's settings, the scenes, the technician's confirmations, the test). English here, Greek in
/// [LightsTextEl] (lights_strings_el.dart: every member overridden; test/lights_window_test.dart checks it).
library;

import 'package:player_core/player_core.dart';

class LightsText {
  const LightsText();

  String get lightsUp => 'LIGHTS UP';
  String get lightsUpHeld => 'LIGHTS UP held';
  String get lightsUpTip => 'The house lights to full; cues wait until it is released';
  String get releaseTip => 'Release LIGHTS UP (the scenes go again)';
  String get release => 'Release';
  String sceneName(LightsScene s) => switch (s) {
        LightsScene.walkIn => 'walk-in',
        LightsScene.preShow => 'pre-show',
        LightsScene.film => 'film',
        LightsScene.credits => 'credits',
        LightsScene.intermission => 'intermission',
        LightsScene.end => 'end',
      };
  String byHand(String scene, int level) => 'House lights: $scene, $level % (by hand)';
  String get byHandUp => 'House lights: full (LIGHTS UP, by hand)';
  String failed(String scene, int level, String why) => 'House lights: $scene, $level %: do it by hand ($why)';
  String sent(String scene, int level, double fade) => 'Lights: $scene, $level % over ${fade.toStringAsFixed(fade == fade.roundToDouble() ? 0 : 1)} s';
  String get upSent => 'LIGHTS UP: the house to full';
  String get released => 'LIGHTS UP released: the scenes go again';
  String get heldRefused => 'LIGHTS UP is held: release it first (Shift+U)';

  // ---- the Lights window ------------------------------------------------------------------------

  String title(String venue) => 'Lights: $venue';
  String get open => 'Lights…';
  String get routeHeading => 'The route';
  String routeHint(String via) => 'The venue sends through: $via (chosen in Edit venue). Its settings here.';
  String get noRoute => 'This venue has no lights route: choose one in Edit venue (Lights), then set it up here.';
  String get kitNotYet => "The kit's route (ADR-0018) is not available yet.";
  String get promptRoute => 'By hand: at each scene a banner tells the operator what to do. Nothing to set up.';
  String get channels => 'House channels';
  String get channelsHint => 'One per line: address, 8 or 16 bits, linear or square ("1", "5 16", "10 8 square"). House lighting only.';
  String get universe => 'Universe';
  String get priority => 'sACN priority';
  String get priorityHint => 'Above the desk\'s (100): the desk takes over 2.5 s after the laptop stops';
  String get host => 'Node address (empty = multicast / broadcast)';
  String get serial => 'Serial port (COM3)';
  String get rehearsalHost => 'Rehearsal target';
  String get rehearsalHint => 'A rehearsal sends here, never to the hall';
  String get oscAddress => 'Desk address';
  String get oscPort => 'Desk port';
  String get desk => 'Desk';
  String deskName(OscDesk d) => switch (d) {
        OscDesk.eos => 'ETC Eos (cue n of list 1)',
        OscDesk.chamsys => 'ChamSys (playback n go)',
        OscDesk.ma3 => 'grandMA3 (Go+ Sequence 1 Cue n)',
        OscDesk.custom => 'Custom (/lights/n)',
      };
  String get deskCue => 'Desk cue';
  String get shellyDevices => 'Shelly dimmers';
  String get shellyHint => 'One per line: address, channel ("192.168.1.90 0"); Gen 1 devices: tick below';
  String get shellyGen1 => 'Gen 1 devices';
  String get haUrl => 'Home Assistant address';
  String get haEntities => 'Light entities';
  String get haEntitiesHint => 'One per line: light.house, ...';
  String get haToken => 'Long-lived access token';
  String get tokenHint => "Kept in this laptop's protected settings, never in the venue file";
  String get hueBridge => 'Hue bridge address';
  String get hueLights => 'Hue lights (ids)';
  String get hueLightsHint => 'One per line: the CLIP v2 light ids';
  String get huePair => 'Pair (press the bridge\'s button first)';
  String get huePaired => 'Paired: the key is kept on this laptop.';
  String hueNotPaired(String why) => 'Not paired: $why';
  String get hueKeyKept => 'A key is kept on this laptop.';
  String get scenesHeading => 'Scenes';
  String scenesHint(double min) => 'Each scene\'s level and fade; never shorter than ${min.toStringAsFixed(0)} s (no step, ever).';
  String get level => 'Level %';
  String get fade => 'Fade s';
  String get fadeMin => 'Shortest fade (s)';
  String get autoScenes => 'The show sets the scenes by itself (a film starts: film; an intermission; the end)';
  String get safetyHeading => 'Safety: the venue\'s technician confirms';
  String get houseConfirm => 'Only house lighting is patched or paired here: never exit, emergency, step or aisle lighting.';
  String get cableConfirm => 'We pulled the cable (or stopped the laptop): the node holds, or the desk takes over.';
  String get cableBehaviour => 'What the node did';
  String confirmedOn(String date) => 'confirmed on $date';
  String get testHeading => 'Test';
  String get testHint => 'Each scene as the show sends it, with its fade. Watch the hall.';
  String get testFade => 'Test fade (full, down, full)';
  String get markTested => 'It works: tested today';
  String testedOn(String date) => 'Tested in this hall on $date.';
  String get notTested => 'Not tested in this hall yet.';
  String levelNow(int? level, String? scene) => level == null ? 'Nothing sent yet' : 'Now: ${scene ?? 'LIGHTS UP'}, $level %';
  String get save => 'Save';
  String get saved => 'Lights saved for this venue.';
}
