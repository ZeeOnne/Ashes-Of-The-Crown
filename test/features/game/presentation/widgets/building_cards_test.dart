import 'package:ashes_of_the_crown/core/theme/app_theme.dart';
import 'package:ashes_of_the_crown/features/game/application/game_controller.dart';
import 'package:ashes_of_the_crown/features/game/presentation/widgets/building_cards.dart';
import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../game_engine/support/engine_test_helpers.dart';

void main() {
  Future<void> pumpCard(
    WidgetTester tester,
    Widget child, {
    Size size = const Size(900, 700),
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

  group('StandingBuildingCard', () {
    testWidgets('shows a standing building, its level, and effects', (
      tester,
    ) async {
      final state = initialize();
      final settlement = state.settlementById('p0-seat')!;
      final building = settlement.buildingOf(BuildingType.farm)!;
      final definition = BuildingCatalog.byType(BuildingType.farm);
      final assessment = ConstructionRules.assessUpgrade(
        state,
        playerId: 'p0',
        settlementId: 'p0-seat',
        type: BuildingType.farm,
      );
      expect(assessment.isAllowed, isFalse);

      var inspected = false;
      var upgraded = false;
      await pumpCard(
        tester,
        StandingBuildingCard(
          definition: definition,
          building: building,
          assessment: assessment,
          onInspect: () => inspected = true,
          onUpgrade: () => upgraded = true,
        ),
      );

      expect(find.text('Farm'), findsOneWidget);
      expect(find.text('Level 1 of 3'), findsOneWidget);
      expect(find.text('+6 Grain  ·  Upkeep 2 Crown'), findsOneWidget);
      expect(find.byKey(const Key('blocked-upgrade-farm')), findsOneWidget);
      expect(
        find.text('Requires settlement development level 3 (current 2)'),
        findsOneWidget,
      );

      expect(find.bySemanticsLabel('Upgrade'), findsOneWidget);
      await tester.tap(find.byKey(const Key('upgrade-farm')));
      expect(upgraded, isFalse);

      expect(find.bySemanticsLabel('Inspect'), findsOneWidget);
      await tester.tap(find.byKey(const Key('inspect-farm')));
      expect(inspected, isTrue);
    });

    testWidgets('enables the upgrade action when the assessment allows it', (
      tester,
    ) async {
      final state = initialize();
      final developed = ConstructionRules.constructBuilding(
        state,
        playerId: 'p0',
        settlementId: 'p0-seat',
        type: BuildingType.lumberCamp,
      );
      final controller = GameController(developed);
      final settlement = controller.activeDomain.settlements.singleWhere(
        (s) => s.id == 'p0-seat',
      );
      final building = settlement.buildingOf(BuildingType.farm)!;
      final definition = BuildingCatalog.byType(BuildingType.farm);
      final assessment = ConstructionRules.assessUpgrade(
        developed,
        playerId: 'p0',
        settlementId: 'p0-seat',
        type: BuildingType.farm,
      );
      expect(assessment.isAllowed, isTrue);

      var upgraded = false;
      await pumpCard(
        tester,
        StandingBuildingCard(
          definition: definition,
          building: building,
          assessment: assessment,
          onInspect: () {},
          onUpgrade: () => upgraded = true,
        ),
      );

      expect(find.text('Upgrade'), findsOneWidget);
      await tester.tap(find.byKey(const Key('upgrade-farm')));
      expect(upgraded, isTrue);
    });

    testWidgets('displays a maximum-level building as unavailable', (
      tester,
    ) async {
      final state = customState(
        players: [playerState('p0', FactionId.houseValtherion)],
        owners: {RegionId.imperialHeartlands: 'p0'},
        settlements: {
          RegionId.imperialHeartlands: [
            Settlement(
              id: 'p0-seat',
              name: 'Imperial Heartlands Seat',
              regionId: RegionId.imperialHeartlands,
              buildings: [Building(type: BuildingType.farm, level: 3)],
            ),
          ],
        },
      );
      final settlement = state.settlementById('p0-seat')!;
      final building = settlement.buildingOf(BuildingType.farm)!;
      final definition = BuildingCatalog.byType(BuildingType.farm);
      final assessment = ConstructionRules.assessUpgrade(
        state,
        playerId: 'p0',
        settlementId: 'p0-seat',
        type: BuildingType.farm,
      );
      expect(assessment.blockingError, ConstructionError.maximumLevelReached);

      await pumpCard(
        tester,
        StandingBuildingCard(
          definition: definition,
          building: building,
          assessment: assessment,
          onInspect: () {},
          onUpgrade: () {},
        ),
      );

      expect(find.text('Farm'), findsOneWidget);
      expect(find.text('Maximum development level reached'), findsOneWidget);
      expect(find.text('Upgrade'), findsOneWidget);
    });

    testWidgets('builds in compact mode on a narrow window', (tester) async {
      final state = initialize();
      final settlement = state.settlementById('p0-seat')!;
      final building = settlement.buildingOf(BuildingType.farm)!;
      final definition = BuildingCatalog.byType(BuildingType.farm);
      final assessment = ConstructionRules.assessUpgrade(
        state,
        playerId: 'p0',
        settlementId: 'p0-seat',
        type: BuildingType.farm,
      );

      await pumpCard(
        tester,
        StandingBuildingCard(
          definition: definition,
          building: building,
          assessment: assessment,
          onInspect: () {},
          onUpgrade: () {},
        ),
        size: const Size(420, 700),
      );

      expect(find.text('Farm'), findsOneWidget);
      expect(find.byKey(const Key('inspect-farm')), findsOneWidget);
    });
  });

  group('AvailableBuildingCard', () {
    testWidgets('shows an available building, its cost, and effects', (
      tester,
    ) async {
      final state = initialize();
      final definition = BuildingCatalog.byType(BuildingType.lumberCamp);
      final assessment = ConstructionRules.assessConstruction(
        state,
        playerId: 'p0',
        settlementId: 'p0-seat',
        type: BuildingType.lumberCamp,
      );
      expect(assessment.isAllowed, isTrue);

      var inspected = false;
      var constructed = false;
      await pumpCard(
        tester,
        AvailableBuildingCard(
          definition: definition,
          assessment: assessment,
          onInspect: () => inspected = true,
          onConstruct: () => constructed = true,
        ),
      );

      expect(find.text('Lumber Camp'), findsOneWidget);
      expect(find.text('Cost: 20 Crown, 5 Stone'), findsOneWidget);
      expect(find.text('+5 Timber  ·  Upkeep 2 Crown'), findsOneWidget);

      expect(find.bySemanticsLabel('Construct'), findsOneWidget);
      await tester.tap(find.byKey(const Key('construct-lumberCamp')));
      expect(constructed, isTrue);

      await tester.tap(find.byKey(const Key('inspect-lumberCamp')));
      expect(inspected, isTrue);
    });

    testWidgets('disables construction when the player cannot afford it', (
      tester,
    ) async {
      final state = customState(
        players: [
          playerState(
            'p0',
            FactionId.houseValtherion,
            resources: ResourceInventory.zero(),
          ),
        ],
        owners: {RegionId.imperialHeartlands: 'p0'},
        settlements: {
          RegionId.imperialHeartlands: [
            Settlement(
              id: 'p0-seat',
              name: 'Imperial Heartlands Seat',
              regionId: RegionId.imperialHeartlands,
              buildings: [Building(type: BuildingType.farm, level: 1)],
            ),
          ],
        },
      );
      final definition = BuildingCatalog.byType(BuildingType.lumberCamp);
      final assessment = ConstructionRules.assessConstruction(
        state,
        playerId: 'p0',
        settlementId: 'p0-seat',
        type: BuildingType.lumberCamp,
      );
      expect(assessment.isAllowed, isFalse);
      expect(assessment.blockingError, ConstructionError.insufficientResources);

      var constructed = false;
      await pumpCard(
        tester,
        AvailableBuildingCard(
          definition: definition,
          assessment: assessment,
          onInspect: () {},
          onConstruct: () => constructed = true,
        ),
      );

      expect(find.text('Cost: 20 Crown, 5 Stone'), findsOneWidget);
      expect(
        find.text('Not enough resources: short 20 Crown, 5 Stone'),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Construct'), findsOneWidget);
      await tester.tap(find.byKey(const Key('construct-lumberCamp')));
      expect(constructed, isFalse);
    });

    testWidgets('builds in compact mode on a narrow window', (tester) async {
      final state = initialize();
      final definition = BuildingCatalog.byType(BuildingType.market);
      final assessment = ConstructionRules.assessConstruction(
        state,
        playerId: 'p0',
        settlementId: 'p0-seat',
        type: BuildingType.market,
      );

      await pumpCard(
        tester,
        AvailableBuildingCard(
          definition: definition,
          assessment: assessment,
          onInspect: () {},
          onConstruct: () {},
        ),
        size: const Size(420, 700),
      );

      expect(find.text('Market'), findsOneWidget);
      expect(find.byKey(const Key('construct-market')), findsOneWidget);
    });
  });
}
