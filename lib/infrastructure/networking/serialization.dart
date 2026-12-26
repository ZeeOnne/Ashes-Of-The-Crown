import '../../game_engine/game_engine.dart';

/// JSON serialization for authoritative lobby snapshots.
///
/// Only the host sends [LobbyState] snapshots; clients receive and parse them.
/// The host never accepts a lobby snapshot from a client.
class LobbyCodec {
  const LobbyCodec._();

  static Map<String, Object?> toJson(LobbyState state) => <String, Object?>{
    'lobbyId': state.lobbyId,
    'hostId': state.hostId,
    'status': state.status.name,
    'settings': <String, Object?>{
      'maxPlayers': state.settings.maxPlayers,
      'difficulty': state.settings.difficulty.name,
      'seed': state.settings.seed,
    },
    'players': <Object?>[
      for (final player in state.players)
        <String, Object?>{
          'playerId': player.playerId,
          'displayName': player.displayName,
          if (player.factionId != null) 'factionId': player.factionId!.name,
          'ready': player.ready,
        },
    ],
  };

  static LobbyState fromJson(Object? raw) {
    try {
      final json = _map(raw, 'lobbyState');
      final settingsJson = _map(json['settings'], 'settings');
      final playersJson = _list(json['players'], 'players');
      final players = <LobbyPlayer>[];
      final seenIds = <String>{};
      for (var i = 0; i < playersJson.length; i++) {
        final playerJson = _map(playersJson[i], 'players[$i]');
        final playerId = _string(
          playerJson['playerId'],
          'players[$i].playerId',
        );
        if (!seenIds.add(playerId)) {
          throw FormatException('Duplicate player id "$playerId" in lobby.');
        }
        final rawFaction = playerJson['factionId'];
        players.add(
          LobbyPlayer(
            playerId: playerId,
            displayName: _string(
              playerJson['displayName'],
              'players[$i].displayName',
            ),
            factionId: rawFaction == null
                ? null
                : _enum(FactionId.values, rawFaction, 'players[$i].factionId'),
            ready: _bool(playerJson['ready'], 'players[$i].ready'),
          ),
        );
      }
      return LobbyState(
        lobbyId: _string(json['lobbyId'], 'lobbyId'),
        hostId: _string(json['hostId'], 'hostId'),
        status: _enum(LobbyStatus.values, json['status'], 'status'),
        settings: LobbySettings(
          maxPlayers: _int(settingsJson['maxPlayers'], 'settings.maxPlayers'),
          difficulty: _enum(
            GameDifficulty.values,
            settingsJson['difficulty'],
            'settings.difficulty',
          ),
          seed: _int(settingsJson['seed'], 'settings.seed'),
        ),
        players: players,
      );
    } on FormatException {
      rethrow;
    } catch (error) {
      throw FormatException('Invalid lobby state: $error');
    }
  }
}

/// JSON serialization for the complete authoritative [GameState].
///
/// Hosts serialize their own immutable state; clients replace their view only
/// with a snapshot parsed from an authoritative host message.
class GameStateCodec {
  const GameStateCodec._();

  static Map<String, Object?> toJson(GameState state) => <String, Object?>{
    'seed': state.seed,
    'difficulty': state.difficulty.name,
    'round': state.round,
    'activePlayerIndex': state.activePlayerIndex,
    'military': _militaryToJson(state.military),
    'political': _politicalToJson(state.politicalState),
    'world': <String, Object?>{
      'seed': state.world.seed,
      'regions': <Object?>[
        for (final region in state.world.regions)
          <String, Object?>{
            'id': region.id.name,
            'name': region.name,
            'terrain': region.terrain.name,
            'resourceYield': _resourcesToJson(region.resourceYield),
          },
      ],
    },
    'players': <Object?>[
      for (final player in state.players)
        <String, Object?>{
          'id': player.profile.id,
          'displayName': player.profile.displayName,
          'factionId': player.profile.factionId.name,
          'controller': player.profile.controller.name,
          'resources': _resourcesToJson(player.resources),
        },
    ],
    'territories': <Object?>[
      for (final territory in state.territories)
        <String, Object?>{
          'regionId': territory.regionId.name,
          'ownerId': territory.ownerId,
          'settlements': <Object?>[
            for (final settlement in territory.settlements)
              <String, Object?>{
                'id': settlement.id,
                'name': settlement.name,
                'regionId': settlement.regionId.name,
                'buildings': <Object?>[
                  for (final building in settlement.buildings)
                    <String, Object?>{
                      'type': building.type.name,
                      'level': building.level,
                    },
                ],
              },
          ],
        },
    ],
  };

  static GameState fromJson(Object? raw) {
    try {
      final json = _map(raw, 'gameState');
      final worldJson = _map(json['world'], 'world');
      final regions = <Region>[
        for (final rawRegion in _list(worldJson['regions'], 'world.regions'))
          _regionFromJson(rawRegion),
      ];
      final world = World(
        seed: _int(worldJson['seed'], 'world.seed'),
        regions: regions,
      );
      final players = <PlayerState>[
        for (final rawPlayer in _list(json['players'], 'players'))
          _playerFromJson(rawPlayer),
      ];
      final territories = <Territory>[
        for (final rawTerritory in _list(json['territories'], 'territories'))
          _territoryFromJson(rawTerritory),
      ];
      return GameState(
        seed: _int(json['seed'], 'seed'),
        difficulty: _enum(
          GameDifficulty.values,
          json['difficulty'],
          'difficulty',
        ),
        world: world,
        players: players,
        territories: territories,
        round: _int(json['round'], 'round'),
        activePlayerIndex: _int(json['activePlayerIndex'], 'activePlayerIndex'),
        military: _militaryFromJson(json['military']),
       politicalState: _politicalFromJson(json['political'], players),
      );
    } on FormatException {
      rethrow;
    } catch (error) {
      throw FormatException('Invalid game state: $error');
    }
  }

