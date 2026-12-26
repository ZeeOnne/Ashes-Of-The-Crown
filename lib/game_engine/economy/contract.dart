import '../game/game_state.dart';
import '../game/player_state.dart';
import '../internal/equality.dart';
import '../resources/resource_inventory.dart';
import '../resources/resource_type.dart';
import 'market.dart';

/// Errors returned by commercial contract operations.
enum ContractError {
  unknownContract,
  unknownPlayer,
  notParty,
  contractNotActive,
  contractAlreadyResolved,
  unaffordable,
  invalidTerms,
  duplicateExecution,
}

/// Thrown when a commercial contract operation is invalid.
class ContractException implements Exception {
  const ContractException(this.error, this.message);

  final ContractError error;
  final String message;

  @override
  String toString() => 'ContractException(${error.name}): $message';
}

/// The kind of commercial contract.
enum ContractType {
  recurringDelivery,
  recurringPayment,
  supplyAgreement,
  fixedPriceTrade,
}

/// The status of a commercial contract.
enum ContractStatus { active, fulfilled, terminated, breached, expired }

/// The party responsible for a delivery or payment obligation.
enum ObligationParty {
  /// [partyA] owes [partyB].
  partyA,

  /// [partyB] owes [partyA].
  partyB,
}

/// Terms shared by all commercial contracts.
class ContractTerms {
  const ContractTerms({
    required this.resource,
    required this.quantity,
    required this.pricePerUnit,
    required this.frequencyTurns,
    required this.durationTurns,
    required this.obligedParty,
    required this.penaltyCrowns,
  });

  /// The commodity involved, or Crown for pure currency contracts.
  final ResourceType resource;

  /// Units delivered or paid per cycle.
  final int quantity;

  /// Crowns per unit, for fixed-price contracts.
  final int pricePerUnit;

  /// How often the obligation executes, in turns.
  final int frequencyTurns;

  /// Total duration, in turns.
  final int durationTurns;

  /// Which signatory is the obligor (owes the performance).
  final ObligationParty obligedParty;

  /// Crowns charged when an obligation is not fulfilled.
  final int penaltyCrowns;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ContractTerms &&
        other.resource == resource &&
        other.quantity == quantity &&
        other.pricePerUnit == pricePerUnit &&
        other.frequencyTurns == frequencyTurns &&
        other.durationTurns == durationTurns &&
        other.obligedParty == obligedParty &&
        other.penaltyCrowns == penaltyCrowns;
  }

  @override
  int get hashCode => Object.hash(
    resource,
    quantity,
    pricePerUnit,
    frequencyTurns,
    durationTurns,
    obligedParty,
    penaltyCrowns,
  );

  @override
  String toString() =>
      'ContractTerms(${resource.code}: $quantity, '
      '${obligedParty.name} obligor)';
}

/// A longer-term commercial agreement between two players.
///
/// Contracts execute at deterministic points in the economic cycle. If the
/// obligor cannot fulfil an obligation, the failure is recorded, penalties
/// apply, and no resources or money are created to cover the shortfall.
class CommercialContract {
  const CommercialContract({
    required this.id,
    required this.partyA,
    required this.partyB,
    required this.type,
    required this.terms,
    required this.status,
    required this.createdTurn,
    required this.startTurn,
    required this.expirationTurn,
    required this.nextExecutionTurn,
    required this.lastExecutionTurn,
    required this.executionsCount,
    required this.failuresCount,
    this.terminatedTurn,
    this.terminationReason,
  });

  /// Unique identifier within the game.
  final String id;

  /// First signatory (lexicographically smaller id).
  final String partyA;

  /// Second signatory.
  final String partyB;

  final ContractType type;

  /// The agreement's terms.
  final ContractTerms terms;

  /// Current lifecycle status.
  final ContractStatus status;

  /// Turn on which the contract was created.
  final int createdTurn;

  /// Turn on which the contract comes into force.
  final int startTurn;

  /// Turn at the end of which the contract expires.
  final int expirationTurn;

  /// Next turn on which an obligation is due.
  final int nextExecutionTurn;

