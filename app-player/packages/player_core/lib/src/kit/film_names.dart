// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The broadcast names follow each film (U16, the decision of 2026-10-05; the design notes of the player
/// "Version 0.24.0 (P11o)"): when a film is loaded or armed and nothing plays, the names, program
/// info and language of its audio versions (the item's confirmed or sure `film_tracks`) are applied
/// to the hub through its profile library (`profile_save` + `profile_apply`, the same path as the
/// presentation time T). Only the broadcasts whose name, program info or language change are touched
/// (a change of class `bcast` restarts that broadcast for a few seconds, docs/show-profile.md); never
/// while a film plays, never in an intermission, never for the second part of a split film; at most
/// once per film loaded. The show setting `auto_broadcast_names` (default on) turns it off.
///
/// 0.26.0 (P11q, ADR-0019 point 2): a film's phone-only versions name the profile's phone-only
/// streams (`[phone.N]`) on their USB channels: switched on (and the ones no version of the film uses
/// switched off) between films, a change of class `phone` (the stream is re-announced; no Auracast
/// broadcast restarts). In Inclusia's show mode (control-api.md "Names between films in show mode
/// (U16)") only names, languages and program info may change: no stream is switched on or off, an
/// unused phone-only stream says "not in this film", and the hub's refusals (`SHOW_MODE` with its
/// `rule`) are shown to the operator and tried once more when nothing plays again.
///
/// 0.27.0 (P11s, ADR-0022 / U20): a name made by the rules 1.4 (`{venue} {CODE}[ {ROLE}]`) gets the
/// festival's venue of the show's settings in front of its code ([FilmBroadcastName.rest]); a name
/// the operator typed stays as typed. After our test of 0.26.0: a read or a confirm of the
/// loaded film tries its names again ([BroadcastNamer.retry]) and says applied, waiting or why not;
/// [plannedNames] gives each broadcast's planned name and its state for the Inclusia panel.
///
/// 0.31.0 (P11w, ADR-0025): the names carry the **film audio plan**. On a hub that takes the plan in
/// show mode (`info.features.show_plan`, control-api.md "The plan rule in show mode") the phone-only
/// streams are switched on for this film's versions and off for the rest in show mode too; with the
/// names go `[multicast] hub_encode_max` (without the laptop encoder: enough for every stream the film
/// sends, at most 8, so none is quiet; with it: the show's K or Inclusia's own), `quality` (the show's,
/// `auto` by default: ADR-0025's table) and `[show] ui_lang` (the festival's language, so the
/// touchscreen follows it), each only when the hub's profile has the key ([PlanSettings],
/// [PlanChange]). Without the laptop encoder a film never switches on more than 8 phone streams.
///
/// 0.46.3 (P12t, the decision of 2026-10-25, ADR-0035): when the hub reports the encoder card carrying the
/// streams ([HubStatus.encoderCardPlan]: `features.encoder_card`, the card `up` with 16 channels) a film plans up to
/// [cardStreamsMost] phone streams (the 4 broadcasts' copies and `[phone.1..12]`), `hub_encode_max` is not written and
/// no version is "not sent" because of K ([PlanSettings.card]). Without the card (absent, identifying, lost, 8 wide)
/// the rules above stay exactly. The plan is taken between films only, so a card lost during a film changes nothing
/// until the next film's plan.
///
/// 0.52.1 (P19, our card of 2026-11-03 "Switch empty channels off": "Only the film's real versions go on air, so
/// headsets list only real choices"): outside show mode an Auracast broadcast the film has no real version for is
/// switched off between films (`[broadcast.N] enabled = false`, Applies `bcast`; its name as the hub has it) and on again
/// for a film that has one. In show mode the hub keeps every broadcast on air (ADR-0025 point 4): the names as before,
/// and the operator hears "AD: not used in this film; Inclusia keeps it on air in show mode".
///
/// 0.53.0 (P20, our hall layout of 2026-11-04, contract/profile-line-out): **the hall row**. The hall's speakers
/// play their own pair on the hub's analog line out (the DAC): with the film's names and plan goes `[line_out]` with
/// `source = usb` and the pair (or the one channel) of the film's hall version ([hallVersionOf]: its original, INT, on
/// USB 1 or the pair USB 1+2 in a prepared master; the hall hears the original and reads the subtitles), `mono = 1` for
/// a mono PA and `level_db` when the show sets it ([HallLineSettings]). Only to a hub that reports a line out (`status.line_out`), between films only, in show mode
/// under the plan rule (control-api.md "The hall's own pair": every `[line_out]` key is the film's plan there), never
/// during a film; [PlanChange.lineOut] says it in the hub's words ([lineOutText]).
///
/// Pure Dart: [filmNamesOf] (what a film brings), [namesChanges] (what would change on the hub),
/// [setProfileTexts] (the profile's text with only those keys changed), [decideNames] (may it run
/// now) and [BroadcastNamer] (runs it through [KitControl] and reports every step).
library;

import 'dart:async';
import 'dart:convert' show jsonEncode;

import '../engine/player_state.dart';
import '../laptop/encoder_setup.dart' show laptopEncoderOn;
import '../msg.dart';
import '../show/show.dart';
import '../tracks/film_proposal.dart';
import '../tracks/live_audio.dart' show liveAudioOf, oneTrackGraph;
import '../tracks/track_names.dart' show cutWords, utf8Cut;
import '../tracks/track_plan.dart' show isHallLayout, slotNameWord, slotWord;
import 'hub_status.dart';
import 'kit_client.dart';
import 'kit_control.dart';
import 'show_profile.dart';
import 'text_fit.dart';

/// The show file's key (a boolean at the top level; absent = on).
const autoNamesKey = 'auto_broadcast_names';

/// The show's setting: the names follow each film between films (default on).
bool autoBroadcastNames(Show show) => show.extra[autoNamesKey] != false;

/// 0.57.2 (N, our promise to us of 2026-11-22): the show file's key (a boolean at the top level; absent =
/// on): between films, with no film loaded or playing and no sound on Inclusia's USB, the player answers yes when
/// Inclusia's apply would restart more than the broadcasts whose names change (its question "Applying restarts ...").
/// Off: such an apply is declined, as before 0.57.2 (names.fail.more).
const quietRestartKey = 'names_restart_when_quiet';

/// The show's setting [quietRestartKey] (default on).
bool namesRestartWhenQuiet(Show show) => show.extra[quietRestartKey] != false;

/// The USB channels (1-based) on which Inclusia hears sound (above [namesUsbQuietDbfs]).
List<int> usbLoudChannels(HubStatus hub) =>
    [for (final x in hub.usb.inputs) if ((x.holdDbfs ?? x.peakDbfs ?? -120) > namesUsbQuietDbfs) x.ch + 1];

/// 0.46.2 (P12s, our test of 2026-10-25): the show file's key (a boolean at the top level; absent = off): this
/// show does not write Inclusia's profile. A rehearsal or a test show with a kit address would otherwise save and apply
/// a profile on the kit with every film it cues (and replace the profile someone else put there).
const noKitProfileWriteKey = 'no_kit_profile_write';

/// 0.46.3 (P12t): the show file's mark of a test show (a boolean at the top level; absent = a festival show).
const testShowKey = 'test_show';

/// Why the show does not write Inclusia's profile: `setting` (the show's switch on), `rehearsal` (a `--rehearsal` run),
/// `test` (a show marked [testShowKey]); null = it writes it.
///
/// 0.46.3 (P12t, our bench finding of 2026-10-25: a test show replaced the test bench's live profile at 17:05): the
/// switch absent means ON for a rehearsal run and a test show, OFF for a festival show; the switch written in the show
/// file (true or false) always wins.
String? kitProfileHandsOffBy(Show show, {bool rehearsal = false}) {
  final v = show.extra[noKitProfileWriteKey];
  if (v is bool) return v ? 'setting' : null;
  if (rehearsal) return 'rehearsal';
  return show.extra[testShowKey] == true ? 'test' : null;
}

/// The show does not write Inclusia's profile (names, plan keys, the one-S31 move): the names gate and the apply are
/// skipped ([kitProfileHandsOffBy]). Off by default for a festival show, so its behaviour is unchanged.
bool kitProfileHandsOff(Show show, {bool rehearsal = false}) => kitProfileHandsOffBy(show, rehearsal: rehearsal) != null;

/// 0.46.3 (P12t): why, in words (the end of the operator's lines).
String handsOffWords(String? by) => switch (by) {
      'rehearsal' => 'a rehearsal run does not write it unless the show says so',
      'test' => 'a test show does not write it unless the show says so',
      _ => 'Settings, Inclusia',
    };

/// How long before a timed start the names must be applied at the latest: a restart takes about 3 s
/// on api_sim (the profile pushed to each S31 in 0.9 / 1.5 s, then 1.5 s "starting"; measured by
/// kit_names_api_sim_test), a few seconds on the S31s, and the receivers and phones must find the
/// broadcast again; 20 s leaves room for all of it. Arming (`arm_min`, at least 1 minute) is earlier.
const namesRestartBudget = Duration(seconds: 20);

/// How long nothing must play (the player and the hub's USB inputs) before the names are applied.
const namesQuietFor = Duration(seconds: 1);

/// In Inclusia's show mode: the hub takes names only after 2 s of silence on its USB input (its rule
/// `sound`, HUB_API_SHOW_QUIET_MS 2000); the player waits a little longer.
const namesShowQuietFor = Duration(milliseconds: 2500);

/// 0.42.0 (P12i, a request of 2026-10-09): a film selected in the list while nothing is loaded brings its plan
/// once it has stayed selected this long (the arrows run through the list without a plan for every row they pass).
/// 0.56.5 (D18, F31): no longer used for the names (a selection sends none); kept for [selectedFilmOf]'s callers.
const namesSelectedFor = Duration(seconds: 3);

/// 0.42.0 (P12i): a status that came late ("no answer within 1.5 s", the 16-channel kit under load) is not
/// "Inclusia does not answer" while its last answer is this recent: the names do not wait for every answer to be on
/// time (our 16-language test: the gate said "Inclusia does not answer" until the film started).
const namesSlowStatusFor = Duration(seconds: 6);

/// The hub answers for the names: online, or only slow with a recent status ([namesSlowStatusFor]).
bool kitAnswersForNames(KitView kit, DateTime? now) =>
    kit.online ||
    (now != null && kit.hub != null && kitSlowAnswer(kit.error) && kit.updated != null && now.difference(kit.updated!) <= namesSlowStatusFor);

/// The program info of a phone-only stream that the film does not use, in show mode (it cannot be
/// switched off there): by the hall's language.
///
/// 0.46.2 (P12s): [auracast] = on an Auracast broadcast (the S31's Program_Info takes 40 bytes): the Greek words are
/// 40 bytes there ("Όχι σε αυτή την ταινία"); a phone-only stream keeps the longer 55 bytes.
String notInThisFilm(String hall, {bool auracast = false}) => hall == 'ell'
    ? (auracast ? 'Όχι σε αυτή την ταινία' : 'Δεν υπάρχει σε αυτή την ταινία')
    : 'Not in this film';

/// A USB input louder than this (its peak hold, dBFS) is sound on the hub's USB: the names wait.
const namesUsbQuietDbfs = -60.0;

/// The most phone streams Inclusia encodes itself (`[multicast] hub_encode_max` 1..8; ADR-0025's bench:
/// 9-10 streams, about 8 with 250 direct copies).
const hubEncodeMost = 8;

/// Inclusia's build default K (`CONFIG_HUB_MCAST_HUB_ENCODE_MAX`, 4 today) when the hub does not say.
const hubEncodeBuildDefault = 4;

/// 0.53.0 (P20): the show file's key of the hall's line out (an object; absent = follow the film, stereo, the build's
/// level): `{"follow": false}` leaves Inclusia's `[line_out]` as it is; `"mono": true` for a mono PA (a pair's mix on
/// both sides); `"level_db"` -60..0 below the DAC's full scale.
///
/// 0.54.0 (P24): `"pair"` (`shared`, `copy`, `none`) chooses the 16-channel card's layout: [HallPairWay], [hallPairWayOf].
const hallLineKey = hallLineOutKey;

/// 0.53.0 (P20): what the show wants of the hall's line out ([hallLineKey]).
class HallLineSettings {
  const HallLineSettings({this.follow = true, this.mono = false, this.levelDb});

  /// The line out follows each film's hall version (default); false = `[line_out]` stays as Inclusia has it.
  final bool follow;

  /// A mono PA: both sides play the pair's mix (ADR-0036 rule 3).
  final bool mono;

  /// -60..0 dB; null = the build's level (-6 dB, not written).
  final int? levelDb;
}

/// The show's [HallLineSettings].
HallLineSettings hallLineOf(Show show) {
  final v = show.extra[hallLineKey];
  if (v is! Map) return const HallLineSettings();
  final l = v['level_db'];
  final level = l is num && l == l.roundToDouble() && l >= lineLevelMinDb && l <= lineLevelMaxDb ? l.toInt() : null;
  return HallLineSettings(follow: v['follow'] != false, mono: v['mono'] == true, levelDb: level);
}

/// 0.53.0 (P20): the film's hall version (the hall row): what the hall hears, the film's original: its own INT version
/// (a prepared master's USB 1, or USB 1+2), else its version with the role original, else its first own version (a
/// film that plays one track: that track); null when the film names none (the line out then stays as it is). A choice
/// per film (a dubbed screening in the hall) is a later step.
FilmBroadcastName? hallVersionOf(FilmNames film) {
  final own = [for (final s in film.slots) if (s.own && !s.silent) s];
  return own.where((s) => s.slot == 'INT').firstOrNull ?? own.where((s) => s.role == 'original').firstOrNull ?? own.firstOrNull;
}

/// 0.53.0 (P20): the `[line_out]` the hall row writes for [film]: `source = usb`, its hall version's pair (a stereo
/// version, or a pair the record routes to one place) or its one channel (`usb_channel_r` empty), `mono` with a pair
/// for a mono PA, `level_db` when [s] sets it; null when the line out does not follow the films or the film has no
/// version.
///
/// 0.54.0 (P24, our cards of 2026-11-09): a film that plays the hall's own pair ([FilmNames.hallPair]) writes that
/// pair, USB 1+2 in stereo (a mono Original is on both sides of it: nothing else to do), whichever version is its hall
/// version.
LineOut? hallLineOutFor(FilmNames film, HallLineSettings s) {
  if (!s.follow) return null;
  if (film.hallPair) return LineOut(source: lineSrcUsb, usbChannel: 0, usbChannelR: 1, mono: s.mono, levelDb: s.levelDb);
  final v = hallVersionOf(film);
  if (v == null) return null;
  final r = v.usbChannelR;
  return LineOut(source: lineSrcUsb, usbChannel: v.usbChannel, usbChannelR: r ?? lineNone, mono: s.mono && r != null, levelDb: s.levelDb);
}

/// 0.55.0 (2026-11-13: Silver Robins with the Greek AD in the hall): the name of the hall pair's
/// version when it is not the Original (the operator put another version on the first row); null otherwise.
String? hallPairOther(FilmNames film) {
  if (!film.hallPair) return null;
  final v = hallVersionOf(film);
  return v == null || v.role == null || v.role == 'original' || v.name.isEmpty ? null : v.name;
}

/// 0.54.0 (P24): the hall's own pair in plain words: "Hall: USB 1+2, the Original in stereo" (a mono Original: "on both
/// sides"); null when [film] does not play the hall's pair. 0.55.0: another version there by its name ([hallPairOther]):
/// "Hall: USB 1+2, EL - AD in stereo".
String? hallPairWords(FilmNames film) {
  if (!film.hallPair) return null;
  final what = hallPairOther(film) ?? 'the Original';
  return film.monoOriginal == true ? 'Hall: USB 1+2, $what (mono) on both sides' : 'Hall: USB 1+2, $what in stereo';
}

/// The two line outs play the same (the other card's channels not compared: never heard on this card).
bool sameLineOut(LineOut a, LineOut b) => '${a.toJson()}' == '${b.toJson()}';

/// 0.53.0 (P20): [lo] in the hub's words (control-api.md, `hub_api_line_out_text()`, without the full stop):
/// `Line out: USB 1+2 in stereo, -6 dB`, `Line out: USB 1+2 (mono)`, `Line out: USB 3 (mono)`, `Line out: off`,
/// `Line out: stream 2`.
String lineOutText(LineOut lo) {
  final level = lo.levelDb == null ? '' : ', ${lo.levelDb} dB';
  return switch (lo.source) {
    lineSrcOff => 'Line out: off',
    lineSrcUsb when lo.usbChannelR >= 0 =>
      'Line out: USB ${lo.usbChannel + 1}+${lo.usbChannelR + 1}${lo.mono ? ' (mono)' : ' in stereo'}$level',
    lineSrcUsb => 'Line out: USB ${lo.usbChannel + 1} (mono)$level',
    _ => 'Line out: stream ${lo.stream < 1 ? 1 : lo.stream}$level',
  };
}

/// P11w (ADR-0025): what the player wants of the profile's plan keys with a film's names.
class PlanSettings {
  const PlanSettings({
    this.hallLine,
    this.laptopEncoder = false,
    this.hubEncodeMax,
    this.qualityKbps = 0,
    this.uiLang,
    this.keys = false,
    this.uiLangKey = false,
    this.kInForce,
    this.encoderCard = false,
    this.card = false,
    this.cardKbps = 0,
    this.stereoKeys = false,
    this.roleKeys = false,
  });

  /// 0.53.0 (P20): the hall's line out the show wants ([hallLineOf]); null = `[line_out]` is not written (a hub that
  /// reports no line out: [planSettingsOf]).
  final HallLineSettings? hallLine;

  /// 0.51.0 (P17, ADR-0036): the hub's status reports the stereo keys of its profile. 0.51.1 (P17b): a stereo version's
  /// `mix_with` and `stereo = 1` are written to ANY hub (control-api.md: "a Show Player may write the key to any hub"):
  /// the film's graph plays left and right apart, so a route on the left alone would send one side; a hub at capacity 0
  /// (a restart, the card not adopted yet) or without the key plays the pair's mix (rule 3). This only says whether
  /// `status.profile` can tell a stereo pair from a plain mix.
  final bool stereoKeys;

  /// 0.51.0 (P17, contract/p4-ctl-captions-ad): the hub's profile has `role` and `original_lang`: they are written.
  final bool roleKeys;

  /// 0.46.2 (P12s): the hub's streams come from the encoder card now (some stream's source is `encoder`): the plan
  /// line says so instead of "by Inclusia".
  final bool encoderCard;

  /// 0.46.3 (P12t): the encoder card carries the phone streams ([HubStatus.encoderCardPlan]): up to [cardStreamsMost]
  /// planned, K not used (not written), the laptop encoder not used.
  final bool card;

  /// 0.46.3 (P12t): the card's bitrate the hub reports (`status.plan.card_kbps`, else `status.multicast.encoder.kbps`);
  /// 0 = not reported.
  final int cardKbps;

  /// The show's laptop encoder is on (ADR-0023, Settings > Inclusia): the streams after K come from it.
  final bool laptopEncoder;

  /// The show's K (`hub_encode_max` of the show file, 1..8); null = Inclusia's own.
  final int? hubEncodeMax;

  /// The show's quality: 0 = auto (ADR-0025's table), else 64, 96 or 128 kbit/s.
  final int qualityKbps;

  /// The festival's language for the touchscreen (`[show] ui_lang`); null = leave the hub's.
  final String? uiLang;

  /// The hub's profile has `[multicast] hub_encode_max` and `quality` (it reports them in
  /// `status.profile.multicast`): only then are they written.
  final bool keys;

  /// The hub's profile has `[show] ui_lang` (`status.profile.ui_lang`).
  final bool uiLangKey;

  /// K the hub uses now (`status.multicast.laptop` or `info.laptop_input`), when it says (> 0).
  final int? kInForce;
}

/// The show file's key for the phone streams' quality (P11w): `auto` (absent), 64, 96 or 128.
const phoneQualityKey = 'phone_quality';

/// The show file's key for K (P11w): 1..8, how many phone streams Inclusia encodes itself before the
/// laptop encoder takes the rest; absent = Inclusia's own (its profile's, else its build default).
const hubEncodeMaxKey = 'hub_encode_max';

