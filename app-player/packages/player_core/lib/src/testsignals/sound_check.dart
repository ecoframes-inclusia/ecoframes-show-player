// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The sound check (P11g, the design notes of the player "Version 0.18.0 (P11g)"): through the hub's card like
/// a film, per channel of the show's card (4 or 8, named by the kit's broadcasts), a voice saying
/// the channel's name, pink noise and a 1 kHz tone at the reference level; one channel or a walk
/// through all; and the sync test (a flash on the projector and a beep every 2 s). The sounds are
/// WAV files the app makes itself, in the card's exact format (48 kHz, 16 bits, quad or 7.1 with
/// the matching channel mask): mpv plays them to the card unconverted, as a film master.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../kit/hub_status.dart';
import '../msg.dart';
import '../util/atomic_file.dart';
import '../voice/announcement.dart' show broadcastRole, channelLang;
import '../voice/loudness.dart';
import '../voice/voice_library.dart';
import '../voice/voice_lines.dart';
import '../voice/wav_io.dart' show wavOfChannels;

/// What a sound check plays.
enum SoundKind {
  voice('voice'),
  noise('pink_noise'),
  tone('tone_1k'),

  /// 0.21.0 (P11j): every channel at once says what it is in its own language ("You are listening
  /// to the Greek version. If this is not your language, choose another one in the app."): the
  /// ushers and the phones confirm each broadcast. Never one channel alone.
  ident('ident');

  const SoundKind(this.json);

  final String json;

  /// The sounds a channel's row and the walk offer (the idents are one button for all channels).
  static const perChannel = [voice, noise, tone];

  static SoundKind? fromJson(Object? v) => values.where((k) => k.json == v).firstOrNull;
}

/// The levels, in dBFS: the cinema reference level (pink noise at -20 dBFS RMS is 85 dB(C) in a
/// calibrated hall); the tone the same RMS (its peaks 3 dB higher); the voice (0.21.0) at the films'
/// loudness, -23 LUFS, as the recorded clips (Windows' speech, when a clip is missing, is brought to
/// it too; its peaks never above -3 dBFS). The sync beep as the tone. Nothing reaches full scale.
abstract final class SoundLevels {
  static const noiseRmsDbfs = -20.0;
  static const toneRmsDbfs = -20.0;
  static const tonePeakDbfs = -17.0;

  /// 0.18.0's voice level (its peaks); since 0.21.0 the voice is levelled by loudness ([voiceLufs]).
  static const voicePeakDbfs = -6.0;
  static const voiceLufs = voiceTargetLufs;
  static const toneHz = 1000;

  /// The sync test's beep: 1 kHz, 40 ms, every 2 s (as the test bench's sync_4ch.mkv / sync_8ch.mkv).
  static const syncEveryS = 2;
  static const syncBeepMs = 40;
}

const sampleRate = 48000;

/// One channel of the card: its number (0-based), the broadcast(s) it feeds and the side of a pair.
class ChannelName {
  const ChannelName(this.index, this.name, {this.detail, this.side, this.lang});

  final int index;

  /// "Cinema Original" (the broadcast's name), or "Channel 3" when no broadcast plays it.
  final String name;

  /// The broadcast's language or programme ("Original", "Audio description"), if known.
  final String? detail;

  /// "L" or "R" for the 8-channel card's pairs, else null.
  final String? side;

  /// 0.21.0 (P11j): the broadcast's language as the profile writes it (ISO 639-2: "ell", "eng"), if
  /// known: the voice speaks Greek on a Greek broadcast.
  final String? lang;

  /// USB 1 .. USB 8.
  int get usb => index + 1;

  Map<String, Object?> toJson() => {'channel': usb, 'name': name, 'detail': ?detail, 'side': ?side, 'lang': ?lang};

  @override
  bool operator ==(Object other) =>
      other is ChannelName &&
      other.index == index &&
      other.name == name &&
      other.detail == detail &&
      other.side == side &&
      other.lang == lang;

  @override
  int get hashCode => Object.hash(index, name, detail, side, lang);

  @override
  String toString() => 'USB $usb $name${side == null ? '' : ' $side'}${detail == null ? '' : ' ($detail)'}';
}

