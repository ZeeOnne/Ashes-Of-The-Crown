import '../random/seeded_random.dart';
import '../world/region.dart';
import 'army_composition.dart';
import 'military_unit.dart';

enum BattleFormation { frontline, flank, rearline, reserve }

enum BattleOrder { advance, hold, charge, flank, defend, retreat }

enum BattleOutcome {
  attackerVictory,
  defenderVictory,
  draw,
  attackerRetreat,
  defenderRetreat,
}

enum BattleError {
  invalidOrder,
  unsupportedOrderTarget,
  emptyArmy,
  unknownRegion,
}

class BattleException implements Exception {
  const BattleException(this.error, this.message);

  final BattleError error;
  final String message;

  @override
  String toString() => 'BattleException(${error.name}): $message';
}

class BattleDeployment {
  const BattleDeployment({
    required this.front,
    required this.flank,
    required this.rear,
    required this.reserve,
  });

  final int front;
  final int flank;
  final int rear;
  final int reserve;

  int get total => front + flank + rear + reserve;
}

class BattleInput {
  const BattleInput({
    required this.battleId,
    required this.regionId,
    required this.attackerUnits,
    required this.defenderUnits,
    required this.attackerFormation,
    required this.defenderFormation,
    required this.attackerOrder,
    required this.defenderOrder,
    required this.seed,
    this.attackerReinforcements = 0,
    this.defenderReinforcements = 0,
    this.attackerSupplied = true,
    this.defenderSupplied = true,
    this.fortification = 0,
    this.attackerMorale = 100,
    this.defenderMorale = 100,
  });

  final String battleId;
  final RegionId regionId;
  final ArmyComposition attackerUnits;
  final ArmyComposition defenderUnits;
  final BattleFormation attackerFormation;
  final BattleFormation defenderFormation;
  final BattleOrder attackerOrder;
  final BattleOrder defenderOrder;
  final int seed;
  final int attackerReinforcements;
  final int defenderReinforcements;
  final bool attackerSupplied;
  final bool defenderSupplied;
  final int fortification;
  final int attackerMorale;
  final int defenderMorale;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is BattleInput &&
        other.battleId == battleId &&
        other.regionId == regionId &&
        other.attackerUnits == attackerUnits &&
        other.defenderUnits == defenderUnits &&
        other.attackerFormation == attackerFormation &&
        other.defenderFormation == defenderFormation &&
        other.attackerOrder == attackerOrder &&
        other.defenderOrder == defenderOrder &&
        other.seed == seed &&
        other.attackerReinforcements == attackerReinforcements &&
        other.defenderReinforcements == defenderReinforcements &&
        other.attackerSupplied == attackerSupplied &&
        other.defenderSupplied == defenderSupplied &&
        other.fortification == fortification &&
        other.attackerMorale == attackerMorale &&
        other.defenderMorale == defenderMorale;
  }

  @override
  int get hashCode => Object.hash(
    battleId,
    regionId,
    attackerUnits,
    defenderUnits,
    attackerFormation,
    defenderFormation,
    attackerOrder,
    defenderOrder,
    seed,
    attackerReinforcements,
    defenderReinforcements,
    attackerSupplied,
    defenderSupplied,
    fortification,
    attackerMorale,
    defenderMorale,
  );
}

class BattleResult {
  const BattleResult({
    required this.outcome,
    required this.attackerRemaining,
    required this.defenderRemaining,
    required this.attackerCasualties,
    required this.defenderCasualties,
    required this.attackerMorale,
    required this.defenderMorale,
    required this.log,
    this.attackerLostUnits = const <UnitTypeId, int>{},
    this.defenderLostUnits = const <UnitTypeId, int>{},
  });

  final BattleOutcome outcome;
  final ArmyComposition attackerRemaining;
  final ArmyComposition defenderRemaining;
  final int attackerCasualties;
  final int defenderCasualties;
  final int attackerMorale;
  final int defenderMorale;
  final List<String> log;
  final Map<UnitTypeId, int> attackerLostUnits;
  final Map<UnitTypeId, int> defenderLostUnits;

