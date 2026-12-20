// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The kit's show profile INI (docs/show-profile.md): parse, validate and serialize, for the Show
/// Player's Profiles panel (ADR-0017 P9), so the form checks every change at once and reports the
/// hub's own messages (same text, same line numbers) before anything is sent.
///
/// A port of app-operator/src/lib/profile.js, itself a port of
/// common/components/show_profile/src/show_profile.c; test/show_profile_test.dart shares op-app's
/// cases (test/profile.test.js) so both ports stay in step. The hub stays the authority: it checks
/// every file again when a profile is saved or applied, since it may be newer than this copy. Lengths
/// are UTF-8 bytes, as on the hub.
///
/// One difference from the JS: the numeric fields are `int`, so a form keeps a half-typed number in
/// its own text field and writes it here once it is a whole number.
///
/// 0.51.0 (P17): ported straight from show_profile.c (op-app's profile.js has not got them yet): the stereo versions
/// of ADR-0036 S1 (`stereo` in `[broadcast.N]` / `[phone.N]`, `[show] auracast_layout`; contract/profile-stereo) and
/// the roles of S2 (`role` in `[broadcast.N]` / `[phone.N]`, `[show] original_lang`; contract/profile-roles), with
/// the same rules, messages and places in the file. A role is kept as its key value ([roleNames]), the layout as
/// `A` / `S`, as mode and board are.
///
/// 0.53.0 (P20): `[line_out]` and `[routes.<n>ch] line_out.usb_channel(_r)` (contract/profile-line-out, the hall's own
/// pair on the hub's analog line out) ported from show_profile.c with its rules, messages and writer ([LineOut]); op-app's
/// profile.js has the same port (test/line_out.test.js). Before it the section was an unknown one here (a warning):
/// the Profiles form saved a file without it.
library;

import 'dart:convert';

import 'lang_codes.dart';

export 'lang_codes.dart';

const maxBroadcasts = 4;

/// `[broadcast.N] slot` 0..3 on a board (SHOW_SLOT_MAX; 0..1 until 2026-10-24, Option A: four languages per S31
/// on one TDM bus of four slots; docs/show-profile.md "Four slots per board").
const slotMax = 4;

/// Slots 4..5 are reserved for Option B (six BISes at 24 kHz) and refused today (SHOW_SLOT_RESERVED_MAX).
const slotReservedMax = 6;

/// `[phone.1]` .. `[phone.4]`: the phone-only streams every consumer written before 2026-10-06 handles
/// (ADR-0019, SHOW_MAX_PHONE_STREAMS; added 2026-10-05; hub streams 5..8).
const maxPhoneStreams = 4;

/// `[phone.1]` .. `[phone.12]`: the phone-only streams the profile holds (SHOW_MAX_PHONE_STREAMS_ALL,
/// hub streams 5..16; added 2026-10-06, ADR-0020's sixteen versions): loop to this one to see them all.
const maxPhoneStreamsAll = 12;

/// Sixteen versions: the broadcasts and the phone-only streams (SHOW_MAX_STREAMS, ADR-0020).
const maxStreams = maxBroadcasts + maxPhoneStreamsAll;
const nameMaxBytes = 63;
const bcastNameMinBytes = 4;
const bcastNameMaxBytes = 32;
const programInfoMaxBytes = 63;
const bcastCodeMaxBytes = 16;
const delayMaxMs = 500;
const txPowerMinDbm = -30;
const txPowerMaxDbm = 20;
const inputChMin = 2;

/// 8 until 2026-10-06 (the 16-channel card, ADR-0020).
const inputChMax = 16;

/// `[multicast] hub_encode_max`: 0 = the hub's build default, else 1..8 (SHOW_HUB_ENCODE_MAX, ADR-0025).
const hubEncodeMaxLimit = 8;

/// `[show] ui_lang`: up to 11 bytes (SHOW_UI_LANG_MAX - 1), e.g. `ell`, `el`, `pt-BR` (ADR-0022).
const uiLangMaxBytes = 11;

/// `[multicast] quality` = auto (ShowProfile.qualityKbps 0, SHOW_MCAST_QUALITY_AUTO), else forced.
const qualityAuto = 0;
const qualityValues = [64, 96, 128];

/// `[show] presentation_ms` when on (ADR-0015); 0 = off.
const presentationMinMs = 100;
const presentationMaxMs = 2000;

/// The hub refuses larger files (docs/control-api.md "Profiles").
const profileMaxBytes = 8192;

const _defaultGroups = ['239.255.10.1:5004', '239.255.10.2:5006', '239.255.10.3:5008', '239.255.10.4:5010'];
/// Phone stream [i] (0-based) in the default plan: 239.255.10.(5+i):(5012+2i), streams 5..16
/// (default_phone_group()).
String defaultPhoneGroup(int i) => '239.255.10.${5 + i}:${5012 + 2 * i}';
final _defaultPhoneGroups = List<String>.unmodifiable([for (var i = 0; i < maxPhoneStreamsAll; i++) defaultPhoneGroup(i)]);

/// Every preset show_preset_valid() accepts, for the form's drop-down (`24_2_1`, `441_2_2`, ...).
final List<String> presets = List.unmodifiable([
  for (final (rate, sets) in [('8', 2), ('16', 2), ('24', 2), ('32', 2), ('441', 2), ('48', 6)])
    for (var s = 1; s <= sets; s++)
      for (final q in [1, 2]) '${rate}_${s}_$q',
]);

/// Length in UTF-8 bytes (the hub's limits are in bytes).
int utf8Bytes(String s) => utf8.encode(s).length;

bool _hasControlChars(String s) {
  for (final c in s.codeUnits) {
    if (c < 0x20 || c == 0x7f) return true;
  }
  return false;
}

// Text field: no control characters, byte length within [min, max]. Only a lone surrogate can make
// a Dart string invalid UTF-8 (runes yields it as a code point in 0xD800..0xDFFF; a pair is one).
bool _textOk(String s, int min, int max) {
  final n = utf8Bytes(s);
  return n >= min && n <= max && !_hasControlChars(s) && !s.runes.any((r) => r >= 0xd800 && r <= 0xdfff);
}

// The hub trims ASCII white space only (a no-break space at the end of a name is kept).
final _asciiSpace = RegExp(r'^[ \t\r\n\v\f]+|[ \t\r\n\v\f]+$');
String _trimAscii(String s) => s.replaceAll(_asciiSpace, '');

bool presetValid(String preset) => presets.contains(preset);

final _lang = RegExp(r'^[a-z]{3}$');
bool _langOk(String s) => _lang.hasMatch(s);

// [show] ui_lang (ui_lang_ok()): 2..3 ASCII letters, then groups of '-' or '_' and 1..8 letters or
// digits ("pt-BR", "es-419", "zh_Hant"), 11 bytes at most.
final _uiLang = RegExp(r'^[A-Za-z]{2,3}([-_][A-Za-z0-9]{1,8})*$');

/// A valid non-empty `[show] ui_lang` (show_profile.c's ui_lang_ok()).
bool uiLangOk(String s) => s.length >= 2 && utf8Bytes(s) <= uiLangMaxBytes && _uiLang.hasMatch(s);

const _uiLangMsg = 'show.ui_lang: a language code such as ell, el or pt-BR (up to 11 characters)';
const _origLangMsg = 'show.original_lang: empty or a 3-letter ISO 639-3 code (or 639-2/B gre, 639-1 el)';

/// 0.51.0 (P17): `[show] auracast_layout` (ADR-0036 point 5, SHOW_AURACAST_LAYOUT_A / _S): `A` (the default, not
/// written) = every broadcast is one mono slot; `S` = a board with a stereo broadcast sends it on slots 0 (left) and 1
/// (right), slot 2 is held for it ([layoutSSlotMonoCopy]) and one mono broadcast is on slot 3. `B` is reserved (Option B).
const auracastLayoutA = 'A';
const auracastLayoutS = 'S';

/// 0.51.0 (P17): the slots of a board with a stereo broadcast under layout `S` (SHOW_LAYOUT_S_SLOT_*). Slot 2 is the
/// C contract's mono copy slot; ADR-0036 point 6 as amended on 2026-10-30 has no mono copy, and this port never makes
/// one: the profile rules that hold the slot (and keep its name free) are ported as the hub applies them.
const layoutSSlotLeft = 0;
const layoutSSlotRight = 1;
const layoutSSlotMonoCopy = 2;
const layoutSSlotMono = 3;

const _layoutMsg = 'show.auracast_layout: A or S (B is reserved)';

/// 0.51.0 (P17): a version's `role` (ADR-0036 S2, show_role_t): the key's values, index = the C number (the numbers
/// of hub_api_role_t and net_proto's np_role_t). `unknown` (0) = not said (empty, no key). The list grows only by
/// addition.
const roleNames = ['unknown', 'original', 'dub', 'ad', 'hoh', 'kids', 'easy', 'commentary', 'spoken'];
const roleUnknown = 'unknown';

/// The role values in the hub's messages (SHOW_ROLE_RULE, the same text as HUB_API_ROLE_RULE).
const roleRule = 'original, dub, ad, hoh, kids, easy, commentary, spoken or unknown';

/// show_role_name(): role number [role] (0..8) as its key value; `?` outside.
String roleName(int role) => role >= 0 && role < roleNames.length ? roleNames[role] : '?';

/// show_role_parse(): a role value in any case to its number; '' = 0 (unknown); a word not in [roleRule] = -1.
int roleParse(String s) => s.isEmpty ? 0 : roleNames.indexOf(s.toLowerCase());

/// 0.51.0 (P17), show_stereo_pair_ok() (ADR-0036 point 2): the route is a stereo pair: mixed, usb_channel even
/// (0-based: USB 1, 3, ... 15 on the screen) and mix_with = usb_channel + 1.
bool stereoPairOk(int usbChannel, bool mix, int mixWith) => mix && usbChannel % 2 == 0 && mixWith == usbChannel + 1;
const _hubEncodeMaxMsg = 'multicast.hub_encode_max: integer 0..$hubEncodeMaxLimit (0 = the build default)';
const _qualityMsg = 'multicast.quality: auto, 64, 96 or 128 (kbit/s)';

/// One broadcast's USB route: mono from [usbChannel], or the mono mix ([usbChannel] + [mixWith]) / 2
/// when [mix] (ADR-0009). Channels are 0-based.
class ProfileRoute {
  ProfileRoute({this.usbChannel = 0, this.mix = false, this.mixWith = 0});

  int usbChannel;
  bool mix;

  /// Ignored while [mix] is false.
  int mixWith;

  ProfileRoute copy() => ProfileRoute(usbChannel: usbChannel, mix: mix, mixWith: mixWith);

  Map<String, Object?> toJson() => {'usb_channel': usbChannel, 'mix': mix, 'mix_with': mixWith};

  @override
  String toString() => mix ? '$usbChannel+$mixWith' : '$usbChannel';
}

/// `[broadcast.N]`: one named Auracast broadcast.
class ProfileBroadcast {
  ProfileBroadcast({
    this.enabled = false,
    this.name = '',
    this.lang = '',
    this.programInfo = '',
    this.preset = '24_2_1',
    this.rtn = 0,
    this.board = 'A',
    this.slot = 0,
    this.usbChannel = 0,
    this.mix = false,
    this.mixWith = 0,
    this.encrypted = false,
    this.broadcastCode = '',
    this.broadcastId = 0,
    this.stereo = false,
    this.role = roleUnknown,
  });

  bool enabled;
  String name;

  /// ISO 639-3, 3 lowercase letters (`eng`, `ell`); '' = unset.
  String lang;
  String programInfo;

  /// A BAP preset of [presets].
  String preset;

  /// Retransmissions, 0..15 (0 = the preset's default).
  int rtn;

  /// `A` or `B`: the S31 board; [slot] 0..3 on it (0 or 1 until 2026-10-24).
  String board;
  int slot;
  int usbChannel;

  /// True: the P4 sends the mono mix ([usbChannel] + [mixWith]) / 2 (ADR-0009).
  bool mix;

  /// Ignored while [mix] is false.
  int mixWith;
  bool encrypted;
  String broadcastCode;

  /// 0 = auto, else a 24-bit value.
  int broadcastId;

  /// 0.51.0 (P17), `stereo` (ADR-0036): false = mono, as before. True: the version is the pair [usbChannel] (left,
  /// 0-based even) + [mixWith] = [usbChannel] + 1 (right) with [mix] set ([stereoPairOk]), kept apart for every stereo
  /// destination; every mono destination plays the mix. On Auracast it is stereo only under layout `S`
  /// ([ShowProfile.bcastAirStereo]). It belongs to the version, not its route: [route] leaves it as it is.
  bool stereo;

  /// 0.51.0 (P17), `role` (ADR-0036 S2): one of [roleNames]; `unknown` = not said, as before. Announced on its phone
  /// stream; the Auracast broadcast does not carry it.
  String role;

  ProfileRoute get route => ProfileRoute(usbChannel: usbChannel, mix: mix, mixWith: mixWith);

  set route(ProfileRoute r) {
    usbChannel = r.usbChannel;
    mix = r.mix;
    mixWith = r.mixWith;
  }

  ProfileBroadcast copy() => ProfileBroadcast(
        enabled: enabled,
        name: name,
        lang: lang,
        programInfo: programInfo,
        preset: preset,
        rtn: rtn,
        board: board,
        slot: slot,
        usbChannel: usbChannel,
        mix: mix,
        mixWith: mixWith,
        encrypted: encrypted,
        broadcastCode: broadcastCode,
        broadcastId: broadcastId,
        stereo: stereo,
        role: role,
      );

  /// The INI keys as field names, as status.profile reports a broadcast (plus `mix`). 0.51.0: `stereo` and `role` at
  /// the end, as there, but only when set (as the INI writes them), so a mono version without a role has the map it
  /// had before.
  Map<String, Object?> toJson() => {
        'enabled': enabled,
        'name': name,
        'lang': lang,
        'program_info': programInfo,
        'preset': preset,
        'rtn': rtn,
        'board': board,
        'slot': slot,
        'usb_channel': usbChannel,
        'mix': mix,
        'mix_with': mixWith,
        'encrypted': encrypted,
        'broadcast_code': broadcastCode,
        'broadcast_id': broadcastId,
        if (stereo) 'stereo': true,
        if (role != roleUnknown) 'role': role,
      };
}

