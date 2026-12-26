import '../internal/equality.dart';
import '../random/seeded_random.dart';
import '../resources/resource_type.dart';
import '../world/region.dart';

/// Errors returned by economic event operations.
enum EconomicEventError { unknownEvent }

/// Thrown when an economic event operation is invalid.
class EconomicEventException implements Exception {
  const EconomicEventException(this.error, this.message);

  final EconomicEventError error;
  final String message;

  @override
  String toString() => 'EconomicEventException(${error.name}): $message';
}

/// The kind of deterministic economic event.
enum EconomicEventType {
  poorHarvest,
  abundantHarvest,
  timberShortage,
  ironDiscovery,
  tradeDisruption,
  regionalProsperity,
  portBlockade,
}

/// A deterministic economic event that influences markets, production or
/// trade in one region for a number of turns.
class EconomicEvent {
  const EconomicEvent({
    required this.id,
    required this.type,
    required this.regionId,
    required this.turn,
    required this.durationTurns,
    required this.description,
    required this.active,
  });

  final String id;
  final EconomicEventType type;
  final RegionId regionId;
  final int turn;
  final int durationTurns;
  final String description;
  final bool active;

  /// Whether the event is in force at [currentTurn].
  bool isActiveAt(int currentTurn) =>
      active && currentTurn >= turn && currentTurn < turn + durationTurns;

  /// Price pressure (percent) applied to [resource] while active.
  int pricePressure(ResourceType resource) {
    if (!isActiveAt(0)) return 0; // placeholder; callers check isActiveAt
    return _pressure(resource);
  }

  int _pressure(ResourceType resource) {
    switch (type) {
      case EconomicEventType.poorHarvest:
        return resource == ResourceType.grain ? 40 : 0;
      case EconomicEventType.abundantHarvest:
        return resource == ResourceType.grain ? -30 : 0;
      case EconomicEventType.timberShortage:
        return resource == ResourceType.timber ? 50 : 0;
      case EconomicEventType.ironDiscovery:
        return resource == ResourceType.iron ? -40 : 0;
      case EconomicEventType.tradeDisruption:
        return 20;
      case EconomicEventType.regionalProsperity:
        return -15;
      case EconomicEventType.portBlockade:
        return resource == ResourceType.luxuryGoods ? 35 : 10;
    }
  }

  /// Demand pressure (percent) applied to [resource] while active.
  int demandPressure(ResourceType resource) {
    switch (type) {
      case EconomicEventType.poorHarvest:
        return resource == ResourceType.grain ? 30 : 0;
      case EconomicEventType.abundantHarvest:
        return resource == ResourceType.grain ? -20 : 0;
      case EconomicEventType.timberShortage:
        return resource == ResourceType.timber ? 40 : 0;
      case EconomicEventType.ironDiscovery:
        return resource == ResourceType.iron ? -20 : 0;
      case EconomicEventType.tradeDisruption:
        return 15;
      case EconomicEventType.regionalProsperity:
        return -10;
      case EconomicEventType.portBlockade:
        return resource == ResourceType.luxuryGoods ? 25 : 5;
    }
  }

  /// Production modifier (percent) applied to [resource] while active.
  int productionPressure(ResourceType resource) {
    switch (type) {
      case EconomicEventType.poorHarvest:
        return resource == ResourceType.grain ? -30 : 0;
      case EconomicEventType.abundantHarvest:
        return resource == ResourceType.grain ? 20 : 0;
      case EconomicEventType.timberShortage:
        return resource == ResourceType.timber ? -40 : 0;
      case EconomicEventType.ironDiscovery:
        return resource == ResourceType.iron ? 30 : 0;
      case EconomicEventType.tradeDisruption:
        return -10;
      case EconomicEventType.regionalProsperity:
        return 10;
      case EconomicEventType.portBlockade:
        return resource == ResourceType.luxuryGoods ? -20 : 0;
    }
  }

