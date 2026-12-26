import 'dart:math' as math;

import '../diplomacy/treaty.dart';
import '../buildings/building.dart';
import '../game/game_state.dart';
import '../game/player_state.dart';
import '../resources/resource_inventory.dart';
import '../resources/resource_type.dart';
import '../rules/ownership_rules.dart';
import '../settlements/settlement.dart';
import '../world/region.dart';
import '../world/region_adjacency.dart';
import 'army.dart';
import 'army_composition.dart';
import 'army_location.dart';
import 'military_command.dart';
import 'military_state.dart';
import 'military_unit.dart';
import 'siege.dart';
import 'tactical_battle.dart';
import 'war.dart';

const int maxEngagements = 3;
const int siegeProgressThreshold = 100;

/// Pure military rules.
///
/// Every method takes an immutable [GameState] and returns a new one. Command
/// authorization is enforced here so both hot-seat and networked hosts share
/// the same rules; the host still binds the acting player to the connection.
class MilitaryRules {
  const MilitaryRules._();

  // ---------------------------------------------------------------------
  // Recruitment and disbanding

  static int recruitmentLimit(Settlement settlement) {
    final fortress = settlement.buildingOf(BuildingType.fortress);
    if (fortress == null || fortress.level < 1) return 0;
    return (2 + fortress.level * 2) > 8 ? 8 : (2 + fortress.level * 2);
  }

  static GameState recruitUnits({
    required GameState state,
    required String playerId,
    required String settlementId,
    required UnitTypeId unitTypeId,
    int quantity = 1,
    String? armyId,
  }) {
    _requireActivePlayer(state, playerId);
    _requirePlayer(state, playerId);
    if (quantity < 1) {
      throw MilitaryCommandException(
        MilitaryError.invalidQuantity,
        'Recruitment quantity must be at least one.',
      );
    }
    if (!MilitaryCatalog.isKnown(unitTypeId)) {
      throw MilitaryCommandException(
        MilitaryError.unknownUnitType,
        'Unknown unit type "${unitTypeId.name}".',
      );
    }
    final settlement = state.settlementById(settlementId);
    if (settlement == null) {
      throw MilitaryCommandException(
        MilitaryError.unknownSettlement,
        'Settlement "$settlementId" does not exist.',
      );
    }
    if (settlement.regionId != null &&
        state.ownerIdOf(settlement.regionId) != playerId) {
      throw MilitaryCommandException(
        MilitaryError.notOwner,
        'You may only recruit in settlements you own.',
      );
    }
    final fortress = settlement.buildingOf(BuildingType.fortress);
    if (fortress == null || fortress.level < 1) {
      throw MilitaryCommandException(
        MilitaryError.fortressRequired,
        'Recruitment requires a level-1-or-higher Fortress in the settlement.',
      );
    }
    final limit = recruitmentLimit(settlement);
    final key = _recruitmentKey(settlementId, state.round);
    final used = state.military.recruitmentThisRound[key] ?? 0;
    if (used + quantity > limit) {
      throw MilitaryCommandException(
        MilitaryError.recruitmentLimitReached,
        'The settlement may recruit ${limit - used} more unit(s) this round.',
      );
    }
    final definition = MilitaryCatalog.byId(unitTypeId);
    final cost = _multiply(definition.recruitmentCost, quantity);
    final player = state.playerById(playerId)!;
    if (!player.resources.canAfford(cost)) {
      throw MilitaryCommandException(
        MilitaryError.insufficientResources,
        'Recruiting ${quantity} ${definition.name}(s) requires '
        '${_formatCost(cost)}; you are short '
        '${_formatCost(player.resources.shortfall(cost))}.',
      );
    }

    final newUnits = <MilitaryUnit>[
      for (var i = 0; i < quantity; i++)
        MilitaryCatalog.createUnit(
          'unit-${state.military.nextUnitId + i}',
          unitTypeId,
        ),
    ];
    final nextUnitId = state.military.nextUnitId + quantity;

    late Army targetArmy;
    late bool createdArmy;
    if (armyId != null) {
      final existing = state.military.armyById(armyId);
      if (existing == null) {
        throw MilitaryCommandException(
          MilitaryError.unknownArmy,
          'Army "$armyId" does not exist.',
        );
      }
      if (existing.playerId != playerId) {
        throw MilitaryCommandException(
          MilitaryError.notOwner,
          'You may only recruit into your own armies.',
        );
      }
      targetArmy = existing.copyWith(
        composition: existing.composition.add(newUnits.first),
      );
      for (var i = 1; i < newUnits.length; i++) {
        targetArmy = targetArmy.copyWith(
          composition: targetArmy.composition.add(newUnits[i]),
        );
      }
      createdArmy = false;
    } else {
      final id = 'army-${state.military.nextArmyId}';
      targetArmy = Army(
        id: id,
        playerId: playerId,
        name: '${player.displayName} Army',
        composition: ArmyComposition(units: newUnits),
        homeRegionId: settlement.regionId.name,
        createdTurn: state.round,
      );
      createdArmy = true;
    }

    final armies = <Army>[...state.military.armies];
    final locations = <ArmyLocation>[...state.military.locations];
    if (createdArmy) {
      armies.add(targetArmy);
      locations.add(
        ArmyLocation(
          armyId: targetArmy.id,
          playerId: playerId,
          regionId: settlement.regionId,
          supplyStatus: supplyStatusFor(state, targetArmy, settlement.regionId),
        ),
      );
    } else {
      final index = armies.indexWhere((army) => army.id == targetArmy.id);
      armies[index] = targetArmy;
    }

    final recruitment = Map<String, int>.of(
      state.military.recruitmentThisRound,
    );
    recruitment[key] = used + quantity;

    final military = state.military.copyWith(
      armies: List.unmodifiable(armies),
      locations: List.unmodifiable(locations),
      nextArmyId: createdArmy
          ? state.military.nextArmyId + 1
          : state.military.nextArmyId,
      nextUnitId: nextUnitId,
      recruitmentThisRound: recruitment,
      log: [
        ...state.military.log,
        MilitaryLogEntry(
          turn: state.round,
          type: 'recruited',
          description:
              '$playerId recruited $quantity ${definition.name} in '
              '${settlement.name} into ${targetArmy.id}.',
        ),
      ],
    );

    return _withResources(
      state,
      playerId,
      player.resources.subtract(cost),
      military,
    );
  }

