// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The pre-show checks (the design notes of the player "Pre-show checks"; our research section 2, "Laptop
/// show mode"): the laptop's power and notification settings, Windows Update, the projector, the
/// hub's card, the kit, and every film and subtitle file. Each answers pass, warn, fail or info with
/// the fix in plain words. Read only: nothing here changes a Windows setting.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' show max;

import '../dcp/dcp.dart';
import '../engine/hall_sound.dart';
import '../projector/pjlink.dart' show PjlinkInput, ProjectorPower;
import '../projector/display_rate.dart' show displayRateOf, DisplayRateMode;
import '../projector/projector_control.dart' show ProjectorView;
import '../projector/screen_fit.dart';
import '../projector/screen_identity.dart';
import '../kit/film_names.dart';
import '../kit/hub_status.dart' show HubStatus;
import '../kit/kit_client.dart';
import '../kit/show_profile.dart' show profileFromStatus, sixteenLayoutOf;
import '../laptop/encoder_setup.dart' show laptopEncoderOn, laptopEncoderModeOf, LaptopEncoderMode, mpvHasPcmTap;
import '../mpv/mpv_args.dart' show pinnedMpvVersion;
import '../mpv/places.dart';
import '../msg.dart';
import '../holding/slide_look.dart';
import '../show/show.dart';
import '../show/show_editing.dart' show fileName;
import '../sound/sound_card.dart' show soundCardCheck;
import '../subtitles/embedded.dart';
import '../tracks/live_audio.dart';
import '../tracks/film_meta.dart';
import '../tracks/film_proposal.dart';
import '../tracks/master_tracks.dart';
import '../tracks/track_plan.dart' show AudioFileRate, isHallLayout, slotWord;
import '../subtitles/subtitles.dart';
import '../time/athens.dart';
import '../time/sntp.dart';
import '../venue/venue.dart';
import '../template/preshow.dart';
import '../programme/programme.dart' show parsePromises, checkPromises;
import '../spoken/reading_delay.dart' show readingDelayWords;
import '../spoken/spoken_version.dart';
import '../spoken/spoken_voices.dart';
import 'check.dart';
import 'check_fixes.dart';
import 'hub_card.dart';
import 'power_plan.dart';
import 'probes.dart';

/// What the checks need besides the probes.
class PreShowInput {
  const PreShowInput({
    required this.show,
    required this.now,
    this.kit,
    this.clock,
    this.filmLoaded = false,
    this.starts = const [],
    this.mpv,
    this.names = const {},
    this.preShows = const [],
    this.rehearsal = false,
    this.kitFound,
    this.projectorFound,
    this.projectorFoundWarn = false,
    this.filmOff = const {},
    this.hallItemId,
    this.filmPlaying = false,
    this.projectorView,
    this.projectorFullScreen,
    this.projectorOneScreen = false,
    this.blackout = false,
  });

  /// 0.57.3 (Q3): the projector as PJLink answered last (null = no control here), the live window (null = not known),
  /// one screen only (the window is right), BLACKOUT on (its AV mute is wanted).
  final ProjectorView? projectorView;
  final bool? projectorFullScreen;
  final bool projectorOneScreen;
  final bool blackout;

  /// 0.53.1 (P21): the film whose hall row Inclusia's line out should play now: the namer's ([BroadcastNamer.target]:
  /// the loaded film, else the selected or the next one); null = the show's first film.
  final String? hallItemId;

  /// 0.53.1 (P21): a film plays now (the hall row goes between films only).
  final bool filmPlaying;

  /// 0.52.1 (P19): the broadcasts this player switched off for a film ([filmOffIn] of the hub's profile.ini,
  /// [BroadcastNamer.readFilmOff]); any other broadcast that is off is the hall's own.
  final Set<int> filmOff;

  /// 0.49.0 (P15, items 26 and 26b): which projector the network control uses and how it was found (or, when none
  /// answered, how to fix it for this model: [projectorFoundWarn]); null = no projector control in the show.
  final Msg? projectorFound;
  final bool projectorFoundWarn;

  /// 0.49.0 (P15, item 25): how Inclusia was found (by itself: the address of last time, its announcements, a scan;
  /// or the show's own address); null = no Inclusia in the show.
  final Msg? kitFound;

  /// 0.46.3 (P12t): this run is a rehearsal (`--rehearsal`): Inclusia's profile is not written unless the show says so.
  final bool rehearsal;

  /// 0.33.0 (P11y): each feature's pre-show as the expansion planned it.
  final List<PreShowPlan> preShows;

  /// P11o: what became of each film's broadcast names in this run (item id -> when, what), from the
  /// player's [BroadcastNamer].
  final Map<String, ({DateTime at, NamesResult result})> names;

  /// The mpv the player starts and where it came from (P7); null = not checked.
  final MpvChoice? mpv;

  final Show show;

  /// UTC.
  final DateTime now;
  final KitView? kit;
  final ClockStatus? clock;

  /// A film is loaded: the checks that read the films (checksums, formats) wait, so they never
  /// compete with the film for the disk.
  final bool filmLoaded;

  /// The planned timed starts (UTC), for Windows Update's active hours.
  final List<DateTime> starts;
}

class PreShowChecks {
  PreShowChecks({required this.system, this.media, this.hasher, this.mpvVersion = readMpvVersion});

  final SystemProbe system;
  final MediaProbe? media;
  final FileHasher? hasher;

  /// 0.57.3 (Q2): the films as the last run read them, by item index (frame rate, length): the app keeps them for the
  /// display's rate per film.
  Map<int, MediaInfo> get filmInfos => _infos ?? const {};

  /// The first line of `mpv --version` of an mpv; null when it does not run (P7).
  final Future<String?> Function(String path) mpvVersion;

  /// Runs every check; [progress] hears what runs now ("film 2 of 5: checksum") in English,
  /// [progressMsg] the same as a message (the operator's language); '' / `check.progress.done` at the end.
  Future<List<CheckResult>> run(PreShowInput input,
      {void Function(String)? progress, void Function(Msg)? progressMsg}) async {
    final out = <CheckResult>[];
    void say(Msg m) {
      progress?.call(m.en);
      progressMsg?.call(m);
    }

    if (system.os == 'windows') {
      say(const Msg('check.progress.laptop', 'the laptop'));
      out.addAll(await _laptop(input));
      say(const Msg('check.progress.projector', 'the projector'));
      out.addAll(await _projector(input, await _filmInfos(input, say)));
      say(const Msg('check.progress.sound', 'the sound'));
      out.addAll(await _soundOutput(input));
    } else {
      out.addAll(_stubs(system.os));
      out.add(_timeZone(input));
      out.add(_clock(input));
    }
    // 0.40.0 (P12g): Inclusia's own card counts too (our night of 2026-10-07: a 16-channel kit, a show
    // file for 8 channels, the stock mpv, no sound)
    // (0.43.0: the hall output needs no card of Inclusia's)
    final hall = input.show.audio.isHall;
    if (input.mpv != null) {
      out.add(await _mpv(input.mpv!, hall ? 0 : input.show.audio.channels,
          kitChannels: hall ? null : input.kit?.hub?.channels, cardChannels: hall ? null : await _hubCardChannels()));
    }
    out.add(_kit(input));
    // 0.49.0 (P15, item 25): the check says which Inclusia and how it was found
    final found = input.kitFound;
    if (found != null) {
      out.add(_r('kit_found', CheckSection.sound, const Msg('check.kit_found.title', 'Which Inclusia'), CheckStatus.info, found));
    }
    final pf = input.projectorFound;
    if (pf != null) {
      out.add(_r('projector_found', CheckSection.projector, const Msg('check.projector_found.title', 'Which projector (network control)'),
          input.projectorFoundWarn ? CheckStatus.warn : CheckStatus.info, pf,
          // 0.57.3 (Q3): what to look at before Find it now
          const Msg('check.projector_found.fix',
              "Check the projector's network cable, and that it keeps its network on in standby (its menu: Standby mode: "
                  'Network on, or LAN in standby); then look for it again.')));
    }
    // 0.57.3 (Q3): the projector's window and what PJLink says, with their fixes
    out.addAll(_projectorNow(input));
    out.addAll(_hall(input));
    out.addAll(_preShows(input));
    out.addAll(_promises(input));
    final layout = _layout(input);
    if (layout != null) out.add(layout);
    final look = _slideLook(input);
    if (look != null) out.add(look);
    final phones = _phoneStreams(input);
    if (phones != null) out.add(phones);
    out.addAll(_spoken(input));
    out.addAll(await _films(input, say));
    out.addAll(_names(input));
    out.addAll(_stereoGoesMono(input));
    out.addAll(_profileOff(input));
    final hallLine = _hallLine(input);
    if (hallLine != null) out.add(hallLine);
    out.addAll(_cues(input));
    say(const Msg('check.progress.done', ''));
    return out;
  }

  // ---- mpv (P7) -------------------------------------------------------------------------------

  /// The mpv the player starts is the pinned show build (as show.ps1, which refuses any other).
  /// P11r: a show on the 16-channel card needs the patched build (app-player/tools/mpv16), which
  /// names itself in the PROVENANCE.txt next to its mpv.exe; the pinned build falls back to 7.1.
  Future<CheckResult> _mpv(MpvChoice c, int channels, {int? kitChannels, int? cardChannels}) async {
    const id = 'mpv';
    const title = Msg('check.mpv.title', 'The player\'s mpv is the show build ($pinnedMpvVersion)');
    final args = {'path': c.path, 'source': c.source.json};
    final from = switch (c.source) {
      MpvSource.commandLine => 'given with --mpv',
      MpvSource.bundled => 'next to the app',
      MpvSource.showFile => 'the show file\'s "mpv"',
      MpvSource.environment => 'AURACAST_MPV',
      MpvSource.pinned => 'the pinned folder',
      MpvSource.path => 'found on the PATH',
    };
    const fix = Msg('check.mpv.fix',
        'Start the player from the festival package ("Start Show Player"): its mpv is next to the app. Else install mpv 0.40.0 '
            'as tools/mpv/README.md says (C:\\mpv-0.40.0), or name it in the show file\'s "mpv".');
    final v = await mpvVersion(c.path);
    if (v == null) {
      return _r(id, CheckSection.sound, title, CheckStatus.fail,
          Msg('check.mpv.cannot_run', 'mpv cannot be started: ${c.path} ($from)', args), fix);
    }
    if (!v.startsWith('$pinnedMpvVersion ') && v != pinnedMpvVersion) {
      return _r(id, CheckSection.sound, title, CheckStatus.fail,
          Msg('check.mpv.other_version', '"$v" is not $pinnedMpvVersion: ${c.path} ($from); newer builds can move Inclusia\'s channels '
              '(mpv issue #18516)', {...args, 'version': v}),
          fix);
    }
    // 0.46.1 (P12r; our kit test of 2026-10-25): more than 8 channels anywhere (the show's, Inclusia's own
    // status, or its card on Windows' list) needs the patched build: the stock one finds no format for the card
    // ("No suitable audio format found") and nothing sounds
    final wide = max(channels, max(kitChannels ?? 0, cardChannels ?? 0));
    if (wide > 8 && !isPatchedMpv16(c.path)) {
      return _r(id, CheckSection.sound, title, CheckStatus.fail,
          Msg('check.mpv.wide',
              "Inclusia's sound card has $wide channels, but this mpv can open at most 8: ${c.path} ($from). The films would play "
                  'without sound to the phones and Auracast.',
              {...args, 'channels': wide}),
          const Msg('check.mpv.fix_wide',
              'Set 16 channels in the show settings ("Inclusia\'s card channels") and save, then close the Show Player and start '
                  'it again from the festival package ("Start Show Player", version 0.46.1 or later): it then starts its own '
                  r'16-channel mpv (app\mpv16). Without the package: start the player with --mpv and the 16-channel mpv.exe '
                  '(app-player/tools/mpv16).'));
    }
    return _r(id, CheckSection.sound, title, CheckStatus.pass,
        Msg(channels == 16 ? 'check.mpv.ok16' : 'check.mpv.ok', '$pinnedMpvVersion${channels == 16 ? ' (patched for 16 channels)' : ''}, $from: ${c.path}',
            {...args, 'version': v}));
  }

  /// 0.46.1 (P12r): the most channels of an Inclusia card on Windows' list now (null: none, or not Windows).
  Future<int?> _hubCardChannels() async {
    if (system.os != 'windows') return null;
    int? most;
    for (final e in await system.audioEndpoints()) {
      final c = e.active ? hubCardOf(e)?.card : null;
      if (c != null && c.channels > (most ?? 0)) most = c.channels;
    }
    return most;
  }

  // ---- broadcast names between films (P11o, U16) ------------------------------------------------

  /// Per film: its broadcast names go to Inclusia when it is loaded and nothing plays (PASS, with
  /// what was applied in this run), they stay and why (INFO: not a master; WARN:
  /// not confirmed, the film changed, Inclusia in show mode or without its profile library), or the
  /// show's setting is off (one INFO). No row for the second part of a split film (it keeps part 1's
  /// names) or a film whose sound was never read (its filmtracks row asks for that when it matters).
  List<CheckResult> _names(PreShowInput i) {
    final films = [
      for (final it in i.show.items)
        if (!it.isIntermission && (it.split == null || it.split!.part == 1) && File(i.show.resolve(it.film)).existsSync()) it,
    ];
    if (films.isEmpty) return const [];
    const title = Msg('check.names.title_all', 'Broadcast names follow each film');
    // 0.46.2 (P12s): the show's switch "do not write Inclusia's profile" (rehearsals and tests)
    final by = kitProfileHandsOffBy(i.show, rehearsal: i.rehearsal);
    if (by != null) {
      return [
        _r('names', CheckSection.sound, title, CheckStatus.info,
            Msg('check.names.hands_off',
                "this show does not write Inclusia's profile (${by == 'setting' ? 'show setting' : handsOffWords(by)}): names, plan and language stay as Inclusia has them",
                {'by': by})),
      ];
    }
    if (!autoBroadcastNames(i.show)) {
      return [
        _r('names', CheckSection.sound, title, CheckStatus.info,
            const Msg('check.names.off', 'off (show setting): the names stay as Inclusia has them; Profiles > Names from the film by hand')),
      ];
    }
    final k = i.kit;
    // 0.26.0: show mode takes the names between films too (U16); only the library is needed
    final hubWhy = k == null || !k.configured
        ? null
        : (k.online && !k.profiles ? const Msg('check.names.no_library', 'Inclusia has no profile library (microSD card)') : null);
    final out = <CheckResult>[];
    for (final it in films) {
      final id = 'names:${it.id}';
      final t = Msg('check.names.title', '${it.displayTitle}: broadcast names', {'title': it.displayTitle});
      const fix = Msg('check.names.fix',
          "Confirm the film's sound versions (Sound and languages), or set the names by hand in Profiles before the film.");
      int? size;
      try {
        size = File(i.show.resolve(it.film)).lengthSync();
      } on FileSystemException {
        size = null;
      }
      final f = filmNamesOf(it, fileSize: size, show: i.show);
      final done = i.names[it.id];
      // a film whose sound was never read: the filmtracks row asks for it when it matters
      if (!f.ready && f.why!.code == 'names.why.not_read') continue;
      if (!f.ready) {
        final warn = const {'names.why.unconfirmed', 'names.why.changed'}.contains(f.why!.code);
        out.add(_r(id, CheckSection.sound, t, warn ? CheckStatus.warn : CheckStatus.info,
            Msg('check.names.stay', 'not applied, the names stay: ${f.why!.en}', {'why': f.why!.toJson()}), fix));
        continue;
      }
      // 0.52.1 (P19, our card of 2026-11-03): an empty Auracast place is said as not used, never as a copy
      final list = [
        for (final s in f.slots)
          if (!s.emptyPlace) '${s.name}${s.lang.isEmpty ? '' : ' (${s.lang})'}${s.auracast ? '' : ' phones only'}',
      ].join(', ');
      final unused = [for (final s in f.slots) if (s.emptyPlace) s.slot];
      final ua = unused.isEmpty ? const <String, Object?>{} : {'not_used': unused};
      final ut = notUsedWords(unused);
      if (done != null) {
        final hms = AthensTime(done.at).hms;
        final r = done.result;
        out.add(switch (r.kind) {
          NamesResultKind.applied => _r(id, CheckSection.sound, t, CheckStatus.pass,
              Msg('check.names.applied', 'applied at $hms: ${r.changes.map((c) => c.en).join('; ')}$ut',
                  {'at': done.at.toIso8601String(), 'changes': [for (final c in r.changes) c.toJson()], ...ua})),
          NamesResultKind.same => _r(id, CheckSection.sound, t, CheckStatus.pass,
              Msg('check.names.same', 'Inclusia had them at $hms: $list$ut', {'at': done.at.toIso8601String(), 'names': list, ...ua})),
          NamesResultKind.notApplied => _r(id, CheckSection.sound, t, CheckStatus.warn,
              Msg('check.names.not_applied', 'not applied at $hms: ${r.why?.en ?? '?'}',
                  {'at': done.at.toIso8601String(), 'why': r.why?.toJson()}),
              fix),
        });
        continue;
      }
      if (hubWhy != null) {
        out.add(_r(id, CheckSection.sound, t, CheckStatus.warn,
            Msg('check.names.hub', '$list$ut: ${hubWhy.en}', {'names': list, 'why': hubWhy.toJson(), ...ua}),
            const Msg('check.names.hub_fix', 'Put a microSD card in Inclusia, or set the names by hand.')));
        continue;
      }
      out.add(_r(id, CheckSection.sound, t, CheckStatus.pass,
          Msg('check.names.ready', 'applied when the film is loaded and nothing plays: $list$ut', {'names': list, ...ua})));
    }
    return out;
  }

