// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Golden screenshots of the operator screen (1440 x 900): idle, playing, blackout, kit offline;
/// timed starts (P2): the countdown, armed, a missed start; the pre-show checks sheet; P3: the
/// subtitle controls, the metadata strip (in every film state, and with a warning), the USB meters
/// (live in every kit state; polled and clipping), the in and out points, the confidence monitor.
/// P5: every skin with the Show layout (also docs/shots for us), the Rehearsal and Setup
/// layouts, a maximised panel, the banners of hidden panels, the settings. P6: the main screens in
/// Greek too (`el_*`), the F1 sheet, the Projector panel and a projector banner of a timed start's
/// pre-roll.
/// Made on Windows; `flutter test --update-goldens test/golden_test.dart` renews them after an
/// intended change of the look.
@Tags(['golden'])
library;

import 'dart:async';
import 'dart:io';

import 'package:ecoframes_show_player/src/features/checks/checks_controller.dart';
import 'package:ecoframes_show_player/src/features/monitor/monitor_controller.dart';
import 'package:ecoframes_show_player/src/features/playlist/thumb_controller.dart';
import 'package:ecoframes_show_player/src/features/projector/projector_controller.dart';
import 'package:ecoframes_show_player/src/features/showlog/log_controller.dart';
import 'package:ecoframes_show_player/src/theme/skin.dart';
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

