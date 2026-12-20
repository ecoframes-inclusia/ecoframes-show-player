// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Captions on phones in Greek (0.36.0, P12c): every member of [CaptionsText] overridden.
library;

import 'package:player_core/player_core.dart';

import '../features/captions/captions_controller.dart' show LiveTarget;
import 'captions_strings.dart';

class CaptionsTextEl extends CaptionsText {
  const CaptionsTextEl();

  @override
  String get heading => 'Υπότιτλοι στα κινητά';
  @override
  String get hint => 'Κάθε υπότιτλος κειμένου μπορεί να πάει και στα κινητά του κοινού: όλη η λίστα πριν από την ταινία, '
      'και κάθε γραμμή εμφανίζεται με τον ήχο που παίζει το κινητό. Όσοι είναι επιλεγμένοι πηγαίνουν στο Inclusia ανάμεσα στις ταινίες.';
  @override
  String get hubOnAir => 'Το Inclusia δέχεται υπότιτλους και τους στέλνει στα κινητά.';
  @override
  String get hubStored => 'Το Inclusia δέχεται υπότιτλους και τους κρατά· τους στέλνει στα κινητά όταν ανοίξουν οι υπότιτλοί του.';
  @override
  String get hubNone => 'Αυτό το Inclusia δεν δέχεται υπότιτλους (παλαιότερο Firmware): τίποτα δεν πάει στα κινητά.';
  @override
  String get hubOffline => 'Το κιτ δεν απαντά: οι λίστες πηγαίνουν μόλις απαντήσει.';
  @override
  String get noKit => 'Η παράσταση δεν έχει διεύθυνση Inclusia: οι υπότιτλοι στα κινητά θέλουν το κιτ.';
  @override
  String get kitLooking => 'Οι υπότιτλοι πηγαίνουν μόλις βρεθεί το Inclusia (το ψάχνει σε αυτό το δίκτυο).';
  @override
  String get toPhones => 'Στα κινητά';
  @override
  String filmTrack(int n) => 'Κομμάτι της ταινίας $n';
  @override
  String get language => 'Γλώσσα';
  @override
  String get languageHint => 'ISO 639-3: ell, eng, fra';
  @override
  String get kind => 'Είδος';
  @override
  String kindName(String k) => switch (k) {
        'sdh' => 'Για κωφούς και βαρήκοους (SDH)',
        'forced' => 'Υποχρεωτικοί (μόνο οι ξένες φράσεις)',
        'ad' => 'Κείμενο ακουστικής περιγραφής (AD)',
        'easy' => 'Κείμενο σε εύκολη γλώσσα',
        'easy_ad' => 'Κείμενο ακουστικής περιγραφής σε εύκολη γλώσσα',
        'reader' => 'Κείμενο ανάγνωσης (για τους εκφωνημένους υπότιτλους)',
        'easy_reader' => 'Κείμενο ανάγνωσης σε εύκολη γλώσσα (για τους εκφωνημένους υπότιτλους)',
        _ => 'Πλήρεις υπότιτλοι',
      };
  @override
  String get label => 'Όνομα στα κινητά';
  @override
  String onAir(int session) => 'Στα κινητά · συνεδρία $session';
  @override
  String stored(int session) => 'Στο Inclusia · συνεδρία $session';
  @override
  String get between => 'Πηγαίνει ανάμεσα στις ταινίες';
  @override
  String get notRead => 'Διαβάζεται ανάμεσα στις ταινίες';
  @override
  String otherProgram(int session, String label) =>
      'Τη συνεδρία $session τη χρησιμοποιεί άλλο πρόγραμμα${label.isEmpty ? '' : ' ($label)'}: το Show Player δεν την αγγίζει';
  @override
  String get adNotTaken => 'Αυτό το Inclusia δεν δέχεται ακόμη κείμενα ακουστικής περιγραφής';
  @override
  String kindWaits(String k) => k == 'reader' || k == 'easy_reader'
      ? '${kindName(k)}: δεν είναι λίστα υποτίτλων, δεν στέλνεται ποτέ στα κινητά (το διαβάζουν φωναχτά οι Εκφωνημένοι υπότιτλοι)'
      : '${k == 'easy_ad' ? 'Κείμενο ακουστικής περιγραφής σε εύκολη γλώσσα' : 'Κείμενο σε εύκολη γλώσσα'}: δεν στέλνεται στα κινητά (το Inclusia δεν έχει ακόμη είδος υποτίτλων για αυτό)';
  @override
  String speakers(int n) => n == 1 ? '1 ομιλητής με όνομα' : '$n ομιλητές με όνομα';
  @override
  String problem(String code) => switch (code) {
        'picture' => 'Υπότιτλος-εικόνα: θέλει πρώτα OCR στα εργαλεία media',
        'language' => 'Διαλέξτε τη γλώσσα του',
        'unreadable' => 'Δεν διαβάζεται',
        'format' => 'Δεν είναι SRT, WebVTT ή ASS',
        'empty' => 'Δεν έχει κείμενο',
        'too_big' => 'Πάνω από 200 KB: πάρα πολλές ή πολύ μεγάλες γραμμές',
        'kind' => 'Δεν στέλνεται: δεν υπάρχει ακόμη είδος υποτίτλων για αυτό',
        _ => code,
      };
  @override
  String warnings(int n) => n == 1 ? '1 προειδοποίηση' : '$n προειδοποιήσεις';
  @override
  String get noWarnings => 'Καμία προειδοποίηση';
  @override
  String get preview => 'Προεπισκόπηση…';
  @override
  String get spoken => 'Εκφωνημένη εκδοχή…';
  @override
  String get spokenOld => 'Φωνή πάνω στην ταινία (παλιό)…';
  @override
  String get spokenOldTip => 'Ο παλιός τρόπος: ένα αντίγραφο της ταινίας με μια φωνή που διαβάζει αυτούς τους υπότιτλους. '
      'Οι Ρυθμίσεις > Εκφωνημένοι υπότιτλοι είναι ανοιχτές και φτιάχνουν μόνες τους την εκφωνημένη εκδοχή για τα κινητά.';
  @override
  String get live => 'Ζωντανό κείμενο στα κινητά…';
  @override
  String get sendNow => 'Αποστολή τώρα';
  @override
  String get removeAll => 'Αφαίρεση από το Inclusia';
  @override
  String sent(int n) => n == 1 ? 'Στάλθηκε στο Inclusia: 1 λίστα.' : 'Στάλθηκαν στο Inclusia: $n λίστες.';
  @override
  String get upToDate => 'Το Inclusia έχει ήδη αυτές τις λίστες.';
  @override
  String get filmPlaying => 'Παίζει ταινία: οι υπότιτλοί της πηγαίνουν μετά από αυτήν.';
  @override
  String failed(String what) => 'Το Inclusia αρνήθηκε μια λίστα: $what';
  @override
  String get removed => 'Όλες οι λίστες υποτίτλων αφαιρέθηκαν από το Inclusia.';

