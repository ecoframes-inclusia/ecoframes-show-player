// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The usability round's words in Greek (0.47.0, P13): every member of [UsText] overridden.
library;

import 'package:player_core/player_core.dart';

import '../workspace/layout.dart' show PanelId, PanelTabs;
import '../workspace/workspace.dart' show UserLevel;
import 'language_names.dart';
import 'usability_strings.dart';

class UsTextEl extends UsText {
  const UsTextEl();

  @override
  String names(List<String> n) => n.isEmpty ? '' : (n.length == 1 ? n.first : '${n.sublist(0, n.length - 1).join(', ')} και ${n.last}');

  @override
  String hhmm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  String? language(String code) => languageName(profileLang(code), el: true);
  @override
  String kind(VersionKind k) => switch (k) {
        VersionKind.audioDescription => 'ακουστική περιγραφή',
        VersionKind.clearDialogue => 'καθαρός διάλογος',
        VersionKind.kids => 'για παιδιά',
        VersionKind.original => 'πρωτότυπο',
        VersionKind.dubbed || VersionKind.unknown => '',
      };
  @override
  String versionLabel(String lang, VersionKind k, String heard) {
    final l = language(lang);
    if (l == null) return heard;
    final w = kind(k);
    return w.isEmpty ? l : '$l, $w';
  }

  @override
  String kindShort(VersionKind k) => switch (k) {
        VersionKind.audioDescription => 'ΑΠ',
        VersionKind.clearDialogue => 'καθαρός',
        VersionKind.kids => 'παιδικά',
        VersionKind.original => 'πρωτ.',
        VersionKind.dubbed || VersionKind.unknown => '',
      };
  @override
  String versionShort(String lang, VersionKind k, String heard) {
    final l = language(lang);
    if (l == null) return heard;
    final w = kindShort(k);
    return w.isEmpty ? l : '$l $w';
  }

  @override
  String heardAs(String name, String info) => 'Κινητά και ακουστικά δείχνουν: $name${info.isEmpty || info == name ? '' : ' ($info)'}';

  @override
  String get workspacesLabel => 'Χώροι εργασίας';
  @override
  String workspaceTip(String name, String key) => 'Ο χώρος εργασίας $name ($key)';
  @override
  String get workspaceChangedTip => 'Αλλαγμένος από την προεπιλογή του (Πάνελ: Επαναφορά αυτού του χώρου).';
  @override
  String workspaceTabSemantics(String name, int i, int n, {required bool changed}) =>
      'Χώρος εργασίας $name, καρτέλα $i από $n${changed ? ', αλλαγμένος από την προεπιλογή του' : ''}';
  @override
  String get panelsButton => 'Πάνελ';
  @override
  String get panelsTip => 'Όλα τα πάνελ ανά δουλειά: ανοίξτε ή κλείστε ένα, βρείτε ένα, επαναφέρετε αυτόν τον χώρο.';
  @override
  String get panelsSearch => 'Εύρεση πάνελ';
  @override
  String get panelsNone => 'Κανένα πάνελ δεν ταιριάζει.';
  @override
  String get groupShow => 'Η προβολή';
  @override
  String get groupGuests => 'Ήχος στους θεατές';
  @override
  String get groupPreparing => 'Προετοιμασία';
  @override
  String get groupTechnician => 'Τεχνικός';
  @override
  String panelPurpose(PanelId p, String? tab) => switch ((p, tab)) {
        (PanelId.playlist, _) => 'Οι ταινίες και τα στοιχεία της προβολής, με τη σειρά',
        (PanelId.nowPlaying, _) => 'Τι παίζει τώρα, πού βρίσκεται, τι ακολουθεί',
        (PanelId.timecode, _) => 'Ο μεγάλος χρονοκώδικας και ο χρόνος που μένει',
        (PanelId.kit, _) => 'Inclusia: αν όλα είναι στον αέρα, ποιος ακούει, τι να κάνω',
        (PanelId.subtitles, _) => 'Οι υπότιτλοι της ταινίας: ναι ή όχι, νωρίτερα ή αργότερα',
        (PanelId.cues, _) => 'Υπενθυμίσεις και cues στη διάρκεια της ταινίας',
        (PanelId.logs, PanelTabs.kitLog) => 'Το αρχείο του ίδιου του Inclusia',
        (PanelId.logs, _) => 'Τι έγινε σήμερα (το αρχείο προβολής)',
        (PanelId.checks, _) => 'Οι έλεγχοι πριν την προβολή: τι μένει πριν τις πόρτες',
        (PanelId.preview, _) => 'Η οθόνη ελέγχου και η προεπισκόπηση μιας ταινίας',
        (PanelId.edit, _) => 'Οι ρυθμίσεις του επιλεγμένου στοιχείου',
        (PanelId.projector, _) => 'Ο προβολέας: τροφοδοσία, σίγαση εικόνας, είσοδος',
        (PanelId.patterns, _) => 'Εικόνες ελέγχου στον προβολέα και ο έλεγχος ήχου',
        (PanelId.music, _) => 'Ραδιόφωνο και μουσική πριν την προβολή και στο διάλειμμα',
        (PanelId.announcements, _) => 'Οι ηχογραφημένες ανακοινώσεις του φεστιβάλ',
        (PanelId.broadcasts, _) => 'Auracast: οι πλακέτες και οι γλώσσες στα ακουστικά',
        (PanelId.routing, _) => 'Ποιο κανάλι USB παίζει κάθε εκπομπή',
        (PanelId.transmitters, _) => 'Οι λεπτομέρειες των πλακετών Auracast',
        (PanelId.kitSetup, PanelTabs.profiles) => 'Τα προφίλ του Inclusia',
        (PanelId.kitSetup, _) => 'Τα εργαλεία του Inclusia',
      };
  @override
  String panelRowSemantics(String name, String what, {required bool on, String? key}) =>
      '$name: $what. ${on ? 'Ανοιχτό' : 'Κλειστό'}${key == null ? '' : ', πλήκτρο $key'}';
  @override
  String workspaceAsBuilt(String name) => 'Ο χώρος $name είναι όπως φτιάχτηκε.';
  @override
  String workspaceChanges(List<String> c) => 'Αλλαγές: ${c.length > 5 ? '${c.take(5).join(', ')} και ${c.length - 5} ακόμη' : c.join(', ')}';
  @override
  String resetWorkspace(String name) => 'Επαναφορά του χώρου $name';
  @override
  String panelMoved(String p) => '$p: μετακινήθηκε';
  @override
  String panelShown(String p) => '$p: εμφανίζεται';
  @override
  String panelHidden(String p) => '$p: κρύφτηκε';
  @override
  String panelCollapsed(String p) => '$p: μαζεύτηκε';
  @override
  String panelOpened(String p) => '$p: άνοιξε';
  @override
  String get panelSizes => 'τα μεγέθη';

