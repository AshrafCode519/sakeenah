import 'dart:typed_data';

class CardExporter {
  static Future<String?> savePngCard(Uint8List bytes, String fileName) async =>
      null;

  static Future<bool> shareText(String title, String text) async => false;

  static Future<bool> sharePngCard(
    Uint8List bytes,
    String fileName, {
    String? caption,
  }) async =>
      false;
}
