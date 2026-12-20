// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The pre-show checks' messages in Greek, by code (player_core's checks/preshow.dart and
/// checks/hub_card.dart). Windows' menus by their names in the Greek Windows 10.
library;

import 'package:player_core/player_core.dart';

import 'el_messages.dart';
import 'spoken_strings_el.dart' show spokenWhyEl, readingDelayWordsElOf;

// ---- helpers ------------------------------------------------------------------------------------

/// A list value of the message's args, as strings.
List<String> _ls(Msg m, String k) => [for (final x in (m.args[k] as List?) ?? const []) '$x'];

/// An int value that may be absent.
int? _ni(Msg m, String k) => switch (m.args[k]) { final num n => n.toInt(), _ => null };

/// "30 min" or "45 s", as the English.
String _mins(int secs) => secs % 60 == 0 ? '${secs ~/ 60} min' : '$secs s';

/// A size with the Greek decimal comma: "1,25 GB", "512,0 MB".
String _gb(int b) => (b >= 1 << 30 ? '${(b / (1 << 30)).toStringAsFixed(2)} GB' : '${(b / (1 << 20)).toStringAsFixed(1)} MB')
    .replaceAll('.', ',');

/// A power plan's name in the Greek Windows 10 (0.12.0): the plans Windows brings by their GUID,
/// else [fallback] (Windows' own name, or the GUID).
String elPlanName(String? guid, String fallback) => switch (guid?.toLowerCase()) {
      PowerPlanIds.balanced => 'Ισορροπημένο',
      PowerPlanIds.powerSaver => 'Εξοικονόμηση ενέργειας',
      PowerPlanIds.highPerformance => 'Υψηλές επιδόσεις',
      PowerPlanIds.ultimate => 'Ultimate Performance',
      _ => fallback,
    };

String _plan(Msg m) => elPlanName(m.args['guid'] as String?, '${m.args['plan'] ?? '?'}');

/// [n] and the word in the singular or the plural.

String _n(int n, String one, String many) => '$n ${n == 1 ? one : many}';

/// The live mapping's tracks that are audio files next to the film (not read by the check), 0.42.2.
String _liveUnread(Msg m) {
  final u = _ls(m, 'unread');
  return u.isEmpty ? '' : '· ${u.length == 1 ? 'το κομμάτι' : 'τα κομμάτια'} ${u.join(', ')} δεν είναι στην ταινία (αρχεία ήχου): δεν διαβάζονται εδώ';
}

/// A film's subtitle track from its JSON (FilmSubTrack / EmbeddedSub.toJson) in Greek, as the
/// English label: "#2 eng «Αγγλικά» (PGS, εικόνα, αναγκαστικό)" (P10).
String elTrackLabel(Object? json) {
  if (json is! Map) return '?';
  final index = json['index'], lang = json['lang'], title = json['title'], codec = json['codec'];
  final parts = [
    '#${index is int ? index + 1 : '?'}',
    if (lang is String) lang,
    if (title is String) '«$title»',
  ];
  final notes = [
    subCodecName(codec is String ? codec : null),
    if (subKindOf(codec is String ? codec : null) == SubKind.picture) 'εικόνα',
    if (json['forced'] == true) 'αναγκαστικό',
    if (json['default'] == true) 'προεπιλογή',
  ];
  return '${parts.join(' ')} (${notes.join(', ')})';
}

/// The tracks' Greek labels, joined; "κανένα" for none.
String _tracks(Object? list) => list is List && list.isNotEmpty ? list.map(elTrackLabel).join(', ') : 'κανένα';

/// P11l: the broadcasts and the subtitle choice of a film_tracks check, in Greek.
String _filmTracks(Msg m) {
  final kind = switch (m.s('choice')) {
    'full' => 'πλήρεις',
    'sdh' => 'SDH',
    'forced' => 'αναγκαστικοί',
    'ad' => 'κείμενο AD',
    'none' => 'κανένας',
    _ => '?',
  };
  return [
    for (final b in (m.args['broadcasts'] as List?) ?? const [])
      // 0.56.5 (F19): the name, else the slot's word, never both; the Original's copies "not used"
      if (b is Map)
        b['unused'] == true
            ? '${slotWord('${b['slot']}', el: true)}: δεν χρησιμοποιείται'
            : '${b['name'] ?? slotWord('${b['slot']}', el: true)} (${b['language'] ?? '?'}${b.containsKey('phone') ? ', μόνο κινητά' : ''})',
    'υπότιτλοι: $kind${m.args['language'] == null ? '' : ' ${m.args['language']}'}',
  ].join(', ');
}

/// P11p/P11u: which way a film_tracks check's film plays, in Greek (and why one track).
String _filmWay(Msg m) => switch (m.s('way')) {
      'master' => 'master του prepare_film',
      'live' => 'τα δικά της κομμάτια με ζωντανή αντιστοίχιση, ${_n(m.i('versions'), 'εκδοχή', 'εκδοχές')}'
          '${m.args['gains'] == true ? ', με εξίσωση έντασης στο επίπεδο της ταινίας' : ''}'
          '${m.args['auto'] == true ? ' (οι σίγουρες εκδοχές της, από το πρόγραμμα)' : ''}',
      _ => 'ένα κομμάτι ήχου στην πρώτη μετάδοση${switch (m.s('track_why')) {
          'chosen' => ' (επιλογή στο «Ήχος και γλώσσες»)',
          'conflict' => ' (οι εκδοχές της αντιφάσκουν: «Ήχος και γλώσσες»)',
          'one_version' => ' (μία δική της εκδοχή)',
          'not_chosen' => ' («Ήχος και γλώσσες»: Κάθε εκπομπή τη δική της εκδοχή)',
          _ => '',
        }}',
    };

const _days = ['Δευτέρα', 'Τρίτη', 'Τετάρτη', 'Πέμπτη', 'Παρασκευή', 'Σάββατο', 'Κυριακή'];
const _months = [
  'Ιανουαρίου', 'Φεβρουαρίου', 'Μαρτίου', 'Απριλίου', 'Μαΐου', 'Ιουνίου', //
  'Ιουλίου', 'Αυγούστου', 'Σεπτεμβρίου', 'Οκτωβρίου', 'Νοεμβρίου', 'Δεκεμβρίου',
];

/// "2026-10-01" (and the weekday 1..7) as "Πέμπτη 1 Οκτωβρίου 2026".
String _date(String iso, int? weekday) {
  final p = iso.split('-').map(int.tryParse).toList();
  if (p.length != 3 || p.any((x) => x == null)) return iso;
  final day = weekday == null || weekday < 1 || weekday > 7 ? '' : '${_days[weekday - 1]} ';
  return '$day${p[2]} ${_months[p[1]! - 1]} ${p[0]}';
}

/// The show's window of the Windows Update check.
String _window(Msg m) =>
    '${m.s('from')}-${m.s('to')}${m.args['no_starts'] == true ? ' (τις επόμενες 4 ώρες: καμία προγραμματισμένη έναρξη)' : ''}';

/// How the hub's card was recognised (hub_card.dart's `hubHowArgs`).
String _how(Msg m) => switch (m.s('how_kind')) {
      'usb_id' => 'το USB ID του ${m.s('usb')}',
      'usb_name' => "το όνομά του στο USB '${m.s('usb_name')}' (${m.s('usb')})",
      'windows_name' => 'το όνομά του στα Windows${m.args['usb'] == null ? ' (το USB ID δεν διαβάζεται)' : ' (USB ID ${m.s('usb')})'}',
      _ => m.s('how'),
    };

/// Where the player's mpv came from (places.dart's MpvSource).
String _mpvFrom(Msg m) => switch (m.s('source')) {
      'command_line' => 'από το --mpv',
      'bundled' => 'δίπλα στην εφαρμογή',
      'show_file' => 'από το "mpv" του αρχείου προβολής',
      'environment' => 'από το AURACAST_MPV',
      'pinned' => 'από τον σταθερό φάκελο',
      _ => 'από το PATH',
    };

/// A display's mode("1920x1080 στα 24 Hz").
String _mode(Msg m) => m.args['w'] == null
    ? 'άγνωστη ανάλυση'
    : '${m.s('w')}x${m.s('h')} στα ${m.args['hz'] == null ? '?' : m.s('hz')} Hz';

/// What closing the lid does (Windows' power action 0..3).
String _lidAction(int a) => switch (a) {
      0 => 'δεν κάνει τίποτα',
      1 => 'βάζει τον φορητό σε αναστολή λειτουργίας',
      2 => 'βάζει τον φορητό σε αδρανοποίηση',
      3 => 'τερματίζει τον φορητό',
      _ => 'κάνει την ενέργεια $a',
    };

/// The kit's state in capitals, as the kit panel says it.
String _kitState(String s) => switch (s) {
      'setup' => 'ΡΥΘΜΙΣΕΙΣ (SETUP)',
      'show' => 'ΛΕΙΤΟΥΡΓΙΑ ΠΡΟΒΟΛΗΣ (SHOW)',
      'on_air' => 'ΣΤΟΝ ΑΕΡΑ',
      _ => s.toUpperCase(),
    };

/// A broadcast's air state.
String _air(String a) => switch (a) {
      'on_air' => 'στον αέρα',
      'starting' => 'ξεκινά',
      'error' => 'ΣΦΑΛΜΑ',
      'no_link' => 'ΧΩΡΙΣ ΣΥΝΔΕΣΗ',
      'off' => 'κλειστή',
      _ => a,
    };

/// One problem of the subtitle norms, as preshow.dart encodes it ("12|lines|3", "14|chars|45").
String _norm(String e) {
  if (e == '...') return '...';
  final p = e.split('|');
  if (p.length < 3) return e;
  return switch (p[1]) {
    'lines' => '#${p[0]} ${p[2]} γραμμές',
    'chars' => '#${p[0]} γραμμή ${p[2]} χαρακτήρων',
    _ => '#${p[0]} ${p.sublist(2).join('|')}',
  };
}

const _later = 'δεν υπάρχει ακόμη (φάση P5): ελέγξτε το με το χέρι';

const _prepareFilm = 'Φτιάξτε ξανά το master με το tools\\media\\prepare_film.ps1 (FLAC, 48 kHz, η διάταξη του Inclusia): το mpv '
    'πρέπει να περνά τον ήχο στο Inclusia ανέγγιχτο.';

const _extend = 'Συνδέστε τον προβολέα και πατήστε Win+P > Επέκταση (ποτέ Αναπαραγωγή).';

// ---- the table ----------------------------------------------------------------------------------

