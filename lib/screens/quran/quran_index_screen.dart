import 'package:flutter/material.dart';
import '../../core/services/quran_15_lines_service.dart';
import '../../core/services/storage_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/theme/islamic_patterns.dart';
import '../../core/utils/arabic_numbers.dart';
import '../../data/quran_data.dart';
import '../../models/quran_bookmark.dart';
import '../widgets/tab_reactivation.dart';
import 'surah_reader_screen.dart';

class QuranIndexScreen extends StatefulWidget {
  const QuranIndexScreen({super.key});

  @override
  State<QuranIndexScreen> createState() => _QuranIndexScreenState();
}

class _QuranIndexScreenState extends State<QuranIndexScreen>
    with SingleTickerProviderStateMixin, TabReactivation<QuranIndexScreen> {
  /// Bookmarks and notes may have changed in a reader opened from another tab.
  @override
  void onTabShownAgain() => _loadSavedState();

  late final TabController _tabController;
  late final TextEditingController _surahSearchController;
  late final TextEditingController _ayahSearchController;
  String _surahQuery = '';
  String _ayahQuery = '';
  String _filterType = 'all'; // 'all', 'Meccan', 'Medinan'
  int _bookmarkSurah = 1;
  int _bookmarkAyah = 1;
  List<QuranBookmark> _bookmarks = [];
  Map<int, String> _notes = {};
  List<QuranSearchResult> _ayahResults = const [];
  bool _datasetReady = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 5, vsync: this);
    _surahSearchController = TextEditingController();
    _ayahSearchController = TextEditingController();
    _initData();
  }

  @override
  void dispose() {
    _surahSearchController.dispose();
    _ayahSearchController.dispose();
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _initData() async {
    await Quran15LinesService.instance.init();
    await _loadSavedState();
    if (mounted) {
      setState(() => _datasetReady = true);
    }
  }

  Future<void> _loadSavedState() async {
    final storage = await StorageService.getInstance();
    if (!mounted) return;
    setState(() {
      _bookmarkSurah = storage.bookmarkSurah;
      _bookmarkAyah = storage.bookmarkAyah;
      _bookmarks = storage.getBookmarks();
      _notes = storage.getAllAyahNotes();
    });
  }

  void _onAyahSearchChanged(String val) {
    setState(() {
      _ayahQuery = val;
      if (!_datasetReady || ArabicUtils.normalizeForQuranSearch(val).length < 2) {
        _ayahResults = const [];
      } else {
        _ayahResults = Quran15LinesService.instance.searchAyahs(val, limit: 80);
      }
    });
  }

  Future<void> _openSurah({
    required int surahNumber,
    int initialAyah = 1,
    int? initialPage,
  }) async {
    final surah = QuranData.allSurahs.firstWhere(
      (s) => s.number == surahNumber,
      orElse: () => QuranData.allSurahs.first,
    );
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SurahReaderScreen(
          surah: surah,
          initialAyah: initialAyah,
          initialPage: initialPage,
        ),
      ),
    );
    _loadSavedState();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'المصحف الشريف والبحث',
          style: AppTypography.cairo(fontWeight: FontWeight.bold),
        ),
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          indicatorColor: AppColors.goldLight,
          labelColor: AppColors.goldLight,
          unselectedLabelColor: Colors.white70,
          labelStyle: AppTypography.cairo(fontWeight: FontWeight.bold, fontSize: 13),
          tabs: [
            const Tab(text: 'السور'),
            const Tab(text: 'الأجزاء والأحزاب'),
            Tab(text: 'السجدات (${ArabicUtils.toArabicDigits(Quran15LinesService.sajdahReferences.length)})'),
            const Tab(text: 'بحث الآيات'),
            Tab(text: 'الفواصل والملاحظات (${ArabicUtils.toArabicDigits(_bookmarks.length + _notes.length)})'),
          ],
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: TabBarView(
            controller: _tabController,
            children: [
              _buildSurahsTab(isDark),
              _buildJuzHizbTab(isDark),
              _buildSajdahsTab(isDark),
              _buildAyahSearchTab(isDark),
              _buildBookmarksNotesTab(isDark),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSurahsTab(bool isDark) {
    final normalizedQuery = ArabicUtils.normalizeArabic(_surahQuery);
    final filteredSurahs = QuranData.allSurahs.where((s) {
      final matchesSearch = normalizedQuery.isEmpty ||
          ArabicUtils.normalizeArabic(s.name).contains(normalizedQuery) ||
          s.englishName.toLowerCase().contains(normalizedQuery) ||
          s.number.toString() == normalizedQuery;
      if (_filterType == 'Meccan') return matchesSearch && s.isMeccan;
      if (_filterType == 'Medinan') return matchesSearch && !s.isMeccan;
      return matchesSearch;
    }).toList();

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkSurface : Colors.white,
            border: Border(
              bottom: BorderSide(color: AppColors.gold.withValues(alpha: 0.2)),
            ),
          ),
          child: Column(
            children: [
              TextField(
                controller: _surahSearchController,
                onChanged: (val) => setState(() => _surahQuery = val),
                decoration: InputDecoration(
                  hintText: 'ابحث عن سورة بالاسم أو الرقم...',
                  hintStyle: AppTypography.cairo(color: AppColors.textMuted, fontSize: 14),
                  prefixIcon: const Icon(Icons.search_rounded, color: AppColors.gold),
                  suffixIcon: _surahQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear_rounded),
                          onPressed: () {
                            _surahSearchController.clear();
                            setState(() => _surahQuery = '');
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: isDark ? AppColors.darkCard : AppColors.parchment,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(color: AppColors.gold.withValues(alpha: 0.3)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(color: AppColors.gold.withValues(alpha: 0.2)),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  _buildFilterChip('الكل', 'all', isDark),
                  _buildFilterChip('السور المكية (٨٦)', 'Meccan', isDark),
                  _buildFilterChip('السور المدنية (٢٨)', 'Medinan', isDark),
                ],
              ),
            ],
          ),
        ),
        InkWell(
          onTap: () => _openSurah(
            surahNumber: _bookmarkSurah,
            initialAyah: _bookmarkAyah,
          ),
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.gold.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.gold.withValues(alpha: 0.3)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      const Icon(Icons.bookmark_added_rounded, color: AppColors.gold, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'موضع ختمتك الحالية: سورة ${QuranData.allSurahs.firstWhere((s) => s.number == _bookmarkSurah, orElse: () => QuranData.allSurahs.first).name} (آية ${ArabicUtils.toArabicDigits(_bookmarkAyah)})',
                          style: AppTypography.cairo(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: isDark ? AppColors.goldLight : AppColors.primaryDark,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.arrow_forward_ios_rounded, size: 12, color: AppColors.gold),
              ],
            ),
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            itemCount: filteredSurahs.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final surah = filteredSurahs[index];
              return Card(
                elevation: 1,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: AppColors.gold.withValues(alpha: 0.15)),
                ),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  leading: SizedBox(
                    width: 44,
                    height: 44,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        CustomPaint(
                          size: const Size(40, 40),
                          painter: IslamicStarPainter(
                            color: AppColors.gold,
                            strokeWidth: 1.2,
                          ),
                        ),
                        Text(
                          ArabicUtils.toArabicDigits(surah.number),
                          style: AppTypography.cairo(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: isDark ? AppColors.goldLight : AppColors.primaryDark,
                          ),
                        ),
                      ],
                    ),
                  ),
                  title: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          'سورة ${surah.name}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.amiri(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: isDark ? Colors.white : AppColors.textDark,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        surah.englishName,
                        style: AppTypography.cairo(
                          fontSize: 12,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                  subtitle: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: surah.isMeccan
                              ? Colors.amber.withValues(alpha: 0.15)
                              : Colors.teal.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          surah.revelationArabic,
                          style: AppTypography.cairo(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: surah.isMeccan ? Colors.amber[800] : Colors.teal,
                          ),
                        ),
                      ),
                      Text(
                        '${ArabicUtils.toArabicDigits(surah.numberOfAyahs)} آيات',
                        style: AppTypography.cairo(fontSize: 12, color: AppColors.textMuted),
                      ),
                      Text(
                        '• صفحة ${ArabicUtils.toArabicDigits(surah.startPage)}',
                        style: AppTypography.cairo(fontSize: 11, color: AppColors.textMuted),
                      ),
                    ],
                  ),
                  trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: AppColors.gold),
                  onTap: () => _openSurah(surahNumber: surah.number, initialPage: surah.startPage),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildJuzHizbTab(bool isDark) {
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: 30,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, idx) {
        final juz = idx + 1;
        final juzPage = Quran15LinesService.juzStartPages[idx];
        final firstHizb = juz * 2 - 1;
        final secondHizb = juz * 2;
        final secondHizbPage = Quran15LinesService.getHizbStartPage(secondHizb);
        final surahAtStart = Quran15LinesService.instance.getSurahForPage(juzPage);

        return Card(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: AppColors.gold.withValues(alpha: 0.2)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => _openSurah(
                    surahNumber: surahAtStart.number,
                    initialPage: juzPage,
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: AppColors.gold.withValues(alpha: 0.16),
                        child: Text(
                          ArabicUtils.toArabicDigits(juz),
                          style: AppTypography.cairo(
                            fontWeight: FontWeight.bold,
                            color: isDark ? AppColors.goldLight : AppColors.primaryDark,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              ArabicUtils.getJuzName(juz),
                              style: AppTypography.cairo(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                color: isDark ? AppColors.goldLight : AppColors.primary,
                              ),
                            ),
                            Text(
                              'يبدأ من سورة ${surahAtStart.name} • صفحة ${ArabicUtils.toArabicDigits(juzPage)}',
                              style: AppTypography.cairo(
                                fontSize: 12,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: AppColors.gold),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          final s = Quran15LinesService.instance.getSurahForPage(juzPage);
                          _openSurah(surahNumber: s.number, initialPage: juzPage);
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: isDark ? AppColors.goldLight : AppColors.primary,
                          side: BorderSide(color: AppColors.gold.withValues(alpha: 0.35)),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        child: Text(
                          'الحزب ${ArabicUtils.toArabicDigits(firstHizb)} (ص ${ArabicUtils.toArabicDigits(juzPage)})',
                          style: AppTypography.cairo(fontSize: 12, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          final s = Quran15LinesService.instance.getSurahForPage(secondHizbPage);
                          _openSurah(surahNumber: s.number, initialPage: secondHizbPage);
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: isDark ? AppColors.goldLight : AppColors.primary,
                          side: BorderSide(color: AppColors.gold.withValues(alpha: 0.35)),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        child: Text(
                          'الحزب ${ArabicUtils.toArabicDigits(secondHizb)} (ص ${ArabicUtils.toArabicDigits(secondHizbPage)})',
                          style: AppTypography.cairo(fontSize: 12, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSajdahsTab(bool isDark) {
    final sajdahs = Quran15LinesService.sajdahReferences;
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: sajdahs.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, idx) {
        final ref = sajdahs[idx];
        final surah =
            QuranData.allSurahs[(ref.surahNumber - 1).clamp(0, 113)];
        final page = _datasetReady
            ? Quran15LinesService.instance.getPageForAyah(
                ref.surahNumber,
                ref.ayahNumber,
              )
            : surah.startPage;

        return Card(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: AppColors.gold.withValues(alpha: 0.25)),
          ),
          child: ListTile(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            leading: CircleAvatar(
              backgroundColor: AppColors.gold.withValues(alpha: 0.18),
              child: Text(
                ArabicUtils.toArabicDigits(idx + 1),
                style: AppTypography.cairo(
                  fontWeight: FontWeight.bold,
                  color: isDark ? AppColors.goldLight : AppColors.primaryDark,
                ),
              ),
            ),
            title: Row(
              children: [
                Expanded(
                  child: Text(
                    'سورة ${surah.name} • آية ${ArabicUtils.toArabicDigits(ref.ayahNumber)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.amiri(
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : AppColors.textDark,
                    ),
                  ),
                ),
                const Text(
                  ' ۩ ',
                  style: TextStyle(fontSize: 18, color: AppColors.goldDark),
                ),
              ],
            ),
            subtitle: Text(
              'صفحة ${ArabicUtils.toArabicDigits(page)} • ${Quran15LinesService.getJuzForPage(page) > 0 ? ArabicUtils.getJuzName(Quran15LinesService.getJuzForPage(page)) : ""}',
              style: AppTypography.cairo(
                fontSize: 12,
                color: AppColors.textMuted,
              ),
            ),
            trailing: const Icon(Icons.arrow_forward_ios_rounded,
                size: 14, color: AppColors.gold),
            onTap: () => _openSurah(
              surahNumber: ref.surahNumber,
              initialAyah: ref.ayahNumber,
              initialPage: page,
            ),
          ),
        );
      },
    );
  }

  Widget _buildAyahSearchTab(bool isDark) {
    final normalized = ArabicUtils.normalizeForQuranSearch(_ayahQuery);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            controller: _ayahSearchController,
            onChanged: _onAyahSearchChanged,
            decoration: InputDecoration(
              hintText: 'ابحث في جميع آيات القرآن (بدون الحاجة لتشكيل أو إنترنت)...',
              hintStyle: AppTypography.cairo(fontSize: 13, color: AppColors.textMuted),
              prefixIcon: const Icon(Icons.manage_search_rounded, color: AppColors.gold),
              suffixIcon: _ayahQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear_rounded),
                      onPressed: () {
                        _ayahSearchController.clear();
                        _onAyahSearchChanged('');
                      },
                    )
                  : null,
              filled: true,
              fillColor: isDark ? AppColors.darkSurface : Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide(color: AppColors.gold.withValues(alpha: 0.35)),
              ),
            ),
          ),
        ),
        Expanded(
          child: !_datasetReady
              ? const Center(child: CircularProgressIndicator(color: AppColors.gold))
              : normalized.length < 2
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.menu_book_rounded,
                                size: 52, color: AppColors.gold.withValues(alpha: 0.6)),
                            const SizedBox(height: 12),
                            Text(
                              'اكتب كلمتين أو حرفين على الأقل للبحث الفوري في الـ ٦٢٣٦ آية أوفلاين',
                              textAlign: TextAlign.center,
                              style: AppTypography.cairo(
                                fontSize: 14,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : _ayahResults.isEmpty
                      ? Center(
                          child: Text(
                            'لم يتم العثور على آيات مطابقة لـ "$_ayahQuery"',
                            style: AppTypography.cairo(color: AppColors.textMuted),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                          itemCount: _ayahResults.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 10),
                          itemBuilder: (context, idx) {
                            final item = _ayahResults[idx];
                            return InkWell(
                              onTap: () => _openSurah(
                                surahNumber: item.surah.number,
                                initialAyah: item.ayahNumberInSurah,
                                initialPage: item.pageNumber,
                              ),
                              borderRadius: BorderRadius.circular(16),
                              child: Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: isDark ? AppColors.darkCard : Colors.white,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: AppColors.gold.withValues(alpha: 0.25)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Flexible(
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                                            decoration: BoxDecoration(
                                              color: AppColors.gold.withValues(alpha: 0.16),
                                              borderRadius: BorderRadius.circular(10),
                                            ),
                                            child: Text(
                                              'سورة ${item.surah.name} • آية ${ArabicUtils.toArabicDigits(item.ayahNumberInSurah)}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: AppTypography.cairo(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.bold,
                                                color: isDark ? AppColors.goldLight : AppColors.goldDark,
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          'صفحة ${ArabicUtils.toArabicDigits(item.pageNumber)}',
                                          style: AppTypography.cairo(fontSize: 11, color: AppColors.textMuted),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      '﴿ ${item.text} ﴾',
                                      textDirection: TextDirection.rtl,
                                      style: AppTypography.quran(
                                        fontSize: 19,
                                        color: isDark ? Colors.white : AppColors.textDark,
                                        height: 1.9,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
        ),
      ],
    );
  }

  Widget _buildBookmarksNotesTab(bool isDark) {
    final noteEntries = _notes.entries.toList();
    if (_bookmarks.isEmpty && noteEntries.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            'لا توجد فواصل إضافية أو ملاحظات حتى الآن.\nاضغط على أي آية داخل المصحف لحفظ فاصلة أو كتابة خاطرة.',
            textAlign: TextAlign.center,
            style: AppTypography.cairo(fontSize: 14, color: AppColors.textMuted, height: 1.8),
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_bookmarks.isNotEmpty) ...[
          Text(
            'العلامات والفواصل المحفوظة',
            style: AppTypography.cairo(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: AppColors.goldDark,
            ),
          ),
          const SizedBox(height: 8),
          ..._bookmarks.map((bm) {
            final surah = QuranData.allSurahs[(bm.surahNumber - 1).clamp(0, 113)];
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: Color(bm.colorValue).withValues(alpha: 0.2),
                  child: Icon(Icons.bookmark_rounded, color: Color(bm.colorValue)),
                ),
                title: Text(
                  '${bm.label} • سورة ${surah.name}',
                  style: AppTypography.cairo(fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  'آية ${ArabicUtils.toArabicDigits(bm.ayahNumber)} • صفحة ${ArabicUtils.toArabicDigits(bm.pageNumber)}',
                  style: AppTypography.cairo(fontSize: 12),
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline_rounded, color: AppColors.error),
                  onPressed: () async {
                    final storage = await StorageService.getInstance();
                    await storage.removeBookmark(bm.id);
                    _loadSavedState();
                  },
                ),
                onTap: () => _openSurah(
                  surahNumber: bm.surahNumber,
                  initialAyah: bm.ayahNumber,
                  initialPage: bm.pageNumber,
                ),
              ),
            );
          }),
          const SizedBox(height: 16),
        ],
        if (noteEntries.isNotEmpty) ...[
          Text(
            'ملاحظاتك وخواطرك القرآنية',
            style: AppTypography.cairo(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: AppColors.goldDark,
            ),
          ),
          const SizedBox(height: 8),
          ...noteEntries.map((entry) {
            final ref = Quran15LinesService.getSurahAndAyahFromGlobal(entry.key);
            final surah = QuranData.allSurahs[(ref.surahNumber - 1).clamp(0, 113)];
            final page = Quran15LinesService.instance.getPageForGlobalAyah(entry.key);
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0x1AD4AF37),
                  child: Icon(Icons.edit_note_rounded, color: AppColors.gold),
                ),
                title: Text(
                  'سورة ${surah.name} • آية ${ArabicUtils.toArabicDigits(ref.ayahNumberInSurah)}',
                  style: AppTypography.cairo(fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  entry.value,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.cairo(fontSize: 12.5),
                ),
                trailing: Text(
                  'ص ${ArabicUtils.toArabicDigits(page)}',
                  style: AppTypography.cairo(fontSize: 11, color: AppColors.textMuted),
                ),
                onTap: () => _openSurah(
                  surahNumber: ref.surahNumber,
                  initialAyah: ref.ayahNumberInSurah,
                  initialPage: page,
                ),
              ),
            );
          }),
        ],
      ],
    );
  }

  Widget _buildFilterChip(String label, String type, bool isDark) {
    final isSelected = _filterType == type;
    return ChoiceChip(
      label: Text(
        label,
        style: AppTypography.cairo(
          fontSize: 12,
          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          color: isSelected
              ? Colors.white
              : (isDark ? Colors.white70 : AppColors.textDark),
        ),
      ),
      selected: isSelected,
      selectedColor: AppColors.primary,
      onSelected: (_) => setState(() => _filterType = type),
    );
  }
}
