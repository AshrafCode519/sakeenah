import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'core/services/audio_service.dart';
import 'core/services/desktop_window_service.dart';
import 'core/services/quran_15_lines_service.dart';
import 'core/services/storage_service.dart';
import 'core/theme/app_colors.dart';
import 'core/theme/app_theme.dart';
import 'screens/home_screen.dart';
import 'screens/khatmah/khatmah_screen.dart';
import 'screens/settings/settings_screen.dart';
import 'screens/widgets/desktop_title_bar.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final storage = await StorageService.getInstance();
  final isDark = storage.isDarkMode;
  unawaited(storage.pruneStaleDailyKeys());
  await QuranAudioService().init();
  await Quran15LinesService.instance.init();
  await DesktopWindowService.init();
  await DesktopWindowService.setDarkMode(isDark);

  runApp(SakeenahApp(initialIsDark: isDark));
}

class SakeenahApp extends StatefulWidget {
  final bool initialIsDark;

  const SakeenahApp({super.key, required this.initialIsDark});

  @override
  State<SakeenahApp> createState() => _SakeenahAppState();
}

class _ModalOverlayObserver extends NavigatorObserver {
  int _popupDepth = 0;

  bool get hasPopup => _popupDepth > 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) _popupDepth++;
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute && _popupDepth > 0) _popupDepth--;
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute && _popupDepth > 0) _popupDepth--;
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute is PopupRoute && _popupDepth > 0) _popupDepth--;
    if (newRoute is PopupRoute) _popupDepth++;
  }
}

class _SakeenahAppState extends State<SakeenahApp> {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  final _ModalOverlayObserver _modalObserver = _ModalOverlayObserver();
  late bool _isDark;
  final Set<String> _openDesktopRoutes = {};

  @override
  void initState() {
    super.initState();
    _isDark = widget.initialIsDark;
  }

  void _updateTheme(bool isDark) {
    setState(() {
      _isDark = isDark;
    });
    DesktopWindowService.setDarkMode(isDark);
  }

  Future<void> _toggleThemeFromBar() async {
    final newDark = !_isDark;
    final storage = await StorageService.getInstance();
    await storage.setDarkMode(newDark);
    if (!mounted) return;
    _updateTheme(newDark);
  }

  Future<void> _pushFromTitleBar(String routeId, WidgetBuilder builder) async {
    final nav = _navigatorKey.currentState;
    if (nav == null ||
        _modalObserver.hasPopup ||
        _openDesktopRoutes.contains(routeId)) {
      return;
    }
    _openDesktopRoutes.add(routeId);
    try {
      await nav.push(MaterialPageRoute(builder: builder));
    } finally {
      _openDesktopRoutes.remove(routeId);
      DesktopWindowService.notifyNavigationReturn();
    }
  }

  @override
  Widget build(BuildContext context) {
    final overlayStyle = _isDark
        ? const SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: Brightness.light,
            systemNavigationBarColor: AppColors.darkSurface,
            systemNavigationBarDividerColor: Color(0xFF223E35),
            systemNavigationBarIconBrightness: Brightness.light,
          )
        : const SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: Brightness.light,
            systemNavigationBarColor: AppColors.parchment,
            systemNavigationBarDividerColor: Color(0xFFE2D9C8),
            systemNavigationBarIconBrightness: Brightness.dark,
          );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: MaterialApp(
      navigatorKey: _navigatorKey,
      navigatorObservers: [_modalObserver],
      title: 'سَكِينة - القرآن الكريم والأذكار',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: _isDark ? ThemeMode.dark : ThemeMode.light,
      locale: const Locale('ar', 'SA'),
      supportedLocales: const [
        Locale('ar', 'SA'),
        Locale('en', 'US'),
      ],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) {
        final inner = child ?? const SizedBox.shrink();
        if (!DesktopWindowService.supportsCustomTitleBar) {
          return inner;
        }
        return Stack(
          fit: StackFit.expand,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: DesktopTitleBar.barHeight),
              child: inner,
            ),
            Positioned.fill(
              child: Overlay(
                initialEntries: [
                  OverlayEntry(
                    builder: (_) => Align(
                      alignment: Alignment.topCenter,
                      child: Material(
                        type: MaterialType.transparency,
                        child: DesktopTitleBar(
                          onToggleTheme: _toggleThemeFromBar,
                          onOpenKhatmah: () => _pushFromTitleBar(
                            'khatmah',
                            (_) => const KhatmahScreen(),
                          ),
                          onOpenSettings: () => _pushFromTitleBar(
                            'settings',
                            (_) => SettingsScreen(
                              onThemeChanged: _updateTheme,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: HomeScreen(
          onThemeChanged: _updateTheme,
        ),
      ),
      ),
    );
  }
}
