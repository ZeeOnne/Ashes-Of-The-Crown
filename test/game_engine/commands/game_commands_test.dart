import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/engine_test_helpers.dart';

Matcher throwsCommandError(GameCommandError error) {
  return throwsA(
    isA<GameCommandException>().having((e) => e.error, 'error', error),
  );
}

void main() {
  group('GameCommands', () {
    test(
      'active player can construct and upgrade through the command layer',
      () {
        final initial = initialize();

        final constructed = GameCommands.constructBuilding(
          initial,
          playerId: 'p0',
          settlementId: 'p0-seat',
          type: BuildingType.lumberCamp,
        );
        expect(
          constructed,
          ConstructionRules.constructBuilding(
            initial,
            playerId: 'p0',
            settlementId: 'p0-seat',
            type: BuildingType.lumberCamp,
          ),
        );

        final upgraded = GameCommands.upgradeBuilding(
          constructed,
          playerId: 'p0',
          settlementId: 'p0-seat',
          type: BuildingType.lumberCamp,
        );
        expect(
          upgraded.settlementById('p0-seat')!.levelOf(BuildingType.lumberCamp),
          2,
        );
        // Round and active player are preserved by construction commands.
        expect(upgraded.round, initial.round);
        expect(upgraded.activePlayerId, 'p0');
      },
    );

    test('non-active players cannot construct, upgrade, or end the turn', () {
      final initial = initialize();

      expect(
        () => GameCommands.constructBuilding(
          initial,
          playerId: 'p1',
          settlementId: 'p1-seat',
          type: BuildingType.lumberCamp,
        ),
        throwsCommandError(GameCommandError.notActivePlayer),
      );
      expect(
        () => GameCommands.upgradeBuilding(
          initial,
          playerId: 'p1',
          settlementId: 'p1-seat',
          type: BuildingType.farm,
        ),
        throwsCommandError(GameCommandError.notActivePlayer),
      );
      expect(
        () => GameCommands.endTurn(initial, playerId: 'p1'),
        throwsCommandError(GameCommandError.notActivePlayer),
      );
      expect(
        () => GameCommands.endTurn(initial, playerId: 'ghost'),
        throwsCommandError(GameCommandError.notActivePlayer),
      );
      // Nothing changed.
      expect(initial.round, 1);
      expect(initial.activePlayerId, 'p0');
      expect(initial.playerById('p1')!.resources, StartingEconomy.standard);
    });

    test('after ending the turn only the next player may act', () {
      final initial = initialize();
      final turn = GameCommands.endTurn(initial, playerId: 'p0');

      expect(turn.roundAdvanced, isFalse);
      expect(turn.state.activePlayerId, 'p1');
      expect(turn.nextPlayerId, 'p1');
      expect(turn.state.round, 1);

      expect(
        () => GameCommands.constructBuilding(
          turn.state,
          playerId: 'p0',
          settlementId: 'p0-seat',
          type: BuildingType.lumberCamp,
        ),
        throwsCommandError(GameCommandError.notActivePlayer),
      );
      final built = GameCommands.constructBuilding(
        turn.state,
        playerId: 'p1',
        settlementId: 'p1-seat',
        type: BuildingType.lumberCamp,
      );
      expect(
        built.settlementById('p1-seat')!.hasBuilding(BuildingType.lumberCamp),
        isTrue,
      );

      final closing = GameCommands.endTurn(built, playerId: 'p1');
      expect(closing.roundAdvanced, isTrue);
      expect(closing.state.round, 2);
      expect(closing.state.activePlayerId, 'p0');
      expect(closing.cycleResult, isNotNull);
    });

    test('engine construction errors still propagate unchanged', () {
      final poor = customState(
        players: [
          playerState(
            'p0',
            FactionId.houseValtherion,
            resources: inventory(crown: 1),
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

      expect(
        () => GameCommands.constructBuilding(
          poor,
          playerId: 'p0',
          settlementId: 'p0-seat',
          type: BuildingType.market,
        ),
        throwsA(
          isA<ConstructionException>()
              .having(
                (e) => e.error,
                'error',
                ConstructionError.insufficientResources,
              )
              .having(
                (e) => e.shortfall,
                'shortfall',
                inventory(crown: 29, timber: 20, stone: 10),
              ),
        ),
      );
    });
  });
}
