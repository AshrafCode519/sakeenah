import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import '../../core/services/card_exporter.dart';
import '../../core/services/update_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/theme/islamic_patterns.dart';
import '../../core/utils/arabic_numbers.dart';
import '../../models/ayah_model.dart';
import '../../models/surah_model.dart';

class AyahCardScreen extends StatefulWidget {
  final AyahModel ayah;
  final SurahModel surah;

  const AyahCardScreen({
    super.key,
    required this.ayah,
    required this.surah,
  });

  @override
  State<AyahCardScreen> createState() => _AyahCardScreenState();
}

class _AyahCardScreenState extends State<AyahCardScreen> {
  final GlobalKey _cardBoundaryKey = GlobalKey();
  int _selectedThemeIndex = 0;
  bool _includeTafseer = true;
  bool _isExportingImage = false;
  String? _lastSavedPath;

  final List<Map<String, dynamic>> _cardThemes = [
    {
      'name': 'الزمرد الملكي',
      'bgGradient': const LinearGradient(
        colors: [Color(0xFF0F382C), Color(0xFF061B14)],
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
      ),
      'textColor': Colors.white,
      'accentColor': AppColors.gold,
      'isDark': true,
    },
    {
      'name': 'الليل والسكون',
      'bgGradient': const LinearGradient(
        colors: [Color(0xFF111827), Color(0xFF030712)],
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
      ),
      'textColor': Colors.white,
      'accentColor': const Color(0xFF60A5FA),
      'isDark': true,
    },
    {
      'name': 'المخطوطة الورقية',
      'bgGradient': const LinearGradient(
        colors: [Color(0xFFFBF6EE), Color(0xFFEDE4D5)],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      ),
      'textColor': const Color(0xFF2C2416),
      'accentColor': const Color(0xFF8B5E14),
      'isDark': false,
    },
    {
      'name': 'الذهب النوراني',
      'bgGradient': const LinearGradient(
        colors: [Color(0xFF33260A), Color(0xFF140F03)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      'textColor': const Color(0xFFFFF7ED),
      'accentColor': const Color(0xFFFBBF24),
      'isDark': true,
    },
  ];

  void _copyCardText() {
    final buffer = StringBuffer();
    buffer.writeln('﴿ ${widget.ayah.text} ﴾');
    buffer.writeln(
        '[سورة ${widget.surah.name} : آية ${ArabicUtils.toArabicDigits(widget.ayah.numberInSurah)}]');
    if (_includeTafseer &&
        widget.ayah.tafseer != null &&
        widget.ayah.tafseer!.isNotEmpty) {
      buffer.writeln();
      buffer.writeln('التفسير:');
      buffer.writeln(widget.ayah.tafseer);
    }
    buffer.writeln();
    buffer.writeln('— عبر تطبيق سَكينة');

    Clipboard.setData(ClipboardData(text: buffer.toString()));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('تم نسخ نص البطاقة بنجاح!', style: AppTypography.cairo()),
        backgroundColor: AppColors.primary,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<Uint8List?> _captureCardPngBytes() async {
    final boundary = _cardBoundaryKey.currentContext?.findRenderObject()
        as RenderRepaintBoundary?;
    if (boundary == null) return null;

    final image = await boundary.toImage(pixelRatio: 3.0);
    ByteData? byteData;
    try {
      byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    } finally {
      image.dispose();
    }
    return byteData?.buffer.asUint8List();
  }

  Future<void> _exportCardAsPng() async {
    if (_isExportingImage) return;
    setState(() => _isExportingImage = true);

    try {
      final bytes = await _captureCardPngBytes();
      if (bytes == null) {
        if (mounted) setState(() => _isExportingImage = false);
        return;
      }

      final fileName =
          'sakeenah_surah_${widget.surah.number}_ayah_${widget.ayah.numberInSurah}.png';
      final savedPath = await CardExporter.savePngCard(bytes, fileName);

      if (!mounted) return;
      setState(() {
        _isExportingImage = false;
        _lastSavedPath = savedPath;
      });

      final isContentUri = savedPath != null && savedPath.startsWith('content://');
      // On Android the card is in the gallery or where the user chose in the
      // save dialog; there is no folder to open.
      final onAndroid = defaultTargetPlatform == TargetPlatform.android;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            savedPath != null
                ? (isContentUri
                    ? 'تم حفظ البطاقة بدقة عالية في معرض الصور'
                    : onAndroid
                        ? 'تم حفظ البطاقة بدقة عالية:\n$savedPath'
                        : 'تم حفظ البطاقة بدقة عالية في:\n$savedPath')
                : onAndroid
                    ? 'لم تُحفظ البطاقة. يمكنك المحاولة مرة أخرى أو مشاركتها مباشرة'
                    : 'تعذّر حفظ ملف الصورة على هذه المنصة، يمكنك استخدام نسخ النص',
            style: AppTypography.cairo(fontSize: 12.5),
          ),
          backgroundColor:
              savedPath != null ? AppColors.success : AppColors.warning,
          behavior: SnackBarBehavior.floating,
          action: (savedPath != null && !isContentUri && !onAndroid)
              ? SnackBarAction(
                  label: 'فتح المجلد',
                  textColor: Colors.white,
                  onPressed: () => UpdateService.openContainingFolder(savedPath),
                )
              : null,
        ),
      );
    } catch (_) {
      if (mounted) setState(() => _isExportingImage = false);
    }
  }