  @override
  String previewTitle(String label) => 'Υπότιτλοι: $label';
  @override
  String listLine(int cues, int bytes, String lang, String kind) =>
      '$cues γραμμές · ${(bytes / 1024).toStringAsFixed(1).replaceAll('.', ',')} KB · $lang · ${kindName(kind)}';
  @override
  String notes(Map<String, int> n) => [
        if (n['dropped'] != null) '${n['dropped']} κενές παραλείφθηκαν',
        if (n['merged'] != null) '${n['merged']} με 3 ή περισσότερες σειρές έγιναν 2',
        if (n['cut'] != null) '${n['cut']} σειρές κόπηκαν στα 200 byte',
        if (n['reordered'] != null) 'μπήκαν στη σειρά της αρχής τους',
        if (n['fixed_times'] != null) '${n['fixed_times']} χωρίς διάρκεια πήραν μισό δευτερόλεπτο',
      ].join('· ');
  @override
  String warningName(String code) => switch (code) {
        'fast' => 'πολύ γρήγορος για ανάγνωση',
        'short' => 'πολύ σύντομος',
        'long' => 'πολύ μεγάλος',
        'overlap' => 'επικαλύπτει τον προηγούμενο',
        'line' => 'σειρά πάνω από 42 χαρακτήρες',
        _ => code,
      };
  @override
  String warningValue(CaptionWarning w) => switch (w.code) {
        'fast' => '${'${w.value}'.replaceAll('.', ',')} χαρακτήρες το δευτερόλεπτο (το πολύ 17)',
        'short' || 'long' => '${(w.value / 1000).toStringAsFixed(1).replaceAll('.', ',')} δευτ.',
        'overlap' => 'κατά ${(w.value / 1000).toStringAsFixed(1).replaceAll('.', ',')} δευτ.',
        'line' => '${w.value} χαρακτήρες',
        _ => '${w.value}',
      };
  @override
  String get onlyWarnings => 'Μόνο οι γραμμές με προειδοποίηση';
  @override
  String get time => 'Χρόνος';
  @override
  String get text => 'Κείμενο';
  @override
  String cueKind(CueKind k) => switch (k) { CueKind.sound => 'ήχος', CueKind.music => 'μουσική', CueKind.description => 'περιγραφή', CueKind.dialogue => '' };
  @override
  String get close => 'Κλείσιμο';
  @override
  String get reading => 'Διαβάζονται οι υπότιτλοι…';

