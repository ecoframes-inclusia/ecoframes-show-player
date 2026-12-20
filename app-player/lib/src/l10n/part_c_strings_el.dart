// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Greek for [PartCText] (0.50.0, P16, part C): every member overridden.
library;

import 'package:player_core/player_core.dart' show FilmFoundBy;

import '../features/programme/programme_tools.dart' show ShowFileTool;
import 'part_c_strings.dart';

class PartCTextEl extends PartCText {
  const PartCTextEl();

  // ---- item 31's leftovers

  @override
  String get clearSearch => 'Καθαρισμός αναζήτησης';

  // ---- item 23e: undo and redo

  @override
  String get editMenu => 'Επεξεργασία';
  @override
  String get editMenuTip => 'Αναίρεση και επανάληψη των αλλαγών στην προβολή (Ctrl+Z, Ctrl+Y)';
  @override
  String get nothingToUndo => 'Τίποτα για αναίρεση';
  @override
  String get nothingToRedo => 'Τίποτα για επανάληψη';
  @override
  String undoStep(String step) => 'Αναίρεση: $step';
  @override
  String redoStep(String step) => 'Επανάληψη: $step';
  @override
  String get undoLeavesOut => 'Εκτός ιστορικού αναίρεσης: οι ρυθμίσεις αυτού του φορητού και οι ενέργειες του Inclusia.';
  @override
  String stepMoved(String title) => 'Μετακίνηση: $title';
  @override
  String stepAdded(int n, String? first) => n == 1 ? 'Προσθήκη: ${first ?? 'μία ταινία'}' : 'Προσθήκη $n ταινιών';
  @override
  String get stepSettings => 'Οι ρυθμίσεις της προβολής';
  @override
  String removedNote(String title) => 'Αφαιρέθηκε: $title';
  @override
  String get undoAction => 'Αναίρεση (Ctrl+Z)';
  // ---- item 23f: the keys sheet and the text size

  @override
  String get textSizeHeading => 'Μέγεθος κειμένου';
  @override
  String textSizeHint(String keys, String reset) =>
      'Το μέγεθος όλου του Show Player σε αυτόν τον φορητό (λέξεις, κουμπιά και κενά μαζί). Επίσης $keys, και $reset '
      'για 100 %. Ποτέ πάνω από όσο χωράει η οθόνη (οθόνη 1920 x 1080 με τα Windows στο 100 %: έως 140 %).';
  @override
  String percent(int p) => '$p %';
  @override
  String textSizeNow(int p) => 'Μέγεθος κειμένου $p %';
  @override
  String textSizeHeld(int p) => 'Μέγεθος κειμένου $p %: το μεγαλύτερο που χωράει αυτή η οθόνη';
  @override
  String get textSizeKeys => 'Κείμενο μεγαλύτερο / μικρότερο (όλη η εφαρμογή)';
  @override
  String get textSizeReset => 'Μέγεθος κειμένου ξανά 100 %';
  @override
  String keyGroup(KeyGroup g) => switch (g) {
        KeyGroup.show => 'Η προβολή',
        KeyGroup.playlist => 'Λίστα και αρχείο προβολής',
        KeyGroup.subtitles => 'Υπότιτλοι',
        KeyGroup.inclusia => 'Inclusia',
        KeyGroup.undo => 'Αναίρεση',
        KeyGroup.workspaces => 'Χώροι εργασίας και παράθυρα',
        KeyGroup.panels => 'Πάνελ',
        KeyGroup.help => 'Βοήθεια',
      };
  @override
  String get keysPrint => 'Αποθήκευση για εκτύπωση...';
  @override
  String get keysPrintTip => 'Όλα τα πλήκτρα σε μία σελίδα (και PDF) για εκτύπωση, δίπλα στον φορητό';
  @override
  String get keysFileName => 'Πλήκτρα του Show Player';
  // ---- item 23d: the menus in plain words

