// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.51.0 (P17, ADR-0036 as amended 2026-10-30): stereo versions when there is room. The operator decides every version
/// with the Sound switch **Auto / Mono / Stereo** (we: "keep auto on show player. the operator desides auto/ mono/
/// stereo"; no mono copy anywhere). Auto = stereo when the version's track is stereo or wider (5.1 / 7.1 folded by the
/// downmix) AND it fits; it always says its result and why. Per-kind starting values: original, dub, AD, kids = Auto;
/// clear dialogue / hard of hearing and spoken subtitles = Mono.
///
/// A stereo version is a pair of USB channels starting on an odd one (1+2 ... 15+16, L odd, R even): its position in the
/// film's plan is odd and the next position stays empty. Phones first (ADR-0036 phase S2): in the phone-only places the
/// stereo versions come first, then the mono ones. On the Auracast places (the layout round, S3, comes later) only a
/// version the operator set to Stereo takes a pair (two slots per language: the next broadcast carries nothing in this
/// film); Auto keeps them mono. A hub whose firmware sends every version in mono (`info.stereo` 0 and 0, or absent)
/// gets every version in mono, said in plain words; nothing breaks. Consequences are said, never blocking.
///
/// 0.51.1 (P17b): while `info.stereo.broadcasts` is 0 (until ADR-0036 S3) an Auracast row stays mono whatever its switch
/// says, and the row says why in plain words ("untick Auracast to send it in stereo to phones"): its phone copy plays the
/// same USB channel, so it is mono too. The summary says what limits more stereo: the USB channels or the encoder.
library;

import '../msg.dart';
import 'live_audio.dart' show layoutPlaces;
import 'track_plan.dart' show slotWord;

/// The Sound switch of a version row.
enum SoundSwitch {
  auto('auto'),
  mono('mono'),
  stereo('stereo');

  const SoundSwitch(this.json);
  final String json;

  static SoundSwitch? of(Object? v) => values.where((c) => c.json == v).firstOrNull;
}

/// The per-kind starting value (the festival plan's defaults, ADR-0036 point 1): clear dialogue / hard of hearing and
/// spoken subtitles Mono, every other kind Auto. [role]: media's audio role (original, dub, ad, hoh, kids, easy,
/// commentary, spoken, narration ...).
SoundSwitch defaultSound(String? role) => switch (role) { 'hoh' || 'clear' || 'spoken' || 'tts' => SoundSwitch.mono, _ => SoundSwitch.auto };

/// The most stereo phone streams a film may have (ADR-0036: phones up to 8 stereo).
const stereoPhonesMost = 8;

/// `info.stereo` (control-api.md "The hub's stereo capacity"): how many phone streams and Auracast broadcasts the hub's
/// firmware sends in stereo at once, and the line every screen shows. Absent (an older hub) = 0 and 0.
class StereoRoom {
  const StereoRoom({this.phoneStreams = 0, this.broadcasts = 0, this.text = '', this.known = false});

  /// No hub, or a hub without the field.
  static const none = StereoRoom();

  final int phoneStreams;
  final int broadcasts;

  /// The hub's own words ("This firmware sends every version in mono.").
  final String text;

  /// The hub wrote the field.
  final bool known;

  bool get any => phoneStreams > 0 || broadcasts > 0;

  static StereoRoom fromInfo(Object? info) {
    final s = info is Map ? info['stereo'] : null;
    if (s is! Map) return none;
    int n(Object? v) => v is num ? v.toInt().clamp(0, 16) : 0;
    return StereoRoom(phoneStreams: n(s['phone_streams']), broadcasts: n(s['broadcasts']), text: '${s['text'] ?? ''}', known: true);
  }
}

/// One version of the film's plan as the Sound switch sees it.
class SoundVersion {
  const SoundVersion({
    required this.n,
    required this.slot,
    this.role,
    this.trackChannels,
    this.auracast = false,
    this.chosen,
    this.label = '',
  });

  /// Its position in the plan (1-based; 1..4 the Auracast places, then the phone-only places).
  final int n;
  final String slot;