  @override
  String level(UserLevel l) => switch (l) { UserLevel.operator => 'Χειριστής', UserLevel.technician => 'Τεχνικός' };
  @override
  String get levelHeading => 'Επίπεδο χρήστη';
  @override
  String get levelHint => 'Ένα επίπεδο για όλα τα πάνελ αυτού του φορητού. Το αλλάζει όποιος θέλει (χωρίς PIN). Η '
      'λειτουργία προβολής κλειδώνει ακόμη τα πάντα κατά την ταινία.';
  @override
  String levelDescription(UserLevel l) => switch (l) {
        UserLevel.operator => 'Χειριστής: απλές λέξεις και εικονίδια· τρέχει και επεξεργάζεται την προβολή (σειρά, '
            'υπότιτλοι, χρόνοι). Χωρίς ρύθμιση του Inclusia, δρομολόγηση, χρόνο συγχρονισμού ή Firmware.',
        UserLevel.technician => 'Τεχνικός: οι κωδικοί και οι αριθμοί (κανάλια USB, θέσεις, presets, CPU, χρόνος '
            'αέρα) και όλα τα υπόλοιπα: ρύθμιση του Inclusia, προφίλ, δρομολόγηση, χρόνος συγχρονισμού, Διακοπή '
            'εκπομπών, αρχεία καταγραφής και εργαλεία.',
      };
  @override
  String levelTip(UserLevel l) => 'Επίπεδο χρήστη: ${level(l)}. Κλικ για αλλαγή στις Ρυθμίσεις > Εσείς και αυτός ο φορητός.';
  @override
  String get techOnly => 'Για το επίπεδο Τεχνικός';
  @override
  String get techOnlyHint => 'Αλλάξτε το επίπεδο χρήστη στις Ρυθμίσεις > Εσείς και αυτός ο φορητός (χωρίς PIN).';
  @override
  String get openSettings => 'Άνοιγμα Ρυθμίσεων';
  @override
  String levelLogged(UserLevel l) => 'Επίπεδο χρήστη: ${level(l)}';
  @override
  String get refusedOperator => 'Για το επίπεδο Τεχνικός: αλλάξτε το επίπεδο χρήστη στις Ρυθμίσεις > Εσείς και αυτός ο φορητός.';

  @override
  String allGood(int langs, int? phones) => 'Όλα καλά: ${langs == 1 ? 'παίζει 1 γλώσσα' : 'παίζουν $langs γλώσσες'}'
      '${phones == null ? '' : ', ${phones == 1 ? 'ακούει 1 κινητό' : 'ακούν $phones κινητά'}'}';
  @override
  String problems(int n) => n == 1 ? '1 πρόβλημα' : '$n προβλήματα';
  @override
  String get whatToDo => 'Τι να κάνω';
  @override
  String get readyForDoors => 'Έτοιμοι για τις πόρτες';
  @override
  String leftBeforeDoors(int n) => n == 1 ? 'Μένει 1 πριν τις πόρτες' : 'Μένουν $n πριν τις πόρτες';
  @override
  String get notReady => 'Όχι έτοιμοι ακόμη';
  @override
  String get checksNotRun => 'Οι έλεγχοι δεν έτρεξαν ακόμη';
  @override
  String get offlineVerdict => 'Καμία απάντηση από το Inclusia';
  @override
  String recovered(String what, DateTime at) => 'αποκαταστάθηκε στις ${hhmm(at)}: $what';
  @override
  String get historyHeading => 'Αποκαταστάθηκαν σήμερα';
  @override
  String get historyNone => 'Τίποτα ακόμη.';
  @override
  String since(DateTime t) => 'από τις ${hhmm(t)}';

  @override
  String checkStatusTip(CheckStatus st) => switch (st) {
        CheckStatus.pass => 'Πέρασε: τίποτα να γίνει.',
        CheckStatus.warn => 'Αξίζει μια ματιά πριν τις πόρτες· η προβολή μπορεί να γίνει.',
        CheckStatus.fail => 'Διορθώστε το πριν τις πόρτες.',
        CheckStatus.info => 'Δεν ελέγχεται εδώ: ελέγξτε το με το χέρι.',
      };
  @override
  String get checksChipTip => 'Μία απάντηση για τις πόρτες: οι έλεγχοι πριν την προβολή και το Inclusia τώρα (ό,τι λέει και '
      'το πάνελ Inclusia). Κλικ για τη λίστα (C).';
  @override
  String get inclusiaNow => 'Inclusia τώρα';

  @override
  String alarms(int n) => n == 0 ? 'Καμία ειδοποίηση' : (n == 1 ? '1 ειδοποίηση' : '$n ειδοποιήσεις');
  @override
  String get alarmsTip => 'Προβλήματα που κράτησαν 3 s ή περισσότερο. Κλικ για το καθένα με το τι να κάνετε, και ό,τι '
      'αποκαταστάθηκε.';
  @override
  String get alarmsHeading => 'Ειδοποιήσεις';
  @override
  String get close => 'Κλείσιμο';

  @override
  String get auracastLabel => 'Ακουστικά';
  @override
  String get wifiLabel => 'Κινητά';
  @override
  String get speakerLabel => 'Ηχείο';
  @override
  String get usbLabel => 'Ήχος ταινίας';
  @override
  String get auracastLabelTech => 'Auracast';
  @override
  String get wifiLabelTech => 'Wi-Fi';
  @override
  String get speakerLabelTech => 'Ηχείο';
  @override
  String get usbLabelTech => 'Κάρτα USB';

  @override
  String auracastOp(AuracastLine a) {
    if (a.boards.isEmpty) return 'καμία πλακέτα Auracast';
    final bad = [for (final b in a.boards) if (b.fitted && !b.linkUp) b.board];
    return '${a.onAir} από ${a.enabled} στον αέρα'
        '${bad.isEmpty ? (a.boards.length == 1 ? ' · πλακέτα συνδεδεμένη' : ' · πλακέτες συνδεδεμένες') : ' · η πλακέτα ${bad.join(', ')} δεν συνδέεται'}';
  }

  @override
  String auracastTech(AuracastLine a) => [
        '${a.onAir}/${a.enabled} στον αέρα',
        for (final b in a.boards) '${b.board} ${!b.fitted ? 'δεν υπάρχει' : (b.linkUp ? (b.firmwareMismatch ? 'ενημέρωση Firmware' : 'σύνδεση ok') : 'χωρίς σύνδεση')}',
        if (a.delayMs != null) a.delayMs == 0 ? 'T ανενεργό' : 'T ${a.delayMs} ms',
        if (a.path != null) 'διαδρομή ${(a.path!.latencyUs / 1000).round()} ms (${a.path!.source})',
      ].join(' · ');

  @override
  String wifiOp(WifiLine w) {
    if (!w.present) return 'καμία ροή κινητών';
    if (w.present && !w.running) return 'δεν στέλνει στα κινητά';
    return [
      if (w.phones != null) 'ακούν ${w.phones}' else 'στέλνει',
      if (w.full) 'γεμάτο',
      if (w.airOver) 'το Wi-Fi είναι πολύ φορτωμένο',
      if (w.card != null && w.card!.lost) 'χάθηκε η κάρτα κωδικοποιητή',
    ].join(' · ');
  }

  @override
  String wifiTech(WifiLine w) {
    if (!w.present) return 'χωρίς multicast';
    return [
      if (w.phones != null) 'κινητά ${w.phones}${w.cap == null ? '' : '/${w.cap}'}',
      if (!w.ethUp) 'Ethernet εκτός',
      if (w.airPermille != null) 'χρόνος αέρα ${(w.airPermille! / 10).round()} %${w.airOver ? ' OVER' : ''}',
      if (w.card case final c?) 'κάρτα ${c.state}${c.up ? ', φόρτος ${(c.loadPermille / 10).round()} %' : ''}, ${c.losses} ${c.losses == 1 ? 'απώλεια' : 'απώλειες'}',
    ].join(' · ');
  }

  @override
  String stereoSentMono(List<String> names) => '${names.join(', ')}: στο πλάνο στερεοφωνικά, στέλνονται τώρα μονοφωνικά (οι δύο πλευρές μαζί)';

  @override
  String speakerOp(SpeakerLine s) => s.off
      ? 'σβηστό'
      : 'παίζει ${s.plays.isEmpty ? 'ένα κανάλι χωρίς γλώσσα' : s.plays}${s.volume == null ? '' : ', ένταση ${s.volume} %'}';
  @override
  String speakerTech(SpeakerLine s) => s.off
      ? 'σβηστό'
      : '${s.broadcast > 0 ? 'εκπομπή ${s.broadcast}' : 'USB ${s.channel + 1}'}${s.plays.isEmpty ? '' : ' (${s.plays})'}'
          '${s.volume == null ? '' : ' · ένταση ${s.volume}'}${s.ready ? '' : ' · όχι έτοιμο'}';

