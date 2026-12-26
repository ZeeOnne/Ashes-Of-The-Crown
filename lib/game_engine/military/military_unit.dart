import '../internal/equality.dart';
import '../resources/resource_inventory.dart';
import '../resources/resource_inventory.dart';

enum UnitCategory { infantry, archer, cavalry, spearman, heavyInfantry, siege }

enum UnitProperty { shock, shield, skirmish, siege, slow, disciplined }

enum UnitTypeId { infantry, archer, cavalry, spearman, heavyInfantry, siege }

class MilitaryUnitDefinition {
  const MilitaryUnitDefinition({
    required this.unitId,
    required this.name,
    required this.category,
    required this.recruitmentCost,
    required this.upkeep,
    required this.attack,
    required this.defense,
    required this.movement,
    required this.range,
    required this.properties,
    required this.requiresFortress,
    required this.description,
  });

  final UnitTypeId unitId;
  final String name;
  final UnitCategory category;
  final ResourceInventory recruitmentCost;
  final ResourceInventory upkeep;
  final int attack;
  final int defense;
  final int movement;
  final int range;
  final Set<UnitProperty> properties;
  final bool requiresFortress;
  final String description;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is MilitaryUnitDefinition &&
        other.unitId == unitId &&
        other.name == name &&
        other.category == category &&
        other.recruitmentCost == recruitmentCost &&
        other.upkeep == upkeep &&
        other.attack == attack &&
        other.defense == defense &&
        other.movement == movement &&
        other.range == range &&
        other.properties.length == properties.length &&
        other.properties.containsAll(properties) &&
        other.requiresFortress == requiresFortress &&
        other.description == description;
  }

  @override
  int get hashCode => Object.hash(
    unitId,
    name,
    category,
    recruitmentCost,
    upkeep,
    attack,
    defense,
    movement,
    range,
    Object.hashAll(properties),
    requiresFortress,
    description,
  );

  @override
  String toString() =>
      'MilitaryUnitDefinition(${unitId.name}, $name, attack $attack, '
      'defense $defense, move $movement)';
}

class MilitaryUnit {
  const MilitaryUnit({
    required this.id,
    required this.typeId,
    this.morale = 100,
  });

  final String id;
  final UnitTypeId typeId;
  final int morale;

  MilitaryUnitDefinition get definition => MilitaryCatalog.byId(typeId);

  MilitaryUnit withMorale(int value) => MilitaryUnit(
    id: id,
    typeId: typeId,
    morale: value < 0 ? 0 : (value > 100 ? 100 : value),
  );

  int get effectiveAttack => definition.attack * morale ~/ 100;
  int get effectiveDefense => definition.defense * morale ~/ 100;
  int get movement => definition.movement;
  int get range => definition.range;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is MilitaryUnit &&
        other.id == id &&
        other.typeId == typeId &&
        other.morale == morale;
  }

  @override
  int get hashCode => Object.hash(id, typeId, morale);

  @override
  String toString() => 'MilitaryUnit($id, ${definition.name}, morale $morale)';
}

class MilitaryCatalog {
  const MilitaryCatalog._();

  static final List<MilitaryUnitDefinition> all = List.unmodifiable([
    MilitaryUnitDefinition(
      unitId: UnitTypeId.infantry,
      name: 'Infantry',
      category: UnitCategory.infantry,
      recruitmentCost: _inv(crown: 40, timber: 10),
      upkeep: _inv(crown: 2),
      attack: 6,
      defense: 6,
      movement: 4,
      range: 0,
      properties: {UnitProperty.disciplined},
      requiresFortress: true,
      description:
          'Reliable line infantry that anchors a battlefront and holds ground.',
    ),
    MilitaryUnitDefinition(
      unitId: UnitTypeId.archer,
      name: 'Archer',
      category: UnitCategory.archer,
      recruitmentCost: _inv(crown: 55, timber: 12),
      upkeep: _inv(crown: 3),
      attack: 4,
      defense: 4,
      movement: 3,
      range: 1,
      properties: {UnitProperty.skirmish},
      requiresFortress: true,
      description:
          'Missile troops that punish enemy formations before contact.',
    ),
    MilitaryUnitDefinition(
      unitId: UnitTypeId.cavalry,
      name: 'Cavalry',
      category: UnitCategory.cavalry,
      recruitmentCost: _inv(crown: 70, timber: 20),
      upkeep: _inv(crown: 4),
      attack: 8,
      defense: 4,
      movement: 6,
      range: 0,
      properties: {UnitProperty.shock},
      requiresFortress: true,
      description: 'Fast shock cavalry that excels at flanking and pursuit.',
    ),
    MilitaryUnitDefinition(
      unitId: UnitTypeId.spearman,
      name: 'Spearman',
      category: UnitCategory.spearman,
      recruitmentCost: _inv(crown: 50, timber: 10),
      upkeep: _inv(crown: 3),
      attack: 7,
      defense: 7,
      movement: 3,
      range: 0,
      properties: {UnitProperty.shield, UnitProperty.disciplined},
      requiresFortress: true,
      description:
          'Pike blocks that make cavalry charges costly and hold flanks.',
    ),
    MilitaryUnitDefinition(
      unitId: UnitTypeId.heavyInfantry,
      name: 'Heavy Infantry',
      category: UnitCategory.heavyInfantry,
      recruitmentCost: _inv(crown: 90, iron: 20, stone: 10),
      upkeep: _inv(crown: 6),
      attack: 10,
      defense: 12,
      movement: 2,
      range: 0,
      properties: {UnitProperty.shield, UnitProperty.disciplined},
      requiresFortress: true,
      description:
          'Armed workers and mailed infantry that withstand repeated assault.',
    ),
    MilitaryUnitDefinition(
      unitId: UnitTypeId.siege,
      name: 'Siege Engine',
      category: UnitCategory.siege,
      recruitmentCost: _inv(crown: 120, iron: 20, stone: 30),
      upkeep: _inv(crown: 8),
      attack: 6,
      defense: 6,
      movement: 2,
      range: 2,
      properties: {UnitProperty.siege, UnitProperty.slow},
      requiresFortress: true,
      description:
          'Heavy artillery that reduces fortifications and breaks siege works.',
    ),
  ]);

  static final Map<UnitTypeId, MilitaryUnitDefinition> _byId = {
    for (final definition in all) definition.unitId: definition,
  };

  static MilitaryUnitDefinition byId(UnitTypeId id) => _byId[id]!;

  static Iterable<MilitaryUnitDefinition> forCategory(UnitCategory category) =>
      all.where((definition) => definition.category == category);

  static bool isKnown(UnitTypeId id) => _byId.containsKey(id);

  static MilitaryUnit createUnit(String id, UnitTypeId typeId) {
    if (!isKnown(typeId)) {
      throw ArgumentError.value(typeId, 'typeId', 'Unknown unit type.');
    }
    if (id.trim().isEmpty) {
      throw ArgumentError.value(id, 'id', 'Unit id must not be empty.');
    }
    return MilitaryUnit(id: id, typeId: typeId);
  }

  static int totalMovement(Iterable<MilitaryUnit> units) {
    var total = 0;
    for (final unit in units) {
      total += unit.movement;
    }
    return total;
  }
}

ResourceInventory _inv({
  int crown = 0,
  int grain = 0,
  int timber = 0,
  int iron = 0,
  int stone = 0,
  int luxuryGoods = 0,
  int influence = 0,
}) => ResourceInventory(
  crown: crown,
  grain: grain,
  timber: timber,
  iron: iron,
  stone: stone,
  luxuryGoods: luxuryGoods,
  influence: influence,
);