  @override
  String get menuPlayNext => 'Παίξε μετά την τρέχουσα';
  @override
  String get menuCue => 'Ετοίμασέ την (σε παύση)';
  @override
  String get menuOpenViewer => 'Δες την στην Προεπισκόπηση';
  @override
  String get menuEdit => 'Επεξεργασία...';
  @override
  String get menuCheckAgain => 'Έλεγξέ την ξανά';
  @override
  String get menuRemove => 'Αφαίρεση από την προβολή';
  @override
  String get menuNewShow => 'Νέα προβολή';
  @override
  String get menuOpen => 'Άνοιγμα...';
  @override
  String get menuRecent => 'Πρόσφατες';
  @override
  String get menuRecentNone => 'Δεν ανοίχτηκε ακόμη άλλη προβολή σε αυτόν τον φορητό';
  @override
  String get menuSaved => 'Αποθήκευση: κάθε αλλαγή αποθηκεύεται αμέσως';
  @override
  String get menuSaveCopy => 'Αποθήκευση αντιγράφου...';
  @override
  String get menuShowSettings => 'Οι ρυθμίσεις της προβολής...';
  @override
  String? menuTool(ShowFileTool t) => switch (t) {
        ShowFileTool.importProgramme => 'Εισαγωγή προγράμματος... (CSV, Excel, ημερολόγιο)',
        ShowFileTool.exportRunSheet => 'Εκτύπωση του φύλλου προβολής... (PDF, CSV)',
        ShowFileTool.exportUsherSheet => 'Εκτύπωση του φύλλου ταξιθετών... (PDF)',
        _ => null,
      };
  // ---- item 23a: Settings

  @override
  String get technicianHeading => 'Τεχνικός';
  @override
  String get settingsSearchHint => 'Βρείτε μια ρύθμιση (γλώσσα, διάλειμμα, οθόνη...)';
  @override
  String get onlyChanged => 'Μόνο όσα άλλαξα';
  @override
  String get onlyChangedTip => 'Μόνο οι ομάδες με ρύθμιση που δεν είναι όπως έρχεται, ή άλλαξε σε αυτό το παράθυρο';
  @override
  String get settingsNone => 'Καμία ρύθμιση δεν ταιριάζει.';
  @override
  String foundIn(String section, String group) => '$section ($group)';
  @override
  String foundAtTechnician(String section, String group) => '$section ($group, επίπεδο Τεχνικός)';
  @override
  String get switchToTechnician => 'Αλλαγή σε Τεχνικό';
  @override
  String get switchToTechnicianTip =>
      'Το επίπεδο Τεχνικός δείχνει όλες τις ομάδες (Εσείς και αυτός ο φορητός > Επίπεδο χρήστη)· η Αποθήκευση το κρατά.';
  @override
  String get fixTheMarked => 'διορθώστε τα σημειωμένα πεδία';
  @override
  String get prepHint => 'Η αναστολή των Windows, η οθόνη, το καπάκι και η συχνότητα της οθόνης για την προβολή: η λίστα, μετά '
      'Διόρθωση επιλεγμένων (τίποτα δεν αλλάζει πριν· η Επαναφορά τα επιστρέφει).';
  // ---- item 23c: adding films

