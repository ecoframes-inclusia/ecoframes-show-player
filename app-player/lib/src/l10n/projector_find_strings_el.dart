// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, items 26, 26a, 26b, 27): the projector found by itself, the screen by its name, the profiles and Test
/// each function in Greek: every member of [ProjectorFindText] (the test checks it). The projector's own menu words
/// (Network > PJLink) stay as the projector shows them.
library;

import 'package:player_core/player_core.dart';

import 'projector_find_strings.dart';

class ProjectorFindTextEl extends ProjectorFindText {
  const ProjectorFindTextEl();

  @override
  String get searching => 'Αναζήτηση του προβολέα σε αυτό το δίκτυο...';
  @override
  String get notFound => 'Κανένας προβολέας δεν απάντησε σε αυτό το δίκτυο (PJLink): είναι συνδεδεμένος στο δίκτυο, με ανοιχτό τον έλεγχο δικτύου;';
  @override
  String get fixHead => 'Στον προβολέα, ρυθμίστε:';
  @override
  String get findNow => 'Αναζήτηση τώρα';
  @override
  String get findNowTip => 'Ψάχνει τον προβολέα: αυτόν της προηγούμενης φοράς, μετά την αναζήτηση PJLink, μετά το δίκτυο (ποτέ στη διάρκεια ταινίας)';
  @override
  String get undo => 'Αναίρεση';
  @override
  String get undoTip => 'Επιστρέφει στον προβολέα που χρησιμοποιούνταν πριν (ή σε κανέναν)';
  @override
  String get gotIt => 'Εντάξει';
  @override
  String askTitle(int n) => n == 1 ? 'Απαντά ένας προβολέας: να χρησιμοποιηθεί;' : 'Απαντούν $n προβολείς: ποιος είναι αυτής της αίθουσας;';
  @override
  String get askBody =>
      'Ένας προβολέας χρησιμοποιείται μόνο μετά το δικό σας κλικ. Η Αναγνώριση αναβοσβήνει για λίγο την εικόνα του (σίγαση AV) για να δείτε ποιος είναι.';
  @override
  String get askByScreen => 'Εμφανίζονται μόνο όσοι είναι του ίδιου κατασκευαστή με την οθόνη του προβολέα.';
  @override
  String get identify => 'Αναγνώριση';
  @override
  String get identifyTip => 'Αναβοσβήνει για λίγο την εικόνα αυτού του προβολέα (σίγαση AV και πάλι πίσω)· ποτέ στη διάρκεια ταινίας';
  @override
  String get identifying => 'Αναβοσβήνει...';
  @override
  String get use => 'Χρήση αυτού';
  @override
  String get notNow => 'Όχι τώρα';
  @override
  String get needsPassword => 'ζητά κωδικό: ορίστε τον κωδικό προβολέα της προβολής στις Ρυθμίσεις > Εικόνα και προβολέας';
  @override
  String serial(String s) => 'σειριακός $s';

  @override
  String via(ProjectorVia v) => switch (v) {
        ProjectorVia.show => 'τη διεύθυνση του αρχείου προβολής',
        ProjectorVia.last => 'τη διεύθυνση της προηγούμενης φοράς',
        ProjectorVia.search => 'την αναζήτηση PJLink',
        ProjectorVia.scan => 'αναζήτηση στο δίκτυο',
      };

  @override
  String foundLine(FoundProjector p) =>
      'Προβολέας: ${p.label} στο ${p.address}${p.serial.isEmpty ? '' : ' (σειριακός ${p.serial})'}, βρέθηκε από ${via(p.via)}';
  @override
  String get notActive => 'Η προβολή δεν ελέγχει προβολέα: γράψτε auto (βρίσκεται μόνος του) ή τη διεύθυνσή του.';
  @override
  String get hostHint => 'auto = βρίσκεται μόνος του (PJLink)· ή η διεύθυνση του προβολέα· κενό = χωρίς έλεγχο προβολέα';

  @override
  String get screenLabel => 'Οθόνη του προβολέα (με το όνομά της)';
  @override
  String get screenHint => 'Η επιλογή μιας οθόνης κρατά τον αριθμό και το όνομά της: βρίσκεται και όταν τα Windows αλλάξουν την αρίθμηση.';
  @override
  String get screenNone => 'Δεν έχει επιλεγεί';
  @override
  String get screenUnknownName => 'άγνωστο όνομα';
  @override
  String screenItem(DisplayInfo d) =>
      'Οθόνη ${d.index}: ${d.identity == null || d.identity!.isEmpty ? screenUnknownName : d.identity!.label}${d.primary ? ' (κύρια)' : ''}';
  @override
  String screenRecorded(ScreenIdentity id, int? n) => 'Καταγράφηκε: ${id.label}${n == null ? '' : ', οθόνη $n'}';
  @override
  String get screenRead => 'Ανάγνωση οθονών';

