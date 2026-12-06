import 'dart:convert';
import 'package:flutter/services.dart';
import '../../models/ayah_model.dart';
import '../../models/surah_model.dart';
import '../../data/quran_data.dart';
import '../utils/arabic_numbers.dart';
import 'gzip_decoder.dart';
import 'storage_service.dart';

class QuranSearchResult {
  final SurahModel surah;
  final int ayahNumberInSurah;
  final int globalAyahNumber;
  final int pageNumber;
  final int juz;
  final String text;

  const QuranSearchResult({
    required this.surah,
    required this.ayahNumberInSurah,
    required this.globalAyahNumber,
    required this.pageNumber,
    required this.juz,
    required this.text,
  });
}

enum MushafLineType {
  text,
  surahHeader,
  basmalah,
  ornamentHeader,
}

class MushafLineSegment {
  final String text;
  final bool isVerseMarker;
  final int? verseNumber;
  final int surahNumber;
  final int ayahNumberInSurah;
  final int globalAyahNumber;

  const MushafLineSegment({
    required this.text,
    this.isVerseMarker = false,
    this.verseNumber,
    required this.surahNumber,
    required this.ayahNumberInSurah,
    this.globalAyahNumber = 0,
  });
}

class MushafLineData {
  final int lineIndex; // 0..14
  final MushafLineType type;
  final SurahModel? surah;
  final List<MushafLineSegment> segments;
  final String rawText;

  const MushafLineData({
    required this.lineIndex,
    required this.type,
    this.surah,
    this.segments = const [],
    this.rawText = '',
  });
}

class SajdahReference {
  final int surahNumber;
  final int ayahNumber;
  final int pageNumber;

  const SajdahReference({
    required this.surahNumber,
    required this.ayahNumber,
    required this.pageNumber,
  });

  SurahModel get surah => QuranData.allSurahs[(surahNumber - 1).clamp(0, 113)];
}

class Quran15LinesService {
  static Quran15LinesService? _instance;
  static List<List<String>>? _cachedPages;
  static final Map<int, String> _fullAyahTexts = {};
  static final Map<int, String> _normalizedAyahTexts = {};
  static final Map<int, String> _normalizedQuranTexts = {};
  static final Map<int, List<String>> _searchWordsBase = {};
  static final Map<int, List<String>> _searchWordsImlaei = {};
  static final Map<int, int> _ayahPageMap = {};
  static final Map<int, String> _tafseerCache = {};
  static List<String>? _bundledMuyassarTafseer;
  static final Map<String, String> _editionTafseerCache = {};
  static Future<void>? _initFuture;
  static bool _isInitialized = false;

  static const List<SajdahReference> sajdahReferences = [
    SajdahReference(surahNumber: 7, ayahNumber: 206, pageNumber: 176),
    SajdahReference(surahNumber: 13, ayahNumber: 15, pageNumber: 251),
    SajdahReference(surahNumber: 16, ayahNumber: 50, pageNumber: 272),
    SajdahReference(surahNumber: 17, ayahNumber: 109, pageNumber: 293),
    SajdahReference(surahNumber: 19, ayahNumber: 58, pageNumber: 309),
    SajdahReference(surahNumber: 22, ayahNumber: 18, pageNumber: 334),
    SajdahReference(surahNumber: 22, ayahNumber: 77, pageNumber: 341),
    SajdahReference(surahNumber: 25, ayahNumber: 60, pageNumber: 365),
    SajdahReference(surahNumber: 27, ayahNumber: 26, pageNumber: 379),
    SajdahReference(surahNumber: 32, ayahNumber: 15, pageNumber: 416),
    SajdahReference(surahNumber: 38, ayahNumber: 24, pageNumber: 454),
    SajdahReference(surahNumber: 41, ayahNumber: 38, pageNumber: 480),
    SajdahReference(surahNumber: 53, ayahNumber: 62, pageNumber: 528),
    SajdahReference(surahNumber: 84, ayahNumber: 21, pageNumber: 589),
    SajdahReference(surahNumber: 96, ayahNumber: 19, pageNumber: 597),
  ];

  /// The basmalah as the King Fahd Complex text writes it (mark order kept
  /// as published), for the basmalah row above each surah.
  static const String basmalah =
      'بِسۡمِ ٱللَّهِ ٱلرَّحۡمَٰنِ ٱلرَّحِيمِ';

  static const Map<String, String> availableTafseerEditions = {
    'ar.muyassar': 'التفسير الميسّر (بلا إنترنت)',
    'ar.jalalayn': 'تفسير الجلالين',
    'ar.baghawi': 'تفسير البغوي',
  };

  bool get isReady =>
      _isInitialized && _cachedPages != null && _cachedPages!.length == 604;

  bool get hasFullOfflineTafseer =>
      _bundledMuyassarTafseer != null && _bundledMuyassarTafseer!.length == 6236;

  Quran15LinesService._();

