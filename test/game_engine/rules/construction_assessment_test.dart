import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/engine_test_helpers.dart';

void main() {
  group('ConstructionRules assessments', () {
    test('assesses initial construction and upgrade options', () {
      final state = initialize();

      final market = ConstructionRules.assessConstruction(
        state,
        playerId: 'p0',
        settlementId: 'p0-seat',
        type: BuildingType.market,
      );
      expect(market.kind, ConstructionActionKind.construct);
      expect(market.isAllowed, isTrue);
      expect(market.isAffordable, isTrue);
      expect(market.requirementsMet, isTrue);
      expect(market.targetLevel, 1);
      expect(market.cost, inventory(crown: 30, timber: 20, stone: 10));
      expect(market.shortfall, ResourceInventory.zero());
      expect(
        market.targetLevelData,
        BuildingCatalog.byType(BuildingType.market).levelDefinition(1),
      );
      expect(market.requirementEvaluations, hasLength(1));
      expect(
        market.requirementEvaluations.single.label,
        'Settlement development level 2',
      );
      expect(market.requirementEvaluations.single.current, 'current 2');
      expect(market.requirementEvaluations.single.satisfied, isTrue);

      final farmExists = ConstructionRules.assessConstruction(
        state,
        playerId: 'p0',
        settlementId: 'p0-seat',
        type: BuildingType.farm,
      );
      expect(farmExists.isAllowed, isFalse);
      expect(farmExists.blockingError, ConstructionError.buildingAlreadyExists);
      expect(farmExists.targetLevel, isNull);
      expect(farmExists.cost, ResourceInventory.zero());

      final university = ConstructionRules.assessConstruction(
        state,
        playerId: 'p0',
        settlementId: 'p0-seat',
        type: BuildingType.university,
      );
      expect(university.isAllowed, isFalse);
      expect(university.blockingError, ConstructionError.requirementsNotMet);
      expect(university.requirementsMet, isFalse);
      expect(university.targetLevel, 1);
      expect(university.cost, inventory(crown: 40, stone: 20, luxuryGoods: 5));
      expect(university.requirementEvaluations.single.satisfied, isFalse);
      expect(
        university.requirementEvaluations.single.label,
        'Settlement development level 3',
      );
      expect(university.requirementEvaluations.single.current, 'current 2');

      final farmUpgrade = ConstructionRules.assessUpgrade(
        state,
        playerId: 'p0',
        settlementId: 'p0-seat',
        type: BuildingType.farm,
      );
      expect(farmUpgrade.kind, ConstructionActionKind.upgrade);
      expect(farmUpgrade.isAllowed, isFalse);
      expect(farmUpgrade.blockingError, ConstructionError.requirementsNotMet);
      expect(farmUpgrade.targetLevel, 2);
      expect(farmUpgrade.cost, inventory(crown: 30, timber: 15, stone: 5));
      expect(farmUpgrade.shortfall, ResourceInventory.zero());
      expect(farmUpgrade.requirementsMet, isFalse);
    });

    test('blocking message matches the exception thrown by the action', () {
      final state = initialize();
      for (final (type, upgrade) in [
        (BuildingType.farm, false),
        (BuildingType.farm, true),
        (BuildingType.university, false),
        (BuildingType.lumberCamp, true),
      ]) {
        final assessment = upgrade
            ? ConstructionRules.assessUpgrade(
                state,
                playerId: 'p0',
                settlementId: 'p0-seat',
                type: type,
              )
            : ConstructionRules.assessConstruction(
                state,
                playerId: 'p0',
                settlementId: 'p0-seat',
                type: type,
              );
        expect(assessment.isAllowed, isFalse);
        ConstructionException? thrown;
        try {
          if (upgrade) {
            ConstructionRules.upgradeBuilding(
              state,
              playerId: 'p0',
              settlementId: 'p0-seat',
              type: type,
            );
          } else {
            ConstructionRules.constructBuilding(
              state,
              playerId: 'p0',
              settlementId: 'p0-seat',
              type: type,
            );
          }
        } on ConstructionException catch (error) {
          thrown = error;
        }
        expect(thrown, isNotNull);
        expect(thrown!.error, assessment.blockingError);
        expect(thrown.message, assessment.blockingMessage);
      }
    });

    test('reports unsettled targets without throwing', () {
      final state = initialize();

      final unknownPlayer = ConstructionRules.assessConstruction(
        state,
        playerId: 'ghost',
        settlementId: 'p0-seat',
        type: BuildingType.market,
      );
      expect(unknownPlayer.blockingError, ConstructionError.unknownPlayer);

      final unknownSettlement = ConstructionRules.assessConstruction(
        state,
        playerId: 'p0',
        settlementId: 'missing',
        type: BuildingType.market,
      );
      expect(
        unknownSettlement.blockingError,
        ConstructionError.unknownSettlement,
      );

      final notOwned = ConstructionRules.assessConstruction(
        state,
        playerId: 'p0',
        settlementId: 'p1-seat',
        type: BuildingType.market,
      );
      expect(notOwned.blockingError, ConstructionError.settlementNotOwned);

      final missingBuilding = ConstructionRules.assessUpgrade(
        state,
        playerId: 'p0',
        settlementId: 'p0-seat',
        type: BuildingType.market,
      );
      expect(missingBuilding.blockingError, ConstructionError.buildingNotFound);

      final marketAtStart = BuildingCatalog.byType(BuildingType.market);
      final maxedSettlement = Settlement(
        id: 'p0-seat',
        name: 'Seat',
        regionId: RegionId.verdantPlains,
        buildings: [
          Building(type: BuildingType.market, level: marketAtStart.maxLevel),
        ],
      );
      final maxedState = customState(
        owners: {RegionId.verdantPlains: 'p0'},
        settlements: {
          RegionId.verdantPlains: [maxedSettlement],
        },
      );
      final maxed = ConstructionRules.assessUpgrade(
        maxedState,
        playerId: 'p0',
        settlementId: 'p0-seat',
        type: BuildingType.market,
      );
      expect(maxed.blockingError, ConstructionError.maximumLevelReached);
      expect(maxed.isAllowed, isFalse);
    });

    test('reports insufficient resources with exact shortfall', () {
      final poor = customState(
        players: [
          playerState(
            'p0',
            FactionId.houseValtherion,
            resources: inventory(crown: 5, grain: 1),
          ),
        ],
        owners: {RegionId.verdantPlains: 'p0'},
        settlements: {
          RegionId.verdantPlains: [
            StartingDomain.createSettlement(
              playerId: 'p0',
              regionId: RegionId.verdantPlains,
            ),
          ],
        },
      );
      final assessment = ConstructionRules.assessConstruction(
        poor,
        playerId: 'p0',
        settlementId: 'p0-seat',
        type: BuildingType.market,
      );

      expect(assessment.isAllowed, isFalse);
      expect(assessment.isAffordable, isFalse);
      expect(assessment.requirementsMet, isTrue);
      expect(assessment.blockingError, ConstructionError.insufficientResources);
      expect(assessment.shortfall, inventory(crown: 25, timber: 20, stone: 10));
      expect(assessment.cost, inventory(crown: 30, timber: 20, stone: 10));
      expect(assessment.blockingMessage, contains('missing'));
    });

    test('checks terrain and required buildings for ports', () {
      final coastal = RegionId.easternCoast;
      final inland = RegionId.ironMountains;
      final state = customState(
        owners: {coastal: 'p0', inland: 'p0'},
        settlements: {
          coastal: [
            Settlement(
              id: 'coast-seat',
              name: 'Coast Seat',
              regionId: coastal,
              buildings: [Building(type: BuildingType.farm)],
            ),
          ],
          inland: [
            Settlement(
              id: 'inland-seat',
              name: 'Inland Seat',
              regionId: inland,
              buildings: [Building(type: BuildingType.farm)],
            ),
          ],
        },
      );
      // The inland settlement has development level 2, so Port's level-1
      // requirements fail on both development and terrain.
      final inlandPort = ConstructionRules.assessConstruction(
        state,
        playerId: 'p0',
        settlementId: 'inland-seat',
        type: BuildingType.port,
      );
      expect(inlandPort.isAllowed, isFalse);
      final evaluations = inlandPort.requirementEvaluations;
      expect(evaluations.map((e) => e.label), [
        'Settlement development level 4',
        'Coast terrain',
      ]);
      expect(evaluations[0].satisfied, isFalse);
      expect(evaluations[0].current, 'current 2');
      expect(evaluations[1].satisfied, isFalse);
      expect(evaluations[1].current, 'current Mountains');

      final inlandWithPorts = Settlement(
        id: 'inland-seat',
        name: 'Inland Seat',
        regionId: inland,
        buildings: [
          Building(type: BuildingType.farm),
          Building(type: BuildingType.lumberCamp, level: 2),
        ],
      );
      final coastSeat = Settlement(
        id: 'coast-seat',
        name: 'Coast Seat',
        regionId: coastal,
        buildings: [
          Building(type: BuildingType.farm),
          Building(type: BuildingType.lumberCamp, level: 2),
        ],
      );
      final ready = customState(
        owners: {coastal: 'p0', inland: 'p0'},
        settlements: {
          coastal: [coastSeat],
          inland: [inlandWithPorts],
        },
      );
      // Development is 1 + 1 + 2 = 4 in both settlements.
      final blockedByTerrain = ConstructionRules.assessConstruction(
        ready,
        playerId: 'p0',
        settlementId: 'inland-seat',
        type: BuildingType.port,
      );
      expect(blockedByTerrain.requirementEvaluations[0].satisfied, isTrue);
      expect(blockedByTerrain.requirementEvaluations[1].satisfied, isFalse);
      expect(
        blockedByTerrain.blockingError,
        ConstructionError.requirementsNotMet,
      );

      final allowedPort = ConstructionRules.assessConstruction(
        ready,
        playerId: 'p0',
        settlementId: 'coast-seat',
        type: BuildingType.port,
      );
      expect(allowedPort.isAllowed, isTrue);
      expect(allowedPort.targetLevel, 1);
      expect(allowedPort.cost, inventory(crown: 40, timber: 30, stone: 15));

      final portUpgrade = ConstructionRules.assessUpgrade(
        ready,
        playerId: 'p0',
        settlementId: 'coast-seat',
        type: BuildingType.port,
      );
      // Not built yet.
      expect(portUpgrade.blockingError, ConstructionError.buildingNotFound);
    });

    test('assessments agree with actual actions across a building matrix', () {
      final state = initialize();
      var current = state;
      for (final type in BuildingType.values) {
        final settlementId = 'p0-seat';
        final settlement = current.settlementById(settlementId)!;
        final exists = settlement.hasBuilding(type);
        final assessment = exists
            ? ConstructionRules.assessUpgrade(
                current,
                playerId: 'p0',
                settlementId: settlementId,
                type: type,
              )
            : ConstructionRules.assessConstruction(
                current,
                playerId: 'p0',
                settlementId: settlementId,
                type: type,
              );
        final before = current;
        GameState? applied;
        Object? failure;
        try {
          applied = exists
              ? ConstructionRules.upgradeBuilding(
                  current,
                  playerId: 'p0',
                  settlementId: settlementId,
                  type: type,
                )
              : ConstructionRules.constructBuilding(
                  current,
                  playerId: 'p0',
                  settlementId: settlementId,
                  type: type,
                );
        } catch (error) {
          failure = error;
        }
        expect(
          assessment.isAllowed,
          failure == null,
          reason: 'assessment for ${type.name} must match the action outcome',
        );
        if (assessment.isAllowed) {
          current = applied!;
          expect(current, isNot(before));
          expect(current.round, before.round);
          expect(current.activePlayerId, before.activePlayerId);
        } else {
          expect(failure, isA<ConstructionException>());
          expect(
            current,
            before,
            reason: 'invalid actions leave state unchanged',
          );
        }
      }
    });
  });
}
