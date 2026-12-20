// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, our item 33 of 2026-10-28: "we also need to add support for other multichannel internal or
/// external cards connected"; the design notes of the player "Version 0.49.0 (P15)"): ANY MULTICHANNEL SOUND CARD.
///
/// Besides Inclusia's card (`hub`) and the laptop's own output (`hall`, `laptop`), a show may play to any Windows sound
/// device (WASAPI, internal or USB/Thunderbolt: 2, 4, 6, 8 ... 16 outputs): `audio.output` "card" and the show file's
/// `audio.card` (an addition: the card's mpv id and Windows name, its outputs, the bits of its format, its channel mask
/// and the ROUTES). The film plays as it would to Inclusia (its versions on the show's USB channels: a prepared master,
/// the live mapping of its own tracks, or one track on the first channel), then one `pan` ([cardPatchFilter]) puts each
/// version on the card's physical outputs as the routes say (one version per output, a version on several outputs),
/// e.g. the hall's sound on outputs 1-2, the audio description on 3, a dubbed language on 4 for an infrared or FM
/// transmitter or a headphone amplifier. Exclusive mode, 48 kHz, the card's own channel layout (its mask from Windows:
/// output n is the n-th position of the mask, so nothing is remapped); [cardToneWav] names each output while it plays
/// (its number in beeps, then a 1 kHz tone) through [cardToneFilter].
///
/// The list of devices comes from Windows (the registry: each output's device format, [WaveFormat.fromRegistryBlob])
/// and from mpv (`--audio-device=help`, [parseMpvAudioDevices]: the ids mpv opens). Phones and Auracast stay with
/// Inclusia: a card has no network streams.
library;

import 'dart:typed_data';

import '../checks/check.dart';
import '../checks/hub_card.dart';
import '../checks/probes.dart';
import '../msg.dart';
import '../testsignals/sound_check.dart' show beeps, join, silence, sine;
import '../voice/wav_io.dart' show wavOfChannels;

// ---- what Windows says about a device ------------------------------------------------------------------------------

/// A sound format as Windows keeps it for an output (PKEY_AudioEngine_DeviceFormat, the format the device opens in;
/// PKEY_AudioEngine_OEMFormat, the driver's own).
class WaveFormat {
  const WaveFormat({required this.channels, required this.rate, required this.bits, int? validBits, this.mask, this.float = false})
      : validBits = validBits ?? bits;

  final int channels;
  final int rate;

  /// The container's bits (16, 24 or 32) and the bits that carry sound (24 in a 32-bit container).
  final int bits;
  final int validBits;

  /// WAVEFORMATEXTENSIBLE's speaker mask (0x33 = quad, 0x63F = 7.1, 0xFFFF = sixteen positions); null = none given.
  final int? mask;

  /// IEEE float samples (else PCM).
  final bool float;

  /// "48 kHz 24-bit", "44.1 kHz 16-bit", "48 kHz 32-bit float".
  String get label {
    final k = rate % 1000 == 0 ? '${rate ~/ 1000}' : (rate / 1000).toStringAsFixed(1);
    return '$k kHz $validBits-bit${float ? ' float' : ''}';
  }

  /// The registry's value: an 8-byte header (VT_BLOB and its size), then WAVEFORMATEX (or WAVEFORMATEXTENSIBLE: its
  /// valid bits, mask and sub-format). Null when it is not one.
  static WaveFormat? fromRegistryBlob(List<int> b) {
    if (b.length < 8 + 16) return null;
    final d = ByteData.sublistView(Uint8List.fromList(b));
    const o = 8;
    final tag = d.getUint16(o, Endian.little);
    final channels = d.getUint16(o + 2, Endian.little);
    final rate = d.getUint32(o + 4, Endian.little);
    final bits = d.getUint16(o + 14, Endian.little);
    if (channels == 0 || rate == 0 || bits == 0) return null;
    if (tag == 0xFFFE && b.length >= o + 40) {
      final valid = d.getUint16(o + 18, Endian.little);
      final mask = d.getUint32(o + 20, Endian.little);
      final sub = d.getUint32(o + 24, Endian.little); // the sub-format GUID's first part: 1 PCM, 3 float
      return WaveFormat(channels: channels, rate: rate, bits: bits, validBits: valid == 0 ? bits : valid, mask: mask, float: sub == 3);
    }
    return WaveFormat(channels: channels, rate: rate, bits: bits, float: tag == 3);
  }

