// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The venues' words in Greek (0.32.0, P11x): every member of [VenueText] overridden
/// (test/venue_settings_test.dart checks it). Glossary: venue = χώρος, hall = αίθουσα, the laptop's
/// protected settings = οι προστατευμένες ρυθμίσεις του φορητού.
library;

import 'package:player_core/player_core.dart';

import 'venue_strings.dart';

class VenueTextEl extends VenueText {
  const VenueTextEl();

  @override
  String get noLibrary => 'Η βιβλιοθήκη χώρων δεν είναι διαθέσιμη εδώ.';
  @override
  String get thisShowHeading => 'Αυτή η προβολή';
  @override
  String get thisShowHint => 'Η αίθουσα όπου παίζει αυτή η προβολή. Ο χώρος δίνει στην προβολή τον προβολέα, το Inclusia, το T και '
      'τους κανόνες του, όπου το αρχείο προβολής δεν τα ορίζει μόνο του.';
  @override
  String get noVenue => 'Χωρίς χώρο: οι ρυθμίσεις του ίδιου του αρχείου προβολής';
  @override
  String useLabel(String name, String place) => place.isEmpty ? name : '$name  ·  $place';
  @override
  String missing(String id) => 'Η προβολή ορίζει τον χώρο «$id», που αυτός ο φορητός δεν έχει: χρησιμοποιούνται οι ρυθμίσεις του '
      'αρχείου προβολής. Εισαγάγετε το αρχείο του παρακάτω ή διαλέξτε άλλο χώρο.';
  @override
  String gives(String what) => 'Αυτός ο χώρος δίνει: ${what.isEmpty ? 'τίποτα ακόμη (επεξεργαστείτε τον παρακάτω)' : what}.';
  @override
  String get switchAtSave => 'Ο χώρος αλλάζει με την Αποθήκευση· μετά οι έλεγχοι πριν από την προβολή γίνονται ξανά.';
  @override
  String get precedence => 'Ποια τιμή ισχύει: όποια ορίζει το ίδιο το αρχείο προβολής, μετά του χώρου, μετά οι προεπιλογές αυτού '
      'του φορητού. Το αρχείο προβολής δεν ξαναγράφεται ποτέ με τις τιμές του χώρου.';
  @override
  String get libraryHeading => 'Οι χώροι αυτού του φορητού';
  @override
  String libraryHint(String dir) => 'Φυλάσσονται στο $dir (ένα αρχείο ανά χώρο). Οι κωδικοί μένουν στις προστατευμένες ρυθμίσεις '
      'αυτού του φορητού, ποτέ σε αρχείο χώρου. Οι αλλαγές εδώ γίνονται αμέσως.';
  @override
  String get newVenue => 'Νέος χώρος';
  @override
  String get importVenue => 'Εισαγωγή αρχείου χώρου';
  @override
  String get empty => 'Κανένας χώρος ακόμη. Το «Νέος χώρος» φτιάχνει έναν· η Εισαγωγή διαβάζει αρχείο χώρου από άλλον φορητό.';
  @override
  String badFile(String file, String problems) => 'Δεν χρησιμοποιείται: $file ($problems)';
  @override
  String get secretsUnreadable => 'Οι προστατευμένες ρυθμίσεις των χώρων σε αυτόν τον φορητό δεν άνοιξαν (αντίγραφο άλλου χρήστη '
      'των Windows;): πληκτρολογήστε ξανά τους κωδικούς PJLink σε κάθε χώρο.';
  @override
  String givesDisplay(int n) => 'οθόνη $n';
  @override
  String givesLag(int ms) => 'καθυστέρηση προβολέα $ms ms';
  @override
  String givesPjlink(String host) => 'PJLink $host';
  @override
  String givesKit(String url) => 'Inclusia $url';
  @override
  String givesT(int ms) => 'T $ms ms';
  @override
  String givesNames(String word) => 'ονόματα μεταδόσεων «$word ...»';
  @override
  String givesProfile(String name) => 'προφίλ Inclusia «$name»';
  @override
  String givesIntermission(int min) => 'διαλείμματα $min λεπτών';
  @override
  String get givesWalkIn => 'την εικόνα υποδοχής';
  @override
  String get inUse => 'ΑΥΤΗ Η ΠΡΟΒΟΛΗ';
  @override
  String get passwordKept => 'ο κωδικός PJLink φυλάσσεται σε αυτόν τον φορητό';
  @override
  String get edit => 'Επεξεργασία';
  @override
  String get duplicate => 'Αντίγραφο';
  @override
  String get export => 'Εξαγωγή';
  @override
  String get delete => 'Διαγραφή';
  @override
  String saved(String name) => 'Ο χώρος «$name» αποθηκεύτηκε.';
  @override
  String copyName(String name) => '$name (αντίγραφο)';
  @override
  String duplicated(String name) => 'Φτιάχτηκε ο χώρος «$name» (αντίγραφο).';
  @override
  String exported(String name, String path) => 'Ο χώρος «$name» εξήχθη στο $path (χωρίς τον κωδικό του).';
  @override
  String notWritten(String why) => 'Δεν γράφτηκε: $why';
  @override
  String deleteTitle(String name) => 'Διαγραφή του χώρου «$name»;';
  @override
  String deleteBody(String dir) => 'Το αρχείο του μεταφέρεται στο $dir\\deleted (μπορεί να εισαχθεί ξανά από εκεί)· ο κωδικός '
      'του ξεχνιέται. Οι προβολές που τον ορίζουν χρησιμοποιούν τότε τις δικές τους ρυθμίσεις.';
  @override
  String deleted(String name) => 'Ο χώρος «$name» διαγράφηκε.';
  @override
  String get importRefused => 'Αυτό το αρχείο χώρου δεν μπορεί να χρησιμοποιηθεί';
  @override
  String importSame(String name) => 'Ο χώρος «$name» υπάρχει ήδη στη βιβλιοθήκη: τίποτα δεν άλλαξε.';
  @override
  String imported(String name) => 'Ο χώρος «$name» εισήχθη.';
  @override
  String replaced(String name) => 'Ο χώρος «$name» αντικαταστάθηκε από το αρχείο.';
  @override
  String get venueFiles => 'Αρχεία χώρων';

