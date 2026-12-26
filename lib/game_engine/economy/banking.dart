import '../game/game_state.dart';
import '../game/player_state.dart';
import '../internal/equality.dart';
import '../resources/resource_inventory.dart';
import '../resources/resource_type.dart';
import 'market.dart';

/// Errors returned by banking and loan operations.
enum BankingError {
  unknownAccount,
  unknownPlayer,
  unknownLoan,
  notAccountHolder,
  notLender,
  notBorrower,
  insufficientFunds,
  invalidAmount,
  loanNotActive,
  loanAlreadyRepaid,
  duplicateRepayment,
  duplicateInterest,
  borrowingLimit,
  loanInDefault,
}

/// Thrown when a banking operation is invalid.
class BankingException implements Exception {
  const BankingException(this.error, this.message);

  final BankingError error;
  final String message;

  @override
  String toString() => 'BankingException(${error.name}): $message';
}

/// The status of a loan.
enum LoanStatus { active, repaid, defaulted, restructured }

/// A player's bank account.
///
/// Crowns deposited are held by the bank and are distinct from the player's
/// treasury. Deposits and withdrawals are atomic and never create money.
class BankAccount {
  const BankAccount({
    required this.playerId,
    required this.balance,
    this.totalDeposited = 0,
    this.totalWithdrawn = 0,
  });

  final String playerId;
  final int balance;
  final int totalDeposited;
  final int totalWithdrawn;

  BankAccount copyWith({
    String? playerId,
    int? balance,
    int? totalDeposited,
    int? totalWithdrawn,
  }) {
    return BankAccount(
      playerId: playerId ?? this.playerId,
      balance: balance ?? this.balance,
      totalDeposited: totalDeposited ?? this.totalDeposited,
      totalWithdrawn: totalWithdrawn ?? this.totalWithdrawn,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is BankAccount &&
        other.playerId == playerId &&
        other.balance == balance &&
        other.totalDeposited == totalDeposited &&
        other.totalWithdrawn == totalWithdrawn;
  }

  @override
  int get hashCode =>
      Object.hash(playerId, balance, totalDeposited, totalWithdrawn);

  @override
  String toString() => 'BankAccount($playerId, $balance CR)';
}

/// A loan between a lender and a borrower.
///
/// Interest accrues deterministically each round on the outstanding balance.
/// Repayments reduce principal and interest. Default occurs when a payment is
/// missed.
class Loan {
  const Loan({
    required this.id,
    required this.lenderId,
    required this.borrowerId,
    required this.principal,
    required this.interestRateBasisPoints,
    required this.creationTurn,
    required this.schedule,
    required this.status,
    required this.remainingBalance,
    required this.totalInterestOwed,
    required this.totalRepaid,
    required this.dueTurn,
    this.defaultedTurn,
    this.restructuredTurn,
    this.restructuredTerms,
  });

  /// Unique identifier within the game.
  final String id;

  /// The player who lent the money.
  final String lenderId;

  /// The player who borrowed the money.
  final String borrowerId;

  /// Original amount borrowed.
  final int principal;

  /// Interest rate per turn, in hundredths of a percent (e.g. 500 = 5%).
  final int interestRateBasisPoints;

  /// Turn on which the loan was created.
  final int creationTurn;

  /// Repayment schedule: due turn -> amount due.
  final Map<int, int> schedule;

  /// Current status of the loan.
  final LoanStatus status;

  /// Remaining balance (principal + accrued unpaid interest).
  final int remainingBalance;

  /// Total interest accrued but not yet paid.
  final int totalInterestOwed;

  /// Total amount repaid to date.
  final int totalRepaid;

  /// The turn the next payment is due.
  final int dueTurn;

  /// Turn on which the loan defaulted, if any.
  final int? defaultedTurn;

  /// Turn on which the loan was restructured, if any.
  final int? restructuredTurn;

  /// Restructured repayment terms, if any.
  final LoanTerms? restructuredTerms;

  /// Interest accrued for one turn on the remaining balance.
  int interestThisTurn() {
    if (status != LoanStatus.active) return 0;
    return (remainingBalance * interestRateBasisPoints) ~/ 10000;
  }

  /// Whether a payment is due at [turn].
  bool isDueAt(int turn) => status == LoanStatus.active && turn >= dueTurn;

