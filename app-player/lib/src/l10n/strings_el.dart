// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The operator screen in Greek (P6, the design notes of the player "Languages"): every member of
/// [AppStrings] overridden (test/l10n_test.dart checks it), the core's messages by their codes
/// (el_messages.dart), the report's words (el_report.dart). Plain Greek for a projectionist, the
/// glossary in the design notes of the player; keys as on the keyboard; capitals without accents.
library;

import 'package:flutter/widgets.dart' show Locale;
import 'package:player_core/player_core.dart';

import '../features/playback/timeline_bar.dart';
import '../theme/skin.dart';
import '../theme/skin_check.dart';
import '../ui/chips.dart';
import '../workspace/layout.dart';
import '../workspace/workspace.dart' show UserLevel;
import '../workspace/workspace_keys.dart' show WorkspaceIntent;
import 'el_checks.dart' show elPlanName;
import 'el_messages.dart';
import 'voice_strings.dart';
import 'playlist_strings.dart';
import 'playlist_strings_el.dart';
import 'projector_find_strings.dart';
import 'projector_find_strings_el.dart';
import 'day_strings.dart';
import 'day_strings_el.dart';
import 'tracks_strings.dart';
import 'tracks_strings_el.dart';
import 'usability_strings.dart';
import 'usability_strings_el.dart';
import 'help_strings.dart';
import 'help_strings_el.dart';
import 'spoken_strings.dart';
import 'spoken_strings_el.dart';
import 'voice_strings_el.dart';
import 'el_report.dart';
import 'el_show.dart';
import 'kit_strings.dart';
import 'kit_strings_el.dart';
import 'settings_strings.dart';
import 'settings_strings_el.dart';
import 'lights_strings.dart';
import 'lights_strings_el.dart';
import 'programme_strings.dart';
import 'programme_strings_el.dart';
import 'captions_strings.dart';
import 'captions_strings_el.dart';
import 'dcp_strings.dart';
import 'dcp_strings_el.dart';
import 'sound_strings.dart';
import 'sound_strings_el.dart';
import 'card_strings.dart';
import 'card_strings_el.dart';
import 'venue_strings.dart';
import 'venue_strings_el.dart';
import 'p17_strings.dart';
import 'p17_strings_el.dart';
import 'part_c_strings.dart';
import 'part_c_strings_el.dart';
import 'strings.dart';

/// The Greek days and months (the month in the genitive, as dates are written).
const elDays = ['Δευτέρα', 'Τρίτη', 'Τετάρτη', 'Πέμπτη', 'Παρασκευή', 'Σάββατο', 'Κυριακή'];
const elMonths = [
  'Ιανουαρίου', 'Φεβρουαρίου', 'Μαρτίου', 'Απριλίου', 'Μαΐου', 'Ιουνίου', //
  'Ιουλίου', 'Αυγούστου', 'Σεπτεμβρίου', 'Οκτωβρίου', 'Νοεμβρίου', 'Δεκεμβρίου',
];

/// "1 ταινία", "2 ταινίες".
String elCount(int n, String one, String many) => '$n ${n == 1 ? one : many}';

class AppStringsEl extends AppStrings {
  const AppStringsEl();

  // ---- the language (P6) --------------------------------------------------------------------------

  @override
  String get code => 'el';
  @override
  Locale get locale => const Locale('el');
  @override
  String msg(Msg m) => m.code == 'text' ? m.en : (elMessage(m) ?? m.en);
  @override
  String msgJson(Object? json, String en) {
    final m = Msg.fromJson(json);
    return m == null ? en : msg(m);
  }

  @override
  String caps(String s) => printCaps(s);
  @override
  String dec(num v, int digits) => v.toStringAsFixed(digits).replaceAll('.', ',');
  @override
  String date(AthensTime t) => '${elDays[t.weekday - 1]} ${t.day} ${elMonths[t.month - 1]} ${t.year}';
  @override
  String zone(AthensTime t) => t.zone;
  @override
  String kitReason(String r) => elKitReason(r);
  @override
  ReportText get report => const ReportTextEl();

  @override
  String get appTitle => 'EcoFrames Show Player';
  @override
  String get noShowTitle => 'Κανένα αρχείο προβολής ανοιχτό';
  @override
  String get noShowHint => 'Το Ctrl+O ανοίγει ένα αρχείο προβολής.';

  // Header and engine
  @override
  String engineLine(EngineStatus e) => switch (e.health) {
        EngineHealth.stopped => 'Μηχανή: κλειστή',
        EngineHealth.starting => 'Μηχανή: ξεκινά',
        EngineHealth.ready => 'Μηχανή: ${e.version ?? 'mpv'} έτοιμη${e.reattached ? ' (βρέθηκε σε λειτουργία)' : ''}',
        EngineHealth.lost => 'Μηχανή: ΧΑΘΗΚΕ',
        EngineHealth.foreign => 'Μηχανή: άλλο mpv κρατά τη σύνδεση',
      };

  // Playlist
  @override
  String get playlist => 'ΛΙΣΤΑ';
  @override
  String get playlistEmpty => 'Η λίστα αυτής της προβολής είναι άδεια.';
  @override
  String get cued => 'έτοιμη';
  @override
  String get playing => 'παίζει';
  @override
  String get paused => 'σε παύση';
  @override
  String get ended => 'τελείωσε';
  @override
  String endActionShort(EndAction a) => switch (a) {
        EndAction.next => 'μετά η επόμενη',
        EndAction.cueNext => 'μετά έτοιμη η επόμενη',
        EndAction.hold => 'μετά μένει το τελευταίο καρέ',
        EndAction.black => 'μετά μαύρο',
        EndAction.holding => 'μετά εικόνα αναμονής',
      };

  // Now playing
  @override
  String get nowPlaying => 'ΤΩΡΑ ΠΑΙΖΕΙ';
  @override
  String projectorState(PlayerState s) {
    if (s.blackout) return s.blackoutSilent ? 'BLACKOUT (ο ήχος σταμάτησε)' : 'BLACKOUT (ο ήχος συνεχίζει)';
    if (s.intermission != null && !s.locked) return 'ΔΙΑΛΕΙΜΜΑ';
    return switch (s.output) {
      Output.black => 'ΜΑΥΡΟ',
      Output.holding => 'ΕΙΚΟΝΑ ΑΝΑΜΟΝΗΣ',
      Output.film => s.ended ? 'ΤΕΛΕΥΤΑΙΟ ΚΑΡΕ' : (s.paused ? 'ΤΑΙΝΙΑ ΣΕ ΠΑΥΣΗ' : 'Η ΤΑΙΝΙΑ ΠΑΙΖΕΙ'),
      Output.test => s.test == null ? 'ΜΟΤΙΒΟ ΡΥΘΜΙΣΗΣ' : projectorTestState(s.test!),
    };
  }

  @override
  String itemOf(int index, int count) => '${index + 1}/$count';
  @override
  String get nothingLoaded => 'Καμία ταινία φορτωμένη';
  @override
  String fpsLabel(PlayerState s) =>
      s.rate == null ? 'ΩΩ:ΛΛ:ΔΔ:ΚΚ, άγνωστα fps' : 'ΩΩ:ΛΛ:ΔΔ:ΚΚ, ${s.rate!.label.replaceAll('.', ',')} fps';
  @override
  String remaining(String t) => 'απομένουν $t';
  @override
  String filmLength(String t) => 'ταινία $t';
  @override
  String nextLine(ShowItem? next, EndAction? thenAction) => next == null
      ? 'επόμενη: καμία'
      : 'επόμενη: ${next.displayTitle}${next.startAt == null ? '' : ' στις ${next.startAt}'}';
  @override
  String leadLine(LeadInfo l) => l.direct
      ? 'προπορεία 0 ms: η έξοδος της αίθουσας, χωρίς Inclusia (τίποτα να περιμένει)'
      : 'προπορεία ${l.leadMs} ms = T ${l.tMs} (${l.tFromHub ? 'Inclusia' : 'αρχείο προβολής'}) - προβολέας ${l.lagMs}'
      '${l.clamped ? ' (περιορισμένη σε 0..2000)' : ''}';
  @override
  String leadNextFilm(LeadInfo l) => 'επόμενη ταινία: προπορεία ${l.leadMs} ms';
  @override
  String get alarms => 'ΣΥΝΑΓΕΡΜΟΙ';
  @override
  String get clearAlarms => 'Καθαρισμός';

  // Transport and actions (buttons, the shortcut sheet)
  @override
  String actionLabel(PlayerAction a) => switch (a) {
        PlayerAction.playPause => 'Αναπαραγωγή / Παύση',
        PlayerAction.stopToBlack => 'Διακοπή ταινίας',
        PlayerAction.blackout => 'BLACKOUT',
        PlayerAction.blackoutSilent => 'BLACKOUT, με διακοπή του ήχου',
        PlayerAction.holding => 'Εικόνα αναμονής',
        PlayerAction.next => 'Επόμενη',
        PlayerAction.cueSelected => 'Φόρτωση του επιλεγμένου στοιχείου',
        PlayerAction.selectUp => 'Επιλογή του στοιχείου από πάνω',
        PlayerAction.selectDown => 'Επιλογή του στοιχείου από κάτω',
        PlayerAction.openKit => 'Ιστοσελίδα του Inclusia (εφεδρεία)',
        PlayerAction.openShow => 'Άνοιγμα αρχείου προβολής',
        PlayerAction.help => 'Αυτός ο πίνακας πλήκτρων',
        PlayerAction.quit => 'Έξοδος από το Show Player',
        PlayerAction.toggleArm => 'Ετοιμότητα / ακύρωση ετοιμότητας της επόμενης προγραμματισμένης έναρξης',
        PlayerAction.dismiss => 'Κλείσιμο του μεγάλου μηνύματος της έναρξης· απόσυρση μοτίβου ή ελέγχου ήχου',
        PlayerAction.report => 'Γράψιμο και άνοιγμα της αναφοράς της προβολής',
        PlayerAction.checks => 'Οι έλεγχοι πριν την προβολή',
        PlayerAction.resume => 'Συνέχεια της ταινίας που έπαιζε (μετά από επανεκκίνηση)',
        PlayerAction.subBottomEarlier => 'Κάτω υπότιτλοι 0,1 s νωρίτερα',
        PlayerAction.subBottomLater => 'Κάτω υπότιτλοι 0,1 s αργότερα',
        PlayerAction.subBottomToggle => 'Κάτω υπότιτλοι ναι / όχι',
        PlayerAction.subTopEarlier => 'Πάνω υπότιτλοι 0,1 s νωρίτερα',
        PlayerAction.subTopLater => 'Πάνω υπότιτλοι 0,1 s αργότερα',
        PlayerAction.subTopToggle => 'Πάνω υπότιτλοι ναι / όχι',
        PlayerAction.setIn => 'Σημείο αρχής εδώ',
        PlayerAction.setOut => 'Σημείο τέλους εδώ',
        PlayerAction.clearIn => 'Χωρίς σημείο αρχής (η ταινία ξεκινά από την αρχή της)',
        PlayerAction.clearOut => 'Χωρίς σημείο τέλους (η ταινία παίζει ως το τέλος της)',
        PlayerAction.jumpOut10 => 'Μετάβαση 10 s πριν το σημείο τέλους',
        PlayerAction.jumpOut20 => 'Μετάβαση 20 s πριν το σημείο τέλους',
        PlayerAction.jumpOut30 => 'Μετάβαση 30 s πριν το σημείο τέλους',
        PlayerAction.monitor => 'Οθόνη ελέγχου ναι / όχι (μια μικρή εικόνα του προβολέα)',
        PlayerAction.addFilms => 'Προσθήκη ταινιών μετά το επιλεγμένο στοιχείο (ή σύρετέ τες στη λίστα)',
        PlayerAction.removeItem => 'Αφαίρεση του επιλεγμένου στοιχείου από τη λίστα',
        PlayerAction.moveUp => 'Μετακίνηση του επιλεγμένου στοιχείου πάνω',
        PlayerAction.moveDown => 'Μετακίνηση του επιλεγμένου στοιχείου κάτω',
        PlayerAction.editItem => 'Το επιλεγμένο στοιχείο στον Επιθεωρητή',
        PlayerAction.newShow => 'Νέο αρχείο προβολής',
        PlayerAction.saveShowAs => 'Αποθήκευση της προβολής σε άλλο αρχείο',
        PlayerAction.showSettings => 'Οι ρυθμίσεις της προβολής (προβολέας, ήχος, Inclusia, συγχρονισμός, εικόνα αναμονής)',
        PlayerAction.kitOnAir => 'Inclusia: έναρξη / διακοπή των μεταδόσεων (στον αέρα το Inclusia ρωτά πρώτα)',
        PlayerAction.kitShowMode => 'Inclusia: λειτουργία προβολής ναι / όχι (η έξοδος περιμένει ένα πάτημα στην οθόνη αφής του Inclusia)',
        PlayerAction.kitPresentation => 'Inclusia: αλλαγή του χρόνου παρουσίασης T',
        PlayerAction.ackPrompt => 'Έγινε: επιβεβαίωση της υπενθύμισης στην οθόνη',
        PlayerAction.joinParts => 'Ένωση του επιλεγμένου μέρους με το επόμενο μέρος της ταινίας του (αναίρεση: Ctrl+Z)',
        PlayerAction.addIntermission => 'Προσθήκη διαλείμματος μετά το επιλεγμένο στοιχείο',
        PlayerAction.intermissionNow => 'ΔΙΑΛΕΙΜΜΑ ΤΩΡΑ: διάλειμμα στην ταινία που παίζει (ρωτά πρώτα)',
        PlayerAction.intermissionLater => 'Το διάλειμμα: ένα λεπτό περισσότερο',
        PlayerAction.intermissionEarlier => 'Το διάλειμμα: ένα λεπτό λιγότερο',
        PlayerAction.selectExtendUp => 'Επιλογή και του επάνω στοιχείου (μια σειρά: ο Επιθεωρητής τα αλλάζει μαζί)',
        PlayerAction.selectExtendDown => 'Επιλογή και του κάτω στοιχείου (μια σειρά: ο Επιθεωρητής τα αλλάζει μαζί)',
        PlayerAction.selectAll => 'Επιλογή όλων των στοιχείων της λίστας',
        PlayerAction.autoPlayAll => 'Αυτόματη αναπαραγωγή όλων: κάθε ταινία και μετά η επόμενη, εκτός από την τελευταία (αναίρεση: Ctrl+Z)',
        PlayerAction.playNow => 'ΠΑΙΞΕ ΤΩΡΑ: το επιλεγμένο στοιχείο αμέσως (η ταινία που παίζει σβήνει σταδιακά· σε κατάσταση προβολής δύο πατήματα)',
        PlayerAction.playNext => 'Παίξε αμέσως μετά: το επιλεγμένο στοιχείο μετακινείται μετά την ταινία που παίζει',
        PlayerAction.itemMenu => 'Το μενού του επιλεγμένου στοιχείου (Παίξε τώρα, Φόρτωση, Επιθεωρητής, Αφαίρεση κ.ά.)',
        PlayerAction.lightsUp => 'LIGHTS UP',
        PlayerAction.lightsRelease => 'Αφήστε το LIGHTS UP',
        PlayerAction.dismissWarnings => 'Απόκρυψη των προειδοποιήσεων στο πάνω μέρος έως να ξεκινήσει ξανά το πρόγραμμα (ένα νέο πρόβλημα εμφανίζεται ξανά)',
        PlayerAction.quitCloseProjector => 'Έξοδος από το Show Player και κλείσιμο του προβολέα',
        PlayerAction.resetRehearsal => 'Επαναφορά μετά την πρόβα...',
      };
  @override
  String get play => 'Αναπαραγωγή';
  @override
  String get pause => 'Παύση';
  @override
  String get blackoutOn => 'BLACKOUT ON';

  // Confirmations
  @override
  String confirmTitle(PlayerAction a) => switch (a) {
        PlayerAction.playPause => 'Παύση της ταινίας;',
        PlayerAction.stopToBlack => 'Διακοπή της ταινίας και μαύρο;',
        PlayerAction.holding => 'Διακοπή της ταινίας και εικόνα αναμονής;',
        PlayerAction.next => 'Διακοπή της ταινίας και φόρτωση της επόμενης;',
        PlayerAction.cueSelected => 'Διακοπή της ταινίας και φόρτωση του επιλεγμένου στοιχείου;',
        PlayerAction.openShow => 'Παίζει ταινία',
        PlayerAction.jumpOut10 || PlayerAction.jumpOut20 || PlayerAction.jumpOut30 => 'Μετακίνηση της ταινίας που παίζει;',
        PlayerAction.quit => 'Έξοδος από το Show Player;',
        _ => 'Είστε σίγουροι;',
      };
  @override
  String confirmBody(PlayerAction a) => switch (a) {
        PlayerAction.quit => 'Η ταινία συνεχίζει: το mpv και ο προβολέας μένουν όπως είναι. '
            'Ανοίξτε ξανά το Show Player για να αναλάβει.',
        PlayerAction.openShow => 'Σταματήστε πρώτα την ταινία: άλλη προβολή δεν ανοίγει όσο παίζει ταινία.',
        _ => 'Το κοινό θα το δει και θα το ακούσει αμέσως.',
      };
  @override
  String get confirmYes => 'Ναι';
  @override
  String get confirmNo => 'Όχι';
  @override
  String get ok => 'Εντάξει';

  // The confidence monitor (P3)
  @override
  String get monitorTitle => 'ΟΘΟΝΗ ΕΛΕΓΧΟΥ';
  @override
  String get monitorHint => 'περίπου 1 s πίσω από τον προβολέα· M: κλείσιμο';
  @override
  String get monitorWaiting => 'αναμονή για την πρώτη εικόνα';
  @override
  String monitorTaken(int ms) => 'λήψη σε $ms ms';
  @override
  String monitorOff(Msg reason) => 'Η οθόνη ελέγχου έκλεισε: ${msg(reason)}';

  // In and out points (P3)
  @override
  String get inOut => 'ΑΡΧΗ / ΤΕΛΟΣ';
  @override
  String get inLabel => 'Αρχή';
  @override
  String get outLabel => 'Τέλος';
  @override
  String get inNotSet => 'η αρχή της ταινίας';
  @override
  String get outNotSet => 'το τέλος της ταινίας';
  @override
  String get outPending => 'ισχύει από την επόμενη φόρτωση ή μετά από μετάβαση (1, 2, 3)';
  @override
  String get setIn => 'Ορισμός αρχής';
  @override
  String get setOut => 'Ορισμός τέλους';
  @override
  String jumpBefore(int s) => '-$s s';

  // The metadata strip (P3)
  @override
  String get stripPictureLabel => 'ΕΙΚΟΝΑ';
  @override
  String get stripSoundLabel => 'ΗΧΟΣ';
  @override
  String stripPicture(MediaView m, {required bool armed, required bool blackout}) {
    final v = m.video;
    final fps = m.fps == null ? null : '${_n(m.fps!)} fps';
    if (v == null) {
      final why = armed ? 'φαίνεται με το GO' : (blackout ? 'δεν φαίνεται (BLACKOUT)' : 'καμία');
      return [why, ?fps].join('  ·  ');
    }
    final aspect = v.aspectName ?? (v.aspect == null ? null : '${dec(v.aspect!, 2)}:1');
    final colour = [v.colormatrix, v.colorlevels, if (v.primaries != null) 'βασικά χρώματα ${v.primaries}']
        .whereType<String>()
        .join(' ');
    return [
      '${v.width ?? '?'}x${v.height ?? '?'}',
      ?aspect,
      ?fps,
      if (colour.isNotEmpty) colour,
      if (m.hwdec != null) m.hwdec == 'no' ? 'αποκωδικοποίηση με λογισμικό' : 'hw ${m.hwdec}',
    ].join('  ·  ');
  }

  @override
  String soundWay(SoundWay? w, LiveAudio? live) => switch (w) {
        SoundWay.master => 'master του prepare_film',
        SoundWay.live => 'ζωντανά: ${live?.versions ?? '?'} εκδοχές της ταινίας στις εκπομπές'
            "${live?.usbLayout == 'pairs' ? ' (στερεοφωνικά ζεύγη)' : ' (μονοφωνικά)'}${live?.gains == true ? ', με εξίσωση έντασης' : ''}",
        SoundWay.track => 'ένα κομμάτι στην πρώτη εκπομπή',
        SoundWay.silent || null => '',
      };

  @override
  String stripSound(MediaView m) {
    final out = m.audioOut == null ? 'έξοδος κλειστή' : '-> ${m.audioOut} (${m.ao ?? '?'})';
    final drops = 'χαμένα καρέ ${m.frameDrops ?? 0}'
        '${(m.decoderDrops ?? 0) > 0 ? ' + ${m.decoderDrops} από τον αποκωδικοποιητή' : ''}';
    return ['${m.audioIn ?? 'χωρίς ήχο'} $out', drops].join('  ·  ');
  }

