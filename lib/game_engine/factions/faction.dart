/// Stable identifiers for the eight playable factions of Aetherion.
enum FactionId {
  houseValtherion,
  houseDravenhold,
  houseElarion,
  houseThornwyck,
  houseBlackmere,
  houseVeyr,
  houseNocteris,
  houseSolmaren,
}

/// The sphere of influence a faction embodies.
enum FactionDomain {
  financeAndCommerce('Finance and commerce'),
  militaryAndFortifications('Military and fortifications'),
  diplomacyAndPolitics('Diplomacy and politics'),
  agriculture('Agriculture'),
  industryAndMining('Industry and mining'),
  maritimeTrade('Maritime trade'),
  espionage('Espionage'),
  researchAndTechnology('Research and technology');

  const FactionDomain(this.displayName);

  final String displayName;
}

/// A faction's starting passive ability or doctrine.
///
/// The text is the authoritative description of the ability. Its mechanical
/// effects are intentionally not applied during setup, so no faction gains
/// extra starting resources or wealth. Later milestones will implement the
/// described effects in the rules that own them.
class FactionDoctrine {
  const FactionDoctrine({required this.name, required this.description});

  final String name;
  final String description;
}

/// Descriptive balance ratings on a 1–5 scale, kept as data for future
/// balancing, UI, and AI evaluation. These ratings never modify starting
/// resources or any other setup value.
class FactionBalance {
  const FactionBalance({
    required this.economy,
    required this.military,
    required this.diplomacy,
    required this.intrigue,
    required this.research,
  }) : assert(economy >= 1 && economy <= 5),
       assert(military >= 1 && military <= 5),
       assert(diplomacy >= 1 && diplomacy <= 5),
       assert(intrigue >= 1 && intrigue <= 5),
       assert(research >= 1 && research <= 5);

  final int economy;
  final int military;
  final int diplomacy;
  final int intrigue;
  final int research;

  /// Sum of all five ratings, useful for coarse comparisons in tests and
  /// future balancing tools.
  int get total => economy + military + diplomacy + intrigue + research;
}

/// Immutable definition of a playable faction.
///
/// All faction content lives in data (see `FactionCatalog`) rather than in
/// setup rules, so new factions or balance revisions do not require changing
/// the game initializer.
class FactionDefinition {
  const FactionDefinition({
    required this.id,
    required this.name,
    required this.domain,
    required this.description,
    required this.doctrine,
    required this.strengths,
    required this.weaknesses,
    required this.balance,
  });

  final FactionId id;

  /// Full formal name, for example `House Valtherion`.
  final String name;

  final FactionDomain domain;

  /// Unique identity and lore summary.
  final String description;

  /// Starting passive ability or doctrine.
  final FactionDoctrine doctrine;

  final List<String> strengths;
  final List<String> weaknesses;

  /// Balancing metadata; never applied to the initial economy.
  final FactionBalance balance;
}