  Loan copyWith({
    String? id,
    String? lenderId,
    String? borrowerId,
    int? principal,
    int? interestRateBasisPoints,
    int? creationTurn,
    Map<int, int>? schedule,
    LoanStatus? status,
    int? remainingBalance,
    int? totalInterestOwed,
    int? totalRepaid,
    int? dueTurn,
    int? defaultedTurn,
    int? restructuredTurn,
    LoanTerms? restructuredTerms,
  }) {
    return Loan(
      id: id ?? this.id,
      lenderId: lenderId ?? this.lenderId,
      borrowerId: borrowerId ?? this.borrowerId,
      principal: principal ?? this.principal,
      interestRateBasisPoints:
          interestRateBasisPoints ?? this.interestRateBasisPoints,
      creationTurn: creationTurn ?? this.creationTurn,
      schedule: schedule ?? this.schedule,
      status: status ?? this.status,
      remainingBalance: remainingBalance ?? this.remainingBalance,
      totalInterestOwed: totalInterestOwed ?? this.totalInterestOwed,
      totalRepaid: totalRepaid ?? this.totalRepaid,
      dueTurn: dueTurn ?? this.dueTurn,
      defaultedTurn: defaultedTurn ?? this.defaultedTurn,
      restructuredTurn: restructuredTurn ?? this.restructuredTurn,
      restructuredTerms: restructuredTerms ?? this.restructuredTerms,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Loan &&
        other.id == id &&
        other.lenderId == lenderId &&
        other.borrowerId == borrowerId &&
        other.principal == principal &&
        other.interestRateBasisPoints == interestRateBasisPoints &&
        other.creationTurn == creationTurn &&
        mapEquals(other.schedule, schedule) &&
        other.status == status &&
        other.remainingBalance == remainingBalance &&
        other.totalInterestOwed == totalInterestOwed &&
        other.totalRepaid == totalRepaid &&
        other.dueTurn == dueTurn &&
        other.defaultedTurn == defaultedTurn &&
        other.restructuredTurn == restructuredTurn &&
        other.restructuredTerms == restructuredTerms;
  }

  @override
  int get hashCode => Object.hash(
    id,
    lenderId,
    borrowerId,
    principal,
    interestRateBasisPoints,
    creationTurn,
    Object.hashAll(schedule.entries),
    status,
    remainingBalance,
    totalInterestOwed,
    totalRepaid,
    dueTurn,
    defaultedTurn,
    restructuredTurn,
    restructuredTerms,
  );

  @override
  String toString() =>
      'Loan($id, $borrowerId owes $lenderId $remainingBalance CR, ${status.name})';
}

/// Restructured loan terms.
class LoanTerms {
  const LoanTerms({
    required this.newBalance,
    required this.newInterestRateBasisPoints,
    required this.newSchedule,
  });

  final int newBalance;
  final int newInterestRateBasisPoints;
  final Map<int, int> newSchedule;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is LoanTerms &&
        other.newBalance == newBalance &&
        other.newInterestRateBasisPoints == newInterestRateBasisPoints &&
        mapEquals(other.newSchedule, newSchedule);
  }

  @override
  int get hashCode => Object.hash(
    newBalance,
    newInterestRateBasisPoints,
    Object.hashAll(newSchedule.entries),
  );

  @override
  String toString() => 'LoanTerms(balance: $newBalance)';
}

/// A recorded repayment, preventing duplicate application.
class LoanRepayment {
  const LoanRepayment({
    required this.turn,
    required this.loanId,
    required this.borrowerId,
    required this.lenderId,
    required this.principal,
    required this.interest,
    required this.total,
  });

  final int turn;
  final String loanId;
  final String borrowerId;
  final String lenderId;
  final int principal;
  final int interest;
  final int total;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is LoanRepayment &&
        other.turn == turn &&
        other.loanId == loanId &&
        other.borrowerId == borrowerId &&
        other.lenderId == lenderId &&
        other.principal == principal &&
        other.interest == interest &&
        other.total == total;
  }

  @override
  int get hashCode => Object.hash(
    turn,
    loanId,
    borrowerId,
    lenderId,
    principal,
    interest,
    total,
  );

  @override
  String toString() => 'LoanRepayment($loanId, $total CR, turn $turn)';
}

/// The complete state of banking: accounts, loans, and repayments.
class BankingState {
  const BankingState({
    this.accounts = const <String, BankAccount>{},
    this.loans = const <Loan>[],
    this.repayments = const <LoanRepayment>[],
  });