  /// 0.51.1 (P17b): per film, the versions planned in stereo that will go out in mono on this hub as it is now
  /// (`info.stereo`: 0 after a restart until the encoder card is adopted; the lowest stream numbers keep stereo). The film
  /// plays either way: the hub plays the pair's mix (ADR-0036 rule 3). No row while they fit, or without a hub.
  List<CheckResult> _stereoGoesMono(PreShowInput i) {
    final k = i.kit;
    final hub = k?.hub;
    if (k == null || !k.configured || !k.online || hub == null || kitProfileHandsOff(i.show, rehearsal: i.rehearsal)) return const [];
    final room = hub.stereoRoom.phoneStreams;
    final out = <CheckResult>[];
    for (final it in i.show.items) {
      if (it.isIntermission || (it.split != null && it.split!.part != 1)) continue;
      final f = filmNamesOf(it, show: i.show);
      final stereo = [...f.slots.where((s) => s.stereo)]..sort((a, b) => a.usbChannel.compareTo(b.usbChannel));
      if (stereo.length <= room) continue;
      final names = stereo.skip(room).map((s) => s.name).join(', ');
      out.add(_r('stereo:${it.id}', CheckSection.sound, Msg('check.stereo.title', '${it.displayTitle}: stereo versions', {'title': it.displayTitle}), CheckStatus.warn,
          Msg(
              'check.stereo.mono',
              room <= 0
                  ? '$names: planned in stereo, but Inclusia sends every version in mono now; they will go out in mono (both sides mixed)'
                  : '$names: planned in stereo, but Inclusia sends at most $room in stereo now; these will go out in mono (both sides mixed)',
              {'names': names, 'room': room}),
          const Msg('check.stereo.fix', 'After a restart Inclusia counts its encoder card a few seconds later: check again. If it stays so, the film still plays.')));
    }
    return out;
  }

  /// 0.52.1 (P19, 2026-11-03): per film, its real versions whose Auracast broadcast is switched off in Inclusia's
  /// profile by the hall (not by this player for an earlier film: [PreShowInput.filmOff]). The player never switches such a
  /// broadcast on (radio trouble, fewer headsets, a neighbour's system): the version does not reach Auracast headsets.
  List<CheckResult> _profileOff(PreShowInput i) {
    final k = i.kit;
    final hub = k?.hub;
    final pj = hub?.profileJson;
    if (k == null || !k.configured || !k.online || hub == null || pj == null || kitProfileHandsOff(i.show, rehearsal: i.rehearsal)) {
      return const [];
    }
    final live = profileFromStatus(pj);
    final out = <CheckResult>[];
    for (final it in i.show.items) {
      if (it.isIntermission || (it.split != null && it.split!.part != 1)) continue;
      final f = filmNamesOf(it, show: i.show);
      if (f.planned.isEmpty) continue;
      final t = nameTargets(live, f.planned,
          showMode: hub.showMode, showPlan: hub.features.showPlan, filmOff: i.filmOff, keepOnOff: !autoBroadcastNames(i.show));
      final off = [for (final x in t.targets) if (x.profileOff) x];
      if (off.isEmpty) continue;
      final items = [
        for (final x in off)
          {
            'broadcast': x.name.isEmpty ? 'Broadcast ${x.index}' : x.name,
            'slot': x.slot.slot,
            'lang': x.slot.lang,
            'info': x.slot.programInfo,
          },
      ];
      String what(Map<String, String> m) => "${m['broadcast']} is switched off in Inclusia's profile: this film's ${slotWord(m['slot']!)} version"
          "${m['lang']!.isEmpty && m['info']!.isEmpty ? '' : ' (${[if (m['lang']!.isNotEmpty) m['lang'], if (m['info']!.isNotEmpty) m['info']].join(', ')})'}"
          ' will not go to Auracast headsets';
      out.add(_r(
          'names_off:${it.id}',
          CheckSection.sound,
          Msg('check.names_off.title', '${it.displayTitle}: a broadcast switched off', {'title': it.displayTitle}),
          CheckStatus.warn,
          Msg('check.names_off.detail', items.map(what).join('; '), {'items': items}),
          const Msg('check.names_off.fix',
              "Switch it on in Inclusia's profile (Profiles) if you want it; the player never switches on a broadcast the hall switched off.")));
    }
    return out;
  }

  /// 0.53.1 (P21, control-api.md "The hall's own pair"): what the hall's speakers play now (`status.line_out`, in the
  /// hub's own words) and whether Inclusia's `[line_out]` (`status.profile.line_out`) is this film's hall row
  /// ([PreShowInput.hallItemId]); WARN when it differs, with why: a film plays, Inclusia refused it (show mode's rule,
  /// ...), not brought yet, or changed by hand since it was brought. INFO when the show leaves the line out alone, the
  /// film has no hall version yet, or the hub does not report its profile's section. No row without a line out.
  CheckResult? _hallLine(PreShowInput i) {
    final k = i.kit;
    final hub = k?.hub;
    final lo = hub?.lineOut;
    if (k == null || !k.configured || !k.online || hub == null || lo == null || !lo.present) return null;
    const id = 'hall_line', title = Msg('check.hall_line.title', "The hall's speakers (Inclusia's line out)");
    final plays = lo.words;
    final line = lo.toJson();
    CheckResult info(String code, String en, [Map<String, Object?> a = const {}]) =>
        _r(id, CheckSection.sound, title, CheckStatus.info, Msg(code, '$plays $en', {'plays': plays, 'line': line, ...a}));
    final by = kitProfileHandsOffBy(i.show, rehearsal: i.rehearsal);
    if (by != null) return info('check.hall_line.hands_off', "This show does not write Inclusia's profile: the line out stays as Inclusia has it.", {'by': by});
    final s = hallLineOf(i.show);
    if (!s.follow) return info('check.hall_line.not_follow', 'The show leaves the line out as Inclusia has it (Settings, Inclusia).');
    final films = [for (final it in i.show.items) if (!it.isIntermission) it];
    final item = films.where((it) => it.id == i.hallItemId).firstOrNull ?? films.firstOrNull;
    if (item == null) return info('check.hall_line.no_film', 'No film in the show.');
    final names = filmNamesOf(item, show: i.show);
    final want = hallLineOutFor(names, s);
    // 0.54.0 (P24): the hall's own pair said plainly
    final pair = hallPairWords(names);
    final other = hallPairOther(names);
    final ta = {
      'title': item.displayTitle,
      if (pair != null) 'pair': true,
      if (names.monoOriginal == true) 'mono_original': true,
      'hall_name': ?other,
    };
    if (want == null) {
      return info('check.hall_line.no_version', '${item.displayTitle} names no hall version yet (Sound and languages): the line out stays.', ta);
    }
    final got = hub.profile.lineOut;
    final wa = {...ta, 'want': want.toJson()};
    if (got == null) {
      return info('check.hall_line.not_reported',
          "${item.displayTitle}'s hall row: ${lineOutText(want)}. Inclusia does not report its profile's line out (an older firmware): not read back.", wa);
    }
    if (want.playsSame(got)) {
      return _r(id, CheckSection.sound, title, CheckStatus.pass,
          Msg('check.hall_line.ok', "$plays ${item.displayTitle}'s hall row${pair == null ? '' : ' ($pair)'}.", {'plays': plays, 'line': line, ...wa}));
    }
    final done = i.names[item.id];
    final r = done?.result;
    final (why, whyEn) = i.filmPlaying
        ? ('film', 'a film plays: the hall row goes between films')
        : r == null
            ? (hub.showMode ? 'show_mode' : 'not_yet', hub.showMode
                ? 'Inclusia is in show mode: it takes the hall row between films, when nothing plays'
                : 'not brought yet: it goes when the film is loaded and nothing plays')
            : r.kind == NamesResultKind.notApplied
                ? ('refused', 'not brought at ${AthensTime(done!.at).hms}: ${r.why?.en ?? '?'}')
                : ('hand', 'brought at ${AthensTime(done!.at).hms}, changed by hand since (Profiles or the touchscreen)');
    return _r(
        id,
        CheckSection.sound,
        title,
        CheckStatus.warn,
        Msg('check.hall_line.differs', "$plays ${item.displayTitle}'s hall row is ${lineOutText(want)}: $whyEn.", {
          'plays': plays,
          'line': line,
          ...wa,
          'profile': got.toJson(),
          'why': why,
          if (done != null) 'at': done.at.toIso8601String(),
          if (r?.why != null) 'reason': r!.why!.toJson(),
        }),
        const Msg('check.hall_line.fix',
            "Nothing to do between films: the player brings the hall row when nothing plays. A hand edit stays until the next film; to undo it now, load the film again when nothing plays."));
  }

  // ---- the USB layout and the phone-only streams (P11q, ADR-0019) -----------------------------------

  /// A film's USB layout as its record has it: `pairs` when a broadcast takes two channels, else mono
  /// (`mono8` on the 8-channel card); null = a film that plays one track on every broadcast.
  static String? _filmLayout(ShowItem it, int channels) {
    final rec = FilmTracksRecord.of(it);
    if (rec == null || (!rec.isMaster && !rec.playsLive)) return null;
    if (rec.playsLive) return rec.live!.usbLayout;
    final usb = [for (final b in rec.broadcasts) if (b['usb'] is List) (b['usb'] as List).length];
    if (usb.isEmpty) return null;
    return usb.any((n) => n == 2) ? 'pairs' : (channels == 16 ? 'mono16' : (channels == 8 ? 'mono8' : 'mono4'));
  }

  /// Inclusia's live routes as a layout: `pairs` (broadcast N on USB 2N-1 + 2N mixed), mono (broadcast N
  /// on USB N), or `custom`; null without the hub's profile.
  static String? hubLayout(HubStatus hub) {
    final pj = hub.profileJson;
    if (pj == null) return null;
    final p = profileFromStatus(pj);
    final on = [for (final (n, b) in p.broadcasts.indexed) if (b.enabled) (n, b)];
    if (on.isEmpty) return null;
    // 0.54.0 (P24): the 16-channel layouts with the hall's own pair (broadcast 1 on the pair, or on USB 3)
    final sixteen = sixteenLayoutOf(p);
    if (isHallLayout(sixteen)) return sixteen;
    if (on.every((x) => x.$2.mix && {x.$2.usbChannel, x.$2.mixWith}.containsAll({2 * x.$1, 2 * x.$1 + 1}))) return 'pairs';
    if (on.every((x) => !x.$2.mix && x.$2.usbChannel == x.$1)) {
      return p.inputChannels == 16 ? 'mono16' : (p.inputChannels == 8 ? 'mono8' : 'mono4');
    }
    return 'custom';
  }

  /// The films' USB layout (pairs, mono8) against Inclusia's routes: a film made for four stereo pairs
  /// on a hub that routes eight mono versions (or the other way round) puts the wrong sound on some
  /// broadcasts. Null when no film carries its own versions or no hub is known.
  /// 0.54.0 (P24): the Profiles button that routes [layout] (English; the app has the Greek).
  static String hallLayoutButton(String layout) => switch (layout) {
        'hall16' => 'Hall pair, shared',
        'hall16c' => 'Hall pair with a copy',
        _ => 'Mono 16 layout',
      };

  CheckResult? _layout(PreShowInput i) {
    final k = i.kit;
    final hub = k?.hub;
    if (k == null || !k.configured || !k.online || hub == null) return null;
    final channels = i.show.audio.channels;
    final films = <(ShowItem, String)>[
      for (final it in i.show.items)
        if (!it.isIntermission && _filmLayout(it, channels) != null) (it, _filmLayout(it, channels)!),
    ];
    if (films.isEmpty) return null;
    final hl = hubLayout(hub);
    if (hl == null) return null;
    const id = 'usb_layout', title = Msg('check.usb_layout.title', "Inclusia's routes fit the films' USB layout");
    final wrong = [for (final (it, l) in films) if (l != hl) (it, l)];
    final args = {'hub': hl, 'show': usbLayoutOf(i.show), 'films': [for (final (it, l) in films) {'title': it.displayTitle, 'layout': l}]};
    if (wrong.isEmpty) {
      return _r(id, CheckSection.sound, title, CheckStatus.pass,
          Msg('check.usb_layout.ok', '${layoutWords(hl)}: ${films.length} film(s)', args));
    }
    final list = [for (final (it, l) in wrong) '${it.displayTitle} (${layoutWords(l)})'].join(', ');
    // 0.54.0 (P24, 2026-11-09): the 16-channel card's layouts, the hall's own pair among them. Inclusia never
    // takes a broadcast's route in show mode (control-api.md "The plan rule in show mode"), so the layout goes into its
    // profile before show mode and stays all day: in show mode with another layout the check says so and what to do.
    if (channels == 16) {
      final want = usbLayoutOf(i.show);
      final inShow = hub.showMode;
      return _r(
          id,
          CheckSection.sound,
          title,
          CheckStatus.warn,
          Msg(
              inShow ? 'check.usb_layout.show_mode' : 'check.usb_layout.differs16',
              inShow
                  ? "Inclusia is in show mode with ${hl == 'custom' ? 'routes of its own' : layoutWords(hl)}; $list: some broadcasts "
                      "would carry another version, and show mode keeps the routes"
                  : "Inclusia routes ${hl == 'custom' ? 'its own way' : layoutWords(hl)}; $list: some broadcasts would carry another version",
              {...args, 'wrong': [for (final (it, l) in wrong) {'title': it.displayTitle, 'layout': l}], 'want': want, 'show_mode': inShow}),
          Msg(
              inShow ? 'check.usb_layout.show_mode_fix' : 'check.usb_layout.fix16',
              inShow
                  ? "Between films: leave show mode (Inclusia panel), let the player bring the layout (or Profiles > ${hallLayoutButton(want)}), "
                      "then show mode again. Or choose the layout Inclusia has: Settings > Inclusia > The hall's line out."
                  : "Nothing to do outside show mode: the player brings the layout with the next film's names between films "
                      "(or Profiles > ${hallLayoutButton(want)}). Then confirm the films made for another layout again in Sound and languages.",
              {'want': want, 'button': hallLayoutButton(want)}));
    }
    return _r(
        id,
        CheckSection.sound,
        title,
        CheckStatus.warn,
        Msg('check.usb_layout.differs', "Inclusia routes ${hl == 'custom' ? 'its own way' : layoutWords(hl)}; $list: some broadcasts would carry another version",
            {...args, 'wrong': [for (final (it, l) in wrong) {'title': it.displayTitle, 'layout': l}]}),
        const Msg('check.usb_layout.fix',
            "Make the layouts the same: Profiles > Mono 8 layout (eight mono versions) or the 8-channel default (stereo pairs) on Inclusia, "
                "and the show's USB layout in Sound and languages; then confirm each film's versions again."));
  }

  /// 0.56.0: the spoken subtitles made by the laptop, one row per film the feature prepared (none while it is off):
  /// ready (lines, characters, voices), being made, or why not. Never more than a warning: without its spoken version
  /// the film plays as before.
  List<CheckResult> _spoken(PreShowInput i) {
    final all = SpokenVersions.instance.statuses;
    if (all.isEmpty) return const [];
    final out = <CheckResult>[];
    for (final it in i.show.items) {
      final s = all[it.id];
      if (s == null) continue;
      final t = Msg('check.spoken.title', 'Spoken subtitles: ${it.displayTitle}', {'title': it.displayTitle});
      final v = s.version;
      if (v != null) {
        final voices = [for (final x in v.track.voices) voiceWords(v.track.provider, x)].join(', ');
        // 0.56.1: when the voice reads (the reading delay, and where it came from)
        final d = v.track.delay;
        out.add(_r('spoken:${it.id}', CheckSection.films, t, CheckStatus.pass,
            Msg('check.spoken.ready',
                'ready: ${v.name} on USB ${v.place.usb} (phones only), ${v.track.lines} lines, ${v.track.characters} characters, voices $voices'
                    '${d.source.isEmpty ? '' : '; ${readingDelayWords(d)}'}',
                {
                  'name': v.name, 'usb': v.place.usb, 'lines': v.track.lines, 'chars': v.track.characters, 'voices': voices, //
                  'delay': d.delayS.toStringAsFixed(2), 'delay_source': d.source, 'delay_why': d.why ?? '',
                })));
      } else if (s.progress != null) {
        final pct = (s.progress! * 100).round();
        out.add(_r('spoken:${it.id}', CheckSection.films, t, CheckStatus.info,
            Msg('check.spoken.working', 'being made ($pct %); never while a film plays', {'pct': pct})));
      } else if (!File(i.show.resolve(it.film)).existsSync()) {
        // 0.56.5 (F19, our card of 2026-11-18): a missing film points at the film's own row, not at Settings
        out.add(_r('spoken:${it.id}', CheckSection.films, t, CheckStatus.warn,
            Msg('check.spoken.film_missing', 'not made: the film is not found (see "${it.displayTitle}: the file")', {'title': it.displayTitle}),
            Msg('check.spoken.film_missing_fix', 'Find the film first ("${it.displayTitle}: the file"); its spoken version is made when it is there.',
                {'title': it.displayTitle})));
      } else {
        final why = s.why ?? '';
        out.add(_r('spoken:${it.id}', CheckSection.films, t, CheckStatus.warn,
            Msg('check.spoken.not_ready', 'not ready: ${spokenWhyWords(why)}; the film plays without it', {'why': why}),
            const Msg('check.spoken.fix', 'See Settings, Spoken subtitles.')));
      }
    }
    return out;
  }

