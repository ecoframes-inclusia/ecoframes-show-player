// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// What the Show Player proposes for a film when it is added (P11l, the design notes of the player "Film sound
/// and subtitles"), from media's recogniser and prepare_film's tracks.json:
///
/// - the four broadcasts (INT, EL, AD, KIDS): what each carries (role, language), how sure, the
///   reasons and conflicts, and a proposed name for the show profile. A master made by prepare_film
///   carries them in its one audio track; an unprepared film's tracks are planned as prepare_film
///   -Auto would (and the player plays the original's track until a master is made);
/// - the subtitle choice: none, or one of the film's tracks or subtitle files (full, SDH, forced),
///   proposed from the film's language and the hall's.
///
/// Nothing is routed or shown silently: a proposal is applied by itself only where it is sure, the
/// operator confirms the rest in the Sound and subtitles dialog, and the pre-show checks name every
/// film not confirmed. The choice is kept in the item's `film_tracks` (an addition to the show
/// file; older files open as before) and the hall's language in the show's `hall_language`.
library;

import 'dart:io';

import '../kit/show_profile.dart';
import '../show/show.dart';
import '../show/show_editing.dart' show deleteKey, resolveShowPath, showRelativePath;
import '../subtitles/embedded.dart';
import 'festival_plan.dart';
import 'live_audio.dart';
import 'stereo_plan.dart';
import 'master_tracks.dart';
import 'recogniser.dart';
import 'subtitle_text.dart';
import 'track_names.dart';
import 'track_plan.dart';
import 'track_rules.dart';

/// The hall's language when the show names none: the festival plays in Greece.
const defaultHallLanguage = 'ell';

/// The show file's key of the USB layout on the 8-channel card (P11q, ADR-0019 point 3): `pairs`
/// (four stereo pairs, the default) or `mono8` (eight mono versions: the four Auracast broadcasts on
/// USB 1..4, up to four phone-only streams on USB 5..8). The 4-channel card is always `mono4`.
const usbLayoutKey = 'usb_layout';

/// The USB layout the show's films are planned for: `mono4` on the 4-channel card, else the show's
/// `usb_layout` (`mono8`) or `pairs`. Inclusia's profile must route the same way (the pre-show checks
/// compare: Profiles > Mono 8 layout).
///
/// 0.54.0 (P24): on the 16-channel card the show's [HallPairWay] chooses: `hall16` (the hall's pair shared with Auracast
/// 1), `hall16c` (the pair and a mono copy for Auracast 1) or `mono16` (no pair of the hall's own, 0.53.0).
String usbLayoutOf(Show show) => show.audio.channels == 16
    ? hallPairWayOf(show).layout
    : show.audio.channels != 8
        ? 'mono4'
        : (show.extra[usbLayoutKey] == 'mono8' ? 'mono8' : 'pairs');

/// 0.54.0 (P24, our cards of 2026-11-09): how the hall's speakers get the film's Original on the 16-channel card
/// (Settings, Inclusia, "The hall's line out"; the show file's `hall_line_out.pair`).
enum HallPairWay {
  /// USB 1+2 = the Original in stereo, once: the hall's line out plays it, and Auracast broadcast 1 reads the same pair as
  /// its mono mix (ADR-0036 rule 3); the other versions from USB 3: 15 versions. The layout (ADR-0036 point 6, main
  /// daf2ad92: "The hall's own pair is shared, not copied"), the default.
  shared('shared', 'hall16'),

  /// USB 1+2 = the Original in stereo for the hall, and the Original once more in mono on USB 3 for Auracast broadcast 1;
  /// the other versions from USB 4: 14 versions. The only copy ADR-0036 allows, the fallback until the test bench has passed
  /// the shared pair ([hallPairSharedTested]).
  copy('copy', 'hall16c'),

  /// No pair of the hall's own: the line out plays Auracast broadcast 1's channel (the Original in mono on USB 1), 16
  /// versions (0.53.0).
  none('none', 'mono16');

  const HallPairWay(this.json, this.layout);

  final String json;

  /// The USB layout it plays ([usbLayouts]).
  final String layout;

  static HallPairWay? of(Object? v) => values.where((w) => w.json == v).firstOrNull;
}

/// 0.54.0 (P24): the test bench has passed the shared hall pair (Auracast broadcast 1 reading USB 1+2 as its mono mix; ADR-0036
/// point 6: "The bench tests it before a show uses it; until then the copy stays as the fallback"). While false, the
/// Settings say so in one line and offer the copy as the fallback; the default is the shared pair either way (2026-11-09,
/// after the ADR).
const hallPairSharedTested = false;

/// 0.54.0 (P24): the default way when the show file does not choose: the shared pair (ADR-0036 point 6).
const hallPairDefault = HallPairWay.shared;

/// 0.54.0 (P24): the show file's object of the hall's line out (film_names.dart's `hallLineKey`) and its key of the way.
const hallLineOutKey = 'hall_line_out', hallPairKey = 'pair';

/// 0.54.0 (P24): the show's [HallPairWay] (the 16-channel card's layout): its setting, else [hallPairByFilms] (a show
/// made before 0.54.0 keeps its films playing), else [hallPairDefault].
HallPairWay hallPairWayOf(Show show) {
  final v = show.extra[hallLineOutKey];
  return (v is Map ? HallPairWay.of(v[hallPairKey]) : null) ?? hallPairByFilms(show) ?? hallPairDefault;
}

/// 0.54.0 (P24): a show without the setting whose films were made for sixteen mono versions (0.53.x: a live record of
/// `mono16`) keeps that layout ([HallPairWay.none]) until the operator chooses: with the new default those films would
/// play one track until each is confirmed again. Null: no such film.
HallPairWay? hallPairByFilms(Show show) =>
    show.audio.channels == 16 && show.items.any((it) => !it.isIntermission && FilmTracksRecord.of(it)?.live?.usbLayout == 'mono16')
        ? HallPairWay.none
        : null;

/// The show file's key of the names' settings (0.27.0, P11s, ADR-0022): `{"venue": "Aegean",
/// "festival_language": "eng"}`; absent = the rules' (Cinema, Greek).
const namesKey = 'names';

/// The festival languages the Settings offer: the rules 1.4's packs (role words of their own).
const festivalLanguages = ['ell', 'eng', 'spa', 'fra', 'deu', 'ita', 'por'];

/// The show's venue for the Broadcast Names as typed (null: the rules' "Cinema").
String? showVenueOf(Show show) {
  final n = show.extra[namesKey];
  final v = n is Map ? n['venue'] : null;
  return v is String && v.trim().isNotEmpty ? v.trim() : null;
}

/// The show's festival language (ISO 639-2/T) for program info a version's own language has no
/// words for (null: the rules', Greek).
String? festivalLanguageOf(Show show) {
  final n = show.extra[namesKey];
  final v = n is Map ? n['festival_language'] : null;
  return v is String && RegExp(r'^[a-z]{3}$').hasMatch(v) ? v : null;
}

/// The show's `hall_language` (ISO 639-2/T), else [defaultHallLanguage].
String hallLanguageOf(Show show) {
  final v = show.extra['hall_language'];
  return v is String && RegExp(r'^[a-z]{3}$').hasMatch(v) ? v : defaultHallLanguage;
}

/// One broadcast as proposed (or as the master carries it).
class BroadcastProposal {
  BroadcastProposal({
    required this.slot,
    required this.usb,
    required this.status,
    this.role,
    this.language,
    this.stream,
    this.trackLabel,
    this.confidence,
    this.how,
    this.reasons = const [],
    this.conflicts = const [],
    this.name,
    this.refusal,
    this.trackTitle,
    this.channel,
    this.n = 0,
    this.auracast = true,
    this.phone,
  });

  final String slot;
  final List<int> usb;

  /// P11q: its position 1..8 in the plan (0 when not known), whether it is an Auracast broadcast and,
  /// a phone-only version (ADR-0019), the profile's [phone.N].
  final int n;
  final bool auracast;
  final int? phone;

  /// P11p: one channel of a cinema track (7 HI, 8 VI-N) as this broadcast's version, else null.
  final int? channel;

  /// P11o: the title the version's track has in the film (a master: its source track's), or null.
  final String? trackTitle;

  /// ok, fallback, proposal, guess, conflict, missing (the recogniser's words); for a master `ok`
  /// when prepare_film decided it.
  final String status;
  final String? role;
  final String? language;

  /// An unprepared film: its audio stream (from 0) for this broadcast; a master: null.
  final int? stream;
  final String? trackLabel;
  final double? confidence;