  static GameState disbandUnits({
    required GameState state,
    required String playerId,
    required String armyId,
    UnitTypeId? unitTypeId,
    int quantity = 0,
  }) {
    _requireActivePlayer(state, playerId);
    _requirePlayer(state, playerId);
    final army = state.military.armyById(armyId);
    if (army == null) {
      throw MilitaryCommandException(
        MilitaryError.unknownArmy,
        'Army "$armyId" does not exist.',
      );
    }
    if (army.playerId != playerId) {
      throw MilitaryCommandException(
        MilitaryError.notOwner,
        'You may only disband your own armies.',
      );
    }
    if (unitTypeId == null && quantity <= 0) {
      return _removeArmy(state, army, 'Disbanded the entire army ${army.id}.');
    }
    final type = unitTypeId ?? UnitTypeId.infantry;
    final count = quantity <= 0 ? army.composition.countOf(type) : quantity;
    if (count < 1) {
      throw MilitaryCommandException(
        MilitaryError.emptyArmy,
        'The army has no units of that type to disband.',
      );
    }
    final remaining = army.composition.removeUnits(type, count);
    if (remaining.isEmpty) {
      return _removeArmy(
        state,
        army,
        'Disbanded the remaining units of army ${army.id}.',
      );
    }
    final updated = army.copyWith(composition: remaining);
    final armies = [
      for (final candidate in state.military.armies)
        candidate.id == army.id ? updated : candidate,
    ];
    final military = state.military.copyWith(
      armies: List.unmodifiable(armies),
      log: [
        ...state.military.log,
        MilitaryLogEntry(
          turn: state.round,
          type: 'disbanded',
          description:
              '$playerId disbanded $count ${type.name} from ${army.id}.',
        ),
      ],
    );
    return state.copyWith(military: military);
  }

  static GameState formArmies({
    required GameState state,
    required String playerId,
    required List<String> sourceArmyIds,
    String? formedArmyId,
    String? name,
  }) {
    _requireActivePlayer(state, playerId);
    _requirePlayer(state, playerId);
    if (sourceArmyIds.length < 2) {
      throw MilitaryCommandException(
        MilitaryError.invalidCommand,
        'Forming an army requires at least two source armies.',
      );
    }
    final armies = <Army>[];
    final seen = <String>{};
    for (final id in sourceArmyIds) {
      final army = state.military.armyById(id);
      if (army == null) {
        throw MilitaryCommandException(
          MilitaryError.unknownArmy,
          'Army "$id" does not exist.',
        );
      }
      if (army.playerId != playerId) {
        throw MilitaryCommandException(
          MilitaryError.notOwner,
          'Every source army must belong to you.',
        );
      }
      if (!seen.add(id)) {
        throw MilitaryCommandException(
          MilitaryError.invalidCommand,
          'Army "$id" was listed more than once.',
        );
      }
      armies.add(army);
    }
    if (armies.any((army) => army.isEmpty)) {
      throw MilitaryCommandException(
        MilitaryError.emptyArmy,
        'Every source army must contain soldiers.',
      );
    }
    final existingTarget = formedArmyId == null
        ? null
        : state.military.armyById(formedArmyId);
    if (formedArmyId != null && existingTarget != null) {
      if (existingTarget.playerId != playerId) {
        throw MilitaryCommandException(
          MilitaryError.notOwner,
          'The target army must belong to you.',
        );
      }
    }
    final targetId = formedArmyId ?? 'army-${state.military.nextArmyId}';
    if (state.military.armyById(targetId) != null &&
        !sourceArmyIds.contains(targetId)) {
      throw MilitaryCommandException(
        MilitaryError.invalidCommand,
        'Target army "$targetId" already exists and is not a source.',
      );
    }
    final composition = ArmyComposition(
      units: [for (final army in armies) ...army.composition.units],
    );
    final firstLocation = state.military.locationOf(armies.first.id);
    final targetArmy = Army(
      id: targetId,
      playerId: playerId,
      name: name ?? 'Combined Army',
      composition: composition,
      homeRegionId: firstLocation?.regionId.name ?? armies.first.homeRegionId,
      createdTurn: state.round,
    );
    final updatedArmies = [
      for (final army in state.military.armies)
        if (!sourceArmyIds.contains(army.id)) army else targetArmy,
    ];
    final updatedLocations = [
      for (final location in state.military.locations)
        if (!sourceArmyIds.contains(location.armyId)) location,
      if (firstLocation != null)
        ArmyLocation(
          armyId: targetId,
          playerId: playerId,
          regionId: firstLocation.regionId,
          supplyStatus: firstLocation.supplyStatus,
        ),
    ];
    final military = state.military.copyWith(
      armies: List.unmodifiable(updatedArmies),
      locations: List.unmodifiable(updatedLocations),
      nextArmyId: state.military.nextArmyId + 1,
      log: [
        ...state.military.log,
        MilitaryLogEntry(
          turn: state.round,
          type: 'formed',
          description:
              '$playerId formed ${targetId} from '
              '${sourceArmyIds.join(', ')}.',
        ),
      ],
    );
    return state.copyWith(military: military);
  }

  // ---------------------------------------------------------------------
  // Movement and supply

  static GameState moveArmy({
    required GameState state,
    required String playerId,
    required String armyId,
    required RegionId targetRegionId,
  }) {
    _requireActivePlayer(state, playerId);
    final army = state.military.armyById(armyId);
    if (army == null) {
      throw MilitaryCommandException(
        MilitaryError.unknownArmy,
        'Army "$armyId" does not exist.',
      );
    }
    if (army.playerId != playerId) {
      throw MilitaryCommandException(
        MilitaryError.notOwner,
        'You may only move your own armies.',
      );
    }
    if (army.isEmpty) {
      throw MilitaryCommandException(
        MilitaryError.emptyArmy,
        'An empty army cannot move.',
      );
    }
    final location = state.military.locationOf(armyId);
    if (location == null) {
      throw MilitaryCommandException(
        MilitaryError.armyNotFoundForOperation,
        'Army "$armyId" has no location.',
      );
    }
    final target = state.world.regionById(targetRegionId);
    if (target.id == location.regionId) {
      throw MilitaryCommandException(
        MilitaryError.invalidMove,
        'An army is already in that region.',
      );
    }
    if (!RegionAdjacency.areAdjacent(location.regionId, target.id)) {
      throw MilitaryCommandException(
        MilitaryError.invalidMove,
        '${target.name} is not adjacent to '
        '${state.world.regionById(location.regionId).name}.',
      );
    }
    if (location.movedThisTurn) {
      throw MilitaryCommandException(
        MilitaryError.armyAlreadyMoved,
        'This army already moved this turn and cannot move again.',
      );
    }
    if (location.movementPointsUsed + 1 > army.movement) {
      throw MilitaryCommandException(
        MilitaryError.movementLimitReached,
        'The army has no movement points left this turn.',
      );
    }
    final owner = state.ownerIdOf(target.id);
    if (owner != null && owner != playerId) {
      throw MilitaryCommandException(
        MilitaryError.hostileTerritory,
        '${target.name} is held by another ruler. Declare war or use '
        'the attack command to enter it.',
      );
    }
    final updatedLocation = location.copyWith(
      regionId: target.id,
      movedThisTurn: true,
      movementPointsUsed: location.movementPointsUsed + 1,
      supplyStatus: supplyStatusFor(state, army, target.id),
    );
    final military = state.military.copyWith(
      locations: [
        for (final candidate in state.military.locations)
          candidate.armyId == armyId ? updatedLocation : candidate,
      ],
      log: [
        ...state.military.log,
        MilitaryLogEntry(
          turn: state.round,
          type: 'moved',
          description:
              '$playerId moved ${army.id} to ${target.name} '
              '(${updatedLocation.supplyStatus.name} supply).',
        ),
      ],
    );
    return state.copyWith(military: military);
  }

