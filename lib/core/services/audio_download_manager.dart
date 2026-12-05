import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../data/quran_data.dart';
import 'audio_cache_helper.dart';
import 'audio_service.dart';
import 'quran_15_lines_service.dart';

enum AudioDownloadKind { ayahs, mujawwad }

/// One queued download: the ayah-by-ayah audio of some surahs for a reciter,
/// or one full mujawwad surah.
class AudioDownloadJob {
  final String id;
  final String label;
  final AudioDownloadKind kind;
  final String reciter;
  final List<int> surahNumbers;

  const AudioDownloadJob._({
    required this.id,
    required this.label,
    required this.kind,
    required this.reciter,
    required this.surahNumbers,
  });

  factory AudioDownloadJob.ayahs({
    required String label,
    required String reciter,
    required List<int> surahNumbers,
  }) {
    final sorted = [...surahNumbers]..sort();
    return AudioDownloadJob._(
      id: 'ayahs:$reciter:${sorted.join(',')}',
      label: label,
      kind: AudioDownloadKind.ayahs,
      reciter: reciter,
      surahNumbers: sorted,
    );
  }

  factory AudioDownloadJob.mujawwad({
    required String label,
    required int surahNumber,
  }) {
    return AudioDownloadJob._(
      id: 'mujawwad:$surahNumber',
      label: label,
      kind: AudioDownloadKind.mujawwad,
      reciter: QuranAudioService.mujawwadCacheId,
      surahNumbers: [surahNumber],
    );
  }

  bool coversSurah(int surahNumber) => surahNumbers.contains(surahNumber);
}

/// Progress of the running job. For ayah jobs [done] and [total] count
/// ayahs; for a mujawwad surah they count bytes ([total] is 0 when the
/// server does not say the size).
class AudioDownloadProgress {
  final AudioDownloadJob job;
  final int done;
  final int total;
  final int failed;

  const AudioDownloadProgress({
    required this.job,
    required this.done,
    required this.total,
    required this.failed,
  });

  double? get fraction => total > 0 ? (done / total).clamp(0.0, 1.0) : null;
}

/// How a finished job went.
class AudioDownloadResult {
  /// Grows with every result, so listeners notice repeated identical ones.
  final int seq;
  final AudioDownloadJob job;
  final int succeeded;
  final int failed;
  final bool cancelled;

  const AudioDownloadResult({
    required this.seq,
    required this.job,
    required this.succeeded,
    required this.failed,
    required this.cancelled,
  });

  bool get hasFailures => failed > 0;
}

typedef AyahDownloader = Future<bool> Function(
  String reciter,
  int globalAyah,
  String url,
);
typedef MujawwadDownloader = Future<bool> Function(
  int surahNumber, {
  void Function(int receivedBytes, int totalBytes)? onProgress,
  bool Function()? isCancelled,
});

/// Runs offline-audio downloads in the background of the app, independent of
/// any screen: leaving the downloads screen or closing the hifz sheet no
/// longer stops them. Jobs run one after another; inside a job several ayahs
/// download in parallel, each retried a few times, and the result reports
/// how many failed.
class AudioDownloadManager {
  AudioDownloadManager._();

  static final AudioDownloadManager instance = AudioDownloadManager._();

  /// Ayah files downloaded at the same time.
  static const int maxParallel = 4;

  /// Tries per file before it counts as failed.
  static const int maxAttempts = 3;

  final ValueNotifier<AudioDownloadProgress?> current =
      ValueNotifier<AudioDownloadProgress?>(null);
  final ValueNotifier<List<AudioDownloadJob>> queue =
      ValueNotifier<List<AudioDownloadJob>>(const []);
  final ValueNotifier<AudioDownloadResult?> lastResult =
      ValueNotifier<AudioDownloadResult?>(null);

  int _resultSeq = 0;
  bool _running = false;
  bool _cancelCurrent = false;

  /// The job being worked on, set as soon as it leaves the queue (before its
  /// first progress report), so it is never invisible to [isScheduled].
  AudioDownloadJob? _runningJob;

  @visibleForTesting
  AyahDownloader ayahDownloader = AudioCacheHelper.downloadAyahToCache;
  @visibleForTesting
  Future<Set<int>> Function(String reciter) cachedAyahs =
      AudioCacheHelper.getCachedAyahSet;
  @visibleForTesting
  MujawwadDownloader mujawwadDownloader =
      QuranAudioService().downloadSurahMujawwad;
  @visibleForTesting
  Duration retryDelay = const Duration(seconds: 2);

  bool get isBusy => _runningJob != null || queue.value.isNotEmpty;

  AudioDownloadJob? get runningJob => _runningJob;

  /// Whether a job with [jobId] is running or waiting.
  bool isScheduled(String jobId) =>
      _runningJob?.id == jobId || queue.value.any((j) => j.id == jobId);

  /// Queues the ayah-by-ayah audio of [surahNumbers] for the current reciter.
  AudioDownloadJob enqueueSurahAyahs({
    required String label,
    required List<int> surahNumbers,
    String? reciter,
  }) {
    final job = AudioDownloadJob.ayahs(
      label: label,
      reciter: reciter ?? QuranAudioService().selectedReciter,
      surahNumbers: surahNumbers,
    );
    _enqueue(job);
    return job;
  }