  Future<void> _shareCardImage() async {
    if (_isExportingImage) return;
    setState(() => _isExportingImage = true);

    try {
      final bytes = await _captureCardPngBytes();
      if (bytes == null) {
        if (mounted) setState(() => _isExportingImage = false);
        return;
      }

      final fileName =
          'sakeenah_surah_${widget.surah.number}_ayah_${widget.ayah.numberInSurah}.png';
      final shared = await CardExporter.sharePngCard(
        bytes,
        fileName,
        caption:
            '﴿ ${widget.ayah.text} ﴾\n[سورة ${widget.surah.name}: ${ArabicUtils.toArabicDigits(widget.ayah.numberInSurah)}] — تطبيق سَكينة',
      );
      if (!mounted) return;
      setState(() => _isExportingImage = false);
      if (!shared) {
        _copyCardText();
      }
    } catch (_) {
      if (mounted) setState(() => _isExportingImage = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeTheme = _cardThemes[_selectedThemeIndex];
    final Color textColor = activeTheme['textColor'] as Color;
    final Color accentColor = activeTheme['accentColor'] as Color;
    final Gradient bgGradient = activeTheme['bgGradient'] as Gradient;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'صانع بطاقات الآيات',
          style: AppTypography.cairo(fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.copy_rounded, color: AppColors.goldLight),
            tooltip: 'نسخ النص',
            onPressed: _copyCardText,
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                RepaintBoundary(
                  key: _cardBoundaryKey,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 32,
                    ),
                    decoration: BoxDecoration(
                      gradient: bgGradient,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: accentColor.withValues(alpha: 0.5),
                        width: 1.5,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.25),
                          blurRadius: 20,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: Stack(
                      children: [
                        Positioned(
                          top: 0,
                          right: 0,
                          child: SizedBox(
                            width: 24,
                            height: 24,
                            child: CustomPaint(
                              painter: IslamicStarPainter(
                                color: accentColor,
                                strokeWidth: 1.2,
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          top: 0,
                          left: 0,
                          child: SizedBox(
                            width: 24,
                            height: 24,
                            child: CustomPaint(
                              painter: IslamicStarPainter(
                                color: accentColor,
                                strokeWidth: 1.2,
                              ),
                            ),
                          ),
                        ),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: accentColor.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: accentColor.withValues(alpha: 0.3),
                                    ),
                                  ),
                                  child: Text(
                                    'سورة ${widget.surah.name} • آية ${ArabicUtils.toArabicDigits(widget.ayah.numberInSurah)}',
                                    style: AppTypography.cairo(
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                      color: accentColor,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 24),
                            Text(
                              '﴿ ${widget.ayah.text} ﴾',
                              textAlign: TextAlign.center,
                              style: AppTypography.quran(
                                fontSize: 23,
                                fontWeight: FontWeight.bold,
                                color: textColor,
                                height: 2.0,
                              ),
                            ),
                            const SizedBox(height: 18),
                            if (_includeTafseer &&
                                widget.ayah.tafseer != null &&
                                widget.ayah.tafseer!.isNotEmpty) ...[
                              Divider(
                                color: accentColor.withValues(alpha: 0.25),
                                height: 28,
                              ),
                              Text(
                                widget.ayah.tafseer!,
                                textAlign: TextAlign.center,
                                style: AppTypography.cairo(
                                  fontSize: 13,
                                  color: textColor.withValues(alpha: 0.85),
                                  height: 1.6,
                                ),
                              ),
                            ],
                            const SizedBox(height: 24),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.spa_rounded,
                                    size: 14, color: accentColor),
                                const SizedBox(width: 6),
                                Text(
                                  'تطبيق سَكينة للقرآن الكريم',
                                  style: AppTypography.cairo(
                                    fontSize: 11,
                                    color: accentColor.withValues(alpha: 0.8),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 26),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    'اختر نمط التصميم:',
                    style: AppTypography.cairo(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 50,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _cardThemes.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 10),
                    itemBuilder: (context, index) {
                      final theme = _cardThemes[index];
                      final isSelected = index == _selectedThemeIndex;
                      final isDark =
                          Theme.of(context).brightness == Brightness.dark;
                      return ChoiceChip(
                        label: Text(
                          theme['name'] as String,
                          style: AppTypography.cairo(
                            fontWeight: isSelected
                                ? FontWeight.bold
                                : FontWeight.normal,
                            color: isSelected
                                ? Colors.white
                                : (isDark ? Colors.white70 : AppColors.textDark),
                          ),
                        ),
                        selected: isSelected,
                        selectedColor: AppColors.primary,
                        onSelected: (_) {
                          setState(() => _selectedThemeIndex = index);
                        },
                      );
                    },
                  ),
                ),
                const SizedBox(height: 16),
                SwitchListTile(
                  title: Text(
                    'تضمين التفسير الميسر',
                    style: AppTypography.cairo(fontWeight: FontWeight.w600),
                  ),
                  value: _includeTafseer,
                  activeThumbColor: AppColors.primary,
                  onChanged: (val) => setState(() => _includeTafseer = val),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 50,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.primary,
                            side: const BorderSide(color: AppColors.primary),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          icon: const Icon(Icons.copy_all_rounded, size: 19),
                          label: Flexible(
                            child: Text(
                              'نسخ النص',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.cairo(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          onPressed: _copyCardText,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: SizedBox(
                        height: 50,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: AppColors.goldLight,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            elevation: 4,
                          ),
                          icon: _isExportingImage
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: AppColors.goldLight,
                                  ),
                                )
                              : const Icon(Icons.download_rounded, size: 19),
                          label: Flexible(
                            child: Text(
                              _isExportingImage
                                  ? 'جاري التصدير...'
                                  : 'حفظ كصورة PNG',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.cairo(
                                fontSize: 13.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          onPressed: _isExportingImage ? null : _exportCardAsPng,
                        ),
                      ),
                    ),
                    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) ...[
                      const SizedBox(width: 10),
                      SizedBox(
                        height: 50,
                        width: 52,
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            padding: EdgeInsets.zero,
                            foregroundColor: AppColors.goldDark,
                            side: BorderSide(color: AppColors.gold.withValues(alpha: 0.7)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          onPressed: _isExportingImage ? null : _shareCardImage,
                          child: const Tooltip(
                            message: 'مشاركة البطاقة كصورة',
                            child: Icon(Icons.share_rounded, size: 20),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (_lastSavedPath != null &&
                    !_lastSavedPath!.startsWith('content://') &&
                    defaultTargetPlatform != TargetPlatform.android) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () =>
                        UpdateService.openContainingFolder(_lastSavedPath!),
                    icon: const Icon(Icons.folder_open_rounded, size: 18),
                    label: Text(
                      'فتح مجلد الصورة المحفوظة',
                      style: AppTypography.cairo(fontSize: 13),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }
}
