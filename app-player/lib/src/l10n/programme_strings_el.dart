// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The words of 0.33.0 (P11y) in Greek: every member of [ProgrammeText] overridden, and the exports'
/// words ([SheetTextEl]). Glossary: pre-show = πριν την ταινία, template = πρότυπο, run sheet = πρόγραμμα
/// ροής, usher sheet = φύλλο ταξιθετών, elastic entry = ελαστικό στοιχείο.
library;

import 'package:player_core/player_core.dart';

import '../features/programme/programme_tools.dart' show ShowFileTool;
import 'programme_strings.dart';

class SheetTextEl extends SheetText {
  const SheetTextEl();

  @override
  String get lang => 'el';
  @override
  String get runSheet => 'Πρόγραμμα ροής';
  @override
  String get usherSheet => 'Φύλλο ταξιθετών';
  @override
  List<String> get columns => const ['Ώρα', 'Στοιχείο', 'Είδος', 'Διάρκεια', 'Τέλος', 'Μετά', 'Σημειώσεις'];
  @override
  String kind(ShowItem it, {required bool fromTemplate}) =>
      it.isIntermission ? (fromTemplate ? 'πριν την ταινία' : 'διάλειμμα') : (fromTemplate ? 'ταινία πριν την ταινία' : 'ταινία');
  @override
  String then(ShowItem it) => it.isIntermission
      ? ((it.intermission?.end ?? IntermissionEnd.go) == IntermissionEnd.auto ? 'συνεχίζει μόνο του' : 'GO')
      : switch (it.endAction) {
          EndAction.next => 'παίζει το επόμενο',
          EndAction.cueNext => 'έτοιμο το επόμενο',
          EndAction.hold => 'μένει στο τελευταίο καρέ',
          EndAction.black => 'μαύρο',
          EndAction.holding => 'εικόνα αναμονής',
        };
  @override
  String qa(String guest) => 'Συζήτηση: $guest';
  @override
  String promised(String list) => 'υπόσχεται: $list';
  @override
  String preShow(String template) => 'πριν την ταινία: $template';
  @override
  String prompt(String text) => 'οδηγία: $text';
  @override
  String announce(String id) => 'ανακοίνωση: $id';
  @override
  String hall(String h) => 'αίθουσα $h';
  @override
  String get timedStart => 'προγραμματισμένη έναρξη';
  @override
  String madeBy(String when) => 'Από το EcoFrames Show Player, $when.';
  @override
  String get screening => 'Προβολή';
  @override
  String get starts => 'Αρχίζει';
  @override
  String get doors => 'Πριν την ταινία από';
  @override
  String get ends => 'Τελειώνει περίπου';
  @override
  String get intermission => 'Διάλειμμα';
  @override
  String intermissionLine(String at, int min) => '$at, $min λεπτά';
  @override
  String get languages => 'Ακούστε στην εφαρμογή';
  @override
  String get noVersions => 'οι εκδοχές της ταινίας δεν έχουν διαβαστεί ακόμη';
  @override
  String get timeNotSet => 'δεν έχει οριστεί ώρα';
  @override
  String channel(String name, String language, {required bool phonesOnly}) => '$name: $language${phonesOnly ? ' (μόνο κινητά)' : ''}';
  @override
  String languageName(String code) => const {
        'ell': 'Ελληνικά', 'eng': 'Αγγλικά', 'fra': 'Γαλλικά', 'deu': 'Γερμανικά', 'ita': 'Ιταλικά', 'spa': 'Ισπανικά', //
        'por': 'Πορτογαλικά', 'rus': 'Ρωσικά', 'tur': 'Τουρκικά', 'ara': 'Αραβικά', 'ukr': 'Ουκρανικά', 'zho': 'Κινεζικά',
        'jpn': 'Ιαπωνικά', 'nld': 'Ολλανδικά', 'sqi': 'Αλβανικά', 'bul': 'Βουλγαρικά', 'ron': 'Ρουμανικά', 'fas': 'Περσικά',
      }[code] ??
      code;
  @override
  String role(String r) => const {'ad': 'ακουστική περιγραφή', 'hoh': 'για βαρήκοους', 'kids': 'για παιδιά', 'easy': 'απλή γλώσσα'}[r] ?? r;
  @override
  String eventDescription({String? preShowAt, String? qa, String? versions}) => [
        if (preShowAt != null) 'Πριν την ταινία από $preShowAt',
        if (qa != null) 'Συζήτηση: $qa',
        if (versions != null) 'Εκδοχές: $versions',
      ].join('\n');
}