  static SupplyStatus supplyStatusFor(
    GameState state,
    Army army,
    RegionId regionId,
  ) {
    if (state.ownerIdOf(regionId) == army.playerId) {
      return SupplyStatus.supplied;
    }
    for (final neighborId in RegionAdjacency.neighborsOf(regionId)) {
      if (state.ownerIdOf(neighborId) != army.playerId) continue;
      final settlement = _fortressSettlement(state, neighborId);
      if (settlement != null) return SupplyStatus.strained;
    }
    return SupplyStatus.cutOff;
  }

  static int armyUpkeep(Army army) {
    var total = 0;
    for (final unit in army.composition.units) {
      total += unit.definition.upkeep.crown;
    }
    return total;
  }

  static int playerUpkeep(MilitaryState military, String playerId) {
    var total = 0;
    for (final army in military.armies) {
      if (army.playerId == playerId) total += armyUpkeep(army);
    }
    return total;
  }

  static GameState applySupplyAttrition(GameState state) {
    var military = state.military;
    final armies = <Army>[...military.armies];
    final locations = <ArmyLocation>[...military.locations];
    for (final army in state.military.armies) {
      final location = military.locationOf(army.id);
      if (location?.supplyStatus != SupplyStatus.cutOff) continue;
      final losses = _casualties(army.composition.totalUnits, 10);
      if (losses <= 0) continue;
      final remaining = army.composition.removeUnits(
        _dominantType(army.composition),
        losses,
      );
      if (remaining.isEmpty) {
        armies.removeWhere((candidate) => candidate.id == army.id);
        locations.removeWhere((candidate) => candidate.armyId == army.id);
      } else {
        final index = armies.indexWhere((candidate) => candidate.id == army.id);
        armies[index] = army.copyWith(composition: remaining);
      }
      military = military.copyWith(
        armies: List.unmodifiable(armies),
        locations: List.unmodifiable(locations),
        log: [
          ...military.log,
          MilitaryLogEntry(
            turn: state.round,
            type: 'attrition',
            description:
                '${army.id} suffered $losses supply attrition in '
                '${state.world.regionById(location!.regionId).name}.',
          ),
        ],
      );
    }
    return state.copyWith(military: military);
  }

  static GameState deductUpkeep(GameState state) {
    final players = <PlayerState>[...state.players];
    var military = state.military;
    for (final player in state.players) {
      final upkeep = playerUpkeep(military, player.id);
      if (upkeep == 0) continue;
      final index = players.indexWhere(
        (candidate) => candidate.id == player.id,
      );
      final resources = players[index].resources;
      if (!resources.canAfford(
        ResourceInventory(
          crown: upkeep,
          grain: 0,
          timber: 0,
          iron: 0,
          stone: 0,
          luxuryGoods: 0,
          influence: 0,
        ),
      )) {
        military = _removeAllArmies(military, player.id, state.round);
        continue;
      }
      players[index] = players[index].copyWith(
        resources: resources.subtract(
          ResourceInventory(
            crown: upkeep,
            grain: 0,
            timber: 0,
            iron: 0,
            stone: 0,
            luxuryGoods: 0,
            influence: 0,
          ),
        ),
      );
    }
    return state.copyWith(players: players, military: military);
  }

  // ---------------------------------------------------------------------
  // War declaration and peace

  static GameState declareWar({
    required GameState state,
    required String playerId,
    required String targetPlayerId,
    required RegionId regionId,
    WarObjective objective = WarObjective.captureRegion,
  }) {
    _requireActivePlayer(state, playerId);
    _requirePlayer(state, playerId);
    _requirePlayer(state, targetPlayerId);
    if (playerId == targetPlayerId) {
      throw MilitaryCommandException(
        MilitaryError.invalidCommand,
        'A ruler cannot declare war on themself.',
      );
    }
    final active = state.military.activeWarBetween(playerId, targetPlayerId);
    if (active != null) {
      throw MilitaryCommandException(
        MilitaryError.alreadyEnded,
        'A war already exists between these rulers.',
      );
    }
    _assertDiplomaticAllowsWar(state, playerId, targetPlayerId);
    final war = War(
      id: 'war-${state.military.nextWarId}',
      attackerId: playerId,
      defenderId: targetPlayerId,
      regionId: regionId,
      objective: objective,
      status: WarStatus.active,
      startedTurn: state.round,
      engagements: const [],
      history: [
        WarLogEntry(
          turn: state.round,
          type: 'declared',
          description:
              '$playerId declared war on $targetPlayerId over '
              '${state.world.regionById(regionId).name} '
              '(${objective.name}).',
        ),
      ],
    );
    final military = state.military.copyWith(
      wars: [...state.military.wars, war],
      nextWarId: state.military.nextWarId + 1,
      log: [
        ...state.military.log,
        MilitaryLogEntry(
          turn: state.round,
          type: 'warDeclared',
          description:
              'War ${war.id}: $playerId vs $targetPlayerId over '
              '${state.world.regionById(regionId).name}.',
        ),
      ],
    );
    return state.copyWith(military: military);
  }

  static GameState proposePeace({
    required GameState state,
    required String playerId,
    required String warId,
  }) {
    _requireActivePlayer(state, playerId);
    final war = state.military.warById(warId);
    if (war == null) {
      throw MilitaryCommandException(
        MilitaryError.unknownWar,
        'War "$warId" does not exist.',
      );
    }
    if (war.attackerId != playerId && war.defenderId != playerId) {
      throw MilitaryCommandException(
        MilitaryError.notPeaceParty,
        'Only the warring parties may propose peace.',
      );
    }
    if (war.isEnded) {
      throw MilitaryCommandException(
        MilitaryError.alreadyEnded,
        'This war has already ended.',
      );
    }
    if (war.pendingPeace != null) {
      throw MilitaryCommandException(
        MilitaryError.invalidPeace,
        'A peace offer is already pending for this war.',
      );
    }
    final offer = PeaceOffer(
      id: 'peace-${state.military.wars.length}-${war.engagements.length}',
      warId: warId,
      fromPlayerId: playerId,
      toPlayerId: war.attackerId == playerId ? war.defenderId : war.attackerId,
      createdTurn: state.round,
      expirationTurn: state.round + 3,
    );
    final updated = war.copyWith(
      status: WarStatus.pendingPeace,
      pendingPeace: offer,
      history: [
        ...war.history,
        WarLogEntry(
          turn: state.round,
          type: 'peaceProposed',
          description: '$playerId proposed peace in war $warId.',
        ),
      ],
    );
    return _replaceWar(state, updated);
  }

