// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The core's messages (player_core's `Msg`) in Greek, by their code (the design notes of the player
/// "Languages"). English needs no table: the core's own text is English. A code missing here shows
/// in English (test/l10n_test.dart lists every code of the core and finds the missing ones).
library;

import 'package:player_core/player_core.dart';

import 'el_checks.dart';
import 'el_hall.dart';
import 'el_laptop.dart';
import 'el_projector.dart';
import 'el_source.dart';
import 'kit_strings_el.dart';

/// A message's Greek text from its values.
typedef ElText = String Function(Msg m);

/// The Greek text of [m]; null for a code without one.
String? elMessage(Msg m) => (elCore[m.code] ?? elChecks[m.code] ?? elHall[m.code] ?? elProjector[m.code] ?? elSource[m.code] ?? elLaptop[m.code])?.call(m);

/// A value of [m] that is itself a message (a reason inside a reason) in Greek; a plain value as it is.
String elSub(Msg m, String key) {
  final v = m.args[key];
  final inner = v is Msg ? v : Msg.fromJson(v);
  if (inner != null) return elMessage(inner) ?? inner.en;
  return v == null ? '' : '$v';
}

/// The broadcasts whose names change ([m]'s `changes`, as NameChange.toJson): "Cinema KIDS ->
/// Cinema CLEAR (Καθαρός διάλογος)" (names and program info are the hub's texts: they stay as they are).
String elNameChanges(Msg m) => [
      for (final c in (m.args['changes'] as List?) ?? const [])
        if (c is Map) _nameChange(c),
    ].join('· ');

/// P11w (ADR-0025): the film audio plan ([m]'s `plan`, as PlanChange.toJson) in Greek: "Σχέδιο ήχου
/// ταινίας: 9 ροές κινητών, 8 από το Inclusia στα 64 kbit/s, 1 από τον φορητό"; '' without one.
String elFilmPlan(Object? p) {
  if (p is! Map) return '';
  final n = p['streams'] is int ? p['streams'] as int : 0;
  final hub = p['hub_encoded'] ?? 0, lap = p['laptop_encoded'] is int ? p['laptop_encoded'] as int : 0;
  final b = StringBuffer(n == 0
      ? 'Σχέδιο ήχου ταινίας: καμία ροή κινητών'
      : p['card'] == true
          ? 'Σχέδιο ήχου ταινίας: $n ${n == 1 ? 'ροή' : 'ροές'} κινητών, όλες από την κάρτα κωδικοποιητή στα ${p['kbps']} kbit/s'
      : p['encoder'] == true
          ? 'Σχέδιο ήχου ταινίας: $n ${n == 1 ? 'ροή' : 'ροές'} κινητών, κωδικοποιούνται από την κάρτα κωδικοποιητή'
          : 'Σχέδιο ήχου ταινίας: $n ${n == 1 ? 'ροή' : 'ροές'} κινητών, $hub από το Inclusia στα ${p['kbps']} kbit/s');
  if (lap > 0) b.write(', $lap από τον φορητό');
  final k = p['hub_encode_max'];
  if (k is Map) b.write(' (το Inclusia κωδικοποιεί έως ${k['to'] == 0 ? 'την προεπιλογή του' : k['to']})');
  final q = p['quality'];
  if (q is Map) b.write('· ποιότητα ${q['to'] == 'auto' ? 'αυτόματη' : q['to']}');
  final ui = p['ui_lang'];
  if (ui is Map) b.write('· γλώσσα οθόνης αφής ${'${ui['to']}'.isEmpty ? 'η ενσωματωμένη' : ui['to']}');
  final ns = [for (final x in (p['not_sent'] as List?) ?? const []) '$x'];
  if (ns.isNotEmpty) b.write('· δεν στέλνονται (χωρίς τον κωδικοποιητή του φορητού το Inclusia στέλνει έως 8 ροές κινητών): ${ns.join(', ')}');
  // 0.53.0 (P20): the hall row, as the hub's status line says it
  final lo = p['line_out'];
  if (lo is Map) b.write('. ${elLineOutText(lo['to'])}');
  return '$b';
}

/// 0.53.0 (P20): a `[line_out]` (LineOut.toJson()) in the hub's words, as lineOutText() in English (no full stop):
/// `Έξοδος γραμμής: USB 1+2 στερεοφωνικά, -6 dB`.
String elLineOutText(Object? lo) {
  if (lo is! Map) return '';
  int n(String k, int d) => lo[k] is int ? lo[k] as int : d;
  final level = lo['level_db'] is int ? ', ${lo['level_db']} dB' : '';
  final l = n('usb_channel', -1), r = n('usb_channel_r', -1);
  return switch (lo['source']) {
    'off' => 'Έξοδος γραμμής: κλειστή',
    'usb' when r >= 0 => 'Έξοδος γραμμής: USB ${l + 1}+${r + 1}${lo['mono'] == true ? ' (μονοφωνικά)' : ' στερεοφωνικά'}$level',
    'usb' => 'Έξοδος γραμμής: USB ${l + 1} (μονοφωνικά)$level',
    _ => 'Έξοδος γραμμής: ροή ${n('stream', 1)}$level',
  };
}

/// 0.53.1 (P21): what the line out plays now (`status.line_out`'s fields, HubLineOut.toJson()) in Greek, as the hub's
/// own line says it in English (`Έξοδος γραμμής: USB 1+2 στερεοφωνικά, -6 dB.`); [fallback] (the hub's English line)
/// without the fields.
String elHubLineOut(Object? lo, String fallback) {
  if (lo is! Map) return fallback;
  int n(String k, int d) => lo[k] is int ? lo[k] as int : d;
  final l = n('usb_channel', -1), r = n('usb_channel_r', -1), level = n('level_db', 0);
  final tail = '${level != 0 ? ', $level dB' : ''}${lo['muted'] == true ? ', σε σίγαση' : ''}.';
  final mono = lo['mono'] == true ? ' (μονοφωνικά)' : ' στερεοφωνικά';
  return switch (lo['state']) {
    'absent' => 'Χωρίς έξοδο γραμμής.',
    'off' => 'Έξοδος γραμμής: κλειστή.',
    'error' => 'Έξοδος γραμμής: η πλακέτα δεν απαντά.',
    _ => switch (lo['source']) {
        'usb' => 'Έξοδος γραμμής: USB ${l + 1}${r >= 0 ? '+${r + 1}' : ''}$mono$tail',
        _ => 'Έξοδος γραμμής: ${'${lo['name'] ?? ''}'.isEmpty ? 'ροή ${n('stream', 1)}' : lo['name']}$mono$tail',
      },
  };
}

String _plan(Msg m) {
  final t = elFilmPlan(m.args['plan']);
  return t.isEmpty ? '' : ' $t.';
}

/// 0.52.1 (P19): the film's empty Auracast places kept on air in show mode (`on_air`), at the message's end ('' without).
///
/// 0.54.0 (P24): the layout's sentence first ([elLayout]).
String elOnAir(Msg m) => '${elLayout(m)}${_elOnAir(m)}';

/// 0.54.0 (P24): a 16-channel layout in a few words (film_names.dart `sixteenLayoutShort`).
String _layoutShortEl(String? l) => switch (l) {
      'hall16' => 'το ζεύγος της αίθουσας κοινό (USB 1+2, και το Auracast 1)',
      'hall16c' => 'το ζεύγος της αίθουσας με αντίγραφο (USB 1+2· το Auracast 1 στο USB 3)',
      'mono16' => 'δεκαέξι μονοφωνικές εκδοχές (χωρίς δικό της ζεύγος η αίθουσα)',
      _ => 'δικές του δρομολογήσεις',
    };

/// 0.54.0 (P24): the layout moved (`layout_moved`) or kept in show mode (`layout_kept`, `layout_hub`) ('' without).
String elLayout(Msg m) {
  if (m.args['layout_moved'] != null) return ' Οι δρομολογήσεις του Inclusia πήγαν σε ${_layoutShortEl(m.s('layout_moved'))}.';
  if (m.args['layout_kept'] == null) return '';
  return ' Η διάταξη της αίθουσας περιμένει: το Inclusia κρατά τις δρομολογήσεις του στη λειτουργία προβολής (δρομολογεί '
      '${_layoutShortEl(m.args['layout_hub'] as String?)}). Βγείτε από τη λειτουργία προβολής ανάμεσα στις ταινίες για να έρθει '
      '${_layoutShortEl(m.s('layout_kept'))}, ή διαλέξτε τη διάταξη του Inclusia στις Ρυθμίσεις > Inclusia.';
}

String _elOnAir(Msg m) {
  final s = [for (final x in (m.args['on_air'] as List?) ?? const []) slotWord('$x', el: true)];
  if (s.isEmpty) return '';
  return ' ${s.join(', ')}: δεν ${s.length == 1 ? 'χρησιμοποιείται' : 'χρησιμοποιούνται'} σε αυτή την ταινία· το Inclusia '
      '${s.length == 1 ? 'την κρατά' : 'τις κρατά'} στον αέρα στη λειτουργία προβολής.';
}

/// 0.52.1 (P19): the film's real versions whose broadcast is off in Inclusia's profile (`profile_off`), at the end ('' without).
String elProfileOff(Msg m) {
  final s = [for (final x in (m.args['profile_off'] as List?) ?? const []) slotWord('$x', el: true)];
  if (s.isEmpty) return '';
  final one = s.length == 1;
  return ' ${s.join(', ')}: ${one ? 'η μετάδοσή της είναι κλειστή' : 'οι μεταδόσεις τους είναι κλειστές'} στο προφίλ του Inclusia, οπότε '
      '${one ? 'αυτή η εκδοχή δεν πηγαίνει' : 'αυτές οι εκδοχές δεν πηγαίνουν'} στα ακουστικά Auracast (Προφίλ, για να ${one ? 'ανοίξει' : 'ανοίξουν'}).';
}

/// 0.52.1 (P19): the pre-show check's empty Auracast places (`not_used`) ('' without).
String elNotUsed(Msg m) {
  final s = [for (final x in (m.args['not_used'] as List?) ?? const []) slotWord('$x', el: true)];
  if (s.isEmpty) return '';
  return '· δεν ${s.length == 1 ? 'χρησιμοποιείται' : 'χρησιμοποιούνται'} σε αυτή την ταινία: ${s.join(', ')} '
      '(${s.length == 1 ? 'κλείνει' : 'κλείνουν'} ανάμεσα στις ταινίες· το Inclusia ${s.length == 1 ? 'την κρατά' : 'τις κρατά'} στον αέρα στη '
      'λειτουργία προβολής)';
}

// 0.46.0 (P12q): the move onto the one S31's board (`on_board`), at the message's end.
String _board(Msg m) {
  final b = m.args['on_board'];
  return b is String ? ' Οι μεταδόσεις πέρασαν στη μονάδα πομπού ${b == 'B' ? 2 : 1} (πλακέτα $b, θέσεις 0..3: ένα S31).' : '';
}

String _nameChange(Map<Object?, Object?> c) {
  final from = c['from'] is Map ? c['from']! as Map : const {};
  final to = c['to'] is Map ? c['to']! as Map : const {};
  final phone = c.containsKey('phone');
  // P11q: a phone-only stream switched off, or on; 0.52.1 (P19): a broadcast too (an empty place of the film)
  if (c['enable'] == false) return phone ? '${from['name']} (μόνο κινητά) κλείνει' : '${from['name']} κλείνει: δεν χρησιμοποιείται σε αυτή την ταινία';
  final what = [
    if ('${to['program_info'] ?? ''}'.isNotEmpty) '${to['program_info']}',
    if (to['lang'] != from['lang'] && '${to['lang'] ?? ''}'.isNotEmpty) '${to['lang']}',
    if (phone) 'μόνο κινητά',
    if (!phone && c['enable'] == true) 'ανοίγει',
  ];
  final name = from['name'] == to['name'] || (c['enable'] == true && '${from['name'] ?? ''}'.isEmpty)
      ? '${to['name']}'
      : '${from['name']} -> ${to['name']}';
  return '$name${what.isEmpty ? '' : ' (${what.join(', ')})'}';
}

/// P11q: a USB layout in Greek.
String _layoutEl(String l) => switch (l) {
      'mono8' => 'οκτώ μονοφωνικές εκδοχές (4 Auracast + 4 μόνο για κινητά)',
      'mono4' => 'τέσσερις μονοφωνικές εκδοχές',
      _ => 'τέσσερα στερεοφωνικά ζεύγη',
    };

/// A decimal number or a duration of the core ("0.4 s", "3 min 12 s") with the Greek decimal comma.
/// 0.46.3 (P12t): why the show does not write Inclusia's profile (handsOffWords in Greek); [check]: the pre-show row's
/// words for the show's switch.
String elHandsOffWords(String by, {bool check = false}) => switch (by) {
      'rehearsal' => 'μια πρόβα δεν το γράφει, εκτός αν το λέει η προβολή',
      'test' => 'μια δοκιμαστική προβολή δεν το γράφει, εκτός αν το λέει η προβολή',
      _ => check ? 'ρύθμιση της προβολής' : 'Ρυθμίσεις, Inclusia',
    };

/// 0.46.3 (P12t): ", 35,4 % του καναλιού" from a kit.air_* message's `pct`; '' without it.
String _elShare(Msg m) => m.s('pct').isEmpty ? '' : ', ${elDec(m.s('pct'))} % του καναλιού';

String elDec(String s) => s.replaceAll('.', ',');