class ProgrammeTextEl extends ProgrammeText {
  const ProgrammeTextEl();

  @override
  SheetText get sheet => const SheetTextEl();

  @override
  String toolName(ShowFileTool t) => switch (t) {
        ShowFileTool.importProgramme => 'Εισαγωγή προγράμματος (CSV, Excel, ημερολόγιο)…',
        ShowFileTool.importPlaylist => 'Προσθήκη λίστας αναπαραγωγής (M3U, XSPF, PLS, ASX)…',
        ShowFileTool.exportRunSheet => 'Εξαγωγή του προγράμματος ροής (PDF, CSV)…',
        ShowFileTool.exportUsherSheet => 'Εξαγωγή του φύλλου ταξιθετών (PDF)…',
        ShowFileTool.exportStaffCalendar => 'Εξαγωγή του ημερολογίου προσωπικού (ICS)…',
        ShowFileTool.exportPlaylist => 'Εξαγωγή ως λίστα αναπαραγωγής (M3U8, XSPF)…',
      };
  @override
  String get notHere => 'Δεν είναι διαθέσιμο εδώ.';
  @override
  String notWritten(String why) => 'Δεν γράφτηκε: $why';
  @override
  String notRead(String path, String why) => 'Δεν διαβάστηκε το $path: $why';
  @override
  String get programmeFiles => 'Προγράμματα (CSV, Excel, ημερολόγιο)';
  @override
  String get playlistFiles => 'Λίστες αναπαραγωγής';
  @override
  String get chooseFolder => 'Επιλογή φακέλου';
  @override
  String get noEdge => 'χωρίς PDF: δεν βρέθηκε ο Microsoft Edge (ανοίξτε τη σελίδα και εκτυπώστε τη)';

  @override
  String importTitle(String file) => 'Εισαγωγή του προγράμματος $file';
  @override
  String importLead(int rows, int shows, String encoding) =>
      'Διαβάστηκαν $rows ${rows == 1 ? 'γραμμή' : 'γραμμές'}${encoding.isEmpty ? '' : ' ($encoding)'}: $shows ${shows == 1 ? 'αρχείο' : 'αρχεία'} '
      'προβολής, ένα ανά χώρο και ημέρα προβολής (μια προβολή μετά τα μεσάνυχτα ανήκει στο προηγούμενο βράδυ). Επιλέξτε ποια θα γραφτούν.';
  @override
  String ignoredColumns(List<String> c) => 'Στήλες που δεν χρησιμοποιούνται: ${c.join(', ')}';
  @override
  String showLine(String file, String venue, int screenings, int films) =>
      '$file: $venue, $screenings ${screenings == 1 ? 'προβολή' : 'προβολές'}, $films ${films == 1 ? 'ταινία' : 'ταινίες'}';
  @override
  String venueKnown(String id) => 'ο χώρος «$id» από τους χώρους αυτού του φορητού';
  @override
  String venueUnknown(String id) => 'ο χώρος «$id» δεν υπάρχει ακόμη σε αυτόν τον φορητό (Ρυθμίσεις > Αίθουσες): η προβολή τον ορίζει έτσι κι αλλιώς';
  @override
  String preShowNamed(String t) => 'πριν την ταινία: $t';
  @override
  String get problemsHeading => 'Γραμμές που δεν εισήχθησαν';
  @override
  String folderLine(String f) => 'Γράφονται στο $f (ένα υπάρχον αρχείο φυλάσσεται ως .bak)';
  @override
  String writeFiles(int n) => 'Εγγραφή $n ${n == 1 ? 'αρχείου' : 'αρχείων'} προβολής';
  @override
  String programmeWritten(int n, String folder) => 'Γράφτηκαν $n ${n == 1 ? 'αρχείο' : 'αρχεία'} προβολής στο $folder.';
  @override
  String get openWrittenTitle => 'Άνοιγμα του πρώτου αρχείου προβολής;';
  @override
  String openWrittenBody(String name) => '$name: να ανοίξει τώρα (η προβολή που είναι ανοιχτή κλείνει);';
  @override
  String get openIt => 'Άνοιγμα';
  @override
  String get notNow => 'Όχι τώρα';

