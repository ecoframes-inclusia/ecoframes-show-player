// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The words of the festival's voice in Greek (0.21.0, P11j): every member of [VoiceText] (the test
/// checks it). The glossary of the design notes of the player "Languages": μετάδοση (broadcast), το ηχείο του
/// κιτ, η εικόνα αναμονής, προγραμματισμένη έναρξη, διάλειμμα.
library;

import 'package:player_core/player_core.dart';

import 'voice_strings.dart';

class VoiceTextEl extends VoiceText {
  const VoiceTextEl();

  @override
  String get headerOn => 'ΠΑΙΖΕΙ';
  @override
  String get nothing => 'Δεν παίζει τίποτα. Οι ανακοινώσεις παίζουν στην εικόνα αναμονής, στο διάλειμμα και πριν από την πρώτη ταινία, ποτέ πάνω από ταινία.';
  @override
  String get stop => 'Διακοπή';
  @override
  String get stopTip => 'Η ανακοίνωση σταματά αμέσως (η μουσική ξανανεβαίνει· μια οπλισμένη ταινία οπλίζεται ξανά)';

  @override
  String playing(AnnouncementView v, String name) {
    final a = v.announcement;
    final i = a.lines.indexOf(v.lineNow ?? '');
    return [
      'ΑΝΑΚΟΙΝΩΣΗ: $name',
      if (a.lines.length > 1 && i >= 0) 'φράση ${i + 1} από ${a.lines.length}',
      if (v.ducking) 'πάνω από τη μουσική',
      if (v.rearmIndex != null) 'η οπλισμένη ταινία περιμένει',
      if (a.auto) 'αυτόματη',
    ].join(' · ');
  }

  @override
  String chip(String line) => 'ΑΝΑΚΟΙΝΩΣΗ: $line';

  @override
  String get hallHeading => 'Το ηχείο του Inclusia';
  @override
  String hallChoice(HallVoice h) => switch (h) {
        HallVoice.el => 'Ελληνικά',
        HallVoice.en => 'Αγγλικά',
        HallVoice.elThenEn => 'Ελληνικά, μετά αγγλικά',
      };
  @override
  String hallChoiceTip(HallVoice h) => switch (h) {
        HallVoice.el => 'Το κανάλι που παίζει το ηχείο του Inclusia (η αίθουσα) ακούει την ελληνική φράση',
        HallVoice.en => 'Το κανάλι που παίζει το ηχείο του Inclusia (η αίθουσα) ακούει την αγγλική φράση',
        HallVoice.elThenEn => 'Το κανάλι που παίζει το ηχείο του Inclusia (η αίθουσα) ακούει την ελληνική φράση και μετά την αγγλική',
      };

  @override
  String hallLine(Set<int> channels, List<ChannelName> names) {
    if (names.isNotEmpty && names.first.detail == 'Hall output') {
      return channels.length == 1
          ? 'Χωρίς Inclusia: το κεντρικό ηχείο της εξόδου της αίθουσας λέει την επιλογή πάνω (η μουσική εμπρός αριστερά και δεξιά).'
          : 'Χωρίς Inclusia: η έξοδος της αίθουσας λέει την επιλογή πάνω και στις δύο πλευρές.';
    }
    if (channels.isEmpty) {
      return 'Το ηχείο του Inclusia δεν παίζει κανάλι τώρα (η τοπική ακρόαση κλειστή, ή το Inclusia δεν ακούγεται): μόνο οι μεταδόσεις ακούν '
          'τις ανακοινώσεις, η καθεμία στη γλώσσα της.';
    }
    final which = [
      for (final c in channels.toList()..sort())
        'USB ${c + 1}${c < names.length ? ' (${names[c].name})' : ''}',
    ].join(' + ');
    return 'Το ηχείο του Inclusia παίζει το $which: αυτό το κανάλι ακούει την επιλογή από πάνω (και η μετάδοσή του).';
  }