/// "2026-10-01" as "1 Οκτωβρίου 2026".
String elIsoDate(String iso) {
  const months = [
    'Ιανουαρίου', 'Φεβρουαρίου', 'Μαρτίου', 'Απριλίου', 'Μαΐου', 'Ιουνίου', //
    'Ιουλίου', 'Αυγούστου', 'Σεπτεμβρίου', 'Οκτωβρίου', 'Νοεμβρίου', 'Δεκεμβρίου',
  ];
  final p = iso.split('-').map(int.tryParse).toList();
  if (p.length != 3 || p.any((x) => x == null) || p[1]! < 1 || p[1]! > 12) return iso;
  return '${p[2]} ${months[p[1]! - 1]} ${p[0]}';
}

/// The track a message names: `role` is `top`/`bottom` or the show file's `sub_top`/`sub_bottom`.
String _role(Msg m) => m.s('role') == 'top' || m.s('role') == 'sub_top' ? 'πάνω' : 'κάτω';

/// 0.51.0 (P17, ADR-0036): a version kept mono and [why]: "Αυτόματο: μονοφωνικό (why)" under Auto, else
/// "Μονοφωνικό: why" (stereo_plan.dart's monoWhy).
String _elMonoWhy(Msg m, String why) => m.args['auto'] == true ? 'Αυτόματο: μονοφωνικό ($why)' : 'Μονοφωνικό: $why';

String _what(Msg m) => m.args['armed'] == true ? 'είναι σε ετοιμότητα για την έναρξή της' : 'είναι στον προβολέα';

String _pid(Msg m) => m.args['pid'] == null ? '' : ' (pid ${m.s('pid')})';

/// P11k: who started the running mpv (`show-player 0.21.0 <folder>`, or none: an older Show Player).
String _by(Msg m) {
  final by = m.s('by');
  return by == 'an older Show Player' ? 'ένα παλαιότερο Show Player' : by;
}

/// What the hub answered about a confirmation it asked for.
/// A kit request back from a question's values (P9: `command`, `t`, `arg_<key>`).
KitRequest _request(Msg m) => KitRequest(KitCommand.values.byName(m.s('command')),
    presentationMs: m.args['t'] is int ? m.i('t') : null,
    args: {
      for (final e in m.args.entries)
        if (e.key.startsWith('arg_')) e.key.substring(4): e.value,
    });

String _hubResult(String r) => switch (r) {
      'confirmed' || 'done' || 'ok' => 'επιβεβαιώθηκε',
      'declined' || 'refused' || 'cancelled' || 'canceled' => 'απορρίφθηκε',
      'expired' || 'timeout' => 'έληξε',
      _ => r,
    };

