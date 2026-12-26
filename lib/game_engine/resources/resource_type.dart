/// The seven tracked resources of Ashes of the Crown.
///
/// [unitValue] is the provisional economic value of one unit, expressed in
/// Crowns (CR). It is used to compare starting endowments and later to value
/// trade and production; balancing changes belong here in one place.
enum ResourceType {
  crown(displayName: 'Crown', code: 'CR', unitValue: 1),
  grain(displayName: 'Grain', code: 'GR', unitValue: 2),
  timber(displayName: 'Timber', code: 'TM', unitValue: 2),
  iron(displayName: 'Iron', code: 'IR', unitValue: 3),
  stone(displayName: 'Stone', code: 'ST', unitValue: 2),
  luxuryGoods(displayName: 'Luxury Goods', code: 'LG', unitValue: 5),
  influence(displayName: 'Influence', code: 'IN', unitValue: 4);

  const ResourceType({
    required this.displayName,
    required this.code,
    required this.unitValue,
  });

  /// Human-readable name for UI and logs.
  final String displayName;

  /// Short code used in compact displays (for example, `CR` for Crown).
  final String code;

  /// Economic value of one unit, measured in Crowns.
  final int unitValue;
}
