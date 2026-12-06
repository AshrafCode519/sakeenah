import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sakeenah/core/services/quran_15_lines_service.dart';
import 'package:sakeenah/core/services/storage_service.dart';
import 'package:sakeenah/core/theme/app_typography.dart';
import 'package:sakeenah/core/utils/tajweed_parser.dart';
import 'package:sakeenah/data/quran_data.dart';

/// The bundled Mushaf is the King Fahd Complex Hafs text (from its font
/// package) on the app's standard 604-page layout.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final svc = Quran15LinesService.instance;

  setUpAll(() async {
    StorageService.resetForTests();
    SharedPreferences.setMockInitialValues({});
    await svc.init();
    expect(svc.isReady, isTrue);
  });

  group('King Fahd Complex text', () {
    test('all 6236 ayahs are there, in the Complex encoding', () {
      var total = 0;
      for (final s in QuranData.allSurahs) {
        final ayahs = svc.getSurahAyahsOffline(s.number);
        expect(ayahs.length, s.numberOfAyahs, reason: 'surah ${s.number}');
        for (final a in ayahs) {
          expect(a.text.trim(), isNotEmpty);
          // The ayah-end sign is drawn by the reader, never stored.
          expect(a.text.contains('۝'), isFalse);
        }
        total += ayahs.length;
      }
      expect(total, 6236);
      // Sukun as the Complex writes it (U+06E1), and its open tanween.
      expect(svc.getFullAyahText(1, 2), contains('ۡ'));
      expect(svc.getFullAyahText(2, 2), contains('ࣰ'));
    });

    test('the basmalah row is the text of Al-Fatiha 1', () {
      expect(svc.getFullAyahText(1, 1), Quran15LinesService.basmalah);
    });

    test('words the old data split or joined are single Mushaf words', () {
      // 5:52 had دائرة split in two; 15:7 had لوما as two words.
      expect(svc.getFullAyahText(5, 52).split(' ').length, 28);
      expect(svc.getFullAyahText(15, 7).split(' ').length, 7);
    });

    test('the Quran style uses the bundled Hafs font', () {
      expect(AppTypography.quran().fontFamily, 'KFGQPCHafs');
      expect(AppTypography.quran().fontWeight, isNull);
      expect(AppTypography.quran().letterSpacing, isNull);
    });
  });

  group('Page layout', () {
    test('every page starts at the ayah of the standard page table', () {
      for (int p = 1; p <= 604; p++) {
        final lines = svc.parsePage(p);
        expect(lines.length, 15, reason: 'page $p');
        final first = lines
            .where((l) => l.type == MushafLineType.text)
            .expand((l) => l.segments)
            .first;
        final start = Quran15LinesService.pageStarts[p - 1];
        expect([first.surahNumber, first.ayahNumberInSurah], start,
            reason: 'page $p');
      }
    });

    test('one header per surah, one basmalah per surah but 1 and 9', () {
      final headers = <int>[];
      final basmalahs = <int>[];
      for (int p = 1; p <= 604; p++) {
        for (final l in svc.parsePage(p)) {
          if (l.type == MushafLineType.surahHeader) headers.add(l.surah!.number);
          if (l.type == MushafLineType.basmalah) basmalahs.add(l.surah!.number);
        }
      }
      expect(headers, List.generate(114, (i) => i + 1));
      expect(basmalahs,
          [for (int s = 2; s <= 114; s++) if (s != 9) s]);
    });

    test('sajdah ayahs are on their pages and carry the sajdah sign', () {
      for (final s in Quran15LinesService.sajdahReferences) {
        expect(svc.getPageForAyah(s.surahNumber, s.ayahNumber), s.pageNumber,
            reason: '${s.surahNumber}:${s.ayahNumber}');
        expect(svc.getPageRawLines(s.pageNumber).join(' '), contains('۩'));
      }
    });

    test('an ayah number never opens a line', () {
      final opensWithNumber = RegExp(r'^[٠-٩]');
      for (int p = 1; p <= 604; p++) {
        for (final line in svc.getPageRawLines(p)) {
          expect(opensWithNumber.hasMatch(line.trim()), isFalse,
              reason: 'page $p: $line');
        }
      }
    });
  });

  group('Search over the Complex spelling', () {
    bool finds(String q, int surah, int ayah) => svc
        .searchAyahs(q, limit: 200)
        .any((r) => r.surah.number == surah && r.ayahNumberInSurah == ayah);

    test('hamza written on yeh/waw with hamza below matches imlaei spelling', () {
      expect(finds('تلقاء نفسي', 10, 15), isTrue);
      expect(finds('اللؤلؤ المكنون', 56, 23), isTrue);
      expect(finds('لكل امرئ منهم', 80, 37), isTrue);
    });

    test('open tanween and joined words', () {
      expect(finds('دائرة', 5, 52), isTrue);
      expect(finds('لوما تأتينا', 15, 7), isTrue);
      expect(finds('هدى للمتقين', 2, 2), isTrue);
    });
  });

  group('Tajweed on the Complex encoding', () {
    // Words built from code points so the encoding under test is explicit.
    const alimun = 'أَلِيمُۢ'; // أَلِيمُۢ (iqlab)
    const kiramin = 'كِرَامِۭ'; // كِرَامِۭ (iqlab)
    const hudan = 'هُدࣰى'; // هُدࣰى (open tanween)
    const maradan = 'مَرَضࣰاۖ'; // مَرَضࣰاۖ (pause sign attached)
    const shayan = 'شَيۡـࣰٔا'; // شَيۡـࣰٔا
    const qad = 'قَدۡ'; // قَدۡ
    const falaq = 'ٱلۡفَلَقِ'; // ٱلۡفَلَقِ

    test('iqlab with the small meem above or below', () {
      expect(TajweedParser.classifyWord(alimun, nextWord: 'بِمَا'), TajweedRule.iqlab);
      expect(TajweedParser.classifyWord(kiramin, nextWord: 'بَرَرَة'), TajweedRule.iqlab);
    });

    test('open tanween is not iqlab, and is ghunnah before a ghunnah letter', () {
      expect(TajweedParser.classifyWord(hudan), isNot(TajweedRule.iqlab));
      expect(TajweedParser.classifyWord(maradan, nextWord: 'وَلَهُمۡ'), TajweedRule.ghunnah);
      expect(TajweedParser.classifyWord(shayan, nextWord: 'وَلَمۡ'), TajweedRule.ghunnah);
    });

    test('qalqalah with the Complex sukun and at an ayah end', () {
      expect(TajweedParser.classifyWord(qad), TajweedRule.qalqalah);
      expect(TajweedParser.classifyWord(falaq, isAyahEnd: true), TajweedRule.qalqalah);
    });

    test('the bundled text itself: 2:10 iqlab before بِمَا', () {
      final words = svc.getFullAyahText(2, 10).split(' ');
      final i = words.indexWhere((w) => w.contains('ۢ'));
      expect(i, greaterThan(0));
      expect(
        TajweedParser.classifyWord(words[i], nextWord: words[i + 1]),
        TajweedRule.iqlab,
      );
    });
  });
}
