import 'package:flutter/material.dart';
import '../../core/services/audio_service.dart';
import '../../core/services/quran_15_lines_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/arabic_numbers.dart';
import '../../data/quran_data.dart';
import '../../models/surah_model.dart';

class AudioDownloadsScreen extends StatefulWidget {
  const AudioDownloadsScreen({super.key});

  @override
  State<AudioDownloadsScreen> createState() => _AudioDownloadsScreenState();
}

class _AudioDownloadsScreenState extends State<AudioDownloadsScreen> {
  final QuranAudioService _audio = QuranAudioService();
  final TextEditingController _searchController = TextEditingController();
  String _selectedReciter = QuranAudioService.defaultReciterId;
  String _searchQuery = '';
  int _cachedFiles = 0;
  int _cachedBytes = 0;
  final Map<int, int> _cachedSurahAyahs = {};
  final Set<int> _cachedMujawwadSurahs = {};

  bool _isBatchDownloading = false;
  bool _cancelRequested = false;
  String _batchLabel = '';
  int _batchDone = 0;
  int _batchTotal = 0;
  int _statsSeq = 0;

  @override
  void initState() {
    super.initState();
    _selectedReciter = _audio.selectedReciter;
    _refreshStats();
  }

  @override
  void dispose() {
    _cancelRequested = true;
    _statsSeq++;
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _refreshStats() async {
    final seq = ++_statsSeq;
    final reciterSnapshot = _selectedReciter;
    final stats = await _audio.getAudioCacheStats();
    final cachedAyahs = await _audio.getCachedAyahSet(reciterSnapshot);
    final mujawwad = await _audio.getCachedMujawwadSurahSet();
    final counts = <int, int>{};
    for (final s in QuranData.allSurahs) {
      final base = Quran15LinesService.getGlobalAyahNumber(s.number, 1);
      int count = 0;
      for (int i = 0; i < s.numberOfAyahs; i++) {
        if (cachedAyahs.contains(base + i)) count++;
      }
      counts[s.number] = count;
    }
    if (!mounted || seq != _statsSeq) return;
    setState(() {
      _cachedFiles = stats.filesCount;
      _cachedBytes = stats.totalBytes;
      _cachedSurahAyahs
        ..clear()
        ..addAll(counts);
      _cachedMujawwadSurahs
        ..clear()
        ..addAll(mujawwad);
    });
  }

  String _formatSize(int bytes) {
    if (bytes <= 0) return '٠ م.ب';
    final mb = bytes / (1024 * 1024);
    if (mb < 1) {
      final kb = (bytes / 1024).round();
      return '${ArabicUtils.toArabicDigits(kb)} ك.ب';
    }
    return '${mb.toStringAsFixed(1)} م.ب';
  }

  Future<void> _downloadSurahsBatch(String label, List<SurahModel> list) async {
    if (_isBatchDownloading || list.isEmpty) return;
    final totalAyahs =
        list.fold<int>(0, (sum, s) => sum + s.numberOfAyahs);
    setState(() {
      _isBatchDownloading = true;
      _cancelRequested = false;
      _batchLabel = label;
      _batchDone = 0;
      _batchTotal = totalAyahs;
    });

    int completedBase = 0;
    for (final surah in list) {
      if (_cancelRequested) break;
      await _audio.downloadSurahAudio(
        surahNumber: surah.number,
        totalAyahs: surah.numberOfAyahs,
        isCancelled: () => _cancelRequested,
        onProgress: (done, _) {
          if (mounted) {
            setState(() => _batchDone = completedBase + done);
          }
        },
      );
      completedBase += surah.numberOfAyahs;
      if (mounted) {
        final c = await _audio.getCachedSurahAyahCount(
            surah.number, surah.numberOfAyahs);
        setState(() => _cachedSurahAyahs[surah.number] = c);
      }
    }

    if (!mounted) return;
    setState(() => _isBatchDownloading = false);
    await _refreshStats();
  }

  Future<void> _downloadSingleMujawwad(SurahModel surah) async {
    if (_isBatchDownloading) return;
    setState(() {
      _isBatchDownloading = true;
      _cancelRequested = false;
      _batchLabel = 'المجوّد الإذاعي • سورة ${surah.name}';
      _batchDone = 0;
      _batchTotal = 1;
    });
    final ok = await _audio.downloadSurahMujawwad(
      surah.number,
      isCancelled: () => _cancelRequested,
    );
    if (!mounted) return;
    setState(() {
      _isBatchDownloading = false;
      if (ok) _cachedMujawwadSurahs.add(surah.number);
    });
    await _refreshStats();
  }

  Future<void> _clearAllCache() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('تنظيف التلاوات المحفوظة',
            style: AppTypography.cairo(fontWeight: FontWeight.bold)),
        content: Text(
          'سيتم حذف جميع التلاوات المحفوظة محلياً لتحرير المساحة (${_formatSize(_cachedBytes)}).',
          style: AppTypography.cairo(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('إلغاء', style: AppTypography.cairo()),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(ctx, true),
            child:
                Text('حذف الكل', style: AppTypography.cairo(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _audio.clearAudioCache();
    await _refreshStats();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final normQ = ArabicUtils.normalizeArabic(_searchQuery);
    final surahs = QuranData.allSurahs.where((s) {
      if (normQ.isEmpty) return true;
      return ArabicUtils.normalizeArabic(s.name).contains(normQ) ||
          s.number.toString() == normQ;
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'مكتبة وتحميل التلاوات أوفلاين',
          style: AppTypography.cairo(fontWeight: FontWeight.bold),
        ),
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 880),
            child: Column(
            children: [
              Container(
                margin: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  gradient: isDark
                      ? const LinearGradient(
                          colors: [Color(0xFF132A22), Color(0xFF0A1914)])
                      : AppColors.islamicGradient,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                      color: AppColors.gold.withValues(alpha: 0.45)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'التلاوات المحفوظة على جهازك',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.cairo(
                                  color: AppColors.goldLight,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                              Text(
                                '${ArabicUtils.toArabicDigits(_cachedFiles)} ملف صوتي • ${_formatSize(_cachedBytes)}',
                                style: AppTypography.cairo(
                                  color: Colors.white70,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (_cachedFiles > 0)
                          TextButton.icon(
                            onPressed:
                                _isBatchDownloading ? null : _clearAllCache,
                            icon: const Icon(Icons.delete_outline_rounded,
                                color: Colors.amberAccent, size: 18),
                            label: Text(
                              'تنظيف',
                              style: AppTypography.cairo(
                                color: Colors.amberAccent,
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _selectedReciter,
                      dropdownColor:
                          isDark ? AppColors.darkSurface : AppColors.primaryDark,
                      style: AppTypography.cairo(color: Colors.white),
                      decoration: InputDecoration(
                        labelText: 'القارئ النشط للتنزيل:',
                        labelStyle: AppTypography.cairo(
                            color: AppColors.goldLight, fontSize: 12),
                        filled: true,
                        fillColor: Colors.white.withValues(alpha: 0.08),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      items: QuranAudioService.availableReciters.entries
                          .map((e) => DropdownMenuItem(
                                value: e.key,
                                child: Text(
                                  e.value,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.cairo(
                                      color: Colors.white, fontSize: 13),
                                ),
                              ))
                          .toList(),
                      onChanged: _isBatchDownloading
                          ? null
                          : (val) async {
                              if (val == null) return;
                              await _audio.setReciter(val);
                              if (!mounted) return;
                              setState(() => _selectedReciter = val);
                              await _refreshStats();
                            },
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _QuickBatchButton(
                          label: 'جزء عمّ (٧٨–١١٤)',
                          enabled: !_isBatchDownloading,
                          onTap: () => _downloadSurahsBatch(
                            'جزء عمّ (السور ٧٨–١١٤)',
                            QuranData.allSurahs
                                .where((s) => s.number >= 78)
                                .toList(),
                          ),
                        ),
                        _QuickBatchButton(
                          label: 'جزء تبارك (٦٧–٧٧)',
                          enabled: !_isBatchDownloading,
                          onTap: () => _downloadSurahsBatch(
                            'جزء تبارك (السور ٦٧–٧٧)',
                            QuranData.allSurahs
                                .where((s) => s.number >= 67 && s.number <= 77)
                                .toList(),
                          ),
                        ),
                        _QuickBatchButton(
                          label: 'السور المختارة (الكهف، يس، الرحمن، الملك)',
                          enabled: !_isBatchDownloading,
                          onTap: () => _downloadSurahsBatch(
                            'السور المختارة',
                            QuranData.allSurahs
                                .where((s) => const [18, 36, 55, 67]
                                    .contains(s.number))
                                .toList(),
                          ),
                        ),
                      ],
                    ),
                    if (_isBatchDownloading) ...[
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              'جاري تنزيل: $_batchLabel (${ArabicUtils.toArabicDigits(_batchDone)} / ${ArabicUtils.toArabicDigits(_batchTotal)})',
                              style: AppTypography.cairo(
                                  color: Colors.white, fontSize: 12),
                            ),
                          ),
                          TextButton(
                            onPressed: () =>
                                setState(() => _cancelRequested = true),
                            child: Text('إيقاف',
                                style: AppTypography.cairo(
                                    color: Colors.redAccent,
                                    fontWeight: FontWeight.bold)),
                          ),
                        ],
                      ),
                      LinearProgressIndicator(
                        value: _batchTotal > 0 ? _batchDone / _batchTotal : null,
                        color: AppColors.gold,
                        backgroundColor: Colors.white24,
                      ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: TextField(
                  controller: _searchController,
                  onChanged: (v) => setState(() => _searchQuery = v),
                  decoration: InputDecoration(
                    hintText: 'ابحث عن سورة لتحميل تلاوتها آيةً بآية أو بالمجوّد...',
                    hintStyle: AppTypography.cairo(fontSize: 12.5),
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded, size: 18),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    filled: true,
                    fillColor: isDark ? AppColors.darkCard : Colors.white,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                ),
              ),
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                  itemCount: surahs.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) {
                    final s = surahs[idx];
                    final ayahsDone = _cachedSurahAyahs[s.number] ?? 0;
                    final fullDone = ayahsDone >= s.numberOfAyahs;
                    final mujawwadDone =
                        _cachedMujawwadSurahs.contains(s.number);

                    return Card(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(
                            color: AppColors.gold.withValues(alpha: 0.2)),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 18,
                              backgroundColor:
                                  AppColors.gold.withValues(alpha: 0.16),
                              child: Text(
                                ArabicUtils.toArabicDigits(s.number),
                                style: AppTypography.cairo(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.goldDark,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'سورة ${s.name}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.amiri(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  Text(
                                    'آيةً بآية: ${ArabicUtils.toArabicDigits(ayahsDone)} / ${ArabicUtils.toArabicDigits(s.numberOfAyahs)}'
                                    '${mujawwadDone ? ' • المجوّد محفوظ ✓' : ''}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.cairo(
                                      fontSize: 11,
                                      color: fullDone
                                          ? AppColors.success
                                          : AppColors.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            OutlinedButton(
                              onPressed: (_isBatchDownloading || mujawwadDone)
                                  ? null
                                  : () => _downloadSingleMujawwad(s),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 6),
                                side: BorderSide(
                                    color:
                                        AppColors.gold.withValues(alpha: 0.45)),
                              ),
                              child: Text(
                                mujawwadDone ? 'المجوّد ✓' : 'المجوّد',
                                style: AppTypography.cairo(fontSize: 11),
                              ),
                            ),
                            const SizedBox(width: 6),
                            IconButton(
                              tooltip: fullDone
                                  ? 'السورة مكتملة أوفلاين'
                                  : 'تحميل آيات السورة',
                              icon: Icon(
                                fullDone
                                    ? Icons.check_circle_rounded
                                    : Icons.download_for_offline_rounded,
                                color: fullDone
                                    ? AppColors.success
                                    : AppColors.primary,
                              ),
                              onPressed: (_isBatchDownloading || fullDone)
                                  ? null
                                  : () => _downloadSurahsBatch(
                                        'سورة ${s.name}',
                                        [s],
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
          ),
        ),
        ),
      ),
    );
  }
}

class _QuickBatchButton extends StatelessWidget {
  final String label;
  final bool enabled;
  final VoidCallback onTap;

  const _QuickBatchButton({
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: AppColors.gold.withValues(alpha: enabled ? 0.18 : 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.gold.withValues(alpha: 0.45)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.download_rounded,
                size: 15, color: AppColors.goldLight),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.cairo(
                  fontSize: 11.5,
                  fontWeight: FontWeight.bold,
                  color: AppColors.goldLight,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
