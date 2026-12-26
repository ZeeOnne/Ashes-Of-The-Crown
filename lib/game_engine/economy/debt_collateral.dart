import '../game/game_state.dart';
import '../game/player_state.dart';
import '../internal/equality.dart';

/// Errors returned by debt and collateral operations.
enum DebtError {
  unknownAgreement,
  unknownPlayer,
  notParty,
  agreementNotActive,
  collateralNotOwned,
  insufficientCollateral,
  defaultNotFound,
  alreadySeized,
}

/// Thrown when a debt/collateral operation is invalid.
class DebtException implements Exception {
  const DebtException(this.error, this.message);

  final DebtError error;
  final String message;

  @override
  String toString() => 'DebtException(${error.name}): $message';
}

/// The type of collateral securing an obligation.
enum CollateralType { building, treasury }

/// The status of a collateral agreement.
enum CollateralStatus { active, seized, released }

/// The kind of default.
enum DefaultType { loanDefault, contractDefault, maintenanceDefault }

/// A collateral agreement securing a loan or contract.
///
/// Collateral is explicitly pledged and ownership is never silently
/// transferred. On default, the pledged asset may be seized under explicitly
/// defined rules and its value applied to the debt.
class CollateralAgreement {
  const CollateralAgreement({
    required this.id,
    required this.loanId,
    required this.pledgorId,
    required this.pledgeeId,
    required this.type,
    required this.collateralId,
    required this.collateralValue,
    required this.securedAmount,
    required this.status,
    required this.createdTurn,
    this.seizedTurn,
    this.releaseTurn,
    this.seizureReason,
  });

  final String id;
  final String loanId;
  final String pledgorId;
  final String pledgeeId;
  final CollateralType type;
  final String collateralId;
  final int collateralValue;
  final int securedAmount;
  final CollateralStatus status;
  final int createdTurn;
  final int? seizedTurn;
  final int? releaseTurn;
  final String? seizureReason;

  bool get isActive => status == CollateralStatus.active;
  bool get isSeized => status == CollateralStatus.seized;
  bool get isReleased => status == CollateralStatus.released;

  CollateralAgreement copyWith({
    String? id,
    String? loanId,
    String? pledgorId,
    String? pledgeeId,
    CollateralType? type,
    String? collateralId,
    int? collateralValue,
    int? securedAmount,
    CollateralStatus? status,
    int? createdTurn,
    int? seizedTurn,
    int? releaseTurn,
    String? seizureReason,
  }) {
    return CollateralAgreement(
      id: id ?? this.id,
      loanId: loanId ?? this.loanId,
      pledgorId: pledgorId ?? this.pledgorId,
      pledgeeId: pledgeeId ?? this.pledgeeId,
      type: type ?? this.type,
      collateralId: collateralId ?? this.collateralId,
      collateralValue: collateralValue ?? this.collateralValue,
      securedAmount: securedAmount ?? this.securedAmount,
      status: status ?? this.status,
      createdTurn: createdTurn ?? this.createdTurn,
      seizedTurn: seizedTurn ?? this.seizedTurn,
      releaseTurn: releaseTurn ?? this.releaseTurn,
      seizureReason: seizureReason ?? this.seizureReason,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CollateralAgreement &&
        other.id == id &&
        other.loanId == loanId &&
        other.pledgorId == pledgorId &&
        other.pledgeeId == pledgeeId &&
        other.type == type &&
        other.collateralId == collateralId &&
        other.collateralValue == collateralValue &&
        other.securedAmount == securedAmount &&
        other.status == status &&
        other.createdTurn == createdTurn &&
        other.seizedTurn == seizedTurn &&
        other.releaseTurn == releaseTurn &&
        other.seizureReason == seizureReason;
  }

  @override
  int get hashCode => Object.hash(
    id,
    loanId,
    pledgorId,
    pledgeeId,
    type,
    collateralId,
    collateralValue,
    securedAmount,
    status,
    createdTurn,
    seizedTurn,
    releaseTurn,
    seizureReason,
  );

  @override
  String toString() =>
      'CollateralAgreement($id, $collateralId secures $securedAmount CR, ${status.name})';
}

/// A recorded default event.
class DefaultRecord {
  const DefaultRecord({
    required this.turn,
    required this.playerId,
    required this.type,
    required this.relatedId,
    required this.amount,
    required this.consequence,
  });

