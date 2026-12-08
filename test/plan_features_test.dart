import 'package:floor_plan_kit/floor_plan_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

PlanController _home() => PlanController(
  document: PlanDocument.fromJson({
    'front': {'floor': 'f1', 'room': 'bath', 'side': 'w'},
    'floors': [
      {
        'id': 'f1',
        'name': 'Ground floor',
        'rooms': [
          {'id': 'bath', 'name': 'Bath', 'type': 'bathroom', 'x': 0, 'y': 0, 'w': 8, 'h': 6, 'room_id': 41},
          {'id': 'hall', 'name': 'Hall', 'type': 'hall', 'x': 8, 'y': 0, 'w': 12, 'h': 4},
        ],
        'openings': [
          {'id': 'o1', 'type': 'door', 'room': 'bath', 'side': 'e', 'offset': 1, 'width': 2.5},
        ],
        'fixtures': [
          {'id': 'x1', 'type': 'tub', 'room': 'bath', 'x': 3, 'y': 4.5},
        ],
        'marks': [
          {'id': 'm1', 'kind': 'finding', 'type': 'growth', 'room': 'bath', 'x': 1, 'y': 1},
        ],
        'scopes': [
          {'id': 's1', 'type': 'removal', 'room': 'bath', 'x': 0, 'y': 0, 'w': 2, 'h': 2, 'status': 'confirmed'},
        ],
      },
    ],
  }),
);

void main() {
  group('units', () {
    test('feet are shown to the half foot, metres to a tenth', () {
      expect(PlanUnit.feet.length(12), '12 ft');
      expect(PlanUnit.feet.length(11.4), '11.5 ft');
      expect(PlanUnit.metres.length(12), '3.7 m');
      expect(PlanUnit.metres.length(9.84252), '3 m');
      expect(PlanUnit.feet.area(132.4), '132 sq ft');
      expect(PlanUnit.metres.area(132), '12.3 m²');
      expect(PlanUnit.metres.area(2000), '186 m²');
    });

    test('what is typed in metres comes back in feet', () {
      expect(PlanUnit.metres.toFeet(3), closeTo(9.8425, 0.0001));
      expect(PlanUnit.metres.fromFeet(PlanUnit.metres.toFeet(4.2)), closeTo(4.2, 1e-9));
      expect(PlanUnit.feet.toFeet(7), 7);
    });
  });

  group('exact size', () {
    test('sets the size and keeps the top left corner', () {
      final c = _home()..setRoomSize('bath', w: 9.25, h: 7);
      final room = c.floor.room('bath')!;
      expect([room.x, room.y, room.w, room.h], [0, 0, 9.25, 7]);
      c.undo();
      expect(c.floor.room('bath')!.w, 8);
    });

    test('never goes under the smallest room and keeps an L valid', () {
      final c = PlanController();
      final ell = c.addRoom(c.catalog.rooms.firstWhere((r) => r.lShaped));
      c.setRoomSize(ell.id, w: 0.5, h: 3);
      final room = c.floor.room(ell.id)!;
      expect(room.w, 2);
      expect(room.notch!.w, lessThan(room.w));
      expect(room.notch!.h, lessThan(room.h));
    });
  });

  group('duplicate', () {
    test('a room is copied beside itself with its door and fixtures, not its findings', () {
      final c = _home();
      final copy = c.duplicateRoom('bath')!;
      final f = c.floor;

      expect(copy.name, 'Bath 2');
      expect([copy.x, copy.y, copy.w, copy.h], [8, 0, 8, 6]);
      expect(copy.roomId, isNull, reason: 'the link is to one real room');
      expect(c.selection, PlanSelection(PlanElement.room, copy.id));
      expect(f.openings.where((o) => o.room == copy.id).map((o) => o.type), [OpeningType.door]);
      final tub = f.fixtures.singleWhere((x) => x.room == copy.id);
      expect([tub.x, tub.y], [11, 4.5]);
      expect(f.marks, hasLength(1));
      expect(f.scopes, hasLength(1));
      expect({for (final o in f.openings) o.id}, hasLength(2));
    });

    test('a floor is copied above with fresh ids and nothing that was found', () {
      final c = _home();
      final id = c.duplicateFloor()!;
      final copy = c.document.floor(id)!;
      final first = c.document.floor('f1')!;

      expect(c.floorId, id);
      expect(copy.level, 1);
      expect(copy.name, 'Second floor');
      expect(copy.rooms.map((r) => r.name), ['Bath', 'Hall']);
      expect(copy.rooms.map((r) => r.id).toSet().intersection(first.rooms.map((r) => r.id).toSet()), isEmpty);
      expect(copy.rooms.every((r) => r.roomId == null), isTrue);
      expect(copy.openings.single.room, copy.rooms.first.id);
      expect(copy.fixtures.single.room, copy.rooms.first.id);
      expect(copy.marks, isEmpty);
      expect(copy.scopes, isEmpty);
      // One undo takes the whole floor away again.
      c.undo();
      expect(c.document.floors, hasLength(1));
    });
  });

  test('fitting leaves room for the FRONT marker outside its wall', () {
    final c = _home();
    final plain = PlanGeometry.bounds(c.floor);
    final withFront = PlanGeometry.bounds(c.floor, front: c.document.front);
    expect(plain.left, 0);
    expect(withFront.left, -3);
    expect(withFront.right, plain.right);
  });

  testWidgets('a room size can be typed, in metres when the plan is shown in metres', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = _home();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlanEditor(
            controller: c,
            style: const PlanStyle(showGrid: true, unit: PlanUnit.metres),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    c.select(const PlanSelection(PlanElement.room, 'bath'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byTooltip('Set the size'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Set the size'));
    await tester.pumpAndSettle();
    expect(find.text('Bath: set the size'), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const ValueKey('plan-size-width'))).controller!.text, '2.4');

    await tester.enterText(find.byKey(const ValueKey('plan-size-width')), '3');
    await tester.enterText(find.byKey(const ValueKey('plan-size-length')), '2,5');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final room = c.floor.room('bath')!;
    expect(room.w, closeTo(9.8425, 0.001));
    expect(room.h, closeTo(8.2021, 0.001));
  });

  testWidgets('duplicate and copy floor are offered in the editor', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = _home();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PlanEditor(controller: c)),
      ),
    );
    await tester.pumpAndSettle();
    c.select(const PlanSelection(PlanElement.room, 'hall'));
    await tester.pumpAndSettle();

    await tester.dragUntilVisible(
      find.byTooltip('Duplicate'),
      find.byKey(const ValueKey('plan-selection-actions')),
      const Offset(-120, 0),
    );
    await tester.tap(find.byTooltip('Duplicate'));
    await tester.pumpAndSettle();
    expect(c.floor.rooms.map((r) => r.name), contains('Hall 2'));

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy this floor to a new floor'));
    await tester.pumpAndSettle();
    expect(c.document.floors, hasLength(2));
    expect(c.floor.rooms, hasLength(3));
  });
}