  static GameState acceptPeace({
    required GameState state,
    required String playerId,
    required String warId,
    required String peaceOfferId,
  }) {
    _requireActivePlayer(state, playerId);
    final war = state.military.warById(warId);
    if (war == null) {
      throw MilitaryCommandException(
        MilitaryError.unknownWar,
        'War "$warId" does not exist.',
      );
    }
    final offer = war.pendingPeace;
    if (offer == null) {
      throw MilitaryCommandException(
        MilitaryError.invalidPeace,
        'There is no pending peace offer for this war.',
      );
    }
    if (offer.id != peaceOfferId) {
      throw MilitaryCommandException(
        MilitaryError.invalidPeace,
        'That peace offer is not pending for this war.',
      );
    }
    if (offer.isExpiredAt(state.round)) {
      throw MilitaryCommandException(
        MilitaryError.peaceExpired,
        'The peace offer expired.',
      );
    }
    if (offer.toPlayerId != playerId) {
      throw MilitaryCommandException(
        MilitaryError.notPeaceParty,
        'Only the offered party may accept peace.',
      );
    }
    final updated = war.copyWith(
      status: WarStatus.ended,
      pendingPeace: null,
      endedTurn: state.round,
      endedReason: 'Negotiated peace',
      history: [
        ...war.history,
        WarLogEntry(
          turn: state.round,
          type: 'peaceAccepted',
          description:
              'Peace was accepted between ${war.attackerId} and '
              '${war.defenderId}.',
        ),
      ],
    );
    return _endWar(state, updated, capture: false);
  }

  static GameState rejectPeace({
    required GameState state,
    required String playerId,
    required String warId,
  }) {
    _requireActivePlayer(state, playerId);
    final war = state.military.warById(warId);
    if (war == null) {
      throw MilitaryCommandException(
        MilitaryError.unknownWar,
        'War "$warId" does not exist.',
      );
    }
    if (war.attackerId != playerId && war.defenderId != playerId) {
      throw MilitaryCommandException(
        MilitaryError.notPeaceParty,
        'Only the warring parties may respond to peace.',
      );
    }
    if (war.pendingPeace == null) {
      throw MilitaryCommandException(
        MilitaryError.invalidPeace,
        'There is no pending peace offer to reject.',
      );
    }
    final updated = war.copyWith(
      status: WarStatus.active,
      pendingPeace: null,
      history: [
        ...war.history,
        WarLogEntry(
          turn: state.round,
          type: 'peaceRejected',
          description: '$playerId rejected the peace offer.',
        ),
      ],
    );
    return _replaceWar(state, updated);
  }

  // ---------------------------------------------------------------------
  // Sieges

  static GameState initiateSiege({
    required GameState state,
    required String playerId,
    required String armyId,
    required String settlementId,
  }) {
    _requireActivePlayer(state, playerId);
    final settlement = state.settlementById(settlementId);
    if (settlement == null) {
      throw MilitaryCommandException(
        MilitaryError.unknownSettlement,
        'Settlement "$settlementId" does not exist.',
      );
    }
    final fortress = settlement.buildingOf(BuildingType.fortress);
    if (fortress == null || fortress.level < 2) {
      throw MilitaryCommandException(
        MilitaryError.siegeNotAllowed,
        'Sieges require a level-2-or-higher Fortress in the settlement.',
      );
    }
    final owner = state.ownerIdOf(settlement.regionId);
    if (owner == null) {
      throw MilitaryCommandException(
        MilitaryError.invalidCommand,
        'The settlement must be owned by another ruler to besiege it.',
      );
    }
    if (owner == playerId) {
      throw MilitaryCommandException(
        MilitaryError.invalidCommand,
        'You cannot besiege your own settlement.',
      );
    }
    final war = state.military.activeWarBetween(playerId, owner);
    if (war == null) {
      throw MilitaryCommandException(
        MilitaryError.warRequired,
        'An active war is required to besiege a settlement.',
      );
    }
    final army = state.military.armyById(armyId);
    if (army == null) {
      throw MilitaryCommandException(
        MilitaryError.unknownArmy,
        'Army "$armyId" does not exist.',
      );
    }
    if (army.playerId != playerId) {
      throw MilitaryCommandException(
        MilitaryError.notOwner,
        'Only the attacker may command the besieging army.',
      );
    }
    final location = state.military.locationOf(armyId);
    if (location == null || location.regionId != settlement.regionId) {
      throw MilitaryCommandException(
        MilitaryError.invalidMove,
        'The besieging army must be in the settlement region.',
      );
    }
    if (state.military.siegeAt(settlementId) != null) {
      throw MilitaryCommandException(
        MilitaryError.siegeNotActive,
        'The settlement is already besieged.',
      );
    }
    final defenderArmy = state.military
        .armiesOfPlayer(owner)
        .firstWhere(
          (candidate) =>
              state.military.locationOf(candidate.id)?.regionId ==
              settlement.regionId,
          orElse: () => Army(
            id: 'garrison-$settlementId',
            playerId: owner,
            name: 'Garrison',
            composition: ArmyComposition.fromCounts({
              UnitTypeId.infantry: 1 + fortress.level,
            }),
            homeRegionId: settlement.regionId.name,
            createdTurn: state.round,
          ),
        );
    final siege = Siege(
      id: 'siege-${state.military.nextSiegeId}',
      attackerId: playerId,
      defenderId: owner,
      settlementId: settlementId,
      regionId: settlement.regionId,
      attackerArmyId: armyId,
      defenderArmyId: defenderArmy.id == 'garrison-$settlementId'
          ? null
          : defenderArmy.id,
      progress: 0,
      attackerSupplies: 12 + army.composition.totalUnits,
      defenderSupplies: 10 + fortress.level * 3,
      fortificationLevel: fortress.level,
      turnStarted: state.round,
      status: SiegeStatus.active,
      history: [
        SiegeLogEntry(
          turn: state.round,
          type: 'initiated',
          description:
              '$playerId began a siege of ${settlement.name} with '
              '${army.composition.totalUnits} soldiers.',
        ),
      ],
    );
    final military = state.military.copyWith(
      sieges: [...state.military.sieges, siege],
      nextSiegeId: state.military.nextSiegeId + 1,
      log: [
        ...state.military.log,
        MilitaryLogEntry(
          turn: state.round,
          type: 'siegeInitiated',
          description: 'Siege ${siege.id} began at ${settlement.name}.',
        ),
      ],
    );
    return state.copyWith(military: military);
  }