/// The show's quality: 0 = auto, else 64, 96 or 128.
int phoneQualityOf(Show show) {
  final v = show.extra[phoneQualityKey];
  final n = v is num ? v.toInt() : int.tryParse('${v ?? ''}');
  return const [64, 96, 128].contains(n) ? n! : 0;
}

/// The show's K (1..8), or null = Inclusia's own.
int? hubEncodeMaxOf(Show show) {
  final v = show.extra[hubEncodeMaxKey];
  final n = v is num ? v.toInt() : null;
  return n != null && n >= 1 && n <= hubEncodeMost ? n : null;
}

/// The plan keys [show] wants of [hub] with the names ([PlanSettings]): the laptop encoder's switch,
/// K, the quality, the festival's language for the touchscreen; which keys the hub's profile has.
PlanSettings planSettingsOf(Show show, HubStatus? hub, {bool? laptopOn}) {
  int? pos(int? x) => x != null && x > 0 ? x : null;
  return PlanSettings(
    // 0.40.0 (P12g): the encoder as it runs ([laptopOn]: on by itself too), else the show's switch
    laptopEncoder: laptopOn ?? laptopEncoderOn(show),
    hubEncodeMax: hubEncodeMaxOf(show),
    qualityKbps: phoneQualityOf(show),
    uiLang: festivalLanguageOf(show),
    keys: hub?.profile.hubEncodeMax != null,
    uiLangKey: hub?.profile.uiLang != null,
    kInForce: pos(hub?.multicast?.laptop?.hubEncodeMax) ?? pos(hub?.laptopInput?.hubEncodeMax),
    encoderCard: (hub?.multicast?.encoderStreams ?? 0) > 0,
    card: hub?.encoderCardPlan ?? false,
    cardKbps: pos(hub?.plan?.cardKbps) ?? pos(hub?.multicast?.encoderCard?.kbps) ?? 0,
    stereoKeys: hub != null && hub.profileStereoKeys,
    roleKeys: hub?.profileRoleKeys ?? false,
    // 0.53.0 (P20): the hall row only for a hub with a line out (status.line_out: the DAC board's build)
    hallLine: hub?.lineOut?.present ?? false ? hallLineOf(show) : null,
  );
}

/// 0.46.3 (P12t): the encoder card's Opus bitrate by stream count when the hub does not say (control-api.md: the card
/// is not CPU-limited like the hub; api_sim's CARD_KBPS).
const cardAutoKbps = 128;

/// P11w (ADR-0025): the film audio plan a film's names bring: how many phone streams it sends, K,
/// the hub's bitrate, and the plan keys that change ([hubEncodeMax], [qualityKbps], [uiLang]: null =
/// unchanged).
class PlanChange {
  const PlanChange({
    required this.streams,
    required this.k,
    required this.kbps,
    required this.laptop,
    this.hubEncodeMax,
    this.qualityKbps,
    this.uiLang,
    this.oldHubEncodeMax = 0,
    this.oldQualityKbps = 0,
    this.oldUiLang = '',
    this.notSent = const [],
    this.encoder = false,
    this.card = false,
    this.originalLang,
    this.oldOriginalLang = '',
    this.lineOut,
    this.oldLineOut,
  });

  /// 0.53.0 (P20): the hall row's `[line_out]` (null = unchanged) and the one Inclusia's profile has.
  final LineOut? lineOut;
  final LineOut? oldLineOut;

  /// 0.51.0 (P17): the film's original language for `[show] original_lang` (null = unchanged).
  final String? originalLang;
  final String oldOriginalLang;

  /// 0.46.2 (P12s): the encoder card encodes the streams ([PlanSettings.encoderCard]).
  final bool encoder;

  /// 0.46.3 (P12t): planned for the encoder card ([PlanSettings.card]): every stream from the card, none by the hub's
  /// encoders or the laptop, K unchanged.
  final bool card;

  /// Phone streams the hub sends with this film (the enabled broadcasts' and the phone-only ones on).
  final int streams;

  /// K in force with it.
  final int k;

  /// The hub's Opus bitrate for its streams (ADR-0025's table, or the forced quality).
  final int kbps;

  /// The laptop encodes the streams after K.
  final bool laptop;

  final int? hubEncodeMax;
  final int? qualityKbps;
  final String? uiLang;
  final int oldHubEncodeMax, oldQualityKbps;
  final String oldUiLang;

  /// The film's phone-only versions not sent: without the laptop encoder Inclusia sends at most
  /// [hubEncodeMost] phone streams.
  final List<String> notSent;

  int get hubEncoded => card ? 0 : (streams < k ? streams : k);
  int get laptopEncoded => laptop && !card ? streams - hubEncoded : 0;

  /// A plan key changes.
  bool get changes => hubEncodeMax != null || qualityKbps != null || uiLang != null || originalLang != null || lineOut != null;

  /// A key of Applies `encode` changes (the hub asks on air).
  bool get encode => hubEncodeMax != null || qualityKbps != null;

  /// 0.53.0 (P20): a key of Applies `audio` changes: the hall row's `[line_out]` (the hub asks on air; only the hall's
  /// speakers hear it, a 10 ms dip down and up).
  bool get audio => lineOut != null;

  Map<String, Object?> toJson() => {
        'streams': streams,
        'k': k,
        'kbps': kbps,
        'hub_encoded': hubEncoded,
        'laptop_encoded': laptopEncoded,
        if (hubEncodeMax != null) 'hub_encode_max': {'from': oldHubEncodeMax, 'to': hubEncodeMax},
        if (qualityKbps != null) 'quality': {'from': qualityText(oldQualityKbps), 'to': qualityText(qualityKbps!)},
        if (uiLang != null) 'ui_lang': {'from': oldUiLang, 'to': uiLang},
        if (originalLang != null) 'original_lang': {'from': oldOriginalLang, 'to': originalLang},
        if (lineOut != null) 'line_out': {'from': (oldLineOut ?? LineOut()).toJson(), 'to': lineOut!.toJson()},
        if (notSent.isNotEmpty) 'not_sent': notSent,
        if (encoder) 'encoder': true,
        if (card) 'card': true,
      };

  /// "Film audio plan: 9 phone streams, 8 by Inclusia at 64 kbit/s, 1 by the laptop; touchscreen in ell"
  String get en {
    final b = StringBuffer(streams == 0
        ? 'Film audio plan: no phone streams'
        : card
            ? 'Film audio plan: $streams phone stream${streams == 1 ? '' : 's'}, all by the encoder card at $kbps kbit/s'
        : encoder
            ? 'Film audio plan: $streams phone stream${streams == 1 ? '' : 's'}, encoded by the encoder card'
            : 'Film audio plan: $streams phone stream${streams == 1 ? '' : 's'}, $hubEncoded by Inclusia at $kbps kbit/s');
    if (laptopEncoded > 0) b.write(', $laptopEncoded by the laptop');
    if (hubEncodeMax != null) b.write(' (Inclusia encodes up to ${hubEncodeMax == 0 ? 'its default' : hubEncodeMax})');
    if (qualityKbps != null) b.write('; quality ${qualityText(qualityKbps!)}');
    if (uiLang != null) b.write('; touchscreen language ${uiLang!.isEmpty ? 'the built-in one' : uiLang}');
    if (notSent.isNotEmpty) {
      b.write('; not sent (without the laptop encoder Inclusia sends at most $hubEncodeMost phone streams): ${notSent.join(', ')}');
    }
    // 0.53.0 (P20): the hall row, as the hub's status line says it
    if (lineOut != null) b.write('. ${lineOutText(lineOut!)}');
    return '$b';
  }
}


/// One output of a film's plan as the film names it (ADR-0019: up to eight versions, any version to
/// any channel): its version ([slot]), channel, name, program info, language and whether it is an
/// Auracast broadcast ([auracast]) or a phone-only stream ([phone]). Nothing here counts to four or
/// eight: a plan of more outputs (ADR-0020) names them the same way.
class FilmBroadcastName {
  const FilmBroadcastName({
    required this.slot,
    required this.usbChannel,
    required this.name,
    required this.programInfo,
    required this.lang,
    this.own = true,
    this.auracast = true,
    this.phone,
    this.rest,
    this.silent = false,
    this.roleCode,
    this.infoFrom,
    this.stereo = false,
    this.role,
    this.usbChannelR,
  });

  /// 0.53.0 (P20): the second USB channel (0-based) the record routes to this version: the right one of a stereo pair, or
  /// the other half of a pair mixed to mono on its place; null = one channel. The hall row plays it as the pair it is.
  final int? usbChannelR;

  /// 0.51.0 (P17, ADR-0036): the version goes out in stereo: the pair [usbChannel] (left) + [usbChannel] + 1.
  final bool stereo;

  /// 0.51.0 (P17): the version's role as media names it (original, dub, ad, hoh, kids, ...); null = not said.
  final String? role;

  /// The role as the profile writes it ([roleNames]; narration is AD, clear dialogue HOH, anything else unknown).
  /// 0.55.0 (rules 1.15, our interim mapping of 2026-11-13): the easy version with audio description (easy_ad)
  /// is written as easy: the profile's closed role set has no easy_ad until a contract adds one after the show.
  String get profileRole => switch (role) {
        'narration' => 'ad',
        'easy_ad' => 'easy',
        'clear' => 'hoh',
        'tts' => 'spoken',
        final r? when roleNames.contains(r) => r,
        _ => roleUnknown,
      };

  /// 0.46.2 (P12s): the version's role code (AD, HI, KIDS ...; '' = original or dub) and where its program info came from
  /// (the rules' `program_info_from`): what [programInfoOnAir] shortens it by. Null: the record does not say.
  final String? roleCode, infoFrom;

  /// The Program_Info this version sends: on an Auracast broadcast fitted to the S31's 40 bytes ([fitProgramInfo]),
  /// on a phone-only stream as the record has it (63 bytes).
  String get programInfoOnAir =>
      auracast ? fitProgramInfo(programInfo, roleCode: roleCode, from: infoFrom) : programInfo;

  /// 0.41.0 (P12h): this broadcast carries nothing in this film (a film that plays one track puts it on the first
  /// broadcast only, [oneTrackGraph]): it keeps the hub's name and language, its program info says "Not in this
  /// film" ([notInThisFilm]); its phone stream sleeps at the hub (ADR-0028).
  final bool silent;

  /// Rules 1.4 (ADR-0022): the name after the venue (EN, PT-BR, EL AD, EN 2): the hub gets the show's
  /// venue in front of it ([nameWithVenue]); null = a name kept as it is (typed, or before 1.4).
  final String? rest;

  /// The output's id in the film's record: INT, EL, AD, KIDS, CLEAR, V5 ...
  final String slot;

  /// An Auracast broadcast (named on the hub's `[broadcast.N]`); false = a phone-only stream (the
  /// profile's `[phone.N]`, P11q).
  final bool auracast;

  /// A phone-only version: the N of `[phone.N]` its plan names (null: the one on its USB channel).
  final int? phone;

  /// The USB channel (0-based) the version comes on: the first of a stereo pair.
  final int usbChannel;

  /// The Broadcast Name (4..32 bytes once checked).
  final String name;

  /// Program_Info (at most 63 bytes).
  final String programInfo;

  /// ISO 639-3 (3 lowercase letters; 0.46.0: a container's `gre` or `pt-BR` as ell, por), or '' when the film
  /// does not say (the hub's stays).
  final String lang;

  /// False: this film has no version of its own for the slot and the broadcast carries the original
  /// (prepare_film -FillMissing): it keeps the slot's own name and its program info says so.
  final bool own;

  /// 0.52.1 (P19, our card of 2026-11-03 "Switch empty channels off"): an Auracast place this film has no real
  /// version for (`filled from INT` or missing, a stereo pair's empty place, a film that plays one track): switched off
  /// between films outside show mode ([nameTargets]), so headsets list only the film's real versions.
  bool get emptyPlace => auracast && !own;

  Map<String, Object?> toJson() => {
        'slot': slot,
        'usb_channel': usbChannel,
        'name': name,
        'program_info': programInfo,
        'lang': lang,
        if (!own) 'own': false,
        if (!auracast) 'auracast': false,
        if (phone != null) 'phone': phone,
        if (rest != null) 'rest': rest,
        if (silent) 'silent': true,
        if (stereo) 'stereo': true,
        if (role != null) 'role': role,
      };
}

/// "{venue} {rest}" within 32 bytes: the venue is cut (at a word when it can), never the code or the
/// role (tracks.py `_name`); [venue] in Latin letters already (the caller's [latinText]).
String nameWithVenue(String venue, String rest) {
  final room = bcastNameMaxBytes - utf8Bytes(rest) - 1;
  final head = room > 0 ? (venue.length > room ? cutWords(venue, room, ' ') : venue) : '';
  return head.isNotEmpty ? '$head $rest' : utf8Cut(rest, bcastNameMaxBytes);
}

/// What a film brings: its names ([ready]), or why it brings none ([why]: the names stay). P11s: a
/// film that cannot bring them now still says what it would bring ([planned]: the Inclusia panel).
class FilmNames {
  const FilmNames.ready(this.title, this.slots, {this.hallPair = false, this.monoOriginal})
      : why = null,
        planned = slots,
        conflict = false;
  const FilmNames.none(this.title, Msg this.why, {this.planned = const [], this.conflict = false})
      : slots = const [],
        hallPair = false,
        monoOriginal = null;

  /// 0.54.0 (P24): the film plays the hall's own pair: its Original in stereo on USB 1+2 (a layout with the hall's pair,
  /// [isHallLayout]); the hall row writes that pair ([hallLineOutFor]).
  final bool hallPair;

  /// 0.54.0 (P24): its Original's track is mono (both sides of the hall's pair play it); null = not known.
  final bool? monoOriginal;

  /// The film's title for the words.
  final String title;
  final List<FilmBroadcastName> slots;
  final Msg? why;

  /// The names the record holds (confirmed or not); empty when it holds none.
  final List<FilmBroadcastName> planned;

  /// The record's versions are in conflict (the recogniser's).
  final bool conflict;

  bool get ready => why == null;
}

/// The record's statuses that need no operator (the recogniser's sure answers, prepare_film's
/// decisions, the operator's own choice).
const _sureStatus = {'ok', 'fallback', 'operator'};

/// What [item] brings to the hub: the names of its confirmed (or wholly sure) audio versions from
/// its `film_tracks` (a master, or P11p an unprepared film played with the live mapping), or why it
/// brings none. [fileSize]: the film's size now (null = not known):
/// another size than when the versions were read means the film was replaced. A slot without a
/// version of its own (prepare_film -FillMissing: `filled from INT`) keeps its slot's name (`Cinema
/// AD`), with "(no own version)" in its program info (prepare_film's own words): the hub's routes
/// are never touched. 0.52.1 (P19, our card of 2026-11-03): such a place is switched off between films
/// outside show mode ([FilmBroadcastName.emptyPlace], [nameTargets]); in show mode it goes on carrying what the master
/// puts there, under those words.
///
/// 0.41.0 (P12h): [show] (its card and USB layout): the film's live mapping counts only when the engine will
/// play it ([liveAudioOf], the same rule); otherwise the film plays one track and is named so ([oneTrackNames]):
/// the plan Inclusia gets describes what mpv plays.
FilmNames filmNamesOf(ShowItem item, {int? fileSize, Show? show, bool idents = true}) {
  final title = item.displayTitle;
  Msg none(String code, String en) => Msg('names.why.$code', en, {'title': title});
  if (item.isIntermission) return FilmNames.none(title, none('not_film', 'an intermission'));
  final rec = FilmTracksRecord.played(item, idents: idents);
  if (rec == null) {
    return FilmNames.none(title, none('not_read', 'its sound versions were not read (Sound and languages), so it is not a known prepared master'));
  }
  // P11p: an unprepared film that plays its own tracks on the broadcasts (the live mapping) names
  // them as a master does. 0.38.0 (P12e, our Project Hail Mary): a film that plays one track on every
  // broadcast names them after that track too ([oneTrackNames]: "Cinema EN", then "Cinema EN 2", ...).
  final playsLive = show == null
      ? rec.playsLive
      : liveAudioOf(item, cardChannels: show.audio.channels, fileSize: fileSize, layout: usbLayoutOf(show)).live != null;
  if (!rec.isMaster && !playsLive) {
    final one = oneTrackNames(rec, item.aid);
    if (one.names.isEmpty) {
      return FilmNames.none(
          title,
          none('not_master',
              'it plays one audio track on the first broadcast, and Sound and languages named none of its versions'));
    }
    if (rec.size != null && fileSize != null && rec.size != fileSize) {
      return FilmNames.none(title, none('changed', 'the film changed since its versions were read'), planned: one.names);
    }
    if (!rec.confirmed && !_sureStatus.contains(one.status)) {
      return FilmNames.none(title, none('unconfirmed', 'its sound versions are not confirmed (Sound and languages)'), planned: one.names);
    }
    // 0.54.0 (P24): in a layout with the hall's pair the one track plays there too ([oneTrackGraph])
    return FilmNames.ready(title, one.names, hallPair: show != null && isHallLayout(usbLayoutOf(show)));
  }
  final planned = _recordNames(rec);
  final conflict = rec.conflicts.isNotEmpty || rec.broadcasts.any((b) => b['status'] == 'conflict');
  if (rec.size != null && fileSize != null && rec.size != fileSize) {
    return FilmNames.none(title, none('changed', 'the film changed since its versions were read'), planned: planned, conflict: conflict);
  }
  final sure = rec.conflicts.isEmpty && rec.broadcasts.isNotEmpty && rec.broadcasts.every((b) => _sureStatus.contains(b['status']));
  // P11u: the live mapping of the film's sure versions (the player's own) names them as confirmed
  if (!rec.confirmed && !sure && !rec.liveAuto) {
    return FilmNames.none(title, none('unconfirmed', 'its sound versions are not confirmed (Sound and languages)'),
        planned: planned, conflict: conflict);
  }
  if (planned.isEmpty) return FilmNames.none(title, none('no_names', 'its record names no broadcast'));
  // 0.54.0 (P24): the live mapping of a layout with the hall's pair plays the Original in stereo on USB 1+2
  final hallPair = !rec.isMaster && isHallLayout(rec.live?.usbLayout);
  final orig = rec.broadcasts.where((b) => b['slot'] == 'INT' && b['silent'] != true).firstOrNull;
  final tc = orig?['track_channels'];
  return FilmNames.ready(title, planned, hallPair: hallPair, monoOriginal: hallPair && tc is num ? tc == 1 : null);
}

/// 0.38.0 (P12e): the names of a film that plays one track ([aid], mpv's audio id: stream aid - 1): the first
/// broadcast takes that track's own name and program info as Sound and subtitles named it (its recognised language
/// and role: "Cinema EN", "English · original version"). 0.41.0 (P12h): the track plays on the first broadcast's
/// channels only ([oneTrackGraph]), so every other broadcast is [FilmBroadcastName.silent] ("Not in this film",
/// its name kept) instead of the same name numbered (0.38.0's "Cinema EN 2": its USB channels carried another
/// part of the track, or nothing). Only names change (allowed between films, U16); the routes stay as the profile has
/// them, and 0.52.1 (P19) switches the silent broadcasts off outside show mode. [status]: the played track's status (sure, operator ...).
({List<FilmBroadcastName> names, String? status}) oneTrackNames(FilmTracksRecord rec, int aid) {
  final all = [for (final s in _recordNames(rec)) if (s.auracast) s];
  if (all.isEmpty) return (names: const [], status: null);
  final stream = aid - 1;
  bool own(Map<String, Object?> b) => b['how'] != 'filled from INT' && b['status'] != 'missing';
  final src = rec.broadcasts.where((b) => b['stream'] == stream && own(b)).firstOrNull ??
      rec.broadcasts.where((b) => b['slot'] == 'INT' && own(b)).firstOrNull;
  if (src == null) return (names: const [], status: null);
  final named = all.where((s) => s.slot == src['slot']).firstOrNull ?? all.first;
  final out = <FilmBroadcastName>[];
  for (final (i, s) in all.indexed) {
    out.add(FilmBroadcastName(
      slot: s.slot,
      usbChannel: s.usbChannel,
      name: i == 0 ? named.name : '',
      programInfo: i == 0 ? named.programInfo : '',
      lang: i == 0 ? named.lang : '',
      own: i == 0,
      rest: i == 0 ? named.rest : null,
      silent: i != 0,
      roleCode: i == 0 ? named.roleCode : null,
      infoFrom: i == 0 ? named.infoFrom : null,
      usbChannelR: s.usbChannelR,
    ));
  }
  return (names: out, status: '${src['status'] ?? ''}');
}

