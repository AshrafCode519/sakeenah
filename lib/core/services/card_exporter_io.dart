import 'dart:io';
import 'dart:typed_data';

class CardExporter {
  static Future<String?> savePngCard(Uint8List bytes, String fileName) async {
    try {
      final home =
          Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
      Directory? targetDir;
      if (home != null && home.isNotEmpty) {
        final pictures = Directory(
          '$home${Platform.pathSeparator}Pictures${Platform.pathSeparator}Sakeenah',
        );
        if (await Directory('$home${Platform.pathSeparator}Pictures').exists()) {
          if (!await pictures.exists()) {
            await pictures.create(recursive: true);
          }
          targetDir = pictures;
        } else {
          final downloads = Directory('$home${Platform.pathSeparator}Downloads');
          if (await downloads.exists()) {
            targetDir = downloads;
          }
        }
      }
      targetDir ??= Directory.systemTemp;
      final safeName = fileName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final file = File('${targetDir.path}${Platform.pathSeparator}$safeName');
      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    } catch (_) {
      return null;
    }
  }
}