  @override
  String addingFilms(int n) => n == 1 ? 'Προστέθηκε 1 ταινία' : 'Προστέθηκαν $n ταινίες';
  @override
  String get checkWaiting => 'περιμένει τον έλεγχο';
  @override
  String get checkWaitsFilm => 'περιμένει: παίζει μια ταινία (ελέγχεται όταν η ταινία σταματήσει ή τελειώσει)';
  @override
  String get checkWaitsArmed => 'περιμένει: μια προγραμματισμένη έναρξη είναι σε ετοιμότητα (ελέγχεται μετά την έναρξη)';
  @override
  String get checkWaitsPlaying => 'περιμένει: κάτι παίζει στην αίθουσα (διάλειμμα, δοκιμή, ανακοίνωση)';
  @override
  String get checkWaitsLoaded => 'περιμένει: αυτή η ταινία είναι στον προβολέα (ελέγχεται μετά)';
  @override
  String needsMe(int n) => 'Χρειάζονται εμένα ($n)';
  @override
  String passesFold(int n, {required bool shown}) => '${n == 1 ? '1 πέρασε' : '$n πέρασαν'}: ${shown ? 'απόκρυψη' : 'εμφάνιση'}';
  @override
  String get passesFoldTip => 'Οι έλεγχοι που πέρασαν, ανά ενότητα';
  @override
  String roleWords(String role) => switch (role) {
        'original' => 'πρωτότυπο',
        'ad' => 'με ακουστική περιγραφή',
        'hoh' => 'καθαρός διάλογος',
        'kids' => 'για παιδιά',
        'easy' => 'εύληπτη εκδοχή',
        'easy_ad' => 'εύληπτη, με ακουστική περιγραφή',
        'commentary' => 'σχόλια',
        'spoken' => 'εκφωνημένοι υπότιτλοι',
        _ => '',
      };
  @override
  String versionRow(String language, String role) {
    final w = roleWords(role);
    return w.isEmpty ? language : '$language, $w';
  }
  @override
  String sheetFormats({required bool usher}) => usher ? 'Φύλλο ταξιθετών: HTML και PDF' : 'Πρόγραμμα ροής: HTML, PDF και CSV';
  @override
  String readingFilms(String dir) => 'Αναζήτηση των ταινιών στο $dir…';
  @override
  String filmsFolderLine(String dir, int n) => 'Φάκελος ταινιών: $dir (${n == 1 ? '1 ταινία' : '$n ταινίες'})';
  @override
  String get chooseFilmsFolder => 'Φάκελος ταινιών…';
  @override
  String foundBy(FilmFoundBy by) => switch (by) {
        FilmFoundBy.openShow => 'όπως στο ανοιχτό αρχείο προβολής',
        FilmFoundBy.titleTag => 'από την ετικέτα τίτλου',
        FilmFoundBy.filmId => 'από το film id',
        FilmFoundBy.fileName => 'από το όνομα αρχείου',
      };
  @override
  String filmFound(String title, String file, FilmFoundBy by) => '$title: $file (${foundBy(by)})';
  @override
  String get speakerVersionTip => 'Το ηχείο της αίθουσας παίζει αυτή την εκδοχή: πηγαίνει στην πρώτη θέση (το ζεύγος της '
      'αίθουσας) και η εκδοχή που ήταν εκεί παίρνει τη θέση της, τίποτα δεν χάνεται. Κατά την ταινία αλλάζει στην επόμενη ταινία.';
  @override
  String get speakerNoVersionTip => 'Καμία δική της εκδοχή εδώ (αντίγραφο του Πρωτότυπου, ή κλειστή): το ηχείο παίζει μια '
      'εκδοχή· ανοίξτε το σε μια γραμμή που έχει.';
  @override
  String get introMore => 'Περισσότερα…';
  @override
  String get introMoreTip => 'Τι κάνει το Inclusia, τα οφέλη του και Μάθετε περισσότερα';
  @override
  String checkReading(int? pct) => pct == null ? 'έλεγχος των γλωσσών...' : 'έλεγχος των γλωσσών... $pct %';
  @override
  String checkFailed(String why) => why.isEmpty ? 'δεν διαβάστηκε' : 'δεν διαβάστηκε: $why';
  @override
  String get notReadYet => 'δεν διαβάστηκε ακόμη';
  @override
  String languagesFound(int n) => n == 1 ? 'βρέθηκε 1 γλώσσα' : 'βρέθηκαν $n γλώσσες';
  @override
  String get noSoundTrack => 'δεν βρέθηκε κομμάτι ήχου';
  @override
  String subtitlesOf(List<String> names) => 'υπότιτλοι: ${names.join(', ')}';
  @override
  String get noSubtitlesFound => 'χωρίς υπότιτλους';
  @override
  String unsureCount(int n) => n == 1 ? '1 γλώσσα αβέβαιη' : '$n γλώσσες αβέβαιες';
  @override
  String mayBe(int track, List<String> langs) =>
      'Το κομμάτι $track μπορεί να είναι ${langs.length < 2 ? langs.join() : '${langs.sublist(0, langs.length - 1).join(', ')} ή ${langs.last}'}: ελέγξτε το';
  @override
  String notKnown(int track) => 'Κομμάτι $track: η γλώσσα του δεν είναι γνωστή: ελέγξτε το';
  @override
  String probably(int track, String lang) => 'Το κομμάτι $track είναι μάλλον $lang: ελέγξτε το';
  @override
  String get checkIt => 'Έλεγχος';
  // ---- item 23b: the first start

