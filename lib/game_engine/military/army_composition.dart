import '../internal/equality.dart';
import 'military_unit.dart';

/// Immutable composition of the individual soldiers in an [Army].
///
/// Soldiers are stored as unique [MilitaryUnit] instances so casualties and
/// disbanding remove exact identities rather than arbitrary counts. The list
/// is canonically ordered by type then id for deterministic battles and
/// serialization.
class ArmyComposition {
  ArmyComposition({List<MilitaryUnit> units = const []})
    : units = List.unmodifiable(_canonical(units));

  /// An empty composition with no soldiers.
  factory ArmyComposition.empty() => ArmyComposition();

  /// Builds a composition from per-type counts, generating deterministic ids
  /// of the form `<type>-<index>`.
  factory ArmyComposition.fromCounts(Map<UnitTypeId, int> counts) {
    final units = <MilitaryUnit>[];
    for (final entry in counts.entries) {
      final type = entry.key;
      final count = entry.value;
      if (count < 0) {
        throw ArgumentError.value(
          count,
          'counts[${type.name}]',
          'cannot be negative',
        );
      }
      for (var i = 0; i < count; i++) {
        units.add(MilitaryCatalog.createUnit('${type.name}-$i', type));
      }
    }
    return ArmyComposition(units: units);
  }

  static List<MilitaryUnit> _canonical(List<MilitaryUnit> units) {
    final seen = <String>{};
    final result = <MilitaryUnit>[];
    for (final unit in units) {
      if (!seen.add(unit.id)) {
        throw ArgumentError.value(
          unit.id,
          'units',
          'duplicate unit id "${unit.id}"',
        );
      }
      if (!MilitaryCatalog.isKnown(unit.typeId)) {
        throw ArgumentError.value(unit.typeId, 'units', 'unknown unit type');
      }
      result.add(unit);
    }
    result.sort((a, b) {
      final typeCompare = a.typeId.index.compareTo(b.typeId.index);
      return typeCompare != 0 ? typeCompare : a.id.compareTo(b.id);
    });
    return result;
  }

  final List<MilitaryUnit> units;

  bool get isEmpty => units.isEmpty;
  int get totalUnits => units.length;

  int countOf(UnitTypeId typeId) {
    var count = 0;
    for (final unit in units) {
      if (unit.typeId == typeId) count++;
    }
    return count;
  }

  Map<UnitTypeId, int> get counts {
    final result = <UnitTypeId, int>{};
    for (final unit in units) {
      result[unit.typeId] = (result[unit.typeId] ?? 0) + 1;
    }
    return Map.unmodifiable(result);
  }

  List<String> get unitIds => List.unmodifiable(units.map((unit) => unit.id));

  int get attackStrength {
    var total = 0;
    for (final unit in units) {
      total += unit.effectiveAttack;
    }
    return total;
  }

  int get defenseStrength {
    var total = 0;
    for (final unit in units) {
      total += unit.effectiveDefense;
    }
    return total;
  }

  int get movement {
    if (units.isEmpty) return 0;
    var best = 0;
    for (final unit in units) {
      if (unit.movement > best) best = unit.movement;
    }
    return best;
  }

  int get rangedAttack {
    var total = 0;
    for (final unit in units) {
      if (unit.range > 0) total += unit.effectiveAttack;
    }
    return total;
  }

  ArmyComposition add(MilitaryUnit unit) =>
      ArmyComposition(units: [...units, unit]);

  ArmyComposition removeUnit(String unitId) =>
      ArmyComposition(units: units.where((unit) => unit.id != unitId).toList());

  ArmyComposition removeUnits(UnitTypeId typeId, int count) {
    if (count <= 0) return this;
    var remaining = count;
    final removed = <MilitaryUnit>[];
    final kept = <MilitaryUnit>[];
    for (final unit in units) {
      if (remaining > 0 && unit.typeId == typeId) {
        remaining--;
        removed.add(unit);
      } else {
        kept.add(unit);
      }
    }
    if (removed.isEmpty) return this;
    return ArmyComposition(units: kept);
  }

  ArmyComposition withMoraleOf(String unitId, int morale) => ArmyComposition(
    units: [
      for (final unit in units)
        unit.id == unitId ? unit.withMorale(morale) : unit,
    ],
  );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ArmyComposition && listEquals(other.units, units);
  }

  @override
  int get hashCode => Object.hashAll(units);

  @override
  String toString() => 'ArmyComposition(units: $totalUnits, counts: $counts)';
}
