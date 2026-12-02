import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/theme/islamic_patterns.dart';
import '../../../core/utils/arabic_numbers.dart';
import '../../../core/utils/tajweed_parser.dart';
import '../../../core/services/quran_15_lines_service.dart';
import '../../../models/surah_model.dart';
import '../../../models/ayah_model.dart';

/// 15-Line Madani Mushaf Page View (مصحف الـ 15 سطر المنظم والمتقن على طريقة مصحف المدينة وتطبيق آية)
class AyahMushafView extends StatefulWidget {
  final int pageNumber;
  final int? selectedAyahNumberInSurah;
  final int? selectedSurahNumber;
  final int? playingAyahGlobalNumber;
  final int? bookmarkAyahNumberInSurah;
  final int? bookmarkSurahNumber;
  final Set<int> multiBookmarkedGlobalAyahs;
  final Set<int> notedGlobalAyahs;
  final bool tajweedEnabled;
  final bool hifzModeEnabled;
  final bool hifzFirstWordHint;
  final Set<int> revealedHifzGlobals;
  final bool isSpreadSidePage;
  final Function(AyahModel ayah) onAyahSelected;
  final VoidCallback? onNextPage;
  final VoidCallback? onPreviousPage;
  final bool hasNextPage;
  final bool hasPreviousPage;

  const AyahMushafView({
    super.key,
    required this.pageNumber,
    required this.selectedAyahNumberInSurah,
    this.selectedSurahNumber,
    required this.playingAyahGlobalNumber,
    required this.bookmarkAyahNumberInSurah,
    this.bookmarkSurahNumber,
    this.multiBookmarkedGlobalAyahs = const {},
    this.notedGlobalAyahs = const {},
    this.tajweedEnabled = false,
    this.hifzModeEnabled = false,
    this.hifzFirstWordHint = true,
    this.revealedHifzGlobals = const {},
    this.isSpreadSidePage = false,
    required this.onAyahSelected,
    this.onNextPage,
    this.onPreviousPage,
    this.hasNextPage = true,
    this.hasPreviousPage = true,
  });

  @override
  State<AyahMushafView> createState() => _AyahMushafViewState();
}

class _AyahMushafViewState extends State<AyahMushafView> {
  final List<TapGestureRecognizer> _recognizers = [];
  final Set<int> _renderedHintGlobals = {};

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  TapGestureRecognizer _createRecognizer(VoidCallback onTap) {
    final recognizer = TapGestureRecognizer()..onTap = onTap;
    _recognizers.add(recognizer);
    return recognizer;
  }