  /// How it was decided (prepare_film's words for a master: ok, operator, proposal accepted,
  /// fallback, filled from INT).
  final String? how;
  final List<String> reasons;
  final List<String> conflicts;

  /// The proposed broadcast name for the show profile.
  final BroadcastName? name;

  /// What the operator must decide (prepare_film's words).
  final String? refusal;

  /// Decided without the operator (sure, or a fallback the rules allow).
  bool get decided => status == 'ok' || status == 'fallback';

  Map<String, Object?> toJson() => {
        'slot': slot,
        'usb': usb,
        'role': role,
        'language': language,
        'stream': stream,
        if (channel != null) 'channel': channel,
        'status': status,
        if (how != null) 'how': how,
        if (trackTitle != null) 'track_title': trackTitle,
        if (!auracast) 'auracast': false,
        if (phone != null) 'phone': phone,
        if (name != null) ...name!.toRecordJson(),
      };
}

/// One subtitle choice the operator can make for a film.
class SubtitleOption {
  SubtitleOption({
    required this.source,
    required this.kind,
    required this.status,
    required this.label,
    this.stream,
    this.path,
    this.language,
    this.title,
    this.flags = const [],
    this.codec,
    this.confidence = 0,
    this.languageConfidence = 1,
    this.reasons = const [],
    this.conflicts = const [],
    this.embedded,
    this.textCandidates = const [],
  });

  factory SubtitleOption.of(RecognisedTrack t, {EmbeddedSub? embedded}) => SubtitleOption(
        source: t.source == 'embedded' ? 'embedded' : 'file',
        kind: t.kind,
        status: t.status,
        label: t.label,
        stream: t.source == 'embedded' ? t.stream : null,
        path: t.source == 'embedded' ? null : t.file,
        language: t.language,
        title: t.title,
        flags: t.flags,
        codec: t.codec,
        confidence: t.confidence,
        languageConfidence: t.languageConfidence,
        reasons: [...t.reasons, ...t.languageReasons],
        conflicts: t.conflicts,
        embedded: embedded,
        textCandidates: _checkCandidates(t),
      );

  /// Rules 1.9: the text's top languages with their scores when its language is to be checked (the
  /// operator is asked with them); empty otherwise.
  static List<(String, double)> _checkCandidates(RecognisedTrack t) {
    final d = t.textLanguage;
    if (d == null || d['level'] != 'check' || t.language != null) return const [];
    return [
      for (final c in ((d['candidates'] as List?) ?? const []).cast<Map<String, Object?>>())
        if (c['language'] is String) (c['language']! as String, (c['score'] as num? ?? 0).toDouble()),
    ];
  }

  /// `embedded` (a track inside the film) or `file`.
  final String source;

  /// full, sdh or forced.
  final String kind;
  final String status;
  final String label;

  /// Its place among the film's subtitle tracks (embedded).
  final int? stream;

  /// The file (absolute).
  final String? path;
  final String? language;
  final String? title;
  final List<String> flags;
  final String? codec;
  final double confidence;

  /// How sure its language is (a MOV file's `eng` alone: a guess).
  final double languageConfidence;
  final List<String> reasons;
  final List<String> conflicts;

  /// Rules 1.9: the text's candidate languages (code, score 0..1) when the text alone cannot tell.
  final List<(String, double)> textCandidates;

  /// The show file's key of the track (embedded): from mpv's track list when it was read (the
  /// engine finds tracks by it), else from the tags.
  final EmbeddedSub? embedded;

  bool get picture => pictureSubCodecs.contains(codec);
  /// Its kind sure, and its language at least probable (0.5, tracks_rules.json "likely").
  bool get sure => status == 'sure' && (language == null || languageConfidence >= 0.5);

  /// A stable id among a film's options.
  String get id => source == 'embedded' ? 'embedded:$stream' : 'file:${path!.toLowerCase()}';

  EmbeddedSub get embeddedKey =>
      embedded ?? EmbeddedSub(index: stream!, lang: language, title: title, codec: codec);
}

/// A film's proposal.
class FilmTracksProposal {
  FilmTracksProposal({
    required this.film,
    required this.readBy,
    required this.isMaster,
    required this.channels,
    required this.broadcasts,
    required this.subtitles,
    required this.hallLanguage,
    this.recognition,
    this.master,
    this.rules,
    this.filmLanguage,
    this.proposedAid,
    this.proposedSubtitle,
    this.subtitleSure = false,
    this.subtitleWhyCode = SubtitleWhy.languageUnknown,
    this.subtitleWhy = '',
    this.notes = const [],
    this.conflicts = const [],
    this.unplaced = const [],
    this.audioCount = 0,
    this.phones = const [],
    this.usbLayout = 'pairs',
    this.remux,
  });

  final String film;

  /// Rules 1.3: prepare_film's remux by stream copy (its tracks.json): an unprepared film whose
  /// versions are its own tracks, in the plan's order with clean tags, played by the live mapping.
  final MasterTracks? remux;

  /// P11q: the phone-only versions (positions 5..8 of a mono8 plan or master; ADR-0019), after the
  /// four [broadcasts].
  final List<BroadcastProposal> phones;

  /// pairs, mono8 or mono4: the layout the plan (or the master) is for.
  final String usbLayout;

  /// The Auracast broadcasts, then the phone-only versions.
  List<BroadcastProposal> get versions => [...broadcasts, ...phones];

  /// ffprobe, mpv (and `+tracks.json` for a master).
  final String readBy;
  final bool isMaster;
  final int channels;
  final List<BroadcastProposal> broadcasts;
  final List<SubtitleOption> subtitles;
  final String hallLanguage;
  final FilmRecognition? recognition;
  final MasterTracks? master;
  final String? rules;

  /// The original version's language (what the hall hears); null = not known.
  final String? filmLanguage;

  /// An unprepared film: the audio track to play (mpv's `aid`, from 1) when the original is sure.
  final int? proposedAid;

  /// The proposed subtitle; null = none.
  final SubtitleOption? proposedSubtitle;

  /// The proposal is sure enough to be applied without the operator (it is still shown).
  final bool subtitleSure;
  final SubtitleWhy subtitleWhyCode;

  /// [subtitleWhyCode] in English.
  final String subtitleWhy;
  final List<String> notes;
  final List<String> conflicts;

  /// Versions no broadcast carries.
  final List<String> unplaced;
  final int audioCount;

  /// The same proposal with [more] notes (a tracks.json that could not be read, ...).
  FilmTracksProposal withNotes(List<String> more) => FilmTracksProposal(
        film: film,
        readBy: readBy,
        isMaster: isMaster,
        channels: channels,
        broadcasts: broadcasts,
        subtitles: subtitles,
        hallLanguage: hallLanguage,
        recognition: recognition,
        master: master,
        rules: rules,
        filmLanguage: filmLanguage,
        proposedAid: proposedAid,
        proposedSubtitle: proposedSubtitle,
        subtitleSure: subtitleSure,
        subtitleWhyCode: subtitleWhyCode,
        subtitleWhy: subtitleWhy,
        notes: [...notes, ...more],
        conflicts: conflicts,
        unplaced: unplaced,
        audioCount: audioCount,
        phones: phones,
        usbLayout: usbLayout,
        remux: remux,
      );

  /// Every broadcast decided and no conflict: the operator only confirms.
  bool get allDecided => broadcasts.every((b) => b.decided) && conflicts.isEmpty;

  /// For an unprepared film with more than one audio track: the prepare_film command that makes a
  /// master with these broadcasts ([streams]: the operator's choice per slot, stream from 0).
  String? prepareCommand({Map<String, int?> streams = const {}}) {
    if (isMaster || audioCount < 2) return null;
    final b = StringBuffer('.\\tools\\media\\prepare_film.ps1 -Film "$film" -Auto');
    for (final s in slotNames) {
      final v = streams.containsKey(s) ? streams[s] : null;
      if (v != null) b.write(' ${slotOption[s]} $v');
    }
    if (channels == 8) b.write(' -Channels 8');
    if (usbLayout == 'mono8') b.write(' -Layout mono8');
    return b.toString();
  }
}