  EconomicEvent copyWith({
    String? id,
    EconomicEventType? type,
    RegionId? regionId,
    int? turn,
    int? durationTurns,
    String? description,
    bool? active,
  }) {
    return EconomicEvent(
      id: id ?? this.id,
      type: type ?? this.type,
      regionId: regionId ?? this.regionId,
      turn: turn ?? this.turn,
      durationTurns: durationTurns ?? this.durationTurns,
      description: description ?? this.description,
      active: active ?? this.active,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is EconomicEvent &&
        other.id == id &&
        other.type == type &&
        other.regionId == regionId &&
        other.turn == turn &&
        other.durationTurns == durationTurns &&
        other.description == description &&
        other.active == active;
  }

  @override
  int get hashCode =>
      Object.hash(id, type, regionId, turn, durationTurns, description, active);

  @override
  String toString() =>
      'EconomicEvent($id, ${type.name}, ${regionId.name}, turn $turn)';
}

/// The recorded history of economic events.
class EconomicEventState {
  const EconomicEventState({this.events = const <EconomicEvent>[]});

  final List<EconomicEvent> events;

  List<EconomicEvent> activeAt(int turn, [RegionId? regionId]) {
    return events.where((e) {
      if (!e.isActiveAt(turn)) return false;
      if (regionId != null && e.regionId != regionId) return false;
      return true;
    }).toList();
  }

  EconomicEventState copyWith({List<EconomicEvent>? events}) {
    return EconomicEventState(events: events ?? this.events);
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is EconomicEventState && listEquals(other.events, events);
  }

  @override
  int get hashCode => Object.hashAll(events);

  @override
  String toString() => 'EconomicEventState(events: ${events.length})';
}

/// Deterministic economic event generation and application.
///
/// Events are generated using [SeededRandom] derived from the game seed and
/// turn, so the same seed and game state always produce the same events.
class EconomicEventRules {
  const EconomicEventRules._();

  /// The per-turn base chance (in 1/1000) that an event occurs in any region.
  static const int eventChancePerTurn = 80;

  /// Generates eligible economic events for [turn] using [random].
  ///
  /// Returns events that should begin this turn. Existing events continue to
  /// be applied based on their duration.
  static List<EconomicEvent> generate({
    required SeededRandom random,
    required int seed,
    required int turn,
    required List<RegionId> regions,
  }) {
    final events = <EconomicEvent>[];
    final eventId = 'event_${turn}_${random.nextUint32()}';
    // Each region independently may receive an event.
    for (final region in regions) {
      if (random.nextInt(1000) >= eventChancePerTurn) continue;
      final type = _pickType(random);
      final duration = 2 + random.nextInt(4); // 2-5 turns
      final description = _description(type, region);
      events.add(
        EconomicEvent(
          id: 'event_${turn}_${region.name}',
          type: type,
          regionId: region,
          turn: turn,
          durationTurns: duration,
          description: description,
          active: true,
        ),
      );
    }
    return events;
  }

  /// Seeds the random generator for [turn] deterministically from [seed].
  static SeededRandom randomFor(int seed, int turn) {
    return SeededRandom(seed * 1000003 + turn * 7919 + 0x9E3779B9);
  }

  static EconomicEventType _pickType(SeededRandom random) {
    final types = EconomicEventType.values;
    return types[random.nextInt(types.length)];
  }

  static String _description(EconomicEventType type, RegionId region) {
    switch (type) {
      case EconomicEventType.poorHarvest:
        return 'Poor harvest in ${region.displayName}; grain is scarce.';
      case EconomicEventType.abundantHarvest:
        return 'Abundant harvest in ${region.displayName}; grain is plentiful.';
      case EconomicEventType.timberShortage:
        return 'Timber shortage in ${region.displayName}.';
      case EconomicEventType.ironDiscovery:
        return 'New iron deposit discovered in ${region.displayName}.';
      case EconomicEventType.tradeDisruption:
        return 'Trade routes disrupted in ${region.displayName}.';
      case EconomicEventType.regionalProsperity:
        return 'Regional prosperity in ${region.displayName}.';
      case EconomicEventType.portBlockade:
        return 'Port blockade in ${region.displayName}; luxury goods scarce.';
    }
  }
}