  @override
  bool operator ==(Object other) =>
      other is WaveFormat &&
      other.channels == channels &&
      other.rate == rate &&
      other.bits == bits &&
      other.validBits == validBits &&
      other.mask == mask &&
      other.float == float;

  @override
  int get hashCode => Object.hash(channels, rate, bits, validBits, mask, float);
}

/// One line of mpv's `--audio-device=help`: `'wasapi/{guid}' (Speakers (Realtek High Definition Audio))`.
class MpvAudioDevice {
  const MpvAudioDevice(this.id, this.name);

  final String id;
  final String name;
}

/// mpv's `--audio-device=help` (every line `  'id' (name)`; the first line and `auto` are not devices).
List<MpvAudioDevice> parseMpvAudioDevices(String text) {
  final re = RegExp(r"^\s*'([^']+)'\s+\((.*)\)\s*$");
  return [
    for (final line in text.split(RegExp(r'\r?\n')))
      if (re.firstMatch(line) case final m? when m[1] != 'auto') MpvAudioDevice(m[1]!, m[2]!),
  ];
}

/// The endpoint's GUID in lower case ("{49f670a1-...}") from an mpv id (`wasapi/{guid}`,
/// `wasapi/{0.0.0.00000000}.{guid}`) or a Windows one; null when there is none.
String? endpointGuid(String? id) {
  if (id == null) return null;
  final all = RegExp(r'\{[0-9A-Fa-f-]{36}\}').allMatches(id).toList();
  return all.isEmpty ? null : all.last[0]!.toLowerCase();
}

/// A sound device as Settings > Sound lists it: its outputs and formats from Windows.
class SoundCard {
  const SoundCard({
    required this.id,
    required this.name,
    this.channels,
    this.formats = const [],
    this.usbId,
    this.inclusia = false,
    this.isDefault = false,
    this.inMpv,
  });

  /// mpv's id (`wasapi/{guid}`).
  final String id;
  final String name;

  /// Its outputs (the device format's channels, else what Windows mixes for it); null = unknown.
  final int? channels;

  /// The device format first, then the driver's own when it differs.
  final List<WaveFormat> formats;
  final String? usbId;

  /// One of Inclusia's cards (the hub output, never a "card" output).
  final bool inclusia;
  final bool isDefault;

  /// mpv lists it (null: mpv was not asked).
  final bool? inMpv;

  /// The device format's mask (the card's own layout); null = none known.
  int? get mask => formats.isEmpty ? null : formats.first.mask;

  /// The device format's container bits (16 or more).
  int get bits => formats.isEmpty ? 24 : formats.first.bits;

  /// "48 kHz 24-bit, 44.1 kHz 16-bit".
  String get formatsLabel => [for (final f in formats) f.label].join(', ');
}

/// The plugged-in outputs as Settings lists them: Windows' active outputs (their formats from the registry), and the
/// ones mpv knows ([mpv], from `--audio-device=help`; null: not asked). Inclusia's cards are marked.
List<SoundCard> soundCardsOf(List<AudioEndpoint> endpoints, {List<MpvAudioDevice>? mpv}) {
  final mpvGuids = mpv == null ? null : {for (final d in mpv) ?endpointGuid(d.id)};
  final out = <SoundCard>[];
  final seen = <String>{};
  for (final e in endpoints) {
    if (!e.active) continue;
    final g = endpointGuid(e.id);
    if (g != null) seen.add(g);
    final formats = <WaveFormat>[?e.deviceFormat, if (e.oemFormat != null && e.oemFormat != e.deviceFormat) e.oemFormat!];
    out.add(SoundCard(
      id: e.id,
      name: e.name,
      channels: e.deviceFormat?.channels ?? e.mixChannels,
      formats: formats,
      usbId: e.usbId,
      inclusia: hubCardOf(e) != null || (e.usbId?.toUpperCase().startsWith(hubVendorId) ?? false),
      isDefault: e.isDefault,
      inMpv: mpvGuids == null || g == null ? null : mpvGuids.contains(g),
    ));
  }
  // a device mpv lists that the registry did not give (its outputs unknown)
  for (final d in mpv ?? const <MpvAudioDevice>[]) {
    final g = endpointGuid(d.id);
    if (!d.id.startsWith('wasapi/') || g == null || seen.contains(g)) continue;
    out.add(SoundCard(id: 'wasapi/$g', name: d.name, inclusia: looksLikeHubCardName(d.name), inMpv: true));
  }
  return out;
}

