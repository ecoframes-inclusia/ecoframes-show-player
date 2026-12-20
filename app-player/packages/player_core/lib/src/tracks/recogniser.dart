// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// media's track recogniser (tools/media/tracks.py `Recogniser`) in Dart, for the Show Player (P11l,
/// the design notes of the player "Film sound and subtitles"): every audio track gets a role (original, dub, ad,
/// hoh, kids, easy, commentary, unknown) and a language, every subtitle track or sidecar file a
/// language and a kind (full, sdh, forced), each with a confidence, the reasons and any conflict.
/// Conflicts are reported, never resolved silently.
///
/// The same evidence and arithmetic as tracks.py with `--sound off` (the player does not analyse the
/// sound: an AD that is the describer's voice alone is not told from its sound; prepare_film -Auto
/// does that). The results equal tracks.py's on media's test set (tracks_parity_test.dart).
///
/// 0.51.0 (P17): rules 1.10 (the subtitle kind ad, forced and AD subtitles from the other tracks) and 1.11 (our
/// import: a master's layout title read as versions, the roles me and narration, FINAL\, subtitles\, script\
/// and dub\ files, speakers from transcripts and dubbing sheets, sound events against an SDH); the spoken-language
/// check of a tag (tag_check) needs tracks.py's helper and is not ported.
library;

import 'dart:convert';
import 'dart:io';

import 'lang_text.dart';
import 'owner_files.dart';
import 'probe_data.dart';
import 'subtitle_text.dart';
import 'track_rules.dart';

/// SRT text of subtitle stream [stream] of [path] (ffmpeg turns ASS, WebVTT and MP4 text into SRT);
/// null when it cannot be read (no ffmpeg, picture subtitles).
typedef SubtitleTextReader = Future<String?> Function(String path, int stream);

class _Ev {
  const _Ev(this.what, this.w, this.src, this.why);
  final String what;
  final double w;
  final String src;
  final String why;
}

double _noisyOr(Iterable<double> ws) {
  var p = 1.0;
  for (final w in ws) {
    p *= (1.0 - w);
  }
  return 1.0 - p;
}

/// One audio or subtitle track as recognised.
class RecognisedTrack {
  RecognisedTrack._(this.kindOfTrack, this.label,
      {required this.file,
      required this.input,
      required this.stream,
      required this.index,
      required this.codec,
      required this.tags,
      required this.flags,
      this.channels,
      this.layout,
      this.sampleRate = 0,
      this.duration,
      this.source,
      this.parent});

  /// `audio` or `subtitle`.
  final String kindOfTrack;

  /// `audio 1`, `subtitle 2`, or a sidecar's file name.
  final String label;
  final String file;

  /// 0 = the film (null for a sidecar).
  final int? input;

  /// Its place among the file's audio (or subtitle) streams, from 0.
  final int stream;

  /// Its index in the file (null for a sidecar).
  final int? index;
  final String? codec;
  final Map<String, String> tags;
  final List<String> flags;
  final int? channels;
  final String? layout;
  final int sampleRate;
  final double? duration;

  /// Subtitles: `embedded` or `sidecar`.
  final String? source;

  /// Rules 1.2 (ADR-0019 point 5): one channel of a cinema track (7 HI, 8 VI-N, 1-based), else null
  /// (the whole stream).
  int? channel;

  /// The ffmpeg pan filter that takes those channels (a cinema track's 5.1, its channel 7 or 8), else
  /// null.
  String? pick;

  /// Its channels after [pick], else null (the stream's).
  int? srcChannels;

  /// A cinema track's VI-N: the describer's voice alone.
  bool vin = false;

  /// A cinema track: how it was recognised (`how`, `why`) and what channels 7 and 8 hold (`ch7`, `ch8`).
  Map<String, String>? cinema;

  /// A cinema track's channel: the track it is part of.
  final RecognisedTrack? parent;

  /// Rules 1.3: the regional variants its names name (the `language_variants` entry, why).
  final variantHits = <(Map<String, Object?>, String)>[];

  /// Rules 1.3: the BCP 47 variant of its language (es-419, pt-BR, zh-Hant) and why, else null
  /// (tracks.py `language_variant`; set when the film is recognised).
  String? languageVariant;
  String? languageVariantReason;

  final _ev = <_Ev>[];
  final _lev = <_Ev>[];
  final notes = <String>[];
  var _roleConflicts = <String>[];
  var _langConflicts = <String>[];
  final fileConflicts = <String>[];

  /// Audio: the role; subtitles: the kind.
  String role = 'unknown';
  double confidence = 0;

  /// sure, likely, guess, unknown or conflict.
  String status = 'unknown';
  List<String> reasons = const [];
  Map<String, double> candidates = const {};
  String? language;
  double languageConfidence = 0;

  /// 0.50.0 (P16, item 23c): the languages its evidence names strongly when they disagree (the first is [language]),
  /// for the operator's 'Track 3 may be Spanish or Portuguese'; empty when one language wins. Read only: the decision
  /// is tracks.py's.
  List<String> languageChoices = const [];

  /// Subtitles: the delivery specification's counts (null: not read).
  Map<String, int>? quality;

  /// Subtitles: false for a file that is not UTF-8 (null: not read).
  bool? utf8;

  /// Subtitles, rules 1.9: a sidecar's encoding (utf-8, utf-16-le, cp1253, gbk ...; null: not read).
  String? encoding;

  /// Subtitles, rules 1.9: the text's language (shares, candidates, level) and kind, as tracks.py.
  Map<String, Object?>? textLanguage;
  Map<String, Object?>? textKind;

  /// 0.52.1 (P19), subtitles, rules 1.12: the cues in another language than its own (tracks.py foreign_cues).
  Map<String, Object?>? foreignCues;

  /// 0.51.0 (P17), audio, rules 1.11 (layout_titles): the slot name a master's layout title gives this channel
  /// ('INT', 'EL', 'AD' ...), else null; [layoutSplit]: the stream whose title maps its channels to versions (it
  /// is no version itself).
  String? layoutSlot;
  bool layoutSplit = false;

  /// 0.51.0 (P17), rules 1.11: the language tag against the speech (`tagged`, `heard`, `question`); tracks.py sets it
  /// only with its spoken-language helper (the player does not listen), so null here.
  Map<String, Object?>? tagCheck;

  /// 0.51.0 (P17), subtitles: the cues of the text (null: not read), and with their tags (speakers, sound events).
  List<LangCue>? cues;
  List<LangCue>? rawCues;

  /// Subtitles, rules 1.10: the kind against the film's other text tracks (tracks.py sibling_kind_detail).
  Map<String, Object?>? siblingKind;

  /// Subtitles, rules 1.11: where its speakers come from (`source`: labels, transcript, dub sheet or null; `cues`,
  /// `file`, `names`) and our sound events against an SDH (`file`, `labels`, `covered`, `added`).
  Map<String, Object?>? speakers;
  Map<String, Object?>? events;

  /// Subtitles, rules 1.11 (dub\ files): `dub` (.dub.srt: what the dubbed voice says) or `original` (.dub.orig.srt).
  String? forVersion;

  /// Rules 1.15 (media 528ced82): a sidecar named '.dub.' (the dub's lines): its 'Name: line' text is not SDH.
  bool dubLines = false;

  bool get isAudio => kindOfTrack == 'audio';

  /// A voice-only stem (tracks.py's `stem`): the player does not listen to the sound, so a cinema track's VI-N, and
  /// (0.51.0, rules 1.11) an AD narration stem (role narration).
  bool get stem => vin || role == 'narration';

  /// Its key among a film's versions (tracks.py `_key`): input, stream, channel.
  (int?, int, int?) get key => (input, stream, channel);

  /// The same track with only its channel [ch] (1-based) as mono, as tracks.py's make_plan makes for
  /// an operator's `-Set V5=0:0:8` on a track the recogniser did not split.
  RecognisedTrack channelOf(int ch) {
    final c = RecognisedTrack._(kindOfTrack, '$label, channel $ch',
        file: file,
        input: input,
        stream: stream,
        index: index,
        codec: codec,
        tags: tags,
        flags: flags,
        channels: channels,
        layout: layout,
        sampleRate: sampleRate,
        duration: duration,
        source: source)
      ..channel = ch
      ..pick = 'pan=mono|c0=c${ch - 1}'
      ..srcChannels = 1
      ..role = role
      ..confidence = confidence
      ..status = status
      ..reasons = reasons
      ..candidates = candidates
      ..language = language
      ..languageConfidence = languageConfidence
      ..languageChoices = languageChoices
      ..languageVariant = languageVariant
      ..languageVariantReason = languageVariantReason;
    c.variantHits.addAll(variantHits);
    c._ev.addAll(_ev);
    c._lev.addAll(_lev);
    c.notes.addAll(notes);
    c._roleConflicts = [..._roleConflicts];
    c._langConflicts = [..._langConflicts];
    c.fileConflicts.addAll(fileConflicts);
    return c;
  }

