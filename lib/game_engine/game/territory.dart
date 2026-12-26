import '../internal/equality.dart';
import '../settlements/settlement.dart';
import '../world/region.dart';

/// The political and settlement state of one region of Aetherion.
///
/// [ownerId] is `null` for an unclaimed region. Settlements may only exist in
/// an owned territory, must belong to the territory's region, and have
/// unique ids within it.
class Territory {
  Territory({
    required this.regionId,
    this.ownerId,
    List<Settlement> settlements = const [],
  }) : settlements = _sorted(settlements) {
    final owner = ownerId;
    if (owner != null && owner.trim().isEmpty) {
      throw ArgumentError.value(
        owner,
        'ownerId',
        'Territory owner id must not be empty.',
      );
    }
    if (this.settlements.isNotEmpty && ownerId == null) {
      throw ArgumentError('An unclaimed territory cannot contain settlements.');
    }
    final ids = <String>{};
    for (final settlement in this.settlements) {
      if (settlement.regionId != regionId) {
        throw ArgumentError(
          'Settlement ${settlement.id} belongs to ${settlement.regionId.name}, '
          'not ${regionId.name}.',
        );
      }
      if (!ids.add(settlement.id)) {
        throw ArgumentError(
          'Duplicate settlement id "${settlement.id}" in ${regionId.name}.',
        );
      }
    }
  }

  static List<Settlement> _sorted(List<Settlement> settlements) {
    final sorted = List<Settlement>.of(settlements);
    sorted.sort((a, b) => a.id.compareTo(b.id));
    return List.unmodifiable(sorted);
  }

  final RegionId regionId;

  /// Owning player id, or `null` when the region is unclaimed.
  final String? ownerId;

  /// Settlements in this region, sorted by settlement id.
  final List<Settlement> settlements;

  bool get isOwned => ownerId != null;

  int get settlementCount => settlements.length;

  int get buildingCount {
    var total = 0;
    for (final settlement in settlements) {
      total += settlement.buildingCount;
    }
    return total;
  }

  /// Returns the settlement with [settlementId], or `null` if absent.
  Settlement? settlementById(String settlementId) {
    for (final settlement in settlements) {
      if (settlement.id == settlementId) return settlement;
    }
    return null;
  }

  /// Returns a copy with a new owner. Throws if the new owner is `null` while
  /// the territory still contains settlements; ownership rules check this
  /// first and report a typed error.
  Territory withOwner(String? newOwnerId) => Territory(
    regionId: regionId,
    ownerId: newOwnerId,
    settlements: settlements,
  );

  /// Returns a copy with [settlements] replacing the current list.
  Territory withSettlements(List<Settlement> updated) =>
      Territory(regionId: regionId, ownerId: ownerId, settlements: updated);

  /// Returns a copy with [settlement] replacing the settlement with the same
  /// id, or appended when it is new. The list is re-sorted canonically.
  Territory withSettlement(Settlement settlement) {
    final updated = [
      for (final existing in settlements)
        if (existing.id == settlement.id) settlement else existing,
    ];
    if (!settlements.any((existing) => existing.id == settlement.id)) {
      updated.add(settlement);
    }
    return withSettlements(updated);
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Territory &&
        other.regionId == regionId &&
        other.ownerId == ownerId &&
        listEquals(other.settlements, settlements);
  }

  @override
  int get hashCode =>
      Object.hash(regionId, ownerId, Object.hashAll(settlements));

  @override
  String toString() =>
      'Territory(${regionId.name}, owner: $ownerId, '
      'settlements: $settlementCount)';
}