  /// The films' phone-only versions (ADR-0019) reach the phones: the show plays eight mono versions,
  /// Inclusia's profile has room for them and sends its phone streams (multicast), and its firmware
  /// sends phone-only streams. Null when no film has phone-only versions and the show is not mono8.
  CheckResult? _phoneStreams(PreShowInput i) {
    final films = [
      for (final it in i.show.items)
        if (!it.isIntermission && (FilmTracksRecord.played(it)?.broadcasts.any((b) => b['auracast'] == false) ?? false)) it,
    ];
    // P11w: mono16 (the 16-channel card) carries twelve phone-only versions
    final layout = usbLayoutOf(i.show);
    final mono8 = hasPhonePlaces(layout);
    final room = layoutPlaces(layout).phones;
    if (films.isEmpty && !mono8) return null;
    const id = 'phone_streams', title = Msg('check.phone_streams.title', 'Phone-only versions reach the phones');
    final names = [for (final it in films) it.displayTitle];
    final args = <String, Object?>{'films': names};
    const layoutFix = Msg('check.phone_streams.layout_fix',
        "Sound and languages > USB layout: eight mono versions (4 Auracast + 4 phones only), then confirm the films' versions again.");
    if (!mono8) {
      return _r(id, CheckSection.sound, title, CheckStatus.warn,
          Msg('check.phone_streams.not_mono8', "${names.join(', ')}: phone-only versions, but the show plays four stereo pairs: they are not sent", args),
          layoutFix);
    }
    // P11w (ADR-0025): a film that sends more phone streams than Inclusia encodes itself needs the laptop
    // encoder, else its versions after the eighth stream are not sent
    final most = [
      for (final it in films)
        (it, 4 + (FilmTracksRecord.played(it)?.broadcasts.where((b) => b['auracast'] == false).length ?? 0)),
    ].where((x) => x.$2 > hubEncodeMost).toList();
    // 0.40.0 (P12g): automatic with the patched mpv: the encoder turns itself on when Inclusia is short
    final auto = laptopEncoderModeOf(i.show) == LaptopEncoderMode.auto && i.mpv != null && mpvHasPcmTap(i.mpv!.path);
    // 0.46.3 (P12t): the encoder card carries up to 16 phone streams (the hub reports it up with 16 channels): no K limit
    final card = (i.kit?.online ?? false) && (i.kit?.hub?.encoderCardPlan ?? false);
    if (most.isNotEmpty && !laptopEncoderOn(i.show) && !auto && !card) {
      final list = [for (final (it, n) in most) {'title': it.displayTitle, 'streams': n}];
      return _r(
          id,
          CheckSection.sound,
          title,
          CheckStatus.warn,
          Msg(
              'check.phone_streams.over_hub',
              '${[for (final (it, n) in most) '${it.displayTitle} ($n phone streams)'].join(', ')}: Inclusia encodes at most $hubEncodeMost itself '
                  'and the laptop encoder is off: the versions after the eighth stream are not sent',
              {...args, 'over': list, 'most': hubEncodeMost}),
          const Msg('check.phone_streams.over_hub_fix', 'Settings > Inclusia: turn on "The laptop encodes the phone streams the hub cannot".'));
    }
    final k = i.kit;
    final hub = k?.hub;
    if (k == null || !k.configured || !k.online || hub == null || hub.profileJson == null) {
      // 0.56.5 (F18): not checked now, and why (the old words read as if it had been checked)
      return _r(id, CheckSection.sound, title, CheckStatus.info,
          Msg('check.phone_streams.no_hub', 'not checked: Inclusia not found${names.isEmpty ? '' : ' (${names.join(', ')})'}', args));
    }
    final p = profileFromStatus(hub.profileJson);
    const profileFix = Msg('check.phone_streams.profile_fix',
        'Profiles > Mono 8 layout on Inclusia (the broadcasts on USB 1..4, the phone-only streams on USB 5..8), with the phone streams on '
            '(multicast); save and apply it between films.');
    if (p.inputChannels < 8) {
      return _r(id, CheckSection.sound, title, CheckStatus.warn,
          Msg('check.phone_streams.four', "Inclusia's profile is for the 4-channel card: no USB channel is left for phone-only streams", args), profileFix);
    }
    if (!p.multicast.enabled) {
      return _r(id, CheckSection.sound, title, CheckStatus.warn,
          Msg('check.phone_streams.no_multicast', "Inclusia's phone streams are off in its profile (multicast): no phone hears any version", args),
          profileFix);
    }
    final streams = hub.phoneStreams;
    if (streams == null) {
      // absent = none in use, or a firmware before ADR-0019 (it never reports them)
      final inUse = p.anyPhoneInUse;
      return _r(
          id,
          CheckSection.sound,
          title,
          inUse ? CheckStatus.warn : CheckStatus.info,
          inUse
              ? Msg('check.phone_streams.old_firmware', "this Inclusia's firmware does not send phone-only streams yet", args)
              : Msg('check.phone_streams.none_yet', 'none switched on yet: the first film with phone-only versions switches them on', args),
          const Msg('check.phone_streams.firmware_fix', 'Ask for the Inclusia firmware with phone-only streams (ADR-0019, the bench) before the show.'));
    }
    final on = [for (final s in streams) if (s.enabled) s];
    final waiting = [for (final s in on) if (s.air == 'waiting') s];
    args['streams'] = [for (final s in on) {'index': s.index, 'name': s.name, 'air': s.air, 'copies': s.copies}];
    if (waiting.isNotEmpty) {
      return _r(
          id,
          CheckSection.sound,
          title,
          CheckStatus.warn,
          Msg('check.phone_streams.waiting',
              '${waiting.map((s) => s.name).join(', ')}: not sent to the phones now (Ethernet, multicast, or a firmware that does not send them yet)', args),
          const Msg('check.phone_streams.waiting_fix', "Look at the Inclusia panel's phone-only streams and the operator app (K)."));
    }
    return _r(id, CheckSection.sound, title, CheckStatus.pass,
        Msg('check.phone_streams.ok',
            on.isEmpty
                ? 'room for $room on USB ${i.show.audio.channels - room + 1}..${i.show.audio.channels}; none on now'
                : on.map((s) => '${s.name} (${s.air == 'on_air' ? 'on air' : s.air}, ${s.copies} phones)').join(', '),
            {...args, 'room': room, 'first': i.show.audio.channels - room + 1}));
  }

  // ---- cues (P4) ------------------------------------------------------------------------------

  /// What the show's cues will do, and what they cannot: cues of a kind this player does not fire,
  /// targets given by name (a name server is needed at the venue). Nothing is sent.
  List<CheckResult> _cues(PreShowInput i) {
    final s = i.show;
    final all = [for (final it in s.items) ...it.cues];
    if (all.isEmpty) return const [];
    final osc = all.where((c) => c.osc != null).length;
    final prompts = all.where((c) => c.prompt != null).length;
    final used = {for (final c in all) if (c.osc != null) c.osc!.target};
    String plural(int n, String w) => '$n $w${n == 1 ? '' : 's'}';
    final to = [for (final t in used) '$t (${s.cueTargets[t]?.address}:${s.cueTargets[t]?.port})'];
    final out = [
      _r(
          'cues',
          CheckSection.films,
          const Msg('check.cues.title', 'The cues'),
          CheckStatus.info,
          Msg('check.cues.summary',
              '${plural(osc, 'OSC message')}${to.isEmpty ? '' : ' to ${to.join(', ')}'}, ${plural(prompts, 'prompt')} for the operator',
              {'osc': osc, 'targets': to, 'prompts': prompts})),
    ];
    final other = <String, int>{};
    for (final c in all) {
      if (!c.supported) other[c.kind] = (other[c.kind] ?? 0) + 1;
    }
    if (other.isNotEmpty) {
      out.add(_r(
          'cues:unsupported',
          CheckSection.films,
          const Msg('check.cues_unsupported.title', 'Every cue can be fired'),
          CheckStatus.warn,
          Msg('check.cues_unsupported.detail',
              '${[for (final e in other.entries) '${plural(e.value, 'cue')} of the kind "${e.key}"'].join(', ')} stay in the show '
                  'file, but this player does not fire them',
              {'kinds': [...other.keys], 'counts': [...other.values]}),
          const Msg('check.cues_unsupported.fix', 'Fire them by hand, or make them OSC cues or prompts (docs/show-player.md "Cues").')));
    }
    final named = [for (final t in used) if (InternetAddress.tryParse(s.cueTargets[t]?.address ?? '') == null) t];
    if (named.isNotEmpty) {
      out.add(_r(
          'cues:names',
          CheckSection.films,
          const Msg('check.cues_names.title', 'The cue targets are IP addresses'),
          CheckStatus.warn,
          Msg('check.cues_names.detail', '${named.join(', ')}: given by name, which must resolve on the venue network when the cue fires',
              {'names': named}),
          const Msg('check.cues_names.fix', 'Write the desk\'s IP address in cue_targets (e.g. "192.168.1.50").')));
    }
    return out;
  }

  // ---- laptop ---------------------------------------------------------------------------------

  Future<List<CheckResult>> _laptop(PreShowInput i) async {
    final sleep = await system.power(PowerKey.sleep);
    final hib = await system.power(PowerKey.hibernate);
    final disp = await system.power(PowerKey.displayOff);
    final lid = await system.hasLid() == false ? null : await system.power(PowerKey.lid);
    final usb = await system.power(PowerKey.usbSuspend);
    final disk = await system.power(PowerKey.diskIdle);
    return [
      _powerPlan(await system.powerPlans()),
      _sleep(sleep, hib),
      _displayOff(disp),
      _lid(lid),
      _usbSuspend(usb),
      // 0.57.3 (Q3): only where Windows shows the setting
      if (disk != null) _diskIdle(disk),
      await _screensaver(),
      await _notifications(),
      await _activeHours(i),
      await _pendingRestart(),
      _timeZone(i),
      _clock(i),
    ];
  }

  static String _mins(int secs) => secs % 60 == 0 ? '${secs ~/ 60} min' : '$secs s';

  static const _powerUnreadable = Msg('check.power.unreadable', 'the power plan could not be read');

  /// 0.12.0, bench round 4 (measurements/soundfix-2026-10-02.md): High performance (or Ultimate
  /// Performance) active, else a warning with a button that switches to it (checks/power_plan.dart);
  /// a laptop without those plans gets the power mode at Best performance as the next best thing.
  CheckResult _powerPlan(PowerPlans? p) {
    const id = 'power_plan', title = Msg('check.power_plan.title', 'Power plan: High performance');
    const fixHand = Msg('check.power_plan.fix',
        'Click "Switch" on this line (no administrator rights needed), or Control Panel > Hardware and Sound > Power Options > '
            'High performance ("Show additional plans"). Then run the checks again: sleep, the screen and USB suspend '
            'are set per plan.');
    if (p == null) return _r(id, CheckSection.laptop, title, CheckStatus.warn, _powerUnreadable, fixHand);
    final name = PowerPlanIds.nameOf(p.active) ?? p.activeName ?? p.active;
    final args = {'plan': name, 'guid': p.active};
    if (PowerPlanIds.good.contains(p.active)) {
      return _r(id, CheckSection.laptop, title, CheckStatus.pass, Msg('check.power_plan.ok', '$name is active', args));
    }
    final target = p.highPerformance ? PowerPlanIds.highPerformance : (p.ultimate ? PowerPlanIds.ultimate : null);
    if (target == null) {
      return _r(
          id,
          CheckSection.laptop,
          title,
          CheckStatus.warn,
          Msg('check.power_plan.missing',
              '$name is active, and this laptop has no High performance plan (common on Modern Standby laptops)', args),
          const Msg('check.power_plan.missing_fix',
              'Keep the laptop on mains and set the power mode to Best performance (click the battery icon in the taskbar, or '
                  'Settings > System > Power & sleep > Power mode). The bench measured High performance only. In a Command '
                  'Prompt, powercfg -duplicatescheme 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c may bring the plan back (some laptops '
                  'refuse it); then run the checks again.'));
    }
    return CheckResult.of(
      id: id,
      section: CheckSection.laptop,
      title: title,
      status: CheckStatus.warn,
      detail: Msg(
          'check.power_plan.other',
          '$name is active: on Balanced Windows left up to 14 % of the USB audio slots to Inclusia empty while the laptop was '
              'busy (Inclusia fills them in, but the sound is better without); High performance left none',
          args),
      fix: fixHand,
      fixAction: powerPlanAction(target),
    );
  }

  CheckResult _sleep(PowerSetting? s, PowerSetting? h) {

    const id = 'sleep', title = Msg('check.sleep.title', 'Sleep and hibernate: never');
    const fix = Msg('check.sleep.fix',
        'Settings > System > Power & sleep > Sleep: "When plugged in, PC goes to sleep after" Never '
            '(and "On battery power" Never). Hibernate: Control Panel > Power Options > Change plan settings > '
            'Change advanced power settings > Sleep > Hibernate after: Never.');
    if (s == null) return _r(id, CheckSection.laptop, title, CheckStatus.warn, _powerUnreadable, fix);
    final sleepS = s.ac != 0 ? s.ac : null;
    final hibS = h != null && h.ac != 0 ? h.ac : null;
    final probs = <String>[
      if (sleepS != null) 'the laptop sleeps after ${_mins(sleepS)} on mains',
      if (hibS != null) 'it hibernates after ${_mins(hibS)} on mains',
    ];
    if (probs.isNotEmpty) {
      return _r(id, CheckSection.laptop, title, CheckStatus.fail,
          Msg('check.sleep.mains', probs.join('; '), {'sleep_s': sleepS, 'hibernate_s': hibS}), fix);
    }
    if (s.dc != 0 || (h != null && h.dc != 0)) {
      final secs = s.dc != 0 ? s.dc : h!.dc;
      return _r(id, CheckSection.laptop, title, CheckStatus.warn,
          Msg('check.sleep.battery', 'never on mains, but on battery it sleeps after ${_mins(secs)} (a pulled plug)', {'s': secs}),
          fix);
    }
    return _r(id, CheckSection.laptop, title, CheckStatus.pass, const Msg('check.sleep.never', 'never, on mains and on battery'));
  }

  CheckResult _displayOff(PowerSetting? s) {
    const id = 'display_off', title = Msg('check.display_off.title', 'Screens never turn off');
    const fix = Msg('check.display_off.fix',
        'Settings > System > Power & sleep > Screen: "When plugged in, turn off after" Never (and "On battery '
            'power" Never).');
    if (s == null) return _r(id, CheckSection.laptop, title, CheckStatus.warn, _powerUnreadable, fix);
    if (s.ac != 0) {
      return _r(
          id,
          CheckSection.laptop,
          title,
          CheckStatus.fail,
          Msg('check.display_off.mains', 'the screens, the projector too, turn off after ${_mins(s.ac)} without a key press',
              {'s': s.ac}),
          fix);
    }
    if (s.dc != 0) {
      return _r(id, CheckSection.laptop, title, CheckStatus.warn,
          Msg('check.display_off.battery', 'never on mains, after ${_mins(s.dc)} on battery', {'s': s.dc}), fix);
    }
    return _r(id, CheckSection.laptop, title, CheckStatus.pass, const Msg('check.display_off.never', 'never'));
  }

  CheckResult _lid(PowerSetting? s) {
    const id = 'lid', title = Msg('check.lid.title', 'Closing the lid does nothing');
    const fix = Msg('check.lid.fix',
        'Control Panel > Hardware and Sound > Power Options > "Choose what closing the lid does" > '
            'When I close the lid: Do nothing (Plugged in and On battery).');
    const actions = ['does nothing', 'sleeps the laptop', 'hibernates the laptop', 'shuts the laptop down'];
    if (s == null) {
      return _r(id, CheckSection.laptop, title, CheckStatus.info, const Msg('check.lid.none', 'no lid setting (a desktop PC)'));
    }
    String what(int v) => v < actions.length ? actions[v] : 'action $v';
    if (s.ac != 0) {
      return _r(id, CheckSection.laptop, title, CheckStatus.fail,
          Msg('check.lid.mains', 'closing the lid ${what(s.ac)} (on mains)', {'action': s.ac}), fix);
    }
    if (s.dc != 0) {
      return _r(id, CheckSection.laptop, title, CheckStatus.warn,
          Msg('check.lid.battery', 'nothing on mains; on battery closing it ${what(s.dc)}', {'action': s.dc}), fix);
    }
    return _r(id, CheckSection.laptop, title, CheckStatus.pass, const Msg('check.lid.nothing', 'does nothing'));
  }

  /// 0.57.3 (Q3): the projector now: its window full screen (when the show wants it on a projector display), and what
  /// PJLink answered last (power, the picture muted, the venue's input). Each problem has its fix ([projectorFixAction]
  /// strings); nothing when the projector has no control here or does not answer (projector_found says so).
  List<CheckResult> _projectorNow(PreShowInput i) {
    final out = <CheckResult>[];
    final full = i.projectorFullScreen;
    if (full != null && i.show.projector.fullscreen && !i.projectorOneScreen) {
      const title = Msg('check.projector_window.title', "The projector's picture is full screen");
      out.add(full
          ? _r('projector_window', CheckSection.projector, title, CheckStatus.pass, const Msg('check.projector_window.ok', 'full screen'))
          : _r('projector_window', CheckSection.projector, title, CheckStatus.warn,
              const Msg('check.projector_window.window', "the projector's picture is in a window, not full screen"),
              const Msg('check.projector_window.fix', 'Shift+F11 puts it back full screen (with a film loaded too).'))
              .withFixAction(projectorFullScreenAction));
    }
    final v = i.projectorView;
    if (v == null || !v.configured || !v.online) return out;
    final p = v.power;
    if (p != null) {
      const title = Msg('check.projector_power.title', 'The projector is on');
      out.add(switch (p) {
        ProjectorPower.on => _r('projector_power', CheckSection.projector, title, CheckStatus.pass, const Msg('check.projector_power.on', 'on')),
        ProjectorPower.warming =>
          _r('projector_power', CheckSection.projector, title, CheckStatus.info, const Msg('check.projector_power.warming', 'warming up')),
        ProjectorPower.cooling => _r('projector_power', CheckSection.projector, title, CheckStatus.warn,
            const Msg('check.projector_power.cooling', 'cooling down: it is being switched off'),
            const Msg('check.projector_power.fix', 'Switch it on (PJLink), or with its remote.')),
        ProjectorPower.off => _r('projector_power', CheckSection.projector, title, CheckStatus.warn,
                const Msg('check.projector_power.off', 'in standby'), const Msg('check.projector_power.fix', 'Switch it on (PJLink), or with its remote.'))
            .withFixAction(pjlinkPowerOnAction),
      });
    }
    if (p == ProjectorPower.on && v.avMute?.video == true) {
      const title = Msg('check.projector_mute.title', "The projector's picture is not muted");
      out.add(i.blackout
          ? _r('projector_mute', CheckSection.projector, title, CheckStatus.info,
              const Msg('check.projector_mute.blackout', 'muted for BLACKOUT (as wanted)'))
          : _r('projector_mute', CheckSection.projector, title, CheckStatus.warn,
                  const Msg('check.projector_mute.on', "the projector's picture is muted (AV mute or its shutter closed)"),
                  const Msg('check.projector_mute.fix', 'Open it (PJLink AV mute off), or with its remote.'))
              .withFixAction(pjlinkOpenAction));
    }
    final code = venueInputCode(i.show.projectorInput);
    final now = v.input?.code;
    if (p == ProjectorPower.on && code != null && now != null && now != code) {
      out.add(_r('projector_input', CheckSection.projector, const Msg('check.projector_input.title', "The projector shows the venue's input"),
              CheckStatus.warn,
              Msg('check.projector_input.other', 'it shows input $now (${PjlinkInput(now).label}), the venue uses $code (${PjlinkInput(code).label})',
                  {'now': now, 'want': code, 'now_label': PjlinkInput(now).label, 'want_label': PjlinkInput(code).label}),
              const Msg('check.projector_input.fix', 'Switch the input (PJLink); the player also sends it when a film is cued.'))
          .withFixAction(pjlinkInputAction(code)));
    }
    return out;
  }