final Map<String, ElText> elChecks = {
  // A result written in English only (older callers): shown as it is.
  'check.text': (m) => m.en,

  // What runs now (the sheet's progress line).
  'check.progress.laptop': (m) => 'ο φορητός',
  'check.progress.projector': (m) => 'ο προβολέας',
  'check.progress.sound': (m) => 'ο ήχος',
  'check.progress.formats': (m) => 'ανάγνωση των μορφών των ταινιών',
  'check.progress.film': (m) => 'ταινία ${m.i('n')} από ${m.i('count')}: ${m.s('title')}',
  'check.progress.done': (m) => '',

  // The cues (P4).
  'check.cues.title': (m) => 'Τα cue',
  'check.cues.summary': (m) {
    final to = _ls(m, 'targets');
    return '${_n(m.i('osc'), 'μήνυμα OSC', 'μηνύματα OSC')}${to.isEmpty ? '' : ' προς ${to.join(', ')}'}, '
        '${_n(m.i('prompts'), 'υπενθύμιση', 'υπενθυμίσεις')} για τον χειριστή';
  },
  'check.cues_unsupported.title': (m) => 'Κάθε cue μπορεί να σταλεί',
  'check.cues_unsupported.detail': (m) {
    final kinds = _ls(m, 'kinds'), counts = _ls(m, 'counts');
    final parts = [for (var k = 0; k < kinds.length; k++) '${k < counts.length ? counts[k] : '?'} cue του είδους "${kinds[k]}"'];
    return '${parts.join(', ')}: μένουν στο αρχείο προβολής, αλλά αυτό το πρόγραμμα δεν τα στέλνει';
  },
  'check.cues_unsupported.fix': (m) =>
      'Δώστε τα με το χέρι ή κάντε τα cue OSC ή υπενθυμίσεις (docs/show-player.md "Cues").',
  'check.cues_names.title': (m) => 'Οι προορισμοί των cue είναι διευθύνσεις IP',
  'check.cues_names.detail': (m) =>
      '${_ls(m, 'names').join(', ')}: δίνονται με όνομα, που πρέπει να βρίσκεται στο δίκτυο του χώρου τη στιγμή του cue',
  'check.cues_names.fix': (m) => 'Γράψτε τη διεύθυνση IP της κονσόλας στο cue_targets (π.χ. "192.168.1.50").',

  // The laptop's power settings.
  'check.power.unreadable': (m) => 'το σχέδιο παροχής ενέργειας δεν διαβάστηκε',
  'check.sleep.title': (m) => 'Αναστολή λειτουργίας και αδρανοποίηση: ποτέ',
  'check.sleep.fix': (m) => 'Ρυθμίσεις > Σύστημα > Παροχή ενέργειας και αναστολή λειτουργίας > Αναστολή λειτουργίας: '
      '"Όταν είναι συνδεδεμένος στο ρεύμα" Ποτέ (και "Όταν λειτουργεί με μπαταρία" Ποτέ). Αδρανοποίηση: Πίνακας Ελέγχου > '
      'Επιλογές παροχής ενέργειας > Αλλαγή ρυθμίσεων σχεδίου > Αλλαγή ρυθμίσεων παροχής ενέργειας για προχωρημένους > '
      'Αναστολή λειτουργίας > Αδρανοποίηση μετά από: Ποτέ.',
  'check.sleep.mains': (m) => [
        if (_ni(m, 'sleep_s') case final s?) 'ο φορητός μπαίνει σε αναστολή λειτουργίας μετά από ${_mins(s)} στο ρεύμα',
        if (_ni(m, 'hibernate_s') case final h?) 'μπαίνει σε αδρανοποίηση μετά από ${_mins(h)} στο ρεύμα',
      ].join('· '),
  'check.sleep.battery': (m) =>
      'ποτέ στο ρεύμα, αλλά με μπαταρία μπαίνει σε αναστολή λειτουργίας μετά από ${_mins(m.i('s'))} (αν βγει το καλώδιο)',
  'check.sleep.never': (m) => 'ποτέ, στο ρεύμα και με μπαταρία',
  'check.display_off.title': (m) => 'Οι οθόνες δεν σβήνουν ποτέ',
  'check.display_off.fix': (m) => 'Ρυθμίσεις > Σύστημα > Παροχή ενέργειας και αναστολή λειτουργίας > Οθόνη: '
      '"Όταν είναι συνδεδεμένος στο ρεύμα, απενεργοποίηση μετά από" Ποτέ (και "Όταν λειτουργεί με μπαταρία" Ποτέ).',
  'check.display_off.mains': (m) =>
      'οι οθόνες, και ο προβολέας, σβήνουν μετά από ${_mins(m.i('s'))} χωρίς πάτημα πλήκτρου',
  'check.display_off.battery': (m) => 'ποτέ στο ρεύμα, μετά από ${_mins(m.i('s'))} με μπαταρία',
  'check.display_off.never': (m) => 'ποτέ',
  'check.lid.title': (m) => 'Το κλείσιμο του καπακιού δεν κάνει τίποτα',
  'check.lid.fix': (m) => 'Πίνακας Ελέγχου > Υλικό και ήχος > Επιλογές παροχής ενέργειας > "Επιλογή λειτουργίας κατά το '
      'κλείσιμο του καπακιού" > Όταν κλείνω το καπάκι: Καμία ενέργεια (στο ρεύμα και με μπαταρία).',
  'check.lid.none': (m) => 'καμία ρύθμιση καπακιού (επιτραπέζιος υπολογιστής)',
  'check.lid.mains': (m) => 'το κλείσιμο του καπακιού ${_lidAction(m.i('action'))} (στο ρεύμα)',
  'check.lid.battery': (m) => 'τίποτα στο ρεύμα· με μπαταρία το κλείσιμο ${_lidAction(m.i('action'))}',
  'check.lid.nothing': (m) => 'δεν κάνει τίποτα',
  // 0.57.3 (Q3)
  'check.disk_idle.title': (m) => 'Οι σκληροί δίσκοι δεν σβήνουν ποτέ',
  'check.disk_idle.never': (m) => 'ποτέ',
  'check.disk_idle.on': (m) => 'οι σκληροί δίσκοι σβήνουν μετά από ${m.i('ac') == 0 ? 'ποτέ' : _mins(m.i('ac'))} στο ρεύμα, '
      '${m.i('dc') == 0 ? 'ποτέ' : _mins(m.i('dc'))} με μπαταρία: ένας δίσκος USB με τις ταινίες που κοιμάται κόβει τον ήχο της '
      'επόμενης ταινίας έως 4 δευτ. στην αρχή της',
  'check.disk_idle.fix': (m) => 'Πίνακας Ελέγχου > Επιλογές παροχής ενέργειας > Αλλαγή ρυθμίσεων σχεδίου > Αλλαγή ρυθμίσεων '
      'παροχής ενέργειας για προχωρημένους > Σκληρός δίσκος > Απενεργοποίηση σκληρού δίσκου μετά από: 0 (Ποτέ), στο ρεύμα '
      'και με μπαταρία.',
  'check.usb_suspend.title': (m) => 'Επιλεκτική αναστολή USB κλειστή',
  'check.usb_suspend.fix': (m) => 'Πίνακας Ελέγχου > Επιλογές παροχής ενέργειας > Αλλαγή ρυθμίσεων σχεδίου > Αλλαγή '
      'ρυθμίσεων παροχής ενέργειας για προχωρημένους > Ρυθμίσεις USB > Ρύθμιση επιλεκτικής αναστολής USB: '
      'Απενεργοποιημένη (στο ρεύμα και με μπαταρία).',
  'check.usb_suspend.not_shown': (m) => 'η ρύθμιση δεν εμφανίζεται σε αυτόν τον φορητό',
  'check.usb_suspend.on': (m) =>
      'ανοιχτή: τα Windows μπορεί να κοιμίσουν συσκευές USB (οι κατασκευαστές καρτών ήχου τη θεωρούν αιτία διακοπών του ήχου)',
  'check.usb_suspend.off': (m) => 'κλειστή',
  // 0.12.0: the power plan (checks/power_plan.dart).
  'check.power_plan.title': (m) => 'Σχέδιο παροχής ενέργειας: Υψηλές επιδόσεις',
  'check.power_plan.fix': (m) => 'Πατήστε «Αλλαγή» σε αυτή τη γραμμή (δεν χρειάζονται δικαιώματα διαχειριστή), ή Πίνακας '
      'Ελέγχου > Υλικό και Ήχος > Επιλογές παροχής ενέργειας > Υψηλές επιδόσεις («Εμφάνιση πρόσθετων σχεδίων»). Μετά '
      'τρέξτε ξανά τους ελέγχους: η αναστολή λειτουργίας, η οθόνη και η αναστολή USB ρυθμίζονται ανά σχέδιο.',
  'check.power_plan.ok': (m) => 'ενεργό: ${_plan(m)}',
  'check.power_plan.other': (m) => 'ενεργό: ${_plan(m)}. Με το Ισορροπημένο τα Windows άφηναν κενές έως 14 % των θέσεων '
      'ήχου USB προς το Inclusia όσο ο φορητός ήταν απασχολημένος (το Inclusia τις συμπληρώνει, αλλά ο ήχος είναι καλύτερος χωρίς '
      'αυτό)· με τις Υψηλές επιδόσεις καμία',
  'check.power_plan.missing': (m) =>
      'ενεργό: ${_plan(m)}, και αυτός ο φορητός δεν έχει σχέδιο Υψηλές επιδόσεις (συνηθίζεται σε φορητούς με Modern Standby)',
  'check.power_plan.missing_fix': (m) => 'Κρατήστε τον φορητό στο ρεύμα και βάλτε τη λειτουργία παροχής ενέργειας στις '
      'Καλύτερες επιδόσεις (το εικονίδιο της μπαταρίας στη γραμμή εργασιών, ή Ρυθμίσεις > Σύστημα > Παροχή ενέργειας και '
      'αναστολή λειτουργίας > Λειτουργία παροχής ενέργειας). Ο πάγκος μέτρησε μόνο τις Υψηλές επιδόσεις. Σε μια Γραμμή '
      'εντολών, το powercfg -duplicatescheme 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c μπορεί να φέρει πίσω το σχέδιο (μερικοί '
      'φορητοί το αρνούνται)· μετά τρέξτε ξανά τους ελέγχους.',

  'check.screensaver.title': (m) => 'Προφύλαξη οθόνης: καμία',
  'check.screensaver.fix': (m) => 'Ρυθμίσεις > Εξατομίκευση > Οθόνη κλειδώματος > Ρυθμίσεις προφύλαξης οθόνης > '
      'Προφύλαξη οθόνης: (Καμία). Το ότι η οθόνη μένει ανοιχτή δεν σταματά μια προφύλαξη οθόνης.',
  'check.screensaver.none': (m) => 'καμία',
  'check.screensaver.on': (m) => 'η προφύλαξη οθόνης ${m.s('name')} ξεκινά'
      '${_ni(m, 's') == null ? '' : ' μετά από ${_mins(_ni(m, 's')!)}'} χωρίς πάτημα πλήκτρου'
      '${m.args['policy'] == true ? ' (ορίζεται από πολιτική: ρωτήστε τον διαχειριστή του φορητού)' : ''}',
  'check.notifications.title': (m) => 'Καμία ειδοποίηση στην οθόνη',
  'check.notifications.fix': (m) => 'Ανοίξτε την Υποβοήθηση εστίασης: Ρυθμίσεις > Σύστημα > Υποβοήθηση εστίασης > Μόνο '
      'ξυπνητήρια (ή Win+A, Υποβοήθηση εστίασης). Ή κλείστε τις ειδοποιήσεις: Ρυθμίσεις > Σύστημα > Ειδοποιήσεις και '
      'ενέργειες. Κρατήστε την οθόνη του φορητού κύρια οθόνη, ώστε ό,τι εμφανιστεί να πέφτει εκεί και όχι στον προβολέα.',
  'check.notifications.off': (m) => 'οι ειδοποιήσεις είναι κλειστές',
  'check.notifications.presentation': (m) => 'λειτουργία παρουσίασης: τα Windows κρατούν τις ειδοποιήσεις',
  'check.notifications.quiet': (m) => 'ώρες ησυχίας: τα Windows κρατούν τις ειδοποιήσεις',
  'check.notifications.unreadable': (m) => 'η κατάσταση των ειδοποιήσεων δεν διαβάστηκε',
  'check.notifications.on': (m) => 'οι ειδοποιήσεις είναι ανοιχτές (τα Windows δεν λένε στα προγράμματα αν η Υποβοήθηση '
      'εστίασης είναι ανοιχτή: ελέγξτε το με το χέρι)',

  // Windows Update, restarts, the time zone, the clock.
  'check.active_hours.title': (m) => 'Windows Update: καμία επανεκκίνηση κατά την προβολή',
  'check.active_hours.paused': (m) => 'οι ενημερώσεις είναι σε παύση έως ${_date(m.s('until'), _ni(m, 'weekday'))}',
  'check.active_hours.fix': (m) => 'Ρυθμίσεις > Ενημέρωση και ασφάλεια > Windows Update > Αλλαγή ωρών χρήσης: από '
      '${m.i('from_h')} έως ${m.i('to_h')} (το πολύ 18 ώρες), ή "Παύση ενημερώσεων για 7 ημέρες".',
  'check.active_hours.unreadable': (m) => 'οι ώρες χρήσης δεν διαβάστηκαν· η προβολή είναι ${_window(m)}',
  'check.active_hours.covered': (m) => 'οι ώρες χρήσης ${m.s('hours')} καλύπτουν την προβολή (${_window(m)})',
  'check.active_hours.outside': (m) => 'οι ώρες χρήσης είναι ${m.s('hours')}· η προβολή είναι ${_window(m)}: τα Windows '
      'μπορεί να κάνουν επανεκκίνηση για ενημερώσεις μέσα σε αυτήν',
  'check.pending_restart.title': (m) => 'Καμία επανεκκίνηση σε αναμονή',
  'check.pending_restart.none': (m) => 'καμία',
  'check.pending_restart.pending': (m) =>
      'τα Windows περιμένουν επανεκκίνηση για να ολοκληρώσουν ενημερώσεις: μπορεί να την κάνουν μόνα τους',
  'check.pending_restart.fix': (m) => 'Κάντε επανεκκίνηση του φορητού τώρα, πολύ πριν την προβολή (Έναρξη > '
      'Τροφοδοσία > Ενημέρωση και επανεκκίνηση), και ελέγξτε ξανά.',
  'check.time_zone.title': (m) => 'Ο φορητός είναι σε ώρα Αθήνας',
  'check.time_zone.ok': (m) => m.s('utc'),
  'check.time_zone.other': (m) => 'ο φορητός είναι σε ${m.s('local')}, η Αθήνα σε ${m.s('athens')}: το πρόγραμμα '
      'χρησιμοποιεί ούτως ή άλλως ώρα Αθήνας, τα άλλα προγράμματα όχι',
  'check.time_zone.fix': (m) => 'Ρυθμίσεις > Ώρα και γλώσσα > Ημερομηνία και ώρα > Ζώνη ώρας: (UTC+02:00) Αθήνα, '
      'Βουκουρέστι· "Αυτόματη προσαρμογή για τη θερινή ώρα" ανοιχτό.',
  'check.clock.title': (m) => 'Το ρολόι του φορητού είναι σωστό (με ακρίβεια 1 s)',
  'check.clock.not_yet': (m) => 'δεν ελέγχθηκε ακόμη (στην εκκίνηση και κάθε 30 min)',
  // The clock check's own summary (time/sntp.dart) comes as a value.
  'check.clock.ok': (m) => elSub(m, 'summary'),
  'check.clock.warn': (m) => elSub(m, 'summary'),
  'check.clock.fix': (m) => 'Ρυθμίσεις > Ώρα και γλώσσα > Ημερομηνία και ώρα > "Συγχρονισμός τώρα" (θέλει internet). '
      'Το πρόγραμμα δεν αλλάζει ποτέ το ρολόι: για να το αλλάξει ένα πρόγραμμα χρειάζονται δικαιώματα διαχειριστή.',

  // The projector.
  'check.projector.title': (m) => 'Ο προβολέας: συνδεδεμένος, σε επέκταση, όχι η κύρια οθόνη',
  'check.projector.windowed': (m) => 'σε παράθυρο (πρόβα): το mpv παίζει σε παράθυρο στον φορητό',
  'check.projector.unreadable': (m) => 'οι οθόνες δεν διαβάστηκαν',
  'check.projector.extend_fix': (m) => _extend,
  'check.projector.one_display': (m) =>
      'τα Windows έχουν μία οθόνη: ο προβολέας δεν είναι συνδεδεμένος ή οι οθόνες είναι σε αναπαραγωγή',
  'check.projector.no_screen': (m) => 'το projector.screen δεν ορίζεται στο αρχείο προβολής: το mpv διαλέγει οθόνη '
      '(${_n(m.i('count'), 'συνδεδεμένη', 'συνδεδεμένες')})',
  'check.projector.no_screen_fix': (m) =>
      'Γράψτε "projector": {"screen": N} (0 = η πρώτη οθόνη) στο αρχείο προβολής.',
  'check.projector.out_of_range': (m) => 'το αρχείο προβολής λέει οθόνη ${m.i('n')}, τα Windows έχουν '
      '${m.i('count')} (0 έως ${m.i('count') - 1})',
  'check.projector.out_of_range_fix': (m) => '$_extend Ή διορθώστε το "projector.screen" στο αρχείο προβολής.',
  'check.projector.duplicate': (m) => 'η οθόνη ${m.i('n')} δείχνει την ίδια εικόνα με άλλη οθόνη',
  'check.projector.primary': (m) => 'η οθόνη ${m.i('n')} (ο προβολέας, ${_mode(m)}) είναι η κύρια οθόνη: τα '
      'αναδυόμενα παράθυρα και οι ειδοποιήσεις πέφτουν πάνω της',
  'check.projector.primary_fix': (m) => 'Ρυθμίσεις > Σύστημα > Οθόνη: επιλέξτε την οθόνη του φορητού και τσεκάρετε '
      '"Να γίνει αυτή η κύρια οθόνη μου".',
  'check.projector.ok': (m) => 'οθόνη ${m.i('n')}: ${_mode(m)}, σε επέκταση',
  // 0.39.0 (P12f)
  'check.windows_hdr.title': (m) => 'Ο διακόπτης HDR των Windows ταιριάζει στον προβολέα',
  'check.windows_hdr.on': (m) => 'το HDR των Windows είναι ανοιχτό στην οθόνη ${m.i('n')}, ο προβολέας είναι SDR: η εικόνα '
      'φαίνεται ξεθωριασμένη',
  'check.windows_hdr.on_fix': (m) => 'Ρυθμίσεις > Σύστημα > Οθόνη: επιλέξτε την οθόνη ${m.i('n')} και κλείστε το "Χρήση HDR" '
      '(για προβολέα HDR: βάλτε "hdr": true στο projector του αρχείου προβολής).',
  'check.windows_hdr.off': (m) => 'το αρχείο προβολής λέει προβολέα HDR, το HDR των Windows είναι κλειστό στην οθόνη '
      '${m.i('n')}: οι ταινίες HDR φτάνουν σε αυτόν ως SDR',
  'check.windows_hdr.off_fix': (m) => 'Ρυθμίσεις > Σύστημα > Οθόνη: επιλέξτε την οθόνη ${m.i('n')} και ανοίξτε το "Χρήση HDR" '
      '(ή αφαιρέστε το "hdr" από τον προβολέα).',
  'check.refresh.title': (m) => 'Ο ρυθμός ανανέωσης του προβολέα ταιριάζει στις ταινίες',
  'check.refresh.unreadable': (m) => 'ο ρυθμός ανανέωσης της οθόνης ${m.i('n')} δεν διαβάστηκε',
  'check.refresh.unknown_fps': (m) =>
      'η οθόνη ${m.i('n')} δουλεύει στα ${m.i('hz')} Hz· οι ρυθμοί καρέ των ταινιών δεν είναι γνωστοί ακόμη',
  'check.refresh.ok': (m) =>
      'τα ${m.i('hz')} Hz ταιριάζουν σε κάθε ταινία (${_ls(m, 'fps').map((f) => f.replaceAll('.', ',')).join(', ')} fps)',
  'check.refresh.judder': (m) {
    final films = _ls(m, 'films'), fps = _ls(m, 'fps');
    final list = [for (var k = 0; k < films.length; k++) '${films[k]} (${k < fps.length ? fps[k].replaceAll('.', ',') : '?'} fps)'];
    return 'η οθόνη ${m.i('n')} δουλεύει στα ${m.i('hz')} Hz: ${list.join(', ')} θα τρεμόπαιζε '
        '(καρέ που δείχνονται άνισα)';
  },
  'check.refresh.fix': (m) => 'Βάλτε την οθόνη ${m.i('n')} σε πολλαπλάσιο του ρυθμού της ταινίας (24 fps: 24 Hz· '
      '25 fps: 50 Hz): Ρυθμίσεις > Σύστημα > Οθόνη > Ρυθμίσεις οθόνης για προχωρημένους > Ιδιότητες προσαρμογέα οθόνης > '
      'Οθόνη > Ρυθμός ανανέωσης οθόνης. Μην τεντώνετε και μη διορθώνετε τραπέζιο στην εικόνα· το πρόγραμμα δεν αλλάζει '
      'τίποτα μόνο του.',

  // The sound: the hub's card and the kit.
  'check.hub_card.title': (m) => 'Η κάρτα ήχου USB του Inclusia είναι συνδεδεμένη',
  'check.hub_card.title_unused': (m) => 'Η κάρτα ήχου USB του Inclusia (δεν χρησιμοποιείται)',
  'check.hub_card.null_audio': (m) => 'ήχος "null" (πρόβα): χωρίς ήχο, άρα η κάρτα του Inclusia δεν χρειάζεται· τίποτα για διόρθωση',
  // 0.42.1: the laptop's own output for rehearsals.
  'check.hub_card.laptop': (m) => 'ο ήχος παίζει στο «${m.s('name')}» του φορητού (πρόβα): το Inclusia και το κοινό δεν παίρνουν ήχο',
  'check.hub_card.laptop_missing': (m) => 'η έξοδος του φορητού της προβολής δεν είναι συνδεδεμένη: χωρίς ήχο (πρόβα)',
  'check.hub_card.laptop_fix': (m) => 'Για την προβολή, επιλέξτε την κάρτα του Inclusia στις Ρυθμίσεις > Ήχος, στη λίστα «Ήχος».',
  // 0.43.0 (P12l): the sound output chosen by itself, the hall output without Inclusia
  'check.sound_output.title': (m) => 'Ήχος',
  'check.sound_output.hub': (m) => 'Ήχος: ${m.s('name')} (αυτόματα: η κάρτα του Inclusia είναι συνδεδεμένη)',
  'check.sound_output.none': (m) => 'Ήχος: καμία συσκευή ήχου εκτός από την κάρτα του Inclusia '
      '(${m.args['auto'] == true ? 'αυτόματα, χωρίς Inclusia' : 'μόνο η έξοδος της αίθουσας'}): οι ταινίες παίζουν χωρίς ήχο',
  'check.sound_output.none_fix': (m) => 'Συνδέστε τον ήχο της αίθουσας (την υποδοχή ακουστικών του φορητού, HDMI στον προβολέα ή '
      'τον ενισχυτή, μια κάρτα ήχου USB) ή το Inclusia, και ελέγξτε ξανά.',
  'check.sound_output.hall': (m) {
    final how = switch (m.args['how']) {
      'chosen' => 'η έξοδος που επιλέχθηκε στις Ρυθμίσεις > Ήχος',
      'chosen_missing' => 'το «${m.s('chosen')}» δεν είναι συνδεδεμένο: η προεπιλεγμένη έξοδος των Windows',
      'first' => 'η πρώτη έξοδος (τα Windows δεν ορίζουν προεπιλογή)',
      _ => 'η προεπιλεγμένη έξοδος των Windows',
    };
    final layout = m.args['layout'] == 'stereo' ? 'στερεοφωνικά' : m.s('layout');
    return 'Ήχος: ${m.s('name')} (χωρίς Inclusia): $how, $layout, κοινόχρηστα· ο κύριος ήχος κάθε ταινίας '
        '(ένα έτοιμο master: η 1η εκδοχή του)';
  },
  'check.sound_output.missing_fix': (m) =>
      'Συνδέστε το «${m.s('chosen')}», ή επιλέξτε άλλη έξοδο στις Ρυθμίσεις > Ήχος > Έξοδος αίθουσας.',
  'check.hub_card.auto_absent': (m) =>
      'Το Inclusia δεν είναι συνδεδεμένο: τα κινητά και το Auracast δεν παίρνουν τίποτα· η αίθουσα ακούει την ταινία',
  'check.hub_card.hall_only': (m) => 'η προβολή παίζει μόνο στην αίθουσα: τα κινητά και το Auracast δεν παίρνουν τίποτα',
  'check.hub_card.auto_fix': (m) => 'Για τα κινητά και το Auracast, συνδέστε το καλώδιο USB του Inclusia: το πρόγραμμα περνά μόνο '
      'του στο Inclusia ανάμεσα σε ταινίες.',
  'check.hub_card.hall_fix': (m) => 'Για τα κινητά και το Auracast, επιλέξτε «Αυτόματα» στις Ρυθμίσεις > Ήχος, στη λίστα «Ήχος».',
  'check.hub_card.fix_or_auto': (m) => 'Συνδέστε το Inclusia στον φορητό με το καλώδιο USB του, στην ίδια θύρα USB όπως στον τεχνικό '
      'έλεγχο (το Inclusia κρατά την κάρτα και τη θύρα με την οποία πρωτομίλησε μέχρι να επανεκκινήσει, ADR-0011). Για προβολή '
      'χωρίς Inclusia, επιλέξτε «Αυτόματα» στις Ρυθμίσεις > Ήχος, στη λίστα «Ήχος»: ο ήχος της ταινίας πηγαίνει τότε στην έξοδο '
      'ήχου του φορητού.',
  'check.hub_card.fix': (m) => 'Συνδέστε το Inclusia στον φορητό με το καλώδιο USB του, στην ίδια θύρα USB όπως στον τεχνικό '
      'έλεγχο (το Inclusia κρατά την κάρτα και τη θύρα με την οποία πρωτομίλησε μέχρι να επανεκκινήσει, ADR-0011).',
  'check.hub_card.device_unknown': (m) => 'το audio.device του αρχείου προβολής (${m.s('device')}) δεν το ξέρουν τα Windows',
  'check.hub_card.device_disconnected': (m) => 'το audio.device του αρχείου προβολής (${m.s('device')}) δεν είναι συνδεδεμένο',
  'check.hub_card.not_hub': (m) => "το audio.device είναι το '${m.s('name')}', όχι κάρτα του Inclusia",
  'check.hub_card.not_hub_fix': (m) =>
      'Σβήστε το "device" από το audio του αρχείου προβολής, ώστε το πρόγραμμα να βρει το Inclusia από το USB ID του.',
  'check.hub_card.wrong_card': (m) => 'το audio.device είναι η ${m.s('card')}, η προβολή θέλει ${m.i('channels')} '
      'κανάλια (${m.s('layout')})',
  'check.hub_card.ok_device': (m) => '${m.s('name')}: η ${m.s('card')} (από ${_how(m)})',
  'check.hub_card.found': (m) =>
      '${m.s('name')} = η ${m.s('card')}, βρέθηκε από ${_how(m)}· το πρόγραμμα παίζει σε αυτήν',
  'check.hub_search.many': (m) => 'περισσότερες από μία κάρτες Inclusia ${m.i('channels')} καναλιών: '
      '${_ls(m, 'cards').join(', ')}: γράψτε τη σωστή στο audio.device του αρχείου προβολής',
  'check.hub_search.wrong': (m) => "βρέθηκε το '${m.s('name')}' = η ${m.s('card')} (από ${_how(m)}), αλλά η προβολή "
      'θέλει την κάρτα ${m.i('channels')} καναλιών',
  'check.hub_search.unknown': (m) =>
      "βρέθηκε το '${m.s('name')}', αλλά όχι ποια κάρτα είναι (κανένα γνωστό USB ID ή όνομα του Inclusia)",
  'check.hub_search.none': (m) {
    final outs = _ls(m, 'outputs');
    return 'η κάρτα ήχου USB του Inclusia δεν είναι συνδεδεμένη (τα Windows έχουν: '
        '${outs.isEmpty ? 'καμία έξοδο ήχου' : outs.join('· ')})';
  },
  // The player's mpv (P7).
  'check.mpv.title': (m) => 'Το mpv του προγράμματος είναι η έκδοση των προβολών (mpv v0.40.0)',
  'check.mpv.cannot_run': (m) => 'το mpv δεν ξεκινά: ${m.s('path')} (${_mpvFrom(m)})',
  'check.mpv.other_version': (m) => '"${m.s('version')}" δεν είναι το mpv v0.40.0: ${m.s('path')} (${_mpvFrom(m)})· '
      'νεότερες εκδόσεις μπορεί να μετακινήσουν κανάλια του Inclusia (mpv issue #18516)',
  'check.mpv.ok': (m) => 'mpv v0.40.0, ${_mpvFrom(m)}: ${m.s('path')}',
  'check.mpv.ok16': (m) => 'mpv v0.40.0 (με τη διόρθωση για 16 κανάλια), ${_mpvFrom(m)}: ${m.s('path')}',
  // 0.46.1 (P12r)
  'check.mpv.wide': (m) => 'η κάρτα ήχου του Inclusia έχει ${m.s('channels')} κανάλια, αλλά αυτό το mpv ανοίγει έως 8: '
      '${m.s('path')} (${_mpvFrom(m)}). Οι ταινίες θα έπαιζαν χωρίς ήχο στα κινητά και στο Auracast.',
  'check.mpv.fix_wide': (m) => 'Βάλτε 16 κανάλια στις ρυθμίσεις της προβολής ("Κανάλια της κάρτας του Inclusia") και '
      'αποθηκεύστε, μετά κλείστε το Show Player και ξεκινήστε το ξανά από το πακέτο του φεστιβάλ ("Start Show Player", '
      r'έκδοση 0.46.1 ή νεότερη): τότε ξεκινά το δικό του mpv 16 καναλιών (app\mpv16). Χωρίς το πακέτο: ξεκινήστε το '
      'πρόγραμμα με --mpv και το mpv.exe 16 καναλιών (app-player/tools/mpv16).',
  'check.mpv.fix': (m) => 'Ξεκινήστε το πρόγραμμα από το πακέτο του φεστιβάλ ("Start Show Player"): το mpv του είναι δίπλα '
      'στην εφαρμογή. Αλλιώς εγκαταστήστε το mpv 0.40.0 όπως λέει το tools/mpv/README.md (C:\\mpv-0.40.0) ή γράψτε το '
      'στο "mpv" του αρχείου προβολής.',
  'check.kit.title': (m) => 'Το Inclusia είναι στον αέρα',
  // 0.32.0 (P11x): the hall.
  'check.venue.title': (m) => 'Ο χώρος',
  // 0.33.0 (P11y): pre-shows and the programme's promises.
  'check.preshow.title': (m) => 'Πριν την ταινία: ${m.s('title')}',
  'check.preshow.missing': (m) => 'το πρότυπο «${m.s('template')}» δεν υπάρχει σε αυτόν τον φορητό: ό,τι προηγείται μένει όπως το έχει '
      'το αρχείο προβολής',
  'check.preshow.missing_fix': (m) => 'Ρυθμίσεις > Πριν από κάθε ταινία: φτιάξτε ή φέρτε το πρότυπο, ή διαλέξτε άλλο για την ταινία.',
  'check.preshow.over': (m) => '${m.s('template')}: τα σταθερά στοιχεία παίρνουν ${m.s('fixed')}, η διάρκεια είναι ${m.s('length')}: η ταινία '
      'αρχίζει ${m.s('over')} αργότερα',
  'check.preshow.no_room': (m) => '${m.s('template')}: τα σταθερά στοιχεία γεμίζουν τα ${m.s('length')}: δεν μένει χρόνος για το ελαστικό '
      'στοιχείο (μουσική ή διαφάνεια)',
  'check.preshow.over_fix': (m) => 'Μεγαλώστε τη διάρκεια (Επιθεωρητής > Αναπαραγωγή) ή μικρύνετε τα σταθερά στοιχεία (Ρυθμίσεις > '
      'Πριν την ταινία).',
  'check.preshow.ok': (m) => '${m.s('template')}, διάρκεια ${m.s('length')}${m.args['starts'] == null ? '' : ' από ${m.s('starts')}'}'
      '${m.args['elastic'] == null ? '' : '· το ελαστικό στοιχείο ${m.s('elastic')}'}',
  'check.preshow.no_music': (m) => '${m.s('template')}: ${m.i('n') == 1 ? 'το στοιχείο μουσικής δεν έχει' : '${m.i('n')} στοιχεία μουσικής δεν έχουν'} '
      'ακόμη αρχείο μουσικής${m.args['example'] == true ? ' (παράδειγμα)' : ''}: η εικόνα φαίνεται χωρίς ήχο',
  'check.preshow.no_music_fix': (m) => 'Ρυθμίσεις > Πριν από κάθε ταινία > Επεξεργασία: το αρχείο μουσικής του στοιχείου μουσικής (ένα αρχείο '
      'που η άδειά του επιτρέπει να παίζει σε κοινό).',
  'check.promise.title': (m) => 'Εκδοχές που υπόσχεται το πρόγραμμα: ${m.s('title')}',
  'check.promise.not_read': (m) {
    final p = [for (final x in (m.args['promised'] as List?) ?? const []) '$x'];
    return 'το πρόγραμμα υπόσχεται ${p.join(', ')}: διαβάστε τις εκδοχές της ταινίας («Ήχος και γλώσσες») για να ελεγχθούν';
  },
  'check.promise.missing': (m) {
    final p = [for (final x in (m.args['missing'] as List?) ?? const []) '$x'];
    return 'το πρόγραμμα υπόσχεται ${p.join(', ')}, η ταινία δεν το έχει';
  },
  'check.promise.fix': (m) => 'Ζητήστε την εκδοχή που λείπει (προδιαγραφές παράδοσης) ή ενημερώστε το γραφείο του φεστιβάλ να αλλάξει '
      'το πρόγραμμα.',
  'check.promise.ok': (m) {
    final p = [for (final x in (m.args['promised'] as List?) ?? const []) '$x'];
    final u = [for (final x in (m.args['unknown'] as List?) ?? const []) '$x'];
    return '${p.join(', ')}: όλα στην ταινία${u.isEmpty ? '' : ' (δεν αναγνωρίστηκαν: ${u.join(', ')})'}';
  },
  'check.venue.missing': (m) => 'η προβολή ορίζει τον χώρο «${m.s('id')}», που αυτός ο φορητός δεν έχει: οι ρυθμίσεις της αίθουσας '
      'είναι του ίδιου του αρχείου προβολής',
  'check.venue.missing_fix': (m) => 'Ρυθμίσεις > Αίθουσες: εισαγάγετε το αρχείο του χώρου (Εισαγωγή) ή διαλέξτε άλλο χώρο για αυτή την '
      'προβολή.',
  'check.venue.ok': (m) {
    final from = [for (final x in (m.args['from'] as List?) ?? const []) '$x'];
    final measured = (m.args['measured'] as Map?) ?? const {};
    return '${m.s('name')}${from.isEmpty ? ': το αρχείο προβολής τα ορίζει όλα μόνο του' : ': ${from.join(', ')} από τον χώρο'}'
        '${measured.isEmpty ? '' : '· μετρήθηκαν ${[for (final e in measured.entries) '${e.key} ${e.value}'].join(', ')}'}';
  },
  'check.venue.hub_profile.title': (m) => 'Το Inclusia παίζει το προφίλ του χώρου',
  'check.venue.hub_profile.offline': (m) => 'ο χώρος περιμένει το προφίλ «${m.s('want')}»: ελέγχεται με το Inclusia σε σύνδεση',
  'check.venue.hub_profile.ok': (m) => 'παίζει το «${m.s('live')}»',
  'check.venue.hub_profile.other': (m) => 'το Inclusia παίζει το «${m.s('live')}»· ο χώρος περιμένει το «${m.s('want')}»',
  'check.venue.hub_profile.fix': (m) => 'Πάνελ Inclusia > Προφίλ: εφαρμόστε το «${m.s('want')}» ανάμεσα στις ταινίες ή αλλάξτε το '
      'προφίλ του χώρου.',
  'check.venue.lights.title': (m) => 'Τα φώτα',
  'check.venue.lights.untested': (m) => 'μέσω ${m.s('via')}: δεν έχει δοκιμαστεί ακόμη σε αυτή την αίθουσα',
  // 0.34.0 (P12a): the lights route.
  'check.venue.lights.fix': (m) => 'Ρυθμίσεις > Αίθουσες > Φώτα: η διαδρομή, οι επιβεβαιώσεις του τεχνικού, η δοκιμή.',
  'check.venue.lights.prompt': (m) => 'με το χέρι: ένα μήνυμα λέει τι να γίνει σε κάθε σκηνή',
  'check.venue.lights.kit': (m) => 'η διαδρομή φώτων του κιτ (ADR-0018) δεν είναι ακόμη διαθέσιμη: τα φώτα με το χέρι',
  'check.venue.lights.missing': (m) => 'μέσω ${m.s('via')}: δεν έχει ρυθμιστεί (${[for (final x in (m.args['missing'] as List?) ?? const []) '$x'].join(', ')})',
  'check.venue.lights.unconfirmed': (m) => 'μέσω ${m.s('via')}: ο τεχνικός του χώρου δεν έχει επιβεβαιώσει ότι συνδέεται μόνο ο φωτισμός της '
      'αίθουσας (ποτέ φωτισμός εξόδων ή ασφαλείας)',
  'check.venue.lights.ok': (m) => 'μέσω ${m.s('via')}: δοκιμάστηκε στις ${m.s('tested')}· τα κανάλια της αίθουσας επιβεβαιώθηκαν στις '
      '${m.s('house')}${m.args['cable'] == null ? '' : '· δοκιμή καλωδίου στις ${m.s('cable')}'}',
  'check.venue.sound.title': (m) => 'Ο επεξεργαστής ήχου της αίθουσας',
  'check.venue.sound.untested': (m) => 'μέσω ${m.s('via')}: δεν έχει δοκιμαστεί ακόμη σε αυτή την αίθουσα',
  // 0.35.0 (P12b): the sound processor.
  'check.venue.sound.fix': (m) => 'Ρυθμίσεις > Αίθουσες > Ήχος: η διεύθυνση, η αναφορά και το ανώτατο, η επιβεβαίωση, η δοκιμή.',
  'check.venue.sound.missing': (m) => 'μέσω ${m.s('via')}: δεν έχει ρυθμιστεί (${[for (final x in (m.args['missing'] as List?) ?? const []) '$x'].join(', ')})',
  'check.venue.sound.unconfirmed': (m) => 'μέσω ${m.s('via')}: ο τεχνικός του χώρου δεν έχει επιβεβαιώσει την αναφορά και το ανώτατο',
  'check.venue.sound.ok': (m) => 'μέσω ${m.s('via')}: δοκιμάστηκε στις ${m.s('tested')}· αναφορά ${m.s('reference')}, ανώτατο ${m.s('ceiling')} '
      '(επιβεβαιώθηκε στις ${m.s('confirmed')})',
  'check.kit.none': (m) => 'κανένα Inclusia σε αυτό το αρχείο προβολής',
  // 0.56.5 (F18): "auto" and nothing found yet
  'check.kit.looking': (m) => 'το ψάχνει σε αυτό το δίκτυο (δεν βρέθηκε ακόμα)',
  'check.kit.offline': (m) =>
      'το Inclusia δεν απαντά στο ${m.s('url')}: ${m.args['error'] == null ? 'εκτός σύνδεσης' : m.s('error')}',
  'check.kit.offline_fix': (m) => 'Ελέγξτε ότι το Inclusia είναι αναμμένο και ότι το καλώδιο δικτύου του (ή το δίκτυο του '
      'φορητού) είναι συνδεδεμένο· πρέπει να ανοίγει και η εφαρμογή χειριστή (K).',
  'check.kit.not_on_air': (m) => 'το Inclusia είναι σε ${_kitState(m.s('state'))}: τίποτα δεν είναι στον αέρα',
  'check.kit.start_fix': (m) => 'Πατήστε START στην εφαρμογή χειριστή (K).',
  'check.kit.hall': (m) => 'Το Inclusia ${m.args['online'] == true ? 'δεν είναι στον αέρα' : 'δεν απαντά'}: ο ήχος παίζει μόνο στην '
      'έξοδο της αίθουσας, τα κινητά και το Auracast δεν παίρνουν τίποτα',
  'check.kit.hall_fix': (m) => 'Για τα κινητά και το Auracast: το Inclusia αναμμένο, το καλώδιο USB του στον φορητό, START στην '
      'εφαρμογή χειριστή (K).',
  'check.kit.partial': (m) {
    final names = _ls(m, 'names'), airs = _ls(m, 'airs');
    final list = [for (var k = 0; k < names.length; k++) '${names[k]} (${k < airs.length ? _air(airs[k]) : '?'})'];
    return 'στον αέρα, αλλά όχι κάθε μετάδοση: ${list.join(', ')}';
  },
  'check.kit.look_fix': (m) => 'Δείτε το πάνελ Inclusia και την εφαρμογή χειριστή (K).',
  'check.kit.ok': (m) {
    final names = _ls(m, 'names');
    return 'ΣΤΟΝ ΑΕΡΑ: ${names.isEmpty ? 'καμία μετάδοση στη λίστα' : names.join(', ')}';
  },

  // The films.
  'check.film.title': (m) => '${m.s('title')}: το αρχείο',
  'check.film.missing': (m) => 'δεν βρέθηκε: ${m.s('path')}',
  // 0.37.0 (P12d): DCPs.
  'check.film.dcp': (m) => 'DCP που δεν έχει μετατραπεί ακόμη${m.args['failed'] == true ? ' (η τελευταία μετατροπή απέτυχε)' : ''}${m.args['hours'] == null ? '' : ': περίπου ${m.s('hours').replaceAll('.', ',')} ώρες εδώ'}',
  'check.film.dcp_fix': (m) => 'Μετατρέψτε το πριν από την ημέρα της προβολής (μενού του στοιχείου: Μετατροπή DCP…)· μετά παίζει το αντίγραφο.',
  'check.film.dcp_encrypted': (m) => 'κρυπτογραφημένο DCP: μόνο ένας κινηματογραφικός server με το KDM του μπορεί να το παίξει',
  'check.film.dcp_encrypted_fix': (m) => 'Ζητήστε από τον διανομέα ένα μη κρυπτογραφημένο DCP της ταινίας, ή αρχείο ProRes ή H.264.',
  'check.film.dcp_refused': (m) => 'DCP που δεν μπορεί να μετατραπεί: ${m.s('message')}',
  'check.film.dcp_refused_fix': (m) => 'Κάντε ό,τι λέει το μήνυμα και προσθέστε ξανά το DCP.',
  'check.film.missing_fix': (m) =>
      'Αντιγράψτε την ταινία εκεί ή διορθώστε το "film" στο αρχείο προβολής (μπορεί να άλλαξε το γράμμα του δίσκου).',
  'check.film.size': (m) => '${_gb(m.i('bytes'))}, αλλά το αρχείο προβολής λέει ${_gb(m.i('expected'))} '
      '(${m.i('expected')} bytes): άλλο ή μισό αντίγραφο',
  'check.film.recopy_fix': (m) => 'Αντιγράψτε ξανά την ταινία από το master και ελέγξτε ξανά.',
  'check.film.no_sha': (m) => 'υπάρχει, ${_gb(m.i('bytes'))}${m.args['size_checked'] == true ? ', το μέγεθος όπως στο '
      'αρχείο προβολής' : ''}· κανένα checksum για σύγκριση',
  'check.film.no_hasher': (m) => 'υπάρχει, ${_gb(m.i('bytes'))}· το checksum δεν ελέγχεται εδώ',
  'check.film.waits': (m) => 'υπάρχει, ${_gb(m.i('bytes'))}, το μέγεθος όπως στο αρχείο προβολής· το checksum '
      'περιμένει να μην είναι φορτωμένη καμία ταινία',
  'check.film.unreadable': (m) => 'δεν διαβάζεται: ${m.s('error')}',
  'check.film.disk_fix': (m) => 'Ελέγξτε τον δίσκο.',
  'check.film.sum_differs': (m) =>
      'το checksum διαφέρει από το αρχείο προβολής: το αντίγραφο είναι χαλασμένο ή είναι άλλο αρχείο',
  'check.film.ok': (m) => 'υπάρχει, ${_gb(m.i('bytes'))}, το checksum όπως στο αρχείο προβολής',
  // P11c: an intermission's house music.
  'check.intermission.title': (m) => '${m.s('title')}: η μουσική',
  'check.intermission.music_missing': (m) => 'δεν βρέθηκε: ${m.s('path')} (το διάλειμμα θα ήταν σιωπηλό)',
  'check.intermission.music_fix': (m) => 'Αντιγράψτε εκεί τη μουσική ή διαλέξτε την ξανά στον Επιθεωρητή του διαλείμματος (E).',
  'check.intermission.music_ok': (m) => 'υπάρχει: ${m.s('name')}',
  // 0.44.0 (P12m): an intermission's own picture, the slides' look.
  'check.intermission_picture.title': (m) => '${m.s('title')}: η εικόνα',
  'check.intermission_picture.missing': (m) => 'δεν βρέθηκε: ${m.s('path')} (η διαφάνεια διαλείμματος στη θέση της)',
  'check.intermission_picture.fix': (m) => 'Αντιγράψτε εκεί την εικόνα ή διαλέξτε την ξανά στον Επιθεωρητή του διαλείμματος (E).',
  'check.intermission_picture.ok': (m) =>
      'υπάρχει: ${m.s('name')}${m.args['quiet'] == true ? '' : ' (με το «Επιστρέφουμε στις» και την αντίστροφη μέτρηση πάνω της)'}',
  'check.intermission_picture.holding': (m) => m.args['on'] == true
      ? 'η διαφάνεια αναμονής του προγράμματος'
      : 'η διαφάνεια αναμονής του προγράμματος είναι κλειστή (Ρυθμίσεις > Εικόνα και προβολέας): '
          '${m.args['picture'] == true ? 'η εικόνα αναμονής' : 'η διαφάνεια διαλείμματος'} στη θέση της',
  'check.slide_look.title': (m) => 'Η εμφάνιση των διαφανειών (λογότυπο, χρώματα, εικόνα φόντου)',
  'check.slide_look.missing': (m) => 'δεν βρέθηκε: ${m.s('paths')} (οι διαφάνειες χωρίς αυτό)',
  'check.slide_look.fix': (m) =>
      'Αντιγράψτε εκεί την εικόνα ή διαλέξτε την ξανά στις Ρυθμίσεις > Εικόνα και προβολέας > Η εμφάνιση των διαφανειών.',
  'check.slide_look.text_replaced': (m) =>
      'το χρώμα κειμένου ${m.s('was')} διαβάζεται δύσκολα στο φόντο: οι διαφάνειες χρησιμοποιούν το ${m.s('now')}',
  'check.slide_look.text_fix': (m) => 'Διαλέξτε χρώμα κειμένου που ξεχωρίζει από το φόντο (ανοιχτό σε σκούρο, σκούρο σε ανοιχτό).',
  'check.slide_look.ok': (m) {
    final what = [
      if (m.args['logo'] == true) 'το λογότυπο',
      if (m.args['picture'] == true) 'η εικόνα φόντου',
      if (m.args['colours'] == true) 'τα χρώματα',
    ];
    return what.isEmpty ? 'όπως του player' : 'του φεστιβάλ: ${what.join(', ')}';
  },
  'check.audio.title': (m) => '${m.s('title')}: ο ήχος (48 kHz, ${m.s('layout')})',
  'check.audio.fix': (m) => _prepareFilm,
  'check.audio.waits': (m) => 'περιμένει να μην είναι φορτωμένη καμία ταινία',
  'check.audio.no_mpv': (m) => 'δεν διαβάστηκε (το mpv δεν βρέθηκε)',
  'check.audio.missing': (m) => 'δεν διαβάστηκε (το αρχείο λείπει)',
  'check.audio.cannot_open': (m) => 'το mpv δεν μπορεί να το ανοίξει: ${m.s('error')}',
  'check.audio.none': (m) =>
      'δεν έχει καθόλου κομμάτι ήχου: παίζει ως εικόνα μόνο, και τίποτα δεν πηγαίνει στο Inclusia και στα κινητά',
  'check.audio.none_fix': (m) =>
      'Αν πρέπει να έχει ήχο, φτιάξτε το master με το tools\\media\\prepare_film.ps1 από αρχείο που τον έχει.',
  'check.audio.no_track': (m) =>
      'δεν έχει κομμάτι ήχου ${m.i('aid')} (${_n(m.i('count'), 'κομμάτι ήχου', 'κομμάτια ήχου')})',
  'check.audio.no_track_fix': (m) => 'Διορθώστε το "aid" στο αρχείο προβολής, ή: $_prepareFilm',
  'check.audio.wrong': (m) {
    String v(String k) => m.args[k] == null ? '?' : m.s(k);
    return [
      if (m.args['rate_bad'] == true) '${v('rate')} Hz, όχι 48000',
      if (m.args['channels_bad'] == true) '${v('channels')} κανάλια, όχι ${m.i('need_channels')}',
      if (m.args['layout_bad'] == true)
        'το mpv διαβάζει τη διάταξή του ως ${m.args['layout'] == null ? 'καμία' : m.s('layout')}, όχι ${m.s('need_layout')} '
            '(ένα κομμάτι PCM σε MKV δεν έχει διάταξη): το mpv θα μετέτρεπε τον ήχο',
    ].join('· ');
  },
  'check.audio.ok': (m) {
    String v(String k) => m.args[k] == null ? '?' : m.s(k);
    return '${v('rate')} Hz, ${v('layout')}, ${v('channels')} κανάλια${m.args['codec'] == null ? '' : ' (${m.s('codec')})'}';
  },
  // 0.42.2 (P12k): the live mapping's tracks at their own rates.
  'check.audio.live_rate': (m) {
    final ts = [for (final t in (m.args['tracks'] as List? ?? const [])) if (t is Map) t];
    String track(Map t) => t['file'] != null
        ? 'το αρχείο ήχου ${t['file']} (${t['channels'] ?? '?'} κανάλια) στα ${t['rate'] ?? '?'} Hz'
        : 'το κομμάτι ${t['aid']} (${t['codec'] ?? '?'}, ${t['channels'] ?? '?'} κανάλια) στα ${t['rate'] ?? '?'} Hz';
    return 'η ζωντανή αντιστοίχιση παίζει ${ts.map(track).join(', ')}, όχι 48000 Hz: το mpv ${ts.length == 1 ? 'το μετατρέπει' : 'τα μετατρέπει'} '
        'σε 48000 Hz όσο παίζει η ταινία${_liveUnread(m)}';
  },
  'check.audio.live_rate_fix': (m) => 'Πριν από την προβολή: φτιάξτε remux με το tools\\media\\prepare_film.ps1 -Auto -To48k (μόνο '
      'τα κομμάτια που δεν είναι 48 kHz κωδικοποιούνται ξανά, σε FLAC 24-bit 48 kHz· τα υπόλοιπα αντιγράφονται) ή ζητήστε '
      'κομμάτι FLAC 48 kHz αυτής της εκδοχής (media), ώστε το mpv να περνά τον ήχο ανέγγιχτο.',
  'check.audio.live_ok': (m) =>
      'η ζωντανή αντιστοίχιση: ${_n((m.args['ok'] as List? ?? const []).length, 'κομμάτι', 'κομμάτια')} '
      '(${(m.args['ok'] as List? ?? const []).join(', ')}) στα 48000 Hz${_liveUnread(m)}',
  'check.subs.title': (m) => '${m.s('title')}: υπότιτλοι σε UTF-8',
  'check.subs.ok': (m) => '${_n(m.i('count'), 'αρχείο', 'αρχεία')}: ${_ls(m, 'names').join(', ')}',
  'check.subs.problems': (m) => [
        for (final n in _ls(m, 'missing')) '$n: δεν βρέθηκε',
        for (final n in _ls(m, 'not_utf8'))
          '$n: δεν είναι UTF-8 (μάλλον Windows-1253 ή ISO-8859-7: τα ελληνικά θα φαίνονταν λάθος)',
      ].join('· '),
  'check.subs.fix': (m) => 'Αποθηκεύστε το αρχείο σε UTF-8 (Σημειωματάριο: Αρχείο > Αποθήκευση ως > Κωδικοποίηση: '
      'UTF-8) ή μετατρέψτε το όταν φτάνει η ταινία.',
  // P10: the film's own subtitle tracks
  'check.filmsubs.title': (m) => '${m.s('title')}: τα κομμάτια υποτίτλων της ταινίας',
  'check.filmsubs.waits': (m) => 'περιμένει μέχρι να μην είναι φορτωμένη ταινία',
  'check.filmsubs.no_mpv': (m) => 'δεν διαβάστηκαν (δεν βρέθηκε το mpv)',
  'check.filmsubs.cannot_open': (m) => 'δεν διαβάστηκαν: το mpv δεν ανοίγει την ταινία (${m.s('error')})',
  'check.filmsubs.list': (m) {
    final t = (m.args['tracks'] as List?) ?? const [];
    final picks = _ls(m, 'picks');
    final tail = m.args['auto'] != true
        ? 'δεν χρησιμοποιούνται: το στοιχείο δείχνει τα δικά του αρχεία'
        : picks.isEmpty
            ? 'δεν επιλέχθηκε κανένα, και κανένα δεν είναι σημειωμένο αναγκαστικό ή προεπιλογή: το mpv δεν δείχνει κανένα μόνο του'
            : 'δεν επιλέχθηκε κανένα: το mpv μπορεί να δείξει μόνο του το ${picks.map((p) => '#${(int.tryParse(p) ?? 0) + 1}').join(' ή ')} '
                '(κομμάτι προεπιλογής, ή αναγκαστικό στη γλώσσα του ήχου)';
    return '${_n(t.length, 'κομμάτι', 'κομμάτια')}: ${_tracks(t)}· $tail';
  },
  'check.filmsubs.result': (m) {
    final out = <String>[];
    for (final r in (m.args['rows'] as List?) ?? const []) {
      if (r is! Map) continue;
      final role = r['role'] == 'sub_top' ? 'πάνω' : 'κάτω';
      final want = r['wanted'], t = r['track'];
      switch (r['found']) {
        case 'missing':
          out.add('$role: το ${elTrackLabel(want)} δεν υπάρχει στην ταινία (έχει: ${_tracks(m.args['tracks'])})');
        case 'ambiguous':
          out.add('$role: πολλά κομμάτια σαν το ${elTrackLabel(want)}, κανένα στη θέση του (έχει: ${_tracks(m.args['tracks'])})');
        case 'moved':
          final tm = t is Map ? t : const {};
          final wi = want is Map && want['index'] is int ? want['index'] as int : -1;
          final ti = tm['index'] is int ? tm['index'] as int : -1;
          out.add('$role: το ${tm['lang'] ?? 'χωρίς γλώσσα'}${tm['title'] is String ? ' «${tm['title']}»' : ''} είναι τώρα το '
              '#${ti + 1} (ήταν το #${wi + 1}): η ταινία ξαναφτιάχτηκε (re-mux)');
        default:
          final picture = t is Map && subKindOf(t['codec'] as String?) == SubKind.picture;
          final look = picture
              ? 'εικόνα: φαίνεται όπως φτιάχτηκε'
              : (r['role'] == 'sub_top' ? 'στην εμφάνιση του mpv' : 'στην κάτω εμφάνιση της προβολής');
          out.add('$role: ${elTrackLabel(t)}, $look');
      }
      if (r['codec_changed'] == true) {
        final tc = t is Map ? t['codec'] as String? : null, wc = want is Map ? want['codec'] as String? : null;
        out.add('$role: τώρα ${subCodecName(tc)} (ήταν ${subCodecName(wc)})');
      }
    }
    return out.join('· ');
  },
  'check.filmsubs.missing_fix': (m) => 'Ανοίξτε το στοιχείο (E) και διαλέξτε ξανά το κομμάτι υποτίτλων· αν η ταινία '
      'αντικαταστάθηκε, ελέγξτε ότι είναι η σωστή εκδοχή.',
  'check.filmsubs.moved_fix': (m) => 'Ανοίξτε το στοιχείο (E), ελέγξτε το κομμάτι υποτίτλων και αποθηκεύστε: το αρχείο '
      'προβολής θα γράψει τη νέα του θέση.',
  // 0.23.0 (P11l): an item that chooses nothing, and the film's sound versions and subtitles confirmed
  'check.filmsubs.auto_fix': (m) => 'Επιλέξτε την ταινία, ανοίξτε το «Ήχος και γλώσσες» (καρτέλα Ταινία του '
      'Επιθεωρητή) και διαλέξτε τους υπότιτλους ή κανέναν.',
  // 0.39.0 (P12f)
  'check.picture.title': (m) => '${m.s('title')}: η εικόνα',
  'check.picture.dv5': (m) => '${m.s('kind')} χωρίς βάση HDR10 ή SDR: το mpv τη δείχνει με λάθος χρώματα (πράσινα και μωβ)',
  'check.picture.dv5_fix': (m) => 'Μετατρέψτε την με το tools\\media\\prepare_film.ps1 (HDR10 ή SDR) ή ζητήστε από τον '
      'διανομέα αντίγραφο HDR10 ή SDR.',
  'check.picture.ok': (m) => [
        if (m.s('kind') != 'SDR')
          m.args['projector_hdr'] == true
              ? '${m.s('kind')}, στέλνεται ως HDR στον προβολέα'
              : '${m.s('kind')}, με χαρτογράφηση τόνων σε SDR για τον προβολέα',
        if (m.args['interlaced'] == true) 'πεπλεγμένη σάρωση: το mpv την αποπλέκει',
      ].join('· '),
  // 0.56.0: spoken subtitles made by the laptop
  'check.spoken.title': (m) => 'Εκφωνημένοι υπότιτλοι: ${m.s('title')}',
  'check.spoken.ready': (m) =>
      'έτοιμο: ${m.s('name')} στο USB ${m.s('usb')} (μόνο κινητά), ${m.s('lines')} γραμμές, ${m.s('chars')} χαρακτήρες, φωνές ${m.s('voices')}'
      // 0.56.1: when the voice reads
      '${(m.args['delay_source'] ?? '') == '' ? '' : '· ${readingDelayWordsElOf(double.tryParse(m.s('delay')) ?? 0, m.s('delay_source'), m.s('delay_why'))}'}',
  'check.spoken.working': (m) => 'ετοιμάζεται (${m.s('pct')} %)· ποτέ όσο παίζει ταινία',
  'check.spoken.not_ready': (m) => 'δεν είναι έτοιμο: ${spokenWhyEl(m.s('why'))}· η ταινία παίζει χωρίς αυτό',
  'check.spoken.fix': (m) => 'Δείτε Ρυθμίσεις, Εκφωνημένοι υπότιτλοι.',
  // 0.56.5 (F19): a missing film points at the film's own row
  'check.spoken.film_missing': (m) => 'δεν έγινε: η ταινία δεν βρέθηκε (δείτε «${m.s('title')}: το αρχείο»)',
  'check.spoken.film_missing_fix': (m) =>
      'Βρείτε πρώτα την ταινία («${m.s('title')}: το αρχείο»)· η εκφωνημένη εκδοχή της γίνεται μόλις είναι εκεί.',
  'check.filmtracks.title': (m) => '${m.s('title')}: εκδοχές ήχου και υπότιτλοι επιβεβαιωμένα',
  'check.filmtracks.fix': (m) => 'Επιλέξτε την ταινία και ανοίξτε το «Ήχος και γλώσσες» (καρτέλα Ταινία του '
      'Επιθεωρητή): ελέγξτε τις εκδοχές, τα ονόματα των εκπομπών και τους υπότιτλους, μετά Επιβεβαίωση.',
  'check.filmtracks.none': (m) => 'δεν διαβάστηκαν ακόμη'
      '${m.args['read'] == true ? ': ${_n(m.i('audio'), 'κομμάτι ήχου', 'κομμάτια ήχου')}, ${_n(m.i('subs'), 'κομμάτι υποτίτλων', 'κομμάτια υποτίτλων')}' : ''}'
      '${m.args['tracks_json'] == true ? ', ένα tracks.json' : ''}',
  'check.filmtracks.changed': (m) => 'η ταινία άλλαξε από τότε που διαβάστηκαν (άλλο μέγεθος): διαβάστε τα ξανά',
  'check.filmtracks.unconfirmed': (m) {
    final c = _ls(m, 'conflicts');
    return 'προτάθηκαν, δεν επιβεβαιώθηκαν: ${_filmTracks(m)}${c.isEmpty ? '' : '· αντιφάσεις: ${c.join('· ')}'}· παίζει: ${_filmWay(m)}';
  },
  'check.filmtracks.ok': (m) => 'επιβεβαιωμένα: ${_filmTracks(m)}· παίζει: ${_filmWay(m)}',
  // 0.29.0 (P11u): the live mapping of the film's sure versions, applied by the player
  'check.filmtracks.auto': (m) => 'οι σίγουρες εκδοχές της εφαρμόστηκαν από το πρόγραμμα (χωρίς επιβεβαίωση με το χέρι): '
      '${_filmTracks(m)}· παίζει: ${_filmWay(m)}',
  'check.filmtracks.live_not': (m) {
    final w = Msg.fromJson(m.args['why']);
    final why = w == null ? '' : (elCore[w.code]?.call(w) ?? w.en);
    return 'επιβεβαιωμένα: ${_filmTracks(m)}· αλλά $why';
  },
  'check.subnorms.title': (m) => '${m.s('title')}: υπότιτλοι μέσα στους κανόνες',
  'check.subnorms.ok': (m) => '${_n(m.i('cues'), 'υπότιτλος', 'υπότιτλοι')} σε ${_n(m.i('files'), 'αρχείο', 'αρχεία')}: '
      'το πολύ 42 χαρακτήρες ανά γραμμή και 2 γραμμές',
  'check.subnorms.warn': (m) {
    final files = _ls(m, 'files'), hits = _ls(m, 'hits'), totals = _ls(m, 'totals');
    final firsts = (m.args['firsts'] as List?) ?? const [];
    return [
      for (var k = 0; k < files.length; k++)
        '${files[k]}: ${k < hits.length ? hits[k] : '?'} από ${k < totals.length ? totals[k] : '?'} υπότιτλους δεν τηρούν '
            'τους κανόνες (42 χαρακτήρες ανά γραμμή, 2 γραμμές): '
            '${k < firsts.length && firsts[k] is List ? [for (final e in firsts[k] as List) _norm('$e')].join(', ') : ''}',
    ].join('· ');
  },
  'check.subnorms.fix': (m) =>
      'Ζητήστε διορθωμένο αρχείο από τον υποτιτλιστή· η ταινία παίζει κανονικά (το mpv σπάει τη μεγάλη γραμμή).',

  // macOS and Linux (stubs until their probes exist).
  'check.mac_awake.title': (m) => 'Χωρίς αναστολή λειτουργίας',
  'check.mac_awake.detail': (m) => '$_later: τρέξτε caffeinate -dims κατά την προβολή· το pmset -g assertions το δείχνει',
  'check.mac_spaces.title': (m) => 'Οθόνες και Spaces',
  'check.mac_spaces.detail': (m) =>
      '$_later: "Displays have separate Spaces" ανοιχτό, το Dock κρυμμένο· το mpv με --native-fs=no',
  'check.mac_focus.title': (m) => 'Ειδοποιήσεις',
  'check.mac_focus.detail': (m) => '$_later: ένα προγραμματισμένο Focus για την προβολή',
  'check.linux_awake.title': (m) => 'Χωρίς αναστολή λειτουργίας',
  'check.linux_awake.detail': (m) => '$_later: xset s off -dpms· systemd-inhibit --what=idle:sleep:handle-lid-switch',
  'check.linux_session.title': (m) => 'Διακομιστής οθόνης',
  'check.linux_session.detail': (m) => '$_later: προτιμήστε X11 ή έναν compositor για kiosk (το Wayland κρατά την οθόνη '
      'ανοιχτή μόνο όσο φαίνεται το παράθυρο)',
  'check.names.title_all': (m) => 'Τα ονόματα των μεταδόσεων ακολουθούν κάθε ταινία',
  'check.names.hands_off': (m) => 'αυτή η προβολή δεν γράφει το προφίλ του Inclusia (${elHandsOffWords(m.s('by'), check: true)}): ονόματα, σχέδιο και γλώσσα μένουν όπως τα έχει το Inclusia',
  'check.names.off': (m) => 'κλειστό (ρύθμιση της προβολής): τα ονόματα μένουν όπως τα έχει το Inclusia· Προφίλ > Ονόματα από '
      'την ταινία με το χέρι',
  'check.names.show_mode': (m) => 'το Inclusia είναι σε λειτουργία προβολής: τα ονόματα περιμένουν να βγει από αυτήν (ανάμεσα '
      'στις ταινίες)',
  'check.names.no_library': (m) => 'το Inclusia δεν έχει βιβλιοθήκη προφίλ (κάρτα microSD)',
  'check.names.title': (m) => '${m.s('title')}: ονόματα μεταδόσεων',
  'check.names.fix': (m) => 'Επιβεβαιώστε τις εκδοχές ήχου της ταινίας (Ήχος και γλώσσες) ή δώστε τα ονόματα με το χέρι '
      'στα Προφίλ πριν από την ταινία.',
  'check.names.stay': (m) => 'δεν εφαρμόζονται, τα ονόματα μένουν: ${elSub(m, 'why')}',
  'check.names.applied': (m) => 'εφαρμόστηκαν στις ${_hms(m)}: ${elNameChanges(m)}${elNotUsed(m)}',
  'check.names.same': (m) => 'το Inclusia τα είχε στις ${_hms(m)}: ${m.s('names')}${elNotUsed(m)}',
  'check.names.not_applied': (m) => 'δεν εφαρμόστηκαν στις ${_hms(m)}: ${elSub(m, 'why')}',
  'check.stereo.title': (m) => '${m.s('title')}: στερεοφωνικές εκδοχές',
  'check.stereo.mono': (m) => m.i('room') <= 0
      ? '${m.s('names')}: στο πλάνο στερεοφωνικά, αλλά το Inclusia στέλνει τώρα κάθε εκδοχή μονοφωνικά· θα πάνε μονοφωνικά (οι δύο πλευρές μαζί)'
      : '${m.s('names')}: στο πλάνο στερεοφωνικά, αλλά το Inclusia στέλνει τώρα έως ${m.i('room')} στερεοφωνικά· αυτές θα πάνε μονοφωνικά (οι δύο πλευρές μαζί)',
  'check.stereo.fix': (m) =>
      'Μετά από επανεκκίνηση, το Inclusia μετρά την κάρτα κωδικοποίησης λίγα δευτερόλεπτα αργότερα: δείτε τον έλεγχο ξανά. Αν μείνει έτσι, η ταινία παίζει κανονικά.',
  'check.names.hub': (m) => 'τα ονόματα ${m.s('names')}${elNotUsed(m)}: ${elSub(m, 'why')}',
  // 0.52.1 (P19): a real version on a broadcast the hall switched off
  'check.names_off.title': (m) => '${m.s('title')}: μια μετάδοση κλειστή',
  'check.names_off.detail': (m) => [
        for (final x in (m.args['items'] as List?) ?? const [])
          if (x is Map)
            '${x['broadcast']} είναι κλειστή στο προφίλ του Inclusia: ${x['slot'] == 'INT' ? 'η πρωτότυπη εκδοχή' : 'η εκδοχή ${x['slot']}'} της ταινίας'
                '${[for (final k in const ['lang', 'info']) if ('${x[k] ?? ''}'.isNotEmpty) '${x[k]}'].isEmpty ? '' : ' (${[for (final k in const ['lang', 'info']) if ('${x[k] ?? ''}'.isNotEmpty) '${x[k]}'].join(', ')})'}'
                ' δεν θα πάει στα ακουστικά Auracast',
      ].join('· '),
  'check.names_off.fix': (m) => 'Ανοίξτε τη στο προφίλ του Inclusia (Προφίλ) αν τη θέλετε· η εφαρμογή δεν ανοίγει ποτέ μια μετάδοση '
      'που έκλεισε η αίθουσα.',
  // 0.53.1 (P21): the hall's speakers (Inclusia's line out) and this film's hall row
  'check.hall_line.title': (m) => 'Τα ηχεία της αίθουσας (έξοδος γραμμής του Inclusia)',
  'check.hall_line.hands_off': (m) => '${_lineEl(m)} Αυτή η προβολή δεν γράφει το προφίλ του Inclusia: η έξοδος γραμμής μένει όπως την έχει.',
  'check.hall_line.not_follow': (m) => '${_lineEl(m)} Η προβολή αφήνει την έξοδο γραμμής όπως την έχει το Inclusia (Ρυθμίσεις, Inclusia).',
  'check.hall_line.no_film': (m) => '${_lineEl(m)} Καμία ταινία στην προβολή.',
  'check.hall_line.no_version': (m) =>
      '${_lineEl(m)} Η ταινία ${m.s('title')} δεν ορίζει ακόμη εκδοχή αίθουσας (Ήχος και γλώσσες): η έξοδος γραμμής μένει.',
  'check.hall_line.not_reported': (m) => '${_lineEl(m)} Γραμμή αίθουσας της ταινίας ${m.s('title')}: ${elLineOutText(m.args['want'])}. Το Inclusia '
      'δεν αναφέρει την έξοδο γραμμής του προφίλ του (παλαιότερο firmware): δεν επιβεβαιώνεται.',
  'check.hall_line.ok': (m) => '${_lineEl(m)} Η γραμμή αίθουσας της ταινίας ${m.s('title')}${elHallPair(m)}.',
  'check.hall_line.differs': (m) => '${_lineEl(m)} Η γραμμή αίθουσας της ταινίας ${m.s('title')} είναι ${elLineOutText(m.args['want'])}: ${switch (m.s('why')) {
        'film' => 'παίζει ταινία· η γραμμή αίθουσας πάει ανάμεσα στις ταινίες',
        'show_mode' => 'το Inclusia είναι σε λειτουργία προβολής: παίρνει τη γραμμή αίθουσας ανάμεσα στις ταινίες, όταν δεν παίζει τίποτα',
        'refused' => 'δεν στάλθηκε στις ${_hms(m)}: ${elSub(m, 'reason')}',
        'hand' => 'στάλθηκε στις ${_hms(m)} και άλλαξε με το χέρι από τότε (Προφίλ ή οθόνη αφής)',
        _ => 'δεν στάλθηκε ακόμη: πάει όταν φορτωθεί η ταινία και δεν παίζει τίποτα',
      }}.',
  'check.hall_line.fix': (m) => 'Ανάμεσα στις ταινίες δεν χρειάζεται τίποτα: η εφαρμογή στέλνει τη γραμμή αίθουσας όταν δεν παίζει τίποτα. Μια '
      'αλλαγή με το χέρι μένει ως την επόμενη ταινία· για να την αναιρέσετε τώρα, φορτώστε ξανά την ταινία όταν δεν παίζει τίποτα.',
  'check.names.hub_fix':(m) => 'Βάλτε κάρτα microSD στο Inclusia ή δώστε τα ονόματα με το χέρι.',
  'check.names.ready': (m) => 'εφαρμόζονται όταν φορτωθεί η ταινία και δεν παίζει τίποτα: ${m.s('names').replaceAll(' phones only', ' μόνο κινητά')}${elNotUsed(m)}',

  // ---- P11q: the USB layout and the phone-only streams (ADR-0019) ----------------------------------------
  'check.usb_layout.title': (m) => 'Οι δρομολογήσεις του Inclusia ταιριάζουν στη διάταξη USB των ταινιών',
  'check.usb_layout.ok': (m) => '${_layoutEl(m.s('hub'))}: ${_n(m.args['films'] is List ? (m.args['films'] as List).length : 0, 'ταινία', 'ταινίες')}',
  'check.usb_layout.differs': (m) {
    final wrong = [
      for (final f in (m.args['wrong'] as List?) ?? const [])
        if (f is Map) '${f['title']} (${_layoutEl('${f['layout']}')})',
    ];
    final hub = m.s('hub') == 'custom' ? 'με δικό του τρόπο' : _layoutEl(m.s('hub'));
    return 'το Inclusia δρομολογεί $hub· ${wrong.join(', ')}: κάποιες μεταδόσεις θα είχαν άλλη εκδοχή';
  },
  // 0.54.0 (P24): the 16-channel card's layouts, the hall's own pair; show mode keeps the routes
  'check.usb_layout.differs16': (m) => _usbLayoutWrongEl(m, false),
  'check.usb_layout.show_mode': (m) => _usbLayoutWrongEl(m, true),
  'check.usb_layout.fix16': (m) => 'Τίποτα να κάνετε εκτός λειτουργίας προβολής: το πρόγραμμα φέρνει τη διάταξη με τα ονόματα της '
      'επόμενης ταινίας ανάμεσα στις ταινίες (ή Προφίλ > ${_hallButtonEl(m.s('want'))}). Μετά επιβεβαιώστε ξανά στο «Ήχος και '
      'γλώσσες» τις ταινίες που φτιάχτηκαν για άλλη διάταξη.',
  'check.usb_layout.show_mode_fix': (m) => 'Ανάμεσα στις ταινίες: βγείτε από τη λειτουργία προβολής (πάνελ Inclusia), αφήστε το πρόγραμμα '
      'να φέρει τη διάταξη (ή Προφίλ > ${_hallButtonEl(m.s('want'))}) και μπείτε ξανά στη λειτουργία προβολής. Ή διαλέξτε τη '
      'διάταξη που έχει το Inclusia: Ρυθμίσεις > Inclusia > Η έξοδος γραμμής της αίθουσας.',
  'check.usb_layout.fix': (m) => 'Κάντε ίδιες τις διατάξεις: Προφίλ > Διάταξη mono 8 (οκτώ μονοφωνικές εκδοχές) ή η προεπιλογή 8 καναλιών '
      '(στερεοφωνικά ζεύγη) στο Inclusia, και η διάταξη USB της προβολής στο «Ήχος και γλώσσες»· μετά επιβεβαιώστε ξανά τις εκδοχές '
      'κάθε ταινίας.',
  'check.phone_streams.title': (m) => 'Οι εκδοχές μόνο για κινητά φτάνουν στα κινητά',
  'check.phone_streams.layout_fix': (m) => '«Ήχος και γλώσσες» > Διάταξη USB: οκτώ μονοφωνικές εκδοχές (4 Auracast + 4 μόνο για κινητά), '
      'μετά επιβεβαιώστε ξανά τις εκδοχές των ταινιών.',
  'check.phone_streams.not_mono8': (m) => '${_ls(m, 'films').join(', ')}: εκδοχές μόνο για κινητά, αλλά η προβολή παίζει τέσσερα '
      'στερεοφωνικά ζεύγη: δεν στέλνονται',
  'check.phone_streams.no_hub': (m) {
    final f = _ls(m, 'films');
    return 'δεν ελέγχθηκε: το Inclusia δεν βρέθηκε${f.isEmpty ? '' : ' (${f.join(', ')})'}';
  },
  'check.phone_streams.profile_fix': (m) => 'Προφίλ > Διάταξη mono 8 στο Inclusia (οι μεταδόσεις στα USB 1..4, οι ροές μόνο για κινητά '
      'στα USB 5..8), με τις ροές για κινητά ανοιχτές (multicast)· αποθηκεύστε και εφαρμόστε το ανάμεσα στις ταινίες.',
  'check.phone_streams.four': (m) => 'το προφίλ του Inclusia είναι για την κάρτα 4 καναλιών: δεν μένει κανάλι USB για ροές μόνο για κινητά',
  'check.phone_streams.no_multicast': (m) => 'οι ροές για κινητά είναι κλειστές στο προφίλ του Inclusia (multicast): κανένα κινητό '
      'δεν ακούει καμία εκδοχή',
  'check.phone_streams.old_firmware': (m) => 'το Firmware αυτού του Inclusia δεν στέλνει ακόμη ροές μόνο για κινητά',
  'check.phone_streams.none_yet': (m) => 'καμία ανοιχτή ακόμη: η πρώτη ταινία με εκδοχές μόνο για κινητά τις ανοίγει',
  'check.phone_streams.firmware_fix': (m) => 'Ζητήστε το Firmware του Inclusia με ροές μόνο για κινητά (ADR-0019, ο πάγκος '
      'δοκιμών) πριν από την προβολή.',
  'check.phone_streams.waiting': (m) {
    final names = [for (final s in (m.args['streams'] as List?) ?? const []) if (s is Map && s['air'] == 'waiting') '${s['name']}'];
    return '${names.join(', ')}: δεν στέλνονται τώρα στα κινητά (Ethernet, multicast ή Firmware που δεν τις στέλνει ακόμη)';
  },
  'check.phone_streams.over_hub': (m) {
    final over = [for (final x in (m.args['over'] as List?) ?? const []) if (x is Map) '${x['title']} (${x['streams']} ροές κινητών)'];
    return '${over.join(', ')}: το Inclusia κωδικοποιεί μόνο του έως ${m.args['most']} και ο κωδικοποιητής του φορητού είναι κλειστός: '
        'οι εκδοχές μετά την όγδοη ροή δεν στέλνονται';
  },
  'check.phone_streams.over_hub_fix': (m) =>
      'Ρυθμίσεις > Inclusia: ενεργοποιήστε το «Ο φορητός κωδικοποιεί τις ροές κινητών που δεν μπορεί το Inclusia».',
  'check.phone_streams.waiting_fix': (m) => 'Δείτε τις ροές μόνο για κινητά στο πάνελ Inclusia και την εφαρμογή χειριστή (K).',
  'check.phone_streams.ok': (m) {
    final s = [for (final x in (m.args['streams'] as List?) ?? const []) if (x is Map) x];
    final room = m.args['room'] is int ? m.args['room'] as int : 4;
    final first = m.args['first'] is int ? m.args['first'] as int : 5;
    if (s.isEmpty) return 'χώρος για $room στα USB $first..${first + room - 1}· καμία ανοιχτή τώρα';
    return [
      for (final x in s)
        '${x['name']} (${x['air'] == 'on_air' ? 'στον αέρα' : x['air']}, ${x['copies']} ${x['copies'] == 1 ? 'κινητό' : 'κινητά'})',
    ].join(', ');
  },
};

