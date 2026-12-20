// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Spoken subtitles made by the laptop (0.56.0) in Greek: every member of [SpokenText].
library;

import 'package:player_core/player_core.dart';

import 'spoken_strings.dart';

/// The reasons of [spokenWhyWords] in Greek.
String spokenWhyEl(String why) => switch (why) {
      'no_key' => 'δεν υπάρχει κλειδί στις Ρυθμίσεις',
      'bad_key' => 'η υπηρεσία δεν δέχτηκε το κλειδί',
      'offline' => 'δεν υπήρχε σύνδεση στο διαδίκτυο',
      'quota' => 'η υπηρεσία έφτασε το όριό της',
      'limit' => 'το μηνιαίο όριο εξαντλήθηκε',
      'engine' => 'η φωνή του φορητού απέτυχε',
      'http' => 'η υπηρεσία απάντησε με σφάλμα',
      'too_long' => 'μια γραμμή είναι πολύ μεγάλη για την υπηρεσία',
      'not_live' => 'η ταινία δεν παίζει τις δικές της εκδοχές (Ήχος και γλώσσες)',
      'no_phones' => 'η διάταξη USB της προβολής δεν έχει θέσεις μόνο για κινητά',
      'full' => 'όλες οι θέσεις μόνο για κινητά είναι πιασμένες',
      'audio_files' => 'η ταινία παίζει ήδη επιπλέον αρχεία ήχου',
      'no_text' => 'δεν υπάρχει αρχείο ανάγνωσης ούτε υπότιτλοι στη γλώσσα',
      'probe' => 'η ταινία δεν διαβάστηκε',
      'disk' => 'το κομμάτι δεν γράφτηκε στον δίσκο',
      'cancelled' => 'σταμάτησε',
      'off' => 'είναι κλειστό στις Ρυθμίσεις',
      'no_voice' => 'η φωνή του φορητού δεν είναι εγκατεστημένη',
      _ => why,
    };

class SpokenTextEl extends SpokenText {
  const SpokenTextEl();