  /// media's audio role.
  final String? role;

  /// The channels of its track (1 mono, 2 stereo, 6 / 8 = 5.1 / 7.1); null = not known.
  final int? trackChannels;
  final bool auracast;
  /// The operator's choice in the row (null: the kind's starting value).
  final SoundSwitch? chosen;

  /// Its name in the words ("French", "AD (Greek)").
  final String label;

  /// The operator's choice, else the kind's starting value.
  SoundSwitch get choice => chosen ?? defaultSound(role);

  /// The operator changed it from the kind's starting value.
  bool get changed => chosen != null && chosen != defaultSound(role);

  bool get wide => (trackChannels ?? 0) >= 2;
}

/// What became of one version.
class SoundDecision {
  const SoundDecision({required this.version, required this.stereo, required this.reason, this.notes = const [], required this.at});

  final SoundVersion version;

  /// It goes out in stereo (its pair: USB [at] and [at] + 1).
  final bool stereo;

  /// The result and why, for the row: "Auto: stereo", "Auto: mono (no room: USB 15 of 16)", "Mono (chosen)".
  final Msg reason;

  /// Consequences in plain words (never blocking): "HOH in stereo: many hearing aids take only mono standard quality".
  final List<Msg> notes;

  /// Its new position in the plan (= its first USB channel, 1-based).
  final int at;

  /// Its USB channels (1-based): one, or the pair.
  List<int> get usb => stereo ? [at, at + 1] : [at];
}

/// The film's Sound plan: each version's decision, the places, and the summary line.
class SoundPlan {
  const SoundPlan({required this.decisions, required this.places, required this.auracastPlaces, required this.room, required this.summary, this.silent = const []});

  final List<SoundDecision> decisions;

  /// The card's channels (the plan's places) and how many of them are Auracast places.
  final int places;
  final int auracastPlaces;
  final StereoRoom room;

  /// "3 in stereo, USB channels 9 of 16; the encoder: room for 2 more stereo phone streams".
  final Msg summary;

  /// Auracast positions left empty for a stereo pair's right channel (that broadcast carries nothing in this film).
  final List<int> silent;

  int get stereoCount => decisions.where((d) => d.stereo).length;

  /// USB channels the film uses.
  int get usbUsed => decisions.fold(0, (a, d) => a + d.usb.length);

  /// Nothing goes out in stereo: the plan is the film's own (no positions move).
  bool get allMono => stereoCount == 0;

  SoundDecision? of(String slot) => decisions.where((d) => d.version.slot == slot).firstOrNull;

  /// By the version's old position: its new one and its channels (for the graph and the record).
  Map<int, SoundDecision> get byN => {for (final d in decisions) d.version.n: d};
}

String _kindWord(String? role) => switch (role) {
      'hoh' || 'clear' => 'HOH',
      'ad' || 'narration' => 'AD',
      'kids' => 'Kids',
      'spoken' || 'tts' => 'Spoken subtitles',
      'easy' => 'Easy',
      'easy_ad' => 'Easy AD',
      'commentary' => 'Commentary',
      _ => '',
    };

/// The consequences of [v] in stereo, in plain words (ADR-0036 point 6), never blocking.
List<Msg> stereoNotes(SoundVersion v, {required bool stereo}) {
  if (!stereo) return const [];
  final kind = _kindWord(v.role);
  return [
    if (v.role == 'hoh' || v.role == 'clear')
      Msg('sound.note.hoh', '$kind in stereo: many hearing aids take only mono standard quality', {'kind': kind})
    else if (v.role == 'ad' || v.role == 'narration' || v.role == 'easy_ad')
      Msg('sound.note.ad', '$kind in stereo: for headphones; single hearing aids hear one side', {'kind': kind})
    else if (v.role == 'spoken' || v.role == 'tts')
      const Msg('sound.note.spoken', 'Spoken subtitles in stereo: one voice gains nothing from two sides'),
    if (v.auracast)
      // (0.52.1, P19: that broadcast is switched off between films; in show mode Inclusia keeps it on air, silent)
      Msg('sound.note.auracast', '${v.label.isEmpty ? slotWord(v.slot) : v.label} in stereo takes two Auracast slots (left and right); the next broadcast is not used in this film',
          {'label': v.label, 'slot': v.slot}),
    if (v.trackChannels == 1) const Msg('sound.note.mono_track', 'its track is mono: both sides carry the same sound'),
  ];
}