  /// A subtitle track's kind (full, sdh, forced).
  String get kind => role;

  List<String> get conflicts => [..._roleConflicts, ..._langConflicts, ...fileConflicts];

  String? get title => tags['title'];

  void add(String what, double w, String src, String why) => _ev.add(_Ev(what, w, src, why));
  void addLang(String lang, double w, String src, String why) => _lev.add(_Ev(lang, w, src, why));

  Map<String, double> scores() {
    final by = <String, List<double>>{};
    for (final e in _ev) {
      by.putIfAbsent(e.what, () => []).add(e.w);
    }
    return {for (final e in by.entries) e.key: _noisyOr(e.value)};
  }

  /// The reasons for its language (tracks.py's `language_reasons`).
  List<String> get languageReasons => language != null
      ? [for (final e in _lev) if (e.what == language) e.why]
      : (notes.where((n) => n.contains('language')).toList().isNotEmpty
          ? notes.where((n) => n.contains('language')).toList()
          : const ['no language tag, name or text']);

  /// As tracks.py's JSON (`probe --json`).
  Map<String, Object?> toJson() => {
        'label': label,
        'file': file,
        'input': input,
        'stream': stream,
        'index': index,
        'codec': codec,
        'tags': tags,
        'flags': flags,
        if (isAudio) ...{
          'channels': channels,
          'layout': layout,
          'sample_rate': sampleRate,
          'rate_ok': rateOk(sampleRate), // rules 1.12
          'duration': duration == null ? null : double.parse(duration!.toStringAsFixed(3)),
          'role': role,
          'channel': channel,
          'pick': pick,
          'source_channels': srcChannels ?? channels,
          'stem': stem,
          'layout_slot': layoutSlot, // rules 1.11
          'layout_split': layoutSplit,
          if (cinema != null) 'cinema': cinema,
        } else ...{
          'source': source,
          'kind': role,
        },
        'language': language,
        'language_confidence': languageConfidence,
        'language_reasons': languageReasons,
        'confidence': confidence,
        'status': status,
        'reasons': reasons,
        'candidates': candidates,
        'conflicts': conflicts,
        'notes': notes,
        'language_variant': languageVariant,
        'language_variant_reason': languageVariantReason,
        if (tagCheck != null) 'tag_check': tagCheck, // rules 1.11
        if (!isAudio) ...{
          'quality': quality,
          'utf8': utf8,
          'encoding': encoding,
          'text_language': textLanguage,
          'text_kind': textKind,
          'foreign_cues': foreignCues, // rules 1.12
          'sibling_kind': siblingKind, // rules 1.10
          'speakers': speakers, // rules 1.11
          'events': events,
          'for_version': forVersion,
        },
      };
}

/// 0.52.1 (P19): tracks.py rate_ok (rules 1.12): true at 48000 Hz (the hub's rate), false at any other known rate,
/// null when unknown (0 or null).
bool? rateOk(int? sampleRate) => sampleRate == null || sampleRate == 0 ? null : sampleRate == 48000;

/// What [Recogniser.recognise] found in a film.
class FilmRecognition {
  const FilmRecognition({
    required this.file,
    required this.container,
    required this.duration,
    required this.rules,
    required this.audio,
    required this.subtitles,
    required this.video,
    required this.conflicts,
    required this.source,
    this.notes = const [],
    this.inputs = const [],
    this.cinema = const [],
    this.probe,
    this.skippedSidecars = const [],
    this.ignoredCopies = const [],
  });

  final String file;
  final String container;
  final double? duration;

  /// The rules' version.
  final String rules;
  final List<RecognisedTrack> audio;
  final List<RecognisedTrack> subtitles;

  /// The video streams' codecs (cover pictures left out).
  final List<String?> video;

  /// File-level conflicts (one role claimed by several tracks).
  final List<String> conflicts;

  /// How the streams were read: `ffprobe` or `mpv`.
  final String source;
  final List<String> notes;

  /// The film (absolute): tracks.py's `inputs` (its extra audio files after it; the player has none).
  final List<String> inputs;

  /// Rules 1.2: per cinema track its `cinema` with `label`, `input` and `stream` (tracks.py's).
  final List<Map<String, Object?>> cinema;

  /// The streams as read (P11s: the sizes of Check film); null when not kept.
  final ProbeInfo? probe;

  /// 0.51.0 (P17), rules 1.11: the subtitle files our import left out (`file`, `why`: alternatives, copies,
  /// twins, the same text, FINAL\ has the final one) and the subtitle files found only in copies the import ignores
  /// (`file`, `kind`: a question for us, never used).
  final List<Map<String, Object?>> skippedSidecars;
  final List<Map<String, Object?>> ignoredCopies;

  Map<String, Object?> toJson() => {
        'file': file,
        'container': container,
        'duration': duration,
        'rules': rules,
        'audio': [for (final a in audio) a.toJson()],
        'subtitles': [for (final s in subtitles) s.toJson()],
        'video': video,
        'conflicts': conflicts,
        'notes': notes,
        'source': source,
        'inputs': inputs,
        'cinema': cinema,
        'skipped_sidecars': skippedSidecars,
        'ignored_copies': ignoredCopies,
      };
}

String _status(double conf, TrackRules rules, bool conflict) {
  if (conflict) return 'conflict';
  if (conf >= rules.sure) return 'sure';
  if (conf >= rules.likely) return 'likely';
  if (conf > 0) return 'guess';
  return 'unknown';
}

void _decideLanguage(RecognisedTrack t, TrackRules rules) {
  t._langConflicts = [];
  t.languageChoices = const [];
  final by = <String, List<double>>{};
  for (final e in t._lev) {
    by.putIfAbsent(e.what, () => []).add(e.w);
  }
  if (by.isEmpty) {
    t.language = null;
    t.languageConfidence = 0;
    return;
  }
  // Python: sorted((score, code), reverse=True): the score, then the code, both descending.
  final scored = [for (final e in by.entries) (_noisyOr(e.value), e.key)]
    ..sort((a, b) {
      final c = b.$1.compareTo(a.$1);
      return c != 0 ? c : b.$2.compareTo(a.$2);
    });
  t.languageConfidence = round2(scored[0].$1);
  t.language = scored[0].$2;
  final strong = [for (final (c, k) in scored) if (c >= rules.likely) k];
  if (strong.length > 1) {
    final names = strong.map((k) => '$k (${t._lev.where((e) => e.what == k).map((e) => e.why).join('; ')})').join(', ');
    t._langConflicts.add('languages disagree: $names');
    t.languageChoices = strong;
    t.languageConfidence = round2(scored[0].$1 - scored[1].$1);
  }
}

/// 0.55.0: tracks.py decide_role on a bare [kind] track (audio, subtitle) that has only [evidence] (role, weight): the
/// rules' parity cases (lang_vectors.json rules_1_15 `decide`).
RecognisedTrack decidedTrack(String kind, List<(String, double)> evidence, TrackRules rules) {
  final t = RecognisedTrack._(kind, 'x', file: '', input: null, stream: 0, index: null, codec: null, tags: const {}, flags: const []);
  for (final (role, w) in evidence) {
    t.add(role, w, 'test', role);
  }
  _decideRole(t, rules);
  return t;
}