/// `[phone.N]`: a phone-only stream (ADR-0019, docs/show-profile.md "Phone-only streams"): a version
/// the hub sends to phones only (Wi-Fi multicast and direct copies); no S31 sends it. The hub's stream
/// 4 + N.
class ProfilePhone {
  ProfilePhone(
      {this.enabled = false,
      this.name = '',
      this.lang = '',
      this.programInfo = '',
      this.usbChannel = 0,
      this.mix = false,
      this.mixWith = 0,
      this.stereo = false,
      this.role = roleUnknown});

  bool enabled;
  String name;

  /// ISO 639-3, 3 lowercase letters; '' = unset.
  String lang;
  String programInfo;
  int usbChannel;
  bool mix;

  /// Ignored while [mix] is false.
  int mixWith;

  /// 0.51.0 (P17): as [ProfileBroadcast.stereo]: the pair kept apart; false = mono.
  bool stereo;

  /// 0.51.0 (P17): as [ProfileBroadcast.role]; `unknown` = not said.
  String role;

  /// Enabled, or with a name, lang, program info or (0.51.0) a role (show_profile_phone_in_use(): written, shown).
  bool get inUse => enabled || name.isNotEmpty || lang.isNotEmpty || programInfo.isNotEmpty || role != roleUnknown;

  ProfileRoute get route => ProfileRoute(usbChannel: usbChannel, mix: mix, mixWith: mixWith);

  set route(ProfileRoute r) {
    usbChannel = r.usbChannel;
    mix = r.mix;
    mixWith = r.mixWith;
  }

  ProfilePhone copy() => ProfilePhone(
      enabled: enabled,
      name: name,
      lang: lang,
      programInfo: programInfo,
      usbChannel: usbChannel,
      mix: mix,
      mixWith: mixWith,
      stereo: stereo,
      role: role);

  /// status.profile.phone_streams' shape (0.51.0: `stereo` and `role` at the end only when set, as for a broadcast).
  Map<String, Object?> toJson() => {
        'enabled': enabled,
        'name': name,
        'lang': lang,
        'program_info': programInfo,
        'usb_channel': usbChannel,
        'mix': mix,
        'mix_with': mixWith,
        if (stereo) 'stereo': true,
        if (role != roleUnknown) 'role': role,
      };
}

/// Phone stream [i]'s blank route on any card: USB 5..16 mono (default_phone_route()).
ProfileRoute defaultPhoneRoute(int i) => ProfileRoute(usbChannel: maxBroadcasts + i);

/// `[multicast]`: the laptop-side multicast copy of the versions.
class ProfileMulticast {
  ProfileMulticast({this.enabled = false, List<String>? groups, this.sap = true, this.doubleSend = true, List<String>? phoneGroups})
      : groups = groups ?? List.of(_defaultGroups),
        phoneGroups = phoneGroups ?? List.of(_defaultPhoneGroups);

  bool enabled;

  /// `a.b.c.d:port`, one per broadcast.
  List<String> groups;
  bool sap;
  bool doubleSend;

  /// `group.p1` .. `group.p12`: one per phone-only stream (ADR-0019; 12 since 2026-10-06).
  List<String> phoneGroups;

  ProfileMulticast copy() =>
      ProfileMulticast(enabled: enabled, groups: List.of(groups), sap: sap, doubleSend: doubleSend, phoneGroups: List.of(phoneGroups));

  Map<String, Object?> toJson() =>
      {'enabled': enabled, 'groups': List.of(groups), 'sap': sap, 'double_send': doubleSend, 'phone_groups': List.of(phoneGroups)};
}

/// `[routes.<n>ch]`: the routes for another USB card (show_other_card_t); [inputChannels] 0 = none.
class OtherCard {
  OtherCard({this.inputChannels = 0, List<ProfileRoute>? routes, List<ProfileRoute>? phoneRoutes})
      : routes = routes ?? List.generate(maxBroadcasts, (_) => ProfileRoute()),
        phoneRoutes = phoneRoutes ?? List.generate(maxPhoneStreamsAll, (_) => ProfileRoute());

  int inputChannels;

  /// One per broadcast.
  List<ProfileRoute> routes;

  /// One per phone-only stream (`usb_channel.pN` / `mix_with.pN`).
  List<ProfileRoute> phoneRoutes;

  OtherCard copy() =>
      OtherCard(inputChannels: inputChannels, routes: [for (final r in routes) r.copy()], phoneRoutes: [for (final r in phoneRoutes) r.copy()]);

  Map<String, Object?> toJson() => {
        'input_channels': inputChannels,
        'routes': [for (final r in routes) r.toJson()],
        'phone_routes': [for (final r in phoneRoutes) r.toJson()],
      };
}

OtherCard _noOtherCard() => OtherCard();

/// 0.53.0 (P20), `[line_out] source` (show_line_src_name()): a hub stream (the default), USB channels as they come, or
/// silence.
const lineSrcStream = 'stream';
const lineSrcUsb = 'usb';
const lineSrcOff = 'off';
const lineSources = [lineSrcStream, lineSrcUsb, lineSrcOff];

/// `[line_out] usb_channel`: not set; `usb_channel_r`: the left channel on both sides (SHOW_LINE_NONE).
const lineNone = -1;

/// `[routes.<n>ch] line_out.usb_channel(_r)` not in the file: `[line_out]`'s value on that card too (SHOW_LINE_SAME).
const lineSame = -2;

/// `[line_out] level_db`: -60..0 whole dB below the DAC's full scale (SHOW_LINE_LEVEL_MIN_DB / _MAX_DB).
const lineLevelMinDb = -60;
const lineLevelMaxDb = 0;

/// 0.53.0 (P20), `[line_out]` (show_line_out_t; contract/profile-line-out, docs/show-profile.md "The hall's line out"):
/// what the hub's analog line out (the hall's speakers) plays, independent of the broadcasts and phone streams. The
/// defaults are a profile without the section: stream 1 at the build's level.
class LineOut {
  LineOut({
    this.source = lineSrcStream,
    this.stream = 1,
    this.usbChannel = lineNone,
    this.usbChannelR = lineNone,
    this.mono = false,
    this.levelDb,
    this.otherUsbChannel = lineSame,
    this.otherUsbChannelR = lineSame,
  });

  /// [lineSrcStream], [lineSrcUsb] or [lineSrcOff].
  String source;

  /// With `stream`: the hub stream 1..16 (1..4 the broadcasts, 5..16 the phone-only streams).
  int stream;

  /// With `usb`: the left channel (0-based; [lineNone] = not set) and the right one ([lineNone] = the left on both
  /// sides).
  int usbChannel;
  int usbChannelR;

  /// With `usb` and a right channel: both sides the mix (L + R) / 2 (ADR-0036 rule 3), for a mono PA.
  bool mono;

  /// -60..0; null = the build's level (-6 dB).
  int? levelDb;

  /// `[routes.<n>ch] line_out.usb_channel(_r)`: the channels on the other card; [lineSame] = the ones above.
  int otherUsbChannel;
  int otherUsbChannelR;

  /// show_line_out_is_default(): stream 1 at the build's level; the writer leaves the section out.
  bool get isDefault => source == lineSrcStream && stream <= 1 && levelDb == null;

  LineOut copy() => LineOut(
        source: source,
        stream: stream,
        usbChannel: usbChannel,
        usbChannelR: usbChannelR,
        mono: mono,
        levelDb: levelDb,
        otherUsbChannel: otherUsbChannel,
        otherUsbChannelR: otherUsbChannelR,
      );

  /// status.profile.line_out's shape (control-api.md "The hall's own pair"): what the source uses, the rest as there
  /// (-1, false); the other card's channels with `usb` when the profile has another card ([other]).
  Map<String, Object?> toJson({bool other = false}) {
    final usb = source == lineSrcUsb;
    return {
      'source': source,
      'stream': source == lineSrcStream && stream > 1 ? stream : 1,
      'usb_channel': usb ? usbChannel : lineNone,
      'usb_channel_r': usb ? usbChannelR : lineNone,
      'mono': usb && usbChannelR >= 0 && mono,
      'level_db': levelDb,
      if (usb && other) ...{'other_usb_channel': otherUsbChannel, 'other_usb_channel_r': otherUsbChannelR},
    };
  }

  /// 0.53.1 (P21): `status.profile.line_out` (contract/p4-ctl-line-out, at the very end of `status.profile`): the live
  /// profile's section as this card plays it; null when [m] is no object (an older hub writes no such field). Unknown
  /// or mistyped fields keep the defaults of a profile without the section; a source a later hub adds reads as it is.
  static LineOut? fromStatus(Object? m) {
    if (m is! Map) return null;
    int number(String k, int d) => switch (m[k]) {
          final int v => v,
          final double v when v.isFinite && v == v.truncateToDouble() => v.toInt(),
          _ => d,
        };
    final level = m['level_db'];
    return LineOut(
      source: m['source'] is String ? m['source'] as String : lineSrcStream,
      stream: number('stream', 1),
      usbChannel: number('usb_channel', lineNone),
      usbChannelR: number('usb_channel_r', lineNone),
      mono: m['mono'] == true,
      levelDb: level is num && level == level.roundToDouble() ? level.toInt() : null,
      // (only in [toJson]'s map with another card; the hub's status has the routes of its own card)
      otherUsbChannel: number('other_usb_channel', lineSame),
      otherUsbChannelR: number('other_usb_channel_r', lineSame),
    );
  }

  /// 0.53.1 (P21): [o] plays what this one plays: the same source and level, and what that source uses (the stream, or
  /// the USB channels and mono); the other card's channels are not compared (never heard on this card).
  bool playsSame(LineOut o) =>
      source == o.source &&
      levelDb == o.levelDb &&
      switch (source) {
        lineSrcStream => (stream < 1 ? 1 : stream) == (o.stream < 1 ? 1 : o.stream),
        lineSrcUsb => usbChannel == o.usbChannel && usbChannelR == o.usbChannelR && (usbChannelR >= 0 && mono) == (o.usbChannelR >= 0 && o.mono),
        _ => true,
      };
}

/// A show profile (show_profile_t). Mutable, for the form; [copy] is a deep clone.
class ShowProfile {
  ShowProfile({
    this.name = '',
    this.extraDelayMs = 0,
    this.txPowerDbm = 0,
    this.mode = 'normal',
    this.inputChannels = 4,
    this.presentationMs = 0,
    this.uiLang = '',
    this.hubEncodeMax = 0,
    this.qualityKbps = qualityAuto,
    this.auracastLayout = auracastLayoutA,
    this.originalLang = '',
    List<ProfileBroadcast>? broadcasts,
    List<ProfilePhone>? phones,
    ProfileMulticast? multicast,
    OtherCard? other,
    LineOut? lineOut,
  })  : broadcasts = broadcasts ?? [],
        phones = phones ?? [for (var i = 0; i < maxPhoneStreamsAll; i++) ProfilePhone()..route = defaultPhoneRoute(i)],
        multicast = multicast ?? ProfileMulticast(),
        other = other ?? _noOtherCard(),
        lineOut = lineOut ?? LineOut();

  String name;
  int extraDelayMs;
  int txPowerDbm;

  /// `normal` or `show`.
  String mode;

  /// The USB card the [broadcasts]' routes are for, 2..16 channels (2..8 until 2026-10-06).
  int inputChannels;

  /// The presentation time T (ADR-0015): 0 = off, else 100..2000.
  int presentationMs;

  /// `[show] ui_lang`: the touchscreen's language (ADR-0022 point 4); '' = the firmware's built-in one.
  String uiLang;

  /// `[multicast] hub_encode_max`: the phone streams the hub encodes itself (the first ones sent, in
  /// stream order), the laptop the rest (ADR-0023, ADR-0025); 0 = the hub's build default, else 1..8.
  int hubEncodeMax;

  /// `[multicast] quality`: 0 = auto (ADR-0025's table, [autoKbps]), else 64, 96 or 128 kbit/s forced.
  int qualityKbps;

  /// 0.51.0 (P17), `[show] auracast_layout` (ADR-0036 point 5): [auracastLayoutA] (the default, as before) or
  /// [auracastLayoutS]. The firmware sends `A` until the layout round (ADR-0036 S3).
  String auracastLayout;

  /// 0.51.0 (P17), `[show] original_lang` (ADR-0036 S2): the film's original language, ISO 639-3 (`eng`); '' = unknown.
  String originalLang;

  /// Always [maxBroadcasts] of them (a disabled one keeps its fields).
  List<ProfileBroadcast> broadcasts;

  /// `[phone.1..12]`, always [maxPhoneStreamsAll] of them: off on USB 5..16 unless the file says otherwise.
  List<ProfilePhone> phones;
  ProfileMulticast multicast;
  OtherCard other;

  /// 0.53.0 (P20): `[line_out]`, the hall's line out ([LineOut]; the default without the section).
  LineOut lineOut;

  ShowProfile copy() => ShowProfile(
        name: name,
        extraDelayMs: extraDelayMs,
        txPowerDbm: txPowerDbm,
        mode: mode,
        inputChannels: inputChannels,
        presentationMs: presentationMs,
        uiLang: uiLang,
        hubEncodeMax: hubEncodeMax,
        qualityKbps: qualityKbps,
        auracastLayout: auracastLayout,
        originalLang: originalLang,
        broadcasts: [for (final b in broadcasts) b.copy()],
        phones: [for (final p in phones) p.copy()],
        multicast: multicast.copy(),
        other: other.copy(),
        lineOut: lineOut.copy(),
      );

  /// show_profile_phone_in_use() of phone stream [i] (0-based).
  bool phoneInUse(int i) => i >= 0 && i < phones.length && phones[i].inUse;

  /// Some phone-only stream is in use (the hub then reports status.phone_streams).
  bool get anyPhoneInUse => phones.any((p) => p.inUse);

