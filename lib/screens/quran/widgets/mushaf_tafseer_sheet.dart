import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import '../../../core/services/quran_15_lines_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../models/ayah_model.dart';
import '../../../models/surah_model.dart';
import '../../../core/utils/arabic_numbers.dart';

class MushafTafseerSheet extends StatefulWidget {
  final AyahModel ayah;
  final SurahModel surah;

  const MushafTafseerSheet({
    super.key,
    required this.ayah,
    required this.surah,
  });

  @override
  State<MushafTafseerSheet> createState() => _MushafTafseerSheetState();
}

class _MushafTafseerSheetState extends State<MushafTafseerSheet> {
  String? _tafseerText;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _tafseerText = widget.ayah.tafseer ??
        Quran15LinesService.instance.getTafseer(
          widget.ayah.surahNumber,
          widget.ayah.numberInSurah,
        );
    if (_tafseerText == null || _tafseerText!.isEmpty) {
      _fetchTafseer();
    }
  }

  Future<void> _fetchTafseer() async {
    setState(() => _isLoading = true);
    try {
      final url = Uri.parse(
        'https://api.alquran.cloud/v1/ayah/${widget.ayah.number}/ar.muyassar',
      );
      final response = await http.get(url).timeout(const Duration(seconds: 6));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final text = data['data']?['text'] as String?;
        if (text != null && text.trim().isNotEmpty) {
          Quran15LinesService.cacheTafseer(widget.ayah.number, text);
          if (mounted) {
            setState(() {
              _tafseerText = text.trim();
              _isLoading = false;
            });
            return;
          }
        }
      }
    } catch (_) {}
    if (mounted) {
      setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final displayTafseer = (_tafseerText != null && _tafseerText!.isNotEmpty)
        ? _tafseerText!
        : 'تعذّر جلب التفسير الميسر حالياً (يرجى التحقق من الاتصال بالإنترنت).';

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.75,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border.all(color: AppColors.gold.withValues(alpha: 0.35)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Drag handle
          Center(
            child: Container(
              width: 44,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.gold.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
          const SizedBox(height: 16),
          // Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Icon(Icons.menu_book_rounded, color: AppColors.gold, size: 22),
                  const SizedBox(width: 8),
                  Text(
                    'المختصر في التفسير',
                    style: GoogleFonts.cairo(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: isDark ? AppColors.goldLight : AppColors.primary,
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.gold.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'سورة ${widget.surah.name} : آية ${ArabicUtils.toArabicDigits(widget.ayah.numberInSurah)}',
                  style: GoogleFonts.cairo(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: isDark ? AppColors.goldLight : AppColors.goldDark,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          // Scrollable Verse & Tafseer Content
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Quranic Verse Card
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: isDark ? AppColors.darkCard : const Color(0xFFF9F6EE),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.gold.withValues(alpha: 0.25)),
                    ),
                    child: Text(
                      '﴿ ${widget.ayah.text} ﴾',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.amiri(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white : AppColors.textDark,
                        height: 1.9,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  // Tafseer Content
                  Text(
                    'بيان المعنى:',
                    style: GoogleFonts.cairo(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: AppColors.goldDark,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (_isLoading)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 20),
                      child: Center(child: CircularProgressIndicator(color: AppColors.gold)),
                    )
                  else
                    Text(
                      displayTafseer,
                      style: GoogleFonts.cairo(
                        fontSize: 15,
                        color: isDark ? Colors.white70 : AppColors.textDark,
                        height: 1.7,
                      ),
                    ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
          // Footer Actions
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: isDark ? AppColors.goldLight : AppColors.primary,
                    side: BorderSide(color: isDark ? AppColors.goldLight : AppColors.primary),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: Text('نسخ التفسير', style: GoogleFonts.cairo(fontWeight: FontWeight.bold)),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(
                      text: '﴿ ${widget.ayah.text} ﴾\n[سورة ${widget.surah.name}: ${ArabicUtils.toArabicDigits(widget.ayah.numberInSurah)}]\n\nالتفسير:\n$displayTafseer',
                    ));
                    Navigator.pop(context);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('تم نسخ الآية وتفسيرها للحافظة', style: GoogleFonts.cairo()),
                        backgroundColor: AppColors.primary,
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.goldLight,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  child: Text('إغلاق', style: GoogleFonts.cairo(fontWeight: FontWeight.bold)),
                  onPressed: () => Navigator.pop(context),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