/// The cards a "card" output may use: plugged in, not Inclusia's, two outputs or more (or not known).
List<SoundCard> multichannelChoices(List<SoundCard> cards) => [
      for (final c in cards)
        if (!c.inclusia && (c.channels == null || c.channels! >= 2)) c,
    ];

// ---- the card's layout ---------------------------------------------------------------------------------------------

/// The speaker positions in WAVEFORMATEXTENSIBLE's order (bit 0 = FL ...), as mpv names them.
const cardSpeakerNames = ['fl', 'fr', 'fc', 'lfe', 'bl', 'br', 'flc', 'frc', 'bc', 'sl', 'sr', 'tc', 'tfl', 'tfc', 'tfr', 'tbl', 'tbc', 'tbr'];

/// The most outputs a card output drives.
const maxCardChannels = 16;

/// The card's outputs by position: output n is the n-th position of [mask] (the card's own layout, so mpv and Windows
/// remap nothing); without a mask, or one with too few positions, the first [channels] positions (2 = FL FR,
/// 4 = FL FR FC LFE, 8 = 7.1's FL FR FC LFE BL BR FLC FRC).
List<String> cardSpeakers(int channels, [int? mask]) {
  final n = channels.clamp(1, cardSpeakerNames.length);
  if (mask != null && mask != 0) {
    final fromMask = [
      for (var b = 0; b < cardSpeakerNames.length; b++)
        if (mask & (1 << b) != 0) cardSpeakerNames[b],
    ];
    if (fromMask.length == n) return fromMask;
  }
  return cardSpeakerNames.sublist(0, n);
}

// ---- the show file's audio.card ------------------------------------------------------------------------------------

/// The show file's `audio.card` (0.49.0, item 33; the venue file's too): which card, its outputs and the routes.
class CardOutputConfig {
  const CardOutputConfig({this.id, required this.name, required this.channels, this.mask, this.bits = 24, this.routes});

  /// The key in the show file's (and the venue file's) `audio`.
  static const key = 'card';

  /// mpv's id when chosen (`wasapi/{guid}`; found again by [name] when Windows gave it another one).
  final String? id;

  /// Its Windows name ("Speakers (MOTU UltraLite-mk5)").
  final String name;

  /// Its outputs (2..16).
  final int channels;

  /// Its speaker mask (the card's own layout); null = the first positions.
  final int? mask;

  /// The container bits of its format: 16 opens 16-bit (mpv's s16), more opens 32-bit (s32, 24 bits in it).
  final int bits;

  /// Per output (index 0 = output 1): the USB channel (the version's place, as Inclusia's channels) it plays, null =
  /// silent; null = the default ([defaultCardRoutes]).
  final List<int?>? routes;

  /// mpv's `--audio-channels`: the card's own positions.
  String get mpvLayout => cardSpeakers(channels, mask).join('-');

  /// ffmpeg's layout for the `pan` (the same positions).
  String get ffLayout => cardSpeakers(channels, mask).map((s) => s.toUpperCase()).join('+');

  /// mpv's `--audio-format`.
  String get mpvFormat => bits <= 16 ? 's16' : 's32';

  /// The position names of output [n] (1-based): "FL".
  String speakerOf(int n) => cardSpeakers(channels, mask)[n - 1].toUpperCase();

  /// The routes for a show of [usbChannels] (its USB layout [layout]; `pairs` = stereo versions).
  List<int?> routesFor(int usbChannels, {String? layout}) {
    final r = routes ?? defaultCardRoutes(channels, usbChannels, pairs: layout == 'pairs');
    return [for (var i = 0; i < channels; i++) i < r.length ? r[i] : null];
  }

  /// The USB channel output [n] (1-based) plays; null = silent.
  int? routeOf(int n, int usbChannels, {String? layout}) => routesFor(usbChannels, layout: layout)[n - 1];

  /// The outputs (1-based) that play USB channel [usb].
  List<int> outputsOf(int usb, int usbChannels, {String? layout}) => [
        for (final (i, r) in routesFor(usbChannels, layout: layout).indexed)
          if (r == usb) i + 1,
      ];

  /// The same card with output [n] playing [usb] (null = silent).
  CardOutputConfig withRoute(int n, int? usb, {required int usbChannels, String? layout}) {
    final r = routesFor(usbChannels, layout: layout);
    r[n - 1] = usb;
    return CardOutputConfig(id: id, name: name, channels: channels, mask: mask, bits: bits, routes: r);
  }

