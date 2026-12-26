import '../game/game_state.dart';
import '../game/player_state.dart';
import '../internal/equality.dart';
import '../resources/resource_inventory.dart';
import '../resources/resource_type.dart';
import 'market.dart';

/// Errors returned by player-to-player trade operations.
enum TradeError {
  unknownOffer,
  unknownPlayer,
  selfTrade,
  notOfferer,
  notReceiver,
  offerNotPending,
  offerExpired,
  offerAlreadyResolved,
  insufficientResources,
  duplicateAcceptance,
  staleOffer,
}

/// Thrown when a player-to-player trade operation is invalid.
class TradeException implements Exception {
  const TradeException(this.error, this.message);

  final TradeError error;
  final String message;

  @override
  String toString() => 'TradeException(${error.name}): $message';
}

/// The lifecycle status of a trade offer.
enum TradeOfferStatus { pending, accepted, rejected, cancelled, expired }

/// A direct trade offer from one player to another.
///
/// An offer exchanges [offered] (what the offerer gives) for [requested]
/// (what the offerer receives). Both sides may be resource quantities and/or
/// Crowns. Both players must explicitly agree to the same terms: the offerer
/// creates the offer and the receiver accepts it.
class TradeOffer {
  const TradeOffer({
    required this.id,
    required this.offererId,
    required this.receiverId,
    required this.offered,
    required this.requested,
    required this.pricePerUnit,
    required this.createdTurn,
    required this.expirationTurn,
    this.status = TradeOfferStatus.pending,
    this.acceptedTurn,
    this.rejectionReason,
  });

  /// Unique identifier within the game.
  final String id;

  /// Player who created the offer.
  final String offererId;

  /// Player who may accept or reject.
  final String receiverId;

  /// Resources and Crowns the offerer gives.
  final ResourceInventory offered;

  /// Resources and Crowns the offerer receives.
  final ResourceInventory requested;

  /// Agreed price per unit for the primary resource, if any (for display).
  final int pricePerUnit;

  /// Turn on which the offer was created.
  final int createdTurn;

  /// Turn after which the offer is no longer valid.
  final int expirationTurn;

  /// Current lifecycle status.
  final TradeOfferStatus status;

  /// Turn on which the offer was accepted, if accepted.
  final int? acceptedTurn;

  /// Reason for rejection, if rejected.
  final String? rejectionReason;

  /// Whether the offer may still be accepted or cancelled.
  bool get isPending => status == TradeOfferStatus.pending;

  /// Whether the offer has passed its expiration turn.
  bool isExpiredAt(int currentTurn) => currentTurn >= expirationTurn;

  TradeOffer copyWith({
    String? id,
    String? offererId,
    String? receiverId,
    ResourceInventory? offered,
    ResourceInventory? requested,
    int? pricePerUnit,
    int? createdTurn,
    int? expirationTurn,
    TradeOfferStatus? status,
    int? acceptedTurn,
    String? rejectionReason,
  }) {
    return TradeOffer(
      id: id ?? this.id,
      offererId: offererId ?? this.offererId,
      receiverId: receiverId ?? this.receiverId,
      offered: offered ?? this.offered,
      requested: requested ?? this.requested,
      pricePerUnit: pricePerUnit ?? this.pricePerUnit,
      createdTurn: createdTurn ?? this.createdTurn,
      expirationTurn: expirationTurn ?? this.expirationTurn,
      status: status ?? this.status,
      acceptedTurn: acceptedTurn ?? this.acceptedTurn,
      rejectionReason: rejectionReason ?? this.rejectionReason,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TradeOffer &&
        other.id == id &&
        other.offererId == offererId &&
        other.receiverId == receiverId &&
        other.offered == offered &&
        other.requested == requested &&
        other.pricePerUnit == pricePerUnit &&
        other.createdTurn == createdTurn &&
        other.expirationTurn == expirationTurn &&
        other.status == status &&
        other.acceptedTurn == acceptedTurn &&
        other.rejectionReason == rejectionReason;
  }

  @override
  int get hashCode => Object.hash(
    id,
    offererId,
    receiverId,
    offered,
    requested,
    pricePerUnit,
    createdTurn,
    expirationTurn,
    status,
    acceptedTurn,
    rejectionReason,
  );

  @override
  String toString() =>
      'TradeOffer($id, $offererId -> $receiverId, status: ${status.name})';
}

/// A recorded, executed player-to-player trade.
class TradeExecution {
  const TradeExecution({
    required this.turn,
    required this.offerId,
    required this.offererId,
    required this.receiverId,
    required this.offered,
    required this.requested,
  });

  final int turn;
  final String offerId;
  final String offererId;
  final String receiverId;
  final ResourceInventory offered;
  final ResourceInventory requested;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TradeExecution &&
        other.turn == turn &&
        other.offerId == offerId &&
        other.offererId == offererId &&
        other.receiverId == receiverId &&
        other.offered == offered &&
        other.requested == requested;
  }

  @override
  int get hashCode =>
      Object.hash(turn, offerId, offererId, receiverId, offered, requested);