  bool get attackerRouted =>
      outcome == BattleOutcome.attackerRetreat ||
      (outcome == BattleOutcome.defenderVictory && attackerMorale <= 0);

  bool get defenderRouted =>
      outcome == BattleOutcome.defenderRetreat ||
      (outcome == BattleOutcome.attackerVictory && defenderMorale <= 0);

  @override
  String toString() =>
      'BattleResult($outcome, attacker lost $attackerCasualties, '
      'defender lost $defenderCasualties)';
}

/// Deterministic tactical battle resolution.
///
/// The engine is pure: identical [BattleInput] and seed values always produce
/// the same [BattleResult]. Formations deploy units to front, flank, rear and
/// reserve lines; orders and unit properties modify combat power; terrain and
/// fortification shift the advantage; supply and morale determine routs and
/// retreat. Casualties are removed deterministically from the composition.
class BattleEngine {
  const BattleEngine._();

  static List<String> validateOrders(
    ArmyComposition attackerUnits,
    ArmyComposition defenderUnits,
    BattleOrder attackerOrder,
    BattleOrder defenderOrder,
  ) {
    final errors = <String>[];
    if (attackerUnits.isEmpty) {
      errors.add('The attacking army has no soldiers.');
    }
    if (defenderUnits.isEmpty) {
      errors.add('The defending army has no soldiers.');
    }
    if (_orderRequiresManeuver(attackerOrder) &&
        !_hasManeuverUnit(attackerUnits)) {
      errors.add(
        '${_orderName(attackerOrder)} requires cavalry, archers or heavy infantry.',
      );
    }
    if (_orderRequiresManeuver(defenderOrder) &&
        !_hasManeuverUnit(defenderUnits)) {
      errors.add(
        '${_orderName(defenderOrder)} requires cavalry, archers or heavy infantry.',
      );
    }
    return errors;
  }

  static bool isValidOrder(ArmyComposition units, BattleOrder order) =>
      validateOrders(units, units, order, BattleOrder.hold).isEmpty;