  static Region _regionFromJson(Object? raw) {
    final json = _map(raw, 'region');
    return Region(
      id: _enum(RegionId.values, json['id'], 'region.id'),
      name: _string(json['name'], 'region.name'),
      terrain: _enum(TerrainType.values, json['terrain'], 'region.terrain'),
      resourceYield: _resourcesFromJson(
        json['resourceYield'],
        'region.resourceYield',
      ),
    );
  }

  static PlayerState _playerFromJson(Object? raw) {
    final json = _map(raw, 'player');
    return PlayerState(
      profile: PlayerProfile(
        id: _string(json['id'], 'player.id'),
        displayName: _string(json['displayName'], 'player.displayName'),
        factionId: _enum(
          FactionId.values,
          json['factionId'],
          'player.factionId',
        ),
        controller: _enum(
          PlayerController.values,
          json['controller'],
          'player.controller',
        ),
      ),
      resources: _resourcesFromJson(json['resources'], 'player.resources'),
    );
  }

  static Territory _territoryFromJson(Object? raw) {
    final json = _map(raw, 'territory');
    final owner = json['ownerId'];
    if (owner != null && owner is! String) {
      throw const FormatException(
        'territory.ownerId must be a string or null.',
      );
    }
    return Territory(
      regionId: _enum(RegionId.values, json['regionId'], 'territory.regionId'),
      ownerId: owner as String?,
      settlements: <Settlement>[
        for (final rawSettlement in _list(
          json['settlements'],
          'territory.settlements',
        ))
          _settlementFromJson(rawSettlement),
      ],
    );
  }

  static Settlement _settlementFromJson(Object? raw) {
    final json = _map(raw, 'settlement');
    return Settlement(
      id: _string(json['id'], 'settlement.id'),
      name: _string(json['name'], 'settlement.name'),
      regionId: _enum(RegionId.values, json['regionId'], 'settlement.regionId'),
      buildings: <Building>[
        for (final rawBuilding in _list(
          json['buildings'],
          'settlement.buildings',
        ))
          _buildingFromJson(rawBuilding),
      ],
    );
  }

  static Building _buildingFromJson(Object? raw) {
    final json = _map(raw, 'building');
    return Building(
      type: _enum(BuildingType.values, json['type'], 'building.type'),
      level: _int(json['level'], 'building.level'),
    );
  }

  static Map<String, Object?> _resourcesToJson(ResourceInventory inventory) =>
      <String, Object?>{
        for (final type in ResourceType.values) type.name: inventory[type],
      };

  static ResourceInventory _resourcesFromJson(Object? raw, String field) {
    final json = _map(raw, field);
    return ResourceInventory.fromMap(<ResourceType, int>{
      for (final type in ResourceType.values)
        type: _int(json[type.name], '$field.${type.name}'),
    });
  }

  static Map<String, Object?> _militaryToJson(
    MilitaryState military,
  ) => <String, Object?>{
    'armies': <Object?>[for (final army in military.armies) _armyToJson(army)],
    'locations': <Object?>[
      for (final location in military.locations) _locationToJson(location),
    ],
    'wars': <Object?>[for (final war in military.wars) _warToJson(war)],
    'sieges': <Object?>[
      for (final siege in military.sieges) _siegeToJson(siege),
    ],
    'log': <Object?>[
      for (final entry in military.log) _militaryLogToJson(entry),
    ],
    'nextArmyId': military.nextArmyId,
    'nextWarId': military.nextWarId,
    'nextSiegeId': military.nextSiegeId,
    'nextUnitId': military.nextUnitId,
    'recruitmentThisRound': <String, Object?>{
      for (final entry in military.recruitmentThisRound.entries)
        entry.key: entry.value,
    },
  };

  static MilitaryState _militaryFromJson(Object? raw) {
    if (raw == null) return MilitaryState.empty();
    final json = _map(raw, 'military');
    final armies = <Army>[
      for (final rawArmy in _list(json['armies'], 'military.armies'))
        _armyFromJson(rawArmy),
    ];
    final locations = <ArmyLocation>[
      for (final rawLocation in _list(json['locations'], 'military.locations'))
        _locationFromJson(rawLocation),
    ];
    final wars = <War>[
      for (final rawWar in _list(json['wars'], 'military.wars'))
        _warFromJson(rawWar),
    ];
    final sieges = <Siege>[
      for (final rawSiege in _list(json['sieges'], 'military.sieges'))
        _siegeFromJson(rawSiege),
    ];
    final log = <MilitaryLogEntry>[
      for (final rawEntry in _list(json['log'], 'military.log'))
        _militaryLogFromJson(rawEntry),
    ];
    final recruitment = <String, int>{};
    final recruitmentJson = _map(
      json['recruitmentThisRound'],
      'military.recruitmentThisRound',
    );
    for (final entry in recruitmentJson.entries) {
      recruitment[entry.key as String] = _int(
        entry.value,
        'recruitmentThisRound',
      );
    }
    return MilitaryState(
      armies: List.unmodifiable(armies),
      locations: List.unmodifiable(locations),
      wars: List.unmodifiable(wars),
      sieges: List.unmodifiable(sieges),
      log: List.unmodifiable(log),
      nextArmyId: _int(json['nextArmyId'], 'military.nextArmyId'),
      nextWarId: _int(json['nextWarId'], 'military.nextWarId'),
      nextSiegeId: _int(json['nextSiegeId'], 'military.nextSiegeId'),
      nextUnitId: _int(json['nextUnitId'], 'military.nextUnitId'),
      recruitmentThisRound: Map.unmodifiable(recruitment),
    );
  }