  @override
  String get playlistEmpty => 'Καμία ταινία σε αυτή τη λίστα';
  @override
  String addPlaylistTitle(String name) => 'Προσθήκη της λίστας $name;';
  @override
  String addPlaylistBody(int n) =>
      '${n == 1 ? 'Μία ταινία προστίθεται' : '$n ταινίες προστίθενται'} στο τέλος της λίστας αναπαραγωγής (το Ctrl+Z τις αφαιρεί):';
  @override
  String get addThem => 'Προσθήκη';
  @override
  String get playlistWord => 'λίστα αναπαραγωγής';
  @override
  String playlistAdded(int n, String name) => 'Προστέθηκαν $n ${n == 1 ? 'στοιχείο' : 'στοιχεία'} από το $name.';

  @override
  String exported(List<String> paths, String? pdfProblem) => 'Γράφτηκαν: ${paths.join(', ')}${pdfProblem == null ? '' : ' ($pdfProblem)'}';
  @override
  String get exportPlaylistTitle => 'Εξαγωγή της προβολής ως λίστα αναπαραγωγής';
  @override
  String get formatM3u => 'M3U8 (VLC, τα περισσότερα προγράμματα)';
  @override
  String get formatXspf => 'XSPF (VLC· το Show Player το ξαναδιαβάζει ολόκληρο)';
  @override
  String get m3uKeeps => 'Ένα M3U8 κρατά τις ταινίες, τους τίτλους τους και τα σημεία αρχής και τέλους (τα διαβάζει το VLC).';
  @override
  String get xspfKeeps => 'Ένα XSPF κρατά τα πάντα για το Show Player (δική μας επέκταση) και τις ταινίες, τους τίτλους, τα σημεία '
      'αρχής και τέλους για τα άλλα προγράμματα.';
  @override
  String get nothingLost => 'Αυτή η προβολή δεν έχει τίποτα που δεν χωρά σε λίστα αναπαραγωγής.';
  @override
  String get lostHeading => 'Τι δεν χωρά στη λίστα';
  @override
  String get lostElsewhere => 'Τι αγνοούν τα άλλα προγράμματα';
  @override
  String lostKind(String k) => switch (k) {
        'timed_starts' => 'προγραμματισμένες εκκινήσεις',
        'cues' => 'cues',
        'versions' => 'οι εκδοχές και τα κανάλια ήχου',
        'intermissions' => 'διαλείμματα',
        'end_actions' => 'τι γίνεται στο τέλος',
        'subtitles' => 'αρχεία υποτίτλων',
        'pre_shows' => 'ό,τι παίζει πριν την ταινία',
        'fades' => 'σβησίματα',
        _ => k,
      };
  @override
  String get exportIt => 'Εξαγωγή';

  @override
  String get noTemplates => 'Τα πρότυπα «πριν την ταινία» δεν είναι διαθέσιμα εδώ.';
  @override
  String get thisShowHeading => 'Τι παίζει πριν από τις ταινίες αυτής της προβολής';
  @override
  String get thisShowHint => 'Όπως είναι σχεδιασμένο τώρα: πότε αρχίζει το καθένα, πόσο παίζει το ελαστικό στοιχείο.';
  @override
  String planLine(String feature, String template, {String? startsAt, int? elasticS, int overS = 0, bool missing = false}) {
    if (missing) return '$feature: το «$template» δεν υπάρχει σε αυτόν τον φορητό (τα στοιχεία μένουν όπως τα έχει το αρχείο προβολής)';
    final parts = [
      if (startsAt != null) 'από $startsAt',
      if (elasticS != null) elasticS == 0 ? 'χωρίς χώρο για το ελαστικό στοιχείο' : 'ελαστικό ${_m(elasticS)}',
      if (overS > 0) 'μεγαλύτερο κατά ${_m(overS)}',
    ];
    return '$feature: $template${parts.isEmpty ? '' : ', ${parts.join(', ')}'}';
  }

