import 'package:ashes_of_the_crown/core/theme/app_theme.dart';
import 'package:ashes_of_the_crown/features/game/presentation/widgets/game_button.dart';
import 'package:ashes_of_the_crown/features/game/presentation/widgets/game_dialog_frame.dart';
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

  testWidgets('renders title, subtitle, icon, and child', (tester) async {
    await pump(
      tester,
      GameDialogFrame(
        title: 'Confirm Action',
        subtitle: 'Silverhall · Player p0 · House Valtherion',
        icon: Icons.check_rounded,
        child: const Text('Dialog body', key: Key('dialog-child')),
      ),
    );

    expect(find.byType(GameDialogFrame), findsOneWidget);
    expect(find.text('Confirm Action'), findsOneWidget);
    expect(
      find.text('Silverhall · Player p0 · House Valtherion'),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    expect(find.byKey(const Key('dialog-child')), findsOneWidget);
  });

  testWidgets('renders a frame without subtitle or icon', (tester) async {
    await pump(
      tester,
      const GameDialogFrame(
        title: 'Notice',
        child: Text('Body without ornament'),
      ),
    );

    expect(find.text('Notice'), findsOneWidget);
    expect(find.text('Body without ornament'), findsOneWidget);
  });

  testWidgets('renders dialog actions', (tester) async {
    await pump(
      tester,
      GameDialogFrame(
        title: 'Confirm',
        actions: [
          GameButton(
            key: const Key('dialog-cancel'),
            label: 'Cancel',
            onPressed: () {},
          ),
          GameButton(
            key: const Key('dialog-proceed'),
            label: 'Proceed',
            isPrimary: true,
            onPressed: () {},
          ),
        ],
        child: const Text('Body'),
      ),
    );

    expect(find.byKey(const Key('dialog-cancel')), findsOneWidget);
    expect(find.byKey(const Key('dialog-proceed')), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.text('Proceed'), findsOneWidget);
  });

  testWidgets('renders a frame without actions', (tester) async {
    await pump(
      tester,
      const GameDialogFrame(
        title: 'Read-only',
        actions: [],
        child: Text('Body'),
      ),
    );

    expect(find.byType(GameButton), findsNothing);
  });

  testWidgets('builds a dialog on a small window', (tester) async {
    await pump(
      tester,
      GameDialogFrame(
        title: 'Confirm Action',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(40, (index) => Text('line $index')),
        ),
      ),
      size: const Size(400, 700),
    );

    expect(find.text('Confirm Action'), findsOneWidget);
    expect(find.text('line 39'), findsOneWidget);
  });
}
