import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../utils/normalizer.dart';

class BrandLogoService {
  static const _collection = 'brand_logos';
  static const _prefsKey = 'brand_logos_cache_json';

  static const Map<String, String> _slugAliases = {
    'ваз': 'lada',
    'лада': 'lada',
    'lada': 'lada',
    'газ': 'gaz',
    'уаз': 'uaz',
    'мерседес': 'mercedes-benz',
    'mercedes': 'mercedes-benz',
    'mercedes-benz': 'mercedes-benz',
    'бмв': 'bmw',
    'тойота': 'toyota',
    'хендай': 'hyundai',
    'хундай': 'hyundai',
    'киа': 'kia',
    'ниссан': 'nissan',
    'форд': 'ford',
    'фольксваген': 'volkswagen',
    'vw': 'volkswagen',
    'шкода': 'skoda',
    'рено': 'renault',
    'шевроле': 'chevrolet',
    'мазда': 'mazda',
    'хонда': 'honda',
    'митсубиси': 'mitsubishi',
    'сузуки': 'suzuki',
    'субару': 'subaru',
    'лексус': 'lexus',
    'ауди': 'audi',
    'опель': 'opel',
    'пежо': 'peugeot',
    'ситроен': 'citroen',
    'чери': 'chery',
    'джили': 'geely',
    'хавал': 'haval',
    'чанган': 'changan',
    'дэу': 'daewoo',
    'рав': 'ravon',
    'geely': 'geely',
    'haval': 'haval',
    'chery': 'chery',
    'exeed': 'exeed',
    'omoda': 'omoda',
    'zeekr': 'zeekr',
    'li': 'li-auto',
    'lixiang': 'li-auto',
    'byd': 'byd',
    'tank': 'tank',
  };

  Future<Map<String, String>> loadCachedLogos() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return decoded.map((k, v) => MapEntry(k.toString(), v.toString()));
    } catch (_) {
      return {};
    }
  }

  Future<void> saveCachedLogos(Map<String, String> map) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode(map));
    } catch (_) {}
  }

  Future<Map<String, String>> fetchFromFirestore() async {
    try {
      final snap = await FirebaseFirestore.instance.collection(_collection).get();
      final result = <String, String>{};
      for (final doc in snap.docs) {
        final url = (doc.data()['photoUrl'] ?? '').toString().trim();
        if (url.isNotEmpty) {
          result[doc.id] = url;
        }
      }
      await saveCachedLogos(result);
      return result;
    } catch (_) {
      return loadCachedLogos();
    }
  }

  Future<void> saveBrandLogo(String brand, String photoUrl) async {
    final norm = normalizeText(brand);
    if (norm.isEmpty) return;
    await FirebaseFirestore.instance.collection(_collection).doc(norm).set({
      'brand': brand.trim(),
      'brandNormalized': norm,
      'photoUrl': photoUrl.trim(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    final cached = await loadCachedLogos();
    cached[norm] = photoUrl.trim();
    await saveCachedLogos(cached);
  }

  /// Returns custom Firestore logo URL if present, otherwise a best-effort dataset URL.
  String resolveLogoUrl(String brand, Map<String, String> customLogos) {
    final norm = normalizeText(brand);
    final custom = customLogos[norm];
    if (custom != null && custom.isNotEmpty) return custom;

    final slug = _slugAliases[norm] ??
        norm.replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-|-$'), '');
    if (slug.isEmpty) return '';
    return 'https://raw.githubusercontent.com/filippofilip95/car-logos-dataset/master/logos/thumb/$slug.png';
  }
}