/// The card's channels before the kit has been heard: the masters' order (tools/media/README.md):
/// 4 channels = the Original, EL, AD, KIDS one each; 8 = the same as pairs, left and right. 0.54.2: the Original, never
/// INT (2026-11-12).
const defaultBroadcasts = [
  ('Cinema Original', 'Original'),
  ('Cinema EL', 'Greek'),
  ('Cinema AD', 'Audio description'),
  ('Cinema KIDS', 'Kids'),
];

/// Their languages (0.21.0): only the Greek one is known before the kit is heard.
const _defaultLangs = [null, 'ell', null, null];

/// The words of a broadcast's language code (ISO 639-2, as the profiles write it).
String? languageWord(String code) => switch (code.toLowerCase()) {
      'eng' || 'en' => 'English',
      'ell' || 'gre' || 'el' => 'Greek',
      'fra' || 'fre' || 'fr' => 'French',
      'deu' || 'ger' || 'de' => 'German',
      'ita' || 'it' => 'Italian',
      'spa' || 'es' => 'Spanish',
      'mul' => 'Original',
      _ => code.isEmpty ? null : code,
    };

/// The [channels] of the show's card named by the kit's [broadcasts] (null or empty: the defaults):
/// each channel by the enabled broadcasts that play it (their profile's route; several joined with
/// " + "), its detail the broadcast's programme, else its language; a channel no broadcast plays is
/// "Channel n". On the 8-channel card a broadcast of a pair names both channels, with their side.
List<ChannelName> channelNames(int channels, List<HubBroadcast>? broadcasts) {
  final bs = [for (final b in broadcasts ?? const <HubBroadcast>[]) if (b.enabled && !b.profileRoute.silent) b];
  if (bs.isEmpty) {
    return [
      for (var c = 0; c < channels; c++)
        if (channels == 8)
          ChannelName(c, defaultBroadcasts[c ~/ 2].$1,
              detail: defaultBroadcasts[c ~/ 2].$2, side: c.isEven ? 'L' : 'R', lang: _defaultLangs[c ~/ 2])
        else if (c < defaultBroadcasts.length)
          ChannelName(c, defaultBroadcasts[c].$1, detail: defaultBroadcasts[c].$2, lang: _defaultLangs[c])
        else
          ChannelName(c, 'Channel ${c + 1}'),
    ];
  }
  return [
    for (var c = 0; c < channels; c++) _named(c, [for (final b in bs) if (b.profileRoute.plays(c)) b]),
  ];
}

ChannelName _named(int c, List<HubBroadcast> on) {
  if (on.isEmpty) return ChannelName(c, 'Channel ${c + 1}');
  String label(HubBroadcast b) => b.name.trim().isEmpty ? 'Broadcast ${b.index}' : b.name.trim();
  final names = {for (final b in on) label(b)}.join(' + ');
  final first = on.first;
  final detail = first.programInfo.trim().isNotEmpty ? first.programInfo.trim() : languageWord(first.lang.trim());
  final r = first.profileRoute;
  final side = r.mix ? (c == math.min(r.ch, r.ch2) ? 'L' : 'R') : null;
  final lang = first.lang.trim();
  return ChannelName(c, names, detail: detail, side: side, lang: lang.isEmpty ? null : lang);
}

/// The words the voice says for [c]: "Channel 2. Cinema EL." ("..., left." on a pair). Words the
/// voice cannot read (not Latin letters: a Greek name with an English voice) are left out: then
/// "Channel 2." alone.
String spokenName(ChannelName c, {bool latinOnly = true}) {
  final n = c.name.trim();
  final readable = !latinOnly || !RegExp(r'[^\x20-\x7E]').hasMatch(n);
  final side = c.side == null ? '' : (c.side == 'L' ? ', left' : ', right');
  final number = const ['one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight'];
  final no = c.index < number.length ? number[c.index] : '${c.usb}';
  // "Cinema EL" read letter by letter where it is in capitals: "E L", as the test bench's clips do with U S B.
  String letters(String s) => s.replaceAllMapped(RegExp(r'\b([A-Z]{2,4})\b'), (m) => m[1]!.split('').join(' '));
  return readable && n.isNotEmpty ? 'Channel $no. ${letters(n)}$side.' : 'Channel $no$side.';
}

// ---- the samples ------------------------------------------------------------------------------------

double dbToGain(double db) => math.pow(10, db / 20).toDouble();