/// P11o (U16; our request of 2026-10-05, we: "aren't the channel names provided by the
/// file?"): the program info a broadcast gets, [name] with only its program info chosen. The Broadcast
/// Name stays the rules' short Latin one (32 bytes, small receiver screens); the program info (63
/// bytes, shown on phones, Greek fine) is the track's own title when it says something
/// ([TrackRules.usableTitle]: "Ελληνικά - μεταγλώττιση", "Audio description"), else in a Greek hall
/// the rules' Greek label (`el`: the hub's default profile speaks Greek too), else the rules' English
/// program info. A broadcast without a version of its own ([filled]: it carries the original) says
/// so: "Πρωτότυπη εκδοχή (χωρίς δική της)" in a Greek hall, tracks.py's "Original version (no
/// own version)" else.
///
/// Rules 1.4 (ADR-0022): a name made from the version's language already has its program info (the
/// track's title, its own words, or the festival's): it is kept as it is.
BroadcastName? programInfoFor(BroadcastName? name, String? trackTitle, TrackRules rules,
    {required String hall, bool filled = false, BroadcastName? intName}) {
  if (name == null) return null;
  if (name.named14) return name;
  final greek = hall == 'ell';
  if (filled) {
    if (!greek) return name;
    final el = (intName?.el ?? '').isNotEmpty ? intName!.el : (name.el.isNotEmpty ? name.el : 'Πρωτότυπη εκδοχή');
    return name.copyWith(programInfo: utf8Prefix('$el (χωρίς δική της)', programInfoMaxBytes));
  }
  final own = rules.usableTitle(trackTitle);
  if (own != null) return name.copyWith(programInfo: utf8Prefix(own, programInfoMaxBytes));
  if (greek && name.el.isNotEmpty) return name.copyWith(programInfo: utf8Prefix(name.el, programInfoMaxBytes));
  return name;
}

/// The subtitle proposal for a film in [filmLanguage] shown in a hall that reads [hall]:
///
/// - the film is in the hall's language: its forced subtitles in that language (the parts in other
///   languages), else none;
/// - another language (the hall hears the original, ADR-0016's audience reads [hall]): full
///   subtitles in the hall's language, else SDH in it, else forced ones in it, else the film's
///   forced subtitles in its own language (forced subtitles belong on screen whenever the audience
///   hears the original), else none;
/// - the film's language unknown: none, and the operator decides.
///
/// Among equal candidates: a sure one, then a track inside the film, then the first. Returns the
/// option (null = none), whether it can be applied without the operator, and why.
(SubtitleOption?, bool, SubtitleWhy) proposeSubtitle(List<SubtitleOption> options, String? filmLanguage, String hall, TrackRules rules) {
  SubtitleOption? pick(String kind, String? lang) {
    final c = [for (final o in options) if (o.kind == kind && o.language == lang && o.conflicts.isEmpty) o];
    if (c.isEmpty) return null;
    final idx = [for (var i = 0; i < c.length; i++) i];
    idx.sort((a, b) {
      int key(SubtitleOption o) => (o.sure ? 0 : 2) + (o.source == 'embedded' ? 0 : 1);
      final k = key(c[a]).compareTo(key(c[b]));
      return k != 0 ? k : a.compareTo(b);
    });
    return c[idx.first];
  }

  if (filmLanguage == null) return (null, false, SubtitleWhy.languageUnknown);
  if (filmLanguage == hall) {
    final f = pick('forced', hall);
    if (f != null) return (f, f.sure, SubtitleWhy.hallForced);
    return (null, true, SubtitleWhy.hallNone);
  }
  for (final (kind, why) in [('full', SubtitleWhy.full), ('sdh', SubtitleWhy.sdh), ('forced', SubtitleWhy.forcedHall)]) {
    final o = pick(kind, hall);
    if (o != null) return (o, o.sure, why);
  }
  final own = pick('forced', filmLanguage);
  if (own != null) return (own, own.sure, SubtitleWhy.forcedOwn);
  return (null, false, SubtitleWhy.noneForeign);
}

/// Why the subtitle proposal is what it is.
enum SubtitleWhy {
  /// The film's language is not known: the operator chooses.
  languageUnknown,

  /// The film is in the hall's language: its forced subtitles in it (the parts in other languages).
  hallForced,

  /// The film is in the hall's language and has no forced subtitles in it: none.
  hallNone,

  /// Another language: full subtitles in the hall's language.
  full,

  /// Another language, no full ones in the hall's language: SDH in it.
  sdh,

  /// Another language, only forced ones in the hall's language.
  forcedHall,

  /// No subtitles in the hall's language: the film's forced ones in its own language (the hall
  /// hears the original).
  forcedOwn,

  /// Another language and no subtitles in the hall's language: none.
  noneForeign;

  /// In English, for logs and the core's messages.
  String en(String? film, String hall, TrackRules rules) {
    final h = rules.nameEn(hall), f = rules.nameEn(film);
    return switch (this) {
      languageUnknown => "the film's language is not known: choose the subtitles",
      hallForced => 'the film is in $h: its forced $h subtitles for the parts in other languages',
      hallNone => 'the film is in $h: no subtitles',
      full => 'the film is in $f: full $h subtitles',
      sdh => 'the film is in $f and has no full $h subtitles: the $h SDH ones',
      forcedHall => 'the film is in $f and has only forced $h subtitles',
      forcedOwn => "no $h subtitles: the film's forced $f subtitles (the hall hears the original)",
      noneForeign => 'the film is in $f and has no $h subtitles',
    };
  }
}

/// 0.57.1 (L): the track that plays as the film's sound when none of [streams] (the film's own audio tracks) is the
/// original: the default one, else the first; null when there is an original or no audio.
RecognisedTrack? dubsOnlyIntTrack(List<RecognisedTrack> streams) {
  if (streams.isEmpty || streams.any((t) => t.role == 'original')) return null;
  return streams.where((t) => t.flags.contains('default')).firstOrNull ?? streams.first;
}

/// 0.57.1 (L): the name of the only dub on INT: the plan's own name with the original's role word when the rules name
/// `<CODE> - <ROLE>` (EL - DUB -> EL - ORIG; its program info, the track's title, kept); else the original's name.
BroadcastName _asOriginalName(BroadcastName? planned, RecognisedTrack t, TrackRules rules) {
  if (planned != null && planned.name == roledNameOf(t.role, t.language, rules)) {
    return planned.copyWith(name: roledNameOf('original', t.language, rules));
  }
  return planned ?? broadcastFor('original', t.language, rules);
}

