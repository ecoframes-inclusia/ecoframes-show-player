// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// OSC in for the screen (P8, the design notes of the player "Remote control (OSC in)"): where the input listens
/// or why it cannot, for the Settings and the REMOTE chip; and the hook the app sets so the input
/// knows when the operator has a window open (then only BLACKOUT is taken).
library;

import 'package:flutter/foundation.dart';
import 'package:player_core/player_core.dart';

class RemoteController extends ChangeNotifier {
  RemoteController({this.remote});

  final OscRemote? remote;

  /// The operator has a dialog or an editor open (set by the app; false in the tests).
  bool Function() isDialogOpen = () => false;

  /// The show file's `osc_in` (for the Settings' "as the show file says").
  OscInConfig? fromShow;

  /// Where it listens ("127.0.0.1:7700"), or null when off.
  String? get listening => remote?.listening;

  /// Why it could not listen, or null.
  Msg? get problem => remote?.problem;

  /// The configuration in use.
  OscInConfig get config => remote?.config ?? const OscInConfig();

  /// The input was (re)configured.
  void changed() => notifyListeners();
}
