import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

class AudioCacheHelper {
  static const MethodChannel _platformChannel =
      MethodChannel('com.sakeenah.sakeenah/updater');
  static String? _resolvedRootPath;
  static final Map<String, Future<bool>> _inFlight = {};

  static Future<Directory> _rootCacheDir() async {
    if (_resolvedRootPath != null) {
      final cached = Directory(_resolvedRootPath!);
      if (!await cached.exists()) {
        await cached.create(recursive: true);
      }
      return cached;
    }

    String? basePath;

    if (Platform.isAndroid) {
      try {
        final dirs = await _platformChannel
            .invokeMapMethod<String, String>('getStoragePaths');
        final filesDir = dirs?['filesDir'];
        if (filesDir != null && filesDir.isNotEmpty) {
          basePath =
              '$filesDir${Platform.pathSeparator}sakeenah_cache${Platform.pathSeparator}audio';
        }
      } on MissingPluginException {
        // Headless test fallback below.
      } catch (_) {}
    }

    if (basePath == null) {
      final home =
          Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
      final legacyPath = (home != null && home.isNotEmpty)
          ? '$home${Platform.pathSeparator}.sakeenah_cache${Platform.pathSeparator}audio'
          : null;

      if (legacyPath != null && await Directory(legacyPath).exists()) {
        basePath = legacyPath;
      } else if (Platform.isWindows) {
        final localAppData = Platform.environment['LOCALAPPDATA'];
        if (localAppData != null && localAppData.isNotEmpty) {
          basePath =
              '$localAppData${Platform.pathSeparator}Sakeenah${Platform.pathSeparator}cache${Platform.pathSeparator}audio';
        }
      } else if (Platform.isLinux) {
        final xdgData = Platform.environment['XDG_DATA_HOME'];
        if (xdgData != null && xdgData.isNotEmpty) {
          basePath = '$xdgData/sakeenah/audio';
        } else if (home != null && home.isNotEmpty) {
          basePath = '$home/.local/share/sakeenah/audio';
        }
      } else if (Platform.isMacOS && home != null && home.isNotEmpty) {
        basePath = '$home/Library/Application Support/Sakeenah/audio';
      }

      basePath ??= legacyPath ??
          '${Directory.systemTemp.path}${Platform.pathSeparator}sakeenah_audio';
    }

    _resolvedRootPath = basePath;
    final dir = Directory(basePath);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  static Future<Directory> _cacheDir(String reciter) async {
    final safeReciter = reciter.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final root = await _rootCacheDir();
    final dir = Directory('${root.path}${Platform.pathSeparator}$safeReciter');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Whether a finished download is whole: more than a stub, and as long as
  /// the server's Content-Length said when it sent one ([expected] <= 0
  /// when it did not).
  static bool isCompleteDownload({
    required int received,
    required int expected,
    int minimumBytes = 4097,
  }) {
    if (received < minimumBytes) return false;
    if (expected > 0 && received < expected) return false;
    return true;
  }

  static bool _isValidAudioContentType(String? contentType) {
    if (contentType == null || contentType.trim().isEmpty) return true;
    final ct = contentType.toLowerCase();
    if (ct.contains('text/html') ||
        ct.contains('application/json') ||
        ct.contains('text/plain') ||
        ct.contains('application/xml')) {
      return false;
    }
    return true;
  }

  static Future<String?> getCachedAyahFilePath(
    String reciter,
    int globalAyahNumber,
  ) async {
    try {
      final dir = await _cacheDir(reciter);
      final file =
          File('${dir.path}${Platform.pathSeparator}$globalAyahNumber.mp3');
      if (await file.exists() && await file.length() > 512) {
        return file.path;
      }
    } catch (_) {}
    return null;
  }

  static Future<bool> downloadAyahToCache(
    String reciter,
    int globalAyahNumber,
    String url,
  ) async {
    final flightKey = 'ayah_${reciter}_$globalAyahNumber';
    final active = _inFlight[flightKey];
    if (active != null) return active;

    final future = _downloadAyahInternal(reciter, globalAyahNumber, url);
    _inFlight[flightKey] = future;
    try {
      return await future;
    } finally {
      _inFlight.remove(flightKey);
    }
  }

  static Future<bool> _downloadAyahInternal(
    String reciter,
    int globalAyahNumber,
    String url,
  ) async {
    File? partFile;
    try {
      final existing = await getCachedAyahFilePath(reciter, globalAyahNumber);
      if (existing != null) return true;
      final dir = await _cacheDir(reciter);
      final finalPath =
          '${dir.path}${Platform.pathSeparator}$globalAyahNumber.mp3';
      partFile = File('$finalPath.part');
      final response = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 20));
      if (response.statusCode == 200 &&
          _isValidAudioContentType(response.headers['content-type']) &&
          isCompleteDownload(
            received: response.bodyBytes.length,
            expected: response.contentLength ?? 0,
            minimumBytes: 513,
          )) {
        await partFile.writeAsBytes(response.bodyBytes, flush: true);
        final target = File(finalPath);
        if (await target.exists()) await target.delete();
        await partFile.rename(finalPath);
        return true;
      }
      if (await partFile.exists()) await partFile.delete();
    } catch (_) {
      try {
        if (partFile != null && await partFile.exists()) {
          await partFile.delete();
        }
      } catch (_) {}
    }
    return false;
  }