/// A 1 kHz sine at [rmsDbfs] RMS, [frames] long; 48 samples a cycle at 48 kHz, so any whole number of
/// milliseconds loops without a click.
Float64List sine(int frames, {double rmsDbfs = SoundLevels.toneRmsDbfs, int hz = SoundLevels.toneHz}) {
  final a = dbToGain(rmsDbfs) * math.sqrt2;
  return Float64List.fromList([for (var i = 0; i < frames; i++) a * math.sin(2 * math.pi * hz * i / sampleRate)]);
}

/// Pink noise (Paul Kellet's filter on white noise from a fixed seed: the same every time), at
/// exactly [rmsDbfs] RMS over its length, its peaks kept below -3 dBFS.
Float64List pinkNoise(int frames, {double rmsDbfs = SoundLevels.noiseRmsDbfs, int seed = 0x5EED}) {
  var x = seed & 0x7FFFFFFF;
  double white() {
    // xorshift32, uniform in -1..1
    x ^= (x << 13) & 0xFFFFFFFF;
    x ^= x >> 17;
    x ^= (x << 5) & 0xFFFFFFFF;
    x &= 0xFFFFFFFF;
    return x / 0x7FFFFFFF - 1;
  }

  var b0 = 0.0, b1 = 0.0, b2 = 0.0, b3 = 0.0, b4 = 0.0, b5 = 0.0, b6 = 0.0;
  final out = Float64List(frames);
  // a second of the filter first, so the noise starts settled
  for (var i = -sampleRate; i < frames; i++) {
    final w = white();
    b0 = 0.99886 * b0 + w * 0.0555179;
    b1 = 0.99332 * b1 + w * 0.0750759;
    b2 = 0.96900 * b2 + w * 0.1538520;
    b3 = 0.86650 * b3 + w * 0.3104856;
    b4 = 0.55000 * b4 + w * 0.5329522;
    b5 = -0.7616 * b5 - w * 0.0168980;
    final v = b0 + b1 + b2 + b3 + b4 + b5 + b6 + w * 0.5362;
    b6 = w * 0.115926;
    if (i >= 0) out[i] = v;
  }
  var sum = 0.0;
  for (final v in out) {
    sum += v * v;
  }
  final rms = math.sqrt(sum / math.max(1, frames));
  final g = rms == 0 ? 0.0 : dbToGain(rmsDbfs) / rms;
  final limit = dbToGain(-3);
  for (var i = 0; i < frames; i++) {
    out[i] = (out[i] * g).clamp(-limit, limit);
  }
  return out;
}

/// [n] beeps of 1 kHz, 120 ms each with 120 ms between (the test bench's ident tones), at the tone's
/// level: a channel's number when no voice can say it.
Float64List beeps(int n) {
  final beep = (0.12 * sampleRate).round();
  final out = Float64List(beep * 2 * n);
  final s = sine(beep);
  for (var k = 0; k < n; k++) {
    out.setRange(k * 2 * beep, k * 2 * beep + beep, s);
  }
  return out;
}

/// [samples] (mono, 16 bits) at their peak = [peakDbfs].
Float64List normalisePeak(Int16List samples, double peakDbfs) {
  var peak = 0;
  for (final v in samples) {
    peak = math.max(peak, v.abs());
  }
  final g = peak == 0 ? 0.0 : dbToGain(peakDbfs) / (peak / 32768);
  return Float64List.fromList([for (final v in samples) v / 32768 * g]);
}

Float64List silence(double seconds) => Float64List((seconds * sampleRate).round());

Float64List join(List<Float64List> parts) {
  final out = Float64List(parts.fold(0, (a, p) => a + p.length));
  var o = 0;
  for (final p in parts) {
    out.setRange(o, o + p.length, p);
    o += p.length;
  }
  return out;
}

/// The WAV channel mask of the card: quad = FL FR BL BR (0x33), 7.1 = FL FR FC LFE BL BR SL SR
/// (0x63F); what mpv and ffmpeg call `quad` and `7.1`, the show's `--audio-channels`. 0.45.0 (P12n): the hall
/// output's stereo (FL FR, 0x3) and 5.1 (FL FR FC LFE BL BR, 0x3F, ffmpeg's `5.1`).
int channelMask(int channels) => switch (channels) { 8 => 0x63F, 6 => 0x3F, 2 => 0x3, _ => 0x33 };

