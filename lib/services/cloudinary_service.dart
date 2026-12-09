import 'dart:convert';
import 'dart:io';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

class CloudinaryService {
  /// Compresses [sourceFile] locally and uploads it to Cloudinary (unsigned).
  /// Returns the HTTPS secure_url on success, or throws an informative error.
  Future<String> compressAndUpload({
    required File sourceFile,
    required String cloudName,
    required String uploadPreset,
    int maxDimension = 1080,
    int quality = 62,
  }) async {
    if (cloudName.trim().isEmpty || uploadPreset.trim().isEmpty) {
      throw Exception(
        'Укажите Cloudinary Cloud Name и Upload Preset в Настройках.',
      );
    }

    final tempDir = await getTemporaryDirectory();
    final targetPath =
        '${tempDir.path}/upload_${DateTime.now().millisecondsSinceEpoch}.webp';

    final compressed = await FlutterImageCompress.compressAndGetFile(
      sourceFile.absolute.path,
      targetPath,
      minWidth: maxDimension,
      minHeight: maxDimension,
      quality: quality,
      format: CompressFormat.webp,
    );

    final fileToUpload = compressed != null ? File(compressed.path) : sourceFile;

    final uri = Uri.parse(
      'https://api.cloudinary.com/v1_1/${cloudName.trim()}/image/upload',
    );

    final request = http.MultipartRequest('POST', uri)
      ..fields['upload_preset'] = uploadPreset.trim()
      ..files.add(await http.MultipartFile.fromPath('file', fileToUpload.path));

    final streamed = await request.send().timeout(const Duration(seconds: 30));
    final body = await streamed.stream.bytesToString();

    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      throw Exception('Ошибка загрузки фото (${streamed.statusCode}): $body');
    }

    final json = jsonDecode(body) as Map<String, dynamic>;
    final secureUrl = json['secure_url']?.toString();
    if (secureUrl == null || secureUrl.isEmpty) {
      throw Exception('Cloudinary не вернул secure_url');
    }
    return secureUrl;
  }
}
