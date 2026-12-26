import 'package:ashes_of_the_crown/core/theme/app_theme.dart';
import 'package:ashes_of_the_crown/features/game/presentation/widgets/game_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    Size size = const Size(800, 600),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.dark(),
        home: child,
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('renders a panel with title, icon, and child', (tester) async {
    await pump(
      tester,
      GamePanel(
        title: 'Domain',
        icon: Icons.home_rounded,
        child: const Text('Child content', key: Key('panel-child')),
      ),
    );

    expect(find.byType(GamePanel), findsOneWidget);
    expect(find.text('DOMAIN'), findsOneWidget);
    expect(find.byIcon(Icons.home_rounded), findsOneWidget);
    expect(find.byKey(const Key('panel-child')), findsOneWidget);
  });

  testWidgets('renders a panel with a trailing control', (tester) async {
    await pump(
      tester,
      GamePanel(
        title: 'Economy',
        trailing: const Text('trailing', key: Key('panel-trailing')),
        child: const Text('Child content'),
      ),
    );

    expect(find.byKey(const Key('panel-trailing')), findsOneWidget);
  });

  testWidgets('renders a section heading with optional count', (tester) async {
    await pump(tester, const GameSectionHeading('Garrisons', count: 4));

    expect(find.text('GARRISONS'), findsOneWidget);
    expect(find.byKey(const Key('')), findsNothing);
    expect(find.text('4'), findsOneWidget);
  });

  testWidgets('renders a section heading without a count', (tester) async {
    await pump(tester, const GameSectionHeading('Terrain'));

    expect(find.text('TERRAIN'), findsOneWidget);
    expect(find.byType(GameCountBadge), findsNothing);
  });

  testWidgets('renders a count badge', (tester) async {
    await pump(tester, const GameCountBadge(count: 9));

    expect(find.text('9'), findsOneWidget);
  });

  testWidgets('renders a stat tile with optional emphasis', (tester) async {
    await pump(
      tester,
      const GameStatTile(
        label: 'Treasury',
        value: '120 Crown',
        emphasize: true,
      ),
    );

    expect(find.text('TREASURY'), findsOneWidget);
    expect(find.text('120 Crown'), findsOneWidget);
  });

  testWidgets('builds a panel on a narrow window', (tester) async {
    await pump(
      tester,
      GamePanel(
        title: 'A very long panel title that should ellipsize when narrow',
        child: const Text('Child content'),
      ),
      size: const Size(320, 400),
    );

    expect(find.text('Child content'), findsOneWidget);
  });
}