  /// The INI keys as field names (status.profile's shape, plus `mix` and `other`); profileFromStatus()
  /// reads it back. Two profiles are the same when their maps are equal. 0.51.0: `auracast_layout` (not in
  /// status.profile) and `original_lang` (at its end there) only when set, so a profile without them has the map it
  /// had before. 0.53.0: `line_out` (at the end of status.profile) only when not the default, the same way.
  Map<String, Object?> toJson() => {
        'name': name,
        'extra_delay_ms': extraDelayMs,
        'tx_power_dbm': txPowerDbm,
        'mode': mode,
        'input_channels': inputChannels,
        'presentation_ms': presentationMs,
        'ui_lang': uiLang,
        'broadcasts': [for (final b in broadcasts) b.toJson()],
        'phone_streams': [for (final p in phones) p.toJson()],
        // status.profile.multicast's shape: the plan's keys at its end, quality as the INI text
        'multicast': {...multicast.toJson(), 'hub_encode_max': hubEncodeMax, 'quality': qualityText(qualityKbps)},
        'other': other.toJson(),
        if (auracastLayout != auracastLayoutA) 'auracast_layout': auracastLayout,
        if (originalLang.isNotEmpty) 'original_lang': originalLang,
        if (!lineOut.isDefault) 'line_out': lineOut.toJson(other: other.inputChannels != 0),
      };

  /// 0.51.0 (P17), show_profile_bcast_air_stereo(): broadcast [i] (0-based) goes out on Auracast in stereo: enabled,
  /// stereo, and the layout is `S`. Under `A` a stereo broadcast is one mono slot (the mix).
  bool bcastAirStereo(int i) =>
      i >= 0 && i < broadcasts.length && broadcasts[i].enabled && broadcasts[i].stereo && auracastLayout == auracastLayoutS;
}

/// Where parseProfile() starts: every broadcast off, A0 A1 B0 B1 on USB 1..4; the phone-only streams
/// off on USB 5..16 (show_profile_blank()).
ShowProfile blankProfile() => ShowProfile(
      broadcasts: [
        for (var i = 0; i < maxBroadcasts; i++) ProfileBroadcast(board: i < 2 ? 'A' : 'B', slot: i % 2, usbChannel: i),
      ],
    );

/// Broadcast i's route in the default layout of a card with that many channels: the 8-channel card's
/// stereo pairs; every other card (4, the 16-channel card of ADR-0020) mono on USB 1..4.
ProfileRoute defaultRoute(int channels, int i) {
  if (channels == 2 * maxBroadcasts) return ProfileRoute(usbChannel: 2 * i, mix: true, mixWith: 2 * i + 1);
  return ProfileRoute(usbChannel: i);
}

/// Cut to at most [max] UTF-8 bytes without splitting a character.
String utf8Prefix(String s, int max) {
  final out = StringBuffer();
  var n = 0;
  for (final r in s.runes) {
    final ch = String.fromCharCode(r);
    n += utf8Bytes(ch);
    if (n > max) break;
    out.write(ch);
  }
  return out.toString();
}

/// The study's default layout, `<venue> INT/EL/AD/KIDS`, for a USB card with [inputChannels]
/// channels, as show_profile_default_ch(): 8 channels = four stereo pairs mixed to mono (USB 1+2,
/// 3+4, 5+6, 7+8); 4..7 and 9..16 = mono on USB 1..4; 2..3 = the broadcasts whose channel exists.
ShowProfile defaultProfile([String venue = 'Cinema', int inputChannels = 4]) {
  const table = [
    (' INT', 'eng', 'International'),
    (' EL', 'ell', 'Ελληνικά'),
    (' AD', 'ell', 'Ακουστική περιγραφή'),
    (' KIDS', 'ell', 'Παιδική εκδοχή'),
  ];
  final ch = inputChannels.clamp(inputChMin, inputChMax);
  final p = blankProfile();
  final v = venue.isEmpty ? 'Cinema' : venue;
  p.name = utf8Prefix(v, nameMaxBytes);
  p.inputChannels = ch;
  final short = utf8Prefix(v, bcastNameMaxBytes - 5);
  for (var i = 0; i < table.length; i++) {
    final (suffix, lang, info) = table[i];
    final b = p.broadcasts[i]
      ..enabled = true
      ..name = short + suffix
      ..lang = lang
      ..programInfo = info
      ..route = defaultRoute(ch, i);
    if (b.usbChannel >= ch) b.enabled = false;
  }
  return p;
}

/// show_profile_default_mono8(): the mono 8-channel layout (ADR-0019 point 3), eight mono versions on
/// the cable: the broadcasts on USB 1..4 as in the 4-channel default, the phone-only streams (off until
/// named and enabled) on USB 5..8.
ShowProfile defaultMono8([String venue = 'Cinema']) => defaultProfile(venue, 4)..inputChannels = 2 * maxBroadcasts;

/// [p] moved to the mono 8-channel layout (P11q; Profiles > Mono 8 layout): input_channels 8, broadcast
/// N mono on USB N, phone-only stream N on USB 4 + N, every name, language, program info and setting
/// kept. A [routes.8ch] section goes (the profile is for that card now); [routes.4ch] stays. [p] is
/// not changed.
ShowProfile mono8Layout(ShowProfile p) => _toMonoLayout(p, 2 * maxBroadcasts);

ShowProfile _toMonoLayout(ShowProfile p, int channels) {
  final q = p.copy()..inputChannels = channels;
  // (0.54.0, P24: a mono route is never stereo: the shared hall pair's broadcast 1 back on USB 1 alone)
  for (var i = 0; i < q.broadcasts.length; i++) {
    q.broadcasts[i]
      ..route = ProfileRoute(usbChannel: i)
      ..stereo = false;
  }
  for (var i = 0; i < q.phones.length; i++) {
    q.phones[i]
      ..route = defaultPhoneRoute(i)
      ..stereo = false;
  }
  if (q.other.inputChannels == q.inputChannels) {
    q.other = _noOtherCard();
    q.lineOut
      ..otherUsbChannel = lineSame
      ..otherUsbChannelR = lineSame;
  }
  return q;
}

/// The profile routes the mono 8-channel layout: input_channels 8, every enabled broadcast N mono on
/// USB N and every enabled phone-only stream N mono on USB 4 + N.
bool isMono8Layout(ShowProfile p) => p.inputChannels == 2 * maxBroadcasts && _monoLayout(p);

bool _monoLayout(ShowProfile p) =>
    [for (var i = 0; i < p.broadcasts.length; i++) !p.broadcasts[i].enabled || (!p.broadcasts[i].mix && p.broadcasts[i].usbChannel == i)].every((x) => x) &&
    [for (var i = 0; i < p.phones.length; i++) !p.phones[i].enabled || (!p.phones[i].mix && p.phones[i].usbChannel == maxBroadcasts + i)].every((x) => x);

/// show_profile_default_mono16(): the mono 16-channel layout (the 16-channel card, ADR-0020): the
/// broadcasts on USB 1..4 as in the 4-channel default, the twelve phone-only streams (off until named
/// and enabled) on USB 5..16.
ShowProfile defaultMono16([String venue = 'Cinema']) => defaultProfile(venue, 4)..inputChannels = maxStreams;

/// [p] moved to the mono 16-channel layout ([mono8Layout] for the 16-channel card): input_channels 16,
/// broadcast N mono on USB N, phone-only stream N on USB 4 + N; a [routes.16ch] section goes. [p] is
/// not changed.
ShowProfile mono16Layout(ShowProfile p) => _toMonoLayout(p, maxStreams);

/// The profile routes the mono 16-channel layout: input_channels 16, every enabled broadcast N mono on
/// USB N and every enabled phone-only stream N mono on USB 4 + N.
bool isMono16Layout(ShowProfile p) => p.inputChannels == maxStreams && _monoLayout(p);

/// 0.54.0 (P24, our cards of 2026-11-09): the first USB channel (0-based) after the hall's pair (USB 3).
const _hallFirst = 2;

/// 0.54.0 (P24): [p] moved to a 16-channel layout with **the hall's own pair** (the film's Original in stereo on USB
/// 1+2): `[line_out]` source usb, USB 1+2, not mono (its level kept); [shared] (`hall16`): broadcast 1 reads the pair
/// (usb_channel 0, mix_with 1, stereo 1: Auracast plays its mono mix, ADR-0036 rule 3, its phone stream the pair),
/// broadcasts 2..4 on USB 3..5, phone streams 1..11 on USB 6..16; else (`hall16c`, the copy) broadcast 1 on USB 3,
/// broadcasts 2..4 on USB 4..6, phone streams 1..10 on USB 7..16. A phone stream with no channel left is switched off.
/// Every phone stream's route is written (each section in use: an unnamed one is named "Phone N"), so no default route
/// is left to collide with a moved broadcast (our bench of 2026-11-04: "broadcast.3 and phone.1 both use USB
/// channel 4"). A [routes.16ch] section goes. [p] is not changed.
ShowProfile hallLayout(ShowProfile p, {required bool shared}) {
  final q = mono16Layout(p);
  const first = _hallFirst;
  for (var i = 0; i < q.broadcasts.length; i++) {
    final b = q.broadcasts[i];
    if (i == 0 && shared) {
      b
        ..route = ProfileRoute(usbChannel: 0, mix: true, mixWith: 1)
        ..stereo = true;
    } else {
      b
        ..route = ProfileRoute(usbChannel: first + i - (shared ? 1 : 0))
        ..stereo = false;
    }
  }
  final phoneFirst = first + q.broadcasts.length - (shared ? 1 : 0);
  for (var i = 0; i < q.phones.length; i++) {
    final ph = q.phones[i];
    final ch = phoneFirst + i;
    if (ch < maxStreams) {
      ph.route = ProfileRoute(usbChannel: ch);
    } else {
      ph.enabled = false;
    }
    ph.stereo = false;
    if (ph.name.isEmpty) ph.name = 'Phone ${i + 1}';
  }
  q.lineOut
    ..source = lineSrcUsb
    ..usbChannel = 0
    ..usbChannelR = 1
    ..mono = false;
  return q;
}

/// 0.54.0 (P24): the 16-channel layout [p] routes: `hall16` / `hall16c` ([hallLayout]: every enabled broadcast and phone
/// stream where that layout puts it), `mono16` ([isMono16Layout]), else null. The line out is not compared (the hall row
/// writes it with each film).
String? sixteenLayoutOf(ShowProfile p) {
  if (p.inputChannels != maxStreams) return null;
  if (isMono16Layout(p)) return 'mono16';
  for (final shared in const [true, false]) {
    final h = hallLayout(p, shared: shared);
    var ok = true;
    for (var i = 0; i < p.broadcasts.length && ok; i++) {
      final b = p.broadcasts[i], w = h.broadcasts[i];
      if (!b.enabled) continue;
      ok = b.usbChannel == w.usbChannel && b.mix == w.mix && (!b.mix || b.mixWith == w.mixWith);
    }
    for (var i = 0; i < p.phones.length && ok; i++) {
      final ph = p.phones[i], w = h.phones[i];
      // (a stereo phone-only stream's pair is the film's: its left channel counts)
      if (ph.enabled) ok = w.enabled && ph.usbChannel == w.usbChannel && (!ph.mix || ph.stereo);
    }
    if (ok) return shared ? 'hall16' : 'hall16c';
  }
  return null;
}

/// ADR-0025's quality table (show_profile_auto_kbps()): the Opus bitrate (kbit/s) of the phone streams
/// the hub encodes itself when it encodes [hubEncoded] of them: up to 4 -> 128, 5..6 -> 96, more -> 64.
int autoKbps(int hubEncoded) => hubEncoded <= 4 ? 128 : (hubEncoded <= 6 ? 96 : 64);

/// show_profile_mcast_kbps(): a phone stream's bitrate under [p]'s `[multicast] quality`, before the
/// hub's airtime guard (which may lower it, never raise it): a forced quality for every stream; auto:
/// [autoKbps] for a hub-encoded stream, 128 for a laptop-encoded one (ADR-0023, ADR-0025 point 5).
int mcastKbps(ShowProfile p, int hubEncoded, bool laptopEncoded) {
  if (p.qualityKbps != qualityAuto) return p.qualityKbps;
  return laptopEncoded ? 128 : autoKbps(hubEncoded);
}

/// `[multicast] quality` as the INI and status.profile write it: `auto`, `64`, `96`, `128`.
String qualityText(int kbps) => kbps == qualityAuto ? 'auto' : '$kbps';

bool? _parseBool(String v) {
  final s = v.toLowerCase();
  if (const ['true', 'yes', 'on', '1'].contains(s)) return true;
  if (const ['false', 'no', 'off', '0'].contains(s)) return false;
  return null;
}

// Decimal (optionally signed) or 0x-prefixed hexadecimal integer within [min, max]; null if not.
final _int32 = RegExp(r'^([+-]?)(?:0[xX]([0-9a-fA-F]+)|([0-9]+))$');
int? _parseInt32(String v, int min, int max) {
  final m = _int32.firstMatch(v);
  if (m == null) return null;
  var n = m[2] != null ? int.tryParse(m[2]!, radix: 16) : int.tryParse(m[3]!);
  if (n == null) return null; // too long for 64 bits: out of range anyway
  if (m[1] == '-') n = -n;
  return n >= min && n <= max ? n : null;
}

final _group = RegExp(r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3}):(\d{1,5})$');

/// "a.b.c.d:port", multicast (224.0.0.0/4) only. Returns the canonical text or null.
String? parseGroup(String v) {
  final m = _group.firstMatch(v);
  if (m == null) return null;
  final ip = [for (var i = 1; i <= 4; i++) int.parse(m[i]!)];
  final port = int.parse(m[5]!);
  if (ip.any((o) => o > 255) || port < 1 || port > 65535 || ip[0] < 224 || ip[0] > 239) return null;
  return '${ip.join('.')}:$port';
}