void _decideRole(RecognisedTrack t, TrackRules rules) {
  t._roleConflicts = [];
  final sc = t.scores();
  final sortedSc = sc.entries.toList();
  stableSort(sortedSc, (a, b) => b.value.compareTo(a.value));
  t.candidates = {for (final e in sortedSc) e.key: round2(e.value)};
  if (sc.isEmpty) {
    // As tracks.py: the reasons of an earlier decision stay.
    t.role = 'unknown';
    t.confidence = 0;
    t.status = 'unknown';
    return;
  }
  // rules 1.10: the subtitle kind ad (an audio-description script) first; 1.15: the easy AD text before it, easy after
  // forced
  final prio = t.isAudio ? rules.rolePriority : const ['easy_ad', 'ad', 'sdh', 'forced', 'easy', 'full'];
  final strong = [for (final e in sc.entries) if (e.value >= rules.likely) e.key];
  for (var i = 0; i < strong.length; i++) {
    for (final b in strong.sublist(i + 1)) {
      final a = strong[i];
      if (!rules.compatiblePair(a, b)) {
        final whyA = t._ev.where((e) => e.what == a).map((e) => e.why).join('; ');
        final whyB = t._ev.where((e) => e.what == b).map((e) => e.why).join('; ');
        t._roleConflicts.add('$a ($whyA) or $b ($whyB)?');
      }
    }
  }
  int p(String k) => prio.contains(k) ? prio.indexOf(k) : 99;
  String role;
  if (strong.isNotEmpty) {
    role = strong.first;
    for (final k in strong) {
      if (p(k) < p(role)) role = k;
    }
  } else {
    role = sc.keys.first;
    for (final k in sc.keys) {
      if (sc[k]! > sc[role]!) role = k;
    }
  }
  t.role = role;
  var conf = sc[role]!;
  if (t._roleConflicts.isNotEmpty && strong.length > 1) {
    final others = [for (final k in strong) if (k != role && !rules.compatiblePair(k, role)) sc[k]!];
    if (others.isNotEmpty) {
      final m = others.reduce((a, b) => a > b ? a : b);
      conf = conf - m > 0 ? conf - m : 0.0;
    }
  }
  // rules 1.15: a track that says both 'ad' and 'easy' is an easy version with audio description (audio) or the easy
  // version's AD text (subtitles): its own role, so the film's plain AD / full subtitles stay theirs
  if ((role == 'ad' || role == 'easy') && strong.contains('ad') && strong.contains('easy')) {
    t.role = 'easy_ad';
    conf = [conf, sc['ad']!, sc['easy']!].reduce((a, b) => a < b ? a : b);
  }
  t.confidence = round2(conf);
  t.status = _status(conf, rules, t.conflicts.isNotEmpty);
  t.reasons = [for (final e in t._ev) if (e.what == role || rules.compatiblePair(e.what, role)) e.why];
}

final _greekLetters = uRe(r'[Ͱ-Ͽἀ-῿]');

/// The pan filter that takes one channel (1-based) of a track as mono (tracks.py `_mono_pick`).
String monoPick(int channel) => 'pan=mono|c0=c${channel - 1}';

/// A cinema track's 5.1 mix: its channels 1-6 (tracks.py `MAIN_PICK`).
final mainPick = 'pan=5.1|${[for (var k = 0; k < 6; k++) 'c$k=c$k'].join('|')}';

final _cinemaLayoutRe = <String, RegExp>{};

/// tracks.py `cinema_how`: `labels` when the channel layout names HI or VI-N, `layout` for the
/// 16-channel DCP layout or 8 channels without a named layout (`unknown`, a custom list), else null:
/// an 8-channel track with a named layout (a WAV says 7.1 for any 8 channels) is checked by its sound,
/// which the player does not do (prepare_film does).
///
/// Rules 1.5: also `labels` when the title lists the DCP's channels with HI on 7 or VI-N on 8.
String? cinemaHow(int ch, String? layout, TrackRules rules, [String? title]) {
  if (ch < 8) return null;
  final listed = rules.channelListTitle(title);
  if (listed != null && listed.length >= 8) {
    final hi = (rules.cinemaLayout['hi_channel'] as num?)?.toInt() ?? 7, vin = (rules.cinemaLayout['vin_channel'] as num?)?.toInt() ?? 8;
    if (listed[hi - 1] == 'HI' || const {'VI-N', 'VIN'}.contains(listed[vin - 1])) return 'labels';
  }
  final words = rules.strings(rules.cinemaLayout['label_words']);
  if (words.isNotEmpty) {
    final re = _cinemaLayoutRe.putIfAbsent(
        words.join('\u0000'), () => RegExp('(?<![A-Za-z])(${words.map(RegExp.escape).join('|')})(?![A-Za-z])'));
    if (re.hasMatch(layout ?? '')) return 'labels';
  }
  final lay = (layout ?? '').trim().toLowerCase();
  if (ch == 16 || (ch == 8 && (lay.isEmpty || lay == 'unknown' || lay.contains('+') || lay.contains('channels')))) return 'layout';
  return null;
}

final _layoutRe = <String, RegExp>{};

/// 0.51.0 (P17): tracks.py layout_title_map (rules 1.11, layout_titles): [(slot, [1-based channels])] from a title
/// that maps a stream's channels to versions ('USB 1+2 INT, 3+4 EL, 5+6 AD, 7+8 KIDS (7.1 ...)': stereo pairs;
/// 'FL=INT FR=EL BL=AD BR=KIDS': named channels in the stream's order, quad FL FR BL BR), else null. Every channel
/// named must exist and be named once.
List<(String, List<int>)>? layoutTitleMap(String? title, int? channels, TrackRules rules) {
  final lt = rules.r['layout_titles'];
  if (lt is! Map || title == null || title.isEmpty || channels == null || channels == 0) return null;
  final out = <(String, List<int>)>[];
  final pairs = _layoutRe.putIfAbsent('p${lt['pairs']}', () => RegExp('${lt['pairs']}'));
  for (final m in pairs.allMatches(title)) {
    out.add((m[3]!, [int.parse(m[1]!), int.parse(m[2]!)]));
  }
  if (out.isEmpty) {
    final order = rules.strings(channels == 4 ? lt['quad_order'] : lt['order']);
    final named = order.take(channels).toList();
    final chans = _layoutRe.putIfAbsent('c${lt['channels']}', () => RegExp('${lt['channels']}'));
    for (final m in chans.allMatches(title)) {
      if (named.contains(m[1])) out.add((m[2]!, [order.indexOf(m[1]!) + 1]));
    }
  }
  final used = [for (final (_, chs) in out) ...chs];
  if (out.length < 2 || used.length != used.toSet().length || used.any((c) => c < 1 || c > channels)) return null;
  return out;
}

/// tracks.py SLOT_ROLE: the roles of the four old position names.
const _slotRoleOf = {'INT': 'original', 'EL': 'dub', 'AD': 'ad', 'KIDS': 'kids'};

/// 0.51.0 (P17): tracks.py slot_meaning (rules 1.11): (role, language T code or null, why) of a layout title's slot
/// name: INT the original, EL the hall's version (in Greek), AD, KIDS, a role code of the names (HI, EASY, COMM, SUB,
/// ME), or a language's display code (EN, PT-BR: a version in that language); (null, null, why) when unknown.
(String?, String?, String) slotMeaning(String slot, TrackRules rules) {
  final s = slot.toUpperCase();
  final r = _slotRoleOf[s];
  if (r != null) return (r, s == 'EL' ? 'ell' : null, "slot '$slot' = $r");
  final rc = rules.naming['role_codes'];
  final codes = <String, String>{
    if (rc is Map)
      for (final e in rc.entries)
        if (e.value is String && (e.value as String).isNotEmpty) (e.value as String).toUpperCase(): '${e.key}',
  };
  final c = codes[s];
  if (c != null) {
    final role = c == 'narration' ? 'ad' : c;
    return (role, null, "slot '$slot' = $role");
  }
  final (lang, _) = rules.language(s.toLowerCase());
  if (lang != null && rules.langEntry(lang) != null) return ('dub', lang, "slot '$slot' = a version in ${rules.langEntry(lang)!.en ?? lang}");
  return (null, null, "slot '$slot' is not a known name");
}

/// The recogniser: the rules and how subtitle text is read.
class Recogniser {
  Recogniser(this.rules, {this.readSubtitleText, this.names = true});

  final TrackRules rules;

  /// Embedded subtitle text (ffmpeg); null: not read (as tracks.py without ffmpeg).
  final SubtitleTextReader? readSubtitleText;

  /// False: titles and file names are ignored (tests of the other evidence; tracks.py --no-names).
  final bool names;

  var _container = '';

  /// A language tag's evidence (tracks.py `add_tag_language`): a tag the container also writes for
  /// "no language" (rules 1.1 `weak_language_tags`: MOV's eng, QuickTime's code 0) only as a guess
  /// (`language_tag_weak`), which never outvotes other evidence.
  void _tagLanguage(RecognisedTrack t, String lang, String how) {
    final weak = rules.weakTag(_container, lang);
    if (weak != null) {
      t.addLang(lang, _w('language_tag_weak'), 'tag_weak', '$how; $weak');
    } else {
      t.addLang(lang, _w('language_tag'), 'tag', how);
    }
  }

  /// The track's language, unless it rests only on a weak tag (tracks.py `firm_language`): such a
  /// language is never evidence about the other tracks (a dub, the default track in another language).
  static String? _firmLanguage(RecognisedTrack t) =>
      t.language != null && t._lev.any((e) => e.what == t.language && e.src != 'tag_weak') ? t.language : null;

  double _w(String k) => rules.w(k);

  /// The film's running time (tracks.py's self.duration): the base of forced subtitles' coverage.
  double? _duration;

