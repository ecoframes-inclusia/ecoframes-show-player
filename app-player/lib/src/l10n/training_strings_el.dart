// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, items 14b and 12): training mode in Greek: every member of [TrainingText] and of player_core's
/// [TrainingWords] (test/p15_training_test.dart checks it). The CSV's column names stay the same in both languages
/// (training-all.csv compares runs).
library;

import 'package:player_core/player_core.dart';

import 'training_strings.dart';

class TrainingTextEl extends TrainingText {
  const TrainingTextEl();

  // ---- player_core's TrainingWords --------------------------------------------------------------------------

  @override
  String get lang => 'el';

  @override
  String taskTitle(String id) => switch (id) {
        'guest_hears_nothing' => 'Ένας θεατής δεν ακούει τίποτα στην ακουστική περιγραφή',
        'silent_language' => 'Ποια γλώσσα δεν έχει ήχο;',
        'encoder_lost' => 'Χάθηκε η κάρτα κωδικοποιητή',
        'phones_full' => 'Τα κινητά γέμισαν',
        'ready' => 'Είναι όλα έτοιμα;',
        _ => id,
      };

  @override
  String question(String id) => switch (id) {
        'guest_hears_nothing' => 'Ένας θεατής με ακουστικά λέει: «Δεν ακούω τίποτα στην ακουστική περιγραφή (AD).» Βρείτε '
            'γιατί και διαλέξτε τι θα κάνετε.',
        'silent_language' => 'Μία γλώσσα δεν έχει καθόλου ήχο. Ποια;',
        'encoder_lost' => 'Θεατές με κινητά λένε ότι κάποιες γλώσσες σταμάτησαν. Τι έγινε και τι κάνετε;',
        'phones_full' => 'Νέοι θεατές λένε ότι τα κινητά τους δεν παίρνουν τον ήχο. Γιατί, και τι τους λέτε;',
        'ready' => 'Οι πόρτες ανοίγουν σε πέντε λεπτά. Είναι έτοιμο το Inclusia: κάθε γλώσσα στον αέρα και τίποτα για '
            'διόρθωση;',
        _ => id,
      };

  @override
  String answer(String task, String id) => switch ((task, id)) {
        ('guest_hears_nothing', 'board_b') => 'Η πλακέτα B δεν έχει σύνδεση: ελέγξτε το καλώδιο και την τροφοδοσία της',
        ('guest_hears_nothing', 'film_no_ad') => 'Η ταινία δεν έχει ακουστική περιγραφή: τίποτα να γίνει',
        ('guest_hears_nothing', 'phones_full') => 'Τα κινητά γέμισαν: δώστε ακουστικά',
        ('guest_hears_nothing', 'speaker') => 'Το ηχείο του Inclusia είναι κλειστό: ανεβάστε την ένταση',
        ('silent_language', 'int') => 'Η πρωτότυπη εκδοχή',
        ('silent_language', 'el') => 'Τα ελληνικά (EL)',
        ('silent_language', 'kids') => 'Η παιδική εκδοχή (KIDS)',
        ('silent_language', 'none') => 'Καμία: κάθε γλώσσα έχει ήχο',
        ('encoder_lost', 'wifi_busy') => 'Το Wi-Fi είναι πολύ φορτωμένο: ανεβάστε τον ρυθμό multicast του σημείου πρόσβασης',
        ('encoder_lost', 'encoder') => 'Χάθηκε η κάρτα κωδικοποιητή: ελέγξτε το καλώδιο και την τροφοδοσία της· το Inclusia '
            'παίρνει πίσω λίγες ροές κινητών',
        ('encoder_lost', 'board_a') => 'Η πλακέτα A δεν έχει σύνδεση: ελέγξτε το καλώδιό της',
        ('encoder_lost', 'usb') => 'Ο φορητός δεν στέλνει ήχο: ελέγξτε το καλώδιο USB',
        ('phones_full', 'ethernet') => 'Το καλώδιο δικτύου των ροών κινητών είναι εκτός',
        ('phones_full', 'encoder') => 'Χάθηκε η κάρτα κωδικοποιητή',
        ('phones_full', 'full') => 'Τα κινητά γέμισαν (250 από 250): δώστε ακουστικά στους επόμενους θεατές',
        ('phones_full', 'app') => 'Η εφαρμογή τους είναι παλιά: πρέπει να την ενημερώσουν',
        ('ready', 'yes') => 'Ναι: κάθε γλώσσα είναι στον αέρα και τίποτα δεν χρειάζεται διόρθωση',
        ('ready', 'board') => 'Όχι: μια πλακέτα δεν έχει σύνδεση',
        ('ready', 'silent') => 'Όχι: μια γλώσσα δεν έχει ήχο',
        ('ready', 'full') => 'Όχι: τα κινητά γέμισαν',
        _ => id,
      };

