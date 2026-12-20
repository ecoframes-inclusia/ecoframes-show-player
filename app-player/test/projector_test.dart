// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Projector panel (P6, PJLink; the design notes of the player "Projector"): what it shows, what its
/// buttons send, the questions (turning off and AV mute on always; everything while a film is
/// loaded), the pre-roll banner, and the panel driving the PJLink simulator through the core's
/// ProjectorControl.
library;

import 'dart:async';

import 'package:ecoframes_show_player/src/features/projector/projector_controller.dart';
import 'package:ecoframes_show_player/src/l10n/strings.dart';
import 'package:ecoframes_show_player/src/workspace/layout.dart';
import 'package:ecoframes_show_player/src/workspace/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

import 'support.dart';

String _text(WidgetTester t, String key) => (t.widget<Text>(find.byKey(Key(key)))).data ?? '';

/// The Setup layout with the Projector panel maximised (all of it in sight).
Future<Harness> _setup(WidgetTester t, ProjectorController p, {PlayerState? state, LanguageChoice language = LanguageChoice.en}) async {
  final h = await pumpScreen(t, level: UserLevel.technician, state ?? idleState(), layout: NamedLayout.setup, projector: p, language: language);
  h.workspace.apply(const ToggleMaximised(PanelId.projector));
  await t.pump();
  return h;
}