  static BattleResult resolve(BattleInput input) {
    final errors = validateOrders(
      input.attackerUnits,
      input.defenderUnits,
      input.attackerOrder,
      input.defenderOrder,
    );
    if (errors.isNotEmpty) {
      throw BattleException(BattleError.invalidOrder, errors.join(' '));
    }

    final random = SeededRandom(input.seed);
    final attackerDeployment = _deploy(
      input.attackerUnits,
      input.attackerFormation,
    );
    final defenderDeployment = _deploy(
      input.defenderUnits,
      input.defenderFormation,
    );

    final terrainBonus = _terrainModifier(input.regionId);
    final attackerAttack = _effectiveAttack(
      input.attackerUnits,
      input.attackerFormation,
      input.attackerOrder,
      true,
      terrainBonus,
      input.attackerSupplied,
      input.attackerReinforcements,
    );
    final defenderDefense = _effectiveDefense(
      input.defenderUnits,
      input.defenderFormation,
      input.defenderOrder,
      false,
      terrainBonus,
      input.defenderSupplied,
      input.defenderReinforcements,
      input.fortification,
    );

    final attackerBasePower = attackerAttack * input.attackerMorale ~/ 100;
    final defenderBasePower = defenderDefense * input.defenderMorale ~/ 100;

    final crisis = random.nextInt(100);
    var attackerPower = attackerBasePower;
    var defenderPower = defenderBasePower;
    if (crisis < 12 && _hasProperty(input.attackerUnits, UnitProperty.shock)) {
      attackerPower = (attackerPower * 11 / 10).round();
    }
    if (crisis > 88 && _hasProperty(input.defenderUnits, UnitProperty.shield)) {
      defenderPower = (defenderPower * 11 / 10).round();
    }

    final log = <String>[
      'Battle ${input.battleId} in ${input.regionId.name}.',
      'Deployment: attacker F${attackerDeployment.front} '
          'L${attackerDeployment.flank} R${attackerDeployment.rear} '
          'S${attackerDeployment.reserve}; defender '
          'F${defenderDeployment.front} L${defenderDeployment.flank} '
          'R${defenderDeployment.rear} S${defenderDeployment.reserve}.',
      'Attacker power $attackerPower; defender power $defenderPower.',
    ];

    if (input.attackerOrder == BattleOrder.retreat &&
        input.defenderOrder != BattleOrder.retreat) {
      final losses = _casualtyCount(input.attackerUnits.totalUnits, 25);
      final remaining = input.attackerUnits.removeUnits(
        _dominantType(input.attackerUnits),
        losses,
      );
      log.add('The attacker retreats, losing $losses soldiers.');
      return BattleResult(
        outcome: BattleOutcome.attackerRetreat,
        attackerRemaining: remaining,
        defenderRemaining: input.defenderUnits,
        attackerCasualties: losses,
        defenderCasualties: 0,
        attackerMorale: _clampMorale(input.attackerMorale - 20),
        defenderMorale: input.defenderMorale,
        attackerLostUnits: _lostByType(input.attackerUnits, remaining),
        defenderLostUnits: const <UnitTypeId, int>{},
        log: List.unmodifiable(log),
      );
    }

    if (input.defenderOrder == BattleOrder.retreat &&
        input.attackerOrder != BattleOrder.retreat) {
      final losses = _casualtyCount(input.defenderUnits.totalUnits, 50);
      final remaining = input.defenderUnits.removeUnits(
        _dominantType(input.defenderUnits),
        losses,
      );
      log.add('The defender breaks and retreats, losing $losses soldiers.');
      return BattleResult(
        outcome: BattleOutcome.defenderRetreat,
        attackerRemaining: input.attackerUnits,
        defenderRemaining: remaining,
        attackerCasualties: 0,
        defenderCasualties: losses,
        attackerMorale: input.attackerMorale,
        defenderMorale: _clampMorale(input.defenderMorale - 30),
        attackerLostUnits: const <UnitTypeId, int>{},
        defenderLostUnits: _lostByType(input.defenderUnits, remaining),
        log: List.unmodifiable(log),
      );
    }

    if (input.attackerOrder == BattleOrder.retreat &&
        input.defenderOrder == BattleOrder.retreat) {
      final attackerLosses = _casualtyCount(input.attackerUnits.totalUnits, 20);
      final defenderLosses = _casualtyCount(input.defenderUnits.totalUnits, 20);
      log.add('Both armies disengage.');
      final attackerRemaining = input.attackerUnits.removeUnits(
        _dominantType(input.attackerUnits),
        attackerLosses,
      );
      final defenderRemaining = input.defenderUnits.removeUnits(
        _dominantType(input.defenderUnits),
        defenderLosses,
      );
      return BattleResult(
        outcome: BattleOutcome.draw,
        attackerRemaining: attackerRemaining,
        defenderRemaining: defenderRemaining,
        attackerCasualties: attackerLosses,
        defenderCasualties: defenderLosses,
        attackerMorale: _clampMorale(input.attackerMorale - 10),
        defenderMorale: _clampMorale(input.defenderMorale - 10),
        attackerLostUnits: _lostByType(input.attackerUnits, attackerRemaining),
        defenderLostUnits: _lostByType(input.defenderUnits, defenderRemaining),
        log: List.unmodifiable(log),
      );
    }

    var attackerLosses = _casualtyCount(
      input.attackerUnits.totalUnits,
      _clampCasualties(
        (defenderPower * 0.55 / 10).round(),
        input.attackerUnits.totalUnits,
      ),
    );
    var defenderLosses = _casualtyCount(
      input.defenderUnits.totalUnits,
      _clampCasualties(
        (attackerPower * 0.55 / 10).round(),
        input.defenderUnits.totalUnits,
      ),
    );

    var attackerMorale = _clampMorale(
      input.attackerMorale - attackerLosses * 3,
    );
    var defenderMorale = _clampMorale(
      input.defenderMorale - defenderLosses * 3,
    );

    var outcome = BattleOutcome.draw;
    if (attackerMorale == 0) {
      outcome = BattleOutcome.defenderVictory;
    } else if (defenderMorale == 0) {
      outcome = BattleOutcome.attackerVictory;
    } else if (attackerPower >= defenderPower * 115 ~/ 100) {
      outcome = BattleOutcome.attackerVictory;
    } else if (defenderPower >= attackerPower * 115 ~/ 100) {
      outcome = BattleOutcome.defenderVictory;
    } else {
      outcome = BattleOutcome.draw;
    }

    if (outcome == BattleOutcome.attackerVictory && defenderMorale == 0) {
      outcome = BattleOutcome.defenderVictory;
    }
    if (outcome == BattleOutcome.defenderVictory && attackerMorale == 0) {
      outcome = BattleOutcome.attackerVictory;
    }

    log.add(
      'The attacker loses $attackerLosses and the defender loses '
      '$defenderLosses; morale ${attackerMorale}/${defenderMorale}.',
    );
    log.add('Outcome: ${_outcomeName(outcome)}.');

    final attackerRemaining = input.attackerUnits.removeUnits(
      _dominantType(input.attackerUnits),
      attackerLosses,
    );
    final defenderRemaining = input.defenderUnits.removeUnits(
      _dominantType(input.defenderUnits),
      defenderLosses,
    );
    return BattleResult(
      outcome: outcome,
      attackerRemaining: attackerRemaining,
      defenderRemaining: defenderRemaining,
      attackerCasualties: attackerLosses,
      defenderCasualties: defenderLosses,
      attackerMorale: attackerMorale,
      defenderMorale: defenderMorale,
      attackerLostUnits: _lostByType(input.attackerUnits, attackerRemaining),
      defenderLostUnits: _lostByType(input.defenderUnits, defenderRemaining),
      log: List.unmodifiable(log),
    );
  }

