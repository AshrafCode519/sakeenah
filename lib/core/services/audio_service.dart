import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'storage_service.dart';

class QuranAudioService {
  static final QuranAudioService _instance = QuranAudioService._internal();
  factory QuranAudioService() => _instance;

  QuranAudioService._internal() {
    _player = AudioPlayer();
    _player.onPlayerStateChanged.listen((state) {
      isPlaying.value = (state == PlayerState.playing);
      if (state == PlayerState.completed) {
        currentAyahPlaying.value = null;
      }
    });
    _player.onPlayerComplete.listen((_) {
      isPlaying.value = false;
      currentAyahPlaying.value = null;
    });
  }

  late final AudioPlayer _player;
  final ValueNotifier<bool> isPlaying = ValueNotifier<bool>(false);
  final ValueNotifier<int?> currentAyahPlaying = ValueNotifier<int?>(null);

  String selectedReciter = 'ar.alafasy';

  static const Map<String, String> availableReciters = {
    'ar.alafasy': 'مشاري بن راشد العفاسي',
    'ar.abdulbasitmurattal': 'عبد الباسط عبد الصمد (مرتل)',
    'ar.husary': 'محمود خليل الحصري',
    'ar.minshawi': 'محمد صديق المنشاوي',
    'ar.saoodshuraym': 'سعود الشريم',
  };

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

  String buildAyahUrl(int globalAyahNumber) {
    return 'https://cdn.islamic.network/quran/audio/128/$selectedReciter/$globalAyahNumber.mp3';
  }

  Future<void> playAyahAudio({required int globalAyahNumber, String? customUrl}) async {
    try {
      await _player.stop();
      final url = customUrl ?? buildAyahUrl(globalAyahNumber);
      currentAyahPlaying.value = globalAyahNumber;
      await _player.play(UrlSource(url));
    } catch (e) {
      debugPrint('Audio playback error: $e');
      isPlaying.value = false;
      currentAyahPlaying.value = null;
    }
  }

  Future<void> pause() async {
    await _player.pause();
  }

  Future<void> resume() async {
    await _player.resume();
  }

  Future<void> stop() async {
    await _player.stop();
    currentAyahPlaying.value = null;
    isPlaying.value = false;
  }

  void dispose() {
    _player.dispose();
  }
}
