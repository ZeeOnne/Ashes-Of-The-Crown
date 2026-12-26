import '../internal/equality.dart';

import 'package:ashes_of_the_crown/game_engine/game_engine.dart';

import 'banking.dart';
import 'contract.dart';
import 'debt_collateral.dart';
import 'economic_events.dart';
import 'economic_state.dart';
import 'market.dart';
import 'market_rules.dart';
import 'player_trade.dart';

/// The documented order in which the advanced economy is resolved each round:
///
/// 1. Generate economic events for the turn.
/// 2. Replenish market stock from regional production.
/// 3. Adjust market prices from supply/demand, transactions and events.
/// 4. Execute due commercial contracts.
/// 5. Apply loan interest.
/// 6. Process scheduled loan repayments (defaults recorded).
/// 7. Resolve defaults (collateral seizure).
/// 8. Record the economic report.
///
/// Production, maintenance and market income continue to be resolved by
/// [EconomicCycle] before this resolution, and diplomacy and military upkeep
/// resolve after it (see [TurnManager]).
class EconomicResolution {
  const EconomicResolution({
    required this.state,
    required this.events,
    this.contractRecords = const <ContractRecord>[],
    this.defaults = const <DefaultRecord>[],
    this.interestCharges = 0,
    this.repayments = 0,
  });

  final GameState state;
  final List<EconomicEvent> events;
  final List<ContractRecord> contractRecords;
  final List<DefaultRecord> defaults;
  final int interestCharges;
  final int repayments;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is EconomicResolution &&
        other.state == state &&
        listEquals(other.events, events) &&
        listEquals(other.contractRecords, contractRecords) &&
        listEquals(other.defaults, defaults) &&
        other.interestCharges == interestCharges &&
        other.repayments == repayments;
  }

  @override
  int get hashCode => Object.hash(
    state,
    Object.hashAll(events),
    Object.hashAll(contractRecords),
    Object.hashAll(defaults),
    interestCharges,
    repayments,
  );
}

/// Deterministic resolution of the advanced economy for one round.
///
/// All steps are pure and atomic: a failure in any step leaves the original
/// state unchanged. Market transactions, contracts and loans submitted during
/// the round are already applied to state; this resolution advances prices,
/// executes recurring obligations, accrues interest and records outcomes.
class EconomicRules {
  const EconomicRules._();

  /// Resolves the advanced economy for [currentTurn], producing events,
  /// price adjustments, contract executions, interest and repayments.
  ///
  /// [EconomicCycle] production/maintenance must have already resolved. This
  /// method does not repeat production or maintenance.
  static EconomicResolution resolveRound({
    required GameState state,
    required int currentTurn,
  }) {
    var result = state;
    final events = <EconomicEvent>[];
    var contractRecords = <ContractRecord>[];
    var interestCharges = 0;
    var repayments = 0;

    // 1. Generate economic events for this turn (seeded, deterministic).
    final newEvents = EconomicEventRules.generate(
      random: EconomicEventRules.randomFor(state.seed, currentTurn),
      seed: state.seed,
      turn: currentTurn,
      regions: state.world.regions.map((r) => r.id).toList(),
    );
    for (final e in newEvents) {
      result = result.copyWith(
        economicState: result.economicState.copyWith(
          eventState: result.economicState.eventState.copyWith(
            events: [...result.economicState.eventState.events, e],
          ),
        ),
      );
      events.add(e);
    }

    // 2. Replenish market stock from regional production.
    result = _replenishStock(result);

    // 3. Adjust market prices from supply/demand, transactions and events.
    final activeEvents = result.economicState.eventState.events
        .where((e) => e.isActiveAt(currentTurn))
        .toList();
    result = _adjustPrices(result, currentTurn, activeEvents);

    // 4. Execute due commercial contracts.
    final beforeContracts = result.contractState;
    result = ContractRules.executeDue(state: result, currentTurn: currentTurn);
    final afterContracts = result.contractState;
    contractRecords = _newRecords(
      beforeContracts.records,
      afterContracts.records,
    );

    // 5. Apply loan interest.
    result = BankingRules.applyInterest(state: result, turn: currentTurn);
    final interestBefore = result.bankingState.loans.fold<int>(
      0,
      (sum, l) => sum + l.totalInterestOwed,
    );
    // Interest charged this round = increase in total interest owed.
    interestCharges = _interestCharged(state, result);

    // 6. Process scheduled repayments; defaults are recorded.
    final repaymentResult = BankingRules.processRepayments(
      state: result,
      turn: currentTurn,
    );
    result = repaymentResult.state;
    repayments = _repaymentsMade(state, result);

    // 7. Resolve defaults (collateral seizure).
    for (final playerId in repaymentResult.defaults) {
      result = DebtRules.handleDefault(
        state: result,
        playerId: playerId,
        type: DefaultType.loanDefault,
        relatedId: _defaultedLoanId(result, playerId, currentTurn),
        amount: _defaultAmount(result, playerId, currentTurn),
        turn: currentTurn,
      );
    }

    // 8. Record the economic report for each player.
    final reports = _buildReports(result, currentTurn);
    result = result.copyWith(
      economicState: result.economicState.copyWith(reports: reports),
    );

    return EconomicResolution(
      state: result,
      events: events,
      contractRecords: contractRecords,
      defaults: repaymentResult.defaults.map((p) {
        return DefaultRecord(
          turn: currentTurn,
          playerId: p,
          type: DefaultType.loanDefault,
          relatedId: _defaultedLoanId(result, p, currentTurn),
          amount: _defaultAmount(result, p, currentTurn),
          consequence: 'Loan default; collateral may be seized.',
        );
      }).toList(),
      interestCharges: interestCharges,
      repayments: repayments,
    );
  }