  /// What is in [film] (its streams in [info]), plus [subFiles] and (with [sidecars]) the subtitle
  /// files next to it named like it.
  Future<FilmRecognition> recognise(String film, ProbeInfo info, {List<String> subFiles = const [], bool sidecars = true}) async {
    final container = containerOf(film, info.formatName);
    _container = container;
    final duration = parseDuration(info.duration);
    _duration = duration;
    final audio = _audioTracks(film, info, duration);
    // tracks.py's _cinema_listen with the sound off: a cinema track's channels 7 and 8 are kept
    // (prepare_film listens to them and leaves a silent one out).
    for (final t in audio) {
      if (t.channel != null) t.notes.add('not listened to (sound off): it may be silent');
    }
    _decideAudio(audio);
    _wholeFileAudio(audio);
    _decideAudio(audio);
    _wholeFileAudio(audio);
    final conflicts = <String>[];
    for (final role in rules.uniqueRoles) {
      final same = [for (final t in audio) if (t.role == role && t.confidence >= rules.likely) t];
      final langs = <String?, List<RecognisedTrack>>{};
      for (final t in same) {
        langs.putIfAbsent(t.language, () => []).add(t);
      }
      for (final e in langs.entries) {
        if (e.value.length > 1) {
          conflicts.add('${e.value.length} tracks look like $role${e.key != null ? ' in ${e.key}' : ''}: '
              '${e.value.map((t) => '${t.label} (${t.reasons.join('; ')})').join('; ')}');
          for (final t in e.value) {
            t.fileConflicts.add('another track looks like $role too');
          }
        }
      }
    }
    final subs = await _embeddedSubs(film, info, container);
    final files = [...subFiles];
    final skipped = <SkippedSidecar>[];
    if (sidecars) {
      for (final p in findSidecars(film, rules, skipped: skipped)) {
        if (!files.contains(p)) files.add(p);
      }
    }
    final side = <RecognisedTrack>[];
    for (final p in files) {
      side.add(await _sidecarSub(p, container));
    }
    // 0.51.0 (P17), rules 1.11: our import (FINAL\ first, coded names win), his transcripts and sound
    // events; rules 1.10: forced and AD subtitles from the other tracks.
    final owner = hasOwnerFolders(rules);
    subs.addAll(owner ? _preferSidecars(film, side, subFiles.toSet(), skipped) : side);
    final ignored = owner && sidecars
        ? ignoredCopies(film, [for (final t in subs) (file: t.file, role: t.role)], rules)
        : const <Map<String, Object?>>[];
    if (owner) _ownerExtras(film, subs);
    if (hasSiblingRules(rules)) _siblingKinds(subs);
    final masterNote = owner ? ownerMasterNote(film, rules) : null;
    for (final t in [...audio, ...subs]) {
      if (t.conflicts.isNotEmpty && t.status != 'conflict') t.status = 'conflict';
      final (variant, why) = _languageVariant(t);
      t
        ..languageVariant = variant
        ..languageVariantReason = why;
    }
    return FilmRecognition(
      file: File(film).absolute.path,
      container: container,
      duration: duration,
      rules: rules.version,
      audio: audio,
      subtitles: subs,
      video: [for (final s in info.streams) if (s.type == 'video' && !s.attachedPic) s.codec],
      conflicts: conflicts,
      source: info.source,
      probe: info,
      inputs: [File(film).absolute.path],
      cinema: [
        for (final t in audio)
          if (t.cinema != null) {...t.cinema!, 'label': t.label, 'input': t.input, 'stream': t.stream},
      ],
      notes: [
        ?masterNote, // rules 1.11: a routed copy of the plain master
        if (info.blindFlags.isNotEmpty)
          'read by mpv (no ffprobe on this computer): the flags ${info.blindFlags.join(', ')} cannot be seen',
      ],
      skippedSidecars: owner ? [for (final (p, w) in skipped) {'file': p, 'why': w}] : const [],
      ignoredCopies: ignored,
    );
  }

  /// 0.51.0 (P17): tracks.py Recogniser._prefer_sidecars (rules 1.11 follow-up): FINAL\ beats the other folders, a
  /// coded name beats a code-less one ([preferSidecars]); files the caller named ([explicit]) always stay; the others
  /// left out go to [skipped].
  List<RecognisedTrack> _preferSidecars(String film, List<RecognisedTrack> side, Set<String> explicit, List<SkippedSidecar> skipped) {
    final fd = pathDir(File(film).absolute.path);
    final isFinal = inFilmFolder(film, rules);
    final items = <SidecarItem>[
      for (final t in side)
        {
          'folder': pathDir(File(t.file).absolute.path) == fd ? 'film' : pathBase(pathDir(File(t.file).absolute.path)),
          'final': isFinal,
          'coded': sidecarNameInfo19(t.file, rules).$1 != null,
          'language': t.language,
          'kind': t.role,
        },
    ];
    final keep = preferSidecars(items);
    final out = <RecognisedTrack>[];
    for (var i = 0; i < side.length; i++) {
      if (keep[i].$1 || explicit.contains(side[i].file)) {
        out.add(side[i]);
      } else {
        skipped.add((side[i].file, keep[i].$2 ?? ''));
      }
    }
    return out;
  }

  /// 0.51.0 (P17): tracks.py Recogniser._owner_extras (rules 1.11): speakers per cue from the transcript
  /// (`transcripts\<film>.words.json`, names from .speakers.json) when a subtitle names none, from the dubbing sheet
  /// (`dub\<film>.dub.csv`) for the dub's lines, and our sound events (`subtitles\<film>.events.json`) against
  /// his SDH ([RecognisedTrack.speakers], [RecognisedTrack.events], [RecognisedTrack.forVersion]).
  void _ownerExtras(String film, List<RecognisedTrack> subs) {
    final (root, bases) = ownerBases(film, rules);
    final tr = rules.r['transcripts'] is Map ? (rules.r['transcripts']! as Map).cast<String, Object?>() : const <String, Object?>{};
    final ev = rules.r['events'] is Map ? (rules.r['events']! as Map).cast<String, Object?>() : const <String, Object?>{};
    String? first(Iterable<String> paths) => paths.where((p) => File(p).existsSync()).firstOrNull;
    final sep = Platform.pathSeparator;
    final top = root ?? pathDir(File(film).absolute.path);
    final words = tr.isEmpty
        ? null
        : first([for (final b in bases) '$top$sep${tr['folder'] ?? 'transcripts'}$sep$b${tr['words'] ?? '.words.json'}']);
    final events = ev.isEmpty || root == null ? null : first([for (final b in bases) '$root${sep}subtitles$sep$b${ev['suffix'] ?? '.events.json'}']);
    List<Map<String, Object?>>? wl, el;
    final of = ownerFolders(rules);
    final dubn = of['dub_files'] is Map ? (of['dub_files']! as Map).cast<String, Object?>() : const <String, Object?>{};
    final dubSuffix = dubn['dub'] as String? ?? '.dub.srt', origSuffix = dubn['original'] as String? ?? '.dub.orig.srt';
    final labelsMin = (tr['labels_min_pct'] as num? ?? 10).toInt();
    final adLabels = {for (final x in rules.strings(rules.subtitleKindsRules['ad_text_labels'])) fold(x)};
    for (final t in subs) {
      final raw = t.rawCues;
      if (raw == null) continue;
      if (t.file.endsWith(dubSuffix)) {
        // the dub's lines: captions that match the dubbed version; speakers from the dubbing sheet
        t.forVersion = 'dub';
        final sheet = '${t.file.substring(0, t.file.length - dubSuffix.length)}.dub.csv';
        if (File(sheet).existsSync()) {
          final sp = cueSpeakersFromWords(raw, dubSheetWords(sheet), rules);
          t.speakers = {'source': 'dub sheet', 'cues': sp.whereType<String>().length, 'file': sheet, 'names': sp.whereType<String>().toSet().toList()..sort()};
          continue;
        }
      } else if (t.file.endsWith(origSuffix)) {
        t.forVersion = 'original';
      }
      // rules 1.15: 'Title: ...' in an AD text is on-screen text, not a speaker
      final labelled = speakerLabelledCues(raw, adLabels: t.role == 'ad' || t.role == 'easy_ad' ? adLabels : const {});
      final enough = labelled * 100 >= labelsMin * (raw.isEmpty ? 1 : raw.length);
      t.speakers = {'source': enough ? 'labels' : null, 'cues': labelled, 'file': null};
      if (!enough && words != null && t.role != 'ad') {
        // an AD script has no speakers
        wl ??= _transcriptWords(words, tr);
        final sp = cueSpeakersFromWords(raw, wl, rules);
        t.speakers = {'source': 'transcript', 'cues': sp.whereType<String>().length, 'file': words, 'names': sp.whereType<String>().toSet().toList()..sort()};
      }
      if (t.role == 'sdh' && events != null) {
        el ??= _jsonList(events);
        final (added, n, covered) = eventsForSdh(raw, el, rules);
        t.events = {'file': events, 'labels': n, 'covered': covered, 'added': added.length};
      }
    }
  }

