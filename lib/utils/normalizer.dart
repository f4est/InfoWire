import 'dart:convert';
import 'package:crypto/crypto.dart';

/// Normalizes a string: trims, lowercases, replaces ё -> е,
/// unifies dashes to '-', and collapses whitespace.
String normalizeText(String? value) {
  if (value == null) return '';
  return value
      .trim()
      .toLowerCase()
      .replaceAll('ё', 'е')
      .replaceAll(RegExp(r'[–—−]'), '-')
      .replaceAll(RegExp(r'\s+'), ' ');
}

/// Builds normalized key "brand|model|year" and deterministic 32-char SHA-256 docId.
({String key, String docId, String normBrand, String normModel, String normYear})
    buildDocKeyAndId(String brand, String model, String year) {
  final normBrand = normalizeText(brand);
  final normModel = normalizeText(model);
  final normYear = normalizeText(year);
  final key = '$normBrand|$normModel|$normYear';
  final digest = sha256.convert(utf8.encode(key)).toString();
  return (
    key: key,
    docId: digest.substring(0, 32),
    normBrand: normBrand,
    normModel: normModel,
    normYear: normYear,
  );
}

/// Splits a raw wire or side string into normalized variants while keeping raw text.
({String raw, String normalized, List<String> variants}) parseFieldWithRaw(
  String? rawValue,
) {
  final raw = (rawValue ?? '').trim();
  if (raw.isEmpty) {
    return (raw: '', normalized: '', variants: <String>[]);
  }
  final normalized = normalizeText(raw);
  final parts = normalized
      .split(RegExp(r'(?:\s*[,;/]\s*|\s+или\s+)', caseSensitive: false))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toSet()
      .toList();
  return (raw: raw, normalized: normalized, variants: parts);
}