  static Map<String, Object?> _armyToJson(Army army) => <String, Object?>{
    'id': army.id,
    'playerId': army.playerId,
    'name': army.name,
    'homeRegionId': army.homeRegionId,
    'createdTurn': army.createdTurn,
    'composition': _compositionToJson(army.composition),
  };

  static Army _armyFromJson(Object? raw) {
    final json = _map(raw, 'army');
    return Army(
      id: _string(json['id'], 'army.id'),
      playerId: _string(json['playerId'], 'army.playerId'),
      name: _string(json['name'], 'army.name'),
      homeRegionId: _string(json['homeRegionId'], 'army.homeRegionId'),
      createdTurn: _int(json['createdTurn'], 'army.createdTurn'),
      composition: _compositionFromJson(
        _map(json['composition'], 'army.composition'),
      ),
    );
  }

  static Map<String, Object?> _compositionToJson(ArmyComposition composition) =>
      <String, Object?>{
        'units': <Object?>[
          for (final unit in composition.units)
            <String, Object?>{
              'id': unit.id,
              'typeId': unit.typeId.name,
              'morale': unit.morale,
            },
        ],
      };

  static ArmyComposition _compositionFromJson(Object? raw) {
    final json = _map(raw, 'composition');
    final units = <MilitaryUnit>[
      for (final rawUnit in _list(json['units'], 'composition.units'))
        _unitFromJson(rawUnit),
    ];
    return ArmyComposition(units: units);
  }

  static MilitaryUnit _unitFromJson(Object? raw) {
    final json = _map(raw, 'unit');
    return MilitaryUnit(
      id: _string(json['id'], 'unit.id'),
      typeId: _enum(UnitTypeId.values, json['typeId'], 'unit.typeId'),
      morale: _int(json['morale'], 'unit.morale'),
    );
  }

  static Map<String, Object?> _locationToJson(ArmyLocation location) =>
      <String, Object?>{
        'armyId': location.armyId,
        'playerId': location.playerId,
        'regionId': location.regionId.name,
        'movedThisTurn': location.movedThisTurn,
        'movementPointsUsed': location.movementPointsUsed,
        'supplyStatus': location.supplyStatus.name,
      };

  static ArmyLocation _locationFromJson(Object? raw) {
    final json = _map(raw, 'location');
    return ArmyLocation(
      armyId: _string(json['armyId'], 'location.armyId'),
      playerId: _string(json['playerId'], 'location.playerId'),
      regionId: _enum(RegionId.values, json['regionId'], 'location.regionId'),
      movedThisTurn: _bool(json['movedThisTurn'], 'location.movedThisTurn'),
      movementPointsUsed: _int(
        json['movementPointsUsed'],
        'location.movementPointsUsed',
      ),
      supplyStatus: _enum(
        SupplyStatus.values,
        json['supplyStatus'],
        'location.supplyStatus',
      ),
    );
  }

  static Map<String, Object?> _warToJson(War war) => <String, Object?>{
    'id': war.id,
    'attackerId': war.attackerId,
    'defenderId': war.defenderId,
    'regionId': war.regionId.name,
    'objective': war.objective.name,
    'status': war.status.name,
    'startedTurn': war.startedTurn,
    'lastEngagementTurn': war.lastEngagementTurn,
    'attackerWins': war.attackerWins,
    'defenderWins': war.defenderWins,
    'endedTurn': war.endedTurn,
    'endedReason': war.endedReason,
    'pendingPeace': war.pendingPeace == null
        ? null
        : _peaceOfferToJson(war.pendingPeace!),
    'engagements': <Object?>[
      for (final engagement in war.engagements) _engagementToJson(engagement),
    ],
    'history': <Object?>[for (final entry in war.history) _warLogToJson(entry)],
  };

  static War _warFromJson(Object? raw) {
    final json = _map(raw, 'war');
    final pendingRaw = json['pendingPeace'];
    return War(
      id: _string(json['id'], 'war.id'),
      attackerId: _string(json['attackerId'], 'war.attackerId'),
      defenderId: _string(json['defenderId'], 'war.defenderId'),
      regionId: _enum(RegionId.values, json['regionId'], 'war.regionId'),
      objective: _enum(WarObjective.values, json['objective'], 'war.objective'),
      status: _enum(WarStatus.values, json['status'], 'war.status'),
      startedTurn: _int(json['startedTurn'], 'war.startedTurn'),
      lastEngagementTurn: _intOrNull(
        json['lastEngagementTurn'],
        'war.lastEngagementTurn',
      ),
      attackerWins: _int(json['attackerWins'], 'war.attackerWins'),
      defenderWins: _int(json['defenderWins'], 'war.defenderWins'),
      endedTurn: _intOrNull(json['endedTurn'], 'war.endedTurn'),
      endedReason: _stringOrNull(json['endedReason'], 'war.endedReason'),
      pendingPeace: pendingRaw == null
          ? null
          : _peaceOfferFromJson(_map(pendingRaw, 'war.pendingPeace')),
      engagements: <WarEngagement>[
        for (final rawEngagement in _list(
          json['engagements'],
          'war.engagements',
        ))
          _engagementFromJson(rawEngagement),
      ],
      history: <WarLogEntry>[
        for (final rawEntry in _list(json['history'], 'war.history'))
          _warLogFromJson(rawEntry),
      ],
    );
  }