  // -----------------------------------------------------------------
  // Market stepping

  static GameState _replenishStock(GameState state) {
    final updated = MarketRules.replenishStock(
      marketState: state.economicState.markets,
      state: state,
    );
    return state.copyWith(
      economicState: state.economicState.copyWith(markets: updated),
    );
  }

  static GameState _adjustPrices(
    GameState state,
    int currentTurn,
    List<EconomicEvent> events,
  ) {
    final updated = MarketRules.adjustPrices(
      marketState: state.economicState.markets,
      state: state,
      turn: currentTurn,
      events: events,
    );
    return state.copyWith(
      economicState: state.economicState.copyWith(markets: updated),
    );
  }

  // -----------------------------------------------------------------
  // Helpers

  static List<ContractRecord> _newRecords(
    List<ContractRecord> before,
    List<ContractRecord> after,
  ) {
    final beforeIds = <String>{};
    for (final r in before)
      beforeIds.add('${r.turn}|${r.contractId}|${r.success}');
    return after.where((r) {
      final key = '${r.turn}|${r.contractId}|${r.success}';
      if (beforeIds.contains(key)) return false;
      beforeIds.add(key);
      return true;
    }).toList();
  }

  static int _interestCharged(GameState before, GameState after) {
    var beforeTotal = 0;
    for (final l in before.bankingState.loans)
      beforeTotal += l.totalInterestOwed;
    var afterTotal = 0;
    for (final l in after.bankingState.loans) afterTotal += l.totalInterestOwed;
    return afterTotal - beforeTotal;
  }

  static int _repaymentsMade(GameState before, GameState after) {
    return after.bankingState.repayments.length -
        before.bankingState.repayments.length;
  }

  static String _defaultedLoanId(GameState state, String playerId, int turn) {
    for (final l in state.bankingState.loans) {
      if (l.borrowerId == playerId &&
          l.status == LoanStatus.defaulted &&
          l.defaultedTurn == turn) {
        return l.id;
      }
    }
    return '';
  }

  static int _defaultAmount(GameState state, String playerId, int turn) {
    for (final l in state.bankingState.loans) {
      if (l.borrowerId == playerId &&
          l.status == LoanStatus.defaulted &&
          l.defaultedTurn == turn) {
        return l.remainingBalance;
      }
    }
    return 0;
  }

  static List<EconomicReport> _buildReports(GameState state, int round) {
    final reports = <EconomicReport>[];
    final cycle = EconomicCycle.run(state);
    for (final player in state.players) {
      final report = cycle.reportFor(player.id);
      final tx = state.economicState.markets.markets.values
          .expand((m) => m.transactions.where((t) => t.playerId == player.id))
          .toList();
      final contracts = state.contractState.records
          .where((r) => r.obligorId == player.id || r.obligeeId == player.id)
          .toList();
      reports.add(
        EconomicReport(
          round: round,
          turn: state.round,
          playerId: player.id,
          income: report.marketIncome,
          expenses: report.maintenance.totalEconomicValue,
          marketTransactions: tx,
          contractExecutions: contracts,
          interestCharges: 0,
          repayments: 0,
          defaults: state.debtState.defaults
              .where((d) => d.playerId == player.id)
              .toList(),
          events: state.economicState.eventState.events
              .where((e) => e.turn == state.round)
              .toList(),
          resourcesBefore: report.resourcesBefore,
          resourcesAfter: report.resourcesAfter,
        ),
      );
    }
    return reports;
  }
}