  @override
  String explain(String id) => switch (id) {
        'guest_hears_nothing' => 'Η γραμμή συμπεράσματος του πίνακα Inclusia και η γραμμή AD λένε ότι η πλακέτα B δεν έχει '
            'σύνδεση· ο πίνακας Auracast δείχνει την πλακέτα B χωρίς σύνδεση. Τα κινητά παίρνουν ακόμα κάθε γλώσσα.',
        'silent_language' => 'Ο μετρητής της γραμμής KIDS μένει στο κάτω άκρο (και η πλακέτα B δεν έχει σύνδεση). Η πρωτότυπη '
            'είναι πολύ δυνατά (CLIP), όχι χωρίς ήχο.',
        'encoder_lost' => 'Η γραμμή Wi-Fi και το πρόβλημα λένε ότι χάθηκε η κάρτα κωδικοποιητή· οι γραμμές δείχνουν ποιες '
            'ροές κινητών περιμένουν ή σταμάτησαν. Τα ακουστικά δεν επηρεάζονται.',
        'phones_full' => 'Η γραμμή Wi-Fi και το πρόβλημα λένε ότι τα κινητά γέμισαν: 250 από 250· νέα κινητά δεν μπαίνουν.',
        'ready' => 'Η γραμμή συμπεράσματος λέει Όλα καλά: κάθε γλώσσα στον αέρα, κανένα πρόβλημα.',
        _ => '',
      };

  @override
  String runName(TrainingRun r) => switch (r) {
        TrainingRun.practice => 'Εξάσκηση',
        TrainingRun.before => 'Πριν από την αλλαγή',
        TrainingRun.after => 'Μετά την αλλαγή',
      };

  @override
  String resultName(TrainingResult r) => switch (r) {
        TrainingResult.right => 'σωστό',
        TrainingResult.gaveUp => 'παραίτηση',
      };

  @override
  String stepText(String task, TrainingStep s) => switch (s.kind) {
        'answer' => '${s.right == true ? 'απάντηση (σωστή)' : 'απάντηση (λάθος)'}: ${answer(task, s.what)}',
        'panel' => 'άνοιξε: ${s.what}',
        _ => s.what,
      };

  @override
  String problem(SimHubException e) => switch (e.problem) {
        SimHubProblem.noPython => 'Η εξάσκηση χρειάζεται Python 3 σε αυτόν τον φορητό (python.org· το δοκιμαστικό Inclusia '
            'είναι πρόγραμμα Python).',
        SimHubProblem.noScript => 'Το δοκιμαστικό Inclusia (api_sim) δεν είναι δίπλα στην εφαρμογή: χρησιμοποιήστε τον '
            'φάκελο του πακέτου του φεστιβάλ.',
        SimHubProblem.didNotStart => 'Το δοκιμαστικό Inclusia δεν ξεκίνησε${e.detail.isEmpty ? '' : ': ${e.detail}'}',
        SimHubProblem.notLoopback => 'Η εξάσκηση χρησιμοποιεί μόνο ένα δοκιμαστικό Inclusia σε αυτόν τον φορητό.',
      };