void main() {
  testWidgets('no projector control in the show file: the hint, no chip', (t) async {
    await _setup(t, ProjectorController.none());
    expect(find.textContaining('No projector control in this show file'), findsOneWidget);
    expect(find.byKey(const Key('projector-power')), findsNothing);
  });

  testWidgets('what it shows: power, AV mute, input, lamp hours, errors, the commands and answers', (t) async {
    await _setup(t, ProjectorController(projectorOn(), null, commands: FakeProjector()));
    expect(find.text('Hall 1  ·  EPSON EB-L1505U  ·  192.168.1.60'), findsOneWidget);
    expect(_text(t, 'projector-power'), 'ON');
    expect(_text(t, 'projector-mute'), 'off');
    expect(find.text('Digital 1 (31)'), findsOneWidget);
    expect(_text(t, 'projector-lamp'), '1234 h');
    expect(_text(t, 'projector-errors'), 'none reported');
    expect(find.text('%1AVMT 30  ->  ERR3  (38 ms)'), findsOneWidget);
    expect(find.textContaining('ERR3: busy, e.g. warming up or cooling down'), findsOneWidget);
  });

  testWidgets('warming up and cooling down; a laser; errors', (t) async {
    final views = StreamController<ProjectorView>.broadcast(sync: true);
    final p = ProjectorController(projectorOn(power: ProjectorPower.warming), views.stream, commands: FakeProjector());
    await _setup(t, p);
    expect(_text(t, 'projector-power'), 'WARMING UP');
    views.add(ProjectorView(
        configured: true,
        host: '192.168.1.60',
        online: true,
        power: ProjectorPower.cooling,
        lamps: const [],
        errors: PjlinkErrors.parse('020100')));
    await t.pump();
    expect(_text(t, 'projector-power'), 'COOLING DOWN');
    expect(_text(t, 'projector-lamp'), 'not reported (no lamp, or a laser)');
    expect(_text(t, 'projector-errors'), 'lamp: ERROR, cover: warning');
    // nothing can be sent while it cools down
    expect(t.widget<OutlinedButton>(find.descendant(of: find.byKey(const Key('projector-off')), matching: find.byType(OutlinedButton))).onPressed,
        isNull);
  });

  testWidgets('turning it on goes at once; off asks first; AV mute on asks; no film: unconfirmed', (t) async {
    final fake = FakeProjector();
    final views = StreamController<ProjectorView>.broadcast(sync: true);
    await _setup(t, ProjectorController(projectorOn(power: ProjectorPower.off), views.stream, commands: fake));
    await t.tap(find.byKey(const Key('projector-on')));
    await t.pumpAndSettle();
    expect(fake.sent.single, (ProjectorCommandKind.powerOn, null, false));
    views.add(projectorOn());
    await t.pump();
    await t.tap(find.byKey(const Key('projector-off')));
    await t.pumpAndSettle();
    expect(find.text('Send it to the projector?'), findsOneWidget);
    expect(find.textContaining('needs its cool-down'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(fake.sent, hasLength(1), reason: 'Esc: nothing sent');
    await t.tap(find.byKey(const Key('projector-mute-on')));
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(fake.sent.last, (ProjectorCommandKind.muteOn, null, false));
  });

  testWidgets('while a film is loaded every command asks, and goes confirmed', (t) async {
    final fake = FakeProjector()..film = true;
    final views = StreamController<ProjectorView>.broadcast(sync: true);
    await _setup(t, ProjectorController(projectorOn(mute: const AvMute(video: true, audio: true)), views.stream, commands: fake),
        state: playingState());
    await t.tap(find.byKey(const Key('projector-mute-off')));
    await t.pumpAndSettle();
    expect(find.textContaining('A film is loaded: the audience may see it.'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(fake.sent.single, (ProjectorCommandKind.muteOff, null, true));
    // the input from the projector's own list
    await t.tap(find.byKey(const Key('projector-input')));
    await t.pumpAndSettle();
    await t.tap(find.text('Digital 2 (32)').last);
    await t.pumpAndSettle();
    expect(find.textContaining('Switch the projector to input Digital 2 (32) now?'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(fake.sent.last, (ProjectorCommandKind.input, '32', true));
  });

  testWidgets('the pre-roll banner shows whatever panel is hidden, and says which key brings the panel back', (t) async {
    final h = await pumpScreen(t, armedState(),
        schedule: scheduleView(main: StartStatus.armed),
        projector: ProjectorController(projectorOn(power: ProjectorPower.off), null, commands: FakeProjector()));
    h.playback.projectorBanners = const [
      Msg('projector.preroll_off', 'A timed start is armed and the projector is OFF: turn it on now (Projector panel); it needs its warm-up'),
    ];
    await t.pump();
    expect(find.byKey(const Key('attention-projector-0')), findsOneWidget);
    expect(find.textContaining('PROJECTOR: A timed start is armed and the projector is OFF'), findsOneWidget);
    expect(find.text('Ctrl+P shows Projector'), findsOneWidget);
    h.playback.projectorBanners = const [];
    await t.pump();
    expect(find.byKey(const Key('attention-projector-0')), findsNothing);
  });

  testWidgets('Ctrl+P shows and hides the panel; in the Setup layout it sits collapsed with its power', (t) async {
    // 0.15.0: hidden in the Show layout (the bottom bar names the projector; a pre-roll problem is a
    // banner), collapsed in Setup.
    final h = await pumpScreen(t, idleState(),
        layout: NamedLayout.setup, projector: ProjectorController(projectorOn(), null, commands: FakeProjector()));
    expect(Layouts.show.isVisible(PanelId.projector), isFalse);
    expect(h.workspace.state.layout.isCollapsed(PanelId.projector), isTrue);
    expect(_text(t, 'projector-power'), 'ON', reason: 'the header shows the power');
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyP);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pump();
    expect(h.workspace.state.inSight(PanelId.projector), isTrue);
  });

  testWidgets('in Greek', (t) async {
    await _setup(t, ProjectorController(projectorOn(power: ProjectorPower.warming), null, commands: FakeProjector()),
        language: LanguageChoice.el);
    expect(find.text('ΠΡΟΒΟΛΕΑΣ'), findsOneWidget);
    expect(_text(t, 'projector-power'), 'ΠΡΟΘΕΡΜΑΝΣΗ');
    expect(find.text('Ψηφιακή 1 (31)'), findsOneWidget);
    expect(find.textContaining('Ο προβολέας δεν μπορεί να κάνει το %1AVMT 30 τώρα'), findsOneWidget);
  });

  testWidgets('against the PJLink simulator: the panel turns a projector on through its warm-up', (t) async {
    late PjlinkSimulator sim;
    late ProjectorControl control;
    await t.runAsync(() async {
      sim = PjlinkSimulator(password: 'secret', warmUp: const Duration(milliseconds: 300), power: ProjectorPower.off);
      await sim.start();
      control = ProjectorControl(PjlinkClient('127.0.0.1', port: sim.port, password: 'secret', timeout: const Duration(seconds: 10)),
          pollInterval: const Duration(milliseconds: 200), fastInterval: const Duration(milliseconds: 100));
      control.start();
      await control.views.firstWhere((v) => v.online && v.power == ProjectorPower.off);
    });
    final cmds = _ControlCommands(control);
    final p = ProjectorController(control.view, control.views, commands: cmds);
    await _setup(t, p);
    expect(_text(t, 'projector-power'), 'OFF');
    await t.tap(find.byKey(const Key('projector-on')));
    // the command runs on real sockets: let it, and the polls after it, go
    await pumpUntil(t, () => p.view.power == ProjectorPower.on, 'the projector on');
    expect(_text(t, 'projector-power'), 'ON');
    expect(find.textContaining('%1POWR 1  ->  OK'), findsOneWidget);
    expect(sim.commands, contains('%1POWR 1'));
    await t.runAsync(() async {
      await control.stop();
      await sim.stop();
    });
    p.dispose();
  });
}

class _ControlCommands implements ProjectorCommands {
  _ControlCommands(this.control);

  final ProjectorControl control;

  @override
  bool get projectorFilmLoaded => false;

  @override
  Future<ProjectorExchange?> projectorCommand(ProjectorCommandKind k, {String? input, bool confirmed = false}) => switch (k) {
        ProjectorCommandKind.powerOn => control.powerOn(confirmed: confirmed),
        ProjectorCommandKind.powerOff => control.powerOff(confirmed: confirmed),
        ProjectorCommandKind.muteOn => control.avMute(true, confirmed: confirmed),
        ProjectorCommandKind.muteOff => control.avMute(false, confirmed: confirmed),
        ProjectorCommandKind.input => control.setInput(input!, confirmed: confirmed),
      };
}