/// Decides [versions] (in the plan's order: the festival plan's languages first, then the film's) for a card of
/// [places] channels in [layout], with the hub's [room]. A plan without phone or Auracast room for stereo, or a
/// layout without places of its own (pairs, mono4), keeps every version mono at its position.
SoundPlan planSound(List<SoundVersion> versions, {required String layout, required int places, StereoRoom room = StereoRoom.none}) {
  final aurPlaces = layoutPlaces(layout).auracast.clamp(0, places);
  final perChannel = layout == 'mono8' || layout == 'mono16';
  // 1. the result per version, before the places
  final want = <SoundVersion, bool>{};
  final why = <SoundVersion, Msg>{};
  var stereoPhones = 0, stereoAur = 0;
  // the phone-only places the versions take: each one, each stereo one more (the Auracast places in step 2)
  final phonePlaces = places - aurPlaces;
  var used = versions.where((v) => !v.auracast).length;
  Msg monoWhy(SoundVersion v, String code, String en, [Map<String, Object?> a = const {}]) =>
      Msg('sound.$code', v.choice == SoundSwitch.auto ? 'Auto: mono ($en)' : 'Mono: $en', {'auto': v.choice == SoundSwitch.auto, ...a});
  for (final v in versions) {
    if (v.choice == SoundSwitch.mono) {
      want[v] = false;
      why[v] = Msg('sound.mono', v.changed ? 'Mono (chosen)' : 'Mono', {'chosen': v.changed});
      continue;
    }
    final auto = v.choice == SoundSwitch.auto;
    if (!perChannel) {
      want[v] = false;
      why[v] = monoWhy(v, 'no_layout', 'this sound card layout has no stereo places');
      continue;
    }
    if (auto && !v.wide) {
      want[v] = false;
      why[v] = Msg('sound.auto_mono_track', v.trackChannels == null ? 'Auto: mono (its track is not read yet)' : 'Auto: mono (its track is mono)',
          {'known': v.trackChannels != null});
      continue;
    }
    if (!room.known || !room.any) {
      want[v] = false;
      why[v] = monoWhy(v, 'hub_mono', room.text.isNotEmpty ? room.text : 'this Inclusia sends every version in mono', {'text': room.text});
      continue;
    }
    if (v.auracast && room.broadcasts <= 0) {
      // 0.51.1 (P17b): the hub sends no Auracast broadcast in stereo yet (ADR-0036 S3): never a slot count, the plain reason
      want[v] = false;
      why[v] = Msg(
          'sound.auracast_mono',
          auto
              ? 'Auto: mono (on Auracast; stereo works on phone-only versions)'
              : 'Mono on Auracast: stereo works on phone-only versions; this version is on Auracast, so it stays mono there '
                  '(untick Auracast to send it in stereo to phones)',
          {'auto': auto});
      continue;
    }
    if (v.auracast && auto) {
      want[v] = false;
      why[v] = const Msg('sound.auto_auracast', 'Auto: mono (Auracast in stereo only when you choose Stereo: it takes two slots)');
      continue;
    }
    if (v.auracast && stereoAur >= room.broadcasts && room.phoneStreams <= stereoPhones) {
      want[v] = false;
      why[v] = monoWhy(v, 'no_encoder', 'Inclusia sends at most ${room.phoneStreams} stereo phone streams', {'n': room.phoneStreams});
      continue;
    }
    if (stereoPhones >= room.phoneStreams || stereoPhones >= stereoPhonesMost) {
      final most = room.phoneStreams < stereoPhonesMost ? room.phoneStreams : stereoPhonesMost;
      want[v] = false;
      why[v] = monoWhy(v, 'no_encoder', 'Inclusia sends at most $most stereo phone streams', {'n': most});
      continue;
    }
    if (!v.auracast && used + 1 > phonePlaces) {
      final u = used + aurPlaces;
      want[v] = false;
      why[v] = monoWhy(v, 'no_room', 'no room: USB $u of $places', {'used': u, 'places': places});
      continue;
    }
    want[v] = true;
    if (!v.auracast) used++;
    stereoPhones++;
    if (v.auracast) stereoAur++;
    why[v] = Msg('sound.stereo', auto ? 'Auto: stereo' : (v.changed ? 'Stereo (chosen)' : 'Stereo'), {'auto': auto, 'chosen': v.changed});
  }
  // 2. the places: Auracast in their order (a stereo one on an odd place, the next left empty); the phone-only places
  // with the stereo versions first
  final at = <SoundVersion, int>{};
  final silent = <int>[];
  var p = 1;
  final aur = versions.where((v) => v.auracast).toList();
  for (final (i, v) in aur.indexed) {
    if (want[v] == true) {
      final first = p.isEven ? p + 1 : p;
      // the pair, and a place for each Auracast version after it
      if (first + 1 + (aur.length - i - 1) > aurPlaces) {
        want[v] = false;
        stereoPhones--;
        why[v] = monoWhy(v, 'no_slots', 'no two Auracast slots left', const {});
      } else {
        if (first != p) silent.add(p);
        silent.add(first + 1);
        p = first;
      }
    }
    at[v] = p;
    p += want[v] == true ? 2 : 1;
  }
  final phoneStart = aurPlaces + 1;
  var q = phoneStart;
  final phones = versions.where((v) => !v.auracast).toList();
  for (final v in [...phones.where((v) => want[v] == true), ...phones.where((v) => want[v] != true)]) {
    if (want[v] == true && q.isEven) q++;
    at[v] = q;
    q += want[v] == true ? 2 : 1;
  }
  if (versions.every((v) => want[v] != true)) {
    // nothing in stereo: every version keeps its position
    for (final v in versions) {
      at[v] = v.n;
    }
    silent.clear();
  }
  final decisions = [
    for (final v in versions) SoundDecision(version: v, stereo: want[v] == true, reason: why[v]!, notes: stereoNotes(v, stereo: want[v] == true), at: at[v]!),
  ];
  final s = decisions.where((d) => d.stereo).length;
  final usb = decisions.fold(0, (a, d) => a + d.usb.length);
  final roomLeft = (room.phoneStreams < stereoPhonesMost ? room.phoneStreams : stereoPhonesMost) - s;
  // 0.51.1 (P17b): what limits more stereo: a mono version in stereo takes one USB channel more, so the channels left can
  // limit before the encoder does (6 stereo of 10 streams: USB 16 of 16, the encoder's 8 no longer the limit)
  final usbLeft = places - usb;
  final byUsb = roomLeft > 0 && usbLeft < roomLeft;
  final more = byUsb ? usbLeft : roomLeft;
  String streams(int n) => '$n more stereo phone stream${n == 1 ? '' : 's'}';
  final summary = !room.known || !room.any
      ? Msg('sound.summary_mono', 'Every version in mono: ${room.text.isNotEmpty ? room.text : 'this Inclusia sends every version in mono'} (USB channels $usb of $places)',
          {'text': room.text, 'usb': usb, 'places': places})
      : Msg(
          'sound.summary',
          '$s in stereo, USB channels $usb of $places'
              '${byUsb ? (usbLeft <= 0 ? ': all in use, so no more stereo fits' : ': room for ${streams(usbLeft)}') : '; the encoder: ${roomLeft <= 0 ? 'no room for more stereo phone streams' : 'room for ${streams(roomLeft)}'}'}',
          {'stereo': s, 'usb': usb, 'places': places, 'room': more < 0 ? 0 : more, 'limit': byUsb ? 'usb' : 'encoder'});
  return SoundPlan(decisions: decisions, places: places, auracastPlaces: aurPlaces, room: room, summary: summary, silent: silent);
}