  @override
  String get profilesHeading => 'Προφίλ προβολέων';
  @override
  String get profilesHint => 'Αρχεία δεδομένων που περιγράφουν μοντέλα προβολέων: ένα νέο μοντέλο δεν χρειάζεται νέο Show Player. '
      'Όσα εισάγονται σε αυτόν τον φορητό υπερισχύουν των ενσωματωμένων με το ίδιο id.';
  @override
  String profilesCount(int shipped, int imported) => '$shipped ενσωματωμένα, $imported εισαγμένα σε αυτόν τον φορητό';
  @override
  String profileInUse(ProjectorProfile? p) => p == null
      ? 'Κανένα προφίλ δεν ταιριάζει ακόμη στον προβολέα'
      : 'Προφίλ σε χρήση: ${p.label} (${p.tested ? 'δοκιμασμένο' : 'δεν έχει δοκιμαστεί ακόμη σε πραγματικό προβολέα'})';
  @override
  String get importButton => 'Εισαγωγή...';
  @override
  String get importTip => 'Εισάγει ένα πακέτο προβολέων (αρχείο JSON με ένα ή περισσότερα προφίλ): μένει σε αυτόν τον φορητό, χωρίς ίντερνετ';
  @override
  String imported(List<String> ids) => 'Εισήχθησαν: ${ids.join(', ')}';
  @override
  String get importedNothing => 'Δεν εισήχθη τίποτα: το αρχείο δεν έχει προφίλ που να διαβάζεται';
  @override
  String get problemsHead => 'Παραλείφθηκαν (πρόβλημα στο αρχείο):';
  @override
  String problemLine(ProfileProblem p, String msg) => '${p.file}${p.line > 0 ? ', γραμμή ${p.line}' : ''}: $msg';

  @override
  String get testHeading => 'Δοκιμή κάθε λειτουργίας';
  @override
  String get testHint => 'Δοκιμάζει κάθε λειτουργία του προφίλ στον συνδεδεμένο προβολέα: τις ερωτήσεις, μετά σίγαση και επαναφορά, '
      'το κλείστρο, την είσοδο που ήδη δείχνει. Τροφοδοσία και φακός μόνο όταν επιλεγούν. Αποθηκεύεται μια σύντομη αναφορά για κοινοποίηση.';
  @override
  String get testButton => 'Δοκιμή κάθε λειτουργίας';
  @override
  String get testRunning => 'Δοκιμή...';
  @override
  String get includePower => 'Και σβήσιμο και άναμμα (αρκετά λεπτά)';
  @override
  String get includeLens => 'Και μνήμη φακού 1 (μετακινεί τον φακό)';
  @override
  String testSummary(int ok, int n) => '$ok από $n λειτουργίες απάντησαν όπως αναμενόταν';
  @override
  String reportSaved(String path) => 'Η αναφορά αποθηκεύτηκε: $path';
  @override
  String get notChecked => 'η εντολή δεν έχει ελεγχθεί με το έγγραφο του κατασκευαστή';

  @override
  String outcome(FunctionOutcome o) => switch (o) {
        FunctionOutcome.ok => 'OK',
        FunctionOutcome.error => 'σφάλμα',
        FunctionOutcome.unexpected => 'απρόσμενη απάντηση',
        FunctionOutcome.failed => 'καμία απάντηση',
        FunctionOutcome.unsupported => 'όχι σε αυτό το μοντέλο',
        FunctionOutcome.skipped => 'παραλείφθηκε',
      };

  @override
  String function(String f) => switch (f) {
        'model' => 'Μοντέλο',
        'serial' => 'Σειριακός αριθμός',
        'power.state' => 'Κατάσταση τροφοδοσίας',
        'input.state' => 'Είσοδος που δείχνει',
        'mute.state' => 'Κατάσταση σίγασης',
        'shutter.state' => 'Κατάσταση κλείστρου',
        'hours.light' => 'Ώρες φωτεινής πηγής',
        'errors' => 'Σφάλματα',
        'temperature' => 'Θερμοκρασία',
        'status' => 'Κατάσταση',
        'mute.av.on' => 'Σίγαση AV',
        'mute.av.off' => 'Τέλος σίγασης AV',
        'mute.picture.on' => 'Σίγαση εικόνας',
        'mute.picture.off' => 'Τέλος σίγασης εικόνας',
        'mute.sound.on' => 'Σίγαση ήχου',
        'mute.sound.off' => 'Τέλος σίγασης ήχου',
        'shutter.close' => 'Κλείσιμο κλείστρου',
        'shutter.open' => 'Άνοιγμα κλείστρου',
        'input.select' => 'Επιλογή εισόδου',
        'lens.memory' => 'Μνήμη φακού',
        'power.off' => 'Σβήσιμο',
        'power.on' => 'Άναμμα',
        _ => f,
      };
}
