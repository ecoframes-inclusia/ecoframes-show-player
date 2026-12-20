// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.47.0 (P13, our usability round of 2026-10-26): the words of the user levels, the verdict line, the
/// Inclusia panel's status lines, rows and route chips, the problems with what to do, the calm alarms and the
/// compact Auracast panel. English here, Greek in [UsTextEl] (usability_strings_el.dart: every member overridden;
/// test/usability_strings_test.dart checks it). These words and the icons of the design notes of the player "Shared words and
/// icons" are the list the operator web page and the admin app follow in their next rounds.
library;

import 'package:player_core/player_core.dart';

import '../workspace/layout.dart' show PanelId, PanelTabs;
import '../workspace/workspace.dart' show UserLevel;
import 'language_names.dart';

// 0.52.0 (P18): the same in every language (the codes of a row, no words).

/// A row's USB channels: "USB 3", the pair "USB 3+4".
String rowUsb(VersionRow r) => r.pair ? 'USB ${r.ch + 1}+${r.chR + 1}' : 'USB ${r.ch + 1}';

/// USB channels (0-based, in order) with runs joined: "USB 5-8, USB 11".
String usbRanges(List<int> channels) {
  final out = <String>[];
  for (var i = 0; i < channels.length;) {
    var j = i;
    while (j + 1 < channels.length && channels[j + 1] == channels[j] + 1) {
      j++;
    }
    out.add(j == i ? 'USB ${channels[i] + 1}' : 'USB ${channels[i] + 1}-${channels[j] + 1}');
    i = j + 1;
  }
  return out.join(', ');
}

/// ", -18 dBFS", or a stereo version's ", L -18, R -21 dBFS".
String usbLevels(VersionRow r) {
  if (r.stereo && r.meter?.rmsDbfs != null && r.meterR?.rmsDbfs != null) {
    return ', L ${r.meter!.rmsDbfs!.round()}, R ${r.meterR!.rmsDbfs!.round()} dBFS';
  }
  final db = louderMeter(r.meter, r.meterR)?.rmsDbfs;
  return db == null ? '' : ', ${db.round()} dBFS';
}

class UsText {
  const UsText();

  /// "English, Deutsch and Français".
  String names(List<String> n) => n.isEmpty ? '' : (n.length == 1 ? n.first : '${n.sublist(0, n.length - 1).join(', ')} and ${n.last}');

  String hhmm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  // ---- the languages (our item 16): in the operator's language -----------------------------------

  /// Language [code]'s name (language_names.dart), null when the table has none.
  String? language(String code) => languageName(profileLang(code), el: false);

  /// A version's kind as a word after the language ("Greek audio description"); '' for none.
  String kind(VersionKind k) => switch (k) {
        VersionKind.audioDescription => 'audio description',
        VersionKind.clearDialogue => 'clear dialogue',
        VersionKind.kids => 'for children',
        VersionKind.original => 'original',
        VersionKind.dubbed || VersionKind.unknown => '',
      };

  /// How the operator's screen names a version (inclusia_view.dart [VersionLabel]): its language and kind in the
  /// operator's language; a language the table lacks: the audience-facing name.
  String versionLabel(String lang, VersionKind k, String heard) {
    final l = language(lang);
    if (l == null) return heard;
    final w = kind(k);
    return w.isEmpty ? l : '$l $w';
  }

  /// The kind in a row (a narrow column): short, as cinemas write it.
  String kindShort(VersionKind k) => switch (k) {
        VersionKind.audioDescription => 'AD',
        VersionKind.clearDialogue => 'clear',
        VersionKind.kids => 'kids',
        VersionKind.original => 'orig.',
        VersionKind.dubbed || VersionKind.unknown => '',
      };

  /// [versionLabel] for a row: the short kind ("Greek AD").
  String versionShort(String lang, VersionKind k, String heard) {
    final l = language(lang);
    if (l == null) return heard;
    final w = kindShort(k);
    return w.isEmpty ? l : '$l $w';
  }

  /// The secondary detail: what phones and headphones show.
  String heardAs(String name, String info) => 'Phones and headphones show: $name${info.isEmpty || info == name ? '' : ' ($info)'}';

  // ---- the workspaces and the Panels list (our item 20) --------------------------------------------

  String get workspacesLabel => 'Workspaces';
  String workspaceTip(String name, String key) => 'The $name workspace ($key)';
  String get workspaceChangedTip => 'Changed from its default (Panels: Reset this workspace).';
  String workspaceTabSemantics(String name, int i, int n, {required bool changed}) =>
      '$name workspace, tab $i of $n${changed ? ', changed from its default' : ''}';
  String get panelsButton => 'Panels';
  String get panelsTip => 'Every panel by its job: open or close one, find one, reset this workspace.';
  String get panelsSearch => 'Find a panel';
  String get panelsNone => 'No panel matches.';
  String get groupShow => 'The show';
  String get groupGuests => 'Sound to guests';
  String get groupPreparing => 'Preparing';
  String get groupTechnician => 'Technician';
  String panelPurpose(PanelId p, String? tab) => switch ((p, tab)) {
        (PanelId.playlist, _) => 'The films and items of the show, in order',
        (PanelId.nowPlaying, _) => 'What plays now, where it is, what comes next',
        (PanelId.timecode, _) => 'The big timecode and the time left',
        (PanelId.kit, _) => 'Inclusia: is everything on air, who listens, what to do',
        (PanelId.subtitles, _) => "The film's subtitles: on or off, earlier or later",
        (PanelId.cues, _) => 'Prompts and cues during the film',
        (PanelId.logs, PanelTabs.kitLog) => "Inclusia's own log",
        (PanelId.logs, _) => 'What happened today (the show log)',
        (PanelId.checks, _) => 'The pre-show checks: what is left before the doors',
        (PanelId.preview, _) => "The program monitor and a film's preview",
        (PanelId.edit, _) => "The selected item's settings",
        (PanelId.projector, _) => 'The projector: power, picture mute, input',
        (PanelId.patterns, _) => 'Test pictures on the projector and the sound check',
        (PanelId.music, _) => 'Radio and music before the show and in the intermission',
        (PanelId.announcements, _) => "The festival's recorded announcements",
        (PanelId.broadcasts, _) => 'Auracast: the boards and the languages on the headphones',
        (PanelId.routing, _) => 'Which USB channel each broadcast plays',
        (PanelId.transmitters, _) => "The Auracast boards' details",
        (PanelId.kitSetup, PanelTabs.profiles) => "Inclusia's profiles",
        (PanelId.kitSetup, _) => "Inclusia's tools",
      };
  String panelRowSemantics(String name, String what, {required bool on, String? key}) =>
      '$name: $what. ${on ? 'Open' : 'Closed'}${key == null ? '' : ', key $key'}';
  String workspaceAsBuilt(String name) => '$name is as built.';
  String workspaceChanges(List<String> c) => 'Changed: ${c.length > 5 ? '${c.take(5).join(', ')} and ${c.length - 5} more' : c.join(', ')}';
  String resetWorkspace(String name) => 'Reset $name to its default';
  String panelMoved(String p) => '$p moved';
  String panelShown(String p) => '$p shown';
  String panelHidden(String p) => '$p hidden';
  String panelCollapsed(String p) => '$p collapsed';
  String panelOpened(String p) => '$p opened';
  String get panelSizes => 'the sizes';

