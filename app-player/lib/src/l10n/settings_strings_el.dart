// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Settings window in Greek (0.20.0, P11i): every member of [SettingsText] overridden
/// (test/settings_window_test.dart checks it). The glossary of the design notes of the player "Languages":
/// laptop = φορητός, show file = αρχείο προβολής, kit = κιτ, the hub's card = η κάρτα του hub.
library;

import 'package:player_core/player_core.dart' show HallPairWay, LaptopEncoderMode, ReportOrigin, hallPairSharedTested;

import '../features/settings/settings_model.dart';
import 'settings_strings.dart';

class SettingsTextEl extends SettingsText {
  const SettingsTextEl();

  @override
  String get title => 'Ρυθμίσεις';
  @override
  String get gearTip => 'Ρυθμίσεις: ο φορητός και το αρχείο προβολής';

  @override
  String groupName(SettingsGroup g) => switch (g) {
        SettingsGroup.general => 'Εσείς και αυτός ο φορητός',
        SettingsGroup.guests => 'Γλώσσες θεατών',
        SettingsGroup.venues => 'Αίθουσες',
        SettingsGroup.projector => 'Εικόνα και προβολέας',
        SettingsGroup.audio => 'Ήχος',
        SettingsGroup.kit => 'Inclusia',
        SettingsGroup.playback => 'Αναπαραγωγή ταινιών',
        SettingsGroup.showDay => 'Το πρόγραμμα της ημέρας',
        SettingsGroup.preShow => 'Πριν από κάθε ταινία',
        SettingsGroup.files => 'Αρχεία',
        SettingsGroup.keyboard => 'Πλήκτρα',
      };

  @override
  String groupHint(SettingsGroup g) => switch (g) {
        SettingsGroup.preShow => 'Τα πρότυπα του τι παίζει πριν από μια ταινία (μουσική, διαφάνειες, ανακοινώσεις, τρέιλερ, οδηγίες), '
            'υπολογισμένα προς τα πίσω από την έναρξή της.',
        SettingsGroup.guests => 'Το σχέδιο του φεστιβάλ: ποιες γλώσσες πηγαίνουν στα ακουστικά, με σειρά, και τι παίζει το ηχείο. Κάθε νέα ταινία το ακολουθεί.',
        SettingsGroup.venues => 'Οι αίθουσες που ξέρει αυτός ο φορητός: ο προβολέας, ο ήχος, το Inclusia και οι κανόνες της καθεμιάς· ποια '
            'χρησιμοποιεί αυτή η προβολή.',
        SettingsGroup.general =>
          'Ο τίτλος της προβολής, η γλώσσα και η όψη αυτής της οθόνης, η οθόνη ελέγχου, η λειτουργία παράστασης.',
        SettingsGroup.projector => 'Η οθόνη του προβολέα, η εικόνα όταν δεν παίζει τίποτα, το PJLink μέσω δικτύου.',
        SettingsGroup.audio => 'Ο ήχος της αίθουσας μέσω της κάρτας ήχου USB του Inclusia και η δική του έξοδος του φορητού για τις προεπισκοπήσεις.',
        SettingsGroup.kit => 'EcoFrames Inclusia Hub: η διεύθυνσή του, το προβάδισμα συγχρονισμού T, το PIN.',
        SettingsGroup.playback =>
          'Πώς ξεκινούν οι νέες ταινίες, οι ταινίες σε δύο μέρη και τα διαλείμματα· αυτόματη αναπαραγωγή όλων.',
        SettingsGroup.showDay => 'Η ζώνη ώρας, οι προγραμματισμένες εκκινήσεις, οι έλεγχοι πριν από την προβολή, ο τηλεχειρισμός.',
        SettingsGroup.files => 'Πού κρατά τα αρχεία του το πρόγραμμα. Μόνο για ανάγνωση: τα κουμπιά τα ανοίγουν.',
        SettingsGroup.keyboard => 'Όλα τα πλήκτρα, όπως στον πίνακα του F1. Μόνο για ανάγνωση.',
      };

  @override
  String get groupsLabel => 'Ομάδες ρυθμίσεων. Πάνω και Κάτω επιλέγουν ομάδα, το Tab μπαίνει μέσα της.';
  @override
  String groupRow(String name, int n, int of, {required bool changed, required bool problem}) =>
      '$name, ομάδα $n από $of${changed ? ', άλλαξε' : ''}${problem ? ', κάτι θέλει διόρθωση' : ''}';

