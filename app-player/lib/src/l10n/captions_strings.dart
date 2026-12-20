// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Captions on phones (0.36.0, P12c; ADR-0026): the Captions section of Sound and subtitles, the cues' Preview,
/// the Spoken version window and Live text to phones. English here, Greek in [CaptionsTextEl]
/// (captions_strings_el.dart: every member overridden; test/captions_window_test.dart checks it).
library;

import 'package:player_core/player_core.dart';

import '../features/captions/captions_controller.dart' show LiveTarget;

class CaptionsText {
  const CaptionsText();

  // ---- the section in Sound and subtitles
  String get heading => 'Captions on phones';
  String get hint => 'Each text subtitle can also go to the audience\'s phones as captions: the whole list before the film, '
      'shown with the sound each phone plays. The ticked ones go to Inclusia between films.';
  String get hubOnAir => 'Inclusia takes captions and sends them to the phones.';
  String get hubStored => 'Inclusia takes captions and keeps them; it sends them to the phones once its captions are switched on.';
  String get hubNone => 'This Inclusia takes no captions (an older firmware): nothing goes to the phones.';
  String get hubOffline => 'The kit is not answering: the lists go when it does.';
  String get noKit => 'This show has no Inclusia address: captions need the kit.';

  /// 0.56.5 (F18): the show finds Inclusia by itself and has not found it yet.
  String get kitLooking => 'Captions go when Inclusia is found (looking for it on this network).';
  String get toPhones => 'To phones';
  String filmTrack(int n) => 'Film track $n';
  String get language => 'Language';
  String get languageHint => 'ISO 639-3: ell, eng, fra';
  String get kind => 'Kind';
  String kindName(String k) => switch (k) {
        'sdh' => 'SDH (deaf and hard of hearing)',
        'forced' => 'Forced (only the foreign lines)',
        'ad' => 'AD script (audio description as text)',
        'easy' => 'Easy-language text',
        'easy_ad' => 'Easy-language AD text',
        'reader' => 'Reader text (for the spoken subtitles)',
        'easy_reader' => 'Easy-language reader text (for the spoken subtitles)',
        _ => 'Full subtitles',
      };
  String get label => 'Name on the phones';
  String onAir(int session) => 'On the phones · session $session';
  String stored(int session) => 'On Inclusia · session $session';
  String get between => 'Goes between films';
  String get notRead => 'Read between films';

  // 0.51.0 (P17)
  String otherProgram(int session, String label) =>
      'Session $session is used by another program${label.isEmpty ? '' : ' ($label)'}: the Show Player leaves it alone';
  String get adNotTaken => 'This Inclusia does not take AD scripts yet';
  // 0.55.0 (rules 1.15)
  String kindWaits(String k) => k == 'reader' || k == 'easy_reader'
      ? '${kindName(k)}: not a caption list, never sent to the phones (Settings > Spoken subtitles reads it aloud)'
      : '${k == 'easy_ad' ? 'Easy-language AD text' : 'Easy-language text'}: not sent to the phones (Inclusia has no caption kind for it yet)';
  String speakers(int n) => n == 1 ? '1 speaker named' : '$n speakers named';
  String problem(String code) => switch (code) {
        'picture' => 'A picture track: needs media\'s OCR first',
        'language' => 'Choose its language',
        'unreadable' => 'Cannot be read',
        'format' => 'Not SRT, WebVTT or ASS',
        'empty' => 'No text in it',
        'too_big' => 'Over 200 KB: too many or too long lines',
        'kind' => 'Not sent: no caption kind for it yet',
        _ => code,
      };
  String warnings(int n) => n == 1 ? '1 warning' : '$n warnings';
  String get noWarnings => 'No warnings';
  String get preview => 'Preview…';
  String get spoken => 'Spoken version…';

  /// 0.56.5 (F22): the same button while Settings > Spoken subtitles is on (that one makes the phones' version now).
  String get spokenOld => 'Voice over the film (old)…';
  String get spokenOldTip => 'The older way: a copy of the film with a voice reading these subtitles mixed in. '
      'Settings > Spoken subtitles is on and makes the spoken version for the phones by itself.';
  String get live => 'Live text to phones…';
  String get sendNow => 'Send now';
  String get removeAll => 'Remove from Inclusia';
  String sent(int n) => n == 1 ? 'Sent to Inclusia: 1 list.' : 'Sent to Inclusia: $n lists.';
  String get upToDate => 'Inclusia has these lists already.';
  String get filmPlaying => 'A film plays: its captions go after it.';
  String failed(String what) => 'Inclusia refused a list: $what';
  String get removed => 'Every caption list removed from Inclusia.';