  static Quran15LinesService get instance {
    _instance ??= Quran15LinesService._();
    return _instance!;
  }

  static const List<List<int>> pageStarts = [[1, 1], [2, 1], [2, 6], [2, 17], [2, 25], [2, 30], [2, 38], [2, 49], [2, 58], [2, 62], [2, 70], [2, 77], [2, 84], [2, 89], [2, 94], [2, 102], [2, 106], [2, 113], [2, 120], [2, 127], [2, 135], [2, 142], [2, 146], [2, 154], [2, 164], [2, 170], [2, 177], [2, 182], [2, 187], [2, 191], [2, 197], [2, 203], [2, 211], [2, 216], [2, 220], [2, 225], [2, 231], [2, 234], [2, 238], [2, 246], [2, 249], [2, 253], [2, 257], [2, 260], [2, 265], [2, 270], [2, 275], [2, 282], [2, 283], [3, 1], [3, 10], [3, 16], [3, 23], [3, 30], [3, 38], [3, 46], [3, 53], [3, 62], [3, 71], [3, 78], [3, 84], [3, 92], [3, 101], [3, 109], [3, 116], [3, 122], [3, 133], [3, 141], [3, 149], [3, 154], [3, 158], [3, 166], [3, 174], [3, 181], [3, 187], [3, 195], [4, 1], [4, 7], [4, 12], [4, 15], [4, 20], [4, 24], [4, 27], [4, 34], [4, 38], [4, 45], [4, 52], [4, 60], [4, 66], [4, 75], [4, 80], [4, 87], [4, 92], [4, 95], [4, 102], [4, 106], [4, 114], [4, 122], [4, 128], [4, 135], [4, 141], [4, 148], [4, 155], [4, 163], [4, 171], [4, 176], [5, 3], [5, 6], [5, 10], [5, 14], [5, 18], [5, 24], [5, 32], [5, 37], [5, 42], [5, 46], [5, 51], [5, 58], [5, 65], [5, 71], [5, 77], [5, 83], [5, 90], [5, 96], [5, 104], [5, 109], [5, 114], [6, 1], [6, 9], [6, 19], [6, 28], [6, 36], [6, 45], [6, 53], [6, 60], [6, 69], [6, 74], [6, 82], [6, 91], [6, 95], [6, 102], [6, 111], [6, 119], [6, 125], [6, 132], [6, 138], [6, 143], [6, 147], [6, 152], [6, 158], [7, 1], [7, 12], [7, 23], [7, 31], [7, 38], [7, 44], [7, 52], [7, 58], [7, 68], [7, 74], [7, 82], [7, 88], [7, 96], [7, 105], [7, 121], [7, 131], [7, 138], [7, 144], [7, 150], [7, 156], [7, 160], [7, 164], [7, 171], [7, 179], [7, 188], [7, 196], [8, 1], [8, 9], [8, 17], [8, 26], [8, 34], [8, 41], [8, 46], [8, 53], [8, 62], [8, 70], [9, 1], [9, 7], [9, 14], [9, 21], [9, 27], [9, 32], [9, 37], [9, 41], [9, 48], [9, 55], [9, 62], [9, 69], [9, 73], [9, 80], [9, 87], [9, 94], [9, 100], [9, 107], [9, 112], [9, 118], [9, 123], [10, 1], [10, 7], [10, 15], [10, 21], [10, 26], [10, 34], [10, 43], [10, 54], [10, 62], [10, 71], [10, 79], [10, 89], [10, 98], [10, 107], [11, 6], [11, 13], [11, 20], [11, 29], [11, 38], [11, 46], [11, 54], [11, 63], [11, 72], [11, 82], [11, 89], [11, 98], [11, 109], [11, 118], [12, 5], [12, 15], [12, 23], [12, 31], [12, 38], [12, 44], [12, 53], [12, 64], [12, 70], [12, 79], [12, 87], [12, 96], [12, 104], [13, 1], [13, 6], [13, 14], [13, 19], [13, 29], [13, 35], [13, 43], [14, 6], [14, 11], [14, 19], [14, 25], [14, 34], [14, 43], [15, 1], [15, 16], [15, 32], [15, 52], [15, 71], [15, 91], [16, 7], [16, 15], [16, 27], [16, 35], [16, 43], [16, 55], [16, 65], [16, 73], [16, 80], [16, 88], [16, 94], [16, 103], [16, 111], [16, 119], [17, 1], [17, 8], [17, 18], [17, 28], [17, 39], [17, 50], [17, 59], [17, 67], [17, 76], [17, 87], [17, 97], [17, 105], [18, 5], [18, 16], [18, 21], [18, 28], [18, 35], [18, 46], [18, 54], [18, 62], [18, 75], [18, 84], [18, 98], [19, 1], [19, 12], [19, 26], [19, 39], [19, 52], [19, 65], [19, 77], [19, 96], [20, 13], [20, 38], [20, 52], [20, 65], [20, 77], [20, 88], [20, 99], [20, 114], [20, 126], [21, 1], [21, 11], [21, 25], [21, 36], [21, 45], [21, 58], [21, 73], [21, 82], [21, 91], [21, 102], [22, 1], [22, 6], [22, 16], [22, 24], [22, 31], [22, 39], [22, 47], [22, 56], [22, 65], [22, 73], [23, 1], [23, 18], [23, 28], [23, 43], [23, 60], [23, 75], [23, 90], [23, 105], [24, 1], [24, 11], [24, 21], [24, 28], [24, 32], [24, 37], [24, 44], [24, 54], [24, 59], [24, 62], [25, 3], [25, 12], [25, 21], [25, 33], [25, 44], [25, 56], [25, 68], [26, 1], [26, 20], [26, 40], [26, 61], [26, 84], [26, 112], [26, 137], [26, 160], [26, 184], [26, 207], [27, 1], [27, 14], [27, 23], [27, 36], [27, 45], [27, 56], [27, 64], [27, 77], [27, 89], [28, 6], [28, 14], [28, 22], [28, 29], [28, 36], [28, 44], [28, 51], [28, 60], [28, 71], [28, 78], [28, 85], [29, 7], [29, 15], [29, 24], [29, 31], [29, 39], [29, 46], [29, 53], [29, 64], [30, 6], [30, 16], [30, 25], [30, 33], [30, 42], [30, 51], [31, 1], [31, 12], [31, 20], [31, 29], [32, 1], [32, 12], [32, 21], [33, 1], [33, 7], [33, 16], [33, 23], [33, 31], [33, 36], [33, 44], [33, 51], [33, 55], [33, 63], [34, 1], [34, 8], [34, 15], [34, 23], [34, 32], [34, 40], [34, 49], [35, 4], [35, 12], [35, 19], [35, 31], [35, 39], [35, 45], [36, 13], [36, 28], [36, 41], [36, 55], [36, 71], [37, 1], [37, 25], [37, 52], [37, 77], [37, 103], [37, 127], [37, 154], [38, 1], [38, 17], [38, 27], [38, 43], [38, 62], [38, 84], [39, 6], [39, 11], [39, 22], [39, 32], [39, 41], [39, 48], [39, 57], [39, 68], [39, 75], [40, 8], [40, 17], [40, 26], [40, 34], [40, 41], [40, 50], [40, 59], [40, 67], [40, 78], [41, 1], [41, 12], [41, 21], [41, 30], [41, 39], [41, 47], [42, 1], [42, 11], [42, 16], [42, 23], [42, 32], [42, 45], [42, 52], [43, 11], [43, 23], [43, 34], [43, 48], [43, 61], [43, 74], [44, 1], [44, 19], [44, 40], [45, 1], [45, 14], [45, 23], [45, 33], [46, 6], [46, 15], [46, 21], [46, 29], [47, 1], [47, 12], [47, 20], [47, 30], [48, 1], [48, 10], [48, 16], [48, 24], [48, 29], [49, 5], [49, 12], [50, 1], [50, 16], [50, 36], [51, 7], [51, 31], [51, 52], [52, 15], [52, 32], [53, 1], [53, 27], [53, 45], [54, 7], [54, 28], [54, 50], [55, 17], [55, 41], [55, 68], [56, 17], [56, 51], [56, 77], [57, 4], [57, 12], [57, 19], [57, 25], [58, 1], [58, 7], [58, 12], [58, 22], [59, 4], [59, 10], [59, 17], [60, 1], [60, 6], [60, 12], [61, 6], [62, 1], [62, 9], [63, 5], [64, 1], [64, 10], [65, 1], [65, 6], [66, 1], [66, 8], [67, 1], [67, 13], [67, 27], [68, 16], [68, 43], [69, 9], [69, 35], [70, 11], [70, 40], [71, 11], [72, 1], [72, 14], [73, 1], [73, 20], [74, 18], [74, 48], [75, 20], [76, 6], [76, 26], [77, 20], [78, 1], [78, 31], [79, 16], [80, 1], [81, 1], [82, 1], [83, 7], [83, 35], [85, 1], [86, 1], [87, 16], [89, 1], [89, 24], [91, 1], [92, 15], [95, 1], [97, 1], [98, 8], [100, 10], [103, 1], [106, 1], [109, 1], [112, 1]];

