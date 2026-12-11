import 'package:floor_plan_kit/floor_plan_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _room(String id, double x, Map<String, dynamic> extra) => {
  'id': id,
  'name': id,
  'type': 'living',
  'x': x,
  'y': 0,
  'w': 16,
  'h': 14,
  ...extra,
};

PlanDocument _doc(Map<String, dynamic> extra) => PlanDocument.fromJson({
  'version': 1,
  'front': {'floor': 'f1', 'room': 'a', 'side': 's'},
  'floors': [
    {
      'id': 'f1',
      'name': 'Ground floor',
      'level': 0,
      'rooms': [_room('a', 0, extra), _room('b', 16, {})],
      'openings': [
        {'id': 'o1', 'type': 'door', 'room': 'a', 'side': 's', 'offset': 2, 'width': 3},
        {'id': 'o2', 'type': 'window', 'room': 'a', 'side': 'e', 'offset': 2, 'width': 3},
      ],
      'fixtures': [
        {'id': 'x1', 'type': 'sink', 'room': 'a', 'x': 3, 'y': 3},
      ],
      'marks': [
        {'id': 'm1', 'kind': 'finding', 'type': 'growth', 'room': 'a', 'x': 5, 'y': 5},
      ],
    },
  ],
});

Future<void> _tap(WidgetTester tester, String tip) async {
  await tester.tap(find.byTooltip(tip));
  await tester.pumpAndSettle();
}

void main() {
  final variants = <String, Map<String, dynamic>>{
    'rect': {},
    'l': {
      'shape': 'l',
      'notch': {'corner': 'ne', 'w': 5, 'h': 4},
    },
    'round': {
      'round': {'nw': 2, 'ne': 2, 'se': 2, 'sw': 2},
    },
    'access': {
      'access': {'reason': 'locked', 'note': 'x'},
    },
    'unconfirmed': {'confirmed': false},
    'linked': {'room_id': 7, 'order': 1},
  };
  for (final entry in variants.entries) {
    for (final which in ['copy', 'original', 'both']) {
      testWidgets('${entry.key}: duplicate then delete $which', (tester) async {
        final controller = PlanController(document: _doc(entry.value));
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: PlanEditor(controller: controller)),
          ),
        );
        await tester.pump();
        controller.select(const PlanSelection(PlanElement.room, 'a'));
        await tester.pumpAndSettle();
        await _tap(tester, 'Duplicate');
        final copy = controller.selection!.id;
        if (which != 'copy') {
          controller.select(const PlanSelection(PlanElement.room, 'a'));
          await tester.pumpAndSettle();
        }
        await _tap(tester, 'Delete');
        if (which == 'both') {
          controller.select(PlanSelection(PlanElement.room, copy));
          await tester.pumpAndSettle();
          await _tap(tester, 'Delete');
        }
        controller.undo();
        await tester.pumpAndSettle();
        controller.redo();
        await tester.pumpAndSettle();
        for (final layer in ['Walls', 'Fixtures', 'Marks', 'Rooms']) {
          final f = find.text(layer);
          if (f.evaluate().isNotEmpty) {
            await tester.tap(f.first);
            await tester.pumpAndSettle();
          }
        }
        final json = controller.document.toJson();
        PlanDocument.fromJson(json);
      });
    }
  }

  testWidgets('move copy, triple duplicate, delete each, undo all', (tester) async {
    final controller = PlanController(document: _doc({}));
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PlanEditor(controller: controller)),
      ),
    );
    await tester.pump();
    final ids = <String>[];
    for (var i = 0; i < 3; i++) {
      controller.select(const PlanSelection(PlanElement.room, 'a'));
      await tester.pumpAndSettle();
      await _tap(tester, 'Duplicate');
      ids.add(controller.selection!.id);
      controller.beginGesture();
      controller.moveRoom(ids.last, const Offset(3, 20));
      controller.settleRoom(ids.last);
      controller.endGesture();
      await tester.pumpAndSettle();
    }
    for (final id in [...ids.reversed, 'a', 'b']) {
      controller.select(PlanSelection(PlanElement.room, id));
      await tester.pumpAndSettle();
      await _tap(tester, 'Delete');
    }
    expect(controller.floor.rooms, isEmpty);
    while (controller.canUndo) {
      controller.undo();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('hold to add a mark while a mark is selected', (tester) async {
    final controller = PlanController(document: _doc({}));
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PlanEditor(controller: controller)),
      ),
    );
    await tester.pump();
    controller.select(const PlanSelection(PlanElement.mark, 'm1'));
    await tester.pumpAndSettle();
    final canvas = tester.getRect(find.byKey(const ValueKey('plan-canvas')));
    final viewport = PlanViewport.fit(
      PlanGeometry.bounds(controller.floor, front: controller.document.front),
      canvas.size,
      maxScale: 22,
    );
    await tester.longPressAt(canvas.topLeft + viewport.toScreen(const Offset(25, 8)));
    await tester.pumpAndSettle();
    expect(find.text('Add a mark'), findsOneWidget);
  });
}