/// The names of [rec]'s broadcasts (confirmed or not).
List<FilmBroadcastName> _recordNames(FilmTracksRecord rec) {
  final intB = rec.broadcasts.where((b) => b['slot'] == 'INT').firstOrNull;
  final slots = <FilmBroadcastName>[];
  for (final b in rec.broadcasts) {
    final usb = [for (final x in (b['usb'] is List ? b['usb'] as List : const [])) if (x is num) x.toInt()];
    final slot = '${b['slot'] ?? ''}';
    if (usb.isEmpty || slot.isEmpty) continue;
    if (b['silent'] == true) {
      // 0.51.0 (P17): an Auracast place a stereo pair leaves empty: that broadcast carries nothing in this film
      slots.add(FilmBroadcastName(slot: slot, usbChannel: usb.first - 1, name: '', programInfo: '', lang: '', own: false, silent: true));
      continue;
    }
    final own = b['how'] != 'filled from INT' && b['status'] != 'missing';
    var name = b['name'] is String ? (b['name'] as String).trim() : '';
    var info = b['program_info'] is String ? (b['program_info'] as String).trim() : '';
    var lang = b['language'] is String ? b['language'] as String : '';
    if (!own) {
      // prepare_film names it so (the proposal puts it in the hall's language); an older record or
      // one without names gets the same words
      final intInfo = intB?['program_info'] is String ? (intB!['program_info'] as String).trim() : '';
      if (info.isEmpty || info == intInfo) info = '${intInfo.isEmpty ? 'Original version' : intInfo} (no own version)';
      if (lang.isEmpty && intB?['language'] is String) lang = intB!['language'] as String;
    }
    if (name.isEmpty) name = 'Cinema ${slotNameWord(slot)}';
    // 0.46.0 (P12q): ISO 639-3, Auracast's Language LTV: a container's ISO 639-2/B or BCP 47 tag as the hub stores
    // it (MKV "gre" -> ell, "pt-BR" -> por; docs/show-profile.md "Language codes"); anything else: the hub's stays
    lang = profileLang(lang);
    // 0.53.2 (our all-channel test of 2026-11-05): music and effects have no language, so an M&E version is
    // zxx (ISO 639-3 "no linguistic content"; the profile needs 3 letters on an enabled version), never the language
    // the place had before (it read ell)
    if (lang.isEmpty && own && b['role'] == 'me') lang = langNoSpeech;
    final naming = b['naming'];
    // 0.53.2 (the same test): a voice stem mixed over another version (`stem_over`: the AD narration over the
    // Original) plays that mix, not what its track's title says ("AD narration only (clean, no film)"): unless the
    // operator typed other words, its program info is the version's own words (audio description in its language)
    var stemWords = false;
    if (own &&
        b['stem_over'] is String &&
        naming is Map &&
        naming['program_info_from'] == 'title' &&
        info == '${b['track_title'] ?? ''}'.trim()) {
      final words = naming['festival_program_info'] is String ? (naming['festival_program_info'] as String).trim() : '';
      info = words.isNotEmpty ? words : 'Audio description';
      stemWords = true;
    }
    // 1.4: the rules' name keeps its code to take the show's venue (a typed name has no `name_rest`)
    final rest =naming is Map && naming['name_rest'] is String && name.endsWith(naming['name_rest'] as String)
        ? naming['name_rest'] as String
        : null;
    slots.add(FilmBroadcastName(
        slot: slot,
        usbChannel: usb.first - 1,
        name: name,
        programInfo: utf8Prefix(info, programInfoMaxBytes),
        lang: lang,
        own: own,
        auracast: b['auracast'] != false,
        phone: b['auracast'] == false && b['phone'] is num ? (b['phone']! as num).toInt() : null,
        rest: rest,
        roleCode: naming is Map && naming['role_code'] is String ? naming['role_code'] as String : null,
        infoFrom: !own ? 'filled' : stemWords ? 'festival' : (naming is Map && naming['program_info_from'] is String ? naming['program_info_from'] as String : null),
        stereo: b['stereo'] == true && usb.length == 2 && usb[1] == usb[0] + 1 && usb[0].isOdd,
        role: b['role'] is String ? b['role'] as String : null,
        usbChannelR: usb.length >= 2 && usb[1] != usb[0] ? usb[1] - 1 : null));
  }
  return slots;
}

/// The hall's own word in front of its names: the first words the enabled broadcasts of [live] share
/// ("Aegean " in "Aegean INT", "Aegean EL", ...), or null. The profile's default names are the venue
/// and INT/EL/AD/KIDS (show_profile_default); the rules' names say `Cinema`: a hall named otherwise keeps
/// its word.
String? hallPrefix(ShowProfile live) {
  final names = [for (final b in live.broadcasts) if (b.enabled) b.name];
  if (names.length < 2) return null;
  String? head(String n) {
    final i = n.lastIndexOf(' ');
    return i <= 0 ? null : n.substring(0, i + 1);
  }

  final p = head(names.first);
  if (p == null || names.any((n) => head(n) != p)) return null;
  return p;
}

/// [name] with the rules' `Cinema ` replaced by the hall's [prefix] (cut so the name stays within 32
/// bytes, as show_profile_default does with a long venue).
String withHallPrefix(String name, String? prefix) {
  if (prefix == null || prefix == 'Cinema ' || !name.startsWith('Cinema ')) return name;
  final rest = name.substring('Cinema '.length);
  final room = bcastNameMaxBytes - utf8Bytes(rest) - 1;
  if (room < 1) return name;
  final head = utf8Prefix(prefix.trimRight(), room);
  return head.isEmpty ? name : '$head $rest';
}

/// The name [s] gets on the hub: a 1.4 name with the show's [venue] (Latin letters) in front of its
/// code, else the hall's own word ([hallPrefix]) in place of the rules' `Cinema`.
///
/// 0.54.2 (2026-11-13: "no 'EcoFrames'", `<LANG> - <ROLE>`): a name the rules made without a venue (the
/// name is its own rest: EL - ORIG, EN - DUB 2) goes as it is, with no venue and no hall word, when the hub takes it
/// (4 bytes or more, no space at either end); else as before.
String hubNameOf(FilmBroadcastName s, {String? venue, String? prefix}) {
  final rest = s.rest;
  if (rest != null && rest.isNotEmpty && s.name == rest && rest == rest.trim() && utf8Bytes(rest) >= bcastNameMinBytes) return rest;
  if (rest != null && rest.isNotEmpty) return nameWithVenue(venue ?? prefix?.trim() ?? 'Cinema', rest);
  return withHallPrefix(s.name, venue != null ? '$venue ' : prefix);
}

/// One broadcast (or, P11q, one phone-only stream) whose texts change.
class NameChange {
  const NameChange({
    required this.broadcast,
    required this.slot,
    required this.oldName,
    required this.oldProgramInfo,
    required this.oldLang,
    required this.name,
    required this.programInfo,
    required this.lang,
    this.phone = false,
    this.enable,
    this.stereo,
    this.role,
  });

  /// 0.51.0 (P17, ADR-0036): the version becomes stereo (true: `mix_with` = its channel + 1 and `stereo = 1`) or mono
  /// again (false: both removed); null = unchanged.
  final bool? stereo;

  /// 0.51.0 (P17): its `role` ([roleNames]; `unknown` removes the key); null = unchanged.
  final String? role;

  /// The N of `[broadcast.N]`, or of `[phone.N]` when [phone].
  final int broadcast;

  /// A phone-only stream (ADR-0019): Applies `phone` (re-announced; nothing restarts).
  final bool phone;

  /// A phone-only stream switched on (true) or off (false); null = it stays as it is. 0.52.1 (P19): a broadcast too,
  /// outside show mode: off for a film's empty place ([FilmBroadcastName.emptyPlace]), on again for a real version.
  final bool? enable;
  final String slot;
  final String oldName, oldProgramInfo, oldLang;
  final String name, programInfo, lang;

  Map<String, Object?> toJson() => {
        if (phone) 'phone': broadcast else 'broadcast': broadcast,
        'slot': slot,
        if (enable != null) 'enable': enable,
        'from': {'name': oldName, 'program_info': oldProgramInfo, 'lang': oldLang},
        'to': {'name': name, 'program_info': programInfo, 'lang': lang},
        if (stereo != null) 'stereo': stereo,
        if (role != null) 'role': role,
      };

  /// "Cinema KIDS -> Cinema CLEAR (Clear dialogue)" for the operator line; a phone-only stream says
  /// "(phones only)", and "switched off" when it is.
  String get en {
    if (enable == false) return phone ? '$oldName (phones only) switched off' : '$oldName switched off: not used in this film';
    final what = <String>[
      if (programInfo.isNotEmpty) programInfo,
      if (lang != oldLang && lang.isNotEmpty) lang,
      if (phone) 'phones only',
      if (!phone && enable == true) 'switched on',
      if (stereo == true) 'stereo',
      if (stereo == false) 'mono',
    ];
    final from = enable == true && oldName.isEmpty ? '' : (oldName == name ? '' : '$oldName -> ');
    return '$from$name${what.isEmpty ? '' : ' (${what.join(', ')})'}';
  }
}

/// What [film]'s names change in [live] (the hub's profile): per slot, the first enabled broadcast
/// that plays its USB channel (the profile's route) gets the slot's name, program info and language;
/// [unplaced] = the slots no broadcast (or phone-only stream) plays. Broadcasts whose texts are already
/// the same are left out. The rules' `Cinema` becomes the hall's own word ([hallPrefix]).
///
/// P11q: a phone-only version names the profile's phone-only stream on its USB channel (the one its
/// plan names first), which is switched on; an enabled phone-only stream the film does not use is
/// switched off. With [showMode] (Inclusia's show mode: only names, languages and program info) no
/// stream is switched: a version whose stream is off is unplaced, and an unused one keeps its name with
/// [notInThisFilm] as its program info. [hall]: the language of those words, and of a phone-only stream
/// switched on for a version that does not say its own.
///
/// P11s: [venue] = the show's venue in Latin letters (null: the rules' word, or the hall's own word):
/// a 1.4 name gets it in front of its code ([hubNameOf]).
///
/// P11w (ADR-0025): [showPlan] = the hub takes the film audio plan in show mode
/// (`info.features.show_plan`): the phone-only streams are switched as outside show mode. [plan]: the
/// plan keys wanted ([PlanSettings]); the result's [plan] says what the film's plan sends and which
/// keys change (null without [plan]).
///
/// 0.40.0 (P12g, ADR-0028 point 3): [planOnly] (the show's names do not follow the films): only the plan, the
/// phone-only streams switched on or off for the film's versions (each keeping the profile's own name, language
/// and program info) and the plan keys; no broadcast's texts change.
///
/// 0.52.1 (P19, our card of 2026-11-03): outside show mode a film's empty Auracast places are switched off (their
/// texts as the hub has them) and on again for a film with a real version ([nameTargets]); [planOnly] leaves every
/// broadcast on or off as Inclusia has it (test shows, the test bench: nothing on Auracast restarts); in show
/// mode the hub keeps every broadcast on air (control-api.md "The plan rule in show mode") and [onAir] lists those places
/// for the operator's words. [filmOff]: the broadcasts this player switched off for a film ([filmOffIn] of the hub's
/// profile.ini); only those are switched on again. [profileOff]: the film's real versions whose broadcast is off in
/// Inclusia's profile otherwise (left off).
({List<NameChange> changes, List<String> unplaced, PlanChange? plan, List<String> onAir, List<String> profileOff}) namesChanges(
    ShowProfile live, FilmNames film,
    {bool showMode = false,
    bool showPlan = false,
    String hall = 'ell',
    String? venue,
    PlanSettings? plan,
    bool planOnly = false,
    Set<int> filmOff = const {}}) {
  final lockedStreams = showMode && !showPlan;
  final t = nameTargets(live, film.slots,
      filmOff: filmOff,
      showMode: showMode,
      showPlan: showPlan,
      hall: hall,
      venue: venue,
      phoneLimit: phoneLimitOf(live, plan),
      stereoKeys: plan?.stereoKeys ?? false,
      roleKeys: plan?.roleKeys ?? false,
      keepOnOff: planOnly);
  final changes = [for (final x in t.targets) if (x.change != null) x.change!];
  final phoneTaken = {for (final x in t.targets) if (x.phone) x.index - 1};
  // The enabled phone-only streams this film does not use: off between films, or (show mode without
  // the plan rule) "not in this film" under their names. 0.51.1 (P17b): each loses the stereo keys it has: a pair of an
  // earlier film must not stay on a stream the film does not use.
  for (var j = 0; j < live.phones.length; j++) {
    final ph = live.phones[j];
    if (phoneTaken.contains(j)) continue;
    if (!ph.enabled) {
      if (ph.stereo && !lockedStreams) {
        changes.add(NameChange(
          broadcast: j + 1,
          slot: '',
          oldName: ph.name,
          oldProgramInfo: ph.programInfo,
          oldLang: ph.lang,
          name: ph.name,
          programInfo: ph.programInfo,
          lang: ph.lang,
          phone: true,
          stereo: false,
        ));
      }
      continue;
    }
    final info = lockedStreams ? notInThisFilm(hall) : ph.programInfo;
    if (lockedStreams && info == ph.programInfo) continue;
    changes.add(NameChange(
      broadcast: j + 1,
      slot: '',
      oldName: ph.name,
      oldProgramInfo: ph.programInfo,
      oldLang: ph.lang,
      name: ph.name,
      programInfo: info,
      lang: ph.lang,
      phone: true,
      enable: lockedStreams ? null : false,
      stereo: ph.stereo && !lockedStreams ? false : null,
    ));
  }
  if (planOnly) {
    final kept = [
      for (final c in changes)
        if (c.phone && (c.enable != null || c.stereo != null || c.role != null))
          NameChange(
            broadcast: c.broadcast,
            slot: c.slot,
            oldName: c.oldName,
            oldProgramInfo: c.oldProgramInfo,
            oldLang: c.oldLang,
            // a stream the profile never named takes the film's name (the hub needs one)
            name: c.oldName.isEmpty ? c.name : c.oldName,
            programInfo: c.oldName.isEmpty ? c.programInfo : c.oldProgramInfo,
            lang: c.oldLang.isEmpty ? c.lang : c.oldLang,
            phone: true,
            enable: c.enable,
            stereo: c.stereo,
            role: c.role,
          ),
      // 0.51.0 (P17): a broadcast's stereo and role are the plan's too (its texts stay, and whether it is on)
      for (final c in changes)
        if (!c.phone && (c.stereo != null || c.role != null))
          NameChange(
            broadcast: c.broadcast,
            slot: c.slot,
            oldName: c.oldName,
            oldProgramInfo: c.oldProgramInfo,
            oldLang: c.oldLang,
            name: c.oldName,
            programInfo: c.oldProgramInfo,
            lang: c.oldLang,
            stereo: c.stereo,
            role: c.role,
          ),
    ];
    changes
      ..clear()
      ..addAll(kept);
  }
  // 0.51.0 (P17): the film's original language (its original version's) for `[show] original_lang`
  final orig = film.slots.where((s) => s.role == 'original' && s.lang.isNotEmpty).firstOrNull?.lang;
  final pc = plan == null
      ? null
      : planChangeOf(live, changes, plan,
          showMode: showMode,
          showPlan: showPlan,
          notSent: t.notSent,
          originalLang: plan.roleKeys && orig != null && orig != live.originalLang ? orig : null,
          lineOut: hallLineChange(live, film, plan.hallLine, showMode: showMode, showPlan: showPlan));
  return (
    changes: changes,
    unplaced: t.unplaced,
    plan: pc,
    onAir: [for (final x in t.targets) if (x.keptOnAir) x.slot.slot],
    profileOff: [for (final x in t.targets) if (x.profileOff) x.slot.slot],
  );
}

/// 0.53.0 (P20): the hall row's `[line_out]` for [film] when it differs from [live]'s, else null: not without [s] (a hub
/// without a line out), not in show mode without the plan rule (the hub would refuse it: the names alone), and not when
/// [live] with it would not be valid (a pair the profile's other card has not got: the names go, the line out stays).
LineOut? hallLineChange(ShowProfile live, FilmNames film, HallLineSettings? s, {bool showMode = false, bool showPlan = false}) {
  if (s == null || (showMode && !showPlan)) return null;
  final want = hallLineOutFor(film, s);
  if (want == null || sameLineOut(want, live.lineOut)) return null;
  want
    ..otherUsbChannel = live.lineOut.otherUsbChannel
    ..otherUsbChannelR = live.lineOut.otherUsbChannelR;
  return validateProfile(live.copy()..lineOut = want).isEmpty ? want : null;
}

/// How many phone-only streams a film may switch on: without the laptop encoder the hub sends at most
/// [hubEncodeMost] phone streams in all (the enabled broadcasts' first); null = no limit.
///
/// 0.46.3 (P12t): with the encoder card carrying the streams ([PlanSettings.card]) at most [cardStreamsMost] in all,
/// whatever the laptop encoder's switch says.
int? phoneLimitOf(ShowProfile live, PlanSettings? plan) {
  if (plan == null || !live.multicast.enabled) return null;
  final most = plan.card ? cardStreamsMost : hubEncodeMost;
  if (plan.laptopEncoder && !plan.card) return null;
  final b = live.broadcasts.where((b) => b.enabled).length;
  return b >= most ? 0 : most - b;
}

/// The film audio plan of [live] with [changes] applied (ADR-0025): the phone streams it sends, K and
/// the hub's bitrate, and the plan keys [plan] changes. K: with the laptop encoder the show's K (else
/// the profile's stays); without it at least as many as the streams sent (at most [hubEncodeMost]), so
/// no stream waits for laptop frames that never come. The keys only where the hub's profile has them
/// ([PlanSettings.keys], [PlanSettings.uiLangKey]); K and quality not in show mode without the plan rule.
///
/// 0.46.3 (P12t): with the encoder card ([PlanSettings.card]) K is never written (the hub does not use it while the card
/// carries the streams, and it applies again as it is when the card is lost); the quality as before; the bitrate the
/// card's ([PlanSettings.cardKbps], else [cardAutoKbps]) or the forced one.
PlanChange planChangeOf(ShowProfile live, List<NameChange> changes, PlanSettings plan,
    {bool showMode = false, bool showPlan = false, List<String> notSent = const [], String? originalLang, LineOut? lineOut}) {
  final on = [for (final ph in live.phones) ph.enabled];
  final bOn = [for (final b in live.broadcasts) b.enabled];
  for (final c in changes) {
    if (c.enable != null) (c.phone ? on : bOn)[c.broadcast - 1] = c.enable!;
  }
  final mc = live.multicast.enabled;
  final streams = !mc ? 0 : bOn.where((x) => x).length + on.where((x) => x).length;
  final mayEncode = plan.keys && mc && (!showMode || showPlan);
  int? newK;
  int? newQ;
  if (mayEncode) {
    var want = plan.hubEncodeMax ?? live.hubEncodeMax;
    if (plan.card) {
      want = live.hubEncodeMax;
    } else if (!plan.laptopEncoder) {
      final now = want != 0 ? want : (plan.kInForce ?? hubEncodeBuildDefault);
      final need = streams < hubEncodeMost ? streams : hubEncodeMost;
      if (now < need) want = need;
    }
    if (want != live.hubEncodeMax) newK = want;
    if (plan.qualityKbps != live.qualityKbps) newQ = plan.qualityKbps;
  }
  final k0 = newK ?? live.hubEncodeMax;
  final k = k0 != 0 ? k0 : (plan.kInForce ?? hubEncodeBuildDefault);
  final q = newQ ?? live.qualityKbps;
  final hubEncoded = streams < k ? streams : k;
  final ui = plan.uiLang;
  final newUi = plan.uiLangKey && ui != null && ui != live.uiLang ? ui : null;
  return PlanChange(
    streams: streams,
    k: k,
    kbps: q != 0 ? q : (plan.card ? (plan.cardKbps > 0 ? plan.cardKbps : cardAutoKbps) : autoKbps(hubEncoded)),
    laptop: plan.laptopEncoder && !plan.card,
    encoder: plan.encoderCard || plan.card,
    card: plan.card,
    hubEncodeMax: newK,
    qualityKbps: newQ,
    uiLang: newUi,
    originalLang: originalLang,
    oldOriginalLang: live.originalLang,
    oldHubEncodeMax: live.hubEncodeMax,
    oldQualityKbps: live.qualityKbps,
    oldUiLang: live.uiLang,
    notSent: notSent,
    lineOut: lineOut,
    oldLineOut: live.lineOut,
  );
}

