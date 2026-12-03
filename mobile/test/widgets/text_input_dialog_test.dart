import 'package:flutter_test/flutter_test.dart';
import 'package:localcart/core/widgets/text_input_dialog.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<String?> Function() harness(WidgetTester tester, TextInputDialog dialog) {
    String? result;
    var closed = false;
    return () async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showDialog<String>(context: context, builder: (_) => dialog);
                closed = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return closed ? result : null;
    };
  }

  testWidgets('returns the trimmed value and survives the close animation', (tester) async {
    String? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showDialog<String>(
                context: context,
                builder: (_) => const TextInputDialog(title: 'Prep time', confirmLabel: 'Save'),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '  20 ');
    await tester.tap(find.text('Save'));
    // Runs the whole exit animation; a controller disposed too early throws here.
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(result, '20');
    expect(find.byType(TextInputDialog), findsNothing);
  });

  testWidgets('shows the validation error and stays open', (tester) async {
    final open = harness(
      tester,
      TextInputDialog(
        title: 'Radius',
        confirmLabel: 'Save',
        validate: (v) => (num.tryParse(v) ?? 0) > 30 ? 'Too far' : null,
      ),
    );
    await open();
    await tester.enterText(find.byType(TextField), '45');
    await tester.tap(find.text('Save'));
    await tester.pump();

    expect(find.text('Too far'), findsOneWidget);
    expect(find.byType(TextInputDialog), findsOneWidget);
  });

  testWidgets('a suggestion chip fills the field', (tester) async {
    final open = harness(
      tester,
      const TextInputDialog(title: 'Reject?', confirmLabel: 'Reject', suggestions: ['Item out of stock']),
    );
    await open();
    await tester.tap(find.text('Item out of stock'));
    await tester.pump();

    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'Item out of stock');
  });
}
