/// The user's own adhan file, copied into the app's storage.
class CustomAdhanFile {
  final String path;
  final String name;

  const CustomAdhanFile(this.path, this.name);
}

/// Why a picked file could not be used, worded for the user.
class AdhanFileException implements Exception {
  final String message;

  const AdhanFileException(this.message);

  @override
  String toString() => message;
}

class AdhanFileService {
  static bool get supportsCustomSound => false;

  static Future<CustomAdhanFile?> pick() async => null;

  static Future<void> delete(String path) async {}
}