/// Where each of [slots] goes on [live] (its broadcast or phone-only stream, 1-based [NameTarget.index])
/// and what it would change there ([NameTarget.change] null: the hub has it already); [unplaced] = the
/// slots no broadcast (or phone-only stream) plays. [namesChanges] without the streams it switches off.
///
/// P11w: [showPlan] (the hub's plan rule in show mode) lets show mode switch phone-only streams on;
/// [phoneLimit] (without the laptop encoder, [phoneLimitOf]): the most phone-only versions placed, the
/// rest are unplaced and listed in [notSent].
({List<NameTarget> targets, List<String> unplaced, List<String> notSent}) nameTargets(ShowProfile live, List<FilmBroadcastName> slots,
    {bool showMode = false,
    bool showPlan = false,
    String hall = 'ell',
    String? venue,
    int? phoneLimit,
    bool stereoKeys = false,
    bool roleKeys = false,
    Set<int> filmOff = const {},
    bool keepOnOff = false}) {
  // 0.51.0 (P17, ADR-0036): what a version's stereo changes on its stream (null: nothing). 0.51.1 (P17b): never half a
  // pair: stereo keys found on a mono version go, whatever the hub's capacity says now, and a stereo version always gets
  // its pair (a hub at capacity 0 plays the mix); a hub whose status has no keys shows a stereo pair as its mix alone.
  // Show mode without the plan rule takes names only.
  final lockedStreams = showMode && !showPlan;
  bool? stereoChange(bool cur, bool mix, int mixWith, int ch, bool want) {
    if (lockedStreams) return null;
    if (want) return stereoPairOk(ch, mix, mixWith) && (cur || !stereoKeys) ? null : true;
    return cur ? false : null;
  }
  String? roleChange(String cur, FilmBroadcastName s) => roleKeys && s.profileRole != cur ? s.profileRole : null;
  final prefix = hallPrefix(live);
  final targets = <NameTarget>[];
  final unplaced = <String>[];
  final notSent = <String>[];
  final taken = <int>{};
  // 0.52.1 (P19, our card of 2026-11-03 "Switch empty channels off"): outside show mode a film's empty Auracast
  // place is switched off (its name, language and program info as the hub has them; [setProfileTexts] marks it with
  // [filmOffMark]) and a broadcast this player switched off so ([filmOff], read from the marks) is switched on again for
  // a real version. A broadcast that is off in Inclusia's profile otherwise stays off: the hall may have switched it off
  // on purpose ([NameTarget.profileOff]). Show mode keeps every broadcast on air (ADR-0025 point 4, control-api.md "The
  // plan rule in show mode"): today's words, and [NameTarget.keptOnAir]. [keepOnOff] (the show's names do not follow the
  // films: the plan alone, as test shows have it) leaves every broadcast on or off as Inclusia has it, as before 0.52.1.
  final switching = !showMode && !keepOnOff;
  var bOn = 0; // the broadcasts switched on, less those switched off: the phone-only streams' room
  int find(int ch, {required bool off}) {
    for (var i = 0; i < live.broadcasts.length; i++) {
      final b = live.broadcasts[i];
      if (b.enabled != off && b.usbChannel == ch && !taken.contains(i)) return i;
    }
    return -1;
  }

  for (final s in slots) {
    if (!s.auracast) continue; // the phone-only versions below
    var at = find(s.usbChannel, off: false);
    if (at < 0) {
      final o = find(s.usbChannel, off: true);
      if (o >= 0 && !s.emptyPlace && !(filmOff.contains(o + 1) && switching)) {
        // off in Inclusia's profile (or, in show mode, until the next film between films outside it): left off, and said
        final b = live.broadcasts[o];
        taken.add(o);
        targets.add(NameTarget(s, o + 1, phone: false, oldName: b.name, name: b.name, programInfo: b.programInfo, off: true, profileOff: !filmOff.contains(o + 1)));
        if (filmOff.contains(o + 1)) unplaced.add(s.slot);
        continue;
      }
      if (switching) at = o;
    }
    if (at < 0) {
      // (an empty place with no broadcast of its own has nothing to say)
      if (!s.emptyPlace) unplaced.add(s.slot);
      continue;
    }
    taken.add(at);
    final b = live.broadcasts[at];
    if (s.emptyPlace && switching) {
      if (b.enabled) bOn--;
      targets.add(NameTarget(s, at + 1, phone: false, oldName: b.name, name: b.name, programInfo: b.programInfo, off: true, change: !b.enabled ? null : NameChange(
        broadcast: at + 1,
        slot: s.slot,
        oldName: b.name,
        oldProgramInfo: b.programInfo,
        oldLang: b.lang,
        name: b.name,
        programInfo: b.programInfo,
        lang: b.lang,
        enable: false,
      )));
      continue;
    }
    final keptOnAir = s.emptyPlace && showMode;
    if (s.silent) {
      // 0.41.0 (P12h): nothing on this broadcast in this film: its name and language stay, the program info says so
      final info = fitProgramInfo(notInThisFilm(hall, auracast: true));
      final st = stereoChange(b.stereo, b.mix, b.mixWith, b.usbChannel, false);
      targets.add(NameTarget(s, at + 1, phone: false, oldName: b.name, name: b.name, programInfo: info, keptOnAir: keptOnAir, change: b.programInfo == info && st == null ? null : NameChange(
        broadcast: at + 1,
        slot: s.slot,
        oldName: b.name,
        oldProgramInfo: b.programInfo,
        oldLang: b.lang,
        name: b.name,
        programInfo: info,
        lang: b.lang,
        stereo: st,
      )));
      continue;
    }
    // 0.46.2 (P12s): the texts as the S31 sends them: the name within 32 bytes, the program info within 40
    final name = fitBroadcastName(hubNameOf(s, venue: venue, prefix: prefix));
    final info = s.programInfoOnAir;
    // the hub needs a language on every broadcast: a film that does not say keeps the hub's
    final lang = s.lang.isEmpty ? b.lang : s.lang;
    final st = stereoChange(b.stereo, b.mix, b.mixWith, b.usbChannel, s.stereo);
    final ro = roleChange(b.role, s);
    final enable = b.enabled ? null : true;
    if (enable != null) bOn++;
    final same = enable == null && b.name == name && b.programInfo == info && b.lang == lang && st == null && ro == null;
    targets.add(NameTarget(s, at + 1, phone: false, oldName: b.name, name: name, programInfo: info, keptOnAir: keptOnAir, change: same ? null : NameChange(
      broadcast: at + 1,
      slot: s.slot,
      oldName: b.name,
      oldProgramInfo: b.programInfo,
      oldLang: b.lang,
      name: name,
      programInfo: info,
      lang: lang,
      enable: enable,
      stereo: st,
      role: ro,
    )));
  }
  final phoneMost = phoneLimit == null ? null : (phoneLimit - bOn < 0 ? 0 : phoneLimit - bOn);
  // P11q: the phone-only versions, on the phone-only streams of their USB channels.
  final phoneTaken = <int>{};
  bool readByBroadcast(int ch) => live.broadcasts.any((b) => b.enabled && (b.usbChannel == ch || (b.mix && b.mixWith == ch)));
  for (final s in slots) {
    if (s.auracast) continue;
    final free = [
      for (var j = 0; j < live.phones.length; j++)
        // (0.51.0: a stream that is already this version's stereo pair is its own)
        if (!phoneTaken.contains(j) &&
            (!live.phones[j].mix || live.phones[j].stereo || (s.stereo && !stereoKeys && stereoPairOk(live.phones[j].usbChannel, live.phones[j].mix, live.phones[j].mixWith))) &&
            live.phones[j].usbChannel == s.usbChannel)
          j,
    ];
    var at = -1;
    if (free.isNotEmpty && !readByBroadcast(s.usbChannel) && s.usbChannel < live.inputChannels) {
      final named = s.phone == null ? -1 : s.phone! - 1;
      at = free.contains(named) ? named : (free.where((j) => live.phones[j].enabled).firstOrNull ?? free.first);
    }
    if (at < 0 || (showMode && !showPlan && !live.phones[at].enabled)) {
      unplaced.add(s.slot);
      continue;
    }
    if (phoneMost != null && phoneTaken.length >= phoneMost) {
      unplaced.add(s.slot);
      notSent.add(s.slot);
      continue;
    }
    phoneTaken.add(at);
    final ph = live.phones[at];
    final name = fitBroadcastName(hubNameOf(s, venue: venue, prefix: prefix));
    final lang = s.lang.isNotEmpty ? s.lang : (ph.lang.isNotEmpty ? ph.lang : hall);
    final enable = ph.enabled ? null : true;
    final st = stereoChange(ph.stereo, ph.mix, ph.mixWith, ph.usbChannel, s.stereo);
    final ro = roleChange(ph.role, s);
    final same = enable == null && ph.name == name && ph.programInfo == s.programInfo && ph.lang == lang && st == null && ro == null;
    targets.add(NameTarget(s, at + 1, phone: true, oldName: ph.name, name: name, programInfo: s.programInfo, change: same ? null : NameChange(
      broadcast: at + 1,
      slot: s.slot,
      oldName: ph.name,
      oldProgramInfo: ph.programInfo,
      oldLang: ph.lang,
      name: name,
      programInfo: s.programInfo,
      lang: lang,
      phone: true,
      enable: enable,
      stereo: st,
      role: ro,
    )));
  }
  return (targets: targets, unplaced: unplaced, notSent: notSent);
}

/// Where a film's slot goes on the hub ([nameTargets]).
class NameTarget {
  const NameTarget(this.slot, this.index,
      {required this.phone,
      required this.oldName,
      required this.name,
      required this.programInfo,
      this.change,
      this.off = false,
      this.keptOnAir = false,
      this.profileOff = false});

  /// 0.52.1 (P19): off for this film: an empty place switched off (or off already), or a broadcast that stays off.
  final bool off;

  /// 0.52.1 (P19): this film has a real version here, but the broadcast is off in Inclusia's profile and this player did
  /// not switch it off ([filmOffMark]): it stays off (the hall may have switched it off on purpose), and the pre-show
  /// check says so.
  final bool profileOff;

  /// 0.52.1 (P19): an empty place that stays on air: Inclusia keeps every broadcast on air in show mode.
  final bool keptOnAir;

  final FilmBroadcastName slot;

  /// The N of `[broadcast.N]` (or `[phone.N]` with [phone]).
  final int index;
  final bool phone;
  final String oldName;

  /// The name it gets on the hub.
  final String name;

  /// The program info it gets on the hub (0.46.2: an Auracast broadcast's within the S31's 40 bytes).
  final String programInfo;

  /// What changes; null = the hub has it already.
  final NameChange? change;
}

/// [text] (a profile's INI) with `name`, `program_info` and `lang` of the [changes]' broadcasts and
/// phone-only streams set (and `enabled` of a phone-only stream, 0.52.1 also of a broadcast, switched on or off); every other line
/// stays as it is (comments, broadcast codes, the order). A key the section lacks is added after its
/// last line that is not empty; a phone-only stream without a section gets one, where the hub's own
/// file has it (after the broadcasts and the phone-only streams before it). Throws [FormatException]
/// when the result is not the same profile with only those texts (and switches) changed (checked with
/// the hub's own parser, the port).
///
/// P11w: [plan]'s keys too (`[multicast] hub_encode_max` and `quality`, `[show] ui_lang`): a key set to
/// its default (0, auto, '') is removed, as the hub's serializer leaves it out.
///
/// 0.46.0 (P12q): [ontoBoard] (`A` or `B`): every broadcast the file has a section for goes onto that board, broadcast
/// N on slot N - 1 (show_profile_onto_one_board(), the one-S31 kit); a broadcast without a section stays off.
String setProfileTexts(String text, List<NameChange> changes, {PlanChange? plan, String? ontoBoard}) {
  final before = parseProfile(text);
  if (!before.ok) throw FormatException('the profile does not parse: line ${before.line}: ${before.message}');
  final nl = text.contains('\r\n') ? '\r\n' : '\n';
  final lines = text.split(RegExp(r'\r?\n'));
  final header = RegExp(r'^\s*\[([^\]]*)\]\s*$');
  String? sectionAt(int i) => header.firstMatch(lines[i])?[1]?.trim().toLowerCase();
  for (final c in changes) {
    final sec = '${c.phone ? 'phone' : 'broadcast'}.${c.broadcast}';
    final want = {'name': c.name, 'program_info': c.programInfo, 'lang': c.lang, if (c.enable != null) 'enabled': '${c.enable}'};
    int? start, end;
    for (var i = 0; i < lines.length; i++) {
      final h = sectionAt(i);
      if (h == null) continue;
      if (start != null) {
        end = i;
        break;
      }
      if (h == sec) start = i;
    }
    if (start == null && c.phone) {
      // a new [phone.N]: after the last [broadcast.K] or [phone.M] (M < N), before what follows it
      var after = -1;
      for (var i = 0; i < lines.length; i++) {
        final h = sectionAt(i);
        final m = h == null ? null : RegExp(r'^(broadcast|phone)\.([1-9]|1[0-2])$').firstMatch(h);
        if (m != null && (m[1] == 'broadcast' || int.parse(m[2]!) < c.broadcast)) after = i;
      }
      var at = lines.length;
      if (after >= 0) {
        for (var i = after + 1; i < lines.length; i++) {
          if (sectionAt(i) != null) {
            at = i;
            break;
          }
        }
      }
      while (at > 0 && lines[at - 1].trim().isEmpty) {
        at--;
      }
      final route = before.profile.phones[c.broadcast - 1];
      lines.insertAll(at, [
        '',
        '[$sec]',
        'enabled = ${c.enable ?? route.enabled}',
        _iniLine('name', c.name),
        _iniLine('lang', c.lang),
        _iniLine('program_info', c.programInfo),
        'usb_channel = ${route.usbChannel}',
        if (route.mix) 'mix_with = ${route.mixWith}',
      ]);
      continue;
    }
    if (start == null) throw FormatException('no [$sec] section');
    end ??= lines.length;
    final seen = <String>{};
    for (var i = start + 1; i < end; i++) {
      final key = RegExp(r'^\s*([A-Za-z0-9_]+)\s*=').firstMatch(lines[i])?[1]?.toLowerCase();
      if (key != null && want.containsKey(key)) {
        lines[i] = _iniLine(key, want[key]!);
        seen.add(key);
      }
    }
    var at = end;
    while (at > start + 1 && lines[at - 1].trim().isEmpty) {
      at--;
    }
    for (final k in ['enabled', 'name', 'lang', 'program_info']) {
      if (seen.contains(k) || !want.containsKey(k)) continue;
      lines.insert(at++, _iniLine(k, want[k]!));
    }
  }
  if (plan != null) {
    if (plan.hubEncodeMax != null) _setKey(lines, 'multicast', 'hub_encode_max', plan.hubEncodeMax == 0 ? null : '${plan.hubEncodeMax}');
    if (plan.qualityKbps != null) _setKey(lines, 'multicast', 'quality', plan.qualityKbps == 0 ? null : '${plan.qualityKbps}');
    if (plan.uiLang != null) _setKey(lines, 'show', 'ui_lang', plan.uiLang!.isEmpty ? null : plan.uiLang);
    if (plan.originalLang != null) _setKey(lines, 'show', 'original_lang', plan.originalLang!.isEmpty ? null : plan.originalLang);
    // 0.53.0 (P20): the hall row: [line_out] as the hub's writer has it (a missing section goes last); the other card's
    // line_out keys in [routes.<n>ch] stay as they are
    if (plan.lineOut case final lo?) {
      _setKey(lines, 'line_out', 'source', lo.source);
      _setKey(lines, 'line_out', 'stream', null);
      _setKey(lines, 'line_out', 'usb_channel', '${lo.usbChannel}');
      _setKey(lines, 'line_out', 'usb_channel_r', lo.usbChannelR >= 0 ? '${lo.usbChannelR}' : null);
      _setKey(lines, 'line_out', 'mono', lo.mono ? '1' : null);
      _setKey(lines, 'line_out', 'level_db', lo.levelDb?.toString());
    }
  }
  // 0.51.0 (P17, ADR-0036): a version's stereo pair (`mix_with` = its channel + 1, `stereo = 1`) and its role
  for (final c in changes) {
    final sec = '${c.phone ? 'phone' : 'broadcast'}.${c.broadcast}';
    if (c.stereo != null) {
      final ch = c.phone ? before.profile.phones[c.broadcast - 1].usbChannel : before.profile.broadcasts[c.broadcast - 1].usbChannel;
      _setKey(lines, sec, 'mix_with', c.stereo! ? '${ch + 1}' : null);
      _setKey(lines, sec, 'stereo', c.stereo! ? '1' : null);
    }
    if (c.role != null) _setKey(lines, sec, 'role', c.role == roleUnknown ? null : c.role);
    // 0.52.1 (P19): a broadcast switched off for a film's empty place carries [filmOffMark]; switched on, it loses it
    if (!c.phone && c.enable != null) _markFilmOff(lines, sec, c.enable == false);
  }
  final moved = <int>{};
  if (ontoBoard != null) {
    for (var i = 0; i < maxBroadcasts; i++) {
      final sec = 'broadcast.${i + 1}';
      if (!lines.any((l) => header.firstMatch(l)?[1]?.trim().toLowerCase() == sec)) continue;
      _setKey(lines, sec, 'board', ontoBoard);
      _setKey(lines, sec, 'slot', '$i');
      moved.add(i);
    }
  }
  final out = lines.join(nl);
  final after = parseProfile(out);
  if (!after.ok) throw FormatException('line ${after.line}: ${after.message}');
  final expect = before.profile.copy();
  for (final c in changes) {
    if (c.phone) {
      final ph = expect.phones[c.broadcast - 1]
        ..name = c.name
        ..programInfo = c.programInfo
        ..lang = c.lang;
      if (c.enable != null) ph.enabled = c.enable!;
    } else {
      final b = expect.broadcasts[c.broadcast - 1]
        ..name = c.name
        ..programInfo = c.programInfo
        ..lang = c.lang;
      if (c.enable != null) b.enabled = c.enable!;
    }
  }
  for (final c in changes) {
    if (c.stereo == null && c.role == null) continue;
    final ProfileBroadcast? b = c.phone ? null : expect.broadcasts[c.broadcast - 1];
    final ph = c.phone ? expect.phones[c.broadcast - 1] : null;
    if (c.stereo != null) {
      final ch = b?.usbChannel ?? ph!.usbChannel;
      if (b != null) {
        b
          ..stereo = c.stereo!
          ..mix = c.stereo!
          ..mixWith = c.stereo! ? ch + 1 : 0;
      } else {
        ph!
          ..stereo = c.stereo!
          ..mix = c.stereo!
          ..mixWith = c.stereo! ? ch + 1 : 0;
      }
    }
    if (c.role != null) {
      if (b != null) {
        b.role = c.role!;
      } else {
        ph!.role = c.role!;
      }
    }
  }
  if (plan != null) {
    if (plan.originalLang != null) expect.originalLang = plan.originalLang!;
    if (plan.hubEncodeMax != null) expect.hubEncodeMax = plan.hubEncodeMax!;
    if (plan.qualityKbps != null) expect.qualityKbps = plan.qualityKbps!;
    if (plan.uiLang != null) expect.uiLang = plan.uiLang!;
    if (plan.lineOut case final lo?) {
      expect.lineOut = lo.copy()
        ..otherUsbChannel = before.profile.lineOut.otherUsbChannel
        ..otherUsbChannelR = before.profile.lineOut.otherUsbChannelR;
    }
  }
  for (final i in moved) {
    expect.broadcasts[i]
      ..board = ontoBoard!
      ..slot = i;
  }
  if ('${expect.toJson()}' != '${after.profile.toJson()}') throw const FormatException('more than the names would change');
  return out;
}

