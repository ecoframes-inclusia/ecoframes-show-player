// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The show report's words in Greek (P6, the design notes of the player "Languages"): player_core's
/// [ReportText] with every member overridden; the log's messages by their codes.
library;

import 'package:player_core/player_core.dart';

import 'el_checks.dart' show elPlanName;
import 'el_messages.dart';

class ReportTextEl extends ReportText {
  const ReportTextEl();

  @override
  String get lang => 'el';
  @override
  String msg(Object? json, String en) {
    final m = Msg.fromJson(json);
    return m == null ? en : (elMessage(m) ?? m.en);
  }

  @override
  String action(String name) => switch (name) {
        'playPause' => 'Αναπαραγωγή / Παύση',
        'stopToBlack' => 'Διακοπή σε μαύρο',
        'blackout' || 'blackoutSilent' => 'BLACKOUT',
        'holding' => 'Εικόνα αναμονής',
        'next' => 'Επόμενη',
        'cueSelected' => 'Φόρτωση',
        'toggleArm' => 'Ετοιμότητα',
        'resume' => 'Συνέχεια',
        'openShow' => 'Άνοιγμα αρχείου προβολής',
        'report' => 'Αναφορά',
        _ => name,
      };
  @override
  String get theFilm => 'η ταινία';

  // P11c: τα διαλείμματα.
  @override
  String get intermissionTitle => 'Διάλειμμα';
  @override
  String intermissionNow(String title, String at, String planned) => 'ΔΙΑΛΕΙΜΜΑ ΤΩΡΑ στην «$title» στο $at ($planned προγραμματισμένο)';
  @override
  String playNow(String title, String at, String to) => 'ΠΑΙΞΕ ΤΩΡΑ στην «$title» στο $at: ξεκίνησε η «$to»';
  @override
  String intermissionResult(String planned, {required bool unplanned}) =>
      'διάλειμμα, $planned προγραμματισμένο${unplanned ? ' (απρογραμμάτιστο)' : ''}';
  @override
  String intermissionMoved(int deltaS, String ends) =>
      '${deltaS >= 0 ? '+' : '-'}${_mins(deltaS.abs())} (επιστροφή στις ${ends.length >= 5 ? ends.substring(0, 5) : ends})';
  @override
  String intermissionEndNote(String how) => switch (how) {
        'go' => 'τέλος με το GO',
        'auto' => 'η ταινία ξεκίνησε μόνη της',
        'play' => 'τέλος με το χέρι (Συνέχεια τώρα)',
        'stopped' => 'διακοπή σε μαύρο',
        'holding' => 'τέλος με την εικόνα αναμονής',
        _ => 'τέλος: φορτώθηκε άλλο στοιχείο',
      };
  static String _mins(int s) => s % 60 == 0 ? '${s ~/ 60} λεπτά' : '${s ~/ 60} λεπτά ${s % 60} s';
  @override
  String get reportTitle => 'Αναφορά προβολής';
  @override
  String get venueHeading => 'Χώρος';
  @override
  String get venueNone => 'κανένας: οι ρυθμίσεις των ίδιων των αρχείων προβολής';
  @override
  String venue(String name, String id, {required bool found}) => found ? '$name ($id)' : '$id (όχι στη βιβλιοθήκη χώρων)';
  @override
  String titleSuffix(String title) => '$title: αναφορά';
  @override
  String appRestarted(String title) => 'το Show Player ξεκίνησε ξανά ενώ έπαιζε η «$title»';
  @override
  String engineLost(String what, String at) => 'το mpv σταμάτησε ενώ η «$what» ήταν στο $at';
  @override
  String blackoutOn({required bool silent, String? during}) =>
      'BLACKOUT (${silent ? 'ο ήχος σταμάτησε' : 'ο ήχος συνέχισε'})${during != null ? ' κατά την «$during»' : ''}';
  @override
  String get blackoutLifted => 'τέλος του BLACKOUT';
  @override
  String alarm(String text) => 'ΣΥΝΑΓΕΡΜΟΣ: $text';
  @override
  String audioCheck(String what, List<String> problems) => 'έλεγχος ήχου («$what»): ${problems.join('· ')}';
  @override
  String missedStart(String title, String planned, String reason) => 'ΧΑΜΕΝΗ ΕΝΑΡΞΗ: $title ($planned): $reason';
  @override
  String disarmed(String what, String reason) => 'ακύρωση ετοιμότητας: $what: $reason';
  @override
  String get clockJumped => 'το ρολόι έκανε άλμα';
  @override
  String armFailed(String what, String reason) => 'η ετοιμότητα απέτυχε: $what: $reason';
  @override
  String kitOffline(String error) => 'ΤΟ INCLUSIA ΔΕΝ ΑΠΑΝΤΑ: ${elKitReason(error)}';  // 0.40.0: the reason says "busy" for a timeout
  @override
  String refused(String action, String reason) => 'δεν έγινε: $action: $reason';
  @override
  String checks(Object? fails, Object? warns) => 'έλεγχοι πριν την προβολή: $fails για διόρθωση, $warns για προσοχή';
  @override
  String resumed(String what, String at) => 'συνέχεια της «$what» στο $at (σε παύση, με BLACKOUT)';
  @override
  String resumedNote(String at) => 'συνέχεια στο $at';
  @override
  String get monitorOff => 'η οθόνη ελέγχου έκλεισε μόνη της';
  @override
  String kitResult(String command, int? t, String result, String message) {
    final what = switch (command) {
      'start' => 'έναρξη μεταδόσεων',
      'stop' => 'διακοπή μεταδόσεων',
      'showModeOn' => 'λειτουργία προβολής',
      'showModeOff' => 'έξοδος από τη λειτουργία προβολής',
      'presentation' => 'χρόνος παρουσίασης',
      _ => command,
    };
    final how = switch (result) {
      'done' => 'έγινε',
      'pending' => 'αναμονή στο Inclusia',
      'refused' => 'απορρίφθηκε',
      'failed' => 'απέτυχε',
      _ => result,
    };
    return 'Inclusia: $what${t == null ? '' : ' (T $t ms)'}: ${result == 'done' ? how : '$how: $message'}';
  }