  @override
  String get homeLaptop => 'Φορητός';
  @override
  String get homeShow => 'Αρχείο προβολής';
  @override
  String get homeLaptopTip => 'Μένει σε αυτόν τον φορητό (workspace.json στον φάκελο κατάστασης), για κάθε προβολή';
  @override
  String get homeShowTip => 'Μένει στο αρχείο προβολής: ταξιδεύει με την προβολή σε άλλον φορητό';
  @override
  String get legend => 'Κάθε ρύθμιση λέει πού μένει: Φορητός (αυτός ο υπολογιστής, κάθε προβολή) ή Αρχείο προβολής '
      '(αποθηκεύεται με την προβολή, σε όποιον φορητό την ανοίξει).';
  @override
  String get noShow => 'Δεν είναι ανοιχτό αρχείο προβολής: οι ρυθμίσεις του δείχνουν τις τιμές μιας νέας προβολής και δεν '
      'αλλάζουν. Το Ctrl+O ανοίγει μια προβολή, το Ctrl+N φτιάχνει μία.';
  @override
  String get noEditor => 'Οι ρυθμίσεις του αρχείου προβολής δεν αλλάζουν εδώ.';
  @override
  String showUnreadable(String problems) => 'Οι ρυθμίσεις του αρχείου προβολής δεν διαβάστηκαν: $problems';

  @override
  String get changedMark => 'άλλαξε';
  @override
  String get problemMark => 'θέλει διόρθωση';
  @override
  String resetGroup(String group) => 'Επαναφορά: $group';
  @override
  String get resetTip => 'Οι ρυθμίσεις αυτής της ομάδας στις προεπιλογές τους (γράφονται με την Αποθήκευση· ο τίτλος της '
      'προβολής μένει)';
  @override
  String get keysHint => 'Πάνω και Κάτω: ομάδες. Tab: μέσα στην ομάδα. Ctrl+S αποθήκευση, Esc ακύρωση. Το B είναι BLACKOUT '
      'έξω από τα πεδία κειμένου.';
  @override
  String get saved => 'Οι ρυθμίσεις αποθηκεύτηκαν.';
  @override
  String get savedNothing => 'Τίποτα δεν άλλαξε.';
  @override
  String get notHere => 'Δεν υπάρχει εδώ.';

  // ---- General ----------------------------------------------------------------------------------

  @override
  String get thisShow => 'Αυτή η προβολή';
  @override
  String get monitorHeading => 'Οθόνη ελέγχου';
  @override
  String get monitorHint => 'Η μικρή εικόνα αυτού που δείχνει ο προβολέας, στο πάνελ Προεπισκόπηση. Το M την ανοίγει και '
      'την κλείνει οποτεδήποτε· το πρόγραμμα την κλείνει μόνο του όταν χάνονται καρέ του προβολέα.';
  @override
  String get monitorOff => 'Κλειστή όταν ξεκινά το πρόγραμμα (το M την ανοίγει)';
  @override
  String get monitorOn => 'Ανοιχτή όταν ξεκινά το πρόγραμμα';

  // ---- Projector --------------------------------------------------------------------------------