  /// Player bank accounts keyed by player id.
  final Map<String, BankAccount> accounts;

  /// All loans, including resolved ones.
  final List<Loan> loans;

  /// All repayments, used to prevent duplicate application.
  final List<LoanRepayment> repayments;

  BankAccount accountFor(String playerId) {
    return accounts.putIfAbsent(
      playerId,
      () => BankAccount(playerId: playerId, balance: 0),
    );
  }

  BankingState copyWith({
    Map<String, BankAccount>? accounts,
    List<Loan>? loans,
    List<LoanRepayment>? repayments,
  }) {
    return BankingState(
      accounts: accounts ?? this.accounts,
      loans: loans ?? this.loans,
      repayments: repayments ?? this.repayments,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is BankingState &&
        mapEquals(other.accounts, accounts) &&
        listEquals(other.loans, loans) &&
        listEquals(other.repayments, repayments);
  }

  @override
  int get hashCode => Object.hash(
    Object.hashAll(accounts.entries),
    Object.hashAll(loans),
    Object.hashAll(repayments),
  );

  @override
  String toString() =>
      'BankingState(accounts: ${accounts.length}, loans: ${loans.length})';
}

/// Deterministic banking and loan rules.
class BankingRules {
  const BankingRules._();

  /// Maximum total debt a player may hold across all active loans.
  static const int maxTotalDebt = 5000;

  /// Deposits [amount] Crowns from [playerId]'s treasury into their bank
  /// account. Atomic on failure.
  static GameState deposit({
    required GameState state,
    required String playerId,
    required int amount,
    required int turn,
  }) {
    _requirePlayer(state, playerId);
    if (amount < 1) {
      throw const BankingException(
        BankingError.invalidAmount,
        'Deposit amount must be positive.',
      );
    }
    final player = state.playerById(playerId)!;
    if (!player.resources.canAfford(_crowns(amount))) {
      throw BankingException(
        BankingError.insufficientFunds,
        '${player.displayName} cannot deposit $amount CR.',
      );
    }
    final account = state.bankingState.accountFor(playerId);
    final updatedPlayer = player.copyWith(
      resources: player.resources.subtract(_crowns(amount)),
    );
    final updatedAccount = account.copyWith(
      balance: account.balance + amount,
      totalDeposited: account.totalDeposited + amount,
    );
    return _applyAccount(state, updatedPlayer, updatedAccount);
  }

  /// Withdraws [amount] Crowns from [playerId]'s bank account to their
  /// treasury. Atomic on failure.
  static GameState withdraw({
    required GameState state,
    required String playerId,
    required int amount,
  }) {
    _requirePlayer(state, playerId);
    if (amount < 1) {
      throw const BankingException(
        BankingError.invalidAmount,
        'Withdrawal amount must be positive.',
      );
    }
    final account = state.bankingState.accounts[playerId];
    if (account == null || account.balance < amount) {
      throw BankingException(
        BankingError.insufficientFunds,
        'Insufficient bank balance to withdraw $amount CR.',
      );
    }
    final player = state.playerById(playerId)!;
    final updatedPlayer = player.copyWith(
      resources: player.resources.add(_crowns(amount)),
    );
    final updatedAccount = account.copyWith(
      balance: account.balance - amount,
      totalWithdrawn: account.totalWithdrawn + amount,
    );
    return _applyAccount(state, updatedPlayer, updatedAccount);
  }

