import 'package:floor_plan_kit/floor_plan_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

PlanDocument _twoRooms() => PlanDocument.fromJson({
  'version': 1,
  'floors': [
    {
      'id': 'f1',
      'name': 'Ground floor',
      'level': 0,
      'rooms': [
        {'id': 'living', 'name': 'Living', 'type': 'living', 'x': 0, 'y': 0, 'w': 16, 'h': 14},
        {'id': 'kitchen', 'name': 'Kitchen', 'type': 'kitchen', 'x': 16, 'y': 0, 'w': 12, 'h': 14},
      ],
      'marks': [
        {'id': 'm1', 'kind': 'finding', 'type': 'growth', 'room': 'kitchen', 'x': 22, 'y': 7},
      ],
    },
  ],
});

Future<void> _pumpEditor(WidgetTester tester, PlanController controller, {ValueChanged<PlanMark>? onMarkPlaced}) async {
  tester.view.physicalSize = const Size(390, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: PlanEditor(controller: controller, onMarkPlaced: onMarkPlaced),
      ),
    ),
  );
  await tester.pump();
}

/// Where a plan point sits on screen, by the same fit the editor uses.
Offset _onScreen(WidgetTester tester, PlanController controller, Offset plan) {
  final canvas = find.byKey(const ValueKey('plan-canvas'));
  final box = tester.getRect(canvas);
  final viewport = PlanViewport.fit(PlanGeometry.bounds(controller.floor), box.size, maxScale: 22);
  return box.topLeft + viewport.toScreen(plan);
}

