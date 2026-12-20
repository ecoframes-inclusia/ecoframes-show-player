// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Spoken subtitles made by the laptop (0.56.0): which voice reads whom. Describa's voices file gives each speaker a
/// slot (F1..F5, M1..M5, N); the voice table in Settings gives each slot one of the provider's voices, plus the
/// narrator's (empty: the narrator's own slot). Every speaker always reads in the same voice, nobody else reads in the
/// narrator's, and a speaker the file does not know reads in N, never a guessed gender.
library;

import '../captions/spoken_subs.dart' show spokenRegion;
import 'spoken_lines.dart';
import 'tts_providers.dart';

/// The table's slots in order.
const voiceSlots = ['F1', 'F2', 'F3', 'F4', 'F5', 'M1', 'M2', 'M3', 'M4', 'M5', 'N', 'narrator'];

/// The provider ids Settings offers ('' = none: the default until we choose).
const ttsProviderIds = ['supertonic', 'google', 'azure'];

/// Each provider's default table.
Map<String, String> defaultVoiceTable(String provider) => switch (provider) {
      // Supertonic 3: F1-F5 = 0-4, M1-M5 = 5-9; N in a man's voice no film of Describa's gives a speaker (M5)
      'supertonic' => {for (var i = 0; i < 10; i++) voiceSlots[i]: '$i', 'N': '9', 'narrator': ''},
      // our choice of 2026-11-14: Callirrhoe and Enceladus first, then other voices so speakers sound apart
      'google' => {
          'F1': googleVoiceId('Callirrhoe'), 'F2': googleVoiceId('Aoede'), 'F3': googleVoiceId('Kore'), //
          'F4': googleVoiceId('Leda'), 'F5': googleVoiceId('Despina'),
          'M1': googleVoiceId('Enceladus'), 'M2': googleVoiceId('Charon'), 'M3': googleVoiceId('Orus'),
          'M4': googleVoiceId('Fenrir'), 'M5': googleVoiceId('Iapetus'),
          'N': googleVoiceId('Achernar'), 'narrator': '',
        },
      // two Greek neural voices only: speakers of one gender share one
      'azure' => {
          for (var i = 0; i < 5; i++) voiceSlots[i]: azureGreekVoices[0],
          for (var i = 5; i < 10; i++) voiceSlots[i]: azureGreekVoices[1],
          'N': azureGreekVoices[0], 'narrator': '',
        },
      _ => const {},
    };

/// 0.57.8 (our card "Player change: two languages", 2026-11-26): Azure's voices for a language other than Greek
/// (a woman's, a man's).
const azureVoicesByLang = {
  'eng': ['en-GB-SoniaNeural', 'en-GB-RyanNeural'],
};

/// 0.57.8: [table] (Settings' voices, made for Greek) for reading in [lang]: Google's Chirp 3: HD voices are the same
/// stars in the language's region (`el-GR-Chirp3-HD-Kore` -> `en-GB-Chirp3-HD-Kore`, [spokenRegion]); Azure's Greek
/// voices become the language's ([azureVoicesByLang]); Supertonic's voices read every language. Empty slots take the
/// provider's defaults first. Greek: [table] as it is (the reading of 0.57.7 unchanged).
Map<String, String> voiceTableFor(Map<String, String> table, String provider, String lang) {
  if (lang == 'ell') return table;
  final def = defaultVoiceTable(provider);
  final full = {
    for (final s in voiceSlots) s: (table[s] ?? '').trim().isNotEmpty || s == 'narrator' ? (table[s] ?? '').trim() : (def[s] ?? ''),
  };
  switch (provider) {
    case 'google':
      final region = spokenRegion[lang];
      if (region == null) return full;
      final chirp = RegExp(r'^[a-z]{2,3}-[A-Z]{2}-Chirp3-HD-(.+)$');
      return full.map((k, v) {
        final m = chirp.firstMatch(v);
        return MapEntry(k, m == null ? v : googleVoiceId(m[1]!, region: region));
      });
    case 'azure':
      final to = azureVoicesByLang[lang];
      if (to == null) return full;
      return full.map((k, v) => MapEntry(k, v == azureGreekVoices[0] ? to[0] : (v == azureGreekVoices[1] ? to[1] : v)));
  }
  return full;
}

/// The voices a slot may take in Settings (a typed id is kept too).
List<String> voiceChoices(String provider) => switch (provider) {
      'supertonic' => supertonicVoices,
      'google' => [for (final s in [...googleChirpFemale, ...googleChirpMale]) googleVoiceId(s)],
      'azure' => azureGreekVoices,
      _ => const [],
    };

/// A voice in words for the Settings table and the pre-show row.
String voiceWords(String provider, String voice) {
  final n = int.tryParse(voice);
  return switch (provider) {
    'supertonic' => n != null && n >= 0 && n < 10 ? (n < 5 ? 'F${n + 1}' : 'M${n - 4}') : voice,
    'google' => voice.replaceFirst(RegExp(r'^[a-z]{2,3}-[A-Z]{2}-Chirp3-HD-'), ''),
    'azure' => voice.replaceFirst(RegExp(r'^[a-z]{2,3}-[A-Z]{2}-'), '').replaceFirst(RegExp(r'Neural$'), ''),
    _ => voice,
  };
}

/// Who reads in which voice.
class VoiceAssignment {
  const VoiceAssignment(this.bySpeaker, {this.notes = const []});

  final Map<String, String> bySpeaker;

  /// What could not be kept (two speakers on the narrator's voice when the table has no other).
  final List<String> notes;

  String of(String speaker) => bySpeaker[speaker] ?? bySpeaker['*']!;

  /// The voices used, each once, in the order of first use.
  List<String> get used => {...bySpeaker.values}.toList();
}

/// The voice of every speaker of [lines] with [voices] (the voices file) and [table] ([defaultVoiceTable] with the
/// operator's changes).
VoiceAssignment assignVoices(List<SpokenLine> lines, VoicesFile voices, Map<String, String> table, String provider) {
  final def = defaultVoiceTable(provider);
  String slotVoice(String slot) => (table[slot] ?? '').trim().isNotEmpty ? table[slot]!.trim() : (def[slot] ?? '');
  final speakers = <String>{'*', for (final l in lines) l.speaker};
  final narrator = voices.speakers.entries.where((e) => e.value.narrator).map((e) => e.key).firstOrNull;
  final narratorVoice = narrator == null
      ? null
      : (table['narrator'] ?? '').trim().isNotEmpty
          ? table['narrator']!.trim()
          : slotVoice(voices.speakers[narrator]!.slot);
  final out = <String, String>{};
  final notes = <String>[];
  for (final s in speakers) {
    if (s == narrator) {
      out[s] = narratorVoice!;
      continue;
    }
    final slot = voices.of(s)?.slot ?? 'N';
    var v = slotVoice(slot);
    if (narratorVoice != null && v == narratorVoice) {
      // nobody else reads in the narrator's voice: the same gender's first slot whose voice is free of it
      final g = slot.substring(0, 1);
      final other = [for (final x in voiceSlots.take(11)) if (x.startsWith(g) && slotVoice(x) != narratorVoice) slotVoice(x)].firstOrNull;
      if (other != null) {
        v = other;
      } else {
        notes.add('$s reads in the narrator\'s voice (the table has no other ${g == 'N' ? 'neutral' : g == 'F' ? "woman's" : "man's"} voice)');
      }
    }
    out[s] = v;
  }
  return VoiceAssignment(out, notes: notes);
}
