// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, our item 33): the words of a multichannel sound card: Settings > Sound (the card, the device
/// list, the routing's summary), the Routing view (the Operator rows, the Technician patch grid, the test tone) and the
/// safety bar. English here, Greek in [CardTextEl] (card_strings_el.dart: every member overridden; test/card_routing_test.dart
/// checks it).
library;

import 'package:player_core/player_core.dart';

class CardText {
  const CardText();

  // ---- Settings > Sound ------------------------------------------------------------------------------------------
  /// The Sound list's entry.
  String get soundCardItem => 'A multichannel sound card (no phones, no Auracast)';
  String get cardLabel => 'Sound card';
  String get cardNone => 'Choose a card';
  String outputs(int? n) => n == null ? 'outputs not known' : (n == 1 ? '1 output' : '$n outputs');

  /// A card in the list: "Line (MOTU UltraLite-mk5) - 8 outputs - 48 kHz 24-bit".
  String cardItem(SoundCard c) => [c.name, outputs(c.channels), if (c.formats.isNotEmpty) c.formatsLabel].join(' - ');
  String cardMissing(String name) => '$name (not connected)';
  String get routing => 'Routing…';
  String get routingTip => "Which of the film's versions each output of the card plays, with a test tone per output";
  String keepForVenue(String venue) => 'Keep for the venue $venue';
  String get keepForVenueTip => "The card (by its Windows name and id) and its routing go into the venue's file: every show in this hall gets them";
  String keptForVenue(String venue) => 'Kept for the venue $venue.';
  String get cardHint => "Phones and Auracast need Inclusia: a sound card plays the film's versions to its own outputs only "
      '(exclusive, 48 kHz, the card\'s own channel order).';
  String get devicesHeading => 'Sound devices on this laptop';
  String get devicesLoading => 'Reading the sound devices…';
  String get devicesNone => 'No sound device found.';
  String get inclusiaTag => "Inclusia's card";
  String get defaultTag => "Windows' default";
  String get notInMpvTag => "not in mpv's list";
  String deviceLine(SoundCard c) => [
        '${c.name}: ${outputs(c.channels)}${c.formats.isEmpty ? '' : ', ${c.formatsLabel}'}',
        if (c.inclusia) inclusiaTag,
        if (c.isDefault) defaultTag,
        if (c.inMpv == false) notInMpvTag,
      ].join(' - ');

  /// The routing in one line: "Out 1-2: the original - Out 3: version 3 - Out 4: version 4".
  String routesSummary(CardOutputConfig c, int usbChannels, {String? layout}) {
    final r = c.routesFor(usbChannels, layout: layout);
    final parts = <String>[];
    var i = 0;
    while (i < r.length) {
      var j = i;
      while (j + 1 < r.length && r[j + 1] == r[i]) {
        j++;
      }
      if (r[i] != null) parts.add('${outShort(i + 1, j + 1)}: ${versionShort(r[i]!, layout: layout)}');
      i = j + 1;
    }
    return parts.isEmpty ? nothingRouted : parts.join(' - ');
  }

  String outShort(int a, int b) => a == b ? 'Out $a' : 'Out $a-$b';
  String get nothingRouted => 'No output plays anything yet: open the Routing.';

  // ---- the versions -----------------------------------------------------------------------------------------------
  /// A USB channel as the routing names it (stereo versions: the left or right of version n).
  String versionShort(int usb, {String? layout}) {
    if (layout == 'pairs') return '${usb <= 2 ? 'the original' : 'version ${(usb + 1) ~/ 2}'} ${usb.isOdd ? 'L' : 'R'}';
    return usb == 1 ? 'the original' : 'version $usb';
  }

  String versionLong(int usb, {String? layout}) {
    if (layout == 'pairs') {
      final v = (usb + 1) ~/ 2;
      return '${v == 1 ? "Version 1: the original (the hall's sound)" : 'Version $v'}, ${usb.isOdd ? 'left' : 'right'}';
    }
    return usb == 1 ? "Version 1: the original (the hall's sound)" : 'Version $usb';
  }

  String get silent => 'Nothing (silent)';

  // ---- the Routing view -------------------------------------------------------------------------------------------
  String title(String name) => 'Routing: $name';
  String get save => 'Use this routing';
  String get rowsHeading => 'What each output plays';
  String get intro => "Each output of the card plays one of the film's versions, or nothing; a version may play on several outputs. "
      "Version 1 is the film's original (the hall's sound); the others follow each film's Sound and languages (Inclusia's "
      'order, the festival plan keeps it the same in every film).';
  String get colOutput => 'Output';
  String get colPlays => 'Plays';
  String get colTest => 'Test';
  String outputName(int n) => 'Output $n';
  String get test => 'Test';
  String get stop => 'Stop';
  String get toneTip => 'Plays a tone on this output alone: its number in beeps (3 beeps = output 3), then a 1 kHz tone, again and '
      'again until Stop. Only when no film plays.';
  String playing(int n, String position) => 'Output $n ($position) plays its tone now: $n beeps, then a 1 kHz tone.';
  String toneOsd(int n, String position) => 'Sound card output $n ($position): $n beeps, then a tone';
  String used(int used, int channels) => '$used of $channels outputs play a version';
  String get defaults => 'Default routing';
  String get defaultsTip => "The original on outputs 1 and 2, then each other version on the next output";
  String get patchHeading => 'Patch grid';
  String get patchTip => "Rows: the show's USB channels (the film's versions, as Inclusia gets them). Columns: the card's outputs "
      "in the card's own order. One version per output; a click sets or clears it.";
  String usbRow(int usb, {String? layout}) => 'USB $usb  ${versionShort(usb, layout: layout)}';
  String cardDetail(CardOutputConfig c) =>
      'Card: ${outputs(c.channels)} (${c.ffLayout.replaceAll('+', ' ')}), mpv ${c.mpvFormat}, exclusive, 48 kHz; id ${c.id ?? '-'}';
  String get noPhones => 'Phones and Auracast stay with Inclusia: the card has no network streams.';

  // ---- the safety bar -----------------------------------------------------------------------------------------------
  String get soundToCard => 'Sound to the sound card';
}