  @override
  String usbOp(UsbLine u) => u.streaming ? 'από τον φορητό, ${u.channels} κανάλια' : 'κανένας ήχος από τον φορητό';
  @override
  String usbTech(UsbLine u) => '${u.channels} κανάλια · ${u.state.isEmpty ? '-' : u.state} · ${u.underruns} διακοπές';

  @override
  String get auracastTip => 'Auracast: τα ακουστικά και τα ηχεία Auracast. Πόσες από τις ενεργές γλώσσες είναι στον αέρα, '
      'οι πλακέτες και η σύνδεσή τους, η καθυστέρηση συγχρονισμού T και η μετρημένη διαδρομή. Τα ακουστικά δεν αναφέρουν '
      'ποτέ: κανείς δεν μπορεί να τα μετρήσει.';
  @override
  String get wifiTip => 'Κινητά στο Wi-Fi της αίθουσας (EcoFrames Listen): πόσα ακούν, πόσο φορτωμένο είναι το Wi-Fi '
      '(OVER: ανεβάστε τον ρυθμό multicast του σημείου πρόσβασης) και η κάρτα κωδικοποιητή (φόρτος, απώλειες).';
  @override
  String get speakerTip => 'Το ηχείο του Inclusia: τι παίζει και η έντασή του (αργότερα: οι αναλογικές έξοδοι).';
  @override
  String get usbTip => 'Ο ήχος της ταινίας από τον φορητό μέσω USB: τα κανάλια, αν παίζει, και οι διακοπές (κενά).';

