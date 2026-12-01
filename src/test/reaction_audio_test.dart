import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:chesspals/src/model/bot/animal_sound.dart';
import 'package:chesspals/src/service/animal_motion_preference.dart';
import 'package:chesspals/src/service/reaction_audio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockAudioPlayer extends Mock implements AudioPlayer {}

MockAudioPlayer mockPlayer() {
  final player = MockAudioPlayer();
  when(() => player.stop()).thenAnswer((_) async {});
  when(() => player.setReleaseMode(any())).thenAnswer((_) async {});
  when(() => player.setSource(any())).thenAnswer((_) async {});
  when(() => player.setVolume(any())).thenAnswer((_) async {});
  when(() => player.resume()).thenAnswer((_) async {});
  when(() => player.dispose()).thenAnswer((_) async {});
  return player;
}

void main() {
  setUpAll(() {
    registerFallbackValue(AssetSource('unused.wav'));
    registerFallbackValue(ReleaseMode.stop);
  });

  late MockAudioPlayer player;
  late ReactionAudio audio;

  setUp(() {
    player = mockPlayer();
    audio = AnimalReactionAudio(animalId: 'tiger', player: player);
  });

  tearDown(() async {
    await audio.dispose();
  });

  test('plays the per-animal asset with volume and no looping', () async {
    await audio.play(AnimalSound.furious, volume: 0.35);

    verifyInOrder([
      () => player.stop(),
      () => player.setReleaseMode(ReleaseMode.stop),
      () => player.setSource(any(
            that: isA<AssetSource>().having(
              (source) => source.path,
              'path',
              'animal_reactions/tiger_furious.wav',
            ),
          )),
      () => player.setVolume(0.35),
      () => player.resume(),
    ]);
  });

  for (final animal in [
    'bee',
    'butterfly',
    'hummingbird',
    'rabbit',
    'kangaroo',
    'deer',
    'giraffe',
    'tiger',
  ]) {
    test('maps every $animal cue to a production asset', () async {
      await audio.dispose();
      player = mockPlayer();
      audio = AnimalReactionAudio(animalId: animal, player: player);
      for (final sound in AnimalSound.values) {
        await audio.play(sound, volume: 0.2);
      }

      final sources = verify(() => player.setSource(captureAny())).captured;
      expect(
        sources.cast<AssetSource>().map((source) => source.path),
        AnimalSound.values.map(
          (sound) => 'animal_reactions/${animal}_${sound.name}.wav',
        ),
      );
      verify(() => player.resume()).called(AnimalSound.values.length);
    });
  }

  test('only the latest request survives blocked preparation', () async {
    final preparing = Completer<void>();
    final prepared = Completer<void>();
    when(() => player.setSource(any())).thenAnswer((invocation) async {
      final source = invocation.positionalArguments.single as AssetSource;
      if (source.path.endsWith('_surprise.wav')) {
        preparing.complete();
        await prepared.future;
      }
    });

    final first = audio.play(AnimalSound.surprise, volume: 0.1);
    await preparing.future;
    final superseded = [
      for (var i = 0; i < 30; i++) audio.play(AnimalSound.happy, volume: 0.2),
    ];
    final latest = audio.play(AnimalSound.encourage, volume: 0.4);
    await Future<void>.delayed(Duration.zero);
    verifyNever(() => player.resume());

    prepared.complete();
    await Future.wait([first, ...superseded, latest]);
    expect(
      verify(() => player.setSource(captureAny()))
          .captured
          .cast<AssetSource>()
          .map((source) => source.path),
      [
        'animal_reactions/tiger_surprise.wav',
        'animal_reactions/tiger_encourage.wav',
      ],
    );
    verify(() => player.resume()).called(1);
    verify(() => player.setVolume(0.4)).called(1);
    verifyNever(() => player.setVolume(0.1));
    verifyNever(() => player.setVolume(0.2));
  });

  test('stop/mute silences promptly and cancels preparing and pending cues',
      () async {
    final preparing = Completer<void>();
    final prepared = Completer<void>();
    when(() => player.setSource(any())).thenAnswer((_) {
      if (!preparing.isCompleted) preparing.complete();
      return prepared.future;
    });

    final first = audio.play(AnimalSound.surprise, volume: 0.3);
    await preparing.future;
    clearInteractions(player);
    final pending = audio.play(AnimalSound.happy, volume: 0.4);
    await audio.stop();
    verify(() => player.stop()).called(1);

    prepared.complete();
    await Future.wait([first, pending]);
    await Future<void>.delayed(Duration.zero);
    verifyNever(() => player.resume());
    verifyNever(() => player.setVolume(any()));

    await audio.play(AnimalSound.encourage, volume: 0.2);
    verify(() => player.resume()).called(1);
    verify(() => player.setVolume(0.2)).called(1);
  });

  test('dispose waits for preparation without using a disposed player',
      () async {
    final preparing = Completer<void>();
    final prepared = Completer<void>();
    when(() => player.setSource(any())).thenAnswer((_) {
      preparing.complete();
      return prepared.future;
    });

    final playing = audio.play(AnimalSound.happy, volume: 0.3);
    await preparing.future;
    clearInteractions(player);
    final disposing = audio.dispose();
    await Future<void>.delayed(Duration.zero);
    verify(() => player.stop()).called(1);
    verifyNever(() => player.dispose());

    prepared.complete();
    await Future.wait([playing, disposing]);
    verify(() => player.dispose()).called(1);
    verifyNever(() => player.resume());
    verifyNever(() => player.setVolume(any()));

    clearInteractions(player);
    await audio.play(AnimalSound.furious, volume: 1);
    await audio.stop();
    await audio.dispose();
    verifyZeroInteractions(player);
  });

  test('reuses the loaded source and configures release mode once', () async {
    await audio.play(AnimalSound.happy, volume: 0.1);
    await audio.play(AnimalSound.happy, volume: 0.2);

    verify(() => player.setSource(any())).called(1);
    verify(() => player.setReleaseMode(ReleaseMode.stop)).called(1);
    verify(() => player.stop()).called(2);
    verify(() => player.resume()).called(2);
  });

  test('stop while volume is being applied prevents resume', () async {
    final settingVolume = Completer<void>();
    final volumeApplied = Completer<void>();
    when(() => player.setVolume(any())).thenAnswer((_) {
      settingVolume.complete();
      return volumeApplied.future;
    });

    final playing = audio.play(AnimalSound.happy, volume: 0.3);
    await settingVolume.future;
    await audio.stop();
    volumeApplied.complete();
    await playing;
    await Future<void>.delayed(Duration.zero);
    verifyNever(() => player.resume());
  });

  test('a newer cue waits for a canceled resume and its final stop', () async {
    final resuming = Completer<void>();
    final resumed = Completer<void>();
    var resumeCalls = 0;
    when(() => player.resume()).thenAnswer((_) async {
      if (++resumeCalls == 1) {
        resuming.complete();
        await resumed.future;
      }
    });

    final first = audio.play(AnimalSound.happy, volume: 0.3);
    await resuming.future;
    await audio.stop();
    clearInteractions(player);
    final latest = audio.play(AnimalSound.encourage, volume: 0.2);
    await Future<void>.delayed(Duration.zero);
    verifyNever(() => player.setSource(any()));
    clearInteractions(player);

    resumed.complete();
    await Future.wait([first, latest]);
    verifyInOrder([
      () => player.stop(),
      () => player.setSource(any(
            that: isA<AssetSource>().having(
              (source) => source.path,
              'path',
              'animal_reactions/tiger_encourage.wav',
            ),
          )),
      () => player.setVolume(0.2),
      () => player.resume(),
    ]);
  });

  for (final stage in ['stop', 'release mode', 'source', 'volume', 'resume']) {
    test('$stage errors are swallowed and a future cue can succeed', () async {
      var fail = true;
      Future<void> operation() async {
        if (fail) throw StateError('platform failure');
      }

      switch (stage) {
        case 'stop':
          when(() => player.stop()).thenAnswer((_) => operation());
        case 'release mode':
          when(() => player.setReleaseMode(any()))
              .thenAnswer((_) => operation());
        case 'source':
          when(() => player.setSource(any())).thenAnswer((_) => operation());
        case 'volume':
          when(() => player.setVolume(any())).thenAnswer((_) => operation());
        case 'resume':
          when(() => player.resume()).thenAnswer((_) => operation());
      }

      await expectLater(
        audio.play(AnimalSound.happy, volume: 0.3),
        completes,
      );
      fail = false;
      clearInteractions(player);
      await audio.play(AnimalSound.happy, volume: 0.2);
      verify(() => player.setSource(any())).called(1);
      verify(() => player.setVolume(0.2)).called(1);
      verify(() => player.resume()).called(1);
    });
  }

  test('synchronous errors and teardown errors never escape', () async {
    when(() => player.setSource(any())).thenThrow(StateError('missing asset'));
    await expectLater(audio.play(AnimalSound.happy, volume: 0.3), completes);
    when(() => player.setSource(any())).thenAnswer((_) async {});
    await audio.play(AnimalSound.happy, volume: 0.3);
    verify(() => player.resume()).called(1);

    when(() => player.stop()).thenThrow(StateError('stop failed'));
    when(() => player.dispose()).thenThrow(StateError('dispose failed'));
    await expectLater(audio.stop(), completes);
    await expectLater(audio.dispose(), completes);
    await expectLater(audio.dispose(), completes);
    verify(() => player.dispose()).called(1);
  });

  test('concurrent disposal shares one teardown', () async {
    final disposed = Completer<void>();
    when(() => player.dispose()).thenAnswer((_) => disposed.future);
    final first = audio.dispose();
    final second = audio.dispose();
    expect(identical(first, second), isTrue);
    await Future<void>.delayed(Duration.zero);
    verify(() => player.dispose()).called(1);
    disposed.complete();
    await Future.wait([first, second]);
    await audio.dispose();
    verifyNever(() => player.dispose());
  });

  test('lazy unused audio never needs a platform player', () async {
    final unused = AnimalReactionAudio(animalId: 'bee');
    await unused.stop();
    await unused.dispose();
    await unused.play(AnimalSound.happy, volume: 0.3);
    await unused.dispose();
  });

  testWidgets('expired preparation never plays late, but can be retried',
      (tester) async {
    final player = mockPlayer();
    final audio = AnimalReactionAudio(animalId: 'tiger', player: player);
    final prepared = Completer<void>();
    when(() => player.setSource(any())).thenAnswer((_) => prepared.future);
    var completed = false;
    final playing = audio.play(AnimalSound.happy, volume: 0.3)
      ..then((_) => completed = true);
    await tester.pump();
    verify(() => player.setSource(any())).called(1);
    await tester.pump(const Duration(seconds: 4));
    expect(completed, isTrue);
    verifyNever(() => player.resume());

    prepared.complete();
    await tester.pump();
    await playing;
    verifyNever(() => player.resume());
    final retry = audio.play(AnimalSound.encourage, volume: 0.2);
    await tester.pump();
    await retry;
    verify(() => player.resume()).called(1);
    final disposing = audio.dispose();
    await tester.pump();
    await disposing;
  });

  testWidgets('bounded disposal defers cleanup until loading really settles',
      (tester) async {
    final player = mockPlayer();
    final audio = AnimalReactionAudio(animalId: 'tiger', player: player);
    final prepared = Completer<void>();
    when(() => player.setSource(any())).thenAnswer((_) => prepared.future);
    final playing = audio.play(AnimalSound.happy, volume: 0.3);
    await tester.pump();
    var completed = false;
    final disposing = audio.dispose()..then((_) => completed = true);
    await tester.pump(const Duration(seconds: 4));
    expect(completed, isTrue);
    verifyNever(() => player.dispose());
    verifyNever(() => player.resume());

    prepared.complete();
    await tester.pump();
    await Future.wait([playing, disposing]);
    verify(() => player.dispose()).called(1);
    verifyNever(() => player.resume());
    clearInteractions(player);
    await audio.play(AnimalSound.furious, volume: 1);
    await audio.stop();
    await audio.dispose();
    verifyZeroInteractions(player);
  });

  testWidgets('a late preparation error after disposal is still handled',
      (tester) async {
    final player = mockPlayer();
    final audio = AnimalReactionAudio(animalId: 'tiger', player: player);
    final prepared = Completer<void>();
    when(() => player.setSource(any())).thenAnswer((_) => prepared.future);
    final playing = audio.play(AnimalSound.happy, volume: 0.3);
    await tester.pump();
    final disposing = audio.dispose();
    await tester.pump(const Duration(seconds: 4));
    prepared.completeError(StateError('late load failure'));
    await tester.pump();
    await Future.wait([playing, disposing]);
    verify(() => player.dispose()).called(1);
    verifyNever(() => player.resume());
  });

  test('native motion preference leaves MediaQuery as the caller fallback', () {
    final preference = AnimalMotionPreference();
    expect(preference.value, isFalse);
    preference.dispose();
  });

  test('clamps volume and treats non-finite values as silence', () async {
    for (final volume in [
      0.35,
      -1.0,
      2.0,
      double.nan,
      double.infinity,
      double.negativeInfinity
    ]) {
      await audio.play(AnimalSound.happy, volume: volume);
    }

    expect(
      verify(() => player.setVolume(captureAny())).captured,
      [0.35, 0.0, 1.0, 0.0, 0.0, 0.0],
    );
  });
}