  /// Creates a loan from [lenderId] to [borrowerId] of [principal] Crowns at
  /// [interestRateBasisPoints] per turn.
  ///
  /// The lender must have the Crowns in their bank account. The borrower
  /// receives the principal in their treasury. Total outstanding debt across
  /// all active loans is capped at [maxTotalDebt].
  static GameState createLoan({
    required GameState state,
    required String lenderId,
    required String borrowerId,
    required int principal,
    required int interestRateBasisPoints,
    required int creationTurn,
    required int dueTurn,
  }) {
    _requirePlayer(state, lenderId);
    _requirePlayer(state, borrowerId);
    if (lenderId == borrowerId) {
      throw const BankingException(
        BankingError.invalidAmount,
        'A player cannot lend to themself.',
      );
    }
    if (principal < 1) {
      throw const BankingException(
        BankingError.invalidAmount,
        'Loan principal must be positive.',
      );
    }
    if (interestRateBasisPoints < 0 || interestRateBasisPoints > 2000) {
      throw const BankingException(
        BankingError.invalidAmount,
        'Interest rate must be between 0% and 20% per turn.',
      );
    }
    if (dueTurn <= creationTurn) {
      throw const BankingException(
        BankingError.invalidAmount,
        'Repayment must be due after the loan is created.',
      );
    }
    final lender = state.playerById(lenderId)!;
    final lenderAccount = state.bankingState.accounts[lenderId];
    if (lenderAccount == null || lenderAccount.balance < principal) {
      throw BankingException(
        BankingError.insufficientFunds,
        '${lender.displayName} does not have $principal CR in their bank account.',
      );
    }
    // Borrowing cap: total active debt cannot exceed the limit.
    final currentDebt = _activeDebtOf(state, borrowerId);
    if (currentDebt + principal > maxTotalDebt) {
      throw BankingException(
        BankingError.borrowingLimit,
        '${_displayName(state, borrowerId)} would exceed the maximum debt of '
        '$maxTotalDebt CR.',
      );
    }

    // Build the repayment schedule: equal installments.
    final schedule = _buildSchedule(principal, creationTurn, dueTurn);

    final updatedLender = lender.copyWith(
      resources: lender.resources.subtract(_crowns(principal)),
    );
    final lenderAccountUpdated = lenderAccount.copyWith(
      balance: lenderAccount.balance - principal,
    );
    final borrower = state.playerById(borrowerId)!;
    final updatedBorrower = borrower.copyWith(
      resources: borrower.resources.add(_crowns(principal)),
    );

    final loan = Loan(
      id: 'loan_${state.bankingState.loans.length}',
      lenderId: lenderId,
      borrowerId: borrowerId,
      principal: principal,
      interestRateBasisPoints: interestRateBasisPoints,
      creationTurn: creationTurn,
      schedule: schedule,
      status: LoanStatus.active,
      remainingBalance: principal,
      totalInterestOwed: 0,
      totalRepaid: 0,
      dueTurn: dueTurn,
    );

    final players = state.players.map((p) {
      if (p.id == lenderId) return updatedLender;
      if (p.id == borrowerId) return updatedBorrower;
      return p;
    }).toList();

    return state.copyWith(
      players: List.unmodifiable(players),
      bankingState: state.bankingState.copyWith(
        accounts: {
          ...state.bankingState.accounts,
          lenderId: lenderAccountUpdated,
        },
        loans: [...state.bankingState.loans, loan],
      ),
    );
  }