  static Map<String, Object?> _engagementToJson(WarEngagement engagement) =>
      <String, Object?>{
        'number': engagement.number,
        'battleId': engagement.battleId,
        'regionId': engagement.regionId.name,
        'attackerArmyId': engagement.attackerArmyId,
        'defenderArmyId': engagement.defenderArmyId,
        'turn': engagement.turn,
        'result': _battleResultToJson(engagement.result),
      };

  static WarEngagement _engagementFromJson(Object? raw) {
    final json = _map(raw, 'engagement');
    return WarEngagement(
      number: _int(json['number'], 'engagement.number'),
      battleId: _string(json['battleId'], 'engagement.battleId'),
      regionId: _enum(RegionId.values, json['regionId'], 'engagement.regionId'),
      attackerArmyId: _string(
        json['attackerArmyId'],
        'engagement.attackerArmyId',
      ),
      defenderArmyId: _string(
        json['defenderArmyId'],
        'engagement.defenderArmyId',
      ),
      turn: _int(json['turn'], 'engagement.turn'),
      result: _battleResultFromJson(_map(json['result'], 'engagement.result')),
    );
  }

  static Map<String, Object?> _battleResultToJson(BattleResult result) =>
      <String, Object?>{
        'outcome': result.outcome.name,
        'attackerCasualties': result.attackerCasualties,
        'defenderCasualties': result.defenderCasualties,
        'attackerMorale': result.attackerMorale,
        'defenderMorale': result.defenderMorale,
        'attackerRemaining': _compositionToJson(result.attackerRemaining),
        'defenderRemaining': _compositionToJson(result.defenderRemaining),
        'attackerLostUnits': <String, Object?>{
          for (final entry in result.attackerLostUnits.entries)
            entry.key.name: entry.value,
        },
        'defenderLostUnits': <String, Object?>{
          for (final entry in result.defenderLostUnits.entries)
            entry.key.name: entry.value,
        },
        'log': <Object?>[for (final line in result.log) line],
      };

  static BattleResult _battleResultFromJson(Object? raw) {
    final json = _map(raw, 'battleResult');
    Map<UnitTypeId, int> _lost(Object? raw, String field) {
      final source = _map(raw, field);
      final result = <UnitTypeId, int>{};
      for (final entry in source.entries) {
        final typeId = _enum(
          UnitTypeId.values,
          entry.key,
          '$field.${entry.key}',
        );
        result[typeId] = _int(entry.value, '$field.${entry.key}');
      }
      return Map.unmodifiable(result);
    }

    return BattleResult(
      outcome: _enum(
        BattleOutcome.values,
        json['outcome'],
        'battleResult.outcome',
      ),
      attackerRemaining: _compositionFromJson(
        _map(json['attackerRemaining'], 'battleResult.attackerRemaining'),
      ),
      defenderRemaining: _compositionFromJson(
        _map(json['defenderRemaining'], 'battleResult.defenderRemaining'),
      ),
      attackerCasualties: _int(
        json['attackerCasualties'],
        'battleResult.attackerCasualties',
      ),
      defenderCasualties: _int(
        json['defenderCasualties'],
        'battleResult.defenderCasualties',
      ),
      attackerMorale: _int(
        json['attackerMorale'],
        'battleResult.attackerMorale',
      ),
      defenderMorale: _int(
        json['defenderMorale'],
        'battleResult.defenderMorale',
      ),
      attackerLostUnits: _lost(
        json['attackerLostUnits'],
        'battleResult.attackerLostUnits',
      ),
      defenderLostUnits: _lost(
        json['defenderLostUnits'],
        'battleResult.defenderLostUnits',
      ),
      log: <String>[
        for (final line in _list(json['log'], 'battleResult.log'))
          line as String,
      ],
    );
  }

  static Map<String, Object?> _peaceOfferToJson(PeaceOffer offer) =>
      <String, Object?>{
        'id': offer.id,
        'warId': offer.warId,
        'fromPlayerId': offer.fromPlayerId,
        'toPlayerId': offer.toPlayerId,
        'createdTurn': offer.createdTurn,
        'expirationTurn': offer.expirationTurn,
      };

  static PeaceOffer _peaceOfferFromJson(Object? raw) {
    final json = _map(raw, 'peaceOffer');
    return PeaceOffer(
      id: _string(json['id'], 'peaceOffer.id'),
      warId: _string(json['warId'], 'peaceOffer.warId'),
      fromPlayerId: _string(json['fromPlayerId'], 'peaceOffer.fromPlayerId'),
      toPlayerId: _string(json['toPlayerId'], 'peaceOffer.toPlayerId'),
      createdTurn: _int(json['createdTurn'], 'peaceOffer.createdTurn'),
      expirationTurn: _intOrNull(
        json['expirationTurn'],
        'peaceOffer.expirationTurn',
      ),
    );
  }

  static Map<String, Object?> _siegeToJson(Siege siege) => <String, Object?>{
    'id': siege.id,
    'attackerId': siege.attackerId,
    'defenderId': siege.defenderId,
    'settlementId': siege.settlementId,
    'regionId': siege.regionId.name,
    'attackerArmyId': siege.attackerArmyId,
    'defenderArmyId': siege.defenderArmyId,
    'progress': siege.progress,
    'attackerSupplies': siege.attackerSupplies,
    'defenderSupplies': siege.defenderSupplies,
    'fortificationLevel': siege.fortificationLevel,
    'turnStarted': siege.turnStarted,
    'status': siege.status.name,
    'history': <Object?>[
      for (final entry in siege.history) _siegeLogToJson(entry),
    ],
  };

