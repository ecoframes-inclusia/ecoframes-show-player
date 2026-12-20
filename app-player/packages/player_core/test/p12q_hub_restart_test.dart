// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.46.0 (P12q; a request of 2026-10-24, bench series 3): Inclusia restarts and the laptop's USB card
/// vanishes; [HubRestartWatch] on a fake list of Windows' outputs (no hardware here): the card gone during a film
/// and between films, mpv lost with it or not, the card back by its USB ID or its name (both brands, another
/// endpoint id), and what the app then does (mpv again on the card, the film resumed or offered).
library;

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

const _lead = LeadInfo(leadMs: 0, tMs: 0, tFromHub: false, lagMs: 0);
const _show = Show(items: [
  ShowItem(id: 'a', film: 'a.mkv', title: 'Film A'),
  ShowItem(id: 'b', film: 'b.mkv', title: 'Film B'),
]);

const _hub = AudioEndpoint(id: 'wasapi/{hub4}', name: 'Speakers (Inclusia Hub 4ch)', usbId: '303A:8201', active: true);

/// The same card after the restart: Windows may give it another endpoint id; an unflashed kit says "Auracast".
const _hubAgain = AudioEndpoint(id: 'wasapi/{hub4-new}', name: 'Speakers (Auracast Hub 4ch)', usbId: '303A:8201', active: true);

/// No USB ID readable: found by its name.
const _hubByName = AudioEndpoint(id: 'wasapi/{hub4-name}', name: 'Speakers (Inclusia Hub 4ch)', active: true);
const _jack = AudioEndpoint(id: 'wasapi/{jack}', name: 'Speakers (Realtek(R) Audio)', active: true, isDefault: true, mixChannels: 2);

const _audio = AudioConfig(output: AudioOutput.hub, device: 'wasapi/{hub4}', channels: 4, deviceName: 'Inclusia Hub 4ch');
const _ready = EngineStatus(EngineHealth.ready);

PlayerState _black() => const PlayerState(engine: _ready, show: _show, lead: _lead);
PlayerState _holding() => const PlayerState(engine: _ready, show: _show, lead: _lead, output: Output.holding);
PlayerState _playing(double at, {bool paused = false}) =>
    PlayerState(engine: _ready, show: _show, lead: _lead, output: Output.film, itemIndex: 0, started: true, paused: paused, position: at);

