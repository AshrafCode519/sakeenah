import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import '../../../core/services/quran_15_lines_service.dart';
import '../../../core/services/storage_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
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
  String _selectedEdition = 'ar.muyassar';
  String? _tafseerText;
  bool _isLoading = false;
  late final TextEditingController _noteController;
  bool _noteSaved = false;

  /// The note text as last stored, to tell whether there is anything unsaved.
  String _storedNote = '';
  bool _userEditedNote = false;
  Timer? _autosaveTimer;
  static const Duration _autosaveDelay = Duration(milliseconds: 800);

  @override
  void initState() {
    super.initState();
    _noteController = TextEditingController();
    _loadNote();
    _loadTafseerForEdition(_selectedEdition);
  }

  @override
  void dispose() {
    _autosaveTimer?.cancel();
    // Closing the sheet by swiping or tapping outside must not lose the note.
    _persistNoteIfChanged();
    _noteController.dispose();
    super.dispose();
  }

  bool get _hasUnsavedNote =>
      _userEditedNote && _noteController.text.trim() != _storedNote.trim();

  /// Writes the note if it differs from what is stored. The storage update is
  /// applied in memory before this returns, so the reader sees it at once.
  Future<void> _persistNoteIfChanged() async {
    if (!_hasUnsavedNote) return;
    final text = _noteController.text;
    _storedNote = text.trim();
    final storage = await StorageService.getInstance();
    await storage.saveAyahNote(widget.ayah.number, text);
  }

  void _onNoteChanged(String _) {
    _userEditedNote = true;
    if (_noteSaved) setState(() => _noteSaved = false);
    _autosaveTimer?.cancel();
    _autosaveTimer = Timer(_autosaveDelay, () async {
      if (!_hasUnsavedNote) return;
      await _persistNoteIfChanged();
      if (mounted) setState(() => _noteSaved = true);
    });
  }

  void _loadTafseerForEdition(String edition) {
    final local = Quran15LinesService.instance.getTafseer(
      widget.ayah.surahNumber,
      widget.ayah.numberInSurah,
      edition: edition,
    );
    final fallbackMuyassar =
        edition == 'ar.muyassar' ? widget.ayah.tafseer : null;
    final resolved = (local != null && local.isNotEmpty)
        ? local
        : (fallbackMuyassar != null && fallbackMuyassar.isNotEmpty)
            ? fallbackMuyassar
            : null;
    setState(() {
      _selectedEdition = edition;
      _tafseerText = resolved;
      _isLoading = false;
    });
    if (resolved == null) {
      _fetchTafseer(edition);
    }
  }

  Future<void> _loadNote() async {
    final storage = await StorageService.getInstance();
    final existing = storage.getAyahNote(widget.ayah.number);
    if (existing != null) _storedNote = existing;
    // Don't overwrite anything typed before the note finished loading.
    if (existing != null && mounted && !_userEditedNote) {
      _noteController.text = existing;
    }
  }

  Future<void> _saveNote() async {
    _autosaveTimer?.cancel();
    _userEditedNote = true;
    _storedNote = _noteController.text.trim();
    final storage = await StorageService.getInstance();
    await storage.saveAyahNote(widget.ayah.number, _noteController.text);
    if (!mounted) return;
    setState(() => _noteSaved = true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _noteController.text.trim().isEmpty
              ? 'تم مسح الخاطرة عن هذه الآية'
              : 'تم حفظ الخاطرة للآية بنجاح',
          style: AppTypography.cairo(),
        ),
        backgroundColor: AppColors.primary,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _fetchTafseer(String edition) async {
    setState(() => _isLoading = true);
    try {
      final url = Uri.parse(
        'https://api.alquran.cloud/v1/ayah/${widget.ayah.number}/$edition',
      );
      final response = await http.get(url).timeout(const Duration(seconds: 8));
      if (response.statusCode == 200) {
        final data =
            jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
        final text = data['data']?['text'] as String?;
        if (text != null && text.trim().isNotEmpty) {
          Quran15LinesService.cacheEditionTafseer(
            edition,
            widget.ayah.number,
            text,
          );
          if (mounted && _selectedEdition == edition) {
            setState(() {
              _tafseerText = text.trim();
              _isLoading = false;
            });
            return;
          }
        }
      }
    } catch (_) {}
    if (mounted && _selectedEdition == edition) {
      setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final editionTitle =
        Quran15LinesService.availableTafseerEditions[_selectedEdition] ??
            'التفسير الميسّر';
    final displayTafseer = (_tafseerText != null && _tafseerText!.isNotEmpty)
        ? _tafseerText!
        : _selectedEdition == 'ar.muyassar'
            ? 'تعذّر جلب التفسير الميسّر حالياً.'
            : 'يتطلب جلب $editionTitle اتصالاً بالإنترنت في المرة الأولى (التفسير الميسّر متاح دائماً بدون نت).';

    // Save on any way of closing (swipe down, tap outside, back), before the
    // reader refreshes its note markers.
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) return;
        _autosaveTimer?.cancel();
        _persistNoteIfChanged();
      },
      child: _buildSheet(context, isDark, editionTitle, displayTafseer),
    );
  }

  Widget _buildSheet(
    BuildContext context,
    bool isDark,
    String editionTitle,
    String displayTafseer,
  ) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.82,
      ),
      padding: EdgeInsets.fromLTRB(
        24,
        20,
        24,
        20 + MediaQuery.of(context).viewInsets.bottom,
      ),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border.all(color: AppColors.gold.withValues(alpha: 0.35)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    const Icon(Icons.menu_book_rounded, color: AppColors.gold, size: 22),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'التفسير والتدبر الشخصي',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.cairo(
                          fontSize: 15.5,
                          fontWeight: FontWeight.bold,
                          color: isDark ? AppColors.goldLight : AppColors.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.gold.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'سورة ${widget.surah.name} : آية ${ArabicUtils.toArabicDigits(widget.ayah.numberInSurah)}',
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
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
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
                      style: AppTypography.quran(
                        fontSize: 21,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white : AppColors.textDark,
                        height: 1.9,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: Quran15LinesService.availableTafseerEditions.entries
                        .map((entry) {
                      final selected = _selectedEdition == entry.key;
                      return ChoiceChip(
                        label: Text(
                          entry.key == 'ar.muyassar'
                              ? 'الميسّر (أوفلاين)'
                              : entry.value,
                          style: AppTypography.cairo(
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            color: selected
                                ? Colors.white
                                : (isDark ? AppColors.goldLight : AppColors.primary),
                          ),
                        ),
                        selected: selected,
                        selectedColor: AppColors.primary,
                        backgroundColor: isDark
                            ? AppColors.darkCard
                            : AppColors.parchment,
                        side: BorderSide(
                          color: selected
                              ? AppColors.gold
                              : AppColors.gold.withValues(alpha: 0.3),
                        ),
                        onSelected: (_) => _loadTafseerForEdition(entry.key),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '$editionTitle:',
                    style: AppTypography.cairo(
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
                      style: AppTypography.cairo(
                        fontSize: 15,
                        color: isDark ? Colors.white70 : AppColors.textDark,
                        height: 1.7,
                      ),
                    ),
                  const SizedBox(height: 20),
                  // Personal Tadabbur Note Section
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'خاطرتك وملاحظتك على الآية:',
                        style: AppTypography.cairo(
                          fontSize: 13.5,
                          fontWeight: FontWeight.bold,
                          color: isDark ? AppColors.goldLight : AppColors.primary,
                        ),
                      ),
                      if (_noteSaved)
                        Text(
                          'محفوظة',
                          style: AppTypography.cairo(
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            color: AppColors.success,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _noteController,
                    maxLines: 3,
                    onChanged: _onNoteChanged,
                    decoration: InputDecoration(
                      hintText: 'اكتب تدبراً أو فائدة أو موضع حفظ لهذه الآية...',
                      hintStyle: AppTypography.cairo(fontSize: 12.5, color: AppColors.textMuted),
                      filled: true,
                      fillColor: isDark ? AppColors.darkCard : AppColors.parchment,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: AppColors.gold.withValues(alpha: 0.3)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _saveNote,
                      icon: const Icon(Icons.save_rounded, size: 18),
                      label: Text(
                        'حفظ الملاحظة',
                        style: AppTypography.cairo(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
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
                  label: Text('نسخ التفسير', style: AppTypography.cairo(fontWeight: FontWeight.bold)),
                  onPressed: () {
                    final messenger = ScaffoldMessenger.of(context);
                    Clipboard.setData(ClipboardData(
                      text: '﴿ ${widget.ayah.text} ﴾\n[سورة ${widget.surah.name}: ${ArabicUtils.toArabicDigits(widget.ayah.numberInSurah)}]\n\nالتفسير:\n$displayTafseer',
                    ));
                    Navigator.pop(context);
                    messenger.showSnackBar(
                      SnackBar(
                        content: Text('تم نسخ الآية وتفسيرها للحافظة', style: AppTypography.cairo()),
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
                  child: Text('إغلاق', style: AppTypography.cairo(fontWeight: FontWeight.bold)),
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
