import 'dart:async';

import 'package:ashes_of_the_crown/features/game/application/game_controller.dart';
import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../multiplayer/support/fake_multiplayer_sessions.dart';

GameState _stateWith({
  String active = 'alice',
  int aliceLegitimacy = 20,
  int bobLegitimacy = 20,
  int aliceInfluence = 20,
  int bobInfluence = 20,
}) {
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
  profiles['alice'] = profiles['alice']!.copyWith(
    legitimacy: Legitimacy(aliceLegitimacy),
  );
  profiles['bob'] = profiles['bob']!.copyWith(
    legitimacy: Legitimacy(bobLegitimacy),
  );
  final players = state.players.map((player) {
    final influence = player.id == 'alice' ? aliceInfluence : bobInfluence;
    final resources = ResourceInventory.fromMap(
      {for (final type in ResourceType.values) type: 0}
        ..[ResourceType.influence] = influence,
    );
    return player.copyWith(resources: resources);
  }).toList();
  return state.copyWith(
    players: List.unmodifiable(players),
    politicalState: state.politicalState.copyWith(
      profiles: Map.unmodifiable(profiles),
    ),
    activePlayerIndex: state.players.indexWhere(
      (player) => player.id == active,
    ),
  );
}

LobbyCreationConfig _lobbyConfig() => LobbyCreationConfig(
  lobbyId: 'political-lobby',
  hostId: 'host',
  hostDisplayName: 'Host',
  hostFactionId: FactionId.houseValtherion,
  maxPlayers: 2,
  difficulty: GameDifficulty.medium,
  seed: 2026,
);

Future<void> _waitForState(
  GameController controller,
  GameState expected, {
  int iterations = 200,
}) async {
  for (var i = 0; i < iterations; i++) {
    if (controller.state == expected) return;
    await Future<void>.delayed(Duration.zero);
  }
  fail('Controller state did not adopt the authoritative snapshot.');
}

