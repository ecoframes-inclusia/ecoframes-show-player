// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The words of the festival's voice (0.21.0, P11j; the design notes of the player "Version 0.21.0 (P11j)"):
/// the Announcements panel, the automatic announcements in the Settings window, the channel idents
/// of the sound check, the show log's announcement lines. English here, Greek in [VoiceTextEl]
/// (voice_strings_el.dart: every member overridden; test/announcements_test.dart checks it).
library;

import 'package:player_core/player_core.dart';

class VoiceText {
  const VoiceText();

  // ---- the panel ------------------------------------------------------------------------------------

  /// The panel's header while an announcement plays.
  String get headerOn => 'PLAYING';
  String get nothing => 'Nothing plays. Announcements play on the holding picture, in an intermission and before the first film, never over a film.';
  String get stop => 'Stop';
  String get stopTip => 'The announcement stops at once (the music comes back up; an armed film is armed again)';

  /// What plays now, on one line: "ANNOUNCING: Welcome · line 3 of 8 · over the music".
  String playing(AnnouncementView v, String name) {
    final a = v.announcement;
    final i = a.lines.indexOf(v.lineNow ?? '');
    return [
      'ANNOUNCING: $name',
      if (a.lines.length > 1 && i >= 0) 'line ${i + 1} of ${a.lines.length}',
      if (v.ducking) 'over the music',
      if (v.rearmIndex != null) 'the armed film waits',
      if (a.auto) 'automatic',
    ].join(' · ');
  }

  /// The bottom bar's chip while an announcement plays.
  String chip(String line) => 'ANNOUNCEMENT: $line';

  /// The heading over the kit speaker's choice.
  String get hallHeading => "Inclusia's speaker";
  String hallChoice(HallVoice h) => switch (h) {
        HallVoice.el => 'Greek',
        HallVoice.en => 'English',
        HallVoice.elThenEn => 'Greek, then English',
      };
  String hallChoiceTip(HallVoice h) => switch (h) {
        HallVoice.el => "The channel Inclusia's speaker plays (the hall) hears the Greek line",
        HallVoice.en => "The channel Inclusia's speaker plays (the hall) hears the English line",
        HallVoice.elThenEn => "The channel Inclusia's speaker plays (the hall) hears the Greek line, then the English one",
      };

  /// Which channel the kit's speaker plays now.
  String hallLine(Set<int> channels, List<ChannelName> names) {
    // 0.45.0 (P12n): the hall output without Inclusia
    if (names.isNotEmpty && names.first.detail == 'Hall output') {
      return channels.length == 1
          ? "Without Inclusia: the hall output's centre speaker says the choice above (music on the front left and right)."
          : 'Without Inclusia: the hall output says the choice above on both sides.';
    }
    if (channels.isEmpty) {
      return "Inclusia's speaker plays no channel now (local listening off, or Inclusia not heard): only the broadcasts hear the announcements, each in its language.";
    }
    final which = [
      for (final c in channels.toList()..sort())
        'USB ${c + 1}${c < names.length ? ' (${names[c].name})' : ''}',
    ].join(' + ');
    return "Inclusia's speaker plays $which: that channel hears the choice above (its broadcast too).";
  }

  String get routingLine => 'Every broadcast hears the line at the same time in its own language: Greek on the Greek broadcasts, '
      'English on the original version and the others. The captions show both on the projector.';
  String get enMissing => 'English is not recorded yet: the broadcasts that would hear English hear the Greek line; the captions '
      'show both. The English clips come with a later version (one command: app-player\\tools\\voice_assets.ps1).';
  String get enMissingShort => 'English not recorded yet: the English broadcasts hear Greek.';
  String get elMissing => 'Greek is not recorded: the Greek broadcasts hear the English line.';
  String get noVoice => 'No voice clips came with the app (assets\\voice): announcements cannot play.';
  String get noCard => "This run's sound goes nowhere (a rehearsal, or the show's audio output is none): nobody hears it; the captions still show.";

  /// The automatic announcements as the show file has them.
  String autoLine(AnnouncementsConfig c) => 'Automatic: before timed starts ${c.beforeStart ? 'ON' : 'off'} · in intermissions '
      '${c.intermission ? 'ON' : 'off'} · after the last film ${c.end ? 'ON' : 'off'} (Settings, Ctrl+,: Show day and Playback)';