  static GameState advanceSiege({
    required GameState state,
    required String playerId,
    required String siegeId,
    BattleOrder order = BattleOrder.advance,
  }) {
    _requireActivePlayer(state, playerId);
    final siege = state.military.sieges
        .where((candidate) => candidate.id == siegeId)
        .firstOrNull;
    if (siege == null) {
      throw MilitaryCommandException(
        MilitaryError.unknownSiege,
        'Siege "$siegeId" does not exist.',
      );
    }
    if (!siege.isActive) {
      throw MilitaryCommandException(
        MilitaryError.siegeNotActive,
        'This siege is no longer active.',
      );
    }
    if (playerId != siege.attackerId) {
      throw MilitaryCommandException(
        MilitaryError.notSiegeParty,
        'Only the attacker may advance a siege.',
      );
    }
    if (order == BattleOrder.retreat) {
      return abandonSiege(state: state, playerId: playerId, siegeId: siegeId);
    }
    final army = state.military.armyById(siege.attackerArmyId ?? '');
    if (army == null) {
      throw MilitaryCommandException(
        MilitaryError.unknownArmy,
        'The besieging army no longer exists.',
      );
    }
    final settlement = state.settlementById(siege.settlementId)!;
    final garrisonFortification = settlement.buildingOf(BuildingType.fortress);
    final fortification = garrisonFortification?.level ?? 0;
    final assaultBonus = switch (order) {
      BattleOrder.charge => 6,
      BattleOrder.flank => 5,
      BattleOrder.advance => 4,
      BattleOrder.hold => 1,
      BattleOrder.defend => 1,
      BattleOrder.retreat => 0,
    };
    var progress =
        siege.progress +
        assaultBonus +
        (army.composition.totalUnits ~/ 4) -
        fortification * 2;
    if (progress < 1) progress = 1;
    if (progress > siegeProgressThreshold) {
      progress = siegeProgressThreshold;
    }
    final attackerSupplies = math.max(0, siege.attackerSupplies - 2);
    final defenderSupplies = math.max(0, siege.defenderSupplies - 1);
    final log = [
      ...siege.history,
      SiegeLogEntry(
        turn: state.round,
        type: 'advanced',
        description:
            'The attacker advanced siege progress to $progress '
            '(attacker supplies $attackerSupplies, defender supplies '
            '$defenderSupplies).',
      ),
    ];
    if (progress >= siegeProgressThreshold) {
      final updated = siege.copyWith(
        progress: progress,
        attackerSupplies: attackerSupplies,
        defenderSupplies: defenderSupplies,
        status: SiegeStatus.captured,
        history: log,
      );
      final captured = _replaceSiege(state, updated);
      return _captureSettlement(
        captured,
        attackerId: siege.attackerId,
        defenderId: siege.defenderId,
        settlementId: siege.settlementId,
        reason:
            'The siege was captured after ${siege.progress} turns of progress.',
      );
    }
    final updated = siege.copyWith(
      progress: progress,
      attackerSupplies: attackerSupplies,
      defenderSupplies: defenderSupplies,
      history: log,
    );
    return _replaceSiege(state, updated);
  }

  static GameState surrenderSiege({
    required GameState state,
    required String playerId,
    required String siegeId,
  }) {
    _requireActivePlayer(state, playerId);
    final siege = state.military.sieges
        .where((candidate) => candidate.id == siegeId)
        .firstOrNull;
    if (siege == null) {
      throw MilitaryCommandException(
        MilitaryError.unknownSiege,
        'Siege "$siegeId" does not exist.',
      );
    }
    if (!siege.isActive) {
      throw MilitaryCommandException(
        MilitaryError.siegeNotActive,
        'This siege is no longer active.',
      );
    }
    if (playerId != siege.defenderId) {
      throw MilitaryCommandException(
        MilitaryError.notSiegeParty,
        'Only the defender may surrender a siege.',
      );
    }
    final updated = siege.copyWith(
      status: SiegeStatus.surrendered,
      history: [
        ...siege.history,
        SiegeLogEntry(
          turn: state.round,
          type: 'surrendered',
          description: '${siege.defenderId} surrendered the siege.',
        ),
      ],
    );
    final ended = _replaceSiege(state, updated);
    return _captureSettlement(
      ended,
      attackerId: siege.attackerId,
      defenderId: siege.defenderId,
      settlementId: siege.settlementId,
      reason: 'The defender surrendered the siege.',
    );
  }

  static GameState abandonSiege({
    required GameState state,
    required String playerId,
    required String siegeId,
  }) {
    _requireActivePlayer(state, playerId);
    final siege = state.military.sieges
        .where((candidate) => candidate.id == siegeId)
        .firstOrNull;
    if (siege == null) {
      throw MilitaryCommandException(
        MilitaryError.unknownSiege,
        'Siege "$siegeId" does not exist.',
      );
    }
    if (!siege.isActive) {
      throw MilitaryCommandException(
        MilitaryError.siegeNotActive,
        'This siege is no longer active.',
      );
    }
    if (playerId != siege.attackerId) {
      throw MilitaryCommandException(
        MilitaryError.notSiegeParty,
        'Only the attacker may abandon a siege.',
      );
    }
    final updated = siege.copyWith(
      status: SiegeStatus.abandoned,
      history: [
        ...siege.history,
        SiegeLogEntry(
          turn: state.round,
          type: 'abandoned',
          description: '${siege.attackerId} abandoned the siege.',
        ),
      ],
    );
    return _replaceSiege(state, updated);
  }

  // ---------------------------------------------------------------------
  // Battle