  @override
  String importTitle(String name) => 'Εισαγωγή «$name»: διαφέρει από αυτόν του φορητού';
  @override
  String importLead(String name, int n) => 'Αυτός ο φορητός έχει ήδη τον «$name». ${n == 1 ? 'Διαφέρει 1 ρύθμιση' : 'Διαφέρουν $n ρυθμίσεις'}: '
      'η Αντικατάσταση παίρνει του αρχείου, το «Κράτα και τα δύο» προσθέτει το αρχείο ως άλλον χώρο, η Ακύρωση δεν αλλάζει τίποτα.';
  @override
  String get diffKey => 'Ρύθμιση';
  @override
  String get diffLibrary => 'Σε αυτόν τον φορητό';
  @override
  String get diffFile => 'Στο αρχείο';
  @override
  String get diffNone => '(καμία)';
  @override
  String get importSecrets => 'Το αρχείο έχει κωδικό PJLink: πηγαίνει στις προστατευμένες ρυθμίσεις αυτού του φορητού, όχι στο '
      'αρχείο του χώρου.';
  @override
  String get keepBoth => 'Κράτα και τα δύο';
  @override
  String get replace => 'Αντικατάσταση';

  @override
  String get newTitle => 'Νέος χώρος';
  @override
  String get editTitle => 'Επεξεργασία χώρου';
  @override
  String get saveVenue => 'Αποθήκευση χώρου';
  @override
  String idTaken(String id) => 'id: το «$id» είναι άλλου χώρου· διαλέξτε άλλο';
  @override
  String get hallHeading => 'Η αίθουσα';
  @override
  String get hallHint => 'Ένα όνομα για τον χειριστή, ένα id για τα αρχεία (δεν αλλάζει ποτέ).';
  @override
  String get name => 'Όνομα';
  @override
  String get id => 'Id';
  @override
  String get idHint => 'Πεζά λατινικά, ψηφία, - και _· το αρχείο είναι <id>.venue.json· τα αρχεία προβολής το αναφέρουν';
  @override
  String get place => 'Διεύθυνση ή πόλη';
  @override
  String get notes => 'Σημειώσεις για τον χειριστή';
  @override
  String get projectorHeading => 'Προβολέας';
  @override
  String get display => 'Οθόνη';
  @override
  String get displayHint => '0 = η πρώτη οθόνη· κενό = επιλέγει το πρόγραμμα';
  @override
  String get lag => 'Καθυστέρηση προβολέα (ms)';
  @override
  String get lagHint => 'Η δική του καθυστέρηση εικόνας του προβολέα, 0..500 (τη μετρά η δοκιμή συγχρονισμού)';
  @override
  String get resolution => 'Ανάλυση';
  @override
  String get aspect => 'Αναλογία εικόνας';
  @override
  String get colourMode => 'Λειτουργία χρώματος';
  @override
  String get input => 'Είσοδος';
  @override
  String get passwordHint => 'Φυλάσσεται στις προστατευμένες ρυθμίσεις αυτού του φορητού, ποτέ στο αρχείο χώρου ή προβολής';
  @override
  String get screenHeading => 'Οθόνη προβολής';
  @override
  String get ratio => 'Αναλογία οθόνης';
  @override
  String get ratioHint => 'Εφαρμόζεται: κάθε εικόνα μένει μέσα στην οθόνη (1.85 flat, 2.39 scope, 1.78 16:9)· κενό = όλη η εικόνα του προβολέα';
  @override
  String get masking => 'Μάσκες';
  @override
  String get scopeMode => 'Ταινίες scope';
  @override
  String get soundHeading => 'Ο ήχος της αίθουσας';
  @override
  String get pa => 'Ηχητικό σύστημα';
  @override
  String paName(PaKind k) => switch (k) {
        PaKind.unknown => 'άγνωστο',
        PaKind.analogue => 'αναλογική κονσόλα ή ενισχυτής',
        PaKind.digitalMixer => 'ψηφιακή κονσόλα',
        PaKind.cinemaProcessor => 'επεξεργαστής κινηματογράφου',
        PaKind.kitSpeaker => 'η έξοδος ηχείου του Inclusia',
      };
  @override
  String get gain => 'Στάθμη ήχου της εξόδου αίθουσας (dB)';
  @override
  String get reference => 'Στάθμη αναφοράς';
  @override
  String get referenceHint => 'Τι δίνει τη σωστή ένταση εδώ (π.χ. «κανάλια 3-4 της κονσόλας στο 0 dB, master στο -6»)';
  @override
  String get outputsHeading => 'Φώτα και έλεγχος ήχου';
  @override
  String get outputsHint => 'Πώς θα ελέγχονται τα φώτα και ο επεξεργαστής ήχου αυτής της αίθουσας. Καταγράφεται τώρα· το πρόγραμμα '
      'θα τα ελέγχει σε επόμενη έκδοση: ως τότε γίνονται με το χέρι και οι έλεγχοι πριν από την προβολή λένε «δεν έχει δοκιμαστεί '
      'ακόμη σε αυτή την αίθουσα».';
  @override
  String get lightsVia => 'Φώτα';
  @override
  String lightsName(LightsVia v) => switch (v) {
        LightsVia.none => 'κανένα (διακόπτης τοίχου)',
        LightsVia.prompt => 'με το χέρι, με μήνυμα στην οθόνη',
        LightsVia.oscDesk => 'κονσόλα φωτισμού (OSC)',
        LightsVia.sacn => 'sACN (κανάλια αίθουσας)',
        LightsVia.artnet => 'Art-Net (κανάλια αίθουσας)',
        LightsVia.usbDmx => 'συσκευή USB-DMX',
        LightsVia.shelly => 'λάμπες Shelly',
        LightsVia.homeAssistant => 'Home Assistant',
        LightsVia.hue => 'γέφυρα Hue',
        LightsVia.kit => 'Inclusia (ADR-0018)',
      };
  @override
  String get soundVia => 'Επεξεργαστής ήχου';
  @override
  String soundName(SoundVia v) => switch (v) {
        SoundVia.none => 'κανένας (με το χέρι)',
        SoundVia.companion => 'Bitfocus Companion (OSC)',
        SoundVia.dolbyCp => 'Dolby CP650-950',
        SoundVia.datasat => 'Datasat',
        SoundVia.usl => 'USL JSD-100',
        SoundVia.qsys => 'Q-SYS',
        SoundVia.x32 => 'Behringer X32',
        SoundVia.yamahaRcp => 'Yamaha (RCP)',
      };
  @override
  String get kitHeading => 'Inclusia';
  @override
  String get presentation => 'Προβάδισμα συγχρονισμού T (ms)';
  @override
  String get presentationHint => 'Το T αυτής της αίθουσας ώσπου το Inclusia να αναφέρει το δικό του, 0..2000';
  @override
  String get namesVenue => 'Τα ονόματα μεταδόσεων αρχίζουν με';
  @override
  String get namesVenueHint => 'π.χ. Aegli: «Aegli EL», «Aegli EN»· κενό = η λέξη των κανόνων (Cinema)';
  @override
  String get hubProfile => 'Προφίλ Inclusia';
  @override
  String get hubProfileHint => 'Το προφίλ που περιμένει αυτή η αίθουσα, με το όνομά του· οι έλεγχοι πριν από την προβολή το συγκρίνουν';
  @override
  String cueTargets(List<String> names) => 'στόχοι cue: ${names.join(', ')}';
  @override
  String get houseHeading => 'Κανόνες της αίθουσας';
  @override
  String get intermissionMin => 'Διάλειμμα (λεπτά)';
  @override
  String get intermissionMinHint => 'Η διάρκεια ενός νέου διαλείμματος εδώ (πάνω από τη ρύθμιση του φορητού), 1..120';
  @override
  String get walkIn => 'Εικόνα υποδοχής';
  @override
  String get walkInHint => 'Η εικόνα αναμονής όσο μπαίνει το κοινό (διαδρομή· σχετική = στον φάκελο των χώρων)';
  @override
  String get contactsHeading => 'Επαφές';
  @override
  String get contacts => 'Μία ανά γραμμή';
  @override
  String get contactsHint => 'ρόλος; όνομα; τηλέφωνο; email';
  @override
  String get measuredHeading => 'Μετρήσεις';
  @override
  String get measuredHint => 'Πότε μετρήθηκε κάθε τιμή σε αυτή την αίθουσα (ΕΕΕΕ-ΜΜ-ΗΗ)· μια αλλαγμένη καθυστέρηση ή T παίρνει τη '
      'σημερινή ημερομηνία.';
  @override
  String get measuredLag => 'Καθυστέρηση προβολέα';
  @override
  String get measuredT => 'T';
  @override
  String get measuredLights => 'Φώτα';
  @override
  String get measuredSound => 'Ήχος';

