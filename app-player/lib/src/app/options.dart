// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The command line (the design notes of the player "Try it").
///
///   `--show FILE`   open this show file (else the last one)
///   --rehearsal     one screen: mpv in a 640x360 window with no sound (--ao=null)
///   `--mpv PATH`    the mpv to start (else the one next to the app, the show file's `mpv`,
///                   $AURACAST_MPV or the pinned folders, as show.ps1)
///   --smoke         start the screen without mpv and without the kit, then exit 0 (build check); it
///                   also prints the mpv it would start and that mpv's version
///   `--smoke-out FILE`  with --smoke: the same as JSON in FILE (the festival package's check, P7)
///   `--report LOG`  write the report of a show log (show-YYYY-MM-DD.jsonl) next to it and exit
///   `--fill-checksums SHOW`  write every film's size and sha256 into the show file and exit
///   `--source N`    open item N (1 = the first) in the source viewer at start (P11b; for checks and
///                   the cost measurement, as a double click on it would)
///   --laptop-check  Prepare this laptop at start (the Start-menu shortcut EcoFrames Laptop Check), no show
///   --training      training mode (0.49.0, item 14b; the Start-menu shortcut EcoFrames Training): a rehearsal (no
///                   sound, a small window) on a pretend Inclusia that the player starts on 127.0.0.1, with the five
///                   timed tasks; its own state folder and mpv endpoints, never the kit
class AppOptions {
  const AppOptions(
      {this.showPath,
      this.rehearsal = false,
      this.mpvPath,
      this.smoke = false,
      this.smokeOut,
      this.reportOf,
      this.fillChecksums,
      this.sourceItem,
      this.laptopCheck = false,
      this.training = false});

  final String? showPath;
  final bool rehearsal;
  final String? mpvPath;
  final bool smoke;
  final String? smokeOut;
  final String? reportOf;
  final String? fillChecksums;

  /// P11b: the item (0-based) to open in the source viewer at start.
  final int? sourceItem;

  /// 0.49.0 (P15, item 30): the Start-menu shortcut EcoFrames Laptop Check: Prepare this laptop opens at start, no
  /// show; closing it ends the app.
  final bool laptopCheck;

  /// 0.49.0 (P15, item 14b): training mode; always a rehearsal too ([rehearsal] is true).
  final bool training;

  static AppOptions parse(List<String> args) {
    String? show;
    String? mpv;
    String? report;
    String? fill;
    String? smokeOut;
    int? source;
    var rehearsal = false;
    var smoke = false;
    var laptopCheck = false;
    var training = false;
    for (var i = 0; i < args.length; i++) {
      switch (args[i]) {
        case '--show' when i + 1 < args.length:
          show = args[++i];
        case '--mpv' when i + 1 < args.length:
          mpv = args[++i];
        case '--report' when i + 1 < args.length:
          report = args[++i];
        case '--smoke-out' when i + 1 < args.length:
          smokeOut = args[++i];
        case '--fill-checksums' when i + 1 < args.length:
          fill = args[++i];
        case '--source' when i + 1 < args.length:
          final n = int.tryParse(args[++i]);
          source = n == null || n < 1 ? null : n - 1;
        case '--rehearsal':
          rehearsal = true;
        case '--smoke':
          smoke = true;
        case '--laptop-check':
          laptopCheck = true;
        case '--training':
          training = true;
          rehearsal = true;
        default:
          if (!args[i].startsWith('--') && show == null) show = args[i];
      }
    }
    return AppOptions(
        showPath: show,
        rehearsal: rehearsal,
        mpvPath: mpv,
        smoke: smoke,
        smokeOut: smokeOut,
        reportOf: report,
        fillChecksums: fill,
        sourceItem: source,
        laptopCheck: laptopCheck,
        training: training);
  }
}