void main() {
  testWidgets('a palette room lands on an empty plan, selected', (tester) async {
    final controller = PlanController();
    await _pumpEditor(tester, controller);
    expect(find.textContaining('Tap a room below'), findsOneWidget);

    await tester.tap(find.widgetWithText(ActionChip, 'Bedroom'));
    await tester.pumpAndSettle();

    expect(controller.floor.rooms.single.name, 'Bedroom');
    expect(controller.selection, PlanSelection(PlanElement.room, controller.floor.rooms.single.id));
    expect(find.textContaining('Tap a room below'), findsNothing);
    expect(find.widgetWithText(ActionChip, 'Not accessible'), findsOneWidget);
  });

  testWidgets('tap selects a room, dragging it moves it, and undo puts it back', (tester) async {
    final controller = PlanController(document: _twoRooms())..snapToRooms = false;
    await _pumpEditor(tester, controller);
    final scale = PlanViewport.fit(
      PlanGeometry.bounds(controller.floor),
      tester.getSize(find.byKey(const ValueKey('plan-canvas'))),
      maxScale: 22,
    ).scale;

    // The selection bar shrinks the canvas, so look the point up after the tap.
    await tester.tapAt(_onScreen(tester, controller, const Offset(4, 10)));
    await tester.pumpAndSettle();
    expect(controller.selection, const PlanSelection(PlanElement.room, 'living'));

    final canvas = tester.getRect(find.byKey(const ValueKey('plan-canvas')));
    await tester.dragFrom(canvas.center - const Offset(60, 0), Offset(0, 4 * scale + 20));
    await tester.pumpAndSettle();

    // Whatever the canvas now looks like, the room went down and only down.
    final moved = controller.floor.room('living')!;
    expect(moved.x, 0);
    expect(moved.y, greaterThan(0));
    expect(controller.canUndo, isTrue);

    controller.undo();
    expect(controller.floor.room('living')!.y, 0);
    // One drag is one step of history.
    expect(controller.canUndo, isFalse);
  });

  testWidgets('dragging empty space pans without touching the plan', (tester) async {
    final controller = PlanController(document: _twoRooms());
    await _pumpEditor(tester, controller);
    final before = controller.document;

    final canvas = tester.getRect(find.byKey(const ValueKey('plan-canvas')));
    await tester.dragFrom(canvas.center, const Offset(40, 60));
    await tester.pumpAndSettle();

    expect(identical(controller.document, before), isTrue);
    expect(controller.canUndo, isFalse);
  });

  testWidgets('a mark tool drops one mark where tapped and hands it to the host', (tester) async {
    final controller = PlanController(document: _twoRooms());
    PlanMark? placed;
    await _pumpEditor(tester, controller, onMarkPlaced: (m) => placed = m);

    await tester.tap(find.text('Marks'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Elevated Moisture'));
    await tester.pumpAndSettle();
    expect(find.text('Tap the plan to place it'), findsOneWidget);

    await tester.tapAt(_onScreen(tester, controller, const Offset(5, 5)));
    await tester.pumpAndSettle();

    expect(placed, isNotNull);
    expect(placed!.type, 'moisture');
    expect(placed!.room, 'living');
    expect(controller.floor.marks.length, 2);
    // Back to selecting, so the next tap does not drop a second one.
    expect(controller.tool, isA<SelectTool>());
  });

  testWidgets('a door needs a wall: a tap in the middle of a room adds nothing', (tester) async {
    final controller = PlanController(document: _twoRooms());
    await _pumpEditor(tester, controller);

    await tester.tap(find.text('Walls'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Door'));
    await tester.pumpAndSettle();

    await tester.tapAt(_onScreen(tester, controller, const Offset(8, 7)));
    await tester.pump();
    expect(controller.floor.openings, isEmpty);
    expect(find.text('Tap closer to a wall.'), findsOneWidget);

    await tester.tapAt(_onScreen(tester, controller, const Offset(8, 14)));
    await tester.pumpAndSettle();
    final door = controller.floor.openings.single;
    expect(door.room, 'living');
    expect(door.side, PlanSide.s);
  });

  testWidgets('marking a room not accessible records the reason', (tester) async {
    final controller = PlanController(document: _twoRooms());
    await _pumpEditor(tester, controller);
    controller.select(const PlanSelection(PlanElement.room, 'kitchen'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(ActionChip, 'Not accessible'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Locked'));
    await tester.enterText(find.byType(TextField), 'Owner had no key');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    final access = controller.floor.room('kitchen')!.access!;
    expect(access.reason, 'locked');
    expect(access.note, 'Owner had no key');
  });

  testWidgets('suggested boxes stay drafts until confirmed', (tester) async {
    final controller = PlanController(document: _twoRooms());
    await _pumpEditor(tester, controller);

    await tester.tap(find.text('Removal'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ActionChip, 'Suggest boxes'));
    await tester.pumpAndSettle();

    expect(controller.floor.scopes, isNotEmpty);
    expect(controller.floor.scopes.every((s) => s.status == ScopeStatus.suggested), isTrue);
    expect(find.textContaining('to check'), findsOneWidget);

    final first = controller.floor.scopes.first;
    controller.select(PlanSelection(PlanElement.scope, first.id));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ActionChip, 'Confirm'));
    await tester.pumpAndSettle();
    expect(controller.floor.scopes.first.status, ScopeStatus.confirmed);
  });

  testWidgets('the viewer reports the room or mark that was tapped', (tester) async {
    tester.view.physicalSize = const Size(390, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final document = _twoRooms();
    PlanRoom? room;
    PlanMark? mark;
    Offset? held;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlanView(
            document: document,
            onRoomTap: (r) => room = r,
            onMarkTap: (m) => mark = m,
            onLongPress: (point, _) => held = point,
          ),
        ),
      ),
    );
    final box = tester.getRect(find.byType(PlanView));
    final viewport = PlanViewport.fit(PlanGeometry.bounds(document.floors.first), box.size);

    await tester.tapAt(box.topLeft + viewport.toScreen(const Offset(4, 4)));
    await tester.pump(const Duration(milliseconds: 400));
    expect(room?.id, 'living');

    await tester.tapAt(box.topLeft + viewport.toScreen(const Offset(22, 7)));
    await tester.pump(const Duration(milliseconds: 400));
    expect(mark?.id, 'm1');

    await tester.longPressAt(box.topLeft + viewport.toScreen(const Offset(20, 10)));
    await tester.pump();
    expect(held!.dx, closeTo(20, 0.2));
    expect(held!.dy, closeTo(10, 0.2));
  });
}
