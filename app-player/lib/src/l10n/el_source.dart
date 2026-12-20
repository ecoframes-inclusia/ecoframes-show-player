// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The source viewer's, the Resolve keys' and the projector window's messages in Greek (P11b), by
/// their code (the core's and the app's own).
library;

import 'package:player_core/player_core.dart';

import 'el_messages.dart' show ElText;

String _why(Msg m) => _whyOf(m.s('why'), m);

String _whyOf(String code, Msg m) => switch (code) {
      'projector.why_one' => 'Τα Windows έχουν μία οθόνη (ο προβολέας δεν είναι συνδεδεμένος ή οι οθόνες είναι σε αντιγραφή)',
      'projector.why_no_screen' => 'το αρχείο προβολής δεν λέει ποια οθόνη είναι ο προβολέας (projector.screen)',
      'projector.why_out_of_range' => 'το αρχείο προβολής λέει οθόνη ${m.s('n')}, τα Windows έχουν ${m.s('count')}',
      'projector.why_duplicate' => 'η οθόνη ${m.s('n')} δείχνει την ίδια εικόνα με άλλη (αντιγραφή)',
      'projector.why_primary' => 'η οθόνη ${m.s('n')} είναι η κύρια οθόνη, εκεί που είναι το παράθυρο του χειριστή',
      _ => m.en,
    };

