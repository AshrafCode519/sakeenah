import '../../data/quran_data.dart';
import '../services/quran_15_lines_service.dart';

/// Where each ayah of one surah sits: its page, and how much of the surah's
/// text (in letters) has been recited once that ayah ends, from 0 to 1.
class SurahAudioSyncPlan {
  final int surahNumber;
  final List<double> cumulative;
  final List<int> pages;

  const SurahAudioSyncPlan({
    required this.surahNumber,
    required this.cumulative,
    required this.pages,
  });

  static final RegExp _nonLetters =
      RegExp(r'[ـً-ٰٟۖ-ۭ\s]');

  factory SurahAudioSyncPlan.build(
    int surahNumber, {
    Quran15LinesService? service,
  }) {
    final quran = service ?? Quran15LinesService.instance;
    final surah = QuranData.allSurahs[(surahNumber - 1).clamp(0, 113)];
    final weights = <double>[];
    final pages = <int>[];
    double total = 0;
    for (int a = 1; a <= surah.numberOfAyahs; a++) {
      final text = quran.getFullAyahText(surah.number, a);
      final letters = text.replaceAll(_nonLetters, '').length;
      // Without the text, every ayah counts the same.
      total += letters > 0 ? letters : 1;
      weights.add(total);
      pages.add(quran.getPageForAyah(surah.number, a));
    }
    return SurahAudioSyncPlan(
      surahNumber: surah.number,
      cumulative: [for (final w in weights) total > 0 ? w / total : 1.0],
      pages: pages,
    );
  }

  /// The page of the ayah being recited at [ratio] (0..1) of the recording.
  int pageAt(double ratio) {
    if (pages.isEmpty) return 1;
    final r = ratio.clamp(0.0, 1.0);
    int lo = 0;
    int hi = cumulative.length - 1;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (cumulative[mid] >= r) {
        hi = mid;
      } else {
        lo = mid + 1;
      }
    }
    return pages[lo];
  }
}

/// The mushaf page to show while a whole-surah recording (mujawwad) plays.
///
/// The recordings carry no per-ayah timing, so progress through the audio
/// is matched to progress through the surah's text, weighted by each
/// ayah's length. A page holding two short lines of the surah is passed
/// quickly; a page of long ayahs stays longer. Pauses and repetitions in
/// the recitation still make it approximate.
int estimatePageForSurahProgress(
  int surahNumber,
  double ratio, {
  SurahAudioSyncPlan? plan,
  void Function(SurahAudioSyncPlan plan)? onPlan,
  Quran15LinesService? service,
}) {
  var current = plan;
  if (current == null || current.surahNumber != surahNumber) {
    current = SurahAudioSyncPlan.build(surahNumber, service: service);
    onPlan?.call(current);
  }
  return current.pageAt(ratio);
}