  @override
  Widget build(BuildContext context) {
    _disposeRecognizers();
    _renderedHintGlobals.clear();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final service = Quran15LinesService.instance;
    final lines = service.parsePage(widget.pageNumber);
    final primarySurah = service.getSurahForPage(widget.pageNumber);
    final juzNumber = Quran15LinesService.getJuzForPage(widget.pageNumber);
    final hizbNumber = Quran15LinesService.getHizbForPage(widget.pageNumber);
    final pageSajdahs = Quran15LinesService.getSajdahsOnPage(widget.pageNumber);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 580),
        child: Column(
          children: [
            // 1. الشريط العلوي لترويسة الصفحة (اسم السورة • الحزب • الجزء)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        'سُورَةُ ${primarySurah.name}',
                        maxLines: 1,
                        style: AppTypography.amiri(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: isDark ? AppColors.goldLight : AppColors.primary,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 14,
                            height: 14,
                            child: CustomPaint(
                              painter: IslamicStarPainter(
                                  color: AppColors.gold, strokeWidth: 1.0),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            pageSajdahs.isNotEmpty
                                ? 'الحِزْبُ ${ArabicUtils.toArabicDigits(hizbNumber)} • ۩ سَجْدَة'
                                : 'الحِزْبُ ${ArabicUtils.toArabicDigits(hizbNumber)}',
                            maxLines: 1,
                            style: AppTypography.cairo(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: pageSajdahs.isNotEmpty
                                  ? AppColors.primaryAccent
                                  : (isDark ? Colors.white60 : AppColors.goldDark),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerEnd,
                      child: Text(
                        ArabicUtils.getJuzName(juzNumber),
                        maxLines: 1,
                        style: AppTypography.cairo(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: isDark ? AppColors.goldLight : AppColors.goldDark,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // 2. إطار صفحة المصحف الشريف ذو الإطار المذهب المزدوج
            Expanded(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF131A16) : const Color(0xFFFDFBF7),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: AppColors.gold.withValues(alpha: isDark ? 0.65 : 0.8),
                    width: 2.0,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.5 : 0.09),
                      blurRadius: 18,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Container(
                  // الإطار الزخرفي الداخلي الدقيق (Inner Ornate Frame)
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: AppColors.gold.withValues(alpha: isDark ? 0.35 : 0.45),
                      width: 1.0,
                    ),
                  ),
                  child: lines.isEmpty
                      ? const Center(
                          child: CircularProgressIndicator(color: AppColors.gold),
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: _buildPageLines(context, lines, widget.pageNumber, isDark),
                        ),
                ),
              ),
            ),

            // 3. الشريط السفلي لتقليب الصفحات ورقم الصفحة
            if (!widget.isSpreadSidePage)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton.icon(
                          onPressed: widget.hasPreviousPage ? widget.onPreviousPage : null,
                          icon: const Icon(Icons.arrow_forward_ios_rounded, size: 13),
                          label: Text(
                            'السابقة',
                            maxLines: 1,
                            style: AppTypography.cairo(
                                fontSize: 12, fontWeight: FontWeight.bold),
                          ),
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.gold,
                            minimumSize: const Size(0, 36),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            disabledForegroundColor:
                                Colors.grey.withValues(alpha: 0.3),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppColors.gold
                                .withValues(alpha: isDark ? 0.2 : 0.12),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                                color: AppColors.gold.withValues(alpha: 0.4)),
                          ),
                          child: Text(
                            '— ${ArabicUtils.toArabicDigits(widget.pageNumber)} —',
                            maxLines: 1,
                            style: AppTypography.cairo(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: isDark
                                  ? AppColors.goldLight
                                  : AppColors.goldDark,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerEnd,
                        child: TextButton.icon(
                          onPressed: widget.hasNextPage ? widget.onNextPage : null,
                          label: Text(
                            'التالية',
                            maxLines: 1,
                            style: AppTypography.cairo(
                                fontSize: 12, fontWeight: FontWeight.bold),
                          ),
                          icon: const Icon(Icons.arrow_back_ios_rounded, size: 13),
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.gold,
                            minimumSize: const Size(0, 36),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            disabledForegroundColor:
                                Colors.grey.withValues(alpha: 0.3),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  '— ${ArabicUtils.toArabicDigits(widget.pageNumber)} —',
                  style: AppTypography.cairo(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: isDark ? AppColors.goldLight : AppColors.goldDark,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Organizes page lines with balanced layout for frontispiece pages 1 & 2 vs normal pages
  List<Widget> _buildPageLines(
    BuildContext context,
    List<MushafLineData> lines,
    int pageNumber,
    bool isDark,
  ) {
    if (lines.isEmpty) {
      return const [
        Expanded(
          child: Center(
            child: CircularProgressIndicator(color: AppColors.gold),
          ),
        ),
      ];
    }

    String? firstWordAfterLine(int startIdx) {
      for (int j = startIdx + 1; j < lines.length; j++) {
        final nextLine = lines[j];
        if (nextLine.type != MushafLineType.text) return null;
        for (final seg in nextLine.segments) {
          if (seg.isVerseMarker) return null;
          for (final w in seg.text.trim().split(RegExp(r'\s+'))) {
            if (w.isNotEmpty && !TajweedParser.isWaqfSymbol(w)) {
              return w;
            }
          }
        }
      }
      return null;
    }

    if (pageNumber == 1 || pageNumber == 2) {
      final ornamentCount = lines.where((l) => l.type == MushafLineType.ornamentHeader).length;
      final remainingLines = lines.skip(ornamentCount).toList();

      return [
        if (ornamentCount > 0)
          Expanded(
            flex: 3, // ترويسة مذهبة متناسقة وراقية تشغل ~20% فقط من الصفحة
            child: _buildFrontispieceOrnament(isDark, pageNumber),
          ),
        ...remainingLines.map(
          (lineData) {
            if (lineData.type == MushafLineType.surahHeader) {
              return Expanded(
                flex: 1,
                child: _buildSurahBanner(lineData.surah, isDark),
              );
            }
            if (lineData.type == MushafLineType.basmalah) {
              return Expanded(
                flex: 1,
                child: _buildBasmalah(isDark),
              );
            }
            final idx = lines.indexOf(lineData);
            // الآيات في الصفحتين 1 و 2 تأخذ flex: 2 لتكون كبيرة ومريحة وواضحة جداً
            return Expanded(
              flex: 2,
              child: _buildMushafLine(
                context,
                lineData,
                isDark,
                isFrontispiecePage: true,
                nextLineFirstWord: firstWordAfterLine(idx),
              ),
            );
          },
        ),
      ];
    }

    // الصفحات العادية (3 إلى 604): 15 سطراً متناسقاً
    return List.generate(lines.length.clamp(0, 15), (index) {
      final lineData = lines[index];
      return Expanded(
        flex: 1,
        child: _buildMushafLine(
          context,
          lineData,
          isDark,
          nextLineFirstWord: firstWordAfterLine(index),
        ),
      );
    });
  }

  /// Builds a single line in the Mushaf Page
  Widget _buildMushafLine(
    BuildContext context,
    MushafLineData lineData,
    bool isDark, {
    bool isFrontispiecePage = false,
    String? nextLineFirstWord,
  }) {
    switch (lineData.type) {
      case MushafLineType.ornamentHeader:
        return _buildOrnamentHeader(isDark);

      case MushafLineType.surahHeader:
        return _buildSurahBanner(lineData.surah, isDark);

      case MushafLineType.basmalah:
        return _buildBasmalah(isDark);

      case MushafLineType.text:
        return _buildTextLine(
          context,
          lineData,
          isDark,
          isFrontispiecePage: isFrontispiecePage,
          nextLineFirstWord: nextLineFirstWord,
        );
    }
  }

  /// Majestic Frontispiece Ornamental Illumination (لوحة زخرفية ملكية لترويسة بداية المصحف)
  Widget _buildFrontispieceOrnament(bool isDark, int pageNumber) {
    final title = pageNumber == 1 ? 'فَاتِحَةُ الكِتَابِ' : 'أَوَائِلُ سُورَةِ البَقَرَةِ';
    final subtitle = pageNumber == 1 ? 'مَكِّيَّة • سَبْعُ آيَاتٍ' : 'مَدَنِيَّة • سَيِّدَةُ آيِ القُرْآنِ';

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isDark
              ? [const Color(0xFF1E3A2F), const Color(0xFF11261D)]
              : [const Color(0xFFFBF8F0), const Color(0xFFEDE4D1)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppColors.gold.withValues(alpha: 0.8),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.gold.withValues(alpha: isDark ? 0.15 : 0.08),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // الزخرفة العلوية
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 32,
                    height: 1.2,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Colors.transparent, AppColors.gold],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: CustomPaint(
                      painter: IslamicStarPainter(color: AppColors.gold, strokeWidth: 1.2),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    width: 32,
                    height: 1.2,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [AppColors.gold, Colors.transparent],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              // العنوان المخطوط
              Text(
                title,
                style: AppTypography.amiri(
                  fontSize: 19,
                  fontWeight: FontWeight.bold,
                  color: isDark ? AppColors.goldLight : AppColors.primary,
                  letterSpacing: 0.6,
                ),
              ),
              const SizedBox(height: 2),
              // الوصف
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1.5),
                decoration: BoxDecoration(
                  color: AppColors.gold.withValues(alpha: isDark ? 0.18 : 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.gold.withValues(alpha: 0.35), width: 0.8),
                ),
                child: Text(
                  subtitle,
                  style: AppTypography.cairo(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                    color: isDark ? Colors.white70 : AppColors.goldDark,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Single line ornament fallback
  Widget _buildOrnamentHeader(bool isDark) {
    return Center(
      child: Container(
        height: 6,
        margin: const EdgeInsets.symmetric(horizontal: 30),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              Colors.transparent,
              AppColors.gold.withValues(alpha: isDark ? 0.35 : 0.5),
              Colors.transparent,
            ],
          ),
          borderRadius: BorderRadius.circular(3),
        ),
      ),
    );
  }

  /// Ornate Surah Header Banner (ترويسة السورة المذهبة)
  Widget _buildSurahBanner(SurahModel? surah, bool isDark) {
    final surahName = surah?.name ?? '';
    final versesCount = surah?.numberOfAyahs ?? 0;
    final revelation = surah?.revelationArabic ?? '';

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isDark
              ? [const Color(0xFF1F3D30), const Color(0xFF142920), const Color(0xFF1F3D30)]
              : [const Color(0xFFF8F3E8), const Color(0xFFEFE4CF), const Color(0xFFF8F3E8)],
          begin: Alignment.centerRight,
          end: Alignment.centerLeft,
        ),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: AppColors.gold.withValues(alpha: 0.85),
          width: 1.3,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.gold.withValues(alpha: isDark ? 0.2 : 0.08),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          SizedBox(
            width: 16,
            height: 16,
            child: CustomPaint(
              painter: IslamicStarPainter(color: AppColors.gold, strokeWidth: 1.1),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'سُورَةُ $surahName',
                      style: AppTypography.amiri(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: isDark ? AppColors.goldLight : AppColors.primary,
                      ),
                    ),
                    if (versesCount > 0) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 1.5),
                        decoration: BoxDecoration(
                          color: AppColors.gold
                              .withValues(alpha: isDark ? 0.2 : 0.15),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '$revelation • آيَاتُهَا ${ArabicUtils.toArabicDigits(versesCount)}',
                          style: AppTypography.cairo(
                            fontSize: 9.5,
                            fontWeight: FontWeight.bold,
                            color: isDark
                                ? AppColors.goldLight
                                : AppColors.goldDark,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          SizedBox(
            width: 16,
            height: 16,
            child: CustomPaint(
              painter: IslamicStarPainter(color: AppColors.gold, strokeWidth: 1.1),
            ),
          ),
        ],
      ),
    );
  }

  /// Ornate Basmalah Line (البسملة الكريمة)
  Widget _buildBasmalah(bool isDark) {
    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '۞  ',
              style: TextStyle(
                color: AppColors.gold.withValues(alpha: 0.7),
                fontSize: 11,
              ),
            ),
            Text(
              'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ',
              style: AppTypography.quran(
                fontSize: 19.0,
                fontWeight: FontWeight.bold,
                color: isDark ? AppColors.goldLight : AppColors.primary,
                letterSpacing: 0.8,
              ),
            ),
            Text(
              '  ۞',
              style: TextStyle(
                color: AppColors.gold.withValues(alpha: 0.7),
                fontSize: 11,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Quranic Text Line (سطر الآيات القرآنية مع علامات الآيات والتظليل)
  Widget _buildTextLine(
    BuildContext context,
    MushafLineData lineData,
    bool isDark, {
    bool isFrontispiecePage = false,
    String? nextLineFirstWord,
  }) {
    final spans = <InlineSpan>[];
    final verseFontSize = isFrontispiecePage ? 22.0 : 19.5;
    final markerFontSize = isFrontispiecePage ? 18.0 : 16.5;

    for (int segIdx = 0; segIdx < lineData.segments.length; segIdx++) {
      final seg = lineData.segments[segIdx];
      final nextSeg =
          segIdx + 1 < lineData.segments.length ? lineData.segments[segIdx + 1] : null;
      final endsAtAyahEnd = nextSeg != null && nextSeg.isVerseMarker;
      final String? nextWordForSeg =
          endsAtAyahEnd ? null : (nextSeg == null ? nextLineFirstWord : null);
      final isSelected = (widget.selectedSurahNumber == null || widget.selectedSurahNumber == seg.surahNumber) &&
          widget.selectedAyahNumberInSurah == seg.ayahNumberInSurah;
      final isPlaying = widget.playingAyahGlobalNumber == seg.globalAyahNumber;
      final isPrimaryBookmark = widget.bookmarkSurahNumber == seg.surahNumber &&
          widget.bookmarkAyahNumberInSurah == seg.ayahNumberInSurah;
      final isMultiBookmarked =
          widget.multiBookmarkedGlobalAyahs.contains(seg.globalAyahNumber);
      final hasNote = widget.notedGlobalAyahs.contains(seg.globalAyahNumber);

      Color? bgColor;
      if (isPlaying) {
        bgColor = AppColors.gold.withValues(alpha: 0.4);
      } else if (isSelected) {
        bgColor = isDark
            ? AppColors.gold.withValues(alpha: 0.25)
            : const Color(0xFFEADBBE);
      } else if (isPrimaryBookmark || isMultiBookmarked) {
        bgColor = AppColors.primaryAccent.withValues(alpha: isDark ? 0.18 : 0.12);
      } else if (hasNote) {
        bgColor = Colors.amber.withValues(alpha: isDark ? 0.14 : 0.1);
      }

      if (seg.isVerseMarker) {
        final vNum = seg.verseNumber ?? seg.ayahNumberInSurah;
        final isSajdah = Quran15LinesService.isSajdahAyah(seg.surahNumber, vNum);
        final sajdahBadge = isSajdah ? '۩ ' : '';
        final markerText = ' $sajdahBadge﴿${ArabicUtils.toArabicDigits(vNum)}﴾ ';
        spans.add(
          TextSpan(
            text: markerText,
            style: AppTypography.quran(
              fontSize: markerFontSize,
              fontWeight: FontWeight.bold,
              color: isSajdah
                  ? AppColors.primaryAccent
                  : (isPrimaryBookmark || isMultiBookmarked)
                      ? Colors.redAccent
                      : isSelected
                          ? (isDark ? AppColors.goldLight : AppColors.primary)
                          : (isDark ? AppColors.goldLight : AppColors.goldDark),
              backgroundColor: bgColor,
            ),
            recognizer: _createRecognizer(() => _triggerAyahSelect(seg)),
          ),
        );
      } else if (widget.hifzModeEnabled &&
          !widget.revealedHifzGlobals.contains(seg.globalAyahNumber)) {
        final fullText = Quran15LinesService.instance
            .getFullAyahText(seg.surahNumber, seg.ayahNumberInSurah)
            .trim();
        final fullWords =
            fullText.isEmpty ? const <String>[] : fullText.split(RegExp(r'\s+'));
        final segWords =
            seg.text.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
        final isStartOfAyah = !_renderedHintGlobals.contains(seg.globalAyahNumber) &&
            fullWords.isNotEmpty &&
            segWords.isNotEmpty &&
            segWords.first == fullWords.first &&
            seg.text.trim().startsWith(fullWords.first);

        final recognizer = _createRecognizer(() => _triggerAyahSelect(seg));
        final maskStyle = AppTypography.cairo(
          fontSize: verseFontSize * 0.72,
          color: isDark ? Colors.white30 : Colors.black26,
          letterSpacing: 0.4,
        ).copyWith(backgroundColor: bgColor);

        if (widget.hifzFirstWordHint && isStartOfAyah) {
          _renderedHintGlobals.add(seg.globalAyahNumber);
          spans.add(
            TextSpan(
              text: '${segWords.first} ',
              style: AppTypography.quran(
                fontSize: verseFontSize,
                fontWeight: FontWeight.w600,
                color: isDark ? AppColors.goldLight : AppColors.primary,
                backgroundColor: bgColor,
              ),
              recognizer: recognizer,
            ),
          );
          if (segWords.length > 1) {
            final maskedCount = segWords.length - 1;
            final dots = List.generate(maskedCount, (_) => '••••').join(' ');
            spans.add(
              TextSpan(
                text: '$dots ',
                style: maskStyle,
                recognizer: recognizer,
              ),
            );
          }
        } else {
          final dots = List.generate(segWords.length.clamp(1, 16), (_) => '••••').join(' ');
          spans.add(
            TextSpan(
              text: '$dots ',
              style: maskStyle,
              recognizer: recognizer,
            ),
          );
        }
      } else if (widget.tajweedEnabled) {
        final tokens = TajweedParser.tokenizeSegment(
          seg.text,
          nextSegmentFirstWord: nextWordForSeg,
          endsAtAyahEnd: endsAtAyahEnd,
        );
        final defaultColor =
            isDark ? const Color(0xFFF2F4F3) : const Color(0xFF141F1A);
        final recognizer = _createRecognizer(() => _triggerAyahSelect(seg));
        for (final tok in tokens) {
          final ruleColor = TajweedParser.colorForRule(tok.rule, isDark);
          spans.add(
            TextSpan(
              text: '${tok.text} ',
              style: AppTypography.quran(
                fontSize: verseFontSize,
                fontWeight: FontWeight.w500,
                color: ruleColor ?? defaultColor,
                backgroundColor: bgColor,
                letterSpacing: isFrontispiecePage ? 0.35 : 0.2,
              ),
              recognizer: recognizer,
            ),
          );
        }
      } else {
        spans.add(
          TextSpan(
            text: '${seg.text} ',
            style: AppTypography.quran(
              fontSize: verseFontSize,
              fontWeight: FontWeight.w500,
              color: isDark ? const Color(0xFFF2F4F3) : const Color(0xFF141F1A),
              backgroundColor: bgColor,
              letterSpacing: isFrontispiecePage ? 0.35 : 0.2,
            ),
            recognizer: _createRecognizer(() => _triggerAyahSelect(seg)),
          ),
        );
      }
    }

    return Container(
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.center,
        child: Text.rich(
          TextSpan(children: spans),
          textAlign: TextAlign.center,
          textDirection: TextDirection.rtl,
        ),
      ),
    );
  }

  void _triggerAyahSelect(MushafLineSegment seg) {
    final ayah = Quran15LinesService.instance.buildAyahModel(
      surahNumber: seg.surahNumber,
      ayahNumberInSurah: seg.ayahNumberInSurah,
      pageNumber: widget.pageNumber,
      fallbackText: seg.isVerseMarker ? '' : seg.text,
    );
    widget.onAyahSelected(ayah);
  }
}