  static BattleDeployment _deploy(
    ArmyComposition composition,
    BattleFormation formation,
  ) {
    final total = composition.totalUnits;
    switch (formation) {
      case BattleFormation.frontline:
        return BattleDeployment(front: total, flank: 0, rear: 0, reserve: 0);
      case BattleFormation.flank:
        final front = (total * 3) ~/ 5;
        return BattleDeployment(
          front: front,
          flank: total - front,
          rear: 0,
          reserve: 0,
        );
      case BattleFormation.rearline:
        return BattleDeployment(front: 0, flank: 0, rear: total, reserve: 0);
      case BattleFormation.reserve:
        return BattleDeployment(front: 0, flank: 0, rear: 0, reserve: total);
    }
  }

  static int _effectiveAttack(
    ArmyComposition composition,
    BattleFormation formation,
    BattleOrder order,
    bool isAttacker,
    double terrain,
    bool supplied,
    int reinforcements,
  ) {
    var power = composition.attackStrength;
    if (power == 0) return 0;
    switch (formation) {
      case BattleFormation.frontline:
        power = (power * 1.05).round();
        break;
      case BattleFormation.flank:
        power = (power * 1.10).round();
        break;
      case BattleFormation.rearline:
        power = (power * 0.90).round();
        break;
      case BattleFormation.reserve:
        power = (power * 1.20).round();
        break;
    }
    switch (order) {
      case BattleOrder.advance:
        power = (power * 1.15).round();
        break;
      case BattleOrder.hold:
      case BattleOrder.defend:
        power = (power * 0.90).round();
        break;
      case BattleOrder.charge:
        power = (power * 1.25).round();
        break;
      case BattleOrder.flank:
        power = (power * 1.20).round();
        break;
      case BattleOrder.retreat:
        power = (power * 0.50).round();
        break;
    }
    if (!supplied) power = (power * 3 / 4).round();
    if (reinforcements > 0) power += reinforcements * 5;
    if (terrain != 1.0) power = (power * terrain).round();
    return power;
  }