/// The engine, the scheduler, the kit, the cues, the clock, the show log and the show file.
final Map<String, ElText> elCore = {
  // A text already in the operator's language (the app's own), or a core text without a code.
  'text': (m) => m.en,

  // ---- the engine (refusals and alarms) ------------------------------------------------------------
  'engine.show_locked': (m) => 'Παίζει ταινία: σταματήστε την πριν ανοίξετε άλλη προβολή.',
  'engine.outputs_locked': (m) => 'ΕΞΟΔΟΣ ΚΛΕΙΔΩΜΕΝΗ: η οθόνη και η έξοδος ήχου δεν αλλάζουν όσο παίζει ταινία.',
  'engine.arm_loaded': (m) => m.args['title'] == null
      ? 'Υπάρχει φορτωμένη ταινία: πρέπει πρώτα να τελειώσει ή να σταματήσει.'
      : 'Υπάρχει φορτωμένη ταινία: η «${m.s('title')}» πρέπει πρώτα να τελειώσει ή να σταματήσει.',
  'engine.not_armed': (m) => 'Καμία ταινία σε ετοιμότητα.',
  'engine.still_loading': (m) => 'η ταινία φορτώνεται ακόμη',
  'engine.audio_failed': (m) => 'ο έλεγχος ήχου απέτυχε: ${elSub(m, 'problem')}',
  'engine.blackout_silent': (m) => 'είναι ενεργό το BLACKOUT με διακοπή του ήχου',
  'engine.resume_loaded': (m) => 'Υπάρχει φορτωμένη ταινία: σταματήστε την πριν τη συνέχεια άλλης.',
  'engine.no_item': (m) => 'Δεν υπάρχει στοιχείο ${m.i('n')}.',
  'engine.film_missing': (m) => 'Η ταινία δεν βρέθηκε: ${m.s('title')} (${m.s('path')})',
  'engine.film_not_found': (m) => 'Η ταινία δεν βρέθηκε: ${m.s('path')}',
  // 0.37.0 (P12d): DCPs.
  'engine.dcp_not_converted': (m) => 'Το «${m.s('title')}» είναι DCP: μετατρέψτε το πρώτα (πριν από την ημέρα της προβολής), μετά παίζει.',
  'engine.dcp_encrypted': (m) => 'Το «${m.s('title')}» είναι κρυπτογραφημένο DCP: θέλει KDM και κινηματογραφικό server· το Show Player δεν μπορεί να το παίξει.',
  'engine.item_removed': (m) => 'Η «${m.s('title')}» αφαιρέθηκε από τη λίστα.',
  'engine.playlist_empty': (m) => 'Η λίστα είναι άδεια.',
  'engine.no_next': (m) => 'Δεν υπάρχει επόμενο στοιχείο.',
  'engine.holding_missing': (m) => 'Η εικόνα αναμονής δεν βρέθηκε (${m.s('path')}): μαύρο στη θέση της',
  'engine.foreign_file': (m) => 'Το mpv παίζει αρχείο που δεν ανήκει σε αυτή την προβολή: ${m.s('path')}',
  'engine.play_error': (m) =>
      'Το mpv δεν μπόρεσε να παίξει ${m.args['title'] == null ? 'την ταινία' : 'την «${m.s('title')}»'}: ${m.s('error')}',
  'engine.no_sound': (m) =>
      'Η «${m.s('title')}» δεν έχει κομμάτι ήχου: παίζει ως εικόνα μόνο, και τίποτα δεν πηγαίνει στο Inclusia και στα κινητά.',
  'engine.reload_failed': (m) => 'Η ταινία δεν φορτώθηκε ξανά: ${m.s('error')}',
  // 0.56.3 (F08): why a film did not start by itself
  'engine.held_blackout': (m) => 'Το BLACKOUT χωρίς ήχο είναι ενεργό',
  'engine.test_film': (m) =>
      'ΕΞΟΔΟΣ ΚΛΕΙΔΩΜΕΝΗ: μια ταινία είναι φορτωμένη (${m.s('title')}). Πρώτα Διακοπή σε μαύρο (Ctrl+.): τα μοτίβα και ο έλεγχος ήχου δεν καλύπτουν ποτέ ταινία.',
  'engine.test_intermission': (m) =>
      'Το διάλειμμα είναι στον προβολέα: τα μοτίβα και ο έλεγχος ήχου περιμένουν να τελειώσει.',
  'engine.test_missing': (m) => 'Το αρχείο του μοτίβου λείπει (${m.s('path')}).',
  'engine.test_error': (m) => 'Το mpv δεν μπόρεσε να παίξει τη δοκιμή: ${m.s('error')}',
  'engine.not_running': (m) => 'Ο προβολέας (mpv) δεν τρέχει.',
  'test.show_mode': (m) =>
      'Η λειτουργία παράστασης είναι πάντα ανοιχτή (Ρυθμίσεις): τα μοτίβα και ο έλεγχος ήχου δεν μπαίνουν σε παράσταση.',
  'test.show_layout': (m) =>
      'Η διάταξη Προβολή είναι για την προβολή: τα μοτίβα και ο έλεγχος ήχου είναι για τις διατάξεις Ρύθμιση (Alt+3) και Πρόβα (Alt+2).',
  'test.none': (m) => 'Δεν υπάρχει εδώ.',
  // P11h: Ραδιόφωνο / Μουσική.
  'music.none': (m) => 'Δεν υπάρχει εδώ.',
  'music.list_json': (m) => 'Η λίστα μουσικής δεν είναι έγκυρο JSON: ${m.s('error')}',
  'music.list_shape': (m) => 'Η λίστα μουσικής πρέπει να είναι αντικείμενο JSON με "entries".',
  'music.list_version': (m) => 'Το "version" της λίστας μουσικής πρέπει να είναι 1 (είναι ${m.s('version')}).',
  'music.list_entries': (m) => 'Η λίστα μουσικής δεν έχει λίστα "entries".',
  'music.list_unwritable': (m) => 'Το αρχείο της λίστας δεν γράφτηκε (${m.s('error')}): χρησιμοποιείται η λίστα που συνοδεύει την εφαρμογή.',
  'music.entry_shape': (m) => 'Η εγγραφή ${m.s('n')} δεν είναι αντικείμενο JSON.',
  'music.entry_id': (m) => 'Εγγραφή ${m.s('n')}: το "id" λείπει ή δεν έχει μόνο πεζά λατινικά, ψηφία, "-", "_" ή ".".',
  'music.entry_dup': (m) => 'Εγγραφή ${m.s('n')}: το id "${m.s('id')}" υπάρχει δύο φορές.',
  'music.entry_name': (m) => 'Η εγγραφή ${m.s('n')} (${m.s('id')}) δεν έχει "name".',
  'music.entry_genre': (m) =>
      'Εγγραφή ${m.s('n')} (${m.s('id')}): το "genre" πρέπει να είναι ένα είδος ή λίστα ειδών (πεζά: ambient, classical, jazz ...).',
  'music.entry_kind': (m) => 'Εγγραφή ${m.s('n')} (${m.s('id')}): το "kind" πρέπει να είναι stream, folder ή m3u.',
  'music.entry_licence': (m) =>
      'Η εγγραφή ${m.s('n')} (${m.s('id')}) δεν έχει "licence": κάθε εγγραφή πρέπει να λέει με ποια άδεια επιτρέπεται να παίξει σε κοινό.',
  'music.entry_url': (m) => 'Εγγραφή ${m.s('n')} (${m.s('id')}): μια ροή χρειάζεται "url" http ή https.',
  'music.entry_path': (m) => 'Εγγραφή ${m.s('n')} (${m.s('id')}): χρειάζεται "path".',
  'music.entry_m3u': (m) => 'Εγγραφή ${m.s('n')} (${m.s('id')}): το "path" μιας εγγραφής m3u πρέπει να τελειώνει σε .m3u ή .m3u8.',
  'music.entry_link': (m) => 'Εγγραφή ${m.s('n')} (${m.s('id')}): το "${m.s('key')}" δεν είναι σύνδεσμος http ή https.',
  'music.entry_checked': (m) => 'Εγγραφή ${m.s('n')} (${m.s('id')}): το "checked" πρέπει να είναι ημερομηνία όπως 2026-10-04.',
  'music.entry_stream_terms': (m) =>
      'Εγγραφή ${m.s('n')} (${m.s('id')}): μια ροή πρέπει να δίνει "licence_url", εκεί όπου οι όροι της επιτρέπουν να παίξει σε κοινό.',
  'music.entry_fallback': (m) =>
      'Το "fallback" πρέπει να είναι εγγραφή φακέλου ή M3U της λίστας (${m.s('fallback')}): αγνοείται, χρησιμοποιείται η πρώτη τοπική λίστα.',
  'music.folder_missing': (m) => 'Ο φάκελος δεν υπάρχει ακόμα: ${m.s('path')}',
  'music.folder_unreadable': (m) => 'Ο φάκελος δεν διαβάζεται: ${m.s('error')}',
  'music.folder_empty': (m) => 'Ο φάκελος δεν έχει ακόμα αρχεία μουσικής (mp3, flac, ogg, opus, m4a, wav): ${m.s('path')}',
  'music.m3u_missing': (m) => 'Το αρχείο της λίστας δεν υπάρχει: ${m.s('path')}',
  'music.m3u_unreadable': (m) => 'Η λίστα δεν διαβάζεται: ${m.s('error')}',
  'music.m3u_empty': (m) => 'Κανένα από τα αρχεία της λίστας δεν βρέθηκε: ${m.s('path')}',
  'music.probe_url': (m) => 'Δεν είναι διεύθυνση http ή https: ${m.s('url')}',
  'music.probe_status': (m) => 'Η ροή απάντησε HTTP ${m.s('status')} ${m.s('reason')}',
  'music.probe_hls': (m) => 'απαντά (ροή HLS)',
  'music.probe_list_empty': (m) => 'Ο σύνδεσμος λίστας δεν δίνει καμία ροή.',
  'music.probe_type': (m) => 'Η διεύθυνση απαντά με ${m.s('type').isEmpty ? 'κάτι' : m.s('type')}, όχι με ροή ήχου.',
  'music.probe_slow': (m) => 'Η ροή έστειλε μόνο ${m.s('bytes')} byte σε ${m.s('s')} s.',
  'music.probe_ok': (m) => 'απαντά${m.s('what').isEmpty ? '' : ': ${m.s('what')}'}',
  'music.probe_timeout': (m) => 'Καμία απάντηση μέσα σε ${m.s('s')} s.',
  'music.probe_error': (m) => 'Καμία απάντηση: ${m.s('error')}',
  'music.tracks': (m) => m.i('n') == 1 ? '1 κομμάτι' : '${m.s('n')} κομμάτια',
  'music.tracks_missing': (m) => '${m.s('n')} κομμάτια (${m.s('missing')} της λίστας δεν βρέθηκαν)',
  'music.gave_up': (m) => 'Η ροή ${m.s('name')} δεν επέστρεψε μετά από ${m.s('tries')} προσπάθειες: η μουσική σταμάτησε.',
  'music.no_track': (m) => 'Κανένα κομμάτι του ${m.s('name')} δεν μπόρεσε να παίξει: η μουσική σταμάτησε.',
  'music.no_tracks': (m) => 'Το ${m.s('name')} δεν έχει τίποτα να παίξει.',
  'music.film': (m) =>
      'ΕΞΟΔΟΣ ΚΛΕΙΔΩΜΕΝΗ: μια ταινία είναι φορτωμένη (${m.s('title')}). Η μουσική δεν παίζει ποτέ πάνω από ταινία: πρώτα Διακοπή σε μαύρο (Ctrl+.), ή ακούστε τη στον φορητό.',
  'music.test': (m) => 'Ένα μοτίβο ή ο έλεγχος ήχου είναι στον προβολέα: αποσύρετέ το πρώτα (Esc).',
  'music.film_playing': (m) => 'Παίζει ταινία: η μουσική περιμένει να τελειώσει (και στον φορητό).',
  'music.armed': (m) => 'Μια ταινία περιμένει σε ετοιμότητα για την έναρξή της: όχι μουσική τώρα.',
  'music.foreign': (m) => 'ένα άλλο mpv χρησιμοποιεί ήδη το ${m.s('pipe')}· ο φορητός το αφήνει ήσυχο',
  'music.cannot_start': (m) => 'το mpv του φορητού δεν ξεκινά (${m.s('path')}): ${m.s('error')}',
  'music.no_ipc': (m) => 'το mpv του φορητού${_pid(m)} δεν άνοιξε το IPC του: ${m.s('error')}',
  'music.no_answer': (m) => 'το mpv του φορητού${_pid(m)} δεν απάντησε: ${m.s('error')}',
  'music.preview_lost': (m) => 'Το mpv του φορητού τερματίστηκε· η Αναπαραγωγή το ξεκινά ξανά.',
  'music.no_laptop_output': (m) => 'Δεν βρέθηκε έξοδος του φορητού εκτός από την κάρτα του Inclusia: ο φορητός δεν παίζει.',
  'test.pattern_failed': (m) => 'Το μοτίβο δεν φτιάχτηκε: ${m.s('error')}',
  'test.sound_failed': (m) => 'Ο ήχος δεν φτιάχτηκε: ${m.s('error')}',
  // 0.21.0 (P11j): the announcements.
  'engine.announce_film': (m) =>
      'ΕΞΟΔΟΣ ΚΛΕΙΔΩΜΕΝΗ: μια ταινία είναι φορτωμένη (${m.s('title')}). Οι ανακοινώσεις δεν παίζουν ποτέ πάνω από ταινία: πρώτα Διακοπή σε μαύρο (Ctrl+.) ή η εικόνα αναμονής (H).',
  'engine.announce_test': (m) => 'Ένα μοτίβο ή ο έλεγχος ήχου είναι στον προβολέα: αποσύρετέ το πρώτα (Esc).',
  'engine.announce_silent': (m) => 'Το BLACKOUT με σταματημένο ήχο είναι ενεργό: σηκώστε το πρώτα (B).',
  'engine.announce_error': (m) => 'Το mpv δεν μπόρεσε να παίξει την ανακοίνωση: ${m.s('error')}',
  'engine.announce_rearm': (m) => 'Η ταινία δεν οπλίστηκε ξανά μετά την ανακοίνωση: ${elSub(m, 'reason')}',
  'voice.no_clip': (m) => 'Η φράση «${m.s('line')}» δεν έχει ηχογράφηση σε καμία γλώσσα.',
  'voice.no_en': (m) =>
      'Τα αγγλικά δεν έχουν ηχογραφηθεί ακόμη: οι μεταδόσεις που θα άκουγαν αγγλικά ακούν την ελληνική φράση (οι αγγλικές έρχονται σε επόμενη έκδοση).',
  'voice.hall_unknown': (m) =>
      'Το ηχείο του Inclusia δεν παίζει κανάλι τώρα (η τοπική ακρόαση κλειστή, ή το Inclusia δεν ακούγεται): μόνο οι μεταδόσεις την ακούν, η καθεμία στη γλώσσα της.',
  'voice.write_failed': (m) => 'Η ανακοίνωση δεν φτιάχτηκε: ${m.s('error')}',
  'voice.none': (m) => 'Δεν είναι διαθέσιμο εδώ.',
  'engine.end_refused': (m) => 'Τέλος της «${m.s('title')}»: ${elSub(m, 'reason')}',
  'engine.end_failed': (m) => 'Τέλος της «${m.s('title')}»: ${m.s('error')}',
  'engine.edit_remove_loaded': (m) =>
      'Η «${m.s('title')}» ${_what(m)}: δεν αφαιρείται. Σταματήστε την πρώτα (Ctrl+.).',
  'engine.edit_move_loaded': (m) =>
      'ΕΞΟΔΟΣ ΚΛΕΙΔΩΜΕΝΗ: η «${m.s('title')}» ${_what(m)} και κρατά τη θέση της στη λίστα.',
  'engine.edit_film_loaded': (m) =>
      'Η «${m.s('title')}» ${_what(m)}: η ταινία της δεν αλλάζει. Σταματήστε την πρώτα (Ctrl+.).',
  // 0.32.0 (P11x): the venue switch guard.
  'engine.venue_blocked_armed': (m) =>
      '${m.args['title'] == null ? 'Μια ταινία' : '«${m.s('title')}»'} είναι οπλισμένη για την προγραμματισμένη εκκίνησή της: ο χώρος '
      'δεν αλλάζει τώρα. Αφοπλίστε τη ή σταματήστε τη πρώτα.',
  'engine.venue_blocked_loaded': (m) => 'Η «${m.s('title')}» είναι φορτωμένη: ο χώρος δεν αλλάζει τώρα. Σταματήστε τη πρώτα (Ctrl+.).',
  'engine.venue_blocked_intermission': (m) => 'Το διάλειμμα τρέχει: ο χώρος δεν αλλάζει τώρα.',
  // 0.33.0 (P11y): pre-show templates.
  'engine.edit_from_template': (m) => 'Το «${m.s('title')}» προέρχεται από το πρότυπο «${m.s('template')}»: αλλάξτε το πρότυπο (Ρυθμίσεις > '
      'Πριν την ταινία) ή το «πριν την ταινία» της ταινίας (Επιθεωρητής > Αναπαραγωγή).',
  'engine.intermission_picture': (m) => 'Η εικόνα δεν βρέθηκε (${m.s('path')}): η διαφάνεια διαλείμματος στη θέση της',
  // 0.44.0 (P12m): the slides' look.
  'slide.look_logo': (m) => 'Το λογότυπο των διαφανειών δεν μπόρεσε να χρησιμοποιηθεί (${m.s('path')}: ${m.s('why')}): οι διαφάνειες '
      'χωρίς αυτό',
  'slide.look_background': (m) => 'Η εικόνα φόντου των διαφανειών δεν μπόρεσε να χρησιμοποιηθεί (${m.s('path')}: ${m.s('why')}): '
      'οι διαφάνειες χωρίς αυτήν',
  'sched.pre_show': (m) => 'παίζει ό,τι προηγείται: η ταινία ακολουθεί',
  // 0.34.0 (P12a): the lights.
  'lights.kit_not_yet': (m) => 'η διαδρομή φώτων του κιτ (ADR-0018) δεν είναι ακόμη διαθέσιμη',
  'lights.osc_no_scene': (m) => 'η κονσόλα δεν έχει μήνυμα για τη σκηνή ${m.s('scene')}',
  'lights.osc_no_address': (m) => 'δεν δόθηκε διεύθυνση κονσόλας (lights.osc.address)',
  'lights.osc_failed': (m) => 'OSC προς ${m.s('to')}: ${m.s('error')}',
  'lights.dmx_failed': (m) => 'έξοδος ${m.s('kind')}: ${m.s('error')}',
  'lights.http_nothing': (m) => 'καμία λάμπα για αποστολή (${[for (final x in (m.args['missing'] as List?) ?? const []) '$x'].join(', ')})',
  'lights.http_failed': (m) => '${m.s('failed')} από ${m.s('of')} λάμπες δεν απάντησαν: ${[for (final x in (m.args['errors'] as List?) ?? const []) '$x'].join('; ')}',
  'lights.hue_pair': (m) => 'η γέφυρα απάντησε: ${m.s('said')}',
  'lights.held': (m) => 'το LIGHTS UP είναι κρατημένο: αφήστε το πρώτα',
  'lights.none': (m) => 'δεν υπάρχουν φώτα εδώ',
  // 0.35.0 (P12b): the sound processor.
  'sound.failed': (m) => 'σφάλμα στο ${m.s('what')}: ${m.s('error')}',
  'sound.no_inputs': (m) => 'αυτή η συσκευή δεν έχει επιλογή εισόδου εδώ',
  'sound.qsys_control': (m) => 'δεν δόθηκε control του Q-SYS για το ${m.s('control')}',
  'sound.companion_button': (m) => 'δεν δόθηκε κουμπί του Companion για το ${m.s('button')}',
  'sound.over_ceiling': (m) => 'το ${m.s('target')} είναι πάνω από το ανώτατο ${m.s('ceiling')}: απορρίπτεται',
  'sound.confirm_rise': (m) => 'το ${m.s('target')} είναι πάνω από την αναφορά ${m.s('reference')}: επιβεβαιώστε την άνοδο',
  'sound.unknown_level': (m) => 'η στάθμη τώρα δεν είναι γνωστή: φέρτε τη πρώτα στην αναφορά ή κάτω από αυτή',
  'sound.mismatch': (m) => 'στάλθηκε ${m.s('set')}, η συσκευή λέει ${m.s('read')}',
  'app.sound_failed': (m) => 'Επεξεργαστής ήχου (${m.s('what')}): ${m.args['error'] is Msg ? (m.args['error'] as Msg).en : m.s('error')}',
  'app.lights_failed': (m) => 'Φώτα αίθουσας (${m.s('scene')}): ${m.args['error'] is Msg ? (m.args['error'] as Msg).en : m.s('error')}',
  'app.pre_show_announce': (m) => 'Η ανακοίνωση «${m.s('id')}» του «πριν την ταινία» δεν υπάρχει στη βιβλιοθήκη φωνής',
  'engine.edit_outputs_locked': (m) =>
      'ΕΞΟΔΟΣ ΚΛΕΙΔΩΜΕΝΗ: ο προβολέας και η έξοδος ήχου δεν αλλάζουν όσο υπάρχει φορτωμένη ταινία.',
  'engine.apply_removed': (m) => 'Η «${m.s('title')}» είναι στον προβολέα: δεν αφαιρείται.',
  'engine.apply_film': (m) => 'Η «${m.s('title')}» είναι στον προβολέα: η ταινία της δεν αλλάζει.',
  'engine.in_after_out': (m) => 'Το σημείο αρχής πρέπει να είναι πριν από το σημείο τέλους (${m.s('out')}).',
  'engine.out_before_in': (m) => 'Το σημείο τέλους πρέπει να είναι μετά το σημείο αρχής (${m.s('in')}).',
  'engine.length_unknown': (m) => 'Η διάρκεια της ταινίας δεν είναι ακόμη γνωστή.',
  'engine.armed_waits': (m) => 'Η ταινία είναι σε ετοιμότητα για την έναρξή της: περιμένει στο σημείο αρχής της.',
  'engine.no_subs': (m) => 'Η «${m.s('title')}» δεν έχει ${_role(m)} υποτίτλους.',
  'engine.subs_problem': (m) => 'Υπότιτλοι της «${m.s('title')}»: ${elSub(m, 'problem')}',
  'engine.subs_failed': (m) =>
      'Υπότιτλοι της «${m.s('title')}»: το ${m.s('path')} δεν ετοιμάστηκε (${m.s('error')})',
  'engine.embedded_missing': (m) => '«${m.s('title')}»: η ταινία δεν έχει πια κομμάτι υποτίτλων σαν το επιλεγμένο '
      '${_role(m)} (${elTrackLabel(m.args['track'])}): οι ${_role(m)} υπότιτλοι μένουν κλειστοί. Διαλέξτε ξανά στον '
      'Επιθεωρητή (E).',
  'engine.embedded_ambiguous': (m) => '«${m.s('title')}»: η ταινία έχει πολλά κομμάτια υποτίτλων σαν το επιλεγμένο '
      '${_role(m)} (${elTrackLabel(m.args['track'])}) και κανένα στη θέση του: οι ${_role(m)} υπότιτλοι μένουν κλειστοί. '
      'Διαλέξτε ξανά στον Επιθεωρητή (E).',
  'engine.subs_not_loaded': (m) => 'Το mpv δεν φόρτωσε τους ${_role(m)} υποτίτλους: ${m.s('path')}',
  // 0.57.0 (A, C)
  'engine.subs_live_failed': (m) =>
      'Οι υπότιτλοι δεν άλλαξαν τώρα στην ταινία: ${m.s('error')}. Η αλλαγή ισχύει στην επόμενη φόρτωση.',
  'engine.apply_armed': (m) => 'Η «${m.s('title')}» είναι σε ετοιμότητα: ο νέος ήχος της ισχύει πριν ξεκινήσει.',
  'engine.apply_ended': (m) => 'Η «${m.s('title')}» τελείωσε: ο νέος ήχος της ισχύει στην επόμενη έναρξή της.',
  'engine.apply_nothing': (m) => 'Δεν υπάρχει κάτι να εφαρμοστεί: η «${m.s('title')}» παίζει ήδη με αυτόν τον ήχο.',
  // 0.57.0 (F)
  'engine.reset_loaded': (m) => 'Μια ταινία είναι φορτωμένη: σταματήστε την (Εικόνα αναμονής) πριν από την επαναφορά.',
  'engine.reset_intermission': (m) => 'Τρέχει διάλειμμα: τερματίστε το πριν από την επαναφορά.',
  // 0.57.0 (E)
  'show.disk_changed_aside': (m) => 'Το αρχείο προβολής άλλαξε στον δίσκο (το έγραψε άλλο πρόγραμμα): η αλλαγή σας ΔΕΝ '
      'είναι μέσα του. Αποθηκεύτηκε δίπλα του ως ${m.s('aside')}. Φορτώστε ξανά το αρχείο προβολής (Ctrl+O, ή Επαναφόρτωση '
      'στην προειδοποίηση) για να πάρετε το νέο αρχείο.',
  'show.reload_item_gone': (m) => 'Το αρχείο προβολής δεν φορτώθηκε ξανά: δεν έχει πια την «${m.s('title')}», που είναι '
      'στον προβολέα. Η ταινία συνεχίζει να παίζει· φορτώστε το ξανά όταν τελειώσει.',
  'show.reload_film_changed': (m) => 'Το αρχείο προβολής δεν φορτώθηκε ξανά: δίνει στην «${m.s('title')}», που είναι στον '
      'προβολέα, άλλη ταινία. Η ταινία συνεχίζει να παίζει· φορτώστε το ξανά όταν τελειώσει.',
  'engine.not_connected': (m) => 'Η μηχανή (mpv) δεν είναι συνδεδεμένη.',
  'engine.no_film': (m) => 'Καμία ταινία φορτωμένη.',

  // ---- the audio check after a film loads (show.ps1's step 5) ---------------------------------------
  'audio.no_output': (m) => 'το mpv δεν άνοιξε την έξοδο ήχου μέσα σε ${m.i('s')} s'
      '${m.args['hub'] == true ? ' (απορρίφθηκε η αποκλειστική χρήση; άλλο πρόγραμμα στην κάρτα;)' : ''}',
  // 0.56.3 (F07): the cause and what to do; the technical part in the alarm's Details
  'audio.no_hub_card': (m) => 'Η κάρτα ήχου USB του Inclusia δεν βρέθηκε: η ταινία παίζει στον ήχο αυτού του φορητού (την '
      'προεπιλεγμένη έξοδο των Windows), και το Inclusia, τα ακουστικά και τα κινητά δεν παίρνουν τίποτα. Συνδέστε το καλώδιο '
      'USB του Inclusia και φορτώστε ξανά την ταινία',
  'audio.driver': (m) => "ο οδηγός εξόδου ήχου είναι '${m.s('ao')}', όχι ${m.s('want')}",
  'audio.format': (m) => 'η έξοδος είναι ${m.s('out')}, όχι ${m.s('want')}',
  'audio.converts': (m) => 'το mpv μετατρέπει τον ήχο: αποκωδικοποιημένος ${m.s('in')} -> έξοδος ${m.s('out')}',
  'audio.volume': (m) => 'η ένταση είναι ${m.s('v')}, όχι ${m.args['want'] ?? 100}',
  // P11c: the intermission, the split, the fades.
  'engine.intermission_not_armed': (m) => 'Ένα διάλειμμα δεν έχει χρονοπρογραμματισμένη έναρξη.',
  'engine.edit_split_playing': (m) => 'Η «${m.s('title')}» ${m.args['armed'] == true ? 'είναι σε ετοιμότητα' : 'είναι στον προβολέα'}: '
      'δεν κόβεται τώρα. Για διάλειμμα τώρα: ΔΙΑΛΕΙΜΜΑ ΤΩΡΑ (Ctrl+I)· ή κόψτε την όταν σταματήσει.',
  'engine.edit_join_loaded': (m) => 'Η «${m.s('title')}» είναι στον προβολέα: τα μέρη της δεν ενώνονται τώρα. Σταματήστε την πρώτα (Ctrl+.).',
  'engine.edit_intermission_running': (m) =>
      'Το διάλειμμα τρέχει: το στοιχείο του και η ταινία μετά από αυτό μένουν μέχρι να τελειώσει.',
  'engine.intermission_slide': (m) => 'Η διαφάνεια του διαλείμματος δεν φτιάχτηκε: ${m.s('error')}',
  'engine.music_missing': (m) => 'Η μουσική του διαλείμματος δεν βρέθηκε (${m.s('path')}): σιωπή στη θέση της',
  'engine.intermission_armed': (m) => 'Η ταινία περιμένει τη χρονοπρογραμματισμένη έναρξή της: δεν υπάρχει τίποτα να διακοπεί.',
  'engine.intermission_not_started': (m) => 'Η ταινία δεν έχει ξεκινήσει ακόμη.',
  'engine.intermission_ended': (m) => 'Η ταινία είναι στο τέλος της: το επόμενο στοιχείο είναι στη λίστα.',
  'engine.intermission_running': (m) => 'Ένα διάλειμμα τρέχει ήδη.',
  'engine.no_intermission': (m) => 'Κανένα διάλειμμα δεν τρέχει.',
  'engine.intermission_prepare': (m) => 'Η ταινία μετά το διάλειμμα δεν φορτώθηκε: ${elSub(m, 'reason')}',
  'engine.intermission_auto': (m) => 'Η ταινία δεν ξεκίνησε μόνη της μετά το διάλειμμα: ${elSub(m, 'reason')}. Το GO (Space) την ξεκινά.',
  'slide.intermission_failed': (m) => 'Η διαφάνεια του διαλείμματος δεν φτιάχτηκε: ${m.s('error')}',
  'audio.muted': (m) => 'σε σίγαση',
  'audio.speed': (m) => 'η ταχύτητα είναι ${elDec(m.s('v'))}, όχι 1',
  'audio.filters': (m) => 'υπάρχουν φίλτρα ήχου',
  'audio.laptop_layout': (m) => 'η έξοδος του φορητού παίζει ${m.s('out')}, όχι στερεοφωνικά',
  // 0.43.0 (P12l): the hall output without Inclusia
  'audio.hall_layout': (m) => 'η έξοδος της αίθουσας παίζει ${m.s('out')}, όχι ${m.s('want')}',
  'audio.no_hall_device': (m) => 'καμία συσκευή ήχου εκτός από την κάρτα του Inclusia: η ταινία παίζει χωρίς ήχο',
  'engine.hall_move_failed': (m) => 'Ο ήχος δεν μπόρεσε να περάσει στην έξοδο της αίθουσας: ${m.s('error')}',
  // 0.57.3 (Q2)
  'engine.display_rate_failed': (m) => 'Η συχνότητα της οθόνης του προβολέα δεν μπόρεσε να αλλάξει πριν την ταινία: ${m.s('error')}',
  'display_rate.no_mode': (m) =>
      'Η οθόνη του προβολέα δεν έχει συχνότητα για ${m.s('fps')} fps στα ${m.s('w')}x${m.s('h')}: μένει στα ${m.s('hz')} Hz.',
  'display_rate.switching': (m) => 'Η οθόνη του προβολέα πηγαίνει στα ${m.s('hz')} Hz για ${m.s('title')} (${m.s('fps')} fps)...',
  'display_rate.failed': (m) =>
      'Η οθόνη του προβολέα δεν μπόρεσε να πάει στα ${m.s('hz')} Hz: ${m.s('error')}. Μένει στα ${m.s('from')} Hz.',
  'engine.sound_switch_failed': (m) => 'Η έξοδος ήχου δεν μπόρεσε να αλλάξει πριν την ταινία: ${m.s('error')}',
  // 0.51.0 (P17)
  'engine.prepare_failed': (m) => 'Το Inclusia δεν μπόρεσε να προετοιμαστεί πριν την ταινία: ${m.s('error')}',
  'inclusia.preparing': (m) => 'Προετοιμασία του Inclusia για ${m.s('title')}...',
  'inclusia.not_prepared': (m) => '${m.s('title')}: ξεκινά, αλλά το Inclusia δεν ήταν έτοιμο: ${[
        if (m.args['plan'] == true) 'το πλάνο της${m.args['why'] == null ? ' (καμία απάντηση εγκαίρως)' : ' (${m.s('why')})'}',
        if (m.args['lists'] == true) 'οι υπότιτλοί της για τα κινητά',
      ].join(' και ')}.',
  'sound.note.pending_hub': (m) => 'Το ${m.s('name')} είναι συνδεδεμένο: ο ήχος πηγαίνει σε αυτό από την επόμενη ταινία',
  'sound.note.pending_hall': (m) => 'Η κάρτα του Inclusia δεν είναι συνδεδεμένη: η επόμενη ταινία παίζει στο '
      '${m.args['name'] == null ? 'καμία συσκευή ήχου' : m.s('name')}',
  'sound.note.moved': (m) => 'Η κάρτα του Inclusia χάθηκε στο ${m.s('at')}: αυτή η ταινία παίζει στην έξοδο της αίθουσας',
  'sound.hub_lost': (m) => 'Η κάρτα ήχου USB του Inclusia χάθηκε στη διάρκεια της ταινίας στο ${m.s('at')}: ο ήχος πέρασε στο '
      '${m.args['name'] == null ? 'καμία συσκευή ήχου' : m.s('name')}· τα κινητά και το Auracast δεν παίρνουν τίποτα',
  // 0.51.0 (P17, ADR-0036): the Sound switch's result and why per version, the consequences, the summary
  'sound.mono': (m) => m.args['chosen'] == true ? 'Μονοφωνικό (δική σας επιλογή)' : 'Μονοφωνικό',
  'sound.stereo': (m) => m.args['auto'] == true
      ? 'Αυτόματο: στερεοφωνικό'
      : (m.args['chosen'] == true ? 'Στερεοφωνικό (δική σας επιλογή)' : 'Στερεοφωνικό'),
  'sound.auto_mono_track': (m) => m.args['known'] == false
      ? 'Αυτόματο: μονοφωνικό (το κομμάτι της δεν έχει διαβαστεί ακόμη)'
      : 'Αυτόματο: μονοφωνικό (το κομμάτι της είναι μονοφωνικό)',
  'sound.hub_mono': (m) => _elMonoWhy(m, m.s('text').isNotEmpty ? m.s('text') : 'αυτό το Inclusia στέλνει κάθε εκδοχή μονοφωνικά'),
  'sound.auto_auracast': (m) =>
      'Αυτόματο: μονοφωνικό (το Auracast γίνεται στερεοφωνικό μόνο αν επιλέξετε Στερεοφωνικό: παίρνει δύο θέσεις)',
  'sound.auracast_mono': (m) => m.args['auto'] == true
      ? 'Αυτόματο: μονοφωνικό (στο Auracast· το στερεοφωνικό δουλεύει στις εκδοχές μόνο για κινητά)'
      : 'Μονοφωνικό στο Auracast: το στερεοφωνικό δουλεύει στις εκδοχές μόνο για κινητά· αυτή η εκδοχή είναι στο Auracast, οπότε μένει '
          'μονοφωνική εκεί (βγάλτε το σημάδι από το Auracast για να σταλεί στερεοφωνικά στα κινητά)',
  'sound.no_encoder': (m) => _elMonoWhy(m, 'το Inclusia στέλνει έως ${m.i('n')} στερεοφωνικές ροές κινητών'),
  'sound.no_room': (m) => _elMonoWhy(m, 'δεν υπάρχει χώρος: USB ${m.i('used')} από ${m.i('places')}'),
  'sound.no_slots': (m) => _elMonoWhy(m, 'δεν απομένουν δύο θέσεις Auracast'),
  'sound.no_layout': (m) => _elMonoWhy(m, 'αυτή η διάταξη της κάρτας ήχου δεν έχει στερεοφωνικές θέσεις'),
  'sound.note.hoh': (m) => 'Η εκδοχή για βαρήκοους σε στερεοφωνικό: πολλά ακουστικά βαρηκοΐας δέχονται μόνο μονοφωνικό ήχο τυπικής ποιότητας',
  'sound.note.ad': (m) => 'Η ακουστική περιγραφή σε στερεοφωνικό: για ακουστικά κεφαλής· όποιος έχει ένα μόνο ακουστικό βαρηκοΐας '
      'ακούει τη μία πλευρά',
  'sound.note.spoken': (m) => 'Οι εκφωνούμενοι υπότιτλοι σε στερεοφωνικό: μία φωνή δεν κερδίζει τίποτα από δύο πλευρές',
  'sound.note.auracast': (m) => '${m.s('label').isNotEmpty ? m.s('label') : slotWord(m.s('slot'), el: true)} σε στερεοφωνικό: παίρνει δύο θέσεις Auracast '
      '(αριστερά και δεξιά)· η επόμενη μετάδοση δεν χρησιμοποιείται σε αυτή την ταινία',
  'sound.note.mono_track': (m) => 'το κομμάτι της είναι μονοφωνικό: και οι δύο πλευρές έχουν τον ίδιο ήχο',
  'sound.summary': (m) {
    final more = 'χώρος για ακόμη ${m.i('room')} ${m.i('room') == 1 ? 'στερεοφωνική ροή' : 'στερεοφωνικές ροές'} κινητών';
    return '${m.i('stereo')} σε στερεοφωνικό, κανάλια USB ${m.i('usb')} από ${m.i('places')}'
        '${m.s('limit') == 'usb' ? (m.i('room') <= 0 ? ': όλα σε χρήση, δεν χωρά άλλο στερεοφωνικό' : ': $more') : '· ο κωδικοποιητής: ${m.i('room') <= 0 ? 'δεν υπάρχει χώρος για άλλες στερεοφωνικές ροές κινητών' : more}'}';
  },
  'sound.summary_mono': (m) => 'Κάθε εκδοχή μονοφωνικά: ${m.s('text').isNotEmpty ? m.s('text') : 'αυτό το Inclusia στέλνει κάθε εκδοχή '
      'μονοφωνικά'} (κανάλια USB ${m.i('usb')} από ${m.i('places')})',
  // 0.46.0 (P12q): Inclusia restarts (its USB card gone and back)
  'hub_restart.gone': (m) => 'Η κάρτα ήχου USB του Inclusia χάθηκε (επανεκκίνηση του Inclusia;): το πρόγραμμα την περιμένει και την '
      'ανοίγει ξανά',
  'hub_restart.gone_film': (m) => 'Η κάρτα ήχου USB του Inclusia χάθηκε (επανεκκίνηση του Inclusia;) στη διάρκεια της ταινίας '
      '${m.s('title')}: το πρόγραμμα την περιμένει, την ανοίγει ξανά και η ταινία συνεχίζει από εκεί που σταμάτησε',
  'hub_restart.back': (m) => 'Το ${m.s('name')} επέστρεψε: το πρόγραμμα το ανοίγει ξανά'
      '${m.args['title'] == null ? '' : ', μετά ${m.s('title')}'}',
  'hub_restart.offered': (m) => 'Η κάρτα του Inclusia επέστρεψε· η ταινία ${m.s('title')} δεν συνέχισε μόνη της (${elSub(m, 'why')}): '
      'το R τη φορτώνει εκεί (σε παύση, με BLACKOUT), Esc: όχι',
  'hub_restart.why.paused': (m) => 'η ταινία ήταν σε παύση όταν χάθηκε η κάρτα',
  'hub_restart.why.operator': (m) => 'ο προβολέας χρησιμοποιήθηκε στο μεταξύ',
  'hub_restart.why.long': (m) => 'η κάρτα έλειπε ${m.i('s')} s (περισσότερα από ${m.i('max')} s)',
  'audio.delay': (m) =>
      'η καθυστέρηση ήχου είναι ${elDec(m.s('v'))} s, όχι ${elDec(m.s('want'))} s (προπορεία ${m.i('lead')} ms)',
  'audio.live_missing': (m) => 'η ζωντανή αντιστοίχιση των εκδοχών της ταινίας δεν είναι στο mpv (lavfi-complex): κάθε μετάδοση '
      'μπορεί να έχει άλλον ήχο',
  'audio.mpv_version': (m) => 'το mpv είναι ${m.s('v')}, όχι το καθορισμένο ${m.s('want')}',

  // ---- mpv's supervisor --------------------------------------------------------------------------
  'mpv.looking': (m) => 'αναζήτηση για mpv σε λειτουργία',
  'mpv.foreign': (m) => 'άλλο mpv χρησιμοποιεί ήδη το ${m.s('pipe')}· το Show Player δεν το αγγίζει. Κλείστε εκείνο το mpv '
      'και ανοίξτε ξανά το πρόγραμμα.',
  'mpv.quit': (m) => 'το mpv έκλεισε',
  'mpv.starting': (m) => 'εκκίνηση του mpv',
  'mpv.starting_again': (m) => 'νέα εκκίνηση του mpv (προσπάθεια ${m.i('n')} από ${m.i('of')})',
  'mpv.cannot_start': (m) => 'το mpv δεν ξεκινά (${m.s('path')}): ${m.s('error')}',
  'mpv.start_problem': (m) => '${elSub(m, 'problem')}${m.args['again'] == true ? '· ξεκινά ξανά' : ''}',
  'mpv.first_answer': (m) => 'το mpv${_pid(m)} ξεκίνησε· αναμονή έως ${m.i('s')} s για την πρώτη του απάντηση (ένα νέο '
      'mpv.exe μπορεί να αργήσει όσο το ελέγχουν τα Windows)',
  'mpv.slow': (m) => 'το mpv${_pid(m)} αργεί να ανοίξει τη σύνδεσή του (IPC) (${m.i('s')} s)',
  'mpv.not_answering': (m) => 'Η ΜΗΧΑΝΗ ΔΕΝ ΑΠΑΝΤΑ: το mpv${_pid(m)} τρέχει αλλά η σύνδεσή του (IPC) χάθηκε',
  'mpv.ended': (m) => 'Η ΜΗΧΑΝΗ ΣΤΑΜΑΤΗΣΕ: το mpv τερμάτισε${_pid(m)}',
  'mpv.no_ipc': (m) =>
      'το mpv${_pid(m)} δεν άνοιξε τη σύνδεσή του (IPC) μέσα σε ${m.i('s')} s: ${m.s('error')}',
  'mpv.ended_starting': (m) => 'το mpv${_pid(m)} τερμάτισε κατά την εκκίνηση: ${m.s('error')}',
  'mpv.no_answer': (m) => 'το mpv${_pid(m)} δεν απάντησε: ${m.s('error')}',
  'mpv.ready': (m) => '${m.args['reattached'] == true ? 'το mpv σε λειτουργία βρέθηκε ξανά' : 'το mpv ξεκίνησε'}'
      '${m.args['version'] == null ? '' : '· ΠΡΟΣΟΧΗ: το ${m.s('version')} δεν είναι το καθορισμένο ${m.s('pinned')}'}',
  // P11k: an mpv of another version or folder of the app.
  'mpv.owner_replaced': (m) =>
      'το mpv σε λειτουργία το είχε ξεκινήσει ${_by(m)} και δεν έδειχνε τίποτα: έκλεισε, ξεκινά το mpv αυτής της έκδοσης',
  'mpv.owner_kept': (m) => 'το mpv σε λειτουργία βρέθηκε ξανά, το είχε ξεκινήσει ${_by(m)}: κρατήθηκε, γιατί δείχνει την εικόνα '
      'της στιγμής· για το mpv αυτής της έκδοσης μετά την προβολή: Διακοπή σε μαύρο, κλείστε το πρόγραμμα και ανοίξτε το ξανά',

  // ---- timed starts ------------------------------------------------------------------------------
  'sched.past_at_reset': (m) => 'η ώρα της είχε περάσει όταν έγινε η επαναφορά μετά την πρόβα',
  'sched.new_time_passed': (m) => 'η νέα ώρα της, ${m.s('time')}, είχε ήδη περάσει όταν ορίστηκε',
  'sched.clock_moved': (m) => 'το ρολόι του φορητού μετακινήθηκε ${elDec(m.s('wall'))} ενώ πέρασαν ${elDec(m.s('mono'))} '
      '(ο φορητός μπήκε σε αναστολή λειτουργίας ή άλλαξε η ώρα του)',
  'sched.stalled': (m) => 'το Show Player δεν έτρεξε για ${elDec(m.s('mono'))} (ο φορητός σε αναστολή λειτουργίας;)',
  'sched.disarmed_by': (m) => 'χωρίς ετοιμότητα: ${elSub(m, 'why')}',
  'sched.disarmed_alert': (m) => '${elSub(m, 'why')}. Δεν θα ξεκινήσει μόνη της: το A τη βάζει ξανά σε ετοιμότητα.',
  'sched.blocked_at_time': (m) => 'άλλη ταινία ήταν ακόμη φορτωμένη στην ώρα της',
  'sched.arm_failed_at_time': (m) => 'δεν μπήκε σε ετοιμότητα: ${elSub(m, 'why')}',
  'sched.opened_after': (m) => 'η προβολή άνοιξε μετά την ώρα της',
  'sched.not_armed': (m) => 'δεν μπήκε σε ετοιμότητα εγκαίρως',
  'sched.disarmed_go': (m) => 'χωρίς ετοιμότητα: GO με το χέρι (Space)',
  'sched.disarmed': (m) => 'χωρίς ετοιμότητα',
  'sched.disarmed_other': (m) => 'χωρίς ετοιμότητα: ο χειριστής φόρτωσε κάτι άλλο',
  'sched.auto_refused': (m) => 'δεν ξεκίνησε μόνη της: ${elSub(m, 'why')}. GO με το χέρι (Space)',
  'sched.other_loaded': (m) => 'ο χειριστής φόρτωσε κάτι άλλο',
  'sched.restarted': (m) =>
      'ήταν σε ετοιμότητα πριν ξεκινήσει ξανά το Show Player: το A τη βάζει ξανά σε ετοιμότητα',
  'sched.blocked': (m) =>
      'άλλη ταινία είναι φορτωμένη (${m.s('title')}): μπαίνει σε ετοιμότητα όταν εκείνη τελειώσει ή σταματήσει',
  'sched.none_to_arm': (m) => 'Δεν υπάρχει προγραμματισμένη έναρξη για ετοιμότητα.',
  'sched.due_waits': (m) => 'Η «${m.s('title')}» είναι στην ώρα της και περιμένει το GO (Space).',
  'sched.time_passed': (m) => 'Η ώρα της «${m.s('title')}» πέρασε: ξεκινήστε την με το χέρι (Space).',
  'sched.disarmed_operator': (m) => 'χωρίς ετοιμότητα από τον χειριστή: δεν θα ξεκινήσει μόνη της',
  'sched.missed': (m) => 'χάθηκε: ${elSub(m, 'why')}',
  'sched.on_time': (m) => 'ξεκίνησε στην ώρα της',
  'sched.early': (m) => 'ξεκίνησε ${elDec(m.s('by'))} νωρίτερα',
  'sched.late': (m) => 'ξεκίνησε ${elDec(m.s('by'))} αργότερα',
  'time.twice': (m) => 'η ώρα ${m.s('time')} υπάρχει δύο φορές στις ${elIsoDate(m.s('date'))} (τα ρολόγια γυρίζουν πίσω '
      'στις 04:00): ισχύει η πρώτη, θερινή ώρα',
  'time.gap': (m) => 'η ώρα ${m.s('time')} δεν υπάρχει στις ${elIsoDate(m.s('date'))} (τα ρολόγια πάνε μπροστά στις 03:00): '
      '${m.s('moved')} θερινή ώρα',

  // ---- the kit -------------------------------------------------------------------------------------
  'kit.film_loaded_ask': (m) {
    final film = 'Η ταινία «${m.s('film')}» είναι στον προβολέα.';
    return switch (m.s('command')) {
      'stop' => '$film Διακοπή των μεταδόσεων τώρα; Όλοι οι ακροατές χάνουν τον ήχο.',
      'presentation' => '$film Η αλλαγή του T τώρα μετακινεί τον ήχο κάθε ακροατή σε σχέση με την εικόνα ώσπου να ξεκινήσει '
          'η επόμενη ταινία (το πρόγραμμα ορίζει την προπορεία όταν φορτώνεται μια ταινία).',
      'showModeOff' => '$film Έξοδος από τη λειτουργία προβολής τώρα; Οι ρυθμίσεις του Inclusia θα μπορούν τότε να αλλάξουν '
          'κατά την ταινία.',
      'start' => '$film Έναρξη των μεταδόσεων τώρα;',
      'showModeOn' => '$film Λειτουργία προβολής τώρα;',
      // P9: the label of the request, from its values.
      final c when KitCommand.values.any((k) => k.name == c) => '$film ${const KitTextEl().requestLabel(_request(m))} τώρα;',
      _ => m.en,
    };
  },
  // P9: the operator web app's actions.
  'kit.locked_out': (m) => 'Πολλά λάθος PIN: ${m.s('message')} (περιμένετε ${m.i('s')} s)',
  'kit.invalid_line': (m) => 'Γραμμή ${m.i('line')}: ${m.s('message')}',
  'kit.pin_wrong_left': (m) => 'Λάθος PIN: ${m.i('left')} ακόμη προσπάθειες πριν το Inclusia κλειδώσει τους ελέγχους PIN.',
  'kit.done_rtest_on': (m) => 'Η δοκιμή δρομολόγησης τρέχει: κάθε μετάδοση παίζει τα μπιπ της.',
  'kit.done_rtest_off': (m) => 'Η δοκιμή δρομολόγησης τελείωσε: οι μεταδόσεις παίζουν ξανά τις δρομολογήσεις τους.',
  'kit.done_monitor': (m) => 'Το ηχείο του Inclusia παίζει τη νέα επιλογή.',
  'kit.done_volume': (m) => 'Ένταση ηχείου ${m.s('volume')}.',
  'kit.done_route': (m) =>
      '${m.s('target')}: παίζει ${const KitTextEl().routeText(HubRoute(m.args['ch'] is int ? m.i('ch') : -1, m.args['ch2'] is int ? m.i('ch2') : -1))}.',
  'kit.done_route_reset': (m) => 'Κάθε μετάδοση παίζει ξανά τη δρομολόγηση του προφίλ της.',
  'kit.done_suggestion': (m) => '${m.s('target')}: παίζει την προτεινόμενη πηγή.',
  'kit.done_dismiss': (m) => 'Παραβλέφθηκε: η ${m.s('target')} δείχνει ξανά το εύρημα αν αλλάξει.',
  'kit.done_reload': (m) {
    final impact = [for (final x in (m.args['impact'] as List?) ?? const []) '$x'];
    return 'Το προφίλ διαβάστηκε ξανά${impact.isEmpty ? ' (τίποτα δεν άλλαξε στο άκουσμα)' : ' (${impact.join(', ')})'}.';
  },
  'kit.done_apply': (m) {
    final impact = [for (final x in (m.args['impact'] as List?) ?? const []) '$x'];
    return 'Το ${m.s('name')} ισχύει τώρα${impact.isEmpty ? ' (τίποτα δεν άλλαξε στο άκουσμα)' : ' (${impact.join(', ')})'}.';
  },
  'kit.done_save': (m) => 'Αποθηκεύτηκε το profiles/${m.s('name')} στην κάρτα microSD.',
  'kit.done_delete': (m) => 'Διαγράφηκε το ${m.s('name')} από την κάρτα microSD.',
  'kit.t_range': (m) => 'Το T πρέπει να είναι 0 (κλειστό) ή 100..2000 ms.',
  'kit.declined': (m) => 'Δεν στάλθηκε: ο χειριστής είπε όχι.',
  'kit.declined_hub': (m) => 'Δεν έγινε: ο χειριστής είπε όχι στην ερώτηση του Inclusia.',
  'kit.no_answer': (m) => 'Το Inclusia δεν απάντησε: ${elKitReason(m.s('error'))}',
  'kit.pending_result': (m) => 'Το Inclusia: "${m.s('what')}" ${_hubResult(m.s('result'))}',
  'kit.save_failed': (m) => 'Το προφίλ με το νέο T δεν αποθηκεύτηκε: ${m.s('error')}',
  'kit.pin_wrong': (m) => 'Λάθος PIN: ${m.s('error')}',
  'kit.pin_needed': (m) => 'Το Inclusia θέλει το PIN του για αλλαγές από τον φορητό.',
  'kit.no_pin': (m) => 'Δεν δόθηκε PIN: τίποτα δεν άλλαξε.',
  'kit.pending': (m) =>
      'Στάλθηκε: η οθόνη αφής του Inclusia ζητά τώρα επιβεβαίωση για "${m.s('what')}" (μέσα σε ${m.i('s')} s).',
  'kit.done_start': (m) => 'Οι μεταδόσεις είναι στον αέρα.',
  'kit.done_stop': (m) => 'Οι μεταδόσεις σταμάτησαν.',
  'kit.done_show_on': (m) => 'Λειτουργία προβολής: οι ρυθμίσεις του Inclusia κλειδώθηκαν.',
  'kit.done_show_off': (m) => 'Η λειτουργία προβολής έκλεισε.',
  'kit.done_t': (m) {
    final impact = [for (final x in (m.args['impact'] as List?) ?? const []) '$x'];
    return 'Το Inclusia τρέχει τώρα το ${m.s('profile')} με T ${m.i('t') == 0 ? 'κλειστό' : '${m.i('t')} ms'}'
        '${impact.isEmpty ? ' (τίποτα δεν άλλαξε στο άκουσμα)' : ' (${impact.join(', ')})'}· η επόμενη ταινία παίρνει τη νέα '
        'προπορεία.';
  },
  'kit.bcast_error': (m) => '${m.s('name').isEmpty ? 'Μετάδοση ${m.i('n')}' : m.s('name')}: σφάλμα',
  'kit.bcast_no_link': (m) =>
      '${m.s('name').isEmpty ? 'Μετάδοση ${m.i('n')}' : m.s('name')}: χωρίς σύνδεση με τον πομπό της',
  'kit.transmitter': (m) => 'Πομπός ${m.s('board')}: ${m.s('state')}',
  // 0.46.0 (P12q, contract/hub-api-chain)
  'kit.tx_health': (m) {
    final what = switch (m.s('state')) {
      'not_fed' => 'δεν τροφοδοτείται (στέλνει σιωπή)',
      'no_input' => 'χωρίς ρολόι εισόδου (${m.s('input')})',
      'silent' => 'σιωπή${m.args['rms'] == null ? '' : ' (${elDec((m.args['rms']! as num).toStringAsFixed(1))} dBFS)'}',
      'clipping' => 'ψαλιδισμός (${m.i('clips')} δείγματα στο μέγιστο)',
      _ => m.s('state'),
    };
    return 'Μονάδα πομπού ${m.i('n')} θέση ${m.i('slot')}${m.args['broadcast'] == null ? '' : ' (μετάδοση ${m.i('broadcast')})'}: $what';
  },
  'kit.auracast_late': (m) => 'Το Auracast παίζει ${elDec(m.s('ms'))} ms μετά την εικόνα: η διαδρομή του είναι πιο αργή από το T (αυξήστε το T)',
  'kit.auracast_path': (m) {
    final src = switch (m.s('source')) { 'measured' => 'μετρημένη', 'reported' => 'αναφερόμενη', _ => 'εκτίμηση (δεν έχει μετρηθεί ακόμη)' };
    final delay = (m.args['delay_us'] as num? ?? 0) > 0 ? ' (καθυστέρηση ${elDec(m.s('delay'))} ms)' : '';
    final saved = m.s('source') == 'measured' && m.args['stored'] == false ? ', δεν αποθηκεύτηκε' : '';
    return '${elDec(m.s('ms'))} ms $src$delay$saved';
  },
  'kit.chan_map': (m) {
    final n = m.i('channels');
    final avoid = [for (final x in (m.args['avoid_wifi'] as List?) ?? const []) '$x'];
    return 'Κανάλια Bluetooth: ${n == 37 ? 'και τα 37' : '$n από 37'}${avoid.isEmpty ? ' (κανένα κανάλι Wi-Fi δεν αποφεύγεται)' : ', αποφεύγοντας Wi-Fi ${avoid.join(' και ')}'}'
        '${m.args['crowded'] == true ? ' (λιγότερα από 22: περισσότερες συγκρούσεις μεταξύ των πομπών)' : ''}.'
        '${m.s('applied') == 'waiting' ? ' Οι πομποί το παίρνουν στην επόμενη εκκίνησή τους.' : ''}';
  },
  'kit.usb_idle': (m) => 'Το Inclusia δεν ακούει ήχο από τον φορητό (USB σε αδράνεια)',
  'kit.underruns': (m) => 'Διακοπές USB (underruns): ${m.i('new')} νέες (${m.i('all')} συνολικά)',
  'kit.microsd_ro': (m) => 'Η κάρτα microSD δεν γράφεται',
  'kit.t_differs': (m) => 'Ο χρόνος παρουσίασης του Inclusia είναι ${m.i('hub')} ms, το αρχείο προβολής λέει ${m.i('file')} ms '
      '(ισχύει του Inclusia)',

  // ---- P11o: the broadcast names between films ------------------------------------------------------
  // ---- P11p: a delivery file played with the live mapping -----------------------------------------
  // P11u: films read before 0.29.0 with two or more sure versions, now live by themselves
  'tracks.live_auto': (m) => '${m.i('n') == 1 ? 'Μία ταινία' : '${m.s('n')} ταινίες'} με δύο ή περισσότερες σίγουρες εκδοχές: '
      'κάθε εκδοχή παίζει τώρα στη δική της εκπομπή',
  'live.why.unconfirmed': (m) => '${m.s('title')}: παίζει ένα κομμάτι στην πρώτη μετάδοση: οι εκδοχές της δεν επιβεβαιώθηκαν '
      '(Ήχος και γλώσσες)',
  'live.why.changed': (m) => '${m.s('title')}: παίζει ένα κομμάτι στην πρώτη μετάδοση: η ταινία άλλαξε από τότε που επιλέχθηκαν '
      'οι εκδοχές της (Ήχος και γλώσσες)',
  'live.why.no_graph': (m) => '${m.s('title')}: παίζει ένα κομμάτι στην πρώτη μετάδοση: η εγγραφή της δεν έχει ζωντανή '
      'αντιστοίχιση (Ήχος και γλώσσες)',
  'live.why.card': (m) => '${m.s('title')}: παίζει ένα κομμάτι στην πρώτη μετάδοση: οι εκδοχές της επιλέχθηκαν για την κάρτα '
      '${m.s('was')}, η προβολή έχει την ${m.s('card')} (Ήχος και γλώσσες)',
  'live.why.layout': (m) => '${m.s('title')}: παίζει ένα κομμάτι στην πρώτη μετάδοση: οι εκδοχές της επιλέχθηκαν για '
      '${_layoutEl(m.s('was'))}, η προβολή χρησιμοποιεί ${_layoutEl(m.s('layout'))} (Ήχος και γλώσσες)',
  'names.why.not_film': (m) => 'διάλειμμα',
  'names.why.not_read': (m) => 'οι εκδοχές ήχου της δεν διαβάστηκαν (Ήχος και γλώσσες), άρα δεν είναι γνωστό master',
  'names.why.not_master': (m) => 'παίζει ένα κομμάτι ήχου στην πρώτη μετάδοση (δεν είναι master του prepare_film και οι εκδοχές '
      'της δεν αντιστοιχίζονται ζωντανά: Ήχος και γλώσσες)',
  'names.why.changed': (m) => 'η ταινία άλλαξε από τότε που διαβάστηκαν οι εκδοχές της',
  'names.why.unconfirmed': (m) => 'οι εκδοχές ήχου της δεν επιβεβαιώθηκαν (Ήχος και γλώσσες)',
  'names.why.no_names': (m) => 'η εγγραφή της δεν ονομάζει καμία μετάδοση',
  'names.gate.playing': (m) => 'η ταινία ξεκίνησε',
  'names.gate.intermission': (m) => 'τρέχει διάλειμμα',
  'names.gate.split': (m) => 'μέρος ${m.i('part')} χωρισμένης ταινίας: τα ονόματα μένουν όπως στο μέρος 1',
  'names.gate.sound': (m) => 'το πρόγραμμα παίζει κάτι άλλο',
  'names.gate.too_close': (m) => 'η προγραμματισμένη έναρξή της είναι σε ${m.i('s')} s: οι επανεκκινήσεις θα έμπαιναν στην ταινία',
  'names.gate.offline': (m) => 'το Inclusia δεν απαντά',
  'names.gate.show_mode': (m) => 'το Inclusia είναι σε λειτουργία προβολής (οι ρυθμίσεις του κλειδωμένες)',
  'names.gate.no_library': (m) => 'το Inclusia δεν έχει βιβλιοθήκη προφίλ (κάρτα microSD)',
  'names.gate.apply_running': (m) => 'το Inclusia εφαρμόζει ακόμη ένα προφίλ',
  'names.gate.usb_sound': (m) {
    final ch = [for (final x in (m.args['channels'] as List?) ?? const []) '$x'];
    return 'το Inclusia ακούει ήχο στο USB ${ch.join(', ')}';
  },
  // 0.30.0 (P11v, ADR-0023): plan B, the laptop encoder
  'laptop.source.off': (m) => 'κινητά: δεν στέλνεται',
  'laptop.source.hub': (m) => 'κινητά: από το Inclusia',
  'laptop.source.hub_overload': (m) => 'κινητά: από το Inclusia (ο κωδικοποιητής του είναι υπερφορτωμένος)',
  'laptop.source.laptop': (m) => 'κινητά: από τον φορητό',
  'laptop.source.laptop_health': (m) => 'κινητά: από τον φορητό (${_elHealth(m.s('health'))})',
  'laptop.source.encoder': (m) => 'κινητά: από την κάρτα κωδικοποιητή',
  'laptop.source.encoder_health': (m) => 'κινητά: από την κάρτα κωδικοποιητή (${_elHealth(m.s('health'))})',
  // 0.46.3 (P12t, contract/hub-api-encoder-plan): the encoder card in the Inclusia and Broadcasts panels
  'kit.encoder_card.up': (m) {
    final n = m.i('streams'), ch = m.i('channels'), l = m.i('losses'), kbps = m.i('kbps');
    final back = l == 0 ? '' : '· επανήλθε (χάθηκε ${l == 1 ? 'μία φορά' : '$l φορές'} από την εκκίνηση του Inclusia)';
    return '$n ${n == 1 ? 'ροή' : 'ροές'} κινητών${kbps > 0 ? ' στα $kbps kbit/s' : ''}, φόρτος ${m.i('load_pct')} %'
        '${ch < 16 ? ' ($ch κανάλια: έως $ch ροές)' : ''}$back';
  },
  'kit.encoder_card.identifying': (m) => 'ξεκινά: δεν μεταφέρει ακόμη ροές κινητών (το Inclusia τις κωδικοποιεί μόνο του)',
  'kit.encoder_card.lost': (m) {
    final l = m.i('losses');
    return 'χάθηκε (${l == 1 ? 'μία φορά' : '$l φορές'}): το Inclusia μεταφέρει μόνο του τις ροές κινητών 1 έως 8, οι άλλες περιμένουν '
        'την κάρτα· η ταινία συνεχίζει, και η επόμενη ταινία σχεδιάζεται χωρίς την κάρτα όσο λείπει';
  },
  'kit.alarm.encoder_lost': (m) {
    final l = [
      for (final s in (m.args['streams'] as List?) ?? const [])
        if (s is Map) '${s['stream']}${'${s['name'] ?? ''}'.isEmpty ? '' : ' (${s['name']})'}',
    ];
    return l.isEmpty
        ? 'Η κάρτα κωδικοποιητή χάθηκε: το Inclusia μεταφέρει μόνο του τις ροές κινητών. Η ταινία συνεχίζει· η επόμενη ταινία σχεδιάζεται χωρίς την κάρτα.'
        : 'Η κάρτα κωδικοποιητή χάθηκε: ${l.length == 1 ? 'η ροή κινητών ${l.single} σταμάτησε' : 'οι ροές κινητών ${l.join(', ')} σταμάτησαν'} '
            '(τα κινητά σε ${l.length == 1 ? 'αυτήν' : 'αυτές'} δεν ακούν τίποτα)· το Inclusia μεταφέρει μόνο του τις 1 έως 8. '
            'Η ταινία συνεχίζει· η επόμενη ταινία σχεδιάζεται χωρίς την κάρτα.';
  },
  'kit.air_rate_guard': (m) => 'Πολυεκπομπή Wi-Fi στα ${m.i('mbps')} Mbit/s${_elShare(m)}: ο φύλακας χρόνου εκπομπής χαμήλωσε τις ροές '
      'κινητών στα ${m.i('kbps')} kbit/s (ένα ταχύτερο multicast_rate στο control.ini του Inclusia, αν τα σημεία πρόσβασης στέλνουν ταχύτερα, '
      'το ανεβάζει)',
  'kit.air_rate': (m) => 'Πολυεκπομπή Wi-Fi στα ${m.i('mbps')} Mbit/s${_elShare(m)}',
  'kit.air_over': (m) {
    final s = m.args['since_s'] is int ? m.i('since_s') : null;
    final since = s == null ? '' : ', εδώ και ${s >= 120 ? '${s ~/ 60} λεπτά' : '$s s'}';
    return 'Πολυεκπομπή Wi-Fi στα ${m.i('mbps')} Mbit/s: ΠΑΝΩ από το όριο χρόνου εκπομπής${_elShare(m)} στα ${m.i('kbps')} kbit/s$since: '
        'οι ροές συνεχίζουν, αλλά το Wi-Fi των κινητών μπορεί να κομπιάζει (λιγότερες ροές κινητών, ή ένα ταχύτερο multicast_rate στο '
        'control.ini του Inclusia αν τα σημεία πρόσβασης στέλνουν ταχύτερα)';
  },
  'kit.encoder_card.absent': (m) => 'δεν υπάρχει: το Inclusia κωδικοποιεί μόνο του τις ροές κινητών',
  'laptop.source.none': (m) => 'κινητά: ΣΙΓΗ, δεν έρχεται ήχος από τον φορητό (${_elHealth(m.s('health'))})',
  'laptop.state.off': (m) => 'Κωδικοποιητής φορητού: κλειστός',
  'laptop.state.sending': (m) => 'Κωδικοποιητής φορητού: στέλνει ${[for (final s in (m.args['streams'] as List?) ?? const []) 'ροή $s'].join(', ')}',
  'laptop.state.idle': (m) => 'Κωδικοποιητής φορητού: έτοιμος· το Inclusia κωδικοποιεί τώρα μόνο του κάθε ροή',
  'laptop.state.no_sound': (m) => 'Κωδικοποιητής φορητού: έτοιμος· δεν έρχεται ακόμη ήχος από τον προβολέα',
  'laptop.state.waiting_hub': (m) => 'Κωδικοποιητής φορητού: καμία απάντηση από την είσοδο φορητού του Inclusia',
  'laptop.state.no_input': (m) => 'Κωδικοποιητής φορητού: αυτό το Inclusia δεν δέχεται ροές από τον φορητό (το λογισμικό ή η ρύθμισή του)',
  'laptop.state.no_key': (m) => 'Κωδικοποιητής φορητού: κανένα κλειδί από το Inclusia: ${m.s('why')}',
  'laptop.state.no_kit': (m) => 'Κωδικοποιητής φορητού: η προβολή δεν έχει διεύθυνση Inclusia',
  'laptop.state.refused': (m) => 'Κωδικοποιητής φορητού: το Inclusia αρνείται τις ροές (${m.s('why')})',
  'laptop.state.not_running': (m) => 'Κωδικοποιητής φορητού: δεν τρέχει (${m.s('why')})',
  'laptop.state.no_tap': (m) => 'Κωδικοποιητής φορητού: το mpv του προβολέα δεν έχει έξοδο ήχου (tap): δηλώστε το τροποποιημένο mpv '
      '(mpv-0.40.0-p16) στις ρυθμίσεις της προβολής',
  'laptop.state.error': (m) => 'Κωδικοποιητής φορητού: ${m.s('why')}',
  'laptop.alarm.quiet': (m) => 'Η ροή κινητών ${m.i('stream')} είναι σε σιγή: δεν έρχεται ήχος από τον φορητό (${_elHealth(m.s('health'))})',
  'laptop.alarm.overload': (m) => 'Ο κωδικοποιητής του Inclusia δεν προλαβαίνει: λιγότερα άμεσα αντίγραφα, λιγότερες ροές ή μικρότερο K',
  'laptop.alarm.encoder': (m) => elSub(m, 'line'),
  // 0.40.0 (P12g, ADR-0028)
  'kit.alarm.stall': (m) => 'Ήχος: ΚΑΘΥΣΤΕΡΕΙ σε σχέση με τον πραγματικό χρόνο (${m.i('blocks_per_s')} μπλοκ το δευτερόλεπτο): κάθε έξοδος '
      'διακόπτεται· αιτία ${m.s('cause_words')}.',
  // 0.53.2 (control-api.md "When the line is an alarm")
  'kit.audio.dip': (m) => 'Ήχος: αργός για μια στιγμή (${m.i('blocks_per_s')} μπλοκ το δευτερόλεπτο)· τον κάλυψαν οι '
      'προσωρινές μνήμες των εξόδων· αιτία ${m.s('cause_words')}.',
  'kit.audio': (m) => 'Ήχος: στην ώρα του, φορτίο ${m.i('load_pct')} %· το πιο αργό μπλοκ πήρε '
      '${(m.i('block_max_us') / 1000).toStringAsFixed(1).replaceAll('.', ',')} ms (${m.s('cause_words')}).',
  'kit.load': (m) => 'Φορτίο Inclusia ${m.i('cycle_pct')} %: ${m.i('streams_with_sound')} '
      '${m.i('streams_with_sound') == 1 ? 'ροή' : 'ροές'} με ήχο, ${m.i('shared')} κοινές, ${m.i('asleep')} σε ύπνο'
      '${m.i('not_sent') > 0 ? '· ${m.i('not_sent')} δεν στέλνονται' : ''}· ${m.i('lost')} χαμένα.',
  'kit.alarm.not_sent': (m) => 'Η ροή κινητών ${m.i('stream')} δεν στέλνεται: το Inclusia δεν προλαβαίνει (φορτίο ${m.i('cycle_pct')} %)· '
      'επιστρέφει με την επόμενη ταινία',
  'kit.sound.active': (m) => 'ήχος: κωδικοποιείται',
  'kit.sound.shared': (m) => 'ήχος: μοιράζεται την κωδικοποίηση της ροής ${m.i('with')}',
  'kit.sound.asleep': (m) => 'ήχος: σε ύπνο (ψηφιακή σιγή)',
  'kit.sound.not_sent': (m) => 'ήχος: ΔΕΝ ΣΤΕΛΝΕΤΑΙ (το Inclusia δεν προλαβαίνει)',
  'kit.alarm.mpv16': (m) => 'Η κάρτα 16 καναλιών του Inclusia θέλει το mpv 16 καναλιών: το ${m.s('path')} δεν την ανοίγει, οπότε '
      'το ${m.s('title')} θα έπαιζε χωρίς ήχο. Βάλτε 16 κανάλια στις ρυθμίσεις της προβολής και ξεκινήστε ξανά το Show Player '
      'από το πακέτο του φεστιβάλ (0.46.1 ή νεότερο).',
  'laptop.auto.short': (m) => 'το Inclusia δεν προλαβαίνει (φορτίο ${m.i('cycle_pct')} %)',
  'laptop.auto.quiet': (m) {
    final s = [for (final x in (m.args['streams'] as List?) ?? const []) '$x'];
    return '${s.length == 1 ? 'η ροή κινητών' : 'οι ροές κινητών'} ${s.join(', ')} ${s.length == 1 ? 'περιμένει' : 'περιμένουν'} τον φορητό';
  },
  'laptop.auto.on': (m) => 'Ο κωδικοποιητής του φορητού άνοιξε μόνος του: ${elSub(m, 'why')}',
  'names.applied_plan_only': (m) {
    final ch = elNameChanges(m), plan = elFilmPlan(m.args['plan']);
    return 'Το σχέδιο ήχου της ταινίας ${m.s('title')} στάλθηκε στο Inclusia${ch.isEmpty ? '' : ': $ch'}${plan.isEmpty ? '' : '. $plan'}. '
        'Τα ονόματα δεν ακολουθούν τις ταινίες.${elOnAir(m)}${elProfileOff(m)}';
  },
  'names.same_plan_only': (m) => 'Σχέδιο ήχου της ταινίας ${m.s('title')}: το Inclusia το στέλνει ήδη.${elOnAir(m)}${elProfileOff(m)}',
  'names.fail.pin': (m) => 'το Inclusia θέλει το PIN του: δώστε το μία φορά σε μια αλλαγή του Inclusia (πάνελ Inclusia) και '
      'φορτώστε ξανά την ταινία',
  'names.fail.read': (m) => 'το προφίλ του Inclusia δεν διαβάστηκε: ${m.s('error')}',
  'names.fail.parse': (m) => 'το profile.ini του Inclusia δεν διαβάζεται (γραμμή ${m.i('line')}: ${m.s('error')})',
  'names.fail.layout_kept': (m) => elLayout(m).trim(),
  'names.fail.layout': (m) => 'η διάταξη δεν ταιριάζει στο προφίλ: ${m.s('error')}',
  'names.fail.invalid': (m) => 'τα ονόματα δεν ταιριάζουν στο προφίλ: ${m.s('error')}',
  'names.fail.size': (m) => 'το προφίλ θα ήταν ${m.s('error')}',
  'names.fail.started': (m) => 'η ταινία ξεκίνησε πριν εφαρμοστούν',
  'names.fail.save': (m) => 'το προφίλ δεν αποθηκεύτηκε: ${m.s('error')}',
  'names.fail.more': (m) => 'το profile.ini του Inclusia διαφέρει από το ενεργό προφίλ σε περισσότερα από τα ονόματα '
      '(εφαρμόστε το με το χέρι στα Προφίλ)',
  'names.fail.apply': (m) => 'το Inclusia αρνήθηκε: ${m.s('error')}',
  'names.fail.error': (m) => m.s('error'),
  'names.applied': (m) {
    final n = m.i('n');
    final un = [for (final x in (m.args['unplaced'] as List?) ?? const []) '$x'];
    return 'Ονόματα μεταδόσεων για ${m.s('title')}: ${elNameChanges(m)}. '
        '${n == 1 ? 'Αυτή η μετάδοση ξεκινά' : 'Αυτές οι $n μεταδόσεις ξεκινούν'} ξανά για λίγα δευτερόλεπτα'
        '${un.isEmpty ? '' : '· καμία μετάδοση δεν παίζει ${un.join(', ')}'}.${_plan(m)}${_board(m)}${elOnAir(m)}${elProfileOff(m)}';
  },
  'names.applied_off': (m) {
    final un = [for (final x in (m.args['unplaced'] as List?) ?? const []) '$x'];
    return 'Ονόματα μεταδόσεων για ${m.s('title')}: ${elNameChanges(m)}. Τίποτα δεν ξεκινά ξανά'
        '${un.isEmpty ? '' : '· καμία μετάδοση δεν παίζει ${un.join(', ')}'}.${_plan(m)}${_board(m)}${elOnAir(m)}${elProfileOff(m)}';
  },
  'names.applied_plan': (m) => '${m.s('title')}: ${elFilmPlan(m.args['plan'])}. Τίποτα δεν ξεκινά ξανά.${_board(m)}${elOnAir(m)}${elProfileOff(m)}',
  'names.on_board': (m) {
    final b = m.s('board');
    return 'Οι μεταδόσεις του Inclusia είναι τώρα μόνο στη μονάδα πομπού ${b == 'B' ? 2 : 1} (πλακέτα $b, θέσεις 0..3: ένα S31)· '
        'ξεκινούν ξανά για λίγα δευτερόλεπτα${(m.args['changes'] as List?)?.isNotEmpty ?? false ? '. Επίσης: ${elNameChanges(m)}' : ''}.';
  },
  'names.applied_offline': (m) {
    final un = [for (final x in (m.args['unplaced'] as List?) ?? const []) '$x'];
    return 'Ονόματα μεταδόσεων για ${m.s('title')}: ${elNameChanges(m)}. Οι πλακέτες Auracast του Inclusia είναι εκτός σύνδεσης: '
        'τα ονόματα ισχύουν τώρα για τα κινητά και οι πλακέτες τα παίρνουν όταν συνδεθούν'
        '${un.isEmpty ? '' : '· καμία μετάδοση δεν παίζει ${un.join(', ')}'}.${_plan(m)}${_board(m)}${elOnAir(m)}${elProfileOff(m)}';
  },
  'names.applied_phones': (m) {
    final un = [for (final x in (m.args['unplaced'] as List?) ?? const []) '$x'];
    return 'Ονόματα μεταδόσεων για ${m.s('title')}: ${elNameChanges(m)}. Αλλάζουν μόνο ροές μόνο για κινητά: τίποτα δεν ξεκινά ξανά'
        '${un.isEmpty ? '' : '· καμία μετάδοση δεν παίζει ${un.join(', ')}'}.${_plan(m)}${_board(m)}${elOnAir(m)}${elProfileOff(m)}';
  },
  'names.auracast_after_show': (m) => 'Ονόματα μεταδόσεων για ${m.s('title')}: το Inclusia είναι σε λειτουργία προβολής και οι '
      'πλακέτες Auracast κράτησαν τα παλιά ονόματα· τα κινητά και η οθόνη αφής έχουν τα νέα. Τα ονόματα Auracast ακολουθούν όταν '
      'βγει από τη λειτουργία προβολής.',
  'names.show_wait': (m) => 'Τα ονόματα μεταδόσεων για ${m.s('title')} περιμένουν: ${elSub(m, 'why')}',
  // 0.53.1 (P21): the hub's status.profile.line_out is not the hall row written with the film
  'names.hall_line_not_taken': (m) => 'Ηχεία αίθουσας για ${m.s('title')}: το Inclusia δεν πήρε τη γραμμή αίθουσας της ταινίας '
      '(${elLineOutText(m.args['wrote'])}). Το Inclusia λέει: ${elHubLineOut(m.args['line'], m.s('plays'))}',
  'names.fail.show_rule': (m) => switch (m.s('rule')) {
        'names_only' => 'Η λειτουργία προβολής είναι ενεργή: αλλάζουν μόνο ονόματα, γλώσσες και πληροφορίες προγράμματος· βγείτε πρώτα '
            'από τη λειτουργία προβολής.',
        'film' => 'Η λειτουργία προβολής είναι ενεργή: τα ονόματα αλλάζουν μόνο ανάμεσα στις ταινίες, και μια ταινία παίζει ή ξεκινά '
            'μέσα σε 10 s.',
        'sound' => 'Η λειτουργία προβολής είναι ενεργή: τα ονόματα αλλάζουν μόνο ανάμεσα στις ταινίες, και η είσοδος USB έχει ήχο.',
        _ => m.s('error'),
      },
  'names.same': (m) => 'Ονόματα μεταδόσεων για ${m.s('title')}: το Inclusia τα έχει ήδη.${elOnAir(m)}${elProfileOff(m)}',
  'names.not_applied': (m) {
    final kept = [for (final x in (m.args['kept'] as List?) ?? const []) '$x'];
    final why = elSub(m, 'why');
    return 'Τα ονόματα μεταδόσεων για ${m.s('title')} δεν άλλαξαν: ${why.endsWith('.') ? why.substring(0, why.length - 1) : why}'
        '${kept.isEmpty ? '' : '. Μένουν: ${kept.join(', ')}'}.';
  },
  'names.waiting': (m) => 'Τα ονόματα μεταδόσεων για ${m.s('title')} περιμένουν: ${elSub(m, 'why')}.',
  'names.off': (m) => 'Τα ονόματα μεταδόσεων για ${m.s('title')} δεν άλλαξαν: τα ονόματα δεν ακολουθούν τις ταινίες (Ρυθμίσεις, Inclusia).',
  'names.plan.quiet': (m) => 'περιμένει ησυχία',
  'names.plan.conflict': (m) => 'οι εκδοχές της ταινίας συγκρούονται (Ήχος και γλώσσες)',
  'names.plan.hands_off': (m) => 'αυτή η προβολή δεν γράφει το προφίλ του Inclusia (${elHandsOffWords(m.s('by'))})',
  'names.hands_off': (m) => m.s('by') == 'rehearsal' || m.s('by') == 'test'
      ? 'Το προφίλ του Inclusia δεν γράφεται για την ταινία ${m.s('title')}: ${elHandsOffWords(m.s('by'))} (Ρυθμίσεις, Inclusia). '
          'Τα ονόματα, το σχέδιο και η γλώσσα μένουν όπως τα έχει το Inclusia.'
      : 'Το προφίλ του Inclusia δεν γράφεται για την ταινία ${m.s('title')}: η προβολή είναι ρυθμισμένη έτσι (Ρυθμίσεις, Inclusia). '
          'Τα ονόματα, το σχέδιο και η γλώσσα μένουν όπως τα έχει το Inclusia.',
  'names.plan.off': (m) => 'τα ονόματα δεν ακολουθούν τις ταινίες (Ρυθμίσεις, Inclusia)',
  'names.plan.applying': (m) => 'εφαρμόζεται',

  // ---- cues --------------------------------------------------------------------------------------
  'cue.skip_after_start': (m) => 'η ταινία ξεκίνησε μετά από αυτό (στο ${elDec(m.s('s'))} s)',
  'cue.skip_jumped': (m) => 'η ταινία πέρασε πάνω από αυτό (${elDec(m.s('from'))} -> ${elDec(m.s('to'))} s)',
  'cue.skip_passed': (m) {
    final at = DateTime.tryParse(m.s('at'));
    return 'η ώρα του (${at == null ? m.s('at') : AthensTime(at).hms}) πέρασε όσο το πρόγραμμα δεν έτρεχε';
  },
  'cue.not_sent': (m) => 'Το cue "${m.s('cue')}" της «${m.s('title')}» δεν στάλθηκε: ${elSub(m, 'why')}',
  'cue.failed': (m) => 'Το cue "${m.s('cue')}" της «${m.s('title')}» απέτυχε: ${elSub(m, 'why')}',
  'cue.no_target': (m) => 'δεν υπάρχει προορισμός "${m.s('target')}" στο cue_targets',
  'cue.osc_failed': (m) => 'OSC προς ${m.s('to')}: ${m.s('error')}',

  // ---- the clock -----------------------------------------------------------------------------------
  'clock.not_checked': (m) => 'δεν ελέγχθηκε: ${m.s('error') == 'no answer' ? 'καμία απάντηση' : m.s('error')}',
  'clock.ok': (m) => '${elDec(m.s('signed'))} s σε σχέση με το ${m.s('server')}',
  'clock.slow': (m) => 'το ρολόι του φορητού πάει ${elDec(m.s('s'))} s πίσω (${m.s('server')})',
  'clock.fast': (m) => 'το ρολόι του φορητού πάει ${elDec(m.s('s'))} s μπροστά (${m.s('server')})',

  // ---- the confidence monitor and the metadata strip -------------------------------------------------
  'monitor.drops': (m) =>
      'το mpv έχασε ${m.i('n')} καρέ όσο έτρεχε η οθόνη ελέγχου: κλείνει (θα κόστιζε καρέ)',
  'monitor.slow': (m) =>
      'μια εικόνα πήρε ${m.i('ms')} ms (τόσο θα μπορούσε να περιμένει και το BLACKOUT): η οθόνη ελέγχου κλείνει',
  'monitor.no_picture': (m) => 'καμία εικόνα (μαύρο)',
  'monitor.minimized': (m) => 'το παράθυρο του προβολέα είναι ελαχιστοποιημένο: η εικόνα της ίδιας της ταινίας (το κοινό μπορεί '
      'να δει την επιφάνεια εργασίας)',
  'monitor.timeout': (m) => 'το mpv δεν έβγαλε την εικόνα μέσα σε 10 s: η οθόνη ελέγχου κλείνει',
  'monitor.not_connected': (m) => 'χωρίς σύνδεση (${m.s('error')})',
  'media.picture_changed': (m) => 'η εικόνα άλλαξε στο ${m.s('at')}: ${m.s('from')} -> ${m.s('to')}',
  'media.sound_changed': (m) => 'ο ήχος άλλαξε στο ${m.s('at')}: ${m.s('from')} -> ${m.s('to')}',
  'media.output_closed': (m) => 'η έξοδος ήχου έκλεισε στο ${m.s('at')}',
  'media.output_changed': (m) => 'η έξοδος ήχου άλλαξε στο ${m.s('at')}: ${m.s('from')} -> ${m.s('to')}',
  'media.drops': (m) => 'χαμένα καρέ: ${m.i('n')} ως τώρα (το τελευταίο στο ${m.s('at')})',

  // ---- files ---------------------------------------------------------------------------------------
  'slide.failed': (m) => 'Η διαφάνεια αναμονής δεν φτιάχτηκε: ${m.s('error')}',
  'log.cannot_write': (m) => 'Το ημερολόγιο προβολής δεν γράφεται (${m.s('path')}): ${m.s('error')}',
  'edits.no_show': (m) => 'Η αλλαγή δεν αποθηκεύτηκε: κανένα αρχείο προβολής ανοιχτό (Ctrl+O).',
  'edits.cannot_write': (m) => 'Το αρχείο προβολής δεν γράφτηκε (${m.s('path')}): ${m.s('error')}',
  'subs.unreadable': (m) => '${m.s('file')}: δεν διαβάζεται (${m.s('error')})',
  'subs.not_utf8': (m) => '${m.s('file')}: όχι UTF-8, φορτώνεται όπως είναι χωρίς την εμφάνιση των ${_role(m)} υποτίτλων '
      '(τα ελληνικά μπορεί να φαίνονται λάθος· C: οι έλεγχοι πριν την προβολή)',

  // ---- OSC in (P8) ---------------------------------------------------------------------------------
  'remote.unknown': (m) => 'δεν είναι εντολή του Show Player: ${m.s('path')}',
  'remote.bad_arg': (m) => 'το BLACKOUT δέχεται 1 (ενεργό), 0 (ανενεργό) ή τίποτα (εναλλαγή), όχι «${m.s('arg')}»',
  'remote.dialog': (m) =>
      'Ο χειριστής έχει ανοιχτό παράθυρο (επεξεργασία, ερώτηση ή ρυθμίσεις): τώρα γίνεται δεκτό μόνο το BLACKOUT.',
  'remote.blackout_already_on': (m) => 'το BLACKOUT είναι ήδη ενεργό',
  'remote.blackout_already_off': (m) => 'το BLACKOUT είναι ήδη ανενεργό',
  'remote.state': (m) => 'η κατάσταση',
  'remote.already_playing': (m) => 'η ταινία παίζει ήδη',
  'remote.not_playing': (m) => 'δεν παίζει καμία ταινία',
  'remote.needs_operator': (m) => 'Παίζει ταινία: ${m.s('action') == 'playPause' ? 'η παύση της' : 'η διακοπή της'} θέλει πρώτα '
      'την επιβεβαίωση του χειριστή, γι\' αυτό δεν γίνεται από απόσταση. Πατήστε το πλήκτρο στον φορητό.',
  'remote.last_item': (m) => 'η επιλογή είναι ήδη στο τελευταίο στοιχείο',
  'remote.first_item': (m) => 'η επιλογή είναι ήδη στο πρώτο στοιχείο',
  'app.takeover_failed': (m) => 'Η ανάληψη του mpv απέτυχε: ${m.s('error')}${m.args['again'] == true ? '· νέα προσπάθεια' : ''}',
  'remote.cannot_listen': (m) => 'Η είσοδος OSC δεν μπορεί να ακούσει στη θύρα ${m.s('port')}: ${m.s('error')}',
};