  @override
  String get button => 'Εκφωνημένοι υπότιτλοι...';
  @override
  String get buttonTip => 'Μια φωνή διαβάζει τους υπότιτλους ως μία ακόμη εκδοχή κάθε ταινίας για τα κινητά (EL - SUB), φτιαγμένη από αυτόν τον φορητό';
  @override
  String get title => 'Εκφωνημένοι υπότιτλοι';
  @override
  String get intro => 'Πριν από την προβολή, ο φορητός βάζει μια φωνή να διαβάσει τους υπότιτλους κάθε ταινίας (το αρχείο ανάγνωσης της '
      'Describa με τις φωνές του, αλλιώς τους υπότιτλους στη γλώσσα) και παίζει το αποτέλεσμα ως μία ακόμη εκδοχή μόνο στα κινητά: EL - SUB. '
      'Φτιάχνεται στο παρασκήνιο, ποτέ όσο είναι φορτωμένη ταινία, και φυλάγεται για τις επόμενες προβολές. Χωρίς αυτό η ταινία παίζει όπως πριν.';
  @override
  String get on => 'Εκφωνημένοι υπότιτλοι για τις ταινίες της ανοιχτής προβολής';
  @override
  String get provider => 'Φωνή';
  @override
  String providerName(String p) => switch (p) {
        'supertonic' => 'Supertonic σε αυτόν τον φορητό (χωρίς διαδίκτυο, δωρεάν)',
        'google' => 'Google Cloud, Chirp 3: HD (λογαριασμός και κλειδί)',
        'azure' => 'Microsoft Azure Speech (λογαριασμός και κλειδί)',
        _ => 'Καμία επιλογή',
      };
  @override
  String get language => 'Γλώσσα ανάγνωσης';
  @override
  String get language2 => 'Δεύτερη γλώσσα';
  @override
  String get language2None => 'Καμία';
  @override
  String get language2Help => 'Μία ακόμη εκδοχή μόνο στα κινητά (δική της θέση), με την ίδια μίξη με την πρώτη. Διαβάζεται μόνο από το αρχείο ανάγνωσης του Describa (<ταινία>.<γλώσσα>.reader.srt): οι γραμμές προς εκφώνηση.';
  @override
  String get steps => 'Ποιότητα (βήματα)';
  @override
  String stepsName(int n) => n == 16 ? '$n (η καλύτερη, προεπιλογή)' : n < 16 ? '$n (πιο γρήγορα)' : '$n (πιο αργά)';
  @override
  String get threads => 'Νήματα επεξεργαστή';
  @override
  String get notInstalled => 'Η φωνή του φορητού δεν είναι εγκατεστημένη με αυτό το πρόγραμμα (data\\tts).';
  @override
  String get installed => 'Η φωνή του φορητού είναι εγκατεστημένη.';
  @override
  String get key => 'Κλειδί';
  @override
  String get keyHint => 'Γράφεται μόνο εδώ· μένει σε αυτόν τον φορητό, ποτέ σε αρχεία προβολής, καταγραφές ή εξαγωγές';
  @override
  String get keyFile => 'Ή ένα αρχείο κλειδιού';
  @override
  String get keyFileHint => r'C:\Users\...\google-tts-key.txt: το κλειδί διαβάζεται από εκεί σε κάθε αίτηση, ποτέ δεν αντιγράφεται';
  @override
  String keyFileState(String path, bool found) => 'Αρχείο κλειδιού: $path (${found ? 'βρέθηκε' : 'δεν βρέθηκε'})';
  @override
  String get region => 'Περιοχή (Azure)';
  @override
  String get regionHint => 'westeurope';
  @override
  String get allowance => 'Μηνιαίο όριο (χαρακτήρες)';
  @override
  String sent(int n, int of) => 'Στάλθηκαν αυτόν τον μήνα: $n από $of χαρακτήρες';
  @override
  String get nearLimit => 'Πάνω από το 80 % του ορίου: οι αιτήσεις σταματούν στο όριο.';
  @override
  String get privacy => 'Ιδιωτικότητα: το κείμενο των υποτίτλων στέλνεται σε αυτή την εταιρεία όσο ετοιμάζονται οι ταινίες (όχι κατά την προβολή).';
  @override
  String get credit => 'Supertonic, Copyright (c) 2025 Supertone Inc. (άδεια Open RAIL-M). Οι φωνές είναι συνθετικές.';
  @override
  String get voices => 'Φωνές';
  @override
  String get voicesHint => 'Το αρχείο φωνών της Describa δίνει σε κάθε ομιλητή μια θέση· εδώ κάθε θέση παίρνει μια φωνή. N: ομιλητές που '
      'το αρχείο δεν γνωρίζει. Αφηγητής: κενό = η θέση του ίδιου του αφηγητή.';
  @override
  String slotName(String slot) => switch (slot) { 'N' => 'N (ουδέτερη)', 'narrator' => 'Αφηγητής', _ => slot };
  @override
  String get ownSlot => 'Η θέση του αφηγητή';
  @override
  String get listen => 'Ακρόαση';
  @override
  String sampleProblem(String why) => switch (why) {
        'film' => 'Όχι όσο είναι φορτωμένη ταινία.',
        'no_key' => 'Αποθηκεύστε πρώτα το κλειδί.',
        'no_voice' => 'Η φωνή του φορητού δεν είναι εγκατεστημένη.',
        'limit' => 'Το μηνιαίο όριο εξαντλήθηκε.',
        'no_player' => 'Δεν βρέθηκε πρόγραμμα αναπαραγωγής για το δείγμα.',
        _ => 'Χωρίς δείγμα: ${spokenWhyEl(why)}.',
      };
  @override
  String get save => 'Αποθήκευση';
  @override
  String get close => 'Κλείσιμο';
  @override
  String get prepareNow => 'Ετοιμασία τώρα';
  @override
  String get notWhileFilm => 'Όχι όσο είναι φορτωμένη ταινία.';
  @override
  String working(String film, int done, int total) => 'Ετοιμάζεται: $film, $done από $total γραμμές';
  @override
  String get paused => 'Σε παύση όσο είναι φορτωμένη ταινία.';
  @override
  String about(int minutes) => minutes < 1 ? 'απομένει λιγότερο από ένα λεπτό' : 'απομένουν περίπου $minutes λεπτά';
  @override
  String get films => 'Ταινίες';
  @override
  String statusLine(SpokenStatus s) {
    final v = s.version;
    if (v != null) {
      final d = v.track.delay;
      return 'έτοιμο: ${v.name} στο USB ${v.place.usb}, ${v.track.lines} γραμμές, ${v.track.characters} χαρακτήρες'
          '${d.source.isEmpty ? '' : '· ${delayWords(d)}'}';
    }
    if (s.progress != null) return 'ετοιμάζεται (${(s.progress! * 100).round()} %)';
    return 'δεν είναι έτοιμο: ${spokenWhyEl(s.why ?? '')}';
  }