  /// Exact Madani Mushaf start page for each of the 30 Juz.
  static const List<int> juzStartPages = [
    1, 22, 42, 62, 82, 102, 121, 142, 162, 182,
    201, 222, 242, 262, 282, 302, 322, 342, 362, 382,
    402, 422, 442, 462, 482, 502, 522, 542, 562, 582,
  ];

  /// Exact Madani Mushaf start page for each of the 60 Hizbs.
  static const List<int> hizbStartPages = [
    1, 11, 22, 32, 42, 51, 62, 72, 82, 92,
    102, 112, 121, 132, 142, 151, 162, 173, 182, 192,
    201, 212, 222, 231, 242, 252, 262, 272, 282, 292,
    302, 312, 322, 332, 342, 352, 362, 371, 382, 392,
    402, 413, 422, 431, 442, 451, 462, 472, 482, 491,
    502, 513, 522, 531, 542, 553, 562, 572, 582, 591,
  ];

  static final List<int> _cumulativeAyahs = _buildCumulativeAyahs();

  static List<int> _buildCumulativeAyahs() {
    final list = <int>[0];
    int sum = 0;
    for (final s in QuranData.allSurahs) {
      sum += s.numberOfAyahs;
      list.add(sum);
    }
    return list;
  }

  static int getGlobalAyahNumber(int surahNumber, int ayahNumberInSurah) {
    if (surahNumber < 1 || surahNumber > 114) return ayahNumberInSurah;
    final maxAyah = QuranData.allSurahs[surahNumber - 1].numberOfAyahs;
    final clampedAyah = ayahNumberInSurah.clamp(1, maxAyah);
    return _cumulativeAyahs[surahNumber - 1] + clampedAyah;
  }