  @override
  String get displayHeading => 'Η οθόνη του προβολέα';
  @override
  String get idleHeading => 'Όταν δεν παίζει τίποτα';
  @override
  String get epsonHeading => 'Ο προβολέας του φεστιβάλ: Epson EB-L530U';
  @override
  String get lookHeading => 'Η εμφάνιση των διαφανειών';
  @override
  String get lookHint => 'Η εμφάνιση του φεστιβάλ στις διαφάνειες που φτιάχνει ο player (η διαφάνεια αναμονής, η διαφάνεια '
      'διαλείμματος): λογότυπο, χρώματα, εικόνα φόντου· τα ελληνικά και αγγλικά κείμενα μένουν. Ένα κενό πεδίο παίρνει του '
      'χώρου, αλλιώς του player. Τα κείμενα μένουν ευανάγνωστα: η εικόνα μπαίνει κάτω από ένα σκίαστρο, και ένα χρώμα κειμένου '
      'πολύ κοντά στο φόντο γίνεται λευκό ή μαύρο.';
  @override
  String get lookVenueHint => 'Η εμφάνιση του φεστιβάλ στις διαφάνειες του player σε αυτή την αίθουσα: λογότυπο, χρώματα, '
      'εικόνα φόντου. Η εμφάνιση της ίδιας της προβολής υπερισχύει, πεδίο προς πεδίο· κενό = του player.';
  @override
  String get lookLogo => 'Λογότυπο';
  @override
  String get lookLogoHint => 'PNG (με τη διαφάνειά του) ή JPG, πάνω αριστερά, με το όνομα του χώρου δίπλα';
  @override
  String get lookPicture => 'Εικόνα φόντου';
  @override
  String get lookPictureHint => 'PNG ή JPG που γεμίζει τη διαφάνεια (κομμένη για να χωρά), κάτω από σκίαστρο στο χρώμα του φόντου';
  @override
  String get lookNone => 'Καμία: του player';
  @override
  String lookFromVenue(String what) => 'Από τον χώρο: $what';
  @override
  String get lookBackground => 'Χρώμα φόντου';
  @override
  String get lookText => 'Χρώμα κειμένου';
  @override
  String get lookColourHint => '#RRGGBB, για παράδειγμα #0B3D2E· κενό = του χώρου, αλλιώς του player';
  @override
  String get lookAccent => 'Χρώμα γραμμών';
  @override
  String get lookAccentHint => 'Οι γραμμές κάτω από τον τίτλο και πάνω από τη γραμμή για τα κινητά (#RRGGBB)';
  @override
  String get lookScrim => 'Σκίαστρο πάνω στην εικόνα (%)';
  @override
  String get lookScrimHint => '0..90, κενό = 60· δυναμώνει μόνο του όταν το χρειάζονται τα κείμενα';
  @override
  String lookTextReplaced(String was, String now) => 'Το χρώμα κειμένου $was διαβάζεται δύσκολα σε αυτό το φόντο: οι διαφάνειες '
      'χρησιμοποιούν το $now';
  @override
  String get lookPreview => 'Προεπισκόπηση';
  @override
  String get lookPreviewTitle => 'Οι διαφάνειες με αυτή την εμφάνιση';
  @override
  String get lookPreviewNote => 'Όπως θα τις δείξει ο προβολέας. Στη διαφάνεια διαλείμματος το mpv γράφει το «Επιστρέφουμε '
      'στις» και την αντίστροφη μέτρηση στη μεσαία ζώνη (και πάνω σε δική του εικόνα διαλείμματος).';
  @override
  String lookPreviewFailed(String why) => 'Η προεπισκόπηση δεν έγινε: $why';
  @override
  String get lookPreviewHolding => 'Η διαφάνεια αναμονής';
  @override
  String get lookPreviewIntermission => 'Η διαφάνεια διαλείμματος';
  @override
  List<String> get epsonNotes => const [
        'Το PJLink δουλεύει μαζί του: τροφοδοσία, είσοδος, AV mute, οι ώρες του λέιζερ και τα σφάλματα (θύρα 4352).',
        'Στον προβολέα: Network > Network Settings, και Standby Mode = Communication On, ώστε να απαντά και κλειστός.',
        'Ένας κωδικός PJLink του προβολέα μπαίνει στο πεδίο του κωδικού παραπάνω· κενό = χωρίς έλεγχο ταυτότητας.',
        'Το ESC/VP.net (ο δικός έλεγχος της Epson) είναι στη λίστα του «αργότερα»: δεν έχει φτιαχτεί τίποτα ακόμη.',
      ];

  // ---- Audio ------------------------------------------------------------------------------------

