import 'dart:convert';

import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/serialization.dart';
import 'package:flutter_test/flutter_test.dart';

GameState _politicalStateWithHistory() {
  var state = GameInitializer.initialize(
    GameConfiguration(
      seed: 2026,
      difficulty: GameDifficulty.medium,
      players: const [
        PlayerProfile(
          id: 'alice',
          displayName: 'Alice',
          factionId: FactionId.houseValtherion,
        ),
        PlayerProfile(
          id: 'bob',
          displayName: 'Bob',
          factionId: FactionId.houseDravenhold,
        ),
      ],
    ),
  );

  final profiles = Map<String, PoliticalProfile>.of(
    state.politicalState.profiles,
  );
  profiles['alice'] = profiles['alice']!.copyWith(legitimacy: Legitimacy(75));
  state = state.copyWith(
    politicalState: state.politicalState.copyWith(
      profiles: Map.unmodifiable(profiles),
    ),
  );

  state = PoliticalCommands.establishClaim(
    state: state,
    playerId: 'alice',
    claimType: ClaimType.dynastic,
    turn: state.round,
  );
  state = PoliticalCommands.beginRestoration(
    state: state,
    playerId: 'alice',
    turn: state.round,
  );

  final council = state.politicalState.council.copyWith(
    estates: state.politicalState.council.estates
        .map((estate) => estate.copyWith(support: {'alice': 100}))
        .toList(),
  );
  state = state.copyWith(
    politicalState: state.politicalState.copyWith(council: council),
  );
  for (final estate in state.politicalState.council.estates) {
    state = PoliticalCommands.endorseRestoration(
      state: state,
      playerId: 'alice',
      estateId: estate.id,
      turn: state.round,
    );
  }
  state = PoliticalCommands.recognizeRestoration(
    state: state,
    playerId: 'alice',
    recognizerId: 'bob',
    turn: state.round,
  );

  final territories = state.territories.map((territory) {
    if (territory.regionId == RegionId.imperialHeartlands ||
        territory.regionId == RegionId.northernBastion) {
      return Territory(
        regionId: territory.regionId,
        ownerId: 'alice',
        settlements: territory.settlements,
      );
    }
    return territory;
  }).toList();
  state = state.copyWith(territories: List.unmodifiable(territories));
  state = PoliticalCommands.secureKeyRegion(
    state: state,
    playerId: 'alice',
    regionId: RegionId.imperialHeartlands,
    turn: state.round,
  );
  state = PoliticalCommands.secureKeyRegion(
    state: state,
    playerId: 'alice',
    regionId: RegionId.northernBastion,
    turn: state.round,
  );
  state = PoliticalCommands.completeObjective(
    state: state,
    playerId: 'alice',
    objectiveId: 'estate_support',
    turn: state.round,
  );
  state = PoliticalCommands.completeObjective(
    state: state,
    playerId: 'alice',
    objectiveId: 'council_endorsement',
    turn: state.round,
  );
  state = PoliticalCommands.crownRestored(
    state: state,
    playerId: 'alice',
    turn: state.round,
  );
  state = GameCommands.endTurn(state, playerId: 'alice').state;
  state = PoliticalCommands.createProposal(
    state: state,
    playerId: 'bob',
    targetPlayerId: 'alice',
    type: PoliticalProposalType.concession,
    terms: const ConcessionTerms(
      targetPlayerId: 'alice',
      influenceGranted: 3,
      commitment: 'Alice supports Bob\'s claim.',
    ),
    createdTurn: state.round,
  );
  return state;
}

void main() {
  group('GameStateCodec political state', () {
    test('preserves claims, proposals, events, legitimacy and Restoration', () {
      final state = _politicalStateWithHistory();
      expect(state.politicalState.restoration!.completed, isTrue);

      final decoded = GameStateCodec.fromJson(
        _jsonRoundTrip(GameStateCodec.toJson(state)),
      );

      expect(decoded.politicalState, state.politicalState);
      expect(decoded.politicalState.profileOf('alice')!.legitimacy.value, 75);
      expect(
        decoded.politicalState.activeClaimFor('alice')!.claimType,
        ClaimType.dynastic,
      );
      expect(
        decoded.politicalState.proposals.single.type,
        PoliticalProposalType.concession,
      );
      expect(decoded.politicalState.proposals.single.proposerId, 'bob');
      expect(decoded.politicalState.restoration!.completed, isTrue);
      expect(decoded.politicalState.restoration!.restoredRulerId, 'alice');
      expect(decoded.politicalState.restoration!.recognizers, contains('bob'));
      expect(decoded.politicalState.restoration!.keyRegionsSecured.length, 2);
      expect(decoded.politicalState.restoration!.objectivesCompleted.length, 3);
      expect(decoded.politicalState.events, isNotEmpty);
      expect(
        decoded.politicalState.events.last.type,
        PoliticalEventType.proposalCreated,
      );
      expect(
        decoded.politicalState.council.estate(EstateId.nobility).support,
        containsPair('alice', 100),
      );
    });

    test(
      'preserves an incomplete Restoration attempt and proposal lifecycle',
      () {
        var state = GameInitializer.initialize(
          GameConfiguration(
            seed: 7,
            difficulty: GameDifficulty.easy,
            players: const [
              PlayerProfile(
                id: 'alice',
                displayName: 'Alice',
                factionId: FactionId.houseValtherion,
              ),
              PlayerProfile(
                id: 'bob',
                displayName: 'Bob',
                factionId: FactionId.houseDravenhold,
              ),
            ],
          ),
        );
        final profiles = Map<String, PoliticalProfile>.of(
          state.politicalState.profiles,
        );
        profiles['alice'] = profiles['alice']!.copyWith(
          legitimacy: Legitimacy(75),
        );
        state = state.copyWith(
          politicalState: state.politicalState.copyWith(
            profiles: Map.unmodifiable(profiles),
          ),
        );
        state = PoliticalCommands.establishClaim(
          state: state,
          playerId: 'alice',
          claimType: ClaimType.politicalRecognition,
          turn: state.round,
        );
        state = PoliticalCommands.beginRestoration(
          state: state,
          playerId: 'alice',
          turn: state.round,
        );
        state = GameCommands.endTurn(state, playerId: 'alice').state;
        state = PoliticalCommands.createProposal(
          state: state,
          playerId: 'bob',
          targetPlayerId: 'alice',
          type: PoliticalProposalType.successionAgreement,
          terms: SuccessionAgreementTerms(
            otherClaimantId: 'alice',
            supportingClaimantId: 'bob',
            yieldingClaimantId: 'alice',
            terms: 'Bob supports Alice in exchange for the eastern march.',
          ),
          createdTurn: state.round,
          expirationTurn: state.round + 5,
        );

        final decoded = GameStateCodec.fromJson(
          _jsonRoundTrip(GameStateCodec.toJson(state)),
        );

        expect(decoded.politicalState, state.politicalState);
        expect(
          decoded.politicalState.restoration!.stage,
          RestorationStage.claimEstablished,
        );
        expect(
          decoded.politicalState.proposals.single.status,
          PoliticalProposalStatus.pending,
        );
        expect(
          decoded.politicalState.proposals.single.expirationTurn,
          state.round + 5,
        );
        final terms =
            decoded.politicalState.proposals.single.terms
                as SuccessionAgreementTerms;
        expect(terms.supportingClaimantId, 'bob');
        expect(terms.yieldingClaimantId, 'alice');
        expect(terms.terms, contains('eastern march'));
      },
    );
  });
}

Object? _jsonRoundTrip(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json));