  static bool isSajdahAyah(int surahNumber, int ayahNumberInSurah) {
    for (final s in sajdahReferences) {
      if (s.surahNumber == surahNumber && s.ayahNumber == ayahNumberInSurah) {
        return true;
      }
    }
    return false;
  }

  static List<SajdahReference> getSajdahsOnPage(int page) {
    return sajdahReferences.where((s) => s.pageNumber == page).toList();
  }

  static int getJuzForPage(int page) {
    final p = page.clamp(1, 604);
    for (int i = juzStartPages.length - 1; i >= 0; i--) {
      if (p >= juzStartPages[i]) return i + 1;
    }
    return 1;
  }

  static int getHizbForPage(int page) {
    final p = page.clamp(1, 604);
    for (int i = hizbStartPages.length - 1; i >= 0; i--) {
      if (p >= hizbStartPages[i]) return i + 1;
    }
    return 1;
  }

  static int getHizbStartPage(int hizb) {
    final h = hizb.clamp(1, 60);
    return hizbStartPages[h - 1];
  }

  /// Resolves a global ayah number (1..6236) back to its (surah, ayahInSurah).
  static ({int surahNumber, int ayahNumberInSurah}) getSurahAndAyahFromGlobal(
    int globalAyahNumber,
  ) {
    final clamped = globalAyahNumber.clamp(1, 6236);
    for (int i = 0; i < 114; i++) {
      final start = _cumulativeAyahs[i] + 1;
      final end = _cumulativeAyahs[i + 1];
      if (clamped >= start && clamped <= end) {
        return (
          surahNumber: i + 1,
          ayahNumberInSurah: clamped - start + 1,
        );
      }
    }
    return (surahNumber: 1, ayahNumberInSurah: 1);
  }

  Future<void> init() {
    if (isReady) return Future<void>.value();
    _initFuture ??= _performInit();
    return _initFuture!;
  }

  Future<void> _performInit() async {
    try {
      if (_cachedPages == null ||
          _cachedPages!.length != 604 ||
          _fullAyahTexts.isEmpty) {
        final jsonStr =
            await rootBundle.loadString('assets/data/quran_15_lines.json');
        final dynamicList = jsonDecode(jsonStr) as List<dynamic>;
        _cachedPages =
            dynamicList.map((p) => (p as List<dynamic>).cast<String>()).toList();
        _indexAllAyahs();
      }
      await _preloadBundledMuyassarTafseer();
      await _preloadPersistedTafseer();
      _isInitialized = _cachedPages != null && _cachedPages!.length == 604;
    } catch (_) {
      _initFuture = null;
    }
  }

  Future<void> _preloadBundledMuyassarTafseer() async {
    if (_bundledMuyassarTafseer != null && _bundledMuyassarTafseer!.length == 6236) {
      return;
    }
    try {
      final byteData = await rootBundle.load('assets/data/tafseer_muyassar.json.gz');
      final compressed = byteData.buffer.asUint8List(
        byteData.offsetInBytes,
        byteData.lengthInBytes,
      );
      final rawBytes = GzipAssetDecoder.decodeBytes(compressed);
      if (rawBytes.isNotEmpty) {
        final decoded = jsonDecode(utf8.decode(rawBytes)) as List<dynamic>;
        _bundledMuyassarTafseer = decoded.map((e) => e.toString()).toList();
      }
    } catch (_) {}
  }

  Future<void> _preloadPersistedTafseer() async {
    try {
      final storage = await StorageService.getInstance();
      final persisted = storage.loadPersistedTafseerMap();
      _tafseerCache.addAll(persisted);
      for (final edition in availableTafseerEditions.keys) {
        if (edition == 'ar.muyassar') continue;
        final edMap = storage.loadPersistedTafseerMap(edition: edition);
        edMap.forEach((globalNum, text) {
          _editionTafseerCache['${edition}_$globalNum'] = text;
        });
      }
    } catch (_) {}
  }