/// [key] of [section] set to [value] (null: its line removed); a missing key goes after the section's
/// last line that is not empty, a missing section at the end of the file.
void _setKey(List<String> lines, String section, String key, String? value) {
  final header = RegExp(r'^\s*\[([^\]]*)\]\s*$');
  int? start, end;
  for (var i = 0; i < lines.length; i++) {
    final h = header.firstMatch(lines[i])?[1]?.trim().toLowerCase();
    if (h == null) continue;
    if (start != null) {
      end = i;
      break;
    }
    if (h == section) start = i;
  }
  if (start == null) {
    if (value == null) return;
    var at = lines.length;
    while (at > 0 && lines[at - 1].trim().isEmpty) {
      at--;
    }
    lines.insertAll(at, ['', '[$section]', _iniLine(key, value)]);
    return;
  }
  end ??= lines.length;
  for (var i = start + 1; i < end; i++) {
    if (RegExp(r'^\s*([A-Za-z0-9_]+)\s*=').firstMatch(lines[i])?[1]?.toLowerCase() != key) continue;
    if (value == null) {
      lines.removeAt(i);
    } else {
      lines[i] = _iniLine(key, value);
    }
    return;
  }
  if (value == null) return;
  var at = end;
  while (at > start + 1 && lines[at - 1].trim().isEmpty) {
    at--;
  }
  lines.insert(at, _iniLine(key, value));
}

/// 0.52.1 (P19): [filmOffMark] in [section]: removed, then (with [on]) written just above its `enabled` line.
void _markFilmOff(List<String> lines, String section, bool on) {
  final header = RegExp(r'^\s*\[([^\]]*)\]\s*$');
  int? start, end;
  for (var i = 0; i < lines.length; i++) {
    final h = header.firstMatch(lines[i])?[1]?.trim().toLowerCase();
    if (h == null) continue;
    if (start != null) {
      end = i;
      break;
    }
    if (h == section) start = i;
  }
  if (start == null) return;
  var stop = end ?? lines.length;
  for (var i = stop - 1; i > start; i--) {
    if (lines[i].trim() == filmOffMark) {
      lines.removeAt(i);
      stop--;
    }
  }
  if (!on) return;
  for (var i = start + 1; i < stop; i++) {
    if (RegExp(r'^\s*enabled\s*=').hasMatch(lines[i])) {
      lines.insert(i, filmOffMark);
      return;
    }
  }
}

/// [setProfileTexts] for broadcasts (0.24.0's name).
String setBroadcastTexts(String text, List<NameChange> changes) => setProfileTexts(text, changes);

String _iniLine(String key, String v) {
  if (v.isEmpty) return '$key =';
  if (RegExp(r'^[ \t\v\f]|[ \t\v\f]$').hasMatch(v) || v[0] == '"') return '$key = "$v"';
  return '$key = $v';
}

/// May the names be applied now?
enum NamesGate {
  /// Yes.
  go,

  /// Not now; maybe soon (the hub is busy, offline, sound on its USB, the music, an announcement).
  wait,

  /// Not for this film load ([NamesDecision.why] says why; once said, the film keeps its names).
  never,

  /// Nothing to do (no film loaded, the setting off, no kit): nothing is said.
  idle,
}

class NamesDecision {
  const NamesDecision(this.gate, [this.why]);

  final NamesGate gate;
  final Msg? why;

  @override
  String toString() => '${gate.name}${why == null ? '' : ': ${why!.en}'}';
}

/// May [film]'s names be applied now? [st] = the player, [kit] = the hub's view, [auto] = the show's
/// setting, [toStart] = the time left before the film's timed start (null = none). A film counts as
/// "nothing plays" when it is loaded or armed, paused, has not started and is not at its end, and no
/// intermission, music, announcement or test runs; the hub must be online, have its profile library,
/// no push running and no sound on its USB inputs. Show mode (0.26.0, control-api.md "Names between
/// films in show mode (U16)"): the same rules; the hub checks its own and takes names only.
/// [showModeLocked]: this hub refused names in show mode without a rule (a firmware before U16 in show
/// mode): then show mode waits, as before 0.26.0.
/// [now]: a slow status with a recent answer counts as an answer ([kitAnswersForNames]).
NamesDecision decideNames(PlayerState st, KitView kit,
    {required bool auto, Duration? toStart, bool showModeLocked = false, ShowItem? next, DateTime? now}) {
  final item = next ?? (st.output == Output.film ? st.item : null);
  if (!auto || item == null || item.isIntermission || !kit.configured) return const NamesDecision(NamesGate.idle);
  Msg m(String code, String en, [Map<String, Object?> a = const {}]) =>
      Msg('names.gate.$code', en, {'title': item.displayTitle, ...a});
  // 0.40.0 (P12g): [next] = the next film while nothing is loaded (ADR-0028 point 3: the plan between films,
  // also before a PLAY NOW or a test play of it); a loaded film waits until it is paused before its start
  if (next != null ? (st.output == Output.film || st.filmPlaying) : (st.started || st.ended || !st.paused)) {
    return NamesDecision(NamesGate.never, m('playing', 'the film has started'));
  }
  if (st.intermission != null) return NamesDecision(NamesGate.never, m('intermission', 'an intermission runs'));
  final split = item.split;
  if (split != null && split.part > 1) {
    return NamesDecision(NamesGate.never, m('split', 'part ${split.part} of a split film: the names stay as for part 1', {'part': split.part}));
  }
  if (st.music != null || st.announcement != null || st.test != null) {
    return NamesDecision(NamesGate.wait, m('sound', 'the player plays something else'));
  }
  if (toStart != null && toStart < namesRestartBudget) {
    return NamesDecision(NamesGate.never,
        m('too_close', 'its timed start is ${toStart.inSeconds < 0 ? 0 : toStart.inSeconds} s away: the restarts would reach into the film',
            {'s': toStart.inSeconds < 0 ? 0 : toStart.inSeconds}));
  }
  final hub = kit.hub;
  if (!kitAnswersForNames(kit, now) || hub == null) return NamesDecision(NamesGate.wait, m('offline', 'Inclusia does not answer'));
  if (hub.showMode && showModeLocked) {
    return NamesDecision(NamesGate.wait, m('show_mode', 'Inclusia is in show mode (its settings are locked)'));
  }
  if (!kit.profiles) {
    return NamesDecision(NamesGate.never, m('no_library', 'Inclusia has no profile library (microSD card)'));
  }
  if (pushRunning(hub)) return NamesDecision(NamesGate.wait, m('apply_running', 'Inclusia is still applying a profile'));
  final loud = usbLoudChannels(hub);
  if (loud.isNotEmpty) {
    return NamesDecision(NamesGate.wait, m('usb_sound', 'Inclusia hears sound on USB ${loud.join(', ')}', {'channels': loud}));
  }
  return const NamesDecision(NamesGate.go);
}

/// 0.40.0 (P12g): the film the player plays next while nothing is loaded (what Next and GO play: the item after
/// the one played last, intermissions skipped), null when there is none or a film is loaded.
ShowItem? nextFilmOf(PlayerState st) {
  if (st.output == Output.film || st.filmPlaying) return null;
  var n = st.nextIndex;
  while (n != null && n < st.show.items.length && st.show.items[n].isIntermission) {
    n = n + 1 < st.show.items.length ? n + 1 : null;
  }
  if (n == null || n >= st.show.items.length) return null;
  final it = st.show.items[n];
  return it.film.isEmpty ? null : it;
}

/// 0.42.0 (P12i, a request of 2026-10-09: "a confirmed film's plan reaches the kit as soon as it is selected
/// or cued with the USB quiet"): the film selected in the list while nothing is loaded and nothing plays, when [ready]
/// says its plan can go (a confirmed or sure record: [FilmNames.ready]); null otherwise (then the next film's, as
/// before). An intermission or an empty row is none, and so is the film played last (the selection stays on it after
/// it ends: between films the next one's plan goes, as before). 0.56.5 (D18, F31): the names no longer follow it.
ShowItem? selectedFilmOf(PlayerState st, {required bool Function(ShowItem item) ready}) {
  if (st.output == Output.film || st.filmPlaying) return null;
  final i = st.selected;
  if (i < 0 || i >= st.show.items.length || i == st.lastPlayed) return null;
  final it = st.show.items[i];
  if (it.isIntermission || it.film.isEmpty) return null;
  return ready(it) ? it : null;
}

/// A profile push still runs for a board that can take it: one `sending`, or `waiting` while its
/// transmitter's link is up (it is about to be sent). A push that waits only on boards without a link
/// never ends while they are away (control-api.md: `finished_ms` stays 0; our kit of
/// 2026-10-05 had no S31 boards yet): it does not hold the names back, which reach the hub's profile
/// (and the phones) now and the boards when they connect.
bool pushRunning(HubStatus hub) {
  final a = hub.apply;
  if (a == null || a.finished) return false;
  for (final b in a.boards) {
    if (b.state == 'sending') return true;
    if (b.state == 'waiting' && hub.transmitters.any((t) => t.board == b.board && t.linkUp)) return true;
  }
  return false;
}

/// No Auracast board has a link (the hub reports its transmitters and none is up): the names change
/// for the phones; the boards take the profile when they connect.
bool boardsOffline(HubStatus hub) => hub.transmitters.isNotEmpty && hub.transmitters.every((t) => !t.linkUp);

/// 0.46.0 (P12q; a request of 2026-10-24, docs/show-profile.md "Four slots per board"): the board
/// of a kit with one S31 that sends four broadcasts (Option A, the dev kit): exactly one transmitter has its link
/// and its last STATUS has four slots (its TDM build); null otherwise (two S31s, none, or a two-slot build), and
/// the profile's boards then stay as they are.
String? oneBoardOf(HubStatus hub) {
  final up = [for (final t in hub.transmitters) if (t.linkUp) t];
  if (up.length != 1) return null;
  final t = up.single;
  if ((t.board != 'A' && t.board != 'B') || t.slots.length < slotMax) return null;
  return t.board;
}

/// What became of a film's names.
enum NamesResultKind {
  /// Applied: [NamesResult.changes] restart.
  applied,

  /// The hub already had them.
  same,

  /// Not applied: [NamesResult.why]; the names stay.
  notApplied,
}

class NamesResult {
  const NamesResult(this.kind,
      {this.changes = const [],
      this.unplaced = const [],
      this.why,
      this.applyId,
      this.kept = const [],
      this.boardsOffline = false,
      this.showRule,
      this.showMode = false,
      this.plan,
      this.planOnly = false,
      this.onBoard,
      this.presentationMs,
      this.onAir = const [],
      this.profileOff = const [],
      this.filmOff,
      this.layoutKept,
      this.layoutHub,
      this.layoutMoved});

  /// 0.54.0 (P24): the show's 16-channel layout ([usbLayoutOf]) that Inclusia's routes do not have and that was not sent:
  /// Inclusia is in show mode, which never takes a broadcast's route; [layoutHub] = the layout it routes.
  final String? layoutKept, layoutHub;

  /// 0.54.0 (P24): Inclusia's routes were moved to this 16-channel layout with the names (outside show mode).
  final String? layoutMoved;

  /// 0.52.1 (P19): the film's empty Auracast places that Inclusia keeps on air in show mode ([namesChanges]).
  final List<String> onAir;

  /// 0.52.1 (P19): the film's real versions whose broadcast is off in Inclusia's profile (left off: [NameTarget.profileOff]).
  final List<String> profileOff;

  /// 0.52.1 (P19): the broadcasts switched off for a film ([filmOffMark]) in the hub's profile after this (null: not read).
  final Set<int>? filmOff;

  /// 0.46.3 (P12t): the T written with the names (the profile had no `[show] presentation_ms`); null = it had one.
  final int? presentationMs;

  /// 0.46.0 (P12q): the broadcasts were moved onto this board, slots 0..3, with the names (the one-S31 kit).
  final String? onBoard;

  /// P11w: the film audio plan sent with the names (its keys that changed), when there was one.
  final PlanChange? plan;

  /// 0.40.0 (P12g): the plan alone (the show's names do not follow the films).
  final bool planOnly;

  /// Applied while no Auracast board had a link: for the phones now, the boards when they connect.
  final bool boardsOffline;

  /// Refused in Inclusia's show mode: the hub's `rule` (names_only, film, sound), or '' for a refusal
  /// without one (a firmware before U16 in show mode); null = not such a refusal.
  final String? showRule;

  /// Applied in Inclusia's show mode.
  final bool showMode;

  final NamesResultKind kind;
  final List<NameChange> changes;

  /// Slots of the film no broadcast plays.
  final List<String> unplaced;
  final Msg? why;

  /// The hub's push (`status.apply.id`), when it said.
  final int? applyId;

  /// The names on the hub that stay (not applied).
  final List<String> kept;
}

/// The words for the operator line (and the log's `msg`). 0.52.1 (P19): in show mode the film's empty Auracast places
/// are said at the end ("AD: not used in this film; Inclusia keeps it on air in show mode.", [onAirWords]).
///
/// 0.54.0 (P24): a layout move is said first ([layoutWordsOf]): the routes moved, or (show mode) kept, calmly, with what
/// to do.
Msg namesMessage(String title, NamesResult r) {
  final m = _namesMessage(title, r);
  final lay = layoutWordsOf(r);
  if ((r.onAir.isEmpty && r.profileOff.isEmpty && lay == null) || r.kind == NamesResultKind.notApplied) return m;
  return Msg(
      m.code,
      [m.en, ?lay, if (r.onAir.isNotEmpty) onAirWords(r.onAir), if (r.profileOff.isNotEmpty) profileOffWords(r.profileOff)].join(' '),
      {
        ...m.args,
        if (r.onAir.isNotEmpty) 'on_air': r.onAir,
        if (r.profileOff.isNotEmpty) 'profile_off': r.profileOff,
        if (r.layoutKept != null) 'layout_kept': r.layoutKept,
        if (r.layoutHub != null) 'layout_hub': r.layoutHub,
        if (r.layoutMoved != null) 'layout_moved': r.layoutMoved,
      });
}

/// 0.54.0 (P24): the 16-channel layout the namer brings to Inclusia's routes ([applyFilmNames]): the show's
/// ([usbLayoutOf]) on the 16-channel card, else none.
String? sixteenLayoutFor(Show show) => show.audio.channels == maxStreams ? usbLayoutOf(show) : null;

/// 0.54.0 (P24): a 16-channel layout in a few words (the operator line).
String sixteenLayoutShort(String? layout) => switch (layout) {
      'hall16' => "the hall's pair shared (USB 1+2, also Auracast 1)",
      'hall16c' => "the hall's pair with a copy (USB 1+2; Auracast 1 on USB 3)",
      'mono16' => "sixteen mono versions (no pair of the hall's own)",
      _ => 'routes of its own',
    };

/// 0.54.0 (P24): the layout's sentence of [r] (null: nothing to say). Kept: "The hall's layout waits: Inclusia keeps its
/// routes in show mode (it routes sixteen mono versions). Leave show mode between films to bring the hall's pair with a
/// copy, or choose Inclusia's layout in Settings > Inclusia."
String? layoutWordsOf(NamesResult r) {
  if (r.layoutMoved != null) return "Inclusia's routes moved to ${sixteenLayoutShort(r.layoutMoved)}.";
  if (r.layoutKept == null) return null;
  return "The hall's layout waits: Inclusia keeps its routes in show mode (it routes ${sixteenLayoutShort(r.layoutHub)}). "
      "Leave show mode between films to bring ${sixteenLayoutShort(r.layoutKept)}, or choose Inclusia's layout in Settings > Inclusia.";
}

/// 0.54.0 (P24): the profile [live] moved to the show's 16-channel [layout] (`hall16`, `hall16c`, `mono16`), or null when it
/// routes that layout already, routes its own way (a custom profile is the hall's: never moved), or is not for the
/// 16-channel card.
ShowProfile? relayoutOf(ShowProfile live, String? layout) {
  if (layout == null || live.inputChannels != maxStreams) return null;
  final have = sixteenLayoutOf(live);
  if (have == null || have == layout) return null;
  return switch (layout) {
    'hall16' => hallLayout(live, shared: true),
    'hall16c' => hallLayout(live, shared: false),
    'mono16' => mono16Layout(live),
    _ => null,
  };
}

/// 0.54.0 (P24): [text] (the hub's profile.ini) with the routes of [to] ([relayoutOf]), edited in place as the names are
/// (comments kept): each `[broadcast.N]` section's `usb_channel`, `mix_with`, `stereo`; each phone-only stream's
/// `enabled`, `name` (when it had none), `usb_channel`, `mix_with`, `stereo` (a missing section is written, so no
/// default route is left: our bench of 2026-11-04); `[line_out]` on the hall's pair in the hall layouts. The
/// result must parse to [to]'s routes.
String setLayoutTexts(String text, ShowProfile to) {
  final nl = text.contains('\r\n') ? '\r\n' : '\n';
  final lines = text.split(RegExp(r'\r?\n'));
  final header = RegExp(r'^\s*\[([^\]]*)\]\s*$');
  final sections = {for (final l in lines) ?header.firstMatch(l)?[1]?.trim().toLowerCase()};
  void route(String sec, ProfileRoute r, bool stereo) {
    _setKey(lines, sec, 'usb_channel', '${r.usbChannel}');
    _setKey(lines, sec, 'mix_with', r.mix ? '${r.mixWith}' : null);
    _setKey(lines, sec, 'stereo', stereo ? '1' : null);
  }
  for (var i = 0; i < to.broadcasts.length; i++) {
    final sec = 'broadcast.${i + 1}';
    // (a broadcast without a section is off: nothing to route)
    if (sections.contains(sec)) route(sec, to.broadcasts[i].route, to.broadcasts[i].stereo);
  }
  for (var i = 0; i < to.phones.length; i++) {
    final ph = to.phones[i];
    final sec = 'phone.${i + 1}';
    if (!sections.contains(sec)) {
      _setKey(lines, sec, 'enabled', '${ph.enabled}');
      _setKey(lines, sec, 'name', ph.name);
    } else {
      if (!ph.enabled) _setKey(lines, sec, 'enabled', 'false');
      if (!RegExp(r'^\s*name\s*=', multiLine: true).hasMatch(_sectionText(lines, sec))) _setKey(lines, sec, 'name', ph.name);
    }
    route(sec, ph.route, ph.stereo);
  }
  if (to.lineOut.source == lineSrcUsb && to.lineOut.usbChannel == 0 && to.lineOut.usbChannelR == 1) {
    _setKey(lines, 'line_out', 'source', lineSrcUsb);
    _setKey(lines, 'line_out', 'stream', null);
    _setKey(lines, 'line_out', 'usb_channel', '0');
    _setKey(lines, 'line_out', 'usb_channel_r', '1');
    _setKey(lines, 'line_out', 'mono', null);
  }
  final out = lines.join(nl);
  final back = parseProfile(out);
  if (!back.ok) throw FormatException('the layout does not fit the profile: line ${back.line}: ${back.message}');
  return out;
}

/// The lines of [section] in [lines] (empty when it has none).
String _sectionText(List<String> lines, String section) {
  final header = RegExp(r'^\s*\[([^\]]*)\]\s*$');
  final out = <String>[];
  var inSec = false;
  for (final l in lines) {
    final h = header.firstMatch(l)?[1]?.trim().toLowerCase();
    if (h != null) {
      inSec = h == section;
      continue;
    }
    if (inSec) out.add(l);
  }
  return out.join('\n');
}

/// 0.52.1 (P19): "AD: its broadcast is switched off in Inclusia's profile, so this version does not go to Auracast
/// headsets (Profiles, to switch it on)."
String profileOffWords(List<String> slots) => '${slots.map(slotWord).join(', ')}: ${slots.length == 1 ? 'its broadcast is' : 'their broadcasts are'} '
    "switched off in Inclusia's profile, so ${slots.length == 1 ? 'this version does' : 'these versions do'} not go to Auracast headsets "
    '(Profiles, to switch ${slots.length == 1 ? 'it' : 'them'} on).';

/// 0.52.1 (P19): "AD, KIDS: not used in this film; Inclusia keeps them on air in show mode."
String onAirWords(List<String> slots) =>
    '${slots.map(slotWord).join(', ')}: not used in this film; Inclusia keeps ${slots.length == 1 ? 'it' : 'them'} on air in show mode.';

