// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, our item 29): BLACKOUT, and lifting it, act on a HOLD of about 0.5 s (B held, or
/// the on-screen button held, a fill shows the progress) or on a DOUBLE PRESS within 0.4 s: no accidental
/// blackout, still fast in an emergency. The remote's /showplayer/blackout stays immediate (it calls the
/// engine through the services, never this gate).
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:player_core/player_core.dart';

import '../../theme/skin.dart';
import '../shortcuts/action_runner.dart';

/// The hold and double-press rules of the BLACKOUT key and buttons.
class BlackoutGate {
  BlackoutGate({DateTime Function()? clock}) : clock = clock ?? DateTime.now;

  /// How long B or the button is held.
  static const hold = Duration(milliseconds: 500);

  /// The second press within this time of the first acts at once.
  static const doublePress = Duration(milliseconds: 400);

  DateTime Function() clock;

  DateTime? _lastDown;
  PlayerAction? _lastAction;
  Timer? _timer;

  /// The hold in progress (the on-screen button's fill), else null.
  final holding = ValueNotifier<PlayerAction?>(null);

  /// A press of [a] began (a key down without repeats, a pointer down on the button). [isHeld] tells,
  /// when the hold time is over, whether it is still held; [act] runs the action.
  void down(PlayerAction a, {required bool Function() isHeld, required VoidCallback act}) {
    final now = clock();
    final last = _lastDown;
    if (last != null && _lastAction == a && now.difference(last) <= doublePress) {
      _reset();
      act();
      return;
    }
    _timer?.cancel();
    _lastDown = now;
    _lastAction = a;
    holding.value = a;
    _timer = Timer(hold, () {
      _timer = null;
      holding.value = null;
      if (isHeld()) {
        _lastDown = null;
        act();
      }
    });
  }

  /// The press ended before the hold time (the button let go): it counts as the first of a double press.
  void up() {
    _timer?.cancel();
    _timer = null;
    holding.value = null;
  }

  void _reset() {
    _timer?.cancel();
    _timer = null;
    _lastDown = null;
    _lastAction = null;
    holding.value = null;
  }

  /// Tests: forget every press.
  @visibleForTesting
  void reset() => _reset();
}

/// The one gate of the app (the keys and every BLACKOUT button share it).
final blackoutGate = BlackoutGate();

/// Whether [a] is one of the two BLACKOUT actions (B, Shift+B).
bool isBlackoutAction(PlayerAction a) => a == PlayerAction.blackout || a == PlayerAction.blackoutSilent;

/// Whether B is down on the keyboard now (the key path's hold).
bool Function() blackoutKeyHeld = () => HardwareKeyboard.instance.logicalKeysPressed.contains(LogicalKeyboardKey.keyB);

/// The key path: B or Shift+B pressed (no repeats).
void blackoutKeyDown(BuildContext context, PlayerAction a) =>
    blackoutGate.down(a, isHeld: blackoutKeyHeld, act: () {
      if (context.mounted) runAction(context, a);
    });

/// An on-screen BLACKOUT button: hold it about 0.5 s (a fill shows the progress) or press it twice.
/// [child] is the button as drawn; its own onPressed is not used.
class BlackoutHold extends StatefulWidget {
  const BlackoutHold({super.key, required this.child, this.action = PlayerAction.blackout, this.fill, this.radius = 6});

  final Widget child;
  final PlayerAction action;

  /// The progress fill's colour (default: white at 35 %).
  final Color? fill;
  final double radius;

  @override
  State<BlackoutHold> createState() => _BlackoutHoldState();
}

class _BlackoutHoldState extends State<BlackoutHold> {
  bool _down = false;
  DateTime? _since;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    blackoutGate.holding.addListener(_onHolding);
  }

  void _onHolding() {
    final mine = blackoutGate.holding.value == widget.action && _down;
    if (mine && _since == null) {
      _since = blackoutGate.clock();
      _tick = Timer.periodic(const Duration(milliseconds: 33), (_) {
        if (mounted) setState(() {});
      });
    } else if (!mine && _since != null) {
      _since = null;
      _tick?.cancel();
      _tick = null;
    }
    if (mounted) setState(() {});
  }

  double get _progress {
    final since = _since;
    if (since == null) return 0;
    final f = blackoutGate.clock().difference(since).inMicroseconds / BlackoutGate.hold.inMicroseconds;
    return f.clamp(0.0, 1.0);
  }

  @override
  void dispose() {
    blackoutGate.holding.removeListener(_onHolding);
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = _progress;
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) {
        _down = true;
        blackoutGate.down(widget.action, isHeld: () => _down && mounted, act: () {
          if (mounted) runAction(context, widget.action);
        });
        _onHolding();
      },
      onPointerUp: (_) {
        _down = false;
        blackoutGate.up();
      },
      onPointerCancel: (_) {
        _down = false;
        blackoutGate.up();
      },
      child: Stack(children: [
        widget.child,
        if (p > 0)
          Positioned.fill(
            child: IgnorePointer(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(widget.radius),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    key: const Key('blackout-hold-fill'),
                    widthFactor: p,
                    heightFactor: 1,
                    child: ColoredBox(color: widget.fill ?? Skin.of(context).c.onBlackout.withValues(alpha: 0.35)),
                  ),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}