  final int turn;
  final String playerId;
  final DefaultType type;
  final String relatedId;
  final int amount;
  final String consequence;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is DefaultRecord &&
        other.turn == turn &&
        other.playerId == playerId &&
        other.type == type &&
        other.relatedId == relatedId &&
        other.amount == amount &&
        other.consequence == consequence;
  }

  @override
  int get hashCode =>
      Object.hash(turn, playerId, type, relatedId, amount, consequence);

  @override
  String toString() => 'DefaultRecord($playerId, ${type.name}, turn $turn)';
}

/// The complete state of debt, collateral, and defaults.
class DebtState {
  const DebtState({
    this.collateral = const <CollateralAgreement>[],
    this.defaults = const <DefaultRecord>[],
  });

  final List<CollateralAgreement> collateral;
  final List<DefaultRecord> defaults;

  List<CollateralAgreement> activeCollateralOf(String player) {
    return collateral
        .where((c) => c.pledgorId == player && c.isActive)
        .toList();
  }

  DebtState copyWith({
    List<CollateralAgreement>? collateral,
    List<DefaultRecord>? defaults,
  }) {
    return DebtState(
      collateral: collateral ?? this.collateral,
      defaults: defaults ?? this.defaults,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is DebtState &&
        listEquals(other.collateral, collateral) &&
        listEquals(other.defaults, defaults);
  }

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(collateral), Object.hashAll(defaults));

  @override
  String toString() =>
      'DebtState(collateral: ${collateral.length}, defaults: ${defaults.length})';
}

/// Deterministic debt, collateral, and default rules.
class DebtRules {
  const DebtRules._();

  /// Pledges [collateralId] of [type] worth [collateralValue] Crowns to secure
  /// [loanId] for [securedAmount] Crowns.
  ///
  /// The pledgor must own the collateral. Ownership is not transferred;
  /// the agreement merely records the pledge.
  static GameState pledgeCollateral({
    required GameState state,
    required String playerId,
    required String loanId,
    required CollateralType type,
    required String collateralId,
    required int collateralValue,
    required int securedAmount,
    required int createdTurn,
  }) {
    _requirePlayer(state, playerId);
    if (collateralValue < 1) {
      throw const DebtException(
        DebtError.insufficientCollateral,
        'Collateral value must be positive.',
      );
    }
    if (securedAmount < 1) {
      throw const DebtException(
        DebtError.insufficientCollateral,
        'Secured amount must be positive.',
      );
    }
    _verifyCollateralOwnership(state, playerId, type, collateralId);

    final agreement = CollateralAgreement(
      id: 'collateral_${state.debtState.collateral.length}',
      loanId: loanId,
      pledgorId: playerId,
      pledgeeId: _loanLender(state, loanId),
      type: type,
      collateralId: collateralId,
      collateralValue: collateralValue,
      securedAmount: securedAmount,
      status: CollateralStatus.active,
      createdTurn: createdTurn,
    );
    return state.copyWith(
      debtState: state.debtState.copyWith(
        collateral: [...state.debtState.collateral, agreement],
      ),
    );
  }

