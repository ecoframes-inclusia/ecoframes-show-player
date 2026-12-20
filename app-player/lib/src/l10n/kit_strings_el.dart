// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The kit panels of P9 in Greek: every member of [KitText] overridden (test/kit_panels_test.dart
/// checks it). The glossary of the design notes of the player "Languages"; the hub's own sentences (its
/// questions and refusals) stay as the hub writes them; a routing-check finding is phrased here from
/// its fields (kind, channels, the other broadcast, the suggestion).
library;

import 'package:player_core/player_core.dart';

import 'el_messages.dart' show elFilmPlan;
import 'kit_strings.dart';

class KitTextEl extends KitText {
  const KitTextEl();

  // ---- shared -----------------------------------------------------------------------------------------

  @override
  String get cancel => 'Άκυρο';
  @override
  String requestLabel(KitRequest r) {
    final a = r.args;
    final route = r.routeArg;
    return switch (r.command) {
      KitCommand.start => 'Έναρξη των μεταδόσεων',
      KitCommand.stop => 'Διακοπή των μεταδόσεων',
      KitCommand.showModeOn => 'Λειτουργία προβολής',
      KitCommand.showModeOff => 'Έξοδος από τη λειτουργία προβολής',
      KitCommand.presentation => 'Χρόνος παρουσίασης T: ${r.presentationMs == 0 ? 'κλειστός (0)' : '${r.presentationMs} ms'}',
      KitCommand.routingTestOn => 'Έναρξη της δοκιμής δρομολόγησης',
      KitCommand.routingTestOff => 'Τέλος της δοκιμής δρομολόγησης',
      KitCommand.monitor => a['broadcast'] is int && (a['broadcast'] as int) > 0
          ? 'Τοπική ακρόαση: ${_target(r)} όπως στέλνεται'
          : (a['channel'] is int && (a['channel'] as int) >= 0 ? 'Τοπική ακρόαση: USB ${(a['channel'] as int) + 1}' : 'Τοπική ακρόαση κλειστή'),
      KitCommand.monitorVolume => 'Ένταση ηχείου ${a['volume']}',
      KitCommand.route => '${_target(r)}: να παίζει ${route == null ? '?' : routeText(route)}',
      KitCommand.routeReset => 'Πίσω στις δρομολογήσεις του προφίλ',
      KitCommand.suggestionApply =>
        '${_target(r)}: χρήση της προτεινόμενης πηγής${route == null ? '' : ' (${routeText(route)})'}',
      KitCommand.suggestionDismiss => '${_target(r)}: παράβλεψη του ελέγχου δρομολόγησης',
      KitCommand.reloadProfile => 'Επαναφόρτωση του προφίλ από την κάρτα microSD',
      KitCommand.profileApply => 'Εφαρμογή του προφίλ ${a['name']}',
      KitCommand.profileSave => 'Αποθήκευση του προφίλ ${a['name']}',
      KitCommand.profileDelete => 'Διαγραφή του προφίλ ${a['name']}',
    };
  }