  /// The same routes on another card ([c]): kept where it has the same outputs, else the default.
  CardOutputConfig onCard(SoundCard c) {
    final n = (c.channels ?? channels).clamp(1, maxCardChannels);
    return CardOutputConfig(id: c.id, name: c.name, channels: n, mask: c.mask, bits: c.bits, routes: n == channels ? routes : null);
  }

  static CardOutputConfig fromCard(SoundCard c) =>
      CardOutputConfig(id: c.id, name: c.name, channels: (c.channels ?? 2).clamp(1, maxCardChannels), mask: c.mask, bits: c.bits);

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'channels': channels,
        // (null written too: a settings change merges the object key by key, a null removes the key)
        'mask': mask,
        'bits': bits,
        'routes': routes,
      };

  /// The show file's (or the venue's) `audio.card`; null when it is not one. Problems are named by field ([p], [at]).
  static CardOutputConfig? fromJson(Object? v, [List<String>? p, String at = 'audio.card']) {
    void bad(String s) => p?.add(s);
    if (v == null) return null;
    if (v is! Map) {
      bad('$at: must be an object');
      return null;
    }
    final name = v['name'];
    if (name is! String || name.trim().isEmpty) {
      bad('$at.name: must be the card\'s Windows name');
      return null;
    }
    final id = v['id'];
    if (id != null && id is! String) bad('$at.id: must be text (mpv\'s device id) or null');
    final ch = v['channels'];
    if (ch is! int || ch < 1 || ch > maxCardChannels) {
      bad('$at.channels: must be a whole number 1..$maxCardChannels');
      return null;
    }
    final mask = v['mask'];
    if (mask != null && (mask is! int || mask < 0)) bad('$at.mask: must be a whole number (the speaker mask) or null');
    final bits = v['bits'];
    if (bits != null && bits != 16 && bits != 24 && bits != 32) bad('$at.bits: must be 16, 24 or 32');
    final r = v['routes'];
    List<int?>? routes;
    if (r != null) {
      if (r is! List) {
        bad('$at.routes: must be a list (one entry per output: a USB channel 1..16 or null)');
      } else {
        routes = [];
        for (final (i, x) in r.indexed) {
          if (x == null || (x is int && x >= 1 && x <= 16)) {
            routes.add(x as int?);
          } else {
            bad('$at.routes[$i]: ${x is String ? '"$x"' : x} must be a USB channel 1..16 or null');
            routes.add(null);
          }
        }
      }
    }
    return CardOutputConfig(
        id: id is String && id.isNotEmpty ? id : null,
        name: name.trim(),
        channels: ch,
        mask: mask is int ? mask : null,
        bits: bits is int ? bits : 24,
        routes: routes);
  }

  @override
  bool operator ==(Object other) =>
      other is CardOutputConfig &&
      other.id == id &&
      other.name == name &&
      other.channels == channels &&
      other.mask == mask &&
      other.bits == bits &&
      _same(other.routes, routes);

  static bool _same(List<int?>? a, List<int?>? b) =>
      a == null ? b == null : b != null && a.length == b.length && [for (var i = 0; i < a.length; i++) a[i] == b[i]].every((x) => x);

  @override
  int get hashCode => Object.hash(id, name, channels, mask, bits, routes == null ? null : Object.hashAll(routes!));
}

/// The routes of a new card: the hall's sound (USB 1, the original) on outputs 1 and 2, then each other version on the
/// next output in turn (USB 2 on output 3 ...); with stereo versions (`pairs`) each USB channel on its own output.
List<int?> defaultCardRoutes(int cardChannels, int usbChannels, {bool pairs = false}) {
  if (pairs || cardChannels < 2) {
    return [for (var o = 1; o <= cardChannels; o++) o <= usbChannels ? o : null];
  }
  return [
    for (var o = 1; o <= cardChannels; o++)
      if (o <= 2) 1 else if (o - 1 <= usbChannels) o - 1 else null,
  ];
}

// ---- mpv's filters -------------------------------------------------------------------------------------------------

/// The label of the card's patch in mpv's `af` (the audio check knows it).
const cardFilterLabel = 'card';

/// The label of the test tone's filter.
const cardToneLabel = 'cardtone';

