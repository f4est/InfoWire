import 'package:flutter/material.dart';
import 'normalizer.dart';

/// Extracts primary wire colors from Russian color descriptions for visual badges.
List<Color> detectWireColors(String rawText) {
  final text = normalizeText(rawText);
  if (text.isEmpty) return const [];

  final palette = <String, Color>{
    'красн': const Color(0xFFEF4444),
    'син': const Color(0xFF3B82F6),
    'голуб': const Color(0xFF38BDF8),
    'зел': const Color(0xFF22C55E),
    'желт': const Color(0xFFEAB308),
    'бел': const Color(0xFFF8FAFC),
    'черн': const Color(0xFF1E293B),
    'корич': const Color(0xFF92400E),
    'оранж': const Color(0xFFF97316),
    'сер': const Color(0xFF94A3B8),
    'розов': const Color(0xFFEC4899),
    'фиолет': const Color(0xFFA855F7),
    'сирен': const Color(0xFFA855F7),
    'салат': const Color(0xFF84CC16),
    'бежев': const Color(0xFFD6D3D1),
  };

  final found = <Color>[];
  for (final entry in palette.entries) {
    if (text.contains(entry.key) && !found.contains(entry.value)) {
      found.add(entry.value);
      if (found.length >= 2) break;
    }
  }
  return found;
}
