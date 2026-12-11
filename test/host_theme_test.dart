import 'package:floor_plan_kit/floor_plan_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A host app whose buttons fill their width, as many form-heavy apps do.
final _wideButtons = ThemeData(
  filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52))),
  elevatedButtonTheme: ElevatedButtonThemeData(style: ElevatedButton.styleFrom(minimumSize: const Size.fromHeight(52))),
  outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52))),
);

PlanDocument _doc() => PlanDocument.fromJson({
  'version': 1,
  'floors': [
    {
      'id': 'f1',
      'name': 'Ground floor',
      'level': 0,
      'rooms': [
        {'id': 'living', 'name': 'Living', 'type': 'living', 'x': 0, 'y': 0, 'w': 16, 'h': 14},
      ],
      'openings': [
        {
          'id': 'o1',
          'type': 'inaccessible',
          'room': 'living',
          'side': 'n',
          'offset': 2,
          'width': 4,
          'reason': 'locked',
        },
      ],
    },
  ],
});

Future<PlanController> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = PlanController(document: _doc());
  await tester.pumpWidget(
    MaterialApp(
      theme: _wideButtons,
      home: Scaffold(body: PlanEditor(controller: controller)),
    ),
  );
  await tester.pump();
  return controller;
}

void main() {
  testWidgets('the room access sheet lays out under a full-width button theme', (tester) async {
    final controller = await _pump(tester);
    controller.select(const PlanSelection(PlanElement.room, 'living'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ActionChip, 'Not accessible'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Locked'));
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(controller.floor.room('living')!.access?.reason, 'locked');

    // Opened again it offers "Accessible" beside Save.
    await tester.tap(find.widgetWithText(ActionChip, 'Locked'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.widgetWithText(TextButton, 'Accessible'));
    await tester.pumpAndSettle();
    expect(controller.floor.room('living')!.access, isNull);
  });

  testWidgets('the inaccessible wall sheet lays out under a full-width button theme', (tester) async {
    final controller = await _pump(tester);
    controller.select(const PlanSelection(PlanElement.opening, 'o1'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ActionChip, 'Locked'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('rename and size dialogs lay out under a full-width button theme', (tester) async {
    final controller = await _pump(tester);
    controller.select(const PlanSelection(PlanElement.room, 'living'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Rename'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.enterText(find.byType(TextField), 'Family');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(controller.floor.room('living')!.name, 'Family');
    await tester.tap(find.byTooltip('Set the size'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