  @override
  String get hallHeading => 'Ο ήχος της αίθουσας (η κάρτα του Inclusia, ή η έξοδος της αίθουσας χωρίς αυτό)';
  @override
  String levelFromVenue(String name) =>
      'Από τον χώρο $name (Ρυθμίσεις > Αίθουσες > Επεξεργασία, ο ήχος της αίθουσας)· η κάρτα του Inclusia δεν την παίρνει ποτέ.';
  @override
  String get hallOutputHint => 'Χωρίς την κάρτα του Inclusia κάθε ήχος πηγαίνει εδώ, οι ταινίες, η μουσική, οι ανακοινώσεις και ο έλεγχος ήχου (η υποδοχή ακουστικών του φορητού, '
      'HDMI στον προβολέα ή τον ενισχυτή, μια κάρτα ήχου USB): στερεοφωνικά, ή 5.1 / 7.1 όταν τα Windows μιξάρουν έτσι για τη '
      'συσκευή (Ήχος > Διαμόρφωση). Το Αυτόματα περνά στο Inclusia ανάμεσα σε ταινίες όταν συνδεθεί η κάρτα του.';
  @override
  String hubDevice(String? device) => device == null
      ? 'Η κάρτα: βρίσκεται από το όνομα και το USB ID της σε κάθε εκκίνηση (το αρχείο προβολής δεν ορίζει συσκευή).'
      : 'Η κάρτα: το αρχείο προβολής ορίζει τη συσκευή $device.';
  @override
  String get laptopHeading => 'Ο ήχος του ίδιου του φορητού';
  @override
  String get laptopOutput => 'Η έξοδος του φορητού για την οθόνη πηγής και τις προεπισκοπήσεις';
  @override
  String get laptopOutputHint => 'Η οθόνη πηγής και η αναπαραγωγή στον φορητό του πάνελ Ραδιόφωνο / Μουσική. Ποτέ η κάρτα '
      'του Inclusia: το κοινό δεν ακούει ποτέ μια προεπισκόπηση.';
  @override
  String get laptopAuto => 'Επιλέγεται μόνη της (πρώτα ακουστικά, μετά ηχεία)';
  @override
  String laptopMissing(String name) => '$name (δεν υπάρχει τώρα: επιλέγεται μόνη της ώσπου να φανεί)';
  @override
  String get laptopLookAgain => 'Ξανακοίτα';
  @override
  String get laptopNone => 'Δεν βρέθηκε έξοδος του φορητού εκτός από την κάρτα του Inclusia: οι προεπισκοπήσεις μένουν σιωπηλές.';
  @override
  String get soundCheckHeading => 'Η στάθμη του ελέγχου ήχου';
  @override
  String get soundCheckFixed => 'Σταθερή, στη στάθμη αναφοράς του σινεμά, ώστε η αίθουσα να ρυθμίζεται κάθε φορά με τον ίδιο '
      'τρόπο: η ένταση της αίθουσας ρυθμίζεται στον ενισχυτή, όχι εδώ.';

  // ---- Kit --------------------------------------------------------------------------------------

