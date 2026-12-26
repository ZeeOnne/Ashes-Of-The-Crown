import 'dart:convert';

import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _roundTripJson(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

void main() {
  group('Political command payloads — round trip', () {
    List<GameCommandRequest> requests() => <GameCommandRequest>[
      GameCommandRequest.establishClaim(claimType: ClaimType.dynastic),
      GameCommandRequest.strengthenClaim(),
      GameCommandRequest.challengeClaim(claimId: 'claim_0'),
      GameCommandRequest.withdrawClaim(),
      GameCommandRequest.requestRecognition(targetPlayerId: 'bob'),
      GameCommandRequest.negotiateCouncilEstate(
        estateId: EstateId.nobility,
        concession: 'Tax relief for the old houses.',
      ),
      GameCommandRequest.createPoliticalProposal(
        targetPlayerId: 'bob',
        proposalType: PoliticalProposalType.recognition,
        influenceOffered: 2,
        expirationTurn: 4,
      ),
      GameCommandRequest.createPoliticalProposal(
        targetPlayerId: 'bob',
        proposalType: PoliticalProposalType.councilSupport,
        estateId: EstateId.clergy,
        concession: 'Restore temple privileges.',
      ),
      GameCommandRequest.createPoliticalProposal(
        targetPlayerId: 'bob',
        proposalType: PoliticalProposalType.concession,
        influenceGranted: 1,
        commitment: 'Support the border charter.',
      ),
      GameCommandRequest.createPoliticalProposal(
        targetPlayerId: 'bob',
        proposalType: PoliticalProposalType.successionAgreement,
        supportingClaimantId: 'alice',
        yieldingClaimantId: 'bob',
        terms: 'Bob yields in exchange for the northern march.',
      ),
      GameCommandRequest.createPoliticalProposal(
        targetPlayerId: 'bob',
        proposalType: PoliticalProposalType.constitutionalSettlement,
        estateId: EstateId.merchantHouses,
        settlement: 'A charter of free trade.',
      ),
      GameCommandRequest.createPoliticalProposal(
        targetPlayerId: 'bob',
        proposalType: PoliticalProposalType.coronation,
      ),
      GameCommandRequest.acceptPoliticalProposal(proposalId: 'proposal_0'),
      GameCommandRequest.rejectPoliticalProposal(proposalId: 'proposal_1'),
      GameCommandRequest.withdrawPoliticalProposal(proposalId: 'proposal_2'),
      GameCommandRequest.endorseClaimant(claimId: 'claim_0'),
      GameCommandRequest.proposeSuccessionAgreement(
        targetPlayerId: 'bob',
        supportingClaimantId: 'alice',
        yieldingClaimantId: 'bob',
        terms: 'Bob yields in exchange for the northern march.',
        expirationTurn: 6,
      ),
      GameCommandRequest.attemptRestoration(),
    ];

    test('every political command round-trips through JSON', () {
      for (final request in requests()) {
        final json = _roundTripJson(request.toJson());
        final decoded = GameCommandRequest.fromJson(json);

        expect(decoded.kind, request.kind);
        expect(decoded.payload.runtimeType, request.payload.runtimeType);
        expect(decoded.toJson(), request.toJson());
      }
    });

    test('every political command maps to its expected kind', () {
      final expected = <GameCommandRequest, GameCommandKind>{
        GameCommandRequest.establishClaim(claimType: ClaimType.dynastic):
            GameCommandKind.establishClaim,
        GameCommandRequest.strengthenClaim(): GameCommandKind.strengthenClaim,
        GameCommandRequest.challengeClaim(claimId: 'claim_0'):
            GameCommandKind.challengeClaim,
        GameCommandRequest.withdrawClaim(): GameCommandKind.withdrawClaim,
        GameCommandRequest.requestRecognition(targetPlayerId: 'bob'):
            GameCommandKind.requestRecognition,
        GameCommandRequest.negotiateCouncilEstate(
          estateId: EstateId.nobility,
          concession: 'Tax relief.',
        ): GameCommandKind.negotiateCouncilEstate,
        GameCommandRequest.createPoliticalProposal(
          targetPlayerId: 'bob',
          proposalType: PoliticalProposalType.concession,
          influenceGranted: 1,
          commitment: 'Support.',
        ): GameCommandKind.createPoliticalProposal,
        GameCommandRequest.acceptPoliticalProposal(proposalId: 'proposal_0'):
            GameCommandKind.acceptPoliticalProposal,
        GameCommandRequest.rejectPoliticalProposal(proposalId: 'proposal_0'):
            GameCommandKind.rejectPoliticalProposal,
        GameCommandRequest.withdrawPoliticalProposal(proposalId: 'proposal_0'):
            GameCommandKind.withdrawPoliticalProposal,
        GameCommandRequest.endorseClaimant(claimId: 'claim_0'):
            GameCommandKind.endorseClaimant,
        GameCommandRequest.proposeSuccessionAgreement(
          targetPlayerId: 'bob',
          supportingClaimantId: 'alice',
          yieldingClaimantId: 'bob',
          terms: 'Terms.',
        ): GameCommandKind.proposeSuccessionAgreement,
        GameCommandRequest.attemptRestoration():
            GameCommandKind.attemptRestoration,
      };

      for (final entry in expected.entries) {
        expect(entry.key.kind, entry.value);
        expect(entry.key.payload.kind, entry.value);
      }
    });

    test('payloads carry intentions only, never outcomes or balances', () {
      const forbidden = <String>{
        'legitimacy',
        'influence',
        'cost',
        'result',
        'outcome',
        'accepted',
        'crowned',
        'strength',
        'satisfaction',
        'proposerId',
        'receiverId',
      };

      for (final request in requests()) {
        final json = _roundTripJson(request.toJson());
        for (final key in json.keys) {
          expect(
            forbidden.contains(key),
            isFalse,
            reason: '${request.kind.name} unexpectedly serialized $key',
          );
        }
      }
    });
  });

  group('Political command payloads — validation', () {
    test('rejects malformed identifiers and unsupported enum values', () {
      expect(
        () => GameCommandRequest.fromJson(const <String, Object?>{
          'kind': 'challengeClaim',
          'claimId': '   ',
        }),
        throwsArgumentError,
      );
      expect(
        () => GameCommandRequest.fromJson(const <String, Object?>{
          'kind': 'challengeClaim',
        }),
        throwsArgumentError,
      );
      expect(
        () => GameCommandRequest.fromJson(const <String, Object?>{
          'kind': 'requestRecognition',
          'targetPlayerId': '',
        }),
        throwsArgumentError,
      );
      expect(
        () => GameCommandRequest.fromJson(const <String, Object?>{
          'kind': 'establishClaim',
          'claimType': 'divineRight',
        }),
        throwsArgumentError,
      );
      expect(
        () => GameCommandRequest.fromJson(const <String, Object?>{
          'kind': 'negotiateCouncilEstate',
          'estateId': 'peasantry',
          'concession': 'Bread.',
        }),
        throwsArgumentError,
      );
      expect(
        () => GameCommandRequest.fromJson(const <String, Object?>{
          'kind': 'negotiateCouncilEstate',
          'estateId': 'clergy',
          'concession': '',
        }),
        throwsArgumentError,
      );
      expect(
        () => GameCommandRequest.fromJson(const <String, Object?>{
          'kind': 'acceptPoliticalProposal',
          'proposalId': '',
        }),
        throwsArgumentError,
      );
      expect(
        () => GameCommandRequest.fromJson(const <String, Object?>{
          'kind': 'proposeSuccessionAgreement',
          'targetPlayerId': 'bob',
          'supportingClaimantId': 'alice',
          'yieldingClaimantId': 'alice',
          'terms': 'Terms.',
        }),
        throwsArgumentError,
      );
    });

    test('rejects forged outcome and balance fields in JSON', () {
      expect(
        () => GameCommandRequest.fromJson(const <String, Object?>{
          'kind': 'establishClaim',
          'claimType': 'dynastic',
          'legitimacy': 100,
        }),
        throwsArgumentError,
      );
      expect(
        () => GameCommandRequest.fromJson(const <String, Object?>{
          'kind': 'requestRecognition',
          'targetPlayerId': 'bob',
          'influence': 999,
        }),
        throwsArgumentError,
      );
      expect(
        () => GameCommandRequest.fromJson(const <String, Object?>{
          'kind': 'createPoliticalProposal',
          'targetPlayerId': 'bob',
          'proposalType': 'recognition',
          'influenceOffered': 1,
          'outcome': 'accepted',
        }),
        throwsArgumentError,
      );
      expect(
        () => GameCommandRequest.fromJson(const <String, Object?>{
          'kind': 'attemptRestoration',
          'crowned': true,
        }),
        throwsArgumentError,
      );
    });

    test('rejects proposal fields that do not match the proposal type', () {
      expect(
        () => GameCommandRequest.fromJson(const <String, Object?>{
          'kind': 'createPoliticalProposal',
          'targetPlayerId': 'bob',
          'proposalType': 'recognition',
          'influenceOffered': 1,
          'commitment': 'Not valid for recognition.',
        }),
        throwsArgumentError,
      );
      expect(
        () => GameCommandRequest.fromJson(const <String, Object?>{
          'kind': 'createPoliticalProposal',
          'targetPlayerId': 'bob',
          'proposalType': 'recognition',
        }),
        throwsArgumentError,
      );
      expect(
        () => GameCommandRequest.fromJson(const <String, Object?>{
          'kind': 'createPoliticalProposal',
          'targetPlayerId': 'bob',
          'proposalType': 'concession',
          'influenceGranted': 0,
          'commitment': 'Too cheap.',
        }),
        throwsArgumentError,
      );
      expect(
        () => GameCommandRequest.fromJson(const <String, Object?>{
          'kind': 'createPoliticalProposal',
          'targetPlayerId': 'bob',
          'proposalType': 'constitution',
        }),
        throwsArgumentError,
      );
      expect(
        () => GameCommandRequest.fromJson(const <String, Object?>{
          'kind': 'createPoliticalProposal',
          'targetPlayerId': 'bob',
          'proposalType': 'coronation',
          'expirationTurn': 0,
        }),
        throwsArgumentError,
      );
    });

    test('direct payload constructors validate malformed intentions', () {
      expect(() => ChallengeClaimPayload(claimId: ' '), throwsArgumentError);
      expect(
        () => NegotiateCouncilEstatePayload(
          estateId: EstateId.clergy,
          concession: ' ',
        ),
        throwsArgumentError,
      );
      expect(
        () => CreatePoliticalProposalPayload(
          targetPlayerId: 'bob',
          proposalType: PoliticalProposalType.concession,
          influenceGranted: 0,
          commitment: 'Too cheap.',
        ),
        throwsArgumentError,
      );
      expect(
        () => ProposeSuccessionAgreementPayload(
          targetPlayerId: 'bob',
          supportingClaimantId: 'alice',
          yieldingClaimantId: 'alice',
          terms: 'Terms.',
        ),
        throwsArgumentError,
      );
    });
  });
}
