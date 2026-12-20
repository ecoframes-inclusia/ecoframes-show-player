// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Spoken subtitles made by the laptop (0.56.0): the spoken track as one more phone version of the film ("EL - SUB",
/// role spoken, mono, phone-only), for this run of the player only. The show file never changes: the version is laid
/// over the item's `film_tracks` record when it is read for playing and naming ([FilmTracksRecord.played]), on the
/// first phone-only place the film's live mapping leaves empty, with the track as an extra audio file for mpv
/// (`audio_files`, its track the one after the film's own). Anything missing (a film that does not play its live
/// mapping, no free place, the track's file gone, the film changed) and the film plays exactly as before.
///
/// 0.57.4 (S, we on 2026-11-24: "mix the original at the back"): the film's Original (position 1, its mono mix)
/// under the voice in the spoken place only, [spokenUnderDb] lower than its own level, ducked a further ~10 dB while the
/// voice speaks (sidechaincompress keyed by the voice, as the phone app ducks under its own voice). The Original's own
/// place, the hall and every other place are untouched: its chain's output is split ([withSpokenVersion]).
library;

import 'dart:io';

import '../show/show.dart';
import '../tracks/film_proposal.dart';
import '../tracks/live_audio.dart';
import '../tracks/track_plan.dart';
import 'spoken_track.dart';

/// The spoken version's role (the profile's `spoken`) and its words in Greek (our card).
const spokenRole = 'spoken';
const spokenProgramInfoEl = 'Εκφωνημένοι υπότιτλοι';

/// Where the spoken version goes in a film's live mapping.
class SpokenPlace {
  const SpokenPlace({required this.index, required this.slot, required this.usb, required this.aid});

  /// The place's index in the layout ([usbPlaces]), its slot (V6 ...), its USB channel (1-based) and the mpv audio
  /// track the extra file becomes.
  final int index;
  final String slot;
  final int usb;
  final int aid;
}

/// 0.57.4 (S): how far under its own level the Original plays in the spoken place (Settings: off, low, medium).
const spokenUnderDb = {'off': null, 'low': -16.0, 'medium': -10.0};

/// The default: medium.
const spokenUnderDefault = 'medium';

/// The anullsrc of an empty mono place [k] named [name] in a live graph (track_plan's buildGraph).
String _emptyPlace(int k, String name) => 'anullsrc=r=48000:cl=mono,channelmap=map=0-$name:channel_layout=$name[a$k]';

/// The highest `[aidN]` the graph reads.
int _maxAid(String graph) =>
    RegExp(r'\[aid(\d+)\]').allMatches(graph).map((m) => int.parse(m[1]!)).fold(0, (a, b) => a > b ? a : b);

/// The first phone-only place [raw] (an item's `film_tracks`) leaves empty, or why there is none: `not_live` (the film
/// does not play its live mapping), `no_phones` (a layout without phone-only places), `full`, `audio_files` (the
/// mapping already loads files of its own). [audioTracks]: the film's own audio tracks.
/// 0.57.8 (the second spoken language): [spokenFiles] spoken tracks are laid over [raw] already (their files are the
/// mapping's only ones); [skip] free places are left for the spoken versions before this one (a preparation while the
/// first is not laid over).
({SpokenPlace? place, String? why}) spokenPlaceOf(Object? raw, {required int audioTracks, int spokenFiles = 0, int skip = 0}) {
  final rec = FilmTracksRecord.fromJson(raw);
  final live = rec?.live;
  if (rec == null || !rec.playsLive || live == null) return (place: null, why: 'not_live');
  final layout = live.usbLayout;
  final places = usbPlaces[layout];
  final room = layoutPlaces(layout);
  if (places == null || room.phones == 0) return (place: null, why: 'no_phones');
  if (live.audioFiles.length != spokenFiles || _maxAid(live.graph) > audioTracks + spokenFiles) return (place: null, why: 'audio_files');
  var left = skip;
  final card = places.length > 8 || isHallLayout(layout) || layout == 'mono16' ? usbPlaces['mono16']! : usbPlaces['mono8']!;
  final used = {for (final b in rec.broadcasts) ...(b['usb'] is List ? (b['usb'] as List).whereType<num>().map((x) => x.toInt()) : const <int>[])};
  // the phone-only places come after the Auracast ones (a hall layout's first place is the hall's pair)
  for (var k = room.auracast; k < places.length; k++) {
    final name = places[k];
    if (name.contains('+')) continue;
    final usb = card.indexOf(name) + 1;
    if (usb <= 0 || used.contains(usb) || !live.graph.contains(_emptyPlace(k, name))) continue;
    if (left-- > 0) continue;
    return (place: SpokenPlace(index: k, slot: positionNames[k], usb: usb, aid: audioTracks + spokenFiles + skip + 1), why: null);
  }
  return (place: null, why: 'full');
}