  @override
  String get kitHeading => 'ΤΟ INCLUSIA';
  @override
  String get idleChannels => 'Τα αχρησιμοποίητα κανάλια παίζουν το σήμα τους';
  @override
  String get idleChannelsHint => 'Κάθε κανάλι που η ταινία δεν χρησιμοποιεί μένει στον αέρα με σταθερό όνομα (μιας επόμενης '
      'ταινίας, αλλιώς τη γλώσσα της αίθουσας και έναν ρόλο, όπως EL - DUB) και παίζει ήσυχη μουσική με τη φωνή του καναλιού κάθε 20 δευτερόλεπτα, '
      'κατά τις ταινίες και ανάμεσά τους, ώστε το προσωπικό να ρυθμίζει ακουστικά οποιαδήποτε στιγμή. Ποτέ στα ηχεία της αίθουσας. '
      'Ανενεργό: τα κανάλια αυτά μένουν σιωπηλά.';
  @override
  String get displayRate => 'Η συχνότητα της οθόνης του προβολέα ακολουθεί κάθε ταινία';
  @override
  String get displayRateHint => 'Πριν από κάθε ταινία (ποτέ κατά τη διάρκειά της) η οθόνη του προβολέα πηγαίνει στη συχνότητα της '
      'ταινίας: 25 fps στα 50 Hz, 24 στα 24 (ή 48), 23,976 στα 23,976, 29,97 και 30 στα 59,94 ή 60. Ο προβολέας δείχνει μαύρο για 1 '
      'έως 3 δευτ. όσο προσαρμόζεται. Κάρτες και σποτ κάτω από ένα λεπτό παίρνουν τη συχνότητα της επόμενης ταινίας. Στο τέλος '
      'επιστρέφει η συχνότητα της οθόνης. Ανενεργό: το πρόγραμμα δεν την αλλάζει ποτέ.';
  @override
  String get holdingIdents => 'Δοκιμαστικός ήχος στην εικόνα αναμονής';
  @override
  String get holdingIdentsHint => 'Τα κανάλια που χρησιμοποιεί η επόμενη ταινία παίζουν τον δοκιμαστικό τους ήχο και κάτω από την '
      'εικόνα αναμονής. Σταματά για λίγα δευτερόλεπτα κάθε φορά που τα ονόματα της επόμενης ταινίας πηγαίνουν στο Inclusia, που '
      'θέλει ησυχία. Ποτέ στα ηχεία της αίθουσας. Ανενεργό: η εικόνα αναμονής είναι σιωπηλή.';
  @override
  String get quietRestart => 'Τα ονόματα μπορούν να επανεκκινούν όλες τις μεταδόσεις ανάμεσα στις ταινίες';
  @override
  String get quietRestartHint => 'Όταν το προφίλ του Inclusia διαφέρει σε περισσότερα από τα ονόματα, τα ονόματα της επόμενης '
      'ταινίας πηγαίνουν και πάλι ανάμεσα στις ταινίες, αλλά μόνο χωρίς ταινία φορτωμένη ή σε αναπαραγωγή και χωρίς ήχο στο USB του '
      'Inclusia: όλες οι μεταδόσεις ξεκινούν ξανά για λίγα δευτερόλεπτα. Ανενεργό: περιμένουν (εφαρμόστε τα με το χέρι στα Προφίλ).';
  @override
  String get autoNames => 'Τα ονόματα των μεταδόσεων ακολουθούν κάθε ταινία';
  @override
  String get autoNamesHint => 'Ανάμεσα στις ταινίες (ταινία φορτωμένη ή οπλισμένη, τίποτα δεν παίζει), τα ονόματα, οι '
      'πληροφορίες προγράμματος και η γλώσσα των επιβεβαιωμένων εκδοχών της πηγαίνουν στο Inclusia· ξεκινούν ξανά μόνο οι '
      'μεταδόσεις που αλλάζουν, για λίγα δευτερόλεπτα. Ποτέ κατά την ταινία ή στο διάλειμμα.';
  @override
  String get noProfileWrite => 'Να μη γράφεται το προφίλ του Inclusia (πρόβες και δοκιμές)';
  @override
  String get noProfileWriteHint => 'Κλειστό σε προβολή φεστιβάλ. Ανοιχτό: όταν ετοιμάζεται μια ταινία, τα ονόματα, οι πληροφορίες προγράμματος, '
      'οι γλώσσες και το σχέδιο ήχου της δεν στέλνονται στο Inclusia, ώστε μια δοκιμαστική προβολή με αυτή τη διεύθυνση να αφήνει το '
      'προφίλ του Inclusia όπως είναι. Το πρόγραμμα το λέει μία φορά ανά ταινία.';
  @override
  String get laptopEncoder => 'Ο φορητός κωδικοποιεί τις ροές κινητών που δεν μπορεί το Inclusia';
  @override
  String get phoneQuality => 'Ποιότητα ροών κινητών';
  @override
  String get phoneQualityHint => 'Στέλνεται στο Inclusia με το σχέδιο κάθε ταινίας, ανάμεσα στις ταινίες. Αυτόματη: ανάλογα με το '
      'πόσες ροές κωδικοποιεί το ίδιο το Inclusia (128 kbit/s έως 4, 96 έως 6, 64 έως 8· ο φορητός κωδικοποιεί τις δικές του στα 128). '
      'Ένας αριθμός την επιβάλλει σε κάθε ροή κινητών (αίθουσα με λίγο χρόνο Wi-Fi, δοκιμή ακρόασης).';
  @override
  String get phoneQualityAuto => 'Αυτόματη (ανάλογα με τον αριθμό ροών)';
  @override
  String get hubEncodeMax => 'Ροές κινητών που κωδικοποιεί το ίδιο το Inclusia';
  @override
  String get hubEncodeMaxHint => 'Με τον κωδικοποιητή του φορητού ανοιχτό: το Inclusia κωδικοποιεί τόσες ροές κινητών (πρώτα των '
      'μεταδόσεων), ο φορητός τις υπόλοιπες. Χωρίς αυτόν ο player ζητά από το Inclusia να κωδικοποιεί όλες τις ροές της ταινίας (έως 8). '
      'Στέλνεται ανάμεσα στις ταινίες.';
  @override
  String get hubEncodeMaxDefault => 'Του Inclusia (σήμερα 4)';
  @override
  String get laptopEncoderHint => 'Σχέδιο Β: οι ροές κινητών μετά τις τέσσερις του Inclusia έρχονται από αυτόν τον '
      'φορητό, κωδικοποιημένες στα 128 kbit/s από ακριβώς τον ήχο που στέλνει το mpv στην κάρτα USB. Χρειάζεται το '
      'τροποποιημένο mpv με την έξοδο ήχου (tap) και ένα Inclusia που δέχεται ροές από τον φορητό (και το PIN του σε '
      'κλειστό δίκτυο). Αυτόματα: ανοίγει μόνος του, ανάμεσα στις ταινίες, όταν το Inclusia λέει ότι δεν προλαβαίνει (το '
      'φορτίο του, ή μια ροή που περιμένει τον φορητό). Ποτέ: το Inclusia κωδικοποιεί μόνο του όλες τις ροές. Ξεκινά '
      'ανάμεσα στις ταινίες (το mpv μπορεί να ξεκινήσει ξανά μία φορά).';
  @override
  String laptopEncoderMode(LaptopEncoderMode m) => switch (m) {
        LaptopEncoderMode.auto => 'Αυτόματα (όταν το Inclusia δεν προλαβαίνει)',
        LaptopEncoderMode.always => 'Πάντα',
        LaptopEncoderMode.never => 'Ποτέ',
      };
  @override
  String get hallLineHeading => 'Η έξοδος γραμμής της αίθουσας';
  @override
  String get hallLineHint => 'Τα ηχεία της αίθουσας στην έξοδο γραμμής του Inclusia (τον DAC του): με τα ονόματα κάθε ταινίας, ανάμεσα '
      'στις ταινίες, η έξοδος γραμμής παίρνει την εκδοχή της αίθουσας, την πρωτότυπη (USB 1, ή το ζεύγος USB 1+2), '
      'ως στερεοφωνικό ζεύγος ή ένα κανάλι. Μόνο σε Inclusia με έξοδο γραμμής· στη λειτουργία προβολής μόνο σε Inclusia που δέχεται το '
      'σχέδιο ήχου της ταινίας· ποτέ κατά τη διάρκεια μιας ταινίας.';
  // 0.54.0 (P24): the hall's own stereo pair on the 16-channel card
  @override
  String get hallPair => 'Η έξοδος γραμμής της αίθουσας (κάρτα 16 καναλιών)';
  @override
  String hallPairWay(HallPairWay w) => switch (w) {
        HallPairWay.shared => 'Δικό της στερεοφωνικό ζεύγος, USB 1+2, κοινό με το Auracast 1 (15 εκδοχές)',
        HallPairWay.copy => 'Εφεδρικά: δικό της στερεοφωνικό ζεύγος, USB 1+2, και μονοφωνικό αντίγραφο για το Auracast 1 στο USB 3 (14 εκδοχές)',
        HallPairWay.none => 'Η τροφοδοσία του καναλιού 1 του Auracast (μονοφωνικά, USB 1· 16 εκδοχές)',
      };
  @override
  String hallPairDefaultLabel(HallPairWay w, {bool byFilms = false}) =>
      'Προεπιλογή: ${hallPairWay(w)}${byFilms ? ' (οι ταινίες αυτής της προβολής είναι φτιαγμένες γι\' αυτό)' : ''}';
  @override
  String get hallPairHint => 'Το Πρωτότυπο της ταινίας στερεοφωνικά στα USB 1+2 για τα ηχεία της αίθουσας. '
      '${hallPairSharedTested ? '' : 'Ο πάγκος δοκιμών δοκιμάζει το κοινό ζεύγος πριν το χρησιμοποιήσει μια προβολή· μέχρι τότε το αντίγραφο είναι η εφεδρεία. '}'
      'Οι δρομολογήσεις του Inclusia ακολουθούν ανάμεσα στις ταινίες, μόνο εκτός λειτουργίας προβολής: διαλέξτε πριν από τη '
      'λειτουργία προβολής, και επιβεβαιώστε ξανά στο «Ήχος και γλώσσες» τις ταινίες που φτιάχτηκαν για άλλη διάταξη.';
  @override
  String get hallLineFollow => 'Η έξοδος γραμμής ακολουθεί την εκδοχή της αίθουσας κάθε ταινίας';
  @override
  String get hallLineFollowHint => 'Κλειστό: ο player αφήνει την έξοδο γραμμής του Inclusia όπως την έχει το προφίλ του.';
  @override
  String get hallLineMono => 'Μονοφωνική εγκατάσταση ήχου';
  @override
  String get hallLineMonoHint => 'Και οι δύο πλευρές παίζουν τη μίξη του ζεύγους (αριστερό + δεξί στα -6 dB), για αίθουσα με ένα ηχείο ή '
      'μονοφωνικό ενισχυτή.';
  @override
  String get hallLineLevel => 'Στάθμη εξόδου γραμμής';
  @override
  String get hallLineLevelHint => 'Κάτω από την πλήρη κλίμακα του DAC (2,1 V RMS), γράφεται με την εκδοχή της αίθουσας κάθε ταινίας.';
  @override
  String get hallLineLevelBuild => 'Του Inclusia (-6 dB)';
  @override
  String get namesHeading => 'Ονόματα μεταδόσεων';
  @override
  String get namesHint => 'Το όνομα μετάδοσης κάθε εκδοχής είναι ο κωδικός της γλώσσας της και ο ρόλος της (EL - ORIG, EN - DUB, '
      'EL - AD· μια πρωτότυπη χωρίς γλώσσα: ORIG) και οι πληροφορίες προγράμματος η γλώσσα και ο ρόλος της σε εκείνη τη '
      'γλώσσα (English · original, Ελληνικά · ακουστική περιγραφή)· μια ταινία μπορεί να κρατήσει δικά της ονόματα στο '
      '«Ήχος και γλώσσες».';
  @override
  String get venue => 'Χώρος (δεν μπαίνει στα ονόματα μετάδοσης από την 0.54.2)';
  @override
  String get venueHint => 'Μένει για παλιότερα αρχεία προβολής: τα ονόματα είναι ο κωδικός της γλώσσας και ο ρόλος (EL - ORIG), '
      'χωρίς λέξη χώρου.';
  @override
  String get festivalLanguage => 'Γλώσσα του φεστιβάλ';
  @override
  String get festivalLanguageHint => 'Οι λέξεις των πληροφοριών προγράμματος για γλώσσα χωρίς δικές της λέξεις (ιαπωνικά '
      'σε ελληνικό φεστιβάλ: Ιαπωνικά · μεταγλώττιση).';
  @override
  String get festivalLanguageDefault => 'Η προεπιλογή των κανόνων (ελληνικά)';
  @override
  String festivalLanguageName(String code) => switch (code) {
        'ell' => 'Ελληνικά',
        'eng' => 'Αγγλικά',
        'spa' => 'Ισπανικά',
        'fra' => 'Γαλλικά',
        'deu' => 'Γερμανικά',
        'ita' => 'Ιταλικά',
        'por' => 'Πορτογαλικά',
        _ => code,
      };
  @override
  String get pinHeading => 'ΤΟ PIN ΤΟΥ INCLUSIA';
  @override
  String get pinGiven => 'Δόθηκε σε αυτή την εκτέλεση: οι αλλαγές από τον φορητό το χρησιμοποιούν. Δεν γράφεται ποτέ στον δίσκο.';
  @override
  String get pinNotGiven => 'Δεν δόθηκε: το πρόγραμμα το ζητά όταν το χρειάζεται το Inclusia και δεν το γράφει ποτέ στον δίσκο.';
  @override
  String get forgetPin => 'Ξέχνα το PIN';
  @override
  String get forgetPinTip => 'Αμέσως: η επόμενη αλλαγή που το χρειάζεται το ζητά ξανά';
  @override
  String get pinForgotten => 'Ξεχάστηκε: η επόμενη αλλαγή που το χρειάζεται το ζητά ξανά.';
  @override
  String get lightsHeading => 'Φώτα';
  @override
  String get lightsLater => 'Αργότερα: τα φώτα της αίθουσας από το Inclusia (ADR-0018, πρόταση) περιμένουν την απόφαση του '
      'ιδιοκτήτη. Δεν υπάρχει ακόμη τίποτα να ρυθμιστεί.';

