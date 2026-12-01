import 'package:chesspals/l10n/app_localizations.dart';
import 'package:chesspals/src/model/settings/animal_reaction_preferences.dart';
import 'package:chesspals/src/view/settings/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final code in ['en', 'hu']) {
    testWidgets('$code settings controls are localized and update preferences',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      // Verify the actual mobile width, including the surrounding settings.
      await tester.binding.setSurfaceSize(const Size(390, 1100));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final semantics = tester.ensureSemantics();
      try {
        await tester.pumpWidget(ProviderScope(
          child: MaterialApp(
            locale: Locale(code),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const SettingsScreen(),
          ),
        ));
        await tester.pumpAndSettle();
        final context = tester.element(find.byType(SettingsScreen));
        final l = AppLocalizations.of(context);
        final container = ProviderScope.containerOf(context);
        expect(
            find.text(code == 'en' ? 'Animal reactions' : 'Állatok reakciói'),
            findsOneWidget);
        expect(find.byType(SwitchListTile), findsNWidgets(2));
        expect(tester.widget<Slider>(find.byType(Slider)).onChanged, isNull);
        expect(container.read(animalReactionPreferencesProvider).soundEnabled,
            false);
        final sound = find.byType(SwitchListTile).first;
        expect(tester.getSize(sound).height, greaterThanOrEqualTo(48));
        await tester.tap(sound);
        await tester.pumpAndSettle();
        expect(container.read(animalReactionPreferencesProvider).soundEnabled,
            true);
        expect(tester.widget<Slider>(find.byType(Slider)).onChanged, isNotNull);
        expect(
            find.bySemanticsLabel(RegExp(code == 'en' ? 'Volume' : 'Hangerő')),
            findsWidgets);
        final slider = find.byType(Slider);
        await tester.tapAt(tester.getTopLeft(slider) + const Offset(100, 24));
        await tester.pumpAndSettle();
        final volume = container.read(animalReactionPreferencesProvider).volume;
        expect(volume, isNot(0.35));
        await tester.tap(find.byType(SwitchListTile).last);
        await tester.pumpAndSettle();
        expect(container.read(animalReactionPreferencesProvider).reduceMotion,
            true);
        await tester.tap(sound);
        await tester.pumpAndSettle();
        expect(tester.widget<Slider>(slider).onChanged, isNull);
        expect(
            container.read(animalReactionPreferencesProvider).volume, volume);
        expect(find.text(l.settingsLanguage), findsOneWidget);
        expect(find.text(l.settingsBoardTheme), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    });
  }
}