/// 0.52.1 (P19): the pre-show check's words for a film's empty Auracast places ('' without any): "; not used in this
/// film: AD, KIDS (off between films; Inclusia keeps them on air in show mode)".
String notUsedWords(List<String> slots) => slots.isEmpty
    ? ''
    : '; not used in this film: ${slots.map(slotWord).join(', ')} (off between films; Inclusia keeps ${slots.length == 1 ? 'it' : 'them'} on air in show mode)';

/// 0.52.1 (P19): the comment line [setProfileTexts] writes into a `[broadcast.N]` section it switches off for a film's
/// empty place, and removes when it switches the broadcast on again. Only a broadcast with this mark is ever switched on
/// by a film (a hall may switch one off on purpose: radio trouble, fewer headsets, a neighbour's system). It lives in the
/// hub's own profile, so it survives a restart of the player, of the hub, or another laptop; a profile without it (one
/// the hub serialised, or edited by hand) keeps such a broadcast off.
const filmOffMark = '; Show Player: switched off for a film without this version (switched on again by a film that has one)';

/// 0.52.1 (P19): the broadcasts (1-based) whose `[broadcast.N]` section in [text] carries [filmOffMark] and is off.
Set<int> filmOffIn(String text) {
  final out = <int>{};
  final header = RegExp(r'^\s*\[([^\]]*)\]\s*$');
  int? sec;
  var marked = false, off = false;
  void close() {
    if (sec != null && marked && off) out.add(sec);
  }

  for (final l in text.split(RegExp(r'\r?\n'))) {
    final h = header.firstMatch(l)?[1]?.trim().toLowerCase();
    if (h != null) {
      close();
      final m = RegExp(r'^broadcast\.(\d+)$').firstMatch(h);
      sec = m == null ? null : int.parse(m[1]!);
      marked = off = false;
      continue;
    }
    if (sec == null) continue;
    if (l.trim() == filmOffMark) marked = true;
    if (RegExp(r'^\s*enabled\s*=\s*(false|0|no|off)\s*$', caseSensitive: false).hasMatch(l)) off = true;
  }
  close();
  return out;
}

Msg _namesMessage(String title, NamesResult r) {
  final changes = [for (final c in r.changes) c.toJson()];
  final pl = r.plan;
  switch (r.kind) {
    case NamesResultKind.applied when r.planOnly:
      // 0.40.0 (P12g): the plan alone
      final list = r.changes.map((c) => c.en).join('; ');
      return Msg('names.applied_plan_only', 'The film audio plan for $title went to Inclusia${list.isEmpty ? '' : ': $list'}${pl == null ? '' : '. ${pl.en}'}. '
          'The names do not follow the films.', {'title': title, 'changes': changes, 'plan': pl?.toJson()});
    case NamesResultKind.same when r.planOnly:
      return Msg('names.same_plan_only', 'The film audio plan for $title: Inclusia already sends it.', {'title': title});
    case NamesResultKind.applied:
      final list = r.changes.map((c) => c.en).join('; ');
      // (0.52.1: a broadcast switched off stops, it does not restart)
      final n = r.changes.where((c) => !c.phone && c.enable != false).length;
      final unplaced = r.unplaced.isEmpty ? '' : '; no broadcast plays ${r.unplaced.join(', ')}';
      final board = r.onBoard;
      if (n == 0 && board != null && (pl == null || !pl.changes)) {
        // 0.46.0 (P12q): the move onto the one S31's board (and phone-only streams, which restart nothing)
        return Msg(
            'names.on_board',
            "Inclusia's broadcasts are now on transmitter module ${board == 'B' ? 2 : 1} alone (board $board, slots 0..3: one S31); "
                'they restart for a few seconds${list.isEmpty ? '' : '. Also: $list'}.',
            {'title': title, 'board': board, 'changes': changes});
      }
      if (r.changes.isEmpty && pl != null) {
        // P11w: the plan's keys alone (K, quality, the touchscreen's language): nothing restarts
        return _onBoard(
            Msg('names.applied_plan', '$title: ${pl.en}. Nothing restarts.', {'title': title, 'plan': pl.toJson(), 'unplaced': r.unplaced}), board);
      }
      final m = _namesApplied(title, r, list, n, unplaced, changes);
      if (pl == null || (!pl.changes && pl.streams == 0)) return _onBoard(m, board);
      return _onBoard(Msg(m.code, '${m.en.substring(0, m.en.length - 1)}. ${pl.en}.', {...m.args, 'plan': pl.toJson()}), board);
    case NamesResultKind.same:
      return Msg('names.same', 'Broadcast names for $title: Inclusia already has them.', {'title': title});
    case NamesResultKind.notApplied:
      final why = r.why ?? const Msg('text', '?');
      return Msg(
          'names.not_applied',
          // (the hub's own words may end in a full stop already)
          'Broadcast names for $title not changed: ${why.en.endsWith('.') ? why.en.substring(0, why.en.length - 1) : why.en}${r.kept.isEmpty ? '' : '. They stay: ${r.kept.join(', ')}'}.',
          {'title': title, 'why': why.toJson(), 'kept': r.kept});
  }
}

/// 0.46.0 (P12q): [m] with the move onto the one S31's [board] said at its end (`on_board`).
Msg _onBoard(Msg m, String? board) => board == null
    ? m
    : Msg(m.code, '${m.en} The broadcasts moved onto transmitter module ${board == 'B' ? 2 : 1} (board $board, slots 0..3: one S31).',
        {...m.args, 'on_board': board});

Msg _namesApplied(String title, NamesResult r, String list, int n, String unplaced, List<Map<String, Object?>> changes) {
  if (n == 0 && r.changes.any((c) => !c.phone && c.enable == false)) {
    // 0.52.1 (P19): empty places switched off (and phone-only streams): nothing restarts
    return Msg('names.applied_off', 'Broadcast names for $title: $list. Nothing restarts$unplaced.',
        {'title': title, 'changes': changes, 'n': 0, 'unplaced': r.unplaced});
  }
  if (n == 0) {
    // P11q: phone-only streams alone: nothing restarts
    return Msg('names.applied_phones', 'Broadcast names for $title: $list. Only phone-only streams change: nothing restarts$unplaced.',
        {'title': title, 'changes': changes, 'n': 0, 'unplaced': r.unplaced});
  }
  if (r.boardsOffline) {
    return Msg(
        'names.applied_offline',
        "Broadcast names for $title: $list. Inclusia's Auracast boards are offline: the names are for the phones now, "
            'and the boards take them when they connect$unplaced.',
        {'title': title, 'changes': changes, 'n': n, 'unplaced': r.unplaced});
  }
  return Msg(
      'names.applied',
      'Broadcast names for $title: $list. ${n == 1 ? 'That broadcast restarts' : 'Those $n broadcasts restart'} for a few seconds'
          '$unplaced.',
      {'title': title, 'changes': changes, 'n': n, 'unplaced': r.unplaced});
}

/// Applies [film]'s names through [control]: the hub's live profile (`profile.ini`; from
/// `status.profile` when the hub runs its built-in default and no broadcast is encrypted) with the
/// changed broadcasts' (and phone-only streams') texts set, saved as [KitControl.profileName] and
/// applied. The hub's question on air is answered yes only when the apply restarts nothing but changed
/// broadcasts and re-announces nothing but changed phone-only streams (impact `bcast` and `phone`, and
/// `live` for the screen's texts); anything else is a profile.ini that differs from the live profile in
/// more than the names: nothing is applied. [stillQuiet] is asked right before the apply. [showMode]:
/// Inclusia is in show mode (only names: [namesChanges]); a refusal there carries the hub's rule.
///
/// 0.57.2 (N): [restartWhenQuiet] is asked when the hub's question goes beyond that (more restarts, `audio`): true = yes
/// all the same (the namer's quiet path: nothing loaded or playing, no sound on the USB, the setting on; it logs why).
///
/// P11w (ADR-0025): [showPlan] (the hub's plan rule) and [plan] (the plan keys): the film audio plan
/// goes with the names; the hub's question may then also say `encode` (K or quality).
///
/// 0.46.3 (P12t, our bench finding of 2026-10-25): [presentationMs] = the show's T: a profile without
/// `[show] presentation_ms` gets it ([ensurePresentationMs]: the show's T, else 500) with the names, never in show
/// mode; the hub's question may then also say `sync`. Null: the T is left as it is.
Future<NamesResult> applyFilmNames(KitControl control, FilmNames film,
    {Map<String, Object?>? statusProfile,
    bool Function()? stillQuiet,
    bool showMode = false,
    bool showPlan = false,
    String hall = 'ell',
    String? venue,
    PlanSettings? plan,
    bool planOnly = false,
    String? oneBoard,
    int? presentationMs,
    String? layout,
    bool Function(HubQuestion q)? restartWhenQuiet}) async {
  Msg why(String code, String en, [Map<String, Object?> a = const {}]) => Msg('names.fail.$code', en, a);
  final read = await control.readProfile('profile.ini');
  String? text = read.text;
  if (text == null) {
    final e = read.error;
    final fromStatus = statusProfile == null ? null : profileFromStatus(statusProfile);
    if (e?.code == 'NOT_FOUND' && fromStatus != null && !fromStatus.broadcasts.any((b) => b.enabled && b.encrypted)) {
      text = serializeProfile(fromStatus);
    } else if (e?.code == 'PIN_REQUIRED' || e?.code == 'PIN_WRONG') {
      return NamesResult(NamesResultKind.notApplied,
          why: why('pin', "Inclusia needs its PIN: give it once for any kit change (Kit panel), then load the film again", {'code': e?.code}));
    } else {
      return NamesResult(NamesResultKind.notApplied,
          why: why('read', "Inclusia's profile could not be read: ${e?.message ?? '?'}", {'error': e?.message, 'code': e?.code}));
    }
  }
  final parsed = parseProfile(text);
  if (!parsed.ok) {
    return NamesResult(NamesResultKind.notApplied,
        why: why('parse', "Inclusia's profile.ini does not parse (line ${parsed.line}: ${parsed.message})", {'line': parsed.line, 'error': parsed.message}));
  }
  var live = parsed.profile;
  // 0.54.0 (P24): the show's 16-channel layout ([layout]: the hall's own pair, shared or with a copy, or none): a profile
  // that routes another of the three moves to it with the names, outside show mode only; in show mode Inclusia never
  // takes a broadcast's route (control-api.md "The plan rule in show mode"), so nothing is sent and the operator hears it
  // calmly ([layoutWordsOf]). A profile routed its own way is the hall's: never moved. In show mode the film's versions do
  // not fit Inclusia's routes then (they would be named on other broadcasts), so nothing goes: the operator line says why
  // and what to do, as for any refusal, and the pre-show check says it before the show.
  String? layoutKept, layoutHub, layoutMoved;
  final to = relayoutOf(live, layout);
  if (to != null && showMode) {
    final kept = NamesResult(NamesResultKind.notApplied, layoutKept: layout, layoutHub: sixteenLayoutOf(live));
    return NamesResult(NamesResultKind.notApplied,
        kept: [for (final b in live.broadcasts) if (b.enabled) b.name],
        layoutKept: kept.layoutKept,
        layoutHub: kept.layoutHub,
        why: Msg('names.fail.layout_kept', layoutWordsOf(kept)!, {'layout_kept': kept.layoutKept, 'layout_hub': kept.layoutHub}));
  } else if (to != null) {
    try {
      text = setLayoutTexts(text, to);
    } on FormatException catch (e) {
      return NamesResult(NamesResultKind.notApplied, why: why('layout', 'the layout does not fit the profile: ${e.message}', {'error': e.message}));
    }
    live = parseProfile(text).profile;
    layoutMoved = layout;
  }
  final kept = [for (final b in live.broadcasts) if (b.enabled) b.name];
  // 0.52.1 (P19): the broadcasts this player switched off for a film, from the hub's own file (a profile from the status
  // has no comments: then none, and every broadcast that is off stays off)
  final filmOff = read.text == null ? <int>{} : filmOffIn(read.text!);
  final d = namesChanges(live, film,
      showMode: showMode, showPlan: showPlan, hall: hall, venue: venue, plan: plan, planOnly: planOnly, filmOff: filmOff);
  final offAfter = {
    ...filmOff.where((n) => !d.changes.any((c) => !c.phone && c.broadcast == n && c.enable == true)),
    for (final c in d.changes) if (!c.phone && c.enable == false) c.broadcast,
  };
  final pc = d.plan != null && d.plan!.changes ? d.plan : null;
  // 0.46.0 (P12q): the one-S31 kit: the enabled broadcasts onto its board, slots 0..3 (never in show mode)
  final move = oneBoard != null &&
          !showMode &&
          [for (var i = 0; i < live.broadcasts.length; i++) live.broadcasts[i].enabled && (live.broadcasts[i].board != oneBoard || live.broadcasts[i].slot != i)]
              .any((x) => x)
      ? oneBoard
      : null;
  final needT = presentationMs != null && !showMode && live.presentationMs == 0;
  if (d.changes.isEmpty && pc == null && move == null && !needT && layoutMoved == null) {
    return NamesResult(NamesResultKind.same,
        unplaced: d.unplaced,
        plan: d.plan,
        planOnly: planOnly,
        onAir: d.onAir,
        profileOff: d.profileOff,
        filmOff: filmOff,
        layoutKept: layoutKept,
        layoutHub: layoutHub);
  }
  String changed;
  int? tAdded;
  try {
    changed = setProfileTexts(text, d.changes, plan: pc, ontoBoard: move);
    if (needT) {
      final t = ensurePresentationMs(changed, presentationMs);
      changed = t.text;
      tAdded = t.added;
    }
  } on FormatException catch (e) {
    return NamesResult(NamesResultKind.notApplied, kept: kept, why: why('invalid', 'the names do not fit the profile: ${e.message}', {'error': e.message}));
  }
  final size = sizeError(changed);
  if (size.isNotEmpty) return NamesResult(NamesResultKind.notApplied, kept: kept, why: why('size', 'the profile would be $size', {'error': size}));
  if (stillQuiet != null && !stillQuiet()) {
    return NamesResult(NamesResultKind.notApplied, kept: kept, why: why('started', 'the film started before they were applied'));
  }
  final save = await control.run(KitRequest.profile(KitCommand.profileSave, KitControl.profileName, text: changed), ask: (_) async => false);
  final savedRefusal = _showRefusal(save, kept);
  if (savedRefusal != null) return savedRefusal;
  if (!save.ok) {
    return NamesResult(NamesResultKind.notApplied,
        kept: kept, why: why('save', 'the profile could not be saved: ${save.message}', {'error': save.message, 'code': save.code}));
  }
  if (stillQuiet != null && !stillQuiet()) {
    return NamesResult(NamesResultKind.notApplied, kept: kept, why: why('started', 'the film started before they were applied'));
  }
  final mine = {
    for (final c in d.changes) if (!c.phone) c.broadcast,
    // the moved broadcasts restart on their new slots
    if (move != null)
      for (var i = 0; i < live.broadcasts.length; i++)
        if (live.broadcasts[i].enabled && (live.broadcasts[i].board != move || live.broadcasts[i].slot != i)) i + 1,
  };
  final minePhones = {for (final c in d.changes) if (c.phone) c.broadcast};
  var other = false;
  final apply = await control.run(KitRequest.profile(KitCommand.profileApply, KitControl.profileName), ask: (q) async {
    if (q is! HubQuestion) return false;
    // 0.53.0 (P20): the hall row's [line_out] is Applies audio (only the hall's speakers hear it)
    // 0.54.0 (P24): a layout move is the routes (audio), broadcast 1's pair (its phone stream) and the phone streams'
    // sections: every broadcast and phone stream may be named in the question
    final moved = layoutMoved != null;
    final ok = q.impact.every({'live', 'bcast', 'phone', if (pc?.encode ?? false) 'encode', if ((pc?.audio ?? false) || moved) 'audio', if (tAdded != null) 'sync'}.contains) &&
        (moved || q.restarts.every(mine.contains)) &&
        (moved || q.phoneChanges.every(minePhones.contains));
    other = !ok;
    // 0.57.2 (N): between films with nothing loaded and the USB silent, the restarts harm no listener's film
    if (!ok && restartWhenQuiet != null && restartWhenQuiet(q)) {
      other = false;
      return true;
    }
    return ok;
  });
  if (apply.kind == KitOutcomeKind.done) {
    final id = apply.body['apply'];
    return NamesResult(NamesResultKind.applied,
        changes: d.changes,
        unplaced: d.unplaced,
        applyId: id is int ? id : null,
        showMode: showMode,
        plan: d.plan,
        planOnly: planOnly,
        onBoard: move,
        presentationMs: tAdded,
        onAir: d.onAir,
        profileOff: d.profileOff,
        filmOff: offAfter,
        layoutKept: layoutKept,
        layoutHub: layoutHub,
        layoutMoved: layoutMoved);
  }
  final refused = _showRefusal(apply, kept);
  if (refused != null) return refused;
  if (other) {
    return NamesResult(NamesResultKind.notApplied,
        kept: kept, why: why('more', "Inclusia's profile.ini differs from the live profile in more than the names (apply it by hand in Profiles)"));
  }
  return NamesResult(NamesResultKind.notApplied,
      kept: kept, why: why('apply', 'Inclusia refused: ${apply.message}', {'error': apply.message, 'code': apply.code}));
}

/// A refusal of Inclusia's show mode (`SHOW_MODE`): with the hub's `rule` and message (U16, the hub
/// takes names between films only), or without one (a firmware before U16: its settings are locked).
NamesResult? _showRefusal(KitOutcome o, List<String> kept) {
  if (o.kind != KitOutcomeKind.refused || o.code != 'SHOW_MODE') return null;
  final rule = o.body['rule'];
  if (rule is String && rule.isNotEmpty) {
    return NamesResult(NamesResultKind.notApplied,
        kept: kept, showRule: rule, why: Msg('names.fail.show_rule', o.message, {'rule': rule, 'error': o.message, 'code': o.code}));
  }
  return NamesResult(NamesResultKind.notApplied,
      kept: kept, showRule: '', why: const Msg('names.gate.show_mode', 'Inclusia is in show mode (its settings are locked)'));
}

/// P11s (our test of 0.26.0): the state of a film's planned name on a broadcast.
enum PlannedState {
  /// The hub has it.
  applied,

  /// It will be applied when nothing plays (or it is being applied): [PlannedName.why] says what it
  /// waits for.
  waiting,

  /// The film's versions are not confirmed (or not read again since the film changed).
  notConfirmed,

  /// The film's versions are in conflict: the operator decides in Sound and subtitles.
  conflict,

  /// Not applied for this film load ([PlannedName.why]): the names on the hub stay.
  notApplied,
}

/// One broadcast (or phone-only stream) of the hub with the loaded film's planned name.
class PlannedName {
  const PlannedName({
    required this.index,
    required this.phone,
    required this.slot,
    required this.live,
    required this.planned,
    required this.programInfo,
    required this.state,
    this.why,
    this.off = false,
    this.keptOnAir = false,
    this.profileOff = false,
  });

  /// 0.52.1 (P19): an empty place of the film: switched off for it ([off]), or kept on air in show mode ([keptOnAir]);
  /// [profileOff]: a real version whose broadcast is off in Inclusia's profile (it stays off, [NameTarget.profileOff]).
  final bool off, keptOnAir, profileOff;

  /// The N of `[broadcast.N]`, or of `[phone.N]` with [phone].
  final int index;
  final bool phone;

  /// The film's version (INT, EL, ...).
  final String slot;

  /// The name on the hub now.
  final String live;

  /// The film's name for it, and its program info.
  final String planned;
  final String programInfo;
  final PlannedState state;
  final Msg? why;

  Map<String, Object?> toJson() => {
        if (phone) 'phone': index else 'broadcast': index,
        'slot': slot,
        'live': live,
        'planned': planned,
        'state': state.name,
        if (why != null) 'why': why!.en,
        if (off) 'off': true,
        if (keptOnAir) 'kept_on_air': true,
        if (profileOff) 'profile_off': true,
      };
}

/// The loaded film's planned names on the hub ([plannedNames]).
class NamesPlan {
  const NamesPlan(this.title, this.names, {this.unplaced = const [], this.why, this.plan, this.notSent = const []});