/// The proposal for [film] from its recognition [res] and (a master) its [master] tracks.json;
/// [mpvSubs] = the film's subtitle tracks as mpv reads them (the show file's keys), [channels] =
/// the show's card (4 or 8), [layout] = the show's USB layout ([usbLayoutOf]; null = the card's
/// default).
///
/// 0.27.0 (P11s): [venue] and [festival] = the show's names settings (ADR-0022; null: the rules'); a
/// tracks.json of prepare_film's remux ([MasterTracks.isRemux]) is never read as a master: the remux
/// is planned as an unprepared film and plays live.
FilmTracksProposal buildProposal(String film, FilmRecognition res, TrackRules rules,
    {MasterTracks? master,
    List<FilmSubTrack>? mpvSubs,
    int channels = 8,
    String hall = defaultHallLanguage,
    String? layout,
    String? venue,
    String? festival}) {
  final notes = <String>[...res.notes];
  final remux = master != null && master.isRemux ? master : null;
  if (remux != null) master = null;
  // the show's venue in front of a 1.4 name's code (a master's names were made with prepare_film's)
  BroadcastName? named(BroadcastName? n) {
    if (n == null || venue == null) return n;
    final v = renameForVenue(n, venue, rules);
    return v == null ? n : n.copyWith(name: v);
  }

  final phones = <BroadcastProposal>[];
  var usbLayout = usbLayoutFor(channels, layout);
  final conflicts = <String>[...res.conflicts];
  final broadcasts = <BroadcastProposal>[];
  int? aid;
  String? filmLang;
  var isMaster = false;
  final unplaced = <String>[];
  // 0.51.0 (P17): the file's own audio streams; rules 1.11 reads a master's channel map in its title as versions too
  // (tracks.py layout_split: those entries have a layout slot), which are no streams of the file
  final streams = [for (final t in res.audio) if (t.layoutSlot == null) t];
  final title0 = streams.length == 1 ? streams.single.title ?? '' : '';
  // prepare_film's channel map in the title: "USB 1+2 ..." (stereo pairs, 4 channels "USB 1 ..."), or
  // "MONO8: ..." (rules 1.2: eight mono versions, never to be read as stereo pairs).
  // P11w: "MONO16: ..." for the 16-channel card's master (ADR-0020), read as mono8's
  final mono8Title = title0.startsWith('MONO8:') || title0.startsWith('MONO16:');
  final monoLayout = (streams.isNotEmpty ? streams.first.channels : null) == 16 ? 'mono16' : 'mono8';
  final masterTitle = title0.startsWith('USB 1') || mono8Title;
  if (master != null) {
    isMaster = true;
    aid = 1;
    for (final s in master.slots) {
      broadcasts.add(BroadcastProposal(
        slot: s.slot,
        usb: s.usb,
        status: s.how != null ? 'ok' : (s.status == 'ok' ? 'missing' : s.status),
        role: s.role,
        language: s.language,
        trackLabel: s.trackLabel,
        confidence: s.confidence,
        how: s.how,
        reasons: [
          ...s.reasons,
          if (s.stemOver != null) 'the describer\'s voice mixed over the original by prepare_film',
        ],
        name: programInfoFor(named(s.broadcast), s.trackTitle, rules, hall: hall, filled: s.how == 'filled from INT', intName: master.slot('INT')?.broadcast),
        refusal: s.refusal,
        trackTitle: s.trackTitle,
      ));
    }
    // P11q: a mono8 master's phone-only versions (positions 5..8), named as the broadcasts are
    // 0.41.0 (P12h): a mono16 master of rules 1.3+ marks versions 1..8 Auracast (tracks.py); Inclusia has four
    // broadcasts ([hubBroadcastsMost]): versions 5.. go to the phones only, as the hub's profile routes them
    for (final s in master.versions.where((v) => !v.auracast || v.n > hubBroadcastsMost)) {
      phones.add(BroadcastProposal(
        slot: s.slot,
        usb: s.usb,
        status: s.how != null ? 'ok' : (s.status == 'ok' ? 'missing' : s.status),
        role: s.role,
        language: s.language,
        trackLabel: s.trackLabel,
        confidence: s.confidence,
        how: s.how,
        reasons: [...s.reasons, if (s.stemOver != null) 'the describer\'s voice mixed over the original by prepare_film'],
        name: programInfoFor(named(s.broadcast), s.trackTitle, rules, hall: hall),
        refusal: s.refusal,
        trackTitle: s.trackTitle,
        n: s.n,
        auracast: false,
        // the hub's [phone.N] after its four broadcasts (tracks.py numbers them after its own Auracast count)
        phone: s.n > hubBroadcastsMost ? s.n - hubBroadcastsMost : s.phone,
      ));
    }
    usbLayout = master.layout;
    filmLang = master.slot('INT')?.language;
    unplaced.addAll(master.unplaced);
    conflicts.addAll(master.conflicts);
    notes.addAll(master.problems);
    final a = streams;
    if (a.length != 1 || (a.single.channels ?? 0) != master.channels) {
      conflicts.add('${MasterTracks.baseNameOf(master.path)} describes a master with one ${master.channels}-channel audio track; '
          'this film has ${a.length} audio track${a.length == 1 ? ' of ${a.single.channels} channels' : 's'}: was it made again?');
    }
    if (master.channels != channels) {
      notes.add('the master has ${master.channels} channels and the show\'s card $channels');
    }
  } else if (masterTitle) {
    isMaster = true;
    aid = 1;
    for (final s in slotNames) {
      broadcasts.add(BroadcastProposal(
        slot: s,
        usb: mono8Title ? [slotNames.indexOf(s) + 1] : slotUsb[(streams.single.channels ?? 8) >= 8 ? 8 : 4]![s]!,
        status: 'guess',
        role: slotRole[s],
        reasons: const ['a master made by prepare_film (the channel map in its title) without its tracks.json'],
        name: BroadcastName(name: 'Cinema ${slotNameWord(s)}'),
      ));
    }
    usbLayout = mono8Title ? monoLayout : ((streams.single.channels ?? 8) >= 8 ? 'pairs' : 'mono4');
    notes.add('made by prepare_film, but its .tracks.json is not next to it: the versions\' languages are not known; '
        'copy the tracks.json next to the film, or check the names');
  } else {
    // 0.57.1 (L, PaperKite_2024 and RoseLeaf_2022: one Greek dub, no original): with no original among the film's own
    // audio tracks, its default track (else the first) takes position 1 (INT) and plays as the film's sound
    // (only when the usual plan has no INT, the case that threw "Bad state: No element")
    TrackPlan planWith(Map<String, TrackPin> pins) => makePlan(res, rules,
        channels: channels, hall: hall, layout: usbLayout, venue: venue, festival: festival, auracastMost: hubBroadcastsMost, overrides: pins);
    var plan = planWith(const {});
    final onlyDubs = plan.slot('INT') == null ? dubsOnlyIntTrack(streams) : null;
    if (onlyDubs != null) {
      plan = planWith({'INT': (input: onlyDubs.input ?? 0, stream: onlyDubs.stream, channel: onlyDubs.channel)});
      notes.add('only a dub (${onlyDubs.label}, ${onlyDubs.language ?? '?'}), no original: it plays as the film\'s sound on '
          'position 1 (INT), named as the original in its language');
    }
    usbLayout = plan.usbLayout;
    for (final s in plan.versions.where((v) => !v.auracast)) {
      // P11q: the phone-only versions the priority list places (only decided ones, mono8)
      final t = s.track;
      phones.add(BroadcastProposal(
        slot: s.slot,
        usb: s.usb,
        status: s.status,
        role: t?.role,
        language: t?.language,
        stream: t?.stream,
        channel: t?.channel,
        trackLabel: t?.label,
        confidence: t?.confidence,
        how: s.use?.how,
        reasons: [...s.reasons],
        conflicts: t?.conflicts ?? const [],
        name: programInfoFor(s.broadcast ?? (t != null ? broadcastFor(t.role, t.language, rules) : null), t?.title, rules, hall: hall),
        refusal: s.refusal,
        trackTitle: t?.title,
        n: s.n,
        auracast: false,
        phone: s.phone,
      ));
    }
    for (final s in plan.slots) {
      // 0.57.1 (L): the only dub on INT is named as the original in its language (EL - ORIG, the 11-15 records)
      final asOriginal = onlyDubs != null && s.slot == 'INT' && s.track?.key == onlyDubs.key;
      broadcasts.add(BroadcastProposal(
        slot: s.slot,
        usb: s.usb,
        status: s.status,
        role: s.track?.role ?? (s.status == 'missing' ? null : slotRole[s.slot]),
        language: s.track?.language,
        stream: s.track?.stream,
        channel: s.track?.channel,
        trackLabel: s.track?.label,
        confidence: s.track?.confidence,
        how: s.use?.how,
        reasons: [...s.reasons],
        conflicts: s.track?.conflicts ?? const [],
        name: programInfoFor(
            asOriginal
                ? _asOriginalName(s.broadcast, s.track!, rules)
                : s.broadcast ?? (s.track != null ? broadcastFor(s.track!.role != 'unknown' ? s.track!.role : slotRole[s.slot]!, s.track!.language, rules) : null),
            s.track?.title,
            rules,
            hall: hall,
            filled: s.use?.how == 'filled from INT'),
        refusal: s.refusal,
        trackTitle: s.track?.title,
      ));
    }
    // (0.57.1 L: never throws; no INT leaves the film's audio track and language to mpv)
    final int0 = plan.slot('INT');
    if (int0 != null && int0.decided && int0.status == 'ok') aid = int0.use!.stream + 1;
    final t0 = int0?.track;
    if (t0 != null && t0.status != 'conflict' && t0.confidence >= rules.likely && t0.languageConfidence >= rules.likely) filmLang = t0.language;
    unplaced.addAll([
      for (final (i, u) in plan.unplaced.indexed) '${u.label} (${u.role}, ${u.language ?? '?'}): ${plan.unplacedReasons[i]}',
    ]);
    if (remux != null) {
      notes.add(_remuxNote(remux, plan));
    } else if (streams.length > 1) {
      notes.add('not a master: the player plays one audio track of it on the first broadcast; '
          'make a master with prepare_film so each broadcast carries its own version');
    }
  }
  final subs = [
    for (final t in res.subtitles)
      SubtitleOption.of(t,
          embedded: t.source == 'embedded' && mpvSubs != null && mpvSubs.length == res.subtitles.where((s) => s.source == 'embedded').length
              ? EmbeddedSub.of(mpvSubs[t.stream])
              : null),
  ];
  if (master != null) {
    final emb = [for (final s in subs) if (s.source == 'embedded') s];
    for (final m in master.subs) {
      if (m.masterStream >= emb.length) {
        notes.add('the tracks.json lists subtitle track ${m.masterStream + 1}, the master has ${emb.length}');
        break;
      }
      final e = emb[m.masterStream];
      if (e.language != m.language || e.kind != m.kind) {
        notes.add('subtitle ${m.masterStream + 1}: the tracks.json says ${m.language ?? '?'} ${m.kind}, the master ${e.language ?? '?'} ${e.kind}');
      }
    }
  }
  final (sub, sure, whyCode) = proposeSubtitle(subs, filmLang, hall, rules);
  return FilmTracksProposal(
    film: film,
    readBy: master != null ? '${res.source}+tracks.json' : res.source,
    isMaster: isMaster,
    channels: master?.channels ?? channels,
    broadcasts: broadcasts,
    subtitles: subs,
    hallLanguage: hall,
    recognition: res,
    master: master,
    rules: rules.version,
    filmLanguage: filmLang,
    proposedAid: aid,
    proposedSubtitle: sub,
    subtitleSure: sure && (master != null ? broadcasts.isNotEmpty && broadcasts.first.decided : true),
    subtitleWhyCode: whyCode,
    subtitleWhy: whyCode.en(filmLang, hall, rules),
    notes: notes,
    conflicts: conflicts,
    unplaced: unplaced,
    audioCount: streams.length,
    phones: phones,
    usbLayout: usbLayout,
    remux: remux,
  );
}