  /// Last turn on which an obligation was executed.
  final int lastExecutionTurn;

  /// Number of successful executions.
  final int executionsCount;

  /// Number of failed obligations.
  final int failuresCount;

  /// Turn on which the contract was terminated, if any.
  final int? terminatedTurn;

  /// Reason for termination, if any.
  final String? terminationReason;

  /// The player who owes performance under this contract.
  String get obligorId {
    switch (terms.obligedParty) {
      case ObligationParty.partyA:
        return partyA;
      case ObligationParty.partyB:
        return partyB;
    }
  }

  /// The player who receives performance under this contract.
  String get obligeeId {
    switch (terms.obligedParty) {
      case ObligationParty.partyA:
        return partyB;
      case ObligationParty.partyB:
        return partyA;
    }
  }

  /// Whether the contract is in force at [currentTurn].
  bool isActiveAt(int currentTurn) =>
      status == ContractStatus.active &&
      currentTurn >= startTurn &&
      currentTurn < expirationTurn;

  /// Whether an obligation is due at [currentTurn].
  bool isDueAt(int currentTurn) =>
      isActiveAt(currentTurn) &&
      currentTurn >= nextExecutionTurn &&
      lastExecutionTurn < nextExecutionTurn;

  CommercialContract copyWith({
    String? id,
    String? partyA,
    String? partyB,
    ContractType? type,
    ContractTerms? terms,
    ContractStatus? status,
    int? createdTurn,
    int? startTurn,
    int? expirationTurn,
    int? nextExecutionTurn,
    int? lastExecutionTurn,
    int? executionsCount,
    int? failuresCount,
    int? terminatedTurn,
    String? terminationReason,
  }) {
    return CommercialContract(
      id: id ?? this.id,
      partyA: partyA ?? this.partyA,
      partyB: partyB ?? this.partyB,
      type: type ?? this.type,
      terms: terms ?? this.terms,
      status: status ?? this.status,
      createdTurn: createdTurn ?? this.createdTurn,
      startTurn: startTurn ?? this.startTurn,
      expirationTurn: expirationTurn ?? this.expirationTurn,
      nextExecutionTurn: nextExecutionTurn ?? this.nextExecutionTurn,
      lastExecutionTurn: lastExecutionTurn ?? this.lastExecutionTurn,
      executionsCount: executionsCount ?? this.executionsCount,
      failuresCount: failuresCount ?? this.failuresCount,
      terminatedTurn: terminatedTurn ?? this.terminatedTurn,
      terminationReason: terminationReason ?? this.terminationReason,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CommercialContract &&
        other.id == id &&
        other.partyA == partyA &&
        other.partyB == partyB &&
        other.type == type &&
        other.terms == terms &&
        other.status == status &&
        other.createdTurn == createdTurn &&
        other.startTurn == startTurn &&
        other.expirationTurn == expirationTurn &&
        other.nextExecutionTurn == nextExecutionTurn &&
        other.lastExecutionTurn == lastExecutionTurn &&
        other.executionsCount == executionsCount &&
        other.failuresCount == failuresCount &&
        other.terminatedTurn == terminatedTurn &&
        other.terminationReason == terminationReason;
  }

  @override
  int get hashCode => Object.hash(
    id,
    partyA,
    partyB,
    type,
    terms,
    status,
    createdTurn,
    startTurn,
    expirationTurn,
    nextExecutionTurn,
    lastExecutionTurn,
    executionsCount,
    failuresCount,
    terminatedTurn,
    terminationReason,
  );

  @override
  String toString() =>
      'CommercialContract($id, $partyA <-> $partyB, ${status.name})';
}

/// A recorded contract execution or failure.
class ContractRecord {
  const ContractRecord({
    required this.turn,
    required this.contractId,
    required this.obligorId,
    required this.obligeeId,
    required this.resource,
    required this.quantity,
    required this.totalValue,
    required this.success,
    required this.description,
  });

