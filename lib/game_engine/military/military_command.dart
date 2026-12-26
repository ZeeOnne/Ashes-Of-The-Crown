import '../internal/equality.dart';
import '../world/region.dart';
import 'military_unit.dart';
import 'tactical_battle.dart';

enum MilitaryCommandType {
  recruit,
  disband,
  formArmy,
  move,
  attack,
  declareWar,
  proposePeace,
  acceptPeace,
  rejectPeace,
  initiateSiege,
  advanceSiege,
  surrenderSiege,
  abandonSiege,
}

enum MilitaryError {
  notActivePlayer,
  unknownPlayer,
  unknownArmy,
  unknownSettlement,
  unknownRegion,
  unknownUnitType,
  unknownWar,
  unknownPeaceOffer,
  armyNotFound,
  notOwner,
  wrongTurn,
  insufficientResources,
  invalidQuantity,
  recruitmentNotAllowed,
  recruitmentLimitReached,
  armyNotFoundForOperation,
  invalidMove,
  movementLimitReached,
  armyAlreadyMoved,
  noSupply,
  hostileTerritory,
  warRequired,
  noActiveWar,
  invalidOrders,
  siegeNotAllowed,
  siegeNotActive,
  invalidPeace,
  peaceExpired,
  notPeaceParty,
  alreadyEnded,
  invalidCommand,
  unknownSiege,
  notSiegeParty,
  fortressRequired,
  emptyArmy,
  noDefenderArmy,
}

class MilitaryCommandException implements Exception {
  const MilitaryCommandException(this.error, this.message);

  final MilitaryError error;
  final String message;

  @override
  String toString() => 'MilitaryCommandException(${error.name}): $message';
}

/// Immutable player military intent.
///
/// A command names the acting player and one or more targets plus the tactical
/// data needed by the battle engine. The engine validates every field against
/// the authoritative [MilitaryState] and game resources; the command itself is
/// a value object, not an authorization.
class MilitaryCommand {
  const MilitaryCommand({
    required this.type,
    required this.playerId,
    this.armyId,
    this.targetArmyId,
    this.settlementId,
    this.regionId,
    this.targetPlayerId,
    this.unitTypeId,
    this.quantity = 1,
    this.attackerOrder = BattleOrder.advance,
    this.defenderOrder = BattleOrder.hold,
    this.attackerFormation = BattleFormation.frontline,
    this.defenderFormation = BattleFormation.frontline,
    this.seed = 0,
    this.reinforcements = 0,
    this.defenderReinforcements = 0,
    this.peaceOfferId,
    this.siegeId,
    this.sourceArmyIds = const <String>[],
    this.formedArmyId,
  });

  final MilitaryCommandType type;
  final String playerId;
  final String? armyId;
  final String? targetArmyId;
  final String? settlementId;
  final RegionId? regionId;
  final String? targetPlayerId;
  final UnitTypeId? unitTypeId;
  final int quantity;
  final BattleOrder attackerOrder;
  final BattleOrder defenderOrder;
  final BattleFormation attackerFormation;
  final BattleFormation defenderFormation;
  final int seed;
  final int reinforcements;
  final int defenderReinforcements;
  final String? peaceOfferId;
  final String? siegeId;
  final List<String> sourceArmyIds;
  final String? formedArmyId;