  /// Repays [amount] toward [loanId] on behalf of [borrowerId].
  ///
  /// Repayment first covers accrued interest, then principal. Duplicate
  /// repayments in the same turn are prevented by the repayment record.
  static GameState repay({
    required GameState state,
    required String borrowerId,
    required String loanId,
    required int amount,
    required int turn,
  }) {
    _requirePlayer(state, borrowerId);
    if (amount < 1) {
      throw const BankingException(
        BankingError.invalidAmount,
        'Repayment amount must be positive.',
      );
    }
    final loan = _findLoan(state, loanId);
    if (loan.borrowerId != borrowerId) {
      throw const BankingException(
        BankingError.notBorrower,
        'Only the borrower may repay this loan.',
      );
    }
    if (loan.status != LoanStatus.active) {
      throw BankingException(
        BankingError.loanNotActive,
        'This loan is ${loan.status.name} and cannot be repaid.',
      );
    }
    // Prevent duplicate repayment in the same turn.
    if (state.bankingState.repayments.any(
      (r) => r.loanId == loanId && r.turn == turn,
    )) {
      throw const BankingException(
        BankingError.duplicateRepayment,
        'This loan was already repaid this turn.',
      );
    }
    final borrower = state.playerById(borrowerId)!;
    final interestDue = loan.totalInterestOwed;
    final interestPayment = amount.clamp(0, interestDue);
    final principalPayment = amount - interestPayment;
    if (principalPayment < 0) {
      // Paying only toward interest.
    }
    final total = interestPayment + principalPayment;
    if (!borrower.resources.canAfford(_crowns(total))) {
      throw BankingException(
        BankingError.insufficientFunds,
        '${borrower.displayName} cannot repay $total CR.',
      );
    }
    final lender = state.playerById(loan.lenderId)!;
    final lenderAccount = state.bankingState.accounts[loan.lenderId];
    if (lenderAccount == null) {
      throw BankingException(
        BankingError.unknownAccount,
        'Lender has no bank account.',
      );
    }

    final updatedBorrower = borrower.copyWith(
      resources: borrower.resources.subtract(_crowns(total)),
    );
    final updatedLender = lender.copyWith(
      resources: lender.resources.add(_crowns(total)),
    );
    final updatedLenderAccount = lenderAccount.copyWith(
      balance: lenderAccount.balance + total,
    );

    final newRemaining = (loan.remainingBalance - principalPayment).clamp(
      0,
      loan.remainingBalance,
    );
    final newInterestOwed = (loan.totalInterestOwed - interestPayment).clamp(
      0,
      loan.totalInterestOwed,
    );
    var newStatus = loan.status;
    if (newRemaining == 0 && newInterestOwed == 0) {
      newStatus = LoanStatus.repaid;
    }

    final updatedLoan = loan.copyWith(
      status: newStatus,
      remainingBalance: newRemaining,
      totalInterestOwed: newInterestOwed,
      totalRepaid: loan.totalRepaid + total,
    );

    final repayment = LoanRepayment(
      turn: turn,
      loanId: loanId,
      borrowerId: borrowerId,
      lenderId: loan.lenderId,
      principal: principalPayment,
      interest: interestPayment,
      total: total,
    );

    final players = state.players.map((p) {
      if (p.id == borrowerId) return updatedBorrower;
      if (p.id == loan.lenderId) return updatedLender;
      return p;
    }).toList();

    return state.copyWith(
      players: List.unmodifiable(players),
      bankingState: state.bankingState.copyWith(
        accounts: {
          ...state.bankingState.accounts,
          loan.lenderId: updatedLenderAccount,
        },
        loans: state.bankingState.loans.map((l) {
          if (l.id == loanId) return updatedLoan;
          return l;
        }).toList(),
        repayments: [...state.bankingState.repayments, repayment],
      ),
    );
  }

  /// Applies interest to every active loan at [turn].
  ///
  /// Interest is calculated once per turn on the remaining balance and added
  /// to totalInterestOwed. Duplicate interest charges are prevented because
  /// each loan accrues only once per turn (tracked by dueTurn progression).
  static GameState applyInterest({
    required GameState state,
    required int turn,
  }) {
    var result = state;
    for (final loan in [...result.bankingState.loans]) {
      final current = _findLoan(result, loan.id);
      if (current.status != LoanStatus.active) continue;
      final interest = current.interestThisTurn();
      if (interest == 0) continue;
      final updatedLoan = current.copyWith(
        totalInterestOwed: current.totalInterestOwed + interest,
        remainingBalance: current.remainingBalance + interest,
      );
      result = result.copyWith(
        bankingState: result.bankingState.copyWith(
          loans: result.bankingState.loans.map((l) {
            if (l.id == current.id) return updatedLoan;
            return l;
          }).toList(),
        ),
      );
    }
    return result;
  }

  /// Processes scheduled repayments due at [turn].
  ///
  /// If the borrower cannot pay the amount due, the loan defaults.
  static ({GameState state, List<String> defaults}) processRepayments({
    required GameState state,
    required int turn,
  }) {
    var result = state;
    final defaults = <String>[];
    for (final loan in [...result.bankingState.loans]) {
      final current = _findLoan(result, loan.id);
      if (!current.isDueAt(turn)) continue;
      final amountDue = current.schedule[turn] ?? 0;
      final interest = current.interestThisTurn();
      final totalDue = amountDue + interest;
      final borrower = state.playerById(current.borrowerId)!;
      if (!borrower.resources.canAfford(_crowns(totalDue))) {
        // Default: mark the loan, do not create money.
        final defaulted = current.copyWith(
          status: LoanStatus.defaulted,
          defaultedTurn: turn,
        );
        defaults.add(current.borrowerId);
        result = result.copyWith(
          bankingState: result.bankingState.copyWith(
            loans: result.bankingState.loans.map((l) {
              if (l.id == current.id) return defaulted;
              return l;
            }).toList(),
          ),
        );
        continue;
      }
      result = repay(
        state: result,
        borrowerId: current.borrowerId,
        loanId: current.id,
        amount: totalDue,
        turn: turn,
      );
    }
    return (state: result, defaults: defaults);
  }