  static Siege _siegeFromJson(Object? raw) {
    final json = _map(raw, 'siege');
    return Siege(
      id: _string(json['id'], 'siege.id'),
      attackerId: _string(json['attackerId'], 'siege.attackerId'),
      defenderId: _string(json['defenderId'], 'siege.defenderId'),
      settlementId: _string(json['settlementId'], 'siege.settlementId'),
      regionId: _enum(RegionId.values, json['regionId'], 'siege.regionId'),
      attackerArmyId: _stringOrNull(
        json['attackerArmyId'],
        'siege.attackerArmyId',
      ),
      defenderArmyId: _stringOrNull(
        json['defenderArmyId'],
        'siege.defenderArmyId',
      ),
      progress: _int(json['progress'], 'siege.progress'),
      attackerSupplies: _int(
        json['attackerSupplies'],
        'siege.attackerSupplies',
      ),
      defenderSupplies: _int(
        json['defenderSupplies'],
        'siege.defenderSupplies',
      ),
      fortificationLevel: _int(
        json['fortificationLevel'],
        'siege.fortificationLevel',
      ),
      turnStarted: _int(json['turnStarted'], 'siege.turnStarted'),
      status: _enum(SiegeStatus.values, json['status'], 'siege.status'),
      history: <SiegeLogEntry>[
        for (final rawEntry in _list(json['history'], 'siege.history'))
          _siegeLogFromJson(rawEntry),
      ],
    );
  }

  static Map<String, Object?> _militaryLogToJson(MilitaryLogEntry entry) =>
      <String, Object?>{
        'turn': entry.turn,
        'type': entry.type,
        'description': entry.description,
      };

  static Map<String, Object?> _warLogToJson(WarLogEntry entry) =>
      <String, Object?>{
        'turn': entry.turn,
        'type': entry.type,
        'description': entry.description,
      };

  static Map<String, Object?> _siegeLogToJson(SiegeLogEntry entry) =>
      <String, Object?>{
        'turn': entry.turn,
        'type': entry.type,
        'description': entry.description,
      };

  static WarLogEntry _warLogFromJson(Object? raw) {
    final json = _map(raw, 'logEntry');
    return WarLogEntry(
      turn: _int(json['turn'], 'logEntry.turn'),
      type: _string(json['type'], 'logEntry.type'),
      description: _string(json['description'], 'logEntry.description'),
    );
  }

  static MilitaryLogEntry _militaryLogFromJson(Object? raw) {
    final json = _map(raw, 'logEntry');
    return MilitaryLogEntry(
      turn: _int(json['turn'], 'logEntry.turn'),
      type: _string(json['type'], 'logEntry.type'),
      description: _string(json['description'], 'logEntry.description'),
    );
  }

  static SiegeLogEntry _siegeLogFromJson(Object? raw) {
    final json = _map(raw, 'logEntry');
    return SiegeLogEntry(
      turn: _int(json['turn'], 'logEntry.turn'),
      type: _string(json['type'], 'logEntry.type'),
      description: _string(json['description'], 'logEntry.description'),
    );
  }

  // ---------------- Political ----------------
  static Map<String, Object?> _politicalToJson(PoliticalState state) => <String, Object?>{
        'profiles': <Object?>[
          for (final entry in state.profiles.entries)
            <String, Object?>{
              'playerId': entry.key,
              'legitimacy': entry.value.legitimacy.value,
              'recognizedBy': <Object?>[for (final id in entry.value.recognizedBy) id],
              'treatiesHonored': entry.value.treatiesHonored,
              'treatiesBroken': entry.value.treatiesBroken,
              'scandals': entry.value.scandals,
              'commitmentsMade': <Object?>[for (final c in entry.value.commitmentsMade) c],
              'commitmentsFulfilled': <Object?>[for (final c in entry.value.commitmentsFulfilled) c],
              'commitmentsFailed': <Object?>[for (final c in entry.value.commitmentsFailed) c],
            },
        ],
        'council': _councilToJson(state.council),
        'claims': <Object?>[for (final c in state.claims) _claimToJson(c)],
        'proposals': <Object?>[for (final p in state.proposals) _proposalToJson(p)],
        'events': <Object?>[for (final e in state.events) _eventToJson(e)],
        'restoration': state.restoration == null ? null : _restorationToJson(state.restoration!),
      };

