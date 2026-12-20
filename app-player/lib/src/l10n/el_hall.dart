// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.45.0 (P12n): the messages of the hall output without Inclusia, the venue's sound level, its screen and its
/// projector input, in Greek, by code (the design notes of the player "Version 0.45.0 (P12n)").
library;

import 'package:player_core/player_core.dart';

import 'el_messages.dart';

String _field(String f) => switch (f) {
      'screen.ratio' => 'το σχήμα της οθόνης (screen.ratio)',
      'screen.masking' => 'το κάλυμμα (screen.masking)',
      'screen.scope_mode' => 'ο τρόπος του scope (screen.scope_mode)',
      'projector.aspect' => 'το σχήμα του προβολέα (projector.aspect)',
      _ => f,
    };

String _allowed(String f) => switch (f) {
      'screen.ratio' => 'ένα σχήμα όπως 1.85, 2.39, 16:9, flat ή scope',
      'screen.masking' => 'none, fixed, variable ή ένα σχήμα όπως 1.85',
      'screen.scope_mode' => 'letterbox ή crop',
      'projector.aspect' => 'ένα σχήμα όπως 16:9, 16:10, 17:9, 4:3, ή auto',
      _ => '',
    };

String _masking(String m) => switch (m) {
      'none' => 'χωρίς κάλυμμα',
      'fixed' => 'σταθερό κάλυμμα',
      'variable' => 'κινητό κάλυμμα',
      _ => m,
    };

/// The Greek of the screen's fit ([screenFitMsg]'s values).
String elFit(Msg m) {
  if (m.code == 'fit.none') {
    return 'χρησιμοποιείται όλη η εικόνα του προβολέα (δεν ορίζεται σχήμα οθόνης)'
        '${m.args['masking'] != null ? '· ${_masking(m.s('masking'))}' : ''}';
  }
  final where = [
    if (m.args['tb'] != null) '${m.s('tb')} πάνω και κάτω',
    if (m.args['lr'] != null) '${m.s('lr')} σε κάθε πλάι',
  ];
  final shape = m.args['ratio'] ?? m.args['mask'];
  return 'η οθόνη $shape'
      '${m.args['ratio'] != null && m.args['mask'] != null ? ' με κάλυμμα στο ${m.s('mask')}' : ''}'
      '${m.args['masking'] != null && m.args['mask'] == null ? ' (${_masking(m.s('masking'))})' : ''}'
      '${m.args['projector'] != null ? ' πάνω στην εικόνα ${m.s('projector')} του προβολέα' : ''}: '
      'κάθε εικόνα μέσα της (${where.isEmpty ? 'όλη η εικόνα' : 'μαύρο ${where.join(', ')}'})· οι στενότερες ταινίες με μαύρο στα πλάγια, '
      '${m.s('scope') == 'crop' ? 'οι φαρδύτερες κομμένες στα πλάγια' : 'οι φαρδύτερες με μαύρο πάνω και κάτω'}';
}