  static int _effectiveDefense(
    ArmyComposition composition,
    BattleFormation formation,
    BattleOrder order,
    bool isAttacker,
    double terrain,
    bool supplied,
    int reinforcements,
    int fortification,
  ) {
    var power = composition.defenseStrength;
    if (power == 0) return 0;
    switch (formation) {
      case BattleFormation.frontline:
        power = (power * 1.20).round();
        break;
      case BattleFormation.flank:
        power = (power * 1.05).round();
        break;
      case BattleFormation.rearline:
        power = (power * 0.95).round();
        break;
      case BattleFormation.reserve:
        power = (power * 1.10).round();
        break;
    }
    switch (order) {
      case BattleOrder.advance:
        power = (power * 0.90).round();
        break;
      case BattleOrder.hold:
      case BattleOrder.defend:
        power = (power * 1.30).round();
        break;
      case BattleOrder.charge:
      case BattleOrder.flank:
        power = (power * 0.85).round();
        break;
      case BattleOrder.retreat:
        power = (power * 0.60).round();
        break;
    }
    if (fortification > 0) {
      power = (power + fortification * 2).round();
    }
    if (!supplied) power = (power * 3 / 4).round();
    if (reinforcements > 0) power += reinforcements * 4;
    if (terrain != 1.0) power = (power * terrain).round();
    return power;
  }

  static double _terrainModifier(RegionId region) {
    return switch (region) {
      RegionId.imperialHeartlands => 1.05,
      RegionId.verdantPlains => 1.0,
      RegionId.ironMountains => 1.10,
      RegionId.easternCoast => 1.05,
      RegionId.oldwood => 1.08,
      RegionId.southernMarches => 1.03,
      RegionId.northernBastion => 1.12,
      RegionId.scholarsValley => 1.07,
    };
  }

  static bool _hasManeuverUnit(ArmyComposition composition) {
    for (final unit in composition.units) {
      if (unit.typeId == UnitTypeId.cavalry ||
          unit.typeId == UnitTypeId.archer ||
          unit.typeId == UnitTypeId.heavyInfantry) {
        return true;
      }
    }
    return false;
  }

  static bool _hasProperty(ArmyComposition composition, UnitProperty property) {
    for (final unit in composition.units) {
      if (unit.definition.properties.contains(property)) return true;
    }
    return false;
  }

  static bool _orderRequiresManeuver(BattleOrder order) =>
      order == BattleOrder.charge || order == BattleOrder.flank;

  static String _orderName(BattleOrder order) => switch (order) {
    BattleOrder.advance => 'Advance',
    BattleOrder.hold => 'Hold position',
    BattleOrder.charge => 'Charge',
    BattleOrder.flank => 'Flank',
    BattleOrder.defend => 'Defend',
    BattleOrder.retreat => 'Retreat',
  };

  static String _outcomeName(BattleOutcome outcome) => switch (outcome) {
    BattleOutcome.attackerVictory => 'Attacker victory',
    BattleOutcome.defenderVictory => 'Defender victory',
    BattleOutcome.draw => 'Draw',
    BattleOutcome.attackerRetreat => 'Attacker retreat',
    BattleOutcome.defenderRetreat => 'Defender retreat',
  };

  static int _casualtyCount(int total, int desired) {
    if (total <= 0) return 0;
    return desired < 0 ? 0 : (desired > total ? total : desired);
  }

  static int _clampMorale(int value) =>
      value < 0 ? 0 : (value > 100 ? 100 : value);

  static int _clampCasualties(int desired, int total) {
    if (total <= 0) return 0;
    return desired < 0 ? 0 : (desired > total ? total : desired);
  }

  static Map<UnitTypeId, int> _lostByType(
    ArmyComposition original,
    ArmyComposition remaining,
  ) {
    final lost = <UnitTypeId, int>{};
    for (final entry in original.counts.entries) {
      final lostCount = entry.value - remaining.countOf(entry.key);
      if (lostCount > 0) lost[entry.key] = lostCount;
    }
    return Map.unmodifiable(lost);
  }

  static UnitTypeId _dominantType(ArmyComposition composition) {
    if (composition.isEmpty) return UnitTypeId.infantry;
    var best = composition.units.first.typeId;
    var bestCount = 0;
    for (final unit in composition.units) {
      final count = composition.countOf(unit.typeId);
      if (count > bestCount) {
        best = unit.typeId;
        bestCount = count;
      }
    }
    return best;
  }
}
