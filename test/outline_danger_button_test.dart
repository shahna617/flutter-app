import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guardly_app/core/widgets/outline_danger_button.dart';

void main() {
  Widget wrap(Widget child) {
    return MaterialApp(
      home: Scaffold(
        body: Center(child: child),
      ),
    );
  }

  testWidgets('renders the label', (WidgetTester tester) async {
    await tester.pumpWidget(
      wrap(
        OutlineDangerButton(
          label: 'Reject',
          onPressed: () {},
        ),
      ),
    );

    expect(find.text('Reject'), findsOneWidget);
  });

  testWidgets('calls onPressed on tap', (WidgetTester tester) async {
    var tapped = false;
    await tester.pumpWidget(
      wrap(
        OutlineDangerButton(
          label: 'Reject',
          onPressed: () => tapped = true,
        ),
      ),
    );

    await tester.tap(find.text('Reject'));
    await tester.pump();

    expect(tapped, isTrue);
  });

  testWidgets('does not call onPressed when onPressed is null', (WidgetTester tester) async {
    await tester.pumpWidget(
      wrap(
        const OutlineDangerButton(
          label: 'Reject',
          onPressed: null,
        ),
      ),
    );

    final button = tester.widget<OutlinedButton>(find.byType(OutlinedButton));
    expect(button.onPressed, isNull);
  });

  testWidgets('shows progress indicator and ignores taps while loading', (WidgetTester tester) async {
    var tapped = false;
    await tester.pumpWidget(
      wrap(
        OutlineDangerButton(
          label: 'Reject',
          onPressed: () => tapped = true,
          loading: true,
        ),
      ),
    );

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Reject'), findsNothing);

    await tester.tap(find.byType(OutlineDangerButton));
    await tester.pump();

    expect(tapped, isFalse);
  });
}