  // ---- Playback ---------------------------------------------------------------------------------

  @override
  String get newFilmsHeading => 'Νέες ταινίες';
  @override
  String get newFilmsEnd => 'Οι νέες ταινίες τελειώνουν με';
  @override
  String get newFilmsEndHint => 'Οι ταινίες που μπαίνουν στη λίστα (Insert, σύρσιμο). Κάθε στοιχείο κρατά τη δική του ενέργεια τέλους.';
  @override
  String get autoPlayHeading => 'Αυτόματη αναπαραγωγή όλων';
  @override
  String get autoPlayHint => 'Κάθε ταινία και μετά η επόμενη, εκτός από το τελευταίο στοιχείο και μια ταινία πριν από '
      'προγραμματισμένη έναρξη. Αλλάζει την ανοιχτή προβολή αμέσως, όχι με την Αποθήκευση· το Ctrl+Z το αναιρεί.';
  @override
  String get splitHeading => 'Μια ταινία σε δύο μέρη (SPLIT HERE)';
  @override
  String get splitHint => 'Οι αρχικές τιμές του παραθύρου του χωρισμού· κάθε χωρισμός μπορεί να τις αλλάξει.';
  @override
  String get intermissionHeading => 'Ένα νέο διάλειμμα';
  @override
  String get intermissionHint => 'Το κουμπί Διάλειμμα της λίστας, το SPLIT HERE και το INTERMISSION NOW ξεκινούν με αυτές.';