  void _indexAllAyahs() {
    if (_cachedPages == null || _fullAyahTexts.isNotEmpty) return;

    int curSurahNum = 1;
    int curAyahNum = 1;
    final currentWords = <String>[];
    final tokenRegex = RegExp(r'[٠-٩]+|[^\s٠-٩]+');
    final numRegex = RegExp(r'^[٠-٩]+$');

    for (int pIdx = 0; pIdx < _cachedPages!.length; pIdx++) {
      final pageNum = pIdx + 1;
      for (final rawLine in _cachedPages![pIdx]) {
        final lineText = rawLine.trim();
        if (lineText.isEmpty) continue;

        for (final match in tokenRegex.allMatches(lineText)) {
          final token = match.group(0)!;
          if (numRegex.hasMatch(token)) {
            final verseNum = ArabicUtils.fromArabicDigits(token);
            final globalNum = getGlobalAyahNumber(curSurahNum, verseNum);
            final cleanedWords = currentWords
                .where((w) => w != '۞' && w != '۩')
                .toList();
            final ayahText = cleanedWords.join(' ');
            _fullAyahTexts[globalNum] = ayahText;
            _normalizedAyahTexts[globalNum] = ArabicUtils.normalizeArabic(ayahText);
            _normalizedQuranTexts[globalNum] =
                ArabicUtils.normalizeForQuranSearch(ayahText);
            _searchWordsBase[globalNum] = cleanedWords
                .map(ArabicUtils.normalizeArabic)
                .where((w) => w.isNotEmpty)
                .toList();
            _searchWordsImlaei[globalNum] = cleanedWords
                .map(ArabicUtils.normalizeForQuranSearch)
                .where((w) => w.isNotEmpty)
                .toList();
            _ayahPageMap[globalNum] = pageNum;
            currentWords.clear();

            curAyahNum = verseNum + 1;
            final maxAyahs = QuranData.allSurahs[curSurahNum - 1].numberOfAyahs;
            if (curAyahNum > maxAyahs && curSurahNum < 114) {
              curSurahNum++;
              curAyahNum = 1;
            }
          } else {
            currentWords.add(token);
          }
        }
      }
    }
  }

  /// Stores fetched tafseer text keyed by global ayah number (1..6236) and persists it offline.
  static void cacheTafseer(int globalAyahNumber, String tafseer) {
    final cleaned = tafseer.trim();
    if (cleaned.isEmpty) return;
    _tafseerCache[globalAyahNumber] = cleaned;
    StorageService.getInstance()
        .then((s) => s.savePersistedTafseerBatch({globalAyahNumber: cleaned}))
        .catchError((_) {});
  }

  /// Stores and persists a batch of tafseer entries offline in one write.
  static Future<void> cacheTafseerBatch(Map<int, String> entries) async {
    final cleaned = <int, String>{};
    entries.forEach((k, v) {
      final t = v.trim();
      if (t.isNotEmpty) {
        _tafseerCache[k] = t;
        cleaned[k] = t;
      }
    });
    if (cleaned.isEmpty) return;
    try {
      final storage = await StorageService.getInstance();
      await storage.savePersistedTafseerBatch(cleaned);
    } catch (_) {}
  }

  int getPageForGlobalAyah(int globalAyahNumber) {
    final indexed = _ayahPageMap[globalAyahNumber];
    if (indexed != null) return indexed;
    final ref = getSurahAndAyahFromGlobal(globalAyahNumber);
    return getPageForAyah(ref.surahNumber, ref.ayahNumberInSurah);
  }

  int getPageForAyah(int surahNumber, int ayahNumberInSurah) {
    final global = getGlobalAyahNumber(surahNumber, ayahNumberInSurah);
    final indexed = _ayahPageMap[global];
    if (indexed != null) return indexed;

    int bestPage = 1;
    for (int p = 0; p < pageStarts.length; p++) {
      final s = pageStarts[p];
      if (s[0] < surahNumber || (s[0] == surahNumber && s[1] <= ayahNumberInSurah)) {
        bestPage = p + 1;
      } else {
        break;
      }
    }
    return bestPage;
  }

