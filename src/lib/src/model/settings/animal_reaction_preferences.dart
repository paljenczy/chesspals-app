import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Gameplay opponent-animal preferences; OS reduced motion is applied by callers.
@immutable
class AnimalReactionPreferences {
  const AnimalReactionPreferences({
    this.soundEnabled = false,
    this.volume = 0.35,
    this.reduceMotion = false,
  });

  final bool soundEnabled;
  final double volume;
  final bool reduceMotion;

  AnimalReactionPreferences copyWith({
    bool? soundEnabled,
    double? volume,
    bool? reduceMotion,
  }) =>
      AnimalReactionPreferences(
        soundEnabled: soundEnabled ?? this.soundEnabled,
        volume: volume ?? this.volume,
        reduceMotion: reduceMotion ?? this.reduceMotion,
      );

  @override
  bool operator ==(Object other) =>
      other is AnimalReactionPreferences &&
      soundEnabled == other.soundEnabled &&
      volume == other.volume &&
      reduceMotion == other.reduceMotion;

  @override
  int get hashCode => Object.hash(soundEnabled, volume, reduceMotion);
}

/// Override the external storage loader in tests, not the preferences notifier.
final animalReactionPreferencesStorageProvider =
    Provider<Future<SharedPreferences> Function()>(
  (ref) => SharedPreferences.getInstance,
);

final animalReactionPreferencesProvider = NotifierProvider<
    AnimalReactionPreferencesNotifier, AnimalReactionPreferences>(
  AnimalReactionPreferencesNotifier.new,
);

class AnimalReactionPreferencesNotifier
    extends Notifier<AnimalReactionPreferences> {
  late _PreferenceSession _session;

  @override
  AnimalReactionPreferences build() {
    // A session owns pending I/O independently of provider lifetime. Accepted
    // edits can finish saving after disposal without accessing a disposed ref.
    late final _PreferenceSession session;
    session = _PreferenceSession(
      ref.read(animalReactionPreferencesStorageProvider),
      () {
        if (ref.mounted && identical(_session, session)) {
          state = session.current;
        }
      },
    );
    _session = session;
    return session.current;
  }

  Future<void> setSoundEnabled(bool enabled) {
    _session.soundEdited = true;
    return _session.update(_session.current.copyWith(soundEnabled: enabled));
  }

  /// Finite values are clamped to [0, 1]; NaN/infinities leave volume unchanged.
  Future<void> setVolume(double volume) {
    if (!volume.isFinite) return Future<void>.value();
    _session.volumeEdited = true;
    return _session.update(
      _session.current.copyWith(volume: volume.clamp(0.0, 1.0).toDouble()),
    );
  }

  Future<void> setReduceMotion(bool enabled) {
    _session.motionEdited = true;
    return _session.update(_session.current.copyWith(reduceMotion: enabled));
  }
}

const _storageKey = 'animal_reaction_preferences';

class _PreferenceSession {
  _PreferenceSession(this.loadStorage, this.publish) {
    ready = _restore();
  }

  final Future<SharedPreferences> Function() loadStorage;
  final VoidCallback publish;
  late final Future<void> ready;
  Future<void> _writes = Future<void>.value();
  SharedPreferences? _storage;
  AnimalReactionPreferences current = const AnimalReactionPreferences();
  bool soundEdited = false;
  bool volumeEdited = false;
  bool motionEdited = false;

  Future<void> _restore() async {
    try {
      _storage = await loadStorage();
      // Untyped get avoids casts throwing for corrupt/older stored values.
      final raw = _storage!.get(_storageKey);
      if (raw is! String) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      final sound = decoded['soundEnabled'];
      final volume = decoded['volume'];
      final motion = decoded['reduceMotion'];
      current = current.copyWith(
        soundEnabled: !soundEdited && sound is bool ? sound : null,
        volume: !volumeEdited && volume is num && volume.isFinite
            ? volume.clamp(0.0, 1.0).toDouble()
            : null,
        reduceMotion: !motionEdited && motion is bool ? motion : null,
      );
      publish();
    } catch (_) {
      // Missing platform storage/corrupt data must never break gameplay or
      // produce an unhandled asynchronous initialization exception.
    }
  }

  Future<void> update(AnimalReactionPreferences next) {
    current = next;
    publish();
    _writes = _writes.then((_) async {
      try {
        await ready;
        // Retry acquiring storage on later edits after initialization failure.
        final storage = _storage ??= await loadStorage();
        // Read the latest merged state only once this write reaches the front.
        // One JSON snapshot prevents partial multi-key preference updates.
        await storage.setString(
          _storageKey,
          jsonEncode({
            'soundEnabled': current.soundEnabled,
            'volume': current.volume,
            'reduceMotion': current.reduceMotion,
          }),
        );
      } catch (_) {
        // Keep the user's in-memory choice; a subsequent edit retries saving.
        // SharedPreferences may also return false: it has the same policy.
      }
    });
    return _writes;
  }
}