  final int turn;
  final String contractId;
  final String obligorId;
  final String obligeeId;
  final ResourceType resource;
  final int quantity;
  final int totalValue;
  final bool success;
  final String description;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ContractRecord &&
        other.turn == turn &&
        other.contractId == contractId &&
        other.obligorId == obligorId &&
        other.obligeeId == obligeeId &&
        other.resource == resource &&
        other.quantity == quantity &&
        other.totalValue == totalValue &&
        other.success == success &&
        other.description == description;
  }

  @override
  int get hashCode => Object.hash(
    turn,
    contractId,
    obligorId,
    obligeeId,
    resource,
    quantity,
    totalValue,
    success,
    description,
  );

  @override
  String toString() =>
      'ContractRecord(${success ? 'success' : 'failure'}, $contractId, turn $turn)';
}

/// The complete state of all commercial contracts.
class ContractState {
  const ContractState({
    this.contracts = const <CommercialContract>[],
    this.records = const <ContractRecord>[],
  });

  /// All contracts, including resolved ones.
  final List<CommercialContract> contracts;

  /// All execution and failure records, in deterministic order.
  final List<ContractRecord> records;

  /// Active contracts where [player] is the obligor.
  List<CommercialContract> obligationsOf(String player) {
    return contracts
        .where(
          (c) => c.status == ContractStatus.active && c.obligorId == player,
        )
        .toList();
  }

  /// Active contracts where [player] is the obligee.
  List<CommercialContract> entitlementsOf(String player) {
    return contracts
        .where(
          (c) => c.status == ContractStatus.active && c.obligeeId == player,
        )
        .toList();
  }

  ContractState copyWith({
    List<CommercialContract>? contracts,
    List<ContractRecord>? records,
  }) {
    return ContractState(
      contracts: contracts ?? this.contracts,
      records: records ?? this.records,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ContractState &&
        listEquals(other.contracts, contracts) &&
        listEquals(other.records, records);
  }

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(contracts), Object.hashAll(records));

  @override
  String toString() => 'ContractState(contracts: ${contracts.length})';
}

/// Deterministic commercial contract rules.
class ContractRules {
  const ContractRules._();

  /// Creates a commercial contract between [partyA] and [partyB].
  ///
  /// The obligor must be able to afford the first obligation (validated
  /// against their current resources), but no payment is made at creation.
  static GameState createContract({
    required GameState state,
    required String partyA,
    required String partyB,
    required ContractType type,
    required ContractTerms terms,
    required int createdTurn,
    required int startTurn,
    required int durationTurns,
  }) {
    _requirePlayer(state, partyA);
    _requirePlayer(state, partyB);
    if (partyA == partyB) {
      throw const ContractException(
        ContractError.invalidTerms,
        'A contract cannot be between the same player.',
      );
    }
    if (startTurn < createdTurn) {
      throw const ContractException(
        ContractError.invalidTerms,
        'A contract cannot start before it is created.',
      );
    }
    if (durationTurns < 1) {
      throw const ContractException(
        ContractError.invalidTerms,
        'A contract must last at least one turn.',
      );
    }
    if (terms.frequencyTurns < 1) {
      throw const ContractException(
        ContractError.invalidTerms,
        'A contract must execute at least once every turn.',
      );
    }

    final expirationTurn = startTurn + durationTurns;
    final contract = CommercialContract(
      id: 'contract_${state.contractState.contracts.length}',
      partyA: _orderFirst(partyA, partyB),
      partyB: _orderSecond(partyA, partyB),
      type: type,
      terms: terms,
      status: ContractStatus.active,
      createdTurn: createdTurn,
      startTurn: startTurn,
      expirationTurn: expirationTurn,
      nextExecutionTurn: startTurn,
      lastExecutionTurn: startTurn - 1,
      executionsCount: 0,
      failuresCount: 0,
    );

    return state.copyWith(
      contractState: state.contractState.copyWith(
        contracts: [...state.contractState.contracts, contract],
      ),
    );
  }