  /// Searches across all 6,236 ayahs offline matching both stripped Uthmani and Imlaei spellings.
  List<QuranSearchResult> searchAyahs(String query, {int limit = 80}) {
    final normalizedBase = ArabicUtils.normalizeArabic(query);
    final normalizedQuran = ArabicUtils.normalizeForQuranSearch(query);
    final effectiveLen = normalizedBase.length >= normalizedQuran.length
        ? normalizedBase.length
        : normalizedQuran.length;
    if (effectiveLen < 2) return const [];

    final baseTokens = normalizedBase
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    final imlaeiTokens = normalizedQuran
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    if (baseTokens.isEmpty && imlaeiTokens.isEmpty) return const [];
    final qPairs = <({String b, String i})>[];
    final maxCount =
        baseTokens.length > imlaeiTokens.length ? baseTokens.length : imlaeiTokens.length;
    for (int i = 0; i < maxCount; i++) {
      final b = i < baseTokens.length ? baseTokens[i] : '';
      final im = i < imlaeiTokens.length ? imlaeiTokens[i] : b;
      qPairs.add((b: b, i: im.isNotEmpty ? im : b));
    }

    final ranked = <({int rank, int globalNum})>[];
    for (int globalNum = 1; globalNum <= 6236; globalNum++) {
      final baseWords = _searchWordsBase[globalNum];
      final imlaeiWords = _searchWordsImlaei[globalNum];
      if (baseWords == null || imlaeiWords == null || baseWords.isEmpty) {
        continue;
      }

      bool allTokensMatch = true;
      bool allExactWords = true;
      for (final qp in qPairs) {
        bool foundPartial = false;
        bool foundExact = false;
        for (int wi = 0; wi < baseWords.length; wi++) {
          final wb = baseWords[wi];
          final wim = wi < imlaeiWords.length ? imlaeiWords[wi] : wb;
          if ((qp.b.isNotEmpty && (wb == qp.b || wim == qp.b)) ||
              (qp.i.isNotEmpty && (wb == qp.i || wim == qp.i))) {
            foundExact = true;
            foundPartial = true;
            break;
          }
          if ((qp.b.isNotEmpty && (wb.contains(qp.b) || wim.contains(qp.b))) ||
              (qp.i.isNotEmpty && (wb.contains(qp.i) || wim.contains(qp.i)))) {
            foundPartial = true;
          }
        }
        if (!foundPartial) {
          allTokensMatch = false;
          break;
        }
        if (!foundExact) allExactWords = false;
      }
      if (!allTokensMatch) continue;

      final fullBase = _normalizedAyahTexts[globalNum] ?? '';
      final fullQuran = _normalizedQuranTexts[globalNum] ?? '';
      int rank = 3;
      if (allExactWords) {
        final exactPhrase =
            (normalizedBase.isNotEmpty && fullBase.contains(normalizedBase)) ||
                (normalizedQuran.isNotEmpty &&
                    fullQuran.contains(normalizedQuran));
        rank = exactPhrase ? 0 : 1;
      } else if ((normalizedBase.isNotEmpty &&
              fullBase.contains(normalizedBase)) ||
          (normalizedQuran.isNotEmpty && fullQuran.contains(normalizedQuran))) {
        rank = 2;
      }
      ranked.add((rank: rank, globalNum: globalNum));
    }

    ranked.sort((a, b) {
      final cmp = a.rank.compareTo(b.rank);
      return cmp != 0 ? cmp : a.globalNum.compareTo(b.globalNum);
    });

    final results = <QuranSearchResult>[];
    for (final entry in ranked.take(limit)) {
      final globalNum = entry.globalNum;
      final ref = getSurahAndAyahFromGlobal(globalNum);
      final surah = QuranData.allSurahs[(ref.surahNumber - 1).clamp(0, 113)];
      final page = _ayahPageMap[globalNum] ??
          getPageForAyah(ref.surahNumber, ref.ayahNumberInSurah);
      results.add(QuranSearchResult(
        surah: surah,
        ayahNumberInSurah: ref.ayahNumberInSurah,
        globalAyahNumber: globalNum,
        pageNumber: page,
        juz: getJuzForPage(page),
        text: _fullAyahTexts[globalNum] ?? '',
      ));
    }
    return results;
  }

  /// Returns ordered distinct ayahs appearing on a specific Mushaf page.
  List<AyahModel> getAyahsOnPage(int pageNumber) {
    final lines = parsePage(pageNumber);
    final seen = <int>{};
    final list = <AyahModel>[];
    for (final line in lines) {
      if (line.type != MushafLineType.text) continue;
      for (final seg in line.segments) {
        if (seg.globalAyahNumber > 0 && seen.add(seg.globalAyahNumber)) {
          list.add(buildAyahModel(
            surahNumber: seg.surahNumber,
            ayahNumberInSurah: seg.ayahNumberInSurah,
            pageNumber: pageNumber,
          ));
        }
      }
    }
    return list;
  }

  /// Returns full text for a specific ayah from built-in data or the 15-line dataset.
  String getFullAyahText(int surahNumber, int ayahNumberInSurah) {
    final globalNum = getGlobalAyahNumber(surahNumber, ayahNumberInSurah);
    final indexed = _fullAyahTexts[globalNum];
    if (indexed != null && indexed.isNotEmpty) return indexed;

    final builtIn = QuranData.builtInSurahs[surahNumber];
    if (builtIn != null) {
      for (final a in builtIn) {
        if (a.numberInSurah == ayahNumberInSurah) return a.text;
      }
    }
    return '';
  }