// '' = taken, 'warn' = an unknown key, else the hub's message.
String _applyShowKey(ShowProfile p, String k, String v, _LangNotes notes) {
  switch (k) {
    case 'name':
      if (!_textOk(v, 0, nameMaxBytes)) return 'show.name: up to 63 bytes of UTF-8 text';
      p.name = v;
    case 'extra_delay_ms':
      final n = _parseInt32(v, 0, delayMaxMs);
      if (n == null) return 'show.extra_delay_ms: integer 0..$delayMaxMs';
      p.extraDelayMs = n;
    case 'tx_power_dbm':
      final n = _parseInt32(v, txPowerMinDbm, txPowerMaxDbm);
      if (n == null) return 'show.tx_power_dbm: integer $txPowerMinDbm..$txPowerMaxDbm';
      p.txPowerDbm = n;
    case 'mode':
      final s = v.toLowerCase();
      if (s != 'normal' && s != 'show') return "show.mode: 'normal' or 'show'";
      p.mode = s;
    case 'input_channels':
      final n = _parseInt32(v, inputChMin, inputChMax);
      if (n == null) return 'show.input_channels: integer $inputChMin..$inputChMax';
      p.inputChannels = n;
    case 'presentation_ms':
      // Empty means off, as 0 (ADR-0015 point 7: every path plays as before).
      if (v.isEmpty) {
        p.presentationMs = 0;
        return '';
      }
      final n = _parseInt32(v, 0, presentationMaxMs);
      if (n == null || (n != 0 && n < presentationMinMs)) {
        return 'show.presentation_ms: 0 (off) or an integer $presentationMinMs..$presentationMaxMs';
      }
      p.presentationMs = n;
    case 'ui_lang':
      // Empty means the build's language. The language part is stored lowercase, a region or script as
      // written ("pt-BR").
      if (v.isNotEmpty && !uiLangOk(v)) return _uiLangMsg;
      final head = RegExp(r'^[A-Za-z]*').firstMatch(v)![0]!;
      p.uiLang = head.toLowerCase() + v.substring(head.length);
    case 'auracast_layout':
      // 0.51.0 (ADR-0036 point 5): A (empty = A) or S, any case; B stays reserved for Option B (24 kHz).
      final s = v.toLowerCase();
      if (s.isEmpty || s == 'a') {
        p.auracastLayout = auracastLayoutA;
      } else if (s == 's') {
        p.auracastLayout = auracastLayoutS;
      } else {
        return _layoutMsg;
      }
    case 'original_lang':
      // 0.51.0 (ADR-0036 S2): the film's language, as lang (other forms rewritten and noted); empty = unknown.
      if (v.isEmpty) {
        p.originalLang = '';
        return '';
      }
      final (r, code) = langTo6393(v);
      if (r == LangResult.bad) return _origLangMsg;
      if (r == LangResult.normalised) notes.add('show', 0, v, code, key: 'original_lang');
      p.originalLang = code;
    default:
      return 'warn';
  }
  return '';
}

// 0.51.0 (P17), apply_role(): [broadcast.N] / [phone.N] role, a [roleRule] word in any case (stored lowercase);
// empty = unknown. Returns (message, role).
(String, String) _applyRole(String v, String sec, int idx) {
  final r = roleParse(v);
  if (r < 0) return ('$sec.$idx.role: $roleRule', '');
  return ('', roleNames[r]);
}

String _applyBcastKey(ProfileBroadcast b, int idx, String k, String v, _LangNotes notes) {
  int? n;
  switch (k) {
    case 'enabled':
      final f = _parseBool(v);
      if (f == null) return 'broadcast.$idx.enabled: true or false';
      b.enabled = f;
    case 'name':
      // Empty means "unset"; validateProfile() requires a name for every enabled broadcast.
      if (v.isNotEmpty && !_textOk(v, bcastNameMinBytes, bcastNameMaxBytes)) {
        return 'broadcast.$idx.name: 4..32 bytes of UTF-8 text';
      }
      b.name = v;
    case 'lang':
      final (err, code) = _applyLang(notes, v, 'broadcast', idx);
      if (err.isNotEmpty) return err;
      b.lang = code;
    case 'program_info':
      if (!_textOk(v, 0, programInfoMaxBytes)) return 'broadcast.$idx.program_info: up to 63 bytes of UTF-8 text';
      b.programInfo = v;
    case 'preset':
      if (v.length >= 8) return 'broadcast.$idx.preset: unknown BAP preset';
      if (!presetValid(v)) return "broadcast.$idx.preset: unknown BAP preset '$v'";
      b.preset = v;
    case 'rtn':
      n = _parseInt32(v, 0, 15);
      if (n == null) return 'broadcast.$idx.rtn: integer 0..15 (0 = preset default)';
      b.rtn = n;
    case 'board':
      if (v.toLowerCase() != 'a' && v.toLowerCase() != 'b') return 'broadcast.$idx.board: A or B';
      b.board = v.toUpperCase();
    case 'slot':
      // 0..1 until 2026-10-24; 4..5 reserved (Option B)
      n = _parseInt32(v, 0, slotMax - 1);
      if (n == null) return 'broadcast.$idx.slot: integer 0..${slotMax - 1}';
      b.slot = n;
    case 'usb_channel':
      n = _parseInt32(v, 0, inputChMax - 1);
      if (n == null) return 'broadcast.$idx.usb_channel: integer 0..${inputChMax - 1}';
      b.usbChannel = n;
    case 'mix_with':
      // Empty means mono from usb_channel alone.
      if (v.isEmpty) {
        b.mix = false;
        b.mixWith = 0;
        break;
      }
      n = _parseInt32(v, 0, inputChMax - 1);
      if (n == null) return 'broadcast.$idx.mix_with: empty (mono) or an integer 0..${inputChMax - 1}';
      b.mix = true;
      b.mixWith = n;
    case 'stereo':
      // 0.51.0 (ADR-0036): keep the pair usb_channel + mix_with apart; validateProfile() checks the pair.
      final f = _parseBool(v);
      if (f == null) return 'broadcast.$idx.stereo: 0 (mono) or 1 (stereo)';
      b.stereo = f;
    case 'role':
      final (err, role) = _applyRole(v, 'broadcast', idx);
      if (err.isNotEmpty) return err;
      b.role = role;
    case 'encrypted':
      final f = _parseBool(v);
      if (f == null) return 'broadcast.$idx.encrypted: true or false';
      b.encrypted = f;
    case 'broadcast_code':
      if (!_textOk(v, 0, bcastCodeMaxBytes)) return 'broadcast.$idx.broadcast_code: up to 16 bytes of UTF-8 text';
      b.broadcastCode = v;
    case 'broadcast_id':
      n = _parseInt32(v, 0, 0xffffff);
      if (n == null) return 'broadcast.$idx.broadcast_id: 0 (auto) or a 24-bit value';
      b.broadcastId = n;
    default:
      return 'warn';
  }
  return '';
}

// [phone.N] (ADR-0019): the [broadcast.N] keys a phone-only stream has, with the same rules
// (apply_phone_key()). Any other key (preset, board, slot...) is unknown: a warning.
String _applyPhoneKey(ProfilePhone ph, int idx, String k, String v, _LangNotes notes) {
  int? n;
  switch (k) {
    case 'enabled':
      final f = _parseBool(v);
      if (f == null) return 'phone.$idx.enabled: true or false';
      ph.enabled = f;
    case 'name':
      if (v.isNotEmpty && !_textOk(v, bcastNameMinBytes, bcastNameMaxBytes)) return 'phone.$idx.name: 4..32 bytes of UTF-8 text';
      ph.name = v;
    case 'lang':
      final (err, code) = _applyLang(notes, v, 'phone', idx);
      if (err.isNotEmpty) return err;
      ph.lang = code;
    case 'program_info':
      if (!_textOk(v, 0, programInfoMaxBytes)) return 'phone.$idx.program_info: up to 63 bytes of UTF-8 text';
      ph.programInfo = v;
    case 'usb_channel':
      n = _parseInt32(v, 0, inputChMax - 1);
      if (n == null) return 'phone.$idx.usb_channel: integer 0..${inputChMax - 1}';
      ph.usbChannel = n;
    case 'mix_with':
      if (v.isEmpty) {
        ph.mix = false;
        ph.mixWith = 0;
        break;
      }
      n = _parseInt32(v, 0, inputChMax - 1);
      if (n == null) return 'phone.$idx.mix_with: empty (mono) or an integer 0..${inputChMax - 1}';
      ph.mix = true;
      ph.mixWith = n;
    case 'stereo':
      final f = _parseBool(v);
      if (f == null) return 'phone.$idx.stereo: 0 (mono) or 1 (stereo)';
      ph.stereo = f;
    case 'role':
      final (err, role) = _applyRole(v, 'phone', idx);
      if (err.isNotEmpty) return err;
      ph.role = role;
    default:
      return 'warn';
  }
  return '';
}

// N = 1..12 of a phone stream: one or two digits, no leading zero (small_number()).
const _phoneN = r'([1-9]|1[0-2])';
final _routesUsb = RegExp(r'^usb_channel\.([1-4])$');
final _routesPhoneUsb = RegExp('^usb_channel\\.p$_phoneN\$');
final _routesPhoneMix = RegExp('^mix_with\\.p$_phoneN\$');
final _routesMix = RegExp(r'^mix_with\.([1-4])$');

// [routes.<n>ch]: usb_channel.N and mix_with.N (N = 1..4), as the [broadcast.N] keys. seenUsb and
// seenMix record which keys the file set, for the mono rule at the end of parseProfile(). 0.53.0: the line out's
// line_out.usb_channel(_r) on that card, recorded in seenLine (left, right) for the same rule.
String _applyRoutesKey(OtherCard o, LineOut lo, List<bool> seenUsb, List<bool> seenMix, List<bool> seenLine, String k, String v) {
  final card = o.inputChannels;
  if (k == 'line_out.usb_channel' || k == 'line_out.usb_channel_r') {
    final n = _parseLineChannel(v);
    if (n == null) return 'routes.${card}ch.$k: empty or an integer 0..${inputChMax - 1}';
    if (k == 'line_out.usb_channel') {
      lo.otherUsbChannel = n;
      seenLine[0] = true;
    } else {
      lo.otherUsbChannelR = n;
      seenLine[1] = true;
    }
    return '';
  }
  // usb_channel.pN / mix_with.pN: phone stream N's route on that card (ADR-0019); seen at 4 + N - 1.
  var m = _routesPhoneUsb.firstMatch(k);
  if (m != null) {
    final j = int.parse(m[1]!) - 1;
    final n = _parseInt32(v, 0, inputChMax - 1);
    if (n == null) return 'routes.${card}ch.usb_channel.p${m[1]}: integer 0..${inputChMax - 1}';
    o.phoneRoutes[j].usbChannel = n;
    seenUsb[maxBroadcasts + j] = true;
    return '';
  }
  m = _routesPhoneMix.firstMatch(k);
  if (m != null) {
    final j = int.parse(m[1]!) - 1;
    final r = o.phoneRoutes[j];
    seenMix[maxBroadcasts + j] = true;
    if (v.isEmpty) {
      r
        ..mix = false
        ..mixWith = 0;
      return '';
    }
    final n = _parseInt32(v, 0, inputChMax - 1);
    if (n == null) return 'routes.${card}ch.mix_with.p${m[1]}: empty (mono) or an integer 0..${inputChMax - 1}';
    r
      ..mix = true
      ..mixWith = n;
    return '';
  }
  m = _routesUsb.firstMatch(k);
  if (m != null) {
    final j = int.parse(m[1]!) - 1;
    final n = _parseInt32(v, 0, inputChMax - 1);
    if (n == null) return 'routes.${card}ch.usb_channel.${m[1]}: integer 0..${inputChMax - 1}';
    o.routes[j].usbChannel = n;
    seenUsb[j] = true;
    return '';
  }
  m = _routesMix.firstMatch(k);
  if (m != null) {
    final r = o.routes[int.parse(m[1]!) - 1];
    seenMix[int.parse(m[1]!) - 1] = true;
    if (v.isEmpty) {
      r
        ..mix = false
        ..mixWith = 0;
      return '';
    }
    final n = _parseInt32(v, 0, inputChMax - 1);
    if (n == null) return 'routes.${card}ch.mix_with.${m[1]}: empty (mono) or an integer 0..${inputChMax - 1}';
    r
      ..mix = true
      ..mixWith = n;
    return '';
  }
  return 'warn';
}

// A line out channel: empty = lineNone, else 0..inputChMax-1 (checked against the card by validateProfile()); null =
// not a channel (parse_line_channel()).
int? _parseLineChannel(String v) => v.isEmpty ? lineNone : _parseInt32(v, 0, inputChMax - 1);

// 0.53.0 (P20), [line_out] (apply_line_key(), 2026-11-04).
String _applyLineKey(LineOut lo, String k, String v) {
  switch (k) {
    case 'source':
      final s = v.isEmpty ? lineSrcStream : v.toLowerCase();
      if (!lineSources.contains(s)) return 'line_out.source: stream, usb or off';
      lo.source = s;
    case 'stream':
      final n = v.isEmpty ? 1 : _parseInt32(v, 1, maxStreams);
      if (n == null) return 'line_out.stream: 1..$maxStreams';
      lo.stream = n;
    case 'usb_channel':
      final n = _parseLineChannel(v);
      if (n == null) return 'line_out.usb_channel: empty or an integer 0..${inputChMax - 1}';
      lo.usbChannel = n;
    case 'usb_channel_r':
      final n = _parseLineChannel(v);
      if (n == null) return 'line_out.usb_channel_r: empty, or another channel than usb_channel';
      lo.usbChannelR = n;
    case 'mono':
      final f = _parseBool(v);
      if (f == null) return 'line_out.mono: true or false';
      lo.mono = f;
    case 'level_db':
      if (v.isEmpty) {
        lo.levelDb = null;
      } else {
        final n = _parseInt32(v, lineLevelMinDb, lineLevelMaxDb);
        if (n == null) return 'line_out.level_db: $lineLevelMinDb..$lineLevelMaxDb';
        lo.levelDb = n;
      }
    default:
      return 'warn';
  }
  return '';
}

final _mcastGroup = RegExp(r'^group\.([1-4])$');
final _mcastPhoneGroup = RegExp('^group\\.p$_phoneN\$');