  /// 0.51.0 (P17): the speaker of each cue of our subtitle [file] of [film] (its [text]) for the phones' captions,
  /// by the cue's start (ms), as [_ownerExtras] finds them: a `.dub.srt`'s from its dubbing sheet (`.dub.csv`); else
  /// from the film's transcript (`transcripts\<film>.words.json` and its .speakers.json) when too few cues name their
  /// speaker; never for an AD script ([ad]). Empty without rules 1.11, a transcript or a sheet.
  Map<int, String> ownerCueSpeakers(String film, String file, String text, {bool ad = false}) {
    if (ad || !rules.since111) return const {};
    final raw = parseCuesText(text, keepTags: true);
    if (raw.isEmpty) return const {};
    final of = ownerFolders(rules);
    final dubn = of['dub_files'] is Map ? (of['dub_files']! as Map).cast<String, Object?>() : const <String, Object?>{};
    final dubSuffix = dubn['dub'] as String? ?? '.dub.srt';
    List<String?> sp = const [];
    if (file.endsWith(dubSuffix)) {
      final sheet = '${file.substring(0, file.length - dubSuffix.length)}.dub.csv';
      if (File(sheet).existsSync()) sp = cueSpeakersFromWords(raw, dubSheetWords(sheet), rules);
    } else {
      final tr = rules.r['transcripts'] is Map ? (rules.r['transcripts']! as Map).cast<String, Object?>() : const <String, Object?>{};
      final labelsMin = (tr['labels_min_pct'] as num? ?? 10).toInt();
      if (tr.isEmpty || speakerLabelledCues(raw) * 100 >= labelsMin * raw.length) return const {};
      final (root, bases) = ownerBases(film, rules);
      final top = root ?? pathDir(File(film).absolute.path);
      final sep = Platform.pathSeparator;
      final words = [for (final b in bases) '$top$sep${tr['folder'] ?? 'transcripts'}$sep$b${tr['words'] ?? '.words.json'}']
          .where((p) => File(p).existsSync())
          .firstOrNull;
      if (words == null) return const {};
      sp = cueSpeakersFromWords(raw, _transcriptWords(words, tr), rules);
    }
    return {
      for (var i = 0; i < raw.length && i < sp.length; i++)
        if (sp[i] != null && sp[i]!.trim().isNotEmpty) (raw[i].$1 * 1000).round(): sp[i]!.trim(),
    };
  }

  /// A JSON file's list of objects (an object's [key] list), else empty.
  static List<Map<String, Object?>> _jsonList(String path, [String? key]) {
    Object? j;
    try {
      j = jsonDecode(File(path).readAsStringSync());
    } on FileSystemException {
      return const [];
    } on FormatException {
      return const [];
    }
    if (key != null && j is Map) j = j[key] ?? const [];
    return [for (final x in (j is List ? j : const [])) if (x is Map) x.cast<String, Object?>()];
  }

  /// The transcript's words, each with its speaker's name from the `map` of `<film>.speakers.json` when it has none.
  static List<Map<String, Object?>> _transcriptWords(String words, Map<String, Object?> tr) {
    Object? j;
    try {
      j = jsonDecode(File(words).readAsStringSync());
    } on FileSystemException {
      return const [];
    } on FormatException {
      return const [];
    }
    final raw = j is Map ? (j['words'] ?? const []) : j;
    var wl = [for (final x in (raw is List ? raw : const [])) if (x is Map) x.cast<String, Object?>()];
    final wordsSuffix = tr['words'] as String? ?? '.words.json';
    final side = '${words.substring(0, words.length - wordsSuffix.length)}${tr['speakers'] ?? '.speakers.json'}';
    if (File(side).existsSync()) {
      Object? s;
      try {
        s = jsonDecode(File(side).readAsStringSync());
      } on FormatException {
        s = null;
      }
      final names = s is Map && s['map'] is Map ? (s['map']! as Map) : const {};
      String pyStr(Object? v) => v == null ? 'None' : '$v';
      wl = [
        for (final w in wl)
          {
            ...w,
            'speaker_name': (w['speaker_name'] is String && (w['speaker_name']! as String).isNotEmpty) ? w['speaker_name'] : names[pyStr(w['speaker'])],
          },
      ];
    }
    return wl;
  }

  /// 0.51.0 (P17): tracks.py Recogniser._sibling_kinds (rules 1.10): a text subtitle track not found SDH or forced is
  /// compared with the film's other text tracks ([siblingKindDetail]): a few lines inside the fullest track's lines,
  /// spread over the film, are forced subtitles (the 'full' default goes; a 'check' answer is a note); cues that fall
  /// between the dialogue are an audio-description script (kind ad).
  void _siblingKinds(List<RecognisedTrack> subs) {
    final texts = [for (final t in subs) if (t.cues != null && t.cues!.isNotEmpty) t];
    if (texts.length < 2) return;
    for (final t in texts) {
      final textForced = t.role == 'forced' && t._ev.where((e) => e.what == 'forced').every((e) => e.src == 'text' || e.src == 'default');
      // rules 1.15: an easy text is simplified, never compared with the rest
      if (const {'sdh', 'ad', 'easy', 'easy_ad'}.contains(t.role) || (t.role == 'forced' && !textForced)) continue;
      final refs = [for (final o in texts) if (!identical(o, t) && !const {'ad', 'easy', 'easy_ad'}.contains(o.role)) o.cues!]; // AD is not the dialogue
      final sd = t.siblingKind = siblingKindDetail(t.cues!, refs, rules);
      final reason = sd['reason']! as String;
      if (sd['kind'] == 'ad') {
        // between the dialogue: an audio-description script (its few, long cues may also look forced)
        t._ev.removeWhere((e) => e.src == 'default' || (e.what == 'forced' && e.src == 'text'));
        t.add('ad', _w('sound_weak') + 0.2, 'siblings', reason);
        _decideRole(t, rules);
      } else if (textForced) {
        continue;
      } else if (sd['kind'] == 'forced') {
        t._ev.removeWhere((e) => e.src == 'default');
        t.add('forced', _w('sound_weak') + 0.2, 'siblings', reason);
        _decideRole(t, rules);
      } else if (sd['kind'] == 'check') {
        t.notes.add(reason);
      }
    }
  }

  // ---- audio ---------------------------------------------------------------------------------------

  List<RecognisedTrack> _audioTracks(String path, ProbeInfo info, double? fmtDuration) {
    final out = <RecognisedTrack>[];
    var n = 0;
    final audioFlags = rules.map('audio_flags');
    for (final st in info.streams) {
      if (st.type != 'audio') continue;
      final tags = st.tags;
      final flags = st.flags;
      final dur = parseDuration(st.duration) ?? parseDuration(tags['duration']) ?? parseDuration(info.duration);
      final t = RecognisedTrack._('audio', 'audio ${n + 1}',
          file: path,
          input: 0,
          stream: n,
          index: st.index,
          codec: st.codec,
          tags: {
            for (final k in const ['language', 'title', 'handler_name', 'language_bcp47', 'language-ietf'])
              if (tags.containsKey(k)) k: tags[k]!,
          },
          flags: flags,
          channels: st.channels,
          layout: st.layout,
          sampleRate: st.sampleRate,
          duration: dur);
      n++;
      final layMap = layoutTitleMap(tags['title'], st.channels ?? 0, rules); // rules 1.11: a master's layout wins
      final cinHow = layMap != null ? null : cinemaHow(st.channels ?? 0, st.layout, rules, tags['title']);
      for (final e in audioFlags.entries) {
        if (e.key != 'about' && flags.contains(e.key)) t.add(e.value! as String, _w('flag'), 'flag', 'flag ${e.key}');
      }
      if (flags.contains('default') && !flags.contains('original') && !flags.contains('dub')) {
        t.add('original', _w('flag_weak'), 'default_flag', 'flag default (the track players start with)');
      }
      final code = _nonEmpty(tags['language_bcp47']) ?? _nonEmpty(tags['language-ietf']) ?? _nonEmpty(tags['language']);
      final (lang, how) = rules.language(code);
      if (lang != null) {
        _tagLanguage(t, lang, how);
      } else if (code != null) {
        t.notes.add(how);
      }
      final texts = <(String, String)>[];
      if (names) {
        if (layMap != null) {
          // a master's layout (rules 1.11): read by _layoutSplit
        } else if (rules.channelListTitle(tags['title']) != null) {
          t.notes.add("title '${tags['title']}' lists the DCP's channels (tools/media/dcp.py): read as channel labels, not as a name");
        } else if (_nonEmpty(tags['title']) != null) {
          texts.add(('title', tags['title']!));
        }
        final hn = _nonEmpty(tags['handler_name']);
        if (hn != null && !rules.isGeneric(hn) && !rules.isHandlerName(hn)) texts.add(('handler name', hn));
      }
      for (final (src, text) in texts) {
        if (rules.isGeneric(text)) {
          t.notes.add("$src '$text' says nothing (a generic name)");
          continue;
        }
        final w = src == 'file name' ? _w('file_name') : _w('title');
        for (final (role, wd) in rules.rolesIn(text, rules.kwAudio)) {
          t.add(role, w, src, "$src '$text' contains '$wd'");
        }
        final named = _titleLanguageEvidence(t, src, text);
        if (named.isEmpty && src == 'title' && _greekLetters.hasMatch(text)) {
          t.addLang('ell', _w('language_script'), src, "title '$text' is (partly) in Greek letters");
        }
      }
      out.add(t);
      if (cinHow != null) {
        out.addAll(_cinemaSplit(t, cinHow));
      } else if (layMap != null) {
        out.addAll(_layoutSplit(t, layMap));
      }
    }
    return out;
  }