  /// Looks up bundled 6,236-ayah offline Muyassar, cached, or built-in tafseer.
  String? getTafseer(
    int surahNumber,
    int ayahNumberInSurah, {
    String edition = 'ar.muyassar',
  }) {
    final globalNum = getGlobalAyahNumber(surahNumber, ayahNumberInSurah);
    if (edition != 'ar.muyassar') {
      return _editionTafseerCache['${edition}_$globalNum'];
    }

    final cached = _tafseerCache[globalNum];
    if (cached != null && cached.isNotEmpty) return cached;

    final bundled = _bundledMuyassarTafseer;
    if (bundled != null && globalNum >= 1 && globalNum <= bundled.length) {
      final text = bundled[globalNum - 1].trim();
      if (text.isNotEmpty) return text;
    }

    if (surahNumber == QuranData.ayatAlKursi.surahNumber &&
        ayahNumberInSurah == QuranData.ayatAlKursi.numberInSurah) {
      return QuranData.ayatAlKursi.tafseer;
    }
    if (surahNumber == QuranData.dailyHeartTranquilityAyah.surahNumber &&
        ayahNumberInSurah == QuranData.dailyHeartTranquilityAyah.numberInSurah) {
      return QuranData.dailyHeartTranquilityAyah.tafseer;
    }

    final builtIn = QuranData.builtInSurahs[surahNumber];
    if (builtIn != null) {
      for (final a in builtIn) {
        if (a.numberInSurah == ayahNumberInSurah && a.tafseer != null) {
          return a.tafseer;
        }
      }
    }
    return null;
  }

  static void cacheEditionTafseer(
    String edition,
    int globalAyahNumber,
    String tafseer,
  ) {
    final cleaned = tafseer.trim();
    if (cleaned.isEmpty) return;
    if (edition == 'ar.muyassar') {
      cacheTafseer(globalAyahNumber, cleaned);
      return;
    }
    _editionTafseerCache['${edition}_$globalAyahNumber'] = cleaned;
    StorageService.getInstance()
        .then(
          (s) => s.savePersistedTafseerBatch(
            {globalAyahNumber: cleaned},
            edition: edition,
          ),
        )
        .catchError((_) {});
  }

  /// Builds a complete AyahModel for any ayah tapped in the Mushaf.
  AyahModel buildAyahModel({
    required int surahNumber,
    required int ayahNumberInSurah,
    required int pageNumber,
    String? fallbackText,
  }) {
    final globalNum = getGlobalAyahNumber(surahNumber, ayahNumberInSurah);
    final fullText = getFullAyahText(surahNumber, ayahNumberInSurah);
    return AyahModel(
      number: globalNum,
      numberInSurah: ayahNumberInSurah,
      surahNumber: surahNumber,
      page: _ayahPageMap[globalNum] ?? pageNumber,
      juz: getJuzForPage(pageNumber),
      text: fullText.isNotEmpty ? fullText : (fallbackText ?? ''),
      tafseer: getTafseer(surahNumber, ayahNumberInSurah),
    );
  }

  /// Builds all ayahs for a surah offline from the local 15-line dataset + built-in tafseer.
  List<AyahModel> getSurahAyahsOffline(int surahNumber) {
    final surah = QuranData.allSurahs.firstWhere(
      (s) => s.number == surahNumber,
      orElse: () => QuranData.allSurahs.first,
    );
    final builtIn = QuranData.builtInSurahs[surahNumber];
    final builtInMap = <int, AyahModel>{
      if (builtIn != null)
        for (final a in builtIn) a.numberInSurah: a,
    };

    final ayahs = <AyahModel>[];
    for (int i = 1; i <= surah.numberOfAyahs; i++) {
      final globalNum = getGlobalAyahNumber(surahNumber, i);
      final indexedText = _fullAyahTexts[globalNum];
      final localModel = builtInMap[i];
      final text = (indexedText != null && indexedText.isNotEmpty)
          ? indexedText
          : (localModel?.text ?? '');
      if (text.isEmpty) continue;

      final page = _ayahPageMap[globalNum] ?? surah.startPage;
      ayahs.add(AyahModel(
        number: globalNum,
        numberInSurah: i,
        surahNumber: surahNumber,
        juz: getJuzForPage(page),
        page: page,
        text: text,
        tafseer: getTafseer(surahNumber, i),
      ));
    }
    return ayahs;
  }

  List<String> getPageRawLines(int pageNumber) {
    if (_cachedPages != null && pageNumber >= 1 && pageNumber <= _cachedPages!.length) {
      return _cachedPages![pageNumber - 1];
    }
    return List.filled(15, '');
  }

  SurahModel getSurahForPage(int pageNumber) {
    final surahNum = (pageNumber >= 1 && pageNumber <= pageStarts.length)
        ? pageStarts[pageNumber - 1][0]
        : 1;
    return QuranData.allSurahs.firstWhere(
      (s) => s.number == surahNum,
      orElse: () => QuranData.allSurahs.first,
    );
  }