  String _target(KitRequest r) => r.args['target'] is String && (r.args['target'] as String).isNotEmpty
      ? r.args['target'] as String
      : (r.args['broadcast'] is int ? 'Μετάδοση ${r.args['broadcast']}' : '');
  @override
  String confirmLabel(KitCommand c) => switch (c) {
        KitCommand.stop => 'Διακοπή μεταδόσεων',
        KitCommand.routingTestOn => 'Έναρξη δοκιμής δρομολόγησης',
        KitCommand.route || KitCommand.suggestionApply => 'Αλλαγή στον αέρα',
        KitCommand.routeReset => 'Επαναφορά στον αέρα',
        KitCommand.reloadProfile => 'Επαναφόρτωση στον αέρα',
        KitCommand.profileApply || KitCommand.presentation => 'Εφαρμογή στον αέρα',
        _ => 'Επιβεβαίωση',
      };
  @override
  String get waitingFirstStatus => 'Αναμονή για την πρώτη κατάσταση του Inclusia...';
  @override
  String offlineLast(String time, String reason) =>
      'ΤΟ INCLUSIA ΔΕΝ ΑΠΑΝΤΑ από τις $time ($reason): βλέπετε την τελευταία κατάσταση.';
  @override
  String get cardReadOnly => 'Η κάρτα microSD δεν γράφεται (χαλασμένη κάρτα;): τα προφίλ δεν αποθηκεύονται, δεν διαγράφονται '
      'και δεν εφαρμόζονται, και το Inclusia δεν κρατά αρχείο ημερολογίου. Αλλάξτε την κάρτα.';
  @override
  String get clip => 'CLIP';
  @override
  String get silentChip => 'ΣΙΩΠΗ';
  @override
  String get routeQ => 'ΔΡΟΜΟΛΟΓΗΣΗ;';
  @override
  String get routeQSemantics => 'Έλεγχος δρομολόγησης: άνοιγμα του πάνελ Δρομολόγηση';
  @override
  String get simConfirm => 'Πάτημα Επιβεβαίωση (προσομοίωση)';
  @override
  String get simDecline => 'Πάτημα Απόρριψη (προσομοίωση)';
  @override
  String applyLine(HubApply a) => '${a.finished ? 'Εφαρμόστηκε' : 'Εφαρμογή'}: ${a.what}  ·  ${[
        for (final b in a.boards) 'Μονάδα πομπού ${b.board == 'B' ? 2 : 1}: ${_applyEl(b.state)}',
      ].join('  ·  ')}';
  String _applyEl(String st) => switch (st) {
        'sending' => 'αποστολή...',
        'done' => 'έγινε',
        'waiting' => 'χωρίς σύνδεση: θα σταλεί όταν συνδεθεί ξανά',
        'rejected' => 'αρνήθηκε μια ρύθμιση',
        _ => st,
      };
  @override
  String broadcastName(HubBroadcast b) => b.name.isEmpty ? 'Μετάδοση ${b.index}' : b.name;
  @override
  String air(HubBroadcast b) => !b.enabled
      ? 'ΑΠΕΝΕΡΓΟΠΟΙΗΜΕΝΗ'
      : switch (b.air) {
          'on_air' => 'ΣΤΟΝ ΑΕΡΑ',
          'starting' => 'ΞΕΚΙΝΑ',
          'error' => 'ΣΦΑΛΜΑ',
          'no_link' => 'ΧΩΡΙΣ ΣΥΝΔΕΣΗ',
          _ => 'ΚΛΕΙΣΤΗ',
        };
  @override
  String boardSide(HubBroadcast b) => b.side.isEmpty ? 'πλακέτα ${b.board} θέση ${b.slot}' : 'πλακέτα ${b.board} ${b.side}';
  @override
  String routeText(HubRoute r) => r.silent ? 'σιωπή' : (r.mix ? '${r.usbLabel} (μονοφωνική μίξη)' : r.usbLabel);
  @override
  String profileRoute(HubRoute r) => 'προφίλ: ${routeText(r)}';
  @override
  String phonesListening(int n) => n == 1 ? '1 κινητό ακούει' : '$n κινητά ακούν';
  @override
  String get phoneStreamsHeading => 'Μόνο για κινητά (όχι στο Auracast)';
  @override
  String get quietShort => 'ΣΙΓΗ';
  @override
  String plannedHeading(String title) => 'Ονόματα της φορτωμένης ταινίας, $title';
  @override
  String plannedState(PlannedState s) => switch (s) {
        PlannedState.applied => 'εφαρμόστηκε',
        PlannedState.waiting => 'σε αναμονή',
        PlannedState.notConfirmed => 'δεν επιβεβαιώθηκε',
        PlannedState.conflict => 'σύγκρουση',
        PlannedState.notApplied => 'δεν εφαρμόστηκε',
      };
  @override
  String plannedLine(PlannedName p, String why) => p.profileOff
      ? 'Ταινία: η ${slotWord(p.slot, el: true)} μένει κλειστή: αυτή η μετάδοση είναι κλειστή στο προφίλ του Inclusia (Προφίλ, για να ανοίξει)'
      : 'Ταινία: ${p.off ? 'δεν χρησιμοποιείται, κλειστή' : p.planned}'
      '${p.keptOnAir ? ' (δεν χρησιμοποιείται σε αυτή την ταινία· το Inclusia την κρατά στον αέρα στη λειτουργία προβολής)' : ''} · '
      '${plannedState(p.state)}${why.isEmpty ? '' : ' ($why)'}';
  @override
  String plannedNone(String why) => 'Η φορτωμένη ταινία δεν φέρνει ονόματα: $why';
  @override
  String plannedUnplaced(List<String> slots) => 'Καμία μετάδοση δεν παίζει ${[for (final s in slots) slotWord(s, el: true)].join(', ')} (το κανάλι USB δεν δρομολογείται)';
  @override
  String hubPlanLine(String text) => 'Inclusia: $text';
  @override
  String presentationAdded(int ms) => 'Προστέθηκε [show] presentation_ms = $ms (το T της προβολής· χωρίς αυτό το Inclusia λειτουργεί χωρίς χρόνο παρουσίασης).';
  @override
  String filmPlanLine(PlanChange p) => elFilmPlan(p.toJson());
  @override
  String planNotSent(List<String> slots) => 'Δεν στέλνονται στα κινητά: ${[for (final s in slots) slotWord(s, el: true)].join(', ')} (χωρίς τον κωδικοποιητή του φορητού το Inclusia '
      'στέλνει έως $hubEncodeMost ροές κινητών· Ρυθμίσεις > Inclusia)';
  @override
  String phoneStreamName(HubPhoneStream p) => p.name.isEmpty ? 'Ροή μόνο για κινητά ${p.index}' : p.name;
  @override
  String phoneAir(HubPhoneStream p) => !p.enabled
      ? 'ΚΛΕΙΣΤΗ'
      : switch (p.air) {
          'on_air' => 'ΣΤΟΝ ΑΕΡΑ',
          'waiting' => 'ΣΕ ΑΝΑΜΟΝΗ',
          _ => 'ΚΛΕΙΣΤΗ',
        };
  @override
  String phoneAirHint(HubPhoneStream p, HubStatus h) {
    if (!p.enabled || p.air != 'waiting') return '';
    final m = h.multicast;
    if (m != null && !m.enabled) return 'Δεν στέλνεται: οι ροές για κινητά είναι κλειστές σε αυτό το προφίλ (multicast).';
    if (m != null && m.enabled && !m.ethUp) return 'Δεν στέλνεται: το Ethernet είναι κάτω.';
    return 'Δεν στέλνεται ακόμη στα κινητά: οι ροές για κινητά ξεκινούν, ή το Firmware αυτού του Inclusia δεν στέλνει ακόμη ροές μόνο για κινητά.';
  }
  @override
  String phoneStreamLine(HubPhoneStream p) => '${p.lang.isEmpty ? '---' : p.lang.toUpperCase()}  |  ${routeText(p.route)}  |  ροή ${p.stream}';
  @override
  String phonesCount(int n) => n == 1 ? '1 κινητό' : '$n κινητά';
  @override
  String phonesShort(int n) => n == 1 ? '1 ΚΙΝΗΤΟ' : '$n ΚΙΝΗΤΑ';
  @override
  String onAirCount(HubStatus h) => '${h.broadcasts.where((b) => b.enabled && b.air == 'on_air').length} ΣΤΟΝ ΑΕΡΑ';
  @override
  String directTotal(HubDirect d) => !d.on
      ? 'Τα αντίγραφα στα κινητά είναι κλειστά.'
      : (d.full
          ? 'Κινητά που ακούν: ${d.copies} από ${d.cap}: γεμάτο· τα επόμενα κινητά παίζουν την κοινή ροή.'
          : 'Κινητά που ακούν: ${d.copies} (το πολύ ${d.peak}, χωρούν ${d.cap}).');
  @override
  String directFull(HubDirect d) => 'Το Inclusia γέμισε: ${d.copies} από ${d.cap} κινητά έχουν δικό τους αντίγραφο. Τα επόμενα '
      'κινητά παίζουν την κοινή ροή, που σταματά σε πολλά κινητά όταν κλειδώνει η οθόνη. Για περισσότερα, αυξήστε το '
      'max_copies στο control.ini ([direct]) και κάντε επανεκκίνηση του Inclusia.';
  @override
  String directRefused(HubDirect d) => !d.on || d.refusedFull == 0
      ? ''
      : (d.full
          ? 'Απορρίφθηκαν μέχρι τώρα: ${d.refusedFull}.'
          : '${phonesCount(d.refusedFull)} ${d.refusedFull == 1 ? 'απορρίφθηκε' : 'απορρίφθηκαν'} όσο το Inclusia ήταν γεμάτο (χωρούν ${d.cap}).');
  @override
  String levelText(MeterView m) {
    final rms = m.rmsDbfs ?? -120, peak = m.peakDbfs ?? -120;
    if (rms <= -120) return 'χωρίς σήμα';
    if (rms <= -60) return 'κάτω από -60 dBFS';
    return 'RMS ${rms.toStringAsFixed(1).replaceAll('.', ',')} dBFS   κορυφή ${peak.toStringAsFixed(1).replaceAll('.', ',')}';
  }

  @override
  String levelSemantics(String name, MeterView m) =>
      '$name: στάθμη ${levelText(m)}${m.clipping ? ', ψαλιδισμός' : ''}${m.silent ? ', σιωπή' : ''}';

  // ---- Routing ----------------------------------------------------------------------------------------

  @override
  String get routesLocked => 'Η λειτουργία προβολής είναι ενεργή: οι δρομολογήσεις είναι κλειδωμένες.';
  @override
  String routingCheckLine(HubStatus h) => h.routingCheckRunning
      ? 'Έλεγχος δρομολόγησης: συγκρίνει τις δρομολογήσεις με τον ήχο (στοιχεία: ${h.routingCheckWindows} από 64 παράθυρα '
          'του ενός δευτερολέπτου).'
      : 'Έλεγχος δρομολόγησης: περιμένει ήχο από το laptop.';
  @override
  String get liveNotSaved =>
      'Οι αλλαγές στον αέρα δεν αποθηκεύονται: μια επαναφόρτωση ή επανεκκίνηση φέρνει πίσω τις δρομολογήσεις του προφίλ.';
  @override
  String get backToProfile => 'Πίσω στις δρομολογήσεις του προφίλ';
  @override
  String sourceOf(String name) => '$name: πηγή';
  @override
  String get disabledInProfile => 'Απενεργοποιημένη στο προφίλ: δεν έχει έξοδο.';
  @override
  String get plays => 'Παίζει';
  @override
  String changedProfile(HubRoute r) => 'αλλαγμένη · προφίλ: ${routeText(r)}';

  /// The finding phrased in Greek from its fields; the hub's English for a kind it does not know.
  @override
  String findingText(HubFinding f, String name, [String? other]) {
    final r = HubRoute(f.ch, f.ch2);
    final who = name.isEmpty ? 'Η μετάδοση' : name;
    final oth = other ?? (f.other == null ? 'μια άλλη μετάδοση' : 'τη μετάδοση ${f.other}');
    final withOth = other != null ? 'τη μετάδοση $other' : oth;
    final pair = f.ch >= 0 ? HubRoute(f.ch - f.ch % 2, f.ch - f.ch % 2 + 1) : null;
    final what = switch (f.kind) {
      'SILENT' => '$who: η πηγή της (${routeText(r)}) είναι σιωπηλή ενώ άλλα κανάλια παίζουν.',
      'DUPLICATE' => '$who: έχει τον ίδιο ήχο με $withOth.',
      'PAIR_UNMIXED' =>
        '$who: παίζει το ${routeText(r)}, το ένα μισό του στερεοφωνικού ζεύγους ${pair?.usbLabel ?? ''}, που το άλλο μισό του δεν το παίζει καμία μετάδοση.',
      'PAIR_SPLIT' => '$who και $oth παίζουν τα δύο μισά του ίδιου στερεοφωνικού ζεύγους ${pair?.usbLabel ?? ''}.',
      'MIX_HALF_SILENT' => '$who: μιξάρει ένα σιωπηλό κανάλι με ένα που παίζει (${routeText(r)}): 6 dB πιο σιγά.',
      'MIX_ANTIPHASE' => '$who: μιξάρει δύο γειτονικά κανάλια σε αντίθετη φάση (${routeText(r)}): η μίξη αλληλοαναιρείται.',
      'MIX_NOT_PAIR' => '$who: μιξάρει δύο γειτονικά κανάλια που δεν μοιάζουν με ένα ζεύγος (${routeText(r)}): δύο εκδοχές;',
      _ => null,
    };
    if (what == null) return f.text;
    return '$what ${f.suggest == null ? 'Διαλέξτε πηγή.' : 'Προτείνεται: ${routeText(f.suggest!)}.'}';
  }

  @override
  String useRoute(HubRoute r) => 'Χρήση: ${routeText(r)}';
  @override
  String get dismiss => 'Παράβλεψη';
  @override
  String chooseSource(String name) => '$name: επιλογή πηγής';
  @override
  String choiceLabel(HubRoute r) => r.silent ? 'Κλειστή' : (r.mix ? '${r.usbLabel} μονο' : r.usbLabel);
  @override
  String choiceSemantics(String name, HubRoute r) => '$name: να παίζει ${routeText(r)}';
  @override
  String get otherMix => 'Άλλη μίξη:';
  @override
  String firstChannel(String name) => '$name: πρώτο κανάλι';
  @override
  String secondChannel(String name) => '$name: δεύτερο κανάλι';
  @override
  String get mix => 'Μίξη';
  @override
  String fromLaptop(HubUsb u) => 'Από το laptop (${u.card ?? 'κάρτα USB ${u.channels} καναλιών'})';
  @override
  String inputSemantics(MeterView m) =>
      'USB ${m.ch + 1}: στάθμη ${levelText(m)}${m.clipping ? ', ψαλιδισμός' : ''}${m.silent ? ', σιωπή' : ''}';
  @override
  String playedBy(List<String> names) => names.isEmpty ? 'δεν παίζεται' : names.join(', ');
  @override
  String findingsCount(int n) => n == 1 ? '1 ΕΥΡΗΜΑ' : '$n ΕΥΡΗΜΑΤΑ';
  @override
  String get liveRoutesChip => 'ΑΛΛΑΓΜΕΝΕΣ ΔΡΟΜΟΛΟΓΗΣΕΙΣ';

  // ---- Transmitters -------------------------------------------------------------------------------------

  @override
  String get multicastHeading => 'Multicast (κινητά μέσω Wi-Fi)';
  @override
  String get phonesHeading => 'Κινητά που ακούν';
  @override
  String txTitle(HubTransmitter t) => 'Μονάδα πομπού ${t.number} (πλακέτα ${t.board}) - ${_txState(t.state)}';
  String _txState(String st) => switch (st) {
        'ready' => 'έτοιμη',
        'offline' => 'εκτός σύνδεσης',
        'handshake' => 'χειραψία',
        'configuring' => 'ρύθμιση',
        _ => st,
      };
  @override
  String get linkUp => 'ΣΥΝΔΕΔΕΜΕΝΗ';
  @override
  String get noLink => 'ΧΩΡΙΣ ΣΥΝΔΕΣΗ';
  @override
  String get link => 'Σύνδεση';
  @override
  String linkLine(HubTransmitter t) =>
      '${t.linkUp ? 'ενεργή' : 'κομμένη'}, διακοπές ${t.linkDowns}, επαναμεταδόσεις ${t.retransmits}, απορρίψεις ${t.rejected}';
  @override
  String get firmware => 'Firmware';
  @override
  String firmwareLine(HubTransmitter t) => '${t.fw ?? '-'}, ρόλος ${t.role ?? '-'}, chip ${t.chip ?? '-'}';
  @override
  String get firmwareMismatch => 'το Firmware δεν ταιριάζει με το πρωτόκολλο σύνδεσης του Inclusia: ενημερώστε αυτή τη μονάδα πομπού';
  @override
  String get btAddress => 'Διεύθυνση BT';
  @override
  String get waitingHello => 'αναμονή για το HELLO της μονάδας πομπού';
  @override
  String get input => 'Είσοδος';
  @override
  String inputLine(HubTransmitter t) => '${t.input}, buffer ${_d(t.ringMs, 1)} ms, απόκλιση '
      '${(t.driftPpm ?? 0) >= 0 ? '+' : ''}${_d(t.driftPpm, 3)} ppm';
  @override
  String get driftFix => 'Διόρθωση απόκλισης';
  @override
  String driftFixLine(double? slips, double? inserts, int resets) =>
      'παραλείψεις/λεπτό ${_d(slips, 1)}, προσθήκες/λεπτό ${_d(inserts, 1)}, επαναφορές $resets';
  @override
  String get cpu => 'CPU';
  @override
  String cpuLine(HubTransmitter t) =>
      'κωδικοποίηση ${t.cpuEncPct ?? '-'} %, άλλα ${t.cpuOtherPct ?? '-'} %, ελεύθερη μνήμη ${t.heapFree ?? '-'}';
  @override
  String get txPower => 'Ισχύς';
  @override
  String slot(int i) => 'Θέση $i';
  @override
  String slotLine(HubSlot s) => '${_slotEl(s.state)}, στάλθηκαν ${s.sent}, καθυστέρησαν ${s.late}';
  @override
  String slotReceives(int i) => 'Η θέση $i λαμβάνει';
  @override
  String healthOk(HubTxHealth h) =>
      'εντάξει${h.rmsDbfs == null ? '' : ', ${h.rmsDbfs!.toStringAsFixed(1).replaceAll('.', ',')} dBFS'}${h.broadcast == null ? '' : ' (μετάδοση ${h.broadcast})'}';
  String _slotEl(String st) => switch (st) {
        'on_air' => 'ΣΤΟΝ ΑΕΡΑ',
        'starting' => 'ξεκινά',
        'error' => 'ΣΦΑΛΜΑ',
        'off' => 'κλειστή',
        _ => st,
      };
  @override
  String statusAge(int ms) => 'τελευταία κατάσταση πριν από ${(ms / 1000).round()} s';
  @override
  String get statusLabel => 'Κατάσταση';
  @override
  String get noStatus => 'καμία κατάσταση ακόμη';
  @override
  String get lastEvent => 'Τελευταίο συμβάν';
  @override
  String get noMulticast => 'Αυτό το Inclusia δεν στέλνει ροές στα κινητά.';
  @override
  String get multicastOff => 'Κλειστό σε αυτό το προφίλ.';
  @override
  String multicastLine(HubMulticast m) => '${m.ethUp ? 'Ethernet ενεργό' : 'Ethernet κομμένο'}, '
      '${m.running ? 'στέλνει' : 'δεν στέλνει'}, χαμένα μπλοκ ${m.droppedBlocks}';
  @override
  String streamLine(int i, double? pktPerS, int errors) => '#${i + 1} ${_d(pktPerS, 0)} πακέτα/s, σφάλματα $errors';
  @override
  String get phonesCounted =>
      'Μετρώνται: κινητά με δικό τους αντίγραφο του ήχου (όχι όσα παίζουν την κοινή ροή, όχι οι ακροατές Auracast).';
  @override
  String get copiesStarted => 'Αντίγραφα που ξεκίνησαν';
  @override
  String copiesStartedValue(int n) => '$n από την εκκίνηση του Inclusia (ένα κινητό που επιστρέφει μετρά ξανά)';
  @override
  String get refused => 'Απορρίψεις';
  @override
  String refusedValue(int r, int full) => '$r, από αυτές $full επειδή το Inclusia ήταν γεμάτο';
  @override
  String get expired => 'Τέλος χωρίς αποχαιρετισμό';
  @override
  String expiredValue(int n) => '$n (κινητά που έφυγαν από το Wi-Fi· πολλά μαζί δείχνουν πρόβλημα στο Wi-Fi)';
  @override
  String get sendErrors => 'Σφάλματα αποστολής';
  @override
  String get udpPort => 'Θύρα UDP';
  @override
  String txAllReady(int n) => n == 2 ? 'ΚΑΙ ΟΙ ΔΥΟ ΕΤΟΙΜΕΣ' : 'ΕΤΟΙΜΗ';
  @override
  String txNotReady(List<HubTransmitter> bad) =>
      bad.map((t) => 'Μονάδα πομπού ${t.number}: ${!t.linkUp ? 'χωρίς σύνδεση' : (t.state == 'ready' && t.versionMismatch ? 'άλλο Firmware' : _txState(t.state))}').join(', ');

  static String _d(num? v, int d) => v == null ? '-' : v.toStringAsFixed(d).replaceAll('.', ',');

  // ---- Kit tools -----------------------------------------------------------------------------------------

  @override
  String get toolsLocked => 'Η λειτουργία προβολής είναι ενεργή: οι ρυθμίσεις είναι κλειδωμένες. Λειτουργούν μόνο η ΔΙΑΚΟΠΗ, '
      'η ένταση του ηχείου και η «Έξοδος από τη λειτουργία προβολής».';
  @override
  String get routingTestLabel => 'Δοκιμή δρομολόγησης (κάθε μετάδοση παίζει τα δικά της μπιπ αναγνώρισης)';
  @override
  String get routingTestOn => 'Ενεργή: τέλος της δοκιμής';
  @override
  String get routingTestOff => 'Έναρξη της δοκιμής δρομολόγησης';
  @override
  String get localListening => 'Τοπική ακρόαση (το ηχείο του Inclusia)';
  @override
  String get noSpeaker => 'Αυτό το Inclusia δεν έχει τοπική έξοδο ακρόασης.';
  @override
  String get speakerNotReady => 'Το ηχείο δεν είναι έτοιμο.';
  @override
  String get nothingPlays => 'Τίποτα δεν παίζει σε αυτή την πηγή.';
  @override
  String get speakerVolume => 'Ένταση ηχείου';
  @override
  String get volumeDown => 'Ένταση ηχείου κάτω κατά 5';
  @override
  String get volumeUp => 'Ένταση ηχείου πάνω κατά 5';
  @override
  String get laptopUsb => 'USB του laptop';
  @override
  String usbCardText(HubUsb u) => u.waitingForLaptop
      ? 'Αναμονή για laptop: θύρα USB-A 1 (8 κανάλια) ή H2 (4 κανάλια)'
      : '${u.channels} κανάλια${u.port == null ? '' : ' στη θύρα ${u.port}'}${u.card == null ? '' : ' · κάρτα ήχου "${u.card}"'}';
  @override
  String get usbWaitingHint => 'Το πρώτο laptop που συνδέεται κρατά την κάρτα του μέχρι το RESET.';
  @override
  String get screeningProfile => 'Προφίλ προβολής';
  @override
  String profileLine(HubProfileLine p) {
    final t = p.t;
    final delay = t != null && t > 0 ? '' : '+${p.extraDelayMs} ms καθυστέρηση, ';
    final time = t == null ? '' : 'χρόνος παρουσίασης ${t == 0 ? 'κλειστός' : '$t ms'}, ';
    return '"${p.name}" ($delay$timeαπό ${p.source.isEmpty ? '-' : p.source})';
  }

  @override
  String tNote(HubProfileLine p) {
    final t = p.t;
    if (p.tDiffers) {
      return 'το Inclusia κρατά τώρα ${p.appliedMs == 0 ? 'κλειστό' : '${p.appliedMs} ms'}: ο χρόνος του προφίλ ισχύει από την επόμενη '
          'εκκίνηση, ή το Inclusia δεν μπόρεσε να τον εφαρμόσει (δείτε τα Ημερολόγια, καρτέλα Inclusia)';
    }
    if (t != null && t > 0 && (p.announcedMs ?? 0) > 0) return 'ανακοινώνεται στα κινητά ως ${p.announcedMs} ms';
    return '';
  }

  @override
  String get reload => 'Επαναφόρτωση από την microSD';
  @override
  String reloadNotFound(bool library) => library
      ? 'Εφαρμόστε ένα προφίλ από τις Ρυθμίσεις Inclusia, καρτέλα Προφίλ: αυτό γράφει το profile.ini στην κάρτα microSD.'
      : 'Αντιγράψτε ένα προφίλ στην κάρτα microSD ως profile.ini (Ρυθμίσεις Inclusia, καρτέλα Προφίλ: Λήψη .ini) και κάντε επαναφόρτωση.';
  @override
  String get showModeRow => 'Λειτουργία προβολής (κλειδώνει όλες τις ρυθμίσεις)';
  @override
  String get enterShow => 'Είσοδος στη λειτουργία προβολής';
  @override
  String get leaveShow => 'Έξοδος από τη λειτουργία προβολής';
  @override
  String get enterShowTitle => 'Είσοδος στη λειτουργία προβολής;';
  @override
  String get enterShowBody => 'Κλειδώνει την ΕΝΑΡΞΗ, τη δοκιμή δρομολόγησης, την τοπική ακρόαση, τις δρομολογήσεις και κάθε '
      'αλλαγή προφίλ. Η ΔΙΑΚΟΠΗ και η ένταση του ηχείου λειτουργούν. Η έξοδος θέλει πάτημα στην οθόνη αφής του Inclusia.';
  @override
  String get listenOff => 'Κλειστή';
  @override
  String listenBroadcast(HubBroadcast b) => '${broadcastName(b)} (όπως στέλνεται: ${routeText(b.route)})';
  @override
  String listenChannel(int c, List<String> players) => 'USB ${c + 1}${players.isEmpty ? '' : ' - ${players.join(', ')}'}';
  @override
  String get settingsHeading => 'Ρυθμίσεις Inclusia (μόνο ανάγνωση)';
  @override
  String get settingsIntro => 'Τι λέγεται στο κοινό και πώς το Inclusia εξυπηρετεί τα κινητά, όπως διαβάστηκαν από το control.ini '
      'της κάρτας microSD στην εκκίνηση του Inclusia. Για αλλαγή, διορθώστε το αρχείο σε έναν υπολογιστή και κάντε επανεκκίνηση του Inclusia.';
  @override
  String settingLabel(String key) => switch (key) {
        'venue.wifi_name' => 'Wi-Fi κοινού',
        'venue.name' => 'Όνομα χώρου',
        'venue.url' => 'Ιστοσελίδα χώρου',
        'direct.on' => 'Αντίγραφα στα κινητά (ένα αντίγραφο του ήχου για κάθε κινητό)',
        'direct.max_copies' => 'Το πολύ κινητά μαζί',
        'direct.frames' => 'Πλαίσια ήχου ανά πακέτο',
        'lan_open' => 'Έλεγχος μέσω Wi-Fi',
        _ => key,
      };
  @override
  String settingValue(KitSettingRow r) => switch (r.key) {
        'direct.on' => r.value == 'on' ? 'ναι' : 'όχι',
        'lan_open' => switch (r.value) {
            'open' => 'ανοιχτός, χωρίς PIN',
            'pin' => 'με το PIN του Inclusia',
            _ => 'μόνο ανάγνωση (χωρίς PIN)',
          },
        _ => r.value,
      };
  @override
  String settingNote(KitSettingRow r) {
    if (r.key == 'lan_open') return r.value == 'open' ? 'όποιος είναι στο Wi-Fi μπορεί να ελέγξει το Inclusia (έκδοση προβολής, ADR-0013)' : '';
    final fallback = r.key.startsWith('venue.') ? 'προεπιλογή' : 'προεπιλογή της έκδοσης';
    return switch (r.source) {
      'control.ini' => 'control.ini γραμμή ${r.line}',
      'invalid' => '$fallback (η τιμή του control.ini απορρίφθηκε)',
      _ => '$fallback (δεν ορίζεται στο control.ini)',
    };
  }

  @override
  String settingRefused(KitSettingRow r) {
    final what = switch (r.key) {
      'venue.wifi_name' => 'το όνομα του Wi-Fi',
      'venue.name' => 'το όνομα του χώρου',
      'venue.url' => 'η ιστοσελίδα',
      _ => 'το ${r.key.split('.').last}',
    };
    return 'control.ini${r.line > 0 ? ' γραμμή ${r.line}' : ''}: απορρίφθηκε $what· ισχύει η '
        '${r.key.startsWith('venue.') ? 'προεπιλογή' : 'προεπιλογή της έκδοσης'}.';
  }

  @override
  String settingNow(bool notSent) =>
      notSent ? 'δεν στέλνονται τώρα: οι ροές στα κινητά δεν τρέχουν' : 'στέλνονται τώρα (τρέχει η προεπιλογή της έκδοσης)';
  @override
  String get pendingChip => 'ΑΝΑΜΟΝΗ ΓΙΑ ΤΟ INCLUSIA';
  @override
  String get routingTestChip => 'ΔΟΚΙΜΗ ΔΡΟΜΟΛΟΓΗΣΗΣ';
  @override
  String get speakerChip => 'ΗΧΕΙΟ ΑΝΟΙΧΤΟ';

  // ---- Profiles ----------------------------------------------------------------------------------------

  @override
  String liveNow(HubProfileLine p) {
    final t = p.t;
    return 'Ισχύει τώρα: "${p.name}"${p.source.isEmpty ? '' : ' (από ${p.source})'}'
        '${t == null ? '' : ' · χρόνος παρουσίασης ${t == 0 ? 'κλειστός' : '$t ms'}'}';
  }

  @override
  String get onTheCard => 'Στην κάρτα microSD';
  @override
  String get refresh => 'Ανανέωση';
  @override
  String get loadingProfiles => 'Ανάγνωση των προφίλ της κάρτας...';
  @override
  String listFailed(String reason) => 'Το Inclusia δεν διαβάστηκε: $reason';
  @override
  String get emptyLibrary => 'Κανένα προφίλ στην κάρτα ακόμη.';
  @override
  String openFile(String name) => 'Άνοιγμα του $name στον επεξεργαστή';
  @override
  String get liveChip => 'ΙΣΧΥΕΙ';
  @override
  String bytes(int n) => '$n B';
  @override
  String get applyFile => 'Εφαρμογή';
  @override
  String applyFileSemantics(String name) => 'Εφαρμογή του $name';
  @override
  String get deleteYes => 'Διαγραφή';
  @override
  String deleteTitle(String name) => 'Διαγραφή του $name;';
  @override
  String get deleteBody => 'Το αρχείο σβήνεται από την κάρτα microSD. Το προφίλ που ισχύει δεν αλλάζει.';
  @override
  String get noLibrary => 'Αυτή η σύνδεση δεν φτάνει στα αρχεία προφίλ της κάρτας microSD του Inclusia (το καλώδιο του laptop δεν τα '
      'μεταφέρει ακόμη). Επεξεργαστείτε εδώ ένα αντίγραφο του προφίλ που ισχύει ή ένα νέο, κατεβάστε το, αντιγράψτε το στην '
      'κάρτα ως profile.ini και πατήστε «Επαναφόρτωση από την microSD» στις Ρυθμίσεις Inclusia, καρτέλα Εργαλεία.';
  @override
  String get editCopy => 'Επεξεργασία αντιγράφου του προφίλ που ισχύει';
  @override
  String newProfile(int n) => 'Νέο προφίλ (προεπιλογή για την κάρτα $n καναλιών αυτού του Inclusia)';
  @override
  String usbautoNote(int n) => 'Κανένα laptop δεν συνδέθηκε ακόμη: ώσπου να συνδεθεί, το Inclusia λειτουργεί ως κάρτα $n καναλιών· '
      'ένα laptop στο H2 το κάνει κάρτα 4 καναλιών. Ένα προφίλ για τις δύο κάρτες ταιριάζει παντού.';
  @override
  String get profilesLocked =>
      'Η λειτουργία προβολής είναι ενεργή: μπορείτε να επεξεργαστείτε, αλλά αποθήκευση και εφαρμογή μόνο μετά την έξοδο από αυτήν.';

  // ---- the profile editor -----------------------------------------------------------------------------------

  @override
  String get editorTitle => 'Προφίλ';
  @override
  String get fileLabel => 'Αρχείο';
  @override
  String get formMode => 'Φόρμα';
  @override
  String get iniMode => 'Κείμενο INI';
  @override
  String notValid(String problem) => 'Δεν είναι έγκυρο: $problem';
  @override
  String get validUnsaved => 'Έγκυρο, δεν έχει αποθηκευτεί ακόμη.';
  @override
  String get valid => 'Έγκυρο.';
  @override
  String cardRefused(String cardErr) => 'Το Inclusia το αρνείται κατά την εφαρμογή («$cardErr»).';
  @override
  String moveToCard(int n) => 'Μεταφορά στην κάρτα $n καναλιών';
  @override
  String get makeBoth => 'Να λειτουργεί και στις δύο κάρτες';
  @override
  String viaRoutes(int n) => 'Αυτό το Inclusia έχει την κάρτα $n καναλιών: παίζει τις δρομολογήσεις για αυτήν.';
  @override
  String moveFailed(int n, String why) => 'Το προφίλ δεν μεταφέρεται στην κάρτα $n καναλιών: $why.';
  @override
  String movedToCard(int n) => 'Τώρα για την κάρτα $n καναλιών: ελέγξτε το κανάλι USB κάθε μετάδοσης.';
  @override
  String addedOtherCard(int n) =>
      'Προστέθηκαν οι προεπιλεγμένες δρομολογήσεις για την κάρτα $n καναλιών: ελέγξτε τις με τη διάταξη του laptop.';
  @override
  String saveOtherCardTitle(int n) => 'Αποθήκευση προφίλ για την κάρτα $n καναλιών;';
  @override
  String saveOtherCardBody(String cardErr, String? over) =>
      '«$cardErr». Το αρχείο αποθηκεύεται${over == null ? '' : ' πάνω στο $over'}, αλλά αυτό το Inclusia το αρνείται κατά την εφαρμογή.';
  @override
  String get saveAnyway => 'Αποθήκευση έτσι κι αλλιώς';
  @override
  String overwriteTitle(String name) => 'Αντικατάσταση του $name;';
  @override
  String get overwriteBody => 'Το αρχείο της κάρτας microSD αντικαθίσταται.';
  @override
  String get overwrite => 'Αντικατάσταση';
  @override
  String savedTo(String path) => 'Αποθηκεύτηκε στο $path.';
  @override
  String get closeUnsavedTitle => 'Κλείσιμο χωρίς αποθήκευση;';
  @override
  String get closeUnsavedBody => 'Οι αλλαγές που έγιναν εδώ χάνονται.';
  @override
  String get closeAnyway => 'Κλείσιμο';
  @override
  String get editorKeys => 'Esc: κλείσιμο, Ctrl+S: αποθήκευση στην κάρτα· B: BLACKOUT έξω από τα πεδία κειμένου';
  @override
  String get closeEditor => 'Κλείσιμο';
  @override
  String get downloadIni => 'Λήψη .ini';
  @override
  String get saveToCard => 'Αποθήκευση στην κάρτα';
  @override
  String get saveAndApply => 'Αποθήκευση και εφαρμογή';
  @override
  String get cannotApplyOther => 'Αυτό το Inclusia αρνείται ένα προφίλ για την άλλη κάρτα USB.';
  @override
  String get showSection => 'Προβολή';
  @override
  String get showName => 'Όνομα προβολής (οθόνη του Inclusia και ημερολόγια)';
  @override
  String get presentationLabel => 'Χρόνος παρουσίασης (ms), 0 = κλειστός';
  @override
  String get presentationHelp =>
      '100..2000: όλη η διαδρομή από το laptop ως το αυτί του ακροατή· ξεκινήστε γύρω στα 800, μετρημένο σε κάθε αίθουσα';
  @override
  String get extraDelay => 'Πρόσθετη καθυστέρηση (ms)';
  @override
  String get extraDelayWithT => '0 όσο ορίζεται χρόνος παρουσίασης';
  @override
  String get txPowerLabel => 'Ισχύς εκπομπής (dBm)';
  @override
  String get usbCardLabel => 'Κάρτα USB (οι δρομολογήσεις μετακινούνται μαζί)';
  @override
  String cardChoice(int n, bool thisHub) => '${switch (n) {
        4 => '4 κανάλια (τέσσερις εκδοχές)',
        8 => '8 κανάλια (τέσσερα στερεοφωνικά ζεύγη)',
        16 => '16 κανάλια (δεκαέξι μονοφωνικές εκδοχές)',
        _ => '$n κανάλια',
      }}${thisHub ? ' - αυτό το Inclusia' : ''}';
  @override
  String worksOnBoth(int n) => 'Και στις δύο κάρτες: δρομολογήσεις και για την κάρτα $n καναλιών';
  @override
  String get worksOnBothHelp => 'Ένα αρχείο για όποια θύρα USB (η έκδοση usbauto): το Inclusia παίζει τις δρομολογήσεις της κάρτας '
      'που έχει. Τα ονόματα, οι γλώσσες και όλα τα άλλα είναι κοινά.';
  @override
  String get multicastLegend => 'Multicast στα κινητά μέσω Wi-Fi';
  @override
  String group(int i) => 'Ομάδα για τη μετάδοση $i';
  @override
  String get phonesLegend => 'Μόνο για κινητά (όχι στο Auracast)';
  @override
  String get phonesHelp => 'Έως τέσσερις ακόμη εκδοχές που στέλνονται μόνο στα κινητά (multicast Wi-Fi και αντίγραφα), ποτέ στα ακουστικά '
      'ή στα βαρηκοΐας. Θέλουν κανάλι USB που δεν διαβάζει καμία μετάδοση: η διάταξη mono 8 βάζει τις μεταδόσεις στα USB 1..4 και αυτές '
      'στα USB 5..8. Το Show Player τις ονομάζει και τις ανοίγει για κάθε ταινία ανάμεσα στις ταινίες.';
  @override
  String phoneLegend(int i) => 'Ροή μόνο για κινητά $i';
  @override
  String get phoneKeptOff => 'Κλειστή, μένει στο αρχείο με το όνομά της.';
  @override
  String get phoneRemove => 'Αφαίρεση από το αρχείο';
  @override
  String phoneGroup(int i) => 'Ομάδα για τη ροή μόνο για κινητά $i';
  @override
  String get mono8Button => 'Διάταξη mono 8';
  @override
  String get mono8Tip => 'Οκτώ μονοφωνικές εκδοχές στην κάρτα 8 καναλιών: η μετάδοση N στο USB N, η ροή μόνο για κινητά N στο USB 4+N '
      '(η διάταξη USB «οκτώ μονοφωνικές εκδοχές» της προβολής)· τα ονόματα και οι ρυθμίσεις μένουν';
  @override
  String get mono8Done => 'Διάταξη mono 8: οι μεταδόσεις στα USB 1..4, οι ροές μόνο για κινητά στα USB 5..8. Ελέγξτε και αποθηκεύστε.';
  @override
  String get mono8Already => 'Αυτό το προφίλ δρομολογεί οκτώ μονοφωνικές εκδοχές (διάταξη mono 8).';
  @override
  String get phonesHelp16 => 'Έως δώδεκα ακόμη εκδοχές που στέλνονται μόνο στα κινητά (multicast Wi-Fi και αντίγραφα), ποτέ στα '
      'ακουστικά ή στα βαρηκοΐας: δεκαέξι εκδοχές συνολικά στην κάρτα 16 καναλιών. Η διάταξη mono 16 βάζει τις μεταδόσεις στα USB 1..4 '
      'και αυτές στα USB 5..16. Το Show Player ανοίγει για κάθε ταινία, ανάμεσα στις ταινίες, μόνο όσες έχει η ταινία.';
  @override
  String get mono16Button => 'Διάταξη mono 16';
  @override
  String get mono16Tip => 'Δεκαέξι μονοφωνικές εκδοχές στην κάρτα 16 καναλιών: η μετάδοση N στο USB N, η ροή μόνο για κινητά N στο '
      'USB 4+N· τα ονόματα και οι ρυθμίσεις μένουν';
  @override
  String get mono16Done => 'Διάταξη mono 16: οι μεταδόσεις στα USB 1..4, οι ροές μόνο για κινητά στα USB 5..16. Ελέγξτε και αποθηκεύστε.';
  // 0.54.0 (P24): the 16-channel layouts with the hall's own stereo pair
  @override
  String get hallSharedButton => 'Ζεύγος αίθουσας, κοινό';
  @override
  String get hallSharedTip => 'Το δικό της στερεοφωνικό ζεύγος της αίθουσας στα USB 1+2 (το Πρωτότυπο), κοινό: η μετάδοση 1 διαβάζει '
      'το ζεύγος ως μονοφωνική μίξη (η ροή της στα κινητά στερεοφωνικά), οι μεταδόσεις 2..4 στα USB 3..5, οι ροές μόνο για κινητά '
      '1..11 στα USB 6..16, η έξοδος γραμμής στα USB 1+2. Πριν από τη λειτουργία προβολής: εκείνη κρατά τις δρομολογήσεις.';
  @override
  String get hallSharedDone => 'Ζεύγος αίθουσας, κοινό: η έξοδος γραμμής και η μετάδοση 1 στα USB 1+2, οι μεταδόσεις 2..4 στα USB 3..5, '
      'οι ροές μόνο για κινητά στα USB 6..16. Ελέγξτε και αποθηκεύστε.';
  @override
  String get hallCopyButton => 'Ζεύγος αίθουσας με αντίγραφο';
  @override
  String get hallCopyTip => 'Το δικό της στερεοφωνικό ζεύγος της αίθουσας στα USB 1+2 (το Πρωτότυπο) και το μονοφωνικό του αντίγραφο '
      'στο USB 3 για τη μετάδοση 1· οι μεταδόσεις 2..4 στα USB 4..6, οι ροές μόνο για κινητά 1..10 στα USB 7..16, η έξοδος γραμμής '
      'στα USB 1+2. Πριν από τη λειτουργία προβολής: εκείνη κρατά τις δρομολογήσεις.';
  @override
  String get hallCopyDone => 'Ζεύγος αίθουσας με αντίγραφο: η έξοδος γραμμής στα USB 1+2, οι μεταδόσεις 1..4 στα USB 3..6, οι ροές μόνο '
      'για κινητά στα USB 7..16. Ελέγξτε και αποθηκεύστε.';
  @override
  String layoutAlready(String layout) => switch (layout) {
        'hall16' => 'Αυτό το προφίλ δρομολογεί το ζεύγος της αίθουσας, κοινό.',
        'hall16c' => 'Αυτό το προφίλ δρομολογεί το ζεύγος της αίθουσας με αντίγραφο.',
        _ => 'Αυτό το προφίλ δρομολογεί δεκαέξι μονοφωνικές εκδοχές (διάταξη mono 16).',
      };
  @override
  String get mono16Already => 'Αυτό το προφίλ δρομολογεί δεκαέξι μονοφωνικές εκδοχές (διάταξη mono 16).';
  @override
  String get planLegend => 'Ήχος στα κινητά και οθόνη αφής';
  @override
  String get hubEncodeMaxLabel => 'Ροές κινητών που κωδικοποιεί το ίδιο το Inclusia';
  @override
  String get hubEncodeMaxDefault => 'Η προεπιλογή του Inclusia';
  @override
  String get qualityLabel => 'Ποιότητα ήχου στα κινητά';
  @override
  String qualityChoice(int kbps) => kbps == 0 ? 'Αυτόματη (128, 96 ή 64 kbit/s ανάλογα με τις ροές)' : '$kbps kbit/s, κάθε ροή';
  @override
  String get uiLangLabel => 'Γλώσσα της οθόνης αφής';
  @override
  String get uiLangHelp => 'π.χ. ell, eng, pt-BR· κενό = η δική του Inclusia';
  @override
  String get planHelp => 'Το Inclusia κωδικοποιεί το ίδιο τις πρώτες ροές κινητών που στέλνει και ο κωδικοποιητής του φορητού του '
      'Show Player τις υπόλοιπες. Αυτόματη: 128 kbit/s έως 4 ροές, 96 έως 6, 64 πάνω από αυτές (ο φορητός πάντα 128). Το Show Player '
      'γράφει τη γλώσσα του φεστιβάλ ως γλώσσα της οθόνης αφής.';
  @override
  String get sap => 'Ανακοίνωση με SAP';
  @override
  String get doubleSend => 'Κάθε πακέτο δύο φορές';
  @override
  String broadcastLegend(int i) => 'Μετάδοση $i';
  @override
  String get bcName => 'Όνομα μετάδοσης (στη λίστα του κινητού)';
  @override
  String get bcNameHint => 'τα λατινικά γράμματα διαβάζονται καλύτερα στους δέκτες';
  @override
  String get language => 'Γλώσσα (ISO 639-3)';
  @override
  String langHelp(String code) => code.length == 3 ? (_langsEl[code] ?? code) : 'π.χ. eng, ell';
  static const _langsEl = {
    'eng': 'Αγγλικά', 'ell': 'Ελληνικά', 'fra': 'Γαλλικά', 'deu': 'Γερμανικά', 'ita': 'Ιταλικά', 'spa': 'Ισπανικά', //
    'tur': 'Τουρκικά', 'bul': 'Βουλγαρικά', 'rus': 'Ρωσικά', 'ukr': 'Ουκρανικά', 'ron': 'Ρουμανικά', 'srp': 'Σερβικά',
    'sqi': 'Αλβανικά', 'alb': 'Αλβανικά', 'ara': 'Αραβικά', 'zho': 'Κινεζικά', 'jpn': 'Ιαπωνικά', 'por': 'Πορτογαλικά',
    'nld': 'Ολλανδικά', 'pol': 'Πολωνικά', 'heb': 'Εβραϊκά', 'fas': 'Περσικά', 'urd': 'Ούρντου', 'hin': 'Χίντι',
  };
  @override
  String get programInfo => 'Πληροφορίες προγράμματος (Program info)';
  @override
  String get preset => 'Ποιότητα (preset)';
  @override
  String get rtn => 'Επαναμεταδόσεις (0 = του preset)';
  @override
  String get board => 'Πλακέτα';
  @override
  String get boardA => 'A (μονάδα πομπού 1)';
  @override
  String get boardB => 'B (μονάδα πομπού 2)';
  @override
  String get slotField => 'Θέση';
  @override
  String get slotL => '0 (L)';
  @override
  String get slotR => '1 (R)';
  @override
  String slotTdm(int n) => '$n (TDM)';
  @override
  String langsRewritten(String notes) =>
      'Γλώσσες γραμμένες ως ISO 639-3 (ο κωδικός του Auracast): $notes. Η αποθήκευση τις γράφει έτσι.';
  @override
  String usbChannelField(int card) => 'Κανάλι USB${card == 0 ? '' : ' (κάρτα $card καναλιών)'}';
  @override
  String mixedWith(int card) => 'Μονοφωνική μίξη με${card == 0 ? '' : ' (κάρτα $card καναλιών)'}';
  @override
  String get mixNone => 'καμία (μόνο του)';
  @override
  String get broadcastId => 'Broadcast ID';
  @override
  String get broadcastIdHelp => '0 = αυτόματα (από τη διεύθυνση της μονάδας πομπού)';
  @override
  String get broadcastIdBad => 'ένας αριθμός, ή δεκαεξαδικός ως 0x1A2B3C';
  @override
  String get encrypted => 'Κρυπτογραφημένη (οι δημόσιες προβολές μένουν ανοιχτές)';
  @override
  String get code => 'Κωδικός μετάδοσης (broadcast code)';
  @override
  String bytesOf(int n, int max) => '$n/$max bytes';
  @override
  String get wholeNumber => 'ένας ακέραιος αριθμός';

  // ---- Kit log ------------------------------------------------------------------------------------------

  @override
  String uptime(int ms) {
    final s = ms ~/ 1000;
    final d = s ~/ 86400;
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d > 0 ? '$d ημ. ' : ''}${two((s % 86400) ~/ 3600)}:${two((s % 3600) ~/ 60)}:${two(s % 60)}';
  }

  @override
  String logDownloadFailed(String reason) => 'Το ημερολόγιο δεν κατέβηκε: $reason';
  @override
  String get logNotAvailable => 'Το ημερολόγιο του Inclusia δεν είναι διαθέσιμο μέσα από αυτή τη σύνδεση (το καλώδιο του laptop δεν το '
      'μεταφέρει ακόμη).';
  @override
  String get warningsOnly => 'Μόνο προειδοποιήσεις και σφάλματα';
  @override
  String get downloadLog => 'Λήψη ημερολογίου';
  @override
  String get logPaused =>
      'Υπάρχει ταινία: το ημερολόγιο διαβάζεται όταν πατάτε Ανανέωση (τίποτα επιπλέον δεν πάει στο Inclusia κατά την ταινία).';
  @override
  String logLive(int s) => 'Διαβάζεται κάθε $s s όσο είναι ανοιχτό αυτό το πάνελ.';
  @override
  String get logSemantics => 'Ημερολόγιο του Inclusia, τα νεότερα πρώτα';
  @override
  String get logEmpty => 'Τίποτα ακόμη.';
  @override
  String get loadingLog => 'Ανάγνωση του ημερολογίου του Inclusia...';
  @override
  String get noLogChip => 'ΧΩΡΙΣ ΗΜΕΡΟΛΟΓΙΟ ΕΔΩ';
}