  @override
  String get noLanguage => 'αχρησιμοποίητο';
  @override
  String usb(int ch) => 'USB ${ch + 1}';
  @override
  String auracastState(AuracastState s) => switch (s) {
        AuracastState.onAir => 'στον αέρα',
        AuracastState.starting => 'ξεκινά',
        AuracastState.noLink => 'χωρίς σύνδεση',
        AuracastState.error => 'σφάλμα',
        AuracastState.off => 'ανενεργό',
      };
  @override
  String wifiState(WifiState s) => switch (s) {
        WifiState.onAir => 'στον αέρα',
        WifiState.waiting => 'σε αναμονή',
        WifiState.stopped => 'σταμάτησε',
        WifiState.quiet => 'σιωπή',
        WifiState.off => 'ανενεργό',
      };
  @override
  String auracastChipTip(AuracastRoute a) => 'Ακουστικά (Auracast) ${a.code}: πλακέτα ${a.board}, θέση ${a.slot + 1}: '
      '${auracastState(a.state)}. Τα ακουστικά δεν αναφέρουν ποτέ, άρα δεν υπάρχει μέτρηση.';
  @override
  String wifiChipTip(WifiRoute w) => 'Κινητά (Wi-Fi), ροή ${w.stream}: ${wifiState(w.state)}'
      '${w.phones == null ? '' : ', ${w.phones} ${w.phones == 1 ? 'κινητό' : 'κινητά'} τώρα'}'
      '${switch (w.state) {
        WifiState.waiting => '. Το Inclusia την επαναφέρει μόνο του μόλις μπορεί (μετά από απώλεια της κάρτας κωδικοποιητή, μία-μία).',
        WifiState.stopped => '. Σταμάτησε όταν χάθηκε η κάρτα κωδικοποιητή· επιστρέφει με την κάρτα ή με την επόμενη ταινία.',
        WifiState.quiet => '. Ο φορητός δεν στέλνει τίποτα γι\' αυτήν.',
        _ => '.',
      }}';
  @override
  String get speakerChipTip => 'Το ηχείο του Inclusia παίζει αυτό.';
  @override
  String silentFor(int s) => 'σιωπή $s s';
  @override
  String get clip => 'CLIP';

  @override
  String get stereoWord => 'Στερεοφ.';
  @override
  String get monoWord => 'Μονοφ.';
  @override
  String stereoTip(VersionRow r) => r.sentMono
      ? stereoSentMono([r.heard.isEmpty ? r.name : r.heard])
      : 'Στερεοφωνικό: το αριστερό και το δεξί μένουν χωριστά ως τα κινητά. Οι δύο μπάρες είναι το αριστερό (πάνω) και το δεξί.';
  @override
  String monoTip(VersionRow r) => r.pair ? 'Μονοφωνικό: το Inclusia μιξάρει αυτά τα δύο κανάλια USB σε ένα. Η μπάρα είναι το δυνατότερο από τα δύο.' : 'Μονοφωνικό: ένα κανάλι USB.';
  @override
  String roleTag(String role, VersionKind k) => switch (role) {
        'ad' => 'AD',
        'hoh' => 'HOH',
        'kids' => 'παιδικά',
        'original' => 'πρωτότυπο',
        'dub' => 'μεταγλ.',
        'easy' => 'εύκολο',
        'commentary' => 'σχόλια',
        'spoken' => 'ομιλία',
        _ => switch (k) {
            VersionKind.audioDescription => 'AD',
            VersionKind.clearDialogue => 'HOH',
            VersionKind.kids => 'παιδικά',
            VersionKind.original => 'πρωτότυπο',
            VersionKind.dubbed => 'μεταγλ.',
            VersionKind.unknown => '',
          },
      };
  @override
  String roleTip(String tag) => switch (tag) {
        'AD' => 'Ακουστική περιγραφή: η μίξη της ταινίας με την περιγραφή.',
        'HOH' => 'Καθαρός διάλογος για βαρήκοους.',
        _ => 'Τι είναι αυτή η εκδοχή: $tag.',
      };
  @override
  String notUsedLine(List<int> channels) => 'Αχρησιμοποίητα: ${usbRanges(channels)}';
  @override
  String get noVersions => 'Καμία εκδοχή δεν παίζει ακόμη από τον φορητό.';
  @override
  String listenLeftOnly(int ch) => 'Το ηχείο παίρνει ένα κανάλι: έτσι παίζει η αριστερή πλευρά της εκδοχής (${usb(ch)}).';
  @override
  String lineOutChipTip(LineOutRoute l) => l.error
      ? 'Η έξοδος γραμμής δεν απαντά: σιωπή στη γραμμή. Ελέγξτε την πλακέτα της.'
      : 'Η έξοδος γραμμής παίζει αυτό${l.mono ? ' μονοφωνικά' : ' στερεοφωνικά'}${l.level ? ', ${l.levelDb} dB' : ''}${l.muted ? ', σε σίγαση' : ''}.'
          '${l.words.isEmpty ? '' : '\nInclusia: ${l.words}'}';
  @override
  String lineOutChip(LineOutRoute l) => l.error ? 'σφάλμα' : (l.muted ? 'σίγαση' : (l.level && l.levelDb != 0 ? '${l.levelDb}' : ''));
  @override
  String get hallRow => 'Ηχεία αίθουσας';
  @override
  String get hallRowStereo => 'Αίθουσα: το Πρωτότυπο στερεοφωνικά';
  @override
  String hallRowOf(VersionRow r) => r.stereo ? hallRowStereo : hallRow;
  @override
  String lineOutLine(SpeakerLine s) {
    final l = s.lineOut!;
    return switch (l.state) {
      'off' => 'έξοδος γραμμής σβηστή',
      'error' => 'έξοδος γραμμής: η πλακέτα δεν απαντά',
      _ when l.usb => 'έξοδος γραμμής: ${l.chR < 0 ? 'USB ${l.ch + 1}' : 'USB ${l.ch + 1}+${l.chR + 1}'}${l.mono ? ' (μονοφωνικά)' : ' στερεοφωνικά'}'
          '${s.lineOutLevel && l.levelDb != 0 ? ', ${l.levelDb} dB' : ''}${l.muted ? ', σε σίγαση' : ''}',
      _ => 'έξοδος γραμμής: ${s.lineOutPlays.isEmpty ? (l.ch < 0 ? 'ενεργή' : (l.chR < 0 ? 'USB ${l.ch + 1}' : 'USB ${l.ch + 1}+${l.chR + 1}')) : s.lineOutPlays}'
          '${l.mono ? ' (μονοφωνικά)' : ' (στερεοφωνικά)'}${s.lineOutLevel ? ', ${l.levelDb} dB' : ''}${l.muted ? ', σε σίγαση' : ''}',
    };
  }

  @override
  String get captionsLabel => 'Κείμενα';
  @override
  String get captionsTip => 'Τα κείμενα υποτίτλων και ακουστικής περιγραφής που παίρνουν τώρα τα κινητά από το Inclusia, ανά είδος '
      'και γλώσσα, για την ταινία που παίζει. Κλικ για όλη τη γραμμή.';
  @override
  String captionKind(String kind) => switch (kind) {
        'ad' => 'Κείμενο AD',
        'live' => 'Ζωντανά',
        _ => 'Υπότιτλοι',
      };
  @override
  String captionsLine(CaptionsLine c) => c.onAir.isEmpty
      ? '${c.stored} ${c.stored == 1 ? 'λίστα' : 'λίστες'} στο Inclusia, καμία στα κινητά τώρα'
      : super.captionsLine(c);
  @override
  String rowSemantics(VersionRow r, {required bool tech}) => [
        r.name.isEmpty ? '${rowUsb(r)}: ${r.hall ? hallRowOf(r) : noLanguage}' : (tech ? '${rowUsb(r)}: ${r.name}' : r.name),
        if (r.stereo) r.sentMono ? 'στο πλάνο στερεοφωνικά, στέλνεται τώρα μονοφωνικά' : 'στερεοφωνικά',
        for (final a in r.auracast) 'ακουστικά ${tech ? '${a.code} ' : ''}${auracastState(a.state)}',
        for (final w in r.wifi) 'κινητά ${wifiState(w.state)}${w.phones == null ? '' : ', ακούν ${w.phones}'}',
        if (r.speaker) 'στο ηχείο',
        if (r.lineOut != null) 'στην έξοδο γραμμής',
        if (r.clipping) 'πολύ δυνατά',
      ].join(', ');
  @override
  String get detailsHeard => 'Κινητά και ακουστικά δείχνουν';
  @override
  String get rowTip => 'Κλικ για να ακολουθήσετε τη γλώσσα από την ταινία ως τους θεατές: κάθε βήμα, τι δεν πάει καλά, τι να πείτε σε έναν θεατή.';

  @override
  String rowDetailsTitle(VersionRow r) => r.name.isEmpty ? rowUsb(r) : '${r.name} (${rowUsb(r)})';
  @override
  String get detailsLanguage => 'Γλώσσα';
  @override
  String get detailsHeadphones => 'Ακουστικά (Auracast)';
  @override
  String get detailsPhones => 'Κινητά (Wi-Fi)';
  @override
  String get detailsSpeaker => 'Ηχείο';
  @override
  String get detailsNone => 'κανένα';
  @override
  String detailsAuracast(AuracastRoute a) => '${a.name}: ${a.code} (πλακέτα ${a.board}, θέση ${a.slot + 1}), ${auracastState(a.state)}'
      '${a.preset.isEmpty ? '' : ', ${presetName(a.preset)}'}';
  @override
  String get detailsNoCount => 'Τα ακουστικά δεν αναφέρουν ποτέ: το Inclusia δεν μπορεί να τα μετρήσει.';
  @override
  String detailsWifi(WifiRoute w) => '${w.name}: ροή ${w.stream}, ${wifiState(w.state)}'
      '${w.phones == null ? '' : ', ακούν ${w.phones}'}${w.source == null ? '' : ', κωδικοποίηση: ${sourceName(w.source!)}'}';
  @override
  String sourceName(StreamSource s) => switch (s) {
        StreamSource.hub => 'Inclusia',
        StreamSource.encoder => 'κάρτα κωδικοποιητή',
        StreamSource.laptop => 'φορητός',
        StreamSource.none => 'τίποτα (σιωπή)',
        StreamSource.off => 'τίποτα (ανενεργό)',
      };
  @override
  String get detailsOnSpeaker => 'Το ηχείο του Inclusia το παίζει.';
  @override
  String get listen => 'Ακρόαση στο ηχείο';
  @override
  String get listenShowMode => 'Όχι σε λειτουργία προβολής';

  @override
  String troubleWhat(Trouble t, {String hub = ''}) => switch (t.kind) {
        TroubleKind.kitOffline => 'Καμία απάντηση από το Inclusia: βλέπετε την τελευταία εικόνα.',
        TroubleKind.boardNoLink => '${names(t.names)}: ${t.names.length == 1 ? 'δεν φτάνει' : 'δεν φτάνουν'} στα ακουστικά· η πλακέτα ${t.board} δεν έχει σύνδεση.',
        TroubleKind.firmware => 'Το Firmware της πλακέτας ${t.board} δεν ταιριάζει με του Inclusia.',
        TroubleKind.clip => '${names(t.names)}: πολύ δυνατά (CLIP)· οι θεατές ακούν παραμόρφωση.',
        TroubleKind.silent => '${names(t.names)}: κανένας ήχος εδώ και ${t.seconds} s.',
        TroubleKind.phonesFull => 'Τα κινητά γέμισαν: ${t.count} από ${t.cap}· νέα κινητά δεν μπαίνουν.',
        TroubleKind.airOver => 'Το Wi-Fi είναι πολύ φορτωμένο για τις ροές κινητών (χρόνος αέρα ${(t.count / 10).round()} %).',
        TroubleKind.encoderLost => 'Χάθηκε η κάρτα κωδικοποιητή'
            '${t.stopped.isEmpty ? '' : ': ${names(t.stopped)} σταμάτησαν στα κινητά'}'
            '${t.waiting.isEmpty ? '' : '· ${names(t.waiting)} ${t.waiting.length == 1 ? 'περιμένει' : 'περιμένουν'} να επιστρέψουν'}.',
        TroubleKind.wifiQuiet => '${names(t.names)}: σιωπή στα κινητά· ο φορητός δεν στέλνει τίποτα.',
        TroubleKind.ethDown => 'Το καλώδιο δικτύου των ροών κινητών είναι εκτός (Ethernet εκτός).',
        TroubleKind.usbIdle => 'Το Inclusia δεν ακούει ήχο από τον φορητό.',
        TroubleKind.hubAlarm => hub,
      };

  @override
  String troubleTodo(Trouble t) => switch (t.kind) {
        TroubleKind.kitOffline => 'Ελέγξτε την τροφοδοσία του Inclusia και το καλώδιο δικτύου προς τον φορητό. Η ταινία συνεχίζει.',
        TroubleKind.boardNoLink => 'Ελέγξτε το καλώδιο και την τροφοδοσία της πλακέτας ${t.board}.'
            '${t.fine.isEmpty ? '' : ' ${names(t.fine)}: ${t.fine.length == 1 ? 'είναι εντάξει' : 'είναι εντάξει'}.'} Τα κινητά έχουν ακόμη όλες τις γλώσσες.',
        TroubleKind.firmware => 'Τεχνικός, μεταξύ ταινιών: ενημερώστε το Firmware της πλακέτας ${t.board} (Ρύθμιση Inclusia > Εργαλεία).',
        TroubleKind.clip => 'Χαμηλώστε τη στάθμη αυτής της γλώσσας: τον ήχο της ταινίας (Επιθεωρητής > Ήχος) ή τη στάθμη της αίθουσας.',
        TroubleKind.silent => 'Ελέγξτε ότι η ταινία έχει αυτή τη γλώσσα εδώ. Αν η ταινία είναι ήσυχη τώρα, τίποτα.',
        TroubleKind.phonesFull => 'Δώστε ακουστικά στους επόμενους θεατές. Τεχνικός: το όριο του Inclusia είναι στο control.ini.',
        TroubleKind.airOver => 'Ανεβάστε τον ρυθμό multicast του σημείου πρόσβασης (24 Mbit/s ή περισσότερο), ή στείλτε λιγότερες γλώσσες στα κινητά.',
        TroubleKind.encoderLost => 'Ελέγξτε το καλώδιο και την τροφοδοσία της κάρτας κωδικοποιητή. Το Inclusia παίρνει πίσω λίγες '
            'ροές κινητών, μία-μία. Τα ακουστικά δεν επηρεάζονται.',
        TroubleKind.wifiQuiet => 'Ελέγξτε τον κωδικοποιητή του φορητού (Ρυθμίσεις > Inclusia). Τεχνικός: το αρχείο του Inclusia λέει γιατί.',
        TroubleKind.ethDown => 'Ελέγξτε το καλώδιο δικτύου από το Inclusia προς το σημείο πρόσβασης Wi-Fi.',
        TroubleKind.usbIdle => 'Ελέγξτε το καλώδιο USB προς το Inclusia και ότι η ταινία παίζει προς το Inclusia (Ρυθμίσεις > Ήχος).',
        TroubleKind.hubAlarm => 'Τεχνικός: δείτε το πάνελ Auracast και το αρχείο του Inclusia.',
      };

  @override
  String? confirmYesFor(PlayerAction a) => switch (a) {
        PlayerAction.playPause => 'Παύση της ταινίας',
        PlayerAction.stopToBlack => 'Διακοπή της ταινίας',
        PlayerAction.holding => 'Εικόνα αναμονής',
        PlayerAction.next => 'Επόμενο στοιχείο',
        PlayerAction.cueSelected => 'Το επιλεγμένο στοιχείο',
        PlayerAction.jumpOut10 || PlayerAction.jumpOut20 || PlayerAction.jumpOut30 => 'Μετακίνηση της ταινίας',
        _ => null,
      };
  @override
  String get keepPlaying => 'Να συνεχίσει';
  @override
  String? confirmWhat(PlayerAction a, PlayerState st) {
    final film = st.item?.title ?? '';
    final at = formatClock(st.position);
    final stops = film.isEmpty ? 'Η ταινία σταματά στο $at.' : 'Το «$film» σταματά στο $at.';
    return switch (a) {
      PlayerAction.stopToBlack => '$stops Ο προβολέας μαυρίζει και οι θεατές δεν ακούν τίποτα μέχρι την επόμενη ταινία.',
      PlayerAction.holding => '$stops Δείχνει η εικόνα αναμονής· οι θεατές δεν ακούν τίποτα μέχρι την επόμενη ταινία.',
      PlayerAction.next => '$stops Το επόμενο στοιχείο ετοιμάζεται στον προβολέα.',
      PlayerAction.cueSelected => '$stops Το επιλεγμένο στοιχείο ετοιμάζεται στον προβολέα.',
      _ => null,
    };
  }

  @override
  String get pictureOnProjector => 'Εικόνα στον προβολέα';
  @override
  String get pictureInWindow => 'Εικόνα σε παράθυρο';
  @override
  String get soundToInclusia => 'Ήχος στο Inclusia';
  @override
  String get soundToHall => 'Ήχος στην αίθουσα';
  @override
  String get soundToLaptop => 'Ήχος σε αυτόν τον φορητό';
  @override
  String get noSound => 'Χωρίς ήχο';
  @override
  String filmEnds(String hhmm) => 'η ταινία τελειώνει $hhmm';
  @override
  String toFix(int n) => '$n για διόρθωση';
  @override
  String lockTip(bool locked) => locked
      ? 'ΕΞΟΔΟΣ ΚΛΕΙΔΩΜΕΝΗ: μια ταινία είναι στον προβολέα· ο προβολέας και οι έξοδοι ήχου δεν αλλάζουν μέχρι να τελειώσει.'
      : 'Έξοδος ελεύθερη: καμία ταινία δεν κρατά τον προβολέα ή τις εξόδους ήχου.';
  @override
  String get clockTip => 'Ώρα Αθήνας: το ρολόι του προγράμματος, όποια ζώνη ώρας κι αν έχει ο φορητός.';
  @override
  String timecodeSemantics(String tc, String remaining) => 'Χρονοκώδικας $tc, $remaining';
  @override
  String get subHidden => 'ΚΡΥΦΟΙ';
  @override
  String get subHiddenTip => 'Ενεργοί, αλλά κρυφοί όσο είναι ενεργό το BLACKOUT: επιστρέφουν με την εικόνα.';
  @override
  String get monitorStoppedItself => 'ΟΧΙ !';
  @override
  String get engineReady => 'Ο player είναι έτοιμος';
  @override
  String get engineProblem => 'Ο player δεν είναι έτοιμος';
  @override
  String get layoutTip => 'Η διάταξη των πάνελ (μενού Χώρος εργασίας, Alt+1..5).';
  @override
  String get showTitleTip => 'Ο τίτλος του αρχείου προβολής (Ρυθμίσεις > Εσείς και αυτός ο φορητός).';
  @override
  String get venueTip => 'Η αίθουσα όπου παίζει αυτή η προβολή (Ρυθμίσεις > Αίθουσες).';
  @override
  String get engineTip => 'Ο player της ταινίας (mpv): έτοιμος, ξεκινά, ή τι δεν πάει καλά.';
  @override
  String get removeCaptionsTitle => 'Αφαίρεση των υποτίτλων από το Inclusia;';
  @override
  String get removeCaptionsBody => 'Όλες οι λίστες υποτίτλων φεύγουν από το Inclusia: τα κινητά δεν δείχνουν υπότιτλους μέχρι να σταλούν ξανά.';
  @override
  String get removeCaptionsYes => 'Αφαίρεση';

  @override
  String get projectorStateTip => 'Τι δείχνει τώρα ο προβολέας: την ταινία, την εικόνα αναμονής, μαύρο (BLACKOUT ή '
      'διακοπή), ή εικόνα ελέγχου.';
  @override
  String get startStatusTip => 'Η επόμενη ώρα έναρξης: σε αναμονή, έτοιμη (η ταινία περιμένει σε παύση πίσω από την '
      'εικόνα αναμονής), χάθηκε, ή ξεκίνησε.';
  @override
  String get intermissionChipTip => 'Διάλειμμα σε εξέλιξη (προγραμματισμένο, ή απρογραμμάτιστο: Διάλειμμα τώρα)· η '
      'ώρα λέει πότε συνεχίζει η ταινία.';
  @override
  String get cueKindTip => 'Το είδος της εντολής (φώτα, ήχος, εντολή δικτύου, σημείωση)· το ! σημαίνει ότι αυτός ο '
      'φορητός δεν μπορεί να τη στείλει.';
  @override
  String get promptsTip => 'Υπενθυμίσεις που σας περιμένουν: διαβάστε τες, μετά πατήστε D (έγινε).';
  @override
  String get musicChipTip => 'Πού παίζει τώρα η μουσική: στην αίθουσα (το ηχείο του Inclusia) ή μόνο σε αυτόν τον φορητό.';
  @override
  String get announceChipTip => 'Παίζει μια ανακοίνωση: κάθε γλώσσα στη δική της εκπομπή, η μουσική χαμηλότερα.';
  @override
  String get patternsChipTip => 'Εικόνα ελέγχου στον προβολέα: το κοινό τη βλέπει. Το Esc τη βγάζει.';
  @override
  String get programLabelTip => 'Πρόγραμμα: αυτή η οθόνη ελέγχου δείχνει ό,τι δείχνει ο προβολέας.';
  @override
  String get kitStateTip => 'Η κατάσταση του Inclusia: στον αέρα, σε αναμονή, ή εκτός σύνδεσης (καμία απάντηση για 30 s· '
      'μένει η τελευταία εικόνα).';
  @override
  String get clipTip => 'CLIP: ο ήχος είναι πολύ δυνατός και παραμορφώνει. Τεχνικός: χαμηλώστε την ενίσχυση του καναλιού.';
  @override
  String get silentTip => 'Κανένας ήχος σε αυτό το κανάλι για λίγο κατά την ταινία: ελέγξτε το κανάλι της ταινίας για '
      'αυτή τη γλώσσα.';

  @override
  String followTitle(String name) => 'Ακολουθήστε: $name';
  @override
  String stepName(StepKind k) => switch (k) {
        StepKind.film => 'Ταινία',
        StepKind.usb => 'Φορητός προς Inclusia',
        StepKind.headphones => 'Ακουστικά',
        StepKind.phones => 'Κινητά',
        StepKind.speaker => 'Ηχείο',
      };
  @override
  String filmTrack(FollowTrack? t, {required bool tech}) => t == null
      ? 'Ο ήχος της ταινίας'
      : 'Κανάλι ${t.stream + 1} της ταινίας${t.language.isEmpty ? '' : ' (${language(t.language) ?? t.language})'}'
          '${tech ? ', ροή ήχου ${t.stream}${t.aid == null ? '' : ', aid ${t.aid}'}' : ''}';
  @override
  String get sounding => 'ακούγεται';
  @override
  String usbStep(VersionRow r, {required bool tech}) => tech
      ? '${rowUsb(r)}${r.stereo ? ', $stereoWord' : ''}${usbLevels(r)}'
      : 'Ο φορητός το στέλνει στο Inclusia${r.stereo ? ' στερεοφωνικά' : ''}';
  @override
  String headphonesStep(AuracastRoute a, {required bool tech}) =>
      tech ? 'Auracast ${a.code}, εκπομπή ${a.broadcast}${a.preset.isEmpty ? '' : ', ${presetName(a.preset)}'}' : 'Στον αέρα στα ακουστικά';
  @override
  String phonesStep(WifiRoute w, {required bool tech, String group = ''}) => [
        w.phones == null ? 'Στον αέρα στα κινητά' : (w.phones == 1 ? '1 κινητό ακούει' : '${w.phones} κινητά ακούν'),
        if (tech) 'ροή ${w.stream}',
        if (tech && group.isNotEmpty) group,
        if (tech && w.source != null) 'κωδικοποίηση: ${sourceName(w.source!)}',
      ].join(', ');
  @override
  String get speakerStep => 'Το ηχείο το παίζει';
  @override
  String notOn(StepKind k) => switch (k) {
        StepKind.headphones => 'Δεν πηγαίνει στα ακουστικά',
        StepKind.phones => 'Δεν πηγαίνει στα κινητά',
        StepKind.speaker => 'Όχι στο ηχείο',
        StepKind.film => 'Καμία ταινία δεν παίζει τώρα',
        StepKind.usb => 'Τίποτα για αποστολή τώρα',
      };
  @override
  String stepWhy(StepWhy w, {String board = ''}) => switch (w) {
        StepWhy.noFilm => 'Καμία ταινία δεν παίζει τώρα: η διαδρομή δείχνει πού θα πάει ο ήχος.',
        StepWhy.filmSilent => 'Κανένας ήχος σε αυτή τη γλώσσα τώρα. Μια ήσυχη σκηνή είναι εντάξει· αν μείνει σιωπηλή, '
            'ελέγξτε το κανάλι της ταινίας στο Ήχος και γλώσσες.',
        StepWhy.kitOffline => 'Το Inclusia δεν απαντά: ελέγξτε το καλώδιο δικτύου και την τροφοδοσία του. Η ταινία συνεχίζει.',
        StepWhy.usbNotStreaming => 'Ο ήχος της ταινίας δεν φτάνει στο Inclusia: ελέγξτε το καλώδιο USB ανάμεσα σε αυτόν '
            'τον φορητό και το Inclusia.',
        StepWhy.noLink => 'Η πλακέτα $board δεν έχει σύνδεση: ελέγξτε το καλώδιο και την τροφοδοσία της. Τα ακουστικά της '
            'δεν ακούν τίποτα· τα κινητά δουλεύουν.',
        StepWhy.starting => 'Ξεκινά: περιμένετε λίγα δευτερόλεπτα.',
        StepWhy.error => 'Αυτή η εκπομπή έχει σφάλμα. Τεχνικός: δείτε το πάνελ Auracast.',
        StepWhy.off => 'Απενεργοποιημένη.',
        StepWhy.waiting => 'Σε αναμονή: χάθηκε η κάρτα κωδικοποίησης και το Inclusia επαναφέρει τις ροές των κινητών μία '
            'μία.',
        StepWhy.stopped => 'Σταμάτησε: χάθηκε η κάρτα κωδικοποίησης και το Inclusia δεν έχει χώρο για αυτή τη ροή. '
            'Τεχνικός: ελέγξτε την κάρτα κωδικοποίησης.',
        StepWhy.quiet => 'Στον αέρα αλλά σιωπηλή: ελέγξτε το κανάλι της ταινίας.',
        StepWhy.notRouted => '',
        StepWhy.noListeners => 'Κανένα κινητό δεν ακούει τώρα.',
      };
  @override
  String get reachesGuests => 'Οι θεατές ακούν αυτή τη γλώσσα.';
  @override
  String get reachesNoGuest => 'Αυτή η γλώσσα δεν φτάνει σε κανέναν θεατή τώρα.';
  @override
  String get tellGuest => 'Τι να πείτε σε έναν θεατή';
  @override
  String tellPhones(String wifi, String heard) => '1. Συνδεθείτε στο Wi-Fi "$wifi" (χωρίς κωδικό).\n2. Ανοίξτε το '
      'EcoFrames Listen.\n3. Διαλέξτε "$heard".';
  @override
  String tellHeadphones(String heard) => 'Ακουστικά: διαλέξτε "$heard" στη λίστα των εκπομπών.';
  @override
  String get qrWifi => 'Σύνδεση στο Wi-Fi';
  @override
  String get qrApp => 'Η εφαρμογή ακρόασης';
  @override
  String get followDetails => 'Λεπτομέρειες';

  @override
  String get planHeading => 'Το σχέδιο του φεστιβάλ';
  @override
  String get planHint => 'Τα ακουστικά παίρνουν τις πρώτες γλώσσες αυτής της λίστας που έχει μια ταινία, με αυτή τη σειρά (4 '
      'ανά πλακέτα Auracast). Οι αλλαγές μιας ταινίας μένουν και σημειώνονται· το Χρήση του σχεδίου του φεστιβάλ στο Ήχος και '
      'γλώσσες το εφαρμόζει ξανά.';
  @override
  String get planHeadphones => 'Ακουστικά, με σειρά';
  @override
  String get planEmpty => 'Χωρίς σχέδιο: κάθε ταινία κρατά την πρόταση του προγράμματος.';
  @override
  String planLine(PlanLanguage e) {
    final l = language(e.lang) ?? e.lang;
    final r = planRole(e.role);
    return e.role.isEmpty ? l : '$l, $r';
  }

  @override
  String planSlotNote(int i) => 'θέση ακουστικών ${i + 1}';
  @override
  String get planUp => 'Νωρίτερα';
  @override
  String get planDown => 'Αργότερα';
  @override
  String get planRemove => 'Αφαίρεση';
  @override
  String get planLanguage => 'Γλώσσα';
  @override
  String get planKind => 'Είδος';
  @override
  String planRole(String r) => switch (r) {
        '' => 'η κύρια εκδοχή της',
        'original' => 'πρωτότυπο',
        'ad' => 'ακουστική περιγραφή',
        'hoh' => 'καθαρός διάλογος',
        'kids' => 'για παιδιά',
        'easy' => 'εύκολη κατανόηση',
        _ => r,
      };
  @override
  String get planAdd => 'Προσθήκη';
  @override
  String get planSpeaker => 'Το ηχείο παίζει';
  @override
  String get planSpeakerHall => 'τη γλώσσα αίθουσας της προβολής';
  @override
  String get planPhonesNote => 'Τα κινητά παίρνουν κάθε γλώσσα που έχει μια ταινία.';
  @override
  String get planFilmsNote => 'Αποθηκεύεται σε αυτόν τον φορητό.';

  @override
  String get soundHeading => 'Ήχος και γλώσσες';
  @override
  String soundSummary({required int found, required int sure, required int headphones, required int slots, required int phones, required String speaker}) =>
      '${found == 1 ? '1 γλώσσα βρέθηκε' : '$found γλώσσες βρέθηκαν'}, $sure ελεγμένες· $headphones στα ακουστικά ($headphones '
      'από $slots θέσεις)· $phones στα κινητά· ${speaker.isEmpty ? 'τίποτα' : speaker} στο ηχείο';
  @override
  String get colHeadphones => 'Ακουστικά';
  @override
  String get colPhones => 'Κινητά';
  @override
  String get colSpeaker => 'Ηχείο';
  @override
  String get colVersion => 'Εκδοχή';
  @override
  String get colCheck => 'Κανάλι';
  @override
  String get trackRight => 'σωστό';
  @override
  String get trackCheckIt => 'ελέγξτε το';
  @override
  String trackCheckTip(String status) => 'Πόσο σίγουρο είναι το πρόγραμμα ότι αυτό το κανάλι είναι αυτή η εκδοχή: $status. '
      'Ελέγξτε το: ακούστε το στην προεπισκόπηση πριν από τις πόρτες.';
  @override
  String get phonesAlwaysTip => 'Κινητά: η ροή της εκδοχής για τα κινητά. Κλειστό: δεν στέλνεται (η θέση της μένει ελεύθερη· οι άλλες κρατούν τις δικές τους).';
  @override
  String get phonesAuracastTip =>
      'Μια εκδοχή στα ακουστικά πηγαίνει πάντα και στα κινητά (το Inclusia δεν στέλνει ακόμα εκπομπή χωρίς τη ροή της για τα κινητά): '
      'με τα Κινητά κλειστά βγαίνει και από τα ακουστικά.';
  @override
  String get phonesLastTip => 'Η τελευταία εκδοχή στα ακουστικά μένει: το Inclusia χρειάζεται μία εκπομπή.';
  @override
  String get notSent => 'δεν στέλνεται';
  @override
  String phonesOffAirtime(int n) => '$n δεν στέλνονται στα κινητά: λιγότερες ροές, λιγότερος χρόνος Wi-Fi για τις άλλες.';
  @override
  String get headphonesTip => 'Στα ακουστικά Auracast (μία θέση η καθεμία, 4 ανά πλακέτα).';
  @override
  String get headphonesFixedTip => 'Με τέσσερις εκδοχές στη διάταξη 4 καναλιών κάθε εκδοχή είναι στα ακουστικά.';
  @override
  String get soundSpeakerTip => 'Το ηχείο του Inclusia παίζει τη γλώσσα της αίθουσας: μία εκδοχή κάθε φορά. Η αλλαγή διαβάζει ξανά '
      'την ταινία.';
  @override
  String headphonesFull(int slots) => '$slots από $slots θέσεις ακουστικών σε χρήση: κλείστε πρώτα μία.';
  @override
  String headphonesSwap(int slots) => '$slots από $slots θέσεις ακουστικών σε χρήση: αν ανοίξετε άλλη εκδοχή, η τελευταία πηγαίνει στα κινητά.';
  @override
  String swappedToPhones(String name) => '$name: στα κινητά, για να γίνει χώρος.';
  @override
  String phonesFull(int n) => 'Κινητά $n από $n: τα περισσότερα που φέρει αυτό το σχέδιο.';
  @override
  String phonesOver(int n, int max) => 'Κινητά $n από $max: ανοίξτε άλλη εκδοχή για τα ακουστικά ή βάλτε «καμία» σε μία, πριν από την Επιβεβαίωση.';
  @override
  String get noVersionRow => 'καμία εκδοχή';
  @override
  String get originalAgainRow => 'δεν χρησιμοποιείται (κλειστή)';
  @override
  String get usePlan => 'Χρήση του σχεδίου του φεστιβάλ';
  @override
  String get usePlanTip => 'Ακουστικά και ηχείο όπως λένε οι Ρυθμίσεις > Γλώσσες θεατών (τα κινητά παίρνουν κάθε γλώσσα).';
  @override
  String get changedFromPlan => 'αλλαγμένο από το σχέδιο του φεστιβάλ';
  @override
  String get followsPlan => 'όπως το σχέδιο του φεστιβάλ';
  @override
  String get noPlan => 'Χωρίς σχέδιο φεστιβάλ (Ρυθμίσεις > Γλώσσες θεατών).';
  @override
  String get soundHelp => 'Κάθε γραμμή είναι μία εκδοχή όπως την ακούει το κοινό. Στείλτε τη στα ακουστικά, τα κινητά ή το '
      'ηχείο. Λεπτομέρειες κάθε γραμμής: επίπεδο Τεχνικού.';
  @override
  String get patchHeading => 'Συνδεσμολογία';
  @override
  String get patchTip => 'Γραμμές: οι εκδοχές (κανάλι USB). Στήλες: οι θέσεις Auracast, το Wi-Fi και το ηχείο. Κλικ σε κελί '
      'Auracast για να βάλετε ή να βγάλετε μια εκδοχή από τα ακουστικά· ο πίνακας από κάτω έχει το κανάλι, την ενίσχυση και '
      'τα ονόματα κάθε γραμμής.';
  @override
  String bytes(int n, int max) => '$n/$max bytes';
  @override
  String get bytesTip => 'Οι εκπομπές του Inclusia δέχονται ως 32 bytes ονόματος και 40 πληροφοριών προγράμματος (UTF-8· ένα '
      'ελληνικό γράμμα πιάνει 2). Μεγαλύτερα κείμενα κόβονται σε ολόκληρο γράμμα πριν πάνε στο Inclusia.';

  @override
  String get blackoutKeyWords => 'κράτημα ή 2 φορές';
  @override
  String get blackoutHoldNote => 'κρατήστε 0,5 s ή πατήστε δύο φορές';
  @override
  String blackoutAgain(String key) => '$key κράτημα ή 2 φορές: πίσω η εικόνα';
  @override
  String get blackoutLine => 'Η ταινία και ο ήχος της συνεχίζουν· ο προβολέας δείχνει μαύρο. Οι θεατές ακούν ακόμα τη γλώσσα τους.';
  @override
  String get blackoutSilentLine => 'Η ταινία σε παύση, χωρίς ήχο· ο προβολέας δείχνει μαύρο.';
  @override
  String get blackoutLineShort => 'Η ταινία και ο ήχος συνεχίζουν. Οι θεατές ακούν τη γλώσσα τους.';
  @override
  String get lightsKeyWords => 'όλα τα φώτα';
  @override
  String lightsRelease(String key) => '$key: επαναφορά';

  @override
  String stopBody(int? phones) => '${phones == null || phones == 0 ? 'Όλα τα κινητά' : (phones == 1 ? '1 κινητό' : '$phones κινητά')} και όλα '
      'τα ακουστικά χάνουν τον ήχο αμέσως. Η ταινία συνεχίζει χωρίς αυτά.';

  @override
  String onAirChip(int on, int all) => '$on από $all στον αέρα';
  @override
  String delayChip(int? ms) => ms == null ? 'καθυστέρηση ?' : (ms == 0 ? 'χωρίς καθυστέρηση' : 'καθυστέρηση $ms ms');
  @override
  String pathChip(HubPath p) => 'διαδρομή ${(p.latencyUs / 1000).round()} ms';
  @override
  String get phonesFullChip => 'κινητά γεμάτα';
  @override
  String phonesFullTip(int count, int cap) => 'Τα κινητά γέμισαν: $count από $cap. Νέα κινητά δεν μπαίνουν μέχρι να φύγει '
      'κάποιο. Τα ακουστικά δεν επηρεάζονται. Τεχνικός: το όριο είναι το max_copies του Inclusia στο control.ini.';
  @override
  String get onAirTip => 'Οι ενεργές γλώσσες, και πόσες από αυτές είναι στον αέρα τώρα.';
  @override
  String get delayTip => 'Η καθυστέρηση συγχρονισμού T: κάθε ακροατής ακούει τον ήχο τόσο μετά την αποστολή του από το '
      'Inclusia, και η εικόνα περιμένει το ίδιο (το προβάδισμα). Ίδια για ακουστικά και κινητά.';
  @override
  String get pathTip => 'Ο μετρημένος χρόνος από το Inclusia στα ακουστικά (η διαδρομή Auracast). Πρέπει να μένει κάτω από το T.';
  @override
  String board(String b) => 'Πλακέτα $b';
  @override
  String get notFitted => 'δεν υπάρχει';
  @override
  String get linkOk => 'συνδεδεμένη';
  @override
  String get noLink => 'χωρίς σύνδεση';
  @override
  String get firmwareOk => 'Firmware ok';
  @override
  String get firmwareUpdate => 'ενημέρωση Firmware';
  @override
  String cpu(int pct) => 'CPU $pct %';
  @override
  String boardTip(BoardLine b) => '${board(b.board)}: ${!b.fitted ? notFitted : (b.linkUp ? linkOk : noLink)}'
      '${b.firmwareMismatch ? ', $firmwareUpdate' : ''}. Κλικ για λεπτομέρειες (μετρητές σύνδεσης, Firmware, είσοδος, ολίσθηση, CPU).';
  @override
  String broadcastTip(HubBroadcast b) => '${b.name}: ${b.board}${b.slot + 1}. Κλικ για λεπτομέρειες (όνομα που ακούγεται, '
      'πληροφορίες προγράμματος, στάθμη, αντίγραφα κινητών, ο έλεγχος δρομολόγησης).';
  @override
  String presetName(String p) => p.startsWith('48') ? '48 kHz' : (p.startsWith('24') ? '24 kHz' : p);
  @override
  String copies(int n) => n == 1 ? '1 αντίγραφο' : '$n αντίγραφα';
  @override
  String get boardDetails => 'Λεπτομέρειες πλακέτας';
  @override
  String get broadcastDetails => 'Λεπτομέρειες εκπομπής';

  @override
  String get prepTitle => 'Προετοιμασία του φορητού';
  @override
  String get prepButton => 'Προετοιμασία του φορητού';
  @override
  String get prepIntro => 'Κάθε γραμμή: η τιμή τώρα -> η νέα τιμή, και γιατί. Τίποτα δεν αλλάζει πριν πατήσετε Διόρθωση επιλεγμένων· '
      'οι παλιές τιμές φυλάγονται πρώτα και η Επαναφορά του φορητού τις ξαναβάζει. Ποτέ ρυθμίσεις ασφαλείας.';
  @override
  String get prepNotHere => 'Η προετοιμασία του φορητού δουλεύει μόνο στα Windows.';
  @override
  String get prepAllGood => 'Τίποτα να αλλάξει: ο φορητός είναι έτοιμος για προβολή.';
  @override
  String prepChange(String now, String target) => 'τώρα: $now -> $target';
  @override
  String prepKind(PrepKind k) => switch (k) {
        PrepKind.noAdmin => 'χωρίς διαχειριστή',
        PrepKind.admin => 'θέλει διαχειριστή',
        PrepKind.settingsPage => 'σελίδα Ρυθμίσεων',
      };
  @override
  String prepFix(int n) => n == 0 ? 'Διόρθωση επιλεγμένων' : 'Διόρθωση επιλεγμένων ($n)';
  @override
  String prepFixAdmin(int n) => 'Διόρθωση και αυτών (θέλει διαχειριστή) ($n)';
  @override
  String get prepRestore => 'Επαναφορά του φορητού';
  @override
  String get prepOpenSettings => 'Άνοιγμα Ρυθμίσεων';
  @override
  String prepOutcome(int done, Map<String, String> failed) => [
        if (done > 0) 'Άλλαξαν $done.',
        for (final e in failed.entries) '${e.key}: δεν άλλαξε (${e.value}).',
        if (done == 0 && failed.isEmpty) 'Τίποτα δεν άλλαξε.',
      ].join(' ');

  @override
  String get kitSearching => 'Αναζήτηση του Inclusia σε αυτό το δίκτυο...';
  @override
  String get kitNotFound => 'Το Inclusia δεν βρέθηκε σε αυτό το δίκτυο: είναι αναμμένο και στο ίδιο δίκτυο με τον φορητό;';
  @override
  String get kitFindNow => 'Αναζήτηση τώρα';
  @override
  String get kitAuto => 'Αυτόματα: το Inclusia βρίσκεται μόνο του';
  @override
  String kitVia(FoundVia v) => switch (v) {
        FoundVia.last => 'τη διεύθυνση της προηγούμενης φοράς',
        FoundVia.show => 'τη διεύθυνση της προβολής',
        FoundVia.announcements => 'τις ανακοινώσεις του',
        FoundVia.scan => 'αναζήτηση στο δίκτυο',
      };
  @override
  String kitFoundLine(String address, FoundVia v) => 'Inclusia στο $address (βρέθηκε από ${kitVia(v)})';
  @override
  String kitAskTitle(bool otherBox, int n) => otherBox ? 'Απαντά άλλο Inclusia' : (n > 1 ? 'Απαντούν $n Inclusia' : 'Βρέθηκε Inclusia');
  @override
  String kitAskBody(bool otherBox) => otherBox
      ? 'Το Inclusia αυτής της προβολής δεν απαντά· σε αυτό το δίκτυο απαντά άλλο κουτί. Να χρησιμοποιηθεί;'
      : 'Επιλέξτε το Inclusia αυτής της προβολής.';
  @override
  String kitUse(String address) => 'Χρήση του $address';
  @override
  String get kitNotNow => 'Όχι τώρα';

  @override
  String get meterArrived => 'Έφτασε στο Inclusia (το ακούει ο δικός του μετρητής)';
  @override
  String get meterNotArrived => 'Δεν ακούγεται στο Inclusia: η μπάρα είναι του φορητού· ελέγξτε το καλώδιο USB και το Inclusia';

  @override
  String soundStalls(List<SoundStall> s) =>
      'κολλήματα ήχου ${s.length} (τελευταίο ${s.last.ms} ms στο ${(s.last.position ~/ 60).toString().padLeft(2, '0')}:${(s.last.position % 60).floor().toString().padLeft(2, '0')})';
}