  String groupName(VoiceGroup g) => switch (g) {
        // 0.49.0 (item 31, fix 6): sentence case; the panel makes the capitals
        VoiceGroup.beforeShow => 'Before the show',
        VoiceGroup.intermission => 'Intermission',
        VoiceGroup.end => 'End',
        VoiceGroup.technical => 'Technical',
        VoiceGroup.tests => 'Tests',
        VoiceGroup.soundCheck => 'Sound check',
        VoiceGroup.ident => 'Channel idents',
      };

  /// A sequence's name in the panel.
  String sequenceName(String id, int lines) => switch (id) {
        'welcome' => 'Welcome: how to listen on the phone ($lines lines)',
        'goodbye' => 'Goodbye ($lines lines)',
        _ => '$id ($lines lines)',
      };

  /// What a line's button plays (its tooltip, Narrator).
  String lineHint(String el, String en) => 'Play on every broadcast: “$el” (Greek) and “$en” (English)';
  String sequenceHint(String name) => 'Play “$name”, line after line, each broadcast in its language';
  String playLabel(String text) => 'Play: $text';
  String stopLabel(String text) => 'Stop: $text';

  /// "3 s", "1:05".
  String seconds(double s) {
    final r = s.round();
    return r < 60 ? '$r s' : '${r ~/ 60}:${(r % 60).toString().padLeft(2, '0')}';
  }

  // ---- the Settings window ------------------------------------------------------------------------

  String get autoHeading => 'Automatic announcements';
  String get autoHint => "The festival's recorded voice, played by itself, each broadcast in its own language, with captions. "
      'Off by default; turned on per show and saved in the show file. Never over a film.';
  String get autoBeforeStart => 'Before timed starts';
  String get autoBeforeStartHint => '5 and 2 minutes before a timed start, and just before it (“The screening is about to begin”); '
      'an armed film is taken out for it and armed again.';
  String get autoIntermission => 'In intermissions';
  String get autoIntermissionHint => 'At its start (with the time left when it is 15, 10 or 5 minutes), at 15, 10, 5 and 2 minutes '
      'left, and “The film continues now” before the film is armed behind the slide.';
  String get autoEnd => 'After the last film';
  String get autoEndHint => '“Thank you for joining us tonight” and “Please take all your belongings with you”, a few seconds after '
      'the last film of the playlist ends (it waits while the last frame is held).';
  String get hallSettingHeading => "Announcements on Inclusia's speaker";
  String get hallSettingHint => "What the channel Inclusia's speaker plays hears of an announcement (also in the Announcements panel, Ctrl+Shift+V).";

  // ---- the sound check ----------------------------------------------------------------------------

  String get identsButton => 'Channel idents';
  String get identsHint => 'Every broadcast at once says what it is in its own language (“You are listening to the Greek version”, '
      'then “If this is not your language, choose another one in the app”), again and again: the ushers and the phones confirm each channel';
  String get identsName => 'Channel idents';
  String get identsWhere => 'every channel at once';

  /// The sound check's note on the voice.
  String voiceNote(Set<VoiceLang> langs) => langs.contains(VoiceLang.en)
      ? "The voice is the festival's recorded one: Greek on the Greek broadcast, the screen's language on the others; "
          'beeps say the number where no voice can.'
      : langs.contains(VoiceLang.el)
          ? "The voice is the festival's recorded one: Greek on the Greek broadcast and when the screen is in Greek; English is not "
              "recorded yet, so in English Windows' own voice speaks (beeps without it)."
          : "The voice is Windows' own (English); without one, beeps say the channel's number.";

  // ---- the show log -------------------------------------------------------------------------------

  String logLine(Map<String, Object?> l, String name) {
    if (l['type'] == 'announce_auto') {
      return l['played'] == true ? 'Automatic announcement: $name' : 'Automatic announcement left out: $name (${l['reason'] ?? ''})';
    }
    return l['on'] == true ? 'Announcement: $name${l['auto'] == true ? ' (automatic)' : ''}' : 'Announcement over (${l['how'] ?? ''})';
  }
}

/// An announcement's name in a show log line: its sequence, else its slot or line ids.
String announceLogName(VoiceText vo, Map<String, Object?> l) {
  final id = '${l['id'] ?? l['slot'] ?? ''}';
  final lines = l['lines'] is List ? [for (final x in l['lines'] as List) '$x'] : const <String>[];
  if (id.startsWith('seq:')) {
    final q = voiceSequence(id.substring(4));
    if (q != null) return vo.sequenceName(q.id, q.lines.length);
  }
  final name = id.startsWith('auto:') ? id.substring(5) : id;
  if (name.isEmpty) return lines.join(', ');
  return lines.length > 1 ? '$name (${lines.join(', ')})' : name;
}