String _applyMcastKey(ShowProfile p, String k, String v) {
  final m = p.multicast;
  if (k == 'hub_encode_max') {
    // ADR-0023 / ADR-0025 (2026-10-06): 0 or empty = the hub's build default.
    final n = v.isEmpty ? 0 : _parseInt32(v, 0, hubEncodeMaxLimit);
    if (n == null) return _hubEncodeMaxMsg;
    p.hubEncodeMax = n;
    return '';
  }
  if (k == 'quality') {
    // ADR-0025 point 5: auto (or empty) = the table by the hub-encoded streams.
    if (v.isEmpty || v.toLowerCase() == 'auto') {
      p.qualityKbps = qualityAuto;
      return '';
    }
    final n = _parseInt32(v, 64, 128);
    if (n == null || !qualityValues.contains(n)) return _qualityMsg;
    p.qualityKbps = n;
    return '';
  }
  if (k == 'enabled' || k == 'sap' || k == 'double_send') {
    final f = _parseBool(v);
    if (f == null) return 'multicast.$k: true or false';
    switch (k) {
      case 'enabled':
        m.enabled = f;
      case 'sap':
        m.sap = f;
      default:
        m.doubleSend = f;
    }
    return '';
  }
  final g = _mcastGroup.firstMatch(k);
  if (g != null) {
    final text = parseGroup(v);
    if (text == null) return 'multicast.group.${g[1]}: expected a multicast address a.b.c.d:port (224.0.0.0/4)';
    m.groups[int.parse(g[1]!) - 1] = text;
    return '';
  }
  final pg = _mcastPhoneGroup.firstMatch(k);
  if (pg != null) {
    final text = parseGroup(v);
    if (text == null) return 'multicast.group.p${pg[1]}: expected a multicast address a.b.c.d:port (224.0.0.0/4)';
    m.phoneGroups[int.parse(pg[1]!) - 1] = text;
    return '';
  }
  return 'warn';
}

/// parseProfile()'s result. [line] is 1-based for a syntax or value error, 0 for a cross-field
/// (validation) error; [profile] is what was read up to the error.
class ProfileParse {
  const ProfileParse(
      {required this.ok, required this.profile, this.line = 0, this.message = '', this.warnings = 0, this.langNormalised = 0, this.notes = ''});

  final bool ok;
  final ShowProfile profile;
  final int line;

  /// '' when [ok], else the hub's message.
  final String message;

  /// Unknown sections and keys (the hub skips them with a warning).
  final int warnings;

  /// 2026-10-24 (show_parse_result_t.lang_normalised): lang values rewritten to ISO 639-3 (`gre`, `el`, `pt-BR`).
  final int langNormalised;

  /// 2026-10-24 (show_parse_result_t.notes): what was rewritten, for the operator: `broadcast.2.lang gre -> ell;
  /// phone.1.lang pt-BR -> por` (at most 127 bytes, ending in `...` when more did not fit); '' when nothing was.
  final String notes;

  @override
  String toString() => ok ? 'ok ($warnings warnings)' : 'line $line: $message';
}

final _bom = String.fromCharCode(0xfeff);
final _bcastSection = RegExp(r'^broadcast\.([1-4])$');
final _phoneSection = RegExp('^phone\\.$_phoneN\$');
// 2..16 with no leading zero (small_number()); [routes.1ch] and [routes.17ch] are unknown sections.
final _routesSection = RegExp(r'^routes\.([2-9]|1[0-6])ch$');

/// Parses INI text as the hub does.
ProfileParse parseProfile(String text) {
  final p = blankProfile();
  var warnings = 0;
  final notes = _LangNotes();
  ProfileParse fail(int line, String message) => ProfileParse(
      ok: false, profile: p, line: line, message: message, warnings: warnings, langNormalised: notes.count, notes: notes.text);
  var sec = 'none';
  var bidx = -1;
  // the broadcasts' route keys, then the phone streams' (usb_channel.pN at maxBroadcasts + N - 1)
  final seenUsb = List.filled(maxStreams, false);
  final seenMix = List.filled(maxStreams, false);
  final seenLine = [false, false]; // [routes.<n>ch] line_out.usb_channel, line_out.usb_channel_r
  final lines = (text.startsWith(_bom) ? text.substring(1) : text).split('\n');
  for (var i = 0; i < lines.length; i++) {
    final s = _trimAscii(lines[i]);
    if (s.isEmpty || s[0] == ';' || s[0] == '#') continue;
    if (s[0] == '[') {
      if (s.length < 2 || s[s.length - 1] != ']') return fail(i + 1, 'malformed section header');
      final name = _trimAscii(s.substring(1, s.length - 1)).toLowerCase();
      final b = _bcastSection.firstMatch(name);
      final ph = _phoneSection.firstMatch(name);
      final rt = _routesSection.firstMatch(name);
      if (name == 'show') {
        sec = 'show';
      } else if (name == 'multicast') {
        sec = 'mcast';
      } else if (name == 'line_out') {
        sec = 'line';
      } else if (b != null) {
        sec = 'bcast';
        bidx = int.parse(b[1]!) - 1;
        p.broadcasts[bidx].enabled = true; // a present section is enabled unless it says otherwise
      } else if (ph != null) {
        sec = 'phone';
        bidx = int.parse(ph[1]!) - 1;
        p.phones[bidx].enabled = true; // as [broadcast.N]
      } else if (rt != null) {
        // The routes for the other USB card; one such section per file (a repeated one adds to the
        // first). It starts from that card's default layout: an empty section means its defaults.
        final card = int.parse(rt[1]!);
        final o = p.other;
        if (o.inputChannels != 0 && o.inputChannels != card) {
          return fail(i + 1,
              'routes.${card}ch: one [routes.<n>ch] section per file (routes.${o.inputChannels}ch is there already)');
        }
        if (o.inputChannels == 0) {
          o.inputChannels = card;
          o.routes = List.generate(o.routes.length, (j) => defaultRoute(card, j));
          o.phoneRoutes = List.generate(o.phoneRoutes.length, defaultPhoneRoute);
        }
        sec = 'routes';
      } else {
        sec = 'unknown';
        warnings++;
      }
      continue;
    }
    final eq = s.indexOf('=');
    if (eq < 0) return fail(i + 1, "expected 'key = value'");
    final key = _trimAscii(s.substring(0, eq)).toLowerCase();
    var val = _trimAscii(s.substring(eq + 1));
    if (val.length >= 2 && val[0] == '"' && val[val.length - 1] == '"') val = val.substring(1, val.length - 1);

    if (sec == 'none') return fail(i + 1, 'key outside of a section');
    final err = switch (sec) {
      'show' => _applyShowKey(p, key, val, notes),
      'bcast' => _applyBcastKey(p.broadcasts[bidx], bidx + 1, key, val, notes),
      'phone' => _applyPhoneKey(p.phones[bidx], bidx + 1, key, val, notes),
      'mcast' => _applyMcastKey(p, key, val),
      'routes' => _applyRoutesKey(p.other, p.lineOut, seenUsb, seenMix, seenLine, key, val),
      'line' => _applyLineKey(p.lineOut, key, val),
      _ => '',
    };
    if (err == 'warn') {
      warnings++;
    } else if (err.isNotEmpty) {
      return fail(i + 1, err);
    }
  }
  // In [routes.<n>ch], a usb_channel.N without mix_with.N is mono (not the default layout's mix),
  // whatever the order of the two keys.
  for (var j = 0; j < maxStreams; j++) {
    if (seenUsb[j] && !seenMix[j]) {
      (j < maxBroadcasts ? p.other.routes[j] : p.other.phoneRoutes[j - maxBroadcasts])
        ..mix = false
        ..mixWith = 0;
    }
  }
  // The same for the line out: line_out.usb_channel without line_out.usb_channel_r is one channel on both sides there,
  // not [line_out]'s right channel.
  if (seenLine[0] && !seenLine[1]) p.lineOut.otherUsbChannelR = lineNone;
  final v = validateProfile(p);
  if (v.isNotEmpty) return fail(0, v);
  return ProfileParse(ok: true, profile: p, warnings: warnings, langNormalised: notes.count, notes: notes.text);
}

// show_parse_result_t.lang_normalised and .notes (2026-10-24): note_lang().
class _LangNotes {
  var count = 0;
  var text = '';

  // "<sec>.<idx>.lang <as written> -> <639-3>"; idx 0: "<sec>.<key> ..." ("show.original_lang el -> ell", 0.51.0);
  // each entry keeps room for a final "; ..." so a note that does not fit ends the list with it (notes[128]: 127
  // bytes and the NUL; one entry at most 47 bytes).
  void add(String sec, int idx, String written, String to, {String key = 'lang'}) {
    count++;
    if (text.endsWith('...')) return;
    final what = idx > 0 ? '$sec.$idx.$key' : '$sec.$key';
    final one = '${text.isNotEmpty ? '; ' : ''}$what $written -> $to';
    final n = utf8Bytes(one);
    if (n < 48 && utf8Bytes(text) + n + 6 <= 128) {
      text += one;
    } else {
      text += '${text.isNotEmpty ? '; ' : ''}...';
    }
  }
}

// apply_lang(): ISO 639-3, or a form langTo6393() rewrites (noted); '' = unset. Returns (message, code).
(String, String) _applyLang(_LangNotes notes, String v, String sec, int idx) {
  if (v.isEmpty) return ('', '');
  final (r, code) = langTo6393(v);
  if (r == LangResult.bad) return ('$sec.$idx.lang: 3-letter ISO 639-3 code (or 639-2/B gre, 639-1 el)', '');
  if (r == LangResult.normalised) notes.add(sec, idx, v, code);
  return ('', code);
}

/// show_profile_check_slots() (2026-10-24, Option A): every enabled broadcast's slot is below [busSlots], the slots
/// per board the hub's P4 build sends (2 on the stereo I2S builds, 4 on the TDM builds; 0 counts as 2). '' when
/// it fits, else e.g. `broadcast.3: board A slot 2, but this Inclusia sends slots 0..1 per board`.
String checkSlots(ShowProfile p, int busSlots) {
  final slots = busSlots != 0 ? busSlots : 2;
  for (var i = 0; i < p.broadcasts.length; i++) {
    final b = p.broadcasts[i];
    if (b.enabled && b.slot >= slots) {
      return 'broadcast.${i + 1}: board ${b.board} slot ${b.slot}, but this Inclusia sends slots 0..${slots - 1} per board';
    }
    // 0.51.0 (ADR-0036): a broadcast in Auracast stereo (layout S) needs slots 0..2 of its board.
    if (p.bcastAirStereo(i) && slots <= layoutSSlotMonoCopy) {
      return 'broadcast.${i + 1} stereo needs slots 0..2; this Inclusia sends slots 0..${slots - 1} per board';
    }
  }
  return '';
}

/// show_profile_onto_one_board() (2026-10-24): every broadcast (enabled or not) on [board], broadcast i on slot
/// i - 1 (the dev kit's one S31, Option A); nothing else changes. False (and [p] unchanged) unless [board] is A or B.
bool ontoOneBoard(ShowProfile p, String board) {
  if (board != 'A' && board != 'B') return false;
  for (var i = 0; i < p.broadcasts.length; i++) {
    p.broadcasts[i]
      ..board = board
      ..slot = i;
  }
  return true;
}

/// Every broadcast is on [board] at slot i - 1 already ([ontoOneBoard] would change nothing).
bool isOnOneBoard(ShowProfile p, String board) =>
    [for (var i = 0; i < p.broadcasts.length; i++) p.broadcasts[i].board == board && p.broadcasts[i].slot == i].every((x) => x);

bool _inRange(int n, int min, int max) => n >= min && n <= max;

// A USB channel both routes read (usb_channel, and mix_with when mixing), or -1; the usb_channel
// pair is tried first, as in show_profile.c.
int _sharedChannel(ProfileRoute a, ProfileRoute b) {
  final ca = a.mix ? [a.usbChannel, a.mixWith] : [a.usbChannel];
  final cb = b.mix ? [b.usbChannel, b.mixWith] : [b.usbChannel];
  for (final x in ca) {
    if (cb.contains(x)) return x;
  }
  return -1;
}

// 0.51.0 (P17), stereo_route_ok(): a stereo version's route must be a pair (ADR-0036 point 2), never silently mono.
// card 0: the file's own routes ([broadcast.N] / [phone.N]); else the [routes.<card>ch] route. Channels in the
// message are 1-based as on the screen, the keys' values 0-based. '' when it is a pair.
String _stereoRouteError(ProfileRoute r, int card, String sec, int idx) {
  if (stereoPairOk(r.usbChannel, r.mix, r.mixWith)) return '';
  final found = r.mix ? 'USB ${r.usbChannel + 1}+${r.mixWith + 1}' : 'USB ${r.usbChannel + 1}';
  final left = r.usbChannel & ~1; // the pair the left channel was probably meant in
  if (card == 0) {
    return '$sec.$idx stereo: $found is not a pair; use usb_channel = $left, mix_with = ${left + 1} (USB ${left + 1}+${left + 2})';
  }
  return 'routes.${card}ch: $sec.$idx stereo: $found is not a pair (use USB ${left + 1}+${left + 2})';
}

// 0.51.0 (P17), show_mono_copy_name(): the name + " mono", the name cut on a UTF-8 boundary (trailing spaces dropped)
// so the whole fits in 32 bytes; "mono" when nothing is left. Only for the layout S rule below, which keeps the name
// the C contract gives slot 2 free: this port never makes a mono copy (ADR-0036 point 6, amended 2026-10-30).
String _monoCopyName(String name) {
  const suffix = ' mono';
  var cut = utf8Prefix(name, bcastNameMaxBytes - suffix.length);
  while (cut.endsWith(' ')) {
    cut = cut.substring(0, cut.length - 1);
  }
  return cut.isEmpty ? 'mono' : '$cut$suffix';
}