  /// 0.57.3 (Q3, change M's check): a USB film drive that sleeps breaks the next film's sound at its start (2026-11-22
  /// 16:01:58 a trailer 369 ms, 17:50:50 Melody 4.1 s, after 22 and 30 minutes idle).
  CheckResult _diskIdle(PowerSetting s) {
    const id = 'disk_idle', title = Msg('check.disk_idle.title', 'Hard disks never turn off');
    const fix = Msg('check.disk_idle.fix',
        'Control Panel > Power Options > Change plan settings > Change advanced power settings > Hard disk > Turn off hard '
            'disk after: 0 (Never), plugged in and on battery.');
    if (s.ac == 0 && s.dc == 0) return _r(id, CheckSection.laptop, title, CheckStatus.pass, const Msg('check.disk_idle.never', 'never'));
    return _r(
        id,
        CheckSection.laptop,
        title,
        CheckStatus.warn,
        Msg(
            'check.disk_idle.on',
            'hard disks turn off after ${s.ac == 0 ? 'never' : _mins(s.ac)} on mains, ${s.dc == 0 ? 'never' : _mins(s.dc)} on battery: '
                "a USB film drive that sleeps breaks the next film's sound for up to 4 s at its start",
            {'ac': s.ac, 'dc': s.dc}),
        fix);
  }

  CheckResult _usbSuspend(PowerSetting? s) {
    const id = 'usb_suspend', title = Msg('check.usb_suspend.title', 'USB selective suspend off');
    const fix = Msg('check.usb_suspend.fix',
        'Control Panel > Power Options > Change plan settings > Change advanced power settings > USB settings > '
            'USB selective suspend setting: Disabled (Plugged in and On battery).');
    if (s == null) {
      return _r(id, CheckSection.laptop, title, CheckStatus.info,
          const Msg('check.usb_suspend.not_shown', 'the setting is not shown on this laptop'));
    }
    if (s.ac != 0) {
      return _r(
          id,
          CheckSection.laptop,
          title,
          CheckStatus.warn,
          const Msg('check.usb_suspend.on',
              'on: Windows may put USB devices to sleep (sound card makers name it as a cause of drop-outs)'),
          fix);
    }
    return _r(id, CheckSection.laptop, title, CheckStatus.pass, const Msg('check.usb_suspend.off', 'off'));
  }

  Future<CheckResult> _screensaver() async {
    const id = 'screensaver', title = Msg('check.screensaver.title', 'Screen saver: none');
    const fix = Msg('check.screensaver.fix',
        'Settings > Personalization > Lock screen > Screen saver settings > Screen saver: (None). Keeping the '
            'display awake does not stop a screen saver.');
    final user = await system.registry(r'HKCU\Control Panel\Desktop') ?? const {};
    final policy = await system.registry(r'HKCU\Software\Policies\Microsoft\Windows\Control Panel\Desktop') ?? const {};
    String? v(String k) => policy[k] ?? user[k];
    final exe = v('SCRNSAVE.EXE') ?? '';
    final active = v('ScreenSaveActive') == '1' && exe.isNotEmpty;
    if (!active) return _r(id, CheckSection.laptop, title, CheckStatus.pass, const Msg('check.screensaver.none', 'none'));
    final name = exe.split(RegExp(r'[\\/]')).last;
    final t = int.tryParse(v('ScreenSaveTimeOut') ?? '');
    return _r(
        id,
        CheckSection.laptop,
        title,
        CheckStatus.fail,
        Msg('check.screensaver.on',
            'the screen saver $name starts${t == null ? '' : ' after ${_mins(t)}'} without a key press'
                '${policy.isNotEmpty ? ' (set by a policy: ask the laptop\'s administrator)' : ''}',
            {'name': name, 's': t, 'policy': policy.isNotEmpty}),
        fix);
  }

  Future<CheckResult> _notifications() async {
    const id = 'notifications', title = Msg('check.notifications.title', 'No notification pop-ups');
    const fix = Msg('check.notifications.fix',
        'Turn on Focus assist: Settings > System > Focus assist > Alarms only (or Win+A, Focus assist). Or turn '
            'notifications off: Settings > System > Notifications & actions. Keep the laptop screen the main display so '
            'anything that still pops up lands there, not on the projector.');
    final push = await system.registry(r'HKCU\Software\Microsoft\Windows\CurrentVersion\PushNotifications');
    if (push?['ToastEnabled'] == '0') {
      return _r(id, CheckSection.laptop, title, CheckStatus.pass, const Msg('check.notifications.off', 'notifications are turned off'));
    }
    final st = await system.notificationState();
    return switch (st) {
      NotificationState.presentationMode => _r(id, CheckSection.laptop, title, CheckStatus.pass,
          const Msg('check.notifications.presentation', 'presentation mode: Windows holds notifications')),
      NotificationState.quietTime => _r(id, CheckSection.laptop, title, CheckStatus.pass,
          const Msg('check.notifications.quiet', 'quiet time: Windows holds notifications')),
      null => _r(id, CheckSection.laptop, title, CheckStatus.warn,
          const Msg('check.notifications.unreadable', 'the notification state could not be read'), fix),
      _ => _r(
          id,
          CheckSection.laptop,
          title,
          CheckStatus.warn,
          const Msg('check.notifications.on',
              'notifications are on (Windows does not tell programs whether Focus assist is on: check it by hand)'),
          fix),
    };
  }

  /// Windows Update restarts outside the active hours (at most 18 h); the show's hours must be
  /// inside, or updates paused past the show.
  Future<CheckResult> _activeHours(PreShowInput i) async {
    const id = 'active_hours', title = Msg('check.active_hours.title', 'Windows Update: no restart during the show');
    final v = await system.registry(r'HKLM\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings') ?? const {};
    final DateTime from, to;
    if (i.starts.isEmpty) {
      from = i.now;
      to = i.now.add(const Duration(hours: 4));
    } else {
      final sorted = [...i.starts]..sort();
      from = sorted.first.subtract(Duration(minutes: i.show.schedule.armMin + 30));
      to = sorted.last.add(const Duration(hours: 3));
    }
    final a = AthensTime(from), b = AthensTime(to);
    final window = '${a.hm}-${b.hm}${i.starts.isEmpty ? ' (the next 4 hours: no timed starts)' : ''}';
    // The show's window, for every message below.
    final win = {'from': a.hm, 'to': b.hm, 'no_starts': i.starts.isEmpty};
    final pause = DateTime.tryParse(v['PauseUpdatesExpiryTime'] ?? '');
    if (pause != null && pause.isAfter(to)) {
      final p = AthensTime(pause);
      return _r(id, CheckSection.laptop, title, CheckStatus.pass,
          Msg('check.active_hours.paused', 'updates are paused until ${p.dateLabel}', {'until': '${p.date}', 'weekday': p.weekday}));
    }
    final s = int.tryParse(v['ActiveHoursStart'] ?? ''), e = int.tryParse(v['ActiveHoursEnd'] ?? '');
    final fix = Msg('check.active_hours.fix',
        'Settings > Update & Security > Windows Update > Change active hours: from ${a.hour} to '
            '${(b.hour + 1) % 24} (at most 18 hours), or "Pause updates for 7 days".',
        {'from_h': a.hour, 'to_h': (b.hour + 1) % 24});
    if (s == null || e == null) {
      return _r(id, CheckSection.laptop, title, CheckStatus.warn,
          Msg('check.active_hours.unreadable', 'the active hours could not be read; the show runs $window', win), fix);
    }
    bool inside(int h) => s <= e ? (h >= s && h < e) : (h >= s || h < e);
    var covered = true;
    for (var t = from; !t.isAfter(to); t = t.add(const Duration(minutes: 30))) {
      if (!inside(AthensTime(t).hour)) covered = false;
    }
    if (!inside(b.hour)) covered = false;
    final hours = '${s.toString().padLeft(2, '0')}:00-${e.toString().padLeft(2, '0')}:00';
    if (covered) {
      return _r(id, CheckSection.laptop, title, CheckStatus.pass,
          Msg('check.active_hours.covered', 'the active hours $hours cover the show ($window)', {'hours': hours, ...win}));
    }
    return _r(
        id,
        CheckSection.laptop,
        title,
        CheckStatus.warn,
        Msg('check.active_hours.outside',
            'the active hours are $hours; the show runs $window: Windows may restart for updates during it', {'hours': hours, ...win}),
        fix);
  }

  Future<CheckResult> _pendingRestart() async {
    const id = 'pending_restart', title = Msg('check.pending_restart.title', 'No restart pending');
    final wu = await system.registry(r'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired');
    final cbs = await system.registry(r'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending');
    if (wu == null && cbs == null) {
      return _r(id, CheckSection.laptop, title, CheckStatus.pass, const Msg('check.pending_restart.none', 'none'));
    }
    return _r(
        id,
        CheckSection.laptop,
        title,
        CheckStatus.fail,
        const Msg('check.pending_restart.pending', 'Windows waits for a restart to finish installing updates: it may restart by itself'),
        const Msg('check.pending_restart.fix',
            'Restart the laptop now, well before the show (Start > Power > Update and restart), then check again.'));
  }

  CheckResult _timeZone(PreShowInput i) {
    const id = 'time_zone', title = Msg('check.time_zone.title', 'The laptop is on Athens time');
    final athens = athensOffset(i.now), local = system.localOffset;
    String utc(Duration d) => 'UTC${d.isNegative ? '-' : '+'}${d.inHours.abs()}${d.inMinutes % 60 == 0 ? '' : ':${(d.inMinutes.abs() % 60).toString().padLeft(2, '0')}'}';
    if (local == athens) {
      return _r(id, CheckSection.laptop, title, CheckStatus.pass, Msg('check.time_zone.ok', utc(local), {'utc': utc(local)}));
    }
    return _r(
        id,
        CheckSection.laptop,
        title,
        CheckStatus.warn,
        Msg('check.time_zone.other',
            'the laptop is on ${utc(local)}, Athens is on ${utc(athens)}: the player uses Athens time anyway, other programs do not',
            {'local': utc(local), 'athens': utc(athens)}),
        const Msg('check.time_zone.fix',
            'Settings > Time & language > Date & time > Time zone: (UTC+02:00) Athens, Bucharest; "Adjust for daylight saving time '
                'automatically" on.'));
  }

  CheckResult _clock(PreShowInput i) {
    const id = 'clock', title = Msg('check.clock.title', 'The laptop clock is right (within 1 s)');
    final c = i.clock;
    if (c == null) {
      return _r(id, CheckSection.laptop, title, CheckStatus.info,
          const Msg('check.clock.not_yet', 'not checked yet (at start and every 30 min)'));
    }
    // The clock's own summary (with its codes, `clock.*`) is the detail's value.
    if (!c.warn) return _r(id, CheckSection.laptop, title, CheckStatus.pass, Msg('check.clock.ok', c.summary, {'summary': c.summaryMsg}));
    return _r(id, CheckSection.laptop, title, CheckStatus.warn, Msg('check.clock.warn', c.summary, {'summary': c.summaryMsg}),
        const Msg('check.clock.fix',
            'Settings > Time & language > Date & time > "Sync now" (needs the internet). The player never sets the clock: '
                'setting it from a program needs administrator rights.'));
  }

  // ---- projector ------------------------------------------------------------------------------

  /// 0.49.0 (P15, item 26a): the projector display by its EDID name: renumbered (info: the calm line), not connected
  /// (WARN), two identical (info: the number decides); nothing without `projector.screen_id`.
  CheckResult? _screenIdResult(ScreenChoice c) {
    const id = 'projector_screen', title = Msg('check.projector_screen.title', 'The projector display, by its name');
    final name = c.identity?.label ?? '';
    return switch (c.how) {
      ScreenHow.number => null,
      ScreenHow.matched => _r(id, CheckSection.projector, title, CheckStatus.pass,
          Msg('check.projector_screen.ok', '$name is display ${c.index}', {'name': name, 'n': c.index})),
      ScreenHow.renumbered => _r(id, CheckSection.projector, title, CheckStatus.info, c.note!),
      ScreenHow.several => _r(id, CheckSection.projector, title, CheckStatus.info,
          Msg('check.projector_screen.several', 'several displays are $name: display ${c.index} (the show file\'s number) is used',
              {'name': name, 'n': c.index})),
      ScreenHow.missing => _r(id, CheckSection.projector, title, CheckStatus.warn, c.warn!,
          const Msg('check.projector_screen.fix', 'Connect the projector (its HDMI cable), or choose the display again in Settings > Picture and projector.')),
    };
  }


  Future<List<CheckResult>> _projector(PreShowInput i, Map<int, MediaInfo> infos) async {
    const id = 'projector', title = Msg('check.projector.title', 'The projector: present, extended, not the main display');
    final p = i.show.projector;
    if (!p.fullscreen) {
      return [
        _r(id, CheckSection.projector, title, CheckStatus.info,
            const Msg('check.projector.windowed', 'windowed (rehearsal): mpv plays in a window on the laptop')),
      ];
    }
    final ds = await system.displays();
    if (ds.isEmpty) {
      return [_r(id, CheckSection.projector, title, CheckStatus.warn, const Msg('check.projector.unreadable', 'the displays could not be read'))];
    }
    const extend = Msg('check.projector.extend_fix', 'Connect the projector, then Win+P > Extend (never Duplicate).');
    if (ds.length == 1) {
      return [
        _r(id, CheckSection.projector, title, CheckStatus.fail,
            const Msg('check.projector.one_display', 'Windows has one display: the projector is not connected, or the screens are duplicated'),
            extend),
      ];
    }
    // 0.49.0 (P15, item 26a): the projector by its EDID name (projector.screen_id), wherever Windows numbered it
    final choice = chooseScreen(number: p.screen, identity: p.screenId, displays: ds);
    final pre = [?_screenIdResult(choice)];
    final n = choice.index;
    if (n == null) {
      return [
        ...pre,
        _r(
            id,
            CheckSection.projector,
            title,
            CheckStatus.warn,
            Msg('check.projector.no_screen', 'projector.screen is not set in the show file: mpv picks a display (${ds.length} connected)',
                {'count': ds.length}),
            const Msg('check.projector.no_screen_fix', 'Set "projector": {"screen": N} (0 = the first display) in the show file.')),
      ];
    }
    if (n >= ds.length) {
      return [
        ...pre,
        _r(
            id,
            CheckSection.projector,
            title,
            CheckStatus.fail,
            Msg('check.projector.out_of_range', 'the show file says display $n, Windows has ${ds.length} (0 to ${ds.length - 1})',
                {'n': n, 'count': ds.length}),
            Msg('check.projector.out_of_range_fix', '${extend.en} Or correct "projector.screen" in the show file.')),
      ];
    }
    final d = ds[n];
    final same = ds.where((x) => x != d && x.left == d.left && x.top == d.top && x.right == d.right && x.bottom == d.bottom);
    final out = <CheckResult>[...pre];
    if (same.isNotEmpty) {
      out.add(_r(id, CheckSection.projector, title, CheckStatus.fail,
          Msg('check.projector.duplicate', 'display $n shows the same picture as another one', {'n': n}), extend));
    } else if (d.primary) {
      out.add(_r(
          id,
          CheckSection.projector,
          title,
          CheckStatus.warn,
          Msg('check.projector.primary', 'display $n (the projector, ${d.mode}) is the main display: pop-ups and notifications land on it',
              {'n': n, 'mode': d.mode, ..._modeArgs(d)}),
          const Msg('check.projector.primary_fix',
              'Settings > System > Display: select the laptop screen and tick "Make this my main display".')));
    } else {
      out.add(_r(id, CheckSection.projector, title, CheckStatus.pass,
          Msg('check.projector.ok', 'display $n: ${d.mode}, extended', {'n': n, 'mode': d.mode, ..._modeArgs(d)})));
    }
    out.add(_refresh(i, d, n, infos));
    // 0.57.3 (Q3): the films are 1920x1080; the projector display at another size scales them
    final res = _resolution(d, n);
    if (res != null) out.add(res);
    final hdr = _windowsHdr(p.hdr, d, n);
    if (hdr != null) out.add(hdr);
    return out;
  }

  /// 0.39.0 (P12f): Windows' "Use HDR" on the projector's display must match the projector: on for an SDR projector
  /// (the default; our Epson EB-L530U) the desktop and mpv's SDR picture look washed out; off for one set
  /// HDR in the show file, mpv's HDR signal is lost. Null when Windows does not say.
  CheckResult? _windowsHdr(bool projectorHdr, DisplayInfo d, int n) {
    final on = d.hdr;
    if (on == null || on == projectorHdr) return null;
    const id = 'windows_hdr', title = Msg('check.windows_hdr.title', "Windows' HDR switch suits the projector");
    if (on) {
      return _r(id, CheckSection.projector, title, CheckStatus.warn,
          Msg('check.windows_hdr.on', 'Windows HDR is on for display $n, the projector is SDR: the picture looks washed out', {'n': n}),
          Msg('check.windows_hdr.on_fix',
              'Settings > System > Display: select display $n and turn "Use HDR" off (an HDR projector: set "hdr": true in the show file\'s projector).',
              {'n': n}));
    }
    return _r(id, CheckSection.projector, title, CheckStatus.warn,
        Msg('check.windows_hdr.off', 'the show file says an HDR projector, Windows HDR is off for display $n: HDR films reach it as SDR', {'n': n}),
        Msg('check.windows_hdr.off_fix', 'Settings > System > Display: select display $n and turn "Use HDR" on (or remove "hdr" from the projector).',
            {'n': n}));
  }

  /// The refresh rate must be a whole multiple of the film's frame rate (24 fps at 24 or 48 Hz, 25
  /// at 50 Hz), else judder. Whole-number rates from Windows: 23 means 23.976, 59 means 59.94.
  /// 0.57.3 (Q3): the projector display's size against the films' (1920x1080); null when it is not known.
  CheckResult? _resolution(DisplayInfo d, int n) {
    final w = d.modeWidth, h = d.modeHeight;
    if (w == null || h == null) return null;
    const id = 'resolution', title = Msg('check.resolution.title', "The projector display shows the films' size (1920x1080)");
    if (w == 1920 && h == 1080) {
      return _r(id, CheckSection.projector, title, CheckStatus.pass, Msg('check.resolution.ok', 'display $n: 1920x1080', {'n': n}));
    }
    return _r(
        id,
        CheckSection.projector,
        title,
        CheckStatus.warn,
        Msg('check.resolution.other', "display $n runs at ${w}x$h: the films (1920x1080) are scaled, a softer picture", {'n': n, 'w': w, 'h': h}),
        Msg('check.resolution.fix', 'Settings > System > Display > display $n > Display resolution: 1920 x 1080.', {'n': n}));
  }