  @override
  String spokenTitle(String label) => 'Εκφωνημένη εκδοχή: $label';
  @override
  String get spokenHint => 'Μια φωνή διαβάζει αυτούς τους υπότιτλους πάνω από την ταινία, με την ταινία 10 dB χαμηλότερα: '
      'μία ακόμη εκδοχή για όσους δεν μπορούν να τους διαβάσουν (spoken_subs των εργαλείων media). Γίνεται πριν από την '
      'προβολή, ποτέ ενώ παίζει ταινία.';
  @override
  String get voice => 'Φωνή';
  @override
  String get otherVoice => 'Άλλη φωνή (μηχανή/όνομα)';
  @override
  String get cloudNote => 'Μια φωνή στο cloud στέλνει το κείμενο των υποτίτλων σε εκείνη την υπηρεσία όσο φτιάχνεται η εκδοχή '
      '(ποτέ κατά την προβολή).';
  @override
  String get samples => 'Δείγματα 60 δευτ.';
  @override
  String get makingSamples => 'Φτιάχνονται τα δείγματα…';
  @override
  String listenTo(String voice) => 'Ακρόαση: $voice';
  @override
  String get stop => 'Διακοπή';
  @override
  String get make => 'Δημιουργία εκφωνημένης εκδοχής';
  @override
  String get making => 'Φτιάχνεται (μια μεγάλου μήκους θέλει περίπου 4 λεπτά)…';
  @override
  String result(SpokenResult r) => 'Διαβάστηκαν ${r.read} από ${r.cues} γραμμές· ${r.spedUp} πιο γρήγορα, ${r.intoGap} μέσα στο κενό, '
      '${r.didNotFit} δεν χώρεσαν (η αναφορά δίπλα).';
  @override
  String get adding => 'Προστίθεται σε αντίγραφο της ταινίας…';
  @override
  String madeFile(String name) => 'Η ταινία με την εκφωνημένη εκδοχή: $name';
  @override
  String get useIt => 'Χρήση αυτής της ταινίας';
  @override
  String get usedIt => 'Παίζει τώρα η ταινία με την εκφωνημένη εκδοχή: επιβεβαιώστε ξανά το «Ήχος και γλώσσες».';
  @override
  String get noTools => 'Δεν βρέθηκε το spoken_subs.py των εργαλείων media ή Python 3 (AURACAST_MEDIA_TOOLS, τα εργαλεία media του πακέτου).';
  @override
  String get noFfmpeg => 'Δεν βρέθηκε το ffmpeg: η εκφωνημένη εκδοχή δεν μπορεί να προστεθεί στην ταινία.';
  @override
  String get noVoice => 'Δεν υπάρχει φωνή για αυτή τη γλώσσα σε αυτόν τον υπολογιστή: προσθέστε μία στα Windows (Ρυθμίσεις > Ώρα '
      'και γλώσσα > Ομιλία) ή διαλέξτε φωνή στο cloud.';
  @override
  String spokenFailed(String msg) => 'Το spoken_subs απέτυχε: $msg';
  @override
  String addFailed(String msg) => 'Το ffmpeg δεν μπόρεσε να την προσθέσει: $msg';
  @override
  String get filmOn => 'Παίζει ταινία: η εκφωνημένη εκδοχή φτιάχνεται ανάμεσα στις ταινίες.';
  @override
  String get stopped => 'Σταμάτησε.';
  @override
  String get cancel => 'Άκυρο';

  @override
  String get liveTitle => 'Ζωντανό κείμενο στα κινητά';
  @override
  String get liveHint => 'Ένας σύντομος υπότιτλος αμέσως στα κινητά (μια εισαγωγή, ερωτήσεις και απαντήσεις, ένα μήνυμα): '
      'στέλνεται τρεις φορές και δεν κρατιέται· ένα κινητό που μπαίνει αργότερα δεν τον βλέπει.';
  @override
  String get where => 'Πού';
  @override
  String target(LiveTarget t) =>
      t.kind == 'new' ? 'Νέοι ζωντανοί υπότιτλοι σε ${t.lang} · συνεδρία ${t.session}' : '${t.label} · συνεδρία ${t.session}';
  @override
  String get newLang => 'Γλώσσα νέων ζωντανών υποτίτλων';
  @override
  String get line1 => 'Σειρά 1';
  @override
  String get line2 => 'Σειρά 2 (προαιρετικά)';
  @override
  String get speaker => 'Ομιλητής (προαιρετικά)';
  @override
  String get showFor => 'Εμφάνιση για (δευτ.· 0 = μέχρι να σβηστεί)';
  @override
  String get send => 'Αποστολή';
  @override
  String get clear => 'Σβήσιμο';
  @override
  String liveSent(Object? id) => 'Στάλθηκε (ζωντανός υπότιτλος $id).';
  @override
  String get liveCleared => 'Σβήστηκε.';
  @override
  String liveFailed(String code) => 'Δεν στάλθηκε: $code';
  @override
  String get liveNoKit => 'Το κιτ δεν απαντά ή δεν δέχεται υπότιτλους: δεν μπορεί να σταλεί τίποτα.';
  @override
  String get recent => 'Σταλμένα σε αυτή τη συνεδρία';
}
