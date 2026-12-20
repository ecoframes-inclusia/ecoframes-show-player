// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The 46 recorded voice lines (0.21.0, P11j; the design notes of the player "Version 0.21.0 (P11j)"): their
/// numbers and names as C:\tools\voice\ids.json has them, the group each belongs to, and what the
/// player does with them. The words are the recordings' scripts (script_el.txt, script_en.txt),
/// kept with the clips in assets/voice/voice.json.
library;

/// A language of the voice: Greek or English.
enum VoiceLang {
  el('el'),
  en('en');

  const VoiceLang(this.code);

  final String code;

  static VoiceLang? fromCode(Object? c) => values.where((l) => l.code == c).firstOrNull;

  VoiceLang get other => this == el ? en : el;
}

/// Where a line is used.
enum VoiceGroup {
  /// The sound check's words: "Channel one", "Left", the broadcasts' names, the test sentence.
  soundCheck('sound_check'),

  /// "You are listening to ...": the channel idents.
  ident('ident'),

  /// The announcements panel's groups.
  beforeShow('before_show'),
  intermission('intermission'),
  end('end'),
  technical('technical'),
  tests('tests');

  const VoiceGroup(this.json);

  final String json;

  /// The groups the Announcements panel lists, in its order.
  static const panel = [beforeShow, intermission, end, technical, tests];
}

class VoiceLineDef {
  const VoiceLineDef(this.n, this.id, this.group);

  /// 1..46: the recordings' numbering (el_01.wav ..).
  final int n;
  final String id;
  final VoiceGroup group;
}

/// Every line, in the recordings' order (C:\tools\voice\ids.json).
const voiceLineDefs = [
  VoiceLineDef(1, 'sc_ch1', VoiceGroup.soundCheck),
  VoiceLineDef(2, 'sc_ch2', VoiceGroup.soundCheck),
  VoiceLineDef(3, 'sc_ch3', VoiceGroup.soundCheck),
  VoiceLineDef(4, 'sc_ch4', VoiceGroup.soundCheck),
  VoiceLineDef(5, 'sc_ch5', VoiceGroup.soundCheck),
  VoiceLineDef(6, 'sc_ch6', VoiceGroup.soundCheck),
  VoiceLineDef(7, 'sc_ch7', VoiceGroup.soundCheck),
  VoiceLineDef(8, 'sc_ch8', VoiceGroup.soundCheck),
  VoiceLineDef(9, 'sc_left', VoiceGroup.soundCheck),
  VoiceLineDef(10, 'sc_right', VoiceGroup.soundCheck),
  VoiceLineDef(11, 'sc_name_int', VoiceGroup.soundCheck),
  VoiceLineDef(12, 'sc_name_el', VoiceGroup.soundCheck),
  VoiceLineDef(13, 'sc_name_ad', VoiceGroup.soundCheck),
  VoiceLineDef(14, 'sc_name_kids', VoiceGroup.soundCheck),
  VoiceLineDef(15, 'sc_test_sentence', VoiceGroup.tests),
  VoiceLineDef(16, 'ident_original', VoiceGroup.ident),
  VoiceLineDef(17, 'ident_greek', VoiceGroup.ident),
  VoiceLineDef(18, 'ident_ad', VoiceGroup.ident),
  VoiceLineDef(19, 'ident_kids', VoiceGroup.ident),
  VoiceLineDef(20, 'ident_wrong_language', VoiceGroup.ident),
  VoiceLineDef(21, 'pre_welcome', VoiceGroup.beforeShow),
  VoiceLineDef(22, 'pre_listen_on_phone', VoiceGroup.beforeShow),
  VoiceLineDef(23, 'pre_wifi', VoiceGroup.beforeShow),
  VoiceLineDef(24, 'pre_open_app', VoiceGroup.beforeShow),
  VoiceLineDef(25, 'pre_headphones', VoiceGroup.beforeShow),
  VoiceLineDef(26, 'pre_lock_ok', VoiceGroup.beforeShow),
  VoiceLineDef(27, 'pre_ad_kids', VoiceGroup.beforeShow),
  VoiceLineDef(28, 'pre_silent', VoiceGroup.beforeShow),
  VoiceLineDef(29, 'pre_start_5min', VoiceGroup.beforeShow),
  VoiceLineDef(30, 'pre_start_2min', VoiceGroup.beforeShow),
  VoiceLineDef(31, 'pre_start_now', VoiceGroup.beforeShow),
  VoiceLineDef(32, 'pre_enjoy', VoiceGroup.beforeShow),
  VoiceLineDef(33, 'int_start', VoiceGroup.intermission),
  VoiceLineDef(34, 'int_15min', VoiceGroup.intermission),
  VoiceLineDef(35, 'int_10min', VoiceGroup.intermission),
  VoiceLineDef(36, 'int_5min', VoiceGroup.intermission),
  VoiceLineDef(37, 'int_2min_return', VoiceGroup.intermission),
  VoiceLineDef(38, 'int_resume', VoiceGroup.intermission),
  VoiceLineDef(39, 'end_thanks', VoiceGroup.end),
  VoiceLineDef(40, 'end_belongings', VoiceGroup.end),
  VoiceLineDef(41, 'end_headphones_return', VoiceGroup.end),
  VoiceLineDef(42, 'end_see_you', VoiceGroup.end),
  VoiceLineDef(43, 'tech_pause', VoiceGroup.technical),
  VoiceLineDef(44, 'tech_remain_seated', VoiceGroup.technical),
  VoiceLineDef(45, 'tech_sound_back', VoiceGroup.technical),
  VoiceLineDef(46, 'sync_test', VoiceGroup.tests),
];

VoiceLineDef? voiceLineDef(String id) => voiceLineDefs.where((d) => d.id == id).firstOrNull;

/// The announcements panel's sequences: several lines one after the other with one click.
class VoiceSequence {
  const VoiceSequence(this.id, this.group, this.lines);

  final String id;
  final VoiceGroup group;
  final List<String> lines;
}

const voiceSequences = [
  // Before the doors close: how to listen on the phone, in the order a newcomer needs it.
  VoiceSequence('welcome', VoiceGroup.beforeShow,
      ['pre_welcome', 'pre_listen_on_phone', 'pre_wifi', 'pre_open_app', 'pre_headphones', 'pre_lock_ok', 'pre_ad_kids', 'pre_silent']),
  VoiceSequence('goodbye', VoiceGroup.end, ['end_thanks', 'end_belongings', 'end_headphones_return', 'end_see_you']),
];

VoiceSequence? voiceSequence(String id) => voiceSequences.where((s) => s.id == id).firstOrNull;

/// The idents (0.21.0): what each kind of broadcast says about itself.
const identLineOf = {
  BroadcastRole.original: 'ident_original',
  BroadcastRole.greek: 'ident_greek',
  BroadcastRole.ad: 'ident_ad',
  BroadcastRole.kids: 'ident_kids',
};

/// The sound check's name of each kind of broadcast ("Cinema International, English").
const nameLineOf = {
  BroadcastRole.original: 'sc_name_int',
  BroadcastRole.greek: 'sc_name_el',
  BroadcastRole.ad: 'sc_name_ad',
  BroadcastRole.kids: 'sc_name_kids',
};

/// What a channel of the hub's card carries, as far as the voice is concerned (from the broadcast's
/// name, programme and language: [broadcastRole]).
enum BroadcastRole { original, greek, ad, kids, other }