/// The kit client's English reasons (offline, the event stream) in Greek; the OS's own words stay.
String elKitReason(String r) {
  if (r == 'connecting') return 'σύνδεση ...';
  var m = RegExp(r'^no answer within ([\d.]+) s( \(the change may or may not have happened\))?$').firstMatch(r);
  if (m != null) {
    // 0.40.0 (P12g): a plain timeout: the hub may be busy, not lost
    return 'καμία απάντηση μέσα σε ${m[1]!.replaceAll('.', ',')} s${m[2] == null ? ' (ίσως είναι απασχολημένο)' : ' (η αλλαγή μπορεί να έγινε ή όχι)'}';
  }
  m = RegExp(r'^no event for ([\d.]+) s$').firstMatch(r);
  if (m != null) return 'κανένα γεγονός για ${m[1]!.replaceAll('.', ',')} s';
  m = RegExp(r'^HTTP (\d+): not JSON from (.*)$').firstMatch(r);
  if (m != null) return 'HTTP ${m[1]}: όχι JSON από ${m[2]}';
  m = RegExp(r'^unexpected answer from (.*)$').firstMatch(r);
  if (m != null) return 'απρόσμενη απάντηση από ${m[1]}';
  m = RegExp(r'^the event stream broke \((.*)\)$').firstMatch(r);
  if (m != null) return 'η ροή γεγονότων διακόπηκε (${m[1]})';
  m = RegExp(r'^the event stream was refused: (.*)$').firstMatch(r);
  if (m != null) return 'η ροή γεγονότων απορρίφθηκε: ${m[1]}';
  m = RegExp(r'^the event stream could not be opened: (.*)$').firstMatch(r);
  if (m != null) return 'η ροή γεγονότων δεν άνοιξε: ${m[1]}';
  return switch (r) {
    'the event stream ended' => 'η ροή γεγονότων τελείωσε',
    'Inclusia serves at most 2 event streams and both are in use (BUSY)' =>
      'το Inclusia εξυπηρετεί έως 2 ροές γεγονότων και είναι και οι δύο σε χρήση (BUSY)',
    'Inclusia offers no event stream here (NOT_SUPPORTED)' =>
      'το Inclusia δεν προσφέρει ροή γεγονότων εδώ (NOT_SUPPORTED)',
    _ => r,
  };
}

/// 0.30.0 (P11v): a phone stream's health (encoder_health.dart `healthWords`) in Greek.
String _elHealth(String h) => switch (h) {
      'ok' => 'εντάξει',
      'waiting' => 'περιμένει ήχο',
      'late' => 'καθυστερημένα πλαίσια',
      'missing' => 'λείπουν πλαίσια',
      'unmapped' => 'το Inclusia δεν μπορεί ακόμη να τοποθετήσει τον ήχο του φορητού',
      'overload' => 'ο κωδικοποιητής του Inclusia είναι υπερφορτωμένος',
      _ => h,
    };