/// The live plan of prepare_film's remux [p] (rules 1.3): its versions as the player planned them
/// (each Auracast broadcast's track, a missing one carries the original again, then the phone-only
/// ones), with the remux's measured loudness; null when it is not a remux, a version is only probable
/// or in conflict, or the original is not decided.
TrackPlan? remuxLivePlan(FilmTracksProposal p, TrackRules rules, {String? venue, String? festival}) {
  final res = p.recognition;
  final rx = p.remux;
  if (rx == null || res == null || p.isMaster || p.broadcasts.isEmpty || p.conflicts.isNotEmpty) return null;
  if (!p.broadcasts.first.decided) return null;
  for (final b in [...p.broadcasts, ...p.phones]) {
    if (!b.decided && b.status != 'missing') return null;
  }
  RecognisedTrack? find(BroadcastProposal b) =>
      !b.decided || b.stream == null ? null : res.audio.where((t) => t.stream == b.stream && t.channel == b.channel).firstOrNull;
  // 0.46.3 (P12t, a request of 2026-10-25): the remux's own order (its tracks.json versions, pinned with
  // --set or placed by prepare_film) is kept, with its compressor per version; the player's priority list only when
  // the tracks.json does not name every version's track
  final own = remuxChoice(rx, res);
  final choice = own?.choice ??
      <LiveChoice>[
        for (final b in p.broadcasts) (track: find(b), auracast: true),
        for (final b in p.phones)
          if (find(b) != null) (track: find(b), auracast: false),
      ];
  final List<RecognisedTrack?> positions;
  try {
    positions = livePositions(choice, layout: p.usbLayout);
  } on ArgumentError {
    return null;
  }
  final plan = livePlan(res, rules,
      compressByPosition: own?.compress,
      channels: p.channels,
      hall: p.hallLanguage,
      choice: positions,
      measured: remuxMeasured(rx),
      // P11w (media/wavpack-16): the downmix prepare_film chose for each version (tracks.json versions[].downmix)
      downmix: rx.downmixByTrack,
      layout: p.usbLayout,
      venue: venue,
      festival: festival);
  return plan.live == null ? null : plan;
}

/// P11u (our finding on 0.28.0): the live plan of an unprepared film's **sure** versions, so a
/// film read with two or more recognised versions plays each on its own broadcast and its names follow
/// between films (U16) without the operator choosing anything. As prepare_film -Auto: only the sure
/// (decided) versions are placed, each Auracast broadcast without one carries the original again ("no
/// own version"), a probable one, a guess or a conflict never. Null (the film plays one track, as
/// before) for a master or a remux (their own rules), a film with a conflict, an undecided original,
/// fewer than two versions of its own, or a plan without a live mapping. [downmix], [measured] and
/// [gains]: the operator's earlier choices, kept. 0.49.0 (P15, item 15): [festivalPlan] (Settings > Languages for
/// guests) chooses which sure versions go to the headphones ([festivalChoice]), as the dialog's Use the festival plan
/// does: a film played without opening its dialog follows the plan too.
TrackPlan? sureLivePlan(FilmTracksProposal p, TrackRules rules,
    {String? venue,
    String? festival,
    Map<(int?, int, int?), String> downmix = const {},
    Map<(int?, int, int?), MeasuredLoudness> measured = const {},
    bool gains = true,
    FestivalPlan? festivalPlan}) {
  final res = p.recognition;
  if (res == null || p.isMaster || p.remux != null || p.broadcasts.isEmpty || p.conflicts.isNotEmpty) return null;
  if (!p.broadcasts.first.decided) return null;
  RecognisedTrack? find(BroadcastProposal b) => !b.decided || b.stream == null || b.status == 'conflict'
      ? null
      : res.audio.where((t) => t.stream == b.stream && t.channel == b.channel).firstOrNull;
  final choice = <LiveChoice>[
    for (final b in p.broadcasts) (track: find(b), auracast: true),
    for (final b in p.phones)
      if (find(b) != null) (track: find(b), auracast: false),
  ];
  final own = {for (final c in choice) if (c.track != null) c.track!.key};
  if (own.length < 2) return null;
  final List<RecognisedTrack?> positions;
  try {
    positions = livePositions(festivalPlan == null ? choice : festivalChoice(choice, festivalPlan, layout: p.usbLayout), layout: p.usbLayout);
  } on ArgumentError {
    return null;
  }
  final plan = livePlan(res, rules,
      channels: p.channels,
      hall: p.hallLanguage,
      choice: positions,
      measured: measured,
      gains: gains,
      downmix: downmix,
      layout: p.usbLayout,
      venue: venue,
      festival: festival);
  return plan.live == null ? null : plan;
}

/// P11u: the choice that moves an item read before 0.29.0 to the live mapping of its sure versions:
/// its record [rec] is not a master, does not play live, its way was never picked by hand, and [p] (the
/// film read again) has two or more sure versions ([sureLivePlan]). Only the way, the live plan and the
/// names change: the subtitle, the aid and the confirmation stay. Null: nothing to change.
FilmTracksChoice? sureLiveUpgrade(FilmTracksProposal p, FilmTracksRecord rec, TrackRules rules,
    {String? venue, String? festival, FestivalPlan? festivalPlan}) {
  if (rec.isMaster || rec.playChosen || rec.playsLive || p.isMaster) return null;
  final sure = FilmTracksChoice.sureParts(p, rules: rules, venue: venue, festival: festival, prev: rec, festivalPlan: festivalPlan);
  if (sure.play != SoundWay.live || sure.playBy != 'auto') return null;
  return FilmTracksChoice(
    proposal: p,
    confirmed: rec.confirmed,
    names: sure.names,
    subtitleChosen: false,
    play: SoundWay.live,
    playBy: 'auto',
    livePlan: sure.livePlan,
    gains: sure.gains,
    measured: sure.measured,
    filmLufs: sure.filmLufs,
  );
}

/// 0.46.3 (P12t, a request of 2026-10-25, the episodes16 build): the live choice in [rx]'s own order (its
/// tracks.json `versions` by position `n`: the Auracast ones, then the phone-only ones; a filled version = the original
/// again) and each position's compressor as the tracks.json says (`versions[].compress`: a `--no-compression` master
/// asks for none), keyed by the live plan's position (1..4 Auracast, 5.. phone-only). Each version's track is the remux's
/// audio track that carries it (`remux.audio[].out` whose `versions` names it), else its `track.stream`. Null when a
/// version that is not filled names no track of [res] (the player then plans by its priority list, as before).
({List<LiveChoice> choice, Map<int, bool> compress})? remuxChoice(MasterTracks rx, FilmRecognition res) {
  final outs = <int, int>{
    for (final a in (rx.remux?['audio'] as List? ?? const []))
      if (a is Map && a['out'] is num)
        for (final n in (a['versions'] as List? ?? const []))
          if (n is num) n.toInt(): (a['out'] as num).toInt(),
  };
  final vs = [...rx.versions]..sort((a, b) => a.n.compareTo(b.n));
  if (vs.isEmpty) return null;
  final aur = <LiveChoice>[], phones = <LiveChoice>[];
  final compress = <int, bool>{};
  for (final v in vs) {
    final filled = v.sameAs != null || v.priority == 'filled' || v.how == 'filled from INT' || v.status == 'missing';
    RecognisedTrack? t;
    if (!filled) {
      final stream = outs[v.n] ?? v.trackStream;
      t = stream == null ? null : res.audio.where((x) => x.stream == stream && (v.channel == null || x.channel == v.channel)).firstOrNull;
      if (t == null) return null;
    }
    if (v.auracast) {
      aur.add((track: t, auracast: true));
      if (t != null) compress[aur.length] = v.compress;
    } else if (t != null) {
      phones.add((track: t, auracast: false));
      compress[hubBroadcastsMost + phones.length] = v.compress;
    }
  }
  if (aur.isEmpty || aur.first.track == null) return null;
  return (choice: [...aur, ...phones], compress: compress);
}