  /// 0.51.0 (P17): tracks.py layout_split (rules 1.11): a stream whose title maps its channels to versions becomes
  /// those versions (returned: a stereo pair or one channel each, its role and language from the slot name, else the
  /// stream's language evidence); the stream itself is no version.
  List<RecognisedTrack> _layoutSplit(RecognisedTrack t, List<(String, List<int>)> mapping) {
    final lt = rules.r['layout_titles'];
    final w = ((lt is Map ? lt['weight'] : null) as num? ?? 0.95).toDouble();
    t.layoutSplit = true;
    t.notes.add("title '${t.tags['title']}' maps its channels to versions (a master's layout): read as ${mapping.length} versions, the stream "
        'itself is none');
    final out = <RecognisedTrack>[];
    for (final (slot, chs) in mapping) {
      final name = chs.join('+');
      final v = RecognisedTrack._('audio', '${t.label}, channel${chs.length > 1 ? 's' : ''} $name ($slot)',
          file: t.file,
          input: t.input,
          stream: t.stream,
          index: t.index,
          codec: t.codec,
          tags: const {},
          flags: const [],
          channels: t.channels,
          layout: t.layout,
          sampleRate: t.sampleRate,
          duration: t.duration,
          parent: t)
        ..channel = chs[0]
        ..layoutSlot = slot;
      if (chs.length == 2) {
        v
          ..pick = 'pan=stereo|c0=c${chs[0] - 1}|c1=c${chs[1] - 1}'
          ..srcChannels = 2;
      } else {
        v
          ..pick = monoPick(chs[0])
          ..srcChannels = 1;
      }
      final (role, lang, why) = slotMeaning(slot, rules);
      if (role != null) v.add(role, w, 'layout', "the stream's title: $why");
      if (lang != null) {
        v.addLang(lang, w, 'layout', "the stream's title: $why");
      } else {
        for (final e in t._lev) {
          v.addLang(e.what, e.w, e.src, "the stream's ${e.why}");
        }
      }
      v.variantHits.addAll(t.variantHits);
      out.add(v);
    }
    return out;
  }

  /// tracks.py `cinema_split`: a cinema track becomes its 5.1 mix (the track itself, channels 1-6),
  /// its HI (channel 7) and its VI-N (channel 8); the two new tracks are returned. The language
  /// evidence is the track's.
  List<RecognisedTrack> _cinemaSplit(RecognisedTrack t, String how) {
    final cfg = rules.cinemaLayout;
    final w = ((how == 'labels' ? cfg['label_weight'] ?? 0.9 : cfg['layout_weight'] ?? 0.7) as num).toDouble();
    final why = switch (how) {
      'labels' => "its channel labels name HI / VI-N ('${rules.channelListTitle(t.tags['title']) == null ? t.layout : t.tags['title']}')",
      'layout' => '${t.channels} channels, layout ${(t.layout ?? '').isEmpty ? 'not given' : t.layout}',
      _ => "its channel 8 sounds like the describer's voice alone",
    };
    t
      ..cinema = {'how': how, 'why': why, 'ch7': 'HI', 'ch8': 'VI-N'}
      ..pick = mainPick
      ..srcChannels = 6;
    t.notes.add('a cinema track ($why): channels 1-6 are its 5.1 mix, channel 7 HI (hard of hearing), channel 8 '
        "VI-N (the describer's voice alone), as the ISDCF channel map has them; read as three versions");
    final out = <RecognisedTrack>[];
    for (final (ch, role, name, what) in [
      ((cfg['hi_channel'] as num? ?? 7).toInt(), 'hoh', 'HI', 'the dialogue-heavy mix for the hard of hearing'),
      ((cfg['vin_channel'] as num? ?? 8).toInt(), 'ad', 'VI-N', "the describer's voice alone (audio description)"),
    ]) {
      final v = RecognisedTrack._('audio', '${t.label}, channel $ch ($name)',
          file: t.file,
          input: t.input,
          stream: t.stream,
          index: t.index,
          codec: t.codec,
          tags: const {},
          flags: const [],
          channels: t.channels,
          layout: t.layout,
          sampleRate: t.sampleRate,
          duration: t.duration,
          parent: t)
        ..channel = ch
        ..pick = monoPick(ch)
        ..srcChannels = 1
        ..vin = name == 'VI-N';
      v.add(role, w, 'layout', 'channel $ch of a cinema track ($why): $name, $what');
      for (final e in t._lev) {
        v.addLang(e.what, e.w, e.src, "the cinema track's ${e.why}");
      }
      v.variantHits.addAll(t.variantHits);
      out.add(v);
    }
    return out;
  }

  static String? _nonEmpty(String? s) => s == null || s.isEmpty ? null : s;

  /// tracks.py `title_language_evidence`: the languages a title (or handler name) names, as evidence,
  /// and the regional variants it names (kept for the language variant). Returns the languages named.
  List<String> _titleLanguageEvidence(RecognisedTrack t, String src, String text) {
    final (named, variants) = rules.titleLanguageHits(text);
    for (final (lg, en) in named) {
      t.addLang(lg, _w('language_title'), src, "$src '$text' names $en");
    }
    for (final (e, wd) in variants) {
      t.variantHits.add((e, "$src '$text' names ${e['en'] ?? wd}"));
    }
    return [for (final (lg, _) in named) lg];
  }

  /// tracks.py `language_variant` (rules 1.3): (BCP 47 variant, why) of the track's language: a
  /// language tag with a region or script (es-419, zh-Hant), else a variant its title names for that
  /// language (Latin American = es-419); (null, null) otherwise.
  (String?, String?) _languageVariant(RecognisedTrack t) {
    if (t.language == null || !rules.since13) return (null, null);
    final tag = _nonEmpty(t.tags['language_bcp47']) ?? _nonEmpty(t.tags['language-ietf']) ?? '';
    if (tag.replaceAll('_', '-').contains('-') && rules.language(tag).$1 == t.language) {
      return (tag.replaceAll('_', '-'), "language tag '$tag'");
    }
    for (final (e, why) in t.variantHits) {
      final v = e['variants'];
      final x = v is Map ? v[t.language] : null;
      if (x is String && x.isNotEmpty) return (x, why);
    }
    final td = t.textLanguage;
    final tv = td?['variant'];
    if (tv is String && tv.isNotEmpty && td!['language'] == t.language) {
      // Rules 1.9: Chinese script from the text.
      final word = tv == 'zh-Hans' ? 'Simplified' : tv == 'zh-Hant' ? 'Traditional' : tv;
      return (tv, 'the text: $word characters');
    }
    return (null, null);
  }

  /// tracks.py `words_against_tag` of rules 1.9: a language with a profile can contradict a tag too.
  String? _wordsAgainstTag19(RecognisedTrack t, String lang) {
    final tl = rules.map('text_languages');
    final cfg = tl['words_against_tag'];
    if (cfg is! Map || cfg['needs_list'] != true) return null;
    final stop = tl['stopwords'] is Map ? tl['stopwords']! as Map : const {};
    final scripts = tl['scripts'] is Map ? tl['scripts']! as Map : const {};
    final systems = rules.profiles?['systems'];
    final profiled = <String>{
      if (systems is Map<String, Object?>)
        for (final ps in systems.values)
          if (ps is Map) ...ps.keys.cast<String>(),
    };
    for (final e in t._lev) {
      final clear = e.src == 'tag' || (e.src == 'file name' && e.w >= _w('language_tag'));
      if (clear && e.what != lang && !stop.containsKey(e.what) && !scripts.containsKey(e.what) && !profiled.contains(e.what)) {
        return e.what;
      }
    }
    return null;
  }

