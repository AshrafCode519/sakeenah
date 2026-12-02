import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'audio_cache_helper.dart';
import 'quran_15_lines_service.dart';
import 'storage_service.dart';

class QuranAudioService {
  static final QuranAudioService _instance = QuranAudioService._internal();
  factory QuranAudioService() => _instance;

  QuranAudioService._internal();

  AudioPlayer? _player;
  AudioPlayer? _alertPlayer;

  final ValueNotifier<bool> isPlaying = ValueNotifier<bool>(false);
  final ValueNotifier<bool> isPaused = ValueNotifier<bool>(false);
  final ValueNotifier<int?> currentAyahPlaying = ValueNotifier<int?>(null);
  final ValueNotifier<bool> isContinuousMode = ValueNotifier<bool>(true);
  final ValueNotifier<int> ayahRepeatTarget = ValueNotifier<int>(1);
  final ValueNotifier<int> currentAyahRepeatIndex = ValueNotifier<int>(1);
  final ValueNotifier<int?> rangeStartAyah = ValueNotifier<int?>(null);
  final ValueNotifier<int?> rangeEndAyah = ValueNotifier<int?>(null);
  final ValueNotifier<double> playbackSpeed = ValueNotifier<double>(1.0);

  String selectedReciter = 'ar.alafasy';
  bool _manualStop = false;

  static const Map<String, String> availableReciters = {
    'ar.alafasy': 'مشاري بن راشد العفاسي',
    'ar.abdulbasitmurattal': 'عبد الباسط عبد الصمد (مرتل)',
    'ar.husary': 'محمود خليل الحصري',
    'ar.minshawi': 'محمد صديق المنشاوي',
    'ar.saoodshuraym': 'سعود الشريم',
  };

  AudioPlayer _ensurePlayer() {
    if (_player != null) return _player!;
    final p = AudioPlayer();
    p.onPlayerStateChanged.listen((state) {
      isPlaying.value = (state == PlayerState.playing);
      isPaused.value = (state == PlayerState.paused);
    });
    p.onPlayerComplete.listen((_) => _handleAyahCompleted());
    _player = p;
    return p;
  }

  AudioPlayer _ensureAlertPlayer() {
    _alertPlayer ??= AudioPlayer();
    return _alertPlayer!;
  }

  Future<void> init() async {
    final storage = await StorageService.getInstance();
    final saved = storage.selectedReciter;
    if (availableReciters.containsKey(saved)) {
      selectedReciter = saved;
    }
  }

  Future<void> setReciter(String reciter) async {
    if (!availableReciters.containsKey(reciter)) return;
    selectedReciter = reciter;
    final storage = await StorageService.getInstance();
    await storage.setSelectedReciter(reciter);
  }

  Future<void> setPlaybackSpeed(double speed) async {
    final clamped = speed.clamp(0.5, 2.0);
    playbackSpeed.value = clamped;
    try {
      if (_player != null) {
        await _player!.setPlaybackRate(clamped);
      }
    } catch (_) {}
  }

  void setAyahRepeatTarget(int repeat) {
    ayahRepeatTarget.value = repeat.clamp(1, 10);
  }

  void setContinuousMode(bool enabled) {
    isContinuousMode.value = enabled;
  }

  void clearRangeLoop() {
    rangeStartAyah.value = null;
    rangeEndAyah.value = null;
  }

  String buildAyahUrl(int globalAyahNumber) {
    return 'https://cdn.islamic.network/quran/audio/128/$selectedReciter/$globalAyahNumber.mp3';
  }

  String get currentPlayingLabel {
    final g = currentAyahPlaying.value;
    if (g == null) return '';
    final ref = Quran15LinesService.getSurahAndAyahFromGlobal(g);
    return 'سورة ${ref.surahNumber} • آية ${ref.ayahNumberInSurah}';
  }

  Future<void> startRangeLoop({
    required int startGlobalAyah,
    required int endGlobalAyah,
    int repeatPerAyah = 2,
  }) async {
    final start = startGlobalAyah.clamp(1, 6236);
    final end = endGlobalAyah.clamp(start, 6236);
    rangeStartAyah.value = start;
    rangeEndAyah.value = end;
    ayahRepeatTarget.value = repeatPerAyah.clamp(1, 10);
    isContinuousMode.value = true;
    await playAyahAudio(
      globalAyahNumber: start,
      continuous: true,
      preserveRange: true,
    );
  }