  @override
  String get routingLine => 'Κάθε μετάδοση ακούει τη φράση την ίδια στιγμή στη γλώσσα της: ελληνικά στις ελληνικές μεταδόσεις, '
      'αγγλικά στην πρωτότυπη έκδοση και στις άλλες. Οι λεζάντες δείχνουν και τις δύο στον προβολέα.';
  @override
  String get enMissing => 'Τα αγγλικά δεν έχουν ηχογραφηθεί ακόμη: οι μεταδόσεις που θα άκουγαν αγγλικά ακούν την ελληνική φράση· '
      'οι λεζάντες δείχνουν και τις δύο. Οι αγγλικές φράσεις έρχονται σε επόμενη έκδοση (μία εντολή: app-player\\tools\\voice_assets.ps1).';
  @override
  String get enMissingShort => 'Τα αγγλικά δεν έχουν ηχογραφηθεί: οι αγγλικές μεταδόσεις ακούν ελληνικά.';
  @override
  String get elMissing => 'Τα ελληνικά δεν έχουν ηχογραφηθεί: οι ελληνικές μεταδόσεις ακούν την αγγλική φράση.';
  @override
  String get noVoice => 'Δεν βρέθηκαν ηχογραφημένες φράσεις με την εφαρμογή (assets\\voice): οι ανακοινώσεις δεν μπορούν να παίξουν.';
  @override
  String get noCard => 'Ο ήχος αυτής της εκτέλεσης δεν πηγαίνει πουθενά (πρόβα, ή η έξοδος ήχου της προβολής είναι none): '
      'δεν ακούγεται πουθενά· οι λεζάντες φαίνονται κανονικά.';

  @override
  String autoLine(AnnouncementsConfig c) => 'Αυτόματες: πριν από προγραμματισμένες ενάρξεις ${c.beforeStart ? 'ΝΑΙ' : 'όχι'} · '
      'στα διαλείμματα ${c.intermission ? 'ΝΑΙ' : 'όχι'} · μετά την τελευταία ταινία ${c.end ? 'ΝΑΙ' : 'όχι'} '
      '(Ρυθμίσεις, Ctrl+,: Ημέρα προβολής και Αναπαραγωγή)';

  @override
  String groupName(VoiceGroup g) => switch (g) {
        VoiceGroup.beforeShow => 'Πριν από την προβολή',
        VoiceGroup.intermission => 'Διάλειμμα',
        VoiceGroup.end => 'Τέλος',
        VoiceGroup.technical => 'Τεχνικά',
        VoiceGroup.tests => 'Δοκιμές',
        VoiceGroup.soundCheck => 'Έλεγχος ήχου',
        VoiceGroup.ident => 'Ταυτότητα καναλιών',
      };

  @override
  String sequenceName(String id, int lines) => switch (id) {
        'welcome' => 'Καλωσόρισμα: πώς ακούτε από το κινητό ($lines φράσεις)',
        'goodbye' => 'Αποχαιρετισμός ($lines φράσεις)',
        _ => '$id ($lines φράσεις)',
      };

  @override
  String lineHint(String el, String en) => 'Παίζει σε κάθε μετάδοση: «$el» (ελληνικά) και «$en» (αγγλικά)';
  @override
  String sequenceHint(String name) => 'Παίζει «$name», φράση μετά φράση, κάθε μετάδοση στη γλώσσα της';
  @override
  String playLabel(String text) => 'Αναπαραγωγή: $text';
  @override
  String stopLabel(String text) => 'Διακοπή: $text';

  @override
  String seconds(double s) {
    final r = s.round();
    return r < 60 ? '$r δευτ.' : '${r ~/ 60}:${(r % 60).toString().padLeft(2, '0')}';
  }

