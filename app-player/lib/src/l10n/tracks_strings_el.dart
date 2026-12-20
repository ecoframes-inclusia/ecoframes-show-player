// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The words of the film's sound and subtitles in Greek (0.23.0, P11l): every member of [TracksText]
/// (test/film_tracks_test.dart checks that each is overridden).
library;

import 'package:player_core/player_core.dart';

import 'tracks_strings.dart';

class TracksTextEl extends TracksText {
  const TracksTextEl();

  @override
  String title(String film) => 'Ήχος και γλώσσες: $film';
  @override
  String readBy(String via) => switch (via) {
        'mpv' => 'διαβάστηκε με το mpv (δεν υπάρχει ffprobe σε αυτόν τον υπολογιστή: δεν φαίνονται οι σημάνσεις original, dub και commentary)',
        'mpv+tracks.json' => 'διαβάστηκε με το mpv και το tracks.json του prepare_film',
        'ffprobe+tracks.json' => 'διαβάστηκε με το ffprobe και το tracks.json του prepare_film',
        _ => 'διαβάστηκε με το $via',
      };
  @override
  String get hallLanguage => 'Η γλώσσα της αίθουσας';
  @override
  String hallOwn(String showHall) => 'Της ταινίας (επιβεβαιωμένη)· της προβολής, για τις ταινίες που δεν επιβεβαιώθηκαν ακόμα: $showHall';
  @override
  String get hallShow => 'Της προβολής: την παίρνουν οι ταινίες που δεν επιβεβαιώθηκαν ακόμα· μια επιβεβαιωμένη ταινία κρατά τη δική της';
  @override
  String get hallTip => 'Αυτή τη γλώσσα διαβάζει το κοινό: οι υπότιτλοι προτείνονται γι’ αυτήν. Αποθηκεύεται στο αρχείο προβολής (hall_language)· μια ταινία επιβεβαιωμένη στο Ήχος και γλώσσες κρατά τη δική της (η εγγραφή της).';
  @override
  String get reading => 'Διαβάζονται ο ήχος και οι υπότιτλοι της ταινίας...';
  @override
  String get notRead => 'Παίζει ταινία στον προβολέα: η ταινία διαβάζεται μόνο όταν το ζητήσετε.';
  @override
  String get readNow => 'Ανάγνωση τώρα';
  @override
  String cannotRead(String why) => 'Δεν διαβάστηκε: $why';
  @override
  String get rulesMissing => 'Λείπει το αρχείο κανόνων tracks_rules.json του media (ανήκει στον φάκελο data δίπλα στην εφαρμογή)';