  /// Fast single directory scan returning all cached global ayah numbers for [reciter].
  static Future<Set<int>> getCachedAyahSet(String reciter) async {
    final result = <int>{};
    try {
      final dir = await _cacheDir(reciter);
      if (!await dir.exists()) return result;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        if (!name.endsWith('.mp3') || name.startsWith('surah_')) continue;
        final idStr = name.substring(0, name.length - 4);
        final id = int.tryParse(idStr);
        if (id != null && await entity.length() > 512) {
          result.add(id);
        }
      }
    } catch (_) {}
    return result;
  }

  static Future<int> getCachedSurahCount(
    String reciter,
    List<int> globalAyahNumbers,
  ) async {
    final cached = await getCachedAyahSet(reciter);
    int count = 0;
    for (final num in globalAyahNumbers) {
      if (cached.contains(num)) count++;
    }
    return count;
  }

  static Future<Set<int>> getCachedMujawwadSurahSet(String reciter) async {
    final result = <int>{};
    try {
      final dir = await _cacheDir(reciter);
      if (!await dir.exists()) return result;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        if (!name.startsWith('surah_') || !name.endsWith('.mp3')) continue;
        final idStr = name.substring(6, name.length - 4);
        final sNum = int.tryParse(idStr);
        if (sNum != null && await entity.length() > 4096) {
          result.add(sNum);
        }
      }
    } catch (_) {}
    return result;
  }

  static Future<String?> getCachedSurahFilePath(
    String reciter,
    int surahNumber,
  ) async {
    try {
      final dir = await _cacheDir(reciter);
      final file = File(
        '${dir.path}${Platform.pathSeparator}surah_${surahNumber.clamp(1, 114)}.mp3',
      );
      if (await file.exists() && await file.length() > 4096) {
        return file.path;
      }
    } catch (_) {}
    return null;
  }

  static Future<bool> downloadSurahFileToCache(
    String reciter,
    int surahNumber,
    String url, {
    void Function(int receivedBytes, int totalBytes)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final clamped = surahNumber.clamp(1, 114);
    final flightKey = 'surah_${reciter}_$clamped';
    final active = _inFlight[flightKey];
    if (active != null) return active;

    final future = _downloadSurahInternal(
      reciter,
      clamped,
      url,
      onProgress: onProgress,
      isCancelled: isCancelled,
    );
    _inFlight[flightKey] = future;
    try {
      return await future;
    } finally {
      _inFlight.remove(flightKey);
    }
  }

  static Future<bool> _downloadSurahInternal(
    String reciter,
    int surahNumber,
    String url, {
    void Function(int receivedBytes, int totalBytes)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final client = http.Client();
    IOSink? sink;
    File? partFile;
    try {
      final existing = await getCachedSurahFilePath(reciter, surahNumber);
      if (existing != null) return true;
      final dir = await _cacheDir(reciter);
      final finalPath =
          '${dir.path}${Platform.pathSeparator}surah_$surahNumber.mp3';
      partFile = File('$finalPath.part');

      final request = http.Request('GET', Uri.parse(url));
      final response =
          await client.send(request).timeout(const Duration(seconds: 30));
      if (response.statusCode != 200 ||
          !_isValidAudioContentType(response.headers['content-type'])) {
        return false;
      }

      final totalBytes = response.contentLength ?? 0;
      int received = 0;
      final fileSink = partFile.openWrite();
      sink = fileSink;

      await for (final chunk
          in response.stream.timeout(const Duration(seconds: 30))) {
        if (isCancelled != null && isCancelled()) {
          await fileSink.close();
          sink = null;
          if (await partFile.exists()) await partFile.delete();
          return false;
        }
        fileSink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, totalBytes);
      }

      await fileSink.flush();
      await fileSink.close();
      sink = null;

      // A dropped connection can end the stream early without an error;
      // such a file would play cut off, so it is not kept.
      if (!isCompleteDownload(received: received, expected: totalBytes)) {
        if (await partFile.exists()) await partFile.delete();
        return false;
      }

      final target = File(finalPath);
      if (await target.exists()) await target.delete();
      await partFile.rename(finalPath);
      return true;
    } catch (_) {
      try {
        await sink?.close();
        if (partFile != null && await partFile.exists()) {
          await partFile.delete();
        }
      } catch (_) {}
    } finally {
      client.close();
    }
    return false;
  }

  static Future<({int filesCount, int totalBytes})> getCacheStats([
    String? reciter,
  ]) async {
    try {
      final dir = reciter != null
          ? await _cacheDir(reciter)
          : await _rootCacheDir();
      if (!await dir.exists()) return (filesCount: 0, totalBytes: 0);
      int count = 0;
      int bytes = 0;
      await for (final entity in dir.list(recursive: true, followLinks: false)) {
        if (entity is File && entity.path.endsWith('.mp3')) {
          count++;
          bytes += await entity.length();
        }
      }
      return (filesCount: count, totalBytes: bytes);
    } catch (_) {
      return (filesCount: 0, totalBytes: 0);
    }
  }

  static Future<void> clearCache([String? reciter]) async {
    try {
      final dir = reciter != null
          ? await _cacheDir(reciter)
          : await _rootCacheDir();
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {}
  }
}
