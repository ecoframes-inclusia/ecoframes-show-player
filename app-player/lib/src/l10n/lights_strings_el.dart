// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The lights' words in Greek (0.34.0, P12a): every member of [LightsText] overridden. LIGHTS UP stays as
/// the button says it (as BLACKOUT).
library;

import 'package:player_core/player_core.dart';

import 'lights_strings.dart';

class LightsTextEl extends LightsText {
  const LightsTextEl();

  @override
  String get lightsUp => 'LIGHTS UP';
  @override
  String get lightsUpHeld => 'LIGHTS UP κρατημένο';
  @override
  String get lightsUpTip => 'Τα φώτα της αίθουσας στο πλήρες· τα cues περιμένουν ώσπου να αφεθεί';
  @override
  String get releaseTip => 'Αφήστε το LIGHTS UP (οι σκηνές ξαναδουλεύουν)';
  @override
  String get release => 'Αφήστε το';
  @override
  String sceneName(LightsScene s) => switch (s) {
        LightsScene.walkIn => 'υποδοχή',
        LightsScene.preShow => 'πριν την ταινία',
        LightsScene.film => 'ταινία',
        LightsScene.credits => 'τίτλοι τέλους',
        LightsScene.intermission => 'διάλειμμα',
        LightsScene.end => 'τέλος',
      };
  @override
  String byHand(String scene, int level) => 'Φώτα αίθουσας: $scene, $level % (με το χέρι)';
  @override
  String get byHandUp => 'Φώτα αίθουσας: στο πλήρες (LIGHTS UP, με το χέρι)';
  @override
  String failed(String scene, int level, String why) => 'Φώτα αίθουσας: $scene, $level %: κάντε το με το χέρι ($why)';
  @override
  String sent(String scene, int level, double fade) =>
      'Φώτα: $scene, $level % σε ${fade.toStringAsFixed(fade == fade.roundToDouble() ? 0 : 1)} δ';
  @override
  String get upSent => 'LIGHTS UP: η αίθουσα στο πλήρες';
  @override
  String get released => 'Το LIGHTS UP αφέθηκε: οι σκηνές ξαναδουλεύουν';
  @override
  String get heldRefused => 'Το LIGHTS UP είναι κρατημένο: αφήστε το πρώτα (Shift+U)';

