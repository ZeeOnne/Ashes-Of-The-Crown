import 'package:ashes_of_the_crown/app/app.dart';
import 'package:ashes_of_the_crown/core/theme/app_colors.dart';
import 'package:ashes_of_the_crown/core/theme/app_theme.dart';
import 'package:ashes_of_the_crown/features/main_menu/presentation/main_menu_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AshesOfTheCrownApp', () {
    testWidgets('is locked to English and the dark medieval theme', (
      tester,
    ) async {
      await tester.pumpWidget(const AshesOfTheCrownApp());

      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app.locale, const Locale('en'));
      expect(app.supportedLocales, const [Locale('en')]);
      expect(app.themeMode, ThemeMode.dark);
      expect(app.debugShowCheckedModeBanner, isFalse);
      expect(app.home, isA<MainMenuPage>());

      final context = tester.element(find.byType(MainMenuPage));
      expect(Localizations.localeOf(context), const Locale('en'));

      final theme = Theme.of(context);
      expect(theme.brightness, Brightness.dark);
      expect(theme.scaffoldBackgroundColor, AppColors.abyss);
      expect(theme.colorScheme.primary, AppColors.gold);
      expect(theme.textTheme.displayLarge?.fontFamily, 'Cinzel');
      expect(theme.textTheme.bodyMedium?.fontFamily, 'EB Garamond');
    });

    test('theme factory always returns a dark theme', () {
      final theme = AppTheme.dark();
      expect(theme.brightness, Brightness.dark);
      expect(theme.useMaterial3, isTrue);
    });
  });
}