  /// Handles a default by [playerId] on [relatedId] of [type] at [turn].
  ///
  /// Records the default, applies documented consequences, and seizes active
  /// collateral up to the defaulted amount. Never creates resources or money.
  static GameState handleDefault({
    required GameState state,
    required String playerId,
    required DefaultType type,
    required String relatedId,
    required int amount,
    required int turn,
  }) {
    _requirePlayer(state, playerId);
    final consequence = _defaultConsequence(type, relatedId, amount);

    var result = state;
    var remaining = amount;
    final active = result.debtState.activeCollateralOf(playerId)
      ..sort((a, b) => b.collateralValue.compareTo(a.collateralValue));
    for (final agreement in active) {
      if (remaining <= 0) break;
      final seized = agreement.copyWith(
        status: CollateralStatus.seized,
        seizedTurn: turn,
        seizureReason: 'Seized to cover $type default of $amount CR.',
      );
      result = result.copyWith(
        debtState: result.debtState.copyWith(
          collateral: result.debtState.collateral.map((c) {
            if (c.id == agreement.id) return seized;
            return c;
          }).toList(),
        ),
      );
      remaining -= agreement.collateralValue;
    }

    result = result.copyWith(
      debtState: result.debtState.copyWith(
        defaults: [
          ...result.debtState.defaults,
          DefaultRecord(
            turn: turn,
            playerId: playerId,
            type: type,
            relatedId: relatedId,
            amount: amount,
            consequence: consequence,
          ),
        ],
      ),
    );
    return result;
  }

  /// Releases collateral [agreementId] when the secured obligation is settled.
  ///
  /// Only the pledgee may release, and only when the agreement is active.
  static GameState releaseCollateral({
    required GameState state,
    required String playerId,
    required String agreementId,
    required int turn,
  }) {
    _requirePlayer(state, playerId);
    final agreement = _findAgreement(state, agreementId);
    if (!agreement.isActive) {
      throw DebtException(
        DebtError.agreementNotActive,
        'Collateral agreement $agreementId is not active.',
      );
    }
    if (playerId != agreement.pledgeeId) {
      throw const DebtException(
        DebtError.notParty,
        'Only the pledgee may release collateral.',
      );
    }
    final released = agreement.copyWith(
      status: CollateralStatus.released,
      releaseTurn: turn,
    );
    return state.copyWith(
      debtState: state.debtState.copyWith(
        collateral: state.debtState.collateral.map((c) {
          if (c.id == agreementId) return released;
          return c;
        }).toList(),
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Internals

  static String _defaultConsequence(
    DefaultType type,
    String relatedId,
    int amount,
  ) {
    switch (type) {
      case DefaultType.loanDefault:
        return 'Defaulted on loan $relatedId; $amount CR owed. Credit reputation '
            'reduced; collateral may be seized.';
      case DefaultType.contractDefault:
        return 'Breached contract $relatedId; $amount CR penalty. Diplomatic '
            'reputation reduced.';
      case DefaultType.maintenanceDefault:
        return 'Could not pay maintenance; buildings may be liquidated.';
    }
  }

  static String _loanLender(GameState state, String loanId) {
    for (final loan in state.bankingState.loans) {
      if (loan.id == loanId) return loan.lenderId;
    }
    return '';
  }

  static void _verifyCollateralOwnership(
    GameState state,
    String playerId,
    CollateralType type,
    String collateralId,
  ) {
    switch (type) {
      case CollateralType.building:
        var owned = false;
        for (final territory in state.territories) {
          if (territory.ownerId != playerId) continue;
          for (final settlement in territory.settlements) {
            if (settlement.id == collateralId) {
              owned = true;
              break;
            }
          }
          if (owned) break;
        }
        if (!owned) {
          throw DebtException(
            DebtError.collateralNotOwned,
            '$playerId does not own settlement "$collateralId".',
          );
        }
      case CollateralType.treasury:
        final player = state.playerById(playerId);
        if (player == null) {
          throw DebtException(
            DebtError.collateralNotOwned,
            'Unknown player "$playerId".',
          );
        }
    }
  }

  static PlayerState _requirePlayer(GameState state, String playerId) {
    final player = state.playerById(playerId);
    if (player == null) {
      throw DebtException(
        DebtError.unknownPlayer,
        'Unknown player "$playerId".',
      );
    }
    return player;
  }

  static CollateralAgreement _findAgreement(
    GameState state,
    String agreementId,
  ) {
    for (final c in state.debtState.collateral) {
      if (c.id == agreementId) return c;
    }
    throw DebtException(
      DebtError.unknownAgreement,
      'Collateral agreement "$agreementId" does not exist.',
    );
  }
}