  MilitaryCommand copyWith({
    MilitaryCommandType? type,
    String? playerId,
    String? armyId,
    String? targetArmyId,
    String? settlementId,
    RegionId? regionId,
    String? targetPlayerId,
    UnitTypeId? unitTypeId,
    int? quantity,
    BattleOrder? attackerOrder,
    BattleOrder? defenderOrder,
    BattleFormation? attackerFormation,
    BattleFormation? defenderFormation,
    int? seed,
    int? reinforcements,
    int? defenderReinforcements,
    String? peaceOfferId,
    String? siegeId,
    List<String>? sourceArmyIds,
    String? formedArmyId,
  }) => MilitaryCommand(
    type: type ?? this.type,
    playerId: playerId ?? this.playerId,
    armyId: armyId ?? this.armyId,
    targetArmyId: targetArmyId ?? this.targetArmyId,
    settlementId: settlementId ?? this.settlementId,
    regionId: regionId ?? this.regionId,
    targetPlayerId: targetPlayerId ?? this.targetPlayerId,
    unitTypeId: unitTypeId ?? this.unitTypeId,
    quantity: quantity ?? this.quantity,
    attackerOrder: attackerOrder ?? this.attackerOrder,
    defenderOrder: defenderOrder ?? this.defenderOrder,
    attackerFormation: attackerFormation ?? this.attackerFormation,
    defenderFormation: defenderFormation ?? this.defenderFormation,
    seed: seed ?? this.seed,
    reinforcements: reinforcements ?? this.reinforcements,
    defenderReinforcements:
        defenderReinforcements ?? this.defenderReinforcements,
    peaceOfferId: peaceOfferId ?? this.peaceOfferId,
    siegeId: siegeId ?? this.siegeId,
    sourceArmyIds: sourceArmyIds ?? this.sourceArmyIds,
    formedArmyId: formedArmyId ?? this.formedArmyId,
  );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is MilitaryCommand &&
        other.type == type &&
        other.playerId == playerId &&
        other.armyId == armyId &&
        other.targetArmyId == targetArmyId &&
        other.settlementId == settlementId &&
        other.regionId == regionId &&
        other.targetPlayerId == targetPlayerId &&
        other.unitTypeId == unitTypeId &&
        other.quantity == quantity &&
        other.attackerOrder == attackerOrder &&
        other.defenderOrder == defenderOrder &&
        other.attackerFormation == attackerFormation &&
        other.defenderFormation == defenderFormation &&
        other.seed == seed &&
        other.reinforcements == reinforcements &&
        other.defenderReinforcements == defenderReinforcements &&
        other.peaceOfferId == peaceOfferId &&
        other.siegeId == siegeId &&
        listEquals(other.sourceArmyIds, sourceArmyIds) &&
        other.formedArmyId == formedArmyId;
  }

  @override
  int get hashCode => Object.hash(
    type,
    playerId,
    armyId,
    targetArmyId,
    settlementId,
    regionId,
    targetPlayerId,
    unitTypeId,
    quantity,
    attackerOrder,
    defenderOrder,
    attackerFormation,
    defenderFormation,
    seed,
    reinforcements,
    defenderReinforcements,
    peaceOfferId,
    siegeId,
  );

  @override
  String toString() => 'MilitaryCommand(${type.name}, $playerId)';

  /// Serializes this command to the JSON-friendly map carried by
  /// [MilitaryCommandPayload] over the wire.
  Map<String, Object?> toMap() {
    final json = <String, Object?>{
      'type': type.name,
      'playerId': playerId,
      'quantity': quantity,
      'attackerOrder': attackerOrder.name,
      'defenderOrder': defenderOrder.name,
      'attackerFormation': attackerFormation.name,
      'defenderFormation': defenderFormation.name,
      'seed': seed,
      'reinforcements': reinforcements,
      'defenderReinforcements': defenderReinforcements,
      'sourceArmyIds': sourceArmyIds,
    };
    if (armyId != null) json['armyId'] = armyId;
    if (targetArmyId != null) json['targetArmyId'] = targetArmyId;
    if (settlementId != null) json['settlementId'] = settlementId;
    if (regionId != null) json['regionId'] = regionId!.name;
    if (targetPlayerId != null) json['targetPlayerId'] = targetPlayerId;
    if (unitTypeId != null) json['unitTypeId'] = unitTypeId!.name;
    if (peaceOfferId != null) json['peaceOfferId'] = peaceOfferId;
    if (siegeId != null) json['siegeId'] = siegeId;
    if (formedArmyId != null) json['formedArmyId'] = formedArmyId;
    return json;
  }

  /// Parses [data] into a [MilitaryCommand]. Every field is type-checked and
  /// unknown enum values are rejected. [playerId] is the authority-bound
  /// acting player; it is never read from [data], so clients cannot forge it.
  factory MilitaryCommand.fromMap(
    Map<String, Object?> data, {
    String playerId = '',
  }) {
    final typeName = data['type'];
    if (typeName is! String) {
      throw MilitaryCommandException(
        MilitaryError.invalidCommand,
        'A military command requires a string "type".',
      );
    }
    final type = MilitaryCommandType.values.firstWhere(
      (candidate) => candidate.name == typeName,
      orElse: () => throw MilitaryCommandException(
        MilitaryError.invalidCommand,
        'Unknown military command type.',
      ),
    );

    UnitTypeId unitType(Object? raw) {
      if (raw is! String) {
        throw MilitaryCommandException(
          MilitaryError.unknownUnitType,
          'A unit type is required.',
        );
      }
      return UnitTypeId.values.firstWhere(
        (candidate) => candidate.name == raw,
        orElse: () => throw MilitaryCommandException(
          MilitaryError.unknownUnitType,
          'Unknown unit type.',
        ),
      );
    }

    RegionId regionId(Object? raw) {
      if (raw is! String) {
        throw MilitaryCommandException(
          MilitaryError.unknownRegion,
          'A region id is required.',
        );
      }
      return RegionId.values.firstWhere(
        (candidate) => candidate.name == raw,
        orElse: () => throw MilitaryCommandException(
          MilitaryError.unknownRegion,
          'Unknown region id.',
        ),
      );
    }

    BattleOrder order(Object? raw) {
      if (raw is! String) {
        throw MilitaryCommandException(
          MilitaryError.invalidOrders,
          'A battle order is required.',
        );
      }
      return BattleOrder.values.firstWhere(
        (candidate) => candidate.name == raw,
        orElse: () => throw MilitaryCommandException(
          MilitaryError.invalidOrders,
          'Unknown battle order.',
        ),
      );
    }

    BattleFormation formation(Object? raw) {
      if (raw is! String) {
        throw MilitaryCommandException(
          MilitaryError.invalidOrders,
          'A battle formation is required.',
        );
      }
      return BattleFormation.values.firstWhere(
        (candidate) => candidate.name == raw,
        orElse: () => throw MilitaryCommandException(
          MilitaryError.invalidOrders,
          'Unknown battle formation.',
        ),
      );
    }

    String? stringOrNull(Object? raw, String field) {
      if (raw == null) return null;
      if (raw is! String) {
        throw MilitaryCommandException(
          MilitaryError.invalidCommand,
          '$field must be a string.',
        );
      }
      return raw;
    }

    int? optionalInt(Object? raw) => raw is int ? raw : null;

    List<String> listOfStrings(Object? raw, String field) {
      if (raw is! List) {
        throw MilitaryCommandException(
          MilitaryError.invalidCommand,
          '$field must be a list.',
        );
      }
      final result = <String>[];
      for (final entry in raw) {
        if (entry is! String) {
          throw MilitaryCommandException(
            MilitaryError.invalidCommand,
            '$field must contain strings.',
          );
        }
        result.add(entry);
      }
      return result;
    }

    return MilitaryCommand(
      type: type,
      playerId: playerId,
      armyId: stringOrNull(data['armyId'], 'armyId'),
      targetArmyId: stringOrNull(data['targetArmyId'], 'targetArmyId'),
      settlementId: stringOrNull(data['settlementId'], 'settlementId'),
      regionId: data['regionId'] == null ? null : regionId(data['regionId']),
      targetPlayerId: stringOrNull(data['targetPlayerId'], 'targetPlayerId'),
      unitTypeId: data['unitTypeId'] == null
          ? null
          : unitType(data['unitTypeId']),
      quantity: optionalInt(data['quantity']) ?? 1,
      attackerOrder: order(data['attackerOrder'] ?? BattleOrder.advance.name),
      defenderOrder: order(data['defenderOrder'] ?? BattleOrder.hold.name),
      attackerFormation: formation(
        data['attackerFormation'] ?? BattleFormation.frontline.name,
      ),
      defenderFormation: formation(
        data['defenderFormation'] ?? BattleFormation.frontline.name,
      ),
      seed: optionalInt(data['seed']) ?? 0,
      reinforcements: optionalInt(data['reinforcements']) ?? 0,
      defenderReinforcements: optionalInt(data['defenderReinforcements']) ?? 0,
      peaceOfferId: stringOrNull(data['peaceOfferId'], 'peaceOfferId'),
      siegeId: stringOrNull(data['siegeId'], 'siegeId'),
      sourceArmyIds: listOfStrings(
        data['sourceArmyIds'] ?? <String>[],
        'sourceArmyIds',
      ),
      formedArmyId: stringOrNull(data['formedArmyId'], 'formedArmyId'),
    );
  }
}