/// A WAV file (WAVE_FORMAT_EXTENSIBLE, PCM 16 bits, 48 kHz) of [channels] channels: [segments]
/// placed one after the other, each on its channel (the others digital silence).
Uint8List wavOf(int channels, List<({int channel, Float64List samples})> segments) {
  final frames = segments.fold(0, (a, s) => a + s.samples.length);
  final data = ByteData(frames * channels * 2);
  var f = 0;
  for (final seg in segments) {
    for (var i = 0; i < seg.samples.length; i++, f++) {
      final v = (seg.samples[i] * 32767).round().clamp(-32768, 32767);
      if (seg.channel >= 0) data.setInt16((f * channels + seg.channel) * 2, v, Endian.little);
    }
  }
  final b = BytesBuilder(copy: false);
  void tag(String s) => b.add(ascii.encode(s));
  void u32(int v) => b.add((ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List());
  void u16(int v) => b.add((ByteData(2)..setUint16(0, v, Endian.little)).buffer.asUint8List());
  tag('RIFF');
  u32(4 + 8 + 40 + 8 + data.lengthInBytes);
  tag('WAVE');
  tag('fmt ');
  u32(40);
  u16(0xFFFE); // WAVE_FORMAT_EXTENSIBLE
  u16(channels);
  u32(sampleRate);
  u32(sampleRate * channels * 2);
  u16(channels * 2);
  u16(16);
  u16(22); // the extension's size
  u16(16); // valid bits
  u32(channelMask(channels));
  // KSDATAFORMAT_SUBTYPE_PCM {00000001-0000-0010-8000-00aa00389b71}
  b.add(const [0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x10, 0x00, 0x80, 0x00, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71]);
  tag('data');
  u32(data.lengthInBytes);
  b.add(data.buffer.asUint8List());
  return b.takeBytes();
}

/// A PCM WAV's samples (mono or the first channel; 16 bits) and its rate; null when it is not one.
({Int16List samples, int rate})? readWavMono(Uint8List bytes) {
  if (bytes.length < 44 || ascii.decode(bytes.sublist(0, 4), allowInvalid: true) != 'RIFF') return null;
  final d = ByteData.sublistView(bytes);
  var o = 12;
  int? channels, rate, bits;
  while (o + 8 <= bytes.length) {
    final id = ascii.decode(bytes.sublist(o, o + 4), allowInvalid: true);
    final size = d.getUint32(o + 4, Endian.little);
    final body = o + 8;
    if (id == 'fmt ' && size >= 16) {
      channels = d.getUint16(body + 2, Endian.little);
      rate = d.getUint32(body + 4, Endian.little);
      bits = d.getUint16(body + 14, Endian.little);
    } else if (id == 'data') {
      if (channels == null || rate == null || bits != 16) return null;
      final end = math.min(bytes.length, body + size);
      final n = (end - body) ~/ (2 * channels);
      return (
        samples: Int16List.fromList([for (var i = 0; i < n; i++) d.getInt16(body + i * 2 * channels, Endian.little)]),
        rate: rate,
      );
    }
    o = body + size + (size & 1);
  }
  return null;
}

/// Mono samples at [from] Hz made 48 kHz (linear: speech only).
Int16List resampleTo48k(Int16List s, int from) {
  if (from == sampleRate || s.isEmpty) return s;
  final n = (s.length * sampleRate / from).round();
  return Int16List.fromList([
    for (var i = 0; i < n; i++)
      () {
        final t = i * from / sampleRate;
        final a = t.floor().clamp(0, s.length - 1), b = (a + 1).clamp(0, s.length - 1);
        return (s[a] + (s[b] - s[a]) * (t - a)).round();
      }(),
  ]);
}

// ---- what is played ---------------------------------------------------------------------------------

/// One sound check: [kind] on [channel] (0-based), or a walk through every channel ([channel] null).
class SoundChoice {
  const SoundChoice(this.kind, {this.channel});

  final SoundKind kind;
  final int? channel;

  bool get walk => channel == null;

  /// The log's word: "tone_1k/2" (USB 2), "pink_noise/walk", "ident/all".
  String get id => '${kind.json}/${kind == SoundKind.ident ? 'all' : walk ? 'walk' : channel! + 1}';

  static SoundChoice? fromId(String? id) {
    final p = (id ?? '').split('/');
    if (p.length != 2) return null;
    final k = SoundKind.fromJson(p[0]);
    if (k == null) return null;
    if (p[1] == 'walk' || p[1] == 'all') return SoundChoice(k);
    if (k == SoundKind.ident) return null;
    final n = int.tryParse(p[1]);
    return n == null || n < 1 ? null : SoundChoice(k, channel: n - 1);
  }

  @override
  bool operator ==(Object other) => other is SoundChoice && other.kind == kind && other.channel == channel;

  @override
  int get hashCode => Object.hash(kind, channel);

  @override
  String toString() => id;
}

/// Speech for the voice: [text] spoken (mono 16 bits) or null when there is no voice.
abstract interface class SpeechSource {
  Future<({Int16List samples, int rate})?> speak(String text);
}

/// How long each channel's part of a walk lasts after its name (tone and noise).
const walkSignalS = 3.0;

/// The segments of [c] on a card of [names] (the voice's samples per channel from [voice]: null =
/// the beeps instead). One loop of the file; mpv plays it again and again.
List<({int channel, Float64List samples})> soundSegments(
    SoundChoice c, List<ChannelName> names, Map<int, Float64List?> voice) {
  Float64List said(int ch) => voice[ch] ?? beeps(ch + 1);
  final channels = c.walk ? [for (final n in names) n.index] : [c.channel!];
  final out = <({int channel, Float64List samples})>[];
  for (final ch in channels) {
    switch (c.kind) {
      case SoundKind.voice:
        out
          ..add((channel: ch, samples: said(ch)))
          ..add((channel: -1, samples: silence(1.0)));
      case SoundKind.tone:
        if (c.walk) out.add((channel: ch, samples: said(ch)));
        if (c.walk) out.add((channel: -1, samples: silence(0.3)));
        out.add((channel: ch, samples: sine(((c.walk ? walkSignalS : 2.0) * sampleRate).round())));
      case SoundKind.noise:
        if (c.walk) out.add((channel: ch, samples: said(ch)));
        if (c.walk) out.add((channel: -1, samples: silence(0.3)));
        out.add((channel: ch, samples: pinkNoise(((c.walk ? walkSignalS : 10.0) * sampleRate).round())));
      case SoundKind.ident:
        // (all channels at once: SoundCheckMaker.make writes them side by side, identWav)
        out.add((channel: ch, samples: said(ch)));
    }
    if (c.walk && c.kind != SoundKind.voice) out.add((channel: -1, samples: silence(0.5)));
  }
  return out;
}

/// Where a channel's words came from (0.21.0): the recorded clips, Windows' speech, or beeps.
enum VoiceSource { clips, speech, beeps }

/// Makes the sound checks' WAV files into [dir] (the state folder's `soundcheck`), once per sound,
/// card, names and voice. The words (0.21.0): the festival's recorded clips from [voice] ("Channel
/// two. Cinema, Greek." in Greek on the Greek broadcast, else in the operator's language [lang]);
/// for a language without its clips Windows' speech from [speech] (English); without that, beeps.
class SoundCheckMaker {
  SoundCheckMaker({required this.dir, this.speech, this.keep = 40, VoiceLibrary? voice, this.lang})
      : voice = voice ?? VoiceLibrary.empty();

  final String dir;
  final SpeechSource? speech;
  final int keep;

  /// The recorded clips (empty: Windows' speech or beeps, as in 0.18.0).
  VoiceLibrary voice;

  /// The operator's language now (the words of a channel that is not a Greek broadcast).
  VoiceLang Function()? lang;
  final _spoken = <String, Float64List?>{};

  /// Whether the last file had a voice for every channel it names (false: beeps for some).
  bool lastHadVoice = true;

  /// Where the last file's words came from.
  Set<VoiceSource> lastSources = const {};

  /// The language the sound check speaks on [n]: Greek on a Greek broadcast, else the operator's.
  VoiceLang voiceLangOf(ChannelName n) => channelLang(n) == VoiceLang.el ? VoiceLang.el : (lang?.call() ?? VoiceLang.en);

  /// The clips that name [n]: its number, its broadcast's name, its side ("Channel one. Cinema
  /// International, English. Left."); the number alone for a channel no known broadcast plays.
  List<String> nameLines(ChannelName n) {
    if (n.index >= 8) return const [];
    final role = broadcastRole(n);
    return [
      'sc_ch${n.usb}',
      ?nameLineOf[role],
      if (n.side == 'L') 'sc_left',
      if (n.side == 'R') 'sc_right',
    ];
  }

  /// [ids] in [l] one after the other with short pauses, or null when one is missing.
  Float64List? _clips(List<String> ids, VoiceLang l) {
    if (ids.isEmpty || ids.any((id) => !voice.has(id, l))) return null;
    final parts = <Float64List>[];
    for (final id in ids) {
      final s = voice.samples(id, l);
      if (s == null) return null;
      if (parts.isNotEmpty) parts.add(silence(0.25));
      parts.add(s);
    }
    return join(parts);
  }

  /// [text] by Windows' speech, levelled as the clips (cached for the app's life), or null.
  Future<Float64List?> _speak(String text) async {
    if (_spoken.containsKey(text)) return _spoken[text];
    Float64List? v;
    try {
      final s = await speech?.speak(text);
      if (s != null && s.samples.isNotEmpty) v = levelSpeech(resampleTo48k(s.samples, s.rate));
    } catch (_) {}
    return _spoken[text] = v;
  }

  /// The voice for [n] and where it came from (null samples: beeps).
  Future<({Float64List? samples, VoiceSource source, String key})> voiceOf(ChannelName n) async {
    final l = voiceLangOf(n);
    final ids = nameLines(n);
    final c = _clips(ids, l);
    if (c != null) return (samples: c, source: VoiceSource.clips, key: 'clip:${l.code}:${ids.join('+')}:${_shas(ids, l)}');
    final text = spokenName(n);
    final s = await _speak(text);
    return (samples: s, source: s == null ? VoiceSource.beeps : VoiceSource.speech, key: 'tts:$text:${s != null}');
  }

  /// 0.57.5: the voice of a channel ident (ident_plan.dart) on [n]: as [voiceOf]; but when [sayName] (its name carries
  /// a number the recorded words cannot say: "EL - DUB 2", as the hub shows it) Windows' speech says the whole name
  /// ("Channel 8. E L - D U B 2."), so two places with the same words can be told apart; without speech, as [voiceOf].
  Future<({Float64List? samples, VoiceSource source, String key})> channelIdentVoiceOf(ChannelName n, {bool sayName = false}) async {
    if (sayName) {
      final text = spokenName(n);
      final s = await _speak(text);
      if (s != null) return (samples: s, source: VoiceSource.speech, key: 'tts:$text:true');
    }
    return voiceOf(n);
  }

  /// The ident of [n] (its broadcast's "You are listening to ...", then "If this is not your
  /// language ..."), in its broadcast's language: Greek on a Greek broadcast, else English; "Channel
  /// five." for a channel no known broadcast plays.
  Future<({Float64List? samples, VoiceSource source, String key})> identOf(ChannelName n) async {
    final l = channelLang(n);
    final role = broadcastRole(n);
    final first = identLineOf[role] ?? (n.index < 8 ? 'sc_ch${n.usb}' : null);
    final ids = [?first, 'ident_wrong_language'];
    final c = _clips(ids, l);
    if (c != null) return (samples: c, source: VoiceSource.clips, key: 'clip:${l.code}:${ids.join('+')}:${_shas(ids, l)}');
    // No clip in that language: Windows' speech says the English words.
    final text = [for (final id in ids) voice.text(id, VoiceLang.en)].join(' ');
    final s = ids.every((id) => voice.line(id) != null) ? await _speak(text) : null;
    return (samples: s, source: s == null ? VoiceSource.beeps : VoiceSource.speech, key: 'tts:$text:${s != null}');
  }

  String _shas(List<String> ids, VoiceLang l) =>
      sha256.convert(utf8.encode([for (final id in ids) voice.line(id)?.clips[l]?.sha256 ?? ''].join(','))).toString().substring(0, 8);

  /// The WAV of [c] for the card's [names] (4 or 8). Throws [SoundCheckException].
  Future<String> make(SoundChoice c, List<ChannelName> names) async {
    final channels = names.length;
    try {
      final voice = <int, Float64List?>{};
      final keys = <String>[];
      final sources = <VoiceSource>{};
      final ident = c.kind == SoundKind.ident;
      final needVoice = c.kind == SoundKind.voice || c.walk;
      if (needVoice) {
        for (final n in names) {
          if (c.walk || n.index == c.channel) {
            final v = ident ? await identOf(n) : await voiceOf(n);
            voice[n.index] = v.samples;
            keys.add(v.key);
            sources.add(v.source);
          }
        }
      }
      lastHadVoice = !needVoice || voice.values.every((v) => v != null);
      lastSources = sources;
      final key = sha256
          .convert(utf8.encode(jsonEncode([2, c.id, channels, [for (final n in names) spokenName(n)], keys, lastHadVoice])))
          .toString()
          .substring(0, 12);
      final where = ident ? 'all' : (c.walk ? 'walk' : '${c.channel! + 1}');
      final p = '$dir${Platform.pathSeparator}$soundCheckPrefix${c.kind.json}-$where-${channels}ch-$key.wav';
      if (File(p).existsSync()) {
        File(p).setLastModifiedSync(DateTime.now());
        return p;
      }
      final wav = ident ? identWav(names, voice) : wavOf(channels, soundSegments(c, names, voice));
      await Directory(dir).create(recursive: true);
      await writeBytesAtomic(p, wav);
      _prune(p);
      return p;
    } catch (e) {
      throw SoundCheckException(Msg('test.sound_failed', 'The sound could not be made: $e', {'error': '$e'}));
    }
  }

  void _prune(String current) {
    try {
      final files = Directory(dir).listSync().whereType<File>().where((f) => isSoundCheckPath(f.path) && f.path != current).toList()
        ..sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));
      for (final f in files.skip(keep - 1)) {
        f.deleteSync();
      }
    } catch (_) {}
  }
}