/// The card's patch: the show's USB channels (the film's versions, as Inclusia would get them: [usbChannels]) onto
/// the card's outputs as the routes say; an output without a route stays silent, a route past the show's channels
/// too (the pre-show check says so).
String cardPatchFilter(CardOutputConfig c, {required int usbChannels, String? layout}) {
  final r = c.routesFor(usbChannels, layout: layout);
  final parts = [
    for (final (i, u) in r.indexed)
      if (u != null && u <= usbChannels) 'c$i=c${u - 1}',
  ];
  // (pan needs one definition: a card with nothing routed plays silence on its first output)
  return '@$cardFilterLabel:lavfi=[pan=${c.ffLayout}|${parts.isEmpty ? 'c0=0*c0' : parts.join('|')}]';
}

/// The test tone on output [n] alone (a mono source in, the card's layout out).
String cardToneFilter(CardOutputConfig c, int n) => '@$cardToneLabel:lavfi=[pan=${c.ffLayout}|c${n - 1}=c0]';

/// The test tone of output [n]: its number in beeps (three beeps = output 3), a pause, then a 1 kHz tone of 1.5 s at
/// the sound check's level, a pause (one loop); mono, 48 kHz, 16 bits ([cardToneFilter] puts it on the output).
Uint8List cardToneWav(int n) =>
    wavOfChannels(1, [join([beeps(n.clamp(1, maxCardChannels)), silence(0.5), sine((1.5 * 48000).round()), silence(1.0)])]);

// ---- the card now: present, its outputs ---------------------------------------------------------------------------

enum CardState {
  /// Plugged in, the outputs the show expects.
  found,

  /// Plugged in, fewer outputs than a route needs.
  tooFew,

  /// Plugged in, another number of outputs than when it was chosen (mpv opens the card's layout as chosen).
  otherCount,

  /// Not plugged in (or unknown to Windows).
  missing,

  /// The chosen device is one of Inclusia's cards (choose the hub output for it).
  inclusia,
}

/// Where [c] is among Windows' outputs: by its id first, else by its name (Windows gave it another id); Inclusia's
/// cards are never used as a "card" output.
({AudioEndpoint? endpoint, CardState state, int? channels}) findCard(List<AudioEndpoint> endpoints, CardOutputConfig c,
    {required int usbChannels, String? layout}) {
  final g = endpointGuid(c.id);
  final active = endpoints.where((e) => e.active).toList();
  final e = (g == null ? null : active.where((e) => endpointGuid(e.id) == g).firstOrNull) ?? active.where((e) => e.name == c.name).firstOrNull;
  if (e == null) return (endpoint: null, state: CardState.missing, channels: null);
  if (hubCardOf(e) != null || (e.usbId?.toUpperCase().startsWith(hubVendorId) ?? false)) {
    return (endpoint: e, state: CardState.inclusia, channels: e.deviceFormat?.channels);
  }
  final n = e.deviceFormat?.channels ?? e.mixChannels;
  final need = highestRoutedOutput(c, usbChannels: usbChannels, layout: layout);
  if (n != null && n < need) return (endpoint: e, state: CardState.tooFew, channels: n);
  if (n != null && n != c.channels) return (endpoint: e, state: CardState.otherCount, channels: n);
  return (endpoint: e, state: CardState.found, channels: n);
}

/// The highest output that plays something (0: none).
int highestRoutedOutput(CardOutputConfig c, {required int usbChannels, String? layout}) {
  final r = c.routesFor(usbChannels, layout: layout);
  for (var i = r.length - 1; i >= 0; i--) {
    if (r[i] != null) return i + 1;
  }
  return 0;
}

/// The routes that name a USB channel the show does not carry (its outputs, 1-based).
List<int> routesPastShow(CardOutputConfig c, {required int usbChannels, String? layout}) => [
      for (final (i, u) in c.routesFor(usbChannels, layout: layout).indexed)
        if (u != null && u > usbChannels) i + 1,
    ];