/// [raw] with the spoken version on [place]: its broadcast (phone-only, role spoken) after the others, the graph's
/// empty place reading the track instead, and the track in `live.audio_files`.
/// 0.57.8: [tag] makes the graph's labels of a second spoken version its own ('' for the first: its graph as in 0.57.7);
/// the track goes after the files laid over before it.
Map<String, Object?> withSpokenVersion(Map<Object?, Object?> raw, SpokenPlace place, SpokenTrack track,
    {required String name, required String programInfo, double? underDb, String tag = ''}) {
  final out = raw.cast<String, Object?>().map((k, v) => MapEntry(k, v));
  final live = (raw['live'] as Map).cast<String, Object?>().map((k, v) => MapEntry(k, v));
  final places = usbPlaces['${live['usb_layout']}']!;
  final pname = places[place.index];
  final voice = '[aid${place.aid}]aformat=sample_fmts=fltp:channel_layouts=mono,aresample=48000,apad';
  var graph = '${live['lavfi_complex']}';
  final under = underDb == null ? null : spokenUnderGraph(graph, places, underDb, label: 'sporig$tag');
  if (under != null) graph = under.graph;
  graph = graph.replaceFirst(
      _emptyPlace(place.index, pname),
      under == null
          ? '$voice,channelmap=map=0-$pname:channel_layout=$pname[a${place.index}]'
          // the voice, and the Original under it ducked by the voice (the Original first: the mix ends with the film)
          : '$voice,asplit=2[spv$tag][spk$tag];${under.chain}[spo$tag];[spo$tag][spk$tag]sidechaincompress=threshold=0.008:ratio=2:attack=20:release=400:makeup=1[spd$tag];'
              '[spd$tag][spv$tag]amix=inputs=2:duration=first:normalize=0,channelmap=map=0-$pname:channel_layout=$pname[a${place.index}]');
  live['lavfi_complex'] = graph;
  live['audio_files'] = [...(live['audio_files'] is List ? live['audio_files'] as List : const []), track.path];
  out['live'] = live;
  out['broadcasts'] = [
    ...(raw['broadcasts'] is List ? raw['broadcasts'] as List : const []),
    {
      'slot': place.slot,
      'usb': [place.usb],
      'role': spokenRole,
      'language': track.lang,
      'name': name,
      'program_info': programInfo,
      'auracast': false,
      'status': 'operator',
      'how': 'spoken',
      'track_channels': 1,
      'spoken': {'lines': track.lines, 'characters': track.characters, 'provider': track.provider},
    },
  ];
  return out;
}

/// 0.57.4 (S): [graph] with the Original's place (position 1, `[a0]`) split once more for the spoken place: the graph
/// and the chain that gives its mono mix [underDb] lower (to be ended with a label); null when the graph has no such
/// place or is split for [label] already. 0.57.8: a graph split for a first spoken version gets one more output
/// ([label], the second's).
({String graph, String chain})? spokenUnderGraph(String graph, List<String> places, double underDb, {String label = 'sporig'}) {
  if (places.isEmpty || graph.contains('[$label]')) return null;
  final parts = graph.split(';');
  final split = parts.indexWhere((p) => p.startsWith('[a0sp]asplit='));
  if (split >= 0) {
    final m = RegExp(r'^\[a0sp\]asplit=(\d+)(.*)$').firstMatch(parts[split]);
    if (m == null) return null;
    parts[split] = '[a0sp]asplit=${int.parse(m[1]!) + 1}${m[2]}[$label]';
  } else {
    final i = parts.indexWhere((p) => p.endsWith('[a0]'));
    if (i < 0) return null;
    parts[i] = '${parts[i].substring(0, parts[i].length - 4)}[a0sp]';
    parts.insert(i + 1, '[a0sp]asplit=2[a0][$label]');
  }
  final mono = places[0].contains('+') ? 'pan=mono|c0=0.5*c0+0.5*c1' : 'pan=mono|c0=c0';
  return (
    graph: parts.join(';'),
    chain: '[$label]$mono,aformat=sample_fmts=fltp:channel_layouts=mono,volume=${underDb.toStringAsFixed(1)}dB',
  );
}

/// One film's spoken version for this run.
class SpokenVersion {
  const SpokenVersion(
      {required this.film, required this.track, required this.place, required this.name, required this.programInfo, this.size, this.filmAudioTracks});

  /// The item's film as the show file writes it, and its size when the track was made (another size: not laid over).
  final String film;

  /// 0.57.8: the film's own audio tracks when they were read (mpv numbers the spoken files after them).
  final int? filmAudioTracks;

  int get audioTracks => filmAudioTracks ?? place.aid - 1;
  final int? size;
  final SpokenTrack track;
  final SpokenPlace place;
  final String name;
  final String programInfo;
}

