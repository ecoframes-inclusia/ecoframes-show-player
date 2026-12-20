// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Greek for [DayText] (0.49.0, P15, items 18 and 21): every member overridden.
library;

import 'package:player_core/player_core.dart';

import 'day_strings.dart';

class DayTextEl extends DayText {
  const DayTextEl();

  // ---- item 18: the day strip

  @override
  String get dayLabel => 'Η μέρα';
  @override
  String get onTime => 'Στην ώρα της';
  @override
  String runningLate(int min) => 'Καθυστέρηση $min λεπτά';
  @override
  String dayEnds(String t) => 'τέλος $t';
  @override
  String get nowMark => 'τώρα';
  @override
  String blockTip(String title, String? from, String? to) =>
      from == null ? title : (to == null ? '$title: από $from' : '$title: $from έως $to');
  @override
  String daySemantics(int items, String? ends, bool onTime, int late) =>
      'Η μέρα: $items στοιχεία${ends == null ? '' : ', τέλος $ends'}, ${onTime ? 'στην ώρα της' : 'καθυστέρηση $late λεπτά'}';

  @override
  String lateLine(String title, String planned, String expected, int min) =>
      'Η ταινία $title θα ξεκινούσε στις $expected αντί για τις $planned ($min λεπτά αργότερα).';
  @override
  String shiftButton(int min) => 'Μετάθεση της επόμενης έναρξης κατά $min λεπτά';
  @override
  String shiftTip(String title, String from, String to) =>
      'Η έναρξη της ταινίας $title πάει από τις $from στις $to (γράφεται στο αρχείο της προβολής και στο ημερολόγιο· '
      'το Ctrl+Z την αναιρεί).';
  @override
  String get keepButton => 'Να μείνει η ώρα';
  @override
  String keepTip(String title, String at) =>
      'Η ταινία $title κρατά τις $at: ξεκινά όταν τελειώσει η ταινία πριν από αυτήν, ή περιμένει το GO.';
  @override
  String shifted(String title, String to) => 'Η έναρξη της ταινίας $title είναι τώρα στις $to';
  @override
  String kept(String title, String at) => 'Η ταινία $title κρατά την ώρα της, $at';

  // ---- item 18: each item

  @override
  String startHow(StartHow h, String? at) => switch (h) {
        StartHow.byItselfAt => 'Ξεκινά μόνη της στις $at',
        StartHow.goAt => 'Στις $at περιμένει το GO',
        StartHow.afterPrevious => 'Μετά την προηγούμενη ταινία',
        StartHow.byHand => 'Με το χέρι (GO)',
      };
  @override
  String after(AfterIt a) => switch (a) {
        AfterIt.holding => 'μετά η εικόνα αναμονής',
        AfterIt.getsReady => 'μετά ετοιμάζεται η επόμενη ταινία',
        AfterIt.nextPlays => 'μετά η επόμενη ταινία',
        AfterIt.black => 'μετά μαύρο',
        AfterIt.lastFrame => 'μετά μένει το τελευταίο καρέ',
        AfterIt.waitsForGo => 'μετά περιμένει το GO',
        AfterIt.last => 'το τελευταίο στοιχείο',
      };
  @override
  String lengthEnds(String length, String? end) => end == null ? length : '$length, τελειώνει $end';
  @override
  // 0.50.0 (P16): shorter, so a narrow Greek playlist keeps the whole line
  String get lengthUnknown => 'διάρκεια άγνωστη ακόμη';

  @override
  String get ready => 'Έτοιμη';
  @override
  String get notChecked => 'Δεν ελέγχθηκε';
  @override
  String get checking => 'Ελέγχεται';
  @override
  String problemKind(String kind) => switch (kind) {
        'film' => 'αρχείο ταινίας',
        'audio' => 'ήχος',
        'filmtracks' => 'ήχος και γλώσσες',
        'names' || 'promise' => 'γλώσσες για τους θεατές',
        'subs' || 'filmsubs' || 'subnorms' => 'υπότιτλοι',
        'picture' => 'εικόνα',
        'preshow' => 'πριν από την ταινία',
        'intermission' || 'intermission_picture' => 'διάλειμμα',
        _ => 'έλεγχος',
      };
  @override
  String problemChip(String kind, {required bool fix}) => fix ? '${problemKind(kind)}: διόρθωση' : '${problemKind(kind)}: έλεγχος';
  @override
  String filmCheckChip(int errors, int warnings) => errors > 0 ? 'ταινία: $errors για διόρθωση' : 'ταινία: $warnings για έλεγχο';
  @override
  String filmChecked(int notes) => 'ταινία: ελέγχθηκε ($notes ${notes == 1 ? 'σημείωση' : 'σημειώσεις'})';
  @override
  String get filmCheckedTip =>
      'Ο έλεγχος της ταινίας διαβάστηκε και σημειώθηκε «Ελέγχθηκε» (ή επιβεβαιώθηκε το Ήχος και γλώσσες). Ρωτά ξανά όταν '
      'αλλάξει η ταινία ή οι σημειώσεις της· ένα σημείο για διόρθωση δεν κλείνει ποτέ έτσι.';
  @override
  String get checkedButton => 'Ελέγχθηκε';
  @override
  String get checkedButtonTip => 'Διάβασα τις σημειώσεις: η λίστα δείχνει την ταινία ελεγμένη ώσπου να αλλάξει η ταινία ή οι σημειώσεις της';
  @override
  String checkedSaved(String title) => '$title: ο έλεγχος σημειώθηκε ως ελεγμένος';
  @override
  String chipTip(String what, String todo) => todo.isEmpty ? what : '$what\nΤι να κάνετε: $todo';
  @override
  String rowSemantics(String title, String how, String length, String after, String ready) => '$title. $how. $length. $after. $ready.';