  // ---- the user level (Settings > You and this laptop, the title bar) ---------------------------------------------

  String level(UserLevel l) => switch (l) { UserLevel.operator => 'Operator', UserLevel.technician => 'Technician' };
  String get levelHeading => 'User level';
  String get levelHint => 'One level for every panel of this laptop. Anyone may change it (no PIN). Show mode still '
      'locks everything during a film.';
  String levelDescription(UserLevel l) => switch (l) {
        UserLevel.operator => 'Operator: plain words and icons; runs and edits the show (order, subtitles, timing). '
            "No Inclusia setup, routing, sync time or firmware.",
        UserLevel.technician => 'Technician: the codes and numbers (USB channels, slots, presets, CPU, airtime), and '
            "everything: Inclusia's setup, profiles, routing, sync time, Stop broadcasts, logs and tools.",
      };
  String levelTip(UserLevel l) => 'User level: ${level(l)}. Click to change it in Settings > You and this laptop.';
  String get techOnly => 'For the Technician level';
  String get techOnlyHint => 'Change the user level in Settings > You and this laptop (no PIN).';
  String get openSettings => 'Open Settings';
  String levelLogged(UserLevel l) => 'User level: ${level(l)}';
  String get refusedOperator => 'For the Technician level: change the user level in Settings > You and this laptop.';

  // ---- the verdict line ---------------------------------------------------------------------------------

  String allGood(int langs, int? phones) => 'All good: $langs ${langs == 1 ? 'language' : 'languages'} playing'
      '${phones == null ? '' : ', $phones ${phones == 1 ? 'phone' : 'phones'} listening'}';
  String problems(int n) => n == 1 ? '1 problem' : '$n problems';
  String get whatToDo => 'What to do';
  String get readyForDoors => 'Ready for the doors';
  String leftBeforeDoors(int n) => '$n left before the doors';
  String get notReady => 'Not ready yet';
  String get checksNotRun => 'Checks not run yet';
  String get offlineVerdict => 'No answer from Inclusia';
  String recovered(String what, DateTime at) => 'recovered at ${hhmm(at)}: $what';
  String get historyHeading => 'Recovered today';
  String get historyNone => 'Nothing recovered yet.';
  String since(DateTime t) => 'since ${hhmm(t)}';

  /// A check's chip (the Checks sheet and panel).
  String checkStatusTip(CheckStatus st) => switch (st) {
        CheckStatus.pass => 'Passed: nothing to do.',
        CheckStatus.warn => 'Worth a look before the doors; the show can go on.',
        CheckStatus.fail => 'Fix it before the doors.',
        CheckStatus.info => 'Not checked here: check it by hand.',
      };
  String get checksChipTip => 'One answer for the doors: the pre-show checks and Inclusia now (the same as the Inclusia '
      'panel says). Click for the list (C).';
  String get inclusiaNow => 'Inclusia now';

  // ---- the alarms line ----------------------------------------------------------------------------------

  String alarms(int n) => n == 0 ? 'No alarms' : (n == 1 ? '1 alarm' : '$n alarms');
  String get alarmsTip => 'Problems that lasted 3 s or more. Click for each one with what to do, and what recovered.';
  String get alarmsHeading => 'Alarms';
  String get close => 'Close';

  // ---- the status lines ---------------------------------------------------------------------------------

  String get auracastLabel => 'Headphones';
  String get wifiLabel => 'Phones';
  String get speakerLabel => 'Speaker';
  String get usbLabel => 'Film sound';
  String get auracastLabelTech => 'Auracast';
  String get wifiLabelTech => 'Wi-Fi';
  String get speakerLabelTech => 'Speaker';
  String get usbLabelTech => 'USB card';

  String auracastOp(AuracastLine a) {
    if (a.boards.isEmpty) return 'no Auracast board';
    final bad = [for (final b in a.boards) if (b.fitted && !b.linkUp) b.board];
    return '${a.onAir} of ${a.enabled} on air'
        '${bad.isEmpty ? (a.boards.length == 1 ? ' · board connected' : ' · boards connected') : ' · board ${bad.join(', ')} not connected'}';
  }

  String auracastTech(AuracastLine a) => [
        '${a.onAir}/${a.enabled} on air',
        for (final b in a.boards) '${b.board} ${!b.fitted ? 'not fitted' : (b.linkUp ? (b.firmwareMismatch ? 'fw update' : 'link ok') : 'no link')}',
        if (a.delayMs != null) a.delayMs == 0 ? 'T off' : 'T ${a.delayMs} ms',
        if (a.path != null) 'path ${(a.path!.latencyUs / 1000).round()} ms (${a.path!.source})',
      ].join(' · ');

