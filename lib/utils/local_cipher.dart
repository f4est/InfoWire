import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';

/// Fast device-bound stream cipher + HMAC integrity check using package:crypto.
/// Protects local offline caches from being read directly on rooted devices.
class LocalCipher {
  static const _prefix = 'IWENC1:';
  static const _appPepper = 'InfoWire_Local_Cache_Key_2026';

  static String encryptText(String plainText, String deviceSecret) {
    final rand = Random.secure();
    final nonce = Uint8List.fromList(List<int>.generate(16, (_) => rand.nextInt(256)));
    final key = _deriveKey(deviceSecret);
    final plainBytes = utf8.encode(plainText);
    final cipherBytes = _xorKeystream(plainBytes, key, nonce);

    final mac = Hmac(sha256, key).convert([...nonce, ...cipherBytes]).bytes;
    final payload = Uint8List.fromList([...nonce, ...mac.take(16), ...cipherBytes]);
    return '$_prefix${base64Encode(payload)}';
  }

  static String? decryptText(String stored, String deviceSecret) {
    final trimmed = stored.trim();
    if (trimmed.isEmpty) return null;

    // Backwards-compatible migration for legacy unencrypted JSON caches
    if (!trimmed.startsWith(_prefix)) {
      if (trimmed.startsWith('[') || trimmed.startsWith('{')) {
        return trimmed;
      }
      return null;
    }

    try {
      final raw = base64Decode(trimmed.substring(_prefix.length));
      if (raw.length < 32) return null;

      final nonce = raw.sublist(0, 16);
      final macTag = raw.sublist(16, 32);
      final cipherBytes = raw.sublist(32);
      final key = _deriveKey(deviceSecret);

      final expectedMac =
          Hmac(sha256, key).convert([...nonce, ...cipherBytes]).bytes;
      for (int i = 0; i < 16; i++) {
        if (macTag[i] != expectedMac[i]) return null;
      }

      final plainBytes = _xorKeystream(cipherBytes, key, nonce);
      return utf8.decode(plainBytes);
    } catch (_) {
      return null;
    }
  }

  static List<int> _deriveKey(String deviceSecret) {
    return sha256.convert(utf8.encode('$_appPepper:$deviceSecret')).bytes;
  }

  static Uint8List _xorKeystream(
    List<int> input,
    List<int> key,
    List<int> nonce,
  ) {
    final out = Uint8List(input.length);
    int offset = 0;
    int counter = 0;

    while (offset < input.length) {
      final counterBytes = [
        (counter >> 24) & 0xFF,
        (counter >> 16) & 0xFF,
        (counter >> 8) & 0xFF,
        counter & 0xFF,
      ];
      final block = Hmac(sha256, key).convert([...nonce, ...counterBytes]).bytes;
      final chunkLen = (input.length - offset) < block.length
          ? (input.length - offset)
          : block.length;
      for (int i = 0; i < chunkLen; i++) {
        out[offset + i] = input[offset + i] ^ block[i];
      }
      offset += chunkLen;
      counter++;
    }
    return out;
  }
}