// 0.51.0 (P17), validate_layout_s(): under layout S a board with a stereo broadcast sends it on slots 0 (left) and 1
// (right), holds slot 2 (the C contract's mono copy) and one mono broadcast on slot 3.
String _validateLayoutS(ShowProfile p) {
  if (p.auracastLayout != auracastLayoutS) return '';
  for (var i = 0; i < maxBroadcasts; i++) {
    final b = p.broadcasts[i];
    final idx = i + 1;
    if (!p.bcastAirStereo(i)) continue;
    if (b.slot != layoutSSlotLeft) return 'broadcast.$idx stereo (layout S): slot must be 0 (left 0, right 1, mono copy 2)';
    for (var j = 0; j < maxBroadcasts; j++) {
      final o = p.broadcasts[j];
      if (j == i || !o.enabled || o.board != b.board) continue;
      if (p.bcastAirStereo(j)) {
        return 'broadcast.${i < j ? idx : j + 1} and broadcast.${i < j ? j + 1 : idx}: layout S takes one stereo broadcast per board';
      }
      if (o.slot == layoutSSlotRight || o.slot == layoutSSlotMonoCopy) {
        return "broadcast.${j + 1}: board ${o.board} slot ${o.slot} is broadcast.$idx's (layout S: stereo on slots 0..2)";
      }
    }
    final copy = _monoCopyName(b.name);
    for (var j = 0; j < maxBroadcasts; j++) {
      if (p.broadcasts[j].enabled && p.broadcasts[j].name == copy) return "broadcast.$idx's mono copy has the name of broadcast.${j + 1}";
      if (j < i && p.bcastAirStereo(j) && _monoCopyName(p.broadcasts[j].name) == copy) {
        return 'broadcast.${j + 1} and broadcast.$idx: their mono copies have the same name';
      }
    }
    for (var j = 0; j < p.phones.length; j++) {
      if (p.phones[j].enabled && p.phones[j].name == copy) return "broadcast.$idx's mono copy has the name of phone.${j + 1}";
    }
  }
  return '';
}

// [routes.<n>ch]: the [broadcast.N] route rules, for the enabled broadcasts, against the other card.
String _validateOtherCard(ShowProfile p) {
  final o = p.other;
  final card = o.inputChannels;
  if (card == 0) return '';
  if (!_inRange(card, inputChMin, inputChMax)) return 'routes.${card}ch: a card of $inputChMin..$inputChMax channels';
  if (card == p.inputChannels) {
    return 'routes.${card}ch: the [broadcast.N] routes are for $card channels already (input_channels)';
  }
  for (var i = 0; i < maxBroadcasts; i++) {
    final r = o.routes[i];
    final idx = i + 1;
    if (!p.broadcasts[i].enabled) continue;
    if (!_inRange(r.usbChannel, 0, card - 1)) return 'routes.${card}ch.usb_channel.$idx ${r.usbChannel}: must be below $card';
    if (r.mix && !_inRange(r.mixWith, 0, card - 1)) return 'routes.${card}ch.mix_with.$idx ${r.mixWith}: must be below $card';
    if (r.mix && r.mixWith == r.usbChannel) {
      return 'routes.${card}ch.mix_with.$idx ${r.mixWith}: must differ from usb_channel.$idx';
    }
    if (p.broadcasts[i].stereo) {
      final e = _stereoRouteError(r, card, 'broadcast', idx);
      if (e.isNotEmpty) return e;
    }
    for (var j = 0; j < i; j++) {
      final ch = p.broadcasts[j].enabled ? _sharedChannel(o.routes[j], r) : -1;
      if (ch >= 0) return 'routes.${card}ch: broadcast.${j + 1} and broadcast.$idx both use USB channel $ch';
    }
  }
  // The phone-only streams' routes (usb_channel.pN / mix_with.pN) against the same card.
  for (var i = 0; i < p.phones.length; i++) {
    final r = o.phoneRoutes[i];
    final idx = i + 1;
    if (!p.phones[i].enabled) continue;
    if (!_inRange(r.usbChannel, 0, card - 1)) return 'routes.${card}ch.usb_channel.p$idx ${r.usbChannel}: must be below $card';
    if (r.mix && !_inRange(r.mixWith, 0, card - 1)) return 'routes.${card}ch.mix_with.p$idx ${r.mixWith}: must be below $card';
    if (r.mix && r.mixWith == r.usbChannel) {
      return 'routes.${card}ch.mix_with.p$idx ${r.mixWith}: must differ from usb_channel.p$idx';
    }
    if (p.phones[i].stereo) {
      final e = _stereoRouteError(r, card, 'phone', idx);
      if (e.isNotEmpty) return e;
    }
    for (var j = 0; j < maxBroadcasts; j++) {
      final ch = p.broadcasts[j].enabled ? _sharedChannel(o.routes[j], r) : -1;
      if (ch >= 0) return 'routes.${card}ch: broadcast.${j + 1} and phone.$idx both use USB channel $ch';
    }
    for (var j = 0; j < i; j++) {
      final ch = p.phones[j].enabled ? _sharedChannel(o.phoneRoutes[j], r) : -1;
      if (ch >= 0) return 'routes.${card}ch: phone.${j + 1} and phone.$idx both use USB channel $ch';
    }
  }
  return '';
}

// [phone.N] (ADR-0019): the enabled ones, against each other and the enabled broadcasts, then their
// multicast groups while multicast is on (validate_phone_streams()). Disabled ones are not checked (0.51.0: but for
// their role).
String _validatePhones(ShowProfile p) {
  final n = p.inputChannels;
  final m = p.multicast;
  for (var i = 0; i < p.phones.length; i++) {
    final ph = p.phones[i];
    final idx = i + 1;
    if (!roleNames.contains(ph.role)) return 'phone.$idx.role: $roleRule';
    if (!ph.enabled) continue;
    if (!_textOk(ph.name, bcastNameMinBytes, bcastNameMaxBytes)) return 'phone.$idx.name: 4..32 bytes of UTF-8 text';
    if (!_langOk(ph.lang)) return 'phone.$idx.lang: 3 lowercase letters (ISO 639-3)';
    if (!_textOk(ph.programInfo, 0, programInfoMaxBytes)) return 'phone.$idx.program_info: up to 63 bytes of UTF-8 text';
    if (!_inRange(ph.usbChannel, 0, n - 1)) return 'phone.$idx.usb_channel ${ph.usbChannel}: must be below input_channels ($n)';
    if (ph.mix && !_inRange(ph.mixWith, 0, n - 1)) return 'phone.$idx.mix_with ${ph.mixWith}: must be below input_channels ($n)';
    if (ph.mix && ph.mixWith == ph.usbChannel) return 'phone.$idx.mix_with ${ph.mixWith}: must differ from usb_channel';
    if (ph.stereo) {
      final e = _stereoRouteError(ph.route, 0, 'phone', idx);
      if (e.isNotEmpty) return e;
    }
    for (var j = 0; j < maxBroadcasts; j++) {
      final b = p.broadcasts[j];
      if (!b.enabled) continue;
      final ch = _sharedChannel(b.route, ph.route);
      if (ch >= 0) return 'broadcast.${j + 1} and phone.$idx both use USB channel $ch';
      if (b.name == ph.name) return 'broadcast.${j + 1} and phone.$idx have the same name';
    }
    for (var j = 0; j < i; j++) {
      final o = p.phones[j];
      if (!o.enabled) continue;
      final ch = _sharedChannel(o.route, ph.route);
      if (ch >= 0) return 'phone.${j + 1} and phone.$idx both use USB channel $ch';
      if (o.name == ph.name) return 'phone.${j + 1} and phone.$idx have the same name';
    }
    if (!m.enabled) continue;
    final grp = parseGroup(m.phoneGroups[i]);
    if (grp == null) return 'multicast.group.p$idx: not a multicast address/port';
    for (var g = 0; g < m.groups.length; g++) {
      if (parseGroup(m.groups[g]) == grp) return 'multicast.group.${g + 1} and group.p$idx are identical';
    }
    for (var j = 0; j < i; j++) {
      if (p.phones[j].enabled && parseGroup(m.phoneGroups[j]) == grp) return 'multicast.group.p${j + 1} and group.p$idx are identical';
    }
  }
  return '';
}

/// Cross-field checks. Returns '' when valid, else the hub's message.
String validateProfile(ShowProfile p) {
  if (!_textOk(p.name, 0, nameMaxBytes)) return 'show.name: up to 63 bytes of UTF-8 text';
  if (!_inRange(p.extraDelayMs, 0, delayMaxMs)) return 'show.extra_delay_ms: 0..$delayMaxMs';
  if (p.presentationMs != 0 && !_inRange(p.presentationMs, presentationMinMs, presentationMaxMs)) {
    return 'show.presentation_ms: 0 (off) or $presentationMinMs..$presentationMaxMs';
  }
  // T decides the Auracast delay; extra_delay_ms on top would move Auracast off T.
  if (p.presentationMs != 0 && p.extraDelayMs != 0) {
    return 'show.extra_delay_ms ${p.extraDelayMs}: must be 0 when presentation_ms is set';
  }
  if (!_inRange(p.txPowerDbm, txPowerMinDbm, txPowerMaxDbm)) return 'show.tx_power_dbm: $txPowerMinDbm..$txPowerMaxDbm';
  if (p.mode != 'normal' && p.mode != 'show') return 'show.mode: normal or show';
  if (!_inRange(p.inputChannels, inputChMin, inputChMax)) return 'show.input_channels: $inputChMin..$inputChMax';
  // The film plan (2026-10-06): checked whether multicast is enabled or not.
  if (p.uiLang.isNotEmpty && !uiLangOk(p.uiLang)) return _uiLangMsg;
  if (!_inRange(p.hubEncodeMax, 0, hubEncodeMaxLimit)) return 'multicast.hub_encode_max: 0..$hubEncodeMaxLimit';
  if (p.qualityKbps != qualityAuto && !qualityValues.contains(p.qualityKbps)) return _qualityMsg;
  // 0.51.0 (ADR-0036): the Auracast layout and the film's original language.
  if (p.auracastLayout != auracastLayoutA && p.auracastLayout != auracastLayoutS) return _layoutMsg;
  if (p.originalLang.isNotEmpty && !_langOk(p.originalLang)) return 'show.original_lang: empty or 3 lowercase letters (ISO 639-3)';
  var enabled = 0;
  for (var i = 0; i < maxBroadcasts; i++) {
    final b = p.broadcasts[i];
    final idx = i + 1;
    if (!presetValid(b.preset)) return 'broadcast.$idx.preset: unknown BAP preset';
    if (!roleNames.contains(b.role)) return 'broadcast.$idx.role: $roleRule'; // enabled or not
    if (!b.enabled) continue;
    enabled++;
    if (!_textOk(b.name, bcastNameMinBytes, bcastNameMaxBytes)) return 'broadcast.$idx.name: 4..32 bytes of UTF-8 text';
    if (!_langOk(b.lang)) return 'broadcast.$idx.lang: 3 lowercase letters (ISO 639-3)';
    if (!_textOk(b.programInfo, 0, programInfoMaxBytes)) return 'broadcast.$idx.program_info: up to 63 bytes of UTF-8 text';
    if (!_inRange(b.rtn, 0, 15)) return 'broadcast.$idx.rtn: 0..15';
    if ((b.board != 'A' && b.board != 'B') || b.slot < 0 || b.slot >= slotMax) {
      return 'broadcast.$idx: board must be A or B and slot 0..${slotMax - 1}';
    }
    if (!_inRange(b.usbChannel, 0, p.inputChannels - 1)) {
      return 'broadcast.$idx.usb_channel ${b.usbChannel}: must be below input_channels (${p.inputChannels})';
    }
    if (b.mix && !_inRange(b.mixWith, 0, p.inputChannels - 1)) {
      return 'broadcast.$idx.mix_with ${b.mixWith}: must be below input_channels (${p.inputChannels})';
    }
    if (b.mix && b.mixWith == b.usbChannel) return 'broadcast.$idx.mix_with ${b.mixWith}: must differ from usb_channel';
    if (b.stereo) {
      final e = _stereoRouteError(b.route, 0, 'broadcast', idx);
      if (e.isNotEmpty) return e;
    }
    if (b.encrypted && !_textOk(b.broadcastCode, 4, bcastCodeMaxBytes)) {
      return 'broadcast.$idx.broadcast_code: 4..16 bytes required when encrypted';
    }
    if (!_inRange(b.broadcastId, 0, 0xffffff)) return 'broadcast.$idx.broadcast_id: 24-bit value';
    for (var j = 0; j < i; j++) {
      final o = p.broadcasts[j];
      if (!o.enabled) continue;
      if (o.board == b.board && o.slot == b.slot) {
        return 'broadcast.${j + 1} and broadcast.$idx both use board ${b.board} slot ${b.slot}';
      }
      final ch = _sharedChannel(o.route, b.route);
      if (ch >= 0 && o.usbChannel == b.usbChannel) return 'broadcast.${j + 1} and broadcast.$idx both use usb_channel $ch';
      if (ch >= 0) return 'broadcast.${j + 1} and broadcast.$idx both use USB channel $ch (mix_with)';
      if (o.name == b.name) return 'broadcast.${j + 1} and broadcast.$idx have the same name';
      if (b.broadcastId != 0 && o.broadcastId == b.broadcastId) {
        return 'broadcast.${j + 1} and broadcast.$idx have the same broadcast_id';
      }
    }
  }
  if (enabled == 0) return 'no broadcast is enabled';
  final phones = _validatePhones(p);
  if (phones.isNotEmpty) return phones;
  final layout = _validateLayoutS(p);
  if (layout.isNotEmpty) return layout;
  final other = _validateOtherCard(p);
  if (other.isNotEmpty) return other;
  final line = _validateLineOut(p);
  if (line.isNotEmpty) return line;
  if (p.multicast.enabled) {
    final groups = p.multicast.groups;
    for (var g = 0; g < groups.length; g++) {
      if (parseGroup(groups[g]) == null) return 'multicast.group.${g + 1}: not a multicast address/port';
      for (var h = 0; h < g; h++) {
        if (parseGroup(groups[h]) == parseGroup(groups[g])) return 'multicast.group.${h + 1} and group.${g + 1} are identical';
      }
    }
  }
  return '';
}

// 0.53.0 (P20): the line out's channels with source usb on a card of [card] channels (line_channels_ok()); [pre] is ''
// or 'routes.<n>ch: ' for the other card's values.
String _lineChannelsError(int l, int r, int card, String pre) {
  if (l < 0) return '${pre}line_out: source usb needs usb_channel';
  if (l >= card) return '${pre}line_out.usb_channel: USB 1..$card on this $card-channel profile';
  if (r >= 0 && r >= card) return '${pre}line_out.usb_channel_r: USB 1..$card on this $card-channel profile';
  if (r == l) return '${pre}line_out.usb_channel_r: empty, or another channel than usb_channel';
  return '';
}

