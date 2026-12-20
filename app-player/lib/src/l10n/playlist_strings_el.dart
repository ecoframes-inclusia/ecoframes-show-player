// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Greek for [PlaylistText] (0.28.0, P11t): every member overridden.
library;

import 'playlist_strings.dart';

class PlaylistTextEl extends PlaylistText {
  const PlaylistTextEl();

  @override
  String menuLabel(String title) => 'Ενέργειες για: $title';
  @override
  String get menuHint => 'Δεξί κλικ σε μια ταινία (ή Shift+F10) για τις ενέργειές της: Παίξε τώρα, Φόρτωση, Επιθεωρητής, Αφαίρεση κ.ά.';
  @override
  String get playNow => 'Παίξε τώρα';
  @override
  String get playNext => 'Παίξε αμέσως μετά';
  @override
  String get cue => 'Φόρτωση';
  @override
  String get openViewer => 'Άνοιγμα στην οθόνη πηγής';
  @override
  String get edit => 'Επιθεωρητής...';
  @override
  String get soundSubs => 'Ήχος και γλώσσες...';
  @override
  String get spoken => 'Εκφωνημένη εκδοχή...';
  @override
  String spokenWhich(String title) => 'Εκφωνημένη εκδοχή της ταινίας $title: ποιοι υπότιτλοι;';
  @override
  String spokenNone(String title) => 'Η ταινία $title δεν έχει υπότιτλους με γλώσσα για εκφώνηση (οι αναγκαστικοί και οι υπότιτλοι-εικόνες '
      'δεν εκφωνούνται): το «Ήχος και γλώσσες...» τους δείχνει';
  @override
  String get checkFilm => 'Έλεγχος ταινίας...';
  @override
  String nextByItself(String? at) => at == null ? 'επόμενη: παίζει μόνη της μετά από αυτή την ταινία' : 'επόμενη: παίζει μόνη της στις $at';
  @override
  String get waitsForPlay => 'περιμένει το Play';
  @override
  String get showInFolder => 'Εμφάνιση στον φάκελο';
  @override
  String get remove => 'Αφαίρεση';
  @override
  String get startNow => 'Έναρξη τώρα';

  @override
  String playNowAgain(String title) =>
      'Πατήστε ξανά Shift+Enter μέσα σε 2 s για να παίξει τώρα: $title (η ταινία που παίζει σβήνει σταδιακά και σταματά)';
  @override
  String get playNowAskTitle => 'Να παίξει τώρα αυτή η ταινία;';
  @override
  String playNowAskBody(String title, String playing) =>
      'Η ταινία $playing σβήνει σταδιακά και σταματά· η $title ξεκινά αμέσως με σύντομο άνοιγμα. '
      'Τα ονόματα των μεταδόσεων μένουν ως έχουν μέχρι την επόμενη παύση ανάμεσα σε ταινίες.';
  @override
  String get playNowYes => 'Παίξε τώρα';
  @override
  String get playNowNo => 'Όχι';
  @override
  String playNowDone(String title) => 'Παίξε τώρα: $title';
  @override
  String playNowCut(String title, String was) =>
      'Παίξε τώρα: $title (διέκοψε την ταινία $was). Τα ονόματα των μεταδόσεων μένουν ως έχουν μέχρι την επόμενη παύση ανάμεσα σε ταινίες.';
  @override
  String get playNowNothing => 'Δεν έχει επιλεγεί τίποτα για να παίξει';

  @override
  String playNextDone(String title, String after) => 'Η ταινία $title παίζει αμέσως μετά την $after';
  @override
  String playNextFirst(String title) => 'Η ταινία $title είναι τώρα πρώτη στη λίστα';
  @override
  String playNextAlready(String title) => 'Η ταινία $title είναι ήδη η επόμενη';
  @override
  String get playNextLocked => 'Η ταινία που παίζει μένει στη θέση της: το «Παίξε αμέσως μετά» μετακινεί το επιλεγμένο στοιχείο, όχι αυτήν';
  @override
  String fileMissing(String path) => 'Το αρχείο της ταινίας δεν υπάρχει: $path';
  @override
  String get checkReading => 'Ανάγνωση της ταινίας για τον έλεγχο...';
  @override
  String checkUnread(String why) => 'Έλεγχος ταινίας: η ταινία δεν διαβάστηκε ($why)';
  @override
  String checkingPct(int? pct) => pct == null ? 'Ανάγνωση της ταινίας…' : 'Ανάγνωση της ταινίας: $pct %';
  @override
  String get checkingWaits => 'Περιμένει τον έλεγχο';
  @override
  String checkBadge(FilmCheckBadgeWords b, int errors, int warnings) => switch (b) {
        FilmCheckBadgeWords.ok => 'Η ταινία ελέγχθηκε: τίποτα για διόρθωση',
        FilmCheckBadgeWords.warnings => 'Η ταινία ελέγχθηκε: $warnings ${warnings == 1 ? 'προειδοποίηση' : 'προειδοποιήσεις'}',
        FilmCheckBadgeWords.problems => 'Η ταινία ελέγχθηκε: $errors ${errors == 1 ? 'πρόβλημα' : 'προβλήματα'}',
      };
  @override
  String get checkFailed => 'Η ταινία δεν διαβάστηκε για τον έλεγχό της';
  @override
  String get cancel => 'Άκυρο';
  @override
  String slowDrive(double? mbPerS) => mbPerS == null
      ? 'Η ταινία είναι σε αφαιρούμενο δίσκο: αντιγράψτε τη στον δίσκο του υπολογιστή πριν από την προβολή.'
      : 'Η ταινία είναι σε αργό δίσκο (διαβάστηκε με περίπου ${mbPerS.round()} MB/s): αντιγράψτε τη στον δίσκο του υπολογιστή πριν από την προβολή.';
  @override
  String removed(String title) => 'Αφαιρέθηκε: $title. Το Ctrl+Z την επαναφέρει.';

