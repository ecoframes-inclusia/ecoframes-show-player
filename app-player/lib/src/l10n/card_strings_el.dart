// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The words of a multichannel sound card in Greek (0.49.0, P15, item 33): every member of [CardText] overridden.
library;

import 'package:player_core/player_core.dart';

import 'card_strings.dart';

class CardTextEl extends CardText {
  const CardTextEl();

  @override
  String get soundCardItem => 'Μια πολυκάναλη κάρτα ήχου (χωρίς κινητά, χωρίς Auracast)';
  @override
  String get cardLabel => 'Κάρτα ήχου';
  @override
  String get cardNone => 'Διαλέξτε μια κάρτα';
  @override
  String outputs(int? n) => n == null ? 'άγνωστες έξοδοι' : (n == 1 ? '1 έξοδος' : '$n έξοδοι');
  @override
  String cardItem(SoundCard c) => [c.name, outputs(c.channels), if (c.formats.isNotEmpty) c.formatsLabel].join(' - ');
  @override
  String cardMissing(String name) => '$name (δεν είναι συνδεδεμένη)';
  @override
  String get routing => 'Δρομολόγηση…';
  @override
  String get routingTip => 'Ποια από τις εκδοχές της ταινίας παίζει κάθε έξοδος της κάρτας, με ήχο δοκιμής για κάθε έξοδο';
  @override
  String keepForVenue(String venue) => 'Κράτηση για τον χώρο $venue';
  @override
  String get keepForVenueTip =>
      'Η κάρτα (με το όνομα και το id της στα Windows) και η δρομολόγησή της μπαίνουν στο αρχείο του χώρου: κάθε παράσταση σε αυτή την αίθουσα τις παίρνει';
  @override
  String keptForVenue(String venue) => 'Κρατήθηκε για τον χώρο $venue.';
  @override
  String get cardHint => 'Τα κινητά και το Auracast χρειάζονται το Inclusia: μια κάρτα ήχου παίζει τις εκδοχές της ταινίας μόνο στις '
      'δικές της εξόδους (αποκλειστικά, 48 kHz, με τη δική της σειρά καναλιών).';
  @override
  String get devicesHeading => 'Συσκευές ήχου αυτού του φορητού';
  @override
  String get devicesLoading => 'Διαβάζονται οι συσκευές ήχου…';
  @override
  String get devicesNone => 'Δεν βρέθηκε συσκευή ήχου.';
  @override
  String get inclusiaTag => 'η κάρτα του Inclusia';
  @override
  String get defaultTag => 'η προεπιλογή των Windows';
  @override
  String get notInMpvTag => 'όχι στη λίστα του mpv';
  @override
  String deviceLine(SoundCard c) => [
        '${c.name}: ${outputs(c.channels)}${c.formats.isEmpty ? '' : ', ${c.formatsLabel}'}',
        if (c.inclusia) inclusiaTag,
        if (c.isDefault) defaultTag,
        if (c.inMpv == false) notInMpvTag,
      ].join(' - ');
  @override
  String outShort(int a, int b) => a == b ? 'Έξ. $a' : 'Έξ. $a-$b';
  @override
  String get nothingRouted => 'Καμία έξοδος δεν παίζει ακόμα τίποτα: ανοίξτε τη Δρομολόγηση.';
  @override
  String versionShort(int usb, {String? layout}) {
    if (layout == 'pairs') return '${usb <= 2 ? 'η πρωτότυπη' : 'εκδοχή ${(usb + 1) ~/ 2}'} ${usb.isOdd ? 'Α' : 'Δ'}';
    return usb == 1 ? 'η πρωτότυπη' : 'εκδοχή $usb';
  }

  @override
  String versionLong(int usb, {String? layout}) {
    if (layout == 'pairs') {
      final v = (usb + 1) ~/ 2;
      return '${v == 1 ? 'Εκδοχή 1: η πρωτότυπη (ο ήχος της αίθουσας)' : 'Εκδοχή $v'}, ${usb.isOdd ? 'αριστερά' : 'δεξιά'}';
    }
    return usb == 1 ? 'Εκδοχή 1: η πρωτότυπη (ο ήχος της αίθουσας)' : 'Εκδοχή $usb';
  }

  @override
  String get silent => 'Τίποτα (σιωπή)';
  @override
  String title(String name) => 'Δρομολόγηση: $name';
  @override
  String get save => 'Χρήση αυτής της δρομολόγησης';
  @override
  String get rowsHeading => 'Τι παίζει κάθε έξοδος';
  @override
  String get intro => 'Κάθε έξοδος της κάρτας παίζει μία από τις εκδοχές της ταινίας, ή τίποτα· μια εκδοχή μπορεί να παίζει σε πολλές '
      'εξόδους. Η εκδοχή 1 είναι η πρωτότυπη της ταινίας (ο ήχος της αίθουσας)· οι άλλες ακολουθούν τον Ήχο και τις γλώσσες κάθε '
      'ταινίας (τη σειρά του Inclusia, που το πλάνο του φεστιβάλ κρατά ίδια σε κάθε ταινία).';
  @override
  String get colOutput => 'Έξοδος';
  @override
  String get colPlays => 'Παίζει';
  @override
  String get colTest => 'Δοκιμή';
  @override
  String outputName(int n) => 'Έξοδος $n';
  @override
  String get test => 'Δοκιμή';
  @override
  String get stop => 'Διακοπή';
  @override
  String get toneTip => 'Παίζει έναν ήχο μόνο σε αυτή την έξοδο: τον αριθμό της σε μπιπ (3 μπιπ = έξοδος 3), μετά έναν τόνο 1 kHz, ξανά '
      'και ξανά μέχρι τη Διακοπή. Μόνο όταν δεν παίζει ταινία.';
  @override
  String playing(int n, String position) => 'Η έξοδος $n ($position) παίζει τώρα τον ήχο της: $n μπιπ, μετά τόνος 1 kHz.';
  @override
  String toneOsd(int n, String position) => 'Έξοδος $n της κάρτας ήχου ($position): $n μπιπ, μετά τόνος';
  @override
  String used(int used, int channels) => 'Οι $used από τις $channels εξόδους παίζουν μια εκδοχή';
  @override
  String get defaults => 'Προεπιλεγμένη δρομολόγηση';
  @override
  String get defaultsTip => 'Η πρωτότυπη στις εξόδους 1 και 2, μετά κάθε άλλη εκδοχή στην επόμενη έξοδο';
  @override
  String get patchHeading => 'Πίνακας συνδέσεων';
  @override
  String get patchTip => 'Γραμμές: τα κανάλια USB της παράστασης (οι εκδοχές της ταινίας, όπως τις παίρνει το Inclusia). Στήλες: οι '
      'έξοδοι της κάρτας με τη δική της σειρά. Μία εκδοχή ανά έξοδο· ένα κλικ τη βάζει ή τη βγάζει.';
  @override
  String usbRow(int usb, {String? layout}) => 'USB $usb  ${versionShort(usb, layout: layout)}';
  @override
  String cardDetail(CardOutputConfig c) =>
      'Κάρτα: ${outputs(c.channels)} (${c.ffLayout.replaceAll('+', ' ')}), mpv ${c.mpvFormat}, αποκλειστικά, 48 kHz· id ${c.id ?? '-'}';
  @override
  String get noPhones => 'Τα κινητά και το Auracast μένουν στο Inclusia: η κάρτα δεν έχει ροές δικτύου.';
  @override
  String get soundToCard => 'Ήχος στην κάρτα ήχου';
}