  @override
  String kitPending(String what, String result) => 'Inclusia: "$what" ${switch (result) {
        'confirmed' || 'done' || 'ok' => 'επιβεβαιώθηκε',
        'declined' || 'refused' || 'cancelled' || 'canceled' => 'απορρίφθηκε',
        'expired' || 'timeout' => 'έληξε',
        _ => result,
      }} στο Inclusia';
  @override
  String cueFailed(String name, String title, String error) => 'το cue "$name" της «$title» απέτυχε: $error';
  @override
  String cueSkipped(String name, String title, String reason) => 'το cue "$name" της «$title» δεν στάλθηκε: $reason';
  @override
  String? projector(Map<String, Object?> l) {
    if (l['command'] != null) {
      final answer = l['sent'] == false ? 'δεν στάλθηκε' : '${l['answer'] ?? l['code'] ?? '?'}';
      return 'προβολέας: ${l['command']} -> $answer';
    }
    if (l['online'] == false) return 'Ο ΠΡΟΒΟΛΕΑΣ ΔΕΝ ΑΠΑΝΤΑ: ${msg(l['msg'], '${l['code'] ?? ''}')}';
    if (l['online'] == true) return 'ο προβολέας απαντά ξανά';
    if (l['power'] != null) {
      return 'προβολέας: ${switch ('${l['power']}') {
        'on' => 'αναμμένος',
        'off' => 'σβηστός',
        'warming' => 'προθέρμανση',
        'cooling' => 'ψύξη',
        final p => p,
      }}';
    }
    return null;
  }

  @override
  String get clockNotChecked => 'δεν ελέγχθηκε';
  @override
  String clockNotCheckedBecause(String problem) => 'δεν ελέγχθηκε: $problem';
  @override
  String clockSummary(int count, double worst, int problems) =>
      '${count == 1 ? '1 έλεγχος' : '$count έλεγχοι'}· η μεγαλύτερη απόκλιση '
      '${worst >= 0 ? '+' : ''}${worst.toStringAsFixed(2).replaceAll('.', ',')} s'
      '${worst.abs() > 1 ? ' (πάνω από 1 s)' : ' (μέσα σε 1 s)'}'
      '${problems == 0 ? '' : '· $problems χωρίς απάντηση'}';
  @override
  List<String> get columns => const [
        'Ταινία', 'Προγραμματισμένη', 'Ξεκίνησε', 'Καθυστέρηση', 'Έναρξη', 'Τέλος', 'Διάρκεια', 'Πώς τελείωσε', //
        'Κινητά στην έναρξη', 'Κινητά στο μέγιστο', 'Ανά γλώσσα στο μέγιστο', 'Σημειώσεις',
      ];
  @override
  String how(String? mode) => switch (mode) { 'auto' => 'μόνη της', 'go' => 'GO', 'play' => 'με το χέρι', 'play_now' => 'ΠΑΙΞΕ ΤΩΡΑ', _ => '' };
  @override
  String result(String result, String? endAction) => switch (result) {
        'ended' => 'το τέλος της${endAction == null ? '' : ' (μετά ${switch (endAction) {
            'next' => 'η επόμενη',
            'cue_next' => 'έτοιμη η επόμενη',
            'hold' => 'το τελευταίο καρέ',
            'black' => 'μαύρο',
            'holding' => 'εικόνα αναμονής',
            final a => a.replaceAll('_', ' '),
          }})'}',
        'stopped' => 'διακοπή σε μαύρο',
        'holding' => 'διακοπή, εικόνα αναμονής',
        'replaced' => 'φορτώθηκε άλλη ταινία',
        'intermission' => 'διακοπή για διάλειμμα (ΔΙΑΛΕΙΜΜΑ ΤΩΡΑ)',
        'play_now' => 'διακοπή από το ΠΑΙΞΕ ΤΩΡΑ',
        'lost' => 'το mpv σταμάτησε',
        'missed' => 'ΧΑΘΗΚΕ',
        _ => 'έπαιζε όταν τελειώνει το ημερολόγιο',
      };
  @override
  String late(double s) {
    if (s.abs() < 1) return 'στην ώρα της';
    final a = s.abs().round();
    final t = a < 60 ? '$a s' : '${a ~/ 60} min ${(a % 60).toString().padLeft(2, '0')} s';
    return s < 0 ? '$t νωρίτερα' : t;
  }

  @override
  String heldStart(double lateS, String? code) =>
      '${switch (code) {'engine.audio_failed' => 'κρατήθηκε από τον έλεγχο ήχου', 'engine.blackout_silent' => 'κρατήθηκε από το BLACKOUT χωρίς ήχο', _ => 'δεν ξεκίνησε μόνη της'}}, '
      'ξεκίνησε με το χέρι ${lateS.abs() < 1 ? 'στην ώρα της' : '${late(lateS)} αργότερα'}';
  @override
  String blackouts(int n) => n == 1 ? '1 BLACKOUT' : '$n BLACKOUT';
  @override
  String pauses(int n) => n == 1 ? '1 παύση' : '$n παύσεις';
  @override
  String meta(
          {required String day,
          required String from,
          required String to,
          required int played,
          required int missed,
          int? peak,
          String? computer,
          String? place,
          required String logName}) =>
      'Ημέρα προβολής ${elIsoDate(day)} · ημερολόγιο $from έως $to (ώρα Ελλάδας) · '
      '${played == 1 ? '1 έναρξη ταινίας' : '$played ενάρξεις ταινιών'}, ${missed == 1 ? '1 χαμένη' : '$missed χαμένες'}'
      '${peak == null ? '' : ' · τα περισσότερα κινητά μαζί: $peak'}${computer == null ? '' : ' · φορητός $computer'}'
      '${place == null ? '' : ' · $place'} · $logName';
  @override
  String get noFilm => 'Δεν ξεκίνησε καμία ταινία.';
  @override
  String remote(String command, String from, String result, String reason) => switch (result) {
        'done' => 'Τηλεχειρισμός: $command ($from)',
        'nothing' => 'Τηλεχειρισμός: $command ($from): $reason',
        'unreadable' => 'Τηλεχειρισμός: μήνυμα που δεν διαβάζεται από $from',
        _ => 'Τηλεχειρισμός, απορρίφθηκε: $command ($from): $reason',
      };
  @override
  String remoteCommand(String word, Object? on) =>
      '${switch (word) {
        'blackout' => 'BLACKOUT',
        'go' => 'GO',
        'play' => 'αναπαραγωγή',
        'pause' => 'παύση',
        'next' => 'επόμενο στοιχείο',
        'previous' => 'προηγούμενο στοιχείο',
        'holding' => 'εικόνα αναμονής',
        _ => word,
      }}${on == null ? '' : on == true ? ' ενεργό' : ' ανενεργό'}';
  @override
  String remoteSender(String from) => 'OSC από $from: αγνοήθηκε, η διεύθυνση δεν επιτρέπεται';
  @override
  String get incidents => 'Συμβάντα';
  @override
  String get none => 'Κανένα.';
  @override
  String get laptopClock => 'Το ρολόι του φορητού';
  @override
  String get powerPlanHeading => 'Το σχέδιο παροχής ενέργειας του φορητού';
  @override
  String planName(String? guid, String plan) => elPlanName(guid, plan);
  @override
  String powerPlan(String plan, bool ok, String at) => ok
      ? '$plan (έλεγχος πριν την προβολή στις $at)'
      : '$plan, όχι Υψηλές επιδόσεις (έλεγχος πριν την προβολή στις $at): τα Windows μπορεί να αφήνουν κενές '
          'θέσεις ήχου USB προς το Inclusia όσο ο φορητός είναι απασχολημένος';
  @override
  String get powerPlanNotChecked => 'δεν ελέγχθηκε (κανένας έλεγχος φορητού με Windows σε αυτό το ημερολόγιο)';
  @override
  String soundStall(int ms, String film) =>
      'ο ήχος σταμάτησε για περίπου $ms ms στο $film (από τον φορητό): η ταινία παίζει από τότε $ms ms αργότερα';
  @override
  String powerPlanSet(String plan, String? error) => error == null
      ? 'ο χειριστής άλλαξε το σχέδιο παροχής ενέργειας σε $plan'
      : 'η αλλαγή του σχεδίου παροχής ενέργειας σε $plan απέτυχε: $error';

  @override
  String madeBy(String logName) =>
      'Φτιάχτηκε από το EcoFrames Show Player από το $logName. Κινητά: οι ακροατές με απευθείας αντίγραφο (ADR-0014)· '
      'οι ακροατές Auracast δεν μετριούνται.';
}