  List<MushafLineData> parsePage(int pageNumber) {
    if (!isReady) return [];
    final rawLines = getPageRawLines(pageNumber);
    if (rawLines.length != 15) return [];

    final startCoord = (pageNumber >= 1 && pageNumber <= pageStarts.length)
        ? pageStarts[pageNumber - 1]
        : [1, 1];

    int curSurahNum = startCoord[0];
    int curAyahNum = startCoord[1];

    final result = <MushafLineData>[];
    final tokenRegex = RegExp(r'[٠-٩]+|[^\s٠-٩]+');
    final numRegex = RegExp(r'^[٠-٩]+$');

    for (int lIdx = 0; lIdx < 15; lIdx++) {
      final lineText = rawLines[lIdx].trim();

      if (lineText.isEmpty) {
        if (pageNumber == 1 && lIdx < 8) {
          result.add(MushafLineData(
            lineIndex: lIdx,
            type: lIdx == 7 ? MushafLineType.surahHeader : MushafLineType.ornamentHeader,
            surah: QuranData.allSurahs[0],
            rawText: '',
          ));
          continue;
        }
        if (pageNumber == 2 && lIdx < 9) {
          if (lIdx == 8) {
            result.add(MushafLineData(
              lineIndex: lIdx,
              type: MushafLineType.basmalah,
              surah: QuranData.allSurahs[1],
              rawText: '',
            ));
          } else {
            result.add(MushafLineData(
              lineIndex: lIdx,
              type: lIdx == 7 ? MushafLineType.surahHeader : MushafLineType.ornamentHeader,
              surah: QuranData.allSurahs[1],
              rawText: '',
            ));
          }
          continue;
        }
        if (pageNumber == 187 && lIdx == 0) {
          result.add(MushafLineData(
            lineIndex: lIdx,
            type: MushafLineType.surahHeader,
            surah: QuranData.allSurahs[8], // At-Tawbah has no Basmalah
            rawText: '',
          ));
          continue;
        }

        // Across pages 3..604 (except Surah 9), every surah header is followed by
        // its Basmalah line. When the surah header lands on line 14, its Basmalah
        // lands on line 0 of the next page.
        final isNextEmpty = (lIdx < 14 && rawLines[lIdx + 1].trim().isEmpty);
        final surahModel = QuranData.allSurahs[(curSurahNum - 1).clamp(0, 113)];

        if (isNextEmpty || lIdx == 14) {
          curAyahNum = 1;
          result.add(MushafLineData(
            lineIndex: lIdx,
            type: MushafLineType.surahHeader,
            surah: surahModel,
            rawText: '',
          ));
        } else {
          result.add(MushafLineData(
            lineIndex: lIdx,
            type: MushafLineType.basmalah,
            surah: surahModel,
            rawText: '',
          ));
        }
        continue;
      }

      final segments = <MushafLineSegment>[];
      final tokens = tokenRegex.allMatches(lineText);
      final currentWords = <String>[];

      for (final match in tokens) {
        final token = match.group(0)!;
        final isNum = numRegex.hasMatch(token);

        if (isNum) {
          final verseNum = ArabicUtils.fromArabicDigits(token);
          if (currentWords.isNotEmpty) {
            segments.add(MushafLineSegment(
              text: currentWords.join(' '),
              surahNumber: curSurahNum,
              ayahNumberInSurah: curAyahNum,
              globalAyahNumber: getGlobalAyahNumber(curSurahNum, curAyahNum),
            ));
            currentWords.clear();
          }

          segments.add(MushafLineSegment(
            text: token,
            isVerseMarker: true,
            verseNumber: verseNum,
            surahNumber: curSurahNum,
            ayahNumberInSurah: curAyahNum,
            globalAyahNumber: getGlobalAyahNumber(curSurahNum, curAyahNum),
          ));

          curAyahNum = verseNum + 1;
          final maxAyahs = QuranData.allSurahs[curSurahNum - 1].numberOfAyahs;
          if (curAyahNum > maxAyahs && curSurahNum < 114) {
            curSurahNum++;
            curAyahNum = 1;
          }
        } else {
          currentWords.add(token);
        }
      }

      if (currentWords.isNotEmpty) {
        segments.add(MushafLineSegment(
          text: currentWords.join(' '),
          surahNumber: curSurahNum,
          ayahNumberInSurah: curAyahNum,
          globalAyahNumber: getGlobalAyahNumber(curSurahNum, curAyahNum),
        ));
      }

      result.add(MushafLineData(
        lineIndex: lIdx,
        type: MushafLineType.text,
        surah: QuranData.allSurahs[(curSurahNum - 1).clamp(0, 113)],
        segments: segments,
        rawText: lineText,
      ));
    }

    return result;
  }
}