  Future<void> playAyahAudio({
    required int globalAyahNumber,
    String? customUrl,
    bool? continuous,
    bool preserveRange = false,
  }) async {
    try {
      final player = _ensurePlayer();
      _manualStop = true;
      await player.stop();
      _manualStop = false;

      if (continuous != null) {
        isContinuousMode.value = continuous;
      }
      if (!preserveRange) {
        final s = rangeStartAyah.value;
        final e = rangeEndAyah.value;
        if (s != null && e != null && (globalAyahNumber < s || globalAyahNumber > e)) {
          clearRangeLoop();
        }
      }

      currentAyahPlaying.value = globalAyahNumber.clamp(1, 6236);
      currentAyahRepeatIndex.value = 1;
      isPaused.value = false;

      await player.setPlaybackRate(playbackSpeed.value);

      if (!kIsWeb && customUrl == null) {
        final cachedPath = await AudioCacheHelper.getCachedAyahFilePath(
          selectedReciter,
          currentAyahPlaying.value!,
        );
        if (cachedPath != null) {
          await player.play(DeviceFileSource(cachedPath));
          return;
        }
      }

      final url = customUrl ?? buildAyahUrl(currentAyahPlaying.value!);
      await player.play(UrlSource(url));
    } catch (e) {
      debugPrint('Audio playback error: $e');
      isPlaying.value = false;
      isPaused.value = false;
      currentAyahPlaying.value = null;
    }
  }

  Future<void> _handleAyahCompleted() async {
    if (_manualStop) return;
    final active = currentAyahPlaying.value;
    if (active == null) {
      isPlaying.value = false;
      isPaused.value = false;
      return;
    }

    // Check per-ayah repetition first (for Hifz)
    if (currentAyahRepeatIndex.value < ayahRepeatTarget.value) {
      currentAyahRepeatIndex.value++;
      await _replayCurrent();
      return;
    }

    if (!isContinuousMode.value) {
      isPlaying.value = false;
      isPaused.value = false;
      currentAyahPlaying.value = null;
      return;
    }

    final start = rangeStartAyah.value;
    final end = rangeEndAyah.value;
    int? next;
    if (start != null && end != null) {
      next = active < end ? active + 1 : start;
    } else if (active < 6236) {
      next = active + 1;
    }

    if (next == null) {
      await stop();
      return;
    }

    await playAyahAudio(
      globalAyahNumber: next,
      continuous: true,
      preserveRange: true,
    );
  }

  Future<void> _replayCurrent() async {
    final active = currentAyahPlaying.value;
    if (active == null) return;
    try {
      final player = _ensurePlayer();
      await player.setPlaybackRate(playbackSpeed.value);
      if (!kIsWeb) {
        final cachedPath = await AudioCacheHelper.getCachedAyahFilePath(
          selectedReciter,
          active,
        );
        if (cachedPath != null) {
          await player.play(DeviceFileSource(cachedPath));
          return;
        }
      }
      await player.play(UrlSource(buildAyahUrl(active)));
    } catch (_) {
      await stop();
    }
  }

  Future<void> playNextAyah() async {
    final active = currentAyahPlaying.value;
    if (active == null || active >= 6236) return;
    await playAyahAudio(
      globalAyahNumber: active + 1,
      continuous: isContinuousMode.value,
      preserveRange: true,
    );
  }

  Future<void> playPreviousAyah() async {
    final active = currentAyahPlaying.value;
    if (active == null || active <= 1) return;
    await playAyahAudio(
      globalAyahNumber: active - 1,
      continuous: isContinuousMode.value,
      preserveRange: true,
    );
  }

  Future<void> pause() async {
    isPaused.value = true;
    await _player?.pause();
  }

  Future<void> resume() async {
    isPaused.value = false;
    await _player?.resume();
  }

  Future<void> stop() async {
    _manualStop = true;
    await _player?.stop();
    _manualStop = false;
    currentAyahPlaying.value = null;
    isPlaying.value = false;
    isPaused.value = false;
  }

  Future<int> getCachedSurahAyahCount(int surahNumber, int totalAyahs) async {
    if (kIsWeb) return 0;
    final base = Quran15LinesService.getGlobalAyahNumber(surahNumber, 1);
    final list = List<int>.generate(totalAyahs, (i) => base + i);
    return AudioCacheHelper.getCachedSurahCount(selectedReciter, list);
  }

  Future<int> downloadSurahAudio({
    required int surahNumber,
    required int totalAyahs,
    void Function(int downloaded, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    if (kIsWeb) return 0;
    int ok = 0;
    for (int i = 1; i <= totalAyahs; i++) {
      if (isCancelled != null && isCancelled()) break;
      final global = Quran15LinesService.getGlobalAyahNumber(surahNumber, i);
      final downloaded = await AudioCacheHelper.downloadAyahToCache(
        selectedReciter,
        global,
        buildAyahUrl(global),
      );
      if (downloaded) ok++;
      onProgress?.call(i, totalAyahs);
    }
    return ok;
  }

  /// Plays the bundled offline prayer alert chime for Athan/Salah reminders.
  Future<void> playPrayerAlertSound() async {
    try {
      final alert = _ensureAlertPlayer();
      await alert.stop();
      await alert.play(AssetSource('audio/prayer_chime.wav'));
    } catch (e) {
      debugPrint('Prayer alert sound error: $e');
    }
  }

  Future<void> stopPrayerAlertSound() async {
    try {
      await _alertPlayer?.stop();
    } catch (_) {}
  }

  void dispose() {
    _player?.dispose();
    _alertPlayer?.dispose();
  }
}
