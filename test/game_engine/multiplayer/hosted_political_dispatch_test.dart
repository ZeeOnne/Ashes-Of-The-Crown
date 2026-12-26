import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter_test/flutter_test.dart';

HostedGameSession _startedSession({bool threePlayers = false}) {
  final session = HostedGameSession(
    HostedGameSession.createLobby(
      lobbyId: 'political-lobby',
      hostId: 'alice',
      hostDisplayName: 'Alice',
      hostFactionId: FactionId.houseValtherion,
      maxPlayers: threePlayers ? 3 : 2,
      difficulty: GameDifficulty.medium,
      seed: 2026,
    ),
  );
  session.addPlayer('bob', 'Bob');
  session.assignFaction('bob', FactionId.houseDravenhold);
  session.setReady('bob', true);
  if (threePlayers) {
    session.addPlayer('carol', 'Carol');
    session.assignFaction('carol', FactionId.houseElarion);
    session.setReady('carol', true);
  }
  session.setReady('alice', true);
  session.startGame('alice');
  return session;
}

Matcher _politicalError(PoliticalError error) =>
    throwsA(isA<PoliticalException>().having((e) => e.error, 'error', error));

void main() {
  group('HostedGameSession — political dispatch', () {
    test('runs recognition, claim lifecycle and restoration attempt through '
        'authoritative rules', () {
      final session = _startedSession(threePlayers: true);
      final initial = session.gameState!;
      expect(initial.activePlayerId, 'alice');

      // Forged/out-of-turn actor is rejected and state is unchanged.
      expect(
        () => session.submitGameCommand(
          'bob',
          GameCommandRequest.establishClaim(claimType: ClaimType.dynastic),
        ),
        _politicalError(PoliticalError.notActivePlayer),
      );
      expect(session.gameState, initial);

      // Turn 1: Alice recognizes Bob.
      final recognition = session.submitGameCommand(
        'alice',
        GameCommandRequest.requestRecognition(targetPlayerId: 'bob'),
      );
      expect(
        recognition.state.politicalState.profileOf('bob')!.legitimacy.value,
        25,
      );
      expect(recognition.state.playerById('alice')!.resources.influence, 15);
      expect(recognition.state.politicalState.events, isNotEmpty);

      session.submitGameCommand('alice', const GameCommandRequest.endTurn());

      // Turn 2: Bob recognizes Carol, then ends his turn.
      session.submitGameCommand(
        'bob',
        GameCommandRequest.requestRecognition(targetPlayerId: 'carol'),
      );
      session.submitGameCommand('bob', const GameCommandRequest.endTurn());

      // Turn 3: Carol recognizes Alice, completing the round.
      session.submitGameCommand(
        'carol',
        GameCommandRequest.requestRecognition(targetPlayerId: 'alice'),
      );
      session.submitGameCommand('carol', const GameCommandRequest.endTurn());
      expect(session.gameState!.round, 2);
      expect(session.gameState!.activePlayerId, 'alice');

      // Round 2: Alice establishes and strengthens a claim.
      final established = session.submitGameCommand(
        'alice',
        GameCommandRequest.establishClaim(claimType: ClaimType.dynastic),
      );
      final claim = established.state.politicalState.activeClaimFor('alice')!;
      expect(claim.id, 'claim_0');
      expect(claim.claimType, ClaimType.dynastic);
      expect(established.state.playerById('alice')!.resources.influence, 5);

      // Duplicate claim is rejected without spending Influence.
      final beforeDuplicate = session.gameState!;
      expect(
        () => session.submitGameCommand(
          'alice',
          GameCommandRequest.establishClaim(
            claimType: ClaimType.majorAchievement,
          ),
        ),
        _politicalError(PoliticalError.claimAlreadyActive),
      );
      expect(session.gameState, beforeDuplicate);

      final strengthened = session.submitGameCommand(
        'alice',
        GameCommandRequest.strengthenClaim(),
      );
      final strengthenedClaim = strengthened.state.politicalState
          .activeClaimFor('alice')!;
      expect(strengthenedClaim.effectiveStrength, 25);
      expect(strengthened.state.playerById('alice')!.resources.influence, 0);

      // Restoration attempt is dispatched and rejected for low legitimacy.
      final beforeRestoration = session.gameState!;
      expect(
        () => session.submitGameCommand(
          'alice',
          GameCommandRequest.attemptRestoration(),
        ),
        _politicalError(PoliticalError.insufficientLegitimacy),
      );
      expect(session.gameState, beforeRestoration);

      session.submitGameCommand('alice', const GameCommandRequest.endTurn());

      // Bob endorses the claimant, then challenges the claim.
      final endorsed = session.submitGameCommand(
        'bob',
        GameCommandRequest.endorseClaimant(claimId: 'claim_0'),
      );
      expect(
        endorsed.state.politicalState.claims.single.supporters,
        contains('bob'),
      );
      expect(endorsed.state.playerById('bob')!.resources.influence, 10);

      final challenged = session.submitGameCommand(
        'bob',
        GameCommandRequest.challengeClaim(claimId: 'claim_0'),
      );
      expect(
        challenged.state.politicalState.claims.single.stage,
        ClaimStage.contested,
      );
      expect(challenged.state.playerById('bob')!.resources.influence, 0);
      expect(
        challenged.state.politicalState.profileOf('bob')!.legitimacy.value,
        20,
      );

      session.submitGameCommand('bob', const GameCommandRequest.endTurn());
      session.submitGameCommand('carol', const GameCommandRequest.endTurn());
      expect(session.gameState!.activePlayerId, 'alice');

      // Alice withdraws the contested claim.
      final withdrawn = session.submitGameCommand(
        'alice',
        GameCommandRequest.withdrawClaim(),
      );
      expect(
        withdrawn.state.politicalState.claims.single.stage,
        ClaimStage.withdrawn,
      );
      expect(
        withdrawn.state.politicalState.profileOf('alice')!.legitimacy.value,
        23,
      );
    });

    test('negotiates a council estate and rejects an unauthorized turn', () {
      final session = _startedSession();

      session.submitGameCommand('alice', const GameCommandRequest.endTurn());
      session.submitGameCommand(
        'bob',
        GameCommandRequest.requestRecognition(targetPlayerId: 'alice'),
      );
      session.submitGameCommand('bob', const GameCommandRequest.endTurn());

      final before = session.gameState!;
      final negotiated = session.submitGameCommand(
        'alice',
        GameCommandRequest.negotiateCouncilEstate(
          estateId: EstateId.nobility,
          concession: 'Confirm the ancient tax privileges.',
        ),
      );
      final estate = negotiated.state.politicalState.council.estate(
        EstateId.nobility,
      );
      expect(estate.satisfaction, 60);
      expect(negotiated.state.playerById('alice')!.resources.influence, 15);
      expect(
        negotiated.state.politicalState.events.last.type,
        PoliticalEventType.estateNegotiated,
      );

      // Bob is no longer the active player, so his command is rejected.
      final afterNegotiation = session.gameState!;
      expect(
        () => session.submitGameCommand(
          'bob',
          GameCommandRequest.negotiateCouncilEstate(
            estateId: EstateId.clergy,
            concession: 'Unauthorized concession.',
          ),
        ),
        _politicalError(PoliticalError.notActivePlayer),
      );
      expect(session.gameState, afterNegotiation);
      expect(before.activePlayerId, 'alice');
    });

    test('dispatches proposal creation, duplicate rejection, withdrawal, '
        'rejection and acceptance', () {
      final session = _startedSession();

      final created = session.submitGameCommand(
        'alice',
        GameCommandRequest.createPoliticalProposal(
          targetPlayerId: 'bob',
          proposalType: PoliticalProposalType.concession,
          influenceGranted: 1,
          commitment: 'Support the border charter.',
        ),
      );
      final firstProposal = created.state.politicalState.proposals.single;
      expect(firstProposal.id, 'proposal_0');
      expect(firstProposal.type, PoliticalProposalType.concession);
      expect(firstProposal.status, PoliticalProposalStatus.pending);
      expect(created.state.playerById('alice')!.resources.influence, 15);

      // Duplicate pending proposal is rejected and state is unchanged.
      final beforeDuplicate = session.gameState!;
      expect(
        () => session.submitGameCommand(
          'alice',
          GameCommandRequest.createPoliticalProposal(
            targetPlayerId: 'bob',
            proposalType: PoliticalProposalType.concession,
            influenceGranted: 2,
            commitment: 'A second identical offer.',
          ),
        ),
        _politicalError(PoliticalError.invalidTerms),
      );
      expect(session.gameState, beforeDuplicate);

      // The proposer cannot accept their own proposal.
      expect(
        () => session.submitGameCommand(
          'alice',
          GameCommandRequest.acceptPoliticalProposal(proposalId: 'proposal_0'),
        ),
        _politicalError(PoliticalError.notReceiver),
      );
      expect(session.gameState, beforeDuplicate);

      session.submitGameCommand('alice', const GameCommandRequest.endTurn());
      final rejected = session.submitGameCommand(
        'bob',
        GameCommandRequest.rejectPoliticalProposal(proposalId: 'proposal_0'),
      );
      expect(
        rejected.state.politicalState.proposals.single.status,
        PoliticalProposalStatus.rejected,
      );

      // Rejecting an already resolved proposal is rejected.
      final afterReject = session.gameState!;
      expect(
        () => session.submitGameCommand(
          'bob',
          GameCommandRequest.rejectPoliticalProposal(proposalId: 'proposal_0'),
        ),
        _politicalError(PoliticalError.proposalNotPending),
      );
      expect(session.gameState, afterReject);

      session.submitGameCommand('bob', const GameCommandRequest.endTurn());

      final second = session.submitGameCommand(
        'alice',
        GameCommandRequest.createPoliticalProposal(
          targetPlayerId: 'bob',
          proposalType: PoliticalProposalType.concession,
          influenceGranted: 1,
          commitment: 'Withdrawable offer.',
        ),
      );
      final secondId = second.state.politicalState.proposals.last.id;
      final withdrawn = session.submitGameCommand(
        'alice',
        GameCommandRequest.withdrawPoliticalProposal(proposalId: secondId),
      );
      expect(
        withdrawn.state.politicalState.proposals
            .firstWhere((p) => p.id == secondId)
            .status,
        PoliticalProposalStatus.withdrawn,
      );
      expect(
        withdrawn.state.politicalState.profileOf('alice')!.legitimacy.value,
        18,
      );

      final third = session.submitGameCommand(
        'alice',
        GameCommandRequest.createPoliticalProposal(
          targetPlayerId: 'bob',
          proposalType: PoliticalProposalType.concession,
          influenceGranted: 1,
          commitment: 'Accepted offer.',
        ),
      );
      final thirdId = third.state.politicalState.proposals.last.id;
      final aliceInfluenceBefore = third.state
          .playerById('alice')!
          .resources
          .influence;
      session.submitGameCommand('alice', const GameCommandRequest.endTurn());
      final accepted = session.submitGameCommand(
        'bob',
        GameCommandRequest.acceptPoliticalProposal(proposalId: thirdId),
      );
      expect(
        accepted.state.politicalState.proposals
            .firstWhere((p) => p.id == thirdId)
            .status,
        PoliticalProposalStatus.accepted,
      );
      expect(
        accepted.state.playerById('alice')!.resources.influence,
        aliceInfluenceBefore - 1,
      );
    });

    test('creates every political proposal type with typed terms', () {
      final session = _startedSession();

      final recognition = session.submitGameCommand(
        'alice',
        GameCommandRequest.createPoliticalProposal(
          targetPlayerId: 'bob',
          proposalType: PoliticalProposalType.recognition,
          influenceOffered: 2,
        ),
      );
      final recognitionTerms =
          recognition.state.politicalState.proposals.last.terms
              as RecognitionTerms;
      expect(recognitionTerms.targetPlayerId, 'bob');
      expect(recognitionTerms.influenceOffered, 2);

      final councilSupport = session.submitGameCommand(
        'alice',
        GameCommandRequest.createPoliticalProposal(
          targetPlayerId: 'bob',
          proposalType: PoliticalProposalType.councilSupport,
          estateId: EstateId.clergy,
          concession: 'Restore temple privileges.',
        ),
      );
      final councilTerms =
          councilSupport.state.politicalState.proposals.last.terms
              as CouncilSupportTerms;
      expect(councilTerms.estateId, EstateId.clergy);
      expect(councilTerms.claimantId, 'alice');
      expect(councilTerms.concession, 'Restore temple privileges.');

      final settlement = session.submitGameCommand(
        'alice',
        GameCommandRequest.createPoliticalProposal(
          targetPlayerId: 'bob',
          proposalType: PoliticalProposalType.constitutionalSettlement,
          estateId: EstateId.merchantHouses,
          settlement: 'A charter of free trade.',
        ),
      );
      final settlementTerms =
          settlement.state.politicalState.proposals.last.terms
              as ConstitutionalSettlementTerms;
      expect(settlementTerms.estateId, EstateId.merchantHouses);
      expect(settlementTerms.settlement, 'A charter of free trade.');

      final coronation = session.submitGameCommand(
        'alice',
        GameCommandRequest.createPoliticalProposal(
          targetPlayerId: 'bob',
          proposalType: PoliticalProposalType.coronation,
        ),
      );
      expect(
        coronation.state.politicalState.proposals.last.terms,
        isA<CoronationTerms>(),
      );
      expect(coronation.state.playerById('alice')!.resources.influence, 0);
    });

    test('rejects expired political proposals without mutating state', () {
      final session = _startedSession();

      final created = session.submitGameCommand(
        'alice',
        GameCommandRequest.createPoliticalProposal(
          targetPlayerId: 'bob',
          proposalType: PoliticalProposalType.concession,
          influenceGranted: 1,
          commitment: 'Expires before Bob can accept.',
          expirationTurn: 2,
        ),
      );
      final proposalId = created.state.politicalState.proposals.single.id;

      // Creation with a non-future expiration is rejected up front.
      final beforeInvalidExpiration = session.gameState!;
      expect(
        () => session.submitGameCommand(
          'alice',
          GameCommandRequest.createPoliticalProposal(
            targetPlayerId: 'bob',
            proposalType: PoliticalProposalType.coronation,
            expirationTurn: session.gameState!.round,
          ),
        ),
        _politicalError(PoliticalError.invalidTerms),
      );
      expect(session.gameState, beforeInvalidExpiration);

      session.submitGameCommand('alice', const GameCommandRequest.endTurn());
      session.submitGameCommand('bob', const GameCommandRequest.endTurn());
      session.submitGameCommand('alice', const GameCommandRequest.endTurn());
      expect(session.gameState!.round, 2);
      expect(session.gameState!.activePlayerId, 'bob');

      final beforeAccept = session.gameState!;
      expect(
        () => session.submitGameCommand(
          'bob',
          GameCommandRequest.acceptPoliticalProposal(proposalId: proposalId),
        ),
        _politicalError(PoliticalError.proposalExpired),
      );
      expect(session.gameState, beforeAccept);
      expect(
        () => session.submitGameCommand(
          'bob',
          GameCommandRequest.rejectPoliticalProposal(proposalId: proposalId),
        ),
        _politicalError(PoliticalError.proposalExpired),
      );
      expect(session.gameState, beforeAccept);

      session.submitGameCommand('bob', const GameCommandRequest.endTurn());
      expect(session.gameState!.round, 3);
      expect(session.gameState!.activePlayerId, 'alice');
      final beforeWithdraw = session.gameState!;
      expect(
        () => session.submitGameCommand(
          'alice',
          GameCommandRequest.withdrawPoliticalProposal(proposalId: proposalId),
        ),
        _politicalError(PoliticalError.proposalExpired),
      );
      expect(session.gameState, beforeWithdraw);
    });

    test('dispatches succession agreement and validates participants', () {
      final session = _startedSession();

      final created = session.submitGameCommand(
        'alice',
        GameCommandRequest.proposeSuccessionAgreement(
          targetPlayerId: 'bob',
          supportingClaimantId: 'alice',
          yieldingClaimantId: 'bob',
          terms: 'Bob yields in exchange for the northern march.',
        ),
      );
      final proposal = created.state.politicalState.proposals.single;
      expect(proposal.type, PoliticalProposalType.successionAgreement);
      final terms = proposal.terms as SuccessionAgreementTerms;
      expect(terms.otherClaimantId, 'bob');
      expect(terms.supportingClaimantId, 'alice');
      expect(terms.yieldingClaimantId, 'bob');

      final beforeForged = session.gameState!;
      expect(
        () => session.submitGameCommand(
          'alice',
          GameCommandRequest.createPoliticalProposal(
            targetPlayerId: 'bob',
            proposalType: PoliticalProposalType.successionAgreement,
            supportingClaimantId: 'alice',
            yieldingClaimantId: 'carol',
            terms: 'Forged third-party claimant.',
          ),
        ),
        _politicalError(PoliticalError.invalidTerms),
      );
      expect(session.gameState, beforeForged);
    });

    test('rejects politicians acting outside the started game', () {
      final session = HostedGameSession(
        HostedGameSession.createLobby(
          lobbyId: 'not-started',
          hostId: 'alice',
          hostDisplayName: 'Alice',
          maxPlayers: 2,
          difficulty: GameDifficulty.medium,
          seed: 2026,
        ),
      );

      expect(
        () => session.submitGameCommand(
          'alice',
          GameCommandRequest.attemptRestoration(),
        ),
        throwsA(
          isA<HostedSessionException>().having(
            (e) => e.code,
            'code',
            NetworkErrorCode.gameNotStarted,
          ),
        ),
      );
    });
  });
}