  /// P11w: the film audio plan (its streams, K, bitrate; the keys that would change), with the plan keys.
  final PlanChange? plan;

  /// The film's phone-only versions Inclusia would not send (without the laptop encoder, over 8 streams).
  final List<String> notSent;

  final String title;
  final List<PlannedName> names;

  /// The film's versions no broadcast (or phone-only stream) plays.
  final List<String> unplaced;

  /// Why the film plans no names (it holds none).
  final Msg? why;

  /// The planned name of `[broadcast.n]`, or null.
  PlannedName? broadcast(int n) => names.where((x) => !x.phone && x.index == n).firstOrNull;

  /// The planned name of `[phone.n]`, or null.
  PlannedName? phoneStream(int n) => names.where((x) => x.phone && x.index == n).firstOrNull;
}

/// [item]'s planned names on the hub's broadcasts of [kit] and their state: applied (the hub has
/// them), waiting (for silence, the hub, ... [gate] says), not confirmed, conflict, or not applied
/// ([result] of this film load, or a [gate] that says never). [busy]: an apply is on its way. Null
/// without a film or the hub's profile.
///
/// P11w: [plan] (the plan keys): [NamesPlan.plan] says what the film's plan sends (phone streams, K,
/// the bitrate) and which keys would change.
NamesPlan? plannedNames(ShowItem? item, KitView kit,
    {required Show show,
    String? venue,
    int? fileSize,
    NamesDecision? gate,
    NamesResult? result,
    bool busy = false,
    PlanSettings? plan,
    bool rehearsal = false,
    Set<int> filmOff = const {}}) {
  final handsBy = kitProfileHandsOffBy(show, rehearsal: rehearsal);
  final handsOff = handsBy != null;
  if (item == null || item.isIntermission) return null;
  final hub = kit.hub;
  final pj = hub?.profileJson;
  if (hub == null || pj == null) return null;
  final film = filmNamesOf(item, fileSize: fileSize, show: show);
  if (film.planned.isEmpty) return film.why == null ? null : NamesPlan(film.title, const [], why: film.why);
  final live = profileFromStatus(pj);
  final showPlan = hub.features.showPlan;
  final t = nameTargets(live, film.planned,
      showMode: hub.showMode,
      showPlan: showPlan,
      hall: hallLanguageOf(show),
      venue: venue,
      phoneLimit: phoneLimitOf(live, plan),
      stereoKeys: plan?.stereoKeys ?? false,
      filmOff: filmOff,
      keepOnOff: !autoBroadcastNames(show));
  const quiet = Msg('names.plan.quiet', 'waiting for silence');
  final names = <PlannedName>[];
  for (final x in t.targets) {
    PlannedState state;
    Msg? why;
    if (x.change == null) {
      state = PlannedState.applied;
    } else if (handsOff) {
      state = PlannedState.notApplied;
      why = Msg('names.plan.hands_off', "this show does not write Inclusia's profile (${handsOffWords(handsBy)})", {'by': handsBy});
    } else if (film.conflict) {
      state = PlannedState.conflict;
      why = const Msg('names.plan.conflict', "the film's versions are in conflict (Sound and languages)");
    } else if (!film.ready) {
      state = PlannedState.notConfirmed;
      why = film.why;
    } else if (!autoBroadcastNames(show)) {
      state = PlannedState.notApplied;
      why = const Msg('names.plan.off', 'the names do not follow the films (Settings, Inclusia)');
    } else if (result != null && result.kind == NamesResultKind.notApplied) {
      state = PlannedState.notApplied;
      why = result.why;
    } else if (gate?.gate == NamesGate.never) {
      state = PlannedState.notApplied;
      why = gate!.why;
    } else {
      state = PlannedState.waiting;
      why = busy ? const Msg('names.plan.applying', 'being applied') : (gate?.gate == NamesGate.wait ? gate!.why : quiet);
    }
    names.add(PlannedName(
        index: x.index,
        phone: x.phone,
        slot: x.slot.slot,
        live: x.oldName,
        planned: x.name,
        programInfo: x.programInfo,
        state: state,
        why: why,
        off: x.off,
        keptOnAir: x.keptOnAir,
        profileOff: x.profileOff));
  }
  final pc = plan == null
      ? null
      : namesChanges(live, FilmNames.ready(film.title, film.planned),
              showMode: hub.showMode, showPlan: showPlan, hall: hallLanguageOf(show), venue: venue, plan: plan, filmOff: filmOff)
          .plan;
  return NamesPlan(film.title, names, unplaced: t.unplaced, plan: pc, notSent: t.notSent);
}

/// 0.57.4 (T, we: show mode's rule 3, no apply while the USB carries sound): the holding picture's idents may
/// start: no next film, or the namer is done with it since the holding picture came ([resultAt] at or after [since],
/// nothing on its way), or [cap] has passed (a hub that never answers, names that are off).
bool holdingIdentsMayStart(
        {required bool hasNext, required bool namerBusy, DateTime? resultAt, required DateTime since, required DateTime now,
        Duration cap = const Duration(seconds: 30), bool offThisBreak = false}) =>
    !offThisBreak && (!hasNext || now.difference(since) >= cap || (!namerBusy && resultAt != null && !resultAt.isBefore(since)));

/// 0.57.4 (T, our quiet window): the holding picture's idents play and the namer waits for silence on Inclusia's
/// USB ([gate] `names.gate.usb_sound`): they go quiet for the apply. The second time in one break they stay off for the
/// rest of it ([quietsThisBreak] >= 1 before): the names matter more.
({bool quiet, bool offForBreak}) holdingIdentsQuietWindow({required bool identsPlaying, NamesDecision? gate, required int quietsThisBreak}) {
  final waits = identsPlaying && gate?.gate == NamesGate.wait && gate?.why?.code == 'names.gate.usb_sound';
  return (quiet: waits, offForBreak: waits && quietsThisBreak >= 1);
}

/// 0.57.4 (U, 2026-11-24 22:3x: "when two spots are playing the one after the other ... i miss a few
/// milliseconds of audio at the beginning"): item [index] of [st]'s show starts by itself right after the item before it
/// ended (its end action: the next plays), and both carry only their Original (the other places filled from it or
/// silent; no own versions): a run of spots or cards whose names differ only in words. Their names are kept as the run's
/// first item gave them, so no broadcast restarts between them (the plan, the routes, still goes).
bool inOriginalOnlyRun(PlayerState st, int index) {
  final items = st.show.items;
  final prev = st.itemIndex;
  if (prev == null || index != prev + 1 || index >= items.length || !st.ended || st.output != Output.film) return false;
  if (items[prev].endAction != EndAction.next) return false;
  return originalOnly(items[prev]) && originalOnly(items[index]);
}

/// [item] plays only its Original: its record has no own version but INT (the others filled from INT, silent or
/// missing), or no record at all (one track).
bool originalOnly(ShowItem item) {
  final r = FilmTracksRecord.of(item);
  if (r == null) return !item.isIntermission;
  return r.broadcasts.every((b) =>
      b['slot'] == 'INT' || b['how'] == 'filled from INT' || b['silent'] == true || b['status'] == 'missing');
}

/// 0.57.4 (R): [r] refused by the profile (`names.fail.invalid`) for [film]'s names with channel idents laid over: the
/// film's names without the idents ([filmNamesOf] `idents: false`, as 0.57.2 sent them) through [apply] once more, and
/// [log] `film_names_ident_fallback`. Any other result, or a film whose names are the same without idents: [r].
Future<NamesResult> namesWithoutIdentsIfRefused(
    NamesResult r, ShowItem item, FilmNames film, Show show, int? fileSize, Future<NamesResult> Function(FilmNames f) apply,
    {void Function(String type, Map<String, Object?> data)? log}) async {
  if (r.kind != NamesResultKind.notApplied || r.why?.code != 'names.fail.invalid') return r;
  final plain = filmNamesOf(item, fileSize: fileSize, show: show, idents: false);
  String slots(FilmNames f) => jsonEncode([for (final s in f.slots) s.toJson()]);
  if (!plain.ready || slots(plain) == slots(film)) return r;
  log?.call('film_names_ident_fallback', {'item': item.id, 'title': item.displayTitle, 'why': r.why!.en});
  return apply(plain);
}

/// Runs the names between films: [onState] is called with every player state and kit view; it
/// decides ([decideNames]), waits until nothing has played for [namesQuietFor], applies once per
/// film load ([applyFilmNames]) and reports. [control] = the kit's controls now (null = no kit),
/// [report] = the operator line (ok = not a warning), [log] = the show log, [stillQuiet] = asked
/// right before the apply: does nothing play yet (the player's state then)?
class BroadcastNamer {
  BroadcastNamer({
    required this.control,
    required this.report,
    required this.log,
    this.stillQuiet,
    DateTime Function()? now,
    this.retryEvery = const Duration(seconds: 10),
    this.tries = 3,
    this.venueOf,
    this.planOf,
    this.rehearsal = false,
  }) : _now = now ?? DateTime.now;

  /// 0.46.3 (P12t): this run is a rehearsal (`--rehearsal`): Inclusia's profile is not written unless the show's switch
  /// says so ([kitProfileHandsOffBy]).
  final bool rehearsal;

  /// P11w (ADR-0025): the plan keys the show wants with the names (null: names only).
  final PlanSettings? Function(Show show, KitView kit)? planOf;

  /// P11s: the show's venue in Latin letters for names made by the rules 1.4 (null: the rules' word,
  /// or the hall's own).
  final String? Function(Show show)? venueOf;

  final KitControl? Function() control;
  final void Function(Msg m, {required bool ok}) report;
  final void Function(String type, Map<String, Object?> data) log;
  final bool Function()? stillQuiet;
  final DateTime Function() _now;
  final Duration retryEvery;
  final int tries;

  /// 0.57.2 (N): the player, the kit and the show of the last [onState] (the quiet path's restart answer reads them
  /// when the hub asks).
  PlayerState? _st;
  KitView? _kit;
  Show? _show;

  /// The film loaded (its item id) this namer works for, and what became of it. Cued and then armed
  /// is the same load; another film, or nothing loaded in between, is a new one.
  String? _load;
  bool _done = false;
  bool _busy = false;
  int _attempts = 0;
  DateTime? _quietSince, _lastAttempt;
  String? _waitSaid;

  /// The last apply: its push (`status.apply.id`), when it was asked, its broadcasts, and whether the
  /// hub has shown the push (or a broadcast restarting) since.
  int? _applyId;
  DateTime? _appliedAt;
  List<int> _restarting = const [];
  bool _sawPush = false;

  /// 0.53.1 (P21): the hall row's `[line_out]` the last apply wrote, when, and for which film: read back from
  /// `status.profile.line_out` ([_followHallLine]) until the hub has it, or [hallLineReadBack] has passed.
  LineOut? _lineWant;
  DateTime? _lineAt;
  String _lineTitle = '';

  /// This hub refused names in show mode without a rule (a firmware before U16): show mode waits.
  bool _showLocked = false;

  /// The film of the last apply (for the words when its boards refuse it in show mode).
  String _appliedTitle = '';

  /// This film load had a show-mode refusal with a rule (film, sound): tried once more, not in a loop.
  bool _showRetried = false;

  /// P11s: the operator read or confirmed the loaded film: the operator line says what happens
  /// (applied, waiting, why not) until it is said.
  bool _asked = false;

  /// A retry asked while an apply was on its way: done when it ends.
  bool _pendingRetry = false;

  /// The loaded film's planned names and their state (the Inclusia panel), after the last [onState].
  NamesPlan? planned;

  /// 0.57.4 (T): the gate of the last [onState] (null: nothing to name): the app silences the holding picture's idents
  /// when it waits for sound on Inclusia's USB (`names.gate.usb_sound`, show mode's rule 3).
  NamesDecision? gate;

  /// Per film (item id): what became of its names in this run (the pre-show checks show it).
  final results = <String, ({DateTime at, NamesResult result})>{};

  /// 0.52.1 (P19): the broadcasts this player switched off for a film ([filmOffMark] in the hub's profile.ini), as last
  /// read ([readFilmOff], or an apply); empty until then, so a broadcast that is off counts as the hall's own.
  Set<int> filmOff = const {};

  /// 0.52.1 (P19): reads [filmOff] again from the hub's profile.ini (the pre-show checks, before they run); a profile that
  /// cannot be read leaves it as it was.
  Future<Set<int>> readFilmOff() async {
    final c = control();
    if (c == null) return filmOff;
    try {
      final r = await c.readProfile('profile.ini');
      if (r.text != null) filmOff = filmOffIn(r.text!);
    } catch (_) {
      // (offline, a PIN, ...: what was known stays)
    }
    return filmOff;
  }

  void _learn(NamesResult r) {
    if (r.filmOff != null) filmOff = r.filmOff!;
  }

  /// 0.57.7 (the rehearsal of 2026-11-25 14:01: `film_names_kept_in_run` was logged and the names went all the same):
  /// the item (its id) that keeps the run's names ([inOriginalOnlyRun]): only its plan goes, on every path, also once it
  /// is loaded. Set by [keepRunNames] or by [onState] itself when the item before has ended; another item clears it.
  String? _keptInRun;

  /// 0.57.7: [itemId] starts inside a run and keeps its names ([inOriginalOnlyRun]): the namer sends its plan only.
  void keepRunNames(String itemId) {
    if (_keptInRun != itemId) log('film_names_run_kept', {'item': itemId});
    _keptInRun = itemId;
  }

  /// 0.57.7: [itemId] keeps the run's names (its plan only).
  bool keepsRunNames(String itemId) => _keptInRun == itemId;

  /// An apply is on its way.
  bool get busy => _busy;

  /// 0.42.0 (P12i): the film (item id) this namer works for now: the loaded one, else the selected or the next one.
  String? get target => _load;

  void _reset(String? load) {
    if (load != _load) {
      _asked = false;
      _pendingRetry = false;
    }
    _load = load;
    _done = false;
    _attempts = 0;
    _quietSince = null;
    _lastAttempt = null;
    _waitSaid = null;
    _showRetried = false;
  }

  /// P11s (our test of 0.26.0): the film [itemId]'s versions were read or confirmed. When it
  /// is the loaded film, its names are tried again (when nothing plays) and the operator line says
  /// what happens: applied, waiting (and for what), or why not. False when it is not the loaded film.
  bool retry(String itemId) {
    if (_load != itemId) return false;
    _asked = true;
    if (_busy) {
      _pendingRetry = true;
      return true;
    }
    _done = false;
    _attempts = 0;
    _quietSince = null;
    _lastAttempt = null;
    _waitSaid = null;
    _showRetried = false;
    log('film_names_retry_asked', {'item': itemId});
    return true;
  }

  /// [st] and [kit] now; [show] for the setting, [toStart] the loaded film's timed start (null =
  /// none), [fileSize] the film's size (read once per load by the caller).
  void onState(PlayerState st, KitView kit, {required Show show, Duration? toStart, int? Function(ShowItem item)? fileSize}) {
    _followRestart(st, kit);
    _followHallLine(kit);
    _st = st;
    _kit = kit;
    _show = show;
    final now = _now();
    // 0.40.0 (P12g, ADR-0028 point 3): with nothing loaded, the next film's plan (and names) between films.
    // 0.56.5 (D18, F31, our card of 2026-11-18): a plain selection in the list no longer sends its film's names
    // (0.42.0 sent them 3 s after a click: an operator looking through the list restarted the broadcasts each time,
    // and the listeners tuned in between films lost theirs). The names go for the film cued (loaded: Enter, GO, a
    // timed start arming it) or the next one to play (after the film played last: its end action, Next), before it
    // starts, as before.
    final next = nextFilmOf(st);
    final item = st.output == Output.film ? st.item : next;
    if (item?.id != _load) _reset(item?.id);
    // 0.57.7: the next item in a run of Original-only items after the one that just ended keeps the run's names (the
    // plan only); the item kept stays kept once loaded; any other item ends it
    final endedAt = st.ended && st.output == Output.film ? st.itemIndex : null;
    final after = endedAt != null && endedAt + 1 < show.items.length ? show.items[endedAt + 1].id : null;
    if (after != null && inOriginalOnlyRun(st, endedAt! + 1)) keepRunNames(after);
    if (_keptInRun != null && item?.id != _keptInRun && after != _keptInRun) _keptInRun = null;
    final keep = item != null && _keptInRun == item.id;
    final venue = venueOf?.call(show);
    final plan = planOf?.call(show, kit);
    final showPlan = kit.hub?.features.showPlan == true;
    if (kit.hub?.showMode != true) _showLocked = false;
    // the plan always (0.40.0): a show whose names do not follow the films still sends the plan
    final names = autoBroadcastNames(show) && !keep;
    final planOnly = !names && plan != null;
    var d = item == null
        ? null
        : decideNames(st, kit,
            auto: names || planOnly, toStart: next == null ? toStart : null, showModeLocked: _showLocked, next: next, now: now);
    // a next film waits; only a loaded one is ever given up
    if (next != null && d?.gate == NamesGate.never) d = const NamesDecision(NamesGate.idle);
    // (only while there is something to bring: never for a film done, an apply on its way or a hands-off show)
    gate = _done || _busy || (item != null && kit.configured && kitProfileHandsOff(show, rehearsal: rehearsal)) ? null : d;
    planned = plannedNames(item, kit,
        show: show,
        venue: venue,
        fileSize: item == null ? null : fileSize?.call(item),
        gate: d,
        result: item != null && _done ? results[item.id]?.result : null,
        busy: _busy,
        plan: plan,
        rehearsal: rehearsal,
        filmOff: filmOff);
    // 0.46.2 (P12s): a show that does not write Inclusia's profile skips the gate and the apply (and everything after)
    if (item != null && kit.configured && kitProfileHandsOff(show, rehearsal: rehearsal)) {
      if (!_done && !_busy) _handsOff(item, loaded: st.output == Output.film, by: kitProfileHandsOffBy(show, rehearsal: rehearsal));
      return;
    }
    if (item == null || d == null || _done || _busy) return;
    switch (d.gate) {
      case NamesGate.idle:
        _quietSince = null;
        if (_asked && !autoBroadcastNames(show) && filmNamesOf(item, fileSize: fileSize?.call(item), show: show).planned.isNotEmpty) {
          _asked = false;
          report(Msg('names.off', 'Broadcast names for ${item.displayTitle} not changed: the names do not follow the films (Settings, Inclusia).',
                  {'title': item.displayTitle}),
              ok: false);
        }
        return;
      case NamesGate.never:
        // said only when this film would have changed a name (a film that started at once, too close
        // to its timed start, ...); its second part or an intermission says nothing
        final film = filmNamesOf(item, fileSize: fileSize?.call(item), show: show);
        final hub = kit.hub;
        final due = film.ready &&
            hub?.profileJson != null &&
            (() {
              final x = namesChanges(profileFromStatus(hub!.profileJson), film,
                  venue: venue, showMode: hub.showMode, showPlan: showPlan, plan: plan, filmOff: filmOff);
              return x.changes.isNotEmpty || (x.plan?.changes ?? false);
            })();
        _finish(item, NamesResult(NamesResultKind.notApplied, why: d.why, kept: _hubNames(kit)), quietly: !due && !_asked);
        return;
      case NamesGate.wait:
        final code = d.why?.code;
        // 0.42.0 (P12i): a hub that does not answer only postpones the names (nothing played meanwhile: the player's
        // own state says so; the hub's USB is looked at again when it answers)
        if (code != 'names.gate.offline') _quietSince = null;
        if (code != null && code != _waitSaid) {
          _waitSaid = code;
          log('film_names_wait', {'item': item.id, 'title': item.displayTitle, 'why': d.why!.en, 'msg': d.why!.toJson()});
          // show mode can last: the operator hears of it (the rest passes by itself); P11s: after a read or
          // a confirm the operator hears what the names wait for
          final film = filmNamesOf(item, fileSize: fileSize?.call(item), show: show);
          if ((code == 'names.gate.show_mode' && film.ready) || (_asked && film.planned.isNotEmpty)) {
            report(
                Msg('names.waiting', 'Broadcast names for ${item.displayTitle} wait: ${d.why!.en}.',
                    {'title': item.displayTitle, 'why': d.why!.toJson()}),
                ok: false);
          }
        }
        return;
      case NamesGate.go:
        break;
    }
    _quietSince ??= now;
    final showMode = kit.hub?.showMode == true;
    final quiet = showMode ? namesShowQuietFor : namesQuietFor;
    if (now.difference(_quietSince!) < quiet) return;
    if (_lastAttempt != null && now.difference(_lastAttempt!) < retryEvery) return;
    final film = filmNamesOf(item, fileSize: fileSize?.call(item), show: show);
    // 0.40.0 (P12g): a next film that cannot bring its plan yet waits quietly: its line comes when it is loaded
    if (!film.ready && next != null) return;
    if (!film.ready) {
      // a film that cannot bring names says so when the operator could fix it (confirm, read again)
      // (0.24.0 after our kit test: a film that is not a prepared master says so too, else
      // the operator hears nothing and wonders; only an intermission or a record without names stay quiet)
      final fixable = const {'names.why.unconfirmed', 'names.why.changed', 'names.why.not_master', 'names.why.not_read'}.contains(film.why?.code);
      _finish(item, NamesResult(NamesResultKind.notApplied, why: film.why, kept: _hubNames(kit)), quietly: !fixable && !_asked);
      return;
    }
    final c = control();
    if (c == null) return;
    _busy = true;
    _attempts++;
    _lastAttempt = now;
    log('film_names_apply', {
      'item': item.id,
      'title': item.displayTitle,
      'try': _attempts,
      if (planOnly) 'plan_only': true,
      if (keep) 'kept_in_run': true,
      'slots': [for (final s in film.slots) s.toJson()],
    });
    final myLoad = _load;
    unawaited(() async {
      NamesResult r;
      try {
        Future<NamesResult> go(FilmNames f) => applyFilmNames(c, f,
            statusProfile: kit.hub?.profileJson,
            stillQuiet: () => _load == myLoad && (stillQuiet?.call() ?? true),
            showMode: showMode,
            showPlan: showPlan,
            hall: hallLanguageOf(show),
            venue: venue,
            plan: plan,
            planOnly: planOnly,
            oneBoard: kit.hub == null ? null : oneBoardOf(kit.hub!),
            presentationMs: show.sync.presentationMs,
            layout: sixteenLayoutFor(show),
            restartWhenQuiet: (q) => _quietRestart(q, item, myLoad));
        r = await _withoutIdentsIfRefused(await go(film), item, film, show, fileSize?.call(item), go);
      } catch (e) {
        r = NamesResult(NamesResultKind.notApplied, why: Msg('names.fail.error', '$e', {'error': '$e'}));
      }
      _busy = false;
      _learn(r);
      final hub = kit.hub;
      if (r.kind == NamesResultKind.applied && hub != null && boardsOffline(hub)) {
        r = NamesResult(r.kind,
            changes: r.changes, unplaced: r.unplaced, applyId: r.applyId, boardsOffline: true, showMode: r.showMode, plan: r.plan, onBoard: r.onBoard, presentationMs: r.presentationMs, onAir: r.onAir, profileOff: r.profileOff, filmOff: r.filmOff,
            layoutKept: r.layoutKept, layoutHub: r.layoutHub, layoutMoved: r.layoutMoved);
      }
      if (_load != myLoad) {
        // another film came meanwhile: an apply that went through is still logged and followed
        if (r.kind == NamesResultKind.applied) _logApplied(item, r);
        return;
      }
      if (r.kind == NamesResultKind.notApplied && _transient(r.why) && _attempts < tries) {
        log('film_names_retry', {'item': item.id, 'why': r.why?.en, 'try': _attempts});
        return;
      }
      final rule = r.showRule;
      if (rule == '') {
        // a firmware before U16 in show mode: wait for show mode to end, as before 0.26.0
        _showLocked = true;
        _quietSince = null;
        log('film_names_wait', {'item': item.id, 'title': item.displayTitle, 'why': r.why!.en, 'msg': r.why!.toJson()});
        report(Msg('names.waiting', 'Broadcast names for ${item.displayTitle} wait: ${r.why!.en}.', {'title': item.displayTitle, 'why': r.why!.toJson()}),
            ok: false);
        _waitSaid = 'names.gate.show_mode';
        return;
      }
      if ((rule == 'film' || rule == 'sound') && !_showRetried) {
        // the hub's own between-films rule: said, and tried once more when nothing plays again
        _showRetried = true;
        _quietSince = null;
        log('film_names_show_refused', {'item': item.id, 'rule': rule, 'why': r.why?.en, 'try': _attempts});
        report(Msg('names.show_wait', 'Broadcast names for ${item.displayTitle} wait: ${r.why!.en}', {'title': item.displayTitle, 'why': r.why!.toJson()}),
            ok: false);
        return;
      }
      _finish(item, r);
    }());
  }