  // ---- the Preview
  String previewTitle(String label) => 'Captions: $label';
  String listLine(int cues, int bytes, String lang, String kind) => '$cues cues · ${(bytes / 1024).toStringAsFixed(1)} KB · $lang · ${kindName(kind)}';
  String notes(Map<String, int> n) => [
        if (n['dropped'] != null) '${n['dropped']} empty left out',
        if (n['merged'] != null) '${n['merged']} with 3 lines or more put into 2',
        if (n['cut'] != null) '${n['cut']} lines cut at 200 bytes',
        if (n['reordered'] != null) 'put in order of their start',
        if (n['fixed_times'] != null) '${n['fixed_times']} without a length given half a second',
      ].join('; ');
  String warningName(String code) => switch (code) {
        'fast' => 'too fast to read',
        'short' => 'too short',
        'long' => 'too long',
        'overlap' => 'overlaps the cue before',
        'line' => 'a line over 42 characters',
        _ => code,
      };
  String warningValue(CaptionWarning w) => switch (w.code) {
        'fast' => '${w.value} characters a second (17 at most)',
        'short' || 'long' => '${(w.value / 1000).toStringAsFixed(1)} s',
        'overlap' => 'by ${(w.value / 1000).toStringAsFixed(1)} s',
        'line' => '${w.value} characters',
        _ => '${w.value}',
      };
  String get onlyWarnings => 'Only the cues with a warning';
  String get time => 'Time';
  String get text => 'Text';
  String cueKind(CueKind k) => switch (k) { CueKind.sound => 'sound', CueKind.music => 'music', CueKind.description => 'description', CueKind.dialogue => '' };
  String get close => 'Close';
  String get reading => 'Reading the subtitles…';

  // ---- the Spoken version
  String spokenTitle(String label) => 'Spoken version: $label';
  String get spokenHint => 'A voice reads these subtitles over the film, the film 10 dB under the voice: one more version for '
      'people who cannot read them (media\'s spoken_subs). Made before the show, never during a film.';
  String get voice => 'Voice';
  String get otherVoice => 'Another voice (engine/name)';
  String get cloudNote => 'A cloud voice sends the subtitles\' text to that service while the version is made (never during a show).';
  String get samples => 'Make 60 s samples';
  String get makingSamples => 'Making the samples…';
  String listenTo(String voice) => 'Listen: $voice';
  String get stop => 'Stop';
  String get make => 'Make the spoken version';
  String get making => 'Making it (a feature takes about 4 minutes)…';
  String result(SpokenResult r) => '${r.read} of ${r.cues} lines read; ${r.spedUp} spoken faster, ${r.intoGap} into the gap, '
      '${r.didNotFit} did not fit (the report next to it).';
  String get adding => 'Adding it to a copy of the film…';
  String madeFile(String name) => 'The film with its spoken version: $name';
  String get useIt => 'Use this film';
  String get usedIt => 'The film with its spoken version plays now: confirm Sound and languages again.';
  String get noTools => 'media\'s spoken_subs.py or Python 3 was not found (AURACAST_MEDIA_TOOLS, the package\'s media tools).';
  String get noFfmpeg => 'ffmpeg was not found: the spoken version cannot be added to the film.';
  String get noVoice => 'No voice for this language on this laptop: add one in Windows (Settings > Time & Language > Speech) '
      'or choose a cloud voice.';
  String spokenFailed(String msg) => 'spoken_subs failed: $msg';
  String addFailed(String msg) => 'ffmpeg could not add it: $msg';
  String get filmOn => 'A film is on: the spoken version is made between films.';
  String get stopped => 'Stopped.';
  String get cancel => 'Cancel';

  // ---- Live text to phones
  String get liveTitle => 'Live text to phones';
  String get liveHint => 'One short caption at once on the phones (an introduction, a Q&A, a message): sent three times, never '
      'kept; a phone that joins later does not see it.';
  String get where => 'Where';
  String target(LiveTarget t) => t.kind == 'new' ? 'New live captions in ${t.lang} · session ${t.session}' : '${t.label} · session ${t.session}';
  String get newLang => 'Language of new live captions';
  String get line1 => 'Line 1';
  String get line2 => 'Line 2 (optional)';
  String get speaker => 'Speaker (optional)';
  String get showFor => 'Shown for (s; 0 = until cleared)';
  String get send => 'Send';
  String get clear => 'Clear it';
  String liveSent(Object? id) => 'Sent (live cue $id).';
  String get liveCleared => 'Cleared.';
  String liveFailed(String code) => 'Not sent: $code';
  String get liveNoKit => 'The kit is not answering or takes no captions: nothing can be sent.';
  String get recent => 'Sent this session';
}
