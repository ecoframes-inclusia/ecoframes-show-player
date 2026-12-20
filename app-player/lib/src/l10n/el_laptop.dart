// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, items 30 and 30b): Prepare this laptop's messages (player_core's laptop_prep/) in Greek, by code.
library;

import 'el_messages.dart';

String _secs(Object? v) {
  final s = v is num ? v.toInt() : int.tryParse('$v') ?? 0;
  return s == 0 ? 'ποτέ' : s % 60 == 0 ? '${s ~/ 60} λεπτά' : '$s δευτ.';
}

String _lid(Object? v) => switch (v is num ? v.toInt() : -1) {
      0 => 'τίποτα',
      1 => 'αναστολή',
      2 => 'αδρανοποίηση',
      3 => 'τερματισμός',
      _ => '$v',
    };

String _onOff(Object? v) => (v is num ? v.toInt() : 1) == 0 ? 'ανενεργό' : 'ενεργό';

String _pcie(Object? v) => switch (v is num ? v.toInt() : -1) { 0 => 'ανενεργή', 1 => 'μέτρια', 2 => 'μέγιστη', _ => '$v' };

String _wifi(Object? v) => switch (v is num ? v.toInt() : -1) {
      0 => 'μέγιστη απόδοση',
      1 => 'λίγη εξοικονόμηση',
      2 => 'μέτρια εξοικονόμηση',
      3 => 'μέγιστη εξοικονόμηση',
      _ => '$v',
    };

String _via(Object? v) => switch ('$v') {
      'last' => 'τη διεύθυνση της προηγούμενης φοράς',
      'show' => 'τη διεύθυνση της προβολής',
      'announcements' => 'τις ανακοινώσεις του',
      'scan' => 'αναζήτηση στο δίκτυο',
      _ => '$v',
    };