  @override
  String get firstStartTitle => 'Πρώτη εκκίνηση';
  @override
  String get menuFirstStart => 'Πρώτη εκκίνηση (5 βήματα)...';
  @override
  String get firstStartIntro => 'Περίπου 3 λεπτά. Παραλείψτε όποιο βήμα θέλετε· ξανά από Βοήθεια > Πρώτη εκκίνηση.';
  @override
  String get firstStartNever => 'Δεν αλλάζει ποτέ το προφίλ του Inclusia, και οι δοκιμές εικόνας και ήχου δεν γίνονται ποτέ στη διάρκεια ταινίας.';
  @override
  String stepName(FirstStep s) => switch (s) {
        FirstStep.languageLevel => 'Γλώσσα και επίπεδο',
        FirstStep.inclusia => 'Εύρεση του Inclusia στο δίκτυο',
        FirstStep.screen => 'Ποια οθόνη είναι ο προβολέας;',
        FirstStep.sound => 'Δοκιμή ήχου μέσω του Inclusia',
        FirstStep.guests => 'Γλώσσες θεατών',
      };
  @override
  String stepHint(FirstStep s) => switch (s) {
        FirstStep.languageLevel => 'Οι λέξεις αυτής της οθόνης και το επίπεδο: Χειριστής (απλές λέξεις) ή Τεχνικός (και οι κωδικοί). '
            'Μένουν σε αυτόν τον φορητό· αλλάζουν αργότερα στις Ρυθμίσεις > Εσείς και αυτός ο φορητός.',
        FirstStep.inclusia => 'Το Show Player βρίσκει μόνο του το Inclusia (την τελευταία διεύθυνση, τις ανακοινώσεις του, αυτό το δίκτυο). '
            'Χωρίς Inclusia σήμερα; Πρόβα χωρίς αυτό: η ταινία παίζει στον ήχο αυτού του φορητού.',
        FirstStep.screen => 'Δείξτε την εικόνα δοκιμής και διαλέξτε την οθόνη όπου εμφανίζεται. Το αρχείο προβολής κρατά την οθόνη με το όνομά της.',
        FirstStep.sound => 'Κάθε γλώσσα λέει ποια είναι μέσω του Inclusia (χωρίς Inclusia: ένας τόνος σε αυτόν τον φορητό).',
        FirstStep.guests => 'Ποιες γλώσσες πηγαίνουν στα ακουστικά, με σειρά, και τι παίζει το ηχείο: κάθε νέα ταινία το ακολουθεί.',
      };
  @override
  String get stepDone => 'έγινε';
  @override
  String get stepNow => 'τώρα';
  @override
  String get stepSkipped => 'παραλείφθηκε';
  @override
  String get back => 'Πίσω';
  @override
  String get next => 'Επόμενο';
  @override
  String get finish => 'Τέλος';
  @override
  String get skipStep => 'Παράλειψη βήματος';
  @override
  String get skipFirstStart => 'Παράλειψη της πρώτης εκκίνησης';
  @override
  String get finishWithTour => 'Τέλος και ξενάγηση 2 λεπτών';
  @override
  String get inclusiaHint => 'Βρέθηκε: η γραμμή του λέει ποιο και πώς. Πολλά Inclusia: το Show Player ρωτά ποιο.';
  @override
  String get rehearseWithout => 'Πρόβα χωρίς Inclusia';
  @override
  String get screenNeedsShow => 'Ανοίξτε ή φτιάξτε πρώτα μια προβολή (Αρχείο προβολής): η οθόνη του προβολέα μένει στο αρχείο προβολής. '
      'Μπορείτε να τη διαλέξετε αργότερα στις Ρυθμίσεις > Εικόνα και προβολέας.';
  @override
  String get showTestPicture => 'Εικόνα δοκιμής';
  @override
  String get takeDown => 'Απόσυρση';
  @override
  String get notDuringFilm => 'Όχι όσο υπάρχει φορτωμένη ταινία.';
  @override
  String get seenQuestion => 'Δείχνει ο προβολέας την εικόνα δοκιμής;';
  @override
  String get seenNo => 'Διαλέξτε άλλη οθόνη παραπάνω και δείξτε την ξανά· είναι ο προβολέας αναμμένος, στη σωστή είσοδο;';
  @override
  String get soundIdentHint => 'Κάθε γλώσσα λέει το όνομά της στο δικό της κανάλι: ακούστε με ακουστικά ή κινητό, ή στο Inclusia.';
  @override
  String get soundToneHint => 'Χωρίς Inclusia: ένας τόνος 1 kHz στον ήχο αυτού του φορητού.';
  @override
  String get playIdent => 'Τα ονόματα των γλωσσών';
  @override
  String get playTone => 'Τόνος δοκιμής';
  @override
  String get stopSound => 'Σταμάτημα ήχου';
  @override
  String get heardQuestion => 'Το ακούσατε;';
  @override
  String get heardNo => 'Δείτε τη γραμμή του Inclusia (είναι στον αέρα;) και τις Ρυθμίσεις > Ήχος· το ηχείο μπορεί να είναι σβηστό.';
  @override
  String get yes => 'Ναι';
  @override
  String get no => 'Όχι';
  @override
  String get stepScreen => 'Η οθόνη του προβολέα';
  // ---- item 21: the Inspector's Sound and languages

