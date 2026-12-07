import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import '../../data/quran_data.dart';
import 'audio_cache_helper.dart';
import 'ayah_timing_service.dart';
import 'desktop_window_service.dart';
import 'media_session_bridge.dart';
import 'quran_15_lines_service.dart';
import 'storage_service.dart';

/// A playback failure the UI should tell the user about.
class AudioPlaybackError {
  /// Grows with every failure, so two identical messages are both noticed.
  final int id;
  final String message;

  const AudioPlaybackError(this.id, this.message);
}

class QuranAudioService {
  static final QuranAudioService _instance = QuranAudioService._internal();
  factory QuranAudioService() => _instance;

  QuranAudioService._internal();

  static const String defaultReciterId = 'banna.egypt_radio';
  static const String mujawwadCacheId = 'banna.mujawwad';
  static const String egyptianQuranRadioLiveUrl =
      'https://stream.radiojar.com/8s5u5tpdtwzuv';

  AudioPlayer? _player;
  AudioPlayer? _alertPlayer;

  final ValueNotifier<bool> isPlaying = ValueNotifier<bool>(false);
  final ValueNotifier<bool> isPaused = ValueNotifier<bool>(false);
  final ValueNotifier<int?> currentAyahPlaying = ValueNotifier<int?>(null);
  final ValueNotifier<int?> currentSurahPlaying = ValueNotifier<int?>(null);
  final ValueNotifier<String?> activeStreamTitle = ValueNotifier<String?>(null);
  final ValueNotifier<bool> isLiveRadioPlaying = ValueNotifier<bool>(false);
  final ValueNotifier<bool> isContinuousMode = ValueNotifier<bool>(true);
  final ValueNotifier<int> ayahRepeatTarget = ValueNotifier<int>(1);
  final ValueNotifier<int> currentAyahRepeatIndex = ValueNotifier<int>(1);
  final ValueNotifier<int?> rangeStartAyah = ValueNotifier<int?>(null);
  final ValueNotifier<int?> rangeEndAyah = ValueNotifier<int?>(null);
  final ValueNotifier<double> playbackSpeed = ValueNotifier<double>(1.0);
  final ValueNotifier<double> surahPlaybackProgress = ValueNotifier<double>(0.0);
  final ValueNotifier<bool> hasExactSurahTiming = ValueNotifier<bool>(false);
  final ValueNotifier<String> reciterNotifier = ValueNotifier<String>(defaultReciterId);
  List<AyahTimingSegment> _activeSurahTiming = const [];

  /// The latest playback failure (no connection, server error...). The app
  /// shows it as a message; before this, failures were only logged.
  final ValueNotifier<AudioPlaybackError?> playbackError =
      ValueNotifier<AudioPlaybackError?>(null);
  int _errorSeq = 0;
  DateTime? _lastErrorAt;

  static const String recitationErrorMessage =
      'تعذّر تشغيل التلاوة. تحقق من اتصالك بالإنترنت، أو نزّل السورة من «مكتبة التلاوات» لتستمع إليها دون إنترنت.';
  static const String radioErrorMessage =
      'تعذّر تشغيل إذاعة القرآن الكريم. تحقق من اتصالك بالإنترنت ثم حاول مرة أخرى.';

  void _reportPlaybackError(String message) {
    final now = DateTime.now();
    final last = _lastErrorAt;
    // One failure can surface twice (thrown by play() and on the event
    // stream); show it once.
    if (last != null && now.difference(last) < const Duration(seconds: 2)) {
      return;
    }
    _lastErrorAt = now;
    playbackError.value = AudioPlaybackError(++_errorSeq, message);
  }

  Duration _currentTrackDuration = Duration.zero;
  final Set<String> _prefetchInFlight = {};
  int _playSeq = 0;
  bool _internalStop = false;

  String get selectedReciter => reciterNotifier.value;
  set selectedReciter(String value) => reciterNotifier.value = value;

