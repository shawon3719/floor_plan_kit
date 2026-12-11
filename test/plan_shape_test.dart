import 'dart:convert';
import 'dart:math' as math;

import 'package:floor_plan_kit/floor_plan_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

PlanController _withRoom(PlanRoom room, {List<PlanOpening> openings = const []}) => PlanController(
  document: PlanDocument(
    floors: [
      PlanFloor(id: 'f', name: 'F', rooms: [room], openings: openings),
    ],
  ),
);

const _rect = PlanRoom(id: 'r', name: 'Room', x: 0, y: 0, w: 10, h: 8);

const _l = PlanRoom(
  id: 'r',
  name: 'Kitchen',
  x: 0,
  y: 0,
  w: 12,
  h: 12,
  shape: RoomShape.l,
  notch: RoomNotch(corner: NotchCorner.ne, w: 4, h: 4),
);

void main() {
  group('a room drawn by its corners', () {
    test('round-trips through JSON, relative to its box, clockwise', () {
      // A trapezoid given counter-clockwise, in plan feet.
      final room = PlanRoom.polygon(
        id: 'p',
        name: 'Bay',
        corners: const [Offset(2, 3), Offset(2, 11), Offset(12, 11), Offset(10, 3)],
        bulges: const [0, 0, 1.5, 0],
      )!;
      expect(room.shape, RoomShape.poly);
      expect((room.x, room.y, room.w, room.h), (2.0, 3.0, 10.0, 8.0));
      // Clockwise now: the bulge moved to the same wall walked the other way.
      expect(room.points, const [Offset(8, 0), Offset(10, 8), Offset(0, 8), Offset(0, 0)]);
      expect(room.bulges, const [1.5, 0, 0, 0]);

      final json = jsonDecode(jsonEncode(room.toJson())) as Map<String, dynamic>;
      expect(json['shape'], 'poly');
      expect(json['points'], [
        [8, 0],
        [10, 8],
        [0, 8],
        [0, 0],
      ]);
      expect(json['round'], isNull);
      expect(PlanRoom.fromJson(json), room);
    });

    test('old rectangles, Ls and rounded rooms read and write exactly as before', () {
      final rounded = {
        'id': 'k',
        'name': 'Kitchen',
        'type': 'kitchen',
        'x': 16,
        'y': 0,
        'w': 12,
        'h': 12,
        'shape': 'l',
        'notch': {'corner': 'ne', 'w': 4, 'h': 4},
        'room_id': null,
        'order': 2,
        'confirmed': true,
        'access': null,
        'round': {'nw': 2, 'ne': 0, 'se': 0, 'sw': 0},
      };
      final room = PlanRoom.fromJson(rounded);
      expect(room.toJson(), rounded);
      expect(room.toJson().containsKey('points'), isFalse);
      expect(room.isPolygon, isFalse);
    });

    test('area counts the curve of a bowed wall', () {
      final square = PlanRoom.polygon(
        id: 'p',
        name: 'P',
        corners: const [Offset(0, 0), Offset(10, 0), Offset(10, 10), Offset(0, 10)],
      )!;
      expect(square.area, closeTo(100, 1e-9));
      // A half circle on the east wall adds pi * 5^2 / 2.
      final bay = PlanRoom.polygon(id: 'p', name: 'P', corners: square.points, bulges: const [0, 5, 0, 0])!;
      expect(bay.area, closeTo(100 + math.pi * 12.5, 1e-6));
      // Bowed in, it takes the same away.
      final cove = PlanRoom.polygon(id: 'p', name: 'P', corners: square.points, bulges: const [0, -5, 0, 0])!;
      expect(cove.area, closeTo(100 - math.pi * 12.5, 1e-6));
      // The curve is inside the outline and counts for the box around it.
      expect(PlanGeometry.contains(bay, const Offset(14, 5)), isTrue);
      expect(PlanGeometry.contains(cove, const Offset(9, 5)), isFalse);
      expect(PlanGeometry.outlineBounds(bay).right, closeTo(15, 0.01));
    });

    test('a bulge is never more than a half circle, and junk corners give no room', () {
      final room = PlanRoom.polygon(
        id: 'p',
        name: 'P',
        corners: const [Offset(0, 0), Offset(10, 0), Offset(10, 10), Offset(0, 10)],
        bulges: const [40, 0, 0, 0],
      )!;
      expect(room.bulges.first, 5);
      expect(PlanRoom.polygon(id: 'p', name: 'P', corners: const [Offset(0, 0), Offset(4, 4)]), isNull);
      expect(PlanRoom.polygon(id: 'p', name: 'P', corners: const [Offset(0, 0), Offset(4, 4), Offset(8, 8)]), isNull);
      // A poly with no usable points falls back to its box.
      final fallback = PlanRoom.fromJson({'id': 'z', 'shape': 'poly', 'points': [], 'x': 1, 'y': 2, 'w': 5, 'h': 6});
      expect(fallback.shape, RoomShape.rect);
      expect((fallback.x, fallback.w), (1.0, 5.0));
    });
  });

  group('reshaping', () {
    test('an L has its handles on its six real corners', () {
      final corners = PlanGeometry.polygon(_l);
      expect(corners, hasLength(6));
      expect(corners, isNot(contains(const Offset(12, 0)))); // the cut-out corner
      const viewport = PlanViewport(scale: 20);
      const floor = PlanFloor(id: 'f', name: 'F', rooms: [_l]);
      const selection = PlanSelection(PlanElement.room, 'r');
      final hit = hitTestPlan(floor, viewport, viewport.toScreen(const Offset(8, 4)), selection: selection);
      expect(hit.corner, 2); // the inside corner of the notch
      final empty = hitTestPlan(floor, viewport, viewport.toScreen(const Offset(12, 0)), selection: selection);
      expect(empty.corner, isNull);
      final middle = hitTestPlan(floor, viewport, viewport.toScreen(const Offset(6, 12)), selection: selection);
      expect(middle.wall, 4); // the south wall, from (12,12) to (0,12)
    });

    test('dragging a corner of a rectangle keeps it square and resizes it', () {
      final c = _withRoom(_rect);
      final index = c.moveRoomCorner('r', 2, const Offset(13.2, 9.9));
      expect(index, 2);
      final r = c.floor.room('r')!;
      expect(r.shape, RoomShape.rect);
      expect((r.x, r.y, r.w, r.h), (0.0, 0.0, 13.0, 10.0));
    });

    test('dragging the inside corner of an L changes its notch', () {
      final c = _withRoom(_l);
      c.moveRoomCorner('r', 2, const Offset(6, 5));
      final r = c.floor.room('r')!;
      expect(r.shape, RoomShape.l);
      expect(r.notch, const RoomNotch(corner: NotchCorner.ne, w: 6, h: 5));
      expect(r.area, 144 - 30);
    });

    test('with square walls off a corner moves alone; the doors stay on their walls', () {
      final c = _withRoom(
        _rect,
        openings: const [
          PlanOpening(id: 'd', type: OpeningType.door, room: 'r', side: PlanSide.s, offset: 2, width: 3),
        ],
      )..keepSquare = false;
      c.moveRoomCorner('r', 1, const Offset(8, -2));
      final r = c.floor.room('r')!;
      expect(r.shape, RoomShape.poly);
      expect(PlanGeometry.polygon(r), const [Offset(0, 0), Offset(8, -2), Offset(10, 8), Offset(0, 8)]);
      final door = c.floor.openings.single;
      expect(door.edge, 2); // the south wall, walked from east to west
      expect(door.side, PlanSide.s);
      // Same place as before: 2 to 5 ft from the west end.
      final (a, b) = PlanGeometry.openingSegment(door, c.floor)!;
      expect(a.dx, closeTo(5, 0.01));
      expect(b.dx, closeTo(2, 0.01));
      expect(a.dy, closeTo(8, 0.01));
      // The area is the trapezoid-ish outline's.
      expect(r.area, closeTo(82, 0.01));
      c.undo();
      expect(c.floor.room('r'), _rect);
    });

    test('dragging a wall moves it sideways: a rectangle stays one', () {
      final c = _withRoom(_rect);
      c.moveRoomWall('r', 1, const Offset(14.1, 3));
      final r = c.floor.room('r')!;
      expect(r.shape, RoomShape.rect);
      expect(r.w, 14);
      expect(r.h, 8);
    });

    test('bending a wall makes a curve; dragging it back straightens it', () {
      final c = _withRoom(_rect);
      final wall = c.bendRoomWall('r', 0, const Offset(5, -2));
      final r = c.floor.room('r')!;
      expect(r.shape, RoomShape.poly);
      expect(r.bulge(wall), 2);
      expect(r.area, greaterThan(80));
      expect(PlanGeometry.wallMiddle(r, wall).dy, closeTo(-2, 1e-6));
      c.bendRoomWall('r', wall, const Offset(5, 0.1));
      expect(c.floor.room('r')!.bulges, isEmpty);
    });

    test('a rounded room keeps its other rounded corners when one is dragged free', () {
      final c = _withRoom(_rect.copyWith(corners: const RoomCorners(nw: 2, se: 2)))..keepSquare = false;
      final index = c.moveRoomCorner('r', 1, const Offset(11, -1));
      final r = c.floor.room('r')!;
      expect(r.shape, RoomShape.poly);
      // nw and se each became a short curved wall: 6 corners.
      expect(r.points, hasLength(6));
      expect(index, 2);
      expect(PlanGeometry.polygon(r)[index], const Offset(11, -1));
      expect(r.bulges.where((b) => b > 0), hasLength(2));
      // The next step of the drag moves the same corner.
      c.moveRoomCorner('r', index, const Offset(12, -1));
      expect(PlanGeometry.polygon(c.floor.room('r')!)[index], const Offset(12, -1));
    });

    test('a corner can be added in the middle of a wall and taken away again', () {
      final c = _withRoom(_rect);
      final added = c.addRoomCorner('r', 0);
      expect(added, 1);
      var r = c.floor.room('r')!;
      expect(r.points, hasLength(5));
      expect(PlanGeometry.polygon(r)[1], const Offset(5, 0));
      c.moveRoomCorner('r', 1, const Offset(5, -3));
      r = c.floor.room('r')!;
      expect(r.area, closeTo(80 + 15, 1e-6));
      expect(c.removeRoomCorner('r', 1), isTrue);
      expect(c.floor.room('r')!.area, closeTo(80, 1e-6));
      // A triangle is the least a room can be.
      final tri = _withRoom(
        PlanRoom.polygon(id: 'r', name: 'T', corners: const [Offset(0, 0), Offset(6, 0), Offset(0, 6)])!,
      );
      expect(tri.removeRoomCorner('r', 0), isFalse);
    });

    test('a corner cannot be dragged across the room', () {
      final c = _withRoom(_rect)..keepSquare = false;
      c.moveRoomCorner('r', 0, const Offset(20, 20));
      expect(c.floor.room('r'), _rect);
    });

    test('a door goes on a wall of a room drawn by its corners, and slides along it', () {
      final room = PlanRoom.polygon(
        id: 'r',
        name: 'P',
        corners: const [Offset(0, 0), Offset(10, 0), Offset(14, 8), Offset(0, 8)],
      )!;
      final c = _withRoom(room);
      final door = c.addOpening(OpeningType.door, const Offset(12, 4))!;
      expect(door.edge, 1);
      expect(door.side, PlanSide.e);
      final (a, b) = PlanGeometry.openingSegment(door, c.floor)!;
      expect((a.dx - 10) * 8 - (a.dy) * 4, closeTo(0, 1e-6)); // on the slanted wall
      expect((b - a).distance, closeTo(3, 1e-6));
      c.slideOpening(door.id, const Offset(10.5, 1));
      expect(c.floor.openings.single.offset, 0);
      // It points into the room for its swing.
      final inward = PlanGeometry.openingInward(c.floor.openings.single, c.floor);
      expect(inward.dx, lessThan(0));
    });

    test('turning a room turns its corners and curves with it', () {
      final room = PlanRoom.polygon(
        id: 'r',
        name: 'P',
        corners: const [Offset(0, 0), Offset(10, 0), Offset(10, 4), Offset(0, 4)],
        bulges: const [0, 0, 1, 0],
      )!;
      final c = _withRoom(room);
      c.rotateRoom('r');
      final turned = c.floor.room('r')!;
      expect((turned.w, turned.h), (4.0, 10.0));
      expect(turned.area, closeTo(room.area, 1e-6));
      expect(turned.bulges, room.bulges);
    });
  });

  group('the editor', () {
    Future<void> pump(WidgetTester tester, PlanController controller) async {
      tester.view.physicalSize = const Size(390, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PlanEditor(controller: controller)),
        ),
      );
      await tester.pump();
    }

    Offset onScreen(WidgetTester tester, PlanController controller, Offset plan) {
      final box = tester.getRect(find.byKey(const ValueKey('plan-canvas')));
      final viewport = PlanViewport.fit(PlanGeometry.bounds(controller.floor), box.size, maxScale: 22);
      return box.topLeft + viewport.toScreen(plan);
    }

    testWidgets('dragging a corner handle of an L moves that corner', (tester) async {
      final controller = _withRoom(_l)..snapToRooms = false;
      await pump(tester, controller);
      controller.select(const PlanSelection(PlanElement.room, 'r'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('plan-shape-hint')), findsOneWidget);

      final from = onScreen(tester, controller, const Offset(8, 4));
      final to = onScreen(tester, controller, const Offset(6, 6));
      final gesture = await tester.startGesture(from);
      for (var i = 1; i <= 8; i++) {
        await gesture.moveTo(Offset.lerp(from, to, i / 8)!);
        await tester.pump();
      }
      await gesture.up();
      await tester.pumpAndSettle();
      final r = controller.floor.room('r')!;
      expect(r.shape, RoomShape.l, reason: '${r.toJson()}');
      // Wherever the finger lifted, to the half foot.
      expect(r.notch!.corner, NotchCorner.ne);
      expect(r.notch!.w, 6);
      expect(r.notch!.h, 6);
      // One drag, one step of history.
      controller.undo();
      expect(controller.floor.room('r'), _l);
      expect(controller.canUndo, isFalse);
    });

    testWidgets("holding a wall's middle dot adds a corner; holding a corner removes it", (tester) async {
      final controller = _withRoom(_rect);
      await pump(tester, controller);
      controller.select(const PlanSelection(PlanElement.room, 'r'));
      await tester.pumpAndSettle();

      await tester.longPressAt(onScreen(tester, controller, const Offset(5, 8)));
      await tester.pumpAndSettle();
      final r = controller.floor.room('r')!;
      expect(r.shape, RoomShape.poly);
      expect(r.points, hasLength(5));
      expect(find.byType(BottomSheet), findsNothing);

      await tester.longPressAt(onScreen(tester, controller, const Offset(5, 8)));
      await tester.pumpAndSettle();
      expect(controller.floor.room('r')!.points, hasLength(4));
    });

    testWidgets('in curve mode dragging a wall dot bends the wall', (tester) async {
      final controller = _withRoom(_rect);
      await pump(tester, controller);
      controller.select(const PlanSelection(PlanElement.room, 'r'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('plan-curve-walls')));
      await tester.tap(find.byKey(const ValueKey('plan-curve-walls')));
      await tester.pumpAndSettle();
      expect(find.textContaining('curve it'), findsOneWidget);

      final from = onScreen(tester, controller, const Offset(10, 4));
      final to = onScreen(tester, controller, const Offset(12, 4));
      final gesture = await tester.startGesture(from);
      for (var i = 1; i <= 6; i++) {
        await gesture.moveTo(Offset.lerp(from, to, i / 6)!);
        await tester.pump();
      }
      await gesture.up();
      await tester.pumpAndSettle();
      final r = controller.floor.room('r')!;
      expect(r.shape, RoomShape.poly, reason: '${r.toJson()}');
      expect(r.bulge(1), closeTo(2, 0.11), reason: '${r.toJson()}');
      expect(find.byTooltip('Straighten walls'), findsOneWidget);
    });
  });
}
