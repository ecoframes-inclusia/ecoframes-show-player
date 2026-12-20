// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Spoken subtitles made by the laptop (0.56.0): Settings > Inclusia > Spoken subtitles. English here, Greek in
/// [SpokenTextEl] (spoken_strings_el.dart: every member overridden).
library;

import 'package:player_core/player_core.dart';

class SpokenText {
  const SpokenText();

  String get button => 'Spoken subtitles...';
  String get buttonTip => 'A voice reads the subtitles as one more phone version of each film (EL - SUB), made by this laptop';
  String get title => 'Spoken subtitles';
  String get intro => "Before the show, this laptop has each film's subtitles read aloud (Describa's reader file with its voices, "
      'else the subtitle list in the language) and plays the result as one more version on the phones only: EL - SUB. '
      'It is made in the background, never while a film is loaded, and kept for later screenings. Without it the film plays as before.';
  String get on => 'Make spoken subtitles for the films of the open show';
  String get provider => 'Voice';
  String providerName(String p) => switch (p) {
        'supertonic' => 'Supertonic on this laptop (offline, free)',
        'google' => 'Google Cloud, Chirp 3: HD (account and key)',
        'azure' => 'Microsoft Azure Speech (account and key)',
        _ => 'None chosen',
      };
  String get language => 'Language read';

  /// 0.57.8: the second language, on its own phone place.
  String get language2 => 'Second language';
  String get language2None => 'None';
  String get language2Help => "One more version on the phones only (its own place), the same mix as the first. Read from Describa's reader file only (<film>.<language>.reader.srt): the lines to speak.";
  String get steps => 'Quality (steps)';
  String stepsName(int n) => n == 16 ? '$n (best, the default)' : n < 16 ? '$n (faster)' : '$n (slower)';
  String get threads => 'Processor threads';
  String get notInstalled => 'The laptop voice is not installed with this player (data\\tts).';
  String get installed => 'The laptop voice is installed.';
  String get key => 'Key';
  String get keyHint => 'Typed here only; kept on this laptop, never in show files, logs or exports';
  String get keyFile => 'Or a key file';
  String get keyFileHint => r'C:\Users\...\google-tts-key.txt: the key is read from it at each request, never copied';
  String keyFileState(String path, bool found) => 'Key file: $path (${found ? 'found' : 'not found'})';
  String get region => 'Region (Azure)';
  String get regionHint => 'westeurope';
  String get allowance => 'Monthly allowance (characters)';
  String sent(int n, int of) => 'Sent this month: $n of $of characters';
  String get nearLimit => 'Over 80 % of the allowance: requests stop at the limit.';
  String get privacy => "Privacy: the subtitles' text is sent to this company while the films are prepared (not during the show).";
  String get credit => 'Supertonic, Copyright (c) 2025 Supertone Inc. (Open RAIL-M licence). The voices are synthetic.';
  String get voices => 'Voices';
  String get voicesHint => "Describa's voices file gives each speaker a slot; here each slot gets a voice. N: speakers the file does not "
      "know. Narrator: empty = the narrator's own slot.";
  String slotName(String slot) => switch (slot) { 'N' => 'N (neutral)', 'narrator' => 'Narrator', _ => slot };
  String get ownSlot => "The narrator's own slot";
  String get listen => 'Listen';
  String sampleProblem(String why) => switch (why) {
        'film' => 'Not while a film is loaded.',
        'no_key' => 'Save the key first.',
        'no_voice' => 'The laptop voice is not installed.',
        'limit' => "This month's allowance is used up.",
        'no_player' => 'No player for the sample.',
        _ => 'No sample: ${spokenWhyWords(why)}.',
      };
  String get save => 'Save';
  String get close => 'Close';
  String get prepareNow => 'Prepare now';
  String get notWhileFilm => 'Not while a film is loaded.';
  String working(String film, int done, int total) => 'Making $film: $done of $total lines';
  String get paused => 'Paused while a film is loaded.';
  String about(int minutes) => minutes < 1 ? 'less than a minute left' : 'about $minutes min left';
  String get films => 'Films';
  String statusLine(SpokenStatus s) {
    final v = s.version;
    if (v != null) {
      final d = v.track.delay;
      return 'ready: ${v.name} on USB ${v.place.usb}, ${v.track.lines} lines, ${v.track.characters} characters'
          '${d.source.isEmpty ? '' : '; ${delayWords(d)}'}';
    }
    if (s.progress != null) return 'being made (${(s.progress! * 100).round()} %)';
    return 'not ready: ${spokenWhyWords(s.why ?? '')}';
  }

  // 0.56.1: the reading delay (our report of 2026-11-17: the voice came before the person spoke)
  String get delay => 'Reading delay';
  String get delayAuto => 'Auto: measured on each film (the default)';

  /// A fixed value in hundredths of a second as the list shows it.
  String delayValue(int c) => c == 0 ? '0.00 s' : '${c > 0 ? '+' : '-'}${(c.abs() / 100).toStringAsFixed(2)} s';

  /// The same for a screen reader.
  String delaySpoken(int c) =>
      c == 0 ? "at the subtitles' times" : '${(c.abs() / 100).toStringAsFixed(2)} seconds ${c > 0 ? 'after' : 'before'} the subtitles';
  String get delayHint => 'A subtitle appears a little before the person speaks; the voice starts this long after it. Auto measures it '
      "on each film's dialogue (0.00 to 1.00 s; 0.35 s when the film's speech cannot be matched). The subtitles on screen do not move.";

  // 0.57.4 (S, 2026-11-24: "louder and a little bit faster, and mix the original at the back")
  String get level => 'Level';
  String levelName(double lufs) => lufs == spokenTargetLufs
      ? '${lufs.round()} LUFS (the default)'
      : '${lufs.round()} LUFS (${lufs < spokenTargetLufs ? 'quieter' : 'louder'})';
  String get speed => 'Speed';
  String speedName(double r) => r == spokenBaseRate ? '${r.toStringAsFixed(1)}x (the default)' : '${r.toStringAsFixed(1)}x';
  String get under => 'Original sound under the voice';
  String get underLevel => 'Its level';
  String underName(String u) => switch (u) {
        'low' => 'low (16 dB under the film)',
        _ => 'medium (10 dB under the film, the default)',
      };
  String get nextFilm => 'A change here takes effect for the next film loaded, never for the film that is playing.';
  String get soundHint => "A long line goes faster, up to 1.4x. The film's original sound plays under the voice in the spoken "
      'version only, quieter while the voice speaks; the hall and the other versions never change. A new level or speed makes '
      "the films' spoken tracks again; a line already made is sped up on this laptop, so Google is asked only for new lines.";

  /// The delay a track was made with (Settings' list of films; the pre-show row has the same words).
  String delayWords(ReadingDelay d) => readingDelayWords(d);
}
