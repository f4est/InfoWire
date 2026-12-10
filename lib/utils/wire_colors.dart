import 'package:flutter/material.dart';
import 'normalizer.dart';

class WireColorSpec {
  final Color primary;
  final Color? stripe;

  const WireColorSpec({required this.primary, this.stripe});
}

const Map<String, Color> _wirePalette = {
  'красн': Color(0xFFEF4444),
  'син': Color(0xFF2563EB),
  'голуб': Color(0xFF38BDF8),
  'зел': Color(0xFF22C55E),
  'желт': Color(0xFFEAB308),
  'бел': Color(0xFFF8FAFC),
  'черн': Color(0xFF1E293B),
  'корич': Color(0xFF92400E),
  'оранж': Color(0xFFF97316),
  'сер': Color(0xFF94A3B8),
  'розов': Color(0xFFEC4899),
  'фиолет': Color(0xFFA855F7),
  'сирен': Color(0xFFA855F7),
  'салат': Color(0xFF84CC16),
  'бежев': Color(0xFFD6D3D1),
  'бирюз': Color(0xFF14B8A6),
  'золот': Color(0xFFD97706),
};

final RegExp _variantSplitRegex = RegExp(r'(?:\s*,\s*|\s+или\s+)');
final Map<String, WireColorSpec?> _wireColorCache = {};

/// Parses a Russian wire color description (e.g. "синий/белый",
/// "черный с красной полосой", "зелено-желтый") preserving mention order.
WireColorSpec? parseWireColorSpec(String rawText) {
  if (_wireColorCache.containsKey(rawText)) {
    return _wireColorCache[rawText];
  }

  final text = normalizeText(rawText);
  if (text.isEmpty) {
    if (_wireColorCache.length >= 500) _wireColorCache.clear();
    _wireColorCache[rawText] = null;
    return null;
  }

  // Take first variant if multiple separated by comma or "или"
  final firstVariant = text.split(_variantSplitRegex).first.trim();
  final target = firstVariant.isNotEmpty ? firstVariant : text;

  final matches = <({int index, Color color})>[];
  for (final entry in _wirePalette.entries) {
    final idx = target.indexOf(entry.key);
    if (idx >= 0) {
      matches.add((index: idx, color: entry.value));
    }
  }

  if (matches.isEmpty) {
    if (_wireColorCache.length >= 500) _wireColorCache.clear();
    _wireColorCache[rawText] = null;
    return null;
  }
  matches.sort((a, b) => a.index.compareTo(b.index));

  final primary = matches.first.color;
  Color? stripe;
  for (final m in matches.skip(1)) {
    if (m.color != primary) {
      stripe = m.color;
      break;
    }
  }

  final spec = WireColorSpec(primary: primary, stripe: stripe);
  if (_wireColorCache.length >= 500) _wireColorCache.clear();
  _wireColorCache[rawText] = spec;
  return spec;
}

/// Kept for backwards compatibility where a simple list of colors is needed.
List<Color> detectWireColors(String rawText) {
  final spec = parseWireColorSpec(rawText);
  if (spec == null) return const [];
  return [spec.primary, if (spec.stripe != null) spec.stripe!];
}
