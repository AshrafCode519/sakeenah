import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/services/compass_service.dart';
import '../../../core/services/prayer_times_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/utils/arabic_numbers.dart';
import '../../../models/location_model.dart';

/// Qibla direction card. On phones with a compass sensor the dial follows the
/// phone and tells the user which way to turn; elsewhere it shows a fixed
/// north-up diagram and says so.
class QiblaCompassCard extends StatefulWidget {
  final LocationModel location;

  const QiblaCompassCard({super.key, required this.location});

  @override
  State<QiblaCompassCard> createState() => _QiblaCompassCardState();
}

class _QiblaCompassCardState extends State<QiblaCompassCard>
    with WidgetsBindingObserver {
  static const double _alignedToleranceDeg = 5;

  StreamSubscription<CompassReading>? _sub;
  CompassReading? _reading;
  bool _sensorUnavailable = !CompassService.isSupported;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _subscribe();
  }

  @override
  void didUpdateWidget(covariant QiblaCompassCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.location.latitude != widget.location.latitude ||
        oldWidget.location.longitude != widget.location.longitude) {
      _subscribe();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Do not keep the sensors running while the app is in the background.
    if (state == AppLifecycleState.resumed) {
      _subscribe();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _sub?.cancel();
      _sub = null;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    super.dispose();
  }

  void _subscribe() {
    _sub?.cancel();
    _sub = null;
    if (!CompassService.isSupported) return;
    _sub = CompassService.headingStream(
      latitude: widget.location.latitude,
      longitude: widget.location.longitude,
    ).listen(
      (reading) {
        if (!mounted) return;
        setState(() {
          _reading = reading;
          _sensorUnavailable = false;
        });
      },
      onError: (_) {
        if (!mounted) return;
        setState(() {
          _reading = null;
          _sensorUnavailable = true;
        });
      },
    );
  }

  /// Signed smallest angle from [from] to [to], in (−180, 180].
  static double _signedDelta(double from, double to) {
    var d = (to - from) % 360.0;
    if (d > 180.0) d -= 360.0;
    return d;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final loc = widget.location;
    final qibla = PrayerTimesService.getQiblaAngleDegrees(loc);
    final qiblaDirection = PrayerTimesService.getCompassDirectionArabic(qibla);
    final heading = _reading?.heading;
    final live = heading != null;

    // Live: rotate the rose so its N points to true north, and the arrow so it
    // points at the Qibla relative to the top of the phone. Static: north up.
    final roseDeg = live ? -heading : 0.0;
    final arrowDeg = live ? qibla - heading : qibla;
    final turnDeg = live ? _signedDelta(heading, qibla) : 0.0;
    final aligned = live && turnDeg.abs() <= _alignedToleranceDeg;
    final accent = isDark ? AppColors.goldLight : AppColors.primary;
    final arrowColor = aligned
        ? AppColors.success
        : (isDark ? AppColors.goldLight : AppColors.primaryLight);

    String statusText;
    Color statusColor;
    if (live) {
      if (aligned) {
        statusText = 'أنت الآن متجه إلى القبلة';
        statusColor = AppColors.success;
      } else {
        final deg = ArabicUtils.toArabicDigits(turnDeg.abs().round());
        statusText = turnDeg > 0 ? 'استدر $deg° إلى اليمين' : 'استدر $deg° إلى اليسار';
        statusColor = accent;
      }
    } else if (_sensorUnavailable) {
      statusText =
          'مخطط ثابت (الشمال لأعلى): البوصلة الحية غير متاحة على هذا الجهاز. حدّد الشمال ببوصلة ثم اتجه ${ArabicUtils.toArabicDigits(qibla.round())}° مع اتجاه عقارب الساعة.';
      statusColor = AppColors.textMuted;
    } else {
      statusText = 'جاري تشغيل البوصلة…';
      statusColor = AppColors.textMuted;
    }

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkCard : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.gold.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.explore_rounded, color: AppColors.gold, size: 24),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'بوصلة اتجاه القبلة',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.cairo(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: accent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: 176,
            height: 176,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Rotating rose: cardinal letters + Qibla marker on the rim.
                Transform.rotate(
                  angle: roseDeg * math.pi / 180.0,
                  child: Container(
                    width: 176,
                    height: 176,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: (aligned ? AppColors.success : AppColors.gold)
                            .withValues(alpha: 0.6),
                        width: 2,
                      ),
                      gradient: RadialGradient(
                        colors: [
                          AppColors.gold.withValues(alpha: 0.12),
                          Colors.transparent,
                        ],
                      ),
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        _cardinal('ش', Alignment.topCenter, AppColors.gold, bold: true),
                        _cardinal('ج', Alignment.bottomCenter, AppColors.textMuted),
                        _cardinal('ق', Alignment.centerRight, AppColors.textMuted),
                        _cardinal('غ', Alignment.centerLeft, AppColors.textMuted),
                        Transform.rotate(
                          angle: qibla * math.pi / 180.0,
                          child: const Align(
                            alignment: Alignment.topCenter,
                            child: Padding(
                              padding: EdgeInsets.only(top: 22),
                              child: Icon(
                                Icons.mosque_rounded,
                                size: 18,
                                color: AppColors.goldDark,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                // Fixed marker: where the top of the phone points.
                if (live)
                  const Align(
                    alignment: Alignment.topCenter,
                    child: Icon(
                      Icons.arrow_drop_down_rounded,
                      size: 26,
                      color: AppColors.gold,
                    ),
                  ),
                Transform.rotate(
                  angle: arrowDeg * math.pi / 180.0,
                  child: Icon(
                    Icons.navigation_rounded,
                    size: 56,
                    color: arrowColor,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            statusText,
            textAlign: TextAlign.center,
            style: AppTypography.cairo(
              fontSize: live ? 14 : 12,
              fontWeight: live ? FontWeight.bold : FontWeight.w600,
              color: statusColor,
              height: 1.6,
            ),
          ),
          if (live && _reading!.needsCalibration) ...[
            const SizedBox(height: 6),
            Text(
              'دقة البوصلة منخفضة: حرّك الهاتف في الهواء على شكل رقم ٨، وابتعد عن المعادن والمغناطيس.',
              textAlign: TextAlign.center,
              style: AppTypography.cairo(
                fontSize: 11.5,
                color: AppColors.warning,
                height: 1.5,
              ),
            ),
          ],
          if (live) ...[
            const SizedBox(height: 4),
            Text(
              'ضع الهاتف بشكل أفقي ووجّه أعلاه أمامك.',
              textAlign: TextAlign.center,
              style: AppTypography.cairo(fontSize: 11, color: AppColors.textMuted),
            ),
          ],
          const SizedBox(height: 10),
          Text(
            'زاوية القبلة: ${ArabicUtils.toArabicDigits(qibla.round())}° ($qiblaDirection) من الشمال الجغرافي',
            textAlign: TextAlign.center,
            style: AppTypography.cairo(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: accent,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'الاتجاه نحو الكعبة المشرفة من مدينة ${loc.city}',
            textAlign: TextAlign.center,
            style: AppTypography.cairo(fontSize: 12, color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }

  Widget _cardinal(String label, Alignment alignment, Color color, {bool bold = false}) {
    return Align(
      alignment: alignment,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Text(
          label,
          style: AppTypography.cairo(
            fontSize: bold ? 12 : 10.5,
            fontWeight: bold ? FontWeight.bold : FontWeight.normal,
            color: color,
          ),
        ),
      ),
    );
  }
}