  @override
  String toString() => 'TradeExecution($offerId, turn $turn)';
}

/// The complete state of all player-to-player trade offers.
class TradeState {
  const TradeState({
    this.offers = const <TradeOffer>[],
    this.executions = const <TradeExecution>[],
  });

  /// All offers, including resolved ones.
  final List<TradeOffer> offers;

  /// All executed trades, in deterministic order.
  final List<TradeExecution> executions;

  /// Pending offers sent to [playerId] (they are the receiver).
  List<TradeOffer> incomingPending(String playerId) {
    return offers
        .where((o) => o.receiverId == playerId && o.isPending)
        .toList();
  }

  /// Pending offers sent by [playerId] (they are the offerer).
  List<TradeOffer> outgoingPending(String playerId) {
    return offers.where((o) => o.offererId == playerId && o.isPending).toList();
  }

  TradeState copyWith({
    List<TradeOffer>? offers,
    List<TradeExecution>? executions,
  }) {
    return TradeState(
      offers: offers ?? this.offers,
      executions: executions ?? this.executions,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TradeState &&
        listEquals(other.offers, offers) &&
        listEquals(other.executions, executions);
  }

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(offers), Object.hashAll(executions));

  @override
  String toString() => 'TradeState(offers: ${offers.length})';
}

/// Deterministic player-to-player trade rules.
///
/// All methods are pure and leave the original state unchanged on failure.
class TradeRules {
  const TradeRules._();

  /// Creates a trade offer from [offererId] to [receiverId].
  ///
  /// The offerer must own every resource in [offered]. The offer is recorded
  /// as pending and expires after [expirationTurn].
  static GameState createOffer({
    required GameState state,
    required String offererId,
    required String receiverId,
    required ResourceInventory offered,
    required ResourceInventory requested,
    int pricePerUnit = 0,
    required int createdTurn,
    required int expirationTurn,
  }) {
    _requirePlayer(state, offererId);
    _requirePlayer(state, receiverId);
    if (offererId == receiverId) {
      throw const TradeException(
        TradeError.selfTrade,
        'A player cannot trade with themself.',
      );
    }
    if (expirationTurn <= createdTurn) {
      throw const TradeException(
        TradeError.staleOffer,
        'An offer must expire after it is created.',
      );
    }
    final offerer = state.playerById(offererId)!;
    if (!offerer.resources.canAfford(offered)) {
      throw TradeException(
        TradeError.insufficientResources,
        '${offerer.displayName} cannot offer $offered.',
      );
    }
    // Prevent duplicate pending offers between the same pair on the same terms.
    final existing = state.tradeState.offers.where(
      (o) =>
          o.isPending &&
          o.offererId == offererId &&
          o.receiverId == receiverId &&
          o.offered == offered &&
          o.requested == requested,
    );
    if (existing.isNotEmpty) {
      throw const TradeException(
        TradeError.duplicateAcceptance,
        'An identical pending offer already exists.',
      );
    }

    final offer = TradeOffer(
      id: 'trade_${state.tradeState.offers.length}',
      offererId: offererId,
      receiverId: receiverId,
      offered: offered,
      requested: requested,
      pricePerUnit: pricePerUnit,
      createdTurn: createdTurn,
      expirationTurn: expirationTurn,
    );

    return state.copyWith(
      tradeState: state.tradeState.copyWith(
        offers: [...state.tradeState.offers, offer],
      ),
    );
  }

  /// Accepts [offerId] on behalf of [playerId], who must be the receiver.
  ///
  /// The receiver must own every resource in [requested]. The transfer is
  /// atomic: the offerer's [offered] and the receiver's [requested] are
  /// exchanged simultaneously, or neither happens. Accepting marks the offer
  /// accepted and records the execution. Duplicate acceptance is impossible
  /// because the offer status changes to accepted.
  static GameState acceptOffer({
    required GameState state,
    required String playerId,
    required String offerId,
    required int currentTurn,
  }) {
    _requirePlayer(state, playerId);
    final offer = _findOffer(state, offerId);
    if (offer.receiverId != playerId) {
      throw TradeException(
        TradeError.notReceiver,
        'Only ${_displayName(state, offer.receiverId)} may accept this offer.',
      );
    }
    if (!offer.isPending) {
      throw TradeException(
        TradeError.offerAlreadyResolved,
        'This offer is already ${offer.status.name}.',
      );
    }
    if (offer.isExpiredAt(currentTurn)) {
      throw TradeException(
        TradeError.offerExpired,
        'This offer expired on turn ${offer.expirationTurn}.',
      );
    }

    final receiver = state.playerById(playerId)!;
    if (!receiver.resources.canAfford(offer.requested)) {
      throw TradeException(
        TradeError.insufficientResources,
        '${receiver.displayName} cannot provide ${offer.requested} to accept '
        'this offer.',
      );
    }

    // Atomic transfer: subtract from both, add to both.
    final updatedOfferer = state
        .playerById(offer.offererId)!
        .copyWith(
          resources: state
              .playerById(offer.offererId)!
              .resources
              .subtract(offer.offered)
              .add(offer.requested),
        );
    final updatedReceiver = receiver.copyWith(
      resources: receiver.resources
          .subtract(offer.requested)
          .add(offer.offered),
    );

    final accepted = offer.copyWith(
      status: TradeOfferStatus.accepted,
      acceptedTurn: currentTurn,
    );
    final execution = TradeExecution(
      turn: currentTurn,
      offerId: offer.id,
      offererId: offer.offererId,
      receiverId: offer.receiverId,
      offered: offer.offered,
      requested: offer.requested,
    );

    final players = state.players.map((p) {
      if (p.id == offer.offererId) return updatedOfferer;
      if (p.id == playerId) return updatedReceiver;
      return p;
    }).toList();

    return state.copyWith(
      players: List.unmodifiable(players),
      tradeState: state.tradeState.copyWith(
        offers: state.tradeState.offers.map((o) {
          if (o.id == offer.id) return accepted;
          return o;
        }).toList(),
        executions: [...state.tradeState.executions, execution],
      ),
    );
  }

