import '../internal/equality.dart';
import '../resources/resource_inventory.dart';
import '../resources/resource_type.dart';
import '../world/region.dart';
import 'banking.dart';
import 'contract.dart';
import 'debt_collateral.dart';
import 'economic_events.dart';
import 'market.dart';
import 'player_trade.dart';

/// A single economic report recorded at the end of a round.
class EconomicReport {
  const EconomicReport({
    required this.round,
    required this.turn,
    required this.playerId,
    required this.income,
    required this.expenses,
    required this.marketTransactions,
    required this.contractExecutions,
    required this.interestCharges,
    required this.repayments,
    required this.defaults,
    required this.events,
    required this.resourcesBefore,
    required this.resourcesAfter,
  });

  final int round;
  final int turn;
  final String playerId;
  final int income;
  final int expenses;
  final List<MarketTransaction> marketTransactions;
  final List<ContractRecord> contractExecutions;
  final int interestCharges;
  final int repayments;
  final List<DefaultRecord> defaults;
  final List<EconomicEvent> events;
  final ResourceInventory resourcesBefore;
  final ResourceInventory resourcesAfter;

  int get net => income - expenses;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is EconomicReport &&
        other.round == round &&
        other.turn == turn &&
        other.playerId == playerId &&
        other.income == income &&
        other.expenses == expenses &&
        listEquals(other.marketTransactions, marketTransactions) &&
        listEquals(other.contractExecutions, contractExecutions) &&
        other.interestCharges == interestCharges &&
        other.repayments == repayments &&
        listEquals(other.defaults, defaults) &&
        listEquals(other.events, events) &&
        resourcesBefore == resourcesBefore &&
        resourcesAfter == resourcesAfter;
  }

  @override
  int get hashCode => Object.hash(
    round,
    turn,
    playerId,
    income,
    expenses,
    Object.hashAll(marketTransactions),
    Object.hashAll(contractExecutions),
    interestCharges,
    repayments,
    Object.hashAll(defaults),
    Object.hashAll(events),
    resourcesBefore,
    resourcesAfter,
  );

  @override
  String toString() =>
      'EconomicReport(round: $round, player: $playerId, net: $net CR)';
}

/// The complete advanced economy state of a game.
///
/// Holds markets, player-to-player trades, commercial contracts, banking,
/// debt/collateral, and economic events. All sub-states are immutable and
/// replaced wholesale on mutation.
class EconomicState {
  const EconomicState({
    this.markets = const MarketState(),
    this.tradeState = const TradeState(),
    this.contractState = const ContractState(),
    this.bankingState = const BankingState(),
    this.debtState = const DebtState(),
    this.eventState = const EconomicEventState(),
    this.reports = const <EconomicReport>[],
  });

  final MarketState markets;
  final TradeState tradeState;
  final ContractState contractState;
  final BankingState bankingState;
  final DebtState debtState;
  final EconomicEventState eventState;
  final List<EconomicReport> reports;

  /// Returns the market for [regionId].
  Market marketFor(RegionId regionId) => markets.marketFor(regionId);

  EconomicState copyWith({
    MarketState? markets,
    TradeState? tradeState,
    ContractState? contractState,
    BankingState? bankingState,
    DebtState? debtState,
    EconomicEventState? eventState,
    List<EconomicReport>? reports,
  }) {
    return EconomicState(
      markets: markets ?? this.markets,
      tradeState: tradeState ?? this.tradeState,
      contractState: contractState ?? this.contractState,
      bankingState: bankingState ?? this.bankingState,
      debtState: debtState ?? this.debtState,
      eventState: eventState ?? this.eventState,
      reports: reports ?? this.reports,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is EconomicState &&
        other.markets == markets &&
        other.tradeState == tradeState &&
        other.contractState == contractState &&
        other.bankingState == bankingState &&
        other.debtState == debtState &&
        other.eventState == eventState &&
        listEquals(other.reports, reports);
  }

  @override
  int get hashCode => Object.hash(
    markets,
    tradeState,
    contractState,
    bankingState,
    debtState,
    eventState,
    Object.hashAll(reports),
  );

  @override
  String toString() =>
      'EconomicState(markets: ${markets.markets.length}, trades: '
      '${tradeState.offers.length}, contracts: ${contractState.contracts.length}, '
      'loans: ${bankingState.loans.length})';
}