// validate_line_out(): the line out may read any USB channel, also one a version reads (no uniqueness rule).
String _validateLineOut(ShowProfile p) {
  final lo = p.lineOut;
  if (!lineSources.contains(lo.source)) return 'line_out.source: stream, usb or off';
  if (!_inRange(lo.stream, 0, maxStreams)) return 'line_out.stream: 1..$maxStreams'; // 0 = 1, as zero-filled in C
  final level = lo.levelDb;
  if (level != null && !_inRange(level, lineLevelMinDb, lineLevelMaxDb)) return 'line_out.level_db: $lineLevelMinDb..$lineLevelMaxDb';
  if (lo.source != lineSrcUsb) return ''; // the channels and mono are not used (nor written)
  bool inRange(int c, bool sameOk) => _inRange(c, lineNone, inputChMax - 1) || (sameOk && c == lineSame);
  if (!inRange(lo.usbChannel, false) || !inRange(lo.usbChannelR, false) || !inRange(lo.otherUsbChannel, true) || !inRange(lo.otherUsbChannelR, true)) {
    return 'line_out.usb_channel: empty or an integer 0..${inputChMax - 1}';
  }
  final mine = _lineChannelsError(lo.usbChannel, lo.usbChannelR, p.inputChannels, '');
  if (mine.isNotEmpty || p.other.inputChannels == 0) return mine;
  final card = p.other.inputChannels;
  return _lineChannelsError(lo.otherUsbChannel == lineSame ? lo.usbChannel : lo.otherUsbChannel,
      lo.otherUsbChannelR == lineSame ? lo.usbChannelR : lo.otherUsbChannelR, card, 'routes.${card}ch: ');
}

// key = value, quoting values that would not survive trimming or quote stripping.
final _edgeSpace = RegExp(r'^[ \t\r\n\v\f]|[ \t\r\n\v\f]$');
String _strLine(String key, String val) {
  if (val.isEmpty) return '$key =\n';
  if (_edgeSpace.hasMatch(val) || val[0] == '"') return '$key = "$val"\n';
  return '$key = $val\n';
}

String _hex(int n, int width) => n.toRadixString(16).toUpperCase().padLeft(width, '0');

/// Canonical INI, byte for byte what show_profile_serialize() writes.
String serializeProfile(ShowProfile p) {
  final out = StringBuffer('; Auracast Cinema show profile (docs/show-profile.md)\n\n[show]\n')
    ..write(_strLine('name', p.name))
    ..write('extra_delay_ms = ${p.extraDelayMs}\n')
    ..write('tx_power_dbm = ${p.txPowerDbm}\n')
    ..write('mode = ${p.mode == 'show' ? 'show' : 'normal'}\n')
    ..write('input_channels = ${p.inputChannels}\n');
  // Only when on: a profile without T stays exactly as it was.
  if (p.presentationMs != 0) out.write('presentation_ms = ${p.presentationMs}\n');
  // Only when set: without it the touchscreen keeps the build's language, as before.
  if (p.uiLang.isNotEmpty) out.write('ui_lang = ${p.uiLang}\n');
  // 0.51.0 (ADR-0036): only when S / when known: a profile in layout A without the film's language stays as before.
  if (p.auracastLayout == auracastLayoutS) out.write('auracast_layout = S\n');
  if (p.originalLang.isNotEmpty) out.write('original_lang = ${p.originalLang}\n');
  for (var i = 0; i < p.broadcasts.length; i++) {
    final b = p.broadcasts[i];
    out
      ..write('\n[broadcast.${i + 1}]\n')
      ..write('enabled = ${b.enabled}\n')
      ..write(_strLine('name', b.name))
      ..write(_strLine('lang', b.lang))
      ..write(_strLine('program_info', b.programInfo))
      ..write('preset = ${b.preset}\n')
      ..write('rtn = ${b.rtn}\n')
      ..write('board = ${b.board}\n')
      ..write('slot = ${b.slot}\n')
      ..write('usb_channel = ${b.usbChannel}\n');
    if (b.mix) out.write('mix_with = ${b.mixWith}\n'); // only when mixing: a mono profile stays as it was
    // 0.51.0: only when stereo / when said (disabled or not): a mono version without a role stays as it was
    if (b.stereo) out.write('stereo = 1\n');
    if (b.role != roleUnknown) out.write('role = ${b.role}\n');
    out
      ..write('encrypted = ${b.encrypted}\n')
      ..write(_strLine('broadcast_code', b.broadcastCode))
      ..write(b.broadcastId == 0 ? 'broadcast_id = 0\n' : 'broadcast_id = 0x${_hex(b.broadcastId, 6)}\n');
  }
  // Only the phone-only streams in use: a profile without them stays exactly as before.
  final used = [for (var i = 0; i < p.phones.length; i++) if (p.phoneInUse(i)) i];
  for (final i in used) {
    final ph = p.phones[i];
    out
      ..write('\n[phone.${i + 1}]\n')
      ..write('enabled = ${ph.enabled}\n')
      ..write(_strLine('name', ph.name))
      ..write(_strLine('lang', ph.lang))
      ..write(_strLine('program_info', ph.programInfo))
      ..write('usb_channel = ${ph.usbChannel}\n');
    if (ph.mix) out.write('mix_with = ${ph.mixWith}\n');
    if (ph.stereo) out.write('stereo = 1\n');
    if (ph.role != roleUnknown) out.write('role = ${ph.role}\n');
  }
  if (p.other.inputChannels != 0) {
    // Only when set: a profile for one card stays exactly as before.
    out.write('\n[routes.${p.other.inputChannels}ch]\n');
    for (var i = 0; i < p.other.routes.length; i++) {
      final r = p.other.routes[i];
      out.write('usb_channel.${i + 1} = ${r.usbChannel}\n');
      if (r.mix) out.write('mix_with.${i + 1} = ${r.mixWith}\n');
    }
    for (final i in used) {
      final r = p.other.phoneRoutes[i];
      out.write('usb_channel.p${i + 1} = ${r.usbChannel}\n');
      if (r.mix) out.write('mix_with.p${i + 1} = ${r.mixWith}\n');
    }
    // 0.53.0: the line out's channels on that card, only with source usb and when the file set them
    final lo = p.lineOut;
    if (lo.source == lineSrcUsb && lo.otherUsbChannel != lineSame) out.write(_lineChannelLine('line_out.usb_channel', lo.otherUsbChannel));
    if (lo.source == lineSrcUsb && lo.otherUsbChannelR != lineSame) out.write(_lineChannelLine('line_out.usb_channel_r', lo.otherUsbChannelR));
  }
  out
    ..write('\n[multicast]\n')
    ..write('enabled = ${p.multicast.enabled}\n');
  for (var i = 0; i < p.multicast.groups.length; i++) {
    out.write('group.${i + 1} = ${p.multicast.groups[i]}\n');
  }
  for (final i in used) {
    out.write('group.p${i + 1} = ${p.multicast.phoneGroups[i]}\n');
  }
  out
    ..write('sap = ${p.multicast.sap}\n')
    ..write('double_send = ${p.multicast.doubleSend}\n');
  // The film plan's keys (2026-10-06), only when not the default: a profile without them stays as before.
  if (p.hubEncodeMax != 0) out.write('hub_encode_max = ${p.hubEncodeMax}\n');
  if (p.qualityKbps != qualityAuto) out.write('quality = ${p.qualityKbps}\n');
  // 0.53.0 (P20): [line_out] last, only when not the default (stream 1 at the build's level): a profile without it stays
  // exactly as before. source always; stream with a stream other than 1; the channels and mono only with usb (what the
  // source uses); level_db when set.
  final lo = p.lineOut;
  if (!lo.isDefault) {
    out
      ..write('\n[line_out]\n')
      ..write('source = ${lo.source}\n');
    if (lo.source == lineSrcStream && lo.stream > 1) out.write('stream = ${lo.stream}\n');
    if (lo.source == lineSrcUsb) {
      out.write(_lineChannelLine('usb_channel', lo.usbChannel));
      if (lo.usbChannelR != lineNone) out.write(_lineChannelLine('usb_channel_r', lo.usbChannelR));
      if (lo.mono) out.write('mono = 1\n');
    }
    if (lo.levelDb != null) out.write('level_db = ${lo.levelDb}\n');
  }
  return out.toString();
}

// emit_line_channel(): 0-based, or empty for lineNone.
String _lineChannelLine(String key, int c) => c < 0 ? '$key =\n' : '$key = $c\n';

/// A deep copy ([ShowProfile.copy]).
ShowProfile cloneProfile(ShowProfile p) => p.copy();

/// '' when the hub takes a file of this size, else its message (INVALID, line 0).
String sizeError(String text) => utf8Bytes(text) > profileMaxBytes ? 'larger than $profileMaxBytes bytes' : '';

/// show_profile_check_card(): '' when the profile is for this Inclusia's USB card, else the hub's message
/// ("profile for the 4-channel USB card; this Inclusia has the 8-channel card": show_profile.c's words
/// since profile/inclusia-naming, 2026-10-04). The rule is equality.
String checkCard(ShowProfile p, int cardChannels) {
  if (p.inputChannels == cardChannels) return '';
  return 'profile for the ${p.inputChannels}-channel USB card; this Inclusia has the $cardChannels-channel card';
}

/// forCard()'s and moveToCard()'s result: a [profile], or the [message] why not.
class CardProfile {
  const CardProfile.of(ShowProfile this.profile) : message = null;
  const CardProfile.refused(String this.message) : profile = null;

  final ShowProfile? profile;
  final String? message;

  bool get ok => profile != null;

  @override
  String toString() => ok ? 'profile for ${profile!.inputChannels} channels' : message!;
}

/// show_profile_for_card(), the hub's card check since [routes.<n>ch]: the profile as the hub plays
/// it on a card with [cardChannels] channels, or checkCard()'s message when the file has no routes
/// for that card. For the file's own card the profile is a copy; for the card of p.other the routes
/// are swapped, so the result is a profile for that card that still holds the routes of the card the
/// file was written for (it saves as a file for both cards). [p] is not changed.
CardProfile forCard(ShowProfile p, int cardChannels) {
  if (p.inputChannels == cardChannels) return CardProfile.of(p.copy());
  if (p.other.inputChannels != cardChannels) return CardProfile.refused(checkCard(p, cardChannels));
  final q = p.copy();
  for (var i = 0; i < q.broadcasts.length; i++) {
    final b = q.broadcasts[i];
    final mine = b.route;
    b.route = p.other.routes[i];
    q.other.routes[i] = mine;
  }
  for (var i = 0; i < q.phones.length; i++) {
    final ph = q.phones[i];
    final mine = ph.route;
    ph.route = p.other.phoneRoutes[i].copy();
    q.other.phoneRoutes[i] = mine;
  }
  // 0.53.0: each line out channel the [routes.<n>ch] section set
  final lo = q.lineOut;
  if (lo.otherUsbChannel != lineSame) {
    final mine = lo.usbChannel;
    lo
      ..usbChannel = lo.otherUsbChannel
      ..otherUsbChannel = mine;
  }
  if (lo.otherUsbChannelR != lineSame) {
    final mine = lo.usbChannelR;
    lo
      ..usbChannelR = lo.otherUsbChannelR
      ..otherUsbChannelR = mine;
  }
  q.other.inputChannels = p.inputChannels;
  q.inputChannels = cardChannels;
  return CardProfile.of(q);
}

/// show_profile_set_other_card(): a copy of [p] with the default routes for a card with
/// [cardChannels] channels as its [routes.<n>ch] section (0 removes the section), or null for p's
/// own card or a count outside 2..16.
ShowProfile? setOtherCard(ShowProfile p, int cardChannels) {
  final q = p.copy();
  if (cardChannels == 0) {
    q.other = _noOtherCard();
    q.lineOut
      ..otherUsbChannel = lineSame
      ..otherUsbChannelR = lineSame;
    return q;
  }
  if (!_inRange(cardChannels, inputChMin, inputChMax) || cardChannels == p.inputChannels) return null;
  // 0.53.0: the line out's [line_out] channels on the new card too
  q.lineOut
    ..otherUsbChannel = lineSame
    ..otherUsbChannelR = lineSame;
  q.other = OtherCard(
    inputChannels: cardChannels,
    routes: List.generate(q.broadcasts.length, (i) => defaultRoute(cardChannels, i)),
    phoneRoutes: List.generate(q.phones.length, defaultPhoneRoute),
  );
  return q;
}

/// Moves a profile to the other USB card: input_channels and the routes together, as the layout
/// table of docs/show-profile.md ("Routing"): version k is USB k+1 on the 4-channel card and the
/// pair USB 2k+1 + 2k+2 mixed to mono on the 8-channel card. A mono track on one half of a pair
/// becomes that pair's version. A profile with a [routes.<n>ch] section for that card takes those
/// routes instead (forCard()). Refused with a message when the profile is not valid, an enabled
/// broadcast has a route with no counterpart (a mix of two versions, a mix across two pairs) or the
/// result would not be valid; [p] is not changed.
CardProfile moveToCard(ShowProfile p, int cardChannels) {
  final from = p.inputChannels;
  if (from == cardChannels) return CardProfile.of(p.copy());
  if (p.other.inputChannels == cardChannels) return forCard(p, cardChannels);
  if (!const [4, 8, 16].contains(from) || !const [4, 8, 16].contains(cardChannels)) {
    return const CardProfile.refused(
        'only between the 4-, 8- and 16-channel cards: change input_channels and the routes in the INI text');
  }
  final invalid = validateProfile(p);
  if (invalid.isNotEmpty) return CardProfile.refused('not valid yet: $invalid');
  final q = p.copy()..inputChannels = cardChannels;
  if ((from == 8) == (cardChannels == 8)) {
    // Both mono (the 4- and the 16-channel cards, op-app 2026-10-07): version k stays on USB k+1.
    final clash = validateProfile(q);
    return clash.isNotEmpty ? CardProfile.refused('on the $cardChannels-channel card: $clash') : CardProfile.of(q);
  }
  for (var i = 0; i < maxBroadcasts; i++) {
    final b = q.broadcasts[i];
    // Enabled broadcasts are within the card (validated); a disabled one may hold any channel.
    final c = b.usbChannel < from ? b.usbChannel : i;
    if (b.mixWith >= from) b.mix = false;
    if (cardChannels == 8) {
      if (b.mix && b.enabled) {
        return CardProfile.refused(
            'broadcast.${i + 1} mixes USB ${c + 1}+${b.mixWith + 1} of the $from-channel card: make it one channel first');
      }
      b.route = ProfileRoute(usbChannel: 2 * c, mix: true, mixWith: 2 * c + 1);
    } else {
      final pair = b.mix && c ~/ 2 == b.mixWith ~/ 2;
      if (b.mix && !pair && b.enabled) {
        return CardProfile.refused('broadcast.${i + 1} mixes USB ${c + 1}+${b.mixWith + 1}, not one stereo pair: '
            'make it one pair or one channel first');
      }
      b.route = ProfileRoute(usbChannel: c ~/ 2);
    }
  }
  // An enabled phone-only stream moves the same way; a disabled one keeps its route (not checked).
  for (var i = 0; i < q.phones.length; i++) {
    final ph = q.phones[i];
    if (!ph.enabled) continue;
    final c = ph.usbChannel;
    if (cardChannels == 8) {
      if (ph.mix) return CardProfile.refused('phone.${i + 1} mixes USB ${c + 1}+${ph.mixWith + 1} of the $from-channel card: make it one channel first');
      ph.route = ProfileRoute(usbChannel: 2 * c, mix: true, mixWith: 2 * c + 1);
    } else {
      if (ph.mix && c ~/ 2 != ph.mixWith ~/ 2) {
        return CardProfile.refused('phone.${i + 1} mixes USB ${c + 1}+${ph.mixWith + 1}, not one stereo pair: make it one pair or one channel first');
      }
      ph.route = ProfileRoute(usbChannel: c ~/ 2);
    }
  }
  final clash = validateProfile(q); // e.g. both halves of one pair played as two versions
  if (clash.isNotEmpty) return CardProfile.refused('on the $cardChannels-channel card: $clash');
  return CardProfile.of(q);
}