  /// tracks.py `words_against_tag` (rules 1.3, `text_languages.words_against_tag`): the language of a
  /// clear tag (not a weak one) that common words cannot contradict, because the rules have no word
  /// list (or script) for it; else null.
  String? _wordsAgainstTag(RecognisedTrack t, String lang) {
    final tl = rules.map('text_languages');
    final cfg = tl['words_against_tag'];
    if (cfg is! Map || cfg['needs_list'] != true) return null;
    final stop = tl['stopwords'] is Map ? tl['stopwords']! as Map : const {};
    final scripts = tl['scripts'] is Map ? tl['scripts']! as Map : const {};
    for (final e in t._lev) {
      final clear = e.src == 'tag' || (e.src == 'file name' && e.w >= _w('language_tag'));
      if (clear && e.what != lang && !stop.containsKey(e.what) && !scripts.containsKey(e.what)) return e.what;
    }
    return null;
  }

  /// tracks.py `_default_flag` (rules 1.3, `default_flag`): when another track of the same file
  /// carries the original flag, the default flag says nothing about the original, and a default track
  /// in another (firm) language is a dub. True when something changed.
  bool _defaultFlag(List<RecognisedTrack> tracks) {
    final cfg = rules.r['default_flag'];
    if (cfg is! Map || cfg['dub_when_original_flag_elsewhere'] != true) return false;
    final flagged = [for (final t in tracks) if (t.flags.contains('original') && t.channel == null) t];
    var changed = false;
    for (final t in tracks) {
      final others = [for (final f in flagged) if (f.input == t.input && !identical(f, t)) f];
      if (flagged.any((f) => identical(f, t)) || t.channel != null || !t.flags.contains('default') || others.isEmpty) continue;
      if (t._ev.any((e) => e.src == 'default_flag')) {
        t._ev.removeWhere((e) => e.src == 'default_flag');
        t.notes.add('the default flag is not read as the original: ${others[0].label} carries the original flag');
        changed = true;
      }
      final lg = _firmLanguage(t);
      final orig = [for (final f in others) _firmLanguage(f)];
      if (lg != null && orig.every((o) => o != null && o != lg)) {
        t.add('dub', _w('default_dub'), 'file',
            'the default track is in ${rules.nameEn(lg)} while ${others[0].label} carries the original flag (${rules.nameEn(orig[0])}): '
            'a dub, the version the file starts with');
        changed = true;
      }
    }
    return changed;
  }

  void _decideAudio(List<RecognisedTrack> tracks) {
    for (final t in tracks) {
      _decideRole(t, rules);
      _decideLanguage(t, rules);
    }
  }

  void _wholeFileAudio(List<RecognisedTrack> tracks) {
    if (tracks.isEmpty) return;
    // rules 1.6 (ADR-0026 point 3): a spoken subtitles version is an accessibility version too (tracks.py); rules
    // 1.11: music and effects (me) and an AD narration stem are none of the film's full mixes either
    const acc = ['ad', 'hoh', 'kids', 'easy', 'easy_ad', 'commentary', 'spoken', 'me', 'narration'];
    for (final t in tracks) {
      t._ev.removeWhere((e) => e.src == 'file' || e.src == 'order');
    }
    _decideAudio(tracks);
    if (_defaultFlag(tracks)) _decideAudio(tracks);
    final hasOriginal = tracks.any((t) => t.role == 'original' && t.confidence >= rules.sure);
    // (a master's layout stream, rules 1.11, is no version: its channels are)
    final mains = [
      for (final t in tracks)
        if (!(acc.contains(t.role) && t.confidence >= rules.likely) && !t.vin && t.channel == null && !t.layoutSplit) t,
    ];
    if (!hasOriginal && mains.length == 1 && !mains[0]._ev.any((e) => e.what == 'dub')) {
      mains[0].add('original', _w('only_track'), 'file',
          tracks.length > 1 ? 'the only full mix of the film (every other track is an accessibility version)' : "the film's only audio track");
    } else if (!hasOriginal) {
      // A language that rests only on a weak tag (MOV's eng) is not compared (_firmLanguage).
      final dflt = [for (final t in tracks) if (t.flags.contains('default') && t.input == 0) t];
      final others = [
        for (final t in tracks)
          if ([...acc, 'dub'].contains(t.role) && t.confidence >= rules.likely && _firmLanguage(t) != null) t,
      ];
      if (dflt.length == 1 &&
          _firmLanguage(dflt[0]) != null &&
          others.isNotEmpty &&
          others.where((o) => !identical(o, dflt[0])).every((o) => o.language != dflt[0].language)) {
        final names = {for (final o in others) rules.nameEn(o.language)}.toList()..sort();
        dflt[0].add('original', 0.7, 'file',
            'the default track is in ${rules.nameEn(dflt[0].language)}, the dub and the other versions in ${names.join(' and ')}');
      }
      final first = [for (final t in tracks) if (t.input == 0 && t.stream == 0 && t.channel == null) t];
      if (first.isNotEmpty && first[0]._ev.isEmpty) first[0].add('original', _w('first_track'), 'file', 'the first audio track');
    }
    _decideAudio(tracks);
    final orig = [for (final t in tracks) if (t.role == 'original' && t.confidence >= rules.likely) t];
    if (orig.length == 1 && _firmLanguage(orig[0]) != null) {
      final l0 = orig[0].language!;
      final dubLangs = {for (final t in tracks) if (t.role == 'dub' && t.confidence >= rules.likely) t.language};
      for (final t in tracks) {
        if (identical(t, orig[0]) || (t._ev.isNotEmpty && t.scores().values.reduce((a, b) => a > b ? a : b) >= rules.likely)) continue;
        if (_firmLanguage(t) != null && t.language != l0 && !dubLangs.contains(t.language)) {
          final named = t._lev.any((e) => e.src != 'tag' && e.what == t.language);
          t.add('dub', _w(named ? 'language_named_differs' : 'language_differs'), 'file',
              '${named ? 'its name says' : 'in'} ${rules.nameEn(t.language)} while the original is in ${rules.nameEn(l0)}');
        }
      }
    }
    _decideAudio(tracks);
    final order = rules.recommendedOrder;
    final film = [for (final t in tracks) if (t.input == 0 && t.channel == null) t];
    final placed = [for (final t in film) if (t.status == 'sure' && order.contains(t.role)) (t.stream, t.role)];
    if (placed.length >= 2 && placed.every((p) => order.indexOf(p.$2) == p.$1)) {
      final taken = {for (final p in placed) p.$2};
      for (final t in film) {
        if ((t.status == 'unknown' || t.status == 'guess') && t.stream < order.length && !taken.contains(order[t.stream])) {
          t.add(order[t.stream], _w('order'), 'order',
              "track ${t.stream + 1} in the delivery spec's recommended order (the other tracks follow it)");
        }
      }
      _decideAudio(tracks);
    }
  }

  // ---- subtitles -------------------------------------------------------------------------------------