/// How an item's spoken version stands, for the pre-show row and the Inclusia panel.
class SpokenStatus {
  const SpokenStatus.ready(SpokenVersion this.version)
      : why = null,
        progress = null;
  const SpokenStatus.working(double this.progress)
      : version = null,
        why = null;
  const SpokenStatus.notReady(String this.why)
      : version = null,
        progress = null;

  final SpokenVersion? version;

  /// 0..1 while it is made.
  final double? progress;

  /// Why there is none: [TtsException]'s and [SpokenBuildException]'s codes, or [spokenPlaceOf]'s.
  final String? why;

  bool get ready => version != null;
}

/// The spoken versions of this run, by item id. Empty (the feature off) changes nothing anywhere.
class SpokenVersions {
  SpokenVersions._();

  static final instance = SpokenVersions._();

  final _status = <String, SpokenStatus>{};

  /// 0.57.8 (our card "Player change: two languages", 2026-11-26): the second language's versions, by item id
  /// (its own phone place, after the first's). Empty: every film as in 0.57.7.
  final _second = <String, SpokenStatus>{};

  /// The second language (ISO 639-3) of this run, or null.
  String? secondLang;

  /// 0.57.4 (S): the Original under the voice (dB under its own level; null: off), Settings' choice; read when a film is
  /// laid over (a film already loaded keeps what it had).
  double? underDb = spokenUnderDb[spokenUnderDefault];

  /// The items with a status (the feature on): the pre-show row shows them.
  Map<String, SpokenStatus> get statuses => Map.unmodifiable(_status);

  SpokenStatus? of(String itemId) => _status[itemId];

  void set(String itemId, SpokenStatus s) {
    _status[itemId] = s;
    _hook();
  }

  void remove(String itemId) {
    _status.remove(itemId);
    _hook();
  }

  /// 0.57.8: the second language's statuses (the pre-show rows and the log read them).
  Map<String, SpokenStatus> get secondStatuses => Map.unmodifiable(_second);

  SpokenStatus? ofSecond(String itemId) => _second[itemId];

  void setSecond(String itemId, SpokenStatus s) {
    _second[itemId] = s;
    _hook();
  }

  void clear() {
    _status.clear();
    _second.clear();
    _hook();
  }

  void _hook() => filmTracksOverlay = _status.values.any((s) => s.ready) || _second.values.any((s) => s.ready) ? _overlay : null;

  /// The version [v] usable on [item]'s film as it is now.
  static bool _usable(SpokenVersion? v, ShowItem item, Map<Object?, Object?> raw) =>
      v != null && item.film == v.film && !(v.size != null && raw['size'] is int && raw['size'] != v.size) && File(v.track.path).existsSync();

  Object? _overlay(ShowItem item, Object? raw) {
    if (raw is! Map || raw['live'] is! Map) return raw;
    var out = raw;
    var files = 0;
    final v = _status[item.id]?.version;
    if (_usable(v, item, raw)) {
      // the place must still be empty (the operator may have chosen the versions again)
      final again = spokenPlaceOf(raw, audioTracks: v!.audioTracks);
      if (again.place?.index == v.place.index) {
        out = withSpokenVersion(raw, v.place, v.track, name: v.name, programInfo: v.programInfo, underDb: underDb);
        files = 1;
      }
    }
    // 0.57.8: the second language on the next free phone place (the first's, when the first is not there)
    final w = _second[item.id]?.version;
    if (_usable(w, item, raw)) {
      final at = spokenPlaceOf(out, audioTracks: w!.audioTracks, spokenFiles: files);
      if (at.place != null) {
        out = withSpokenVersion(out, at.place!, w.track, name: w.name, programInfo: w.programInfo, underDb: underDb, tag: '2');
      }
    }
    return out;
  }
}

/// A reason in words (the pre-show row, Settings; the Greek in the app's translations).
String spokenWhyWords(String why) => switch (why) {
      'no_key' => 'no key in Settings',
      'bad_key' => 'the provider refused the key',
      'offline' => 'no internet while it was made',
      'quota' => "the provider's limit was reached",
      'limit' => "this month's allowance is used up",
      'engine' => 'the laptop voice failed',
      'http' => 'the provider answered with an error',
      'too_long' => 'a line is too long for the provider',
      'not_live' => 'the film does not play its own versions (Sound and languages)',
      'no_phones' => "the show's USB layout has no phone-only places",
      'full' => 'every phone-only place is taken',
      'audio_files' => 'the film already plays extra audio files',
      'no_text' => 'no reader file and no subtitle list in the language',
      'probe' => 'the film could not be read',
      'disk' => 'the track could not be written',
      'cancelled' => 'stopped',
      'off' => 'off in Settings',
      'no_voice' => 'the laptop voice is not installed',
      _ => why,
    };