  CheckResult _refresh(PreShowInput i, DisplayInfo d, int n, Map<int, MediaInfo> infos) {
    const id = 'refresh', title = Msg('check.refresh.title', "The projector's refresh rate suits the films");
    final hz = d.refreshHz;
    if (hz == null) {
      return _r(id, CheckSection.projector, title, CheckStatus.warn,
          Msg('check.refresh.unreadable', 'the refresh rate of display $n could not be read', {'n': n}));
    }
    final real = const {23: 23.976, 29: 29.97, 47: 47.952, 59: 59.94, 71: 71.928, 119: 119.88}[hz] ?? hz.toDouble();
    final bad = <String>[], badTitles = <String>[], badFps = <String>[];
    final fpsSeen = <String>{};
    for (var k = 0; k < i.show.items.length; k++) {
      final it = i.show.items[k];
      final fps = it.fps ?? infos[k]?.fps;
      if (fps == null || fps <= 0) continue;
      fpsSeen.add(_fps(fps));
      final ratio = real / fps;
      if (ratio.round() < 1 || (ratio - ratio.round()).abs() > 0.002 * ratio) {
        bad.add('${it.displayTitle} (${_fps(fps)} fps)');
        badTitles.add(it.displayTitle);
        badFps.add(_fps(fps));
      }
    }
    if (fpsSeen.isEmpty) {
      return _r(id, CheckSection.projector, title, CheckStatus.info,
          Msg('check.refresh.unknown_fps', 'display $n runs at $hz Hz; the films\' frame rates are not known yet', {'n': n, 'hz': hz}));
    }
    if (bad.isEmpty) {
      return _r(id, CheckSection.projector, title, CheckStatus.pass,
          Msg('check.refresh.ok', '$hz Hz suits every film (${fpsSeen.join(', ')} fps)', {'hz': hz, 'fps': [...fpsSeen]}));
    }
    // 0.57.3 (Q2): the player switches the display before each film when the display offers its rate
    if (displayRateOf(i.show) == DisplayRateMode.perFilm && i.show.projector.fullscreen) {
      return _r(
          id,
          CheckSection.projector,
          title,
          CheckStatus.info,
          Msg('check.refresh.per_film',
              'display $n runs at $hz Hz; before each film the player switches it to the film\'s rate (${badFps.join(', ')} fps) when the display offers it',
              {'n': n, 'hz': hz, 'fps': badFps}));
    }
    return _r(
        id,
        CheckSection.projector,
        title,
        CheckStatus.warn,
        Msg('check.refresh.judder', 'display $n runs at $hz Hz: ${bad.join(', ')} would judder (frames shown unevenly)',
            {'n': n, 'hz': hz, 'films': badTitles, 'fps': badFps}),
        Msg('check.refresh.fix',
            'Set display $n to a multiple of the film\'s rate (24 fps: 24 Hz; 25 fps: 50 Hz): Settings > System > Display > '
                'Advanced display settings > Display adapter properties > Monitor > Screen refresh rate. Never stretch or '
                'keystone the picture; the player changes nothing itself.',
            {'n': n}));
  }

  /// A display's mode as values (width, height, hz; null when unknown) for the operator's language.
  static Map<String, Object?> _modeArgs(DisplayInfo d) => {'w': d.modeWidth, 'h': d.modeHeight, 'hz': d.refreshHz};

  static String _fps(double f) => f == f.roundToDouble() ? f.toStringAsFixed(0) : f.toStringAsFixed(3);

  // ---- sound ----------------------------------------------------------------------------------

  /// 0.43.0 (P12l): the sound output: a show that chooses its output itself (`auto`) or plays to the hall only
  /// (`hall`) says where its sound goes now (pass with a hall device, fail without one), and, without Inclusia,
  /// warns that the phones and Auracast get nothing; the other outputs as before ([_hubCard]).
  Future<List<CheckResult>> _soundOutput(PreShowInput i) async {
    final a = i.show.audio;
    if (a.isAuto && a.output == AudioOutput.hub && a.device != null) {
      return [
        _r('sound_output', CheckSection.sound, const Msg('check.sound_output.title', 'Sound'), CheckStatus.pass,
            Msg('check.sound_output.hub', "Sound: ${a.deviceName ?? 'Inclusia'} (automatic: Inclusia's card is connected)",
                {'name': a.deviceName ?? 'Inclusia'})),
        await _hubCard(i),
        _soundRoutes(i),
      ];
    }
    // 0.49.0 (P15, item 33): a multichannel sound card: present with enough outputs, its routes; Inclusia not used
    if (a.isCard) {
      return [soundCardCheck(a.card, await system.audioEndpoints(), usbChannels: a.channels, layout: usbLayoutOf(i.show)), await _hubCard(i)];
    }
    if (!a.isHall) return [await _hubCard(i), if (a.output == AudioOutput.hub) _soundRoutes(i)];
    const title = Msg('check.sound_output.title', 'Sound');
    final why = a.isAuto ? 'automatic, no Inclusia' : 'the hall output only';
    final how = switch (a.hallHow) {
      'chosen' => 'the output chosen in Settings > Sound',
      'chosen_missing' => '"${a.hallOutput}" is not connected: Windows\' default output',
      'first' => 'the first output (Windows names no default)',
      _ => "Windows' default output",
    };
    final sound = a.device == null
        ? _r(
            'sound_output',
            CheckSection.sound,
            title,
            CheckStatus.fail,
            Msg('check.sound_output.none', "Sound: no sound device apart from Inclusia's card ($why): the films play without sound",
                {'auto': a.isAuto}),
            const Msg('check.sound_output.none_fix',
                "Connect the hall's sound (the laptop's headphone jack, HDMI to the projector or receiver, a USB sound card) or "
                    'Inclusia, then check again.'))
        : _r(
            'sound_output',
            CheckSection.sound,
            title,
            a.hallHow == 'chosen_missing' ? CheckStatus.warn : CheckStatus.pass,
            Msg(
                'check.sound_output.hall',
                "Sound: ${a.deviceName} (no Inclusia): $how, ${a.hallLayout}, shared; each film's own main sound "
                    '(a prepared master: its first version)',
                {'name': a.deviceName, 'how': a.hallHow, 'chosen': a.hallOutput, 'layout': a.hallLayout, 'auto': a.isAuto}),
            a.hallHow == 'chosen_missing'
                ? Msg('check.sound_output.missing_fix', 'Connect "${a.hallOutput}", or choose another output in Settings > Sound > Hall output.',
                    {'chosen': a.hallOutput})
                : null);
    final hub = _r(
        'hub_card',
        CheckSection.sound,
        const Msg('check.hub_card.title', "Inclusia's USB sound card is connected"),
        CheckStatus.warn,
        a.isAuto
            ? const Msg('check.hub_card.auto_absent',
                'Inclusia is not connected: the phones and Auracast get nothing; the hall hears the film')
            : const Msg('check.hub_card.hall_only', 'the show plays to the hall only: the phones and Auracast get nothing'),
        a.isAuto
            ? const Msg('check.hub_card.auto_fix',
                "For the phones and Auracast, connect Inclusia's USB cable: the player switches to Inclusia by itself between films.")
            : const Msg('check.hub_card.hall_fix', 'For the phones and Auracast, choose "Automatic" in Settings > Sound, the Sound list.'));
    return [sound, hub, if (a.device != null) _soundRoutes(i)];
  }

  /// 0.45.0 (P12n): where each kind of sound goes (info): with Inclusia every sound through its card, as before;
  /// on the hall output the films, the music, the announcements, the sound check and the venue's level.
  CheckResult _soundRoutes(PreShowInput i) {
    final a = i.show.audio;
    const title = Msg('check.sound_routes.title', 'Where each sound goes');
    if (!a.isHall) {
      final g = i.show.hallGainDb;
      return _r(
          'sound_routes',
          CheckSection.sound,
          title,
          CheckStatus.pass,
          Msg(
              'check.sound_routes.hub',
              "every sound through Inclusia's card: the films (each version to its broadcast), the house and pre-show music on "
                  'every channel, the announcements (each broadcast in its language), the sound check by broadcast'
                  "${g != 0 ? "; the venue's level (${gainText(g)}) is for the hall output only, not applied" : ''}",
              {'gain': g == 0 ? null : gainText(g)}));
    }
    final n = a.deviceName ?? '?';
    final surround = hallLayoutCount(a.hallLayout) >= 6;
    final g = hallGainOf(i.show);
    return _r(
        'sound_routes',
        CheckSection.sound,
        title,
        CheckStatus.pass,
        Msg(
            'check.sound_routes.hall',
            "all to $n (${a.hallLayout}): the films (their main sound, mpv's downmix); the house, pre-show and slide music "
                "(${surround ? 'front left and right' : 'both sides'}); the announcements (the hall's language choice, "
                "${surround ? 'on the centre' : 'on both sides'}); the sound check and the sync test (the hall's speakers by name); "
                "the venue's level ${gainText(g)}${g > 0 ? ' with a limiter' : ''}",
            {'name': n, 'layout': a.hallLayout, 'surround': surround, 'gain': gainText(g), 'limited': g > 0}));
  }

  Future<CheckResult> _hubCard(PreShowInput i) async {
    const id = 'hub_card', title = Msg('check.hub_card.title', "Inclusia's USB sound card is connected");
    final a = i.show.audio;
    if (a.output == AudioOutput.none) {
      // 0.45.1 (P12o): not a thing to fix: the title does not say "is connected" (the video takes read it as one)
      return _r(id, CheckSection.sound, const Msg('check.hub_card.title_unused', "Inclusia's USB sound card (not used)"), CheckStatus.info,
          const Msg('check.hub_card.null_audio', 'audio "null" (rehearsal): no sound, so Inclusia\'s card is not needed; nothing to fix'));
    }
    if (a.isCard) {
      // 0.49.0 (item 33): never a thing to fix: the card plays the hall's outputs, the phones and Auracast need Inclusia
      return _r(id, CheckSection.sound, const Msg('check.hub_card.title_unused', "Inclusia's USB sound card (not used)"), CheckStatus.info,
          const Msg('check.hub_card.card', 'the show plays to a multichannel sound card: its outputs only; the phones and Auracast need Inclusia'));
    }
    final eps = await system.audioEndpoints();
    if (a.output == AudioOutput.laptop) {
      // 0.42.1: the laptop's own output (rehearsals, demos): never the kit, so never a show's sound.
      final e = a.device == null ? null : eps.where((x) => x.id.toLowerCase() == a.device!.toLowerCase()).firstOrNull;
      return _r(
          id,
          CheckSection.sound,
          title,
          CheckStatus.warn,
          e != null && e.active
              ? Msg('check.hub_card.laptop', "the sound plays on the laptop's ${e.name} (rehearsal): Inclusia and the audience get none",
                  {'name': e.name})
              : const Msg('check.hub_card.laptop_missing', "the show's laptop output is not connected: no sound (rehearsal)"),
          const Msg('check.hub_card.laptop_fix', "For the show, choose Inclusia's card in Settings > Sound, the Sound list."));
    }
    const fix = Msg('check.hub_card.fix',
        'Connect Inclusia to the laptop with its USB cable, on the same USB port as at the tech check (Inclusia '
            'keeps the card and port it first talked on until it restarts, ADR-0011).');
    if (a.device != null) {
      final e = eps.where((x) => x.id.toLowerCase() == a.device!.toLowerCase()).firstOrNull;
      if (e == null) {
        return _r(id, CheckSection.sound, title, CheckStatus.fail,
            Msg('check.hub_card.device_unknown', 'the audio.device of the show file (${a.device}) is not known to Windows', {'device': a.device}),
            fix);
      }
      if (!e.active) {
        return _r(id, CheckSection.sound, title, CheckStatus.fail,
            Msg('check.hub_card.device_disconnected', 'the audio.device of the show file (${a.device}) is not connected', {'device': a.device}),
            fix);
      }
      final c = hubCardOf(e);
      if (c == null) {
        return _r(id, CheckSection.sound, title, CheckStatus.warn,
            Msg('check.hub_card.not_hub', "audio.device is '${e.name}', not Inclusia's card", {'name': e.name}),
            const Msg('check.hub_card.not_hub_fix', 'Remove "device" from the show file\'s audio, so the player finds Inclusia by its USB ID.'));
      }
      if (c.card.channels != a.channels || c.card.wide) {
        return _r(
            id,
            CheckSection.sound,
            title,
            CheckStatus.fail,
            Msg('check.hub_card.wrong_card', "audio.device is the ${c.card.name}, the show needs ${a.channels} channels (${a.layout})",
                {'card': c.card.name, 'channels': a.channels, 'layout': a.layout}),
            fix);
      }
      return _r(id, CheckSection.sound, title, CheckStatus.pass,
          Msg('check.hub_card.ok_device', "${e.name}: the ${c.card.name} (by ${c.how})", {'name': e.name, 'card': c.card.name, ...hubHowArgs(c)}));
    }
    final h = findHubCard(eps, a.channels);
    if (h.endpoint == null) {
      // 0.43.0: a show for Inclusia only says how to play without it
      return _r(id, CheckSection.sound, title, CheckStatus.fail, h.problemMsg!,
          Msg('check.hub_card.fix_or_auto', '${fix.en} To play without Inclusia, choose "Automatic" in Settings > Sound, the Sound list: '
              "the film's own sound then goes to the laptop's sound output.", {'fix': fix}));
    }
    return _r(
        id,
        CheckSection.sound,
        title,
        CheckStatus.pass,
        Msg('check.hub_card.found', "${h.endpoint!.name} = the ${h.card!.name}, found by ${h.how}; the player plays to it",
            {'name': h.endpoint!.name, 'card': h.card!.name, ...h.howArgs}));
  }

  // ---- the hall (0.32.0, P11x, ADR-0027 point 1) ------------------------------------------------

  /// The venue the show names: in this laptop's library (what it gave the show), the Inclusia profile
  /// it expects, and its lights and sound outputs, which no test has checked in this hall yet (their
  /// engines come in later rounds). Nothing for a show without a venue.
  List<CheckResult> _hall(PreShowInput i) {
    final sv = i.show.venue;
    if (sv == null) return const [];
    const id = 'venue', title = Msg('check.venue.title', 'The venue');
    final v = sv.venue;
    if (v == null) {
      return [
        _r(id, CheckSection.hall, title, CheckStatus.warn,
            Msg('check.venue.missing', 'the show names the venue "${sv.id}", which this laptop does not have: the hall settings are the show '
                    "file's own",
                {'id': sv.id}),
            const Msg('check.venue.missing_fix', "Settings > Halls: import the venue's file (Import), or choose another venue for this show.")),
      ];
    }
    final out = <CheckResult>[
      _r(
          id,
          CheckSection.hall,
          title,
          CheckStatus.pass,
          Msg(
              'check.venue.ok',
              '${v.name}${sv.fromVenue.isEmpty ? ': the show file sets everything itself' : ': ${sv.fromVenue.join(', ')} from the venue'}'
                  '${v.measured.isEmpty ? '' : '; measured ${[for (final e in v.measured.entries) '${e.key} ${e.value}'].join(', ')}'}',
              {'name': v.name, 'from': sv.fromVenue, 'measured': v.measured})),
    ];
    final want = v.hubProfile;
    final k = i.kit;
    if (want != null && want.isNotEmpty) {
      const pid = 'venue.hub_profile', ptitle = Msg('check.venue.hub_profile.title', "Inclusia plays the venue's profile");
      final hub = k?.hub;
      if (k == null || !k.configured || !k.online || hub == null) {
        out.add(_r(pid, CheckSection.hall, ptitle, CheckStatus.info,
            Msg('check.venue.hub_profile.offline', 'the venue expects the profile "$want": checked with Inclusia online', {'want': want})));
      } else {
        final live = hub.profile.name;
        final ok = live.toLowerCase() == want.toLowerCase() || live.toLowerCase() == '$want.ini'.toLowerCase();
        out.add(_r(
            pid,
            CheckSection.hall,
            ptitle,
            ok ? CheckStatus.pass : CheckStatus.warn,
            ok
                ? Msg('check.venue.hub_profile.ok', '"$live"', {'live': live})
                : Msg('check.venue.hub_profile.other', 'Inclusia plays "$live"; the venue expects "$want"', {'live': live, 'want': want}),
            Msg('check.venue.hub_profile.fix', 'Inclusia panel > Profiles: apply "$want" between films, or change the venue' "'s profile.",
                {'want': want})));
      }
    }
    out.addAll(_venueOutputs(i, v));
    if (v.lights != LightsVia.none) out.add(_lights(v));
    if (v.sound != SoundVia.none) out.add(_sound(v));
    return out;
  }