/// Builds a state in which Alice has a completed, fully valid Restoration.
GameState _completedRestorationState() {
  var state = _stateWith(
    active: 'alice',
    aliceLegitimacy: 75,
    aliceInfluence: 20,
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
  return state;
}

void main() {
  group('GameController political commands — local hot-seat', () {
    test(
      'establishes a claim and rejects duplicate claims without mutation',
      () {
        final controller = GameController(
          _stateWith(active: 'alice', aliceLegitimacy: 25),
        );
        addTearDown(controller.dispose);

        final result = controller.establishClaim(
          playerId: 'alice',
          claimType: ClaimType.dynastic,
        );

        expect(result.succeeded, isTrue);
        expect(result.message, contains('dynastic claim'));
        expect(
          controller.state.politicalState.activeClaimFor('alice'),
          isNotNull,
        );
        expect(controller.state.playerById('alice')!.resources.influence, 10);
        expect(
          controller.state.politicalState.events.last.type,
          PoliticalEventType.claimEstablished,
        );
        expect(controller.lastResult!.politicalError, isNull);

        final before = controller.state;
        final duplicate = controller.establishClaim(
          playerId: 'alice',
          claimType: ClaimType.regionalSupport,
        );

        expect(duplicate.succeeded, isFalse);
        expect(duplicate.politicalError, PoliticalError.claimAlreadyActive);
        expect(controller.state, before);
      },
    );

    test('negotiates with a council estate and updates council support', () {
      final controller = GameController(
        _stateWith(active: 'alice', aliceLegitimacy: 25),
      );
      addTearDown(controller.dispose);

      final result = controller.negotiateCouncilEstate(
        playerId: 'alice',
        estateId: EstateId.nobility,
        concession: 'Confirm the ancient tax privileges.',
      );

      expect(result.succeeded, isTrue);
      final estate = controller.state.politicalState.council.estate(
        EstateId.nobility,
      );
      expect(estate.satisfaction, 60);
      expect(controller.state.playerById('alice')!.resources.influence, 15);
      expect(
        controller.state.politicalState.events.last.type,
        PoliticalEventType.estateNegotiated,
      );
    });

    test('accepts a political proposal after the turn passes', () {
      final controller = GameController(
        _stateWith(active: 'alice', aliceLegitimacy: 25),
      );
      addTearDown(controller.dispose);

      final created = controller.createPoliticalProposal(
        playerId: 'alice',
        targetPlayerId: 'bob',
        proposalType: PoliticalProposalType.concession,
        influenceGranted: 2,
        commitment: 'Support the border charter.',
      );
      expect(created.succeeded, isTrue);
      final proposalId =
          controller.state.politicalState.pendingProposals.single.id;

      final ended = controller.endTurn(playerId: 'alice');
      expect(ended.succeeded, isTrue);
      expect(controller.state.activePlayerId, 'bob');

      final beforeAccept = controller.state
          .playerById('alice')!
          .resources
          .influence;
      final accepted = controller.acceptPoliticalProposal(
        playerId: 'bob',
        proposalId: proposalId,
        currentTurn: controller.state.round,
      );

      expect(accepted.succeeded, isTrue);
      final proposal = controller.state.politicalState.proposals.single;
      expect(proposal.status, PoliticalProposalStatus.accepted);
      expect(
        controller.state.playerById('alice')!.resources.influence,
        beforeAccept - 2,
      );
      expect(
        controller.state.politicalState.events.last.type,
        PoliticalEventType.proposalAccepted,
      );
    });

    test('rejects actions with insufficient influence without mutation', () {
      final controller = GameController(
        _stateWith(active: 'alice', aliceLegitimacy: 25, aliceInfluence: 5),
      );
      addTearDown(controller.dispose);

      final result = controller.establishClaim(
        playerId: 'alice',
        claimType: ClaimType.dynastic,
      );

      expect(result.succeeded, isFalse);
      expect(result.politicalError, PoliticalError.insufficientInfluence);
      expect(result.message, contains('Influence'));
      expect(controller.state.politicalState.activeClaimFor('alice'), isNull);
      expect(controller.state.playerById('alice')!.resources.influence, 5);
    });

    test('rejects out-of-turn political actions without mutation', () {
      final controller = GameController(
        _stateWith(active: 'alice', aliceLegitimacy: 25),
      );
      addTearDown(controller.dispose);

      final result = controller.requestRecognition(
        playerId: 'bob',
        targetPlayerId: 'alice',
      );

      expect(result.succeeded, isFalse);
      expect(result.politicalError, PoliticalError.notActivePlayer);
      expect(
        controller.state.politicalState.profileOf('bob')!.legitimacy.value,
        20,
      );
      expect(controller.state.playerById('bob')!.resources.influence, 20);
    });
  });

  group('GameController political commands — networked', () {
    test(
      'submits the typed political payload and adopts only the broadcast',
      () async {
        final events = StreamController<MultiplayerEvent>.broadcast(sync: true);
        addTearDown(events.close);
        final submitted = <GameCommandRequest>[];
        final controller = GameController.networked(
          initialState: _stateWith(active: 'alice', aliceLegitimacy: 25),
          localPlayerId: 'alice',
          events: events.stream,
          submitCommand: (request) async {
            submitted.add(request);
            return const MultiplayerOperationResult.accepted('Host accepted.');
          },
        );
        addTearDown(controller.dispose);

        final before = controller.state;
        final result = await controller.establishClaimAsync(
          playerId: 'alice',
          claimType: ClaimType.dynastic,
        );

        expect(result.succeeded, isTrue);
        expect(submitted, hasLength(1));
        expect(submitted.single.kind, GameCommandKind.establishClaim);
        final payload = submitted.single.payload as EstablishClaimPayload;
        expect(payload.claimType, ClaimType.dynastic);
        // The client does not apply the outcome before the host broadcast.
        expect(identical(controller.state, before), isTrue);
        expect(controller.state.politicalState.activeClaimFor('alice'), isNull);

        final authoritative = PoliticalCommands.establishClaim(
          state: before,
          playerId: 'alice',
          claimType: ClaimType.dynastic,
          turn: before.round,
        );
        events.add(GameUpdatedEvent(authoritative));

        expect(controller.state, authoritative);
        expect(
          controller.state.politicalState.activeClaimFor('alice'),
          isNotNull,
        );
        expect(controller.lastResult!.politicalError, isNull);
      },
    );

    test('rejects a host command without mutating local state', () async {
      final events = StreamController<MultiplayerEvent>.broadcast(sync: true);
      addTearDown(events.close);
      final controller = GameController.networked(
        initialState: _stateWith(active: 'alice', aliceLegitimacy: 25),
        localPlayerId: 'alice',
        events: events.stream,
        submitCommand: (_) async => MultiplayerOperationResult.rejectedMessage(
          NetworkErrorCode.invalidAction,
          'Rejected.',
        ),
      );
      addTearDown(controller.dispose);

      final before = controller.state;
      final result = await controller.strengthenClaimAsync(playerId: 'alice');

      expect(result.succeeded, isFalse);
      expect(identical(controller.state, before), isTrue);
      expect(controller.state.politicalState.activeClaimFor('alice'), isNull);
    });

    test(
      'applies a command exactly once across duplicate broadcasts',
      () async {
        final events = StreamController<MultiplayerEvent>.broadcast(sync: true);
        addTearDown(events.close);
        final controller = GameController.networked(
          initialState: _stateWith(active: 'alice', aliceLegitimacy: 25),
          localPlayerId: 'alice',
          events: events.stream,
          submitCommand: (request) async =>
              MultiplayerOperationResult.accepted('Host accepted.'),
        );
        addTearDown(controller.dispose);

        final before = controller.state;
        final authoritative = PoliticalCommands.establishClaim(
          state: before,
          playerId: 'alice',
          claimType: ClaimType.dynastic,
          turn: before.round,
        );

        await controller.establishClaimAsync(
          playerId: 'alice',
          claimType: ClaimType.dynastic,
        );
        events.add(GameUpdatedEvent(authoritative));
        expect(controller.state, authoritative);
        expect(controller.state.politicalState.claims, hasLength(1));

        // A duplicated or retried authoritative snapshot must not re-apply.
        events.add(GameUpdatedEvent(authoritative));
        expect(controller.state, authoritative);
        expect(controller.state.politicalState.claims, hasLength(1));
        expect(
          controller.state.politicalState.events
              .where(
                (event) => event.type == PoliticalEventType.claimEstablished,
              )
              .length,
          1,
        );
      },
    );
  });

  group('GameController political commands — multiplayer session', () {
    test(
      'completes a two-player political interaction with broadcast sync',
      () async {
        final factory = FakeMultiplayerSessionFactory();
        final hostSession = factory.createHost(config: _lobbyConfig(), port: 0);
        await hostSession.start();
        final clientSession = factory.createClient();
        final joined = await clientSession.connect(
          host: '127.0.0.1',
          port: 0,
          displayName: 'Guest',
        );
        expect(joined.accepted, isTrue);

        expect(
          (await clientSession.assignFaction(FactionId.houseDravenhold))
              .accepted,
          isTrue,
        );
        expect((await clientSession.setReady(true)).accepted, isTrue);
        expect(
          (await hostSession.setReady(
            hostSession.localPlayerId,
            true,
          )).accepted,
          isTrue,
        );
        final started = await hostSession.startGame(hostSession.localPlayerId);
        expect(started.gameState, isNotNull);

        final hostId = hostSession.localPlayerId;
        final guestId = clientSession.localPlayerId!;
        final hostController = GameController.networked(
          initialState: hostSession.gameState!,
          localPlayerId: hostId,
          events: hostSession.events,
          submitCommand: (request) =>
              hostSession.submitGameCommand(hostId, request),
        );
        final guestController = GameController.networked(
          initialState: clientSession.gameState!,
          localPlayerId: guestId,
          events: clientSession.events,
          submitCommand: (request) => clientSession.submitGameCommand(request),
        );
        addTearDown(hostController.dispose);
        addTearDown(guestController.dispose);

        // Host recognizes the guest.
        final recognition = await hostController.requestRecognitionAsync(
          playerId: hostId,
          targetPlayerId: guestId,
        );
        expect(recognition.succeeded, isTrue);
        await _waitForState(guestController, hostController.state);
        expect(
          guestController.state.politicalState
              .profileOf(guestId)!
              .legitimacy
              .value,
          25,
        );

        // Turn passes; the guest recognizes the host.
        expect(
          (await hostController.endTurnAsync(playerId: hostId)).succeeded,
          isTrue,
        );
        await _waitForState(guestController, hostController.state);
        expect(guestController.state.activePlayerId, guestId);

        final guestRecognition = await guestController.requestRecognitionAsync(
          playerId: guestId,
          targetPlayerId: hostId,
        );
        expect(guestRecognition.succeeded, isTrue);
        await _waitForState(hostController, guestController.state);
        expect(
          hostController.state.politicalState
              .profileOf(hostId)!
              .legitimacy
              .value,
          25,
        );

        // Turn passes; the host establishes a claim and offers a concession.
        expect(
          (await guestController.endTurnAsync(playerId: guestId)).succeeded,
          isTrue,
        );
        await _waitForState(hostController, guestController.state);
        expect(hostController.state.activePlayerId, hostId);

        final established = await hostController.establishClaimAsync(
          playerId: hostId,
          claimType: ClaimType.dynastic,
        );
        expect(established.succeeded, isTrue);
        final claimId = hostController.state.politicalState
            .activeClaimFor(hostId)!
            .id;
        await _waitForState(guestController, hostController.state);

        final created = await hostController.createPoliticalProposalAsync(
          playerId: hostId,
          targetPlayerId: guestId,
          proposalType: PoliticalProposalType.concession,
          influenceGranted: 2,
          commitment: 'Support the border charter.',
        );
        expect(created.succeeded, isTrue);
        final proposalId =
            hostController.state.politicalState.pendingProposals.single.id;
        await _waitForState(guestController, hostController.state);

        // Turn passes; the guest accepts the concession.
        expect(
          (await hostController.endTurnAsync(playerId: hostId)).succeeded,
          isTrue,
        );
        await _waitForState(guestController, hostController.state);
        expect(guestController.state.activePlayerId, guestId);

        final accepted = await guestController.acceptPoliticalProposalAsync(
          playerId: guestId,
          proposalId: proposalId,
          currentTurn: guestController.state.round,
        );
        expect(accepted.succeeded, isTrue);
        await _waitForState(hostController, guestController.state);
        expect(hostController.state, guestController.state);
        expect(
          hostController.state.politicalState.proposals.single.status,
          PoliticalProposalStatus.accepted,
        );
        expect(
          hostController.state.politicalState.activeClaimFor(hostId)!.id,
          claimId,
        );

        // Host rejection is authoritative and converges both clients; the
        // guest's rejected proposal does not partially apply locally.
        final guestProposal = await guestController
            .createPoliticalProposalAsync(
              playerId: guestId,
              targetPlayerId: hostId,
              proposalType: PoliticalProposalType.recognition,
              influenceOffered: 1,
            );
        expect(guestProposal.succeeded, isTrue);
        final guestProposalId =
            guestController.state.politicalState.pendingProposals.single.id;
        expect(
          (await guestController.endTurnAsync(playerId: guestId)).succeeded,
          isTrue,
        );
        await _waitForState(hostController, guestController.state);

        final rejected = await hostController.rejectPoliticalProposalAsync(
          playerId: hostId,
          proposalId: guestProposalId,
          currentTurn: hostController.state.round,
        );
        expect(rejected.succeeded, isTrue);
        await _waitForState(guestController, hostController.state);
        expect(hostController.state, guestController.state);
        expect(
          hostController.state.politicalState.proposals
              .firstWhere((proposal) => proposal.id == guestProposalId)
              .status,
          PoliticalProposalStatus.rejected,
        );

        // A guest command the host rejects leaves the guest unchanged.
        final guestBeforeReject = guestController.state;
        final rejectedCommand = await guestController.endTurnAsync(
          playerId: guestId,
        );
        // It is the host's turn now, so the controller rejects locally.
        expect(rejectedCommand.succeeded, isFalse);
        expect(identical(guestController.state, guestBeforeReject), isTrue);
      },
    );

    test(
      'synchronizes a completed Restoration from the authoritative state',
      () async {
        final events = StreamController<MultiplayerEvent>.broadcast(sync: true);
        addTearDown(events.close);
        final prepared = _completedRestorationState();
        expect(prepared.politicalState.restoration!.completed, isTrue);
        expect(prepared.politicalState.restoredRulerId, 'alice');

        final hostController = GameController.networked(
          initialState: prepared,
          localPlayerId: 'alice',
          events: events.stream,
          submitCommand: (_) async =>
              const MultiplayerOperationResult.accepted('Host accepted.'),
        );
        final guestController = GameController.networked(
          initialState: _stateWith(active: 'bob'),
          localPlayerId: 'bob',
          events: events.stream,
          submitCommand: (request) async =>
              MultiplayerOperationResult.accepted('Host accepted.'),
        );
        addTearDown(hostController.dispose);
        addTearDown(guestController.dispose);

        // The guest attempts a restoration but the host has not broadcast a new
        // snapshot yet, so no local political outcome is applied.
        final attempt = await guestController.attemptRestorationAsync(
          playerId: 'bob',
        );
        expect(attempt.succeeded, isTrue);
        expect(guestController.state.politicalState.restoration, isNull);

        events.add(GameUpdatedEvent(prepared));
        expect(guestController.state, prepared);
        expect(hostController.state, prepared);
        expect(
          guestController.state.politicalState.restoration!.completed,
          isTrue,
        );
        expect(guestController.state.politicalState.restoredRulerId, 'alice');
        expect(
          guestController.state.politicalState.claims,
          prepared.politicalState.claims,
        );
        expect(
          guestController.state.politicalState.proposals,
          prepared.politicalState.proposals,
        );
        expect(
          guestController.state.politicalState.events,
          prepared.politicalState.events,
        );
        expect(
          guestController.state.politicalState.council,
          prepared.politicalState.council,
        );
      },
    );
  });
}
