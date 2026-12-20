// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The show file's `holding_slide` (P4, the design notes of the player "The holding slide"): kept apart from
/// the slide's making so the show model needs nothing but this.
library;

import 'dart:convert';

/// The show file's `holding_slide`.
class HoldingSlideConfig {
  const HoldingSlideConfig({
    this.on = true,
    this.title,
    this.wifiName,
    this.appUrl,
    this.venueName,
    this.width = 1920,
    this.height = 1080,
    this.extra = const {},
  });

  final bool on;

  /// The slide's title; null = the show's title.
  final String? title;

  /// Overrides of the kit's venue details (`info.venue`); null = the kit's, or ADR-0012's defaults
  /// while the kit has not been heard.
  final String? wifiName;
  final String? appUrl;
  final String? venueName;

  /// The picture's size in pixels (the projector's mode; mpv scales it to fit).
  final int width;
  final int height;
  final Map<String, Object?> extra;

  /// 0.39.0 (P12f): the next film's cover beside its title (when it has one); `"next_cover": false` turns it off.
  bool get nextCover => extra['next_cover'] != false;

  static const keys = {'on', 'title', 'wifi_name', 'app_url', 'venue_name', 'width', 'height'};

  Map<String, Object?> toJson() => {
        ...extra,
        'on': on,
        'title': title,
        'wifi_name': wifiName,
        'app_url': appUrl,
        'venue_name': venueName,
        'width': width,
        'height': height,
      };

  /// The loader's rules; each problem names its field.
  static HoldingSlideConfig? parse(Object? v, List<String> p) {
    if (v == null) return null;
    if (v is! Map<String, Object?>) {
      p.add('holding_slide: must be an object {"on", "title", "wifi_name", "app_url", "venue_name", "width", "height"} or null');
      return null;
    }
    final before = p.length;
    final on = v['on'] ?? true;
    if (on is! bool) p.add('holding_slide.on: ${jsonEncode(on)} must be true or false');
    String? text(String key, {int? maxBytes}) {
      final x = v[key];
      if (x == null) return null;
      if (x is! String || x.trim().isEmpty) {
        p.add('holding_slide.$key: ${jsonEncode(x)} must be text or null (null = Inclusia\'s)');
        return null;
      }
      if (maxBytes != null && utf8.encode(x).length > maxBytes) p.add('holding_slide.$key: longer than $maxBytes bytes');
      return x;
    }

    final title = text('title');
    final wifi = text('wifi_name', maxBytes: 32);
    final url = text('app_url', maxBytes: 256);
    if (url != null && !RegExp(r'^https?://\S+$').hasMatch(url)) {
      p.add('holding_slide.app_url: "$url" must start with http:// or https://');
    }
    final venue = text('venue_name', maxBytes: 64);
    int size(String key, int lo, int hi, int def) {
      final x = v[key];
      if (x == null) return def;
      if (x is! int || x < lo || x > hi) {
        p.add('holding_slide.$key: ${jsonEncode(x)} must be a whole number $lo..$hi (pixels)');
        return def;
      }
      return x;
    }

    final w = size('width', 640, 7680, 1920);
    final h = size('height', 360, 4320, 1080);
    if (p.length != before) return null;
    return HoldingSlideConfig(
      on: on as bool,
      title: title,
      wifiName: wifi,
      appUrl: url,
      venueName: venue,
      width: w,
      height: h,
      extra: {for (final e in v.entries) if (!keys.contains(e.key)) e.key: e.value},
    );
  }
}

/// The file names of the holding slides the player writes (`ecoframes-holding-slide-<key>.png`).
const slidePrefix = 'ecoframes-holding-slide-';

/// True when [path] is a holding slide the player wrote: a restarted app sees one in mpv and knows
/// it is the holding picture.
bool isSlidePath(String path) {
  final name = path.split(RegExp(r'[\\/]')).last;
  return name.startsWith(slidePrefix) && name.endsWith('.png');
}
