import 'faction.dart';

/// The eight established factions of Ashes of the Crown.
///
/// Definitions are `const` data. Adding a faction or retuning one is a change
/// to this catalog and [FactionId], not to game setup.
class FactionCatalog {
  const FactionCatalog._();

  static const List<FactionDefinition> all = [
    FactionDefinition(
      id: FactionId.houseValtherion,
      name: 'House Valtherion',
      domain: FactionDomain.financeAndCommerce,
      description:
          'The banking heart of the old empire, House Valtherion turns coin, '
          'credit, and trade charters into quiet power. Its ledgers reach every '
          'market, and its debts bind more lords than any army.',
      doctrine: FactionDoctrine(
        name: 'The Golden Ledger',
        description:
            'Banking houses and trade charters yield bonus Crown income from '
            'commerce and loans.',
      ),
      strengths: [
        'Deep treasury and cheap credit',
        'Dominant in commerce and finance',
      ],
      weaknesses: [
        'Smaller, costlier armies',
        'Vulnerable to disruption of trade',
      ],
      balance: FactionBalance(
        economy: 5,
        military: 2,
        diplomacy: 3,
        intrigue: 3,
        research: 2,
      ),
    ),
    FactionDefinition(
      id: FactionId.houseDravenhold,
      name: 'House Dravenhold',
      domain: FactionDomain.militaryAndFortifications,
      description:
          'Sworn wardens of the mountain passes, House Dravenhold has held the '
          "realm's fortresses for generations. Its banners are few but never "
          'break, and its stone walls are legend.',
      doctrine: FactionDoctrine(
        name: 'Iron Vow',
        description:
            'Fortifications are cheaper to construct and garrison, and '
            'Dravenhold levies suffer less attrition on home soil.',
      ),
      strengths: ['Unmatched fortifications', 'Disciplined, resilient levies'],
      weaknesses: ['Slow economic growth', 'Expensive offensive campaigns'],
      balance: FactionBalance(
        economy: 2,
        military: 5,
        diplomacy: 2,
        intrigue: 2,
        research: 2,
      ),
    ),
    FactionDefinition(
      id: FactionId.houseElarion,
      name: 'House Elarion',
      domain: FactionDomain.diplomacyAndPolitics,
      description:
          'Masters of courtly grace and the long game of politics, House '
          'Elarion wins through marriages, treaties, and well-placed words. A '
          'friend of Elarion rarely learns the price until the seal is set.',
      doctrine: FactionDoctrine(
        name: 'Silver Tongue',
        description:
            'Diplomatic overtures and council votes cost less Influence, and '
            'treaties favor Elarion at the negotiating table.',
      ),
      strengths: [
        'Strong alliances and Influence',
        'Cheaper diplomacy and council influence',
      ],
      weaknesses: [
        'Weak military industry',
        'Depends on allies for protection',
      ],
      balance: FactionBalance(
        economy: 3,
        military: 2,
        diplomacy: 5,
        intrigue: 3,
        research: 3,
      ),
    ),
    FactionDefinition(
      id: FactionId.houseThornwyck,
      name: 'House Thornwyck',
      domain: FactionDomain.agriculture,
      description:
          'Stewards of the fertile lowlands, House Thornwyck feeds the realm '
          'and grows stronger with every harvest. Its granaries are full, its '
          'people rooted, and its patience measured in seasons.',
      doctrine: FactionDoctrine(
        name: 'Bountiful Harvest',
        description:
            'Grain harvests are more productive, and Thornwyck provinces are '
            'more resistant to famine.',
      ),
      strengths: ['Abundant Grain and food security', 'Fast population growth'],
      weaknesses: [
        'Little mining and industry',
        'Vulnerable to coastal blockade',
      ],
      balance: FactionBalance(
        economy: 4,
        military: 2,
        diplomacy: 2,
        intrigue: 1,
        research: 2,
      ),
    ),
    FactionDefinition(
      id: FactionId.houseBlackmere,
      name: 'House Blackmere',
      domain: FactionDomain.industryAndMining,
      description:
          'From soot-black pits and roaring forges, House Blackmere draws '
          'iron, stone, and the tools of war. Its smiths can raise a fortress '
          'or arm a host, provided the mines keep flowing.',
      doctrine: FactionDoctrine(
        name: 'Deep Furnace',
        description:
            'Mines and workshops produce more Iron and Stone, and industrial '
            'projects cost less to build.',
      ),
      strengths: [
        'High Iron and Stone output',
        'Cheap construction and industry',
      ],
      weaknesses: ['Poor Grain yields', 'Few friends at court'],
      balance: FactionBalance(
        economy: 4,
        military: 3,
        diplomacy: 1,
        intrigue: 2,
        research: 3,
      ),
    ),
    FactionDefinition(
      id: FactionId.houseVeyr,
      name: 'House Veyr',
      domain: FactionDomain.maritimeTrade,
      description:
          'Salt in their blood and wind in their sails, House Veyr commands '
          'the sea lanes and the ports that feed them. Its fortunes rise and '
          'fall with the tide of trade.',
      doctrine: FactionDoctrine(
        name: 'Tideborne Charters',
        description:
            'Coastal ports and sea trade routes generate additional Crown '
            'revenue for House Veyr.',
      ),
      strengths: ['Profitable sea trade', 'Fast movement along the coast'],
      weaknesses: [
        'Weak inland presence and land armies',
        'Reliant on open sea lanes',
      ],
      balance: FactionBalance(
        economy: 5,
        military: 2,
        diplomacy: 3,
        intrigue: 2,
        research: 2,
      ),
    ),
    FactionDefinition(
      id: FactionId.houseNocteris,
      name: 'House Nocteris',
      domain: FactionDomain.espionage,
      description:
          'The quiet house, House Nocteris deals in secrets, shadows, and '
          'leverage. What its rivals plan aloud, Nocteris has usually known '
          'for a week.',
      doctrine: FactionDoctrine(
        name: 'Whispering Veil',
        description:
            'Espionage networks are cheaper to maintain and harder for rivals '
            'to detect.',
      ),
      strengths: [
        'Superior intelligence and sabotage',
        'Cheap espionage networks',
      ],
      weaknesses: [
        'Weak conventional armies',
        'Distrusted by the other houses',
      ],
      balance: FactionBalance(
        economy: 2,
        military: 2,
        diplomacy: 2,
        intrigue: 5,
        research: 3,
      ),
    ),
    FactionDefinition(
      id: FactionId.houseSolmaren,
      name: 'House Solmaren',
      domain: FactionDomain.researchAndTechnology,
      description:
          "Keepers of the Scholar's Valley, House Solmaren prizes inquiry above "
          'all. Its philosophers and artificers unravel the laws of nature, '
          'though their discoveries take time to become power.',
      doctrine: FactionDoctrine(
        name: 'Unbroken Chain',
        description:
            'Research projects cost less, and Solmaren unlocks technological '
            'advances sooner than its rivals.',
      ),
      strengths: [
        'Leading research and innovation',
        'Cheaper technological unlocks',
      ],
      weaknesses: ['Weak early military', 'Slow early economic growth'],
      balance: FactionBalance(
        economy: 2,
        military: 1,
        diplomacy: 2,
        intrigue: 2,
        research: 5,
      ),
    ),
  ];

  static final Map<FactionId, FactionDefinition> _byId = {
    for (final faction in all) faction.id: faction,
  };

  /// Returns the definition for [id]. Every [FactionId] is guaranteed to have
  /// exactly one definition.
  static FactionDefinition byId(FactionId id) => _byId[id]!;
}
