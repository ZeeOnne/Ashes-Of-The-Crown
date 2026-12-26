import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FactionCatalog', () {
    test('contains all eight established factions in order', () {
      expect(FactionCatalog.all, hasLength(8));
      expect(FactionCatalog.all.map((faction) => faction.id), [
        FactionId.houseValtherion,
        FactionId.houseDravenhold,
        FactionId.houseElarion,
        FactionId.houseThornwyck,
        FactionId.houseBlackmere,
        FactionId.houseVeyr,
        FactionId.houseNocteris,
        FactionId.houseSolmaren,
      ]);
    });

    test('matches the established names and domains', () {
      const expected = {
        FactionId.houseValtherion: (
          'House Valtherion',
          FactionDomain.financeAndCommerce,
        ),
        FactionId.houseDravenhold: (
          'House Dravenhold',
          FactionDomain.militaryAndFortifications,
        ),
        FactionId.houseElarion: (
          'House Elarion',
          FactionDomain.diplomacyAndPolitics,
        ),
        FactionId.houseThornwyck: (
          'House Thornwyck',
          FactionDomain.agriculture,
        ),
        FactionId.houseBlackmere: (
          'House Blackmere',
          FactionDomain.industryAndMining,
        ),
        FactionId.houseVeyr: ('House Veyr', FactionDomain.maritimeTrade),
        FactionId.houseNocteris: ('House Nocteris', FactionDomain.espionage),
        FactionId.houseSolmaren: (
          'House Solmaren',
          FactionDomain.researchAndTechnology,
        ),
      };

      expect(expected, hasLength(FactionId.values.length));
      for (final entry in expected.entries) {
        final faction = FactionCatalog.byId(entry.key);
        expect(faction.id, entry.key);
        expect(faction.name, entry.value.$1);
        expect(faction.domain, entry.value.$2);
      }
    });

    test('every faction has complete, unique identity and doctrine data', () {
      final names = <String>{};
      final descriptions = <String>{};
      final doctrineNames = <String>{};
      final doctrineDescriptions = <String>{};

      for (final faction in FactionCatalog.all) {
        expect(faction.name.trim(), isNotEmpty);
        expect(faction.description.trim(), isNotEmpty);
        expect(faction.doctrine.name.trim(), isNotEmpty);
        expect(faction.doctrine.description.trim(), isNotEmpty);
        expect(faction.strengths.length, greaterThanOrEqualTo(2));
        expect(faction.weaknesses.length, greaterThanOrEqualTo(2));
        for (final strength in faction.strengths) {
          expect(strength.trim(), isNotEmpty);
        }
        for (final weakness in faction.weaknesses) {
          expect(weakness.trim(), isNotEmpty);
        }

        names.add(faction.name);
        descriptions.add(faction.description);
        doctrineNames.add(faction.doctrine.name);
        doctrineDescriptions.add(faction.doctrine.description);
      }

      expect(names, hasLength(8));
      expect(descriptions, hasLength(8));
      expect(doctrineNames, hasLength(8));
      expect(doctrineDescriptions, hasLength(8));
    });

    test('balance ratings stay within the 1-5 scale', () {
      for (final faction in FactionCatalog.all) {
        final balance = faction.balance;
        for (final rating in [
          balance.economy,
          balance.military,
          balance.diplomacy,
          balance.intrigue,
          balance.research,
        ]) {
          expect(rating, inInclusiveRange(1, 5));
        }
        expect(
          balance.total,
          balance.economy +
              balance.military +
              balance.diplomacy +
              balance.intrigue +
              balance.research,
        );
      }
    });

    test('byId resolves every FactionId to its definition', () {
      for (final id in FactionId.values) {
        final faction = FactionCatalog.byId(id);
        expect(faction.id, id);
        expect(FactionCatalog.all, contains(faction));
      }
    });

    test('domains carry readable display names', () {
      for (final domain in FactionDomain.values) {
        expect(domain.displayName.trim(), isNotEmpty);
      }
    });
  });
}
