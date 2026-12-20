// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The source viewer's picture (P11b): a native child window of the operator window (the Windows
/// runner's channel `ecoframes/source`, windows/runner/flutter_window.cpp) that the source viewer's
/// mpv draws into (`--wid`), kept over the Source panel's picture area. Flutter cannot draw over a
/// native window, so it is hidden whenever something opens over the operator screen (a dialog, a
/// menu, the F1 sheet) or the panel is out of sight; the widget below paints black where it is, and
/// is all the golden tests see.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/skin.dart';

/// Where the native picture goes (physical pixels of the operator window's client area).
@immutable
class SurfacePlace {
  const SurfacePlace({required this.x, required this.y, required this.w, required this.h, required this.visible});

  static const hidden = SurfacePlace(x: 0, y: 0, w: 0, h: 0, visible: false);

  final int x;
  final int y;
  final int w;
  final int h;
  final bool visible;

  @override
  bool operator ==(Object other) =>
      other is SurfacePlace && other.x == x && other.y == y && other.w == w && other.h == h && other.visible == visible;

  @override
  int get hashCode => Object.hash(x, y, w, h, visible);

  @override
  String toString() => visible ? 'SurfacePlace($x, $y, ${w}x$h)' : 'SurfacePlace(hidden)';
}

/// The native window for the source viewer's picture (a fake in the tests).
abstract class SourceSurfaceHost {
  /// Makes the window (once); its handle for mpv's `--wid`, or null when there is none (another
  /// system, a runner without the channel): mpv then plays without a picture.
  Future<int?> create();

  /// Moves, sizes, shows or hides it.
  Future<void> place(SurfacePlace p);
}

/// The Windows runner's channel.
class ChannelSourceSurfaceHost implements SourceSurfaceHost {
  ChannelSourceSurfaceHost([this.channel = const MethodChannel('ecoframes/source')]);

  final MethodChannel channel;
  SurfacePlace? _last;

  @override
  Future<int?> create() async {
    try {
      return await channel.invokeMethod<int>('create');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<void> place(SurfacePlace p) async {
    if (p == _last) return;
    _last = p;
    try {
      await channel.invokeMethod<void>('place', {'x': p.x, 'y': p.y, 'w': p.w, 'h': p.h, 'visible': p.visible});
    } on MissingPluginException {
      // No runner channel: nothing to place.
    } on PlatformException {
      // The window is gone (the app closes).
    }
  }
}

/// The picture area: black, with [child] (a note) over it when there is no picture; tells [onPlace]
/// where it is on the screen after every frame that moved it, and that it is hidden when [visible]
/// is false, a route opened over the operator screen, or it is gone.
class SourceSurface extends StatefulWidget {
  const SourceSurface({super.key, required this.onPlace, required this.visible, this.child});

  final void Function(SurfacePlace p) onPlace;
  final bool visible;
  final Widget? child;

  @override
  State<SourceSurface> createState() => _SourceSurfaceState();
}

class _SourceSurfaceState extends State<SourceSurface> {
  final _key = GlobalKey();
  SurfacePlace _sent = SurfacePlace.hidden;
  bool _scheduled = false;

  /// A panel can move without changing its size (one above it collapsed): looked at again a few
  /// times a second (a comparison; the native window moves only when the place changed).
  Timer? _follow;

  @override
  void initState() {
    super.initState();
    _follow = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (mounted) _report();
    });
  }

  void _schedule() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted) return;
      _report();
    });
  }

  void _report() {
    final box = _key.currentContext?.findRenderObject() as RenderBox?;
    final route = ModalRoute.of(context);
    final onTop = route == null || route.isCurrent;
    SurfacePlace p = SurfacePlace.hidden;
    if (box != null && box.hasSize && box.attached && widget.visible && onTop) {
      final dpr = View.of(context).devicePixelRatio;
      // 0.50.0 (P16): the box's rect in the window (the app's zoom, AppZoom, scales the size as well as the place)
      final r = MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);
      final w = (r.width * dpr).floor(), h = (r.height * dpr).floor();
      if (w > 8 && h > 8) p = SurfacePlace(x: (r.left * dpr).round(), y: (r.top * dpr).round(), w: w, h: h, visible: true);
    }
    if (p != _sent) {
      _sent = p;
      widget.onPlace(p);
    }
  }

  @override
  void dispose() {
    _follow?.cancel();
    if (_sent.visible) widget.onPlace(SurfacePlace.hidden);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Depends on the route: a dialog or a menu opening rebuilds this, and the picture hides.
    ModalRoute.of(context);
    _schedule();
    return NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        _schedule();
        return false;
      },
      child: SizeChangedLayoutNotifier(
        child: LayoutBuilder(builder: (context, c) {
          _schedule();
          return ColoredBox(
            key: _key,
            color: Skin.of(context).c.picture,
            child: widget.child == null ? const SizedBox.expand() : Center(child: widget.child),
          );
        }),
      ),
    );
  }
}