void main() {
  Future<void> shot(WidgetTester t, String name) async {
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
  }

  testWidgets('idle', (t) async {
    await pumpScreen(t, idleState());
    await shot(t, 'idle');
  });

  testWidgets('playing', (t) async {
    await pumpScreen(t, playingState());
    await shot(t, 'playing');
  });

  // The default layout since the decision of 2026-10-02 (the operator guide's first picture).
  testWidgets('the default Setup layout while a film plays', (t) async {
    await pumpScreen(t, playingState(), layout: NamedLayout.setup);
    await shot(t, 'setup_playing');
  });

  testWidgets('blackout', (t) async {
    await pumpScreen(t, playingState(blackout: true));
    await shot(t, 'blackout');
  });

  testWidgets('kit offline', (t) async {
    final s = PlayerState(
      engine: readyEngine,
      show: demoShow,
      showPath: r'D:\shows\day1.show.json',
      output: Output.film,
      itemIndex: 0,
      selected: 0,
      lastPlayed: 0,
      paused: true,
      position: 0,
      duration: 312.5,
      rate: FrameRate.fps25,
      lead: computeLead(demoShow.sync),
      appliedLead: computeLead(demoShow.sync),
    );
    await pumpScreen(t, s, kit: kitOffline());
    await shot(t, 'kit_offline');
  });

  testWidgets('countdown (timed start waiting)', (t) async {
    await pumpScreen(t, timedIdleState(), schedule: scheduleView(armMin: 10));
    await shot(t, 'countdown');
  });

  testWidgets('armed', (t) async {
    await pumpScreen(t, armedState(), schedule: scheduleView(main: StartStatus.armed));
    await shot(t, 'armed');
  });

  testWidgets('missed start', (t) async {
    final a = ScheduleAlert(
      index: 0,
      title: 'Opening',
      planned: DateTime.utc(2026, 10, 1, 18),
      missed: true,
      reason: "the laptop's clock moved 47 min while 0.3 s passed (the laptop slept, or its clock was changed)",
      reasonMsg: const Msg('sched.clock_moved',
          "the laptop's clock moved 47 min while 0.3 s passed (the laptop slept, or its clock was changed)",
          {'wall': '47 min', 'mono': '0.3 s'}),
    );
    final st = timedIdleState();
    await pumpScreen(
        t,
        PlayerState(engine: st.engine, show: st.show, showPath: st.showPath, output: st.output, selected: 0, lead: st.lead),
        schedule: scheduleView(opening: StartStatus.missed, openingNote: missedNote, alerts: [a], armMin: 10));
    await shot(t, 'missed_start');
  });

  testWidgets('dual subtitles (P3)', (t) async {
    await pumpScreen(t, subtitledState());
    await shot(t, 'subtitles');
  });

  testWidgets('the metadata strip with warnings (P3)', (t) async {
    const bad = MediaView(
      video: demoMediaVideo,
      fps: 24,
      hwdec: 'd3d11va',
      audioIn: AudioFormat(samplerate: 48000, channels: 'quad', channelCount: 4, format: 's16'),
      audioOut: AudioFormat(samplerate: 48000, channels: 'quad', channelCount: 4, format: 's16'),
      ao: 'wasapi',
      frameDrops: 14,
      decoderDrops: 0,
      warningMsgs: [Msg('media.drops', 'dropped frames: 14 so far (last at 01:12:40)', {'n': 14, 'at': '01:12:40'})],
    );
    await pumpScreen(t, playingState(media: bad));
    await shot(t, 'metadata_warning');
  });

  testWidgets('the USB meters: polled after BUSY, a channel clipping (P3)', (t) async {
    await pumpScreen(t, playingState(), kit: kitBusyClipping());
    await shot(t, 'meters');
  });

  testWidgets('in and out points, the out point pending (P3)', (t) async {
    await pumpScreen(t, withPoints(outActive: null));
    await shot(t, 'in_out');
  });

  testWidgets('the confidence monitor on (P3)', (t) async {
    final views = StreamController<MonitorView>.broadcast(sync: true);
    await pumpScreen(t, subtitledState(), monitor: MonitorController(const MonitorView(on: true), views.stream));
    views.add(MonitorView(on: true, frame: await monitorFrame(t)));
    await t.pump();
    await shot(t, 'monitor');
  });

  testWidgets('pre-show checks', (t) async {
    await pumpScreen(t, idleState(), checks: ChecksController(results: sampleChecks, ranAt: DateTime.utc(2026, 10, 1, 17, 40, 12)));
    await t.sendKeyEvent(LogicalKeyboardKey.keyC);
    await t.pumpAndSettle();
    await shot(t, 'checks');
  });

  // ---- P5: skins and layouts -------------------------------------------------------------------

  /// Posters for the first three items (the test pattern), decoded ahead as the playlist shows them.
  Future<ThumbController> posters(WidgetTester t) async {
    final c = ThumbController();
    final bytes = File('test/assets/monitor_frame.jpg').readAsBytesSync();
    for (final it in demoShow.items.take(3)) {
      c.put(demoShow.resolve(it.film), bytes);
    }
    return c;
  }

  Future<void> decodePosters(WidgetTester t, ThumbController c) async {
    await t.runAsync(() async {
      final ctx = t.element(find.byType(Scaffold).first);
      for (final it in demoShow.items.take(3)) {
        final b = c.of(demoShow.resolve(it.film));
        if (b != null) await precacheImage(ResizeImage(MemoryImage(b), width: 128), ctx);
      }
    });
    await t.pump();
  }

  final dayLog = LogController(initial: [
    {'local': '20:40:12', 'type': 'app_start', 'version': '0.6.0'},
    {'local': '20:40:13', 'type': 'show_open', 'title': 'EcoFrames 2026, day 1, main hall'},
    {'local': '20:41:02', 'type': 'checks'},
    {'local': '21:00:00', 'type': 'started', 'title': 'Opening'},
    {'local': '21:06:41', 'type': 'ended', 'title': 'Opening'},
    {'local': '21:10:00', 'type': 'started', 'title': 'The River Remembers'},
    {'local': '21:31:18', 'type': 'refused', 'action': 'next', 'reason': 'the output is locked while a film plays'},
  ]);

  for (final id in Skins.ids) {
    testWidgets('skin $id, the Show layout', (t) async {
      final th = await posters(t);
      await pumpScreen(t, subtitledState(), skin: id, thumbs: th);
      await decodePosters(t, th);
      await shot(t, 'skin_$id');
    });
  }

  // (0.15.0: the built-in layouts in English and Greek at 1920 x 1080 and 1440 x 900 are
  // test/layouts_golden_test.dart's.)

  testWidgets('a panel maximised (the timecode)', (t) async {
    final h = await pumpScreen(t, playingState());
    h.workspace.apply(const ToggleMaximised(PanelId.timecode));
    await t.pump();
    await shot(t, 'maximised');
  });

  testWidgets('Now playing and Kit hidden: a missed start, the alarms and the kit offline as banners', (t) async {
    final st = timedIdleState();
    final h = await pumpScreen(
        t,
        PlayerState(engine: st.engine, show: st.show, showPath: st.showPath, output: st.output, selected: 0, lead: st.lead,
            alarms: const [Msg('audio.no_output', 'mpv did not open the audio output within 8 s (exclusive mode refused? another player on the card?)', {'s': 8, 'hub': true})]),
        kit: kitOffline(),
        schedule: scheduleView(
            opening: StartStatus.missed,
            armMin: 10,
            alerts: [
              ScheduleAlert(
                  index: 0,
                  title: 'Opening',
                  planned: DateTime.utc(2026, 10, 1, 18),
                  missed: true,
                  reason: 'the Show Player did not run for 47 min (the laptop slept?)',
                  reasonMsg: const Msg('sched.stalled', 'the Show Player did not run for 47 min (the laptop slept?)', {'mono': '47 min'})),
            ]));
    h.workspace
      ..apply(const SetPanelVisible(PanelId.nowPlaying, false))
      ..apply(const SetPanelVisible(PanelId.kit, false));
    await t.pump();
    await shot(t, 'hidden_banners');
  });

  testWidgets('the settings: the skins', (t) async {
    await pumpScreen(t, idleState(), skin: 'studio');
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.comma);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    await shot(t, 'settings');
  });

  // ---- P6: the projector, the F1 sheet, and the main screens in Greek ------------------------------

  ProjectorController projector([ProjectorView? v]) => ProjectorController(v ?? projectorOn(), null, commands: FakeProjector());

  /// A timed start armed while the projector is off: the pre-roll's banner over the workspace.
  Future<void> preroll(WidgetTester t, LanguageChoice language) async {
    final h = await pumpScreen(t, armedState(),
        schedule: scheduleView(main: StartStatus.armed),
        projector: projector(projectorOn(power: ProjectorPower.off)),
        language: language);
    h.playback.projectorBanners = const [
      Msg('projector.preroll_off',
          'A timed start is armed and the projector is OFF: turn it on now (Projector panel); it needs its warm-up',
          {'title': 'The River Remembers', 'host': '192.168.1.60'}),
    ];
    await t.pump();
  }

  Future<void> keys(WidgetTester t, LanguageChoice language) async {
    await pumpScreen(t, idleState(), language: language);
    await t.sendKeyEvent(LogicalKeyboardKey.f1);
    await t.pumpAndSettle();
  }

  Future<void> setupWithProjector(WidgetTester t, LanguageChoice language) async {
    await pumpScreen(t, withPoints(),
        layout: NamedLayout.setup,
        log: dayLog,
        schedule: scheduleView(armMin: 10),
        projector: projector(),
        language: language,
        checks: ChecksController(results: sampleChecks, ranAt: DateTime.utc(2026, 10, 1, 17, 40, 12)));
  }

  testWidgets('the Projector panel (the Setup layout)', (t) async {
    await setupWithProjector(t, LanguageChoice.en);
    await shot(t, 'projector');
  });

  testWidgets('a projector banner in a timed start\'s pre-roll', (t) async {
    await preroll(t, LanguageChoice.en);
    await shot(t, 'preroll');
  });

  testWidgets('the F1 sheet', (t) async {
    await keys(t, LanguageChoice.en);
    await shot(t, 'keys');
  });

  group('in Greek', () {
    const el = LanguageChoice.el;

    testWidgets('idle', (t) async {
      await pumpScreen(t, idleState(), language: el);
      await shot(t, 'el_idle');
    });

    testWidgets('playing', (t) async {
      await pumpScreen(t, playingState(), language: el);
      await shot(t, 'el_playing');
    });

    testWidgets('the default Setup layout while a film plays', (t) async {
      await pumpScreen(t, playingState(), language: el, layout: NamedLayout.setup);
      await shot(t, 'el_setup_playing');
    });

    testWidgets('blackout', (t) async {
      await pumpScreen(t, playingState(blackout: true), language: el);
      await shot(t, 'el_blackout');
    });

    testWidgets('countdown', (t) async {
      await pumpScreen(t, timedIdleState(), schedule: scheduleView(armMin: 10), language: el);
      await shot(t, 'el_countdown');
    });

    testWidgets('armed', (t) async {
      await pumpScreen(t, armedState(), schedule: scheduleView(main: StartStatus.armed), language: el);
      await shot(t, 'el_armed');
    });

    testWidgets('missed start', (t) async {
      final st = timedIdleState();
      await pumpScreen(
          t,
          PlayerState(engine: st.engine, show: st.show, showPath: st.showPath, output: st.output, selected: 0, lead: st.lead),
          schedule: scheduleView(
              opening: StartStatus.missed,
              openingNote: missedNote,
              armMin: 10,
              alerts: [
                ScheduleAlert(
                    index: 0,
                    title: 'Opening',
                    planned: DateTime.utc(2026, 10, 1, 18),
                    missed: true,
                    reason: 'the Show Player did not run for 47 min (the laptop slept?)',
                    reasonMsg: const Msg('sched.stalled', 'the Show Player did not run for 47 min (the laptop slept?)',
                        {'mono': '47 min'})),
              ]),
          language: el);
      await shot(t, 'el_missed_start');
    });

    testWidgets('pre-show checks', (t) async {
      await pumpScreen(t, idleState(),
          checks: ChecksController(results: sampleChecks, ranAt: DateTime.utc(2026, 10, 1, 17, 40, 12)), language: el);
      await t.sendKeyEvent(LogicalKeyboardKey.keyC);
      await t.pumpAndSettle();
      await shot(t, 'el_checks');
    });

    testWidgets('Now playing and Kit hidden: the banners', (t) async {
      final st = timedIdleState();
      final h = await pumpScreen(
          t,
          PlayerState(engine: st.engine, show: st.show, showPath: st.showPath, output: st.output, selected: 0, lead: st.lead,
              alarms: const [
                Msg('audio.no_output', 'mpv did not open the audio output within 8 s (exclusive mode refused? another player on the card?)',
                    {'s': 8, 'hub': true}),
              ]),
          kit: kitOffline(),
          schedule: scheduleView(opening: StartStatus.missed, armMin: 10, alerts: [
            ScheduleAlert(
                index: 0,
                title: 'Opening',
                planned: DateTime.utc(2026, 10, 1, 18),
                missed: true,
                reason: 'the Show Player did not run for 47 min (the laptop slept?)',
                reasonMsg: const Msg('sched.stalled', 'the Show Player did not run for 47 min (the laptop slept?)', {'mono': '47 min'})),
          ]),
          language: el);
      h.workspace
        ..apply(const SetPanelVisible(PanelId.nowPlaying, false))
        ..apply(const SetPanelVisible(PanelId.kit, false));
      await t.pump();
      await shot(t, 'el_hidden_banners');
    });

    testWidgets('the Projector panel (the Setup layout)', (t) async {
      await setupWithProjector(t, el);
      await shot(t, 'el_projector');
    });

    testWidgets('a projector banner in the pre-roll', (t) async {
      await preroll(t, el);
      await shot(t, 'el_preroll');
    });

    testWidgets('the F1 sheet', (t) async {
      await keys(t, el);
      await shot(t, 'el_keys');
    });

    testWidgets('the settings: the language and the skins', (t) async {
      await pumpScreen(t, idleState(), language: el);
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.comma);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      await shot(t, 'el_settings');
    });
  });
}
