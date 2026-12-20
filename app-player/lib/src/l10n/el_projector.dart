// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The projector's messages (PJLink, player_core's projector/) in Greek, by code.
library;

import 'package:player_core/player_core.dart';

import 'el_messages.dart';

String _at(Msg m) => '${m.s('host')}${m.args['port'] == null || m.i('port') == 4352 ? '' : ':${m.s('port')}'}';

/// The step a timeout happened at: `connect`, `greeting`, `answer to %1POWR ?`.
String _step(String s) => switch (s) {
      'connect' => 'σύνδεση',
      'greeting' => 'χαιρετισμός του προβολέα',
      _ when s.startsWith('answer to ') => 'απάντηση στο ${s.substring(10)}',
      _ => s,
    };

/// A projector part (`ProjectorPart.name`) in Greek.
String elPart(String p) => switch (p) {
      'fan' => 'ανεμιστήρας',
      'lamp' => 'λάμπα',
      'temperature' => 'θερμοκρασία',
      'cover' => 'κάλυμμα',
      'filter' => 'φίλτρο',
      'other' => 'άλλο',
      _ => p,
    };

const _armed = 'Μια προγραμματισμένη έναρξη είναι σε ετοιμότητα και';

final Map<String, ElText> elProjector = {
  'projector.err1': (m) => 'Ο προβολέας δεν γνωρίζει το ${m.s('command')} (ERR1)',
  'projector.err2': (m) => 'Ο προβολέας απέρριψε την τιμή του ${m.s('command')} (ERR2)',
  'projector.err3': (m) =>
      'Ο προβολέας δεν μπορεί να κάνει το ${m.s('command')} τώρα (ERR3: απασχολημένος, π.χ. σε προθέρμανση ή ψύξη)',
  'projector.err4': (m) => 'Ο προβολέας αναφέρει βλάβη για το ${m.s('command')} (ERR4)',
  'projector.refused': (m) => 'Ο προβολέας στο ${_at(m)} απέρριψε τη σύνδεση (είναι ανοιχτός ο έλεγχος δικτύου (PJLink) '
      'και σωστή η διεύθυνση;)',
  'projector.unreachable': (m) => 'Ο προβολέας στο ${_at(m)} δεν είναι προσβάσιμος: ${m.s('error')}',
  'projector.timeout': (m) =>
      'Καμία απάντηση από τον προβολέα στο ${_at(m)} μέσα σε ${m.i('ms')} ms (${_step(m.s('step'))})',
  'projector.password_needed': (m) => 'Ο προβολέας στο ${_at(m)} ζητά κωδικό (ο έλεγχος ταυτότητας PJLink είναι ανοιχτός) '
      'αλλά το αρχείο προβολής δεν έχει (projector.pjlink.password)',
  'projector.auth_failed': (m) => 'Ο προβολέας στο ${_at(m)} απέρριψε τον κωδικό (PJLINK ERRA): ελέγξτε το '
      'projector.pjlink.password στο αρχείο προβολής',
  'projector.closed': (m) => 'Ο προβολέας στο ${_at(m)} έκλεισε τη σύνδεση',
  'projector.bad_answer': (m) => m.s('command') == 'greeting'
      ? 'Η απάντηση από το ${_at(m)} δεν είναι PJLink: "${m.s('answer')}"'
      : 'Η απάντηση του προβολέα στο ${m.s('command')} δεν είναι κατανοητή: "${m.s('answer')}"',
  'projector.film_confirm': (m) =>
      'Υπάρχει φορτωμένη ταινία: το ${m.s('command')} στέλνεται μόνο αφού το επιβεβαιώσει ο χειριστής',
  'projector.preroll_offline': (m) => '$_armed ο προβολέας στο ${m.s('host')} δεν απαντά: ελέγξτε τον με το χέρι',
  'projector.preroll_powering': (m) =>
      'Ο προβολέας ήταν σβηστός: το πρόγραμμα τον ανάβει (power_on_at_arm στο αρχείο προβολής)· χρειάζεται την προθέρμανσή του',
  'projector.preroll_off': (m) =>
      '$_armed ο προβολέας είναι ΣΒΗΣΤΟΣ: ανάψτε τον τώρα (πάνελ Προβολέας)· χρειάζεται την προθέρμανσή του',
  'projector.preroll_cooling': (m) => '$_armed ο προβολέας είναι σε ψύξη: ανάβει μόνο όταν κρυώσει',
  'projector.preroll_warming': (m) => 'Ο προβολέας είναι σε προθέρμανση: η εικόνα έρχεται σε λίγο',
  'projector.preroll_muted': (m) => m.args['video'] == true
      ? '$_armed η σίγαση AV του προβολέα είναι ενεργή: το κοινό δεν θα έβλεπε τίποτα. Βγάλτε τη σίγαση (πάνελ Προβολέας)'
      : '$_armed ο ήχος του προβολέα είναι σε σίγαση (AV mute). Βγάλτε τη σίγαση (πάνελ Προβολέας)',
  'projector.preroll_error': (m) =>
      'Ο προβολέας αναφέρει σφάλμα: ${[for (final p in (m.args['parts'] as List?) ?? const []) elPart('$p')].join(', ')}',
  // 0.49.0 (P15, items 26, 26a, 26b): the projector found by itself, the screen by its name
  'projector.screen_moved': (m) => 'Ο προβολέας είναι τώρα η οθόνη ${m.s('n')}',
  'projector.screen_missing': (m) => 'Ο προβολέας ${m.s('name')} δεν είναι συνδεδεμένος· η οθόνη ${m.s('n')} είναι άλλη οθόνη'
      '${m.s('other').isEmpty ? '' : ' (${m.s('other')})'}',
  'projector.screen_missing_none': (m) => 'Ο προβολέας ${m.s('name')} δεν είναι συνδεδεμένος (καμία οθόνη δεν έχει το όνομά του)',
  'projector.found_using': (m) =>
      'Βρέθηκε προβολέας: ${m.s('label')} στο ${m.s('address')}${m.s('input').isEmpty ? '' : ' (${m.s('input')})'}, χρησιμοποιείται',
  'projector.moved': (m) => 'Ο προβολέας μετακινήθηκε στο ${m.s('address')}',
  'projector.identify_standby': (m) =>
      'Ο προβολέας στο ${m.s('address')} είναι σε αναμονή ή σε προθέρμανση: δεν μπορεί να αναβοσβήσει τώρα',
  'projector.identify_film': (m) => 'Η αναγνώριση περιμένει: υπάρχει φορτωμένη ταινία (θα σκοτείνιαζε έναν προβολέα)',
  // (the projector's own menu words, as it shows them: made only of values, so empty without them)
  'projector.fix_setting': (m) => m.args.isEmpty ? '' : '${m.s('maker')}: ${m.s('menu')} = ${m.s('value')}',
  'check.projector_screen.title': (m) => 'Η οθόνη του προβολέα, με το όνομά της',
  'check.projector_screen.ok': (m) => 'Ο ${m.s('name')} είναι η οθόνη ${m.s('n')}',
  'check.projector_screen.several': (m) =>
      'Πολλές οθόνες είναι ${m.s('name')}: χρησιμοποιείται η οθόνη ${m.s('n')} (ο αριθμός του αρχείου προβολής)',
  'check.projector_screen.fix': (m) =>
      'Συνδέστε τον προβολέα (το καλώδιο HDMI) ή διαλέξτε ξανά την οθόνη στις Ρυθμίσεις > Εικόνα και προβολέας.',
  'check.projector_found.title': (m) => 'Ποιος προβολέας (έλεγχος δικτύου)',
  // 0.57.3 (Q3)
  'check.resolution.title': (m) => 'Η οθόνη του προβολέα δείχνει το μέγεθος των ταινιών (1920x1080)',
  'check.resolution.ok': (m) => 'οθόνη ${m.s('n')}: 1920x1080',
  'check.resolution.other': (m) =>
      'η οθόνη ${m.s('n')} δουλεύει στα ${m.s('w')}x${m.s('h')}: οι ταινίες (1920x1080) κλιμακώνονται, η εικόνα είναι πιο θολή',
  'check.resolution.fix': (m) => 'Ρυθμίσεις > Σύστημα > Οθόνη > οθόνη ${m.s('n')} > Ανάλυση οθόνης: 1920 x 1080.',
  // 0.57.3 (Q2)
  'check.refresh.per_film': (m) => 'η οθόνη ${m.s('n')} δουλεύει στα ${m.s('hz')} Hz· πριν από κάθε ταινία το πρόγραμμα την αλλάζει '
      'στη συχνότητα της ταινίας (${(m.args['fps'] as List? ?? const []).join(', ')} fps) όταν η οθόνη την προσφέρει',
  // 0.57.3 (Q3)
  'check.projector_window.title': (m) => 'Η εικόνα του προβολέα σε πλήρη οθόνη',
  'check.projector_window.ok': (m) => 'πλήρης οθόνη',
  'check.projector_window.window': (m) => 'η εικόνα του προβολέα είναι σε παράθυρο, όχι σε πλήρη οθόνη',
  'check.projector_window.fix': (m) => 'Το Shift+F11 την ξαναβάζει σε πλήρη οθόνη (και με φορτωμένη ταινία).',
  'check.projector_power.title': (m) => 'Ο προβολέας είναι αναμμένος',
  'check.projector_power.on': (m) => 'αναμμένος',
  'check.projector_power.warming': (m) => 'ζεσταίνεται',
  'check.projector_power.cooling': (m) => 'κρυώνει: σβήνει',
  'check.projector_power.off': (m) => 'σε αναμονή',
  'check.projector_power.fix': (m) => 'Ανάψτε τον (PJLink) ή με το τηλεχειριστήριό του.',
  'check.projector_mute.title': (m) => 'Η εικόνα του προβολέα δεν είναι σε σίγαση',
  'check.projector_mute.blackout': (m) => 'σε σίγαση για το BLACKOUT (όπως πρέπει)',
  'check.projector_mute.on': (m) => 'η εικόνα του προβολέα είναι σε σίγαση (AV mute ή κλειστό κλείστρο)',
  'check.projector_mute.fix': (m) => 'Ανοίξτε την (PJLink, AV mute κλειστό) ή με το τηλεχειριστήριό του.',
  'check.projector_input.title': (m) => 'Ο προβολέας δείχνει την είσοδο της αίθουσας',
  'check.projector_input.other': (m) =>
      'δείχνει την είσοδο ${m.s('now')} (${m.s('now_label')}), η αίθουσα χρησιμοποιεί την ${m.s('want')} (${m.s('want_label')})',
  'check.projector_input.fix': (m) => 'Αλλάξτε την είσοδο (PJLink)· το πρόγραμμα τη στέλνει και όταν ετοιμάζεται μια ταινία.',
  'check.projector_found.fix': (m) => 'Ελέγξτε το καλώδιο δικτύου του προβολέα και ότι κρατά το δίκτυο ανοιχτό σε αναμονή (στο '
      'μενού του: Standby mode: Network on, ή LAN σε αναμονή)· μετά αναζητήστε τον ξανά.',
  'check.projector_found.ok': (m) => '${m.s('label')} στο ${m.s('address')}'
      '${m.s('serial').isEmpty ? '' : ' (σειριακός ${m.s('serial')})'}, βρέθηκε από ${_via(m.s('via'))}',
  'check.projector_found.none': (m) {
    final fixes = [for (final f in (m.args['fixes'] as List?) ?? const []) Msg.fromJson(f)].whereType<Msg>().toList();
    return 'κανένας προβολέας δεν απάντησε PJLink σε αυτό το δίκτυο'
        '${fixes.isEmpty ? '' : ': ${fixes.map((f) => elProjector[f.code]?.call(f) ?? f.en).join('· ')}'}';
  },
  'check.projector_found.choose': (m) => 'απαντούν ${m.s('n')} προβολείς: διαλέξτε έναν στο πάνελ Προβολέας',
  // 0.49.0 (P15, item 27): the profile files' problems (the key and the file's own words stay as written)
  'projector_profile.not_json': (m) => 'δεν είναι JSON: ${m.s('why')}',
  'projector_profile.not_object': (m) => 'πρέπει να είναι αντικείμενο JSON',
  'projector_profile.version': (m) => 'formatVersion ${m.s('v')}: αυτό το Show Player διαβάζει 1 έως 1 (ένα νεότερο αρχείο θέλει νεότερο Show Player)',
  'projector_profile.no_profiles': (m) => 'ένα πακέτο χρειάζεται "profiles": λίστα προφίλ',
  'projector_profile.unreadable': (m) => 'δεν διαβάζεται: ${m.s('why')}',
  'projector_profile.same_id': (m) => 'το προφίλ "${m.s('id')}" υπάρχει και στο ${m.s('other')}: χρησιμοποιείται εκείνο',
  'projector_profile.format': (m) => 'το format πρέπει να είναι "inclusia-projector-profile" (ή "inclusia-projector-pack" για πακέτο)',
  'projector_profile.text': (m) => 'το ${m.s('what')} πρέπει να είναι κείμενο',
  'projector_profile.texts': (m) => 'το ${m.s('what')} πρέπει να είναι κείμενο ή λίστα κειμένων',
  'projector_profile.pattern': (m) => '${m.s('what')}: το "${m.s('pattern')}" δεν είναι έγκυρο μοτίβο',
  'projector_profile.id': (m) => 'το id "${m.s('id')}" πρέπει να έχει πεζά γράμματα, ψηφία, . _ - (έως 64)',
  'projector_profile.match': (m) => 'το match πρέπει να είναι αντικείμενο (pjlinkInf1, pjlinkInf2, edidMaker, edidName)',
  'projector_profile.edid_maker': (m) => 'το edidMaker "${m.s('code')}" πρέπει να είναι τρία γράμματα (SEC)',
  'projector_profile.settings': (m) => 'το settings πρέπει να είναι λίστα από {"menu", "value", "why"}',
  'projector_profile.setting': (m) => 'κάθε ρύθμιση χρειάζεται "menu" και "value" (κείμενα)',
  'projector_profile.connections': (m) => 'το connections πρέπει να είναι λίστα με τουλάχιστον μία σύνδεση',
  'projector_profile.duplicate': (m) => 'δύο συνδέσεις λέγονται "${m.s('id')}"',
  'projector_profile.functions': (m) => 'το functions πρέπει να είναι αντικείμενο: όνομα λειτουργίας -> πώς',
  'projector_profile.function': (m) => 'το "${m.s('name')}" δεν είναι μία από τις λειτουργίες της λίστας',
  'projector_profile.conn_id': (m) => 'μια σύνδεση χρειάζεται "id" (κείμενο)',
  'projector_profile.engine_later': (m) => 'η μηχανή "${m.s('engine')}" θέλει νεότερο Show Player (αυτό έχει pjlink, text, bytes)',
  'projector_profile.engine': (m) => 'η μηχανή "${m.s('engine')}" δεν είναι μία από pjlink, text, bytes',
  'projector_profile.port': (m) => 'το port πρέπει να είναι ακέραιος 1..65535',
  'projector_profile.auth_later': (m) => 'το auth "${m.s('auth')}" θέλει νεότερο Show Player',
  'projector_profile.auth': (m) => 'το auth "${m.s('auth')}" δεν είναι γνωστό σε αυτό το Show Player',
  'projector_profile.auth_engine': (m) => 'το auth "${m.s('auth')}" δεν ταιριάζει με τη μηχανή "${m.s('engine')}"',
  'projector_profile.class': (m) => 'το class πρέπει να είναι 1 ή 2',
  'projector_profile.hex': (m) => 'πρέπει να είναι "hex:" και byte δύο δεκαεξαδικών ψηφίων',
  'projector_profile.checksum': (m) => 'το checksum "${m.s('checksum')}" δεν είναι ένα από none, sum8, sum8-skip1',
  'projector_profile.bytes_reply': (m) => 'μια σύνδεση bytes χρειάζεται reply.length, reply.lengthAt ή reply.endByte',
  'projector_profile.via': (m) => 'το via "${m.s('via')}" δεν ονομάζει σύνδεση αυτού του προφίλ',
  'projector_profile.send': (m) => 'το send πρέπει να είναι κείμενο (πρότυπο)',
  'projector_profile.send_missing': (m) => 'το send χρειάζεται σε σύνδεση text ή bytes',
  'projector_profile.pjlink_send': (m) => 'το send σε σύνδεση pjlink πρέπει να είναι εντολή PJLink (%1AVMT 31)',
  'projector_profile.decode': (m) => 'το decode δεν είναι ένα από text, u8, u16le, u16be, u32le, u32be',
  'projector_profile.input': (m) => 'κάθε είσοδος χρειάζεται "name" και "code" (κείμενα)',
  // 0.49.0 (P15, item 27c): Test each function
  'projector_test.not_in_profile': (m) => 'δεν υπάρχει σε αυτό το προφίλ',
  'projector_test.unsupported': (m) => 'όχι σε αυτό το μοντέλο: ${m.s('why')}',
  'projector_test.no_pjlink': (m) => 'το PJLink δεν έχει τέτοια εντολή',
  'projector_test.unexpected': (m) => 'η απάντηση "${m.s('answer')}" δεν είναι η αναμενόμενη (${m.s('expect')})',
  'projector_test.no_hello': (m) => 'καμία απάντηση ESC/VP.net στον χαιρετισμό',
  'projector_test.password_needed': (m) => 'ο προβολέας ζητά κωδικό (η προβολή δεν έχει)',
  'projector_test.password_wrong': (m) => 'ο προβολέας απέρριψε τον κωδικό',
  'projector_test.hello_refused': (m) => 'το ESC/VP.net απέρριψε τον χαιρετισμό (κατάσταση ${m.s('status')})',
  'projector_test.no_greeting': (m) => 'κανένας χαιρετισμός από τον προβολέα',
  'projector_test.no_answer': (m) => 'καμία απάντηση μέσα σε ${m.s('ms')} ms',
  'projector_test.error_answer': (m) => 'ο προβολέας απάντησε σφάλμα: "${m.s('answer')}"',
  'projector_test.unreachable': (m) => 'δεν γίνεται σύνδεση στο ${m.s('host')}:${m.s('port')}: ${m.s('error')}',
  'projector_test.skip_film': (m) => 'όχι όσο είναι φορτωμένη ταινία',
  'projector_test.skip_power': (m) => 'σβήνει τον προβολέα (επιλέξτε «σβήσιμο και άναμμα» για να συμπεριληφθεί)',
  'projector_test.skip_lens': (m) => 'μετακινεί τον φακό (επιλέξτε «φακός» για να συμπεριληφθεί)',
  'projector_test.skip_input': (m) => 'η είσοδος που δείχνει τώρα δεν είναι γνωστή: δεν αλλάζει',
  'projector_test.no_projector': (m) => 'κανένας προβολέας για δοκιμή: δεν βρέθηκε ή κανένα προφίλ δεν του ταιριάζει',
};

/// How a projector was found (ProjectorVia.name) in Greek.
String _via(String v) => switch (v) {
      'show' => 'τη διεύθυνση του αρχείου προβολής',
      'last' => 'τη διεύθυνση της προηγούμενης φοράς',
      'search' => 'την αναζήτηση PJLink',
      _ => 'αναζήτηση στο δίκτυο',
    };