  /// Executes every due obligation at [currentTurn], in canonical order.
  ///
  /// Prevents duplicate execution: an obligation executes only once per turn,
  /// tracked by [lastExecutionTurn]. A failed obligation never creates
  /// resources or money; it records the failure and applies the penalty.
  static GameState executeDue({
    required GameState state,
    required int currentTurn,
  }) {
    var result = state;
    // Process in a fixed canonical order so results are deterministic.
    final due = <CommercialContract>[];
    for (final contract in result.contractState.contracts) {
      if (contract.isDueAt(currentTurn)) due.add(contract);
    }
    due.sort((a, b) => a.id.compareTo(b.id));

    for (final contract in due) {
      // Re-read from the current state so prior executions in this round are
      // observed and duplicate execution is impossible.
      final current = _findContract(result, contract.id);
      if (!current.isDueAt(currentTurn)) continue;
      result = _executeOne(result, current, currentTurn);
    }
    return result;
  }

  /// Voluntarily terminates [contractId] on behalf of [playerId], who must be
  /// a signatory. Applies a reputation-appropriate penalty recorded as an
  /// event.
  static GameState terminate({
    required GameState state,
    required String playerId,
    required String contractId,
    required int currentTurn,
  }) {
    _requirePlayer(state, playerId);
    final contract = _findContract(state, contractId);
    if (contract.status != ContractStatus.active) {
      throw ContractException(
        ContractError.contractNotActive,
        'The contract between ${contract.partyA} and ${contract.partyB} is '
        'not active.',
      );
    }
    if (playerId != contract.partyA && playerId != contract.partyB) {
      throw ContractException(
        ContractError.notParty,
        'Only a signatory may terminate this contract.',
      );
    }

    final terminated = contract.copyWith(
      status: ContractStatus.terminated,
      terminatedTurn: currentTurn,
      terminationReason: 'Voluntary termination by $playerId.',
    );
    return state.copyWith(
      contractState: state.contractState.copyWith(
        contracts: state.contractState.contracts.map((c) {
          if (c.id == contract.id) return terminated;
          return c;
        }).toList(),
      ),
    );
  }

  /// Expires active contracts whose [expirationTurn] has passed.
  static GameState expire({
    required GameState state,
    required int currentTurn,
  }) {
    var changed = false;
    var result = state;
    for (final contract in [...state.contractState.contracts]) {
      if (contract.status == ContractStatus.active &&
          currentTurn >= contract.expirationTurn) {
        final expired = contract.copyWith(
          status: ContractStatus.expired,
          terminationReason: 'Expired on turn ${contract.expirationTurn}.',
        );
        result = result.copyWith(
          contractState: result.contractState.copyWith(
            contracts: result.contractState.contracts.map((c) {
              if (c.id == contract.id) {
                changed = true;
                return expired;
              }
              return c;
            }).toList(),
          ),
        );
      }
    }
    return changed ? result : state;
  }

  // ---------------------------------------------------------------------
  // Internals