  static GameState attackArmy({
    required GameState state,
    required String playerId,
    required String attackerArmyId,
    String? defenderArmyId,
    required RegionId targetRegionId,
    BattleOrder attackerOrder = BattleOrder.advance,
    BattleOrder defenderOrder = BattleOrder.hold,
    BattleFormation attackerFormation = BattleFormation.frontline,
    BattleFormation defenderFormation = BattleFormation.frontline,
    int? seed,
    int reinforcements = 0,
    int defenderReinforcements = 0,
  }) {
    _requireActivePlayer(state, playerId);
    final attacker = state.military.armyById(attackerArmyId);
    if (attacker == null) {
      throw MilitaryCommandException(
        MilitaryError.unknownArmy,
        'Attacker army "$attackerArmyId" does not exist.',
      );
    }
    if (attacker.playerId != playerId) {
      throw MilitaryCommandException(
        MilitaryError.notOwner,
        'You may only attack with your own armies.',
      );
    }
    final target = state.world.regionById(targetRegionId);
    final attackerLocation = state.military.locationOf(attackerArmyId);
    if (attackerLocation == null) {
      throw MilitaryCommandException(
        MilitaryError.armyNotFoundForOperation,
        'The attacking army has no location.',
      );
    }
    if (attackerLocation.regionId != target.id &&
        !RegionAdjacency.areAdjacent(attackerLocation.regionId, target.id)) {
      throw MilitaryCommandException(
        MilitaryError.invalidMove,
        'The attacking army must be in or adjacent to the target region.',
      );
    }
    final owner = state.ownerIdOf(target.id);
    if (owner == null) {
      throw MilitaryCommandException(
        MilitaryError.warRequired,
        'The target region is unclaimed. Use movement or a conquest '
        'declaration before attacking it.',
      );
    }
    if (owner == playerId) {
      throw MilitaryCommandException(
        MilitaryError.invalidCommand,
        'You cannot attack your own territory.',
      );
    }
    final war = state.military.activeWarBetween(playerId, owner);
    if (war == null) {
      throw MilitaryCommandException(
        MilitaryError.warRequired,
        'An active war is required to attack another ruler.',
      );
    }
    final settlement = _fortressSettlement(state, target.id);
    if (settlement != null && settlement.levelOf(BuildingType.fortress) >= 2) {
      throw MilitaryCommandException(
        MilitaryError.siegeNotAllowed,
        'The settlement is fortified beyond field-battle strength. '
        'Initiate a siege instead.',
      );
    }
    final defender = defenderArmyId == null
        ? null
        : state.military.armyById(defenderArmyId);
    if (defender != null && defender.playerId != owner) {
      throw MilitaryCommandException(
        MilitaryError.notOwner,
        'The defender army belongs to a different ruler.',
      );
    }
    final hasRealDefender = defender != null && !defender.isEmpty;
    final defenderComposition = hasRealDefender
        ? defender!.composition
        : _garrisonComposition(target.id, settlement);
    final errors = BattleEngine.validateOrders(
      attacker.composition,
      defenderComposition,
      attackerOrder,
      defenderOrder,
    );
    if (errors.isNotEmpty) {
      throw MilitaryCommandException(
        MilitaryError.invalidOrders,
        errors.join(' '),
      );
    }
    final effectiveSeed = seed != null
        ? seed
        : _battleSeed(
            state,
            attacker.id,
            defender?.id,
            target.id,
            war.engagements.length,
          );
    final battle = BattleEngine.resolve(
      BattleInput(
        battleId:
            'battle-${war.engagements.length + 1}-${attacker.id}-'
            '${defender?.id ?? garrisonId(target.id, settlement)}',
        regionId: target.id,
        attackerUnits: attacker.composition,
        defenderUnits: defenderComposition,
        attackerFormation: attackerFormation,
        defenderFormation: defenderFormation,
        attackerOrder: attackerOrder,
        defenderOrder: defenderOrder,
        seed: effectiveSeed,
        attackerReinforcements: reinforcements,
        defenderReinforcements: defenderReinforcements,
        attackerSupplied:
            state.military.locationOf(attacker.id)?.supplyStatus ==
            SupplyStatus.supplied,
        defenderSupplied: defender == null
            ? true
            : state.military.locationOf(defender.id)?.supplyStatus ==
                  SupplyStatus.supplied,
        fortification: settlement?.levelOf(BuildingType.fortress) ?? 0,
      ),
    );
    final attackerUpdated = attacker.copyWith(
      composition: battle.attackerRemaining,
    );
    final armies = <Army>[
      for (final candidate in state.military.armies)
        candidate.id == attacker.id ? attackerUpdated : candidate,
    ];
    final locations = <ArmyLocation>[...state.military.locations];
    final movesIntoTarget =
        battle.outcome == BattleOutcome.attackerVictory ||
        battle.outcome == BattleOutcome.defenderRetreat;
    if (movesIntoTarget) {
      locations.removeWhere((candidate) => candidate.armyId == attacker.id);
      locations.add(
        ArmyLocation(
          armyId: attacker.id,
          playerId: playerId,
          regionId: target.id,
          supplyStatus: supplyStatusFor(state, attackerUpdated, target.id),
        ),
      );
    }
    if (hasRealDefender && defender != null) {
      final defenderUpdated = defender.copyWith(
        composition: battle.defenderRemaining,
      );
      final defenderIndex = armies.indexWhere(
        (candidate) => candidate.id == defender.id,
      );
      armies[defenderIndex] = defenderUpdated;
      if (battle.outcome == BattleOutcome.defenderRetreat ||
          battle.outcome == BattleOutcome.attackerVictory) {
        if (defenderUpdated.isEmpty) {
          armies.removeWhere((candidate) => candidate.id == defender.id);
          locations.removeWhere((candidate) => candidate.armyId == defender.id);
        }
      }
    }
    var military = state.military.copyWith(
      armies: List.unmodifiable(armies),
      locations: List.unmodifiable(locations),
    );
    final engagement = WarEngagement(
      number: war.engagements.length + 1,
      battleId:
          'battle-${war.engagements.length + 1}-${attacker.id}-'
          '${defender?.id ?? garrisonId(target.id, settlement)}',
      regionId: target.id,
      attackerArmyId: attacker.id,
      defenderArmyId: defender?.id ?? garrisonId(target.id, settlement),
      result: battle,
      turn: state.round,
    );
    final wins = _winsAfter(war, battle.outcome);
    final updatedWar = war.copyWith(
      engagements: [...war.engagements, engagement],
      attackerWins: wins.$1,
      defenderWins: wins.$2,
      lastEngagementTurn: state.round,
      history: [
        ...war.history,
        WarLogEntry(
          turn: state.round,
          type: 'engagement',
          description:
              'Engagement ${engagement.number} in ${target.name}: '
              'attacker lost ${battle.attackerCasualties}, defender lost '
              '${battle.defenderCasualties}, result ${_outcomeName(battle.outcome)}.',
        ),
      ],
    );
    military = military.copyWith(
      log: [
        ...military.log,
        MilitaryLogEntry(
          turn: state.round,
          type: 'battle',
          description:
              'Battle ${engagement.battleId}: '
              '${battle.attackerCasualties} attacker and '
              '${battle.defenderCasualties} defender casualties.',
        ),
      ],
    );
    final resolved = _resolveWarProgress(
      state.copyWith(military: military),
      updatedWar,
      battle,
      defender?.id,
      target.id,
    );
    return resolved;
  }

  // ---------------------------------------------------------------------
  // Internal helpers

  static GameState _resolveWarProgress(
    GameState state,
    War war,
    BattleResult battle,
    String? defenderArmyId,
    RegionId target,
  ) {
    if (war.engagements.length < maxEngagements) {
      return _replaceWar(state, war);
    }
    final attackerWins = war.attackerWins;
    final defenderWins = war.defenderWins;
    final defenderDestroyed =
        defenderArmyId == null ||
        (state.military.armyById(defenderArmyId)?.isEmpty ?? false);
    final attackerVictory =
        attackerWins > defenderWins &&
        (war.objective == WarObjective.defeatArmy
            ? defenderDestroyed ||
                  battle.outcome == BattleOutcome.defenderRetreat
            : attackerWins >= 2);
    final War ended;
    if (attackerVictory) {
      ended = war.copyWith(
        status: WarStatus.ended,
        endedTurn: state.round,
        endedReason:
            'Attacker victorious after ${war.engagements.length} '
            'engagements.',
        history: [
          ...war.history,
          WarLogEntry(
            turn: state.round,
            type: 'warEnded',
            description: 'The attacker won the war.',
          ),
        ],
      );
      var result = _replaceWar(state, ended);
      if (war.objective == WarObjective.captureRegion) {
        final settlement = _settlementInRegion(result, target);
        if (settlement != null) {
          result = _captureSettlement(
            result,
            attackerId: war.attackerId,
            defenderId: war.defenderId,
            settlementId: settlement.id,
            reason: ended.endedReason ?? 'The attacker won the war.',
          );
        } else {
          result = _transferRegion(
            result,
            attackerId: war.attackerId,
            defenderId: war.defenderId,
            regionId: target,
            reason: ended.endedReason ?? 'The attacker won the war.',
          );
        }
      }
      return result;
    }
    final defenderEnded = war.copyWith(
      status: WarStatus.ended,
      endedTurn: state.round,
      endedReason:
          'Defender victorious after ${war.engagements.length} '
          'engagements.',
      history: [
        ...war.history,
        WarLogEntry(
          turn: state.round,
          type: 'warEnded',
          description: 'The defender won the war.',
        ),
      ],
    );
    return _replaceWar(state, defenderEnded);
  }

  static (int, int) _winsAfter(War war, BattleOutcome outcome) {
    switch (outcome) {
      case BattleOutcome.attackerVictory:
      case BattleOutcome.defenderRetreat:
        return (war.attackerWins + 1, war.defenderWins);
      case BattleOutcome.defenderVictory:
      case BattleOutcome.attackerRetreat:
        return (war.attackerWins, war.defenderWins + 1);
      case BattleOutcome.draw:
        return (war.attackerWins, war.defenderWins);
    }
  }