/// The live profile as status.profile reports it (the decoded JSON map: the INI keys as field
/// names, without broadcast codes), as a profile for the form: for a hub without the profile
/// library, whose files cannot be read. Unknown or mistyped fields keep their defaults; an encrypted
/// broadcast needs its code typed again. It is the profile for the hub's card (the hub has already
/// taken the routes of a [routes.<n>ch] section for it), without the other card's routes.
ShowProfile profileFromStatus(Object? sp) {
  final p = blankProfile();
  final src = sp is Map ? sp : const <Object?, Object?>{};
  String str(Map<Object?, Object?> m, String k, String d) => m[k] is String ? m[k] as String : d;
  bool flag(Map<Object?, Object?> m, String k, bool d) => m[k] is bool ? m[k] as bool : d;
  // A JSON number: whole values only (the fields are int).
  int number(Map<Object?, Object?> m, String k, int d) => switch (m[k]) {
        final int v => v,
        final double v when v.isFinite && v == v.truncateToDouble() => v.toInt(),
        _ => d,
      };
  // 0.51.0: a role a later hub adds reads as unknown (the list grows only by addition); no key keeps the default.
  String roleOf(Map<Object?, Object?> m, String d) => m['role'] is String ? (roleNames.contains(m['role']) ? m['role'] as String : roleUnknown) : d;
  final layout = str(src, 'auracast_layout', p.auracastLayout); // not in status.profile today; toJson() writes it
  p
    ..auracastLayout = layout == auracastLayoutS ? auracastLayoutS : auracastLayoutA
    ..originalLang = str(src, 'original_lang', p.originalLang)
    ..name = str(src, 'name', p.name)
    ..extraDelayMs = number(src, 'extra_delay_ms', p.extraDelayMs)
    ..txPowerDbm = number(src, 'tx_power_dbm', p.txPowerDbm)
    ..mode = str(src, 'mode', p.mode)
    ..inputChannels = number(src, 'input_channels', p.inputChannels)
    ..presentationMs = number(src, 'presentation_ms', p.presentationMs)
    ..uiLang = str(src, 'ui_lang', p.uiLang);
  final bs = src['broadcasts'];
  if (bs is List) {
    for (var i = 0; i < bs.length && i < maxBroadcasts; i++) {
      final m = bs[i];
      if (m is! Map) continue;
      final b = p.broadcasts[i];
      b
        ..enabled = flag(m, 'enabled', b.enabled)
        ..name = str(m, 'name', b.name)
        ..lang = str(m, 'lang', b.lang)
        ..programInfo = str(m, 'program_info', b.programInfo)
        ..preset = str(m, 'preset', b.preset)
        ..rtn = number(m, 'rtn', b.rtn)
        ..board = str(m, 'board', b.board)
        ..slot = number(m, 'slot', b.slot)
        ..usbChannel = number(m, 'usb_channel', b.usbChannel)
        ..mix = flag(m, 'mix', b.mix)
        ..mixWith = number(m, 'mix_with', b.mixWith)
        ..encrypted = flag(m, 'encrypted', b.encrypted)
        ..broadcastCode = str(m, 'broadcast_code', b.broadcastCode)
        ..broadcastId = number(m, 'broadcast_id', b.broadcastId)
        ..stereo = flag(m, 'stereo', b.stereo)
        ..role = roleOf(m, b.role);
    }
  }
  final m = src['multicast'];
  if (m is Map) {
    p.multicast
      ..enabled = flag(m, 'enabled', p.multicast.enabled)
      ..sap = flag(m, 'sap', p.multicast.sap)
      ..doubleSend = flag(m, 'double_send', p.multicast.doubleSend);
    final groups = m['groups'];
    if (groups is List) {
      for (var i = 0; i < groups.length && i < 4; i++) {
        final g = groups[i];
        if (g is String) p.multicast.groups[i] = g;
      }
    }
    p.hubEncodeMax = number(m, 'hub_encode_max', p.hubEncodeMax);
    p.qualityKbps = qualityFromName(m['quality']) ?? p.qualityKbps;
    // one entry per possible phone-only stream: the count comes from the array (4 before 2026-10-06, 12)
    final pg = m['phone_groups'];
    if (pg is List) {
      for (var i = 0; i < pg.length && i < maxPhoneStreamsAll; i++) {
        final g = pg[i];
        if (g is String) p.multicast.phoneGroups[i] = g;
      }
    }
  }
  // The phone-only streams come with it when the hub reports them (only while one is in use, ADR-0019).
  final ps = src['phone_streams'];
  if (ps is List) {
    for (var i = 0; i < ps.length && i < maxPhoneStreamsAll; i++) {
      final m = ps[i];
      if (m is! Map) continue;
      final ph = p.phones[i];
      ph
        ..enabled = flag(m, 'enabled', ph.enabled)
        ..name = str(m, 'name', ph.name)
        ..lang = str(m, 'lang', ph.lang)
        ..programInfo = str(m, 'program_info', ph.programInfo)
        ..usbChannel = number(m, 'usb_channel', ph.usbChannel)
        ..mix = flag(m, 'mix', ph.mix)
        ..mixWith = number(m, 'mix_with', ph.mixWith)
        ..stereo = flag(m, 'stereo', ph.stereo)
        ..role = roleOf(m, ph.role);
    }
  }
  // 0.53.1 (P21): the hall's own pair (status.profile.line_out, a hub with contract/p4-ctl-line-out); without it the
  // section's default (an older hub: what it plays is not known from here)
  final lo = LineOut.fromStatus(src['line_out']);
  if (lo != null) p.lineOut = lo;
  return p;
}

/// `[multicast] quality`'s text (`auto`, `64`, `96`, `128`, as status.profile reports it) as
/// [ShowProfile.qualityKbps]; null for anything else.
int? qualityFromName(Object? q) {
  if (q == 'auto') return qualityAuto;
  final n = q is String ? int.tryParse(q) : (q is int ? q : null);
  return n != null && qualityValues.contains(n) ? n : null;
}

const _showKeys = [
  ('name', "the show's name"),
  ('extra_delay_ms', 'the extra delay'),
  ('presentation_ms', 'the presentation time'),
  ('tx_power_dbm', 'the transmit power'),
];

bool _sameRoute(ProfileRoute a, ProfileRoute b) {
  final x = a.mix ? ([a.usbChannel, a.mixWith]..sort()) : [a.usbChannel];
  final y = b.mix ? ([b.usbChannel, b.mixWith]..sort()) : [b.usbChannel];
  if (x.length != y.length) return false;
  for (var i = 0; i < x.length; i++) {
    if (x[i] != y[i]) return false;
  }
  return true;
}

/// What a profile changes besides names, languages and program info, against the live one: the rule
/// names_only of show mode (docs/control-api.md "Names between films in show mode (U16)",
/// hub_api_profile_names_only(); op-app's namesOnlyChanges). Empty when Inclusia would take it between
/// films, else what it refuses, in words. A hint only: Inclusia decides. Both profiles are for the
/// hub's card; the mode is not compared (show mode stays on), nor the other card's routes, nor the keys
/// of a broadcast or phone-only stream that is off in both, nor broadcast codes.
///
/// The touchscreen's language (`[show] ui_lang`) counts with the names (hub_api_profile_names_only());
/// the plan's keys (`[multicast] hub_encode_max`, `quality`) do not ([planOnlyChanges] takes them).
List<String> namesOnlyChanges(ShowProfile live, ShowProfile next) => _showModeChanges(live, next, plan: false);

/// What a profile changes besides the film's audio plan, against the live one: the plan rule of show
/// mode (ADR-0025 point 1; control-api.md "The plan rule in show mode", hub_api_profile_plan_only()),
/// for a hub with `info.features.show_plan`: [namesOnlyChanges] plus the phone-only streams switched
/// on or off (a stream that starts or stops brings its route; one on before and after keeps it, and
/// keeps its group) and `[multicast] hub_encode_max` and `quality`. Empty when Inclusia would take it
/// between films. A hint only: Inclusia decides (its firmware of 2026-10-06 takes streams 1..4 so).
List<String> planOnlyChanges(ShowProfile live, ShowProfile next) => _showModeChanges(live, next, plan: true);

List<String> _showModeChanges(ShowProfile live, ShowProfile next, {required bool plan}) {
  final out = <String>[];
  final lj = live.toJson(), nj = next.toJson();
  for (final (k, what) in _showKeys) {
    if (lj[k] != nj[k]) out.add(what);
  }
  for (var i = 0; i < live.broadcasts.length && i < next.broadcasts.length; i++) {
    final a = live.broadcasts[i], b = next.broadcasts[i];
    if (!a.enabled && !b.enabled) continue;
    if (a.enabled != b.enabled) {
      out.add('broadcast ${i + 1} switched ${b.enabled ? 'on' : 'off'}');
    } else if (a.preset != b.preset ||
        a.rtn != b.rtn ||
        a.board != b.board ||
        a.slot != b.slot ||
        a.encrypted != b.encrypted ||
        a.broadcastId != b.broadcastId) {
      out.add("broadcast ${i + 1}'s Auracast settings");
    }
    if (a.enabled && b.enabled && !_sameRoute(a.route, b.route)) out.add("broadcast ${i + 1}'s USB channel");
  }
  String m(ProfileMulticast x) => '${x.enabled}|${x.groups.join(',')}|${x.sap}|${x.doubleSend}';
  if (m(live.multicast) != m(next.multicast)) out.add('the multicast settings');
  if (!plan && (live.hubEncodeMax != next.hubEncodeMax || live.qualityKbps != next.qualityKbps)) {
    out.add("the phone streams' quality or the streams Inclusia encodes");
  }
  for (var i = 0; i < live.phones.length && i < next.phones.length; i++) {
    final a = live.phones[i], b = next.phones[i];
    if (!a.enabled && !b.enabled) continue;
    if (a.enabled != b.enabled && !plan) out.add('phone-only stream ${i + 1} switched ${b.enabled ? 'on' : 'off'}');
    if (a.enabled && b.enabled && !_sameRoute(a.route, b.route)) out.add("phone-only stream ${i + 1}'s USB channel");
    if (live.multicast.phoneGroups[i] != next.multicast.phoneGroups[i]) out.add("phone-only stream ${i + 1}'s multicast group");
  }
  return out;
}

/// The phone-only streams (1-based) that [next] switches on and off against [live] (op-app's
/// phoneSwitches(), the editor's note in show mode).
({List<int> on, List<int> off}) phoneSwitches(ShowProfile live, ShowProfile next) {
  final on = <int>[], off = <int>[];
  for (var i = 0; i < live.phones.length && i < next.phones.length; i++) {
    if (!live.phones[i].enabled && next.phones[i].enabled) on.add(i + 1);
    if (live.phones[i].enabled && !next.phones[i].enabled) off.add(i + 1);
  }
  return (on: on, off: off);
}

// The first USB channel of the card that no enabled broadcast and no other enabled phone stream reads,
// or -1.
int _freeChannel(ShowProfile p, int i) {
  final used = <int>{};
  void take(ProfileRoute r) {
    used.add(r.usbChannel);
    if (r.mix) used.add(r.mixWith);
  }

  for (final b in p.broadcasts) {
    if (b.enabled) take(b.route);
  }
  for (var j = 0; j < p.phones.length; j++) {
    if (j != i && p.phones[j].enabled) take(p.phones[j].route);
  }
  for (var c = 0; c < p.inputChannels; c++) {
    if (!used.contains(c)) return c;
  }
  return -1;
}

/// The editor's switch of phone stream [i] (changes and returns [p]; op-app's switchPhone): switched
/// on, it keeps its route when the card has it and no enabled broadcast or phone stream reads it, else
/// it takes the first free channel mono (on the 4-channel card USB 5..8 do not exist, on the 8-channel
/// card USB 9..16); with none free
/// it keeps its route and the validation says why.
ShowProfile switchPhone(ShowProfile p, int i, bool on) {
  final x = p.phones[i];
  x.enabled = on;
  if (!on) return p;
  final mine = x.route;
  final taken = [
    for (final b in p.broadcasts)
      if (b.enabled) b.route,
    for (var j = 0; j < p.phones.length; j++)
      if (j != i && p.phones[j].enabled) p.phones[j].route,
  ].any((r) => _sharedChannel(r, mine) >= 0);
  final outside = x.usbChannel >= p.inputChannels || (x.mix && x.mixWith >= p.inputChannels);
  if (outside || taken) {
    final c = _freeChannel(p, i);
    if (c >= 0) x.route = ProfileRoute(usbChannel: c);
  }
  return p;
}