/// The loudness prepare_film measured for a remux's versions, by track (input 0: the remux itself).
Map<(int?, int, int?), MeasuredLoudness> remuxMeasured(MasterTracks remux) => {
      for (final v in remux.versions)
        if (v.loudness?.lufs != null && v.trackStream != null && v.how != 'filled from INT' && v.sameAs == null)
          (0, v.trackStream!, v.channel): (lufs: v.loudness!.lufs, truePeak: v.loudness!.truePeak),
    };

/// What a remux's tracks.json says, and whether its versions are the ones the player planned.
String _remuxNote(MasterTracks remux, TrackPlan plan) {
  final mine = [for (final v in plan.versions) if (v.use != null && !v.filled) (v.use!.stream, v.use!.channel)];
  final its = [for (final v in remux.versions) if (v.how != null && v.how != 'filled from INT') (v.trackStream, v.channel)];
  final same = mine.length == its.length && [for (var i = 0; i < mine.length; i++) mine[i] == its[i]].every((x) => x);
  final coded = remux.codedAgain;
  return "prepare_film's remux (stream copy${coded.isEmpty ? ', nothing coded again' : '; coded again losslessly: audio ${coded.map((k) => k + 1).join(', ')}'}): "
      'its versions play live (Each broadcast its own version)'
      '${same ? '' : "; its tracks.json placed the versions otherwise than this plan: check them"}';
}

// ---- the show file's record ---------------------------------------------------------------------------

/// 0.56.0: what this run lays over an item's `film_tracks` when it plays ([FilmTracksRecord.played]); null = nothing
/// (the spoken versions are off or none is ready).
Object? Function(ShowItem item, Object? raw)? filmTracksOverlay;

/// 0.57.1 (I): the channel idents this run lays over a film's record after [filmTracksOverlay] (ident_plan.dart's
/// [ChannelIdents]); null = none (off, or no ident file made yet).
Object? Function(ShowItem item, Object? raw)? identTracksOverlay;

/// The item's `film_tracks` (P11l): what was read and proposed, and whether the operator confirmed
/// it. Read leniently: a record the code does not understand counts as none.
class FilmTracksRecord {
  const FilmTracksRecord({
    required this.confirmed,
    required this.readBy,
    this.rules,
    this.isMaster = false,
    this.size,
    this.filmLanguage,
    this.hallLanguage,
    this.broadcasts = const [],
    this.subtitle,
    this.conflicts = const [],
    this.play,
    this.live,
    this.gains = true,
    this.measured = const {},
    this.filmLufs,
    this.playBy,
    this.notSent = const [],
  });

  static FilmTracksRecord? of(ShowItem item) => fromJson(item.extra['film_tracks']);

  /// 0.56.0: the record as the film plays it in this run: with a spoken version laid over ([filmTracksOverlay],
  /// spoken_version.dart), else as [of]. For playing and naming only; editing reads [of], so the show file never
  /// gets the run's own versions.
  /// 0.57.4 (R): [idents] false = without the channel idents (the names as 0.57.2 sent them: the fallback when the
  /// profile refuses the set).
  static FilmTracksRecord? played(ShowItem item, {bool idents = true}) {
    final o = filmTracksOverlay, i = idents ? identTracksOverlay : null;
    var raw = item.extra['film_tracks'];
    if (o != null) raw = o(item, raw);
    // 0.57.1 (I): then the channel idents on the places it leaves idle (ident_plan.dart)
    if (i != null) raw = i(item, raw);
    return fromJson(raw);
  }

  static FilmTracksRecord? fromJson(Object? v) {
    if (v is! Map) return null;
    final c = v['confirmed'];
    if (c is! bool) return null;
    return FilmTracksRecord(
      confirmed: c,
      readBy: '${v['read_by'] ?? '?'}',
      rules: v['rules'] as String?,
      isMaster: v['master'] == true,
      size: v['size'] is int ? v['size'] as int : null,
      filmLanguage: v['film_language'] is String ? v['film_language'] as String : null,
      hallLanguage: v['hall_language'] is String ? v['hall_language'] as String : null,
      broadcasts: [
        for (final b in (v['broadcasts'] is List ? v['broadcasts'] as List : const [])) if (b is Map && b['sent'] != false) b.cast<String, Object?>(),
      ],
      notSent: [
        for (final b in (v['broadcasts'] is List ? v['broadcasts'] as List : const [])) if (b is Map && b['sent'] == false) b.cast<String, Object?>(),
      ],
      subtitle: v['subtitle'] is Map ? (v['subtitle'] as Map).cast<String, Object?>() : null,
      conflicts: [for (final x in (v['conflicts'] is List ? v['conflicts'] as List : const [])) '$x'],
      play: SoundWay.of(v['play']),
      live: LiveAudio.fromJson(v['live']),
      gains: v['gains'] != false,
      measured: measuredFromJson(v['loudness']),
      filmLufs: v['loudness'] is Map ? ((v['loudness'] as Map)['film_lufs'] as num?)?.toDouble() : null,
      playBy: v['play_by'] is String ? v['play_by'] as String : null,
    );
  }

  final bool confirmed;
  final String readBy;
  final String? rules;
  final bool isMaster;

  /// The film's size when it was read: another size = the film changed since.
  final int? size;
  final String? filmLanguage;
  final String? hallLanguage;

  /// Per broadcast: slot, usb, role, language, stream, status, name, program_info, el.
  final List<Map<String, Object?>> broadcasts;

  /// 0.54.1 (P25, our card of 2026-11-12: "allow phones off"): the versions the operator switched off the phones
  /// (`sent: false` in the file, after the others in `broadcasts`): kept so the dialog shows them again, never sent;
  /// `phone` = the phone-only place kept empty for it (no renumbering), absent for a version that left Auracast too.
  /// Every reader of [broadcasts] leaves them out.
  final List<Map<String, Object?>> notSent;

  /// The subtitle choice: choice (none, full, sdh, forced), language, source, track, how.
  final Map<String, Object?>? subtitle;
  final List<String> conflicts;

  /// P11p: how an unprepared film plays (`live`: its own tracks mapped to the broadcasts; `track` or
  /// absent: one track on every broadcast); null for a master.
  final SoundWay? play;

  /// The live mapping chosen (with [play] live).
  final LiveAudio? live;

  /// The gains to the film's level are on (the operator's switch per film).
  final bool gains;

  /// The measured loudness by track (input, stream, channel), and the original's.
  final Map<(int?, int, int?), MeasuredLoudness> measured;
  final double? filmLufs;

  /// Plays its own tracks on the broadcasts (ADR-0019 point 4).
  bool get playsLive => !isMaster && play == SoundWay.live && live != null;

  /// P11u: who chose [play]: `operator` (the way picked in Sound and subtitles: kept when the film is
  /// read again), `auto` (the player, from the film's sure versions: [sureLivePlan]); null in older
  /// records (a way never picked by hand: the player may choose again).
  final String? playBy;

  /// The live mapping of the film's sure versions, applied by the player: it plays (and its names go
  /// to the hub) without the operator's Confirm, as the sure `aid` and subtitle always did.
  bool get liveAuto => playBy == 'auto' && play == SoundWay.live;

  /// The way was picked by the operator (the player never changes it).
  bool get playChosen => playBy == 'operator';

  /// The downmix chosen for each 5.1 or 7.1 version (by track: input, stream, channel), as the live
  /// broadcasts keep it (P11u).
  Map<(int?, int, int?), String> get downmixByTrack => {
        for (final b in broadcasts)
          if (b['downmix'] is String && b['stream'] is int)
            (0, b['stream']! as int, b['channel'] is int ? b['channel'] as int : null): b['downmix']! as String,
      };

  Map<String, Object?> toJson() => {
        'confirmed': confirmed,
        'read_by': readBy,
        'rules': rules,
        'master': isMaster,
        'size': size,
        'film_language': filmLanguage,
        'hall_language': hallLanguage,
        'broadcasts': [...broadcasts, ...notSent],
        'subtitle': subtitle,
        if (conflicts.isNotEmpty) 'conflicts': conflicts,
        if (play != null) 'play': play!.json,
        if (live != null) 'live': live!.toJson(),
        if (!gains) 'gains': false,
        if (measured.isNotEmpty) 'loudness': measuredToJson(measured, filmLufs: filmLufs),
        if (playBy != null) 'play_by': playBy,
      };