/// The pre-show check `sound_card` (Sound): the show's card is plugged in with enough outputs, and every route plays a
/// version the show carries. Null [c]: no card chosen yet.
CheckResult soundCardCheck(CardOutputConfig? c, List<AudioEndpoint> endpoints, {required int usbChannels, String? layout}) {
  const id = 'sound_card', title = Msg('check.sound_card.title', 'The multichannel sound card');
  CheckResult r(CheckStatus st, Msg detail, [Msg? fix]) => CheckResult.of(
      id: id, section: CheckSection.sound, title: title, status: st, detail: detail, fix: st == CheckStatus.pass ? null : fix);
  const choose = Msg('check.sound_card.choose_fix', 'Settings > Sound: choose the sound card in the list, then its Routing.');
  if (c == null) {
    return r(CheckStatus.fail, const Msg('check.sound_card.none', 'the show plays to a multichannel sound card, but none is chosen'), choose);
  }
  final f = findCard(endpoints, c, usbChannels: usbChannels, layout: layout);
  final plug = Msg('check.sound_card.plug_fix', 'Plug in ${c.name} (and switch it on), or choose another card in Settings > Sound.', {'name': c.name});
  switch (f.state) {
    case CardState.missing:
      return r(CheckStatus.fail, Msg('check.sound_card.missing', '${c.name} is not connected: the film would play without sound', {'name': c.name}), plug);
    case CardState.inclusia:
      return r(CheckStatus.fail, Msg('check.sound_card.inclusia', "${c.name} is Inclusia's card: choose Inclusia in the Sound list for it", {'name': c.name}),
          const Msg('check.sound_card.inclusia_fix', "Settings > Sound: Sound = Inclusia's card (the phones and Auracast need it)."));
    case CardState.tooFew:
      final need = highestRoutedOutput(c, usbChannels: usbChannels, layout: layout);
      return r(
          CheckStatus.fail,
          Msg('check.sound_card.too_few', '${c.name} has ${f.channels} outputs now, the routing uses output $need',
              {'name': c.name, 'n': f.channels, 'need': need}),
          choose);
    case CardState.otherCount:
      return r(
          CheckStatus.warn,
          Msg('check.sound_card.other_count', '${c.name} has ${f.channels} outputs now, ${c.channels} when it was chosen',
              {'name': c.name, 'n': f.channels, 'was': c.channels}),
          const Msg('check.sound_card.rechoose_fix', 'Settings > Sound: choose the card again (its outputs are read again), then check its Routing.'));
    case CardState.found:
      break;
  }
  final past = routesPastShow(c, usbChannels: usbChannels, layout: layout);
  if (past.isNotEmpty) {
    return r(
        CheckStatus.warn,
        Msg('check.sound_card.past', 'output ${past.join(', ')} plays a version past the show\'s $usbChannels channels: silent',
            {'outputs': past.join(', '), 'usb': usbChannels}),
        const Msg('check.sound_card.routing_fix', 'Settings > Sound > Routing: give those outputs a version, or none.'));
  }
  final used = c.routesFor(usbChannels, layout: layout).where((u) => u != null).length;
  return r(
      CheckStatus.pass,
      Msg('check.sound_card.ok', '${c.name}: ${c.channels} outputs, $used of them play a version (exclusive, 48 kHz)',
          {'name': c.name, 'n': c.channels, 'used': used}));
}

// ---- a card unplugged in a show ------------------------------------------------------------------------------------

/// What [CardWatch.look] found.
enum CardWatchStep {
  /// Gone (twice in a row): the alarm, once.
  lost,

  /// Back after a loss: mpv's sound opens on it again.
  back,
}

/// 0.49.0 (item 33): the show's card looked at every 2 s (one registry key, as Inclusia's): gone twice in a row is a
/// loss (one alarm; a card that blinks while Windows sets it up is not one); back after a loss reopens mpv's sound.
/// No other output is taken in its place (the venue's wiring is the card's).
class CardWatch {
  int _gone = 0;
  bool _lost = false;

  /// A loss is open (back not yet seen).
  bool get lost => _lost;

  CardWatchStep? look(bool present) {
    if (present) {
      _gone = 0;
      if (_lost) {
        _lost = false;
        return CardWatchStep.back;
      }
      return null;
    }
    if (_lost) return null;
    if (++_gone >= 2) {
      _lost = true;
      return CardWatchStep.lost;
    }
    return null;
  }

  void reset() {
    _gone = 0;
    _lost = false;
  }
}

/// The alarm when the card disappears ([at]: the film's timecode, null between films).
Msg cardLostMsg(String name, {String? at}) => at == null
    ? Msg('card.lost', '$name disappeared: no sound on its outputs until it is back', {'name': name})
    : Msg('card.lost_film', '$name disappeared during the film at $at: no sound on its outputs until it is back (the picture goes on)',
        {'name': name, 'at': at});

/// The note while it is away.
Msg cardAwayNote(String name) => Msg('card.note.away', '$name is not connected: plug it in again (the sound comes back by itself)', {'name': name});

/// The show log's line when it is back.
Msg cardBackMsg(String name) => Msg('card.back', '$name is back: the sound plays on it again', {'name': name});