final Map<String, ElText> elHall = {
  // the venue's level (hall_sound.dart)
  'sound.level.hub': (m) =>
      'Η στάθμη του χώρου (${m.s('gain')}) είναι για την έξοδο της αίθουσας: η κάρτα του Inclusia παίζει όπως πριν '
      '(τα κινητά και το Auracast κρατούν τη δική τους ένταση)',
  'sound.level.silent': (m) =>
      'Η στάθμη του χώρου (${m.s('gain')}) είναι για την έξοδο της αίθουσας: αυτή η προβολή παίζει χωρίς ήχο (ήχος "null", πρόβα)',
  'sound.level.limited': (m) =>
      'Η έξοδος της αίθουσας παίζει ${m.s('gain')} δυνατότερα· ένας περιοριστής κρατά τις κορυφές στα -1 dBFS, ώστε να μην παραμορφώνει ποτέ',
  'sound.level.zero': (m) => 'Η έξοδος της αίθουσας παίζει στη δική της στάθμη (0 dB)',
  'sound.level.applied': (m) => 'Η έξοδος της αίθουσας παίζει στα ${m.s('gain')} (η στάθμη του χώρου)',
  // the screen (screen_fit.dart)
  'fit.unknown': (m) =>
      '${_field(m.s('field'))}: το «${m.s('value')}» δεν αναγνωρίζεται: δεν εφαρμόζεται (μόνο σημείωση). Γράψτε ${_allowed(m.s('field'))}',
  'fit.none': elFit,
  'fit.applied': elFit,
  // the projector's input (projector_control.dart)
  'projector.input_missing': (m) =>
      'Η είσοδος ${m.s('label')} (${m.s('input')}) του χώρου δεν είναι από τις εισόδους αυτού του προβολέα '
      '(${[for (final i in (m.args['inputs'] as List?) ?? const []) '$i'].join(', ')}): επιλέξτε τη με το χέρι και διορθώστε τον χώρο',
  'projector.input_switch': (m) =>
      'Ο προβολέας έδειχνε ${m.args['from'] == null ? 'άλλη είσοδο' : PjlinkInput(m.s('from')).label}: το πρόγραμμα τον γυρίζει στην '
      '${m.s('label')} (την είσοδο του χώρου)',
  // the sound check (services.dart)
  'test.ident_hall': (m) =>
      'Οι ταυτότητες λένε τις εκπομπές του Inclusia, την καθεμία στη γλώσσα της: χωρίς Inclusia δεν υπάρχουν (χρησιμοποιήστε το πέρασμα με τη φωνή)',
  // the audio check (show_engine.dart)
  'audio.gain': (m) => 'η ενίσχυση της εξόδου είναι ${m.s('v')}, όχι ${m.s('want')}',
  // the pre-show checks (preshow.dart)
  'check.sound_routes.title': (m) => 'Πού πηγαίνει κάθε ήχος',
  'check.sound_routes.hub': (m) =>
      'κάθε ήχος από την κάρτα του Inclusia: οι ταινίες (κάθε εκδοχή στην εκπομπή της), η μουσική του διαλείμματος και της προ-προβολής '
      'σε όλα τα κανάλια, οι ανακοινώσεις (κάθε εκπομπή στη γλώσσα της), ο έλεγχος ήχου ανά εκπομπή'
      '${m.args['gain'] != null ? '· η στάθμη του χώρου (${m.s('gain')}) είναι μόνο για την έξοδο της αίθουσας, δεν εφαρμόζεται' : ''}',
  'check.sound_routes.hall': (m) {
    final surround = m.args['surround'] == true;
    return 'όλα στο ${m.s('name')} (${m.s('layout') == 'stereo' ? 'στερεοφωνικά' : m.s('layout')}): οι ταινίες (ο κύριος ήχος τους, '
        'η μίξη του mpv)· η μουσική του διαλείμματος, της προ-προβολής και των διαφανειών (${surround ? 'εμπρός αριστερά και δεξιά' : 'και στις δύο πλευρές'})· '
        'οι ανακοινώσεις (η γλώσσα που διάλεξε η αίθουσα, ${surround ? 'στο κεντρικό ηχείο' : 'και στις δύο πλευρές'})· ο έλεγχος ήχου και η δοκιμή '
        'συγχρονισμού (τα ηχεία της αίθουσας με το όνομά τους)· η στάθμη του χώρου ${m.s('gain')}${m.args['limited'] == true ? ' με περιοριστή' : ''}';
  },
  'check.venue.level.title': (m) => 'Η στάθμη ήχου του χώρου',
  'check.venue.level.loud_fix': (m) =>
      'Πάνω από 0 dB ο περιοριστής μπορεί να ισοπεδώσει τις πιο δυνατές σκηνές: ανεβάστε τον ενισχυτή της αίθουσας και βάλτε τη στάθμη του '
      'χώρου στα 0 dB ή χαμηλότερα (Ρυθμίσεις > Αίθουσες > Επεξεργασία).',
  'check.venue.screen.title': (m) => 'Η εικόνα ταιριάζει στην οθόνη του χώρου',
  'check.venue.screen.fix': (m) =>
      'Ρυθμίσεις > Αίθουσες > Επεξεργασία, η οθόνη: διαλέξτε μία από τις τιμές της λίστας '
      '(${[for (final f in (m.args['fields'] as List?) ?? const []) '$f'].join(', ')}).',
  'check.venue.input.title': (m) => 'Η είσοδος του προβολέα',
  'check.venue.input.unknown': (m) =>
      'το projector.input «${m.s('input')}» δεν είναι είσοδος PJLink: δεν στέλνεται (μόνο σημείωση)',
  'check.venue.input.unknown_fix': (m) =>
      'Γράψτε τα δύο ψηφία που δείχνει το πάνελ Προβολέας (31 = DIGITAL 1, συνήθως το HDMI 1), ή HDMI1, VGA, LAN.',
  'check.venue.input.ok': (m) =>
      'το INPT ${m.s('code')} (${m.s('label')}) στέλνεται όταν ετοιμάζεται μια ταινία ή οπλίζεται μια χρονισμένη έναρξη, αν ο προβολέας δείχνει άλλη είσοδο',
  'check.venue.input.no_pjlink': (m) => 'είσοδος ${m.s('input')}: σημείωση (δεν υπάρχει διεύθυνση PJLink για τον προβολέα)',
  'check.venue.notes.title': (m) => 'Οι ρυθμίσεις του ίδιου του προβολέα',
  'check.venue.notes': (m) =>
      '${[for (final n in (m.args['notes'] as List?) ?? const []) '$n'.replaceFirst('resolution', 'ανάλυση').replaceFirst('colour_mode', 'λειτουργία χρώματος')].join(', ')}: '
      'ρυθμίζονται στον προβολέα με το χέρι (δεν υπάρχει τυπικός έλεγχος)',
  // ---- 0.49.0 (P15, item 33): any multichannel sound card ----------------------------------------------------------
  'check.sound_card.title': (m) => 'Η πολυκάναλη κάρτα ήχου',
  'check.sound_card.choose_fix': (m) => 'Ρυθμίσεις > Ήχος: διαλέξτε την κάρτα ήχου στη λίστα, μετά τη Δρομολόγησή της.',
  'check.sound_card.none': (m) => 'η παράσταση παίζει σε πολυκάναλη κάρτα ήχου, αλλά δεν έχει επιλεγεί καμία',
  'check.sound_card.plug_fix': (m) => 'Συνδέστε την «${m.s('name')}» (και ανοίξτε την), ή διαλέξτε άλλη κάρτα στις Ρυθμίσεις > Ήχος.',
  'check.sound_card.missing': (m) => 'η «${m.s('name')}» δεν είναι συνδεδεμένη: η ταινία θα έπαιζε χωρίς ήχο',
  'check.sound_card.inclusia': (m) => 'η «${m.s('name')}» είναι η κάρτα του Inclusia: διαλέξτε γι’ αυτήν το Inclusia στη λίστα Ήχος',
  'check.sound_card.inclusia_fix': (m) => 'Ρυθμίσεις > Ήχος: Ήχος = η κάρτα του Inclusia (τη χρειάζονται τα κινητά και το Auracast).',
  'check.sound_card.too_few': (m) => 'η «${m.s('name')}» έχει τώρα ${m.s('n')} εξόδους, η δρομολόγηση χρησιμοποιεί την έξοδο ${m.s('need')}',
  'check.sound_card.other_count': (m) => 'η «${m.s('name')}» έχει τώρα ${m.s('n')} εξόδους, ${m.s('was')} όταν επιλέχθηκε',
  'check.sound_card.rechoose_fix': (m) => 'Ρυθμίσεις > Ήχος: διαλέξτε ξανά την κάρτα (οι έξοδοί της διαβάζονται ξανά), μετά ελέγξτε τη Δρομολόγηση.',
  'check.sound_card.past': (m) => 'η έξοδος ${m.s('outputs')} παίζει εκδοχή πέρα από τα ${m.s('usb')} κανάλια της παράστασης: σιωπή',
  'check.sound_card.routing_fix': (m) => 'Ρυθμίσεις > Ήχος > Δρομολόγηση: δώστε σε αυτές τις εξόδους μια εκδοχή, ή καμία.',
  'check.sound_card.ok': (m) => '${m.s('name')}: ${m.s('n')} έξοδοι, οι ${m.s('used')} παίζουν μια εκδοχή (αποκλειστικά, 48 kHz)',
  'check.hub_card.card': (m) => 'η παράσταση παίζει σε πολυκάναλη κάρτα ήχου: μόνο στις εξόδους της· τα κινητά και το Auracast χρειάζονται το Inclusia',
  'check.kit.unused_card': (m) => 'δεν χρησιμοποιείται (η ταινία παίζει από την πολυκάναλη κάρτα ήχου)',
  'check.kit.card': (m) => 'Το Inclusia ${m.args['online'] == true ? 'δεν εκπέμπει' : 'δεν απαντά'}: ο ήχος παίζει μόνο στην κάρτα ήχου, '
      'τα κινητά και το Auracast δεν παίρνουν τίποτα',
  'card.lost': (m) => 'Η «${m.s('name')}» αποσυνδέθηκε: καθόλου ήχος στις εξόδους της μέχρι να επιστρέψει',
  'card.lost_film': (m) =>
      'Η «${m.s('name')}» αποσυνδέθηκε κατά την ταινία στο ${m.s('at')}: καθόλου ήχος στις εξόδους της μέχρι να επιστρέψει (η εικόνα συνεχίζει)',
  'card.note.away': (m) => 'Η «${m.s('name')}» δεν είναι συνδεδεμένη: συνδέστε την ξανά (ο ήχος επιστρέφει μόνος του)',
  'card.back': (m) => 'Η «${m.s('name')}» επέστρεψε: ο ήχος παίζει ξανά σε αυτήν',
  'card.tone_show': (m) => 'Όχι στη διάταξη Προβολή ή στη λειτουργία παράστασης: ο ήχος δοκιμής περιμένει μια ήσυχη στιγμή (Προετοιμασία ή Πρόβα).',
  'engine.card_tone_no_card': (m) => 'Η παράσταση δεν παίζει σε πολυκάναλη κάρτα ήχου: καμία έξοδος για δοκιμή.',
  'audio.no_card': (m) => 'η πολυκάναλη κάρτα ήχου δεν έχει επιλεγεί ή δεν είναι συνδεδεμένη: η ταινία παίζει χωρίς ήχο',
  'audio.card_format': (m) => 'η κάρτα ήχου παίζει ${m.s('out')}, όχι ${m.s('want')}',
};