  /// The proposed (or confirmed) name of [slot], or null.
  BroadcastName? nameOf(String slot) {
    final b = broadcasts.where((x) => x['slot'] == slot).firstOrNull;
    return b == null || b['name'] is! String ? null : BroadcastName.fromJson(b);
  }
}

/// What the operator (or a sure proposal) decides for a film.
class FilmTracksChoice {
  const FilmTracksChoice({
    required this.proposal,
    required this.confirmed,
    this.aid,
    this.names = const {},
    this.streams = const {},
    this.subtitle,
    this.subtitleChosen = true,
    this.subtitleHow = 'proposal',
    this.play,
    this.livePlan,
    this.gains = true,
    this.measured = const {},
    this.filmLufs,
    this.playBy,
    this.sound = const {},
    this.notSent = const [],
    this.hall,
  });

  /// The proposal applied as far as it is sure (the item is added; the operator confirms later).
  /// P11s: prepare_film's remux whose versions are all decided ([remuxLivePlan], with [rules]) plays
  /// live at once, its names and measured loudness from it: prepare_film decided it.
  ///
  /// P11u: an unprepared film with two or more sure versions plays live too ([sureLivePlan]): its
  /// record stays unconfirmed (the operator still checks it) but says `play_by: auto`, which the engine
  /// and the names between films accept. [prev]: the item's record before (the operator's downmix,
  /// gains switch and measured loudness kept).
  ///
  /// 0.49.0 (P15, item 15): [festivalPlan]: the player's sure plan follows the festival plan ([sureLivePlan]).
  factory FilmTracksChoice.sureParts(FilmTracksProposal p,
      {TrackRules? rules, String? venue, String? festival, FilmTracksRecord? prev, FestivalPlan? festivalPlan}) {
    final live = rules == null ? null : remuxLivePlan(p, rules, venue: venue, festival: festival);
    if (live == null) {
      final auto = rules == null
          ? null
          : sureLivePlan(p, rules,
              venue: venue,
              festival: festival,
              downmix: prev?.downmixByTrack ?? const {},
              measured: prev?.measured ?? const {},
              gains: prev?.gains ?? true,
              festivalPlan: festivalPlan);
      if (auto != null) {
        return FilmTracksChoice._live(p, auto,
            confirmed: false, playBy: 'auto', measured: prev?.measured ?? const {}, filmLufs: prev?.filmLufs, gains: prev?.gains ?? true);
      }
      return FilmTracksChoice(proposal: p, confirmed: false, aid: p.proposedAid, subtitle: p.subtitleSure ? p.proposedSubtitle : null);
    }
    final byPosition = hasPhonePlaces(live.usbLayout) || live.versions.any((v) => !v.auracast);
    return FilmTracksChoice(
      proposal: p,
      confirmed: true,
      aid: p.proposedAid,
      subtitle: p.subtitleSure ? p.proposedSubtitle : null,
      play: SoundWay.live,
      livePlan: live,
      names: byPosition
          ? {for (final v in live.versions) if (v.broadcast != null) v.slot: v.broadcast!}
          : {
              for (final (i, b) in p.broadcasts.indexed)
                if (live.at(i + 1)?.broadcast != null) b.slot: live.at(i + 1)!.broadcast!,
            },
      measured: remuxMeasured(p.remux!),
      filmLufs: p.remux!.filmLufs,
    );
  }

  /// [live] (the player's sure plan) as the choice: its names by position or by broadcast.
  factory FilmTracksChoice._live(FilmTracksProposal p, TrackPlan live,
      {required bool confirmed,
      String? playBy,
      Map<(int?, int, int?), MeasuredLoudness> measured = const {},
      double? filmLufs,
      bool gains = true}) {
    final byPosition = hasPhonePlaces(live.usbLayout) || live.versions.any((v) => !v.auracast);
    return FilmTracksChoice(
      proposal: p,
      confirmed: confirmed,
      aid: p.proposedAid,
      subtitle: p.subtitleSure ? p.proposedSubtitle : null,
      play: SoundWay.live,
      playBy: playBy,
      livePlan: live,
      names: byPosition
          ? {for (final v in live.versions) if (v.broadcast != null) v.slot: v.broadcast!}
          : {
              for (final (i, b) in p.broadcasts.indexed)
                if (live.at(i + 1)?.broadcast != null) b.slot: live.at(i + 1)!.broadcast!,
            },
      measured: measured,
      filmLufs: filmLufs,
      gains: gains,
    );
  }

  final FilmTracksProposal proposal;
  final bool confirmed;

  /// mpv's aid (from 1); null = leave it.
  final int? aid;

  /// The broadcast names as the operator left them (slot -> name); absent = the proposal's.
  final Map<String, BroadcastName> names;

  /// An unprepared film: the operator's track per broadcast (stream from 0, null = none).
  final Map<String, int?> streams;

  /// The subtitle (null = none).
  final SubtitleOption? subtitle;

  /// False: the subtitle tracks are left as they are (only the record is written).
  final bool subtitleChosen;

  /// `proposal` or `operator`.
  final String subtitleHow;

  /// P11p, an unprepared film: how it plays (null: as the record says).
  final SoundWay? play;

  /// P11u: who chose [play] (`operator`, `auto`; null: as the record says, or nobody).
  final String? playBy;

  /// The live plan of the operator's versions (with [play] live): its broadcasts, tracks, gains and
  /// graph go into the record.
  final TrackPlan? livePlan;

  /// The gains to the film's level are on.
  final bool gains;

  /// The measured loudness (by track) and the original's, kept for later choices.
  final Map<(int?, int, int?), MeasuredLoudness> measured;
  final double? filmLufs;

  /// 0.51.0 (P17, ADR-0036): the operator's Sound switch per version (slot -> Auto / Mono / Stereo); a slot left out
  /// takes its kind's starting value. The result (pairs, places) is [livePlan]'s [TrackPlan.sound].
  final Map<String, SoundSwitch> sound;

  /// 0.54.1 (P25): the versions switched off the phones, as [FilmTracksRecord.notSent] keeps them (each `sent: false`);
  /// written with a live mapping by position only.
  final List<Map<String, Object?>> notSent;

  /// 0.56.4 (F21, our card of 2026-11-18): the film's own hall language (ISO 639-2/T) as the dialog had it: a
  /// confirmed film keeps its own, whatever the show's (the show's is only the default for a film never confirmed); null =
  /// the proposal's ([FilmTracksProposal.hallLanguage], the show's when it was read).
  final String? hall;
}