  static GameState _captureSettlement(
    GameState state, {
    required String attackerId,
    required String defenderId,
    required String settlementId,
    required String reason,
  }) {
    if (settlementId.isEmpty) return state;
    final settlement = state.settlementById(settlementId);
    if (settlement == null) return state;
    final owner = state.ownerIdOf(settlement.regionId);
    if (owner == null || owner == attackerId) return state;
    var result = OwnershipRules.changeRegionOwner(
      state,
      regionId: settlement.regionId,
      newOwnerId: attackerId,
    );
    final war = result.military.activeWarBetween(attackerId, defenderId);
    final updatedWar = war?.copyWith(
      status: WarStatus.ended,
      endedTurn: state.round,
      endedReason: reason,
      history: [
        ...(war?.history ?? const <WarLogEntry>[]),
        WarLogEntry(
          turn: state.round,
          type: 'regionCaptured',
          description: '$attackerId captured ${settlement.name}.',
        ),
      ],
    );
    if (updatedWar != null) {
      result = _replaceWar(result, updatedWar);
    }
    return result.copyWith(
      military: result.military.copyWith(
        log: [
          ...result.military.log,
          MilitaryLogEntry(
            turn: state.round,
            type: 'captured',
            description: '$attackerId captured ${settlement.name}: $reason.',
          ),
        ],
      ),
    );
  }

  static GameState _transferRegion(
    GameState state, {
    required String attackerId,
    required String defenderId,
    required RegionId regionId,
    required String reason,
  }) {
    var result = OwnershipRules.changeRegionOwner(
      state,
      regionId: regionId,
      newOwnerId: attackerId,
    );
    final war = result.military.activeWarBetween(attackerId, defenderId);
    if (war != null) {
      result = _replaceWar(
        result,
        war.copyWith(
          status: WarStatus.ended,
          endedTurn: state.round,
          endedReason: reason,
          history: [
            ...war.history,
            WarLogEntry(
              turn: state.round,
              type: 'regionCaptured',
              description: '$attackerId captured ${regionId.name}.',
            ),
          ],
        ),
      );
    }
    return result.copyWith(
      military: result.military.copyWith(
        log: [
          ...result.military.log,
          MilitaryLogEntry(
            turn: state.round,
            type: 'captured',
            description: '$attackerId captured ${regionId.name}: $reason.',
          ),
        ],
      ),
    );
  }

  static GameState _endWar(GameState state, War war, {bool capture = false}) {
    final updated = war.copyWith(
      status: WarStatus.ended,
      endedTurn: state.round,
      endedReason: war.endedReason ?? 'Peace accepted',
    );
    return _replaceWar(state, updated);
  }

  static GameState _replaceWar(GameState state, War war) => state.copyWith(
    military: state.military.copyWith(
      wars: [
        for (final candidate in state.military.wars)
          candidate.id == war.id ? war : candidate,
      ],
    ),
  );

  static GameState _replaceSiege(GameState state, Siege siege) =>
      state.copyWith(
        military: state.military.copyWith(
          sieges: [
            for (final candidate in state.military.sieges)
              candidate.id == siege.id ? siege : candidate,
          ],
        ),
      );

  static GameState _removeArmy(GameState state, Army army, String description) {
    return state.copyWith(
      military: state.military.copyWith(
        armies: [
          for (final candidate in state.military.armies)
            if (candidate.id != army.id) candidate,
        ],
        locations: [
          for (final candidate in state.military.locations)
            if (candidate.armyId != army.id) candidate,
        ],
        log: [
          ...state.military.log,
          MilitaryLogEntry(
            turn: state.round,
            type: 'disbanded',
            description: description,
          ),
        ],
      ),
    );
  }

  static MilitaryState _removeAllArmies(
    MilitaryState military,
    String playerId,
    int turn,
  ) {
    final removed = military.armies.where((army) => army.playerId == playerId);
    final descriptions = [for (final army in removed) army.id];
    return military.copyWith(
      armies: [
        for (final army in military.armies)
          if (army.playerId != playerId) army,
      ],
      locations: [
        for (final location in military.locations)
          if (location.playerId != playerId) location,
      ],
      log: [
        ...military.log,
        MilitaryLogEntry(
          turn: turn,
          type: 'upkeep',
          description:
              'Upkeep unaffordable; disbanded armies '
              '${descriptions.join(', ')}.',
        ),
      ],
    );
  }

  static GameState _withResources(
    GameState state,
    String playerId,
    ResourceInventory resources,
    MilitaryState military,
  ) {
    final index = state.players.indexWhere((player) => player.id == playerId);
    if (index < 0) {
      throw MilitaryCommandException(
        MilitaryError.unknownPlayer,
        'Unknown player.',
      );
    }
    final players = [...state.players];
    players[index] = players[index].copyWith(resources: resources);
    return state.copyWith(players: players, military: military);
  }

  static ResourceInventory _multiply(ResourceInventory cost, int quantity) {
    return ResourceInventory.fromMap({
      for (final type in ResourceType.values) type: cost[type] * quantity,
    });
  }

  static String _recruitmentKey(String settlementId, int round) =>
      '$settlementId#$round';

  static String _formatCost(ResourceInventory cost) =>
      '${cost.crown} CR, ${cost.timber} Timber, ${cost.iron} Iron, '
      '${cost.stone} Stone';

  static void _requireActivePlayer(GameState state, String playerId) {
    if (state.activePlayerId != playerId) {
      throw MilitaryCommandException(
        MilitaryError.notActivePlayer,
        'Only the active ruler may issue military orders.',
      );
    }
  }

  static void _requirePlayer(GameState state, String playerId) {
    if (state.playerById(playerId) == null) {
      throw MilitaryCommandException(
        MilitaryError.unknownPlayer,
        'Unknown player "$playerId".',
      );
    }
  }

  static Settlement? _fortressSettlement(GameState state, RegionId regionId) {
    final ownerId = state.ownerIdOf(regionId);
    if (ownerId == null) return null;
    for (final settlement in state.settlementsOwnedBy(ownerId)) {
      if (settlement.buildingOf(BuildingType.fortress) != null) {
        return settlement;
      }
    }
    return null;
  }

  static Settlement? _settlementInRegion(GameState state, RegionId regionId) {
    for (final settlement in state.settlements) {
      if (settlement.regionId == regionId) return settlement;
    }
    return null;
  }

  static ArmyComposition _garrisonComposition(
    RegionId region,
    Settlement? settlement,
  ) {
    final fortification = settlement?.levelOf(BuildingType.fortress) ?? 0;
    return ArmyComposition.fromCounts({
      UnitTypeId.infantry: 1 + fortification ~/ 2,
      if (fortification >= 2) UnitTypeId.archer: 1,
    });
  }

  static String garrisonId(RegionId region, Settlement? settlement) =>
      'garrison-${region.name}-${settlement?.id ?? 'none'}';