  /// 0.45.0 (P12n): what the venue applies: its sound level (the hall output), its screen (the picture's place on the
  /// projector) and its projector input (PJLink); the notes it keeps (resolution, colour mode).
  List<CheckResult> _venueOutputs(PreShowInput i, Venue v) {
    final out = <CheckResult>[];
    final g = v.at('audio.output_gain_db');
    if (g is num) {
      final hall = i.show.audio.isHall;
      final level = hallLevelMsg(g.toDouble(), hall: hall, silent: i.show.audio.output == AudioOutput.none);
      out.add(_r(
          'venue.level',
          CheckSection.hall,
          const Msg('check.venue.level.title', "The venue's sound level"),
          hall && g > 0 ? CheckStatus.warn : CheckStatus.info,
          level,
          const Msg('check.venue.level.loud_fix',
              "Above 0 dB the limiter may flatten the loudest scenes: turn the hall's amplifier up instead and set the venue's level "
                  'to 0 dB or below (Settings > Halls > Edit).')));
    }
    final fit = i.show.screenFit;
    if (fit.any) {
      final area = fit.area();
      final problems = fit.problems;
      out.add(_r(
          'venue.screen',
          CheckSection.hall,
          const Msg('check.venue.screen.title', "The picture fits the venue's screen"),
          problems.isEmpty ? CheckStatus.pass : CheckStatus.warn,
          problems.isEmpty ? screenFitMsg(fit, area) : problems.first,
          Msg('check.venue.screen.fix', "Settings > Halls > Edit, the screen: choose one of the listed values (${problems.map((p) => p.s('field')).join(', ')}).",
              {'fields': [for (final p in problems) p.s('field')]})));
    }
    final input = v.at('projector.input');
    if (input is String && input.trim().isNotEmpty) {
      final code = venueInputCode(input);
      final pj = i.show.projector.pjlink != null;
      const title = Msg('check.venue.input.title', "The projector's input");
      out.add(code == null
          ? _r('venue.input', CheckSection.hall, title, CheckStatus.warn,
              Msg('check.venue.input.unknown', 'projector.input "${input.trim()}" is not a PJLink input: it is not sent (a note only)', {'input': input.trim()}),
              const Msg('check.venue.input.unknown_fix',
                  'Write the two digits the Projector panel lists (31 = DIGITAL 1, usually HDMI 1), or HDMI1, VGA, LAN.'))
          : _r(
              'venue.input',
              CheckSection.hall,
              title,
              pj ? CheckStatus.pass : CheckStatus.info,
              pj
                  ? Msg('check.venue.input.ok', 'INPT $code (${PjlinkInput(code).label}) is sent when a film is cued or a timed start arms, if the projector shows another input',
                      {'code': code, 'label': PjlinkInput(code).label})
                  : Msg('check.venue.input.no_pjlink', 'input ${input.trim()}: a note (no PJLink address for this projector)', {'input': input.trim()})));
    }
    final notes = [for (final k in const ['projector.resolution', 'projector.colour_mode']) if (v.at(k) case final String t when t.trim().isNotEmpty) '${k.split('.').last} ${t.trim()}'];
    if (notes.isNotEmpty) {
      out.add(_r('venue.notes', CheckSection.hall, const Msg('check.venue.notes.title', "The projector's own settings"), CheckStatus.info,
          Msg('check.venue.notes', '${notes.join(', ')}: set on the projector by hand (no standard control)', {'notes': notes})));
    }
    return out;
  }

  // ---- pre-shows and the programme's promises (0.33.0, P11y, ADR-0027 points 2-3) -------------------

