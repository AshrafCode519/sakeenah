import 'package:flutter/material.dart';
import '../../../core/services/prayer_times_service.dart';
import '../../../core/services/storage_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/theme/islamic_patterns.dart';
import '../../../core/utils/arabic_numbers.dart';
import '../../../data/locations_data.dart';
import '../../../models/location_model.dart';

class CountryCityPickerDialog extends StatefulWidget {
  final LocationModel currentLocation;
  final Function(LocationModel selectedLocation) onLocationSelected;

  const CountryCityPickerDialog({
    super.key,
    required this.currentLocation,
    required this.onLocationSelected,
  });

  @override
  State<CountryCityPickerDialog> createState() => _CountryCityPickerDialogState();
}

class _CountryCityPickerDialogState extends State<CountryCityPickerDialog> {
  late final TextEditingController _searchController;
  late String _selectedCountry;
  String _searchQuery = '';
  bool _isDetectingLocation = false;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    _selectedCountry = LocationsData.availableCountries.contains(widget.currentLocation.country)
        ? widget.currentLocation.country
        : LocationsData.availableCountries.first;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _detectCurrentLocation() async {
    if (_isDetectingLocation) return;
    setState(() => _isDetectingLocation = true);
    final detected = await PrayerTimesService.detectLocationFromNetwork();
    if (!mounted) return;
    setState(() => _isDetectingLocation = false);

    if (detected == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'تعذّر تحديد الموقع تلقائياً، يمكنك اختيار المدينة يدوياً',
            style: AppTypography.cairo(),
          ),
          backgroundColor: AppColors.warning,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final storage = await StorageService.getInstance();
    await storage.saveCustomLocation(detected);
    widget.onLocationSelected(detected);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final countries = LocationsData.availableCountries;
    final normalizedQuery = ArabicUtils.normalizeArabic(_searchQuery);
    final isSearching = normalizedQuery.isNotEmpty;
    final baseList = isSearching
        ? LocationsData.allLocations
        : LocationsData.getLocationsForCountry(_selectedCountry);

    final locations = baseList.where((loc) {
      if (!isSearching) return true;
      final cityMatch = ArabicUtils.normalizeArabic(loc.city).contains(normalizedQuery);
      final govMatch = ArabicUtils.normalizeArabic(loc.governorate ?? '').contains(normalizedQuery);
      final countryMatch = ArabicUtils.normalizeArabic(loc.country).contains(normalizedQuery);
      return cityMatch || govMatch || countryMatch;
    }).toList();

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      backgroundColor: isDark ? AppColors.darkSurface : Colors.white,
      child: Container(
        padding: const EdgeInsets.all(18),
        constraints: BoxConstraints(
          maxWidth: 520,
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Top Bar: Title, Islamic Star & Close Button
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      SizedBox(
                        width: 22,
                        height: 22,
                        child: CustomPaint(
                          painter: IslamicStarPainter(color: AppColors.gold, strokeWidth: 1.2),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'تحديد المحافظة والمدينة',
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
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 20),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 10),

            OutlinedButton.icon(
              onPressed: _isDetectingLocation ? null : _detectCurrentLocation,
              icon: _isDetectingLocation
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.my_location_rounded, size: 18),
              label: Text(
                _isDetectingLocation
                    ? 'جاري تحديد موقعك التلقائي...'
                    : 'تحديد موقعي تلقائياً عبر الشبكة',
                style: AppTypography.cairo(fontSize: 13, fontWeight: FontWeight.bold),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: isDark ? AppColors.goldLight : AppColors.primary,
                side: BorderSide(color: AppColors.gold.withValues(alpha: 0.45)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                padding: const EdgeInsets.symmetric(vertical: 10),
              ),
            ),
            const SizedBox(height: 10),

            // Search Bar
            TextField(
              controller: _searchController,
              onChanged: (val) => setState(() => _searchQuery = val.trim()),
              decoration: InputDecoration(
                hintText: 'ابحث باسم المحافظة أو المدينة (مثال: الدقهلية، المنصورة، طنطا)...',
                hintStyle: AppTypography.cairo(fontSize: 12.5, color: AppColors.textMuted),
                prefixIcon: const Icon(Icons.search_rounded, color: AppColors.gold, size: 20),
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
                fillColor: isDark ? AppColors.darkCard : AppColors.parchment,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: AppColors.gold.withValues(alpha: 0.3)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: AppColors.gold.withValues(alpha: 0.2)),
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Country Horizontal Selector Chips
            SizedBox(
              height: 40,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: countries.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final country = countries[index];
                  final isSelected = country == _selectedCountry;
                  return ChoiceChip(
                    label: Text(
                      country,
                      style: AppTypography.cairo(
                        fontSize: 12,
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                        color: isSelected ? Colors.white : (isDark ? Colors.white70 : AppColors.textDark),
                      ),
                    ),
                    selected: isSelected,
                    selectedColor: AppColors.primary,
                    onSelected: (_) {
                      _searchController.clear();
                      setState(() {
                        _selectedCountry = country;
                        _searchQuery = '';
                      });
                    },
                  );
                },
              ),
            ),
            const SizedBox(height: 8),

            // Info Banner for Egyptian Governorates
            if (_selectedCountry == 'مصر')
              Container(
                margin: const EdgeInsets.symmetric(vertical: 4),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.gold.withValues(alpha: isDark ? 0.12 : 0.08),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.gold.withValues(alpha: 0.25)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.verified_rounded, color: AppColors.gold, size: 16),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'تشمل جميع محافظات مصر الـ 27 بالتوقيت الدقيق لهيئة المساحة المصرية',
                        style: AppTypography.cairo(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: isDark ? AppColors.goldLight : AppColors.goldDark,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 6),

            // Governorates & Cities List
            Expanded(
              child: locations.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          'لا توجد محافظة أو مدينة مطابقة لبحثك',
                          style: AppTypography.cairo(color: AppColors.textMuted),
                        ),
                      ),
                    )
                  : ListView.separated(
                      itemCount: locations.length,
                      separatorBuilder: (_, _) => Divider(
                        height: 1,
                        color: isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.06),
                      ),
                      itemBuilder: (context, index) {
                        final loc = locations[index];
                        final isCurrent = loc.country == widget.currentLocation.country &&
                            loc.city == widget.currentLocation.city;

                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          leading: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: isCurrent
                                  ? AppColors.success.withValues(alpha: 0.15)
                                  : AppColors.gold.withValues(alpha: 0.1),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              isCurrent ? Icons.check_circle_rounded : Icons.location_on_rounded,
                              color: isCurrent ? AppColors.success : AppColors.gold,
                              size: 20,
                            ),
                          ),
                          title: Text(
                            isSearching ? loc.displayName : loc.shortDisplayName,
                            style: AppTypography.cairo(
                              fontSize: 14.5,
                              fontWeight: isCurrent ? FontWeight.bold : FontWeight.w600,
                              color: isCurrent ? AppColors.primaryAccent : (isDark ? Colors.white : AppColors.textDark),
                            ),
                          ),
                          subtitle: Text(
                            '${loc.methodName} • خط عرض ${loc.latitude.toStringAsFixed(2)}°',
                            style: AppTypography.cairo(fontSize: 11, color: AppColors.textMuted),
                          ),
                          trailing: isCurrent
                              ? Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: AppColors.success.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: AppColors.success.withValues(alpha: 0.3)),
                                  ),
                                  child: Text(
                                    'المحددة حالياً',
                                    style: AppTypography.cairo(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.success,
                                    ),
                                  ),
                                )
                              : const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: AppColors.textMuted),
                          onTap: () async {
                            final storage = await StorageService.getInstance();
                            await storage.saveCustomLocation(null);
                            await storage.setPrayerLocation(loc.country, loc.city, loc.governorate);
                            widget.onLocationSelected(loc);
                            if (context.mounted) Navigator.pop(context);
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
