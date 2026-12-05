import '../core/services/quran_15_lines_service.dart';
import '../models/ayah_model.dart';
import 'quran_data.dart';

/// "Ayah of the day" on the home screen: one verse per day from a short
/// list of well-known verses, in a fixed order. Only references are kept
/// here; the text and tafseer come from the bundled mushaf data, so the
/// label always matches the verse shown.
class DailyAyat {
  DailyAyat._();

  /// (surah, ayah) pairs.
  static const List<(int, int)> references = [
    (13, 28), // ألا بذكر الله تطمئن القلوب
    (2, 152), // فاذكروني أذكركم
    (2, 153), // استعينوا بالصبر والصلاة
    (2, 186), // وإذا سألك عبادي عني فإني قريب
    (94, 5), // فإن مع العسر يسرا
    (39, 53), // لا تقنطوا من رحمة الله
    (3, 139), // ولا تهنوا ولا تحزنوا
    (14, 7), // لئن شكرتم لأزيدنكم
    (65, 3), // ومن يتوكل على الله فهو حسبه
    (93, 5), // ولسوف يعطيك ربك فترضى
    (50, 16), // ونحن أقرب إليه من حبل الوريد
    (33, 41), // اذكروا الله ذكرا كثيرا
    (2, 201), // ربنا آتنا في الدنيا حسنة
    (40, 60), // ادعوني أستجب لكم
    (29, 69), // والذين جاهدوا فينا لنهدينهم سبلنا
    (16, 97), // فلنحيينه حياة طيبة
    (3, 8), // ربنا لا تزغ قلوبنا
    (9, 51), // قل لن يصيبنا إلا ما كتب الله لنا
    (10, 62), // ألا إن أولياء الله لا خوف عليهم
    (17, 82), // وننزل من القرآن ما هو شفاء ورحمة
    (20, 25), // رب اشرح لي صدري
    (26, 62), // كلا إن معي ربي سيهدين
    (20, 46), // إنني معكما أسمع وأرى
    (14, 41), // ربنا اغفر لي ولوالدي
    (17, 24), // وقل رب ارحمهما كما ربياني صغيرا
    (25, 74), // ربنا هب لنا من أزواجنا وذرياتنا قرة أعين
    (18, 46), // والباقيات الصالحات خير عند ربك
    (6, 162), // إن صلاتي ونسكي ومحياي ومماتي لله
    (16, 128), // إن الله مع الذين اتقوا
    (47, 7), // إن تنصروا الله ينصركم
    (2, 156), // إنا لله وإنا إليه راجعون
    (3, 31), // قل إن كنتم تحبون الله فاتبعوني
    (4, 28), // يريد الله أن يخفف عنكم
    (51, 56), // وما خلقت الجن والإنس إلا ليعبدون
    (67, 2), // ليبلوكم أيكم أحسن عملا
    (14, 40), // رب اجعلني مقيم الصلاة
    (2, 45), // واستعينوا بالصبر والصلاة
    (55, 13), // فبأي آلاء ربكما تكذبان
    (112, 1), // قل هو الله أحد
    (94, 6), // إن مع العسر يسرا
  ];

  /// The reference for [date] (its calendar day only). Consecutive days
  /// get consecutive entries.
  static ({int surah, int ayah}) referenceFor(DateTime date) {
    final day = DateTime.utc(date.year, date.month, date.day)
            .millisecondsSinceEpoch ~/
        Duration.millisecondsPerDay;
    final ref = references[day % references.length];
    return (surah: ref.$1, ayah: ref.$2);
  }

  /// The verse for [date], with text and tafseer from the bundled data.
  /// Until that data is loaded (or if a verse cannot be found), Ar-Ra'd 13:28.
  static AyahModel ayahFor(DateTime date, {Quran15LinesService? service}) {
    final quran = service ?? Quran15LinesService.instance;
    if (!quran.isReady) return QuranData.dailyHeartTranquilityAyah;
    final ref = referenceFor(date);
    final page = quran.getPageForAyah(ref.surah, ref.ayah);
    final model = quran.buildAyahModel(
      surahNumber: ref.surah,
      ayahNumberInSurah: ref.ayah,
      pageNumber: page,
    );
    if (model.text.trim().isEmpty) return QuranData.dailyHeartTranquilityAyah;
    return model;
  }
}