final Map<String, ElText> elSource = {
  // The program's safety rules.
  'viewer.program_no_film': (m) => 'Καμία ταινία φορτωμένη στον προβολέα.',
  'viewer.program_armed': (m) => 'Η ταινία είναι σε ετοιμότητα για τη χρονοπρογραμματισμένη έναρξή της: περιμένει στο σημείο αρχής της.',
  'viewer.program_playing': (m) =>
      'Η ταινία παίζει για το κοινό: σταματήστε την πρώτα (K ή Space), ή κόψτε την στην οθόνη πηγής (T).',
  'viewer.program_show_layout': (m) => 'Στον προβολέα τα πλήκτρα καρέ και μετακίνησης δουλεύουν στις διατάξεις Πρόβα και '
      'Προετοιμασία (Alt+2, Alt+3)· σε προβολή, κόψτε την ταινία στην οθόνη πηγής (T).',
  'viewer.program_reverse': (m) => 'Ο προβολέας ποτέ δεν παίζει προς τα πίσω ή γρήγορα: γι\' αυτό η οθόνη πηγής (T).',
  'viewer.program_go_space': (m) => 'Η ταινία είναι σε ετοιμότητα: το GO είναι το Space.',
  'viewer.in_after_out': (m) => 'Το σημείο αρχής πρέπει να είναι πριν από το σημείο τέλους.',
  // The source viewer.
  'source.foreign': (m) => 'ένα άλλο mpv χρησιμοποιεί ήδη το ${m.s('pipe')}· η οθόνη πηγής δεν το αγγίζει',
  'source.cannot_start': (m) => 'το mpv της οθόνης πηγής δεν ξεκινά (${m.s('path')}): ${m.s('error')}',
  'source.no_ipc': (m) => 'το mpv της οθόνης πηγής (pid ${m.s('pid')}) δεν άνοιξε το IPC του: ${m.s('error')}',
  'source.no_answer': (m) => 'το mpv της οθόνης πηγής (pid ${m.s('pid')}) δεν απάντησε: ${m.s('error')}',
  'source.hung': (m) => 'το mpv της οθόνης πηγής (pid ${m.s('pid')}) σταμάτησε να απαντά και τερματίστηκε',
  'source.lost': (m) => 'το mpv της οθόνης πηγής τερματίστηκε· ανοίξτε μια ταινία για να ξεκινήσει ξανά',
  // 0.42.1: it starts again by itself.
  'source.recovering': (m) => 'η οθόνη πηγής ξεκινά ξανά το mpv της για την ταινία «${m.s('title')}»',
  'source.recovered': (m) => 'η οθόνη πηγής ξεκίνησε νέο mpv και άνοιξε ξανά την «${m.s('title')}» στο ${m.s('tc')}',
  'source.gave_up': (m) => 'το mpv της οθόνης πηγής σταμάτησε να απαντά ${m.s('n')} φορές μέσα σε ${m.s('min')} λεπτά '
      '(ο φορητός έχει λίγη μνήμη ή είναι απασχολημένος)· ανοίξτε μια ταινία για να ξεκινήσει ξανά',
  'source.open_failed': (m) => 'η οθόνη πηγής δεν μπόρεσε να ανοίξει το ${m.s('path')}: ${m.s('error')}',
  'source.no_sound': (m) => 'καμία έξοδος ήχου του laptop εκτός από την κάρτα του Inclusia: η οθόνη πηγής μένει σιωπηλή',
  'source.muted_for_film': (m) => 'Μια ταινία ξεκίνησε στον προβολέα: ο ήχος της οθόνης πηγής έκλεισε (το Shift+M τον ανοίγει ξανά).',
  'source.not_open': (m) => 'Καμία ταινία στην οθόνη πηγής: το T ανοίγει την επιλεγμένη.',
  // 0.56.3 (F09): the keys back to the program by themselves
  'source.keys_film': (m) =>
      'Μια ταινία είναι στον προβολέα: τα πλήκτρα γύρισαν στο πρόγραμμα (το Q ή ένα κλικ στην οθόνη πηγής τα δίνει σε αυτήν).',
  'source.keys_show_layout': (m) =>
      'Η διάταξη Προβολή: τα πλήκτρα γύρισαν στο πρόγραμμα (το Q ή ένα κλικ στην οθόνη πηγής τα δίνει σε αυτήν).',
  // P11c: SPLIT HERE.
  'source.intermission': (m) => 'Ένα διάλειμμα δεν έχει ταινία για να ανοίξει.',
  'split.intermission': (m) => 'Ένα διάλειμμα δεν έχει ταινία για να κοπεί.',
  'split.too_early': (m) => 'Πολύ κοντά στην αρχή: κάθε μέρος πρέπει να είναι τουλάχιστον ${m.s('s')} s.',
  'split.too_late': (m) => 'Πολύ κοντά στο τέλος: κάθε μέρος πρέπει να είναι τουλάχιστον ${m.s('s')} s.',
  'source.blocked': (m) => 'Μια χρονοπρογραμματισμένη έναρξη έρχεται σε λιγότερο από ένα λεπτό: τα πλήκτρα μένουν στον '
      'προβολέα (Space = GO).',
  'source.no_in': (m) => 'Αυτή η ταινία δεν έχει σημείο αρχής: ξεκινά από την αρχή της.',
  'source.no_out': (m) => 'Αυτή η ταινία δεν έχει σημείο τέλους: παίζει ως το τέλος της.',
  'source.no_editor': (m) => 'Κανένα αρχείο προβολής ανοιχτό: τα σημεία αρχής και τέλους δεν γράφονται.',
  'source.nothing_to_undo': (m) => 'Τίποτα για αναίρεση.',
  'source.undo_gone': (m) => 'Αυτή η ταινία δεν είναι πια στη λίστα.',
  'source.undone': (m) => 'Αναιρέθηκε: ${m.s('title')}',
  // 0.50.0 (P16, item 23e): a removal's note when another change came after it
  'source.undo_not_last': (m) => 'Αυτή η αλλαγή δεν είναι πια η τελευταία: αναιρέστε την από το μενού Επεξεργασία (Ctrl+Z).',
  // P11e: the Edit panel.
  'edit.overlap_number': (m) => 'Η επικάλυψη είναι αριθμός δευτερολέπτων (για παράδειγμα 5 ή 2,5).',
  'edit.overlap_range': (m) => 'Η επικάλυψη είναι από 0 έως ${m.s('max')} s.',
  // The projector window (one screen).
  'projector.window_note': (m) => '${_why(m)}: το παράθυρο του προβολέα άνοιξε ως παράθυρο σε αυτή την οθόνη. Το Shift+F11 το '
      'κάνει πλήρη οθόνη· το Esc ή το F11 μέσα του το ξανακάνουν παράθυρο.',
  'projector.why_one': (m) => _whyOf(m.code, m),
  'projector.why_no_screen': (m) => _whyOf(m.code, m),
  'projector.why_out_of_range': (m) => _whyOf(m.code, m),
  'projector.why_duplicate': (m) => _whyOf(m.code, m),
  'projector.why_primary': (m) => _whyOf(m.code, m),
};