  /// 0.51.0 (P17, the captions kit test of 2026-10-29: a replayed film played on the next film's plan): does Inclusia's
  /// live profile already have [item]'s plan and names (as [onState] would apply them)? True when nothing would change,
  /// or nothing can be brought (no hub, hands off, no ready record: then there is nothing to wait for either).
  bool hasPlanFor(ShowItem item, KitView kit, {required Show show, int? fileSize, bool namesToo = true}) {
    final hub = kit.hub;
    if (hub == null || !kit.configured || kitProfileHandsOff(show, rehearsal: rehearsal)) return true;
    final plan = planOf?.call(show, kit);
    // 0.57.4 (U): [namesToo] false: the plan alone (a run of spots keeps its names)
    final names = autoBroadcastNames(show) && namesToo;
    if (!names && plan == null) return true;
    final film = filmNamesOf(item, fileSize: fileSize, show: show);
    if (!film.ready || hub.profileJson == null) return true;
    final x = namesChanges(profileFromStatus(hub.profileJson), film,
        filmOff: filmOff,
        venue: venueOf?.call(show),
        showMode: hub.showMode,
        showPlan: hub.features.showPlan == true,
        hall: hallLanguageOf(show),
        plan: plan,
        planOnly: !names);
    return x.changes.isEmpty && !(x.plan?.changes ?? false);
  }

  /// 0.57.4 (R, the field bug of 2026-11-24 13:20:04): names the profile refuses (`names.fail.invalid`: "phone.1 and
  /// phone.3 have the same name") with channel idents laid over: once more without them, the names as 0.57.2 sent them,
  /// so the film still gets its own names; logged (`film_names_ident_fallback`). Any other result as it is.
  Future<NamesResult> _withoutIdentsIfRefused(
          NamesResult r, ShowItem item, FilmNames film, Show show, int? fileSize, Future<NamesResult> Function(FilmNames f) apply) =>
      namesWithoutIdentsIfRefused(r, item, film, show, fileSize, apply, log: log);

  /// 0.57.2 (N): Inclusia's question in the quiet path restarts more than the changed broadcasts: yes only while the
  /// show's setting is on ([namesRestartWhenQuiet]), the same film load waits, no film is loaded or playing, the player
  /// plays nothing else and Inclusia hears no sound on its USB (the state of the last [onState], read when the hub
  /// asks); every answer is logged (`film_names_restart_answer`) with its reason.
  bool _quietRestart(HubQuestion q, ShowItem item, String? myLoad) {
    final st = _st, kit = _kit, show = _show, hub = _kit?.hub;
    final loud = hub == null ? const <int>[] : usbLoudChannels(hub);
    final String why;
    if (show == null || !namesRestartWhenQuiet(show)) {
      why = 'setting_off';
    } else if (st == null || _load != myLoad) {
      why = 'other_load';
    } else if (st.output == Output.film || st.filmPlaying || st.started || !(stillQuiet?.call() ?? true)) {
      why = 'film_loaded';
    } else if (st.intermission != null || st.music != null || st.announcement != null || st.test != null) {
      why = 'player_sound';
    } else if (hub == null || kit == null || !kit.online) {
      why = 'offline';
    } else if (loud.isNotEmpty) {
      why = 'usb_sound';
    } else {
      why = 'quiet';
    }
    final yes = why == 'quiet';
    log('film_names_restart_answer', {
      'item': item.id,
      'title': item.displayTitle,
      'answer': yes ? 'yes' : 'no',
      'why': why,
      if (loud.isNotEmpty) 'usb_channels': loud,
      'impact': q.impact,
      'restarts': q.restarts,
    });
    return yes;
  }

  /// 0.51.0 (P17): brings [item]'s plan and names to Inclusia NOW, before it starts (Play, GO, PLAY NOW, a replay, an
  /// item out of order): the gate of [onState] (the quiet time, the selection's wait) is skipped, the hands-off rule and
  /// the record's readiness are not. The hub must hear "between films" meanwhile (the caller holds the now-playing
  /// report); a refusal by the hub's sound rule (the USB still carries the end of the last film) is tried again every
  /// second until [deadline]. Waits for an apply on its way (another film's) first. The result is this film's result
  /// for the pre-show checks; the namer then counts the film as done, so its load does not apply it again. Null: nothing
  /// to bring (or no time left).
  ///
  /// 0.57.7: [namesToo] false (a run that keeps its names, [keepRunNames]): the plan alone, as [hasPlanFor] checked it.
  Future<NamesResult?> prepareFor(ShowItem item, KitView kit,
      {required Show show, int? fileSize, required DateTime deadline, bool namesToo = true}) async {
    final hub = kit.hub;
    if (hub == null || !kit.configured || kitProfileHandsOff(show, rehearsal: rehearsal)) return null;
    final plan = planOf?.call(show, kit);
    final names = autoBroadcastNames(show) && namesToo && !keepsRunNames(item.id);
    if (!names && plan == null) return null;
    final film = filmNamesOf(item, fileSize: fileSize, show: show);
    if (!film.ready) return null;
    while (_busy && _now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (_busy) return null;
    final c = control();
    if (c == null) return null;
    _busy = true;
    NamesResult r;
    var tries = 0;
    try {
      while (true) {
        tries++;
        log('film_names_apply', {
          'item': item.id,
          'title': item.displayTitle,
          'try': tries,
          'before_start': true,
          if (!names) 'plan_only': true,
          'slots': [for (final s in film.slots) s.toJson()],
        });
        try {
          Future<NamesResult> go(FilmNames f) => applyFilmNames(c, f,
              statusProfile: kit.hub?.profileJson,
              showMode: hub.showMode,
              showPlan: hub.features.showPlan == true,
              hall: hallLanguageOf(show),
              venue: venueOf?.call(show),
              plan: plan,
              planOnly: !names,
              oneBoard: oneBoardOf(hub),
              presentationMs: show.sync.presentationMs,
              layout: sixteenLayoutFor(show));
          r = await _withoutIdentsIfRefused(await go(film), item, film, show, fileSize, go);
        } catch (e) {
          r = NamesResult(NamesResultKind.notApplied, why: Msg('names.fail.error', '$e', {'error': '$e'}));
        }
        final again = r.kind == NamesResultKind.notApplied && (r.showRule == 'sound' || r.showRule == 'film' || _transient(r.why));
        if (!again || !_now().add(const Duration(seconds: 1)).isBefore(deadline)) break;
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    } finally {
      _busy = false;
    }
    // this film is the namer's now: its load (the same item) does not apply it again
    if (item.id != _load) _reset(item.id);
    _done = true;
    _learn(r);
    results[item.id] = (at: _now().toUtc(), result: r);
    if (r.kind == NamesResultKind.applied) {
      _logApplied(item, r);
    } else {
      log(r.kind == NamesResultKind.same ? 'film_names_same' : 'film_names_not_applied', {
        'item': item.id,
        'title': item.displayTitle,
        'before_start': true,
        if (r.why != null) 'why': r.why!.en,
        if (r.why != null) 'msg': r.why!.toJson(),
      });
    }
    return r;
  }

  /// 0.46.2 (P12s): this film's names and plan are not written ([kitProfileHandsOff]): one log line per film load and,
  /// for the loaded film, one calm line for the operator (ok: not a warning). `retry` (a read or a confirm) says it again.
  void _handsOff(ShowItem item, {required bool loaded, String? by}) {
    _done = true;
    final why = Msg('names.plan.hands_off', "this show does not write Inclusia's profile (${handsOffWords(by)})", {'by': by});
    results[item.id] = (at: _now().toUtc(), result: NamesResult(NamesResultKind.notApplied, why: why));
    log('kit_profile_hands_off', {'item': item.id, 'title': item.displayTitle, 'why': why.en, 'loaded': loaded, 'by': by});
    if (!loaded) return;
    report(
        Msg(
            'names.hands_off',
            by == 'setting' || by == null
                ? "Inclusia's profile is not written for ${item.displayTitle}: this show is set not to (Settings, Inclusia). Its names, plan and language stay as the kit has them."
                : "Inclusia's profile is not written for ${item.displayTitle}: ${handsOffWords(by)} (Settings, Inclusia). Its names, plan and language stay as the kit has them.",
            {'title': item.displayTitle, 'by': by}),
        ok: true);
  }

  List<String> _hubNames(KitView kit) => [for (final b in kit.hub?.broadcasts ?? const <HubBroadcast>[]) if (b.enabled) b.name];

  /// No answer, BUSY, a rate limit: tried again (at most [tries] times); a refusal in words is final.
  static bool _transient(Msg? why) {
    if (!const {'names.fail.read', 'names.fail.save', 'names.fail.apply'}.contains(why?.code)) return false;
    final code = why?.args['code'];
    return code == null || code == 'BUSY' || code == 'RATE_LIMITED';
  }

  void _finish(ShowItem item, NamesResult r, {bool quietly = false}) {
    _done = true;
    results[item.id] = (at: _now().toUtc(), result: r);
    if (!quietly) _asked = false;
    if (_pendingRetry && _load == item.id) {
      // the operator read or confirmed the film while this apply ran: once more with the new record
      _pendingRetry = false;
      _done = false;
      _attempts = 0;
      _quietSince = null;
      _lastAttempt = null;
      _waitSaid = null;
      _showRetried = false;
    }
    if (r.kind == NamesResultKind.applied) {
      _logApplied(item, r);
    } else {
      log(r.kind == NamesResultKind.same ? 'film_names_same' : 'film_names_not_applied', {
        'item': item.id,
        'title': item.displayTitle,
        if (r.why != null) 'why': r.why!.en,
        if (r.why != null) 'msg': r.why!.toJson(),
        if (r.unplaced.isNotEmpty) 'unplaced': r.unplaced,
        if (quietly) 'said': false,
      });
    }
    if (quietly) return;
    report(namesMessage(item.displayTitle, r), ok: r.kind != NamesResultKind.notApplied);
  }

  void _logApplied(ShowItem item, NamesResult r) {
    _applyId = r.applyId;
    _appliedTitle = item.displayTitle;
    _restarting = [for (final c in r.changes) if (!c.phone) c.broadcast];
    // without the boards, or with phone-only streams alone, nothing restarts: nothing to follow
    _appliedAt = r.boardsOffline || _restarting.isEmpty ? null : _now();
    _sawPush = false;
    // 0.53.1 (P21): the hall row went with it: read back until the hub has it
    if (r.plan?.lineOut case final lo?) {
      _lineWant = lo;
      _lineAt = _now();
      _lineTitle = item.displayTitle;
    }
    log('film_names_applied', {
      'item': item.id,
      'title': item.displayTitle,
      'changes': [for (final c in r.changes) c.toJson()],
      if (r.unplaced.isNotEmpty) 'unplaced': r.unplaced,
      if (r.applyId != null) 'apply': r.applyId,
      if (r.boardsOffline) 'boards_offline': true,
      if (r.showMode) 'show_mode': true,
      if (r.onBoard != null) 'on_board': r.onBoard,
      if (r.presentationMs != null) 'presentation_ms_added': r.presentationMs,
    });
  }

  /// After an apply: logs when the hub's push is done and the changed broadcasts are on air again
  /// (`film_names_restarted` with the time it took: the measure on a real hub), or that a film
  /// started before (`film_names_restarting_at_start`).
  void _followRestart(PlayerState st, KitView kit) {
    final at = _appliedAt;
    if (at == null) return;
    final ms = _now().difference(at).inMilliseconds;
    if (st.filmPlaying) {
      log('film_names_restarting_at_start', {'ms': ms, 'broadcasts': _restarting});
      _appliedAt = null;
      return;
    }
    final hub = kit.hub;
    if (hub == null || !kit.online) return;
    final a = hub.apply;
    final mine = a != null && _applyId != null && a.id == _applyId;
    if (mine && hub.showMode && a.boards.any((b) => b.state == 'rejected')) {
      // an S31 firmware before s31-app's names-in-show change refuses a renamed broadcast in show mode
      // (control-api.md): the operator hears it only then (a board that takes it ends `done`)
      log('film_names_auracast_after_show', {'ms': ms, 'broadcasts': _restarting, 'boards': [for (final b in a.boards) '${b.board} ${b.state}']});
      report(
          Msg('names.auracast_after_show',
              'Broadcast names for $_appliedTitle: Inclusia is in show mode and its Auracast boards kept their old names; the phones and '
                  'the touchscreen have the new ones. The Auracast names follow when show mode is left.',
              {'title': _appliedTitle}),
          ok: false);
      _appliedAt = null;
      return;
    }
    final restarting = _restarting.any((n) => hub.broadcasts.any((b) => b.index == n && b.enabled && b.air != 'on_air'));
    if (mine || restarting) _sawPush = true;
    // 0.54.1 (P25, control-api.md "apply"): a board in `waiting` without a link is not waited for: the push is done as far
    // as the hub can do it once no board is sending ([pushRunning]); 0.54.0 waited for finished_ms, which stays 0 for good
    // with an S31 offline, and logged restart_slow after 60 s on air with the new names (bench 2026-11-11 21:49)
    final pushed = mine ? !pushRunning(hub) : (_applyId == null || (a != null && a.id > _applyId!));
    final back = !hub.onAir || !restarting;
    if (_sawPush && pushed && back) {
      final waiting = mine && !a.finished ? [for (final b in a.boards) if (b.state == 'waiting') b.board] : const <String>[];
      log('film_names_restarted', {'ms': ms, 'broadcasts': _restarting, if (waiting.isNotEmpty) 'boards_waiting': waiting});
      _appliedAt = null;
    } else if (ms > 60000) {
      log('film_names_restart_slow', {'ms': ms, 'broadcasts': _restarting, 'seen': _sawPush});
      _appliedAt = null;
    }
  }

  /// 0.53.1 (P21, control-api.md "The hall's own pair"): after an apply with the hall row, the hub's
  /// `status.profile.line_out` must equal what was written. Logged `hall_line_taken` when it does; when it still differs
  /// [hallLineReadBack] later (a snapshot from before the apply is not a refusal), one calm operator line with the hub's
  /// own words (`status.line_out.text`): the hall's speakers play that until the next film. A hub that does not write the
  /// field (older firmware, api_sim without `--hall`) is only logged (`hall_line_not_read_back`).
  void _followHallLine(KitView kit) {
    final want = _lineWant, at = _lineAt;
    if (want == null || at == null) return;
    final hub = kit.hub;
    if (hub == null || !kit.online) return;
    final ms = _now().difference(at).inMilliseconds;
    final got = hub.profile.lineOut;
    if (got != null && want.playsSame(got)) {
      log('hall_line_taken', {'ms': ms, 'title': _lineTitle, 'line_out': got.toJson()});
      _lineWant = null;
      return;
    }
    if (ms < hallLineReadBack.inMilliseconds) return;
    _lineWant = null;
    if (got == null) {
      log('hall_line_not_read_back', {'ms': ms, 'title': _lineTitle, 'wrote': want.toJson()});
      return;
    }
    final plays = hub.lineOut?.words ?? '${lineOutText(got)}.';
    log('hall_line_not_taken', {'ms': ms, 'title': _lineTitle, 'wrote': want.toJson(), 'profile': got.toJson(), 'plays': plays});
    report(
        Msg(
            'names.hall_line_not_taken',
            "The hall's speakers for $_lineTitle: Inclusia did not take the film's hall row (${lineOutText(want)}). Inclusia says: "
                '$plays',
            {'title': _lineTitle, 'wrote': want.toJson(), 'profile': got.toJson(), 'plays': plays, 'line': hub.lineOut?.toJson()}),
        ok: false);
  }
}

/// 0.53.1 (P21): how long after an apply with the hall row `status.profile.line_out` may still differ (the snapshot
/// in hand can be from before it; snapshots come about once a second).
const hallLineReadBack = Duration(seconds: 5);