  static String _n(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(3).replaceAll('.', ',');

  // Dual subtitles (P3)
  @override
  String get subtitles => 'ΥΠΟΤΙΤΛΟΙ';
  @override
  String subRole(SubRole r) => r == SubRole.bottom ? 'Κάτω' : 'Πάνω';
  @override
  String subDelay(double s) => '${s < 0 ? '-' : '+'}${dec(s.abs(), 2)} s';
  @override
  String get subOn => 'ΝΑΙ';
  @override
  String get subOff => 'ΟΧΙ';
  @override
  String get subNone => 'χωρίς κομμάτι';
  @override
  String subFilmTrack(FilmSubTrack t, {bool auto = false}) =>
      '${auto ? 'της ταινίας (δική της επιλογή) ' : 'ταινίας '}#${t.index + 1}${t.lang == null ? '' : ' ${t.lang}'}'
      '${t.title == null ? '' : ' «${t.title}»'} (${[subKind(t.kind), if (t.forced) 'αναγκαστικό'].join(', ')})';
  @override
  String get subFilmGone => 'το κομμάτι της ταινίας δεν βρέθηκε';
  @override
  String get earlier => 'Νωρίτερα';
  @override
  String get later => 'Αργότερα';
  @override
  String get onOff => 'Ναι/όχι';
  @override
  String get subSaveHint => 'οι μετατοπίσεις και το ναι/όχι αποθηκεύονται στο αρχείο προβολής';
  @override
  String get subHigher => 'Ψηλότερα';
  @override
  String get subLower => 'Χαμηλότερα';
  @override
  String get subColour => 'Χρώμα';
  @override
  String subHigherTip(SubRole r) =>
      '${r == SubRole.bottom ? 'Κάτω' : 'Πάνω'} υπότιτλοι ψηλότερα στην εικόνα, μόνο για αυτή την ταινία (αποθηκεύεται μαζί της στο αρχείο προβολής)';
  @override
  String subLowerTip(SubRole r) =>
      '${r == SubRole.bottom ? 'Κάτω' : 'Πάνω'} υπότιτλοι χαμηλότερα στην εικόνα, μόνο για αυτή την ταινία (αποθηκεύεται μαζί της στο αρχείο προβολής)';
  @override
  String subColourName(String hex) => switch (hex.toUpperCase()) {
        '#FFFFFF' => 'λευκό',
        '#FFE38A' => 'κίτρινο',
        '#A9C4EE' => 'γαλάζιο',
        '#6CC08A' => 'πράσινο',
        _ => hex.toUpperCase(),
      };
  @override
  String subColourTip(SubRole r, String now, String next) =>
      '${r == SubRole.bottom ? 'Κάτω' : 'Πάνω'} υπότιτλοι: ${subColourName(now)}. Πατήστε για ${subColourName(next)}, μόνο για '
      'αυτή την ταινία (αποθηκεύεται μαζί της στο αρχείο προβολής)';
  @override
  String get subColourFilmTop => 'Ένα κομμάτι υποτίτλων μέσα στην ταινία στο πάνω μέρος δείχνεται στο χρώμα της κάτω γραμμής: το '
      'πρόγραμμα (mpv 0.40) δεν έχει δικό του χρώμα γι’ αυτό. Το πάνω χρώμα ισχύει για αρχεία υποτίτλων.';
  @override
  String get subLookPicture => 'Οι υπότιτλοι-εικόνες δείχνονται όπως φτιάχτηκαν: η θέση και το χρώμα τους δεν αλλάζουν.';
  @override
  String get subLookAuto =>
      'Η ταινία δείχνει αυτό το κομμάτι μόνη της: επιλέξτε το στον Επιθεωρητή (E) για να αλλάξετε θέση και χρώμα.';
  @override
  String get subLookEnd => 'Δεν μπορεί να πάει παραπέρα.';
  @override
  String showFileChangedOnDisk(bool filmOn) => filmOn
      ? 'Το αρχείο προβολής άλλαξε στον δίσκο (το έγραψε άλλο πρόγραμμα). Η Επαναφόρτωση το παίρνει· η ταινία στον προβολέα '
          'συνεχίζει να παίζει. Ως τότε το πρόγραμμα δεν αποθηκεύει πάνω του.'
      : 'Το αρχείο προβολής άλλαξε στον δίσκο (το έγραψε άλλο πρόγραμμα). Η Επαναφόρτωση το παίρνει. Ως τότε το πρόγραμμα '
          'δεν αποθηκεύει πάνω του.';
  @override
  String get showFileReload => 'Επαναφόρτωση';
  @override
  String showReloaded(String? film, {required bool outputsKept}) => [
        'Το αρχείο προβολής φορτώθηκε ξανά.',
        if (film != null) 'Η «$film» συνεχίζει να παίζει όπως είναι (μια αλλαγή ήχου στο αρχείο: Εφαρμογή τώρα στο Ήχος και γλώσσες).',
        if (outputsKept) 'Το αρχείο έχει άλλον προβολέα ή άλλη έξοδο ήχου: ισχύει μετά την ταινία.',
      ].join(' ');
  @override
  String get rehearsalResetTitle => 'Επαναφορά μετά την πρόβα;';
  @override
  String rehearsalResetBody(String? first) => [
        'Το πρόγραμμα ξεχνά ό,τι έπαιξε στην πρόβα: το Επόμενο και το Τώρα παίζει ξεκινούν ξανά από το πρώτο στοιχείο'
            '${first == null ? '' : ' («$first»)'}, τα σημάδια «έπαιξε» φεύγουν και οι σημερινές προγραμματισμένες εκκινήσεις σχεδιάζονται ξανά',
        '(μια εκκίνηση που δεν έχει έρθει οπλίζεται στην ώρα της όπως πάντα· μια που η ώρα της πέρασε μένει χαμένη). Το αρχείο προβολής δεν αλλάζει.',
      ].join(' ');
  @override
  String get rehearsalResetYes => 'Επαναφορά';
  @override
  String rehearsalResetDone(String? first) =>
      'Επαναφορά μετά την πρόβα: το Επόμενο φορτώνει ${first == null ? 'το πρώτο στοιχείο' : '«$first»'}· οι σημερινές προγραμματισμένες εκκινήσεις σχεδιάστηκαν ξανά.';
  @override
  String get subBigger => 'Μεγαλύτερα';
  @override
  String get subSmaller => 'Μικρότερα';
  @override
  String subBiggerTip(SubRole r, double size) => '${r == SubRole.bottom ? 'Κάτω' : 'Πάνω'} υπότιτλοι μεγαλύτεροι (τώρα '
      '${size.round()} px στα 1080), μόνο για αυτή την ταινία (αποθηκεύεται μαζί της στο αρχείο προβολής)';
  @override
  String subSmallerTip(SubRole r, double size) => '${r == SubRole.bottom ? 'Κάτω' : 'Πάνω'} υπότιτλοι μικρότεροι (τώρα '
      '${size.round()} px στα 1080), μόνο για αυτή την ταινία (αποθηκεύεται μαζί της στο αρχείο προβολής)';
  @override
  String get subSizeFilmTop => 'Ένα κομμάτι υποτίτλων μέσα στην ταινία στο πάνω μέρος δείχνεται στο μέγεθος της κάτω γραμμής: '
      'το πρόγραμμα (mpv 0.40) δεν έχει δικό του μέγεθος γι’ αυτό. Το πάνω μέγεθος ισχύει για αρχεία υποτίτλων.';
  @override
  String subLookSet(SubRole r, String what) =>
      '${r == SubRole.bottom ? 'Κάτω' : 'Πάνω'} υπότιτλοι: $what (αποθηκεύτηκε στο αρχείο προβολής).';
  @override
  String subLookTitle(SubRole r) => '${r == SubRole.bottom ? 'Κάτω' : 'Πάνω'} υπότιτλοι';

  // Timed starts
  @override
  String get timedStart => 'Προγραμματισμένη έναρξη';
  @override
  String get noMoreStarts => 'Δεν υπάρχουν άλλες προγραμματισμένες ενάρξεις σε αυτή την προβολή.';
  @override
  String startStatus(StartStatus s) => switch (s) {
        StartStatus.waiting => 'ΑΝΑΜΟΝΗ',
        StartStatus.blocked => 'ΕΜΠΟΔΙΖΕΤΑΙ',
        StartStatus.armed => 'ΣΕ ΕΤΟΙΜΟΤΗΤΑ',
        StartStatus.due => 'GO ΤΩΡΑ',
        StartStatus.started => 'ΞΕΚΙΝΗΣΕ',
        StartStatus.missed => 'ΧΑΘΗΚΕ',
        StartStatus.disarmed => 'ΧΩΡΙΣ ΕΤΟΙΜΟΤΗΤΑ',
        StartStatus.failed => 'Η ΕΤΟΙΜΟΤΗΤΑ ΑΠΕΤΥΧΕ',
      };

  // A status as a word inside a row (small letters, with their accents).
  @override
  String startStatusWord(StartStatus st) => switch (st) {
        StartStatus.waiting => 'αναμονή',
        StartStatus.blocked => 'εμποδίζεται',
        StartStatus.armed => 'σε ετοιμότητα',
        StartStatus.due => 'GO τώρα',
        StartStatus.started => 'ξεκίνησε',
        StartStatus.missed => 'χάθηκε',
        StartStatus.disarmed => 'χωρίς ετοιμότητα',
        StartStatus.failed => 'η ετοιμότητα απέτυχε',
      };
  @override
  String startMode(StartMode m) =>
      m == StartMode.auto ? 'ξεκινά μόνη της στην ώρα της' : 'περιμένει το GO (Space) στην ώρα της';
  @override
  String plannedTime(AthensTime t) => '${t.hms} ${zone(t)}, ${date(t)}';
  @override
  String startDetail(TimedStart t, PlayerState st, int armMin) => switch (t.status) {
        StartStatus.waiting =>
          'ετοιμότητα στις ${AthensTime(t.planned.subtract(Duration(minutes: armMin))).hms}: η ταινία φορτώνεται σε παύση, '
              'ο προβολέας μένει ${st.show.holdingPicture == null && !st.show.slideOn ? 'σε μαύρο' : 'στην εικόνα αναμονής'}',
        StartStatus.armed => 'η ταινία φορτωμένη στο πρώτο καρέ της${st.audioOk ? ', ο ήχος ελέγχθηκε' : ''}· '
            'ο προβολέας δείχνει ${st.armedOnHolding ? 'την εικόνα αναμονής' : 'μαύρο'}· το A ακυρώνει την ετοιμότητα',
        StartStatus.due => t.why == null ? 'Το Space την ξεκινά τώρα' : msg(t.why!),
        _ => t.why == null ? '' : msg(t.why!),
      };
  @override
  String dayNote(AthensTime t) => 'χωρίς ημερομηνία στο αρχείο προβολής: οι ώρες είναι για ${date(t)}';
  @override
  String clockLine(ClockStatus? c) => c == null ? 'ρολόι: δεν ελέγχθηκε ακόμη' : 'ρολόι: ${msg(c.summaryMsg)}';
  @override
  String goTitle(TimedStart t) =>
      AppStrings.heldWhyOf(t) != null ? 'Η «${t.title}» δεν ξεκίνησε μόνη της στις ${t.plannedLocal.hm}' : 'GO: ${t.title}';
  @override
  String goBody(TimedStart t) {
    final held = AppStrings.heldWhyOf(t);
    if (held != null) return '${heldTimed(held)} Το Space την ξεκινά.';
    return t.why == null ? 'Ήρθε η ώρα της, ${t.plannedLocal.hms}. Το Space την ξεκινά.' : msg(t.why!);
  }

  @override
  String heldTimed(Msg why) {
    final problem = why.args['problem'];
    String noStop(String s) => s.endsWith('.') ? s.substring(0, s.length - 1) : s;
    if (why.code == 'engine.audio_failed' && problem is Msg) return 'Ο έλεγχος ήχου βρήκε πρόβλημα: ${noStop(msg(problem))}.';
    return '${noStop(msg(why))}.';
  }
  @override
  String missedTitle(ScheduleAlert a) => 'ΧΑΜΕΝΗ ΕΝΑΡΞΗ: ${a.title}';
  @override
  String missedBody(ScheduleAlert a, {required bool canStart}) =>
      'Έπρεπε να ξεκινήσει στις ${a.plannedLocal.hms} και δεν ξεκίνησε: ${msg(a.why)}. Τίποτα δεν ξεκινά πια μόνο του. '
      '${canStart ? 'Το Space την ξεκινά τώρα. ' : ''}Το Esc κλείνει αυτό το μήνυμα.';
  @override
  String disarmedTitle(ScheduleAlert a) => 'ΧΩΡΙΣ ΕΤΟΙΜΟΤΗΤΑ: ${a.title}';
  @override
  String disarmedBody(ScheduleAlert a) =>
      'Για τις ${a.plannedLocal.hms}: ${msg(a.why)} Το Esc κλείνει αυτό το μήνυμα.';
  @override
  String moreAlerts(int n) => '${n == 1 ? '1 ακόμη' : '$n ακόμη'} στη λίστα';
  @override
  String timedRowStatus(TimedStart t) => switch (t.status) {
        StartStatus.started => t.why == null ? 'ξεκίνησε' : msg(t.why!),
        _ => startStatusWord(t.status),
      };
  @override
  String timeNote(TimedStart t) => t.timeWhy == null ? '' : msg(t.timeWhy!);

  // Crash resume
  @override
  String resumeTitle(ResumePoint p) => 'ΣΥΝΕΧΕΙΑ; ${p.title}';
  @override
  String resumeBody(ResumePoint p) =>
      'Ήταν στο ${formatClock(p.position)} όταν σταμάτησε το Show Player ή το mpv (γράφτηκε στις ${AthensTime(p.at).hms}). '
      'Το R τη φορτώνει εκεί, σε παύση, με BLACKOUT· μετά το B δείχνει την εικόνα και το Space την παίζει. Esc: όχι.';
  @override
  String get nothingToResume => 'Δεν υπάρχει κάτι για συνέχεια.';

  // Pre-show checks
  @override
  String get checksTitle => 'Έλεγχοι πριν την προβολή';
  @override
  String get checksRunAgain => 'Ξανά';
  @override
  String get checksReadOnly => 'Οι έλεγχοι μόνο διαβάζουν: καμία ρύθμιση των Windows δεν αλλάζει χωρίς το κλικ σας.';
  @override
  String checksSummary(bool running, bool none, CheckSummary s) {
    if (running) return 'Έλεγχοι: σε εξέλιξη';
    if (none) return 'Έλεγχοι: δεν έγιναν ακόμη';
    if (s.fail == 0 && s.warn == 0) return 'Έλεγχοι: όλα εντάξει';
    return 'Έλεγχοι: ${[if (s.fail > 0) '${s.fail} για διόρθωση', if (s.warn > 0) '${s.warn} για προσοχή'].join(', ')}';
  }

  @override
  String checksRunning(String what) => 'Έλεγχος${what.isEmpty ? '' : ': $what'} ...';
  @override
  String checksHeadline(CheckSummary s, String? at) =>
      '${s.fail} για διόρθωση, ${s.warn} για προσοχή, ${s.pass} εντάξει'
      '${s.info > 0 ? ', ${s.info} δεν ελέγχονται εδώ' : ''}${at == null ? '' : ' (έλεγχος στις $at)'}';
  @override
  String checkStatus(CheckStatus s) => switch (s) {
        CheckStatus.pass => 'ΕΝΤΑΞΕΙ',
        CheckStatus.warn => 'ΠΡΟΣΟΧΗ',
        CheckStatus.fail => 'ΔΙΟΡΘΩΣΗ',
        CheckStatus.info => 'ΠΛΗΡΟΦ.',
      };
  @override
  String checkSection(CheckSection s) => switch (s) {
        CheckSection.laptop => 'Ο φορητός',
        CheckSection.projector => 'Ο προβολέας',
        CheckSection.sound => 'Ο ήχος και το Inclusia',
        CheckSection.films => 'Οι ταινίες',
        CheckSection.hall => 'Η αίθουσα',
      };
  @override
  String checkFix(String fix) => 'Διόρθωση: $fix';
  @override
  String checkFixButton(String action) {
    final to = powerPlanOfAction(action);
    if (to != null) return 'Αλλαγή σε ${elPlanName(to, to)}';
    if (action == projectorFindAction) return 'Εύρεση τώρα';
    if (action == projectorFullScreenAction) return 'Πλήρης οθόνη';
    if (action == pjlinkPowerOnAction) return 'Άναμμα';
    if (action == pjlinkOpenAction) return 'Άνοιγμα εικόνας';
    if (pjlinkInputOfAction(action) != null) return 'Αλλαγή εισόδου';
    if (prepItemsOfAction(action)?.contains('refresh') ?? false) return 'Αλλαγή συχνότητας';
    return 'Διόρθωση';
  }

  @override
  String checkFixWill(String action) {
    final to = powerPlanOfAction(action);
    if (to != null) return 'Το κουμπί αλλάζει το σχέδιο παροχής ενέργειας σε ${elPlanName(to, to)}.';
    if (action == projectorFindAction) {
      return 'Το κουμπί αναζητά τον προβολέα τώρα: τη διεύθυνση της προηγούμενης φοράς, την απάντηση του δικτύου, μετά σάρωση.';
    }
    if (action == projectorFullScreenAction) return 'Το κουμπί βάζει την εικόνα του προβολέα σε πλήρη οθόνη στην οθόνη του.';
    if (action == pjlinkPowerOnAction) return 'Το κουμπί ανάβει τον προβολέα μέσω δικτύου (PJLink)· χρειάζεται ένα λεπτό για να ζεσταθεί.';
    if (action == pjlinkOpenAction) return 'Το κουμπί ανοίγει την εικόνα του προβολέα μέσω δικτύου (PJLink, AV mute κλειστό).';
    if (pjlinkInputOfAction(action) case final c?) {
      return 'Το κουμπί αλλάζει τον προβολέα στην είσοδο της αίθουσας $c (${PjlinkInput(c).label}) μέσω δικτύου (PJLink).';
    }
    final items = prepItemsOfAction(action) ?? const [];
    final what = [
      for (final i in items)
        switch (i) {
          'sleep' => 'ορίζει την αναστολή σε «ποτέ»',
          'hibernate' => 'ορίζει την αδρανοποίηση σε «ποτέ»',
          'display_off' => 'ορίζει οι οθόνες να μη σβήνουν ποτέ',
          'lid' => 'ορίζει το κλείσιμο του καπακιού να μην κάνει τίποτα',
          'usb_suspend' => 'απενεργοποιεί την επιλεκτική αναστολή USB',
          'screensaver' => 'απενεργοποιεί την προφύλαξη οθόνης',
          'refresh' => 'αλλάζει την οθόνη του προβολέα στη χαμηλότερη συχνότητα ανανέωσης που ταιριάζει σε όλες τις ταινίες',
          'disk_idle' => 'ορίζει οι σκληροί δίσκοι να μη σβήνουν ποτέ',
          'resolution' => 'ορίζει την οθόνη του προβολέα σε 1920x1080',
          _ => i,
        },
    ];
    if (what.isEmpty) return '';
    return 'Το κουμπί ${what.join(' και ')} (με ρεύμα και με μπαταρία, όπου ισχύει)· η Επαναφορά του φορητού το επαναφέρει.';
  }

  @override
  String get checkFixSafe => 'Διόρθωση των ασφαλών';
  @override
  String checkFixSafeTip(int n) => n == 1
      ? 'Κάνει τη 1 διόρθωση που μπορεί να κάνει μόνο του το πρόγραμμα (καμία δεν θέλει δικαιώματα διαχειριστή)'
      : 'Κάνει τις $n διορθώσεις που μπορεί να κάνει μόνο του το πρόγραμμα (καμία δεν θέλει δικαιώματα διαχειριστή)';

  @override
  String checkFixFailed(String why) => 'Η αλλαγή δεν έγινε: $why';
  @override
  String get checkFixNotDuringFilm => 'Όχι όσο υπάρχει φορτωμένη ταινία: αλλάξτε το μετά.';


  // Show log
  @override
  String get reportFailed => 'Δεν υπάρχει ακόμη ημερολόγιο προβολής για σήμερα, ή η αναφορά δεν γράφτηκε.';

  // Kit panel
  @override
  String get kit => 'Inclusia';
  @override
  String get kitNone => 'Κανένα Inclusia σε αυτό το αρχείο προβολής.';
  @override
  String kitState(KitView k) => switch (k.state) {
        'on_air' => 'ΣΤΟΝ ΑΕΡΑ',
        'show' => k.onAir ? 'ΛΕΙΤΟΥΡΓΙΑ ΠΡΟΒΟΛΗΣ, ΣΤΟΝ ΑΕΡΑ' : 'ΛΕΙΤΟΥΡΓΙΑ ΠΡΟΒΟΛΗΣ',
        'setup' => 'ΡΥΘΜΙΣΕΙΣ',
        _ => k.state == null ? '-' : caps(k.state!),
      };
  @override
  String get kitOffline => 'ΤΟ INCLUSIA ΔΕΝ ΑΠΑΝΤΑ';
  @override
  String kitOfflineFor(String? error) => kitSlowAnswer(error) ? 'ΤΟ INCLUSIA ΑΡΓΕΙ ΝΑ ΑΠΑΝΤΗΣΕΙ' : kitOffline;
  @override
  String kitOfflineSince(String time, String reason) => 'από τις $time: ${kitReason(reason)}';
  @override
  String get kitStale => 'Οι τελευταίες γνωστές τιμές:';
  @override
  String get card => 'Κάρτα';
  @override
  String cardLine(KitView k) => k.hub?.usb.waitingForLaptop == true
      ? 'αναμονή για laptop:\nθύρα USB-A 1 (8 κανάλια) ή H2 (4 κανάλια)'
      : '${k.card ?? '-'}${k.hub?.usb.port == null ? '' : ' στη θύρα ${k.hub!.usb.port}'}\n'
          '${k.usbState ?? '-'}${k.underruns == null ? '' : ', ${k.underruns} διακοπές (underruns)'}';
  @override
  KitText get kt => const KitTextEl();
  @override
  UsText get us => const UsTextEl();
  @override
  HelpText get hp => const HelpTextEl();
  @override
  SettingsText get se => const SettingsTextEl();

  @override
  VenueText get ve => const VenueTextEl();

  @override
  ProgrammeText get pg => const ProgrammeTextEl();

  @override
  LightsText get li => const LightsTextEl();

  @override
  SoundText get so => const SoundTextEl();
  @override
  CardText get sc => const CardTextEl();

  @override
  CaptionsText get cc => const CaptionsTextEl();

  @override
  DcpText get dcp => const DcpTextEl();
  @override
  VoiceText get vo => const VoiceTextEl();
  @override
  SpokenText get sp => const SpokenTextEl();
  @override
  PlaylistText get pl => const PlaylistTextEl();
  @override
  ProjectorFindText get pf => const ProjectorFindTextEl();
  @override
  DayText get dy => const DayTextEl();
  @override
  PartCText get pc => const PartCTextEl();
  @override
  P17Text get p17 => const P17TextEl();

  @override
  TracksText get tk => const TracksTextEl();
  @override
  String get streams => 'Μεταδόσεις';
  @override
  String air(String a) => switch (a) {
        'on_air' => 'στον αέρα',
        'starting' => 'ξεκινά',
        'error' => 'ΣΦΑΛΜΑ',
        'no_link' => 'ΧΩΡΙΣ ΣΥΝΔΕΣΗ',
        _ => 'κλειστή',
      };
  @override
  String get phones => 'Κινητά που ακούν';
  @override
  String phonesValue(KitView k) => k.directOn
      ? (k.hub?.direct == null ? '${k.phones ?? 0}' : '${k.phones ?? 0} (χωρούν ${k.hub!.direct!.cap})')
      : 'απευθείας αντίγραφα κλειστά';
  @override
  String get audienceWifi => 'Wi-Fi κοινού';
  @override
  String get kitAlarms => 'Συναγερμοί';
  @override
  String get none => 'κανένας';
  @override
  String get presentationT => 'Χρόνος T';
  @override
  String presentationValue(int? t) => t == null || t == 0 ? 'δεν αναφέρεται' : '$t ms';
  @override
  String get auracastLatency => 'Καθυστέρηση Auracast';
  @override
  String get bluetoothChannels => 'Κανάλια Bluetooth';
  @override
  String get encoderCard => 'Κάρτα κωδικοποιητή';
  @override
  String get phonePlan => 'Ροές κινητών';
  @override
  String encoderCardLine(String text) => 'Κάρτα κωδικοποιητή: $text';
  @override
  @override
  String get usbInput => 'Είσοδος USB (dBFS)';
  @override
  String meterFeed(KitView k) => switch (k.feed) {
        KitFeed.events => 'ζωντανά, κάθε 0,2 s',
        KitFeed.polling => 'με ερωτήσεις: ${k.feedNote == null ? 'χωρίς ροή γεγονότων' : kitReason(k.feedNote!)}',
        null => '',
      };
  @override
  String get noMeters => 'το Inclusia δεν στέλνει μετρητές';
  @override
  String get metersOffline => 'χωρίς μετρητές όσο το Inclusia δεν απαντά';

  // The holding slide (P4)
  @override
  String get holdingSlide => 'Η εικόνα αναμονής από το πρότυπο (η διαφάνεια αναμονής)';
  @override
  String get holdingSlideHint => 'ο τίτλος, η επόμενη ταινία και η ώρα της, το Wi-Fi και η εφαρμογή ως κωδικοί QR (από το '
      'Inclusia), στα ελληνικά και στα αγγλικά· φτιάχνεται ξανά όταν αλλάζει η επόμενη ταινία. Όχι: η εικόνα αναμονής από πάνω';

  // Cues (P4)
  @override
  String get promptTitle => 'CUE';
  @override
  String get promptDone => 'Έγινε';
  @override
  String promptSemantics(String text) => 'Υπενθύμιση: $text. Πατήστε D όταν γίνει.';
  @override
  String promptWhere(String title, String at, String time, int more) =>
      '$title, στο $at, από τις $time${more > 0 ? '  ·  ${more == 1 ? '1 ακόμη' : '$more ακόμη'} μετά από αυτή' : ''}';
  @override
  String get noPrompt => 'Δεν υπάρχει υπενθύμιση για επιβεβαίωση.';
  @override
  String cueLine(ShowItem item) {
    final osc = item.cues.where((c) => c.osc != null).length;
    final prompts = item.cues.where((c) => c.prompt != null).length;
    final other = item.cues.length - osc - prompts;
    return 'cue: ${[
      if (osc > 0) '$osc OSC',
      if (prompts > 0) elCount(prompts, 'υπενθύμιση', 'υπενθυμίσεις'),
      if (other > 0) '$other που δεν υποστηρίζονται εδώ',
    ].join(', ')} (${item.cues.map((c) => c.at.text).join(', ')})';
  }

  // The kit's controls (P4)
  @override
  String get kitControl => 'Χειρισμός (μέσω του Inclusia)';
  @override
  String get kitStart => 'Έναρξη μεταδόσεων';
  @override
  String get kitStop => 'Διακοπή μεταδόσεων';
  @override
  String get kitShowOn => 'Λειτουργία προβολής';
  @override
  String get kitShowOff => 'Έξοδος από τη λειτουργία προβολής';
  @override
  String get kitT => 'Αλλαγή του T';
  @override
  String get kitShowLocked =>
      'Λειτουργία προβολής: οι ρυθμίσεις του Inclusia είναι κλειδωμένες (μόνο ΔΙΑΚΟΠΗ και έξοδος από τη λειτουργία προβολής).';
  @override
  String get kitControlOffline => 'Το Inclusia δεν απαντά: τίποτα δεν μπορεί να σταλεί.';
  @override
  String kitPending(KitPending p) =>
      'Αναμονή για πάτημα στην οθόνη αφής του Inclusia: "${p.what}"${p.expiresMs == null ? '' : ' (απομένουν ${(p.expiresMs! / 1000).ceil()} s)'}'
      '${p.origin == null ? '' : ', το ζήτησε: ${p.origin}'}';
  @override
  String directSetting(KitView k) =>
      'Αντίγραφα στα κινητά: ${k.directSettingOn! ? 'ναι${k.directMaxCopies == null ? '' : ', έως ${k.directMaxCopies}'}' : 'όχι'} '
      '(ρυθμίζεται στο control.ini του Inclusia· το control API δεν το αλλάζει)';
  @override
  String get hubAsks => 'Το Inclusia ρωτά';
  @override
  String get filmLoadedAsks => 'Υπάρχει ταινία στον προβολέα';
  @override
  String hubImpact(List<String> impact, List<int> restarts) =>
      'Τι αλλάζει: ${impact.join(', ')}${restarts.isEmpty ? '' : '· μεταδόσεις που ξεκινούν ξανά: ${restarts.join(', ')}'}';
  @override
  String get presentationTitle => 'Ο χρόνος παρουσίασης T';
  @override
  String get presentationApply => 'Εφαρμογή';
  @override
  String get presentationRange => '0 = κλειστός, αλλιώς 100..2000 ms';
  @override
  String presentationExplain(int current) =>
      'Το T είναι του Inclusia: ό,τι ακούει το κοινό παίζει T μετά την έξοδο του ήχου από αυτόν τον φορητό (ADR-0015). '
      'Τώρα ${current == 0 ? 'κλειστός' : '$current ms'}. Το πρόγραμμα διαβάζει το ενεργό προφίλ, το γράφει με το νέο T στη '
      'βιβλιοθήκη προφίλ του Inclusia ως show-player.ini και το εφαρμόζει· στον αέρα το Inclusia ρωτά πρώτα. Η επόμενη ταινία παίρνει '
      'τη νέα προπορεία.';
  @override
  String get kitPinTitle => 'Το PIN του Inclusia';
  @override
  String get kitPin => 'PIN (6 έως 12 ψηφία)';
  @override
  String get kitPinHint => 'κρατιέται ως το κλείσιμο του προγράμματος, δεν αποθηκεύεται ποτέ';
  @override
  String get kitPinSend => 'Αποστολή';
  @override
  String get silent => 'σιωπή';
  @override
  String get clip => 'CLIP';
  @override
  String get simulated => 'προσομοίωση του Inclusia';

  // Safety bar
  @override
  String get outputLocked => 'Ο προβολέας κρατιέται για την προβολή';
  @override
  String get outputFree => 'Ο προβολέας είναι ελεύθερος';
  @override
  String projectorLine(ProjectorConfig p) =>
      'προβολέας: ${p.screen == null ? 'η προεπιλεγμένη οθόνη' : 'οθόνη ${p.screen}'}${p.fullscreen ? '' : ', σε παράθυρο'}';
  @override
  String projectorWindowLine(bool fullScreen) => fullScreen
      ? 'προβολέας: πλήρης οθόνη σε αυτή την οθόνη (Esc μέσα του: παράθυρο)'
      : 'προβολέας: παράθυρο (Shift+F11: πλήρης οθόνη)';
  @override
  String audioLine(AudioConfig a) => switch (a.output) {
        AudioOutput.none => 'ήχος: NULL (χωρίς ήχο)',
        AudioOutput.laptop =>
          'ήχος: ΦΟΡΗΤΟΣ ${a.laptopOutput ?? '(ακουστικά, αλλιώς ηχεία)'}, η 1η εκδοχή στερεοφωνικά - ΟΧΙ το Inclusia',
        AudioOutput.hub when a.isAuto => 'Ήχος: ${a.deviceName ?? 'κάρτα του Inclusia (δεν βρέθηκε)'}',
        AudioOutput.hub => 'ήχος: Inclusia ${a.channels}ch αποκλειστικά',
        AudioOutput.hall => 'Ήχος (χωρίς Inclusia): ${a.deviceName ?? 'καμία συσκευή ήχου'}',
        AudioOutput.auto => 'Ήχος: αυτόματα (δεν επιλέχθηκε: χωρίς ήχο)',
        AudioOutput.card => 'Κάρτα ήχου: ${a.card?.name ?? 'δεν επιλέχθηκε'}${a.card == null ? '' : ', ${a.card!.channels} έξοδοι, αποκλειστικά'}',
      };
  @override
  String audioWhy(AudioConfig a, Msg? note, {double gainDb = 0}) {
    final why = switch (a.output) {
      AudioOutput.hub when a.isAuto => a.device == null
          ? 'Αυτόματα: είναι συνδεδεμένο κάτι σαν κάρτα του Inclusia, αλλά δεν ξέρουμε ποια: δείτε τον έλεγχο πριν την προβολή.'
          : 'Αυτόματα: η κάρτα ήχου USB του Inclusia είναι συνδεδεμένη (βρέθηκε από το USB ID της): οι ταινίες παίζουν στο Inclusia, '
              'αποκλειστικά, ${a.channels} κανάλια· τα κινητά και το Auracast παίρνουν τις εκδοχές τους.',
      AudioOutput.hall => '${a.isAuto ? 'Αυτόματα: η κάρτα ήχου USB του Inclusia δεν είναι συνδεδεμένη' : 'Μόνο η έξοδος της αίθουσας'}: '
          'κάθε ταινία παίζει τον δικό της κύριο ήχο (ένα έτοιμο master: την 1η εκδοχή του) στο ${a.deviceName ?? 'καμία συσκευή ήχου'}, '
          '${_layoutEl(a.hallLayout)}, κοινόχρηστα, ${hallHowWords(a)}· χωρίς προπορεία. Τα κινητά και το Auracast δεν παίρνουν τίποτα.'
          '${a.isAuto ? ' Συνδέστε το Inclusia: ο ήχος πηγαίνει σε αυτό ανάμεσα σε ταινίες.' : ''}',
      AudioOutput.card => '${a.card == null ? 'Μια πολυκάναλη κάρτα ήχου, δεν επιλέχθηκε ακόμα' : a.device == null ? 'Η ${a.card!.name} δεν είναι συνδεδεμένη' : a.card!.name}: '
          'οι εκδοχές κάθε ταινίας πηγαίνουν στις εξόδους της κάρτας όπως λέει η Δρομολόγησή της (Ρυθμίσεις > Ήχος), αποκλειστικά, 48 kHz· '
          'χωρίς προπορεία. Τα κινητά και το Auracast δεν παίρνουν τίποτα (χρειάζονται το Inclusia).',
      _ => audioLine(a),
    };
    final routes = soundRoutes(a, gainDb);
    final all = routes == null ? why : '$why\n$routes';
    return note == null ? all : '$all\n${msg(note)}';
  }

  @override
  String? soundRoutes(AudioConfig a, double gainDb) {
    if (a.output == AudioOutput.hub) {
      return 'Κάθε ήχος πηγαίνει στην κάρτα του Inclusia: οι ταινίες, η μουσική του διαλείμματος και της προ-προβολής, οι ανακοινώσεις, '
          'ο έλεγχος ήχου.${gainDb != 0 ? ' Η στάθμη του χώρου (${gainText(gainDb)}) είναι για την έξοδο της αίθουσας: δεν εφαρμόζεται.' : ''}';
    }
    if (!a.isHall || a.device == null) return null;
    final surround = hallLayoutCount(a.hallLayout) >= 6;
    return 'Κάθε ήχος πηγαίνει στο ${a.deviceName}: οι ταινίες· η μουσική του διαλείμματος, της προ-προβολής και των διαφανειών '
        '(${surround ? 'εμπρός αριστερά και δεξιά' : 'και στις δύο πλευρές'})· οι ανακοινώσεις (${surround ? 'το κεντρικό ηχείο' : 'και στις δύο πλευρές'})· '
        'ο έλεγχος ήχου (τα ηχεία της αίθουσας). Η στάθμη του χώρου: ${gainText(gainDb)}'
        '${gainDb > 0 ? ' (ένας περιοριστής κρατά τις κορυφές στα -1 dBFS)' : ''}.';
  }

  static String _layoutEl(String l) => l == 'stereo' ? 'στερεοφωνικά' : l;

  @override
  String hallHowWords(AudioConfig a) => switch (a.hallHow) {
        'chosen' => 'η έξοδος που επιλέχθηκε στις Ρυθμίσεις > Ήχος',
        'chosen_missing' => 'το «${a.hallOutput}» δεν είναι συνδεδεμένο: η προεπιλεγμένη έξοδος των Windows',
        'first' => 'η πρώτη έξοδος (τα Windows δεν ορίζουν προεπιλογή)',
        'none' => 'καμία έξοδος εκτός από την κάρτα του Inclusia',
        _ => 'η προεπιλεγμένη έξοδος των Windows',
      };

  // Shortcut sheet
  @override
  String get shortcutsTitle => 'Πλήκτρα';
  @override
  String get shortcutsAsks => 'ρωτά πρώτα όσο παίζει ταινία';
  @override
  String get close => 'Κλείσιμο';

  // Show files
  @override
  String get openShowTitle => 'Άνοιγμα αρχείου προβολής';
  @override
  String get showFiles => 'Αρχεία προβολής';
  @override
  String showProblems(String path) => 'Αυτό το αρχείο προβολής δεν μπορεί να χρησιμοποιηθεί: $path';

  // The playlist editor (P3b)
  @override
  String get showMenu => 'Αρχείο προβολής';
  @override
  String get showMenuHint => 'Το αρχείο προβολής: άνοιγμα, νέο, αποθήκευση ως, ρυθμίσεις';
  @override
  String get add => 'Προσθήκη';
  @override
  String get edit => 'Επεξεργασία';
  @override
  String get remove => 'Αφαίρεση';
  @override
  String get up => 'Πάνω';
  @override
  String get down => 'Κάτω';
  @override
  String get filmFiles => 'Ταινίες και ήχος';
  @override
  String get subtitleFiles => 'Υπότιτλοι';
  @override
  String get pictureFiles => 'Εικόνες';
  @override
  String get allFiles => 'Όλα τα αρχεία';
  @override
  String get choose => 'Επιλογή...';
  @override
  String get clear => 'Καθαρισμός';
  @override
  String get noShowToEdit => 'Ανοίξτε πρώτα ένα αρχείο προβολής (Ctrl+O) ή φτιάξτε ένα νέο (Ctrl+N).';
  @override
  String get nothingSelected => 'Επιλέξτε πρώτα ένα στοιχείο (Πάνω, Κάτω).';
  @override
  String get editingOff => 'Η επεξεργασία της λίστας δεν είναι διαθέσιμη εδώ.';
  @override
  String lockedForShows(PlayerAction a) => switch (a) {
        PlayerAction.newShow => 'Σταματήστε πρώτα την ταινία: νέα προβολή δεν ανοίγει όσο υπάρχει φορτωμένη ταινία.',
        _ => 'Σταματήστε πρώτα την ταινία: η προβολή δεν αποθηκεύεται σε άλλο αρχείο ούτε ανοίγει όσο υπάρχει φορτωμένη ταινία.',
      };
  @override
  String added(int n, String? first) => n == 1 ? 'Προστέθηκε: $first' : 'Προστέθηκαν $n ταινίες';
  @override
  String droppedSkipped(List<String> names) =>
      'Δεν προστέθηκαν (όχι αρχείο ταινίας ή ήχου, ή φάκελος): ${names.join(', ')}. '
      'Ταινίες και ήχος: ${filmExtensions.join(', ')}';
  @override
  String get dropHere => 'Αφήστε εδώ τις ταινίες';
  @override
  String removeTitle(ShowItem it) => 'Αφαίρεση του "${it.displayTitle}" από τη λίστα;';
  @override
  String get removeBody => 'Το αρχείο της ταινίας μένει στον δίσκο. Το αρχείο προβολής αποθηκεύεται αμέσως.';
  @override
  String get saved => 'Αποθηκεύτηκε στο αρχείο προβολής.';
  @override
  String editTitle(ShowItem it) => 'Επιθεωρητής: ${it.displayTitle}';
  @override
  String itemId(String id) => 'id $id';
  @override
  String get title => 'Τίτλος';
  @override
  String get titleHint => 'κενό = το όνομα του αρχείου της ταινίας';
  @override
  String get film => 'Ταινία';
  @override
  String filmLocked(bool armed) => armed
      ? 'ΕΞΟΔΟΣ ΚΛΕΙΔΩΜΕΝΗ: σε ετοιμότητα για την έναρξή της, η ταινία δεν αλλάζει'
      : 'ΕΞΟΔΟΣ ΚΛΕΙΔΩΜΕΝΗ: στον προβολέα, η ταινία δεν αλλάζει ώσπου να σταματήσει';
  @override
  String get subtitleFilesLabel => 'Αρχεία υποτίτλων';
  @override
  String get noSubtitles => 'κανένα';
  @override
  String get addSubtitles => 'Προσθήκη υποτίτλων...';
  @override
  String trackLabel(SubRole r) => r == SubRole.bottom ? 'Κάτω κομμάτι' : 'Πάνω κομμάτι';
  @override
  String get trackNone => 'κανένα';

  // The film's own subtitle tracks (P10)
  @override
  String get trackFilmDefault => 'η επιλογή της ίδιας της ταινίας (αναγκαστικό ή προεπιλεγμένο κομμάτι)';
  @override
  String trackFileItem(int n, String name) => 'Αρχείο $n: $name';
  @override
  String filmTrackItem(FilmSubTrack t) =>
      'Κομμάτι ταινίας #${t.index + 1}: ${filmTrackWords(t.lang, t.title, t.codec, forced: t.forced, isDefault: t.isDefault)}';
  @override
  String filmTrackGoneItem(EmbeddedSub e) =>
      'Κομμάτι ταινίας #${e.index + 1}: ${filmTrackWords(e.lang, e.title, e.codec)} (δεν βρέθηκε στην ταινία)';
  @override
  String filmTrackWords(String? lang, String? title, String? codec, {bool forced = false, bool isDefault = false}) => [
        lang == null ? 'χωρίς γλώσσα' : '${langName(lang)} ($lang)',
        if (title != null) '«$title»',
        '${subKind(subKindOf(codec))}: ${subCodecName(codec)}',
        if (forced) 'αναγκαστικό',
        if (isDefault) 'προεπιλογή',
      ].join(', ');
  @override
  String subKind(SubKind k) => k == SubKind.picture ? 'εικόνα' : 'κείμενο';
  @override
  String langName(String code) => _langNamesEl[code.toLowerCase()] ?? code;
  static const _langNamesEl = {
    'ell': 'Ελληνικά', 'gre': 'Ελληνικά', 'el': 'Ελληνικά', 'eng': 'Αγγλικά', 'en': 'Αγγλικά', //
    'fra': 'Γαλλικά', 'fre': 'Γαλλικά', 'fr': 'Γαλλικά', 'deu': 'Γερμανικά', 'ger': 'Γερμανικά', 'de': 'Γερμανικά',
    'spa': 'Ισπανικά', 'es': 'Ισπανικά', 'ita': 'Ιταλικά', 'it': 'Ιταλικά', 'por': 'Πορτογαλικά', 'pt': 'Πορτογαλικά',
    'tur': 'Τουρκικά', 'tr': 'Τουρκικά', 'ara': 'Αραβικά', 'ar': 'Αραβικά', 'rus': 'Ρωσικά', 'ru': 'Ρωσικά',
    'ukr': 'Ουκρανικά', 'uk': 'Ουκρανικά', 'bul': 'Βουλγαρικά', 'bg': 'Βουλγαρικά', 'alb': 'Αλβανικά', 'sqi': 'Αλβανικά',
    'sq': 'Αλβανικά', 'srp': 'Σερβικά', 'sr': 'Σερβικά', 'ron': 'Ρουμανικά', 'rum': 'Ρουμανικά', 'ro': 'Ρουμανικά',
    'heb': 'Εβραϊκά', 'he': 'Εβραϊκά', 'fas': 'Περσικά', 'per': 'Περσικά', 'fa': 'Περσικά', 'zho': 'Κινεζικά',
    'chi': 'Κινεζικά', 'zh': 'Κινεζικά', 'jpn': 'Ιαπωνικά', 'ja': 'Ιαπωνικά', 'kor': 'Κορεατικά', 'ko': 'Κορεατικά',
    'nld': 'Ολλανδικά', 'dut': 'Ολλανδικά', 'nl': 'Ολλανδικά', 'pol': 'Πολωνικά', 'pl': 'Πολωνικά', 'swe': 'Σουηδικά',
    'sv': 'Σουηδικά',
  };
  @override
  String get filmTracksLabel => 'Κομμάτια υποτίτλων μέσα στην ταινία';
  @override
  String get filmTracksReading => 'Διαβάζονται τα κομμάτια της ταινίας...';
  @override
  String get filmTracksNone => 'Η ταινία δεν έχει δικά της κομμάτια υποτίτλων.';
  @override
  String filmTracksCount(int n) => n == 1 ? '1 κομμάτι υποτίτλων στην ταινία' : '$n κομμάτια υποτίτλων στην ταινία';
  @override
  String filmTracksError(String e) => 'Τα κομμάτια της ταινίας δεν διαβάστηκαν: $e';
  @override
  String get filmTracksNotRead =>
      'Δεν διαβάζονται μόνα τους όσο μια ταινία είναι στον προβολέα (ένα σύντομο mpv διαβάζει την αρχή του αρχείου).';
  @override
  String get readFilmTracks => 'Ανάγνωση κομματιών της ταινίας';
  @override
  String get notFoundShort => 'το αρχείο δεν υπάρχει';
  @override
  String get filmDefaultNote => 'Καμία επιλογή: το mpv δείχνει κομμάτι που η ταινία σημειώνει ως προεπιλογή, ή αναγκαστικό '
      'στη γλώσσα του ήχου (όπως πριν).';
  @override
  String get bottomFilmLookNote => 'Ένα κομμάτι κειμένου της ταινίας στο κάτω μέρος παίρνει την κάτω εμφάνιση της προβολής '
      '(γραμματοσειρά, μέγεθος, χρώμα, περίγραμμα ή κουτί, περιθώριο) μέσω των επιλογών κειμένου του mpv.';
  @override
  String get topFilmLookNote => 'Το πάνω κομμάτι κρατά την εμφάνιση του mpv στο πάνω μέρος: το mpv 0.40 δεν έχει επιλογές '
      'εμφάνισης για το πάνω κομμάτι (αν και το κάτω είναι κομμάτι κειμένου της ταινίας, μοιράζονται την κάτω εμφάνιση).';
  @override
  String get pictureTrackNote =>
      'Ένα κομμάτι από εικόνες (PGS, VobSub, DVB) φαίνεται όπως φτιάχτηκε: καμία εμφάνιση δεν το αλλάζει.';
  @override
  String get filmTrackGoneNote => 'Αυτό το κομμάτι δεν υπάρχει πια στην ταινία: διαλέξτε ξανά.';
  @override
  String filmTrackMovedNote(int n) =>
      'Βρέθηκε τώρα ως κομμάτι #$n της ταινίας (η ταινία ξαναφτιάχτηκε): η Αποθήκευση κρατά τη νέα θέση.';
  @override
  String get endAction => 'Στο τέλος';
  @override
  String endActionLong(EndAction a) => switch (a) {
        EndAction.next => 'ξεκινά το επόμενο στοιχείο',
        EndAction.cueNext => 'φορτώνεται το επόμενο στοιχείο (σε παύση)',
        EndAction.hold => 'μένει το τελευταίο καρέ',
        EndAction.black => 'διακοπή σε μαύρο',
        EndAction.holding => 'η εικόνα αναμονής',
      };
  @override
  String get startTime => 'Ώρα έναρξης';
  @override
  String get startTimeHint => 'ΩΩ:ΛΛ, ώρα Ελλάδας· κενό = χωρίς προγραμματισμένη έναρξη';
  @override
  String get startTimeProblem => 'Γράψτε την ώρα ως 21:07 (24ωρη μορφή)';
  @override
  String get startModeGo => 'Περιμένει το GO';
  @override
  String get startModeAuto => 'Ξεκινά μόνη της';
  @override
  String get inPoint => 'Σημείο αρχής';
  @override
  String get outPoint => 'Σημείο τέλους';
  @override
  String get timeHint => 'δευτερόλεπτα ή Ω:ΛΛ:ΔΔ.χχχ· κενό = η αρχή / το τέλος της ταινίας';
  @override
  String get fps => 'Ρυθμός καρέ';
  @override
  String get fpsHint => 'κενό = της ίδιας της ταινίας (για το timecode)';
  @override
  String get audioTrack => 'Κομμάτι ήχου';
  @override
  String get audioTrackHint => '1 = το πρώτο';
  @override
  String get cancel => 'Ακύρωση';
  @override
  String get save => 'Αποθήκευση';
  @override
  String get blackoutButton => 'BLACKOUT';
  @override
  String get problemsTitle => 'Για διόρθωση πριν την αποθήκευση:';
  @override
  String get editorKeysHint => 'Το Tab περνά από πεδίο σε πεδίο· το B είναι BLACKOUT έξω από τα πεδία κειμένου.';

  // Show settings, New show, Save as (P3b)
  @override
  String settingsTitle(PlayerAction a) => switch (a) {
        PlayerAction.newShow => 'Νέα προβολή',
        PlayerAction.saveShowAs => 'Αποθήκευση της προβολής ως',
        _ => 'Ρυθμίσεις προβολής',
      };
  @override
  String settingsSave(PlayerAction a) => a == PlayerAction.showSettings ? save : 'Επιλογή αρχείου...';
  @override
  String get showTitle => 'Τίτλος προβολής';
  @override
  String get projectorDisplay => 'Οθόνη του προβολέα';
  @override
  String get projectorDisplayHint => '0 = η πρώτη οθόνη· κενό = επιλογή του mpv';
  @override
  String get fullscreen => 'Πλήρης οθόνη στον προβολέα';
  @override
  String get soundOutput => 'Ήχος';
  @override
  String get soundHub => 'η κάρτα ήχου USB του Inclusia (αποκλειστικά)';
  @override
  String get soundNone => 'χωρίς ήχο (πρόβες)';
  @override
  String get soundAuto => 'Αυτόματα: η κάρτα του Inclusia όταν είναι συνδεδεμένη, αλλιώς η έξοδος της αίθουσας';
  @override
  String get soundHall => 'Μόνο η έξοδος της αίθουσας (χωρίς Inclusia: χωρίς κινητά, χωρίς Auracast)';
  @override
  String get hallOutput => 'Έξοδος αίθουσας (χωρίς Inclusia)';
  @override
  String get hallDefault => 'Η προεπιλεγμένη έξοδος των Windows';
  @override
  String hallMissing(String name) => '$name (δεν είναι συνδεδεμένο τώρα)';
  @override
  String soundLaptop(String name) => 'Φορητός: $name - πρόβες, ΟΧΙ το Inclusia';
  @override
  String get soundLaptopAny => 'Φορητός: ακουστικά, αλλιώς ηχεία - πρόβες, ΟΧΙ το Inclusia';
  @override
  String get channels => 'Κανάλια της κάρτας του Inclusia';
  @override
  String channelsLabel(int n) => n == 16 ? '16 (24 bit)' : (n == 8 ? '8 (7.1)' : '4 (quad)');
  @override
  String get kitAddress => 'Διεύθυνση του Inclusia';
  @override
  String get kitAddressHint => 'auto = βρίσκεται μόνο του· ή http://<διεύθυνση του Inclusia>· κενό = χωρίς πάνελ Inclusia';
  @override
  String get presentationMs => 'Χρόνος παρουσίασης T (ms)';
  @override
  String get presentationHint => '0..2000, ισχύει ώσπου το Inclusia να δώσει το δικό του';
  @override
  String get projectorLag => 'Καθυστέρηση προβολέα (ms)';
  @override
  String get projectorLagHint => '0..500, μετρημένη';
  @override
  String get holdingPicture => 'Εικόνα αναμονής';
  @override
  String get holdingNone => 'καμία: μαύρο ανάμεσα στα στοιχεία';
  @override
  String get armMinutes => 'Λεπτά ετοιμότητας';
  @override
  String get armMinutesHint => '1..120 πριν από μια προγραμματισμένη έναρξη';
  @override
  String get showDay => 'Ημέρα προβολής';
  @override
  String get showDayHint => 'ΕΕΕΕ-ΜΜ-ΗΗ· κενό = η μέρα που ανοίγει η προβολή';
  @override
  String get outputsLocked => 'ΕΞΟΔΟΣ ΚΛΕΙΔΩΜΕΝΗ: ο προβολέας και ο ήχος δεν αλλάζουν όσο υπάρχει φορτωμένη ταινία.';
  @override
  String suggestedShowName(String title) {
    final t = title.trim().replaceAll(RegExp(r'[\\/:*?"<>|]+'), '-');
    return '${t.isEmpty ? 'provoli' : t}.show.json';
  }

  // ---- The workspace and the skins (P5) -----------------------------------------------------------

  @override
  String panelTitle(PanelId p) => caps(panelName(p));
  @override
  String panelName(PanelId p) => switch (p) {
        PanelId.playlist => 'Λίστα',
        PanelId.nowPlaying => 'Τώρα παίζει',
        PanelId.timecode => 'Timecode',
        PanelId.kit => 'Inclusia',
        PanelId.subtitles => 'Υπότιτλοι',
        PanelId.cues => 'Cue',
        PanelId.logs => 'Ημερολόγια',
        PanelId.checks => 'Έλεγχοι',
        PanelId.preview => 'Προεπισκόπηση',
        PanelId.edit => 'Επιθεωρητής',
        PanelId.projector => 'Προβολέας',
        PanelId.broadcasts => 'Auracast',
        PanelId.routing => 'Δρομολόγηση',
        PanelId.transmitters => 'Πλακέτες Auracast',
        PanelId.kitSetup => 'Ρυθμίσεις Inclusia',
        PanelId.patterns => 'Μοτίβα ρύθμισης',
        PanelId.music => 'Ραδιόφωνο / Μουσική',
        PanelId.announcements => 'Ανακοινώσεις',
      };
  @override
  String tabName(PanelId p, String tab) => switch (tab) {
        PanelTabs.showLog => 'ΠΡΟΒΟΛΗ',
        PanelTabs.kitLog => 'Inclusia',
        PanelTabs.tools => 'ΕΡΓΑΛΕΙΑ',
        PanelTabs.profiles => 'ΠΡΟΦΙΛ',
        PanelTabs.patterns => 'ΜΟΤΙΒΑ',
        PanelTabs.sound => 'ΕΛΕΓΧΟΣ ΗΧΟΥ',
        _ => tab,
      };
  @override
  String panelMenuName(PanelId p) => switch (p) {
        PanelId.logs => 'Ημερολόγια: της προβολής',
        PanelId.kitSetup => 'Ρυθμίσεις Inclusia: εργαλεία',
        _ => panelName(p),
      };
  @override
  String tabMenuName(PanelId p, String tab) => switch (tab) {
        PanelTabs.kitLog => 'Ημερολόγια: του Inclusia',
        PanelTabs.profiles => 'Ρυθμίσεις Inclusia: προφίλ',
        PanelTabs.sound => 'Μοτίβα ρύθμισης: έλεγχος ήχου',
        _ => panelMenuName(p),
      };
  @override
  String get metersMenu => 'Inclusia: οι μετρητές USB';
  @override
  String aliasAction(WorkspaceIntent i) => switch ((i.panel, i.tab)) {
        (PanelId.kit, _) => 'Το πάνελ Inclusia με τους μετρητές USB (ήταν το πάνελ Μετρητές)',
        (PanelId.kitSetup, PanelTabs.profiles) => 'Ρυθμίσεις Inclusia στην καρτέλα Προφίλ (ήταν το πάνελ Προφίλ)',
        (PanelId.logs, PanelTabs.kitLog) => 'Ημερολόγια στην καρτέλα Inclusia (ήταν το πάνελ Ημερολόγιο κιτ)',
        _ => togglePanel(panelName(i.panel ?? PanelId.kit)),
      };
  // ---- 0.18.0 (P11g) ---------------------------------------------------------------------------------
  @override
  String patternName(PatternId p) => switch (p) {
        PatternId.grid => 'Πλέγμα',
        PatternId.circles => 'Κύκλοι και γωνίες',
        PatternId.frame185 => 'Κάδρο 1.85',
        PatternId.frame239 => 'Κάδρο 2.39',
        PatternId.frame169 => 'Κάδρο 16:9',
        PatternId.frame43 => 'Κάδρο 4:3',
        PatternId.focus => 'Εστίαση',
        PatternId.bars => 'Χρωματικές μπάρες',
        PatternId.ramp => 'Κλίμακα του γκρι',
        PatternId.levels => 'Στάθμες μαύρου και λευκού',
        PatternId.white => 'Πλήρες λευκό',
        PatternId.black => 'Πλήρες μαύρο',
      };
  @override
  String patternHint(PatternId p) => switch (p) {
        PatternId.grid => 'Τετράγωνα από το κέντρο και πλαίσιο στα ακραία pixel: γεωμετρία, keystone, οι άκρες της εικόνας',
        PatternId.circles => 'Ένας κύκλος στο 90 % του ύψους, κύκλοι στις γωνίες, οι διαγώνιοι, σημάδια overscan στο 2,5 % και 5 %',
        PatternId.frame185 || PatternId.frame239 || PatternId.frame169 || PatternId.frame43 =>
          'Το κάδρο ${p.ratioLabel} με τις ασφαλείς περιοχές δράσης (93 %) και τίτλων (90 %): οι μάσκες και το zoom',
        PatternId.focus => 'Αστέρια Siemens στη μέση και στις γωνίες, γραμμές ενός pixel και σκακιέρα: η εστίαση σε όλη την οθόνη',
        PatternId.bars => 'Χρωματικές μπάρες 75 % και 100 %: τα χρώματα και η λειτουργία χρώματος του προβολέα',
        PatternId.ramp => 'Μια συνεχής κλίμακα και έντεκα σκαλιά του 10 %: λωρίδες (banding) και η κλίμακα του γκρι',
        PatternId.levels => 'Σχεδόν μαύρα τετράγωνα σε μαύρο και σχεδόν λευκά σε λευκό: φωτεινότητα και αντίθεση (και η περιοχή RGB)',
        PatternId.white => 'Όλη η εικόνα λευκή: φωτεινότητα και ομοιομορφία',
        PatternId.black => 'Όλη η εικόνα μαύρη: η στάθμη του μαύρου και διαρροές φωτός',
      };
  @override
  String patternMode(ProjectorMode m) {
    final hz = m.refreshHz == null ? '' : ' στα ${AppStrings.hzLabel(m.refreshHz!).replaceAll('.', ',')} Hz';
    final d = m.display == null ? '' : ' · οθόνη ${m.display}';
    return m.known ? '${m.width} x ${m.height}$hz$d' : '${m.width} x ${m.height} (η λειτουργία του προβολέα δεν είναι γνωστή)';
  }

  @override
  PatternWords patternWords(PatternId p, ProjectorMode m) => PatternWords(
      title: caps(patternName(p)),
      mode: patternMode(m),
      actionSafe: 'ΑΣΦΑΛΗΣ ΔΡΑΣΗ 93% (ΕΞΩΤΕΡΙΚΗ ΓΡΑΜΜΗ)',
      titleSafe: 'ΑΣΦΑΛΕΙΣ ΤΙΤΛΟΙ 90% (ΕΣΩΤΕΡΙΚΗ ΓΡΑΜΜΗ)');
  @override
  String projectorModeLine(ProjectorMode? m) => m == null
      ? 'Έξοδος προς τον προβολέα: δεν διαβάστηκε ακόμη'
      : 'Έξοδος προς τον προβολέα: ${patternMode(m)}${m.source == ModeSource.windows ? ' (από τα Windows)' : ''}';
  @override
  String get patternsTabHint => 'Το μοτίβο πηγαίνει αμέσως στον προβολέα· ένα κλικ ξανά πάνω του, το Απόσυρση ή το Esc το αποσύρουν.';
  @override
  String get takeDown => 'Απόσυρση';
  @override
  String get takeDownTip => 'Απόσυρση του μοτίβου ή του ήχου: ο προβολέας δείχνει ό,τι έδειχνε πριν';
  @override
  String get makingPattern => 'Φτιάχνεται…';
  @override
  String testOnProjector(TestSignal t) {
    final parts = <String>[
      if (t.sync) 'ΔΟΚΙΜΗ ΣΥΓΧΡΟΝΙΣΜΟΥ',
      if (t.pattern != null) caps(patternName(t.pattern!)),
      if (t.sound != null) soundShort(t.sound!, t.channel),
    ];
    return parts.join(' + ');
  }

  @override
  String testChip(TestSignal t) => t.sync || (t.pattern == null && t.sound != null)
      ? (t.sync ? 'ΔΟΚΙΜΗ ΣΥΓΧΡΟΝΙΣΜΟΥ ΣΤΟΝ ΠΡΟΒΟΛΕΑ' : 'ΕΛΕΓΧΟΣ ΗΧΟΥ: ${soundShort(t.sound!, t.channel)}')
      : 'ΜΟΤΙΒΟ ΣΤΟΝ ΠΡΟΒΟΛΕΑ: ${testOnProjector(t)}';
  @override
  String projectorTestState(TestSignal t) => t.sync ? 'ΔΟΚΙΜΗ ΣΥΓΧΡΟΝΙΣΜΟΥ' : (t.pattern != null ? 'ΜΟΤΙΒΟ ΡΥΘΜΙΣΗΣ' : 'ΕΛΕΓΧΟΣ ΗΧΟΥ');
  @override
  String soundShort(SoundChoice c, ChannelName? ch) => caps('${soundKindName(c.kind)}, ${c.kind == SoundKind.ident ? vo.identsWhere : c.walk ? 'όλα τα κανάλια' : 'USB ${c.channel! + 1}${ch == null ? '' : ' ${ch.name}'}'}');
  @override
  String soundKindName(SoundKind k) => switch (k) {
        SoundKind.voice => 'Φωνή',
        SoundKind.noise => 'Ροζ θόρυβος',
        SoundKind.tone => 'Τόνος 1 kHz',
        SoundKind.ident => vo.identsName,
      };
  @override
  String soundKindButton(SoundKind k) => switch (k) {
        SoundKind.voice => 'Φωνή',
        SoundKind.noise => 'Θόρυβος',
        SoundKind.tone => '1 kHz',
        SoundKind.ident => vo.identsButton,
      };
  @override
  String channelLabel(ChannelName c) => c.detail == 'Hall output'
      ? '${c.usb}  ${_hallName(c.name)}${c.side == null ? '' : (c.side == 'L' ? ', αριστερό' : ', δεξί')}'
      : 'USB ${c.usb}  ${c.name}${c.side == null ? '' : (c.side == 'L' ? ', αριστερό' : ', δεξί')}${c.detail == null ? '' : ' (${_detail(c.detail!)})'}';

  static String _hallName(String n) => switch (n) {
        'Hall' => 'Αίθουσα',
        'Hall centre' => 'Αίθουσα, κεντρικό',
        'Hall LFE' => 'Αίθουσα, LFE',
        'Hall surround' => 'Αίθουσα, surround',
        'Hall back' => 'Αίθουσα, πίσω',
        'Hall side' => 'Αίθουσα, πλάγιο',
        _ => n,
      };

  static String _detail(String d) => switch (d) {
        'Hall output' => 'Έξοδος αίθουσας',
        'International' || 'Original' => 'Πρωτότυπο',
        'Greek' => 'Ελληνικά',
        'English' => 'Αγγλικά',
        'Audio description' => 'Ακουστική περιγραφή',
        'Kids' => 'Παιδικό',
        _ => d,
      };
  @override
  String channelName(ChannelName c) => '${c.detail == 'Hall output' ? _hallName(c.name) : c.name}${c.side == null ? '' : (c.side == 'L' ? ', αριστερό' : ', δεξί')}';
  @override
  String? channelDetail(ChannelName c) => c.detail == null ? null : _detail(c.detail!);
  @override
  String get usbColumn => 'USB';
  @override
  String get hallSpeakerColumn => 'Ηχείο αίθουσας';
  @override
  String get soundHallNote => 'Χωρίς Inclusia: ο έλεγχος ήχου παίζει στα ηχεία της εξόδου της αίθουσας (αριστερό και δεξί· σε 5.1 και 7.1 '
      'και το κεντρικό, το LFE και τα surround). Οι ταυτότητες είναι των εκπομπών του Inclusia: όχι εδώ.';
  @override
  String get walkLabel => 'Όλα τα κανάλια με τη σειρά';
  @override
  String get walkHint => 'Κάθε κανάλι λέει το όνομά του και παίζει τον ήχο, το ένα μετά το άλλο, ξανά και ξανά';
  @override
  String get syncTest => 'Δοκιμή συγχρονισμού';
  @override
  String get syncTestHint => 'Μια λευκή λάμψη στον προβολέα και ένα μπιπ σε κάθε κανάλι μαζί κάθε 2 δευτ., με το προβάδισμα της ταινίας: '
      'τα κινητά και το ηχείο του Inclusia απέναντι στην εικόνα';
  @override
  String get stopSound => 'Τέλος ήχου';
  @override
  String get soundLevels => 'Ροζ θόρυβος και τόνος 1 kHz στα -20 dBFS RMS (οι κορυφές του τόνου στα -17 dBFS), η φωνή στα -23 LUFS (η '
      'ακουστότητα των ταινιών, όπως οι ανακοινώσεις), το μπιπ του συγχρονισμού στα -17 dBFS: η στάθμη αναφοράς του σινεμά, ποτέ κοντά στο μέγιστο.';
  @override
  String get soundNoCard => 'Ο ήχος αυτής της εκτέλεσης δεν πηγαίνει πουθενά (πρόβα, ή η έξοδος ήχου της προβολής είναι none): δεν θα ακουστεί τίποτα.';
  @override
  String soundButtonHint(SoundKind k, ChannelName? c) => k == SoundKind.ident
      ? vo.identsHint
      : '${soundKindName(k)} ${c == null ? 'σε κάθε κανάλι με τη σειρά' : 'στο ${channelLabel(c)}'}';
  @override
  String soundOsd(SoundChoice c, ChannelName? ch) => 'ΕΛΕΓΧΟΣ ΗΧΟΥ · ${soundShort(c, ch)} · ${switch (c.kind) {
        SoundKind.voice => 'φωνή',
        SoundKind.noise => '-20 dBFS RMS',
        SoundKind.tone => '-20 dBFS RMS',
        SoundKind.ident => 'η καθεμία στη γλώσσα της',
      }}';
  @override
  String syncOsd(LeadInfo l) => 'ΔΟΚΙΜΗ ΣΥΓΧΡΟΝΙΣΜΟΥ · λάμψη και μπιπ κάθε 2 δευτ. · προβάδισμα ${l.leadMs} ms';
  @override
  String get onTheProjector => 'στον προβολέα';
  // ---- 0.19.0 (P11h): Ραδιόφωνο / Μουσική -------------------------------------------------------------
  @override
  String genreName(String g) => switch (g) {
        MusicGenres.ambient => 'Ambient',
        MusicGenres.classical => 'Κλασική',
        MusicGenres.piano => 'Πιάνο',
        MusicGenres.jazz => 'Τζαζ',
        MusicGenres.world => 'Μουσικές του κόσμου',
        MusicGenres.electronicCalm => 'Ήρεμη ηλεκτρονική',
        MusicGenres.acoustic => 'Ακουστική',
        MusicGenres.soundtrack => 'Μουσική ταινιών',
        MusicGenres.nature => 'Ήχοι της φύσης',
        MusicGenres.other => 'Άλλη',
        _ => g.replaceAll('_', ' '),
      };
  @override
  String get musicAllGenres => 'Όλα';
  @override
  String musicKind(MusicKind k) => switch (k) {
        MusicKind.stream => 'Ραδιοφωνική ροή',
        MusicKind.folder => 'Φάκελος',
        MusicKind.playlist => 'Λίστα (M3U)',
      };
  @override
  String musicTarget(MusicTarget t) => switch (t) {
        MusicTarget.hall => 'Αίθουσα',
        MusicTarget.laptop => 'Φορητός',
      };
  @override
  String musicTargetTip(MusicTarget t) => switch (t) {
        MusicTarget.hall =>
          'Από την κάρτα του Inclusia στην αίθουσα, σε κάθε κανάλι: την ακούνε το Inclusia και τα κινητά, όπως τη μουσική του διαλείμματος',
        MusicTarget.laptop => 'Μόνο στον φορητό (σε δική του έξοδο, ποτέ στην κάρτα του Inclusia): για να την ακούσετε πρώτα',
      };
  @override
  String get musicLevel => 'Ένταση';
  @override
  String musicLevelValue(int v) => '$v %';
  @override
  String get musicSearchHint => 'Αναζήτηση: όνομα, είδος, άδεια';
  @override
  String get musicSearchTip =>
      'Όσο ο δρομέας είναι εδώ, τα γράμματα είναι κείμενο: το Esc ή το Enter επιστρέφουν τα πλήκτρα (το B ξανά BLACKOUT)';
  @override
  String musicPlaying(MusicView v) {
    final where = v.target == MusicTarget.hall ? 'ΣΤΗΝ ΑΙΘΟΥΣΑ' : 'ΣΤΟΝ ΦΟΡΗΤΟ';
    final track = v.cue.isStream ? '' : ' · ${v.trackName}';
    final state = v.fading ? ' · σβήνει' : switch (v.status) {
      MusicStatus.playing => '',
      MusicStatus.reconnecting => ' · η ροή κόπηκε: ξαναζητείται',
      MusicStatus.fallback => ' · η ροή ${v.from?.name ?? ''} κόπηκε: παίζει η εφεδρική',
    };
    return '$where: ${v.cue.name}$track · ${v.volume} %$state';
  }

  @override
  String musicChip(MusicView v) => 'ΜΟΥΣΙΚΗ ΣΤΗΝ ΑΙΘΟΥΣΑ: ${v.cue.name}';
  @override
  String get musicNothing => 'Δεν παίζει τίποτα. Η μουσική παίζει πριν από το πρόγραμμα και στο διάλειμμα, ποτέ πάνω από ταινία.';
  @override
  String get musicStop => 'Διακοπή';
  @override
  String get musicStopTip => 'Η μουσική σβήνει (2 s)· ο προβολέας κρατά την εικόνα του';
  @override
  String get musicPlayButton => 'Αναπαραγωγή';
  @override
  String musicPlayHint(MusicEntry e, MusicTarget t) =>
      'Αναπαραγωγή: ${e.name} ${t == MusicTarget.hall ? 'στην αίθουσα' : 'στον φορητό'}';
  @override
  String get musicTestButton => 'Δοκιμή';
  @override
  String musicTestHint(MusicEntry e) => e.kind == MusicKind.stream
      ? 'Απαντά η ροή ${e.name}; (ρωτά τη ροή μέσω διαδικτύου· δεν παίζει τίποτα)'
      : 'Έχει μουσική το ${e.name}; (κοιτάζει τα αρχεία του στον δίσκο)';
  @override
  String get musicNotTested => 'χωρίς δοκιμή';
  @override
  String get musicTesting => 'δοκιμή…';
  @override
  String musicLicence(String l) => 'Άδεια: $l';
  @override
  String musicCredit(String c) => 'Αναφορά: $c';
  @override
  String musicSource(String u) => 'Πηγή: $u';
  @override
  String musicChecked(String d) => 'Η άδεια ελέγχθηκε $d';
  @override
  String musicEntryDetail(MusicEntry e, MusicCheck? c) => [
        e.name,
        e.genres.map(genreName).join(', '),
        musicKind(e.kind),
        c == null ? musicNotTested : msg(c.msg),
        musicLicence(e.licence),
        if (e.credit != null) musicCredit(e.credit!),
        if (e.checked != null) musicChecked(e.checked!),
        if (e.sourceUrl != null) musicSource(e.sourceUrl!),
        ?e.note,
      ].join('. ');
  @override
  String get musicReload => 'Ανανέωση';
  @override
  String get musicReloadTip => 'Διαβάζει ξανά το αρχείο της λίστας (αφού το διορθώσατε)';
  @override
  String get musicEditList => 'Επεξεργασία λίστας';
  @override
  String get musicEditListTip =>
      'Το αρχείο της λίστας στο Σημειωματάριο: προσθέστε ροή ή φάκελο (καθένα με την άδειά του), αποθηκεύστε, μετά Ανανέωση';
  @override
  String get musicOpenFolder => 'Άνοιγμα φακέλου';
  @override
  String get musicOpenFolderTip => 'Ο φάκελος της επιλεγμένης εγγραφής στην Εξερεύνηση: βάλτε εκεί τα αρχεία της μουσικής';
  @override
  String get musicEmpty => 'Καμία εγγραφή δεν ταιριάζει.';
  @override
  String musicListFile(String path) => 'Λίστα: $path';
  @override
  String musicProblems(int errors, int warnings) => [
        if (errors > 0) errors == 1 ? '1 εγγραφή εκτός' : '$errors εγγραφές εκτός',
        if (warnings > 0) warnings == 1 ? '1 προειδοποίηση' : '$warnings προειδοποιήσεις',
      ].join(', ');
  @override
  String get musicNoLaptopOutput => 'Δεν βρέθηκε έξοδος του φορητού εκτός από την κάρτα του Inclusia: ο φορητός μένει σιωπηλός.';
  @override
  String get musicNoCard =>
      'Ο ήχος αυτής της εκτέλεσης δεν πάει πουθενά (πρόβα, ή η έξοδος ήχου της παράστασης είναι καμία): η αίθουσα δεν ακούει τίποτα.';
  @override
  String musicLaptopOutput(String name) => 'Φορητός: $name';
  @override
  String musicLogLine(Map<String, Object?> l) {
    String v(String k) => l[k] == null ? '' : '${l[k]}';
    final where = l['target'] == 'laptop' ? ' (φορητός)' : '';
    return switch (v('event')) {
      'reconnect' => 'Μουσική$where: η ${v('name')} κόπηκε, ξαναζητήθηκε (${v('attempt')})',
      'reconnected' => 'Μουσική$where: η ${v('name')} επέστρεψε',
      'fallback' => 'Μουσική$where: η ${v('from_name')} δεν επέστρεψε, παίζει η ${v('name')}',
      'skip' => 'Μουσική$where: το ${v('track')} δεν παίχτηκε, το επόμενο κομμάτι',
      _ => l['on'] == true ? 'Μουσική$where: ${v('name')}' : 'Τέλος της μουσικής$where (${v('how')})',
    };
  }

  @override
  String get usbInputs => 'ΕΙΣΟΔΟΣ USB';
  @override
  String get technicalLabel => 'ΤΕΧΝΙΚΑ';
  @override
  String stripSummary(MediaView m, {required bool armed, required bool blackout}) {
    final v = m.video;
    final picture = v != null
        ? '${v.width ?? '?'}x${v.height ?? '?'}'
        : (armed ? 'εικόνα με το GO' : (blackout ? 'εικόνα κρυμμένη (BLACKOUT)' : 'χωρίς εικόνα'));
    return [
      picture,
      if (m.fps != null) '${_n(m.fps!)} fps',
      m.audioIn == null ? 'χωρίς ήχο' : '${m.audioIn}',
      if (m.audioOut == null) 'έξοδος κλειστή',
      'χαμένα καρέ ${(m.frameDrops ?? 0) + (m.decoderDrops ?? 0)}',
    ].join('  ·  ');
  }

  @override
  String get previewSlim => 'M: οθόνη ελέγχου  ·  T: ταινία';
  @override
  String get transportLabel => 'Χειρισμός ταινίας';
  @override
  String layoutName(NamedLayout l) => switch (l) {
        NamedLayout.show => 'Προβολή',
        NamedLayout.rehearsal => 'Πρόβα',
        NamedLayout.setup => 'Προετοιμασία',
        NamedLayout.auracast => 'Auracast και Wi-Fi',
        NamedLayout.mine => 'Η διάταξή μου',
      };
  @override
  String get workspaceMenu => 'Χώρος εργασίας';
  @override
  String layoutLabel(String name) => 'Διάταξη: $name';
  @override
  String get workspaceMenuHint => 'Πάνελ και διατάξεις (Ctrl+1 .. Ctrl+0, Ctrl+Shift+1 .. 6, Alt+1 .. 5)· Ρυθμίσεις (Ctrl+,)';
  @override
  String get panelsHeading => 'ΠΑΝΕΛ';
  @override
  String get kitPanelsHeading => 'Inclusia';
  @override
  String get layoutsHeading => 'Διατάξεις';
  @override
  String get saveAsMine => 'Αποθήκευση ως η διάταξή μου';
  @override
  String resetLayout(String name) => 'Επαναφορά της διάταξης ($name)';
  @override
  String get restorePanels => 'Επαναφορά του μεγιστοποιημένου πάνελ';
  @override
  String get settingsMenu => 'Ρυθμίσεις';
  @override
  String get appSettingsTitle => 'Ρυθμίσεις';
  @override
  String get skinHeading => 'Εμφάνιση';
  @override
  String get skinHint => 'Η όψη αυτής της οθόνης. Ο προβολέας, η διαφάνεια αναμονής και το BLACKOUT δεν αλλάζουν.';
  @override
  String get settingsSaved => 'Μένει αμέσως σε αυτόν τον φορητό.';
  @override
  String get hideNowPlayingTitle => 'Απόκρυψη του Τώρα παίζει κατά την ταινία;';
  @override
  String get hideNowPlayingBody =>
      'Υπάρχει φορτωμένη ταινία. Χωρίς το Τώρα παίζει δεν βλέπετε ολόκληρα τη γραμμή χρόνου, τα σημεία αρχής και '
      'τέλους, την προγραμματισμένη έναρξη και τους συναγερμούς (οι ειδοποιήσεις πάνω δείχνουν ακόμη το GO, μια χαμένη '
      'έναρξη και τους συναγερμούς· ο χειρισμός της ταινίας και το BLACKOUT μένουν κάτω). Το Ctrl+2 το φέρνει πίσω.';
  @override
  String get hideNowPlayingYes => 'Απόκρυψη';
  @override
  String get keepNowPlaying => 'Να μείνει';
  @override
  String togglePanel(String name) => 'Εμφάνιση ή απόκρυψη του πάνελ $name';
  @override
  String useLayout(String name) => 'Η διάταξη $name';
  @override
  String get shortcutsAsksFilm => 'ρωτά όσο υπάρχει φορτωμένη ταινία';
  @override
  String get workspaceEmpty =>
      'Όλα τα πάνελ είναι κρυμμένα: το μενού Χώρος εργασίας (ή Ctrl+1 .. Ctrl+0) τα φέρνει πίσω.';
  @override
  String collapsePanel(String title) => 'Σύμπτυξη του πάνελ $title στην κεφαλίδα του';
  @override
  String openPanel(String title) => 'Άνοιγμα του πάνελ $title';
  @override
  String maximisePanel(String title) => 'Μεγιστοποίηση του πάνελ $title (διπλό κλικ στην κεφαλίδα)';
  @override
  String restorePanel(String title) => 'Επαναφορά της διάταξης (διπλό κλικ στην κεφαλίδα)';
  @override
  String hidePanel(String title) => 'Απόκρυψη του πάνελ $title (το μενού Χώρος εργασίας το δείχνει ξανά)';
  @override
  String bringBack(String name, String? key) => key == null ? 'Χώρος εργασίας > $name' : 'το $key δείχνει: $name';

  // Moving panels (P11a)
  @override
  String layoutLabelMoved(String name) => 'Διάταξη: $name (μετακινημένα πάνελ)';
  @override
  String get arrangeMenu => 'Μετακίνηση πάνελ (ξεκλείδωμα)';
  @override
  String get arrangeAction => 'Ξεκλείδωμα των πάνελ για μετακίνηση, ή κλείδωμα ξανά';
  @override
  String get arrangeMoveKeys => 'Ctrl+Shift+βέλη';
  @override
  String get arrangeMoveAction => 'Μετακίνηση του επιλεγμένου πάνελ: στην αριστερή ή τη δεξιά στήλη, πάνω ή κάτω';
  @override
  String get arrangeMoveNote => 'όσο τα πάνελ είναι ξεκλείδωτα';
  @override
  String resetThisLayout(String name) => 'Επαναφορά: $name όπως ήταν';
  @override
  String arrangeTitle(String layout) => 'ΜΕΤΑΚΙΝΗΣΗ ΠΑΝΕΛ · ${caps(layout)}';
  @override
  String get arrangeHint =>
      'Σύρετε ένα πάνελ από την κεφαλίδα του: μια γραμμή δείχνει πού θα μπει. Πλήκτρα: το πλήκτρο ενός πάνελ το '
      'επιλέγει, τα Ctrl+Shift+βέλη το μετακινούν. Το Ctrl+Shift+L κλειδώνει ξανά τα πάνελ.';
  @override
  String get arrangeLock => 'Κλείδωμα πάνελ';
  @override
  String get arrangeDropHere => 'Άδεια στήλη: αφήστε εδώ ένα πάνελ';
  @override
  String dragPanel(String title) => 'Σύρετε το πάνελ $title σε άλλη θέση (ή Ctrl+Shift+βέλη)';
  @override
  String get arrangeOn => 'Τα πάνελ ξεκλειδώθηκαν για μετακίνηση.';
  @override
  String get arrangeOff => 'Τα πάνελ κλειδώθηκαν.';
  @override
  String get arrangeLockedByFilm => 'Τα πάνελ κλειδώθηκαν: φορτώθηκε ταινία ή οπλίστηκε προγραμματισμένη έναρξη.';
  @override
  String get arrangeRefused => 'Τα πάνελ μένουν στη θέση τους όσο υπάρχει φορτωμένη ταινία ή οπλισμένη προγραμματισμένη έναρξη.';
  @override
  String get arrangeNeedsUnlock => 'Τα πάνελ είναι κλειδωμένα: το Ctrl+Shift+L τα ξεκλειδώνει για μετακίνηση.';
  @override
  String columnName(int c) => switch (c) { 0 => 'αριστερή στήλη', 1 => 'μεσαία στήλη', _ => 'δεξιά στήλη' };
  @override
  String panelPlace(String name, int column, int place, int count) =>
      '$name: ${columnName(column)}, θέση ${place + 1} από $count';
  @override
  String panelChosen(String place) => 'Επιλέχθηκε: $place. Τα Ctrl+Shift+βέλη το μετακινούν.';
  @override
  String panelMoved(String place) => 'Μετακινήθηκε. $place';
  @override
  String cannotMove(String name, MoveDirection d) => switch (d) {
        MoveDirection.up => '$name: είναι ήδη στην κορυφή της στήλης του.',
        MoveDirection.down => '$name: είναι ήδη στο κάτω μέρος της στήλης του.',
        MoveDirection.left => '$name: είναι ήδη στην αριστερή στήλη.',
        MoveDirection.right => '$name: είναι ήδη στη δεξιά στήλη.',
      };
  @override
  String layoutReset(String name) => '$name: επανήλθε όπως ήταν.';

  @override
  String attentionAlarms(int n, Msg last) => '${n == 1 ? 'Συναγερμός' : '$n συναγερμοί'}: ${msg(last)}';
  @override
  String attentionKitOffline(String why) => 'ΤΟ INCLUSIA ΔΕΝ ΑΠΑΝΤΑ${why.isEmpty ? '' : ': ${kitReason(why)}'}';
  @override
  String attentionKitAlarms(List<Msg> alarms) => 'Inclusia: ${alarms.map((a) { final t = msg(a); return t.endsWith('.') ? t.substring(0, t.length - 1) : t; }).join('· ')}';
  @override
  String heldTitle(String title) => 'Η «$title» δεν ξεκίνησε μόνη της';
  @override
  String heldWhy(Msg why) {
    final t = msg(why);
    final w = t.endsWith('.') ? t.substring(0, t.length - 1) : t;
    return why.code == 'engine.held_blackout' ? '$w.' : 'Ο έλεγχος ήχου βρήκε πρόβλημα: $w.';
  }

  @override
  String get heldKeys => 'Space: παίξτε την παρ’ όλα αυτά';
  @override
  String get stripDismiss =>'Απόκρυψη έως να ξεκινήσει ξανά το πρόγραμμα (Shift+Esc: όλες οι προειδοποιήσεις που φαίνονται· ένα νέο πρόβλημα εμφανίζεται ξανά)';
  @override
  String get stripDismissed =>
      'Η προειδοποίηση κρύφτηκε έως να ξεκινήσει ξανά το πρόγραμμα. Εμφανίζεται ξανά αν το πρόβλημα επανέλθει· οι έλεγχοι πριν από την προβολή τη δείχνουν ακόμα.';

  // The timeline (P5)
  @override
  String get noTimeline => 'Καμία ταινία φορτωμένη: η γραμμή χρόνου εμφανίζεται μαζί της.';
  @override
  String nextStartInFilm(String title, String at) => 'η προγραμματισμένη έναρξη του $title θα ερχόταν στο $at αυτής της ταινίας';
  @override
  String timelineSemantics(PlayerState st, TimelineMarks m) => [
        'Γραμμή χρόνου της ταινίας: ${formatClock(m.position)} από ${formatClock(m.duration)}',
        if (m.inS != null) 'σημείο αρχής ${formatClock(m.inS)}',
        if (m.outS != null) 'σημείο τέλους ${formatClock(m.outS)}',
        if (m.nextStart != null) 'η επόμενη προγραμματισμένη έναρξη θα ερχόταν στο ${formatClock(m.nextStart)}',
      ].join(', ');

  // Panels' own lines (P5)
  @override
  String itemCount(int n) => elCount(n, 'στοιχείο', 'στοιχεία');
  @override
  String get metersNoKit => 'Κανένα Inclusia στο αρχείο προβολής: χωρίς μετρητές.';
  @override
  String get metadataNone => 'Καμία ταινία φορτωμένη: οι μορφές εικόνας και ήχου εμφανίζονται μαζί της.';
  @override
  String get subtitlesNone => 'Η φορτωμένη ταινία δεν έχει υποτίτλους (ή δεν υπάρχει φορτωμένη ταινία).';
  @override
  String get monitorIsOff =>
      'Η οθόνη ελέγχου είναι κλειστή. Το M την ανοίγει (μια μικρή εικόνα του προβολέα, περίπου 1 s πίσω).';
  @override
  String meterSemantics(int ch, String langs, MeterView m) =>
      'Είσοδος USB $ch${langs.isEmpty ? '' : ' ($langs)'}: ${m.silent || m.rmsDbfs == null ? 'σιωπή' : '${m.rmsDbfs!.round()} dBFS'}'
      '${m.clipping ? ', ψαλιδισμός' : ''}';
  @override
  String get promptsWaiting => 'Υπενθυμίσεις σε αναμονή';
  @override
  String get cuesTitle => 'CUE';
  @override
  String cuesOf(String title) => 'CUE: ${caps(title)}';
  @override
  String get cuesNone => 'Κανένα cue για αυτό το στοιχείο.';
  @override
  String promptsCount(int n) => elCount(n, 'υπενθύμιση', 'υπενθυμίσεις');
  @override
  String get logEmpty => 'Τίποτα ακόμη στο σημερινό ημερολόγιο προβολής.';

  @override
  (String, Tone) logLine(Map<String, Object?> l) {
    final type = '${l['type']}';
    final title = l['title'] is String ? ' ${l['title']}' : '';
    String v(String k) => l[k] == null ? '' : '${l[k]}';
    return switch (type) {
      'app_start' => ('Το Show Player ${v('version')} ξεκίνησε${l['rehearsal'] == true ? ' (πρόβα)' : ''}', Tone.neutral),
      'app_exit' => ('Το Show Player έκλεισε', Tone.neutral),
      'user_level' => (us.levelLogged(UserLevel.fromJson(l['level'])), Tone.neutral),
      'stale_probes' => ('Τερματίστηκαν ${(l['ended'] as List?)?.length ?? 0} βοηθητικά players από ένα κλειστό Show Player', Tone.neutral),
      'show_open' => ('Άνοιξε η προβολή: ${v('title').isEmpty ? v('path') : v('title')}', Tone.neutral),
      'show_edit' => ('Αλλαγή στη λίστα (${v('edit')})', Tone.neutral),
      'live_edit' => ('Αλλαγή: ${[
          for (final c in (l['changes'] as List?) ?? const [])
            if (c is Map)
              '${c['title'] ?? 'ρυθμίσεις προβολής'} ${(c['keys'] as List?)?.join(', ') ?? ''} '
                  '(${switch (c['applied']) { 'live' => 'τώρα, χωρίς διακοπή', 'next_load' => 'στην επόμενη φόρτωσή της', _ => 'όταν παίξει' }})',
        ].join('; ')}', Tone.neutral),
      'action' => ('${actionWords(v('action'))}$title', Tone.neutral),
      'refused' => ('Δεν έγινε: ${actionWords(v('action'))}: ${msgJson(l['msg'], v('reason'))}', Tone.warning),
      'started' => ('Ξεκίνησε$title', Tone.success),
      'ended' => ('Τελείωσε$title', Tone.neutral),
      'cued' => ('Φορτώθηκε$title', Tone.neutral),
      'armed' => ('Σε ετοιμότητα$title', Tone.accent),
      'paused' => ('Παύση$title', Tone.neutral),
      'resumed' => ('Παίζει ξανά$title', Tone.neutral),
      'stopped' => ('Διακοπή σε μαύρο$title', Tone.neutral),
      'holding' => ('Εικόνα αναμονής', Tone.neutral),
      'blackout' => (l['on'] == true ? 'BLACKOUT' : 'Τέλος του BLACKOUT', l['on'] == true ? Tone.warning : Tone.neutral),
      'alarm' => ('Συναγερμός: ${msgJson(l['msg'], v('text'))}', Tone.warning),
      'engine_lost' => ('Χάθηκε η μηχανή$title', Tone.warning),
      'kit' when l['configured'] == false => (
          l['auto'] == true ? 'Inclusia: το ψάχνει σε αυτό το δίκτυο (δεν βρέθηκε ακόμα)' : 'Κανένα Inclusia σε αυτό το αρχείο προβολής',
          Tone.neutral
        ),
      'kit' => (
          l['online'] == false
              ? 'Το Inclusia δεν απαντά: ${kitReason(v('error'))}'
              : 'Inclusia: ${_kitStateWord(v('state'))}${l['on_air'] == true ? ', στον αέρα' : ''}',
          l['online'] == false ? Tone.warning : Tone.neutral
        ),
      'cue_fired' => ('Cue$title: ${v('cue')}', Tone.neutral),
      'cue_failed' || 'cue_skipped' => (
          'Το cue ${type == 'cue_failed' ? 'απέτυχε' : 'παραλείφθηκε'}$title: '
              '${msgJson(l['msg'], v(type == 'cue_failed' ? 'error' : 'reason'))}',
          Tone.warning
        ),
      'projector' => (projectorLogLine(l), l['sent'] == false || l['online'] == false || l['code'] != null ? Tone.warning : Tone.neutral),
      'clock' => (
          l['warn'] == true ? 'Ρολόι: ${v('error').isEmpty ? 'απόκλιση ${v('offset_s').replaceAll('.', ',')} s' : v('error')}' : 'Το ρολόι ελέγχθηκε',
          l['warn'] == true ? Tone.warning : Tone.neutral
        ),
      'mpv' => ('mpv: ${v('path')} (${mpvSourceWords(v('source'))})', Tone.neutral),
      'show_mode' => (
          l['on'] == true ? 'Λειτουργία παράστασης: ναι (${showModeWhy(v('why'))})' : 'Λειτουργία παράστασης: όχι',
          Tone.neutral
        ),
      // P8: OSC in.
      'remote' => (remoteLogLine(l), l['result'] == 'refused' || l['result'] == 'unreadable' ? Tone.warning : Tone.neutral),
      'osc_in' => (oscInLogLine(l), l['error'] != null ? Tone.warning : Tone.neutral),
      'remote_refused_sender' => (remoteSenderRefused(v('from')), Tone.warning),
      // P11c: το διάλειμμα.
      'intermission' => ('Διάλειμμα${l['unplanned'] == true ? ' (απρογραμμάτιστο)' : ''}: επιστροφή στις ${v('ends').length >= 5 ? v('ends').substring(0, 5) : v('ends')}', Tone.accent),
      'intermission_now' => ('ΔΙΑΛΕΙΜΜΑ ΤΩΡΑ$title', Tone.warning),
      'intermission_due' => ('Ήρθε η ώρα του διαλείμματος', Tone.accent),
      'intermission_changed' => ('Διάλειμμα: επιστροφή στις ${v('ends').length >= 5 ? v('ends').substring(0, 5) : v('ends')}', Tone.neutral),
      'intermission_end' => ('Τέλος του διαλείμματος (${v('how')})', Tone.neutral),
      // P11h: Ραδιόφωνο / Μουσική.
      'music' => (musicLogLine(l), l['event'] == 'reconnect' || l['event'] == 'fallback' || l['how'] == 'gave_up' ? Tone.warning : Tone.neutral),
      // 0.21.0 (P11j): announcements, the automatic ones, a refusal, the kit speaker's choice.
      'announcement' || 'announce_auto' => (vo.logLine(l, announceLogName(vo, l)), l['played'] == false ? Tone.warning : Tone.neutral),
      'announce_refused' => ('${vo.logLine({...l, 'on': true}, announceLogName(vo, l))}: ${msgJson(l['msg'], v('reason'))}', Tone.warning),
      'announce_hall' => ('${vo.hallHeading}: ${vo.hallChoice(HallVoice.fromJson(l['hall']))}', Tone.neutral),
      _ when type.contains('missed') || type.contains('failed') || type.contains('disarm') =>
        ('${logType(type)}$title${l['reason'] == null ? '' : ': ${msgJson(l['msg'], v('reason'))}'}', Tone.warning),
      _ => ('${logType(type)}$title', Tone.neutral),
    };
  }

  static String _kitStateWord(String s) => switch (s) {
        'on_air' => 'στον αέρα',
        'show' => 'λειτουργία προβολής',
        'setup' => 'ρυθμίσεις',
        _ => s,
      };

  @override
  String logType(String type) => switch (type) {
        'audio_check' => 'Έλεγχος ήχου',
        'item_edit' => 'Αλλαγή στοιχείου',
        'timed_armed' => 'Σε ετοιμότητα για την έναρξη',
        'timed_arm_failed' => 'Η ετοιμότητα απέτυχε',
        'timed_blocked' => 'Η έναρξη εμποδίζεται',
        'timed_due' => 'Ώρα για GO',
        'timed_disarmed' => 'Ακύρωση ετοιμότητας',
        'timed_missed' => 'Χαμένη έναρξη',
        'timed_replanned' => 'Νέα ώρα έναρξης',
        'timed_started' => 'Η προγραμματισμένη έναρξη έγινε',
        'clock_jump' => 'Άλμα του ρολογιού',
        'checks' => 'Έλεγχοι πριν την προβολή',
        'holding_slide' => 'Νέα διαφάνεια αναμονής',
        'holding_slide_failed' => 'Η διαφάνεια αναμονής δεν φτιάχτηκε',
        'kit_asked' => 'Ερώτηση για το Inclusia',
        'kit_pending_result' => 'Απάντηση από το Inclusia',
        'kit_pin' => 'Δόθηκε το PIN του Inclusia',
        'kit_profile_saved' => 'Το προφίλ του Inclusia αποθηκεύτηκε',
        'kit_request' => 'Αίτημα προς το Inclusia',
        'kit_result' => 'Αποτέλεσμα από το Inclusia',
        'monitor_off' => 'Η οθόνη ελέγχου έκλεισε',
        'prompt_ack' => 'Υπενθύμιση: έγινε',
        'resume' => 'Συνέχεια της ταινίας',
        'resume_declined' => 'Χωρίς συνέχεια',
        'resume_offer' => 'Πρόταση για συνέχεια',
        'show_new' => 'Νέα προβολή',
        'show_save_as' => 'Η προβολή αποθηκεύτηκε ως',
        'position' => 'Θέση της ταινίας',
        'engine' => 'Μηχανή',
        'projector_auto_on' => 'Ο προβολέας άναψε για την προγραμματισμένη έναρξη της',
        'intermission_slide' => 'Νέα διαφάνεια διαλείμματος',
        'split_start' => 'Κόψιμο εδώ',
        'smart_cut' => 'SMART CUT',
        'undo' => 'Αναίρεση',
        _ => type.replaceAll('_', ' '),
      };
  @override
  String logWords(Map<String, Object?> line) => logLine(line).$1;
  @override
  String actionWords(String name) {
    final a = PlayerAction.values.where((x) => x.name == name).firstOrNull;
    return a == null ? name : actionLabel(a);
  }

  @override
  String projectorLogLine(Map<String, Object?> l) =>
      report.projector(l) ??
      (l['av_mute_video'] != null
          ? 'προβολέας: σίγαση AV ${l['av_mute_video'] == true || l['av_mute_audio'] == true ? 'ναι' : 'όχι'}'
          : 'προβολέας');

  // ---- the language (P6) ----------------------------------------------------------------------------

  @override
  String get languageHeading => 'Γλώσσα';
  @override
  String get languageHint => 'Οι λέξεις αυτής της οθόνης, των παραθύρων διαλόγου, του ημερολογίου και της αναφοράς. '
      'Ο προβολέας και η διαφάνεια αναμονής δεν αλλάζουν.';
  @override
  String languageSystem(String now) => 'Όπως τα Windows ($now)';
  @override
  String languageName(String code) => code == 'el' ? 'Ελληνικά' : 'English';
  @override
  String skinName(Skin k) => switch (k.id) {
        'cinema' => 'Σινεμά',
        'studio' => 'Στούντιο',
        'high_contrast' => 'Υψηλή αντίθεση',
        'daylight' => 'Φως ημέρας',
        _ => k.name,
      };
  @override
  String skinDescription(Skin k) => switch (k.id) {
        'cinema' => 'Η προεπιλογή: σχεδόν μαύρο με βαθύ μπλε χωρίς λάμψη, για τη σκοτεινή αίθουσα.',
        'studio' => 'Ουδέτερα γκρι του γραφίτη με συγκρατημένο κυανό του ατσαλιού, όπως σε αίθουσα χρωματικής διόρθωσης.',
        'high_contrast' => 'Για χαμηλή όραση: μαύρο και άσπρο, κίτρινη έμφαση, κάθε κείμενο τουλάχιστον 7:1.',
        'daylight' => 'Ανοιχτή εμφάνιση για πρόβες σε φωτεινούς χώρους· όχι για τη σκοτεινή αίθουσα.',
        _ => k.description,
      };

  // ---- the kit's questions in this language (P6) ------------------------------------------------------

  @override
  String kitRequestLabel(KitRequest r) => const KitTextEl().requestLabel(r);
  @override
  String kitQuestion(KitQuestion q) => q is FilmLoadedQuestion ? msg(q.msg) : q.text;

  // ---- more of P6: strings the screen wrote in English before -------------------------------------

  @override
  String dragToMove(String title) => 'Σύρετε για να μετακινήσετε το «$title» (Alt+Up, Alt+Down)';
  @override
  String keySemantics(String label, String key) => '$label, πλήκτρο $key';
  @override
  String get tNotANumber => 'ακέραιος αριθμός χιλιοστών του δευτερολέπτου: 0 (κλειστό) ή 100..2000';
  @override
  String tOutOfRange(int t) => '$t: 0 (κλειστό) ή 100..2000';
  @override
  String get engineNotStarted => 'Η μηχανή (mpv) δεν έχει ξεκινήσει.';
  @override
  String get openButton => 'Άνοιγμα';
  @override
  String showFileChangedKept(Msg reason) => 'Το αρχείο προβολής άλλαξε αλλά το πρόγραμμα κρατά τη λίστα του: ${msg(reason)} '
      'Ανοίξτε ξανά το αρχείο προβολής (Ctrl+O) μετά την ταινία.';
  @override
  String reportNotWritten(Object e) => 'Η αναφορά της προβολής δεν γράφτηκε: $e';

  @override
  String showProblem(String p) => elShowProblem(p);
  @override
  String showFileProblems(ShowFileException e) =>
      '${e.path ?? 'αρχείο προβολής'}: ${e.problems.map(showProblem).join('· ')}';

  // ---- the projector (P6, PJLink) ---------------------------------------------------------------------

  @override
  String get projectorNone => 'Χωρίς έλεγχο προβολέα σε αυτό το αρχείο προβολής. Ρυθμίσεις προβολής (Ctrl+E): η '
      'διεύθυνση δικτύου του προβολέα (PJLink).';
  @override
  String projectorAt(ProjectorView v) => '${v.host}${v.port == 4352 ? '' : ':${v.port}'}';
  @override
  String projectorPower(ProjectorView v) {
    if (!v.online) return v.connecting ? 'ΣΥΝΔΕΣΗ' : 'ΔΕΝ ΑΠΑΝΤΑ';
    return switch (v.power) {
      ProjectorPower.on => 'ΑΝΑΜΜΕΝΟΣ',
      ProjectorPower.off => 'ΣΒΗΣΤΟΣ',
      ProjectorPower.warming => 'ΠΡΟΘΕΡΜΑΝΣΗ',
      ProjectorPower.cooling => 'ΨΥΞΗ',
      null => '-',
    };
  }

  @override
  String projectorOfflineSince(String time) => 'δεν απαντά από τις $time';
  @override
  String get projectorPowerLabel => 'Τροφοδοσία';
  @override
  String get projectorOn => 'Άναμμα';
  @override
  String get projectorOff => 'Σβήσιμο';
  @override
  String get projectorAvMute => 'Σίγαση AV';
  @override
  String avMuteState(AvMute? m) => m == null
      ? '-'
      : (m.video && m.audio)
          ? 'ΝΑΙ: εικόνα και ήχος σε σίγαση'
          : m.video
              ? 'ΝΑΙ: εικόνα σε σίγαση'
              : m.audio
                  ? 'ΝΑΙ: ήχος σε σίγαση'
                  : 'όχι';
  @override
  String get muteOn => 'Σίγαση';
  @override
  String get muteOff => 'Χωρίς σίγαση';
  @override
  String get projectorInput => 'Είσοδος';
  @override
  String inputLabel(PjlinkInput i, {String? name}) => name != null ? '$name (${i.code})' : '${switch (i.type) {
        1 => 'RGB',
        2 => 'Βίντεο',
        3 => 'Ψηφιακή',
        4 => 'Αποθήκευση',
        5 => 'Δίκτυο',
        _ => '?',
      }} ${i.number} (${i.code})';
  @override
  String get projectorLamp => 'Ώρες λάμπας';
  @override
  String lampLine(List<PjlinkLamp>? lamps) => lamps == null
      ? '-'
      : lamps.isEmpty
          ? 'δεν αναφέρονται (χωρίς λάμπα, ή λέιζερ)'
          : [
              for (var i = 0; i < lamps.length; i++)
                '${lamps.length > 1 ? 'λάμπα ${i + 1}: ' : ''}${lamps[i].hours} h${lamps[i].on ? '' : ' (σβηστή)'}'
            ].join(', ');
  @override
  String get projectorErrors => 'Σφάλματα';
  @override
  String partName(ProjectorPart p) => switch (p) {
        ProjectorPart.fan => 'ανεμιστήρας',
        ProjectorPart.lamp => 'λάμπα',
        ProjectorPart.temperature => 'θερμοκρασία',
        ProjectorPart.cover => 'κάλυμμα',
        ProjectorPart.filter => 'φίλτρο',
        ProjectorPart.other => 'άλλο',
      };
  @override
  String errorsLine(PjlinkErrors? e) {
    if (e == null) return '-';
    if (e.allOk) return 'κανένα';
    return [
      for (final p in e.errors) '${partName(p)}: ΣΦΑΛΜΑ',
      for (final p in e.warnings) '${partName(p)}: προειδοποίηση',
    ].join(', ');
  }

  @override
  String get projectorCommands => 'Εντολές και απαντήσεις';
  @override
  String get projectorNoCommands => 'Καμία εντολή ακόμη (το πάνελ ρωτά τον προβολέα κάθε λίγα δευτερόλεπτα).';
  @override
  String exchangeLine(ProjectorExchange x) =>
      '${x.command}  ->  ${!x.sent ? 'δεν στάλθηκε' : (x.answer ?? (x.ok ? 'OK' : 'χωρίς απάντηση'))}${x.sent ? '  (${x.ms} ms)' : ''}';
  @override
  String exchangeProblem(ProjectorExchange x) => x.problem == null ? '' : msg(x.problem!);
  @override
  String get projectorBusy => 'αποστολή ...';
  @override
  String projectorCommandName(ProjectorCommandKind k, {String? input}) => switch (k) {
        ProjectorCommandKind.powerOn => 'Άναμμα του προβολέα',
        ProjectorCommandKind.powerOff => 'Σβήσιμο του προβολέα',
        ProjectorCommandKind.muteOn => 'Σίγαση AV (εικόνα και ήχος)',
        ProjectorCommandKind.muteOff => 'Τέλος της σίγασης AV',
        ProjectorCommandKind.input => 'Αλλαγή του προβολέα στην είσοδο ${input ?? ''}',
      };
  @override
  String get projectorAskTitle => 'Να σταλεί στον προβολέα;';
  @override
  String projectorAskBody(ProjectorCommandKind k, {required bool film, String? input}) => [
        if (film) 'Υπάρχει φορτωμένη ταινία: το κοινό μπορεί να το δει.',
        switch (k) {
          ProjectorCommandKind.powerOff => 'Ο προβολέας σβήνει και χρειάζεται την ψύξη του πριν ανάψει ξανά '
              '(συνήθως 1 με 2 λεπτά, και μετά την προθέρμανσή του).',
          ProjectorCommandKind.muteOn => 'Η εικόνα γίνεται μαύρη στον ίδιο τον προβολέα.',
          ProjectorCommandKind.input => 'Ο προβολέας ψάχνει εικόνα στην άλλη είσοδο.',
          _ => '',
        },
        '${projectorCommandName(k, input: input)} τώρα;',
      ].where((x) => x.isNotEmpty).join(' ');
  @override
  String get projectorSend => 'Αποστολή';
  @override
  String get projectorPrerollTitle => 'ΠΡΟΒΟΛΕΑΣ';
  @override
  String get projectorOfflineBanner => 'ΠΡΟΒΟΛΕΑΣ: ΔΕΝ ΑΠΑΝΤΑ';

  // Show settings: the projector's network control (P6)
  @override
  String get pjlinkHeading => 'ΕΛΕΓΧΟΣ ΠΡΟΒΟΛΕΑ (PJLink)';
  @override
  String get pjlinkHost => 'Διεύθυνση του προβολέα';
  @override
  String get pjlinkHostHint => 'διεύθυνση IP ή όνομα, π.χ. 192.168.1.60· κενό = χωρίς έλεγχο προβολέα';
  @override
  String get pjlinkPort => 'Θύρα';
  @override
  String get pjlinkPortHint => '4352 (PJLink)';
  @override
  String get pjlinkPassword => 'Κωδικός';
  @override
  String get pjlinkPasswordHint => 'ο κωδικός PJLink του προβολέα· κενό = κανένας';
  @override
  String get pjlinkPowerOnAtArm => 'Ο προβολέας ανάβει μόνος του όταν μια προγραμματισμένη έναρξη μπαίνει σε ετοιμότητα (αν είναι σβηστός)';
  @override
  String get pjlinkPowerOnAtArmHint => 'Όχι: το πρόγραμμα μόνο προειδοποιεί. Τη σίγαση AV δεν την αλλάζει ποτέ μόνο του.';

  @override
  String get showModeHeading => 'Λειτουργία παράστασης (αυτό το παράθυρο)';
  @override
  String get showModeHint => 'Όσο είναι ενεργή, το κουμπί κλεισίματος, το Alt+F4 και το Ctrl+Q ρωτούν πριν από την έξοδο, '
      'και αυτό το παράθυρο δεν αλλάζει μέγεθος ούτε μεγιστοποιείται κατά λάθος. Δεν είναι η λειτουργία προβολής του Inclusia '
      '(Ctrl+Shift+M).';
  @override
  String get showModeWhileFilm => 'Ενεργή όσο μια ταινία είναι φορτωμένη (παίζει, σε παύση ή σε ετοιμότητα)';
  @override
  String get showModeAlways => 'Πάντα ενεργή';
  @override
  String get operatorFullScreen => 'Αυτό το παράθυρο σε πλήρη οθόνη στην οθόνη του φορητού ($fullScreenKey)';
  @override
  String get operatorFullScreenHint => 'Η κύρια οθόνη στις ρυθμίσεις οθόνης των Windows: η οθόνη του φορητού, ποτέ ο '
      'προβολέας. Το $fullScreenKey ξανά ή αυτός ο διακόπτης φέρνει πίσω το παράθυρο.';
  @override
  String get fullScreenKey => 'F11';
  @override
  String get fullScreenAction => 'Αυτό το παράθυρο σε πλήρη οθόνη, ή πίσω';
  @override
  String get showModeChip => 'ΠΑΡΑΣΤΑΣΗ';
  @override
  String showModeWhy(String why) => why == 'setting' ? 'πάντα ενεργή στις Ρυθμίσεις' : 'μια ταινία είναι φορτωμένη';
  @override
  String showModeChipHint(String why) => 'Η λειτουργία παράστασης είναι ενεργή ($why): η έξοδος ρωτά πρώτα, το παράθυρο '
      'κρατά το μέγεθός του. Αλλάζει στις Ρυθμίσεις (Ctrl+,).';
  @override
  String get quitShowModeBody => 'Η λειτουργία παράστασης είναι ενεργή. Ο προβολέας κρατά ό,τι δείχνει τώρα και το mpv μένει· '
      'οι προγραμματισμένες ενάρξεις, τα cues και ο πίνακας του Inclusia περιμένουν ώσπου να ξεκινήσει ξανά το Show Player.';
  @override
  String get quitYes => 'Έξοδος';
  @override
  String get quitNo => 'Να μείνει ανοιχτό';
  @override
  String get quitStay => 'Να μείνει ανοιχτό το Show Player';
  @override
  String get quitKeepProjector => 'Έξοδος, ο προβολέας μένει όπως είναι';
  @override
  String get quitCloseProjector => 'Έξοδος και κλείσιμο του προβολέα';
  @override
  String quitBody({required bool filmOn, String? title, required bool showMode}) =>
      '${filmOn ? '${title == null ? 'Μια ταινία' : '«$title»'} είναι στον προβολέα. Αν ο προβολέας μείνει όπως είναι, η ταινία '
          'συνεχίζει και το Show Player την αναλαμβάνει όταν ξεκινήσει ξανά. Αν κλείσει, το mpv σταματά και η οθόνη του '
          'προβολέα δείχνει την επιφάνεια εργασίας.' : 'Αν κλείσει ο προβολέας, το mpv σταματά και η οθόνη του προβολέα δείχνει '
          'την επιφάνεια εργασίας. Αν μείνει, κρατά ό,τι δείχνει και το Show Player τον αναλαμβάνει όταν ξεκινήσει ξανά.'}'
      '${showMode ? ' Η λειτουργία παράστασης είναι ενεργή: οι προγραμματισμένες ενάρξεις, τα cues και ο πίνακας του Inclusia '
          'περιμένουν ώσπου να ξεκινήσει ξανά το Show Player.' : ''}';
  @override
  String mpvSourceWords(String source) => switch (source) {
        'command_line' => 'από το --mpv',
        'bundled' => 'δίπλα στην εφαρμογή',
        'show_file' => 'από το "mpv" του αρχείου προβολής',
        'environment' => 'από το AURACAST_MPV',
        'pinned' => 'από τον σταθερό φάκελο',
        _ => 'από το PATH',
      };

  // ---- P8: τηλεχειρισμός (OSC), εισαγόμενες εμφανίσεις -----------------------------------------------

  @override
  String get remoteHeading => 'Τηλεχειρισμός (OSC)';
  @override
  String get remoteHint => 'Ένα Stream Deck με το Bitfocus Companion, ή μια κονσόλα φωτισμού, στέλνει GO, αναπαραγωγή, '
      'παύση, BLACKOUT, το επόμενο και το προηγούμενο στοιχείο και την εικόνα αναμονής ως OSC. Κάθε εντολή ακολουθεί τους '
      'κανόνες του πλήκτρου της: ό,τι θα σας ρωτούσε πρώτα απορρίπτεται, και το BLACKOUT γίνεται πάντα δεκτό. Οι διευθύνσεις '
      'είναι στον οδηγό χειριστή.';
  @override
  String remoteModeLabel(RemoteMode m, OscInConfig? fromShow) => switch (m) {
        RemoteMode.show =>
          'Όπως λέει το αρχείο προβολής (τώρα: ${fromShow == null || !fromShow.on ? 'ανενεργός' : fromShow.lan ? 'ενεργός, από το δίκτυο' : 'ενεργός, μόνο από αυτόν τον φορητό'})',
        RemoteMode.off => 'Ανενεργός',
        RemoteMode.local => 'Ενεργός, μόνο από αυτόν τον φορητό (127.0.0.1)',
        RemoteMode.lan => 'Ενεργός, από το δίκτυο: μόνο οι διευθύνσεις παρακάτω',
      };
  @override
  String get remotePortLabel => 'Θύρα (κενό: του αρχείου προβολής, αλλιώς 7700)';
  @override
  String get remoteAllowLabel => 'Επιτρεπόμενες διευθύνσεις (192.168.1.20 ή 192.168.1.0/24, χωρισμένες με κενά ή κόμματα)';
  @override
  String get remoteAllowNeeded => 'Γράψτε τουλάχιστον μία διεύθυνση: ως τότε ακούγεται μόνο αυτός ο φορητός.';
  @override
  String remoteListening(String where) => 'Ακούει στο $where.';
  @override
  String get remoteOffNow => 'Ανενεργός: δεν ακούγεται κανένα τηλεχειριστήριο.';
  @override
  String remoteBadAddress(String a) => '«$a» δεν είναι διεύθυνση ή δίκτυο IPv4';
  @override
  String get remoteBadPort => 'Μια θύρα από 1024 έως 65535';
  @override
  String get remoteApply => 'Εφαρμογή';
  @override
  String get remoteChip => 'ΤΗΛΕΧΕΙΡΙΣΜΟΣ';
  @override
  String remoteChipHint(String where) =>
      'Η είσοδος OSC ακούει στο $where: ένα τηλεχειριστήριο μπορεί να στείλει GO, BLACKOUT και άλλα (Ρυθμίσεις, Ctrl+,).';
  @override
  String remoteCommandWords(String c) => switch (c) {
        'go' => 'GO',
        'play' => 'αναπαραγωγή',
        'pause' => 'παύση',
        'blackout' => 'BLACKOUT',
        'next' => 'επόμενο στοιχείο',
        'previous' => 'προηγούμενο στοιχείο',
        'holding' => 'εικόνα αναμονής',
        _ => c,
      };
  @override
  String remoteLogLine(Map<String, Object?> l) {
    String v(String k) => l[k] == null ? '' : '${l[k]}';
    final what = l['command'] == null ? v('path') : remoteCommandWords(v('command'));
    final on = l['on'] == null ? '' : (l['on'] == true ? ' ενεργό' : ' ανενεργό');
    final reason = msgJson(l['reason'], v('reason'));
    return switch (v('result')) {
      'done' => 'Τηλεχειρισμός: $what$on (${v('from')})',
      'nothing' => 'Τηλεχειρισμός: $what$on (${v('from')}): $reason',
      'unreadable' => 'Τηλεχειρισμός: μήνυμα που δεν διαβάζεται από ${v('from')}',
      _ => 'Τηλεχειρισμός, απορρίφθηκε: $what$on (${v('from')}): $reason',
    };
  }

  @override
  String oscInLogLine(Map<String, Object?> l) => l['on'] == true
      ? 'Η είσοδος OSC ακούει στο ${l['address']}:${l['port']}'
      : (l['error'] != null ? 'Είσοδος OSC: ${msgJson(l['error'], '')}' : 'Η είσοδος OSC είναι ανενεργή');
  @override
  String remoteSenderRefused(String from) => 'OSC από $from: αγνοήθηκε, η διεύθυνση δεν επιτρέπεται';
  @override
  String get skinImport => 'Εισαγωγή αρχείου εμφάνισης ...';
  @override
  String get skinFiles => 'Αρχεία εμφάνισης';
  @override
  String skinImported(String name, bool replaced) => replaced
      ? 'Εισήχθη ξανά: $name (αντικατέστησε το προηγούμενο αρχείο με το ίδιο id). Επιλέχθηκε: η Αποθήκευση τη βάζει σε χρήση.'
      : 'Εισήχθη: $name. Επιλέχθηκε: η Αποθήκευση τη βάζει σε χρήση.';
  @override
  String get skinImportRefused => 'Αυτό το αρχείο εμφάνισης δεν μπορεί να χρησιμοποιηθεί';
  @override
  String get skinImportRefusedLead => 'Κάθε ρόλος χρώματος ελέγχεται με τους κανόνες των ενσωματωμένων εμφανίσεων. '
      'Διορθώστε αυτά στο αρχείο και εισαγάγετέ το ξανά:';
  @override
  String skinProblem(SkinProblem p) => '${p.safety ? 'Χρώμα ασφαλείας: ' : ''}${switch (p.code) {
        'contrast' => '${p.args['what']} πάνω σε ${p.args['on']}: αντίθεση ${'${p.args['ratio']}'.replaceAll('.', ',')} : 1, '
            'χρειάζεται τουλάχιστον ${'${p.args['least']}'.replaceAll('.', ',')} : 1',
        'opaque' => 'το ${p.args['role']} πρέπει να είναι αδιαφανές (ένα χρώμα από πίσω θα άλλαζε την αντίθεσή του)',
        'blackout_red' => 'το blackout ${p.args['color']} πρέπει να είναι έντονο κόκκινο (το πλήκτρο BLACKOUT μοιάζει ίδιο σε '
            'κάθε εμφάνιση)',
        'id' => 'id: «${p.args['id']}»: 1 έως 40 πεζά γράμματα, ψηφία, _ ή -',
        'builtin' => 'id: «${p.args['id']}» είναι ενσωματωμένη εμφάνιση· δώστε στο αρχείο δικό του id',
        'read' => 'το αρχείο δεν διαβάζεται${p.args['error'] == null ? '' : ': ${p.args['error']}'}',
        _ => p.en,
      }}';
  @override
  String skinRemove(String name) => 'Αφαίρεση της εισαγόμενης εμφάνισης $name';
  @override
  String get skinImportedTag => 'εισαγόμενη';

  // ---- the source viewer and the Resolve keys (P11b) ---------------------------------------------

  @override
  String get keysSource => 'ΠΛΗΚΤΡΑ: ΠΗΓΗ';
  @override
  String get keysProgram => 'ΠΛΗΚΤΡΑ: ΠΡΟΓΡΑΜΜΑ';
  @override
  String get sourceLabel => 'ΠΗΓΗ';
  @override
  String get programLabel => 'ΠΡΟΓΡΑΜΜΑ';
  @override
  String get keysHint => 'Το Q δίνει τα πλήκτρα του Resolve (J K L, βέλη, I O) στην οθόνη πηγής ή στην ταινία του προβολέα';
  @override
  String get keysChipSemantics => 'Πλήκτρα Resolve';
  @override
  String get sourceEmpty => 'Καμία ταινία ανοιχτή. Επιλέξτε μία στη λίστα και πατήστε T, ή κάντε της διπλό κλικ.';
  @override
  String get sourceNoPicture => 'Χωρίς εικόνα σε αυτό το σύστημα: ο χρόνος, τα σημάδια και τα πλήκτρα δουλεύουν.';
  @override
  String get sourceStarting => 'η οθόνη πηγής ξεκινά ...';
  @override
  String get sourceOpening => 'άνοιγμα ...';
  @override
  String sourceSpeed(double speed) => speed == 0
      ? 'σταματημένη'
      : (speed > 0 ? 'παίζει ${speedLabel(speed)}' : 'προς τα πίσω ${speedLabel(-speed)}');
  @override
  String get sourceNoMarks => 'Χωρίς σημείο αρχής ή τέλους: η ταινία παίζει από την αρχή ως το τέλος της.';
  @override
  String sourceSoundOn(String device) => 'Ήχος: $device';
  @override
  String get sourceSoundOff => 'Ήχος κλειστός';
  @override
  String get sourceSoundNone => 'Καμία έξοδος του laptop εκτός από την κάρτα του Inclusia: σιωπή';
  @override
  String get sourceLight => 'ελαφριά αποκωδικοποίηση: ταινία στον προβολέα';
  @override
  String get sourceClose => 'Κλείσιμο';
  @override
  String get sourceOpenButton => 'Πηγή';
  @override
  String get sourceOpenHint => 'Η επιλεγμένη ταινία στην οθόνη πηγής (T, ή διπλό κλικ): ποτέ στον προβολέα';
  @override
  String get sourceScrubLabel => 'Θέση στην οθόνη πηγής';
  @override
  String get programScrubLabel => 'Θέση της ταινίας του προβολέα';
  @override
  String scrubLabel(double t, FrameRate? r) => '${Timecode.ofSeconds(t, r ?? fallbackRate)}  ${formatClock(t)}';
  @override
  String get inLabelShort => 'IN';
  @override
  String get outLabelShort => 'OUT';
  @override
  String get durationLabel => 'Διάρκεια';
  @override
  String get trimmedLabel => 'Παίζει';
  @override
  String sourceScrubValue(SourceState s) => [
        'θέση ${s.timecode}',
        'αρχή ${s.inS == null ? 'καμία' : inOutTime(s.inS!, s.frameRate)}',
        'τέλος ${s.outS == null ? 'κανένα' : inOutTime(s.outS!, s.frameRate)}',
      ].join(', ');
  @override
  String sourceAnnounce(String what, SourceState s) => switch (what) {
        'source' => 'Πλήκτρα στην οθόνη πηγής${s.title == null ? '' : ': ${s.title}'}',
        'program' => 'Πλήκτρα στην ταινία του προβολέα',
        'open' => 'Οθόνη πηγής: ${s.title ?? ''}',
        'in' => 'Σημείο αρχής ${s.inS == null ? 'κανένα' : inOutTime(s.inS!, s.frameRate)}',
        'out' => 'Σημείο τέλους ${s.outS == null ? 'κανένα' : inOutTime(s.outS!, s.frameRate)}',
        'clear_in' => 'Το σημείο αρχής σβήστηκε',
        'clear_out' => 'Το σημείο τέλους σβήστηκε',
        'clear_both' => 'Τα σημεία αρχής και τέλους σβήστηκαν',
        'undo' => 'Αναιρέθηκε',
        'closed' => 'Η οθόνη πηγής έκλεισε',
        'split' => 'Κόψιμο εδώ, μετά το ${s.timecode}. Το SMART CUT ψάχνει γύρω του. Enter: οι λεπτομέρειες· Esc: ακύρωση',
        'smart_cut' => 'Το SMART CUT έψαξε: τα κουμπιά προτείνουν τα σημεία του· το καρέ στην οθόνη μένει επιλεγμένο αν δεν διαλέξετε άλλο',
        'split_done' => 'Κόπηκε: τα μέρη και το διάλειμμα είναι στη λίστα. Το Ctrl+Z το αναιρεί',
        'split_cancelled' => 'Το κόψιμο ακυρώθηκε',
        _ => '',
      };
  @override
  String get resolveChangesHeading => 'ΑΛΛΑΓΕΣ ΣΤΗΝ 0.38.0 (ΟΠΩΣ ΣΤΟ DAVINCI RESOLVE)';
  @override
  String get allKeysHeading => 'ΟΛΑ ΤΑ ΠΛΗΚΤΡΑ';
  @override
  String resolveWas(String old) => old.isEmpty ? 'νέο' : 'και $old, όπως πριν';
  @override
  String get cinemaViewerEsc => 'Έξοδος από την κινηματογραφική προβολή (Ctrl+F)';
  @override
  String get viewerKeysHeading => 'ΠΛΗΚΤΡΑ RESOLVE (Q: η οθόνη που τα έχει)';
  @override
  String viewerActionLabel(ViewerAction a) => switch (a) {
        ViewerAction.reverse => 'Παίξιμο προς τα πίσω· ξανά: γρηγορότερα (2x, 4x, 8x)',
        ViewerAction.stop => 'Στάση· πατημένο με J ή L: ένα καρέ (πάτημα) ή αργά (κράτημα)',
        ViewerAction.forward => 'Παίξιμο· ξανά: γρηγορότερα (2x, 4x, 8x)',
        ViewerAction.frameBack => 'Ένα καρέ πίσω',
        ViewerAction.frameForward => 'Ένα καρέ μπροστά',
        ViewerAction.secondBack => 'Ένα δευτερόλεπτο πίσω',
        ViewerAction.secondForward => 'Ένα δευτερόλεπτο μπροστά',
        ViewerAction.prevMark => 'Το προηγούμενο σημάδι (αρχή, IN, OUT, τέλος)',
        ViewerAction.nextMark => 'Το επόμενο σημάδι (αρχή, IN, OUT, τέλος)',
        ViewerAction.toStart => 'Το πρώτο καρέ της ταινίας',
        ViewerAction.toEnd => 'Το τελευταίο καρέ της ταινίας',
        ViewerAction.clearIn => 'Σβήσιμο του σημείου αρχής',
        ViewerAction.clearOut => 'Σβήσιμο του σημείου τέλους',
        ViewerAction.clearBoth => 'Σβήσιμο των σημείων αρχής και τέλους',
        ViewerAction.goToIn => 'Στο σημείο αρχής',
        ViewerAction.goToOut => 'Στο σημείο τέλους',
        ViewerAction.openSource => 'Η επιλεγμένη ταινία στην οθόνη πηγής',
        ViewerAction.prevItem => 'Η προηγούμενη ταινία της λίστας στην οθόνη πηγής',
        ViewerAction.nextItem => 'Η επόμενη ταινία της λίστας στην οθόνη πηγής',
        ViewerAction.switchViewer => 'Τα πλήκτρα Resolve στην οθόνη πηγής ή στην ταινία του προβολέα',
        ViewerAction.closeSource => 'Κλείσιμο της οθόνης πηγής',
        ViewerAction.undo => 'Αναίρεση του τελευταίου σημείου αρχής ή τέλους',
        ViewerAction.redo => 'Επανάληψη ό,τι αναίρεσε το Ctrl+Z',
        ViewerAction.cinemaViewer => 'Κινηματογραφική προβολή: η προεπισκόπηση σε όλη την οθόνη, ή πίσω',
        ViewerAction.projectorWindow => 'Το παράθυρο του προβολέα σε πλήρη οθόνη ή σε παράθυρο',
        ViewerAction.split => 'ΚΟΨΙΜΟ ΕΔΩ: δύο μέρη με διάλειμμα, κομμένα μετά το καρέ στην οθόνη',
        ViewerAction.markCredits => 'Οι τίτλοι τέλους αρχίζουν στο καρέ της οθόνης (κρατιέται με την ταινία)',
        ViewerAction.playStop => 'Παίξιμο ή στάση',
        ViewerAction.setIn => 'Σημείο αρχής στο καρέ της οθόνης',
        ViewerAction.setOut => 'Σημείο τέλους μετά το καρέ της οθόνης',
        ViewerAction.toggleSound => 'Ο ήχος της οθόνης πηγής στο laptop ανοιχτός ή κλειστός',
        ViewerAction.jumpOut10 => '10 s πριν από το σημείο τέλους',
        ViewerAction.jumpOut20 => '20 s πριν από το σημείο τέλους',
        ViewerAction.jumpOut30 => '30 s πριν από το σημείο τέλους',
      };
  @override
  String viewerProgramNote(ViewerAction a) => switch (a) {
        ViewerAction.reverse => 'προβολέας: ποτέ',
        ViewerAction.stop => 'προβολέας: Παύση (ρωτά)',
        ViewerAction.forward => 'προβολέας: Παίξιμο στο 1x',
        ViewerAction.clearBoth || ViewerAction.undo || ViewerAction.projectorWindow || ViewerAction.openSource ||
              ViewerAction.switchViewer || ViewerAction.closeSource =>
          '',
        ViewerAction.prevItem || ViewerAction.nextItem => 'προβολέας: η επιλογή της λίστας',
        ViewerAction.split => 'μόνο στην οθόνη πηγής',
        _ when programSeekActions.contains(a) => 'προβολέας: σταματημένη ταινία, Πρόβα ή Προετοιμασία',
        _ => '',
      };
  @override
  String get viewerSourceOnly => 'οθόνη πηγής';
  @override
  String get viewerSharedKeys => 'Με τα πλήκτρα στην ΠΗΓΗ, τα Space (παίξιμο ή στάση), I και O (αρχή, τέλος), Alt+I και Alt+O, Πάνω '
      'και Κάτω (τα σημάδια), Enter (άνοιγμα της επιλεγμένης ταινίας) και 1 2 3 δουλεύουν στην οθόνη πηγής, ποτέ στον προβολέα.';
  @override
  String get projectorWindowMenu => 'Παράθυρο προβολέα σε πλήρη οθόνη';
  @override
  String get projectorWindowAskTitle => 'Παράθυρο αντί για πλήρη οθόνη στον προβολέα;';
  @override
  String get projectorWindowAskBody => 'Μια ταινία είναι φορτωμένη και ο προβολέας τη δείχνει: το κοινό θα δει την επιφάνεια '
      'εργασίας γύρω από μικρότερη εικόνα.';
  @override
  String get projectorWindowAskYes => 'Σε παράθυρο';
  @override
  String get projectorWindowAskNo => 'Να μείνει σε πλήρη οθόνη';
  @override
  String get projectorWindowed => 'παράθυρο σε αυτή την οθόνη';
  @override
  String projectorMinimized({required bool filmLoaded}) => filmLoaded
      ? 'Το παράθυρο του προβολέα είναι ελαχιστοποιημένο ενώ είναι φορτωμένη ταινία: το κοινό μπορεί να δει την επιφάνεια εργασίας. '
          'Το Shift+F11 το επαναφέρει'
      : 'Το παράθυρο του προβολέα είναι ελαχιστοποιημένο: το κοινό μπορεί να δει την επιφάνεια εργασίας. Το Shift+F11 το επαναφέρει';
  @override
  String get itemNoMarks => 'Χωρίς σημείο αρχής ή τέλους: η ταινία παίζει ολόκληρη. Το T την ανοίγει στην οθόνη πηγής για να '
      'τα βάλετε με το μάτι.';
  @override
  String get inOutChip => 'IN/OUT';
  @override
  String inOutChipSemantics(double? inS, double? outS) =>
      'αρχή ${inS == null ? 'η αρχή της' : FilmTime.format(inS)}, τέλος ${outS == null ? 'το τέλος της' : FilmTime.format(outS)}';
  @override
  String get undoButton => 'Αναίρεση';
  @override
  String get clearButton => 'Σβήσιμο';

  // ---- 0.14.0 (P11c) ------------------------------------------------------------------------------------

  @override
  String cutTimecode(double cut, FrameRate r) => Timecode.format(Timecode.frameAt(cut - 0.5 / r.fps, r), r);
  @override
  String announceIntermissionDue(IntermissionView v) => intermissionDueLine(v);
  @override
  String timecodeOf(double cut, FrameRate r) => 'τελευταίο καρέ του 1ου μέρους: ${cutTimecode(cut, r)}';
  @override
  String get splitButton => 'Κόψιμο εδώ';
  @override
  String get splitSourceOnly => 'Το ΚΟΨΙΜΟ ΕΔΩ γίνεται στην οθόνη πηγής: το T ανοίγει εκεί την επιλεγμένη ταινία (η ταινία που βλέπει '
      'το κοινό δεν κόβεται ποτέ ενώ παίζει).';
  @override
  String splitStripTitle(String where) => 'ΚΟΨΙΜΟ ΕΔΩ: $where. Το 2ο μέρος αρχίζει με το επόμενο καρέ.';
  @override
  String get smartCutLooking => 'SMART CUT: ψάχνει 5 s πριν και μετά για αλλαγή σκηνής ή ήσυχη στιγμή ...';
  @override
  String smartCutFailed(String e) => 'Το SMART CUT δεν μπόρεσε να ψάξει ($e). Το καρέ στην οθόνη είναι καλό σημείο.';
  @override
  String get smartCutNothing => 'SMART CUT: καμία καθαρή αλλαγή σκηνής ή ήσυχη στιγμή μέσα σε 5 s. Το καρέ στην οθόνη είναι καλό σημείο.';
  @override
  String smartCutFound(int n) =>
      'Το SMART CUT βρήκε ${n == 1 ? 'ένα καλύτερο σημείο' : '$n καλύτερα σημεία'}: ένα κλικ το δείχνει στην εικόνα.';
  @override
  String get cutExact => 'Το καρέ στην οθόνη';
  @override
  String cutCandidate(CutCandidate c, FrameRate r) {
    final what = switch (c.kind) {
      CutKind.sceneQuiet => 'Αλλαγή σκηνής, ήσυχα',
      CutKind.scene => 'Αλλαγή σκηνής',
      CutKind.quiet => 'Ήσυχη στιγμή',
    };
    final sign = c.offsetS >= 0 ? '+' : '-';
    final db = c.kind == CutKind.scene || c.levelDb == null ? '' : ', ${c.levelDb!.round()} dB';
    return '$what $sign${dec(c.offsetS.abs(), 1)} s$db';
  }

  @override
  String get splitNext => 'Κόψιμο ...';
  @override
  String splitDialogTitle(String title) => 'Κόψιμο της «$title»';
  @override
  String get splitSave => 'Κόψιμο';
  @override
  String splitCutLine(double cut, FrameRate r, CutCandidate? c) => c == null
      ? 'Το σημείο: μετά το ${cutTimecode(cut, r)}, το καρέ που διαλέξατε. Το 1ο μέρος τελειώνει με αυτό· το 2ο αρχίζει με το επόμενο.'
      : 'Το σημείο: μετά το ${cutTimecode(cut, r)}, η πρόταση του SMART CUT (${cutCandidate(c, r)}). Το 1ο μέρος '
          'τελειώνει με αυτό το καρέ.';
  @override
  String splitPartTitle(int n) => 'Τίτλος του $nου μέρους (η λίστα, η οθόνη του Inclusia, τα κινητά)';
  @override
  String get splitIntermission => 'Διάλειμμα ανάμεσα στα μέρη';
  @override
  String get splitIntermissionOn => 'Η διαφάνεια με την αντίστροφη μέτρηση στον προβολέα· το Inclusia και τα κινητά λένε ΔΙΑΛΕΙΜΜΑ.';
  @override
  String get splitIntermissionOff => 'Χωρίς διάλειμμα: το 1ο μέρος σταματά απαλά και το 2ο περιμένει έτοιμο το Play.';
  @override
  String get splitGentle => 'ΑΠΑΛΟ ΣΤΑΜΑΤΗΜΑ ΚΑΙ ΞΕΚΙΝΗΜΑ';
  @override
  String get splitFadeOut => 'Σβήσιμο του 1ου μέρους (s)';
  @override
  String get splitFadeOutHint => 'σε μαύρο και σιωπή στο τέλος του';
  @override
  String get splitOverlap => 'Το 2ο μέρος αρχίζει νωρίτερα (s)';
  @override
  String get splitOverlapHint => 'πριν από το σημείο, για να ξαναβρεί το κοινό πού ήταν';
  @override
  String get splitFadeIn => 'Άνοιγμα του 2ου μέρους (s)';
  @override
  String get splitFadeInHint => 'από μαύρο και σιωπή';
  @override
  String get splitUndoNote => 'Το Ctrl+Z αναιρεί το κόψιμο· η ΕΝΩΣΗ ΜΕΡΩΝ (Ctrl+J) το κάνει πάλι μία ταινία όποτε θέλετε.';
  @override
  String secondsProblem(double max) => 'αριθμός δευτερολέπτων, 0..${max.round()}';
  @override
  String splitDone(String title, int? lengthS) => lengthS == null
      ? 'Κόπηκε: η «$title» είναι δύο μέρη. Το Ctrl+Z το αναιρεί.'
      : 'Κόπηκε: η «$title» είναι δύο μέρη με διάλειμμα ${(lengthS / 60).round()} λεπτών ανάμεσα. Το Ctrl+Z το αναιρεί.';

  @override
  String get intermissionWord => 'ΔΙΑΛΕΙΜΜΑ';
  @override
  String get intermissionUnplanned => 'ΔΙΑΛΕΙΜΜΑ ΤΩΡΑ';
  @override
  String get intermissionMinutes => 'Διάρκεια (λεπτά)';
  @override
  String get intermissionMinutesHint => '1 έως 120· ένα λεπτό πάνω ή κάτω ενώ τρέχει';
  @override
  String get intermissionMinutesProblem => 'αριθμός λεπτών, 1..120';
  @override
  String get intermissionEndLabel => 'Στο τέλος του';
  @override
  String get intermissionEndGo => 'Περιμένει το GO';
  @override
  String get intermissionEndAuto => 'Ξεκινά μόνο του';
  @override
  String intermissionMusicOn(AudioOutput out) => switch (out) {
        AudioOutput.hall => 'Μουσική στην αίθουσα',
        AudioOutput.laptop => 'Μουσική στην έξοδο του φορητού',
        AudioOutput.none => 'Μουσική (χωρίς ήχο: πρόβα)',
        AudioOutput.auto => 'Μουσική (στο Inclusia, αλλιώς στην αίθουσα)',
        AudioOutput.hub => 'Μουσική στο Inclusia',
        AudioOutput.card => 'Μουσική στην κάρτα ήχου',
      };
  @override
  String get intermissionSilence => 'Καμία: σιωπή';
  @override
  String get intermissionSilenceButton => 'Σιωπή';
  @override
  String intermissionMusicHintOn(AudioOutput out, {String? device}) => switch (out) {
        AudioOutput.hall =>
          'Παίζει στην έξοδο της αίθουσας${device == null ? '' : ' ($device)'} όσο φαίνεται η διαφάνεια· σβήνει πριν από την ταινία',
        AudioOutput.laptop => 'Παίζει στην έξοδο του φορητού (πρόβα) όσο φαίνεται η διαφάνεια· σβήνει πριν από την ταινία',
        AudioOutput.none => 'Δεν ακούγεται: η προβολή παίζει χωρίς ήχο (πρόβα)· με ήχο σβήνει πριν από την ταινία',
        AudioOutput.auto => 'Παίζει στο Inclusia όταν είναι συνδεδεμένο, αλλιώς στην έξοδο της αίθουσας, όσο φαίνεται '
            'η διαφάνεια· σβήνει πριν από την ταινία',
        AudioOutput.hub => 'Παίζει σε κάθε μετάδοση όσο φαίνεται η διαφάνεια· σβήνει πριν από την ταινία',
        AudioOutput.card => 'Παίζει στις δρομολογημένες εξόδους της κάρτας ήχου όσο φαίνεται η διαφάνεια· σβήνει πριν από την ταινία',
      };
  @override
  String get intermissionPicture => 'Εικόνα στον προβολέα';
  @override
  String get intermissionPictureNone => 'Καμία: η διαφάνεια διαλείμματος';
  @override
  String get intermissionPictureSlideButton => 'Η διαφάνεια';
  @override
  String get intermissionPictureHint => 'Δική σας εικόνα (PNG ή JPG) αντί για τη διαφάνεια διαλείμματος· το «Επιστρέφουμε στις» '
      'και η αντίστροφη μέτρηση γράφονται πάνω της';
  @override
  String get intermissionPictureMissing => 'δεν βρέθηκε: η διαφάνεια διαλείμματος στη θέση της';
  @override
  String get intermissionPictureHolding => 'Η διαφάνεια αναμονής (του προγράμματος)';
  @override
  String get intermissionLevel => 'Ένταση μουσικής (1..100)';
  @override
  String get intermissionLevelProblem => 'ακέραιος, 1..100';
  @override
  String get musicFiles => 'Μουσική';
  @override
  String get intermissionEditorTitle => 'Διάλειμμα';
  @override
  String get intermissionTitleHint => 'Οι λέξεις της λίστας και του Inclusia· η διαφάνεια στον προβολέα λέει ΔΙΑΛΕΙΜΜΑ · INTERMISSION';
  @override
  String get intermissionEditorNote =>
      'Η διαφάνεια δείχνει το «Επιστρέφουμε στις» και την αντίστροφη μέτρηση· 15 s πριν από το τέλος η επόμενη ταινία περιμένει '
      'πίσω της, έτοιμη.';
  @override
  String get intermissionButton => 'Διάλειμμα';
  @override
  String get joinButton => 'Ένωση μερών';
  @override
  String intermissionRowLine(IntermissionConfig c) =>
      '${(c.lengthS / 60).round()} λεπτά, μετά ${c.end == IntermissionEnd.go ? 'GO' : 'μόνο του'}${c.music == null ? '' : ', μουσική'}${c.picture == null ? '' : ', δική του εικόνα'}';
  @override
  String intermissionRunningShort(IntermissionView v) => v.due ? 'ήρθε η ώρα' : 'απομένουν ${v.remainingText}';
  @override
  String partChip(ShowItem it) => '${it.split!.part}/${it.split!.of}';
  @override
  String partChipSemantics(ShowItem it) => 'μέρος ${it.split!.part} από ${it.split!.of} της ${it.split!.title}';
  @override
  String partInfo(ShowItem it) {
    final sp = it.split!;
    final cut = sp.cutS;
    final overlap = cut != null && it.inS != null ? cut - it.inS! : null;
    return 'Μέρος ${sp.part} από ${sp.of} της «${sp.title}»'
        '${cut == null ? '' : ', κομμένη στο ${FilmTime.format(cut)}'}'
        '${overlap == null ? '' : ', αρχίζει ${dec(overlap, 1)} s πριν από αυτό'}.'
        ' Οι αλλαγές υποτίτλων και ήχου προτείνονται για όλα τα μέρη.';
  }

  @override
  String get fadeInField => 'Άνοιγμα (s)';
  @override
  String get fadeOutField => 'Σβήσιμο (s)';
  @override
  String get fadeHint => 'από ή προς μαύρο και σιωπή· κενό = κανένα';
  @override
  String linkedAskTitle(String title) => 'Όλα τα μέρη της «$title»;';
  @override
  String linkedAskBody(int n) => 'Αλλάξατε τους υπότιτλους ή τον ήχο ενός μέρους. Τα $n μέρη παίζουν την ίδια ταινία: '
      'να γίνει η αλλαγή σε όλα;';
  @override
  String get linkedAskAll => 'Σε όλα τα μέρη';
  @override
  String get linkedAskOne => 'Μόνο σε αυτό';
  @override
  String linkedSaved(int n) => 'Αποθηκεύτηκε στο αρχείο προβολής, και για τα $n μέρη.';
  @override
  String get joinNotPart => 'Το επιλεγμένο στοιχείο δεν είναι μέρος κομμένης ταινίας.';
  @override
  String get joinLastPart => 'Αυτό είναι το τελευταίο μέρος: επιλέξτε το προηγούμενο για να ενωθούν τα δύο.';
  @override
  String joined(String title, int partsLeft) => partsLeft <= 1
      ? 'Ενώθηκε: η «$title» είναι πάλι μία ταινία. Το Ctrl+Z το αναιρεί.'
      : 'Ενώθηκε: η «$title» έχει τώρα $partsLeft μέρη. Το Ctrl+Z το αναιρεί.';
  @override
  String get intermissionAdded => 'Προστέθηκε διάλειμμα μετά το επιλεγμένο στοιχείο: το E το επεξεργάζεται.';
  @override
  String get intermissionAlready => 'Ένα διάλειμμα τρέχει ήδη.';
  @override
  String get intermissionNowNoFilm => 'Το ΔΙΑΛΕΙΜΜΑ ΤΩΡΑ σταματά ταινία που παίζει (ή είναι σε παύση) στον προβολέα: δεν υπάρχει.';
  @override
  String get noIntermission => 'Κανένα διάλειμμα δεν τρέχει.';
  @override
  String get intermissionNowButton => 'Διάλειμμα τώρα';
  @override
  String get intermissionNowTitle => 'Διάλειμμα τώρα;';
  @override
  String get intermissionNowBody =>
      'Η ταινία σβήνει σε μαύρο και σιωπή (2 s) και σταματά· η διαφάνεια του διαλείμματος δείχνει την αντίστροφη μέτρηση. Στο '
      'τέλος του η ταινία ξαναρχίζει 5 s πριν από εκεί που σταμάτησε, από μαύρο. Η αναφορά προβολής το γράφει ως συμβάν.';
  @override
  String get intermissionNowYes => 'Διάλειμμα';
  @override
  String get intermissionNowBegan => 'Διάλειμμα τώρα: η ταινία έφτασε στο τέλος της πριν από την απάντηση και ξεκίνησε το δικό της διάλειμμα.';
  @override
  String get intermissionNowGone => 'Διάλειμμα τώρα: η ταινία δεν παίζει πια (τελείωσε ή σταμάτησε)· δεν άλλαξε τίποτα.';
  @override
  String intermissionEndAskTitle(PlayerAction a) => a == PlayerAction.playPause ? 'Τέλος του διαλείμματος τώρα;' : 'Τέλος του διαλείμματος;';
  @override
  String intermissionEndAskBody(IntermissionView v) => v.due
      ? 'Ήρθε η ώρα του.'
      : 'Στο κοινό απομένουν ${v.remainingText} διαλείμματος (επιστροφή στις ${v.backAt})· η διαφάνεια το λέει.';
  @override
  String get intermissionEndAskYes => 'Τέλος';
  @override
  String get intermissionEndAskNo => 'Να συνεχίσει το διάλειμμα';
  @override
  String intermissionBackAt(String t) => 'Επιστροφή στις $t';
  @override
  String get intermissionDueShort => 'ΩΡΑ';
  @override
  String intermissionNext(IntermissionView v) => v.nextTitle == null
      ? 'Δεν ακολουθεί τίποτα: η εικόνα αναμονής στο τέλος του.'
      : 'Ακολουθεί: ${v.nextTitle}${v.prepared ? ' (έτοιμη πίσω από τη διαφάνεια)' : ''}'
          '${v.unplanned && v.resumeAt != null ? ', από το ${FilmTime.format(v.resumeAt!)}' : ''}';
  @override
  String intermissionDueLine(IntermissionView v) => v.end == IntermissionEnd.auto
      ? 'Ήρθε η ώρα του: η ταινία ξεκινά μόνη της.'
      : 'Ήρθε η ώρα του: το GO (Space) ξεκινά ${v.nextTitle == null ? 'την ταινία' : 'την «${v.nextTitle}»'}.';
  @override
  String get minuteLess => '-1 λεπτό';
  @override
  String get minuteMore => '+1 λεπτό';
  @override
  String get fiveMinutesMore => '+5 λεπτά';
  @override
  String get intermissionGo => 'GO';
  @override
  String get intermissionResumeNow => 'Συνέχεια τώρα';
  @override
  String intermissionCardSemantics(IntermissionView v) =>
      '${v.unplanned ? 'Διάλειμμα τώρα' : 'Διάλειμμα'}, επιστροφή στις ${v.backAt}, απομένουν ${v.remainingText}';
  @override
  String announceIntermission(IntermissionView v) => 'Διάλειμμα, επιστροφή στις ${v.backAt}';
  @override
  String get announceIntermissionMinute => 'Απομένει ένα λεπτό διαλείμματος';

  // ---- 0.16.0 (P11e): το πάνελ Επεξεργασία, η πολλαπλή επιλογή, η αυτόματη αναπαραγωγή -------------

  @override
  String editingTitle(ShowItem it) => 'Επιθεωρητής: ${it.displayTitle}';
  @override
  String get editPanelEmpty => 'Επιλέξτε ένα στοιχείο της λίστας (Πάνω, Κάτω, ένα κλικ) για να το επεξεργαστείτε εδώ.';
  @override
  String get editPanelHint => 'Αποθηκεύεται στο αρχείο προβολής καθώς γράφετε: το Enter ή το Tab κρατά μια τιμή, το Esc '
      'φέρνει πίσω την προηγούμενη. Το Ctrl+Z αναιρεί (έξω από πεδίο κειμένου).';
  @override
  String editSourceShows(String title) => 'Η ΠΗΓΗ δείχνει «$title»: ο Επιθεωρητής ακολουθεί την επιλογή της λίστας.';
  @override
  String get editSourceFilm => 'Η ταινία της ΠΗΓΗΣ στον Επιθεωρητή';
  @override
  String editSaved(String field) => '$field: αποθηκεύτηκε';
  @override
  String editNotSaved(String field, String why) => '$field: δεν αποθηκεύτηκε. $why';
  @override
  String get setFromSource => 'Από την ΠΗΓΗ';
  @override
  String setFromSourceHint(bool isIn) => isIn
      ? 'Το σημείο αρχής στο καρέ που δείχνει η οθόνη πηγής'
      : 'Το σημείο τέλους μετά το καρέ που δείχνει η οθόνη πηγής';
  @override
  String get setFromSourceOff => 'Το T ανοίγει αυτή την ταινία στην ΠΗΓΗ: μετά το «Από την ΠΗΓΗ» βάζει τα σημεία με το μάτι.';
  @override
  String subOffsetLabel(SubRole r) => r == SubRole.bottom ? 'Μετατόπιση κάτω (s)' : 'Μετατόπιση πάνω (s)';
  @override
  String get subOffsetHint => 'δευτερόλεπτα: + αργότερα, - νωρίτερα';
  @override
  String get subOffsetProblem => 'Αριθμός δευτερολέπτων (για παράδειγμα -0,3).';
  @override
  String partsAll(int n) => 'Υπότιτλοι, ήχος και ρυθμός καρέ: για όλα τα $n μέρη';
  @override
  String get overlapLabel => 'Επικάλυψη (s)';
  @override
  String get overlapHint => 'πόσο από το προηγούμενο μέρος ξαναπαίζει αυτό το μέρος';
  @override
  String get undoEdit => 'Αναίρεση';
  @override
  String undoEditHint(bool can) => can ? 'Αναίρεση της τελευταίας αλλαγής (Ctrl+Z)' : 'Τίποτα για αναίρεση';
  @override
  String get noFilmTitle => 'καμία ταινία';
  @override
  String get startModeLabel => 'Στην ώρα έναρξης';
  @override
  String get startModeAutoShort => 'αυτόματα';

  @override
  String selectedCount(int n) => n == 1 ? 'Ένα στοιχείο επιλεγμένο' : '$n στοιχεία επιλεγμένα';
  @override
  String multiTitle(int n) => '$n στοιχεία επιλεγμένα';
  @override
  String get multiEndAction => 'Στο τέλος, για όλα';
  @override
  String get multiMixed => 'δεν είναι ίδιο: διαλέξτε ένα για όλα';
  @override
  String multiIntermissions(int n) => n == 1
      ? 'Το διάλειμμα ανάμεσά τους κρατά το δικό του τέλος (GO ή μόνο του).'
      : 'Τα $n διαλείμματα ανάμεσά τους κρατούν το δικό τους τέλος (GO ή μόνα τους).';
  @override
  String get multiHint => 'Shift+κλικ ή Shift+Πάνω/Κάτω: μια σειρά. Ctrl+κλικ: ένα ακόμη ή ένα λιγότερο. Ctrl+A: όλα. '
      'Esc ή ένα απλό κλικ: πάλι ένα στοιχείο. Κάθε άλλη ρύθμιση: ένα στοιχείο τη φορά.';
  @override
  String endActionsSet(int n, EndAction a) =>
      'Στο τέλος: ${endActionLong(a)}, για ${n == 1 ? 'μία ταινία' : '$n ταινίες'}. Το Ctrl+Z το αναιρεί.';
  @override
  String get endActionsSame => 'Το έχουν ήδη όλα: τίποτα δεν άλλαξε.';
  @override
  String get multiSelectMouseKeys => 'Shift/Ctrl + κλικ';
  @override
  String get multiSelectMouse => 'Στη λίστα: επιλογή μιας σειράς (Shift) ή ενός ακόμη ή ενός λιγότερου στοιχείου (Ctrl)';

  @override
  String get autoPlayButton => 'Αυτόματη αναπαραγωγή όλων';
  @override
  String get autoPlayHint => 'Κάθε ταινία και μετά η επόμενη (το επόμενο στοιχείο ξεκινά αμέσως), εκτός από το τελευταίο, '
      'που κρατά το δικό του';
  @override
  String autoPlayDone(EndActionPlan p) => [
        'Αυτόματη αναπαραγωγή όλων: ${p.changed.length == 1 ? 'μία ταινία συνεχίζει' : '${p.changed.length} ταινίες συνεχίζουν'} '
            'τώρα στο επόμενο στοιχείο.',
        'Το τελευταίο στοιχείο κρατά το δικό του τέλος.',
        if (p.keptTimed.isNotEmpty)
          p.keptTimed.length == 1
              ? 'Μία ταινία κρατά το δικό της τέλος: το στοιχείο μετά από αυτήν έχει ώρα έναρξης.'
              : '${p.keptTimed.length} ταινίες κρατούν το δικό τους τέλος: τα στοιχεία μετά από αυτές έχουν ώρα έναρξης.',
        if (p.intermissions.isNotEmpty) multiIntermissions(p.intermissions.length),
        'Το Ctrl+Z το αναιρεί.',
      ].join(' ');
  @override
  String get autoPlayNothing =>
      'Αυτόματη αναπαραγωγή όλων: κάθε ταινία ήδη συνεχίζει στην επόμενη (το τελευταίο στοιχείο κρατά το δικό του).';

  // ---- 0.17.0 (P11f): οι καρτέλες του πάνελ Επεξεργασία, τα πλήκτρα σε επεξηγήσεις, ΝΑΙ/ΟΧΙ οθόνης ελέγχου --

  @override
  String keyTooltip(String label, String key) => '$label ($key)';
  @override
  String editTabName(String tab) => switch (tab) {
        'playback' => 'Αναπαραγωγή',
        'subtitles' => 'Υπότιτλοι',
        'intermission' => 'Διάλειμμα',
        _ => 'Ταινία',
      };
  @override
  String editTabSemantics(String name, int i, int n) => 'Καρτέλα $name, $i από $n';
  @override
  String get editTabsHint => 'Ctrl+Tab, Ctrl+Shift+Tab ή τα βέλη στις καρτέλες αλλάζουν καρτέλα';
  @override
  String editTabShown(String name) => 'Καρτέλα $name';
  @override
  String get editTabsLabel => 'Καρτέλες του Επιθεωρητή';
  @override
  String get editTabsKeysAction => 'Ο Επιθεωρητής: η επόμενη / η προηγούμενη καρτέλα (και τα βέλη στις καρτέλες του)';
  @override
  String get blackoutLiftTip => 'Τέλος του BLACKOUT';
  @override
  String get setFromSourceShort => 'Από την ΠΗΓΗ';
  @override
  String partsAllShort(int n) => 'Όλα τα $n μέρη';
  @override
  String editSourceShowsShort(String title) => 'Η ΠΗΓΗ δείχνει «$title»';
  @override
  String monitorButtonTip(bool on, Msg? off) => on
      ? 'Η οθόνη ελέγχου είναι ανοιχτή: ένα κλικ (ή το M) την κλείνει'
      : off == null
          ? 'Η οθόνη ελέγχου είναι κλειστή: ένα κλικ (ή το M) την ανοίγει (μια μικρή εικόνα του προβολέα, περίπου 1 s πίσω)'
          : 'Η οθόνη ελέγχου έκλεισε: ${msg(off)}. Ένα κλικ (ή το M) την ανοίγει ξανά';
  @override
  String monitorButtonSemantics(bool on, Msg? off) => on
      ? 'Οθόνη ελέγχου ανοιχτή. Κουμπί: την κλείνει, πλήκτρο M'
      : 'Οθόνη ελέγχου κλειστή${off == null ? '' : ': ${msg(off)}'}. Κουμπί: την ανοίγει, πλήκτρο M';

  // ---- 0.39.0 (P12f): τα στοιχεία της ίδιας της ταινίας
  @override
  String get creditsNoFilm =>
      'Το Alt+C σημειώνει πού αρχίζουν οι τίτλοι τέλους: ανοίξτε μια ταινία στην οθόνη πηγής (T) ή φορτώστε μία στον προβολέα.';
  @override
  String creditsMarked(String title, String at) =>
      'Οι τίτλοι τέλους της ταινίας $title αρχίζουν στο $at: κρατήθηκε με την ταινία (ο Επιθεωρητής προτείνει μια ένδειξη φώτων και ένα νωρίτερο τέλος).';
  @override
  String get filmInfoButton => 'Στοιχεία ταινίας';
  @override
  String filmInfoTip(String title, String source) => 'Στοιχεία ταινίας. Ο τίτλος «$title» προέρχεται από ${metaSource(source)}';
  @override
  String filmInfoTitle(String title) => 'Στοιχεία ταινίας: $title';
  @override
  String metaSource(String source) => switch (source) {
        'operator' => 'ό,τι γράφτηκε εδώ',
        'programme' => 'το πρόγραμμα',
        'nfo' => 'το Kodi NFO δίπλα στην ταινία',
        'dcp' => 'τον τίτλο του DCP',
        'tags' => 'τις ετικέτες του αρχείου',
        'file name' => 'το όνομα του αρχείου',
        _ => source,
      };
  @override
  String get infoTitle => 'Τίτλος';
  @override
  String get infoOriginalTitle => 'Πρωτότυπος τίτλος';
  @override
  String get infoYear => 'Έτος';
  @override
  String get infoDirector => 'Σκηνοθεσία';
  @override
  String get infoCountry => 'Χώρα';
  @override
  String get infoGenre => 'Είδος';
  @override
  String get infoSynopsis => 'Σύνοψη';
  @override
  String get infoNotRead => 'Δεν διαβάστηκε ακόμη: η ταινία διαβάζεται μόνη της αφού προστεθεί (ή με τον Έλεγχο ταινίας από το μενού της), '
      'ποτέ όσο μια ταινία είναι στον προβολέα.';
  @override
  String get infoPicture => 'Εικόνα';
  @override
  String infoHdr(String kind, {required bool projectorHdr}) => kind == 'SDR'
      ? 'SDR'
      : (projectorHdr ? '$kind: στέλνεται ως HDR στον προβολέα' : '$kind: με χαρτογράφηση τόνων σε SDR για τον προβολέα');
  @override
  String get infoDv5 => 'Dolby Vision χωρίς βάση HDR10 ή SDR: μετατρέψτε την με το prepare_film (ο έλεγχος πριν την προβολή αποτυγχάνει)';
  @override
  String infoInterlaced(String? order) => 'πεπλεγμένη σάρωση${order == null ? '' : ' ($order)'}: το mpv την αποπλέκει';
  @override
  String get infoCover => 'Εξώφυλλο';
  @override
  String infoCoverFrom(String kind) => switch (kind) {
        'poster' => 'μια αφίσα δίπλα στην ταινία',
        'embedded' => 'το εξώφυλλο της ίδιας της ταινίας',
        _ => 'ένα καρέ της ταινίας',
      };
  @override
  String get infoSound => 'Ήχος';
  @override
  String audioNote(String kind, int track, String profile) => switch (kind) {
        'atmos' => 'κομμάτι $track: Dolby Atmos ($profile): παίζει η βάση 5.1 ή 7.1, οι ήχοι ύψους δεν στέλνονται',
        'dtsx' => 'κομμάτι $track: DTS:X ($profile): παίζει η βάση 5.1 ή 7.1, οι ήχοι ύψους δεν στέλνονται',
        _ => 'κομμάτι $track: Dolby TrueHD (χωρίς απώλειες): αποκωδικοποιείται σε PCM',
      };
  @override
  String dialnormHint(int track, int db) =>
      'κομμάτι $track: Dolby dialnorm $db dB: οι διάλογοι είναι κοντά στα $db LUFS όπως μιξαρίστηκαν (μια ένδειξη για τη μέτρηση έντασης)';
  @override
  String get infoChapters => 'Κεφάλαια';
  @override
  String get infoNone => 'κανένα';
  @override
  String infoChapter(String at, String title) => '$at  $title';
  @override
  String get creditsHeading => 'Τίτλοι τέλους';
  @override
  String creditsAt(String at, String source, String? chapter) =>
      source == 'operator' ? 'αρχίζουν στο $at (σημειώθηκε με το Alt+C)' : 'αρχίζουν στο $at (το κεφάλαιο «${chapter ?? ''}»)';
  @override
  String get creditsNone =>
      'άγνωστο: το Alt+C στο πρώτο καρέ των τίτλων τέλους τους σημειώνει (στην οθόνη πηγής ή στον προβολέα)';
  @override
  String get creditsCue => 'Ένδειξη φώτων (τίτλοι τέλους)';
  @override
  String get creditsCueTip => 'Μια ένδειξη στους τίτλους τέλους που βάζει τη σκηνή φώτων «τίτλοι τέλους» της αίθουσας· τίποτα δεν προστίθεται μόνο του';
  @override
  String get creditsEnd => 'Τέλος της ταινίας εκεί';
  @override
  String get creditsEndTip => 'Το σημείο τέλους στους τίτλους τέλους: εκεί έρχεται η ενέργεια τέλους της ταινίας (οι τίτλοι δεν προβάλλονται)';
  @override
  String creditsCueAdded(String at) => 'Προστέθηκε ένδειξη φώτων (τίτλοι τέλους) στο $at.';
  @override
  String creditsEndSet(String at) => 'Το σημείο τέλους είναι στους τίτλους τέλους ($at).';
  @override
  String get creditsCueThere => 'υπάρχει ήδη ένδειξη φώτων στους τίτλους τέλους';
  @override
  String get placesHeading => 'Σημεία για διάλειμμα';
  @override
  String placesNote(int n) => n == 0
      ? 'κανένα από την ταινία (κανένα κεφάλαιο ή μπομπίνα DCP ανάμεσα στο 40 και το 60 % της)'
      : 'από τα κεφάλαια και τις μπομπίνες DCP: στην οθόνη πηγής (T) πηγαίνετε εκεί και μετά ΚΟΨΙΜΟ ΕΔΩ (Ctrl+B)';
  @override
  String place(String kind, String label, String at) => kind == 'reel' ? '$at  μπομπίνα $label' : '$at  «$label»';
  @override
  String get placesStrip => 'Από την ταινία:';
  @override
  String placeTip(String kind, String label) => kind == 'reel' ? 'Το κόψιμο στην αρχή της μπομπίνας $label' : 'Το κόψιμο στο κεφάλαιο «$label»';
}

/// The strings for [language] (`el` or `en`).
AppStrings stringsFor(String language) => language == 'el' ? const AppStringsEl() : const AppStrings();