/// 0.54.0 (P24): the usb_layout row's warning on the 16-channel card ([show]: Inclusia in show mode).
String _usbLayoutWrongEl(Msg m, bool show) {
  final wrong = [
    for (final f in (m.args['wrong'] as List?) ?? const [])
      if (f is Map) '${f['title']} (${_layoutEl('${f['layout']}')})',
  ];
  final hub = m.s('hub') == 'custom' ? (show ? 'δικές του δρομολογήσεις' : 'με δικό του τρόπο') : _layoutEl(m.s('hub'));
  return show
      ? 'το Inclusia είναι σε λειτουργία προβολής με $hub· ${wrong.join(', ')}: κάποιες μεταδόσεις θα είχαν άλλη εκδοχή, και η '
          'λειτουργία προβολής κρατά τις δρομολογήσεις'
      : 'το Inclusia δρομολογεί $hub· ${wrong.join(', ')}: κάποιες μεταδόσεις θα είχαν άλλη εκδοχή';
}

/// 0.54.0 (P24): the Profiles button of a 16-channel layout in Greek (kit_strings_el.dart).
String _hallButtonEl(String layout) => switch (layout) {
      'hall16' => 'Ζεύγος αίθουσας, κοινό',
      'hall16c' => 'Ζεύγος αίθουσας με αντίγραφο',
      _ => 'Διάταξη mono 16',
    };

