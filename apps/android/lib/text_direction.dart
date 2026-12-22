import 'package:flutter/widgets.dart';

// Right-to-left scripts: Hebrew, Arabic, Syriac, Thaana, NKo, Samaritan,
// Mandaic and their presentation forms, plus the supplementary RTL blocks.
final _rtl = RegExp(
  r'[֐-ࣿיִ-﷿ﹰ-﻿\u{10800}-\u{10FFF}\u{1E800}-\u{1EFFF}]',
  unicode: true,
);
final _letter = RegExp(r'\p{L}', unicode: true);

/// The direction of [text] from its first strong letter, as Android and
/// browsers do for user text, or null when it has no letters, so the
/// surrounding direction applies. Message text follows its own language,
/// not the app's, so "Hello?" stays "Hello?" in the Arabic interface.
TextDirection? contentDirection(String text) {
  for (final rune in text.runes) {
    final char = String.fromCharCode(rune);
    if (_rtl.hasMatch(char)) return TextDirection.rtl;
    if (_letter.hasMatch(char)) return TextDirection.ltr;
  }
  return null;
}