  @override
  String operatorVenue(String name, {required bool found}) => found ? 'Χώρος: $name' : 'Χώρος: $name (όχι σε αυτόν τον φορητό)';

  @override
  String get gainHint => 'Εφαρμόζεται στην έξοδο της αίθουσας (χωρίς Inclusia), -60..20 dB: σε κάθε ήχο. Ποτέ στην κάρτα του Inclusia: '
      'τα κινητά και το Auracast κρατούν τη δική τους ένταση.';
  @override
  String get maskingHint => 'none, fixed, variable, ή ένα σχήμα (σταθερό κάλυμμα σε αυτό): οι εικόνες μένουν μέσα';
  @override
  String get scopeHint => 'Ταινία φαρδύτερη από την οθόνη: letterbox (όλη η εικόνα) ή crop (κομμένα τα πλάγια, όλο το ύψος)';
  @override
  String get aspectHint => 'Η εικόνα του προβολέα: 16:9, 16:10, 17:9, 4:3· κενό = η έξοδος του φορητού';
  @override
  String get inputHint =>
      'Στέλνεται με PJLink όταν ετοιμάζεται μια ταινία ή οπλίζεται μια χρονισμένη έναρξη: 31 (DIGITAL 1, συνήθως HDMI 1) ή HDMI1, VGA, LAN';
  @override
  String inputNow(String? code, String typed) =>
      code == null ? 'το «$typed» δεν είναι είσοδος PJLink: μόνο σημείωση' : 'είσοδος PJLink $code (${PjlinkInput(code).label})';
  @override
  String get noteHint => 'Σημείωση: ρυθμίζεται στον προβολέα με το χέρι';
  @override
  String get values => 'Τιμές';
  @override
  String get fitPreview => 'Πώς κάθονται οι εικόνες στον προβολέα (μια ταινία flat 1.85, μια ταινία scope 2.39)';
  @override
  String get fitFlat => 'flat';
  @override
  String get fitScope => 'scope';
  @override
  String choiceLabel(String field, String v) => switch ((field, v)) {
        ('screen.ratio', '1.85') => '1.85 (flat)',
        ('screen.ratio', '2.39') => '2.39 (scope)',
        ('screen.ratio', '1.78') => '1.78 (16:9)',
        ('screen.ratio', '1.90') => '1.90 (DCI πλήρες)',
        ('screen.ratio', '1.33') => '1.33 (4:3)',
        ('screen.masking', 'none') => 'none (χωρίς κάλυμμα)',
        ('screen.masking', 'fixed') => 'fixed (στο σχήμα της οθόνης)',
        ('screen.masking', 'variable') => 'variable (μετακινείται για κάθε ταινία)',
        ('screen.scope_mode', 'letterbox') => 'letterbox (όλη η εικόνα)',
        ('screen.scope_mode', 'crop') => 'crop (κομμένα τα πλάγια)',
        ('projector.aspect', '') => 'auto (η έξοδος του φορητού)',
        _ => v,
      };
}