  Future<void> _subtitle(RecognisedTrack t, String container, {String? textFile, int? textStream}) async {
    final sk = rules.subtitleKindsRules;
    for (final e in (sk['flags']! as Map<String, Object?>).entries) {
      if (t.flags.contains(e.key)) t.add(e.value! as String, _w('flag'), 'flag', 'flag ${e.key}');
    }
    final caption = rules.captionCodecs[t.codec];
    if (caption != null) {
      t.add(caption, _w('flag'), 'codec', 'closed captions (${t.codec}): for deaf and hard-of-hearing viewers');
    }
    final texts = <(String, String)>[
      if (names && _nonEmpty(t.tags['title']) != null) ('title', t.tags['title']!),
    ];
    for (final (src, text) in texts) {
      if (rules.isGeneric(text)) continue;
      for (final (kind, wd) in rules.rolesIn(text, rules.kwSubs)) {
        t.add(kind, _w('title'), src, "$src '$text' contains '$wd'");
      }
      _titleLanguageEvidence(t, src, text);
    }
    t.quality = null;
    t.textLanguage = t.textKind = t.foreignCues = null;
    t.cues = t.rawCues = null;
    String? weakKind;
    final r19 = hasRules19(rules);
    final image = rules.strings(rules.subtitleCodecs['image']);
    if (image.contains(t.codec)) {
      t.notes.add('image subtitles (${t.codec}): kept as they are, cannot be restyled or read');
    } else if (textFile != null) {
      String? text;
      bool? isUtf8;
      final lower = textFile.toLowerCase();
      if (textStream == null && (lower.endsWith('.srt') || lower.endsWith('.vtt'))) {
        try {
          final raw = File(textFile).readAsBytesSync();
          if (r19) {
            final (tx, enc) = decodeSubtitleBytesText(raw, rules);
            text = tx;
            t.encoding = enc;
            isUtf8 = enc == 'utf-8';
          } else {
            (text, isUtf8) = decodeSubtitleBytes(raw);
          }
        } on FileSystemException {
          text = null;
        }
      } else if (readSubtitleText != null) {
        text = await readSubtitleText!(textFile, textStream ?? 0);
      }
      if (isUtf8 == false) {
        t.notes.add(r19
            ? 'the file is not UTF-8 (read as ${encodingName(t.encoding, rules)}, chosen by its text): save it as UTF-8'
            : 'the file is not UTF-8 (read as Windows Greek): save it as UTF-8');
      }
      t.utf8 = isUtf8;
      if (text != null && text.isNotEmpty && r19) {
        final cues = parseCuesText(text);
        final raw = parseCuesText(text, keepTags: true);
        t.cues = cues; // rules 1.10: compared with the siblings
        t.rawCues = raw; // rules 1.11: speakers, sound events
        t.quality = subtitleQuality(cues);
        final det = t.textLanguage = textLanguageDetail(cues, rules);
        final lang = det['language'] as String?, how = det['how'] as String?, why = det['reason']! as String;
        final w = switch (det['level']) {
          'sure' => _w('language_text'),
          'likely' => _w('language_text_weak'),
          _ => 0.0,
        };
        final tagged = lang != null && w > 0 && how == 'words' ? _wordsAgainstTag19(t, lang) : null;
        if (tagged != null) {
          t.notes.add('$why, but its tag says ${rules.nameEn(tagged)}, for which the rules have no word list: the tag stands');
        } else if (lang != null && w > 0) {
          t.addLang(lang, w, 'text', why);
        } else if (lang != null && t._lev.isEmpty) {
          t.notes.add(checkLanguageNote(det, rules));
        }
        final kd = t.textKind = textKindDetail(cues, rules, duration: _duration, rawCues: raw);
        final kind = kd['kind'] as String?, kwhy = kd['reason']! as String;
        final sc0 = t.scores();
        final told = [for (final k in const ['ad', 'easy', 'easy_ad']) if ((sc0[k] ?? 0) >= rules.likely) k];
        if (kind == 'sdh' && (told.isNotEmpty || t.dubLines)) {
          // rules 1.15: what the flag, the title or the file name says (an AD text, easy-language subtitles, the dub's
          // lines) wins over the SDH guess from the text: 'Name: line' is the dub's own format and an AD text reads
          // on-screen text ('Title: ...'), neither is a speaker label
          t.notes.add("$kwhy (not taken as SDH: ${told.isEmpty ? "the dub's lines" : 'the flag, title or file name says ${told.join(' / ')}'})");
        } else if (kind == 'sdh' || kind == 'forced') {
          t.add(kind!, _w('sound_weak') + 0.2, 'text', kwhy);
        } else if (kind == 'check') {
          weakKind = kwhy;
          t.notes.add(kwhy);
        } else if (kwhy.isNotEmpty) {
          t.notes.add(kwhy);
        }
      } else if (text != null && text.isNotEmpty) {
        final cues = parseCues(text);
        t.quality = subtitleQuality(cues);
        final (lang, w, why, how) = textLanguageHow(cues, rules);
        final tagged = lang != null && how == 'words' ? _wordsAgainstTag(t, lang) : null;
        if (tagged != null) {
          t.notes.add('$why, but its tag says ${rules.nameEn(tagged)}, for which the rules have no word list: the tag stands');
        } else if (lang != null) {
          t.addLang(lang, w, 'text', why);
        }
        final (kind, kwhy) = textKind(cues, rules);
        if (kind == 'sdh') {
          t.add('sdh', _w('sound_weak') + 0.2, 'text', kwhy);
        } else {
          t.notes.add(kwhy);
        }
      }
    }
    _decideLanguage(t, rules);
    final read = t.cues;
    if (read != null && read.isNotEmpty) {
      // Rules 1.12: lines left in another language (a Greek file with German cues) are seen by the audience.
      final fc = t.foreignCues = foreignCues(read, t.language, rules);
      if (fc != null && fc['flag'] == true) {
        final other = (fc['other']! as List).cast<List<Object?>>();
        t.notes.add('${other.length} of ${fc['cues']} cues are not in ${rules.nameEn(t.language)} '
            '(cues ${other.map((x) => x[0]).join(', ')})');
      }
    }
    final sc = t.scores();
    if (!sc.values.any((v) => v >= rules.likely)) {
      final keeps = (t.source == 'sidecar' || container == 'mkv' || container == 'mp4') && weakKind == null;
      final tail = weakKind != null
          ? ' (check it: the text has some SDH or forced signs)'
          : keeps
              ? ''
              : ' (the container loses flags: it could be SDH or forced)';
      t.add('full', keeps ? rules.sure : rules.likely, 'default', 'no SDH or forced flag, name or sound tags: full subtitles$tail');
    }
    _decideRole(t, rules);
  }

  Future<List<RecognisedTrack>> _embeddedSubs(String path, ProbeInfo info, String container) async {
    final out = <RecognisedTrack>[];
    var n = 0;
    for (final st in info.streams) {
      if (st.type != 'subtitle') continue;
      final t = RecognisedTrack._('subtitle', 'subtitle ${n + 1}',
          file: path,
          input: 0,
          stream: n,
          index: st.index,
          codec: st.codec,
          tags: {
            for (final k in const ['language', 'title', 'language_bcp47', 'language-ietf'])
              if (st.tags.containsKey(k)) k: st.tags[k]!,
          },
          flags: st.flags,
          source: 'embedded');
      final code = _nonEmpty(st.tags['language_bcp47']) ?? _nonEmpty(st.tags['language-ietf']) ?? st.tags['language'];
      final (lang, how) = rules.language(code);
      if (lang != null) {
        _tagLanguage(t, lang, how);
      } else if (code != null && code.isNotEmpty) {
        t.notes.add(how);
      }
      await _subtitle(t, container, textFile: path, textStream: n);
      out.add(t);
      n++;
    }
    return out;
  }

  Future<RecognisedTrack> _sidecarSub(String path, String container) async {
    final (lang, kind, isDefault, why, ext) = hasRules19(rules) ? sidecarNameInfo19(path, rules) : sidecarNameInfo(path, rules);
    final codec = switch (ext) {
      'srt' => 'subrip',
      'vtt' => 'webvtt',
      'ass' => 'ass',
      'ssa' => 'ssa',
      'sup' => 'hdmv_pgs_subtitle',
      'sub' => 'dvd_subtitle',
      _ => ext,
    };
    final t = RecognisedTrack._('subtitle', baseName(path),
        file: path, input: null, stream: 0, index: null, codec: codec, tags: const {}, flags: isDefault ? const ['default'] : const [], source: 'sidecar');
    if (hasRules19(rules)) t.variantHits.addAll(sidecarNameVariants(path, rules));
    // rules 1.15: one piece of evidence for the easy kinds
    final easyWhy = kind == 'easy' || kind == 'easy_ad'
        ? [for (final r in why) if (r.contains('easy-language') || (kind == 'easy_ad' && r.contains('audio description'))) r]
        : const <String>[];
    if (easyWhy.isNotEmpty) t.add(kind!, _w('file_name') + 0.1, 'file name', easyWhy.join('; '));
    for (final r in why) {
      if (easyWhy.contains(r)) continue;
      if (r.contains('SDH') || r.contains('forced') || r.contains('audio description')) {
        t.add(kind!, _w('file_name') + 0.1, 'file name', r);
      } else if (r.contains("'.dub.'") || r.contains("'.orig.'")) {
        t.notes.add(r); // rules 1.11: what the file is, not its language
        if (r.contains("'.dub.'")) t.dubLines = true; // rules 1.15: its 'Name: line' text is not SDH
      } else {
        t.addLang(lang!, _w('language_tag'), 'file name', r);
      }
    }
    if (ext == 'srt' || ext == 'vtt') {
      await _subtitle(t, container, textFile: path);
    } else if (ext == 'ass' || ext == 'ssa') {
      await _subtitle(t, container, textFile: path, textStream: 0);
    } else {
      await _subtitle(t, container);
    }
    return t;
  }
}