  // ---- item 18: the waiting screen

  @override
  String get next => 'Επόμενη';
  @override
  String waitStarts(StartMode m, String at) => m == StartMode.auto ? 'Ξεκινά μόνη της στις $at' : 'Στις $at περιμένει το GO (Space)';
  @override
  String armLine(String arm, {required bool holding}) =>
      'Στις $arm η ταινία ετοιμάζεται, σε παύση· η οθόνη κρατά ${holding ? 'την εικόνα αναμονής' : 'μαύρο'}.';
  @override
  String armedLine({required bool holding}) =>
      'Η ταινία είναι έτοιμη, σε παύση· η οθόνη δείχνει ${holding ? 'την εικόνα αναμονής' : 'μαύρο'}.';
  @override
  String get dueLine => 'Ήρθε η ώρα της: το Space την ξεκινά.';
  @override
  String waitSemantics(String title, String countdown, String how) => 'Επόμενη: $title, σε $countdown. $how';

  // ---- item 18: the missed start

  @override
  String missedWhat(String title, String at) => 'Η ταινία $title δεν ξεκίνησε στις $at';
  @override
  String? whyShort(String code) => switch (code) {
        'sched.stalled' => 'Ο φορητός ήταν σε αναστολή λειτουργίας.',
        'sched.clock_moved' => 'Το ρολόι του φορητού άλλαξε (ή ήταν σε αναστολή λειτουργίας).',
        'sched.opened_after' => 'Η προβολή άνοιξε μετά την ώρα της.',
        'sched.blocked_at_time' || 'sched.other_loaded' => 'Έπαιζε ακόμη άλλη ταινία.',
        'sched.arm_failed_at_time' => 'Η ταινία δεν μπόρεσε να ετοιμαστεί.',
        'sched.not_armed' => 'Δεν ετοιμάστηκε εγκαίρως.',
        'sched.disarmed' || 'sched.disarmed_operator' || 'sched.disarmed_other' => 'Ορίστηκε να μην ξεκινήσει μόνη της.',
        'sched.restarted' => 'Το Show Player ξεκίνησε ξανά πριν από αυτήν.',
        _ => null,
      };
  @override
  String missedKeys({required bool canStart}) =>
      canStart ? 'Space: ξεκινά τώρα  ·  Esc: παράλειψη' : 'Esc: παράλειψη (παίζει τώρα ταινία)';
  @override
  String get details => 'Λεπτομέρειες';
  @override
  String get hideDetails => 'Απόκρυψη λεπτομερειών';

  // ---- item 21: the Inspector

  @override
  String section(InspectorSection s) => switch (s) {
        InspectorSection.whatPlays => 'Τι παίζει',
        InspectorSection.sound => 'Ήχος και γλώσσες',
        InspectorSection.subtitles => 'Υπότιτλοι',
        InspectorSection.startEnd => 'Έναρξη και τέλος',
        InspectorSection.beforeFilm => 'Πριν από την ταινία',
        InspectorSection.intermission => 'Διάλειμμα',
      };
  @override
  String sectionHint(InspectorSection s) => switch (s) {
        InspectorSection.whatPlays => 'Ο τίτλος στην οθόνη, το αρχείο της ταινίας, τα σημεία αρχής και τέλους.',
        InspectorSection.sound => 'Οι γλώσσες της ταινίας: ποιες πάνε στα ακουστικά, στα κινητά και στο ηχείο.',
        InspectorSection.subtitles => 'Ποιοι υπότιτλοι φαίνονται κάτω και πάνω, νωρίτερα ή αργότερα· τα αρχεία υποτίτλων.',
        InspectorSection.startEnd => 'Πώς ξεκινά η ταινία και τι γίνεται στο τέλος της.',
        InspectorSection.beforeFilm => 'Τι παίζει πριν από αυτήν την ταινία (πρόγραμμα πριν από την προβολή), μετρημένο αντίστροφα από την έναρξή της.',
        InspectorSection.intermission =>
          'Το σταδιακό σβήσιμο και άνοιγμα για ένα διάλειμμα (κάθε ταινία μπορεί να τα έχει) και τα μέρη μιας ταινίας σε δύο μέρη.',
      };
  @override
  String get thisFilm => 'Αυτή η ταινία';
  @override
  String languages(int n, int headphones) =>
      '$n ${n == 1 ? 'γλώσσα' : 'γλώσσες'} ($headphones στα ακουστικά, όλες στα κινητά)';
  @override
  String get soundNotRead => 'ο ήχος της δεν διαβάστηκε ακόμη';
  @override
  String subtitlesAt(String? bottom, String? top) => bottom == null && top == null
      ? 'χωρίς υπότιτλους'
      : [if (bottom != null) 'υπότιτλοι $bottom κάτω', if (top != null) '$top πάνω'].join(', ');
  @override
  String sentence(List<String> parts) => '$thisFilm: ${parts.join(' - ')}';
  @override
  String problems(int n) => n == 1 ? '1 για διόρθωση' : '$n για διόρθωση';
  @override
  String goTo(String section) => 'Μετάβαση: $section';
  @override
  String get noFile => 'χωρίς αρχείο ταινίας';