  @override
  String get level => 'Ένταση';
  @override
  String levelName(double lufs) => lufs == spokenTargetLufs
      ? '${lufs.round()} LUFS (προεπιλογή)'
      : '${lufs.round()} LUFS (${lufs < spokenTargetLufs ? 'πιο χαμηλά' : 'πιο δυνατά'})';
  @override
  String get speed => 'Ταχύτητα';
  @override
  String speedName(double r) =>
      r == spokenBaseRate ? '${r.toStringAsFixed(1).replaceAll('.', ',')}x (προεπιλογή)' : '${r.toStringAsFixed(1).replaceAll('.', ',')}x';
  @override
  String get under => 'Πρωτότυπος ήχος κάτω από τη φωνή';
  @override
  String get underLevel => 'Η έντασή του';
  @override
  String underName(String u) => switch (u) {
        'low' => 'χαμηλά (16 dB κάτω από την ταινία)',
        _ => 'μέτρια (10 dB κάτω από την ταινία, προεπιλογή)',
      };
  @override
  String get nextFilm => 'Μια αλλαγή εδώ ισχύει από την επόμενη ταινία που φορτώνεται, ποτέ για την ταινία που παίζει.';
  @override
  String get soundHint => 'Μια μεγάλη φράση διαβάζεται πιο γρήγορα, έως 1,4x. Ο πρωτότυπος ήχος της ταινίας παίζει κάτω από τη φωνή '
      'μόνο στην εκφωνημένη εκδοχή, πιο χαμηλά όσο μιλά η φωνή· η αίθουσα και οι άλλες εκδοχές δεν αλλάζουν ποτέ. Νέα ένταση ή '
      'ταχύτητα φτιάχνει ξανά τα εκφωνημένα κομμάτια των ταινιών· μια φράση που υπάρχει ήδη επιταχύνεται σε αυτόν τον φορητό, '
      'έτσι η Google ρωτιέται μόνο για νέες φράσεις.';
  @override
  String get delay => 'Καθυστέρηση ανάγνωσης';
  @override
  String get delayAuto => 'Αυτόματη: μετριέται σε κάθε ταινία (προεπιλογή)';
  @override
  String delayValue(int c) => c == 0 ? '0,00 δευτ.' : '${c > 0 ? '+' : '-'}${_dec(c)} δευτ.';
  @override
  String delaySpoken(int c) =>
      c == 0 ? 'στους χρόνους των υποτίτλων' : '${_dec(c)} δευτερόλεπτα ${c > 0 ? 'μετά τους' : 'πριν από τους'} υπότιτλους';
  @override
  String get delayHint => 'Ο υπότιτλος εμφανίζεται λίγο πριν μιλήσει ο ομιλητής· η φωνή ξεκινά τόσο μετά από αυτόν. Η αυτόματη τιμή '
      'μετριέται στον διάλογο κάθε ταινίας (0,00 έως 1,00 δευτ.· 0,35 δευτ. όταν η ομιλία της ταινίας δεν μπορεί να ταιριάξει). '
      'Οι υπότιτλοι στην οθόνη δεν μετακινούνται.';
  @override
  String delayWords(ReadingDelay d) => readingDelayWordsEl(d);
}

/// [c] hundredths of a second with the Greek decimal comma: "0,35".
String _dec(int c) => (c.abs() / 100).toStringAsFixed(2).replaceAll('.', ',');

/// [readingDelayWords] in Greek (Settings' list of films, the pre-show row).
String readingDelayWordsEl(ReadingDelay d) => readingDelayWordsElOf(d.delayS, d.source, d.why);

/// The same from the pre-show row's arguments.
String readingDelayWordsElOf(double delayS, String source, String? why) {
  final c = (delayS * 100).round();
  final when = c == 0
      ? 'διαβάζει στους χρόνους των υποτίτλων'
      : c > 0
          ? 'διαβάζει ${_dec(c)} δευτ. μετά τους υπότιτλους'
          : 'διαβάζει ${_dec(c)} δευτ. πριν από τους υπότιτλους';
  return switch (source) {
    'auto' => '$when (μετρημένο στην ταινία)',
    'fixed' => '$when (Ρυθμίσεις)',
    'fallback' => '$when (η συνήθης καθυστέρηση: ${readingDelayWhyEl(why ?? '')})',
    _ => when,
  };
}

/// [readingDelayWhyWords] in Greek.
String readingDelayWhyEl(String why) => switch (why) {
      'no_dialogue' => 'δεν υπάρχει εκδοχή καθαρού διαλόγου ή πρωτότυπη για να μετρηθεί',
      'no_player' => 'δεν υπάρχει πρόγραμμα αναπαραγωγής για τη μέτρηση',
      'decode' => 'ο διάλογος της ταινίας δεν διαβάστηκε',
      'few_lines' => 'πολύ λίγες γραμμές για μέτρηση',
      'unclear' => 'η ομιλία της ταινίας δεν ταίριαξε καθαρά με τους υπότιτλους',
      _ => why,
    };