  String wifiOp(WifiLine w) {
    if (!w.present) return 'no phone streams';
    if (w.present && !w.running) return 'not sending to phones';
    return [
      if (w.phones != null) '${w.phones} listening' else 'sending',
      if (w.full) 'full',
      if (w.airOver) 'Wi-Fi too busy',
      if (w.card != null && w.card!.lost) 'encoder card lost',
    ].join(' · ');
  }

  String wifiTech(WifiLine w) {
    if (!w.present) return 'no multicast';
    return [
      if (w.phones != null) 'phones ${w.phones}${w.cap == null ? '' : '/${w.cap}'}',
      if (!w.ethUp) 'Ethernet down',
      if (w.airPermille != null) 'airtime ${(w.airPermille! / 10).round()} %${w.airOver ? ' OVER' : ''}',
      if (w.card case final c?) 'card ${c.state}${c.up ? ', load ${(c.loadPermille / 10).round()} %' : ''}, ${c.losses} ${c.losses == 1 ? 'loss' : 'losses'}',
    ].join(' · ');
  }

  /// 0.51.1 (P17b): one calm line: the plan says stereo, the stream sends mono now (ADR-0036 rule 3).
  String stereoSentMono(List<String> names) => '${names.join(', ')}: planned in stereo, sent in mono now (both sides mixed)';

  String speakerOp(SpeakerLine s) => s.off
      ? 'off'
      : 'plays ${s.plays.isEmpty ? 'a channel without a language' : s.plays}${s.volume == null ? '' : ', volume ${s.volume} %'}';
  String speakerTech(SpeakerLine s) => s.off
      ? 'off'
      : '${s.broadcast > 0 ? 'broadcast ${s.broadcast}' : 'USB ${s.channel + 1}'}${s.plays.isEmpty ? '' : ' (${s.plays})'}'
          '${s.volume == null ? '' : ' · volume ${s.volume}'}${s.ready ? '' : ' · not ready'}';

  String usbOp(UsbLine u) => u.streaming ? 'from the laptop, ${u.channels} channels' : 'no sound from the laptop';
  String usbTech(UsbLine u) => '${u.channels} ch · ${u.state.isEmpty ? '-' : u.state} · ${u.underruns} underruns';

  String get auracastTip => 'Auracast: the headphones and Auracast speakers. On air of the languages switched on, '
      'the boards and their link, the sync delay T and the measured path. Headphones never report: nobody can count them.';
  String get wifiTip => 'Phones on the venue Wi-Fi (EcoFrames Listen): how many listen, how busy the Wi-Fi is (OVER: '
      "set the access point's multicast rate higher) and the encoder card (load, losses).";
  String get speakerTip => "Inclusia's own speaker: what it plays and its volume (later: the analog outputs).";
  String get usbTip => 'The film sound from the laptop over USB: the channels, playing or not, and underruns (gaps).';

  // ---- the rows and their route chips --------------------------------------------------------------------