  @override
  String get howStarts => 'Πώς ξεκινά;';
  @override
  String get byHand => 'Με το χέρι (GO)';
  @override
  String get byItself => 'Μόνη της σε μια ώρα';
  @override
  String get goAtTime => 'Σε μια ώρα, περιμένει το GO';
  @override
  String get atTime => 'Στις';
  @override
  String get timeHint => '2200, 22.00 ή 22:00';
  @override
  String get timeError => 'Γράψτε την ώρα όπως 22:00';
  @override
  String getsReadyAt(String arm, {required bool holding}) =>
      'Ετοιμάζεται στις $arm, σε παύση, πίσω από ${holding ? 'την εικόνα αναμονής' : 'μαύρο'}.';
  @override
  String get whatAtEnd => 'Τι γίνεται στο τέλος;';
  @override
  String endChoice(EndAction a) => switch (a) {
        EndAction.holding => 'Εικόνα αναμονής',
        EndAction.cueNext => 'Ετοιμάζεται η επόμενη ταινία',
        EndAction.next => 'Παίζει η επόμενη ταινία',
        EndAction.black => 'Μαύρο',
        EndAction.hold => 'Μένει το τελευταίο καρέ',
      };
  @override
  String get fadeIn => 'Σταδιακή εμφάνιση της εικόνας σε';
  @override
  String get fadeOut => 's και εξαφάνιση σε';
  @override
  String get seconds => 's';
  @override
  String fadeSemantics(String which) => 'Σταδιακή $which, δευτερόλεπτα';

  @override
  String role(SubRole r) => r == SubRole.bottom ? 'Κάτω' : 'Πάνω';
  @override
  String roleLine(SubRole r, String? language) => '${role(r)}: ${language ?? 'κανένας'}';
  @override
  String get anotherLanguage => 'γλώσσα που δεν αναγνωρίστηκε';
  @override
  String get earlier => 'Νωρίτερα';
  @override
  String get later => 'Αργότερα';
  @override
  String earlierTip(SubRole r) => 'Υπότιτλοι ${r == SubRole.bottom ? 'κάτω' : 'πάνω'} 0,1 s νωρίτερα (Shift: 1 s)';
  @override
  String laterTip(SubRole r) => 'Υπότιτλοι ${r == SubRole.bottom ? 'κάτω' : 'πάνω'} 0,1 s αργότερα (Shift: 1 s)';
  @override
  String shiftShown(String v) => 'μετατόπιση $v s';

  @override
  String get changedDot => 'Άλλαξε, δεν αποθηκεύτηκε ακόμη';
  @override
  String fixFirst(String section, String what) => 'Η αποθήκευση περιμένει: $section: $what';
  @override
  String get keysIcon => 'Πλήκτρα';

  @override
  String get toWindow => 'Άνοιγμα σε παράθυρο';
  @override
  String get toPanel => 'Τοποθέτηση στο πλαίσιο';
  @override
  String several(int n) => 'Επιλέχθηκαν $n ταινίες: μια αλλαγή ισχύει για όλες';

  @override
  String get menuStart => 'Πώς ξεκινά...';
  @override
  String get menuEnd => 'Στο τέλος...';
  @override
  String get changeIt => 'κλικ ή Enter: αλλαγή';
  @override
  String afterPreviousHint(String previous) => 'Ξεκινά μόλις τελειώσει το «$previous»: αλλαγή του τέλους του...';
  @override
  String changeTime(String at) => 'Αλλαγή της ώρας ($at)...';
  @override
  String get startLocked => 'ΕΞΟΔΟΣ ΚΛΕΙΔΩΜΕΝΗ: στον προβολέα, η έναρξή της δεν αλλάζει ώσπου να σταματήσει (το τέλος της αλλάζει)';
  @override
  String interThen(IntermissionEnd e) => e == IntermissionEnd.go ? 'μετά GO' : 'μετά μόνο του';
  @override
  String rowSet(String title, String words) => '$title: $words. Το Ctrl+Z το αναιρεί.';
}
