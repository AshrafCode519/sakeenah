import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import '../../core/services/audio_download_manager.dart';
import '../../core/services/audio_service.dart';
import '../../core/services/quran_15_lines_service.dart';
import '../../core/services/storage_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/arabic_numbers.dart';
import '../../core/utils/surah_audio_sync.dart';
import '../../core/utils/tajweed_parser.dart';
import '../../data/quran_data.dart';
import '../../models/ayah_model.dart';
import '../../models/quran_bookmark.dart';
import '../../models/surah_model.dart';
import '../settings/audio_downloads_screen.dart';
import '../widgets/mini_audio_bar.dart';
import 'ayah_card_screen.dart';
import 'widgets/ayah_action_toolbar.dart';
import 'widgets/ayah_mushaf_view.dart';
import 'widgets/mushaf_tafseer_sheet.dart';

class SurahReaderScreen extends StatefulWidget {
  final SurahModel surah;
  final int initialAyah;
  final int? initialPage;

  const SurahReaderScreen({
    super.key,
    required this.surah,
    this.initialAyah = 1,
    this.initialPage,
  });

  @override
  State<SurahReaderScreen> createState() => _SurahReaderScreenState();
}

class _SurahReaderScreenState extends State<SurahReaderScreen> {
  int _currentPage = 1;
  PageController? _pageController;
  bool _isLoading = true;
  bool _isMushafPageView = true;
  bool _doublePageEnabled = true;
  bool _tajweedEnabled = false;
  bool _hifzModeEnabled = false;
  bool _hifzFirstWordHint = true;
  bool _syncPageWithSurahAudio = true;
  final Set<int> _revealedHifzGlobals = {};

  AyahModel? _selectedAyah;
  int? _bookmarkAyahNumber;
  int? _bookmarkSurahNumber;
  int? _bookmarkPageNumber;
  Set<int> _multiBookmarkGlobals = {};
  Set<int> _notedGlobals = {};
  int? _activePlayingAyah;

  final QuranAudioService _audioService = QuranAudioService();
  final ScrollController _cardScrollController = ScrollController();

  // For card view mode
  List<AyahModel> _cardModeAyahs = [];
  int _loadedCardSurah = 0;
  bool _cardLoadFailed = false;
  int? _lastSyncedAudioPage;

  /// A page counts as read (daily ring, streak and Khatmah) only after it has
  /// stayed on screen this long, so flipping or jumping through pages does not.
  static const Duration _readingDwell = Duration(seconds: 15);
  Timer? _readingDwellTimer;

  /// While continuous recitation plays, the reader follows the playing ayah.
  /// Turning the page by hand pauses that until the recitation reaches the
  /// page being viewed, or the user taps "jump to playing ayah".
  bool _followRecitation = true;

  /// True while the current mushaf page is pinch-zoomed.
  bool _mushafZoomed = false;

  /// Text size multiplier for the card (ayah-by-ayah) view.
  double _quranTextScale = 1.0;

  @override
  void initState() {
    super.initState();
    _activePlayingAyah = _audioService.currentAyahPlaying.value;
    _initReader();
    _audioService.currentAyahPlaying.addListener(_onAudioAyahChanged);
    _audioService.surahPlaybackProgress.addListener(_onSurahAudioProgress);
  }

  @override
  void dispose() {
    _readingDwellTimer?.cancel();
    _audioService.currentAyahPlaying.removeListener(_onAudioAyahChanged);
    _audioService.surahPlaybackProgress.removeListener(_onSurahAudioProgress);
    _pageController?.dispose();
    _cardScrollController.dispose();
    super.dispose();
  }

  Future<void> _initReader() async {
    await Quran15LinesService.instance.init();

    final storage = await StorageService.getInstance();
    _bookmarkSurahNumber = storage.bookmarkSurah;
    _bookmarkAyahNumber = storage.bookmarkAyah;
    _bookmarkPageNumber = storage.bookmarkPage;
    _doublePageEnabled = storage.doublePageDesktopMushaf;
    _tajweedEnabled = storage.tajweedColorsEnabled;
    _hifzFirstWordHint = storage.hifzFirstWordHint;
    _syncPageWithSurahAudio = storage.syncMushafPageWithSurahAudio;
    _quranTextScale = storage.quranTextScale;
    _syncMarkerSets(storage);

    int targetPage = widget.surah.startPage;
    if (widget.initialPage != null) {
      targetPage = widget.initialPage!.clamp(1, 604);
    } else if (widget.initialAyah > 1) {
      targetPage = Quran15LinesService.instance.getPageForAyah(
        widget.surah.number,
        widget.initialAyah,
      );
    } else if (widget.surah.number == _bookmarkSurahNumber &&
        _bookmarkPageNumber != null) {
      targetPage = _bookmarkPageNumber!;
    }

    _currentPage = targetPage.clamp(1, 604);
    if (!mounted) return;
    _pageController = PageController(initialPage: _currentPage - 1);
    storage.setLastReadPage(_currentPage);

    setState(() {
      _isLoading = false;
    });
    _startReadingDwell(_currentPage);

    final initialSurah = Quran15LinesService.instance.getSurahForPage(_currentPage);
    _loadCardModeAyahs(initialSurah.number);
  }

  void _syncMarkerSets(StorageService storage) {
    final bmGlobals = <int>{};
    for (final b in storage.getBookmarks()) {
      bmGlobals.add(
        Quran15LinesService.getGlobalAyahNumber(b.surahNumber, b.ayahNumber),
      );
    }
    _multiBookmarkGlobals = bmGlobals;
    _notedGlobals = storage.getAllAyahNotes().keys.toSet();
  }

  Future<void> _refreshMarkers() async {
    final storage = await StorageService.getInstance();
    if (!mounted) return;
    setState(() {
      _bookmarkSurahNumber = storage.bookmarkSurah;
      _bookmarkAyahNumber = storage.bookmarkAyah;
      _bookmarkPageNumber = storage.bookmarkPage;
      _syncMarkerSets(storage);
    });
  }

  bool _isDoubleSpreadActive(BuildContext context) {
    return _isMushafPageView &&
        _doublePageEnabled &&
        MediaQuery.of(context).size.width >= 940;
  }

  int _spreadRightPage(int page) {
    return page.isOdd ? page : (page - 1).clamp(1, 603);
  }

  /// Whether [page] is on screen (either page of a two-page spread).
  bool _isPageVisible(int page) {
    if (_isMushafPageView && _isDoubleSpreadActive(context)) {
      final right = _spreadRightPage(_currentPage);
      final left = right < 604 ? right + 1 : right;
      return page == right || page == left;
    }
    return page == _currentPage;
  }

  void _onAudioAyahChanged() {
    if (!mounted) return;
    final active = _audioService.currentAyahPlaying.value;
    setState(() {
      _activePlayingAyah = active;
    });

    if (active == null) {
      _followRecitation = true;
      return;
    }
    final isSurahStream = _audioService.currentSurahPlaying.value != null;
    if (isSurahStream) {
      if (!_syncPageWithSurahAudio || !_isMushafPageView) return;
    } else if (!_audioService.isContinuousMode.value) {
      return;
    }
    final targetPage = Quran15LinesService.instance.getPageForGlobalAyah(active);
    if (_isPageVisible(targetPage)) {
      // The recitation has reached the page being read: follow it again.
      _followRecitation = true;
      return;
    }
    if (_followRecitation) {
      if (isSurahStream) _lastSyncedAudioPage = targetPage;
      _jumpToPage(targetPage);
    }
  }