/// The silence after the idents before they start again (one loop of the file).
const identPauseS = 2.0;

/// Every channel's ident at once ([voice] per channel; null = beeps of its number), then
/// [identPauseS] of silence: one loop of the file.
Uint8List identWav(List<ChannelName> names, Map<int, Float64List?> voice) {
  final per = [for (final n in names) voice[n.index] ?? beeps(n.usb)];
  final len = per.fold(0, (a, s) => math.max(a, s.length)) + (identPauseS * sampleRate).round();
  return wavOfChannels(names.length, [
    for (final s in per) join([s, Float64List(len - s.length)]),
  ]);
}

/// Speech brought to the clips' loudness ([SoundLevels.voiceLufs]), its peaks kept under -3 dBFS.
Float64List levelSpeech(Int16List s) {
  final x = Float64List.fromList([for (final v in s) v / 32768]);
  final l = integratedLufs(x);
  if (!l.isFinite) return x;
  var g = math.pow(10, (SoundLevels.voiceLufs - l) / 20).toDouble();
  var peak = 0.0;
  for (final v in x) {
    peak = math.max(peak, v.abs());
  }
  final limit = dbToGain(-3);
  if (peak * g > limit) g = limit / peak;
  return Float64List.fromList([for (final v in x) v * g]);
}