  @override
  String get sheetTitle => 'Εξάσκηση στο Show Player: εργασίες με χρόνο';
  @override
  String sheetMeta({required String participant, required String run, required String version, required String day, required String from, String? computer}) =>
      '${participant.isEmpty ? 'Χωρίς όνομα εκπαιδευόμενου' : 'Εκπαιδευόμενος/η: $participant'} - $run - Show Player $version - '
      '$day από $from${computer == null ? '' : ' - $computer'}';
  @override
  List<String> get sheetColumns => const ['#', 'Εργασία', 'Ερώτηση', 'Χρόνος (δευτ.)', 'Λάθη', 'Αποτέλεσμα'];
  @override
  List<String> get csvColumns => const ['date', 'time', 'trainee', 'run', 'version', 'task_no', 'task', 'seconds', 'mistakes', 'result', 'steps', 'step_list'];
  @override
  String get runColumn => 'sheet';
  @override
  String sheetTotal(String seconds, int mistakes, int tasks) => 'Σύνολο: $seconds δευτ., $mistakes λάθη, $tasks εργασίες.';
  @override
  String get notDone => 'δεν έγινε';
  @override
  String get noSteps => 'Δεν καταγράφηκαν βήματα.';
  @override
  String get blankMeta => 'Εκπαιδευόμενος/η: ______________   Δοκιμή: πριν / μετά   Έκδοση Show Player: ______   Ημερομηνία: __________';
  @override
  String get blankHow => 'Για πρόγραμμα χωρίς λειτουργία εξάσκησης (η δοκιμή πριν από την αλλαγή): ξεκινήστε με το χέρι το '
      'δοκιμαστικό Inclusia για κάθε εργασία (οι εντολές είναι στις οδηγίες), διαβάστε δυνατά την ερώτηση, ξεκινήστε ένα '
      'χρονόμετρο, σταματήστε το στη σωστή απάντηση και μετρήστε κάθε λάθος απάντηση ως λάθος.';
  @override
  String get answersHeading => 'Οι σωστές απαντήσεις (για τον παρατηρητή)';
  @override
  String get sheetFoot => 'Από το EcoFrames Show Player σε λειτουργία εξάσκησης, σε δοκιμαστικό Inclusia (τίποτα δεν έφτασε '
      'στους θεατές). Συγκρίνετε τις δοκιμές πριν και μετά από μια αλλαγή στο training-all.csv.';

  // ---- the banner -------------------------------------------------------------------------------------------

  @override
  String get banner => 'Εξάσκηση';
  @override
  String get bannerTip => 'Λειτουργία εξάσκησης: ένα δοκιμαστικό Inclusia τρέχει σε αυτόν τον φορητό. Τίποτα δεν φτάνει στους '
      'θεατές, τίποτα δεν γράφεται στο Inclusia, και ο ήχος της ταινίας δεν πάει πουθενά (ή στη δική έξοδο αυτού του '
      'φορητού). Κλείστε το πρόγραμμα για να τελειώσει.';
  @override
  String get starting => 'Ξεκινά το δοκιμαστικό Inclusia...';
  @override
  String nextTask(int n, int of, String title) => 'Επόμενη: εργασία $n από $of - $title';
  @override
  String allDone(int n) => 'Έγιναν και οι $n εργασίες: αποθηκεύστε το φύλλο.';
  @override
  String task(int n, int of) => 'Εργασία $n από $of';
  @override
  String startTask(int n) => 'Έναρξη εργασίας $n';
  @override
  String get startTaskTip => 'Ξεκινά το δοκιμαστικό Inclusia με το πρόβλημα αυτής της εργασίας· ο χρόνος μετρά από τότε';
  @override
  String get answerButton => 'Απάντηση...';
  @override
  String get answerTip => 'Διαλέξτε την απάντησή σας: μια λάθος απάντηση μετρά ως λάθος και η εργασία συνεχίζεται';
  @override
  String get giveUp => 'Παραίτηση';
  @override
  String get giveUpTip => 'Τελειώνει αυτή την εργασία χωρίς απάντηση (καταγράφεται ως παραίτηση)';
  @override
  String get sheet => 'Φύλλο...';
  @override
  String get sheetTip => 'Οι χρόνοι, τα λάθη και τα βήματα των εργασιών· αποθήκευση και εκτύπωση';
  @override
  String get retry => 'Δοκιμή ξανά';
  @override
  String get failedHead => 'Η εξάσκηση δεν μπορεί να ξεκινήσει';