final Map<String, ElText> elLaptop = {
  // 0.49.0 (P15, item 25): Inclusia found by itself
  'kit.found': (m) => 'Inclusia στο ${m.s('address')} (βρέθηκε από ${_via(m.args['via'])})',
  'kit.moved': (m) => 'Το Inclusia μετακινήθηκε στο ${m.s('address')}',
  'kit.not_found': (m) => 'Το Inclusia δεν βρέθηκε σε αυτό το δίκτυο',
  'check.kit_found.title': (m) => 'Ποιο Inclusia',
  'check.kit.unused.title': (m) => 'Inclusia (δεν χρησιμοποιείται)',
  'check.kit.unused': (m) => 'δεν χρησιμοποιείται (η ταινία παίζει από τον ήχο του φορητού)',
  'projector.still_muted': (m) =>
      'Ο προβολέας είναι ακόμα σε σίγαση (AV mute): άρτε τη από το πάνελ Προβολέας',
  'check.kit_found.auto': (m) => 'αυτόματα: ${m.s('address')}, βρέθηκε από ${_via(m.args['via'])}',
  'check.kit_found.show': (m) => 'η διεύθυνση της προβολής: ${m.s('address')}',
  'check.kit_found.none': (m) => 'αυτόματα: δεν βρέθηκε ακόμα σε αυτό το δίκτυο',
  // 0.49.0 (P15, item 14b)
  'check.kit_found.training': (m) => 'εξάσκηση: ένα δοκιμαστικό Inclusia σε αυτόν τον φορητό (127.0.0.1)',
  'prep.timer': (m) => 'ρεύμα ${_secs(m.args['ac'])}, μπαταρία ${_secs(m.args['dc'])}',
  'prep.never': (m) => 'ποτέ',
  'prep.on': (m) => 'ενεργό',
  'prep.off': (m) => 'ανενεργό',
  'prep.hz': (m) => '${m.s('hz')} Hz',
  'prep.sleep.title': (m) => 'Αναστολή λειτουργίας',
  'prep.sleep.why': (m) => 'Ένας φορητός σε αναστολή σταματά την ταινία, τον ήχο προς το Inclusia και τις χρονομετρημένες εκκινήσεις.',
  'prep.hibernate.title': (m) => 'Αδρανοποίηση μετά από',
  'prep.hibernate.why': (m) => 'Η αδρανοποίηση σταματά τα πάντα, όπως η αναστολή, και αργεί περισσότερο να ξυπνήσει.',
  'prep.display_off.title': (m) => 'Σβήσιμο των οθονών',
  'prep.display_off.why': (m) => 'Μια οθόνη που σβήνει μπορεί να πάρει μαζί της τον προβολέα και αφήνει τον χειριστή χωρίς εικόνα.',
  // 0.57.3 (Q3)
  'prep.resolution.title': (m) => 'Το μέγεθος της οθόνης του προβολέα',
  'prep.resolution.now': (m) => '${m.s('w')}x${m.s('h')}',
  'prep.resolution.target': (m) => '1920x1080',
  'prep.resolution.why': (m) => 'Οι ταινίες είναι 1920x1080: σε άλλο μέγεθος η εικόνα κλιμακώνεται και είναι πιο θολή.',
  // 0.57.1 (M)
  'prep.disk_idle.title': (m) => 'Οι σκληροί δίσκοι δεν σβήνουν ποτέ',
  'prep.disk_idle.why': (m) =>
      'Ένας δίσκος USB με τις ταινίες που κοιμάται μετά από ${_secs(m.args['after'])} κάνει τον ήχο της επόμενης ταινίας να κόβεται '
      'έως 4 δευτ. στην αρχή της (έγινε στις 22/11 μετά από 22 και 30 λεπτά αδράνειας· το σχέδιο Υψηλές επιδόσεις σβήνει τους δίσκους '
      'μετά από 20 λεπτά).',
  'prep.lid.title': (m) => 'Κλείσιμο του καπακιού',
  'prep.lid.now': (m) => 'ρεύμα: ${_lid(m.args['ac'])}, μπαταρία: ${_lid(m.args['dc'])}',
  'prep.lid.target': (m) => 'τίποτα',
  'prep.lid.why': (m) => 'Ένα κλειστό καπάκι δεν πρέπει ποτέ να βάλει τον φορητό σε αναστολή κατά την ταινία.',
  'prep.power_plan.title': (m) => 'Σχέδιο παροχής ενέργειας',
  'prep.power_plan.now': (m) => m.s('name'),
  'prep.power_plan.target': (m) => 'Υψηλές επιδόσεις',
  'prep.power_plan.why': (m) =>
      'Το Ισορροπημένο αφήνει τον επεξεργαστή και το USB να επιβραδύνουν: στις δοκιμές της 3/10 ακούστηκε ως κενά στον ήχο.',
  'prep.usb_suspend.title': (m) => 'Επιλεκτική αναστολή USB',
  'prep.usb_suspend.now': (m) => 'ρεύμα: ${_onOff(m.args['ac'])}, μπαταρία: ${_onOff(m.args['dc'])}',
  'prep.usb_suspend.target': (m) => 'ανενεργό',
  'prep.usb_suspend.why': (m) =>
      'Τα Windows μπορεί να βάλουν την κάρτα ήχου του Inclusia σε αναστολή ανάμεσα στους ήχους: η ταινία θα έπαιζε χωρίς ήχο για τους θεατές.',
  'prep.pcie.title': (m) => 'Εξοικονόμηση ενέργειας στη σύνδεση PCI Express',
  'prep.pcie.now': (m) => 'ρεύμα: ${_pcie(m.args['ac'])}, μπαταρία: ${_pcie(m.args['dc'])}',
  'prep.pcie.target': (m) => 'ανενεργή',
  'prep.pcie.why': (m) => 'Η εξοικονόμηση στον δίαυλο PCI Express προσθέτει καθυστερήσεις στο USB και στο Wi-Fi.',
  'prep.wifi_power.title': (m) => 'Εξοικονόμηση ενέργειας του Wi-Fi',
  'prep.wifi_power.now': (m) => 'ρεύμα: ${_wifi(m.args['ac'])}, μπαταρία: ${_wifi(m.args['dc'])}',
  'prep.wifi_power.target': (m) => 'μέγιστη απόδοση',
  'prep.wifi_power.why': (m) => 'Ένα Wi-Fi που εξοικονομεί ενέργεια χάνει για στιγμές τον έλεγχο του hub και τις ροές των κινητών.',
  'prep.hibernate_off.title': (m) => 'Αδρανοποίηση',
  'prep.hibernate_off.why': (m) => 'Με την αδρανοποίηση κλειστή τίποτα δεν μπορεί να βάλει τον φορητό σε αυτήν, ούτε με χαμηλή μπαταρία.',
  'prep.update_pause.title': (m) => 'Ενημερώσεις Windows',
  'prep.update.not_paused': (m) => 'δεν είναι σε παύση',
  'prep.update.until': (m) => 'σε παύση ως ${m.s('day')}',
  'prep.update.target': (m) => 'παύση 7 ημερών',
  'prep.update_pause.why': (m) => 'Μια ενημέρωση μπορεί να κατέβει κατά την ταινία και να κάνει επανεκκίνηση τη νύχτα.',
  'prep.screensaver.title': (m) => 'Προφύλαξη οθόνης',
  'prep.screensaver.why': (m) => 'Μια προφύλαξη οθόνης μπορεί να καλύψει την οθόνη του χειριστή ή τον προβολέα.',
  'prep.quiet.title11': (m) => 'Μην ενοχλείτε',
  'prep.quiet.title10': (m) => 'Βοήθεια εστίασης',
  'prep.quiet.now': (m) => 'τα Windows δεν αφήνουν πρόγραμμα να το διαβάσει ή να το αλλάξει',
  'prep.quiet.target11': (m) => 'ενεργό',
  'prep.quiet.target10': (m) => 'Μόνο ειδοποιήσεις αφύπνισης',
  'prep.quiet.why11': (m) =>
      'Οι ειδοποιήσεις δεν πρέπει ποτέ να φανούν στον προβολέα. Ανοίγουν οι Ρυθμίσεις: ενεργοποιήστε το Μην ενοχλείτε.',
  'prep.quiet.why10': (m) =>
      'Οι ειδοποιήσεις δεν πρέπει ποτέ να φανούν στον προβολέα. Ανοίγουν οι Ρυθμίσεις: επιλέξτε Μόνο ειδοποιήσεις αφύπνισης.',
  'prep.refresh.title': (m) => 'Ο ρυθμός ανανέωσης του προβολέα',
  'prep.refresh.why': (m) =>
      'Στα ${m.s('hz')} Hz οι ταινίες (${((m.args['fps'] as List?) ?? const []).join(', ')} fps) θα κόμπιαζαν.',
  'prep.audio_card.title': (m) => 'Η κάρτα ήχου του Inclusia (${m.s('name')})',
  'prep.audio_mic.title': (m) => 'Το μικρόφωνο μέτρησης (${m.s('name')})',
  'prep.audio.now': (m) =>
      '${m.args['fx'] == true ? 'χωρίς βελτιώσεις' : 'βελτιώσεις ενεργές'}, ${m.args['rate'] ?? '?'} Hz ${m.args['bits'] ?? '?'}-bit',
  'prep.audio.target': (m) => 'χωρίς βελτιώσεις, 48000 Hz 24-bit',
  'prep.audio_card.why': (m) => 'Οι ταινίες φτάνουν άθικτες στο Inclusia μόνο χωρίς βελτιώσεις, στα 48 kHz 24-bit.',
  'prep.audio_mic.why': (m) =>
      'Η επεξεργασία φωνής των Windows έκοψε τις πρώτες μετρήσεις του EQ της 27/10 (μια αποκοπή στα 8 kHz και μια πύλη θορύβου).',
};
