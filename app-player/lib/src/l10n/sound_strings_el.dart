// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The sound processor's words in Greek (0.35.0, P12b): every member of [SoundText] overridden.
library;

import 'package:player_core/player_core.dart';

import 'sound_strings.dart';

class SoundTextEl extends SoundText {
  const SoundTextEl();

  @override
  String title(String venue) => 'Ήχος: $venue';
  @override
  String get open => 'Ήχος…';
  @override
  String get routeHeading => 'Ο επεξεργαστής';
  @override
  String routeHint(String via) => 'Ο χώρος ελέγχει: $via (επιλέγεται στην Επεξεργασία χώρου). Η διεύθυνση και οι στάθμες του εδώ.';
  @override
  String get noRoute => 'Αυτός ο χώρος δεν έχει διαδρομή για τον ήχο: διαλέξτε μία στην Επεξεργασία χώρου (Επεξεργαστής ήχου), μετά ρυθμίστε τη εδώ.';
  @override
  String viaName(SoundVia v) => switch (v) {
        SoundVia.none => 'κανένας',
        SoundVia.companion => 'Bitfocus Companion (OSC)',
        SoundVia.dolbyCp => 'Dolby CP750 / CP850 / CP950',
        SoundVia.datasat => 'Datasat AP2x',
        SoundVia.usl => 'USL JSD-100',
        SoundVia.qsys => 'Q-SYS (QRC)',
        SoundVia.x32 => 'Behringer X32 (OSC)',
        SoundVia.yamahaRcp => 'Yamaha (RCP)',
      };
  @override
  String get host => 'Διεύθυνση';
  @override
  String get port => 'Θύρα (κενό = της συσκευής)';
  @override
  String get model => 'Μοντέλο';
  @override
  String get modelCp750 => 'CP750';
  @override
  String get modelCp850 => 'CP850 / CP950';
  @override
  String get reference => 'Αναφορά';
  @override
  String referenceHint(String units) =>
      units == 'fader' ? 'Ο fader της Dolby (7.0 = η αναφορά της Dolby) που ακούγεται σωστά εδώ' : 'Σε dB: η στάθμη που ακούγεται σωστά εδώ';
  @override
  String get ceiling => 'Ανώτατο';
  @override
  String get ceilingHint => 'Ποτέ πάνω από αυτό (απορρίπτεται)';
  @override
  String get ramp => 'Άνοδος ανά δευτερόλεπτο';
  @override
  String rampHint(String units) =>
      units == 'fader' ? 'Περίπου 0,15 (0,5 dB το δευτερόλεπτο)· μια άνοδος δεν πηδά ποτέ' : 'Περίπου 0,5 dB· μια άνοδος δεν πηδά ποτέ';
  @override
  String get intermissionMute => 'Σίγαση στο διάλειμμα (ξανά ήχος όταν αρχίζει η επόμενη ταινία)';
  @override
  String get inputsHeading => 'Είσοδος ανά σκηνή';
  @override
  String get inputsHint => 'Η είσοδος του επεξεργαστή για κάθε σκηνή (κενό = μένει όπως είναι): η ταινία, η μουσική του διαλείμματος, ...';
  @override
  String get companionVariable => 'Μεταβλητή του Companion για τη στάθμη';
  @override
  String get companionButtons => 'Κουμπιά του Companion';
  @override
  String get companionButtonsHint => 'Ένα ανά γραμμή: mute 1/0/0, unmute 1/0/1, input:film 1/1/0 (σελίδα/γραμμή/στήλη)';
  @override
  String get qsysControls => 'Ονομασμένα controls του Q-SYS';
  @override
  String get qsysHint => 'Ένα ανά γραμμή: gain MainGain, mute MainMute, input InputSelect';
  @override
  String get x32Path => 'Κανάλι X32';
  @override
  String get confirmHeading => 'Επιβεβαιώνει ο τεχνικός του χώρου';
  @override
  String get confirm => 'Η αναφορά και το ανώτατο είναι σωστά για αυτή την αίθουσα.';
  @override
  String confirmedOn(String date) => 'επιβεβαιώθηκε στις $date';
  @override
  String get testHeading => 'Δοκιμή';
  @override
  String get testHint => 'Διαβάστε τη στάθμη· φέρτε τη στην αναφορά (η άνοδος γίνεται σιγά)· σίγαση και ξανά ήχος.';
  @override
  String get read => 'Ανάγνωση της στάθμης';
  @override
  String get toReference => 'Στην αναφορά';
  @override
  String get down3 => '3 dB κάτω';
  @override
  String get setLevel => 'Στάθμη';
  @override
  String get set => 'Ορισμός';
  @override
  String get muteIt => 'Σίγαση';
  @override
  String get unmuteIt => 'Ξανά ήχος';
  @override
  String levelNow(double? level, String units, bool muted) =>
      level == null ? 'Η στάθμη δεν είναι γνωστή ακόμη' : 'Τώρα: ${level.toStringAsFixed(1)} ${units == 'fader' ? '(fader)' : 'dB'}${muted ? ', σε σίγαση' : ''}';
  @override
  String get markTested => 'Δουλεύει: δοκιμάστηκε σήμερα';
  @override
  String testedOn(String date) => 'Δοκιμάστηκε σε αυτή την αίθουσα στις $date.';
  @override
  String get notTested => 'Δεν έχει δοκιμαστεί ακόμη σε αυτή την αίθουσα.';
  @override
  String get noReadBack => 'Αυτή η διαδρομή δεν διαβάζει τη στάθμη (Companion): κοιτάξτε τη συσκευή.';
  @override
  String get save => 'Αποθήκευση';
  @override
  String get saved => 'Ο ήχος αποθηκεύτηκε για αυτόν τον χώρο.';
  @override
  String confirmRiseTitle(String to) => 'Άνοδος της στάθμης στο $to;';
  @override
  String get confirmRiseBody => 'Είναι πάνω από την αναφορά αυτής της αίθουσας. Ανεβαίνει σιγά (περίπου 0,5 dB το δευτερόλεπτο)· το ανώτατο ισχύει.';
  @override
  String get raise => 'Άνοδος';
  @override
  String failed(String what, String why) => 'Επεξεργαστής ήχου ($what): $why. Ρυθμίστε τον με το χέρι.';
  @override
  String mismatch(String why) => 'Επεξεργαστής ήχου: $why. Ελέγξτε τον με το χέρι (δεν στέλνεται ξανά).';
  @override
  String done(String what, double? level) => 'Ήχος: $what${level == null ? '' : ', ${level.toStringAsFixed(1)}'}';
}