  static String _m(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  @override
  String get libraryHeading => 'Τα πρότυπα αυτού του φορητού';
  @override
  String libraryHint(String dir) => 'Φυλάσσονται στο $dir (ένα αρχείο ανά πρότυπο), κοινά για κάθε προβολή. Μια ταινία διαλέγει '
      'το πρότυπό της στον Επιθεωρητή > Αναπαραγωγή. Οι αλλαγές εδώ γίνονται αμέσως· η ανοιχτή προβολή τις ακολουθεί.';
  @override
  String get newTemplate => 'Νέο πρότυπο';
  @override
  String get noTemplateYet => 'Κανένα πρότυπο ακόμη. Το «Νέο πρότυπο» φτιάχνει ένα.';
  @override
  String badTemplate(String file, String problems) => 'Δεν χρησιμοποιείται: $file ($problems)';
  @override
  String venueCopiesHeading(String venue) => 'Τα δικά του αντίγραφα του χώρου $venue';
  @override
  String get venueCopiesHint =>
      'Το δικό του αντίγραφο ενός προτύπου υπερισχύει σε αυτόν τον χώρο (μεγαλύτερη υποδοχή, η διαφάνεια του χορηγού του).';
  @override
  String get noVenueCopies => 'Κανένα: αυτός ο χώρος χρησιμοποιεί τα κοινά πρότυπα.';
  @override
  String summary(int lengthMin, int entries, int fixedS, bool elastic) =>
      '$lengthMin λεπτά, $entries ${entries == 1 ? 'στοιχείο' : 'στοιχεία'}, σταθερά ${_m(fixedS)}${elastic ? ', ένα ελαστικό' : ''}';
  @override
  String kindName(EntryKind k) => switch (k) {
        EntryKind.film => 'Ταινία',
        EntryKind.slide => 'Διαφάνεια',
        EntryKind.announcement => 'Ανακοίνωση',
        EntryKind.music => 'Μουσική',
        EntryKind.prompt => 'Οδηγία',
      };
  @override
  String get edit => 'Επεξεργασία';
  @override
  String get exampleBadge => 'ΠΑΡΑΔΕΙΓΜΑ';
  @override
  String get exampleHint => 'Ένα παράδειγμα του προγράμματος: οι εικόνες του είναι η διαφάνεια αναμονής του προγράμματος, οι '
      'ανακοινώσεις του από τη βιβλιοθήκη φωνής. Διαλέξτε τη μουσική του (Επεξεργασία, το στοιχείο μουσικής) ή κάντε '
      'Αντίγραφο και φτιάξτε το δικό σας· αν διαγραφεί, δεν ξαναγράφεται.';
  @override
  String get noMusicYet => 'Δεν έχει ακόμη αρχείο μουσικής: η εικόνα φαίνεται χωρίς ήχο';
  @override
  String get duplicate => 'Αντίγραφο';
  @override
  String get copyForVenue => 'Αντίγραφο για αυτόν τον χώρο';
  @override
  String get delete => 'Διαγραφή';
  @override
  String templateSaved(String name) => 'Το πρότυπο «$name» αποθηκεύτηκε.';
  @override
  String copyName(String name) => '$name (αντίγραφο)';
  @override
  String copiedForVenue(String name) => 'Το «$name» αντιγράφηκε για αυτόν τον χώρο.';
  @override
  String deleteTemplateTitle(String name) => 'Διαγραφή του προτύπου «$name»;';
  @override
  String deleteTemplateBody(String dir) =>
      'Το αρχείο του μεταφέρεται στο $dir\\deleted. Οι ταινίες που το ορίζουν κρατούν τα στοιχεία τους όπως είναι.';
  @override
  String templateDeleted(String name) => 'Το πρότυπο «$name» διαγράφηκε.';

  @override
  String get newTemplateTitle => 'Νέο πρότυπο «πριν την ταινία»';
  @override
  String get editTemplateTitle => 'Επεξεργασία του προτύπου «πριν την ταινία»';
  @override
  String venueCopy(String venue) => 'το αντίγραφο του χώρου $venue';
  @override
  String get saveTemplate => 'Αποθήκευση προτύπου';
  @override
  String templateIdTaken(String id) => 'id: το «$id» είναι άλλου προτύπου· διαλέξτε άλλο';
  @override
  String get templateHeading => 'Το πρότυπο';
  @override
  String get templateHint => 'Τελειώνει ακριβώς όταν αρχίζει η ταινία: η διάρκειά του μετρά προς τα πίσω από την ώρα έναρξής της.';
  @override
  String get templateName => 'Όνομα';
  @override
  String get templateId => 'Id (δεν αλλάζει ποτέ)';
  @override
  String get lengthMin => 'Διάρκεια (λεπτά)';
  @override
  String get lengthMinHint => 'Από το πρώτο στοιχείο ως την έναρξη της ταινίας, 1..180· μια ταινία μπορεί να δώσει τη δική της';
  @override
  String timing(int lengthS, int fixedS, bool elastic) => fixedS > lengthS
      ? 'Τα σταθερά στοιχεία παίρνουν ${_m(fixedS)}: ${_m(fixedS - lengthS)} περισσότερο από τη διάρκεια: η ταινία θα άρχιζε αργά.'
      : 'Σταθερά στοιχεία ${_m(fixedS)} από ${_m(lengthS)}${elastic ? '· το ελαστικό παίρνει τα υπόλοιπα ${_m(lengthS - fixedS)}' : '· χωρίς ελαστικό στοιχείο: ${_m(lengthS - fixedS)} κενό'}.';
  @override
  String get entriesHeading => 'Στοιχεία, με τη σειρά';
  @override
  String get entriesHint => 'Το καθένα με τη διάρκειά του σε δευτερόλεπτα· μία διαφάνεια ή μουσική μπορεί να είναι ελαστική (παίρνει ό,τι '
      'περισσεύει και τελειώνει στην ώρα της ακόμη κι αν ξεκίνησε αργά).';
  @override
  String get entryKind => 'Είδος';
  @override
  String get durationS => 'Διάρκεια (δ)';
  @override
  String get elastic => 'Ελαστικό';
  @override
  String get waitsForGo => 'Περιμένει GO';
  @override
  String get moveUp => 'Πάνω';
  @override
  String get moveDown => 'Κάτω';
  @override
  String get removeEntry => 'Αφαίρεση του στοιχείου';
  @override
  String get titleEn => 'Τίτλος (Αγγλικά)';
  @override
  String get titleEl => 'Τίτλος (Ελληνικά)';
  @override
  String get filmFile => 'Αρχείο ταινίας';
  @override
  String get musicFile => 'Αρχείο μουσικής';
  @override
  String get pathHint => 'Διαδρομή· σχετική = δίπλα στο αρχείο προβολής';
  @override
  String get picture => 'Εικόνα στον προβολέα';
  @override
  String get pictureHint => 'Μια εικόνα (PNG, JPG)· κενό = η διαφάνεια διαλείμματος· $playerHoldingPicture = η διαφάνεια αναμονής';
  @override
  String get announcement => 'Ανακοίνωση';
  @override
  String get announcementHint => 'Η ανακοίνωση της βιβλιοθήκης φωνής: welcome, goodbye ή μία φράση (pre_silent, ...)';
  @override
  String get promptEn => 'Οδηγία στον χειριστή (Αγγλικά)';
  @override
  String get promptEl => 'Οδηγία στον χειριστή (Ελληνικά)';
  @override
  String get addEntry => 'Προσθήκη στοιχείου';
  @override
  String get cuesHeading => 'Cues';
  @override
  String get cuesHint => 'Ένα ανά γραμμή: πότε, μετά η οδηγία. «start+1:00 Ανοίγουν οι πόρτες», «end-0:30 Φώτα στο μισό» (το τέλος = η '
      'έναρξη της ταινίας). Μπαίνουν στην ταινία ως cues πριν από την έναρξή της.';
  @override
  String get cues => 'Cues με οδηγίες';
  @override
  String oscKept(int n) => '$n ${n == 1 ? 'cue' : 'cues'} OSC του αρχείου μένουν όπως είναι';
  @override
  String get placeholdersHeading => 'Μεταβλητές';
  @override
  String get placeholdersHint => 'Στους τίτλους και τις οδηγίες: αντικαθίστανται με τα στοιχεία της ταινίας (από το πρόγραμμα), του '
      'χώρου και του Inclusia, στη γλώσσα του φεστιβάλ.';

  @override
  String get itemPreShowHeading => 'Πριν την ταινία';
  @override
  String get itemPreShowHint => 'Τι παίζει πριν από αυτή την ταινία, υπολογισμένο προς τα πίσω από την ώρα έναρξής της (τα πρότυπα στις '
      'Ρυθμίσεις > Πριν από κάθε ταινία).';
  @override
  String get itemPreShow => 'Πρότυπο';
  @override
  String get itemPreShowNone => 'Κανένα';
  @override
  String itemPreShowMissing(String id) => 'το «$id» δεν υπάρχει σε αυτόν τον φορητό';
  @override
  String get itemPreShowLength => 'Η διάρκειά του (λεπτά)';
  @override
  String get itemPreShowLengthHint => 'Κενό = του προτύπου';
}