const soundCheckPrefix = 'ecoframes-sound-';

bool isSoundCheckPath(String path) {
  final name = path.split(RegExp(r'[\\/]')).last;
  return name.startsWith(soundCheckPrefix) && name.endsWith('.wav');
}

class SoundCheckException implements Exception {
  SoundCheckException(this.msg);

  final Msg msg;

  @override
  String toString() => msg.en;
}

/// The sync test as mpv plays it: a source ffmpeg makes live (`av://lavfi:`, no file): a black
/// picture with a white flash of 2 frames at 50 fps (40 ms) and, at the same moments, a 1 kHz beep
/// of 40 ms on every channel of the card at the tone's level, every 2 s, in the card's own format
/// (48 kHz, 16 bits, quad or 7.1). As the test bench's sync_4ch.mkv / sync_8ch.mkv (tools/testsignals).
String syncTestUrl(int channels, {String? hallLayout}) {
  final a = (dbToGain(SoundLevels.toneRmsDbfs) * math.sqrt2).toStringAsFixed(4);
  final every = SoundLevels.syncEveryS, beep = SoundLevels.syncBeepMs / 1000;
  final e = 'if(lt(mod(t,$every),$beep),$a*sin(2*PI*${SoundLevels.toneHz}*t),0)';
  // 0.45.0 (P12n): on the hall output (no Inclusia) every channel of its layout (stereo, 5.1, 7.1)
  final n = hallLayout == null ? channels : switch (hallLayout) { '7.1' => 8, '5.1' => 6, _ => 2 };
  final layout = hallLayout ?? (channels == 8 ? '7.1' : 'quad');
  return 'av://lavfi:color=c=black:s=640x360:r=50,'
      "drawbox=c=white:t=fill:enable='lt(mod(t,$every),$beep)'[out0];"
      "aevalsrc='${List.filled(n, e).join('|')}':s=$sampleRate:c=$layout,aformat=sample_fmts=s16[out1]";
}

bool isSyncTestUrl(String path) => path.startsWith('av://lavfi:') && path.contains('aevalsrc=');