  // ---- the answers window -----------------------------------------------------------------------------------

  @override
  String answerTitle(int n, String title) => 'Εργασία $n: $title';
  @override
  String get chooseOne => 'Διαλέξτε μία απάντηση:';
  @override
  String wrong(int mistakes) => 'Όχι αυτή: κοιτάξτε ξανά την οθόνη. Λάθη ως τώρα: $mistakes.';
  @override
  String get rightHead => 'Σωστό';
  @override
  String done(String seconds, int mistakes) =>
      'Έγινε σε $seconds δευτ., ${mistakes == 0 ? 'χωρίς λάθος' : mistakes == 1 ? 'με 1 λάθος' : 'με $mistakes λάθη'}.';
  @override
  String get close => 'Κλείσιμο';
  @override
  String get nextTaskButton => 'Επόμενη εργασία';

  // ---- the sheet window -------------------------------------------------------------------------------------

  @override
  String get sheetWindowTitle => 'Φύλλο εξάσκησης';
  @override
  String get trainee => 'Εκπαιδευόμενος/η';
  @override
  String get traineeHint => 'Όνομα ή αρχικά';
  @override
  String get runLabel => 'Σκοπός αυτής της δοκιμής';
  @override
  String get saveSheet => 'Αποθήκευση και εκτύπωση';
  @override
  String get saveSheetTip => 'Αποθηκεύει αυτή τη δοκιμή (JSON, CSV και σελίδα για εκτύπωση) στον φάκελο της εξάσκησης, την '
      'προσθέτει στο training-all.csv και ανοίγει τη σελίδα για εκτύπωση';
  @override
  String get blankSheet => 'Εκτύπωση κενού φύλλου';
  @override
  String get blankSheetTip => 'Οι ίδιες εργασίες σε χαρτί, για πρόγραμμα χωρίς λειτουργία εξάσκησης (η δοκιμή πριν από μια '
      'αλλαγή)';
  @override
  String saved(String path) => 'Αποθηκεύτηκε: $path';
  @override
  String notSaved(String why) => 'Δεν αποθηκεύτηκε: $why';
  @override
  String get none => 'Δεν έγινε ακόμα καμία εργασία.';

  // ---- the steps --------------------------------------------------------------------------------------------

  @override
  String panelStep(String panel) => panel;

  @override
  String kitStep(String action) => 'Inclusia: ${switch (action) {
        'start' => 'έναρξη των εκπομπών',
        'stop' => 'διακοπή των εκπομπών',
        'show_mode' => 'λειτουργία παράστασης',
        'monitor' => 'ακρόαση στο ηχείο',
        'monitor_volume' => 'ένταση του ηχείου',
        'route' || 'route_reset' => 'αλλαγή πηγής',
        'suggestion_apply' || 'suggestion_dismiss' => 'ο έλεγχος δρομολόγησης',
        'routing_test' => 'η δοκιμή δρομολόγησης',
        _ => action,
      }}';

  @override
  String get noProfileWrites => 'Η εξάσκηση δεν αλλάζει προφίλ: στο πραγματικό Inclusia αυτό το κάνει ο τεχνικός, ανάμεσα '
      'στις ταινίες.';
}
