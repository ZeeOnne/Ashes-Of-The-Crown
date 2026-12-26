import 'package:ashes_of_the_crown/core/theme/app_theme.dart';
import 'package:ashes_of_the_crown/features/game/presentation/widgets/game_button.dart';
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

  GameButton primaryButton({
    required String label,
    required VoidCallback onPressed,
    bool dense = false,
    IconData? icon,
  }) => GameButton(
    label: label,
    onPressed: onPressed,
    isPrimary: true,
    dense: dense,
    icon: icon,
  );

  GameButton secondaryButton({
    required String label,
    required VoidCallback onPressed,
    bool dense = false,
  }) => GameButton(
    label: label,
    onPressed: onPressed,
    isPrimary: false,
    dense: dense,
  );

  GameButton disabledButton({
    required String label,
    bool primary = false,
    bool dense = false,
  }) => GameButton(
    label: label,
    onPressed: null,
    isPrimary: primary,
    dense: dense,
  );

  testWidgets('renders an enabled primary button that reports its label to '
      'semantics and activates on tap', (tester) async {
    var pressed = false;
    await pump(
      tester,
      primaryButton(label: 'Raise Standard', onPressed: () => pressed = true),
    );

    expect(find.byType(FilledButton), findsOneWidget);
    expect(find.text('Raise Standard'), findsOneWidget);
    expect(find.bySemanticsLabel('Raise Standard'), findsOneWidget);

    await tester.tap(find.byType(FilledButton));
    expect(pressed, isTrue);
  });

  testWidgets('renders a primary button with an icon', (tester) async {
    await pump(
      tester,
      primaryButton(label: 'Inspect', onPressed: () {}, icon: Icons.search),
    );

    expect(find.byType(FilledButton), findsOneWidget);
    expect(find.byIcon(Icons.search), findsOneWidget);
  });

  testWidgets('renders an enabled secondary button', (tester) async {
    var pressed = false;
    await pump(
      tester,
      secondaryButton(label: 'Decline', onPressed: () => pressed = true),
    );

    expect(find.byType(OutlinedButton), findsOneWidget);
    expect(find.text('Decline'), findsOneWidget);
    expect(find.bySemanticsLabel('Decline'), findsOneWidget);

    await tester.tap(find.byType(OutlinedButton));
    expect(pressed, isTrue);
  });

  testWidgets('renders a disabled primary button that does not activate', (
    tester,
  ) async {
    var pressed = false;
    await pump(tester, disabledButton(label: 'Raise Standard', primary: true));

    expect(find.byType(FilledButton), findsOneWidget);
    expect(find.text('Raise Standard'), findsOneWidget);
    expect(find.bySemanticsLabel('Raise Standard'), findsOneWidget);

    await tester.tap(find.byType(FilledButton));
    expect(pressed, isFalse);
  });

  testWidgets('renders a disabled secondary button that does not activate', (
    tester,
  ) async {
    var pressed = false;
    await pump(tester, disabledButton(label: 'Decline', primary: false));

    expect(find.byType(OutlinedButton), findsOneWidget);
    expect(find.text('Decline'), findsOneWidget);
    expect(find.bySemanticsLabel('Decline'), findsOneWidget);

    await tester.tap(find.byType(OutlinedButton));
    expect(pressed, isFalse);
  });

  testWidgets('builds in dense mode for cards and dialogs', (tester) async {
    await pump(
      tester,
      primaryButton(label: 'OK', onPressed: () {}, dense: true),
      size: const Size(300, 200),
    );

    expect(find.byType(FilledButton), findsOneWidget);
    expect(find.text('OK'), findsOneWidget);
  });

  testWidgets('builds on a small window without overflowing', (tester) async {
    await pump(
      tester,
      Wrap(
        alignment: WrapAlignment.start,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          primaryButton(label: 'Long Primary Label', onPressed: () {}),
          secondaryButton(label: 'Long Secondary Label', onPressed: () {}),
        ],
      ),
      size: const Size(420, 120),
    );

    expect(find.byType(FilledButton), findsOneWidget);
    expect(find.byType(OutlinedButton), findsOneWidget);
  });
}