  // ---- Show day ---------------------------------------------------------------------------------

  @override
  String get timeZoneHeading => 'Ζώνη ώρας';
  @override
  String timeZoneLine(String zone) => '$zone: η ώρα του φεστιβάλ. Οι προγραμματισμένες εκκινήσεις και η ημέρα προβολής τη '
      'χρησιμοποιούν όποια κι αν είναι η ζώνη του φορητού· ο έλεγχος από κάτω λέει αν και ο φορητός είναι σε αυτήν.';
  @override
  String get timedHeading => 'Προγραμματισμένες εκκινήσεις';
  @override
  String get checksHeading => 'Έλεγχοι πριν από την προβολή';
  @override
  String get reportHeading => 'Η αναφορά της ημέρας';
  @override
  String get reportHint => 'Η αναφορά κάθε ημέρας προβολών (show-ΕΕΕΕ-ΜΜ-ΗΗ.html δίπλα στο ημερολόγιο, όταν κλείνει το πρόγραμμα ή '
      'με το «Γράψιμο και άνοιγμα της αναφοράς της προβολής») γράφει στην κεφαλίδα της πού έγινε. Διαλέξτε τι γράφει, για να δίνετε μια αναφορά χωρίς '
      'το όνομα του φορητού.';
  @override
  String reportOriginLabel(ReportOrigin o) => switch (o) {
        ReportOrigin.computer => 'Το όνομα υπολογιστή του φορητού (όπως πριν)',
        ReportOrigin.venue => 'Το όνομα του χώρου (ο χώρος της προβολής)',
        ReportOrigin.name => 'Ένα όνομα που γράφετε (του φεστιβάλ)',
        ReportOrigin.none => 'Τίποτα',
      };
  @override
  String get reportNameLabel => 'Το όνομα στην κεφαλίδα';
  @override
  String get reportNameHint => 'Για παράδειγμα: EcoFrames 2026, Cine Aegli. Κενό = τίποτα.';
  @override
  String get runChecks => 'Εκτέλεση των ελέγχων';
  @override
  String get openChecks => 'Άνοιγμα των ελέγχων';
  @override
  String get checksNotRun => 'Δεν έχουν εκτελεστεί ακόμη.';