  @override
  String title(String venue) => 'Φώτα: $venue';
  @override
  String get open => 'Φώτα…';
  @override
  String get routeHeading => 'Η διαδρομή';
  @override
  String routeHint(String via) => 'Ο χώρος στέλνει μέσω: $via (επιλέγεται στην Επεξεργασία χώρου). Οι ρυθμίσεις της εδώ.';
  @override
  String get noRoute => 'Αυτός ο χώρος δεν έχει διαδρομή για τα φώτα: διαλέξτε μία στην Επεξεργασία χώρου (Φώτα), μετά ρυθμίστε τη εδώ.';
  @override
  String get kitNotYet => 'Η διαδρομή του κιτ (ADR-0018) δεν είναι ακόμη διαθέσιμη.';
  @override
  String get promptRoute => 'Με το χέρι: σε κάθε σκηνή ένα μήνυμα λέει στον χειριστή τι να κάνει. Τίποτα για ρύθμιση.';
  @override
  String get channels => 'Κανάλια αίθουσας';
  @override
  String get channelsHint => 'Ένα ανά γραμμή: διεύθυνση, 8 ή 16 bit, linear ή square («1», «5 16», «10 8 square»). Μόνο φωτισμός αίθουσας.';
  @override
  String get universe => 'Universe';
  @override
  String get priority => 'Προτεραιότητα sACN';
  @override
  String get priorityHint => 'Πάνω από της κονσόλας (100): η κονσόλα αναλαμβάνει 2,5 δ αφού σταματήσει ο φορητός';
  @override
  String get host => 'Διεύθυνση κόμβου (κενό = multicast / broadcast)';
  @override
  String get serial => 'Σειριακή θύρα (COM3)';
  @override
  String get rehearsalHost => 'Στόχος πρόβας';
  @override
  String get rehearsalHint => 'Μια πρόβα στέλνει εδώ, ποτέ στην αίθουσα';
  @override
  String get oscAddress => 'Διεύθυνση κονσόλας';
  @override
  String get oscPort => 'Θύρα κονσόλας';
  @override
  String get desk => 'Κονσόλα';
  @override
  String deskName(OscDesk d) => switch (d) {
        OscDesk.eos => 'ETC Eos (cue n της λίστας 1)',
        OscDesk.chamsys => 'ChamSys (playback n go)',
        OscDesk.ma3 => 'grandMA3 (Go+ Sequence 1 Cue n)',
        OscDesk.custom => 'Δική σας (/lights/n)',
      };
  @override
  String get deskCue => 'Cue κονσόλας';
  @override
  String get shellyDevices => 'Dimmer Shelly';
  @override
  String get shellyHint => 'Ένα ανά γραμμή: διεύθυνση, κανάλι («192.168.1.90 0»)· για συσκευές Gen 1 σημειώστε παρακάτω';
  @override
  String get shellyGen1 => 'Συσκευές Gen 1';
  @override
  String get haUrl => 'Διεύθυνση Home Assistant';
  @override
  String get haEntities => 'Οντότητες φωτός';
  @override
  String get haEntitiesHint => 'Μία ανά γραμμή: light.house, ...';
  @override
  String get haToken => 'Διακριτικό πρόσβασης (long-lived token)';
  @override
  String get tokenHint => 'Φυλάσσεται στις προστατευμένες ρυθμίσεις αυτού του φορητού, ποτέ στο αρχείο του χώρου';
  @override
  String get hueBridge => 'Διεύθυνση γέφυρας Hue';
  @override
  String get hueLights => 'Φώτα Hue (ids)';
  @override
  String get hueLightsHint => 'Ένα ανά γραμμή: τα ids των φώτων του CLIP v2';
  @override
  String get huePair => 'Σύζευξη (πατήστε πρώτα το κουμπί της γέφυρας)';
  @override
  String get huePaired => 'Έγινε η σύζευξη: το κλειδί φυλάσσεται σε αυτόν τον φορητό.';
  @override
  String hueNotPaired(String why) => 'Δεν έγινε η σύζευξη: $why';
  @override
  String get hueKeyKept => 'Ένα κλειδί φυλάσσεται σε αυτόν τον φορητό.';
  @override
  String get scenesHeading => 'Σκηνές';
  @override
  String scenesHint(double min) => 'Η στάθμη και το σβήσιμο κάθε σκηνής· ποτέ κάτω από ${min.toStringAsFixed(0)} δ (ποτέ απότομα).';
  @override
  String get level => 'Στάθμη %';
  @override
  String get fade => 'Σβήσιμο δ';
  @override
  String get fadeMin => 'Συντομότερο σβήσιμο (δ)';
  @override
  String get autoScenes => 'Η προβολή αλλάζει τις σκηνές μόνη της (αρχίζει ταινία: ταινία· διάλειμμα· τέλος)';
  @override
  String get safetyHeading => 'Ασφάλεια: επιβεβαιώνει ο τεχνικός του χώρου';
  @override
  String get houseConfirm => 'Εδώ συνδέονται μόνο τα φώτα της αίθουσας: ποτέ φωτισμός εξόδων, ασφαλείας, σκαλοπατιών ή διαδρόμων.';
  @override
  String get cableConfirm => 'Βγάλαμε το καλώδιο (ή σταματήσαμε τον φορητό): ο κόμβος κρατά τη στάθμη ή αναλαμβάνει η κονσόλα.';
  @override
  String get cableBehaviour => 'Τι έκανε ο κόμβος';
  @override
  String confirmedOn(String date) => 'επιβεβαιώθηκε στις $date';
  @override
  String get testHeading => 'Δοκιμή';
  @override
  String get testHint => 'Κάθε σκηνή όπως τη στέλνει η προβολή, με το σβήσιμό της. Κοιτάξτε την αίθουσα.';
  @override
  String get testFade => 'Δοκιμή σβησίματος (πλήρες, κάτω, πλήρες)';
  @override
  String get markTested => 'Δουλεύει: δοκιμάστηκε σήμερα';
  @override
  String testedOn(String date) => 'Δοκιμάστηκε σε αυτή την αίθουσα στις $date.';
  @override
  String get notTested => 'Δεν έχει δοκιμαστεί ακόμη σε αυτή την αίθουσα.';
  @override
  String levelNow(int? level, String? scene) => level == null ? 'Δεν στάλθηκε τίποτα ακόμη' : 'Τώρα: ${scene ?? 'LIGHTS UP'}, $level %';
  @override
  String get save => 'Αποθήκευση';
  @override
  String get saved => 'Τα φώτα αποθηκεύτηκαν για αυτόν τον χώρο.';
}
