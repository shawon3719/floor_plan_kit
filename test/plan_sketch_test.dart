import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:floor_plan_kit/floor_plan_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A wobbly hand-drawn line through [corners], closed back to the start.
List<Offset> _scribble(List<Offset> corners, {double wobble = 0.25, int seed = 7}) {
  final random = math.Random(seed);
  final points = <Offset>[];
  for (var i = 0; i < corners.length; i++) {
    final a = corners[i], b = corners[(i + 1) % corners.length];
    final steps = math.max(4, ((b - a).distance * 2).round());
    for (var s = 0; s < steps; s++) {
      final p = Offset.lerp(a, b, s / steps)!;
      points.add(p + Offset((random.nextDouble() - 0.5) * 2 * wobble, (random.nextDouble() - 0.5) * 2 * wobble));
    }
  }
  return points..add(points.first);
}

void main() {
  group('a hand-drawn outline', () {
    test('a wobbly box becomes a rectangle on the grid', () {
      final sketch = PlanSketch.recognize(
        _scribble(const [Offset(2.1, 3.2), Offset(14.2, 2.9), Offset(13.8, 13.1), Offset(1.9, 12.8)]),
      )!;
      expect(sketch.notch, isNull);
      expect(sketch.box.left, closeTo(2, 0.5));
      expect(sketch.box.top, closeTo(3, 0.5));
      expect(sketch.box.width, closeTo(12, 1));
      expect(sketch.box.height, closeTo(10, 1));
      // On the half-foot grid.
      expect(sketch.box.left * 2, sketch.box.left * 2 ~/ 1);
      expect(sketch.box.width * 2, sketch.box.width * 2 ~/ 1);
    });

    test('an outline with one corner cut away becomes an L, whichever corner it is', () {
      // 16 x 12 with a 6 x 5 bite out of each corner in turn.
      final shapes = {
        NotchCorner.ne: const [
          Offset(0, 0),
          Offset(10, 0),
          Offset(10, 5),
          Offset(16, 5),
          Offset(16, 12),
          Offset(0, 12),
        ],
        NotchCorner.nw: const [Offset(6, 0), Offset(16, 0), Offset(16, 12), Offset(0, 12), Offset(0, 5), Offset(6, 5)],
        NotchCorner.se: const [
          Offset(0, 0),
          Offset(16, 0),
          Offset(16, 7),
          Offset(10, 7),
          Offset(10, 12),
          Offset(0, 12),
        ],
        NotchCorner.sw: const [Offset(0, 0), Offset(16, 0), Offset(16, 12), Offset(6, 12), Offset(6, 7), Offset(0, 7)],
      };
      for (final entry in shapes.entries) {
        final sketch = PlanSketch.recognize(_scribble(entry.value))!;
        expect(sketch.notch, isNotNull, reason: '${entry.key}');
        expect(sketch.notch!.corner, entry.key);
        expect(sketch.notch!.w, closeTo(6, 1), reason: '${entry.key} width');
        expect(sketch.notch!.h, closeTo(5, 1), reason: '${entry.key} height');
        expect(sketch.box.width, closeTo(16, 1));
        expect(sketch.box.height, closeTo(12, 1));
      }
    });

    test('a quick diagonal drag is a rectangle, not an L', () {
      final sketch = PlanSketch.recognize([for (var i = 0; i <= 20; i++) Offset(1 + i * 0.5, 2 + i * 0.4)])!;
      expect(sketch.notch, isNull);
      expect(sketch.box, const Rect.fromLTRB(1, 2, 11, 10));
    });

    test('a careless box with rounded-off corners stays a rectangle', () {
      // An oval-ish stroke: corners are never reached, but none stands out.
      final points = [
        for (var i = 0; i <= 60; i++)
          Offset(8 + 7 * math.cos(i / 60 * 2 * math.pi), 6 + 5 * math.sin(i / 60 * 2 * math.pi)),
      ];
      final sketch = PlanSketch.recognize(points)!;
      expect(sketch.notch, isNull);
      expect(sketch.box.width, closeTo(14, 0.5));
    });

    test('a dot or a scratch is nothing', () {
      expect(PlanSketch.recognize(const [Offset(3, 3)]), isNull);
      expect(PlanSketch.recognize(const [Offset(3, 3), Offset(3.4, 3.6), Offset(3.8, 3.1)]), isNull);
    });

    test('the controller adds the room, snapped to its neighbour and selected', () {
      final controller = PlanController();
      controller.addRoom(controller.catalog.roomPreset('living')!, at: const Offset(8, 7));
      final living = controller.floor.rooms.single;
      // Drawn a little off the living room's right wall.
      final room = controller.addSketchedRoom(
        _scribble([
          Offset(living.right + 0.6, living.y + 0.3),
          Offset(living.right + 10.4, living.y + 0.2),
          Offset(living.right + 10.5, living.y + 9.8),
          Offset(living.right + 0.5, living.y + 10.1),
        ]),
      )!;
      expect(room.x, living.right);
      expect(room.y, living.y);
      expect(room.name, 'Room');
      expect(controller.selection, PlanSelection(PlanElement.room, room.id));

      controller.setRoomKind(room.id, controller.catalog.roomPreset('kitchen')!);
      expect(controller.floor.room(room.id)!.name, 'Kitchen');
      expect(controller.floor.room(room.id)!.type, 'kitchen');
      expect(controller.floor.room(room.id)!.w, room.w);
    });
  });

  group('rounded corners', () {
    const room = PlanRoom(id: 'r', name: 'Bay', x: 0, y: 0, w: 12, h: 10, corners: RoomCorners(ne: 3));

    test('survive JSON and are left out when square', () {
      final back = PlanRoom.fromJson(room.toJson());
      expect(back, room);
      expect(back.corners.ne, 3);
      const square = PlanRoom(id: 's', name: 'Box', x: 0, y: 0, w: 4, h: 4);
      expect(square.toJson()['round'], isNull);
      expect(PlanRoom.fromJson(square.toJson()).corners, RoomCorners.square);
    });

    test('the outline cuts the corner and the area shrinks to match', () {
      final outline = PlanGeometry.outline(room);
      expect(outline.contains(const Offset(11.8, 0.2)), isFalse);
      expect(outline.contains(const Offset(10.5, 1.5)), isTrue);
      expect(outline.contains(const Offset(0.2, 0.2)), isTrue);
      expect(room.area, closeTo(120 - (1 - math.pi / 4) * 9, 0.01));
    });

    test('a radius never passes half the shorter side, and an L keeps its notch square', () {
      const tiny = PlanRoom(id: 't', name: 'Nook', x: 0, y: 0, w: 4, h: 3, corners: RoomCorners(nw: 9));
      expect(tiny.cornerRadius(NotchCorner.nw), 1.5);
      const ell = PlanRoom(
        id: 'l',
        name: 'L',
        x: 0,
        y: 0,
        w: 10,
        h: 10,
        shape: RoomShape.l,
        notch: RoomNotch(corner: NotchCorner.ne, w: 4, h: 4),
        corners: RoomCorners(ne: 2, sw: 2),
      );
      expect(ell.cornerRadius(NotchCorner.ne), 0);
      expect(ell.cornerRadius(NotchCorner.sw), 2);
    });

    test('turn with the room', () {
      final controller = PlanController(
        document: PlanDocument.fromJson({
          'floors': [
            {
              'id': 'f1',
              'name': 'G',
              'rooms': [room.toJson()],
            },
          ],
        }),
      );
      controller.rotateRoom('r');
      final turned = controller.floor.room('r')!;
      expect(turned.corners, const RoomCorners(se: 3));
      expect(turned.w, 10);
      expect(turned.h, 12);
    });
  });

  group('a picture under the plan', () {
    PlanController imported() => PlanController(
      document: PlanDocument.fromJson({
        'floors': [
          {
            'id': 'f1',
            'name': 'Main floor',
            'backdrop': {'report_id': 44, 'x': 0, 'y': 0, 'w': 50, 'h': 40},
            'rooms': [
              {'id': 'g', 'name': 'Garage', 'x': 10, 'y': 20, 'w': 20, 'h': 16, 'confirmed': false},
            ],
            'marks': [
              {'id': 'm', 'kind': 'finding', 'type': 'growth', 'room': 'g', 'x': 20, 'y': 28},
            ],
          },
        ],
      }),
    );

    test('survives JSON and widens the bounds', () {
      final controller = imported();
      final floor = PlanFloor.fromJson(controller.floor.toJson());
      expect(floor.backdrop, const PlanBackdrop(reportId: 44, w: 50, h: 40));
      expect(PlanGeometry.bounds(floor), const Rect.fromLTWH(0, 0, 50, 40));
    });

    test('setting the scale stretches the picture and everything on it together', () {
      final controller = imported();
      // A wall drawn 20 ft long is really 25 ft.
      controller.scaleFloor(25 / 20);
      final floor = controller.floor;
      expect(floor.backdrop!.w, 62.5);
      expect(floor.backdrop!.h, 50);
      expect(floor.room('g')!.x, 12.5);
      expect(floor.room('g')!.w, 25);
      expect(floor.marks.single.x, 25);
      controller.undo();
      expect(controller.floor.backdrop!.w, 50);
    });

    test('an imported floor fills a blank plan and is added beside a drawn one', () {
      final draft = imported().floor;

      final blank = PlanController();
      final first = blank.addImportedFloor(draft, frontRoom: 'g', frontSide: PlanSide.s);
      expect(blank.document.floors.length, 1);
      expect(first, blank.floorId);
      expect(blank.floor.rooms.single.confirmed, isFalse);
      expect(blank.floor.backdrop!.reportId, 44);
      expect(blank.document.front!.room, 'g');
      expect(blank.unconfirmedRooms, 1);

      final drawn = PlanController();
      drawn.addRoom(drawn.catalog.roomPreset('living')!);
      final second = drawn.addImportedFloor(draft);
      expect(drawn.document.floors.length, 2);
      expect(drawn.floorId, second);
      expect(drawn.floor.name, 'Main floor');
      expect(drawn.document.floors.first.rooms.single.name, 'Living');
    });

    testWidgets('exports a floor as a PNG shaped like the plan', (tester) async {
      final controller = imported();
      final bytes = await tester.runAsync(
        () => PlanExport.toPng(controller.document, 'f1', width: 400, title: 'Main floor'),
      );
      expect(bytes!.sublist(1, 4), [0x50, 0x4E, 0x47]); // PNG
      final image = await tester.runAsync(() async {
        final codec = await ui.instantiateImageCodec(bytes);
        return (await codec.getNextFrame()).image;
      });
      expect(image!.width, 400);
      // 56 x 46 ft with the margin, plus the title band, the scale bar strip
      // and a one-line key.
      expect(image.height, closeTo(400 * 46 / 56 + 18 + 16 + 20, 3));
      expect(await tester.runAsync(() => PlanExport.toPng(controller.document, 'nope')), isNull);
    });
  });

  testWidgets('drawing with a finger adds a room and asks what it is', (tester) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = PlanController();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PlanEditor(controller: controller)),
      ),
    );
    await tester.pump();

    await tester.tap(find.widgetWithText(ChoiceChip, 'Draw'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Draw the outline'), findsOneWidget);

    final canvas = tester.getRect(find.byKey(const ValueKey('plan-canvas')));
    final gesture = await tester.startGesture(canvas.center + const Offset(-90, -70));
    for (final step in const [
      Offset(60, 0),
      Offset(60, 0),
      Offset(60, 0),
      Offset(0, 50),
      Offset(0, 50),
      Offset(0, 40),
      Offset(-60, 0),
      Offset(-60, 0),
      Offset(-60, 0),
      Offset(0, -50),
      Offset(0, -50),
      Offset(0, -40),
    ]) {
      await gesture.moveBy(step);
      await tester.pump();
    }
    await gesture.up();
    await tester.pumpAndSettle();

    final room = controller.floor.rooms.single;
    expect(room.shape, RoomShape.rect);
    // 180 x 140 px at 14 px a foot.
    expect(room.w, closeTo(180 / 14, 1.5));
    expect(room.h, closeTo(140 / 14, 1.5));
    expect(find.text('What room is this?'), findsOneWidget);

    await tester.tap(find.widgetWithText(ActionChip, 'Kitchen').last);
    await tester.pumpAndSettle();
    expect(controller.floor.rooms.single.name, 'Kitchen');
    expect(controller.tool, isA<SelectTool>());
  });
}