/// 0.54.0 (P24): the hall's own pair in plain words (`pair`, `mono_original`) in brackets ('' without); 0.55.0: another
/// version there by its name (`hall_name`).
String elHallPair(Msg m) {
  if (m.args['pair'] != true) return '';
  final other = m.args['hall_name'];
  if (other is String && other.isNotEmpty) {
    return m.args['mono_original'] == true
        ? ' (Αίθουσα: USB 1+2, η $other (μονοφωνική) και στις δύο πλευρές)'
        : ' (Αίθουσα: USB 1+2, η $other στερεοφωνικά)';
  }
  return m.args['mono_original'] == true
      ? ' (Αίθουσα: USB 1+2, το Πρωτότυπο (μονοφωνικό) και στις δύο πλευρές)'
      : ' (Αίθουσα: USB 1+2, το Πρωτότυπο στερεοφωνικά)';
}

/// P11q: a USB layout in Greek.
String _layoutEl(String l) => switch (l) {
      'mono8' => 'οκτώ μονοφωνικές εκδοχές (4 Auracast + 4 μόνο για κινητά)',
      'mono16' => 'δεκαέξι μονοφωνικές εκδοχές (4 Auracast + 12 μόνο για κινητά)',
      'hall16' => 'το ζεύγος της αίθουσας στα USB 1+2 (το Πρωτότυπο στερεοφωνικά, και το Auracast 1) και 15 μονοφωνικές εκδοχές '
          '(4 Auracast + 11 μόνο για κινητά)',
      'hall16c' => 'το ζεύγος της αίθουσας στα USB 1+2 (το Πρωτότυπο στερεοφωνικά) και 14 μονοφωνικές εκδοχές από το USB 3 '
          '(4 Auracast + 10 μόνο για κινητά)',
      'mono4' => 'τέσσερις μονοφωνικές εκδοχές',
      'custom' => 'με δικό του τρόπο',
      _ => 'τέσσερα στερεοφωνικά ζεύγη',
    };

/// 0.53.1 (P21): what the hall's speakers play now ([m]'s `line`: status.line_out's fields) in Greek.
String _lineEl(Msg m) => elHubLineOut(m.args['line'], m.s('plays'));

/// P11o: the time of [m]'s `at` (UTC ISO) in Athens.
String _hms(Msg m) {
  final at = DateTime.tryParse(m.s('at'));
  return at == null ? m.s('at') : AthensTime(at).hms;
}
