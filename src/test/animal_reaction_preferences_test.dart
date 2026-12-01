import 'dart:async';
import 'dart:convert';

import 'package:chesspals/src/model/settings/animal_reaction_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockPreferences extends Mock implements SharedPreferences {}

const _key = 'animal_reaction_preferences';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ProviderContainer containerFor(Future<SharedPreferences> Function() load) {
    final container = ProviderContainer(overrides: [
      animalReactionPreferencesStorageProvider.overrideWithValue(load),
    ]);
    addTearDown(container.dispose);
    return container;
  }

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('synchronous safe defaults and immutable copyWith', () async {
    SharedPreferences.setMockInitialValues({});
    final container = containerFor(SharedPreferences.getInstance);
    final initial = container.read(animalReactionPreferencesProvider);
    expect(initial, const AnimalReactionPreferences());
    expect(initial.soundEnabled, isFalse);
    expect(initial.volume, 0.35);
    expect(initial.reduceMotion, isFalse);
    expect(
        initial.copyWith(soundEnabled: true, volume: 0.8, reduceMotion: true),
        const AnimalReactionPreferences(
            soundEnabled: true, volume: 0.8, reduceMotion: true));
    expect(initial.soundEnabled, isFalse);
    await settle();
  });

  test('each setter updates immediately and restores in a fresh container',
      () async {
    SharedPreferences.setMockInitialValues({});
    final container = containerFor(SharedPreferences.getInstance);
    final notifier = container.read(animalReactionPreferencesProvider.notifier);
    final sound = notifier.setSoundEnabled(true);
    expect(
        container.read(animalReactionPreferencesProvider).soundEnabled, isTrue);
    await sound;
    await notifier.setVolume(0.7);
    expect(container.read(animalReactionPreferencesProvider).volume, 0.7);
    await notifier.setReduceMotion(true);
    expect(
        container.read(animalReactionPreferencesProvider).reduceMotion, isTrue);

    final restored = containerFor(SharedPreferences.getInstance);
    restored.read(animalReactionPreferencesProvider);
    await settle();
    expect(
        restored.read(animalReactionPreferencesProvider),
        const AnimalReactionPreferences(
            soundEnabled: true, volume: 0.7, reduceMotion: true));
    await notifier.setSoundEnabled(false);
    await notifier.setReduceMotion(false);
    final prefs = await SharedPreferences.getInstance();
    final saved = jsonDecode(prefs.getString(_key)!) as Map<String, dynamic>;
    expect(saved['soundEnabled'], false);
    expect(saved['reduceMotion'], false);
    expect(saved['volume'], 0.7);
  });

  test('volume clamps finite values and ignores non-finite setter values',
      () async {
    SharedPreferences.setMockInitialValues({});
    final container = containerFor(SharedPreferences.getInstance);
    final notifier = container.read(animalReactionPreferencesProvider.notifier);
    await notifier.setVolume(-3);
    expect(container.read(animalReactionPreferencesProvider).volume, 0);
    await notifier.setVolume(3);
    expect(container.read(animalReactionPreferencesProvider).volume, 1);
    await notifier.setVolume(0.42);
    for (final invalid in [
      double.nan,
      double.infinity,
      double.negativeInfinity
    ]) {
      await notifier.setVolume(invalid);
      expect(container.read(animalReactionPreferencesProvider).volume, 0.42);
    }
  });

  for (final entry in <String, double>{
    '-2': 0,
    '4': 1,
    '0.65': 0.65,
    '1e999': 0.35,
    '"loud"': 0.35,
    'true': 0.35,
    'null': 0.35,
  }.entries) {
    test('validates stored volume ${entry.key} and invalid boolean types',
        () async {
      SharedPreferences.setMockInitialValues({
        _key: '{"soundEnabled":"true","volume":${entry.key},"reduceMotion":1}',
      });
      final container = containerFor(SharedPreferences.getInstance);
      container.read(animalReactionPreferencesProvider);
      await settle();
      expect(container.read(animalReactionPreferencesProvider),
          AnimalReactionPreferences(volume: entry.value));
    });
  }

  for (final invalid in <Object>[true, 42, 'broken json', '[]', 'null']) {
    test('ignores malformed stored snapshot $invalid', () async {
      SharedPreferences.setMockInitialValues({_key: invalid});
      final container = containerFor(SharedPreferences.getInstance);
      container.read(animalReactionPreferencesProvider);
      await settle();
      expect(container.read(animalReactionPreferencesProvider),
          const AnimalReactionPreferences());
    });
  }

  test('late initialization preserves edits, including explicit default values',
      () async {
    SharedPreferences.setMockInitialValues({
      _key: '{"soundEnabled":true,"volume":0.8,"reduceMotion":true}',
    });
    final load = Completer<SharedPreferences>();
    final container = containerFor(() => load.future);
    final notifier = container.read(animalReactionPreferencesProvider.notifier);
    final sound = notifier.setSoundEnabled(false);
    final motion = notifier.setReduceMotion(false);
    load.complete(await SharedPreferences.getInstance());
    await Future.wait([sound, motion]);
    expect(container.read(animalReactionPreferencesProvider),
        const AnimalReactionPreferences(volume: 0.8));
    final restored = containerFor(SharedPreferences.getInstance);
    restored.read(animalReactionPreferencesProvider);
    await settle();
    expect(restored.read(animalReactionPreferencesProvider),
        const AnimalReactionPreferences(volume: 0.8));
  });

  test('late initialization cannot replace edited volume', () async {
    SharedPreferences.setMockInitialValues({
      _key: '{"soundEnabled":true,"volume":0.8,"reduceMotion":true}',
    });
    final load = Completer<SharedPreferences>();
    final container = containerFor(() => load.future);
    final notifier = container.read(animalReactionPreferencesProvider.notifier);
    final write = notifier.setVolume(0.2);
    load.complete(await SharedPreferences.getInstance());
    await write;
    expect(
        container.read(animalReactionPreferencesProvider),
        const AnimalReactionPreferences(
            soundEnabled: true, volume: 0.2, reduceMotion: true));
  });

  test('rapid edits serialize writes and persist latest state after disposal',
      () async {
    final prefs = _MockPreferences();
    final firstWrite = Completer<bool>();
    final snapshots = <Map<String, dynamic>>[];
    var active = 0;
    when(() => prefs.get(_key)).thenReturn(null);
    when(() => prefs.setString(_key, any())).thenAnswer((call) async {
      active++;
      expect(active, 1);
      snapshots.add(jsonDecode(call.positionalArguments[1] as String)
          as Map<String, dynamic>);
      if (snapshots.length == 1) await firstWrite.future;
      active--;
      return true;
    });
    final container = ProviderContainer(overrides: [
      animalReactionPreferencesStorageProvider
          .overrideWithValue(() async => prefs),
    ]);
    final notifier = container.read(animalReactionPreferencesProvider.notifier);
    final writes = [notifier.setSoundEnabled(true)];
    await settle();
    writes.add(notifier.setVolume(0.9));
    writes.add(notifier.setVolume(0.1));
    writes.add(notifier.setReduceMotion(true));
    writes.add(notifier.setSoundEnabled(false));
    container.dispose();
    firstWrite.complete(true);
    await Future.wait(writes);
    expect(snapshots.last,
        {'soundEnabled': false, 'volume': 0.1, 'reduceMotion': true});
  });

  test('disposal during initialization is safe and accepted edits still save',
      () async {
    SharedPreferences.setMockInitialValues({});
    final load = Completer<SharedPreferences>();
    final container = ProviderContainer(overrides: [
      animalReactionPreferencesStorageProvider
          .overrideWithValue(() => load.future),
    ]);
    final notifier = container.read(animalReactionPreferencesProvider.notifier);
    final write = notifier.setReduceMotion(true);
    container.dispose();
    final prefs = await SharedPreferences.getInstance();
    load.complete(prefs);
    await write;
    expect((jsonDecode(prefs.getString(_key)!) as Map)['reduceMotion'], true);
  });

  test(
      'storage initialization and write failures are contained; later edits retry',
      () async {
    final prefs = _MockPreferences();
    var loads = 0;
    when(() => prefs.get(_key)).thenReturn(null);
    when(() => prefs.setString(_key, any()))
        .thenThrow(StateError('disk unavailable'));
    final container = containerFor(() async {
      if (++loads == 1) throw StateError('storage unavailable');
      return prefs;
    });
    final notifier = container.read(animalReactionPreferencesProvider.notifier);
    await settle();
    await notifier.setSoundEnabled(true);
    expect(
        container.read(animalReactionPreferencesProvider).soundEnabled, true);
    when(() => prefs.setString(_key, any())).thenAnswer((_) async {
      throw StateError('asynchronous write failure');
    });
    await notifier.setVolume(0.5);
    when(() => prefs.setString(_key, any())).thenAnswer((_) async => false);
    await notifier.setVolume(0.6);
    when(() => prefs.setString(_key, any())).thenAnswer((_) async => true);
    await notifier.setReduceMotion(true);
    expect(
        container.read(animalReactionPreferencesProvider),
        const AnimalReactionPreferences(
            soundEnabled: true, volume: 0.6, reduceMotion: true));
    verify(() => prefs.setString(
            _key,
            jsonEncode(
                {'soundEnabled': true, 'volume': 0.6, 'reduceMotion': true})))
        .called(1);
  });
}
