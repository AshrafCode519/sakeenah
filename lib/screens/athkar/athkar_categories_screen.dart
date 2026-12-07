import 'package:flutter/material.dart';
import '../../core/theme/app_typography.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/arabic_numbers.dart';
import '../../data/athkar_data.dart';
import '../../models/dhikr_model.dart';
import 'athkar_reader_screen.dart';

class AthkarCategoriesScreen extends StatefulWidget {
  const AthkarCategoriesScreen({super.key});

  @override
  State<AthkarCategoriesScreen> createState() => _AthkarCategoriesScreenState();
}

class _AthkarCategoriesScreenState extends State<AthkarCategoriesScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final categories = [
      {
        'title': 'أذكار الصباح',
        'subtitle': 'حصن المسلم وبركة يومه، ابدأ يومك بذكر الله',
        'key': 'morning',
        'list': AthkarData.morningAthkar,
        'icon': Icons.wb_sunny_rounded,
        'gradient': const LinearGradient(
          colors: [Color(0xFFF59E0B), Color(0xFFD97706)],
        ),
      },
      {
        'title': 'أذكار المساء',
        'subtitle': 'حفظ العبد ليلته وسكينة روحه حتى يصبح',
        'key': 'evening',
        'list': AthkarData.eveningAthkar,
        'icon': Icons.nightlight_round,
        'gradient': const LinearGradient(
          colors: [Color(0xFF3B82F6), Color(0xFF1D4ED8)],
        ),
      },
      {
        'title': 'أذكار بعد الصلاة',
        'subtitle': 'الاستغفار والتسبيح والتحميد بعد الصلوات المكتوبة',
        'key': 'prayer',
        'list': AthkarData.afterPrayerAthkar,
        'icon': Icons.mosque_rounded,
        'gradient': const LinearGradient(
          colors: [Color(0xFF10B981), Color(0xFF047857)],
        ),
      },
      {
        'title': 'أذكار النوم والاستيقاظ',
        'subtitle': 'تفويض النفس لله وطلب العافية والوقاية من الشرور',
        'key': 'sleep',
        'list': AthkarData.sleepAthkar,
        'icon': Icons.bedtime_rounded,
        'gradient': const LinearGradient(
          colors: [Color(0xFF8B5CF6), Color(0xFF6D28D9)],
        ),
      },
      {
        'title': 'أذكار المنزل والمسجد',
        'subtitle': 'عند الخروج من البيت ودخوله، ودخول المسجد والخروج منه',
        'key': 'home_mosque',
        'list': AthkarData.homeAndMosqueAthkar,
        'icon': Icons.door_front_door_rounded,
        'gradient': const LinearGradient(
          colors: [Color(0xFF14B8A6), Color(0xFF0F766E)],
        ),
      },
      {
        'title': 'أذكار الطعام والشراب',
        'subtitle': 'التسمية والحمد، ودعاء الضيف، وعند الإفطار',
        'key': 'food',
        'list': AthkarData.foodAthkar,
        'icon': Icons.restaurant_rounded,
        'gradient': const LinearGradient(
          colors: [Color(0xFFF97316), Color(0xFFC2410C)],
        ),
      },
      {
        'title': 'أذكار السفر',
        'subtitle': 'دعاء السفر والرجوع منه، وعند النزول في مكان',
        'key': 'travel',
        'list': AthkarData.travelAthkar,
        'icon': Icons.flight_takeoff_rounded,
        'gradient': const LinearGradient(
          colors: [Color(0xFF0EA5E9), Color(0xFF0369A1)],
        ),
      },
      {
        'title': 'أذكار الهم والكرب',
        'subtitle': 'أدعية نبوية عند الضيق والحزن والخوف',
        'key': 'distress',
        'list': AthkarData.distressAthkar,
        'icon': Icons.volunteer_activism_rounded,
        'gradient': const LinearGradient(
          colors: [Color(0xFFEC4899), Color(0xFFBE185D)],
        ),
      },
      {
        'title': 'أذكار الوضوء والأذان والصلاة',
        'subtitle': 'الوضوء والأذان والاستفتاح والركوع والسجود والاستخارة والوتر',
        'key': 'prayer_acts',
        'list': AthkarData.prayerActsAthkar,
        'icon': Icons.self_improvement_rounded,
        'gradient': const LinearGradient(
          colors: [Color(0xFF059669), Color(0xFF065F46)],
        ),
      },
      {
        'title': 'أذكار المرض والرقية والمصيبة',
        'subtitle': 'رقية الألم وعيادة المريض وعند المصيبة ورؤية المبتلى',
        'key': 'sick_bereaved',
        'list': AthkarData.sickAndBereavedAthkar,
        'icon': Icons.healing_rounded,
        'gradient': const LinearGradient(
          colors: [Color(0xFFE11D48), Color(0xFF9F1239)],
        ),
      },
      {
        'title': 'أذكار اللباس والعطاس والطبيعة',
        'subtitle': 'لبس الثوب والعطاس والهلال والرعد والغضب والزواج',
        'key': 'social_nature',
        'list': AthkarData.socialAndNatureAthkar,
        'icon': Icons.wb_twilight_rounded,
        'gradient': const LinearGradient(
          colors: [Color(0xFF0891B2), Color(0xFF155E75)],
        ),
      },
      {
        'title': 'جوامع الدعاء النبوي',
        'subtitle': 'أدعية النبي ﷺ الجامعة والاستغفار وقضاء الدين والصلاة الإبراهيمية',
        'key': 'jawami_dua',
        'list': AthkarData.jawamiDuaAthkar,
        'icon': Icons.auto_awesome_rounded,
        'gradient': const LinearGradient(
          colors: [Color(0xFFD97706), Color(0xFF92400E)],
        ),
      },
      {
        'title': 'أذكار متفرقة',
        'subtitle': 'الخلاء والوضوء والمطر والريح وكفارة المجلس',
        'key': 'misc',
        'list': AthkarData.miscAthkar,
        'icon': Icons.water_drop_rounded,
        'gradient': const LinearGradient(
          colors: [Color(0xFF64748B), Color(0xFF334155)],
        ),
      },
    ];

    final normQuery = ArabicUtils.normalizeArabic(_query.trim());
    final searchResults = normQuery.isEmpty
        ? const <DhikrModel>[]
        : AthkarData.allAthkar.where((d) {
            final hay = ArabicUtils.normalizeArabic(
              '${d.categoryArabic} ${d.text} ${d.benefit} ${d.source}',
            );
            return hay.contains(normQuery);
          }).toList();

    Map<String, dynamic>? categoryFor(String key) {
      for (final c in categories) {
        if (c['key'] == key) return c;
      }
      return null;
    }

    return Scaffold(
      appBar: AppBar(
        title: Text('أذكار المسلم', style: AppTypography.cairo(fontWeight: FontWeight.bold)),
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 880),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 4),
                  child: TextField(
                    controller: _searchController,
                    textDirection: TextDirection.rtl,
                    style: AppTypography.cairo(fontSize: 14),
                    decoration: InputDecoration(
                      hintText: 'ابحث في الأذكار الصحيحة (مثل: الاستخارة، الدين، المطر...)',
                      hintStyle: AppTypography.cairo(
                        fontSize: 13,
                        color: isDark ? Colors.white54 : AppColors.textMuted,
                      ),
                      prefixIcon: const Icon(Icons.search_rounded, color: AppColors.gold),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.clear_rounded),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _query = '');
                              },
                            ),
                      filled: true,
                      fillColor: isDark
                          ? AppColors.darkCard
                          : AppColors.parchment.withValues(alpha: 0.7),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(
                          color: AppColors.gold.withValues(alpha: 0.25),
                        ),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(
                          color: AppColors.gold.withValues(alpha: 0.25),
                        ),
                      ),
                    ),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                ),
                Expanded(
                  child: normQuery.isNotEmpty
                      ? (searchResults.isEmpty
                          ? Center(
                              child: Text(
                                'لم يُعثر على ذكر مطابق للبحث.',
                                style: AppTypography.cairo(
                                  fontSize: 14,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.all(18),
                              itemCount: searchResults.length,
                              separatorBuilder: (_, _) => const SizedBox(height: 12),
                              itemBuilder: (context, index) {
                                final d = searchResults[index];
                                final cat = categoryFor(d.category);
                                return Card(
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                    side: BorderSide(
                                      color: AppColors.gold.withValues(alpha: 0.2),
                                    ),
                                  ),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(16),
                                    onTap: cat == null
                                        ? null
                                        : () {
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) => AthkarReaderScreen(
                                                  title: cat['title'] as String,
                                                  athkarList: cat['list'] as List<DhikrModel>,
                                                  categoryKey: cat['key'] as String,
                                                ),
                                              ),
                                            );
                                          },
                                    child: Padding(
                                      padding: const EdgeInsets.all(14),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            d.categoryArabic,
                                            style: AppTypography.cairo(
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold,
                                              color: AppColors.goldDark,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            d.text,
                                            maxLines: 3,
                                            overflow: TextOverflow.ellipsis,
                                            style: AppTypography.amiri(
                                              fontSize: 17,
                                              height: 1.7,
                                            ),
                                          ),
                                          const SizedBox(height: 6),
                                          Text(
                                            d.source,
                                            style: AppTypography.cairo(
                                              fontSize: 11,
                                              color: AppColors.textMuted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ))
                      : ListView.separated(
                          padding: const EdgeInsets.all(18),
                          itemCount: categories.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 16),
                          itemBuilder: (context, index) {
          final cat = categories[index];
          final gradient = cat['gradient'] as LinearGradient;
          return Card(
            elevation: 3,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: AppColors.gold.withValues(alpha: 0.2)),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => AthkarReaderScreen(
                      title: cat['title'] as String,
                      athkarList: cat['list'] as List<DhikrModel>,
                      categoryKey: cat['key'] as String,
                    ),
                  ),
                );
              },
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Row(
                  children: [
                    Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        gradient: gradient,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black26,
                            blurRadius: 8,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Icon(cat['icon'] as IconData, color: Colors.white, size: 28),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                cat['title'] as String,
                                style: AppTypography.cairo(
                                  fontSize: 17,
                                  fontWeight: FontWeight.bold,
                                  color: isDark ? AppColors.goldLight : AppColors.primary,
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AppColors.gold.withValues(alpha: isDark ? 0.2 : 0.12),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: AppColors.gold.withValues(alpha: 0.35)),
                                ),
                                child: Text(
                                  '${ArabicUtils.toArabicDigits((cat['list'] as List).length)} ذِكراً',
                                  style: AppTypography.cairo(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: isDark ? AppColors.goldLight : AppColors.goldDark,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            cat['subtitle'] as String,
                            style: AppTypography.cairo(
                              fontSize: 12,
                              color: isDark ? Colors.white70 : AppColors.textMuted,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.arrow_forward_ios_rounded, color: AppColors.gold, size: 16),
                  ],
                ),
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