  @override
  String get windowTitle => 'Επιθεωρητής';
  @override
  String get groupsLabel => 'Ομάδες του Επιθεωρητή. Πάνω και Κάτω επιλέγουν ομάδα, το Tab μπαίνει μέσα της.';
  @override
  String groupRow(String name, int n, int of, {required bool changed, required bool problem}) =>
      '$name, ομάδα $n από $of${changed ? ', άλλαξε' : ''}${problem ? ', θέλει διόρθωση' : ''}';
  @override
  String get homeLegend => 'όλα εδώ φυλάσσονται στο αρχείο της παράστασης';

  @override
  String groupName(EditGroup g) => switch (g) {
        EditGroup.film => 'Ταινία',
        EditGroup.sound => 'Ήχος',
        EditGroup.subtitles => 'Υπότιτλοι',
        EditGroup.playback => 'Αναπαραγωγή',
        EditGroup.intermission => 'Διάλειμμα',
      };

  @override
  String groupHint(EditGroup g) => switch (g) {
        EditGroup.film => 'Ο τίτλος στην οθόνη, το αρχείο της ταινίας, τα σημεία αρχής και τέλους, ο ρυθμός καρέ.',
        EditGroup.sound => 'Ποιο από τα κομμάτια ήχου της ταινίας παίζει, και οι εκδοχές της στις μεταδόσεις.',
        EditGroup.subtitles => 'Αρχεία υποτίτλων, τα κομμάτια της ίδιας της ταινίας, τι φαίνεται κάτω και πάνω, οι μετατοπίσεις.',
        EditGroup.playback => 'Τι γίνεται στο τέλος, και μια χρονομετρημένη έναρξη.',
        EditGroup.intermission => 'Το σταδιακό σβήσιμο και άνοιγμα για ένα διάλειμμα (κάθε ταινία μπορεί να τα έχει) και τα μέρη μιας ταινίας σε δύο μέρη.',
      };

  @override
  String get resetTip => 'Οι ρυθμίσεις αυτής της ομάδας όπως τις έχει μια νέα ταινία (γράφονται με την Αποθήκευση· το αρχείο της ταινίας και τα αρχεία υποτίτλων μένουν)';
  @override
  String get keysHint => 'Πάνω και Κάτω: ομάδες. Tab: μέσα στην ομάδα. Ctrl+S αποθήκευση, Esc ακύρωση. Το B είναι BLACKOUT έξω από τα πεδία κειμένου.';

  @override
  String get sectionFilm => 'Η ταινία';
  @override
  String get sectionMarks => 'Σημεία αρχής και τέλους';
  @override
  String get sectionTrack => 'Κομμάτι ήχου';
  @override
  String get sectionVersions => 'Εκδοχές και μεταδόσεις';
  @override
  String get versionsHint => 'Το «Ήχος και γλώσσες» διαβάζει την ταινία και σχεδιάζει τις εκδοχές της για τις μεταδόσεις (και τα κινητά).';
  @override
  String get sectionFiles => 'Αρχεία υποτίτλων';
  @override
  String get sectionOwnTracks => 'Τα κομμάτια υποτίτλων της ίδιας της ταινίας';
  @override
  String get sectionOnScreen => 'Στην οθόνη';
  @override
  String get sectionEnd => 'Στο τέλος';
  @override
  String get endActionField => 'Τι ακολουθεί';
  @override
  String get sectionTimed => 'Χρονομετρημένη έναρξη';
  @override
  String get sectionFades => 'Σβήσιμο και άνοιγμα';
  @override
  String get fadesHint => 'Το ήπιο σταμάτημα πριν από ένα διάλειμμα και το ήπιο ξεκίνημα μετά (δευτερόλεπτα· κενό = κανένα).';
  @override
  String get sectionParts => 'Μέρη';
  @override
  String get notAPart => 'Η ταινία είναι σε ένα μέρος. Το SPLIT HERE στην οθόνη πηγής (Ctrl+B) τη χωρίζει σε δύο μέρη με διάλειμμα ανάμεσα.';
  @override
  String get addIntermissionAfter => 'Προσθήκη διαλείμματος μετά από αυτή την ταινία';
  @override
  String get joinNext => 'Ένωση με το επόμενο μέρος';
  @override
  String get actsAtOnce => 'Γίνεται αμέσως (το Ctrl+Z το αναιρεί)· αποθηκεύστε ή ακυρώστε πρώτα τις αλλαγές σας';
}