  static int _casualties(int total, int percent) {
    if (total <= 0) return 0;
    final amount = (total * percent / 100).round();
    return amount < 0 ? 0 : (amount > total ? total : amount);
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

  static int _battleSeed(
    GameState state,
    String attackerId,
    String? defenderId,
    RegionId regionId,
    int engagementIndex,
  ) {
    var hash = state.seed ^ 0x9E3779B9;
    for (final codePoint
        in '$attackerId|$defenderId|'
                '${regionId.name}|${engagementIndex + 1}|${state.round}'
            .codeUnits) {
      hash = (hash ^ codePoint) * 16777619;
    }
    return hash & 0x7FFFFFFF;
  }

  static String _outcomeName(BattleOutcome outcome) => switch (outcome) {
    BattleOutcome.attackerVictory => 'attacker victory',
    BattleOutcome.defenderVictory => 'defender victory',
    BattleOutcome.draw => 'draw',
    BattleOutcome.attackerRetreat => 'attacker retreat',
    BattleOutcome.defenderRetreat => 'defender retreat',
  };

  static void _assertDiplomaticAllowsWar(
    GameState state,
    String attackerId,
    String defenderId,
  ) {
    final diplomacy = state.diplomacy;
    for (final treaty in diplomacy.treaties) {
      if (!treaty.active) continue;
      final pair = _pairIs(treaty, attackerId, defenderId);
      if (!pair) continue;
      switch (treaty.type) {
        case TreatyType.nonAggressionPact:
          throw MilitaryCommandException(
            MilitaryError.invalidCommand,
            'An active non-aggression pact prevents a war declaration.',
          );
        case TreatyType.alliance:
          throw MilitaryCommandException(
            MilitaryError.invalidCommand,
            'You cannot declare war on an ally.',
          );
        case TreatyType.vassalage:
          final vassal = (treaty.terms as VassalageTerms).vassalId;
          final overlord = (treaty.terms as VassalageTerms).overlordId;
          if (vassal == attackerId || vassal == defenderId) {
            throw MilitaryCommandException(
              MilitaryError.invalidCommand,
              'Vassal relationships prevent war declarations.',
            );
          }
        case TreatyType.tradeAgreement:
        case TreatyType.tribute:
          break;
      }
    }
  }

  static bool _pairIs(Treaty treaty, String a, String b) {
    return (treaty.playerA == a && treaty.playerB == b) ||
        (treaty.playerA == b && treaty.playerB == a);
  }
}

extension MilitaryRulesDispatch on MilitaryRules {
  static GameState applyCommand(
    GameState state,
    String playerId,
    Map<String, Object?> data,
  ) {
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

    int quantity(Object? raw) {
      if (raw is! int) {
        throw MilitaryCommandException(
          MilitaryError.invalidQuantity,
          'Quantity must be an integer.',
        );
      }
      return raw;
    }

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

    String string(Object? raw, String field) {
      if (raw is! String) {
        throw MilitaryCommandException(
          MilitaryError.invalidCommand,
          '$field must be a string.',
        );
      }
      return raw;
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

    switch (type) {
      case MilitaryCommandType.recruit:
        return MilitaryRules.recruitUnits(
          state: state,
          playerId: playerId,
          settlementId: string(data['settlementId'], 'settlementId'),
          unitTypeId: unitType(data['unitTypeId']),
          quantity: quantity(data['quantity']),
          armyId: stringOrNull(data['armyId'], 'armyId'),
        );
      case MilitaryCommandType.disband:
        return MilitaryRules.disbandUnits(
          state: state,
          playerId: playerId,
          armyId: string(data['armyId'], 'armyId'),
          unitTypeId: stringOrNull(data['unitTypeId'], 'unitTypeId') != null
              ? unitType(data['unitTypeId'])
              : null,
          quantity: optionalInt(data['quantity']) ?? 0,
        );
      case MilitaryCommandType.formArmy:
        return MilitaryRules.formArmies(
          state: state,
          playerId: playerId,
          sourceArmyIds: listOfStrings(data['sourceArmyIds'], 'sourceArmyIds'),
          name: stringOrNull(data['name'], 'name'),
          formedArmyId: stringOrNull(data['formedArmyId'], 'formedArmyId'),
        );
      case MilitaryCommandType.move:
        return MilitaryRules.moveArmy(
          state: state,
          playerId: playerId,
          armyId: string(data['armyId'], 'armyId'),
          targetRegionId: regionId(data['regionId']),
        );
      case MilitaryCommandType.attack:
        return MilitaryRules.attackArmy(
          state: state,
          playerId: playerId,
          attackerArmyId: string(data['attackerArmyId'], 'attackerArmyId'),
          defenderArmyId: stringOrNull(
            data['defenderArmyId'],
            'defenderArmyId',
          ),
          targetRegionId: regionId(data['targetRegionId']),
          attackerOrder: order(
            data['attackerOrder'] ?? BattleOrder.advance.name,
          ),
          defenderOrder: order(data['defenderOrder'] ?? BattleOrder.hold.name),
          attackerFormation: formation(
            data['attackerFormation'] ?? BattleFormation.frontline.name,
          ),
          defenderFormation: formation(
            data['defenderFormation'] ?? BattleFormation.frontline.name,
          ),
          seed: optionalInt(data['seed']),
          reinforcements: optionalInt(data['reinforcements']) ?? 0,
          defenderReinforcements:
              optionalInt(data['defenderReinforcements']) ?? 0,
        );
      case MilitaryCommandType.declareWar:
        return MilitaryRules.declareWar(
          state: state,
          playerId: playerId,
          targetPlayerId: string(data['targetPlayerId'], 'targetPlayerId'),
          regionId: regionId(data['regionId']),
        );
      case MilitaryCommandType.proposePeace:
        return MilitaryRules.proposePeace(
          state: state,
          playerId: playerId,
          warId: string(data['warId'], 'warId'),
        );
      case MilitaryCommandType.acceptPeace:
        return MilitaryRules.acceptPeace(
          state: state,
          playerId: playerId,
          warId: string(data['warId'], 'warId'),
          peaceOfferId: string(data['peaceOfferId'], 'peaceOfferId'),
        );
      case MilitaryCommandType.rejectPeace:
        return MilitaryRules.rejectPeace(
          state: state,
          playerId: playerId,
          warId: string(data['warId'], 'warId'),
        );
      case MilitaryCommandType.initiateSiege:
        return MilitaryRules.initiateSiege(
          state: state,
          playerId: playerId,
          armyId: string(data['armyId'], 'armyId'),
          settlementId: string(data['settlementId'], 'settlementId'),
        );
      case MilitaryCommandType.advanceSiege:
        return MilitaryRules.advanceSiege(
          state: state,
          playerId: playerId,
          siegeId: string(data['siegeId'], 'siegeId'),
          order: order(data['order'] ?? BattleOrder.advance.name),
        );
      case MilitaryCommandType.surrenderSiege:
        return MilitaryRules.surrenderSiege(
          state: state,
          playerId: playerId,
          siegeId: string(data['siegeId'], 'siegeId'),
        );
      case MilitaryCommandType.abandonSiege:
        return MilitaryRules.abandonSiege(
          state: state,
          playerId: playerId,
          siegeId: string(data['siegeId'], 'siegeId'),
        );
    }
  }
}
