import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// What the system media controls should show.
class MediaSessionState {
  final String title;
  final String subtitle;
  final bool isPlaying;
  final bool canSkip;

  const MediaSessionState({
    required this.title,
    required this.subtitle,
    required this.isPlaying,
    required this.canSkip,
  });

  Map<String, Object> toMap() => {
        'title': title,
        'subtitle': subtitle,
        'isPlaying': isPlaying,
        'canSkip': canSkip,
      };

  @override
  bool operator ==(Object other) =>
      other is MediaSessionState &&
      other.title == title &&
      other.subtitle == subtitle &&
      other.isPlaying == isPlaying &&
      other.canSkip == canSkip;

  @override
  int get hashCode => Object.hash(title, subtitle, isPlaying, canSkip);
}

/// Mirrors recitation onto Android's media session: a playback notification
/// with lock-screen and headset controls, backed by a foreground service so
/// recitation keeps going with the screen off. Controls pressed there come
/// back as commands ("playPause", "next", "stop", …).
class MediaSessionBridge {
  MediaSessionBridge._();

  static const MethodChannel _channel =
      MethodChannel('com.sakeenah.sakeenah/media');

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Listenable? _changes;
  static MediaSessionState? Function()? _describe;
  static bool _syncScheduled = false;
  static MediaSessionState? _lastSent;
  static bool _active = false;

  /// Starts mirroring. [describe] returns null when nothing is loaded.
  static void attach({
    required Listenable changes,
    required MediaSessionState? Function() describe,
    required Future<void> Function(String command) onCommand,
  }) {
    if (!isSupported) return;
    _changes?.removeListener(_schedule);
    _changes = changes..addListener(_schedule);
    _describe = describe;
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'onMediaCommand') return null;
      final args = call.arguments;
      final command = args is Map ? args['command'] : null;
      if (command is String && command.isNotEmpty) {
        await onCommand(command).catchError((Object _) {});
      }
      return null;
    });
  }

  /// Several notifiers change together (e.g. stop() clears them all); they
  /// are sent as one update. The player's brief stop between two ayahs does
  /// not change the described state, so it sends nothing.
  static void _schedule() {
    if (_syncScheduled) return;
    _syncScheduled = true;
    scheduleMicrotask(() {
      _syncScheduled = false;
      _sync();
    });
  }

  static Future<void> _sync() async {
    // The state is read and the call is sent before any await, so updates
    // reach the platform in order.
    final state = _describe?.call();
    try {
      if (state == null) {
        if (!_active) return;
        _active = false;
        _lastSent = null;
        await _channel.invokeMethod<bool>('stopPlayback');
        return;
      }
      if (_active && state == _lastSent) return;
      _active = true;
      _lastSent = state;
      await _channel.invokeMethod<bool>('updatePlayback', state.toMap());
    } on MissingPluginException {
      // Headless tests.
    } catch (e) {
      debugPrint('Media session sync failed: $e');
    }
  }

  @visibleForTesting
  static void resetForTests() {
    _syncScheduled = false;
    _changes?.removeListener(_schedule);
    _changes = null;
    _describe = null;
    _lastSent = null;
    _active = false;
  }
}