  @override
  String get usbLayout => 'Διάταξη USB';
  @override
  String get usbLayoutTip => 'Πώς φτάνουν οι ταινίες της προβολής στο Inclusia στην κάρτα 8 καναλιών, για όλες τις ταινίες της προβολής '
      '(usb_layout στο αρχείο προβολής). Το προφίλ του Inclusia πρέπει να δρομολογεί με τον ίδιο τρόπο (Προφίλ > Διάταξη mono 8)· '
      'οι ταινίες που επιβεβαιώθηκαν για την άλλη διάταξη επιβεβαιώνονται ξανά.';
  @override
  String layoutName(String layout) => switch (layout) {
        'mono8' => 'Οκτώ μονοφωνικές εκδοχές (4 Auracast + 4 μόνο για κινητά)',
        'mono16' => 'Δεκαέξι μονοφωνικές εκδοχές (4 Auracast + 12 μόνο για κινητά)',
        'hall16' => 'Το ζεύγος της αίθουσας κοινό, USB 1+2, και 15 μονοφωνικές εκδοχές (4 Auracast + 11 μόνο για κινητά)',
        'hall16c' => 'Το ζεύγος της αίθουσας και αντίγραφο για το Auracast 1, και 14 μονοφωνικές εκδοχές (4 Auracast + 10 μόνο για κινητά)',
        'mono4' => 'Τέσσερις μονοφωνικές εκδοχές (κάρτα 4 καναλιών)',
        _ => 'Τέσσερα στερεοφωνικά ζεύγη (4 εκδοχές)',
      };
  @override
  String get versionsHeadingMono8 => 'Εκδοχές ήχου: τέσσερις στο Auracast, έως τέσσερις ακόμη μόνο για κινητά';
  @override
  String versionsHeadingMono(int phones) =>
      phones == 4 ? versionsHeadingMono8 : 'Εκδοχές ήχου: τέσσερις στο Auracast, έως $phones ακόμη μόνο για κινητά';
  @override
  String get liveNoteMono16 => 'Παίζει ζωντανά, δεκαέξι μονοφωνικές εκδοχές στην κάρτα 16 καναλιών: σημειώστε Auracast για τις (έως '
      'τέσσερις) εκδοχές που πάνε και στα ακουστικά και στα βαρηκοΐας (USB 1..4)· οι άλλες πάνε μόνο στα κινητά (USB 5..16, οι ροές '
      'μόνο για κινητά 1..12 του Inclusia). Το Inclusia κωδικοποιεί μόνο του έως οκτώ ροές κινητών· για περισσότερες ενεργοποιήστε τον '
      'κωδικοποιητή του φορητού (Ρυθμίσεις > Inclusia). Μια εκδοχή Auracast που λείπει έχει την πρωτότυπη.';
  // 0.54.0 (P24): the layouts with the hall's own stereo pair
  @override
  String liveNoteHall(String layout, {String? hall}) => '${hall == null ? 'Αίθουσα: USB 1+2, το Πρωτότυπο στερεοφωνικά (ένα μονοφωνικό Πρωτότυπο και στις δύο πλευρές). ' : 'Αίθουσα: USB 1+2, η $hall στερεοφωνικά (η πρώτη γραμμή· μια μονοφωνική εκδοχή και στις δύο πλευρές). '}'
      '${layout == 'hall16' ? 'Το Auracast 1 παίζει το ίδιο ζεύγος ως μονοφωνική μίξη· οι άλλες εκδοχές Auracast στα USB 3..5, όσες είναι μόνο για '
          'κινητά στα USB 6..16 (οι ροές μόνο για κινητά 1..11 του Inclusia)' : 'Το Auracast 1 έχει το μονοφωνικό αντίγραφο του Πρωτοτύπου στο USB 3· '
          'οι άλλες εκδοχές Auracast στα USB 4..6, όσες είναι μόνο για κινητά στα USB 7..16 (οι ροές μόνο για κινητά 1..10 του Inclusia)'}. '
      'Σημειώστε Auracast για τις (έως τέσσερις) εκδοχές που πάνε και στα ακουστικά και στα βαρηκοΐας. Σε αυτή τη διάταξη κάθε εκδοχή '
      'εκτός από ${hall == null ? 'το Πρωτότυπο' : 'την $hall'} είναι προς το παρόν μονοφωνική. Μια εκδοχή Auracast που λείπει έχει την πρωτότυπη.';
  @override
  String get masterMono16Note => 'Master mono16 φτιαγμένο με το prepare_film: τέσσερις εκδοχές στο Auracast (USB 1..4) και όσες είναι '
      'μόνο για κινητά στα USB 5..16, όπως τις έβαλε το prepare_film.';
  @override
  String phonesFullOf(int n) => n == 4 ? phonesFull : 'Έως $n εκδοχές μόνο για κινητά: βάλτε πρώτα «καμία» σε μία από αυτές.';
  @override
  String get liveNoteMono8 => 'Παίζει ζωντανά, οκτώ μονοφωνικές εκδοχές: σημειώστε Auracast για τις (έως τέσσερις) εκδοχές που πάνε και '
      'στα ακουστικά και στα βαρηκοΐας (USB 1..4)· οι άλλες πάνε μόνο στα κινητά (USB 5..8, οι ροές μόνο για κινητά του Inclusia). '
      'Μια εκδοχή Auracast που λείπει έχει την πρωτότυπη. Το prepare_film μένει ο ασφαλής δρόμος για δύσκολα αρχεία (η εντολή παρακάτω).';
  @override
  String get masterMono8Note => 'Master mono8 φτιαγμένο με το prepare_film: τέσσερις εκδοχές στο Auracast (USB 1..4) και όσες είναι μόνο '
      'για κινητά στα USB 5..8, όπως τις έβαλε το prepare_film (το -Set V5=... του μετακινεί μια εκδοχή).';
  @override
  String get colAuracast => 'Auracast';
  @override
  String get colAuracastTip => 'Σημειωμένο: και στο Auracast (ακουστικά και βαρηκοΐας), έως τέσσερις. Χωρίς σημάδι: μόνο στα κινητά (Wi-Fi).';
  @override
  String get auracastFull => 'Έως τέσσερις εκδοχές στο Auracast: βγάλτε πρώτα το σημάδι από μία.';
  @override
  String get phonesFull => 'Έως τέσσερις εκδοχές μόνο για κινητά: βάλτε πρώτα «καμία» σε μία από αυτές.';
  @override
  String rowAuracast(int n, int usb) => 'Auracast $n\nUSB $usb';
  @override
  String rowPhones(int n, int usb) => 'Μόνο κινητά $n\nUSB $usb';
  @override
  String get rowUnused => 'δεν χρησιμοποιείται';
  @override
  String filledAuracast(int n, int usb) => 'Auracast $n · USB $usb: δεν χρησιμοποιείται σε αυτή την ταινία (καμία γραμμή δεν πάει εκεί): '
      'κλειστή ανάμεσα στις ταινίες· το Inclusia την κρατά στον αέρα στη λειτουργία προβολής.';
  @override
  String get noVersion => 'καμία (δεν χρησιμοποιείται)';
  @override
  String get phonesOnly => 'μόνο κινητά';
  @override
  String sameNames(List<String> names) =>
      'Δύο εκδοχές έχουν το ίδιο όνομα (${names.join(', ')}): το Inclusia θέλει δικό του όνομα για καθεμία. Μετονομάστε τη μία ή βγάλτε τη μία.';
  @override
  String sameNamesRows(String name, List<String> rows) =>
      'Δύο εκδοχές έχουν το ίδιο όνομα ($name): ${rows.join(' και ')}. Το Inclusia θέλει δικό του όνομα για καθεμία. Μετονομάστε τη μία ή βγάλτε τη μία.';
  @override
  String tooManyAuracast(String why) => 'Δεν γίνεται: $why';

  @override
  String get versionsHeading => 'Εκδοχές ήχου: οι τέσσερις εκπομπές';
  @override
  String get masterNote => 'Master φτιαγμένο με το prepare_film: το ένα κομμάτι ήχου του φέρνει τις τέσσερις εκδοχές με αυτή τη σειρά.';
  @override
  String get notMasterNote => 'Δεν είναι master: η εφαρμογή παίζει ένα κομμάτι ήχου του στην πρώτη εκπομπή. Ένα master από το '
      'prepare_film δίνει σε κάθε εκπομπή τη δική της εκδοχή (η εντολή πιο κάτω, με τα κομμάτια που διαλέγετε εδώ).';
  @override
  String get plays => 'Η εφαρμογή παίζει';

  @override
  String get wayLabel => 'Πώς παίζει η ταινία';
  @override
  String get wayLive => 'Κάθε εκπομπή τη δική της εκδοχή';
  @override
  String get wayTrack => 'Ένα κομμάτι στην πρώτη εκπομπή';
  @override
  String get wayLiveTip => 'Η εφαρμογή στέλνει τα κομμάτια της ίδιας της ταινίας στα κανάλια USB του Inclusia ενώ παίζει: δεν χρειάζεται master';
  @override
  String get wayTrackTip => 'Το κομμάτι που επιλέγεται παρακάτω στην πρώτη εκπομπή· οι άλλες δεν μεταφέρουν τίποτα σε αυτή την ταινία (0.41.0)';
  @override
  String get liveNote => 'Παίζει ζωντανά: κάθε εκπομπή έχει την εκδοχή που διαλέξατε γι’ αυτήν, κατευθείαν από τα κομμάτια της ταινίας '
      '(στερεοφωνικά ζεύγη στην κάρτα 8 καναλιών, μονοφωνικά στην κάρτα 4 καναλιών). Οποιαδήποτε εκδοχή μπορεί να πάει σε οποιαδήποτε '
      'εκπομπή· μια εκπομπή χωρίς δική της εκδοχή έχει την πρωτότυπη. Το prepare_film μένει ο ασφαλής δρόμος για δύσκολα αρχεία '
      '(η εντολή παρακάτω).';
  @override
  String get wayAutoNote => 'Αυτόν τον τρόπο τον διάλεξε η εφαρμογή: η ταινία έχει δύο ή περισσότερες σίγουρες εκδοχές, οπότε η καθεμία '
      'πάει στη δική της εκπομπή και το Inclusia παίρνει τα ονόματά τους ανάμεσα στις ταινίες. Αλλάξτε τον εδώ αν θέλετε· η επιλογή σας '
      'κρατιέται.';
  @override
  String get downmix => 'Μίξη σε στέρεο';
  @override
  String get downmixStandard => 'Τυπική (κέντρο και surround −3 dB, χωρίς LFE)';
  @override
  String get downmixDialogue => 'Ενίσχυση διαλόγων (κέντρο +3 dB, τα υπόλοιπα −3 dB)';
  @override
  String get downmixStandardShort => 'Τυπική';
  @override
  String get downmixDialogueShort => 'Ενίσχυση διαλόγων';
  @override
  String downmixNone(int? channels) => channels == 1 ? 'Μίξη σε στέρεο: καμία (μονοφωνικό)' : 'Μίξη σε στέρεο: καμία (στερεοφωνικό)';
  @override
  String get downmixBed => 'Μίξη σε στέρεο: τυπική (η πρωτότυπη κάτω από τη φωνή)';
  @override
  String get downmixTip => 'Πώς μια εκδοχή 5.1 ή 7.1 γίνεται το στερεοφωνικό ζεύγος (ή μονοφωνικό) που μεταδίδεται. Τυπική: το κέντρο '
      '(οι διάλογοι) στα −3 dB και στις δύο πλευρές, τα surround στα −3 dB, το LFE (εφέ χαμηλών) έξω. Ενίσχυση διαλόγων, για '
      'βαρήκοους: το κέντρο 3 dB δυνατότερα, όλα τα άλλα 3 dB πιο χαμηλά. Ένας περιοριστής κρατά τις κορυφές κάτω από το μέγιστο, '
      'ώστε να μην παραμορφώνει ποτέ.';
  @override
  String get downmixChanged => 'Η μίξη σε στέρεο άλλαξε: μετρήστε ξανά την ένταση για την ενίσχυσή της.';
  @override
  String get originalAgain => 'δεν χρησιμοποιείται: κλειστή (χωρίς δική της εκδοχή)';
  @override
  String get noOwnVersion => 'χωρίς δική της εκδοχή';
  @override
  String get liveNeedsInt => 'Διαλέξτε το κομμάτι της πρωτότυπης για την πρώτη εκπομπή: το χρειάζεται η ζωντανή αντιστοίχιση.';
  @override
  String get colGain => 'Ενίσχυση';
  @override
  String get colGainTip => 'Η ενίσχυση που φέρνει αυτή την εκδοχή στο επίπεδο της ταινίας (η ένταση της πρωτότυπης, μετρημένη με το ffmpeg)';
  @override
  String gain(double? db) => db == null ? '-' : '${db.isNegative ? '' : '+'}${db.toStringAsFixed(1).replaceAll('.', ',')} dB';
  @override
  String get measure => 'Μέτρηση έντασης';
  @override
  String get measureTip => 'Η ένταση κάθε εκδοχής όπως την ακούνε (EBU R128 με το ffmpeg, ένα πέρασμα της ταινίας: περίπου ένα λεπτό '
      'για μεγάλου μήκους)';
  @override
  String get measuring => 'Μετριέται η ένταση (ffmpeg)...';
  @override
  String measuredLine(double? film) =>
      film == null ? 'Μετρήθηκε.' : 'Μετρήθηκε: το επίπεδο της ταινίας ${film.toStringAsFixed(1).replaceAll('.', ',')} LUFS.';
  @override
  String get notMeasured => 'Δεν μετρήθηκε: χωρίς ενίσχυση.';
  @override
  String get noFfmpeg => 'Δεν υπάρχει ffmpeg σε αυτόν τον υπολογιστή: η ένταση δεν μετριέται (οι εκδοχές παίζουν όπως είναι στο αρχείο).';
  @override
  String measureFailed(String why) => 'Η ένταση δεν μετρήθηκε: $why';
  @override
  String get gains => 'Εξίσωση έντασης (στο επίπεδο της ταινίας)';
  @override
  String get gainsTip => 'Ναι: κάθε εκδοχή παίζει στο επίπεδο της ταινίας (καμία δυνατότερα από την ταινία). Όχι: όπως είναι στο αρχείο.';
  @override
  String get colBroadcast => 'Εκπομπή';
  @override
  String get colVersion => 'Εκδοχή';
  @override
  String get colTrack => 'Κομμάτι';
  @override
  String get colName => 'Όνομα';
  @override
  String get colInfo => 'Πληροφορίες προγράμματος';
  @override
  String get colInfoTip => 'Οι πληροφορίες προγράμματος που δείχνουν τα κινητά (63 bytes, και ελληνικά): ο τίτλος του '
      'κομματιού όταν λέει κάτι, αλλιώς οι λέξεις των κανόνων';
  @override
  String trackTitle(String t) => 'Ο τίτλος στην ταινία: $t';
  @override
  String get autoNamesNote => 'Το Inclusia παίρνει μόνο του αυτά τα ονόματα, πληροφορίες προγράμματος και γλώσσες όταν η ταινία '
      'φορτωθεί ή οπλιστεί και δεν παίζει τίποτα (Ρυθμίσεις > Inclusia)· ξεκινούν ξανά μόνο οι μεταδόσεις που αλλάζουν.';
  @override
  String get colNameTip => 'Το όνομα της εκπομπής στους δέκτες (λατινικοί χαρακτήρες, προτείνεται για το προφίλ του kit)';
  @override
  String usb(List<int> ch) => 'USB ${ch.join('+')}';
  @override
  String slot(String id) => slotWord(id, el: true);
  @override
  String role(String? r) => switch (r) {
        'original' => 'πρωτότυπη εκδοχή',
        'dub' => 'μεταγλώττιση',
        'ad' => 'ακουστική περιγραφή',
        'hoh' => 'για βαρήκοους (καθαρός διάλογος)',
        'kids' => 'παιδική εκδοχή',
        'easy' => 'εύληπτη εκδοχή',
        'commentary' => 'σχολιασμός',
        'spoken' => 'εκφωνημένοι υπότιτλοι',
        null => 'καμία',
        _ => 'άγνωστο',
      };
  @override
  String status(String s) => switch (s) {
        'ok' => 'σίγουρο',
        'fallback' => 'άλλη εκδοχή',
        'proposal' => 'πιθανό',
        'guess' => 'εικασία',
        'conflict' => 'αντίφαση',
        'missing' => 'λείπει',
        'operator' => 'επιλογή σας',
        _ => s,
      };
  @override
  String how(String? h) => switch (h) {
        'ok' => 'αποφασίστηκε από το prepare_film',
        'operator' => 'επιλέχθηκε όταν φτιάχτηκε το master',
        'proposal accepted' => 'πιθανό κομμάτι που έγινε δεκτό όταν φτιάχτηκε το master',
        'fallback' => 'άλλη εκδοχή: η ταινία δεν έχει δική της',
        'filled from INT' => 'δεν χρησιμοποιείται: η ταινία δεν έχει δική της εκδοχή (κλειστή)',
        null => 'δεν αποφασίστηκε',
        _ => h,
      };
  @override
  String language(String? code, TrackRules? rules) => code == null ? 'άγνωστη γλώσσα' : '${rules?.nameEl(code) ?? code} ($code)';
  @override
  String get noTrack => 'κανένα';
  @override
  String trackItem(String label, String role, String? lang) =>
      '${label.replaceFirst('audio ', 'ήχος ')}: $role${lang == null ? '' : ', $lang'}';
  @override
  String unplaced(List<String> list) => 'Δεν μπαίνουν σε εκπομπή: ${list.join('· ')}';
  @override
  String get conflictsHeading => 'Αντιφάσεις: τίποτα από αυτά δεν δρομολογείται μόνο του';
  @override
  String get notesHeading => 'Σημειώσεις';
  @override
  String get prepareHeading => 'Φτιάξτε master με αυτές τις εκδοχές (PowerShell, στον φάκελο του repo)';
  @override
  String get copyCommand => 'Αντιγραφή της εντολής';
  @override
  String get commandCopied => 'Η εντολή του prepare_film αντιγράφηκε.';
  @override
  String reasonsTip(List<String> r) => r.isEmpty ? 'Καμία ένδειξη' : r.join('\n');

  @override
  String get subtitlesHeading => 'Υπότιτλοι: ένα κομμάτι ή κανένα';
  @override
  String get subNone => 'Χωρίς υπότιτλους';
  @override
  String kind(String k) => switch (k) {
        'full' => 'πλήρεις',
        'sdh' => 'SDH (για κωφούς και βαρήκοους)',
        'forced' => 'αναγκαστικοί (μόνο τα ξενόγλωσσα σημεία)',
        'ad' => 'κείμενο ακουστικής περιγραφής (AD)',
        _ => k,
      };
  @override
  String source(String s) => s == 'embedded' ? 'μέσα στην ταινία' : 'αρχείο';
  @override
  String get proposed => 'πρόταση';
  @override
  String get picture => 'εικόνα: φαίνεται όπως φτιάχτηκε';
  @override
  String textCandidates(List<(String, double)> c, TrackRules? rules) =>
      'το κείμενο μοιάζει ${c.map((x) => '${rules?.nameEl(x.$1) ?? x.$1} ${(x.$2 * 100).round()} %').join(' ή ')}: ελέγξτε τη γλώσσα του';
  @override
  String get noSubtitles => 'Η ταινία δεν έχει κομμάτια υποτίτλων ούτε αρχεία υποτίτλων δίπλα της.';
  @override
  String why(SubtitleWhy w, String? film, String hall, TrackRules? rules) {
    final h = rules?.nameEl(hall) ?? hall, f = film == null ? '?' : (rules?.nameEl(film) ?? film);
    return switch (w) {
      SubtitleWhy.languageUnknown => 'Η γλώσσα της ταινίας δεν είναι γνωστή: διαλέξτε τους υπότιτλους.',
      SubtitleWhy.hallForced => 'Η ταινία είναι στα $h: οι αναγκαστικοί υπότιτλοί της στα $h για τα σημεία σε άλλες γλώσσες.',
      SubtitleWhy.hallNone => 'Η ταινία είναι στα $h: χωρίς υπότιτλους.',
      SubtitleWhy.full => 'Η ταινία είναι στα $f: πλήρεις υπότιτλοι στα $h.',
      SubtitleWhy.sdh => 'Η ταινία είναι στα $f και δεν έχει πλήρεις υπότιτλους στα $h: οι SDH στα $h.',
      SubtitleWhy.forcedHall => 'Η ταινία είναι στα $f και έχει μόνο αναγκαστικούς υπότιτλους στα $h.',
      SubtitleWhy.forcedOwn => 'Δεν υπάρχουν υπότιτλοι στα $h: οι αναγκαστικοί της ταινίας στα $f (η αίθουσα ακούει την πρωτότυπη).',
      SubtitleWhy.noneForeign => 'Η ταινία είναι στα $f και δεν έχει υπότιτλους στα $h.',
    };
  }

  @override
  String get confirm => 'Επιβεβαίωση';
  @override
  String get confirmTip => 'Οι εκδοχές, τα ονόματα και οι υπότιτλοι όπως φαίνονται αποθηκεύονται στο αρχείο προβολής, επιβεβαιωμένα';
  @override
  String confirmed(String film) => '$film: ο ήχος και οι υπότιτλοι επιβεβαιώθηκαν';
  @override
  String whenApplies({required bool hallNow}) => hallNow
      ? 'Η ταινία είναι φορτωμένη: η αίθουσα (Ηχείο, Μονοφωνικό/Στερεοφωνικό) αλλάζει τώρα· τα ακουστικά και τα κινητά αλλάζουν στην επόμενη ταινία.'
      : 'Η ταινία είναι φορτωμένη: τίποτα δεν αλλάζει όσο παίζει· τα ακουστικά, τα κινητά και η αίθουσα αλλάζουν στην επόμενη ταινία.';
  @override
  String confirmedLoaded(String film, {required bool hallNow}) => '${confirmed(film)}. ${whenApplies(hallNow: hallNow)}';
  @override
  String get applyNow => 'Εφαρμογή τώρα';
  @override
  String get applyNowTip => 'Επιβεβαιώνει ό,τι φαίνεται εδώ και φορτώνει ξανά την ταινία στο ίδιο σημείο με αυτό: η αίθουσα και '
      'τα κινητά μένουν χωρίς ήχο για περίπου 2-3 δευτερόλεπτα';
  @override
  String get applyNowNothing => 'Δεν υπάρχει κάτι να εφαρμοστεί: η ταινία παίζει ήδη με αυτόν τον ήχο. Αλλάξτε πρώτα κάτι.';
  @override
  String get applyNowTitle => 'Εφαρμογή του νέου ήχου τώρα;';
  @override
  String applyNowBody(String film, String at) => 'Η ταινία $film σταματά για λίγο και συνεχίζει από το $at με τον νέο ήχο, '
      'τις εκδοχές και τα ονόματα. Η αίθουσα και τα κινητά μένουν χωρίς ήχο για περίπου 2-3 δευτερόλεπτα· η εικόνα είναι μαύρη στο μεταξύ.';
  @override
  String get applyNowYes => 'Εφαρμογή τώρα';
  @override
  String applyNowDone(String film) => '$film: φορτώθηκε ξανά στο ίδιο σημείο με τον νέο ήχο.';
  @override
  String get checkFilm => 'Έλεγχος ταινίας';
  @override
  String get checkFilmTip => 'Ο έλεγχος του media για το αρχείο σύμφωνα με τις προδιαγραφές παράδοσης v1.2, στα ελληνικά και στα αγγλικά';

  @override
  String checkTitle(String film) => 'Έλεγχος ταινίας: $film';
  @override
  String get reportGreek => 'Ελληνικά';
  @override
  String get reportEnglish => 'English';
  @override
  String get reportBoth => 'Και τα δύο';
  @override
  String reportResult(bool ready, int errors, int warnings) => ready
      ? 'Έτοιμο για αποστολή ($warnings παρατηρήσεις)'
      : 'Χρειάζεται διόρθωση: $errors σημεία με X, $warnings παρατηρήσεις';
  @override
  String get copyReport => 'Αντιγραφή';
  @override
  String get reportCopied => 'Η αναφορά αντιγράφηκε.';
  @override
  String get close => 'Κλείσιμο';

  @override
  String get button => 'Ήχος και γλώσσες';
  @override
  String get buttonTip => 'Οι εκδοχές ήχου, τα ονόματα των εκπομπών και οι υπότιτλοι, όπως προτείνονται από την ταινία: ελέγξτε και επιβεβαιώστε';
  @override
  String get saveFirst => 'Αποθηκεύστε ή ακυρώστε πρώτα τις αλλαγές: το «Ήχος και γλώσσες» γράφει το ίδιο το στοιχείο';
  @override
  String get open => 'Άνοιγμα...';
  @override
  String get stateNone => 'δεν διαβάστηκε';
  @override
  String get stateProposed => 'προς επιβεβαίωση';
  @override
  String stateConflicts(int n) => n == 1 ? '1 αντίφαση' : '$n αντιφάσεις';
  @override
  String get stateConfirmed => 'επιβεβαιωμένο';
  @override
  String get stateLive => 'παίζει ζωντανά';
  @override
  String statePhones(int n) => n == 1 ? '1 εκδοχή μόνο για κινητά' : '$n εκδοχές μόνο για κινητά';
  @override
  String get stateChanged => 'η ταινία άλλαξε';
  @override
  String addedRead(int n) => n == 1
      ? 'προτάθηκαν ο ήχος και οι υπότιτλοι της ταινίας: ελέγξτε και επιβεβαιώστε στο «Ήχος και γλώσσες»'
      : 'προτάθηκαν ο ήχος και οι υπότιτλοι $n ταινιών: ελέγξτε και επιβεβαιώστε την καθεμία στο «Ήχος και γλώσσες»';
  @override
  String get addedNotRead => 'παίζει ταινία στον προβολέα: οι νέες ταινίες διαβάζονται αργότερα («Ήχος και γλώσσες» ή οι έλεγχοι πριν την προβολή)';
  @override
  String get applyWhat => 'Προτάσεις ήχου και υπότιτλων';
  @override
  String namesFromFilm(String film) => 'Ονόματα από: $film';
  @override
  String get namesFromFilmTip => 'Τα ονόματα εκπομπών της επιλεγμένης ταινίας («Ήχος και γλώσσες») στις εκπομπές του προφίλ στα κανάλια '
      'USB τους (και οι εκδοχές της μόνο για κινητά στις ροές μόνο για κινητά)· αποθηκεύστε για να μείνουν';
  @override
  String get namesFromFilmNone => 'Η επιλεγμένη ταινία δεν έχει ακόμη ονόματα εκπομπών: ανοίξτε πρώτα το «Ήχος και γλώσσες»';
  @override
  String namesFilled(int n) => '$n όνομα(τα) εκπομπών συμπληρώθηκαν από την ταινία: ελέγξτε τα και αποθηκεύστε';

  @override
  String get listen => 'Ακρόαση';
  @override
  String listenTip(String version) => 'Ακρόαση: $version σε αυτόν τον φορητό (η προβολή πηγής στο πάνελ Προεπισκόπηση)· ποτέ '
      'στο Inclusia ή στον προβολέα';
  @override
  String get listenStop => 'Τέλος ακρόασης';
  @override
  String get listenNotHere => 'Δεν είναι από την ίδια την ταινία (χωριστό αρχείο ήχου): ανοίξτε εκείνο το αρχείο για ακρόαση';
  @override
  String get listenNoSound => 'Αυτός ο φορητός δεν έχει έξοδο ήχου εκτός από την κάρτα του Inclusia: η ακρόαση δεν είναι δυνατή';

  @override
  String get colSound => 'Ήχος';
  @override
  String get colSoundTip => 'Αυτόματο, Μονοφωνικό ή Στερεοφωνικό για κάθε εκδοχή, πριν ξεκινήσει η ταινία (ποτέ στη διάρκειά της). '
      'Αυτόματο: στερεοφωνικό όταν το κομμάτι της εκδοχής είναι στερεοφωνικό και υπάρχει χώρος· κάθε γραμμή λέει τι έγινε και γιατί.';
  @override
  String soundChoice(SoundSwitch v) => switch (v) {
        SoundSwitch.auto => 'Αυτόματο',
        SoundSwitch.mono => 'Μονοφωνικό',
        SoundSwitch.stereo => 'Στερεοφωνικό',
      };
  @override
  String soundShort(SoundSwitch v) => switch (v) {
        SoundSwitch.auto => 'Αυτόμ.',
        SoundSwitch.mono => 'Μονοφ.',
        SoundSwitch.stereo => 'Στερεοφ.',
      };
}