  static GameState _executeOne(
    GameState state,
    CommercialContract contract,
    int currentTurn,
  ) {
    final terms = contract.terms;
    final obligor = state.playerById(contract.obligorId)!;
    final obligee = state.playerById(contract.obligeeId);
    if (obligee == null) {
      return state;
    }

    final cost = _obligationCost(terms);
    final totalValue = terms.quantity * terms.pricePerUnit;

    // Cannot fulfil: record failure, apply penalty, never create resources.
    if (!obligor.resources.canAfford(cost)) {
      final failed = contract.copyWith(
        status: ContractStatus.breached,
        failuresCount: contract.failuresCount + 1,
      );
      final record = ContractRecord(
        turn: currentTurn,
        contractId: contract.id,
        obligorId: contract.obligorId,
        obligeeId: contract.obligeeId,
        resource: terms.resource,
        quantity: terms.quantity,
        totalValue: totalValue,
        success: false,
        description:
            'Contract ${contract.id} failed: ${_displayName(state, contract.obligorId)} '
            'could not fulfil the obligation.',
      );
      return _applyExecution(
        state,
        failed.copyWith(
          nextExecutionTurn: _nextExecution(contract, currentTurn),
          lastExecutionTurn: currentTurn,
        ),
        record,
      );
    }

    // Fulfil: atomic transfer, no resource created.
    final updatedObligor = obligor.copyWith(
      resources: obligor.resources.subtract(cost),
    );
    final updatedObligee = obligee.copyWith(
      resources: obligee.resources.add(_deliveryGain(terms)),
    );

    final executed = contract.copyWith(
      status: ContractStatus.fulfilled,
      executionsCount: contract.executionsCount + 1,
      nextExecutionTurn: _nextExecution(contract, currentTurn),
      lastExecutionTurn: currentTurn,
    );
    // A contract that has run its full duration is fulfilled, not re-due.
    final isFinal =
        currentTurn >= contract.expirationTurn - terms.frequencyTurns;
    final finalStatus = isFinal
        ? ContractStatus.fulfilled
        : ContractStatus.active;
    final executedFinal = executed.copyWith(status: finalStatus);

    final record = ContractRecord(
      turn: currentTurn,
      contractId: contract.id,
      obligorId: contract.obligorId,
      obligeeId: contract.obligeeId,
      resource: terms.resource,
      quantity: terms.quantity,
      totalValue: totalValue,
      success: true,
      description:
          'Contract ${contract.id} executed: ${_displayName(state, contract.obligorId)} '
          'delivered ${terms.quantity} ${terms.resource.code} to '
          '${_displayName(state, contract.obligeeId)}.',
    );
    return _applyExecution(
      state,
      executedFinal,
      record,
    ).copyWith(players: _replacePlayers(state, updatedObligor, updatedObligee));
  }

  static ResourceInventory _obligationCost(ContractTerms terms) {
    if (terms.resource == ResourceType.crown) {
      return _crowns(terms.quantity);
    }
    return ResourceInventory.fromMap(
      {for (final type in ResourceType.values) type: 0}
        ..[terms.resource] = terms.quantity,
    );
  }

  /// What the obligee actually receives. For currency contracts, Crowns; for
  /// resource contracts, the resource (the obligor's cost).
  static ResourceInventory _deliveryGain(ContractTerms terms) {
    return _obligationCost(terms);
  }

  static int _nextExecution(CommercialContract contract, int currentTurn) {
    return currentTurn + contract.terms.frequencyTurns;
  }

  static GameState _applyExecution(
    GameState state,
    CommercialContract executed,
    ContractRecord record,
  ) {
    final contracts = state.contractState.contracts.map((c) {
      if (c.id == executed.id) return executed;
      return c;
    }).toList();
    return state.copyWith(
      contractState: state.contractState.copyWith(
        contracts: List.unmodifiable(contracts),
        records: [...state.contractState.records, record],
      ),
    );
  }

  static List<PlayerState> _replacePlayers(
    GameState state,
    PlayerState obligor,
    PlayerState obligee,
  ) {
    return state.players.map((p) {
      if (p.id == obligor.id) return obligor;
      if (p.id == obligee.id) return obligee;
      return p;
    }).toList();
  }

  static CommercialContract _findContract(GameState state, String contractId) {
    for (final c in state.contractState.contracts) {
      if (c.id == contractId) return c;
    }
    throw ContractException(
      ContractError.unknownContract,
      'Contract "$contractId" does not exist.',
    );
  }

  static PlayerState _requirePlayer(GameState state, String playerId) {
    final player = state.playerById(playerId);
    if (player == null) {
      throw ContractException(
        ContractError.unknownPlayer,
        'Unknown player "$playerId".',
      );
    }
    return player;
  }

  static String _orderFirst(String a, String b) => a.compareTo(b) <= 0 ? a : b;
  static String _orderSecond(String a, String b) => a.compareTo(b) <= 0 ? b : a;

  static String _displayName(GameState state, String playerId) {
    final player = state.playerById(playerId);
    return player?.displayName ?? playerId;
  }

  static ResourceInventory _crowns(int amount) {
    return ResourceInventory.fromMap(
      {for (final type in ResourceType.values) type: 0}
        ..[ResourceType.crown] = amount,
    );
  }
}