  @override
  String get soundNotRead => 'Δεν διαβάστηκε ακόμη: το «Ήχος και γλώσσες» διαβάζει την ταινία και σχεδιάζει πού πηγαίνει κάθε γλώσσα.';
  @override
  String get soundProposed => 'Πρόταση, δεν επιβεβαιώθηκε ακόμη: ελέγξτε τις γραμμές στο «Ήχος και γλώσσες».';
  @override
  String get soundChanged => 'Η ταινία άλλαξε από τότε που διαβάστηκε: διαβάστε την ξανά στο «Ήχος και γλώσσες».';
  @override
  String get soundRowsTip => 'Όπως είναι αποθηκευμένα στο αρχείο προβολής. Οι διακόπτες είναι στο «Ήχος και γλώσσες».';
  @override
  String get speakerMark => 'ηχείο';
  @override
  String get onMark => 'ναι';
  @override
  String get offMark => 'όχι';
  @override
  String get masterCommandHere => 'Η εντολή για το master αυτής της ταινίας είναι στο «Ήχος και γλώσσες» (Τεχνικός).';
  @override
  String preShowDetails(String id, int entries, int cues, bool startGo) =>
      'Πρότυπο $id: $entries ${entries == 1 ? 'στοιχείο' : 'στοιχεία'}, $cues ${cues == 1 ? 'cue' : 'cues'}, '
      '${startGo ? 'αρχίζει με GO' : 'αρχίζει μόνο του'}';
}
