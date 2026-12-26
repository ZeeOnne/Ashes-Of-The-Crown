import 'package:ashes_of_the_crown/core/theme/app_colors.dart';
import 'package:ashes_of_the_crown/core/theme/app_theme.dart';
import 'package:ashes_of_the_crown/features/game/presentation/widgets/building_visuals.dart';
import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    Size size = const Size(800, 600),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.dark(),
        home: child,
      ),
    );
    await tester.pumpAndSettle();
  }

  group('buildingIcon', () {
    test('returns the catalog icon for every building type', () {
      expect(buildingIcon(BuildingType.farm), Icons.grass_rounded);
      expect(buildingIcon(BuildingType.lumberCamp), Icons.park_rounded);
      expect(buildingIcon(BuildingType.ironMine), Icons.construction_rounded);
      expect(buildingIcon(BuildingType.quarry), Icons.terrain_rounded);
      expect(buildingIcon(BuildingType.market), Icons.storefront_rounded);
      expect(buildingIcon(BuildingType.port), Icons.anchor_rounded);
      expect(buildingIcon(BuildingType.fortress), Icons.shield_rounded);
      expect(buildingIcon(BuildingType.university), Icons.school_rounded);
    });
  });

  group('roleColor', () {
    test('returns the accent colour for every building role', () {
      expect(roleColor(BuildingRole.production), AppColors.sage);
      expect(roleColor(BuildingRole.commerce), AppColors.gold);
      expect(roleColor(BuildingRole.defence), AppColors.emberBright);
      expect(roleColor(BuildingRole.research), AppColors.steel);
    });
  });

  group('BuildingIconBadge', () {
    testWidgets('renders the framed role icon for every building type', (
      tester,
    ) async {
      for (final type in BuildingType.values) {
        await pump(tester, BuildingIconBadge(type: type));
        expect(find.byIcon(buildingIcon(type)), findsOneWidget);
      }
    });
  });

  group('LevelPips', () {
    testWidgets('renders one pip per level up to maxLevel', (tester) async {
      await pump(tester, const LevelPips(level: 2, maxLevel: 3));

      final pips = tester.widgetList<Container>(find.byType(Container));
      expect(pips, hasLength(3));
    });

    testWidgets('fills exactly level pips and exposes a semantics label', (
      tester,
    ) async {
      await pump(tester, const LevelPips(level: 2, maxLevel: 3));

      expect(find.bySemanticsLabel('Level 2 of 3'), findsOneWidget);

      final pips = tester.widgetList<Container>(find.byType(Container));
      final filled = pips.where((Container pip) {
        final decoration = pip.decoration as BoxDecoration;
        return decoration.color == AppColors.gold;
      }).toList();
      expect(filled, hasLength(2));
    });

    testWidgets('fills every pip at maximum level', (tester) async {
      await pump(tester, const LevelPips(level: 3, maxLevel: 3));

      expect(find.bySemanticsLabel('Level 3 of 3'), findsOneWidget);

      final pips = tester.widgetList<Container>(find.byType(Container));
      final filled = pips.where((Container pip) {
        final decoration = pip.decoration as BoxDecoration;
        return decoration.color == AppColors.gold;
      }).toList();
      expect(filled, hasLength(3));
    });

    testWidgets('fills no pips at level 0', (tester) async {
      await pump(tester, const LevelPips(level: 0, maxLevel: 3));

      final pips = tester.widgetList<Container>(find.byType(Container));
      final filled = pips.where((Container pip) {
        final decoration = pip.decoration as BoxDecoration;
        return decoration.color == AppColors.gold;
      }).toList();
      expect(filled, isEmpty);
    });
  });
}