  static PoliticalState _politicalFromJson(Object? raw, List<PlayerState> players) {
    if (raw == null) return politicalStateInitial(players);
    final json = _map(raw, 'political');
    final profiles = <String, PoliticalProfile>{};
    for (final rawProfile in _list(json['profiles'], 'political.profiles')) {
      final p = _map(rawProfile, 'political.profile');
      final playerId = _string(p['playerId'], 'political.profile.playerId');
      profiles[playerId] = PoliticalProfile(
        playerId: playerId,
        legitimacy: Legitimacy(_int(p['legitimacy'], 'political.profile.legitimacy')),
        recognizedBy: <String>{for (final id in _list(p['recognizedBy'], 'political.profile.recognizedBy')) id as String},
        treatiesHonored: _int(p['treatiesHonored'], 'political.profile.treatiesHonored'),
        treatiesBroken: _int(p['treatiesBroken'], 'political.profile.treatiesBroken'),
        scandals: _int(p['scandals'], 'political.profile.scandals'),
        commitmentsMade: <String>{for (final c in _list(p['commitmentsMade'], 'political.profile.commitmentsMade')) c as String},
        commitmentsFulfilled: <String>{for (final c in _list(p['commitmentsFulfilled'], 'political.profile.commitmentsFulfilled')) c as String},
        commitmentsFailed: <String>{for (final c in _list(p['commitmentsFailed'], 'political.profile.commitmentsFailed')) c as String},
      );
    }
    final council = _councilFromJson(_map(json['council'], 'political.council'));
    final claims = <CrownClaim>[for (final c in _list(json['claims'], 'political.claims')) _claimFromJson(c)];
    final proposals = <PoliticalProposal>[for (final p in _list(json['proposals'], 'political.proposals')) _proposalFromJson(p)];
    final events = <PoliticalEvent>[for (final e in _list(json['events'], 'political.events')) _eventFromJson(e)];
    final restorationRaw = json['restoration'];
    final restoration = restorationRaw == null ? null : _restorationFromJson(_map(restorationRaw, 'political.restoration'));
    return PoliticalState(
      profiles: Map.unmodifiable(profiles),
      council: council,
      claims: List.unmodifiable(claims),
      proposals: List.unmodifiable(proposals),
      events: List.unmodifiable(events),
      restoration: restoration,
    );
  }

  static Map<String, Object?> _councilToJson(CouncilOfAetherion c) => <String, Object?>{
        'estates': <Object?>[for (final e in c.estates) _estateToJson(e)],
      };
  static CouncilOfAetherion _councilFromJson(Map<String, Object?> json) => CouncilOfAetherion(
        estates: <CouncilEstate>[for (final e in _list(json['estates'], 'council.estates')) _estateFromJson(e)],
      );
  static Map<String, Object?> _estateToJson(CouncilEstate e) => <String, Object?>{
        'id': e.id.name,
        'name': e.name,
        'influence': e.influence,
        'satisfaction': e.satisfaction,
        'support': <String, Object?>{for (final kv in e.support.entries) kv.key: kv.value},
        'grievances': <Object?>[for (final g in e.grievances) g],
      };
  static CouncilEstate _estateFromJson(Object? raw) {
    final json = _map(raw, 'estate');
    final supportJson = _map(json['support'], 'estate.support');
    final support = <String, int>{};
    for (final kv in supportJson.entries) {
      support[kv.key] = _int(kv.value, 'estate.support.${kv.key}');
    }
    return CouncilEstate(
      id: _enum(EstateId.values, json['id'], 'estate.id'),
      name: _string(json['name'], 'estate.name'),
      influence: _int(json['influence'], 'estate.influence'),
      satisfaction: _int(json['satisfaction'], 'estate.satisfaction'),
      support: Map.unmodifiable(support),
      grievances: <String>[for (final g in _list(json['grievances'], 'estate.grievances')) g as String],
    );
  }

  static Map<String, Object?> _claimToJson(CrownClaim c) => <String, Object?>{
        'id': c.id,
        'claimantId': c.claimantId,
        'claimType': c.claimType.name,
        'stage': c.stage.name,
        'requirements': <String, Object?>{
          'minimumLegitimacy': c.requirements.minimumLegitimacy,
          'requiredEstates': c.requirements.requiredEstates,
          'requiredRecognitions': c.requirements.requiredRecognitions,
          'requiredKeyRegions': c.requirements.requiredKeyRegions,
          'minimumStrength': c.requirements.minimumStrength,
        },
        'strength': c.strength,
        'requirementsMet': <Object?>[for (final r in c.requirementsMet) r],
        'supporters': <Object?>[for (final s in c.supporters) s],
        'challengers': <Object?>[for (final ch in c.challengers) ch],
        'establishedTurn': c.establishedTurn,
        'lastStrengthenedTurn': c.lastStrengthenedTurn,
        'lastContestedTurn': c.lastContestedTurn,
        'settledBy': c.settledBy,
        'withdrawnTurn': c.withdrawnTurn,
      };
  static CrownClaim _claimFromJson(Object? raw) {
    final json = _map(raw, 'claim');
    final req = _map(json['requirements'], 'claim.requirements');
    return CrownClaim(
      id: _string(json['id'], 'claim.id'),
      claimantId: _string(json['claimantId'], 'claim.claimantId'),
      claimType: _enum(ClaimType.values, json['claimType'], 'claim.claimType'),
      stage: _enum(ClaimStage.values, json['stage'], 'claim.stage'),
      requirements: ClaimRequirements(
        minimumLegitimacy: _int(req['minimumLegitimacy'], 'claim.requirements.minimumLegitimacy'),
        requiredEstates: _int(req['requiredEstates'], 'claim.requirements.requiredEstates'),
        requiredRecognitions: _int(req['requiredRecognitions'], 'claim.requirements.requiredRecognitions'),
        requiredKeyRegions: _int(req['requiredKeyRegions'], 'claim.requirements.requiredKeyRegions'),
        minimumStrength: _int(req['minimumStrength'], 'claim.requirements.minimumStrength'),
      ),
      strength: _int(json['strength'], 'claim.strength'),
      requirementsMet: <String>{for (final r in _list(json['requirementsMet'], 'claim.requirementsMet')) r as String},
      supporters: <String>{for (final s in _list(json['supporters'], 'claim.supporters')) s as String},
      challengers: <String>{for (final ch in _list(json['challengers'], 'claim.challengers')) ch as String},
      establishedTurn: _int(json['establishedTurn'], 'claim.establishedTurn'),
      lastStrengthenedTurn: _intOrNull(json['lastStrengthenedTurn'], 'claim.lastStrengthenedTurn'),
      lastContestedTurn: _intOrNull(json['lastContestedTurn'], 'claim.lastContestedTurn'),
      settledBy: _stringOrNull(json['settledBy'], 'claim.settledBy'),
      withdrawnTurn: _intOrNull(json['withdrawnTurn'], 'claim.withdrawnTurn'),
    );
  }