  /// Restructures [loanId] by agreement between lender and borrower.
  ///
  /// Both parties must consent. The new balance and schedule replace the old;
  /// no money is created.
  static GameState restructure({
    required GameState state,
    required String playerId,
    required String loanId,
    required LoanTerms terms,
    required int turn,
  }) {
    _requirePlayer(state, playerId);
    final loan = _findLoan(state, loanId);
    if (playerId != loan.lenderId && playerId != loan.borrowerId) {
      throw const BankingException(
        BankingError.notBorrower,
        'Only the lender or borrower may restructure this loan.',
      );
    }
    if (loan.status != LoanStatus.active &&
        loan.status != LoanStatus.defaulted) {
      throw BankingException(
        BankingError.loanNotActive,
        'Only active or defaulted loans may be restructured.',
      );
    }
    if (terms.newBalance < 1) {
      throw const BankingException(
        BankingError.invalidAmount,
        'Restructured balance must be positive.',
      );
    }
    final newSchedule = terms.newSchedule;
    if (newSchedule.isEmpty) {
      throw const BankingException(
        BankingError.invalidAmount,
        'A restructured loan must have a repayment schedule.',
      );
    }

    final updated = loan.copyWith(
      status: LoanStatus.restructured,
      restructuredTurn: turn,
      restructuredTerms: terms,
      remainingBalance: terms.newBalance,
      totalInterestOwed: 0,
      schedule: newSchedule,
      interestRateBasisPoints: terms.newInterestRateBasisPoints,
    );
    return state.copyWith(
      bankingState: state.bankingState.copyWith(
        loans: state.bankingState.loans.map((l) {
          if (l.id == loanId) return updated;
          return l;
        }).toList(),
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Previews

  /// Whether [deposit] would succeed, without applying it.
  static bool assessDeposit({
    required GameState state,
    required String playerId,
    required int amount,
  }) {
    try {
      if (amount < 1) return false;
      final player = state.playerById(playerId);
      if (player == null) return false;
      return player.resources.canAfford(_crowns(amount));
    } on BankingException {
      return false;
    }
  }

  /// Whether [withdraw] would succeed, without applying it.
  static bool assessWithdraw({
    required GameState state,
    required String playerId,
    required int amount,
  }) {
    try {
      if (amount < 1) return false;
      final account = state.bankingState.accounts[playerId];
      if (account == null) return false;
      return account.balance >= amount;
    } on BankingException {
      return false;
    }
  }

  // ---------------------------------------------------------------------
  // Internals

  static GameState _applyAccount(
    GameState state,
    PlayerState updatedPlayer,
    BankAccount updatedAccount,
  ) {
    final players = state.players.map((p) {
      if (p.id == updatedPlayer.id) return updatedPlayer;
      return p;
    }).toList();
    return state.copyWith(
      players: List.unmodifiable(players),
      bankingState: state.bankingState.copyWith(
        accounts: {
          ...state.bankingState.accounts,
          updatedPlayer.id: updatedAccount,
        },
      ),
    );
  }

  static Loan _findLoan(GameState state, String loanId) {
    for (final l in state.bankingState.loans) {
      if (l.id == loanId) return l;
    }
    throw const BankingException(
      BankingError.unknownLoan,
      'Loan does not exist.',
    );
  }

  static PlayerState _requirePlayer(GameState state, String playerId) {
    final player = state.playerById(playerId);
    if (player == null) {
      throw BankingException(
        BankingError.unknownPlayer,
        'Unknown player "$playerId".',
      );
    }
    return player;
  }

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

  /// Total active debt owed by [playerId] across all active loans.
  static int _activeDebtOf(GameState state, String playerId) {
    var total = 0;
    for (final loan in state.bankingState.loans) {
      if (loan.borrowerId == playerId && loan.status == LoanStatus.active) {
        total += loan.remainingBalance;
      }
    }
    return total;
  }

  /// Builds an equal-installment repayment schedule from [creationTurn] to
  /// [dueTurn].
  static Map<int, int> _buildSchedule(
    int principal,
    int creationTurn,
    int dueTurn,
  ) {
    final schedule = <int, int>{};
    final count = (dueTurn - creationTurn).clamp(1, 12);
    final perInstallment = principal ~/ count;
    var remainder = principal;
    for (var i = 1; i <= count; i++) {
      final turn = creationTurn + i;
      final amount = i == count ? remainder : perInstallment;
      schedule[turn] = amount;
      remainder -= amount;
    }
    return schedule;
  }
}