  /// Queues one full mujawwad (Egyptian Radio) surah.
  AudioDownloadJob enqueueMujawwad({
    required String label,
    required int surahNumber,
  }) {
    final job = AudioDownloadJob.mujawwad(
      label: label,
      surahNumber: surahNumber,
    );
    _enqueue(job);
    return job;
  }

  /// Queues [job] again, e.g. to retry the files that failed (files already
  /// downloaded are skipped).
  void retry(AudioDownloadJob job) => _enqueue(job);

  void _enqueue(AudioDownloadJob job) {
    if (isScheduled(job.id)) return;
    queue.value = [...queue.value, job];
    unawaited(_pump());
  }

  /// Stops the running job; the queue continues with the next one.
  void cancelCurrent() {
    if (_runningJob != null) _cancelCurrent = true;
  }

  /// Stops the running job and drops everything waiting.
  void cancelAll() {
    queue.value = const [];
    cancelCurrent();
  }

  Future<void> _pump() async {
    if (_running) return;
    _running = true;
    try {
      while (queue.value.isNotEmpty) {
        final job = queue.value.first;
        _runningJob = job;
        _cancelCurrent = false;
        queue.value = queue.value.sublist(1);
        final result = job.kind == AudioDownloadKind.ayahs
            ? await _runAyahJob(job)
            : await _runMujawwadJob(job);
        _runningJob = null;
        current.value = null;
        lastResult.value = result;
      }
    } finally {
      _runningJob = null;
      current.value = null;
      _running = false;
    }
  }

  Future<bool> _withRetries(Future<bool> Function() attempt) async {
    for (int i = 1; i <= maxAttempts; i++) {
      if (_cancelCurrent) return false;
      bool ok = false;
      try {
        ok = await attempt();
      } catch (_) {
        ok = false;
      }
      if (ok) return true;
      if (i < maxAttempts && !_cancelCurrent) {
        await Future<void>.delayed(retryDelay * i);
      }
    }
    return false;
  }

  Future<AudioDownloadResult> _runAyahJob(AudioDownloadJob job) async {
    final audio = QuranAudioService();
    final globals = <int>[];
    for (final s in job.surahNumbers) {
      final surah = QuranData.allSurahs[(s - 1).clamp(0, 113)];
      final base = Quran15LinesService.getGlobalAyahNumber(surah.number, 1);
      for (int i = 0; i < surah.numberOfAyahs; i++) {
        globals.add(base + i);
      }
    }
    Set<int> cached = const {};
    try {
      cached = await cachedAyahs(job.reciter);
    } catch (_) {}
    final pending = globals.where((g) => !cached.contains(g)).toList();
    int done = globals.length - pending.length;
    int failed = 0;
    int succeeded = 0;

    void publish() {
      current.value = AudioDownloadProgress(
        job: job,
        done: done,
        total: globals.length,
        failed: failed,
      );
    }

    publish();
    int next = 0;
    Future<void> worker() async {
      while (!_cancelCurrent) {
        if (next >= pending.length) return;
        final g = pending[next++];
        final ok = await _withRetries(
          () => ayahDownloader(
            job.reciter,
            g,
            audio.buildAyahUrlForReciter(job.reciter, g),
          ),
        );
        if (_cancelCurrent && !ok) return;
        if (ok) {
          succeeded++;
          done++;
        } else {
          failed++;
        }
        publish();
      }
    }

    await Future.wait(
      List.generate(
        pending.isEmpty ? 0 : maxParallel.clamp(1, pending.length),
        (_) => worker(),
      ),
    );

    return AudioDownloadResult(
      seq: ++_resultSeq,
      job: job,
      succeeded: succeeded,
      failed: failed,
      cancelled: _cancelCurrent,
    );
  }

  Future<AudioDownloadResult> _runMujawwadJob(AudioDownloadJob job) async {
    final surah = job.surahNumbers.first;
    current.value = AudioDownloadProgress(job: job, done: 0, total: 0, failed: 0);
    final ok = await _withRetries(
      () => mujawwadDownloader(
        surah,
        onProgress: (received, total) {
          current.value = AudioDownloadProgress(
            job: job,
            done: received,
            total: total,
            failed: 0,
          );
        },
        isCancelled: () => _cancelCurrent,
      ),
    );
    return AudioDownloadResult(
      seq: ++_resultSeq,
      job: job,
      succeeded: ok ? 1 : 0,
      failed: ok || _cancelCurrent ? 0 : 1,
      cancelled: _cancelCurrent,
    );
  }

  @visibleForTesting
  void resetForTests() {
    queue.value = const [];
    current.value = null;
    lastResult.value = null;
    _cancelCurrent = false;
    _running = false;
    _runningJob = null;
    ayahDownloader = AudioCacheHelper.downloadAyahToCache;
    cachedAyahs = AudioCacheHelper.getCachedAyahSet;
    mujawwadDownloader = QuranAudioService().downloadSurahMujawwad;
    retryDelay = const Duration(seconds: 2);
  }
}