  @override
  String get autoHeading => 'Αυτόματες ανακοινώσεις';
  @override
  String get autoHint => 'Η ηχογραφημένη φωνή του φεστιβάλ, μόνη της, κάθε μετάδοση στη γλώσσα της, με λεζάντες. Κλειστές αρχικά· '
      'ανοίγουν ανά προβολή και αποθηκεύονται στο αρχείο προβολής. Ποτέ πάνω από ταινία.';
  @override
  String get autoBeforeStart => 'Πριν από προγραμματισμένες ενάρξεις';
  @override
  String get autoBeforeStartHint => '5 και 2 λεπτά πριν από μια προγραμματισμένη έναρξη, και λίγο πριν από αυτήν («Η προβολή αρχίζει»)· '
      'μια οπλισμένη ταινία βγαίνει για την ανακοίνωση και οπλίζεται ξανά.';
  @override
  String get autoIntermission => 'Στα διαλείμματα';
  @override
  String get autoIntermissionHint => 'Στην αρχή του (με τον χρόνο όταν είναι 15, 10 ή 5 λεπτά), όταν μένουν 15, 10, 5 και 2 λεπτά, '
      'και «Η ταινία συνεχίζεται» πριν οπλιστεί η ταινία πίσω από τη διαφάνεια.';
  @override
  String get autoEnd => 'Μετά την τελευταία ταινία';
  @override
  String get autoEndHint => '«Σας ευχαριστούμε που ήσασταν μαζί μας απόψε» και «Παρακαλούμε πάρτε μαζί σας όλα τα προσωπικά σας '
      'αντικείμενα», λίγα δευτερόλεπτα μετά το τέλος της τελευταίας ταινίας (περιμένει όσο μένει το τελευταίο καρέ).';
  @override
  String get hallSettingHeading => 'Οι ανακοινώσεις στο ηχείο του Inclusia';
  @override
  String get hallSettingHint => 'Τι ακούει από μια ανακοίνωση το κανάλι που παίζει το ηχείο του Inclusia (και στο πάνελ Ανακοινώσεις, Ctrl+Shift+V).';

  @override
  String get identsButton => 'Ταυτότητα καναλιών';
  @override
  String get identsHint => 'Κάθε μετάδοση μαζί λέει τι είναι στη γλώσσα της («Ακούτε την ελληνική έκδοση», μετά «Αν δεν είναι η γλώσσα '
      'σας, επιλέξτε άλλη στην εφαρμογή»), ξανά και ξανά: οι ταξιθέτες και τα κινητά επιβεβαιώνουν κάθε κανάλι';
  @override
  String get identsName => 'Ταυτότητα καναλιών';
  @override
  String get identsWhere => 'όλα τα κανάλια μαζί';

  @override
  String voiceNote(Set<VoiceLang> langs) => langs.contains(VoiceLang.en)
      ? 'Η φωνή είναι η ηχογραφημένη του φεστιβάλ: ελληνικά στην ελληνική μετάδοση, στη γλώσσα της οθόνης στις άλλες· '
          'μπιπ λένε τον αριθμό όπου δεν υπάρχει φωνή.'
      : langs.contains(VoiceLang.el)
          ? 'Η φωνή είναι η ηχογραφημένη του φεστιβάλ: ελληνικά στην ελληνική μετάδοση και όταν η οθόνη είναι στα ελληνικά· τα αγγλικά '
              'δεν έχουν ηχογραφηθεί ακόμη, οπότε στα αγγλικά μιλά η φωνή των Windows (χωρίς αυτήν, μπιπ).'
          : 'Η φωνή είναι των Windows (αγγλικά)· χωρίς φωνή, μπιπ λένε τον αριθμό του καναλιού.';

  @override
  String logLine(Map<String, Object?> l, String name) {
    if (l['type'] == 'announce_auto') {
      return l['played'] == true ? 'Αυτόματη ανακοίνωση: $name' : 'Αυτόματη ανακοίνωση που παραλείφθηκε: $name (${l['reason'] ?? ''})';
    }
    return l['on'] == true ? 'Ανακοίνωση: $name${l['auto'] == true ? ' (αυτόματη)' : ''}' : 'Τέλος ανακοίνωσης (${l['how'] ?? ''})';
  }
}