  String get noLanguage => 'not used';
  String usb(int ch) => 'USB ${ch + 1}';
  String auracastState(AuracastState s) => switch (s) {
        AuracastState.onAir => 'on air',
        AuracastState.starting => 'starting',
        AuracastState.noLink => 'no link',
        AuracastState.error => 'error',
        AuracastState.off => 'off',
      };
  String wifiState(WifiState s) => switch (s) {
        WifiState.onAir => 'on air',
        WifiState.waiting => 'waiting',
        WifiState.stopped => 'stopped',
        WifiState.quiet => 'silent',
        WifiState.off => 'off',
      };
  String auracastChipTip(AuracastRoute a) => 'Headphones (Auracast) ${a.code}: board ${a.board}, slot ${a.slot + 1}: '
      '${auracastState(a.state)}. Headphones never report, so there is no count.';
  String wifiChipTip(WifiRoute w) => 'Phones (Wi-Fi), stream ${w.stream}: ${wifiState(w.state)}'
      '${w.phones == null ? '' : ', ${w.phones} ${w.phones == 1 ? 'phone' : 'phones'} now'}'
      '${switch (w.state) {
        WifiState.waiting => '. Inclusia brings it back by itself as soon as it can (after an encoder-card loss, one at a time).',
        WifiState.stopped => '. It ended when the encoder card was lost; it comes back with the card or the next film.',
        WifiState.quiet => '. The laptop sends nothing for it.',
        _ => '.',
      }}';
  String get speakerChipTip => "Inclusia's speaker plays this.";
  String silentFor(int s) => 'silent $s s';
  String get clip => 'CLIP';

  // 0.52.0 (P18): one row per version, as the hub's new screen
  /// The word on a row (the same as the film's Sound dialog).
  String get stereoWord => 'Stereo';
  String get monoWord => 'Mono';
  String stereoTip(VersionRow r) => r.sentMono
      ? stereoSentMono([r.heard.isEmpty ? r.name : r.heard])
      : 'Stereo: its left and right stay apart on the way to phones. The two bars are the left (top) and the right.';
  String monoTip(VersionRow r) => r.pair ? 'Mono: Inclusia mixes these two USB channels into one. The bar is the louder of the two.' : 'Mono: one USB channel.';

  /// The small word after a version's name, from the plan's role (or the words of its name): '' for none.
  String roleTag(String role, VersionKind k) => switch (role) {
        'ad' => 'AD',
        'hoh' => 'HOH',
        'kids' => 'kids',
        'original' => 'original',
        'dub' => 'dubbed',
        'easy' => 'easy',
        'commentary' => 'commentary',
        'spoken' => 'spoken',
        _ => switch (k) {
            VersionKind.audioDescription => 'AD',
            VersionKind.clearDialogue => 'HOH',
            VersionKind.kids => 'kids',
            VersionKind.original => 'original',
            VersionKind.dubbed => 'dubbed',
            VersionKind.unknown => '',
          },
      };
  String roleTip(String tag) => switch (tag) {
        'AD' => 'Audio description: the film mix with the describer.',
        'HOH' => 'Clear dialogue for the hard of hearing.',
        _ => 'What this version is: $tag.',
      };

  /// The channels no version plays (Technician): "Not used: USB 5-8, USB 11".
  String notUsedLine(List<int> channels) => 'Not used: ${usbRanges(channels)}';

  String get noVersions => 'No version plays from the laptop yet.';
  String listenLeftOnly(int ch) => "The speaker takes one channel: this plays the version's left side (${usb(ch)}).";

  /// The line out on a row, and in the speaker's status line.
  String lineOutChipTip(LineOutRoute l) => l.error
      ? 'The line out does not answer: silence on the line. Check its board.'
      : 'The line out plays this${l.mono ? ' in mono' : ' in stereo'}${l.level ? ', ${l.levelDb} dB' : ''}${l.muted ? ', muted' : ''}.'
          // 0.53.1 (P21): and in Inclusia's own words
          '${l.words.isEmpty ? '' : '\nInclusia: ${l.words}'}';
  String lineOutChip(LineOutRoute l) => l.error ? 'error' : (l.muted ? 'muted' : (l.level && l.levelDb != 0 ? '${l.levelDb}' : ''));

  /// 0.53.1 (P21): the name of the hall's own pair's row (USB channels the line out plays, no broadcast's).
  String get hallRow => "Hall's speakers";
  // 0.54.0 (P24): the hall's own stereo pair carries the film's Original (the hall row writes it)
  String get hallRowStereo => 'Hall: the Original in stereo';
  String hallRowOf(VersionRow r) => r.stereo ? hallRowStereo : hallRow;
  String lineOutLine(SpeakerLine s) {
    final l = s.lineOut!;
    return switch (l.state) {
      'off' => 'line out off',
      'error' => 'line out: the board does not answer',
      // 0.53.1 (P21): the hall's own pair as Inclusia says it ("USB 1+2 in stereo, -6 dB")
      _ when l.usb => 'line out: ${l.chR < 0 ? 'USB ${l.ch + 1}' : 'USB ${l.ch + 1}+${l.chR + 1}'}${l.mono ? ' (mono)' : ' in stereo'}'
          '${s.lineOutLevel && l.levelDb != 0 ? ', ${l.levelDb} dB' : ''}${l.muted ? ', muted' : ''}',
      _ => 'line out: ${s.lineOutPlays.isEmpty ? (l.ch < 0 ? 'on' : (l.chR < 0 ? 'USB ${l.ch + 1}' : 'USB ${l.ch + 1}+${l.chR + 1}')) : s.lineOutPlays}'
          '${l.mono ? ' (mono)' : ' (stereo)'}${s.lineOutLevel ? ', ${l.levelDb} dB' : ''}${l.muted ? ', muted' : ''}',
    };
  }

  // 0.52.0 (P18, the hub screen's PHONES and FILM pages): the caption sessions on air
  String get captionsLabel => 'Captions';
  String get captionsTip => 'The subtitle and audio description texts phones get now from Inclusia, by kind and language, of '
      'the film that plays. Click for the whole line.';
  String captionKind(String kind) => switch (kind) {
        'ad' => 'AD text',
        'live' => 'Live',
        _ => 'Subtitles',
      };
  String _captionName(CaptionOnAir c) {
    final n = language(c.lang) ?? (c.label.isEmpty ? c.lang : c.label);
    return c.kind == 'sdh' ? '$n SDH' : n;
  }

  /// "Subtitles: Greek SDH, English · AD text: Greek"; the sessions kept but on no phone: says so.
  String captionsLine(CaptionsLine c) {
    if (c.onAir.isEmpty) return '${c.stored} ${c.stored == 1 ? 'list' : 'lists'} on Inclusia, none on phones now';
    final by = <String, List<String>>{};
    for (final x in c.onAir) {
      by.putIfAbsent(captionKind(x.kind), () => []).add(_captionName(x));
    }
    return [for (final e in by.entries) '${e.key}: ${e.value.join(', ')}'].join(' · ');
  }

  String rowSemantics(VersionRow r, {required bool tech}) => [
        r.name.isEmpty ? '${rowUsb(r)}: ${r.hall ? hallRowOf(r) : noLanguage}' : (tech ? '${rowUsb(r)}: ${r.name}' : r.name),
        if (r.stereo) r.sentMono ? 'planned in stereo, sent in mono now' : 'stereo',
        for (final a in r.auracast) 'headphones ${tech ? '${a.code} ' : ''}${auracastState(a.state)}',
        for (final w in r.wifi) 'phones ${wifiState(w.state)}${w.phones == null ? '' : ', ${w.phones} listening'}',
        if (r.speaker) 'on the speaker',
        if (r.lineOut != null) 'on the line out',
        if (r.clipping) 'too loud',
      ].join(', ');
  String get rowTip => 'Click to follow this language from the film to the guests: each step, what is wrong, what to tell a guest.';
  String get detailsHeard => 'Phones and headphones show';

  // ---- a row's details --------------------------------------------------------------------------------------

  String rowDetailsTitle(VersionRow r) => r.name.isEmpty ? rowUsb(r) : '${r.name} (${rowUsb(r)})';
  String get detailsLanguage => 'Language';
  String get detailsHeadphones => 'Headphones (Auracast)';
  String get detailsPhones => 'Phones (Wi-Fi)';
  String get detailsSpeaker => 'Speaker';
  String get detailsNone => 'none';
  String detailsAuracast(AuracastRoute a) => '${a.name}: ${a.code} (board ${a.board}, slot ${a.slot + 1}), ${auracastState(a.state)}'
      '${a.preset.isEmpty ? '' : ', ${presetName(a.preset)}'}';
  String get detailsNoCount => 'Headphones never report: Inclusia cannot count them.';
  String detailsWifi(WifiRoute w) => '${w.name}: stream ${w.stream}, ${wifiState(w.state)}'
      '${w.phones == null ? '' : ', ${w.phones} listening'}${w.source == null ? '' : ', encoded by ${sourceName(w.source!)}'}';
  String sourceName(StreamSource s) => switch (s) {
        StreamSource.hub => 'Inclusia',
        StreamSource.encoder => 'the encoder card',
        StreamSource.laptop => 'the laptop',
        StreamSource.none => 'nothing (silent)',
        StreamSource.off => 'nothing (off)',
      };
  String get detailsOnSpeaker => 'Inclusia\'s speaker plays it.';
  String get listen => 'Listen on the speaker';
  String get listenShowMode => 'Not in show mode';

  // ---- follow a language (0.48.0, P14, item 14a) -------------------------------------------------------------

  String followTitle(String name) => 'Follow $name';
  String stepName(StepKind k) => switch (k) {
        StepKind.film => 'Film',
        StepKind.usb => 'Laptop to Inclusia',
        StepKind.headphones => 'Headphones',
        StepKind.phones => 'Phones',
        StepKind.speaker => 'Speaker',
      };
  String filmTrack(FollowTrack? t, {required bool tech}) => t == null
      ? "The film's sound"
      : 'Track ${t.stream + 1} of the film${t.language.isEmpty ? '' : ' (${language(t.language) ?? t.language})'}'
          '${tech ? ', audio stream ${t.stream}${t.aid == null ? '' : ', aid ${t.aid}'}' : ''}';
  String get sounding => 'sounding';
  String usbStep(VersionRow r, {required bool tech}) => tech
      ? '${rowUsb(r)}${r.stereo ? ', $stereoWord' : ''}${usbLevels(r)}'
      : 'The laptop sends it to Inclusia${r.stereo ? ' in stereo' : ''}';

  String headphonesStep(AuracastRoute a, {required bool tech}) =>
      tech ? 'Auracast ${a.code}, broadcast ${a.broadcast}${a.preset.isEmpty ? '' : ', ${presetName(a.preset)}'}' : 'On air on the headphones';
  String phonesStep(WifiRoute w, {required bool tech, String group = ''}) => [
        w.phones == null ? 'On air on the phones' : '${w.phones} ${w.phones == 1 ? 'phone' : 'phones'} listening',
        if (tech) 'stream ${w.stream}',
        if (tech && group.isNotEmpty) group,
        if (tech && w.source != null) 'encoded by ${sourceName(w.source!)}',
      ].join(', ');
  String get speakerStep => 'The speaker plays it';
  String notOn(StepKind k) => switch (k) {
        StepKind.headphones => 'Not sent to headphones',
        StepKind.phones => 'Not sent to phones',
        StepKind.speaker => 'Not on the speaker',
        StepKind.film => 'No film playing now',
        StepKind.usb => 'Nothing to send now',
      };
  String stepWhy(StepWhy w, {String board = ''}) => switch (w) {
        StepWhy.noFilm => 'No film plays now: the path shows where the sound will go.',
        StepWhy.filmSilent => "No sound on this language now. A quiet scene is fine; if it stays silent, check the film's "
            'track in Sound and languages.',
        StepWhy.kitOffline => 'Inclusia does not answer: check its network cable and its power. The film goes on.',
        StepWhy.usbNotStreaming => "The film's sound does not reach Inclusia: check the USB cable between this laptop and "
            'Inclusia.',
        StepWhy.noLink => 'Board $board has no link: check its cable and its power. Headphones on it hear nothing; phones '
            'still work.',
        StepWhy.starting => 'Starting: wait a few seconds.',
        StepWhy.error => 'This broadcast has an error. Technician: see the Auracast panel.',
        StepWhy.off => 'Switched off.',
        StepWhy.waiting => 'Waiting: the encoder card was lost and Inclusia brings the phone streams back one at a time.',
        StepWhy.stopped => 'Stopped: the encoder card was lost and Inclusia has no room for this stream. Technician: check '
            'the encoder card.',
        StepWhy.quiet => "On air but silent: check the film's track.",
        StepWhy.notRouted => '',
        StepWhy.noListeners => 'No phone listens now.',
      };
  String get reachesGuests => 'Guests hear this language.';
  String get reachesNoGuest => 'This language reaches no guest now.';
  String get tellGuest => 'What to tell a guest';
  String tellPhones(String wifi, String heard) => '1. Join the Wi-Fi "$wifi" (no password).\n2. Open EcoFrames Listen.\n'
      '3. Choose "$heard".';
  String tellHeadphones(String heard) => 'Headphones: choose "$heard" in the list of broadcasts.';
  String get qrWifi => 'Join the Wi-Fi';
  String get qrApp => 'The listening app';
  String get followDetails => 'Details';

  // ---- the festival plan (0.48.0, P14, item 15; Settings > Languages for guests) ------------------------------

  String get planHeading => 'The festival plan';
  String get planHint => 'Headphones get the first languages of this list that a film has, in this order (4 per Auracast '
      "board). A film's own changes are kept and marked; Use the festival plan in its Sound and languages applies it again.";
  String get planHeadphones => 'Headphones, in order';
  String get planEmpty => "No plan: each film keeps the player's own proposal.";
  String planLine(PlanLanguage e) {
    final l = language(e.lang) ?? e.lang;
    final r = planRole(e.role);
    return e.role.isEmpty ? l : '$l, $r';
  }

  String planSlotNote(int i) => 'headphone slot ${i + 1}';
  String get planUp => 'Earlier';
  String get planDown => 'Later';
  String get planRemove => 'Remove';
  String get planLanguage => 'Language';
  String get planKind => 'Kind';
  String planRole(String r) => switch (r) {
        '' => 'its main version',
        'original' => 'original',
        'ad' => 'audio description',
        'hoh' => 'clear dialogue',
        'kids' => 'for children',
        'easy' => 'easy to understand',
        _ => r,
      };
  String get planAdd => 'Add';
  String get planSpeaker => "The speaker plays";
  String get planSpeakerHall => "the show's hall language";
  String get planPhonesNote => 'Phones get every language a film has.';
  String get planFilmsNote => 'Kept on this laptop.';

  // ---- the film's sound dialog (0.48.0, P14, item 15: Sound and languages) ------------------------------------

  String get soundHeading => 'Sound and languages';
  String soundSummary({required int found, required int sure, required int headphones, required int slots, required int phones, required String speaker}) =>
      '$found ${found == 1 ? 'language' : 'languages'} found, $sure checked; $headphones to headphones ($headphones of $slots '
      'slots used); $phones to phones; ${speaker.isEmpty ? 'nothing' : speaker} on the speaker';
  String get colHeadphones => 'Headphones';
  String get colPhones => 'Phones';
  String get colSpeaker => 'Speaker';
  String get colVersion => 'Version';
  String get colCheck => 'Track';
  String get trackRight => 'right';
  String get trackCheckIt => 'check it';
  String trackCheckTip(String status) => "How sure the player is that this track is this version: $status. 'check it': "
      'listen to it in the source viewer before the doors.';
  // 0.54.1 (P25, our card of 2026-11-12: "allow phones off")
  String get phonesAlwaysTip => "Phones: the version's stream for the phones. Off: not sent (its place stays free; the others keep theirs).";
  String get phonesAuracastTip =>
      'A version on the headphones always goes to the phones too (Inclusia cannot send a broadcast without its phone stream yet): '
      'Phones off takes it off the headphones as well.';
  String get phonesLastTip => 'The last version on the headphones stays on: Inclusia needs one broadcast.';
  String get notSent => 'not sent';
  String phonesOffAirtime(int n) => '$n not sent to the phones: fewer phone streams, less Wi-Fi airtime for the others.';
  String get headphonesTip => 'On the Auracast headphones (one slot each, 4 per board).';
  String get headphonesFixedTip => 'With four versions on the 4-channel layout every version is on the headphones.';
  String get soundSpeakerTip => "Inclusia's speaker plays the hall's language: one version at a time. Changing it reads the film again.";
  String headphonesFull(int slots) => '$slots of $slots headphone slots used: turn one off first.';
  String headphonesSwap(int slots) => '$slots of $slots headphone slots used: switching another version on moves the last one to the phones.';
  String swappedToPhones(String name) => '$name moved to the phones to make room.';
  String phonesFull(int n) => 'Phones $n of $n: the most this plan carries.';
  // 0.54.1 (P25): a headphone version turned off while the phones are full: one too many until another goes on
  String phonesOver(int n, int max) => 'Phones $n of $max: switch another version on for the headphones, or set one to none, before Confirm.';
  String get noVersionRow => 'no version';
  String get originalAgainRow => 'not used (off)';
  String get usePlan => 'Use the festival plan';
  String get usePlanTip => 'Headphones and the speaker as Settings > Languages for guests says (phones get every language).';
  String get changedFromPlan => 'changed from the festival plan';
  String get followsPlan => 'as the festival plan';
  String get noPlan => 'No festival plan (Settings > Languages for guests).';
  String get soundHelp => 'Each row is one version as the audience hears it. Switch it to the headphones, phones or the '
      'speaker. Details for each row: Technician level.';
  String get patchHeading => 'Patch';
  String get patchTip => 'Rows: the versions (USB channel). Columns: the Auracast slots, Wi-Fi and the speaker. Click an '
      "Auracast cell to move a version on or off the headphones; the table below has each row's track, gain and names.";
  String bytes(int n, int max) => '$n/$max bytes';
  String get bytesTip => "Inclusia's broadcasts take at most 32 bytes of name and 40 of program info (UTF-8; a Greek letter "
      'takes 2). Longer words are cut at a whole letter before they go to Inclusia.';

  // ---- the problems: what is wrong, what to do -----------------------------------------------------------

  String troubleWhat(Trouble t, {String hub = ''}) => switch (t.kind) {
        TroubleKind.kitOffline => 'No answer from Inclusia: what you see is the last view.',
        TroubleKind.boardNoLink => '${names(t.names)} ${t.names.length == 1 ? 'reaches' : 'reach'} no headphones: board ${t.board} has no link.',
        TroubleKind.firmware => "Board ${t.board}'s firmware does not match Inclusia's.",
        TroubleKind.clip => '${names(t.names)} is too loud (CLIP): guests hear distortion.',
        TroubleKind.silent => '${names(t.names)} has had no sound for ${t.seconds} s.',
        TroubleKind.phonesFull => 'The phones are full: ${t.count} of ${t.cap}; new phones cannot join.',
        TroubleKind.airOver => 'The Wi-Fi is too busy for the phone streams (airtime ${(t.count / 10).round()} %).',
        TroubleKind.encoderLost => 'The encoder card is lost'
            '${t.stopped.isEmpty ? '' : ': ${names(t.stopped)} stopped on phones'}'
            '${t.waiting.isEmpty ? '' : '; ${names(t.waiting)} ${t.waiting.length == 1 ? 'waits' : 'wait'} to come back'}.',
        TroubleKind.wifiQuiet => '${names(t.names)} on phones ${t.names.length == 1 ? 'is' : 'are'} silent: the laptop sends nothing.',
        TroubleKind.ethDown => "The phone streams' network cable is out (Ethernet down).",
        TroubleKind.usbIdle => 'Inclusia hears no sound from the laptop.',
        TroubleKind.hubAlarm => hub,
      };

  String troubleTodo(Trouble t) => switch (t.kind) {
        TroubleKind.kitOffline => "Check Inclusia's power and the network cable to this laptop. The film plays on.",
        TroubleKind.boardNoLink => "Check board ${t.board}'s cable and power.${t.fine.isEmpty ? '' : ' ${names(t.fine)} ${t.fine.length == 1 ? 'is' : 'are'} fine.'} "
            'Phones still get every language.',
        TroubleKind.firmware => "Technician, between films: update board ${t.board}'s firmware (Inclusia setup > Tools).",
        TroubleKind.clip => "Lower this language's level: the film's sound (Inspector > Sound) or the venue level.",
        TroubleKind.silent => 'Check that the film has this language here. If the film is quiet now, nothing to do.',
        TroubleKind.phonesFull => "Offer headphones to the next guests. Technician: Inclusia's limit is in control.ini.",
        TroubleKind.airOver => "Set the access point's multicast rate higher (24 Mbit/s or more), or send fewer languages to phones.",
        TroubleKind.encoderLost => "Check the encoder card's cable and power. Inclusia takes back a few phone streams, one at a "
            'time. Headphones are not affected.',
        TroubleKind.wifiQuiet => 'Check the laptop encoder (Settings > Inclusia). Technician: the Inclusia log says why.',
        TroubleKind.ethDown => 'Check the network cable from Inclusia to the Wi-Fi access point.',
        TroubleKind.usbIdle => 'Check the USB cable to Inclusia and that the film plays to Inclusia (Settings > Sound).',
        TroubleKind.hubAlarm => 'Technician: see the Auracast panel and the Inclusia log.',
      };

  // ---- the other panels' small fixes (docs/usability.md) -------------------------------------------------

  /// The buttons of a question before an action interrupts a film: they say what they do.
  String? confirmYesFor(PlayerAction a) => switch (a) {
        PlayerAction.playPause => 'Pause the film',
        PlayerAction.stopToBlack => 'Stop the film',
        PlayerAction.holding => 'Show the holding picture',
        PlayerAction.next => 'Cue the next item',
        PlayerAction.cueSelected => 'Cue the selected item',
        PlayerAction.jumpOut10 || PlayerAction.jumpOut20 || PlayerAction.jumpOut30 => 'Move the film',
        _ => null,
      };
  String get keepPlaying => 'Keep playing';

  /// What a question before ending a film says will happen (item 22); null: the general words.
  String? confirmWhat(PlayerAction a, PlayerState st) {
    final film = st.item?.title ?? '';
    final at = formatClock(st.position);
    final stops = film.isEmpty ? 'The film stops at $at.' : '$film stops at $at.';
    return switch (a) {
      PlayerAction.stopToBlack => '$stops The projector goes black and guests hear nothing until the next film.',
      PlayerAction.holding => '$stops The holding picture shows; guests hear nothing until the next film.',
      PlayerAction.next => '$stops The next item is cued on the projector.',
      PlayerAction.cueSelected => '$stops The selected item is cued on the projector.',
      _ => null,
    };
  }

  /// The plain status by the clock (item 22).
  String get pictureOnProjector => 'Picture on the projector';
  String get pictureInWindow => 'Picture in a window';
  String get soundToInclusia => 'Sound to Inclusia';
  String get soundToHall => 'Sound to the hall';
  String get soundToLaptop => 'Sound on this laptop';
  String get noSound => 'No sound';
  String filmEnds(String hhmm) => 'film ends $hhmm';
  String toFix(int n) => '$n to fix';
  String lockTip(bool locked) => locked
      ? 'OUTPUT LOCKED: a film is on the projector; the projector and the sound outputs cannot change until it ends.'
      : 'Output free: no film holds the projector or the sound outputs.';
  String get clockTip => "Athens time: the schedule's clock, whatever the laptop's own time zone.";
  String timecodeSemantics(String tc, String remaining) => 'Timecode $tc, $remaining';
  String get subHidden => 'HIDDEN';
  String get subHiddenTip => 'On, but hidden while BLACKOUT is on: they come back with the picture.';
  String get monitorStoppedItself => 'OFF !';
  String get engineReady => 'Player ready';
  String get engineProblem => 'Player not ready';
  String get layoutTip => 'The layout of the panels (Workspace menu, Alt+1..5).';
  String get showTitleTip => "The show file's title (Settings > You and this laptop).";
  String get venueTip => 'The venue this show plays in (Settings > Halls).';
  String get engineTip => 'The film player (mpv): ready, starting, or what is wrong.';
  String get removeCaptionsTitle => 'Remove the captions from Inclusia?';
  String get removeCaptionsBody => 'Every caption list goes from Inclusia: phones stop showing captions until they are sent again.';
  String get removeCaptionsYes => 'Remove them';

  // 0.48.0 (P14, item 10d): what the chips that had no tooltip are, and what their states mean
  String get projectorStateTip => 'What the projector shows now: the film, the holding picture, black (BLACKOUT or a stop), '
      'or a test picture.';
  String get startStatusTip => 'The next timed start: waiting, ready (the film waits paused behind the holding picture), '
      'missed, or started.';
  String get intermissionChipTip => 'An intermission runs (planned in the show, or unplanned: Intermission now); the '
      'time says when the film goes on.';
  String get cueKindTip => 'The kind of cue (lights, sound, a network command, a note); ! means this laptop cannot send it.';
  String get promptsTip => 'Prompts that wait for you: read them, then press D (done).';
  String get musicChipTip => "Where the music plays now: the hall (Inclusia's speaker) or only this laptop.";
  String get announceChipTip => 'An announcement plays now: each language on its own broadcast, the music lower.';
  String get patternsChipTip => 'A test picture is on the projector: the audience sees it. Esc takes it off.';
  String get programLabelTip => 'PROGRAM: this monitor shows what the projector shows.';
  String get kitStateTip => "Inclusia's state: on air, idle, or offline (no answer for 30 s; the last view stays).";
  String get clipTip => "CLIP: the sound is too loud and distorts. Technician: lower this channel's gain.";
  String get silentTip => "No sound on this channel for a while during the film: check the film's track for this language.";

  // 0.48.0 (P14, item 22): the keys under the names, BLACKOUT ON
  String get blackoutKeyWords => 'hold or press twice';
  /// 0.49.0 (item 29): the F1 sheet's note on B and Shift+B.
  String get blackoutHoldNote => 'hold 0.5 s or press twice';
  String blackoutAgain(String key) => '$key held or twice: picture back';
  String get blackoutLine => 'The film and its sound go on; the projector shows black. Guests still hear their language.';
  String get blackoutSilentLine => 'The film is paused, with no sound; the projector shows black.';
  String get blackoutLineShort => 'The film and its sound go on. Guests still hear their language.';
  String get lightsKeyWords => 'house lights full';
  String lightsRelease(String key) => '$key: release';

  // ---- the controls -----------------------------------------------------------------------------------------

  String stopBody(int? phones) => '${phones == null || phones == 0 ? 'Every phone' : '$phones ${phones == 1 ? 'phone' : 'phones'}'} and all '
      'headphones lose the sound at once. The film goes on without them.';

  // ---- the Auracast panel ---------------------------------------------------------------------------------

  String onAirChip(int on, int all) => '$on of $all on air';
  String delayChip(int? ms) => ms == null ? 'delay ?' : (ms == 0 ? 'no delay' : 'delay $ms ms');
  String pathChip(HubPath p) => 'path ${(p.latencyUs / 1000).round()} ms';
  String get phonesFullChip => 'phones full';
  String phonesFullTip(int count, int cap) => 'The phones are full: $count of $cap. New phones cannot join until one leaves. '
      "Headphones are not affected. Technician: the limit is Inclusia's max_copies in control.ini.";
  String get onAirTip => 'The languages switched on, and how many of them are on air now.';
  String get delayTip => 'The sync delay T: every listener hears the sound this much after Inclusia sends it, and the '
      'picture waits as long (the lead). The same for headphones and phones.';
  String get pathTip => 'The measured time from Inclusia to the headphones (the Auracast path). It must stay under T.';
  String board(String b) => 'Board $b';
  String get notFitted => 'not fitted';
  String get linkOk => 'connected';
  String get noLink => 'no link';
  String get firmwareOk => 'firmware ok';
  String get firmwareUpdate => 'firmware update';
  String cpu(int pct) => 'CPU $pct %';
  String boardTip(BoardLine b) => '${board(b.board)}: ${!b.fitted ? notFitted : (b.linkUp ? linkOk : noLink)}'
      '${b.firmwareMismatch ? ', $firmwareUpdate' : ''}. Click for the details (link counters, firmware, input, drift, CPU).';
  String broadcastTip(HubBroadcast b) => '${b.name}: ${b.board}${b.slot + 1}. Click for the details (name heard, program '
      'info, level, phone copies, the routing check).';
  String presetName(String p) => p.startsWith('48') ? '48 kHz' : (p.startsWith('24') ? '24 kHz' : p);
  String copies(int n) => '$n ${n == 1 ? 'copy' : 'copies'}';
  String get boardDetails => 'Board details';
  String get broadcastDetails => 'Broadcast details';

  // 0.49.0 (P15, items 30 and 30b): Prepare this laptop
  String get prepTitle => 'Prepare this laptop';
  String get prepButton => 'Prepare this laptop';
  String get prepIntro => 'Each line: the value now -> the new value, and why. Nothing changes until you press Fix selected; the '
      'old values are saved first, and Restore my laptop puts them back. Never security settings.';
  String get prepNotHere => 'Prepare this laptop works on Windows only.';
  String get prepAllGood => 'Nothing to change: this laptop is ready for a show.';
  String prepChange(String now, String target) => 'now: $now -> $target';
  String prepKind(PrepKind k) => switch (k) {
        PrepKind.noAdmin => 'no admin',
        PrepKind.admin => 'needs administrator',
        PrepKind.settingsPage => 'Settings page',
      };
  String prepFix(int n) => n == 0 ? 'Fix selected' : 'Fix selected ($n)';
  String prepFixAdmin(int n) => 'Also fix these (needs administrator) ($n)';
  String get prepRestore => 'Restore my laptop';
  String get prepOpenSettings => 'Open Settings';
  String prepOutcome(int done, Map<String, String> failed) => [
        if (done > 0) '$done changed.',
        for (final e in failed.entries) '${e.key}: not changed (${e.value}).',
        if (done == 0 && failed.isEmpty) 'Nothing changed.',
      ].join(' ');

  // 0.49.0 (P15, item 25): Inclusia found by itself
  String get kitSearching => 'Looking for Inclusia on this network...';
  String get kitNotFound => 'Inclusia was not found on this network: is it on, and on the same network as this laptop?';
  String get kitFindNow => 'Find now';
  String get kitAuto => 'Automatic: find Inclusia by itself';
  String kitVia(FoundVia v) => switch (v) {
        FoundVia.last => 'the address of last time',
        FoundVia.show => "the show's address",
        FoundVia.announcements => 'its announcements',
        FoundVia.scan => 'a search of the network',
      };
  String kitFoundLine(String address, FoundVia v) => 'Inclusia at $address (found by ${kitVia(v)})';
  String kitAskTitle(bool otherBox, int n) => otherBox ? 'Another Inclusia answers' : (n > 1 ? '$n Inclusias answer' : 'Inclusia found');
  String kitAskBody(bool otherBox) => otherBox
      ? 'The Inclusia this show used does not answer; another box answers on this network. Use it?'
      : 'Choose the Inclusia for this show.';
  String kitUse(String address) => 'Use $address';
  String get kitNotNow => 'Not now';

  // 0.49.0 (P15, item 28): the meters from the laptop's own tap; the hub's as the tick
  String get meterArrived => 'Arrived at Inclusia (its own meter hears it)';
  String get meterNotArrived => "Not heard at Inclusia: the bar is the laptop's own; check the USB cable and Inclusia";

  // 0.49.0 (P15, a request 5): the laptop's sound stalls in this film
  String soundStalls(List<SoundStall> s) =>
      'sound stalls ${s.length} (last ${s.last.ms} ms at ${(s.last.position ~/ 60).toString().padLeft(2, '0')}:${(s.last.position % 60).floor().toString().padLeft(2, '0')})';
}