  /// Rejects [offerId] on behalf of [playerId], who must be the receiver.
  static GameState rejectOffer({
    required GameState state,
    required String playerId,
    required String offerId,
    required int currentTurn,
    String? reason,
  }) {
    _requirePlayer(state, playerId);
    final offer = _findOffer(state, offerId);
    if (offer.receiverId != playerId) {
      throw TradeException(
        TradeError.notReceiver,
        'Only ${_displayName(state, offer.receiverId)} may reject this offer.',
      );
    }
    if (!offer.isPending) {
      throw TradeException(
        TradeError.offerAlreadyResolved,
        'This offer is already ${offer.status.name}.',
      );
    }

    final rejected = offer.copyWith(
      status: TradeOfferStatus.rejected,
      rejectionReason: reason,
    );
    return state.copyWith(
      tradeState: state.tradeState.copyWith(
        offers: state.tradeState.offers.map((o) {
          if (o.id == offer.id) return rejected;
          return o;
        }).toList(),
      ),
    );
  }

  /// Cancels [offerId] on behalf of [playerId], who must be the offerer.
  ///
  /// Only the offerer may cancel, and only while the offer is pending.
  static GameState cancelOffer({
    required GameState state,
    required String playerId,
    required String offerId,
    required int currentTurn,
  }) {
    _requirePlayer(state, playerId);
    final offer = _findOffer(state, offerId);
    if (offer.offererId != playerId) {
      throw TradeException(
        TradeError.notOfferer,
        'Only ${_displayName(state, offer.offererId)} may cancel this offer.',
      );
    }
    if (!offer.isPending) {
      throw TradeException(
        TradeError.offerAlreadyResolved,
        'This offer is already ${offer.status.name}.',
      );
    }

    final cancelled = offer.copyWith(status: TradeOfferStatus.cancelled);
    return state.copyWith(
      tradeState: state.tradeState.copyWith(
        offers: state.tradeState.offers.map((o) {
          if (o.id == offer.id) return cancelled;
          return o;
        }).toList(),
      ),
    );
  }

  /// Expires every pending offer whose [expirationTurn] has passed.
  static GameState expireOffers({
    required GameState state,
    required int currentTurn,
  }) {
    var result = state;
    var changed = false;
    for (final offer in [
      ...state.tradeState.offers,
    ].where((o) => o.isPending)) {
      if (offer.isExpiredAt(currentTurn)) {
        result = result.copyWith(
          tradeState: result.tradeState.copyWith(
            offers: result.tradeState.offers.map((o) {
              if (o.id == offer.id) {
                changed = true;
                return o.copyWith(status: TradeOfferStatus.expired);
              }
              return o;
            }).toList(),
          ),
        );
      }
    }
    return changed ? result : state;
  }

  // ---------------------------------------------------------------------
  // Previews

  /// Whether [acceptOffer] would succeed without applying it.
  static bool assessAccept({
    required GameState state,
    required String playerId,
    required String offerId,
    required int currentTurn,
  }) {
    try {
      final offer = _findOffer(state, offerId);
      if (offer.receiverId != playerId) return false;
      if (!offer.isPending) return false;
      if (offer.isExpiredAt(currentTurn)) return false;
      final receiver = state.playerById(playerId);
      if (receiver == null) return false;
      return receiver.resources.canAfford(offer.requested);
    } on TradeException {
      return false;
    }
  }

  // ---------------------------------------------------------------------
  // Internals

  static TradeOffer _findOffer(GameState state, String offerId) {
    for (final o in state.tradeState.offers) {
      if (o.id == offerId) return o;
    }
    throw TradeException(
      TradeError.unknownOffer,
      'Trade offer "$offerId" does not exist.',
    );
  }

  static PlayerState _requirePlayer(GameState state, String playerId) {
    final player = state.playerById(playerId);
    if (player == null) {
      throw TradeException(
        TradeError.unknownPlayer,
        'Unknown player "$playerId".',
      );
    }
    return player;
  }

  static String _displayName(GameState state, String playerId) {
    final player = state.playerById(playerId);
    return player?.displayName ?? playerId;
  }
}