  /// Called for page changes the user makes (swipe, buttons, jumps). While a
  /// continuous recitation plays elsewhere, stop pulling the view back to it.
  void _onManualPageChange(int page) {
    final playing = _audioService.currentAyahPlaying.value;
    if (playing == null || !_audioService.isContinuousMode.value) return;
    final playingPage =
        Quran15LinesService.instance.getPageForGlobalAyah(playing);
    _followRecitation = _isPageVisible(playingPage);
  }

  void _syncPageControllerToCurrentPage() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final controller = _pageController;
      if (controller != null && controller.hasClients) {
        final targetIndex = (_currentPage - 1).clamp(0, 603);
        if (controller.page?.round() != targetIndex) {
          controller.jumpToPage(targetIndex);
        }
      }
    });
  }

  /// Remembers [page] as the place to continue from and starts the reading
  /// timer for the page(s) now on screen.
  void _markVisiblePagesRead(int page) {
    StorageService.getInstance().then((storage) => storage.setLastReadPage(page));
    _startReadingDwell(page);
  }

  /// Restarts the dwell timer for the page(s) now on screen. When it fires,
  /// each visible page counts toward today's ring and streak, and is offered
  /// to the Khatmah in order; the plan only moves if that page is the one it
  /// is waiting for.
  void _startReadingDwell(int page) {
    _readingDwellTimer?.cancel();
    final visible = <int>[page];
    if (mounted && _isDoubleSpreadActive(context)) {
      final right = _spreadRightPage(page);
      visible
        ..clear()
        ..add(right);
      if (right + 1 <= 604) visible.add(right + 1);
    }
    _readingDwellTimer = Timer(_readingDwell, () async {
      if (!mounted) return;
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
      final storage = await StorageService.getInstance();
      for (final p in visible) {
        await storage.markQuranPageRead(p);
        await storage.creditKhatmahPageRead(p);
      }
    });
  }

  SurahAudioSyncPlan? _audioSyncPlan;

  void _onSurahAudioProgress() {
    if (!mounted || !_syncPageWithSurahAudio || !_isMushafPageView) return;
    if (_audioService.hasExactSurahTiming.value) return;
    if (_lastSyncedAudioPage != null && _lastSyncedAudioPage != _currentPage) {
      return;
    }
    final playingSurah = _audioService.currentSurahPlaying.value;
    if (playingSurah == null) return;
    final ratio = _audioService.surahPlaybackProgress.value.clamp(0.0, 1.0);
    final targetPage = estimatePageForSurahProgress(
      playingSurah.clamp(1, 114),
      ratio,
      plan: _audioSyncPlan,
      onPlan: (plan) => _audioSyncPlan = plan,
    );
    if (_isDoubleSpreadActive(context)) {
      final right = _spreadRightPage(_currentPage);
      final left = right < 604 ? right + 1 : right;
      if (targetPage != right && targetPage != left) {
        _lastSyncedAudioPage = targetPage;
        _jumpToPage(targetPage);
      } else {
        _lastSyncedAudioPage = _currentPage;
      }
    } else if (targetPage != _currentPage) {
      _lastSyncedAudioPage = targetPage;
      _jumpToPage(targetPage);
    } else {
      _lastSyncedAudioPage = _currentPage;
    }
  }

  void _onPageChanged(int index) {
    final newPage = index + 1;
    setState(() {
      _currentPage = newPage;
      _selectedAyah = null;
      _mushafZoomed = false;
    });

    _onManualPageChange(newPage);
    _markVisiblePagesRead(newPage);

    final activeSurah = Quran15LinesService.instance.getSurahForPage(newPage);
    if (activeSurah.number != _loadedCardSurah) {
      _loadCardModeAyahs(activeSurah.number);
    }
  }

  void _goToNextPage() {
    if (_isDoubleSpreadActive(context)) {
      final right = _spreadRightPage(_currentPage);
      if (right + 2 <= 604) {
        _jumpToPage(right + 2);
      }
      return;
    }
    final controller = _pageController;
    if (_currentPage < 604 && controller != null && controller.hasClients) {
      controller.nextPage(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    }
  }

  void _goToPreviousPage() {
    if (_isDoubleSpreadActive(context)) {
      final right = _spreadRightPage(_currentPage);
      if (right - 2 >= 1) {
        _jumpToPage(right - 2);
      }
      return;
    }
    final controller = _pageController;
    if (_currentPage > 1 && controller != null && controller.hasClients) {
      controller.previousPage(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    }
  }

  void _jumpToPage(int page) {
    final clamped = page.clamp(1, 604);
    final controller = _pageController;
    if (controller != null && controller.hasClients) {
      controller.jumpToPage(clamped - 1);
    }
    setState(() {
      _currentPage = clamped;
      _selectedAyah = null;
      _mushafZoomed = false;
    });
    _onManualPageChange(clamped);
    _markVisiblePagesRead(clamped);
    final activeSurah = Quran15LinesService.instance.getSurahForPage(clamped);
    if (activeSurah.number != _loadedCardSurah) {
      _loadCardModeAyahs(activeSurah.number);
    }
  }

  void _onAyahSelected(AyahModel ayah) {
    setState(() {
      if (_hifzModeEnabled && !_revealedHifzGlobals.contains(ayah.number)) {
        _revealedHifzGlobals.add(ayah.number);
        return;
      }
      if (_selectedAyah?.numberInSurah == ayah.numberInSurah &&
          _selectedAyah?.surahNumber == ayah.surahNumber) {
        _selectedAyah = null;
      } else {
        _selectedAyah = ayah;
      }
    });
  }

  void _openTajweedLegendSheet() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: isDark ? AppColors.darkSurface : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'دليل ألوان التجويد التلقائي',
              style: AppTypography.cairo(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: isDark ? AppColors.goldLight : AppColors.primary,
              ),
            ),
            const SizedBox(height: 12),
            ...TajweedParser.legend.map((meta) {
              final color = meta.colorForBrightness(isDark);
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 14,
                      height: 14,
                      margin: const EdgeInsets.only(top: 4),
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            meta.titleArabic,
                            style: AppTypography.cairo(
                              fontWeight: FontWeight.bold,
                              fontSize: 13.5,
                              color: color,
                            ),
                          ),
                          Text(
                            meta.shortDesc,
                            style: AppTypography.cairo(
                              fontSize: 12,
                              color: isDark ? Colors.white70 : AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }

  void _playRecitation(AyahModel ayah, {bool continuous = true}) {
    if (_activePlayingAyah == ayah.number) {
      _audioService.stop();
    } else {
      _audioService.playAyahAudio(
        globalAyahNumber: ayah.number,
        continuous: continuous,
      );
    }
  }

  void _togglePlayOrPauseFromShortcut() {
    if (_audioService.currentAyahPlaying.value != null) {
      if (_audioService.isPlaying.value) {
        _audioService.pause();
      } else {
        _audioService.resume();
      }
      return;
    }
    if (_selectedAyah != null) {
      _playRecitation(_selectedAyah!, continuous: true);
      return;
    }
    final pageAyahs = Quran15LinesService.instance.getAyahsOnPage(_currentPage);
    if (pageAyahs.isNotEmpty) {
      _playRecitation(pageAyahs.first, continuous: true);
    }
  }

  /// Text size for the card view. The 15-line mushaf keeps its page layout;
  /// there the text is enlarged by pinching the page.
  Future<void> _openTextSizeSheet() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: isDark ? AppColors.darkSurface : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'حجم خط القرآن',
                  style: AppTypography.cairo(
                    fontSize: 15.5,
                    fontWeight: FontWeight.bold,
                    color: isDark ? AppColors.goldLight : AppColors.primary,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ',
                  textAlign: TextAlign.center,
                  textDirection: TextDirection.rtl,
                  style: AppTypography.quran(fontSize: 22.5 * _quranTextScale),
                ),
                Slider(
                  value: _quranTextScale,
                  min: StorageService.minQuranTextScale,
                  max: StorageService.maxQuranTextScale,
                  divisions: 15,
                  label: '${(_quranTextScale * 100).round()}٪',
                  activeColor: AppColors.gold,
                  onChanged: (v) {
                    setSheet(() {});
                    setState(() => _quranTextScale = v);
                  },
                  onChangeEnd: (v) async {
                    final storage = await StorageService.getInstance();
                    await storage.setQuranTextScale(v);
                  },
                ),
                Text(
                  'يتغير الخط في عرض البطاقات. في المصحف ذي الخمسة عشر سطراً كبِّر الصفحة بإصبعين.',
                  style: AppTypography.cairo(fontSize: 12, color: AppColors.textMuted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openTafseer(AyahModel ayah) async {
    final surah = QuranData.allSurahs.firstWhere(
      (s) => s.number == ayah.surahNumber,
      orElse: () => widget.surah,
    );
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MushafTafseerSheet(ayah: ayah, surah: surah),
    );
    _refreshMarkers();
  }

  Future<void> _bookmarkCurrentPage() async {
    final messenger = ScaffoldMessenger.of(context);
    final savedPage = _currentPage;
    final startCoord = Quran15LinesService.pageStarts[(savedPage - 1).clamp(0, 603)];
    final activeSurah = startCoord[0];
    final activeAyah = startCoord[1];
    final storage = await StorageService.getInstance();
    await storage.saveBookmark(
      surah: activeSurah,
      ayah: activeAyah,
      page: savedPage,
    );
    if (!mounted) return;
    setState(() {
      _bookmarkPageNumber = savedPage;
      _bookmarkSurahNumber = activeSurah;
      _bookmarkAyahNumber = activeAyah;
    });
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'تم حفظ الفاصلة عند صفحة ${ArabicUtils.toArabicDigits(savedPage)} (آية ${ArabicUtils.toArabicDigits(activeAyah)})',
          style: AppTypography.cairo(fontWeight: FontWeight.bold),
        ),
        backgroundColor: AppColors.primary,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _setBookmark(AyahModel ayah) async {
    final messenger = ScaffoldMessenger.of(context);
    final storage = await StorageService.getInstance();
    final page = Quran15LinesService.instance.getPageForGlobalAyah(ayah.number);
    await storage.saveBookmark(
      surah: ayah.surahNumber,
      ayah: ayah.numberInSurah,
      page: page,
    );
    if (!mounted) return;
    setState(() {
      _bookmarkSurahNumber = ayah.surahNumber;
      _bookmarkAyahNumber = ayah.numberInSurah;
      _bookmarkPageNumber = page;
    });
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'تم حفظ فاصلة الختمة عند الآية ${ArabicUtils.toArabicDigits(ayah.numberInSurah)} صفحة ${ArabicUtils.toArabicDigits(page)}',
          style: AppTypography.cairo(fontWeight: FontWeight.bold),
        ),
        backgroundColor: AppColors.primary,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _openAddBookmarkTagDialog(AyahModel ayah) async {
    final surah = QuranData.allSurahs[(ayah.surahNumber - 1).clamp(0, 113)];
    final labels = ['موضع حفظ', 'مراجعة اليوم', 'للتدبّر', 'فاصلة إضافية'];
    final colors = [0xFFD4AF37, 0xFF10B981, 0xFF3B82F6, 0xFFEF4444];
    String chosenLabel = labels.first;
    int chosenColor = colors.first;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('إضافة وسم ملون للآية', style: AppTypography.cairo(fontWeight: FontWeight.bold)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'سورة ${surah.name} • آية ${ArabicUtils.toArabicDigits(ayah.numberInSurah)}',
                style: AppTypography.cairo(fontSize: 13, color: AppColors.goldDark),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: labels.map((lbl) {
                  return ChoiceChip(
                    label: Text(lbl, style: AppTypography.cairo(fontSize: 12)),
                    selected: chosenLabel == lbl,
                    onSelected: (_) => setLocal(() => chosenLabel = lbl),
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: colors.map((c) {
                  final selected = chosenColor == c;
                  return InkWell(
                    onTap: () => setLocal(() => chosenColor = c),
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: Color(c),
                        shape: BoxShape.circle,
                        border: selected
                            ? Border.all(color: Colors.black, width: 2.5)
                            : null,
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('إلغاء', style: AppTypography.cairo()),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
              child: Text('حفظ', style: AppTypography.cairo(color: Colors.white)),
            ),
          ],
        ),
      ),
    );

    if (saved == true) {
      final storage = await StorageService.getInstance();
      final page = Quran15LinesService.instance.getPageForGlobalAyah(ayah.number);
      await storage.addOrUpdateBookmark(
        QuranBookmark(
          id: '${ayah.surahNumber}_${ayah.numberInSurah}',
          surahNumber: ayah.surahNumber,
          ayahNumber: ayah.numberInSurah,
          pageNumber: page,
          label: chosenLabel,
          colorValue: chosenColor,
          createdAt: DateTime.now(),
        ),
      );
      _refreshMarkers();
    }
  }

  void _openHifzAndAudioDialog() {
    final currentSurah = Quran15LinesService.instance.getSurahForPage(_currentPage);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _HifzAndOfflineAudioSheet(
        surah: currentSurah,
        currentPage: _currentPage,
        initialAyah: _selectedAyah?.numberInSurah ?? 1,
      ),
    );
  }

  void _openAyahCard(AyahModel ayah) {
    final surah = QuranData.allSurahs.firstWhere(
      (s) => s.number == ayah.surahNumber,
      orElse: () => widget.surah,
    );
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AyahCardScreen(ayah: ayah, surah: surah),
      ),
    );
  }

  void _copyAyah(AyahModel ayah) {
    final surah = QuranData.allSurahs.firstWhere(
      (s) => s.number == ayah.surahNumber,
      orElse: () => widget.surah,
    );
    Clipboard.setData(ClipboardData(
      text: '﴿${ayah.text}﴾ [سورة ${surah.name}: ${ArabicUtils.toArabicDigits(ayah.numberInSurah)}]',
    ));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('تم نسخ الآية الكريمة إلى الحافظة', style: AppTypography.cairo()),
        backgroundColor: AppColors.primary,
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _openQuickJumpDialog() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _QuickJumpSheet(
        currentPage: _currentPage,
        onPageSelected: (page) {
          Navigator.pop(ctx);
          _jumpToPage(page);
        },
      ),
    );
  }

  Future<void> _loadCardModeAyahs([int? targetSurahNumber]) async {
    final surahNum = targetSurahNumber ??
        Quran15LinesService.instance.getSurahForPage(_currentPage).number;
    _loadedCardSurah = surahNum;
    if (mounted) {
      setState(() => _cardLoadFailed = false);
    }

    final offlineAyahs = Quran15LinesService.instance.getSurahAyahsOffline(surahNum);
    if (offlineAyahs.isNotEmpty && mounted) {
      setState(() {
        _cardModeAyahs = offlineAyahs;
        _cardLoadFailed = false;
      });
    }

    final needsTafseerOrText = offlineAyahs.isEmpty ||
        offlineAyahs.any((a) => a.tafseer == null || a.tafseer!.isEmpty);
    if (!needsTafseerOrText) return;

    try {
      final url = Uri.parse(
          'https://api.alquran.cloud/v1/surah/$surahNum/editions/quran-uthmani,ar.muyassar');
      final response = await http.get(url).timeout(const Duration(seconds: 12));
      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        final editions = data['data'] as List<dynamic>;
        final uthmaniAyahs = editions[0]['ayahs'] as List<dynamic>;
        final tafseerAyahs = editions[1]['ayahs'] as List<dynamic>;

        final batchToCache = <int, String>{};
        final fetchedList = <AyahModel>[];
        // The text stays the bundled King Fahd Complex text when there is
        // one: the API's Uthmani text is encoded differently and would not
        // draw correctly in the Hafs font. Only the tafseer is taken.
        final offlineText = {for (final a in offlineAyahs) a.number: a.text};
        for (int i = 0; i < uthmaniAyahs.length; i++) {
          final u = uthmaniAyahs[i];
          final t = tafseerAyahs[i];
          final globalNum = u['number'] as int;
          final tafseerText = t['text'] as String;
          batchToCache[globalNum] = tafseerText;

          fetchedList.add(AyahModel(
            number: globalNum,
            numberInSurah: u['numberInSurah'] as int,
            surahNumber: surahNum,
            juz: u['juz'] as int? ?? 1,
            page: u['page'] as int? ?? 1,
            text: offlineText[globalNum] ?? u['text'] as String,
            tafseer: tafseerText,
          ));
        }

        await Quran15LinesService.cacheTafseerBatch(batchToCache);

        if (mounted && _loadedCardSurah == surahNum) {
          setState(() {
            _cardModeAyahs = fetchedList;
            _cardLoadFailed = false;
          });
        }
      } else if (mounted && _loadedCardSurah == surahNum && _cardModeAyahs.isEmpty) {
        setState(() => _cardLoadFailed = true);
      }
    } catch (_) {
      if (mounted && _loadedCardSurah == surahNum && _cardModeAyahs.isEmpty) {
        setState(() => _cardLoadFailed = true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currentSurah = Quran15LinesService.instance.getSurahForPage(_currentPage);
    final currentJuz = Quran15LinesService.getJuzForPage(_currentPage);
    final screenWidth = MediaQuery.of(context).size.width;
    final isCompact = screenWidth < 680;
    final isWide = screenWidth >= 940;
    final doubleSpread = _isDoubleSpreadActive(context);

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.arrowLeft): _goToNextPage,
        const SingleActivator(LogicalKeyboardKey.arrowRight): _goToPreviousPage,
        const SingleActivator(LogicalKeyboardKey.pageDown): _goToNextPage,
        const SingleActivator(LogicalKeyboardKey.pageUp): _goToPreviousPage,
        const SingleActivator(LogicalKeyboardKey.space): _togglePlayOrPauseFromShortcut,
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): _openQuickJumpDialog,
        const SingleActivator(LogicalKeyboardKey.keyB, control: true): _bookmarkCurrentPage,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: isDark ? const Color(0xFF0D1410) : const Color(0xFFEBE5D8),
          appBar: AppBar(
            centerTitle: !isCompact,
            titleSpacing: isCompact ? 0 : null,
            title: InkWell(
              onTap: _openQuickJumpDialog,
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Column(
                  crossAxisAlignment: isCompact
                      ? CrossAxisAlignment.start
                      : CrossAxisAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            'سُورَةُ ${currentSurah.name}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.amiri(
                              fontSize: isCompact ? 18 : 20,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(width: 2),
                        const Icon(Icons.arrow_drop_down_rounded, size: 19),
                      ],
                    ),
                    Text(
                      '${ArabicUtils.getJuzName(currentJuz)} • ص ${ArabicUtils.toArabicDigits(_currentPage)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.cairo(
                        fontSize: 10.5,
                        color: isDark ? Colors.white70 : AppColors.goldLight,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              ValueListenableBuilder<int?>(
                valueListenable: _audioService.currentSurahPlaying,
                builder: (_, playingSurah, _) {
                  final active = playingSurah == currentSurah.number;
                  return IconButton(
                    icon: Icon(
                      active
                          ? Icons.stop_circle_rounded
                          : Icons.radio_rounded,
                      color: active ? Colors.amber : null,
                    ),
                    tooltip: active
                        ? 'إيقاف تلاوة السورة (الإذاعة المصرية)'
                        : 'استماع السورة كاملة • محمود علي البنا (المجود - الإذاعة المصرية)',
                    onPressed: () {
                      if (active) {
                        _audioService.stop();
                      } else {
                        _lastSyncedAudioPage = null;
                        _audioService.playSurahEgyptianRadio(
                          surahNumber: currentSurah.number,
                          surahName: currentSurah.name,
                        );
                      }
                    },
                  );
                },
              ),
              if (!isCompact) ...[
                IconButton(
                  icon: Icon(
                    _tajweedEnabled
                        ? Icons.palette_rounded
                        : Icons.palette_outlined,
                    color: _tajweedEnabled ? Colors.amber : null,
                  ),
                  tooltip: _tajweedEnabled
                      ? 'إيقاف ألوان التجويد'
                      : 'تفعيل ألوان التجويد',
                  onPressed: () async {
                    final next = !_tajweedEnabled;
                    setState(() => _tajweedEnabled = next);
                    final storage = await StorageService.getInstance();
                    await storage.setTajweedColorsEnabled(next);
                  },
                ),
                IconButton(
                  icon: Icon(
                    _hifzModeEnabled
                        ? Icons.psychology_rounded
                        : Icons.psychology_outlined,
                    color: _hifzModeEnabled ? Colors.amber : null,
                  ),
                  tooltip: _hifzModeEnabled
                      ? 'إغلاق وضع التسميع والحفظ'
                      : 'وضع الحفظ والتسميع (إخفاء الآيات)',
                  onPressed: () {
                    setState(() {
                      _hifzModeEnabled = !_hifzModeEnabled;
                      _revealedHifzGlobals.clear();
                      _selectedAyah = null;
                    });
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.repeat_rounded),
                  tooltip: 'الحفظ والتكرار وتحميل التلاوة',
                  onPressed: _openHifzAndAudioDialog,
                ),
              ],
              if (isWide && _isMushafPageView)
                IconButton(
                  icon: Icon(
                    _doublePageEnabled
                        ? Icons.chrome_reader_mode_rounded
                        : Icons.article_outlined,
                  ),
                  tooltip: _doublePageEnabled
                      ? 'التبديل لصفحة واحدة'
                      : 'عرض صفحتين متقابلتين',
                  onPressed: () async {
                    final next = !_doublePageEnabled;
                    setState(() => _doublePageEnabled = next);
                    if (!next) {
                      _syncPageControllerToCurrentPage();
                    } else {
                      _markVisiblePagesRead(_currentPage);
                    }
                    final storage = await StorageService.getInstance();
                    await storage.setDoublePageDesktopMushaf(next);
                  },
                ),
              IconButton(
                icon: Icon(
                  _bookmarkPageNumber == _currentPage
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_border_rounded,
                ),
                color: _bookmarkPageNumber == _currentPage ? Colors.amber : null,
                tooltip: 'حفظ الفاصلة عند هذه الصفحة (Ctrl+B)',
                onPressed: _bookmarkCurrentPage,
              ),
              if (!isCompact)
                IconButton(
                  icon: Icon(
                    _isMushafPageView ? Icons.view_agenda_outlined : Icons.menu_book_rounded,
                  ),
                  tooltip: _isMushafPageView
                      ? 'عرض البطاقات والتفسير'
                      : 'مصحف الـ 15 سطر',
                  onPressed: () {
                    setState(() {
                      _isMushafPageView = !_isMushafPageView;
                      _selectedAyah = null;
                    });
                    if (_isMushafPageView) {
                      _syncPageControllerToCurrentPage();
                    } else if (_loadedCardSurah != currentSurah.number) {
                      _loadCardModeAyahs(currentSurah.number);
                    }
                  },
                ),
              PopupMenuButton<String>(
                tooltip: 'أدوات القراءة والحفظ',
                icon: Icon(
                  isCompact ? Icons.tune_rounded : Icons.more_vert_rounded,
                  color: (_tajweedEnabled || _hifzModeEnabled) && isCompact
                      ? Colors.amber
                      : null,
                ),
                onSelected: (val) async {
                  if (val == 'tajweed') {
                    final next = !_tajweedEnabled;
                    setState(() => _tajweedEnabled = next);
                    final storage = await StorageService.getInstance();
                    await storage.setTajweedColorsEnabled(next);
                  } else if (val == 'hifz_mask') {
                    setState(() {
                      _hifzModeEnabled = !_hifzModeEnabled;
                      _revealedHifzGlobals.clear();
                      _selectedAyah = null;
                    });
                  } else if (val == 'hifz_repeat') {
                    _openHifzAndAudioDialog();
                  } else if (val == 'toggle_view') {
                    setState(() {
                      _isMushafPageView = !_isMushafPageView;
                      _selectedAyah = null;
                    });
                    if (_isMushafPageView) {
                      _syncPageControllerToCurrentPage();
                    } else if (_loadedCardSurah != currentSurah.number) {
                      _loadCardModeAyahs(currentSurah.number);
                    }
                  } else if (val == 'text_size') {
                    _openTextSizeSheet();
                  } else if (val == 'legend') {
                    _openTajweedLegendSheet();
                  } else if (val == 'downloads') {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const AudioDownloadsScreen(),
                      ),
                    );
                  }
                },
                itemBuilder: (_) => [
                  if (isCompact) ...[
                    PopupMenuItem(
                      value: 'tajweed',
                      child: Row(
                        children: [
                          Icon(
                            _tajweedEnabled
                                ? Icons.check_box_rounded
                                : Icons.palette_outlined,
                            color: _tajweedEnabled ? AppColors.primaryAccent : null,
                            size: 19,
                          ),
                          const SizedBox(width: 8),
                          Text('ألوان التجويد', style: AppTypography.cairo()),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'hifz_mask',
                      child: Row(
                        children: [
                          Icon(
                            _hifzModeEnabled
                                ? Icons.check_box_rounded
                                : Icons.psychology_outlined,
                            color: _hifzModeEnabled ? AppColors.primaryAccent : null,
                            size: 19,
                          ),
                          const SizedBox(width: 8),
                          Text('وضع الحفظ والتسميع', style: AppTypography.cairo()),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'hifz_repeat',
                      child: Row(
                        children: [
                          const Icon(Icons.repeat_rounded, size: 19),
                          const SizedBox(width: 8),
                          Text('حلقة التكرار وتحميل السورة', style: AppTypography.cairo()),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'toggle_view',
                      child: Row(
                        children: [
                          Icon(
                            _isMushafPageView
                                ? Icons.view_agenda_outlined
                                : Icons.menu_book_rounded,
                            size: 19,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _isMushafPageView ? 'عرض البطاقات والتفسير' : 'مصحف الـ ١٥ سطر',
                            style: AppTypography.cairo(),
                          ),
                        ],
                      ),
                    ),
                    const PopupMenuDivider(),
                  ],
                  PopupMenuItem(
                    value: 'text_size',
                    child: Row(
                      children: [
                        const Icon(Icons.format_size_rounded, size: 19),
                        const SizedBox(width: 8),
                        Text('حجم خط القرآن', style: AppTypography.cairo()),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'legend',
                    child: Text('دليل ألوان التجويد', style: AppTypography.cairo()),
                  ),
                  PopupMenuItem(
                    value: 'downloads',
                    child: Text('مكتبة تنزيل التلاوات أوفلاين',
                        style: AppTypography.cairo()),
                  ),
                ],
              ),
            ],
          ),
          body: (_isLoading || _pageController == null)
              ? const Center(child: CircularProgressIndicator(color: AppColors.gold))
              : SafeArea(
                  top: false,
                  child: Column(
                    children: [
                      if (_hifzModeEnabled && _isMushafPageView)
                        _buildHifzToolbar(isDark),
                      Expanded(
                        child: !_isMushafPageView
                            ? _buildCardListView(isDark)
                            : doubleSpread
                                ? _buildDoublePageSpread(isDark)
                                : PageView.builder(
                                    controller: _pageController!,
                                    itemCount: 604,
                                    // While a page is pinch-zoomed, one-finger
                                    // drags pan the page instead of turning it.
                                    physics: _mushafZoomed
                                        ? const NeverScrollableScrollPhysics()
                                        : null,
                                    onPageChanged: _onPageChanged,
                                    itemBuilder: (context, index) {
                                      final pageNum = index + 1;
                                      return AyahMushafView(
                                        pageNumber: pageNum,
                                        selectedAyahNumberInSurah: _selectedAyah?.numberInSurah,
                                        selectedSurahNumber: _selectedAyah?.surahNumber,
                                        playingAyahGlobalNumber: _activePlayingAyah,
                                        bookmarkAyahNumberInSurah: _bookmarkAyahNumber,
                                        bookmarkSurahNumber: _bookmarkSurahNumber,
                                        multiBookmarkedGlobalAyahs: _multiBookmarkGlobals,
                                        notedGlobalAyahs: _notedGlobals,
                                        tajweedEnabled: _tajweedEnabled,
                                        hifzModeEnabled: _hifzModeEnabled,
                                        hifzFirstWordHint: _hifzFirstWordHint,
                                        revealedHifzGlobals: _revealedHifzGlobals,
                                        onAyahSelected: _onAyahSelected,
                                        onNextPage: _goToNextPage,
                                        onPreviousPage: _goToPreviousPage,
                                        hasNextPage: pageNum < 604,
                                        hasPreviousPage: pageNum > 1,
                                        onZoomChanged: (zoomed) {
                                          if (!mounted ||
                                              pageNum != _currentPage ||
                                              zoomed == _mushafZoomed) {
                                            return;
                                          }
                                          setState(() => _mushafZoomed = zoomed);
                                        },
                                      );
                                    },
                                  ),
                      ),
                      if (_selectedAyah != null)
                        AyahActionToolbar(
                          ayah: _selectedAyah!,
                          surah: QuranData.allSurahs.firstWhere(
                            (s) => s.number == _selectedAyah!.surahNumber,
                            orElse: () => currentSurah,
                          ),
                          isPlaying: _activePlayingAyah == _selectedAyah!.number,
                          isBookmarked:
                              _bookmarkAyahNumber == _selectedAyah!.numberInSurah &&
                                  _bookmarkSurahNumber == _selectedAyah!.surahNumber,
                          onPlay: () => _playRecitation(_selectedAyah!),
                          onTafseer: () => _openTafseer(_selectedAyah!),
                          onBookmark: () => _setBookmark(_selectedAyah!),
                          onAddBookmarkTag: () => _openAddBookmarkTagDialog(_selectedAyah!),
                          onShareCard: () => _openAyahCard(_selectedAyah!),
                          onCopy: () => _copyAyah(_selectedAyah!),
                          onClose: () => setState(() => _selectedAyah = null),
                        ),
                      MiniAudioBar(
                        onJumpToPlayingAyah: () {
                          _lastSyncedAudioPage = null;
                          _followRecitation = true;
                          final g = _audioService.currentAyahPlaying.value;
                          if (g != null) {
                            _jumpToPage(Quran15LinesService.instance.getPageForGlobalAyah(g));
                          }
                        },
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildHifzToolbar(bool isDark) {
    final isSpread = _isDoubleSpreadActive(context);
    final rightPage = isSpread ? _spreadRightPage(_currentPage) : _currentPage;
    final pageAyahs = <AyahModel>[
      ...Quran15LinesService.instance.getAyahsOnPage(rightPage),
      if (isSpread && rightPage + 1 <= 604)
        ...Quran15LinesService.instance.getAyahsOnPage(rightPage + 1),
    ];
    final total = pageAyahs.length;
    final revealedCount = pageAyahs
        .where((a) => _revealedHifzGlobals.contains(a.number))
        .length;
    final allRevealed = total > 0 && revealedCount >= total;
    final canHideSelected = _selectedAyah != null &&
        _revealedHifzGlobals.contains(_selectedAyah!.number);

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 2),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF152922) : const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.gold.withValues(alpha: 0.45)),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.psychology_rounded,
                  size: 18, color: AppColors.goldDark),
              const SizedBox(width: 6),
              Text(
                'اضغط على الآية لكشفها • ${ArabicUtils.toArabicDigits(revealedCount)}/${ArabicUtils.toArabicDigits(total)}',
                style: AppTypography.cairo(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: isDark ? AppColors.goldLight : AppColors.primary,
                ),
              ),
            ],
          ),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilterChip(
                label: Text('أول كلمة تلميح',
                    style: AppTypography.cairo(fontSize: 11)),
                selected: _hifzFirstWordHint,
                onSelected: (v) async {
                  setState(() => _hifzFirstWordHint = v);
                  final storage = await StorageService.getInstance();
                  await storage.setHifzFirstWordHint(v);
                },
              ),
              if (canHideSelected)
                TextButton.icon(
                  onPressed: () {
                    setState(() {
                      _revealedHifzGlobals.remove(_selectedAyah!.number);
                      _selectedAyah = null;
                    });
                  },
                  icon: const Icon(Icons.visibility_off_outlined, size: 15),
                  label: Text(
                    'إخفاء المحددة',
                    style: AppTypography.cairo(
                        fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                ),
              TextButton.icon(
                onPressed: () {
                  setState(() {
                    if (allRevealed) {
                      for (final a in pageAyahs) {
                        _revealedHifzGlobals.remove(a.number);
                      }
                    } else {
                      for (final a in pageAyahs) {
                        _revealedHifzGlobals.add(a.number);
                      }
                    }
                  });
                },
                icon: Icon(
                  allRevealed
                      ? Icons.visibility_off_rounded
                      : Icons.visibility_rounded,
                  size: 16,
                ),
                label: Text(
                  allRevealed ? 'إخفاء الكل' : 'كشف الصفحة',
                  style: AppTypography.cairo(
                      fontSize: 11.5, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDoublePageSpread(bool isDark) {
    final rightPage = _spreadRightPage(_currentPage);
    final leftPage = rightPage + 1 <= 604 ? rightPage + 1 : null;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Column(
        children: [
          Expanded(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1180),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: AyahMushafView(
                      pageNumber: rightPage,
                      isSpreadSidePage: true,
                      selectedAyahNumberInSurah: _selectedAyah?.numberInSurah,
                      selectedSurahNumber: _selectedAyah?.surahNumber,
                      playingAyahGlobalNumber: _activePlayingAyah,
                      bookmarkAyahNumberInSurah: _bookmarkAyahNumber,
                      bookmarkSurahNumber: _bookmarkSurahNumber,
                      multiBookmarkedGlobalAyahs: _multiBookmarkGlobals,
                      notedGlobalAyahs: _notedGlobals,
                      tajweedEnabled: _tajweedEnabled,
                      hifzModeEnabled: _hifzModeEnabled,
                      hifzFirstWordHint: _hifzFirstWordHint,
                      revealedHifzGlobals: _revealedHifzGlobals,
                      onAyahSelected: _onAyahSelected,
                    ),
                  ),
                  Container(
                    width: 2,
                    margin: const EdgeInsets.symmetric(vertical: 28, horizontal: 6),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          AppColors.gold.withValues(alpha: 0.45),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: leftPage != null
                        ? AyahMushafView(
                            pageNumber: leftPage,
                            isSpreadSidePage: true,
                            selectedAyahNumberInSurah: _selectedAyah?.numberInSurah,
                            selectedSurahNumber: _selectedAyah?.surahNumber,
                            playingAyahGlobalNumber: _activePlayingAyah,
                            bookmarkAyahNumberInSurah: _bookmarkAyahNumber,
                            bookmarkSurahNumber: _bookmarkSurahNumber,
                            multiBookmarkedGlobalAyahs: _multiBookmarkGlobals,
                            notedGlobalAyahs: _notedGlobals,
                            tajweedEnabled: _tajweedEnabled,
                            hifzModeEnabled: _hifzModeEnabled,
                            hifzFirstWordHint: _hifzFirstWordHint,
                            revealedHifzGlobals: _revealedHifzGlobals,
                            onAyahSelected: _onAyahSelected,
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1160),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton.icon(
                    onPressed: rightPage > 1 ? _goToPreviousPage : null,
                    icon: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
                    label: Text(
                      'الصفحتان السابقتان',
                      style: AppTypography.cairo(fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                    style: TextButton.styleFrom(foregroundColor: AppColors.gold),
                  ),
                  Expanded(
                    child: Text(
                      leftPage != null
                          ? 'صفحة ${ArabicUtils.toArabicDigits(rightPage)} - ${ArabicUtils.toArabicDigits(leftPage)}  •  (الأسهم للتقليب • Space للتلاوة)'
                          : 'صفحة ${ArabicUtils.toArabicDigits(rightPage)}',
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.cairo(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: isDark ? AppColors.goldLight : AppColors.goldDark,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: (leftPage != null && leftPage < 604) ? _goToNextPage : null,
                    label: Text(
                      'الصفحتان التاليتان',
                      style: AppTypography.cairo(fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                    icon: const Icon(Icons.arrow_back_ios_rounded, size: 14),
                    style: TextButton.styleFrom(foregroundColor: AppColors.gold),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCardListView(bool isDark) {
    if (_cardModeAyahs.isEmpty) {
      if (_cardLoadFailed) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.cloud_off_rounded,
                    size: 48, color: AppColors.gold),
                const SizedBox(height: 12),
                Text(
                  'تعذّر تحميل التفسير حالياً بدون إنترنت',
                  textAlign: TextAlign.center,
                  style: AppTypography.cairo(fontSize: 14, color: AppColors.textMuted),
                ),
                const SizedBox(height: 12),
                ElevatedButton.icon(
                  onPressed: () => _loadCardModeAyahs(_loadedCardSurah),
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: Text('إعادة المحاولة', style: AppTypography.cairo()),
                ),
              ],
            ),
          ),
        );
      }
      return const Center(child: CircularProgressIndicator(color: AppColors.gold));
    }
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView.builder(
          controller: _cardScrollController,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          itemCount: _cardModeAyahs.length,
          itemBuilder: (context, index) {
            final ayah = _cardModeAyahs[index];
            final isSelected = _selectedAyah?.numberInSurah == ayah.numberInSurah;
            final isPlaying = _activePlayingAyah == ayah.number;

            return InkWell(
              onTap: () => _onAyahSelected(ayah),
              borderRadius: BorderRadius.circular(16),
              child: Container(
                margin: const EdgeInsets.only(bottom: 14),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: isPlaying
                      ? AppColors.gold.withValues(alpha: 0.28)
                      : isSelected
                          ? AppColors.gold.withValues(alpha: 0.18)
                          : (isDark ? AppColors.darkSurface : Colors.white),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: (isPlaying || isSelected)
                        ? AppColors.gold
                        : AppColors.gold.withValues(alpha: 0.25),
                    width: (isPlaying || isSelected) ? 1.8 : 1.0,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.05),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppColors.gold.withValues(alpha: isDark ? 0.2 : 0.12),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppColors.gold.withValues(alpha: 0.35)),
                          ),
                          child: Text(
                            'آية ${ArabicUtils.toArabicDigits(ayah.numberInSurah)}',
                            style: AppTypography.cairo(
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                              color: isDark ? AppColors.goldLight : AppColors.goldDark,
                            ),
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: Icon(
                                isPlaying ? Icons.stop_circle_rounded : Icons.play_circle_fill_rounded,
                                color: isPlaying ? AppColors.gold : (isDark ? AppColors.goldLight : AppColors.primary),
                                size: 22,
                              ),
                              tooltip: isPlaying ? 'إيقاف التلاوة' : 'استماع متواصل من هذه الآية',
                              onPressed: () => _playRecitation(ayah),
                            ),
                            IconButton(
                              icon: const Icon(Icons.copy_rounded, size: 18),
                              color: AppColors.goldDark,
                              tooltip: 'نسخ الآية',
                              onPressed: () => _copyAyah(ayah),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${ayah.text} ﴿${ArabicUtils.toArabicDigits(ayah.numberInSurah)}﴾',
                      textAlign: TextAlign.justify,
                      textDirection: TextDirection.rtl,
                      style: AppTypography.quran(
                        fontSize: 22.5 * _quranTextScale,
                        color: isDark ? const Color(0xFFF2F4F3) : const Color(0xFF141F1A),
                        height: 2.1,
                      ),
                    ),
                    if (ayah.tafseer != null && ayah.tafseer!.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: isDark ? Colors.black26 : const Color(0xFFFAF7EE),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.gold.withValues(alpha: 0.18)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.menu_book_rounded, color: AppColors.gold, size: 14),
                                const SizedBox(width: 6),
                                Text(
                                  'التفسير الميسّر:',
                                  style: AppTypography.cairo(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.goldDark,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              ayah.tafseer!,
                              style: AppTypography.cairo(
                                fontSize: 13,
                                color: isDark ? Colors.white70 : Colors.black87,
                                height: 1.6,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _HifzAndOfflineAudioSheet extends StatefulWidget {
  final SurahModel surah;
  final int currentPage;
  final int initialAyah;

  const _HifzAndOfflineAudioSheet({
    required this.surah,
    required this.currentPage,
    required this.initialAyah,
  });

  @override
  State<_HifzAndOfflineAudioSheet> createState() => _HifzAndOfflineAudioSheetState();
}

class _HifzAndOfflineAudioSheetState extends State<_HifzAndOfflineAudioSheet> {
  late int _startAyah;
  late int _endAyah;
  int _repeatPerAyah = 3;
  int _cachedCount = 0;
  final AudioDownloadManager _downloads = AudioDownloadManager.instance;
  late final String _reciter = QuranAudioService().selectedReciter;

  @override
  void initState() {
    super.initState();
    final max = widget.surah.numberOfAyahs;
    final audio = QuranAudioService();
    int s = widget.initialAyah.clamp(1, max);
    int e = (s + 4).clamp(s, max);
    final rs = audio.rangeStartAyah.value;
    final re = audio.rangeEndAyah.value;
    if (rs != null && re != null) {
      final startRef = Quran15LinesService.getSurahAndAyahFromGlobal(rs);
      final endRef = Quran15LinesService.getSurahAndAyahFromGlobal(re);
      if (startRef.surahNumber == widget.surah.number &&
          endRef.surahNumber == widget.surah.number) {
        s = startRef.ayahNumberInSurah.clamp(1, max);
        e = endRef.ayahNumberInSurah.clamp(s, max);
      }
    }
    _startAyah = s;
    _endAyah = e;
    _repeatPerAyah = audio.ayahRepeatTarget.value.clamp(1, 7);
    _downloads.current.addListener(_onDownloadsChanged);
    _downloads.queue.addListener(_onDownloadsChanged);
    _downloads.lastResult.addListener(_loadCachedCount);
    _loadCachedCount();
  }

  @override
  void dispose() {
    // The download itself keeps running in AudioDownloadManager.
    _downloads.current.removeListener(_onDownloadsChanged);
    _downloads.queue.removeListener(_onDownloadsChanged);
    _downloads.lastResult.removeListener(_loadCachedCount);
    super.dispose();
  }

  void _onDownloadsChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadCachedCount() async {
    final c = await QuranAudioService().getCachedSurahAyahCount(
      widget.surah.number,
      widget.surah.numberOfAyahs,
    );
    if (mounted) setState(() => _cachedCount = c);
  }

  String get _jobId => AudioDownloadJob.ayahs(
        label: '',
        reciter: _reciter,
        surahNumbers: [widget.surah.number],
      ).id;

  void _downloadSurah() {
    _downloads.enqueueSurahAyahs(
      label: 'سورة ${widget.surah.name}',
      reciter: _reciter,
      surahNumbers: [widget.surah.number],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final total = widget.surah.numberOfAyahs;
    final jobId = _jobId;
    final running = _downloads.current.value;
    final isRunning = running?.job.id == jobId;
    final isDownloading = _downloads.isScheduled(jobId);
    final downloadDone = isRunning ? running!.done : _cachedCount;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: isDark ? AppColors.darkSurface : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'وضع الحفظ والتلاوة أوفلاين • سورة ${widget.surah.name}',
                style: AppTypography.cairo(
                  fontSize: 15.5,
                  fontWeight: FontWeight.bold,
                  color: isDark ? AppColors.goldLight : AppColors.primary,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      isExpanded: true,
                      initialValue: _startAyah,
                      decoration: InputDecoration(
                        labelText: 'من آية',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      items: List.generate(total, (i) => i + 1)
                          .map((n) => DropdownMenuItem(
                                value: n,
                                child: Text(ArabicUtils.toArabicDigits(n)),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setState(() {
                            _startAyah = v;
                            if (_endAyah < _startAyah) _endAyah = _startAyah;
                          });
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      isExpanded: true,
                      initialValue: _endAyah,
                      decoration: InputDecoration(
                        labelText: 'إلى آية',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      items: List.generate(total - _startAyah + 1, (i) => _startAyah + i)
                          .map((n) => DropdownMenuItem(
                                value: n,
                                child: Text(ArabicUtils.toArabicDigits(n)),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _endAyah = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<int>(
                isExpanded: true,
                initialValue: const [1, 2, 3, 5, 7].contains(_repeatPerAyah)
                    ? _repeatPerAyah
                    : 3,
                decoration: InputDecoration(
                  labelText: 'تكرار كل آية',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
                items: const [1, 2, 3, 5, 7]
                    .map((n) => DropdownMenuItem(
                          value: n,
                          child: Text('تكرار الآية ×${ArabicUtils.toArabicDigits(n)}'),
                        ))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _repeatPerAyah = v);
                },
              ),
              const SizedBox(height: 14),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: AppColors.goldLight,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                icon: const Icon(Icons.play_circle_filled_rounded),
                label: Text(
                  'بدء حلقة الحفظ والتكرار',
                  style: AppTypography.cairo(fontWeight: FontWeight.bold),
                ),
                onPressed: () {
                  final startGlobal = Quran15LinesService.getGlobalAyahNumber(
                    widget.surah.number,
                    _startAyah,
                  );
                  final endGlobal = Quran15LinesService.getGlobalAyahNumber(
                    widget.surah.number,
                    _endAyah,
                  );
                  QuranAudioService().startRangeLoop(
                    startGlobalAyah: startGlobal,
                    endGlobalAyah: endGlobal,
                    repeatPerAyah: _repeatPerAyah,
                  );
                  Navigator.pop(context);
                },
              ),
              const Divider(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'تلاوة السورة بدون إنترنت',
                          style: AppTypography.cairo(fontWeight: FontWeight.bold, fontSize: 13.5),
                        ),
                        Text(
                          'المحفوظ محلياً: ${ArabicUtils.toArabicDigits(_cachedCount)} / ${ArabicUtils.toArabicDigits(total)} آية',
                          style: AppTypography.cairo(fontSize: 12, color: AppColors.textMuted),
                        ),
                      ],
                    ),
                  ),
                  if (isRunning)
                    TextButton(
                      onPressed: _downloads.cancelCurrent,
                      child: Text('إيقاف (${ArabicUtils.toArabicDigits(downloadDone)})',
                          style: AppTypography.cairo(color: AppColors.error)),
                    )
                  else if (isDownloading)
                    TextButton(
                      onPressed: null,
                      child: Text('في الانتظار…',
                          style: AppTypography.cairo(fontSize: 12)),
                    )
                  else
                    OutlinedButton.icon(
                      onPressed: _cachedCount >= total ? null : _downloadSurah,
                      icon: const Icon(Icons.download_for_offline_rounded, size: 18),
                      label: Text(
                        _cachedCount >= total ? 'مكتمل' : 'تنزيل السورة',
                        style: AppTypography.cairo(fontWeight: FontWeight.bold, fontSize: 12),
                      ),
                    ),
                ],
              ),
              if (isDownloading) ...[
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: isRunning ? running!.fraction : null,
                  color: AppColors.gold,
                ),
                const SizedBox(height: 4),
                Text(
                  'يمكنك إغلاق هذه النافذة؛ سيكتمل التنزيل في الخلفية.',
                  style: AppTypography.cairo(fontSize: 11, color: AppColors.textMuted),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickJumpSheet extends StatefulWidget {
  final int currentPage;
  final Function(int page) onPageSelected;

  const _QuickJumpSheet({
    required this.currentPage,
    required this.onPageSelected,
  });

  @override
  State<_QuickJumpSheet> createState() => _QuickJumpSheetState();
}

class _QuickJumpSheetState extends State<_QuickJumpSheet> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  String _search = '';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final viewInsets = MediaQuery.viewInsetsOf(context).bottom;
    final normalizedQuery = ArabicUtils.normalizeArabic(_search);
    final filteredSurahs = QuranData.allSurahs.where((surah) {
      if (normalizedQuery.isEmpty) return true;
      return ArabicUtils.normalizeArabic(surah.name).contains(normalizedQuery) ||
          surah.englishName.toLowerCase().contains(normalizedQuery) ||
          surah.number.toString() == normalizedQuery;
    }).toList();
    final pageCols = MediaQuery.sizeOf(context).width < 420 ? 5 : 6;

    return Padding(
      padding: EdgeInsets.only(bottom: viewInsets),
      child: Container(
        height: MediaQuery.of(context).size.height * 0.75,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: isDark ? AppColors.darkSurface : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: [
            Center(
              child: Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TabBar(
              controller: _tabController,
              isScrollable: true,
              tabAlignment: TabAlignment.center,
              labelColor: AppColors.gold,
              unselectedLabelColor: Colors.grey,
              indicatorColor: AppColors.gold,
              tabs: const [
                Tab(text: 'السور'),
                Tab(text: 'الأجزاء'),
                Tab(text: 'الصفحات'),
                Tab(text: 'السجدات'),
              ],
            ),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: TextField(
                          decoration: InputDecoration(
                            hintText: 'ابحث عن اسم السورة أو رقمها...',
                            prefixIcon: const Icon(Icons.search_rounded),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          onChanged: (val) => setState(() => _search = val),
                        ),
                      ),
                      Expanded(
                        child: filteredSurahs.isEmpty
                            ? Center(
                                child: Text(
                                  'لم يتم العثور على سورة مطابقة لـ "$_search"',
                                  style: AppTypography.cairo(color: AppColors.textMuted),
                                ),
                              )
                            : ListView.builder(
                                itemCount: filteredSurahs.length,
                                itemBuilder: (context, idx) {
                                  final surah = filteredSurahs[idx];
                                  return ListTile(
                                    leading: CircleAvatar(
                                      backgroundColor: AppColors.gold.withValues(alpha: 0.15),
                                      child: Text(
                                        ArabicUtils.toArabicDigits(surah.number),
                                        style: AppTypography.cairo(
                                          fontWeight: FontWeight.bold,
                                          color: AppColors.goldDark,
                                        ),
                                      ),
                                    ),
                                    title: Text(
                                      'سورة ${surah.name}',
                                      style: AppTypography.amiri(fontSize: 18, fontWeight: FontWeight.bold),
                                    ),
                                    subtitle: Text(
                                      '${surah.revelationArabic} • آياتها ${ArabicUtils.toArabicDigits(surah.numberOfAyahs)}',
                                      style: AppTypography.cairo(fontSize: 12),
                                    ),
                                    trailing: Text(
                                      'ص ${ArabicUtils.toArabicDigits(surah.startPage)}',
                                      style: AppTypography.cairo(fontWeight: FontWeight.bold),
                                    ),
                                    onTap: () => widget.onPageSelected(surah.startPage),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                  ListView.builder(
                    itemCount: 30,
                    itemBuilder: (context, idx) {
                      final juzNum = idx + 1;
                      final startPage = Quran15LinesService.juzStartPages[idx];
                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor: AppColors.gold.withValues(alpha: 0.15),
                          child: Text(
                            ArabicUtils.toArabicDigits(juzNum),
                            style: AppTypography.cairo(fontWeight: FontWeight.bold),
                          ),
                        ),
                        title: Text(
                          ArabicUtils.getJuzName(juzNum),
                          style: AppTypography.cairo(fontWeight: FontWeight.bold),
                        ),
                        trailing: Text(
                          'ص ${ArabicUtils.toArabicDigits(startPage)}',
                          style: AppTypography.cairo(fontWeight: FontWeight.bold),
                        ),
                        onTap: () => widget.onPageSelected(startPage),
                      );
                    },
                  ),
                  GridView.builder(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: pageCols,
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                    ),
                    itemCount: 604,
                    itemBuilder: (context, idx) {
                      final p = idx + 1;
                      final isCurrent = p == widget.currentPage;
                      return InkWell(
                        onTap: () => widget.onPageSelected(p),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: isCurrent
                                ? AppColors.gold
                                : AppColors.gold.withValues(alpha: isDark ? 0.15 : 0.08),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: isCurrent ? AppColors.goldDark : AppColors.gold.withValues(alpha: 0.3),
                            ),
                          ),
                          child: Text(
                            ArabicUtils.toArabicDigits(p),
                            style: AppTypography.cairo(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: isCurrent ? Colors.white : null,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  ListView.builder(
                    itemCount: Quran15LinesService.sajdahReferences.length,
                    itemBuilder: (context, idx) {
                      final ref = Quran15LinesService.sajdahReferences[idx];
                      final surah = QuranData.allSurahs[(ref.surahNumber - 1).clamp(0, 113)];
                      final page = Quran15LinesService.instance.isReady
                          ? Quran15LinesService.instance.getPageForAyah(
                              ref.surahNumber,
                              ref.ayahNumber,
                            )
                          : surah.startPage;
                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor: AppColors.gold.withValues(alpha: 0.15),
                          child: const Text(
                            '۩',
                            style: TextStyle(fontSize: 16, color: AppColors.goldDark),
                          ),
                        ),
                        title: Text(
                          'سورة ${surah.name} • آية ${ArabicUtils.toArabicDigits(ref.ayahNumber)}',
                          style: AppTypography.cairo(fontWeight: FontWeight.bold),
                        ),
                        trailing: Text(
                          'ص ${ArabicUtils.toArabicDigits(page)}',
                          style: AppTypography.cairo(fontWeight: FontWeight.bold),
                        ),
                        onTap: () => widget.onPageSelected(page),
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