  /// Shown under the reciter picker when the per-ayah audio is low quality.
  /// Al-Banna's verse-by-verse recordings exist only at 32 kbps (the sole
  /// everyayah.com folder; other ayah CDNs do not serve him), while his
  /// whole-surah recordings (mp3quran) are full quality.
  static const Map<String, String> reciterQualityNotes = {
    'banna.egypt_radio':
        'تلاوة الآيات منفردةً بجودة ٣٢ ك.ب/ث، وهي أعلى جودة متاحة لهذا التسجيل. للاستماع بجودة أعلى شغّل "السورة كاملة".',
  };

  static const Map<String, String> availableReciters = {
    'banna.egypt_radio': 'الشيخ محمود علي البنا (الإذاعة المصرية)',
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
      if (state == PlayerState.stopped &&
          !_internalStop &&
          activeStreamTitle.value != null) {
        currentAyahPlaying.value = null;
        currentSurahPlaying.value = null;
        activeStreamTitle.value = null;
        isLiveRadioPlaying.value = false;
        _activeSurahTiming = const [];
        hasExactSurahTiming.value = false;
        _currentTrackDuration = Duration.zero;
        surahPlaybackProgress.value = 0.0;
        _syncDesktopWindowTitle();
      }
    });
    p.onDurationChanged.listen((d) {
      _currentTrackDuration = d;
    });
    p.onPositionChanged.listen((pos) {
      if (currentSurahPlaying.value != null &&
          _currentTrackDuration.inMilliseconds > 0) {
        final ratio = (pos.inMilliseconds / _currentTrackDuration.inMilliseconds)
            .clamp(0.0, 1.0);
        surahPlaybackProgress.value = ratio;
      }
      if (currentSurahPlaying.value != null &&
          !isLiveRadioPlaying.value &&
          _activeSurahTiming.isNotEmpty) {
        applySurahPositionForTiming(pos.inMilliseconds);
      }
    });
    p.onPlayerComplete.listen((_) => _handleAyahCompleted());
    // Failures while a source loads or streams arrive as stream errors.
    p.eventStream.listen(
      (_) {},
      onError: (Object e, [StackTrace? _]) {
        debugPrint('Audio player error: $e');
        final wasRadio = isLiveRadioPlaying.value;
        final hadSomething = currentAyahPlaying.value != null ||
            activeStreamTitle.value != null;
        if (!hadSomething) return;
        _reportPlaybackError(
          wasRadio ? radioErrorMessage : recitationErrorMessage,
        );
        stop();
      },
    );
    _player = p;
    _configureForBackgroundPlayback(p);
    return p;
  }

  /// Keeps the CPU awake while reciting with the screen off (Android), so
  /// continuous recitation is not cut by the device going to sleep.
  void _configureForBackgroundPlayback(AudioPlayer p) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    p
        .setAudioContext(
          AudioContext(
            android: const AudioContextAndroid(
              stayAwake: true,
              contentType: AndroidContentType.music,
              usageType: AndroidUsageType.media,
              audioFocus: AndroidAudioFocus.gain,
            ),
          ),
        )
        .catchError((Object e) => debugPrint('setAudioContext error: $e'));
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
    } else {
      selectedReciter = defaultReciterId;
    }
    DesktopWindowService.onMediaCommand = handleMediaCommand;
    MediaSessionBridge.attach(
      changes: Listenable.merge([
        isPlaying,
        isPaused,
        currentAyahPlaying,
        activeStreamTitle,
        reciterNotifier,
      ]),
      describe: describeMediaSession,
      onCommand: handleMediaCommand,
    );
  }

  /// What the Android playback notification / lock screen shows, or null
  /// when nothing is loaded.
  @visibleForTesting
  MediaSessionState? describeMediaSession() {
    final stream = activeStreamTitle.value;
    final ayah = currentAyahPlaying.value;
    if (stream == null && ayah == null) return null;
    // Between two ayahs the player is briefly neither playing nor paused;
    // only an explicit pause shows as paused.
    final playing = !isPaused.value;
    if (stream != null) {
      return MediaSessionState(
        title: stream,
        subtitle: 'سَكِينة',
        isPlaying: playing,
        canSkip: false,
      );
    }
    final ref = Quran15LinesService.getSurahAndAyahFromGlobal(ayah!);
    final surah = QuranData.allSurahs[(ref.surahNumber - 1).clamp(0, 113)];
    return MediaSessionState(
      title: 'سورة ${surah.name} • الآية ${ref.ayahNumberInSurah}',
      subtitle: availableReciters[selectedReciter] ?? 'سَكِينة',
      isPlaying: playing,
      canSkip: true,
    );
  }

  Future<void> handleMediaCommand(String command) async {
    switch (command) {
      case 'playPause':
        if (isPlaying.value) {
          await pause();
        } else if (isPaused.value) {
          await resume();
        }
        break;
      case 'play':
        if (isPaused.value) await resume();
        break;
      case 'pause':
        if (isPlaying.value) await pause();
        break;
      case 'stop':
        await stop();
        break;
      case 'next':
        await playNextAyah();
        break;
      case 'previous':
        await playPreviousAyah();
        break;
    }
  }

  void _syncDesktopWindowTitle() {
    if (activeStreamTitle.value != null) {
      DesktopWindowService.setWindowTitle(
          'سَكِينة • ${activeStreamTitle.value!}');
      return;
    }
    final g = currentAyahPlaying.value;
    if (g != null) {
      final ref = Quran15LinesService.getSurahAndAyahFromGlobal(g);
      final surah = QuranData.allSurahs[(ref.surahNumber - 1).clamp(0, 113)];
      final reciterName = availableReciters[selectedReciter] ?? '';
      DesktopWindowService.setWindowTitle(
          'سَكِينة • سورة ${surah.name} (${ref.ayahNumberInSurah}) - $reciterName');
      return;
    }
    DesktopWindowService.setWindowTitle('سَكِينة - Sakeenah');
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
      if (_player != null && !isLiveRadioPlaying.value) {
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

  String _buildAyahUrlFor(String reciter, int globalAyahNumber) {
    if (reciter == 'banna.egypt_radio') {
      final ref = Quran15LinesService.getSurahAndAyahFromGlobal(globalAyahNumber);
      final s = ref.surahNumber.toString().padLeft(3, '0');
      final a = ref.ayahNumberInSurah.toString().padLeft(3, '0');
      return 'https://everyayah.com/data/mahmoud_ali_al_banna_32kbps/$s$a.mp3';
    }
    return 'https://cdn.islamic.network/quran/audio/128/$reciter/$globalAyahNumber.mp3';
  }

  String buildAyahUrl(int globalAyahNumber) =>
      _buildAyahUrlFor(selectedReciter, globalAyahNumber);

  String buildAyahUrlForReciter(String reciter, int globalAyahNumber) =>
      _buildAyahUrlFor(reciter, globalAyahNumber);

  /// Official Egyptian Radio Mujawwad recording of Sheikh Mahmoud Ali Al-Banna (114 surahs).
  String buildSurahEgyptianRadioUrl(int surahNumber) {
    final s = surahNumber.clamp(1, 114).toString().padLeft(3, '0');
    return 'https://cdn.mp3quran.net/audio/mahmoud-banna/r2/$s.mp3';
  }

  String get currentPlayingLabel {
    if (activeStreamTitle.value != null) {
      return activeStreamTitle.value!;
    }
    final g = currentAyahPlaying.value;
    if (g == null) return '';
    final ref = Quran15LinesService.getSurahAndAyahFromGlobal(g);
    return 'سورة ${ref.surahNumber} • آية ${ref.ayahNumberInSurah}';
  }

  Future<void> playSurahEgyptianRadio({
    required int surahNumber,
    required String surahName,
  }) async {
    final seq = ++_playSeq;
    final clampedSurah = surahNumber.clamp(1, 114);
    try {
      final player = _ensurePlayer();
      _internalStop = true;
      await player.stop();
      _internalStop = false;
      if (seq != _playSeq) return;

      currentAyahPlaying.value = null;
      clearRangeLoop();
      isLiveRadioPlaying.value = false;
      _activeSurahTiming = const [];
      hasExactSurahTiming.value = false;
      currentSurahPlaying.value = clampedSurah;
      _currentTrackDuration = Duration.zero;
      surahPlaybackProgress.value = 0.0;
      activeStreamTitle.value =
          'سورة $surahName • الشيخ محمود علي البنا (المصحف المجود - الإذاعة المصرية)';
      isPaused.value = false;
      _syncDesktopWindowTitle();
      _loadSurahTiming(clampedSurah, seq);

      await player.setPlaybackRate(playbackSpeed.value);
      if (!kIsWeb) {
        final cached = await AudioCacheHelper.getCachedSurahFilePath(
          mujawwadCacheId,
          clampedSurah,
        );
        if (seq != _playSeq) return;
        if (cached != null) {
          await player.play(DeviceFileSource(cached));
          return;
        }
      }
      if (seq != _playSeq) return;
      await player.play(UrlSource(buildSurahEgyptianRadioUrl(clampedSurah)));
    } catch (e) {
      debugPrint('Surah Egyptian Radio playback error: $e');
      if (seq == _playSeq) {
        _reportPlaybackError(recitationErrorMessage);
        await stop();
      }
    }
  }

  Future<void> _loadSurahTiming(int surahNumber, int seq) async {
    final segments = await AyahTimingService.instance.getTimingForSurah(
      surahNumber: surahNumber,
    );
    if (seq != _playSeq || currentSurahPlaying.value != surahNumber) return;
    if (segments.isEmpty) return;
    _activeSurahTiming = segments;
    hasExactSurahTiming.value = true;
  }

  /// Updates [currentAyahPlaying] from [positionMs] when per-ayah timing
  /// data is loaded for the currently playing surah.
  @visibleForTesting
  void applySurahPositionForTiming(int positionMs) {
    final surah = currentSurahPlaying.value;
    if (surah == null || _activeSurahTiming.isEmpty) return;
    final ayahInSurah = AyahTimingService.findAyahAtPosition(
      _activeSurahTiming,
      positionMs,
    );
    if (ayahInSurah == null) return;
    final globalAyah = Quran15LinesService.getGlobalAyahNumber(
      surah,
      ayahInSurah,
    );
    if (currentAyahPlaying.value != globalAyah) {
      currentAyahPlaying.value = globalAyah;
    }
  }

  @visibleForTesting
  void setSurahTimingForTests(int surahNumber, List<AyahTimingSegment> segments) {
    currentSurahPlaying.value = surahNumber;
    isLiveRadioPlaying.value = false;
    _activeSurahTiming = segments;
    hasExactSurahTiming.value = segments.isNotEmpty;
  }

  Future<void> toggleLiveEgyptianQuranRadio() async {
    if (isLiveRadioPlaying.value) {
      await stop();
      return;
    }
    final seq = ++_playSeq;
    try {
      final player = _ensurePlayer();
      _internalStop = true;
      await player.stop();
      _internalStop = false;
      if (seq != _playSeq) return;

      currentAyahPlaying.value = null;
      currentSurahPlaying.value = null;
      _activeSurahTiming = const [];
      hasExactSurahTiming.value = false;
      _currentTrackDuration = Duration.zero;
      surahPlaybackProgress.value = 0.0;
      clearRangeLoop();
      isLiveRadioPlaying.value = true;
      activeStreamTitle.value = 'إذاعة القرآن الكريم من القاهرة • بث مباشر';
      isPaused.value = false;
      _syncDesktopWindowTitle();

      await player.setPlaybackRate(1.0);
      if (seq != _playSeq) return;
      await player.play(UrlSource(egyptianQuranRadioLiveUrl));
    } catch (e) {
      debugPrint('Cairo Quran Radio stream error: $e');
      if (seq == _playSeq) {
        _reportPlaybackError(radioErrorMessage);
        await stop();
      }
    }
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
    final seq = ++_playSeq;
    final reciterSnapshot = selectedReciter;
    try {
      final player = _ensurePlayer();
      _internalStop = true;
      await player.stop();
      _internalStop = false;
      if (seq != _playSeq) return;

      currentSurahPlaying.value = null;
      activeStreamTitle.value = null;
      isLiveRadioPlaying.value = false;
      _activeSurahTiming = const [];
      hasExactSurahTiming.value = false;

      if (continuous != null) {
        isContinuousMode.value = continuous;
      }
      final clampedAyah = globalAyahNumber.clamp(1, 6236);
      final s = rangeStartAyah.value;
      final e = rangeEndAyah.value;
      if (s != null && e != null && (!preserveRange || clampedAyah < s || clampedAyah > e)) {
        clearRangeLoop();
      }

      currentAyahPlaying.value = clampedAyah;
      currentAyahRepeatIndex.value = 1;
      _currentTrackDuration = Duration.zero;
      surahPlaybackProgress.value = 0.0;
      isPaused.value = false;
      _syncDesktopWindowTitle();

      await player.setPlaybackRate(playbackSpeed.value);
      if (seq != _playSeq) return;

      if (!kIsWeb && customUrl == null) {
        final cachedPath = await AudioCacheHelper.getCachedAyahFilePath(
          reciterSnapshot,
          clampedAyah,
        );
        if (seq != _playSeq) return;
        if (isContinuousMode.value) {
          _prefetchUpcomingAyahs(clampedAyah, reciterSnapshot);
        }
        if (cachedPath != null) {
          await player.play(DeviceFileSource(cachedPath));
          return;
        }
      }

      if (seq != _playSeq) return;
      final url = customUrl ?? _buildAyahUrlFor(reciterSnapshot, clampedAyah);
      await player.play(UrlSource(url));
    } catch (e) {
      debugPrint('Audio playback error: $e');
      if (seq == _playSeq) {
        _reportPlaybackError(recitationErrorMessage);
        isPlaying.value = false;
        isPaused.value = false;
        currentAyahPlaying.value = null;
        _syncDesktopWindowTitle();
      }
    }
  }

  void _prefetchUpcomingAyahs(int currentGlobal, String reciter) {
    if (kIsWeb) return;
    for (int offset = 1; offset <= 2; offset++) {
      final target = currentGlobal + offset;
      if (target > 6236) break;
      final key = '${reciter}_$target';
      if (!_prefetchInFlight.add(key)) continue;
      AudioCacheHelper.downloadAyahToCache(
        reciter,
        target,
        _buildAyahUrlFor(reciter, target),
      ).whenComplete(() => _prefetchInFlight.remove(key));
    }
  }

  Future<void> _handleAyahCompleted() async {
    if (_internalStop) return;
    final seqAtComplete = _playSeq;
    if (activeStreamTitle.value != null) {
      currentAyahPlaying.value = null;
      currentSurahPlaying.value = null;
      activeStreamTitle.value = null;
      isLiveRadioPlaying.value = false;
      _activeSurahTiming = const [];
      hasExactSurahTiming.value = false;
      surahPlaybackProgress.value = 0.0;
      isPlaying.value = false;
      isPaused.value = false;
      _syncDesktopWindowTitle();
      return;
    }

    final active = currentAyahPlaying.value;
    if (active == null) {
      isPlaying.value = false;
      isPaused.value = false;
      _syncDesktopWindowTitle();
      return;
    }

    if (currentAyahRepeatIndex.value < ayahRepeatTarget.value) {
      currentAyahRepeatIndex.value++;
      await _replayCurrent(seqAtComplete);
      return;
    }

    if (!isContinuousMode.value) {
      isPlaying.value = false;
      isPaused.value = false;
      currentAyahPlaying.value = null;
      _syncDesktopWindowTitle();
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

  Future<void> _replayCurrent(int expectedSeq) async {
    final active = currentAyahPlaying.value;
    if (active == null || expectedSeq != _playSeq) return;
    final reciterSnapshot = selectedReciter;
    try {
      final player = _ensurePlayer();
      await player.setPlaybackRate(playbackSpeed.value);
      if (expectedSeq != _playSeq) return;
      if (!kIsWeb) {
        final cachedPath = await AudioCacheHelper.getCachedAyahFilePath(
          reciterSnapshot,
          active,
        );
        if (expectedSeq != _playSeq) return;
        if (cachedPath != null) {
          await player.play(DeviceFileSource(cachedPath));
          return;
        }
      }
      if (expectedSeq != _playSeq) return;
      await player.play(UrlSource(_buildAyahUrlFor(reciterSnapshot, active)));
    } catch (_) {
      if (expectedSeq == _playSeq) {
        _reportPlaybackError(recitationErrorMessage);
        await stop();
      }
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
    if (_player == null) return;
    isPaused.value = true;
    await _player!.pause();
  }

  Future<void> resume() async {
    if (_player == null) return;
    isPaused.value = false;
    await _player!.resume();
  }

  Future<void> stop() async {
    _playSeq++;
    _internalStop = true;
    await _player?.stop();
    _internalStop = false;
    currentAyahPlaying.value = null;
    currentSurahPlaying.value = null;
    activeStreamTitle.value = null;
    isLiveRadioPlaying.value = false;
    _activeSurahTiming = const [];
    hasExactSurahTiming.value = false;
    _currentTrackDuration = Duration.zero;
    surahPlaybackProgress.value = 0.0;
    isPlaying.value = false;
    isPaused.value = false;
    _syncDesktopWindowTitle();
  }

  Future<bool> isSurahMujawwadCached(int surahNumber) async {
    if (kIsWeb) return false;
    return await AudioCacheHelper.getCachedSurahFilePath(
          mujawwadCacheId,
          surahNumber.clamp(1, 114),
        ) !=
        null;
  }

  Future<bool> downloadSurahMujawwad(
    int surahNumber, {
    void Function(int receivedBytes, int totalBytes)? onProgress,
    bool Function()? isCancelled,
  }) async {
    if (kIsWeb) return false;
    final clamped = surahNumber.clamp(1, 114);
    return AudioCacheHelper.downloadSurahFileToCache(
      mujawwadCacheId,
      clamped,
      buildSurahEgyptianRadioUrl(clamped),
      onProgress: onProgress,
      isCancelled: isCancelled,
    );
  }

  Future<Set<int>> getCachedAyahSet([String? reciter]) async {
    if (kIsWeb) return const {};
    return AudioCacheHelper.getCachedAyahSet(reciter ?? selectedReciter);
  }

  Future<Set<int>> getCachedMujawwadSurahSet() async {
    if (kIsWeb) return const {};
    return AudioCacheHelper.getCachedMujawwadSurahSet(mujawwadCacheId);
  }

  Future<({int filesCount, int totalBytes})> getAudioCacheStats([
    String? reciter,
  ]) async {
    if (kIsWeb) return (filesCount: 0, totalBytes: 0);
    return AudioCacheHelper.getCacheStats(reciter);
  }

  Future<void> clearAudioCache([String? reciter]) async {
    if (kIsWeb) return;
    await AudioCacheHelper.clearCache(reciter);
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
    final reciterSnapshot = selectedReciter;
    int ok = 0;
    for (int i = 1; i <= totalAyahs; i++) {
      if (isCancelled != null && isCancelled()) break;
      final global = Quran15LinesService.getGlobalAyahNumber(surahNumber, i);
      final downloaded = await AudioCacheHelper.downloadAyahToCache(
        reciterSnapshot,
        global,
        _buildAyahUrlFor(reciterSnapshot, global),
      );
      if (downloaded) ok++;
      onProgress?.call(ok, totalAyahs);
    }
    return ok;
  }

  /// Plays the bundled offline prayer alert chime for Athan/Salah reminders,
  /// gently ducking any active recitation temporarily.
  Future<void> playPrayerAlertSound() async {
    try {
      final mainPlayer = _player;
      final shouldDuck = mainPlayer != null && isPlaying.value;
      if (shouldDuck) {
        try {
          await mainPlayer.setVolume(0.25);
        } catch (_) {}
      }
      final alert = _ensureAlertPlayer();
      await alert.stop();
      await alert.play(AssetSource('audio/prayer_chime.wav'));
      if (shouldDuck) {
        Future<void>.delayed(const Duration(seconds: 4), () async {
          try {
            await _player?.setVolume(1.0);
          } catch (_) {}
        });
      }
    } catch (e) {
      debugPrint('Prayer alert sound error: $e');
    }
  }

  Future<void> stopPrayerAlertSound() async {
    try {
      await _alertPlayer?.stop();
    } catch (_) {}
  }

  // --- Full adhan (desktop alerts, alerts shown by the app, and previews) ---

  AudioPlayer? _adhanPlayer;
  bool _pausedForAdhan = false;

  /// The title of an adhan being called (not a preview), or null. The app
  /// shows it with a stop button on every screen.
  final ValueNotifier<String?> adhanTitle = ValueNotifier<String?>(null);

  /// The asset key or file path being played (adhan or preview), so a list
  /// can mark its row.
  final ValueNotifier<String?> adhanSource = ValueNotifier<String?>(null);

  AudioPlayer _ensureAdhanPlayer() {
    final existing = _adhanPlayer;
    if (existing != null) return existing;
    final p = AudioPlayer();
    p.onPlayerComplete.listen((_) => _adhanEnded());
    p.eventStream.listen(
      (_) {},
      onError: (Object e, [StackTrace? _]) {
        debugPrint('Adhan player error: $e');
        _adhanEnded();
      },
    );
    _adhanPlayer = p;
    return p;
  }

  /// Plays a whole adhan from a Flutter asset key ([asset], such as
  /// 'assets/audio/adhan/lebanon.mp3') or from [file]. Recitation pauses
  /// while it plays and resumes after. A [preview] (from the settings) is
  /// not announced app-wide. Returns false if it could not start.
  Future<bool> playAdhan({
    String? asset,
    String? file,
    required String title,
    bool preview = false,
  }) async {
    final source = file ?? asset;
    if (source == null || kIsWeb) return false;
    try {
      final p = _ensureAdhanPlayer();
      await p.stop();
      if (!_pausedForAdhan && isPlaying.value && !isPaused.value) {
        _pausedForAdhan = true;
        await pause();
      }
      adhanTitle.value = preview ? null : title;
      adhanSource.value = source;
      if (file != null) {
        await p.play(DeviceFileSource(file));
      } else {
        // AssetSource paths are relative to the assets/ folder.
        await p.play(AssetSource(asset!.replaceFirst('assets/', '')));
      }
      return true;
    } catch (e) {
      debugPrint('Adhan playback error: $e');
      await _adhanEnded();
      return false;
    }
  }

  Future<void> stopAdhan() async {
    try {
      await _adhanPlayer?.stop();
    } catch (_) {}
    await _adhanEnded();
  }

  Future<void> _adhanEnded() async {
    adhanTitle.value = null;
    adhanSource.value = null;
    if (_pausedForAdhan) {
      _pausedForAdhan = false;
      // Only if the user has not stopped or restarted it meanwhile.
      if (isPaused.value) {
        try {
          await resume();
        } catch (_) {}
      }
    }
  }

  void dispose() {
    _playSeq++;
    _player?.dispose();
    _alertPlayer?.dispose();
    _adhanPlayer?.dispose();
    _player = null;
    _alertPlayer = null;
    _adhanPlayer = null;
  }
}