  static Map<String, Object?> _proposalToJson(PoliticalProposal p) => <String, Object?>{
        'id': p.id,
        'proposerId': p.proposerId,
        'receiverId': p.receiverId,
        'type': p.type.name,
        'terms': _termsToJson(p.terms),
        'status': p.status.name,
        'createdTurn': p.createdTurn,
        'expirationTurn': p.expirationTurn,
        'acceptedTurn': p.acceptedTurn,
        'resolvedBy': p.resolvedBy,
        'resolutionMessage': p.resolutionMessage,
      };
  static PoliticalProposal _proposalFromJson(Object? raw) {
    final json = _map(raw, 'proposal');
    final type = _enum(PoliticalProposalType.values, json['type'], 'proposal.type');
    return PoliticalProposal(
      id: _string(json['id'], 'proposal.id'),
      proposerId: _string(json['proposerId'], 'proposal.proposerId'),
      receiverId: _string(json['receiverId'], 'proposal.receiverId'),
      type: type,
      terms: _termsFromJson(type, json['terms']),
      status: _enum(PoliticalProposalStatus.values, json['status'], 'proposal.status'),
      createdTurn: _int(json['createdTurn'], 'proposal.createdTurn'),
      expirationTurn: _intOrNull(json['expirationTurn'], 'proposal.expirationTurn'),
      acceptedTurn: _intOrNull(json['acceptedTurn'], 'proposal.acceptedTurn'),
      resolvedBy: _stringOrNull(json['resolvedBy'], 'proposal.resolvedBy'),
      resolutionMessage: _stringOrNull(json['resolutionMessage'], 'proposal.resolutionMessage'),
    );
  }
  static Map<String, Object?> _termsToJson(PoliticalProposalTerms t) {
    switch (t.runtimeType) {
      case RecognitionTerms:
        final r = t as RecognitionTerms;
        return <String, Object?>{'kind': 'recognition', 'targetPlayerId': r.targetPlayerId, 'influenceOffered': r.influenceOffered};
      case CouncilSupportTerms:
        final c = t as CouncilSupportTerms;
        return <String, Object?>{'kind': 'councilSupport', 'estateId': c.estateId.name, 'claimantId': c.claimantId, 'concession': c.concession};
      case ConcessionTerms:
        final c = t as ConcessionTerms;
        return <String, Object?>{'kind': 'concession', 'targetPlayerId': c.targetPlayerId, 'influenceGranted': c.influenceGranted, 'commitment': c.commitment};
      case SuccessionAgreementTerms:
        final s = t as SuccessionAgreementTerms;
        return <String, Object?>{'kind': 'successionAgreement', 'otherClaimantId': s.otherClaimantId, 'supportingClaimantId': s.supportingClaimantId, 'yieldingClaimantId': s.yieldingClaimantId, 'terms': s.terms};
      case ConstitutionalSettlementTerms:
        final c = t as ConstitutionalSettlementTerms;
        return <String, Object?>{'kind': 'constitutionalSettlement', 'estateId': c.estateId.name, 'settlement': c.settlement};
      case CoronationTerms:
        return <String, Object?>{'kind': 'coronation'};
      default:
        throw FormatException('Unknown proposal terms ${t.runtimeType}.');
    }
  }
  static PoliticalProposalTerms _termsFromJson(PoliticalProposalType type, Object? raw) {
    final json = _map(raw, 'proposal.terms');
    final kind = _string(json['kind'], 'proposal.terms.kind');
    switch (kind) {
      case 'recognition':
        return RecognitionTerms(targetPlayerId: _string(json['targetPlayerId'], 'terms.targetPlayerId'), influenceOffered: _int(json['influenceOffered'], 'terms.influenceOffered'));
      case 'councilSupport':
        return CouncilSupportTerms(estateId: _enum(EstateId.values, json['estateId'], 'terms.estateId'), claimantId: _string(json['claimantId'], 'terms.claimantId'), concession: _string(json['concession'], 'terms.concession'));
      case 'concession':
        return ConcessionTerms(targetPlayerId: _string(json['targetPlayerId'], 'terms.targetPlayerId'), influenceGranted: _int(json['influenceGranted'], 'terms.influenceGranted'), commitment: _string(json['commitment'], 'terms.commitment'));
      case 'successionAgreement':
        return SuccessionAgreementTerms(otherClaimantId: _string(json['otherClaimantId'], 'terms.otherClaimantId'), supportingClaimantId: _string(json['supportingClaimantId'], 'terms.supportingClaimantId'), yieldingClaimantId: _string(json['yieldingClaimantId'], 'terms.yieldingClaimantId'), terms: _string(json['terms'], 'terms.terms'));
      case 'constitutionalSettlement':
        return ConstitutionalSettlementTerms(estateId: _enum(EstateId.values, json['estateId'], 'terms.estateId'), settlement: _string(json['settlement'], 'terms.settlement'));
      case 'coronation':
        return const CoronationTerms();
      default:
        throw FormatException('Unknown proposal terms kind "$kind".');
    }
  }