void main() {
  final t0 = DateTime.utc(2026, 10, 24, 20);
  DateTime at(int s) => t0.add(Duration(seconds: s));

  List<HubRestartStep> look(HubRestartWatch w, List<AudioEndpoint> eps, int s,
          {PlayerState? st, AudioConfig audio = _audio, bool mpvReady = true, AudioConfig? mpvAudio = _audio}) =>
      w.look(eps, audio: audio, st: st ?? _black(), mpvReady: mpvReady, mpvAudio: mpvAudio, now: at(s));

  T one<T>(List<HubRestartStep> steps) => steps.whereType<T>().single;

  test('the card present: nothing; another output (the hall, none): nothing', () {
    final w = HubRestartWatch();
    expect(look(w, const [_hub, _jack], 0), isEmpty);
    expect(look(w, const [_jack], 2, audio: const AudioConfig(output: AudioOutput.hall, device: 'wasapi/{jack}')), isEmpty);
    expect(look(w, const [], 4, audio: const AudioConfig(output: AudioOutput.none)), isEmpty);
    expect(w.phase, HubRestartPhase.idle);
  });

  test('a card Windows sets up again (gone for one look) is not followed', () {
    final w = HubRestartWatch();
    expect(look(w, const [_jack], 0, st: _playing(100)), isEmpty);
    expect(look(w, const [_hub, _jack], 2, st: _playing(102)), isEmpty);
    expect(w.phase, HubRestartPhase.idle);
    expect(w.film, isNull);
  });

  test('mpv lost with the card during a film: banner and log; back by its USB ID under another id: mpv on it, the film resumes 5 s back', () {
    final w = HubRestartWatch();
    w.engineLost(_playing(1200.0), at(0));
    // mpv was started again without sound (MpvSupervisor.beforeRestart): black, ao=null
    const none = AudioConfig(output: AudioOutput.none, channels: 4);
    expect(look(w, const [_jack], 1, mpvAudio: none), isEmpty);
    final gone = look(w, const [_jack], 3, mpvAudio: none);
    expect(w.phase, HubRestartPhase.gone);
    expect(one<HubRestartBanner>(gone).msg!.code, 'hub_restart.gone_film');
    expect(one<HubRestartBanner>(gone).msg!.en, contains('during Film A'));
    expect(one<HubRestartLog>(gone).what, 'hub_card_gone');
    expect(one<HubRestartLog>(gone).data, containsPair('position', 1200.0));
    expect(w.holdsAuto(at(3), _black()), isTrue, reason: 'an automatic show waits for the card, not the hall');
    expect(look(w, const [_jack], 20, mpvAudio: none), isEmpty);
    // back 35 s later, under a new endpoint id and the old brand
    final back = look(w, const [_hubAgain, _jack], 38, mpvAudio: none);
    expect(w.phase, HubRestartPhase.back);
    expect(one<HubRestartLog>(back).data, containsPair('after_s', 35.0));
    expect(one<HubRestartBanner>(back).msg!.code, 'hub_restart.back');
    final mpv = one<HubRestartMpv>(back);
    expect(mpv.audio.output, AudioOutput.hub);
    expect(mpv.audio.device, 'wasapi/{hub4-new}');
    expect(mpv.audio.deviceName, 'Auracast Hub 4ch');
    // mpv up on it: the film plays again from 5 s before, the banner goes
    final done = look(w, const [_hubAgain, _jack], 40, st: _holding(), mpvAudio: mpv.audio);
    final r = one<HubRestartResume>(done);
    expect(r.film.id, 'a');
    expect(r.position, 1195.0);
    expect(r.fadeInS, 2);
    expect(one<HubRestartBanner>(done).msg, isNull);
    expect(one<HubRestartLog>(done).what, 'hub_restart_resume');
    expect(w.phase, HubRestartPhase.idle);
    expect(w.holdsAuto(at(40), _black()), isFalse);
  });

  test('found by its name when no USB ID is readable', () {
    final w = HubRestartWatch();
    w.engineLost(_playing(60), at(0));
    look(w, const [], 1);
    look(w, const [], 3);
    final back = look(w, const [_hubByName], 10, mpvAudio: const AudioConfig(output: AudioOutput.none));
    expect(one<HubRestartMpv>(back).audio.device, 'wasapi/{hub4-name}');
  });

  test('mpv kept running and the film went on (silent): its sound opens again on the card, nothing resumes', () {
    final w = HubRestartWatch();
    look(w, const [_jack], 0, st: _playing(500));
    look(w, const [_jack], 2, st: _playing(502));
    expect(w.phase, HubRestartPhase.gone);
    expect(w.holdsAuto(at(2), _playing(502)), isFalse, reason: 'a film still playing moves to the hall as in 0.43.0');
    final back = look(w, const [_hub, _jack], 30, st: _playing(530));
    final re = one<HubRestartReopen>(back);
    expect(re.audio.device, 'wasapi/{hub4}');
    expect(back.whereType<HubRestartMpv>(), isEmpty, reason: 'never a restart under a playing film');
    final done = look(w, const [_hub, _jack], 32, st: _playing(532));
    expect(done.whereType<HubRestartResume>(), isEmpty);
    expect(done.whereType<HubRestartOffer>(), isEmpty);
    expect(one<HubRestartBanner>(done).msg, isNull);
  });

  test('between films (black): gone and back; mpv again on the card when it was lost; no film to resume', () {
    final w = HubRestartWatch();
    look(w, const [_jack], 0);
    final gone = look(w, const [_jack], 2);
    expect(one<HubRestartBanner>(gone).msg!.code, 'hub_restart.gone');
    // mpv kept running on the same id (it never opened the card between films): nothing to restart
    final back = look(w, const [_hub, _jack], 20);
    expect(back.whereType<HubRestartMpv>(), isEmpty);
    final done = look(w, const [_hub, _jack], 22);
    expect([for (final s in done) s.runtimeType], [HubRestartBanner]);
    expect(w.phase, HubRestartPhase.idle);
  });

  test('the rule: paused, used meanwhile, or away too long: offered to the operator, never resumed by itself', () {
    // paused
    var w = HubRestartWatch();
    w.engineLost(_playing(300, paused: true), at(0));
    look(w, const [], 1);
    look(w, const [], 3);
    look(w, const [_hub], 10, mpvAudio: const AudioConfig(output: AudioOutput.none));
    var done = look(w, const [_hub], 12, st: _holding());
    expect(one<HubRestartOffer>(done).why.code, 'hub_restart.why.paused');
    expect(one<HubRestartOffer>(done).position, 295.0);
    // the operator put another film up meanwhile (on the hall output or silent)
    w = HubRestartWatch();
    w.engineLost(_playing(300), at(0));
    look(w, const [], 1);
    look(w, const [], 3);
    look(w, const [], 5, st: PlayerState(engine: _ready, show: _show, lead: _lead, output: Output.film, itemIndex: 1, started: true, paused: false));
    look(w, const [], 7, st: _black());
    look(w, const [_hub], 10, mpvAudio: const AudioConfig(output: AudioOutput.none));
    done = look(w, const [_hub], 12, st: _holding());
    expect(one<HubRestartOffer>(done).why.code, 'hub_restart.why.operator');
    // away longer than 3 min
    w = HubRestartWatch();
    w.engineLost(_playing(300), at(0));
    look(w, const [], 1);
    look(w, const [], 3);
    expect(w.holdsAuto(at(100), _black()), isTrue);
    final over = look(w, const [], 200);
    expect(one<HubRestartLog>(over).what, 'hub_restart_wait_over');
    expect(w.holdsAuto(at(200), _black()), isFalse, reason: 'an automatic show may move to the hall now');
    look(w, const [_hub], 260, mpvAudio: const AudioConfig(output: AudioOutput.none));
    done = look(w, const [_hub], 262, st: _holding());
    expect(one<HubRestartOffer>(done).why.code, 'hub_restart.why.long');
    expect(one<HubRestartOffer>(done).why.en, 'the card was away 259 s (more than 180 s)');
  });

  test('gone again before mpv was up on it: back to waiting; an output changed meanwhile: the watch lets go', () {
    final w = HubRestartWatch();
    w.engineLost(_playing(90), at(0));
    look(w, const [], 1);
    look(w, const [], 3);
    look(w, const [_hub], 10, mpvReady: false);
    expect(w.phase, HubRestartPhase.back);
    final again = look(w, const [], 12, mpvReady: false);
    expect(w.phase, HubRestartPhase.gone);
    expect(one<HubRestartBanner>(again).msg!.code, 'hub_restart.gone_film');
    // the automatic show moved to the hall (0.43.0): its note says so, the watch's banner goes
    final hall = look(w, const [_jack], 14, audio: const AudioConfig(output: AudioOutput.hall, device: 'wasapi/{jack}'));
    expect(one<HubRestartBanner>(hall).msg, isNull);
    expect(w.phase, HubRestartPhase.idle);
  });

  test('mpv lost while the card stays: an ordinary crash (the app\'s resume offer), not the watch\'s', () {
    final w = HubRestartWatch();
    w.engineLost(_playing(700), at(0));
    expect(look(w, const [_hub], 2), isEmpty);
    expect(look(w, const [_hub], 20), isEmpty);
    // later the card goes (a restart much later): the old film is not taken
    look(w, const [], 30);
    final gone = look(w, const [], 32);
    expect(one<HubRestartBanner>(gone).msg!.code, 'hub_restart.gone');
    expect(w.film, isNull);
  });

  test('hubCardNow: by the device id first, else the USB ID, else the name; two cards of the count: none', () {
    expect(hubCardNow(_audio, const [_hub, _jack])!.endpoint.id, 'wasapi/{hub4}');
    expect(hubCardNow(_audio, const [_hubAgain])!.endpoint.id, 'wasapi/{hub4-new}');
    expect(hubCardNow(_audio, const [_hubByName])!.card.name, 'Inclusia Hub 4ch');
    expect(hubCardNow(_audio, const [_jack]), isNull);
    expect(hubCardNow(_audio, const [_hubAgain, _hubByName]), isNull, reason: 'which one is not clear');
    const off = AudioEndpoint(id: 'wasapi/{hub4}', name: 'Speakers (Inclusia Hub 4ch)', usbId: '303A:8201', active: false);
    expect(hubCardNow(_audio, const [off]), isNull, reason: 'unplugged');
  });

  test('hubBackAudio: a hub show keeps its channels and takes the new id; an automatic show chooses again', () {
    final c = hubCardNow(_audio, const [_hubAgain])!;
    final a = hubBackAudio(_audio, const [_hubAgain], c);
    expect((a.output, a.device, a.channels), (AudioOutput.hub, 'wasapi/{hub4-new}', 4));
    const auto = AudioConfig(output: AudioOutput.auto, channels: 4);
    final chosen = chooseSoundOutput(auto, const [_hub, _jack]);
    final back = hubBackAudio(chosen, const [_hubAgain, _jack], c);
    expect((back.output, back.device, back.isAuto), (AudioOutput.hub, 'wasapi/{hub4-new}', true));
  });
}