  // ---- Folders and files ------------------------------------------------------------------------

  @override
  String get stateFolder => 'Ο φάκελος κατάστασης';
  @override
  String get stateFolderHint => 'Οι ρυθμίσεις του φορητού, τα ημερολόγια, οι εισαγμένες εμφανίσεις, η λίστα μουσικής και οι '
      'προσωρινές μνήμες. Σταθερός: τα τοπικά δεδομένα εφαρμογών του χρήστη.';
  @override
  String get logsFolder => 'Ημερολόγια και αναφορές';
  @override
  String get logsFolderHint => 'show-YYYY-MM-DD.jsonl (το ημερολόγιο της προβολής) και η αναφορά του (.html και .csv, '
      'Ctrl+R) δίπλα δίπλα.';
  @override
  String get showFile => 'Το αρχείο προβολής';
  @override
  String get showFileNone => 'κανένα ανοιχτό';
  @override
  String get musicList => 'Η λίστα σταθμών (Ραδιόφωνο / Μουσική)';
  @override
  String get musicListHint => 'Κάθε καταχώριση χρειάζεται την άδειά της· η Ανανέωση στο πάνελ τη διαβάζει ξανά.';
  @override
  String get openFolder => 'Άνοιγμα φακέλου';
  @override
  String get editFile => 'Επεξεργασία';

  // ---- Keyboard ---------------------------------------------------------------------------------

  @override
  String get keySearch => 'Αναζήτηση στα πλήκτρα';
  @override
  String get keySearchHint => 'ένα πλήκτρο (Ctrl+E) ή αυτό που κάνει (blackout)';
  @override
  String get keyNoMatch => 'Κανένα πλήκτρο δεν ταιριάζει.';
  @override
  String keyCount(int n, int of) => n == of ? '$of πλήκτρα' : '$n από $of πλήκτρα';
  @override
  String get keyColumn => 'Πλήκτρο';
  @override
  String get keyWhat => 'Τι κάνει';
}