  static Map<String, Object?> _eventToJson(PoliticalEvent e) => <String, Object?>{
        'turn': e.turn,
        'type': e.type.name,
        'playerA': e.playerA,
        'playerB': e.playerB,
        'claimId': e.claimId,
        'proposalId': e.proposalId,
        'estateId': e.estateId?.name,
        'description': e.description,
      };
  static PoliticalEvent _eventFromJson(Object? raw) {
    final json = _map(raw, 'event');
    final estateRaw = json['estateId'];
    return PoliticalEvent(
      turn: _int(json['turn'], 'event.turn'),
      type: _enum(PoliticalEventType.values, json['type'], 'event.type'),
      playerA: _string(json['playerA'], 'event.playerA'),
      playerB: _stringOrNull(json['playerB'], 'event.playerB'),
      claimId: _stringOrNull(json['claimId'], 'event.claimId'),
      proposalId: _stringOrNull(json['proposalId'], 'event.proposalId'),
      estateId: estateRaw == null ? null : _enum(EstateId.values, estateRaw, 'event.estateId'),
      description: _string(json['description'], 'event.description'),
    );
  }

  static Map<String, Object?> _restorationToJson(Restoration r) => <String, Object?>{
        'claimantId': r.claimantId,
        'stage': r.stage.name,
        'conditions': <String, Object?>{
          'minimumLegitimacy': r.conditions.minimumLegitimacy,
          'councilEndorsed': r.conditions.councilEndorsed,
          'recognitionsRequired': r.conditions.recognitionsRequired,
          'keyRegionsRequired': r.conditions.keyRegionsRequired,
          'politicalObjectivesRequired': r.conditions.politicalObjectivesRequired,
        },
        'estatesEndorsing': <Object?>[for (final e in r.estatesEndorsing) e],
        'recognizers': <Object?>[for (final rec in r.recognizers) rec],
        'keyRegionsSecured': <Object?>[for (final k in r.keyRegionsSecured) k],
        'objectivesCompleted': <Object?>[for (final o in r.objectivesCompleted) o],
        'beganTurn': r.beganTurn,
        'completedTurn': r.completedTurn,
        'restoredRulerId': r.restoredRulerId,
      };
  static Restoration _restorationFromJson(Map<String, Object?> json) {
    final cond = _map(json['conditions'], 'restoration.conditions');
    return Restoration(
      claimantId: _string(json['claimantId'], 'restoration.claimantId'),
      stage: _enum(RestorationStage.values, json['stage'], 'restoration.stage'),
      conditions: RestorationConditions(
        minimumLegitimacy: _int(cond['minimumLegitimacy'], 'restoration.conditions.minimumLegitimacy'),
        councilEndorsed: _bool(cond['councilEndorsed'], 'restoration.conditions.councilEndorsed'),
        recognitionsRequired: _int(cond['recognitionsRequired'], 'restoration.conditions.recognitionsRequired'),
        keyRegionsRequired: _int(cond['keyRegionsRequired'], 'restoration.conditions.keyRegionsRequired'),
        politicalObjectivesRequired: _int(cond['politicalObjectivesRequired'], 'restoration.conditions.politicalObjectivesRequired'),
      ),
      estatesEndorsing: <String>{for (final e in _list(json['estatesEndorsing'], 'restoration.estatesEndorsing')) e as String},
      recognizers: <String>{for (final rec in _list(json['recognizers'], 'restoration.recognizers')) rec as String},
      keyRegionsSecured: <String>{for (final k in _list(json['keyRegionsSecured'], 'restoration.keyRegionsSecured')) k as String},
      objectivesCompleted: <String>{for (final o in _list(json['objectivesCompleted'], 'restoration.objectivesCompleted')) o as String},
      beganTurn: _int(json['beganTurn'], 'restoration.beganTurn'),
      completedTurn: _intOrNull(json['completedTurn'], 'restoration.completedTurn'),
      restoredRulerId: _stringOrNull(json['restoredRulerId'], 'restoration.restoredRulerId'),
    );
  }

  static int? _intOrNull(Object? raw, String field) {
    if (raw == null) return null;
    if (raw is! int)
      throw FormatException('$field must be an integer or null.');
    return raw;
  }

  static String? _stringOrNull(Object? raw, String field) {
    if (raw == null) return null;
    if (raw is! String)
      throw FormatException('$field must be a string or null.');
    return raw;
  }
}

Map<String, Object?> _map(Object? raw, String field) {
  if (raw is! Map) {
    throw FormatException('$field must be a JSON object.');
  }
  final result = <String, Object?>{};
  for (final entry in raw.entries) {
    if (entry.key is! String) {
      throw FormatException('$field keys must be strings.');
    }
    result[entry.key as String] = entry.value;
  }
  return result;
}

List<Object?> _list(Object? raw, String field) {
  if (raw is! List) throw FormatException('$field must be a JSON array.');
  return raw.cast<Object?>();
}

String _string(Object? raw, String field) {
  if (raw is! String) throw FormatException('$field must be a string.');
  return raw;
}

int _int(Object? raw, String field) {
  if (raw is! int) throw FormatException('$field must be an integer.');
  return raw;
}

bool _bool(Object? raw, String field) {
  if (raw is! bool) throw FormatException('$field must be a boolean.');
  return raw;
}

T _enum<T extends Enum>(List<T> values, Object? raw, String field) {
  if (raw is! String) throw FormatException('$field must be a string.');
  for (final value in values) {
    if (value.name == raw) return value;
  }
  throw FormatException('$field has unknown value "$raw".');
}
