// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, item 21): the switch of the one Inspector "as drawn" (inspector_window.dart, inspector_panel.dart).
/// 0.50.0 (P16): ON by default. It stays only as a fallback: the Show Player started with the environment variable
/// ECOFRAMES_INSPECTOR_AS_DRAWN=0 shows the item editor and the Edit panel as in 0.48.0 (a test may set it too).
library;

import 'dart:io' show Platform;

bool inspectorAsDrawn = Platform.environment['ECOFRAMES_INSPECTOR_AS_DRAWN'] != '0';