  static String _mmss(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

  /// Each feature's pre-show: its template on this laptop, the fixed entries within its length, room for
  /// the elastic entry.
  List<CheckResult> _preShows(PreShowInput i) {
    final out = <CheckResult>[];
    for (final p in i.preShows) {
      final f = i.show.items.where((x) => x.id == p.featureId).firstOrNull;
      final title = f?.displayTitle ?? p.featureId;
      final id = 'preshow:${p.featureId}', t = Msg('check.preshow.title', 'Pre-show: $title', {'title': title});
      final t0 = p.template;
      if (t0 == null) {
        out.add(_r(id, CheckSection.films, t, CheckStatus.warn,
            Msg('check.preshow.missing', 'the template "${p.templateId}" is not on this laptop: the pre-show stays as the show file has it',
                {'template': p.templateId}),
            const Msg('check.preshow.missing_fix', 'Settings > Before each film: import or make the template, or choose another one for the film.')));
        continue;
      }
      final args = {
        'title': title,
        'template': t0.name,
        'length': _mmss(p.lengthS),
        'fixed': _mmss(p.fixedS),
        'elastic': p.elasticS == null ? null : _mmss(p.elasticS!),
        'starts': p.startsAt == null ? null : '${p.startsAt}'.substring(0, 5),
        'over': _mmss(p.overS),
      };
      // 0.45.1 (P12o): an example's house music not chosen yet: its picture shows in silence
      final silent = t0.musicMissing;
      if (silent.isNotEmpty) {
        out.add(_r('preshow_music:${p.featureId}', CheckSection.films, t, CheckStatus.warn,
            Msg('check.preshow.no_music', '${t0.name}: ${silent.length == 1 ? 'its music entry has' : '${silent.length} music entries have'} '
                'no music file yet${t0.isExample ? ' (an example)' : ''}: the picture shows in silence',
                {'template': t0.name, 'n': silent.length, 'example': t0.isExample}),
            const Msg('check.preshow.no_music_fix', 'Settings > Before each film > Edit: the music file of the music entry (a file whose licence '
                'allows playing it to an audience).')));
      }
      if (p.overS > 0) {
        out.add(_r(id, CheckSection.films, t, CheckStatus.warn,
            Msg('check.preshow.over',
                '${t0.name}: the fixed entries take ${args['fixed']}, the pre-show is ${args['length']}: the film starts ${args['over']} late',
                args),
            const Msg('check.preshow.over_fix', 'Make the pre-show longer (the Inspector > Playback) or shorten its fixed entries (Settings > Before each film).')));
      } else if (p.elasticS == 0) {
        out.add(_r(id, CheckSection.films, t, CheckStatus.warn,
            Msg('check.preshow.no_room',
                '${t0.name}: the fixed entries fill the ${args['length']}: no time is left for the elastic entry (house music or a slide)',
                args),
            const Msg('check.preshow.over_fix', 'Make the pre-show longer (the Inspector > Playback) or shorten its fixed entries (Settings > Before each film).')));
      } else {
        out.add(_r(id, CheckSection.films, t, CheckStatus.pass,
            Msg(
                'check.preshow.ok',
                '${t0.name}, ${args['length']}${args['starts'] == null ? '' : ' from ${args['starts']}'}'
                    '${args['elastic'] == null ? '' : '; the elastic entry ${args['elastic']}'}',
                args)));
      }
    }
    return out;
  }

  /// The programme's promised audio versions (`programme.promised_audio`) against the film's versions as
  /// read and confirmed (its `film_tracks`): "the programme promises AD, the file has none".
  List<CheckResult> _promises(PreShowInput i) {
    final out = <CheckResult>[];
    for (final it in i.show.items) {
      final p = it.extra['programme'];
      final list = p is Map ? p['promised_audio'] : null;
      if (list is! List || list.isEmpty) continue;
      final promised = parsePromises([for (final x in list) '$x']);
      final id = 'promise:${it.id}', t = Msg('check.promise.title', 'Promised versions: ${it.displayTitle}', {'title': it.displayTitle});
      final args = {'title': it.displayTitle, 'promised': [for (final x in promised) x.token]};
      final rec = FilmTracksRecord.of(it);
      if (rec == null || rec.broadcasts.isEmpty) {
        out.add(_r(id, CheckSection.films, t, CheckStatus.info,
            Msg('check.promise.not_read', 'the programme promises ${list.join(', ')}: read the film\'s versions (Sound and languages) to check them', args)));
        continue;
      }
      final r = checkPromises(promised, [for (final b in rec.broadcasts) if (b['status'] != 'missing') b]);
      final missing = [for (final m in r.missing) m.token];
      final unknown = [for (final m in r.unknown) m.token];
      final a2 = {...args, 'missing': missing, 'unknown': unknown};
      if (missing.isNotEmpty) {
        out.add(_r(id, CheckSection.films, t, CheckStatus.warn,
            Msg('check.promise.missing', 'the programme promises ${missing.join(', ')}, the film has none', a2),
            const Msg('check.promise.fix', 'Ask for the missing version (the delivery specification), or tell the festival office to change the programme.')));
      } else {
        out.add(_r(id, CheckSection.films, t, unknown.isEmpty ? CheckStatus.pass : CheckStatus.info,
            Msg('check.promise.ok',
                '${list.join(', ')}: all in the film${unknown.isEmpty ? '' : ' (not understood: ${unknown.join(', ')})'}', a2)));
      }
    }
    return out;
  }

  /// 0.35.0 (P12b): the venue's sound processor: set up (address, reference, ceiling), confirmed by the
  /// technician, tested in this hall.
  CheckResult _sound(Venue v) {
    const id = 'venue.sound', title = Msg('check.venue.sound.title', "The hall's sound processor");
    final c = v.soundConfig;
    final via = v.sound.json;
    const fix = Msg('check.venue.sound.fix', 'Settings > Halls > Sound: the address, the reference and the ceiling, the confirmation, the test.');
    if (c.missing.isNotEmpty) {
      return _r(id, CheckSection.hall, title, CheckStatus.warn,
          Msg('check.venue.sound.missing', 'through $via: not set up (${c.missing.join(', ')})', {'via': via, 'missing': c.missing}), fix);
    }
    if (c.confirmed == null) {
      return _r(id, CheckSection.hall, title, CheckStatus.warn,
          Msg('check.venue.sound.unconfirmed', "through $via: the venue's technician has not confirmed the reference and the ceiling", {'via': via}), fix);
    }
    final tested = v.measured['sound'];
    if (tested == null) {
      return _r(id, CheckSection.hall, title, CheckStatus.warn,
          Msg('check.venue.sound.untested', 'through $via: not tested in this hall yet', {'via': via}), fix);
    }
    String f(double x) => '${x.toStringAsFixed(1)}${c.faderUnits ? '' : ' dB'}';
    return _r(
        id,
        CheckSection.hall,
        title,
        CheckStatus.pass,
        Msg('check.venue.sound.ok',
            'through $via: tested on $tested; reference ${f(c.reference!)}, ceiling ${f(c.ceiling!)} (confirmed on ${c.confirmed})',
            {'via': via, 'tested': tested, 'reference': c.reference, 'ceiling': c.ceiling, 'confirmed': c.confirmed}));
  }

  /// 0.34.0 (P12a): the venue's lights route: ready, confirmed by the technician, tested in this hall.
  CheckResult _lights(Venue v) {
    const id = 'venue.lights', title = Msg('check.venue.lights.title', 'The lights');
    final c = v.lightsConfig;
    final via = v.lights.json;
    const fix = Msg('check.venue.lights.fix', 'Settings > Halls > Lights: the route, the technician\'s confirmations, the test.');
    if (v.lights == LightsVia.prompt) {
      return _r(id, CheckSection.hall, title, CheckStatus.info,
          const Msg('check.venue.lights.prompt', 'by hand: a banner says what to do at each scene'));
    }
    if (v.lights == LightsVia.kit) {
      return _r(id, CheckSection.hall, title, CheckStatus.warn,
          const Msg('check.venue.lights.kit', "the kit's lights route (ADR-0018) is not available yet: run the lights by hand"), fix);
    }
    if (c.missing.isNotEmpty) {
      return _r(id, CheckSection.hall, title, CheckStatus.warn,
          Msg('check.venue.lights.missing', 'through $via: not set up (${c.missing.join(', ')})', {'via': via, 'missing': c.missing}), fix);
    }
    if (c.houseConfirmed == null) {
      return _r(id, CheckSection.hall, title, CheckStatus.warn,
          Msg('check.venue.lights.unconfirmed',
              "through $via: the venue's technician has not confirmed that only house lighting is patched (never exit or emergency lighting)",
              {'via': via}),
          fix);
    }
    final tested = v.measured['lights'];
    if (tested == null) {
      return _r(id, CheckSection.hall, title, CheckStatus.warn,
          Msg('check.venue.lights.untested', 'through $via: not tested in this hall yet', {'via': via}), fix);
    }
    return _r(
        id,
        CheckSection.hall,
        title,
        CheckStatus.pass,
        Msg('check.venue.lights.ok',
            'through $via: tested on $tested; house channels confirmed on ${c.houseConfirmed}${c.cableConfirmed == null ? '' : '; cable test on ${c.cableConfirmed}'}',
            {'via': via, 'tested': tested, 'house': c.houseConfirmed, 'cable': c.cableConfirmed}));
  }

  CheckResult _kit(PreShowInput i) {
    const id = 'kit', title = Msg('check.kit.title', 'Inclusia is on air');
    final k = i.kit;
    if (k == null || !k.configured) {
      // 0.49.0 (P15, item 32): without Inclusia the film plays on the laptop's sound: said, never a failure
      if (i.show.audio.output != AudioOutput.hub) {
        return _r(id, CheckSection.sound, const Msg('check.kit.unused.title', 'Inclusia'), CheckStatus.info,
            i.show.audio.isCard
                // 0.49.0 (item 33)
                ? const Msg('check.kit.unused_card', 'not used (the film plays on the multichannel sound card)')
                : const Msg('check.kit.unused', "not used (the film plays on this laptop's sound)"));
      }
      // 0.56.5 (F18, our card of 2026-11-18): "auto" (find Inclusia by itself) and nothing found yet is not "no
      // Inclusia in this show file"
      if (i.show.kitAuto) {
        return _r(id, CheckSection.sound, title, CheckStatus.info,
            const Msg('check.kit.looking', 'looking for it on this network (not found yet)'));
      }
      return _r(id, CheckSection.sound, title, CheckStatus.info, const Msg('check.kit.none', 'no Inclusia in this show file'));
    }
    // 0.43.0: without Inclusia's card the hall hears the film from the hall output: Inclusia off air only warns
    final hall = i.show.audio.isHall;
    // 0.49.0 (item 33): a sound card plays its outputs whatever Inclusia does
    if (i.show.audio.isCard && (!k.online || !k.onAir)) {
      return _r(id, CheckSection.sound, title, CheckStatus.warn,
          Msg('check.kit.card', 'Inclusia is ${k.online ? 'not on air' : 'not answering'}: the sound plays to the sound card only, '
              'the phones and Auracast get nothing', {'online': k.online}),
          const Msg('check.kit.hall_fix', 'For the phones and Auracast: Inclusia on, its USB cable to the laptop, START in the operator app (K).'));
    }
    if (hall && (!k.online || !k.onAir)) {
      return _r(id, CheckSection.sound, title, CheckStatus.warn,
          Msg('check.kit.hall', 'Inclusia is ${k.online ? 'not on air' : 'not answering'}: the sound plays to the hall output only, '
              'the phones and Auracast get nothing', {'online': k.online}),
          const Msg('check.kit.hall_fix', 'For the phones and Auracast: Inclusia on, its USB cable to the laptop, START in the operator app (K).'));
    }
    if (!k.online) {
      return _r(
          id,
          CheckSection.sound,
          title,
          CheckStatus.fail,
          Msg('check.kit.offline', 'Inclusia does not answer at ${k.url}: ${k.error ?? 'offline'}', {'url': '${k.url}', 'error': k.error}),
          const Msg('check.kit.offline_fix',
              'Check that Inclusia is on and its network cable (or the laptop\'s network) is connected; the operator app (K) '
                  'must open too.'));
    }
    if (!k.onAir) {
      final state = (k.state ?? 'setup').toUpperCase();
      return _r(id, CheckSection.sound, title, CheckStatus.fail,
          Msg('check.kit.not_on_air', 'Inclusia is in $state: nothing is on air', {'state': k.state ?? 'setup'}),
          const Msg('check.kit.start_fix', 'Press START in the operator app (K).'));
    }
    final offList = k.broadcasts.where((b) => b.enabled && b.air != 'on_air').toList();
    final off = offList.map((b) => '${b.name} (${b.air})').toList();
    final on = k.broadcasts.where((b) => b.air == 'on_air').map((b) => b.name).toList();
    if (off.isNotEmpty) {
      return _r(
          id,
          CheckSection.sound,
          title,
          CheckStatus.warn,
          Msg('check.kit.partial', 'on air, but not every broadcast: ${off.join(', ')}',
              {'names': [for (final b in offList) b.name], 'airs': [for (final b in offList) b.air]}),
          const Msg('check.kit.look_fix', 'Look at the Inclusia panel and the operator app (K).'));
    }
    return _r(id, CheckSection.sound, title, CheckStatus.pass,
        Msg('check.kit.ok', 'ON AIR: ${on.isEmpty ? 'no broadcast listed' : on.join(', ')}', {'names': on}));
  }

  // ---- films ----------------------------------------------------------------------------------

  Map<int, MediaInfo>? _infos;

  /// The films' formats (read once per run, before the projector and the films need them).
  Future<Map<int, MediaInfo>> _filmInfos(PreShowInput i, void Function(Msg) say) async {
    if (_infos != null) return _infos!;
    final m = media;
    if (m == null || i.filmLoaded) return _infos = const {};
    final idx = <int>[], paths = <String>[];
    for (var k = 0; k < i.show.items.length; k++) {
      if (i.show.items[k].isIntermission) continue;
      final p = i.show.resolve(i.show.items[k].film);
      if (File(p).existsSync()) {
        idx.add(k);
        paths.add(p);
      }
    }
    say(const Msg('check.progress.formats', 'reading the films\' formats'));
    final infos = await m.probe(paths);
    return _infos = {for (var k = 0; k < idx.length && k < infos.length; k++) idx[k]: infos[k]};
  }

  Future<List<CheckResult>> _films(PreShowInput i, void Function(Msg) say) async {
    final infos = await _filmInfos(i, say);
    final out = <CheckResult>[];
    final items = i.show.items;
    for (var k = 0; k < items.length; k++) {
      final it = items[k];
      // P11c: an intermission has no film; its house music is checked.
      if (it.isIntermission) {
        final m = _intermissionMusic(i, it);
        if (m != null) out.add(m);
        // 0.44.0 (P12m): its own picture
        final pic = _intermissionPicture(i, it);
        if (pic != null) out.add(pic);
        continue;
      }
      say(Msg('check.progress.film', 'film ${k + 1} of ${items.length}: ${it.displayTitle}',
          {'n': k + 1, 'count': items.length, 'title': it.displayTitle}));
      out.add(await _file(i, it));
      out.add(_audioFormat(i, it, infos[k]));
      if (it.subtitles.isNotEmpty) out.add(_subtitles(i, it));
      final own = _filmSubs(i, it, infos[k]);
      if (own != null) out.add(own);
      final versions = _filmTracks(i, it, infos[k]);
      if (versions != null) out.add(versions);
      final norms = _subtitleNorms(i, it);
      if (norms != null) out.add(norms);
      final picture = _picture(i, it);
      if (picture != null) out.add(picture);
    }
    _infos = null;
    return out;
  }

  /// 0.39.0 (P12f): the film's picture from its metadata (read with Check film): HDR10, HLG and HDR10+ are
  /// tone-mapped to SDR for an SDR projector (or sent as HDR to one set HDR); Dolby Vision profile 5 has no HDR10 or
  /// SDR base layer, so mpv on vo=gpu shows it green and purple: it fails (convert it with prepare_film); an
  /// interlaced picture is deinterlaced by mpv. Null for a progressive SDR film or one whose metadata is not read.
  CheckResult? _picture(PreShowInput i, ShowItem it) {
    final rec = FilmMetaRecord.of(it.extra);
    if (rec == null) return null;
    final h = rec.tags.hdr, il = rec.tags.interlaced;
    if (h.kind == HdrKind.sdr && !il) return null;
    final id = 'picture:${it.id}', title = Msg('check.picture.title', '${it.displayTitle}: the picture', {'title': it.displayTitle});
    final projectorHdr = i.show.projector.hdr;
    final kind = switch (h.kind) {
      HdrKind.hdr10 => 'HDR10',
      HdrKind.hdr10plus => 'HDR10+',
      HdrKind.hlg => 'HLG',
      HdrKind.dolbyVision => 'Dolby Vision${h.dvProfile == null ? '' : ' profile ${h.dvProfile}'}',
      HdrKind.sdr => 'SDR',
    };
    final args = {'title': it.displayTitle, 'kind': kind, 'interlaced': il, 'projector_hdr': projectorHdr};
    if (h.dvWithoutBase && !projectorHdr) {
      return _r(id, CheckSection.films, title, CheckStatus.fail,
          Msg('check.picture.dv5', '$kind without an HDR10 or SDR base: mpv shows it in wrong colours (green and purple)', args),
          const Msg('check.picture.dv5_fix',
              'Convert it with tools\\media\\prepare_film.ps1 (HDR10 or SDR), or ask the distributor for an HDR10 or SDR copy.'));
    }
    final parts = <String>[
      if (h.kind != HdrKind.sdr) projectorHdr ? '$kind, sent as HDR to the projector' : '$kind, tone-mapped to SDR for the projector',
      if (il) 'interlaced: mpv deinterlaces it',
    ];
    return _r(id, CheckSection.films, title, CheckStatus.pass, Msg('check.picture.ok', parts.join('; '), args));
  }

  static String _gb(int b) => b >= 1 << 30 ? '${(b / (1 << 30)).toStringAsFixed(2)} GB' : '${(b / (1 << 20)).toStringAsFixed(1)} MB';

  /// P11c: the intermission's house music is there (else it is silence: a warning); null = none chosen.
  CheckResult? _intermissionMusic(PreShowInput i, ShowItem it) {
    final music = it.intermission?.music;
    if (music == null) return null;
    final id = 'intermission:${it.id}';
    final title = Msg('check.intermission.title', '${it.displayTitle}: the house music', {'title': it.displayTitle});
    final path = i.show.resolve(music);
    if (!File(path).existsSync()) {
      return _r(id, CheckSection.films, title, CheckStatus.warn,
          Msg('check.intermission.music_missing', 'not found: $path (the intermission would be silent)', {'path': path}),
          const Msg('check.intermission.music_fix', 'Copy the music there, or choose it again in the intermission\'s Inspector (E).'));
    }
    return _r(id, CheckSection.films, title, CheckStatus.pass,
        Msg('check.intermission.music_ok', 'present: ${fileName(path)}', {'name': fileName(path)}));
  }

  /// 0.44.0 (P12m): an intermission's own picture is there (else the intermission slide: a warning); null = none
  /// chosen.
  CheckResult? _intermissionPicture(PreShowInput i, ShowItem it) {
    final pic = it.intermission?.picture;
    if (pic == null) return null;
    final id = 'intermission_picture:${it.id}';
    final title = Msg('check.intermission_picture.title', '${it.displayTitle}: the picture', {'title': it.displayTitle});
    // 0.45.1 (P12o): the player's own holding slide (an example template's entry)
    if (isPlayerPicture(pic)) {
      return _r(id, CheckSection.films, title, CheckStatus.pass,
          Msg('check.intermission_picture.holding', i.show.slideOn
              ? "the player's holding slide"
              : "the player's holding slide is off (Settings > Picture and projector): ${i.show.holdingPicture == null ? 'the intermission slide' : 'the holding picture'} instead",
              {'on': i.show.slideOn, 'picture': i.show.holdingPicture != null}));
    }
    final path = i.show.resolve(pic);
    if (!File(path).existsSync()) {
      return _r(id, CheckSection.films, title, CheckStatus.warn,
          Msg('check.intermission_picture.missing', 'not found: $path (the intermission slide instead)', {'path': path}),
          const Msg('check.intermission_picture.fix', "Copy the picture there, or choose it again in the intermission's Inspector (E)."));
    }
    final quiet = it.extra['from_template'] != null;
    return _r(id, CheckSection.films, title, CheckStatus.pass,
        Msg('check.intermission_picture.ok', quiet ? 'present: ${fileName(path)}' : 'present: ${fileName(path)} (the countdown and "Back at" over it)',
            {'name': fileName(path), 'quiet': quiet}));
  }

  /// 0.44.0 (P12m): the festival's look on the player's slides: its pictures are there (else the slides go
  /// without them: a warning), and a text colour too close to the background is said (white or black is used).
  /// Null when the show (and its venue) set no look.
  CheckResult? _slideLook(PreShowInput i) {
    final look = i.show.slideLook;
    if (look == null || look.isEmpty) return null;
    const id = 'slide_look', title = Msg('check.slide_look.title', "The slides' look (logo, colours, background picture)");
    const fix = Msg('check.slide_look.fix', "Copy the picture there, or choose it again in Settings > Picture and projector > The slides' look.");
    final r = look.resolved(i.show.resolve);
    final missing = [
      for (final p in [r.logo, r.backgroundPicture])
        if (p != null && !File(p).existsSync()) p,
    ];
    if (missing.isNotEmpty) {
      return _r(id, CheckSection.projector, title, CheckStatus.warn,
          Msg('check.slide_look.missing', 'not found: ${missing.join(', ')} (the slides without it)', {'paths': missing.join(', ')}), fix);
    }
    final style = SlideStyle.of(look);
    if (style.textReplaced) {
      final was = SlideLook.colourText(look.text ?? SlideStyle.standard.text), now = SlideLook.colourText(style.text);
      return _r(id, CheckSection.projector, title, CheckStatus.warn,
          Msg('check.slide_look.text_replaced', 'the text colour $was is hard to read on the background: the slides use $now',
              {'was': was, 'now': now}),
          const Msg('check.slide_look.text_fix', 'Choose a text colour that stands out from the background (light on dark, dark on light).'));
    }
    final args = {'logo': look.logo != null, 'picture': look.backgroundPicture != null, 'colours': look.hasColours};
    final what = [
      if (look.logo != null) 'the logo',
      if (look.backgroundPicture != null) 'the background picture',
      if (look.hasColours) 'the colours',
    ];
    return _r(id, CheckSection.projector, title, CheckStatus.pass,
        Msg('check.slide_look.ok', what.isEmpty ? 'as the player\'s own' : 'the festival\'s: ${what.join(', ')}', args));
  }

  Future<CheckResult> _file(PreShowInput i, ShowItem it) async {
    final id = 'film:${it.id}', title = Msg('check.film.title', '${it.displayTitle}: the file', {'title': it.displayTitle});
    // 0.37.0 (P12d, ADR-0027 point 4): a DCP that is not converted cannot play in a show
    final dcp = DcpRecord.of(it);
    if (dcp != null && !dcp.plays) {
      final h = dcp.estimateS == null ? null : (dcp.estimateS! / 3600).toStringAsFixed(1);
      return switch (dcp.state) {
        DcpState.encrypted => _r(id, CheckSection.films, title, CheckStatus.fail,
            const Msg('check.film.dcp_encrypted', 'an encrypted DCP: only a cinema server with its KDM can play it'),
            const Msg('check.film.dcp_encrypted_fix', 'Ask the distributor for an unencrypted DCP of the film, or a ProRes or H.264 file.')),
        DcpState.refused => _r(id, CheckSection.films, title, CheckStatus.fail,
            Msg('check.film.dcp_refused', 'a DCP that cannot be converted: ${dcp.message ?? ''}', {'message': dcp.message ?? ''}),
            const Msg('check.film.dcp_refused_fix', 'Do what the message says, then add the DCP again.')),
        _ => _r(id, CheckSection.films, title, CheckStatus.fail,
            Msg('check.film.dcp', 'a DCP, not converted yet${dcp.state == DcpState.failed ? ' (the last conversion failed)' : ''}${h == null ? '' : ': about $h h here'}',
                {'failed': dcp.state == DcpState.failed, 'hours': h}),
            const Msg('check.film.dcp_fix', "Convert it before the show day (the item's menu: Convert DCP…); the copy then plays.")),
      };
    }
    final path = i.show.resolve(it.film);
    final f = File(path);
    const recopy = Msg('check.film.recopy_fix', 'Copy the film again from the master, then check again.');
    if (!f.existsSync()) {
      return _r(id, CheckSection.films, title, CheckStatus.fail, Msg('check.film.missing', 'not found: $path', {'path': path}),
          const Msg('check.film.missing_fix', 'Copy the film there, or correct "film" in the show file (a disk letter may have changed).'));
    }
    final size = f.lengthSync();
    if (it.size != null && it.size != size) {
      return _r(
          id,
          CheckSection.films,
          title,
          CheckStatus.fail,
          Msg('check.film.size', '${_gb(size)}, but the show file says ${_gb(it.size!)} (${it.size} bytes): another or an incomplete copy',
              {'bytes': size, 'expected': it.size}),
          recopy);
    }
    if (it.sha256 == null) {
      return _r(
          id,
          CheckSection.films,
          title,
          CheckStatus.pass,
          Msg('check.film.no_sha',
              // 0.56.5 (F19): no command-line hint for operators
              'present, ${_gb(size)}${it.size == null ? '' : ', the size as in the show file'}; no checksum to compare',
              {'bytes': size, 'size_checked': it.size != null}));
    }
    final h = hasher;
    if (h == null) {
      return _r(id, CheckSection.films, title, CheckStatus.info,
          Msg('check.film.no_hasher', 'present, ${_gb(size)}; the checksum is not checked here', {'bytes': size}));
    }
    if (i.filmLoaded) {
      return _r(id, CheckSection.films, title, CheckStatus.info,
          Msg('check.film.waits', 'present, ${_gb(size)}, the size as in the show file; the checksum waits until no film is loaded',
              {'bytes': size}));
    }
    final String got;
    try {
      got = await h.sha256(path);
    } catch (e) {
      return _r(id, CheckSection.films, title, CheckStatus.fail, Msg('check.film.unreadable', 'cannot be read: $e', {'error': '$e'}),
          const Msg('check.film.disk_fix', 'Check the disk.'));
    }
    if (got != it.sha256) {
      return _r(id, CheckSection.films, title, CheckStatus.fail,
          const Msg('check.film.sum_differs', 'the checksum differs from the show file: the copy is damaged or another file'), recopy);
    }
    return _r(id, CheckSection.films, title, CheckStatus.pass,
        Msg('check.film.ok', 'present, ${_gb(size)}, the checksum as in the show file', {'bytes': size}));
  }

  CheckResult _audioFormat(PreShowInput i, ShowItem it, MediaInfo? m) {
    final id = 'audio:${it.id}',
        title = Msg('check.audio.title', '${it.displayTitle}: the sound (48 kHz, ${i.show.audio.layout})',
            {'title': it.displayTitle, 'layout': i.show.audio.layout});
    const fixEn = 'Make the master again with tools\\media\\prepare_film.ps1 (FLAC, 48 kHz, Inclusia\'s layout): mpv must '
        'pass the sound to Inclusia untouched.';
    const fix = Msg('check.audio.fix', fixEn);
    if (i.filmLoaded) {
      return _r(id, CheckSection.films, title, CheckStatus.info, const Msg('check.audio.waits', 'waits until no film is loaded'));
    }
    if (media == null) return _r(id, CheckSection.films, title, CheckStatus.info, const Msg('check.audio.no_mpv', 'not read (mpv not found)'));
    if (m == null) {
      return _r(id, CheckSection.films, title, CheckStatus.info, const Msg('check.audio.missing', 'not read (the file is missing)'));
    }
    if (m.error != null) {
      return _r(id, CheckSection.films, title, CheckStatus.fail,
          Msg('check.audio.cannot_open', 'mpv cannot open it: ${m.error}', {'error': m.error}), fix);
    }
    // 0.18.0: no sound track at all (our test films, 2026-10-04): it plays as a picture alone.
    if (m.audio.isEmpty) {
      return _r(
          id,
          CheckSection.films,
          title,
          CheckStatus.warn,
          const Msg('check.audio.none', 'it has no sound track at all: it plays as a picture alone, and nothing goes to Inclusia and the phones'),
          const Msg('check.audio.none_fix', 'If it should have sound, make the master with tools\\media\\prepare_film.ps1 from a file that has it.'));
    }
    // 0.42.2 (P12k, our request of 2026-10-14): a delivery file played with the live mapping plays each mapped
    // track at its own rate; mpv resamples one that is not 48 kHz while the film plays.
    final film = File(i.show.resolve(it.film));
    final live = liveAudioOf(it,
            cardChannels: i.show.audio.channels, fileSize: film.existsSync() ? film.lengthSync() : null, layout: usbLayoutOf(i.show))
        .live;
    if (live != null) return _liveRates(id, title, m, live, film.path);
    final t = m.audio.where((a) => a.id == it.aid).firstOrNull;
    if (t == null) {
      return _r(
          id,
          CheckSection.films,
          title,
          CheckStatus.fail,
          Msg('check.audio.no_track', 'it has no audio track ${it.aid} (${m.audio.length} audio track(s))',
              {'aid': it.aid, 'count': m.audio.length}),
          const Msg('check.audio.no_track_fix', 'Correct "aid" in the show file, or $fixEn'));
    }
    final a = i.show.audio;
    final rateBad = t.samplerate != 48000;
    final chBad = t.channelCount != a.channels;
    // 0.54.1 (P25): a 16-channel track without a layout (a WAV without a channel mask, PCM in MKV) that mpv reads as
    // unknown16 plays bit for bit on the 16-channel card: the engine only names its positions (relabel16, P11r;
    // integration/mpv16_test.dart), so it passes here as in the engine's audio check
    final relabel16 = a.channels == 16 && t.channelCount == 16 && t.layout == 'unknown16';
    final layoutBad = t.channelCount == a.channels && t.layout != a.layout && !relabel16;
    final probs = <String>[
      if (rateBad) '${t.samplerate ?? '?'} Hz, not 48000',
      if (chBad) '${t.channelCount ?? '?'} channels, not ${a.channels}',
      if (layoutBad)
        'mpv reads its layout as ${t.layout ?? 'none'}, not ${a.layout} (a PCM track in MKV carries no layout): mpv would convert the sound',
    ];
    final desc = '${t.samplerate ?? '?'} Hz, ${t.layout ?? '?'}, ${t.channelCount ?? '?'} ch${t.codec == null ? '' : ' (${t.codec})'}';
    final vals = {'rate': t.samplerate, 'layout': t.layout, 'channels': t.channelCount, 'codec': t.codec};
    if (probs.isNotEmpty) {
      return _r(
          id,
          CheckSection.films,
          title,
          CheckStatus.fail,
          Msg('check.audio.wrong', probs.join('; '), {
            ...vals,
            'rate_bad': rateBad,
            'channels_bad': chBad,
            'layout_bad': layoutBad,
            'need_channels': a.channels,
            'need_layout': a.layout,
          }),
          fix);
    }
    return _r(id, CheckSection.films, title, CheckStatus.pass, Msg('check.audio.ok', desc, vals));
  }

  /// The live mapping's tracks (`[aidN]` in its graph, mpv's audio track N): each one not at 48000 Hz is named with
  /// its rate (a warning: mpv resamples it while it plays). A track the film does not have (an audio file next to
  /// it, tracks.json's `audio_files`, loaded after the film's tracks) is named from the tracks.json next to [film]
  /// (0.52.1, P19, rules 1.12: `live.audio_files_info`); without one it is not read here.
  CheckResult _liveRates(String id, Msg title, MediaInfo m, LiveAudio live, String film) {
    final aids = {for (final x in RegExp(r'\[aid(\d+)\]').allMatches(live.graph)) int.parse(x.group(1)!)}.toList()..sort();
    final off = <Map<String, Object?>>[];
    final ok = <int>[], unread = <int>[];
    List<AudioFileRate>? files;
    for (final aid in aids) {
      final t = m.audio.where((a) => a.id == aid).firstOrNull;
      if (t == null) {
        // mpv numbers each audio file's track after the film's, in the order of audio_files
        files ??= _audioFilesInfo(film);
        final k = aid - m.audio.length - 1;
        final f = k >= 0 && k < files.length ? files[k] : null;
        if (f?.rateOk == false) {
          off.add({'aid': aid, 'rate': f!.sampleRate, 'channels': f.channels, 'codec': null, 'file': _name(f.file)});
        } else if (f?.rateOk == true) {
          ok.add(aid);
        } else {
          unread.add(aid);
        }
      } else if (t.samplerate != 48000) {
        off.add({'aid': aid, 'rate': t.samplerate, 'channels': t.channelCount, 'codec': t.codec});
      } else {
        ok.add(aid);
      }
    }
    String track(Map<String, Object?> t) => t['file'] != null
        ? 'the audio file ${t['file']} (${t['channels'] ?? '?'} ch) at ${t['rate'] ?? '?'} Hz'
        : 'track ${t['aid']} (${t['codec'] ?? '?'}, ${t['channels'] ?? '?'} ch) at ${t['rate'] ?? '?'} Hz';
    final notRead = unread.isEmpty ? '' : '; track(s) ${unread.join(', ')} not in the film (audio files): not read here';
    final args = {'tracks': off, 'ok': ok, 'unread': unread};
    if (off.isNotEmpty) {
      return _r(
          id,
          CheckSection.films,
          title,
          CheckStatus.warn,
          Msg('check.audio.live_rate',
              'the live mapping plays ${off.map(track).join(', ')}, not 48000 Hz: mpv resamples ${off.length == 1 ? 'it' : 'them'} '
                  'while the film plays$notRead',
              args),
          const Msg('check.audio.live_rate_fix',
              'Before the show: make a remux with tools\\media\\prepare_film.ps1 -Auto -To48k (only the tracks that are not 48 kHz '
                  'are coded again, to FLAC 24-bit 48 kHz; the rest is copied), or ask for a FLAC 48 kHz track of that version '
                  '(media), so mpv passes the sound untouched.'));
    }
    return _r(id, CheckSection.films, title, CheckStatus.pass,
        Msg('check.audio.live_ok', 'the live mapping: track(s) ${ok.join(', ')} at 48000 Hz$notRead', args));
  }

  /// The live mapping's audio files with their rates from the tracks.json next to [film] (rules 1.12); empty without
  /// one, or in an older one.
  static List<AudioFileRate> _audioFilesInfo(String film) {
    try {
      return MasterTracks.besideFilm(film)?.live?.audioFilesInfo ?? const [];
    } on FormatException {
      return const [];
    }
  }

  CheckResult _subtitles(PreShowInput i, ShowItem it) {
    final id = 'subs:${it.id}',
        title = Msg('check.subs.title', '${it.displayTitle}: subtitles in UTF-8', {'title': it.displayTitle});
    final probs = <String>[];
    final missing = <String>[], notUtf8 = <String>[];
    for (final s in it.subtitles) {
      final p = i.show.resolve(s);
      final f = File(p);
      if (!f.existsSync()) {
        probs.add('${_name(s)}: not found');
        missing.add(_name(s));
        continue;
      }
      var b = f.readAsBytesSync();
      if (b.length >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF) b = b.sublist(3);
      try {
        utf8.decode(b);
      } on FormatException {
        probs.add('${_name(s)}: not UTF-8 (probably Windows-1253 or ISO-8859-7: Greek letters would show wrong)');
        notUtf8.add(_name(s));
      }
    }
    if (probs.isEmpty) {
      final names = [for (final s in it.subtitles) _name(s)];
      return _r(id, CheckSection.films, title, CheckStatus.pass,
          Msg('check.subs.ok', '${it.subtitles.length} file(s): ${names.join(', ')}', {'count': names.length, 'names': names}));
    }
    return _r(id, CheckSection.films, title, CheckStatus.fail,
        Msg('check.subs.problems', probs.join('; '), {'missing': missing, 'not_utf8': notUtf8}),
        const Msg('check.subs.fix', 'Save the file as UTF-8 (Notepad: File > Save as > Encoding: UTF-8) or convert it when the film comes in.'));
  }

  /// The film's own subtitle tracks (P10): a chosen one must still be in the film (else FAIL; at
  /// another place: WARN, the film was muxed again); picture-based ones are noted. An item that
  /// chooses none lists them and the ones mpv may show by itself (forced, default). Null when the
  /// film has none and the item chooses none.
  CheckResult? _filmSubs(PreShowInput i, ShowItem it, MediaInfo? m) {
    final chosen = {
      for (final r in SubRole.values)
        if (it.subEmbedded(r) != null) r: it.subEmbedded(r)!,
    };
    final id = 'filmsubs:${it.id}',
        title = Msg('check.filmsubs.title', '${it.displayTitle}: the film\'s subtitle tracks', {'title': it.displayTitle});
    CheckResult info(Msg detail) => _r(id, CheckSection.films, title, CheckStatus.info, detail);
    if (i.filmLoaded) {
      return chosen.isEmpty ? null : info(const Msg('check.filmsubs.waits', 'waits until no film is loaded'));
    }
    if (media == null) {
      return chosen.isEmpty ? null : info(const Msg('check.filmsubs.no_mpv', 'not read (mpv not found)'));
    }
    if (m == null) return null; // the film is missing: its file check says so
    if (m.error != null) {
      return chosen.isEmpty
          ? null
          : info(Msg('check.filmsubs.cannot_open', 'not read: mpv cannot open the film (${m.error})', {'error': m.error}));
    }
    final tracks = m.subs;
    final all = [for (final t in tracks) t.toJson()];
    String list() => tracks.isEmpty ? 'none' : tracks.map((t) => t.label).join(', ');
    if (chosen.isEmpty) {
      if (tracks.isEmpty) return null;
      final auto = !it.choosesSubs;
      final picks = tracks.where((t) => t.forced || t.isDefault).toList();
      final tail = !auto
          ? 'not used: the item shows its own files'
          : picks.isEmpty
              ? 'none chosen, and none is flagged forced or default: mpv shows none by itself'
              : 'none chosen: mpv may show ${picks.map((t) => '#${t.index + 1}').join(' or ')} by itself '
                  '(a default track, or a forced one in the sound\'s language)';
      final detail = Msg('check.filmsubs.list', '${tracks.length} track(s): ${list()}; $tail',
          {'tracks': all, 'auto': auto, 'picks': [for (final t in picks) t.index]});
      // 0.23.0 (P11l): prepare_film's masters carry flagged tracks, so an item that chooses nothing
      // could show a default track nobody chose: a warning, as show.ps1 passes --sid=no.
      if (auto && picks.isNotEmpty) {
        return _r(id, CheckSection.films, title, CheckStatus.warn, detail,
            const Msg('check.filmsubs.auto_fix',
                'Select the film, open Sound and languages (the Film tab of the Inspector) and choose the subtitles or none.'));
      }
      return info(detail);
    }
    final rows = <Map<String, Object?>>[];
    final words = <String>[];
    var status = CheckStatus.pass;
    for (final e in chosen.entries) {
      final r = e.key, want = e.value;
      final f = want.findIn(tracks);
      final t = f.track;
      rows.add({
        'role': r.json,
        'found': f.how.name,
        'wanted': want.toJson(),
        'track': t?.toJson(),
        'codec_changed': f.codecChanged,
      });
      final name = '${r.label}: ';
      switch (f.how) {
        case EmbeddedFound.missing:
          status = CheckStatus.fail;
          words.add('$name${want.label} is not in the film (it has: ${list()})');
        case EmbeddedFound.ambiguous:
          status = CheckStatus.fail;
          words.add('${name}several tracks like ${want.label}, none at its place (it has: ${list()})');
        case EmbeddedFound.moved:
          if (status == CheckStatus.pass) status = CheckStatus.warn;
          words.add('$name${t!.lang ?? 'no language'}${t.title == null ? '' : ' "${t.title}"'} is now #${t.index + 1} '
              '(it was #${want.index + 1}): the film was muxed again');
        case EmbeddedFound.same:
          final look = t!.picture
              ? 'a picture: shown as authored'
              : (r == SubRole.bottom ? 'in the show\'s bottom look' : 'in mpv\'s look');
          words.add('$name${t.label}, $look');
      }
      if (f.codecChanged) {
        if (status == CheckStatus.pass) status = CheckStatus.warn;
        words.add('${r.label}: now ${subCodecName(t!.codec)} (it was ${subCodecName(want.codec)})');
      }
    }
    final fix = switch (status) {
      CheckStatus.fail => const Msg('check.filmsubs.missing_fix',
          'Open the item (E) and choose the subtitle track again; if the film was replaced, check that it is the right version.'),
      CheckStatus.warn => const Msg('check.filmsubs.moved_fix',
          'Open the item (E), check the subtitle track and save: the show file then names its new place.'),
      _ => null,
    };
    return _r(id, CheckSection.films, title, status, Msg('check.filmsubs.result', words.join('; '), {'rows': rows, 'tracks': all}),
        fix);
  }

  /// 0.23.0 (P11l): the film's sound versions and subtitles as read and proposed when it was added
  /// (the item's `film_tracks`), confirmed by the operator. A film with one audio track, no subtitle
  /// tracks and no tracks.json needs nothing; null then (and for a missing film: its file check).
  CheckResult? _filmTracks(PreShowInput i, ShowItem it, MediaInfo? m) {
    final path = i.show.resolve(it.film);
    final f = File(path);
    if (!f.existsSync()) return null;
    final id = 'filmtracks:${it.id}',
        title = Msg('check.filmtracks.title', '${it.displayTitle}: sound versions and subtitles confirmed', {'title': it.displayTitle});
    const fix = Msg('check.filmtracks.fix',
        'Select the film and open Sound and languages (the Film tab of the Inspector): check the versions, the broadcast names '
            'and the subtitles, then Confirm.');
    final rec = FilmTracksRecord.of(it);
    final json = File(MasterTracks.pathFor(path)).existsSync();
    final read = m != null && m.error == null;
    if (rec == null) {
      final audio = read ? m.audio.length : 0, subs = read ? m.subs.length : 0;
      if (!json && audio <= 1 && subs == 0) return null;
      return _r(
          id,
          CheckSection.films,
          title,
          CheckStatus.warn,
          Msg('check.filmtracks.none', 'not read yet${read ? ': $audio audio track(s), $subs subtitle track(s)' : ''}${json ? ', a tracks.json' : ''}',
              {'audio': audio, 'subs': subs, 'read': read, 'tracks_json': json}),
          fix);
    }
    final size = f.lengthSync();
    if (rec.size != null && rec.size != size) {
      return _r(id, CheckSection.films, title, CheckStatus.warn,
          Msg('check.filmtracks.changed', 'the film changed since they were read (another size): read them again', {'bytes': size, 'was': rec.size}), fix);
    }
    // 0.56.5 (F19, our card of 2026-11-18): an Auracast place after the first that carries the Original again in
    // a live mono8 / hall16 record is "not used" (as Sound and languages reads it back since 0.56.2, F02)
    final phonePlaces = rec.playsLive && hasPhonePlaces(rec.live!.usbLayout);
    var aurSeen = 0;
    final names = [
      for (final b in rec.broadcasts)
        {
          'slot': b['slot'], 'name': b['name'], 'language': b['language'], 'status': b['status'], //
          if (b['auracast'] == false) 'phone': b['phone'] ?? true,
          if (phonePlaces && b['auracast'] != false && b['silent'] != true && aurSeen++ > 0 && (b['how'] == 'filled from INT' || b['stream'] == null))
            'unused': true,
        },
    ];
    final sub = rec.subtitle ?? const <String, Object?>{};
    // P11p: which way the film's sound reaches Inclusia.
    final live = rec.playsLive ? rec.live! : null;
    final way = rec.isMaster ? 'master' : (live != null ? 'live' : 'track');
    // P11u: why a film plays one track (we: "the pre-show line says which way each film plays")
    final own = {
      for (final b in rec.broadcasts)
        if (b['stream'] is int && const {'ok', 'operator', 'fallback'}.contains(b['status'])) (b['stream'], b['channel']),
    };
    final trackWhy = way != 'track'
        ? null
        : (rec.playChosen ? 'chosen' : (rec.conflicts.isNotEmpty ? 'conflict' : (own.length < 2 ? 'one_version' : 'not_chosen')));
    final wayEn = switch (way) {
      'master' => 'a prepare_film master',
      'live' => "its own tracks mapped live, ${live!.versions} version(s)${live.gains ? ", gains to the film's level" : ''}"
          "${rec.liveAuto ? ' (its sure versions, by the player)' : ''}",
      _ => 'one audio track on the first broadcast${switch (trackWhy) {
          'chosen' => ' (chosen in Sound and languages)',
          'conflict' => ' (its versions are in conflict: Sound and languages)',
          'one_version' => ' (one version of its own)',
          _ => ' (Sound and languages: Each broadcast its own version)',
        }}',
    };
    final summary = [
      // 0.56.5 (F19): the name, else the slot's word, never both ("EL EL - AD")
      for (final b in names)
        b['unused'] == true
            ? '${slotWord('${b['slot']}')}: not used'
            : '${b['name'] ?? slotWord('${b['slot']}')} (${b['language'] ?? '?'}${b.containsKey('phone') ? ', phones only' : ''})',
      'subtitles: ${sub['choice'] ?? '?'}${sub['language'] == null ? '' : ' ${sub['language']}'}',
    ].join(', ');
    final args = {
      'broadcasts': names,
      'choice': sub['choice'],
      'language': sub['language'],
      'conflicts': rec.conflicts,
      'way': way,
      'track_why': ?trackWhy,
      if (rec.liveAuto) 'auto': true,
      if (live != null) 'versions': live.versions,
      if (live != null) 'gains': live.gains,
    };
    // P11u: the player's live mapping of the film's sure versions plays without a Confirm
    if (!rec.confirmed && rec.liveAuto) {
      final lw = liveAudioOf(it, cardChannels: i.show.audio.channels, fileSize: size, layout: usbLayoutOf(i.show)).why;
      if (lw != null) {
        return _r(id, CheckSection.films, title, CheckStatus.warn,
            Msg('check.filmtracks.live_not', 'confirmed: $summary; but ${lw.en}', {...args, 'why': lw.toJson()}), fix);
      }
      return _r(id, CheckSection.films, title, CheckStatus.pass,
          Msg('check.filmtracks.auto', 'its sure versions applied by the player (not confirmed by hand): $summary; plays: $wayEn', args));
    }
    if (!rec.confirmed) {
      return _r(
          id,
          CheckSection.films,
          title,
          CheckStatus.warn,
          Msg('check.filmtracks.unconfirmed',
              'proposed, not confirmed: $summary${rec.conflicts.isEmpty ? '' : '; conflicts: ${rec.conflicts.join('; ')}'}; plays: $wayEn', args),
          fix);
    }
    // A live mapping chosen for another card (or lost) plays one track on every broadcast.
    final lw = liveAudioOf(it, cardChannels: i.show.audio.channels, fileSize: size, layout: usbLayoutOf(i.show)).why;
    if (lw != null && lw.code != 'live.why.unconfirmed') {
      return _r(id, CheckSection.films, title, CheckStatus.warn,
          Msg('check.filmtracks.live_not', 'confirmed: $summary; but ${lw.en}', {...args, 'why': lw.toJson()}), fix);
    }
    return _r(id, CheckSection.films, title, CheckStatus.pass, Msg('check.filmtracks.ok', 'confirmed: $summary; plays: $wayEn', args));
  }

  /// The Greek norms (42 characters a line, 2 lines) in the SRT files the item shows (P3): a
  /// warning only, the film plays all the same. Null when the item shows no readable SRT file.
  ///
  /// Files only (P10): a text track inside the film is not read for it. Its cues are spread through
  /// the whole film between the picture and sound packets (MKV and MP4 keep no subtitle block of
  /// their own), so reading them means reading the whole film from the disk, as the checksum does:
  /// minutes per film on the day of the show. Extract it once (`ffmpeg -i film.mkv -map 0:s:0
  /// film.el.srt`) to check it, or give the item that file.
  CheckResult? _subtitleNorms(PreShowInput i, ShowItem it) {
    final id = 'subnorms:${it.id}',
        title = Msg('check.subnorms.title', '${it.displayTitle}: subtitles within the norms', {'title': it.displayTitle});
    final found = <String>[];
    // Per file with problems: its name, how many subtitles break the norms, of how many, and the
    // first three problems as "number|lines|n" or "number|chars|n".
    final files = <String>[], hits = <int>[], totals = <int>[], firsts = <List<String>>[];
    var checked = 0, cues = 0;
    for (final r in SubRole.values) {
      final s = it.subFile(r);
      if (s == null || !s.toLowerCase().endsWith('.srt')) continue;
      final String text;
      try {
        text = utf8.decode(File(i.show.resolve(s)).readAsBytesSync());
      } catch (_) {
        continue; // not found or not UTF-8: the check above says so
      }
      final c = parseSrt(text);
      checked++;
      cues += c.length;
      final issues = checkNorms(c);
      final n = normsSummary(_name(s), c, issues);
      if (n != null) {
        found.add(n);
        files.add(_name(s));
        hits.add(issues.map((e) => e.number).toSet().length);
        totals.add(c.length);
        firsts.add([
          for (final e in issues.take(3))
            if (RegExp(r'^(\d+) lines$').firstMatch(e.text) case final m?)
              '${e.number}|lines|${m[1]}'
            else if (RegExp(r'(\d+) characters$').firstMatch(e.text) case final m?)
              '${e.number}|chars|${m[1]}'
            else
              '${e.number}|text|${e.text}',
          if (issues.length > 3) '...',
        ]);
      }
    }
    if (checked == 0) return null;
    if (found.isEmpty) {
      return _r(id, CheckSection.films, title, CheckStatus.pass,
          Msg('check.subnorms.ok', '$cues subtitles in $checked file(s): at most 42 characters a line and 2 lines',
              {'cues': cues, 'files': checked}));
    }
    return _r(
        id,
        CheckSection.films,
        title,
        CheckStatus.warn,
        Msg('check.subnorms.warn', found.join('; '), {'files': files, 'hits': hits, 'totals': totals, 'firsts': firsts}),
        const Msg('check.subnorms.fix', 'Ask the subtitler for a corrected file; the film plays all the same (mpv wraps a long line).'));
  }

  static String _name(String p) => p.split(RegExp(r'[\\/]')).last;

  // ---- other systems ---------------------------------------------------------------------------

  /// macOS and Linux (P5): what to check by hand until the probes exist.
  static List<CheckResult> _stubs(String os) {
    const later = 'not built yet (phase P5): check by hand';
    if (os == 'macos') {
      return [
        _r('mac_awake', CheckSection.laptop, const Msg('check.mac_awake.title', 'Keep awake'), CheckStatus.info,
            const Msg('check.mac_awake.detail', '$later: run caffeinate -dims during the show; pmset -g assertions shows it')),
        _r('mac_spaces', CheckSection.laptop, const Msg('check.mac_spaces.title', 'Displays and Spaces'), CheckStatus.info,
            const Msg('check.mac_spaces.detail', '$later: "Displays have separate Spaces" on, the Dock hidden; mpv with --native-fs=no')),
        _r('mac_focus', CheckSection.laptop, const Msg('check.mac_focus.title', 'Notifications'), CheckStatus.info,
            const Msg('check.mac_focus.detail', '$later: a scheduled Focus for the show')),
      ];
    }
    return [
      _r('linux_awake', CheckSection.laptop, const Msg('check.linux_awake.title', 'Keep awake'), CheckStatus.info,
          const Msg('check.linux_awake.detail', '$later: xset s off -dpms; systemd-inhibit --what=idle:sleep:handle-lid-switch')),
      _r('linux_session', CheckSection.laptop, const Msg('check.linux_session.title', 'Display server'), CheckStatus.info,
          const Msg('check.linux_session.detail',
              '$later: prefer X11 or a kiosk compositor (Wayland keeps the screen awake only while the window is visible)')),
    ];
  }

  static CheckResult _r(String id, CheckSection s, Msg title, CheckStatus st, Msg detail, [Msg? fix]) => CheckResult.of(
      id: id,
      section: s,
      title: title,
      status: st,
      detail: detail,
      fix: st == CheckStatus.pass || st == CheckStatus.info ? null : fix);
}

/// Fills in `size` and `sha256` for every film of [show] that exists (`--fill-checksums`).
Future<Show> fillChecksums(Show show, FileHasher hasher, {void Function(String)? progress}) async {
  final items = <ShowItem>[];
  for (final it in show.items) {
    final p = show.resolve(it.film);
    if (it.isIntermission || !File(p).existsSync()) {
      items.add(it);
      continue;
    }
    progress?.call(it.displayTitle);
    items.add(it.copyWith(size: File(p).lengthSync(), sha256: await hasher.sha256(p)));
  }
  return show.copyWith(items: items);
}