/// The item's changed keys for [c] (the raw item [item] as the show file has it; [baseDir] = the
/// show file's folder for a subtitle file's path). [size] = the film's size now.
Map<String, Object?> filmTracksChanges(Map<String, Object?> item, FilmTracksChoice c, {String? baseDir, int? size}) {
  final p = c.proposal;
  final out = <String, Object?>{};
  final subs = [for (final s in (item['subtitles'] as List?) ?? const []) '$s'];
  Map<String, Object?> track() {
    final v = item['sub_bottom'];
    if (v is Map) return {for (final e in v.entries) '${e.key}': e.value};
    return {'file': subs.isNotEmpty ? 0 : null, 'delay_s': 0.0, 'on': true};
  }

  if (c.aid != null && !p.isMaster) {
    if (c.aid != (item['aid'] ?? 1)) out['aid'] = c.aid == 1 ? deleteKey : c.aid;
  }
  if (c.subtitleChosen) {
    final t = track();
    final s = c.subtitle;
    if (s == null) {
      t['file'] = null;
      t['embedded'] = 'none';
    } else if (s.source == 'embedded') {
      t['file'] = null;
      t['embedded'] = s.embeddedKey.toJson();
    } else {
      final rel = showRelativePath(s.path!, baseDir);
      var i = subs.indexWhere((x) => _samePath(resolveShowPath(x, baseDir), s.path!));
      if (i < 0) {
        subs.add(rel);
        i = subs.length - 1;
        out['subtitles'] = subs;
      }
      t['file'] = i;
      t.remove('embedded');
    }
    const order = ['file', 'embedded', 'delay_s', 'on'];
    t.putIfAbsent('delay_s', () => 0.0);
    t.putIfAbsent('on', () => true);
    out['sub_bottom'] = {
      for (final e in t.entries)
        if (!order.contains(e.key)) e.key: e.value,
      for (final k in order)
        if (t.containsKey(k)) k: t[k],
    };
  }
  final prev = FilmTracksRecord.fromJson(item['film_tracks']);
  final sub = c.subtitle;
  final play = p.isMaster ? null : (c.play ?? prev?.play);
  final live = play == SoundWay.live ? c.livePlan : null;
  final liveAudio = live == null ? (play == SoundWay.live ? prev?.live : null) : liveAudioFromPlan(live);
  // mono8: the operator's rows may reorder the versions, so every version is written by its position
  final byPosition = live != null && (hasPhonePlaces(live.usbLayout) || live.versions.any((v) => !v.auracast));
  // P11u: the player's own sure plan keeps its versions' statuses (sure), not the operator's
  final auto = c.playBy == 'auto';
  out['film_tracks'] = FilmTracksRecord(
    confirmed: c.confirmed,
    readBy: p.readBy,
    rules: p.rules,
    isMaster: p.isMaster,
    size: size,
    filmLanguage: p.filmLanguage,
    hallLanguage: c.hall ?? p.hallLanguage,
    broadcasts: byPosition
        ? [
            // P11q: a live mapping with phone-only versions: every version of the plan by its position
            // 0.51.0 (P17, ADR-0036): with a Sound plan, by its new position (a stereo version's pair, the stereo
            // phone-only versions first), with `stereo` and the operator's `sound` choice
            for (final v in _byPlace(live))
              {
                'slot': v.slot,
                'usb': live.sound?.byN[v.n]?.usb ?? v.usb,
                ..._liveBroadcast(v, auto: auto),
                if (!v.auracast) 'auracast': false,
                if (v.phone != null) 'phone': _phoneAt(live, v),
                // (0.54.0, P24: the shared hall pair's version, the Original on USB 1+2, is stereo: its phone stream too)
                if ((live.sound?.byN[v.n]?.stereo ?? false) || (live.usbLayout == 'hall16' && v.n == 1)) 'stereo': true,
                if (c.sound[v.slot] != null) 'sound': c.sound[v.slot]!.json,
                ...?(c.names[v.slot] ?? p.broadcasts.where((b) => b.slot == v.slot && v.auracast).firstOrNull?.name)?.toRecordJson(),
              },
            // an Auracast place left for a stereo pair's right channel: that broadcast carries nothing in this film
            for (final n in live.sound?.silent ?? const <int>[])
              {'slot': 'R$n', 'usb': [n], 'status': 'ok', 'silent': true},
          ]
        : [
            for (final (i, b) in p.broadcasts.indexed)
              _named({
                ...b.toJson(),
                if (c.streams.containsKey(b.slot)) 'stream': c.streams[b.slot],
                if (c.streams.containsKey(b.slot)) 'status': 'operator',
                if (live != null && i < live.versions.length) ..._liveBroadcast(live.versions[i], auto: auto),
              }, c.names[b.slot]),
            // a master's phone-only versions (ADR-0019): named as the broadcasts are
            if (p.isMaster)
              for (final b in p.phones) _named(b.toJson(), c.names[b.slot]),
          ],
    subtitle: c.subtitleChosen
        ? {
            'choice': sub?.kind ?? 'none',
            'language': sub?.language,
            'source': sub?.source,
            'track': sub?.label,
            'how': c.subtitleHow,
          }
        : prev?.subtitle,
    conflicts: p.conflicts,
    play: play,
    live: liveAudio,
    gains: c.gains,
    measured: c.measured.isNotEmpty ? c.measured : (prev?.measured ?? const {}),
    filmLufs: c.measured.isNotEmpty ? c.filmLufs : prev?.filmLufs,
    playBy: p.isMaster ? null : (c.playBy ?? (c.play == null ? prev?.playBy : null)),
    // 0.54.1 (P25): the versions switched off the phones (a live mapping by position only)
    notSent: byPosition ? [for (final x in c.notSent) {...x, 'sent': false}] : const [],
  ).toJson();
  return out;
}

/// 0.51.0 (P17): [live]'s versions in the order of their places (with a Sound plan, their new places).
List<PlanSlot> _byPlace(TrackPlan live) {
  final s = live.sound;
  if (s == null || s.allMono) return live.versions;
  int at(PlanSlot v) => s.byN[v.n]?.at ?? v.n;
  return [...live.versions]..sort((a, b) => at(a).compareTo(at(b)));
}

/// 0.51.0 (P17): a phone-only version's `[phone.N]` at its new place (the places after the Auracast ones).
int? _phoneAt(TrackPlan live, PlanSlot v) {
  final s = live.sound;
  final d = s?.byN[v.n];
  if (s == null || d == null || s.allMono || v.phone == null) return v.phone;
  return d.at - s.auracastPlaces;
}

/// A broadcast of the record [b] with the operator's (or the plan's) name [n]: the proposal's 1.4
/// details go with its name (a typed name has none: the show's venue never replaces it).
Map<String, Object?> _named(Map<String, Object?> b, BroadcastName? n) {
  if (n == null) return b;
  return {...b}
    ..remove('naming')
    ..addAll(n.toRecordJson());
}

/// A broadcast of the record from the live plan's version [v]: its track (stream, channel, role,
/// language), how it was decided, its gain to the film's level and its downmix (P11u). [auto]: the
/// player's sure plan ([sureLivePlan]): its versions are sure (`ok`), not the operator's.
Map<String, Object?> _liveBroadcast(PlanSlot v, {bool auto = false}) {
  final t = v.track;
  return {
    'role': t?.role,
    'language': t?.language,
    'stream': t?.stream,
    'channel': t?.channel,
    'status': v.filled ? 'missing' : (v.use == null ? v.status : (auto ? 'ok' : 'operator')),
    'how': auto && v.use?.how == 'operator' ? 'ok' : v.use?.how,
    if (v.downmix != null) 'downmix': v.downmix,
    if (v.stemOver != null) 'stem_over': v.stemOver,
    if (t?.title != null && !v.filled) 'track_title': t!.title,
    // 0.54.0 (P24): its track's channels (one channel of a cinema track: 1), so the hall's words can say a mono Original
    'track_channels': ?(t?.channel != null ? 1 : t?.channels),
    if (v.gainDb != null) 'gain_db': v.gainDb,
    if (v.loudness?.lufs != null) 'lufs': v.loudness!.lufs,
  };
}

bool _samePath(String a, String b) {
  String n(String p) => File(p).absolute.path.replaceAll('/', r'\').toLowerCase();
  return Platform.isWindows ? n(a) == n(b) : File(a).absolute.path == File(b).absolute.path;
}

/// The film's size, or null.
int? fileSize(String path) {
  try {
    return File(path).lengthSync();
  } on FileSystemException {
    return null;
  }
}

/// A short form of [p] for logs for logs ("Original audio 1 eng sure, ..."; 0.54.2: the Original, never INT).
String describeProposal(FilmTracksProposal p) => [
      for (final b in p.broadcasts) '${slotWord(b.slot)} ${b.trackLabel ?? '-'} ${b.role ?? '?'} ${b.language ?? '?'} ${b.status}',
      'subtitle ${p.proposedSubtitle?.label ?? 'none'}${p.subtitleSure ? '' : ' (to confirm)'}',
    ].join(', ');

/// The film's name for messages.
String filmName(String film) => baseName(film);

/// The film's broadcast names ([rec], confirmed or proposed) into [p]'s broadcasts on the same USB
/// channel (the first of a slot's pair): name, program_info and, when known, the language. A
/// phone-only version (P11q) names the phone-only stream on its channel, which is switched on. The
/// profile editor offers it ("Names from the film"); the operator saves. Returns how many changed.
int fillProfileNames(ShowProfile p, FilmTracksRecord rec) {
  var n = 0;
  for (final b in rec.broadcasts) {
    final usb = [for (final x in (b['usb'] is List ? b['usb'] as List : const [])) if (x is num) x.toInt()];
    final name = b['name'];
    if (usb.isEmpty || name is! String || name.trim().isEmpty) continue;
    final info = b['program_info'] is String ? b['program_info'] as String : '';
    final lang = b['language'];
    final langOk = lang is String && RegExp(r'^[a-z]{3}$').hasMatch(lang);
    if (b['auracast'] == false) {
      for (final ph in p.phones) {
        if (ph.usbChannel != usb.first - 1 || ph.mix) continue;
        ph
          ..enabled = true
          ..name = name.trim()
          ..programInfo = info.trim();
        if (langOk) ph.lang = lang;
        n++;
      }
      continue;
    }
    for (final pb in p.broadcasts) {
      if (pb.usbChannel != usb.first - 1) continue;
      pb
        ..name = name.trim()
        ..programInfo = info.trim();
      if (langOk) pb.lang = lang;
      n++;
    }
  }
  return n;
}
