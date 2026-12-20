// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.50.0 (P16, item 31's leftover; the design audit's rule "a 32 px search field only for filters"): the one search
/// field of the player (the music list, the Panels list, the Keys group and the search over all settings): 32 px high,
/// the magnifier on the left, the hint inside, a clear button once something is typed; Esc gives the keys back at once
/// ([onEscape]: during a show the next key is BLACKOUT's, never a letter), the text stays.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/skin.dart';

class SearchField extends StatelessWidget {
  const SearchField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    this.focusNode,
    this.autofocus = false,
    this.clearTip,
    this.onEscape,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final FocusNode? focusNode;
  final bool autofocus;

  /// The clear button's tooltip (null: no clear button).
  final String? clearTip;

  /// Esc in an empty field (e.g. unfocus).
  final VoidCallback? onEscape;
  final ValueChanged<String>? onSubmitted;

  static const height = 32.0;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): ?onEscape},
      child: SizedBox(
        height: height,
        child: ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (context, v, _) => TextField(
            controller: controller,
            focusNode: focusNode,
            autofocus: autofocus,
            style: k.text(k.t.bodySmall, k.c.textPrimary),
            textAlignVertical: TextAlignVertical.center,
            decoration: InputDecoration(
              isDense: true,
              hintText: hint,
              prefixIcon: const Icon(Icons.search_rounded, size: 18),
              prefixIconConstraints: const BoxConstraints(minWidth: 32, minHeight: height),
              suffixIcon: clearTip == null || v.text.isEmpty
                  ? null
                  : IconButton(
                      key: const Key('search-clear'),
                      tooltip: clearTip,
                      iconSize: 16,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () {
                        controller.clear();
                        onChanged('');
                      },
                    ),
              suffixIconConstraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              contentPadding: EdgeInsets.symmetric(vertical: 0, horizontal: k.s.s),
            ),
            onChanged: onChanged,
            onSubmitted: onSubmitted,
          ),
        ),
      ),
    );
  }
}
