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

  group('north', () {
    test('is kept between 0 and 359 and can be cleared', () {
      final c = _home()..setNorth(450);
      expect(c.document.north, 90);
      c.setNorth(-45);
      expect(c.document.north, 315);
      c.setNorth(null);
      expect(c.document.north, isNull);
      expect(PlanDocument.fromJson((_home()..setNorth(20)).document.toJson()).north, 20);
    });
  });

  group('rotate the plan', () {
    test('everything turns a quarter clockwise together, and north with it', () {
      final c = _home()..setNorth(0);
      // Rooms span x 0..20 and y 0..6, so the plan turns about (10, 3).
      c.rotatePlan();
      final bath = c.floor.room('bath')!, hall = c.floor.room('hall')!;
      expect([bath.x, bath.y, bath.w, bath.h], [7, -7, 6, 8]);
      expect([hall.x, hall.y, hall.w, hall.h], [9, 1, 4, 12]);
      // The door was on the east wall, 1 ft from its top: now on the south
      // wall, the same distance from the end that was the top.
      final door = c.floor.openings.single;
      expect(door.side, PlanSide.s);
      expect(door.offset, 6 - 1 - 2.5);
      final mark = c.floor.marks.single;
      expect([mark.x, mark.y], [12, -6]);
      expect(PlanGeometry.roomAt(c.floor, Offset(mark.x, mark.y))!.id, 'bath');
      final tub = c.floor.fixtures.single;
      expect([tub.x, tub.y, tub.rot], [8.5, -4, 90]);
      final box = c.floor.scopes.single;
      expect([box.x, box.y, box.w, box.h], [11, -7, 2, 2]);
      expect(c.document.front!.side, PlanSide.n);
      expect(c.document.north, 270);

      c.undo();
      expect(c.floor.room('bath')!.w, 8);
      expect(c.document.north, 0);
    });

    test('four turns bring the plan back', () {
      final c = _home()..setNorth(30);
      final before = c.document;
      for (var i = 0; i < 4; i++) {
        c.rotatePlan();
      }
      expect(c.document, before);
    });

    test('is not offered over a picture, which cannot be turned', () {
      final c = _home()..setBackdrop(const PlanBackdrop(reportId: 7, x: 0, y: 0, w: 20, h: 10));
      expect(c.canRotatePlan, isFalse);
      final before = c.document;
      c.rotatePlan();
      expect(c.document, before);
    });
  });

  Future<void> pumpEditor(WidgetTester tester, PlanController c) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PlanEditor(controller: c)),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('holding the plan offers the marks and drops the chosen one there', (tester) async {
    final c = _home();
    PlanMark? placed;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlanEditor(controller: c, onMarkPlaced: (m) => placed = m),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final canvas = tester.getRect(find.byKey(const ValueKey('plan-canvas')));
    // The hall is the right-hand room of the plan.
    await tester.longPressAt(canvas.center + const Offset(90, -6));
    await tester.pumpAndSettle();
    expect(find.text('Add a mark'), findsOneWidget);
    expect(find.textContaining('Hall'), findsWidgets);

    await tester.tap(find.widgetWithText(ActionChip, c.catalog.samples.values.first.label));
    await tester.pumpAndSettle();
    expect(placed, isNotNull);
    expect(placed!.kind, MarkKind.sample);
    expect(placed!.room, 'hall');
    expect(c.floor.marks, hasLength(2));
  });

  testWidgets('the two layers show marks or removal boxes, never both', (tester) async {
    final c = _home();
    await pumpEditor(tester, c);
    PlanPainter painter() =>
        tester
                .widget<CustomPaint>(
                  find.descendant(of: find.byKey(const ValueKey('plan-canvas')), matching: find.byType(CustomPaint)),
                )
                .painter!
            as PlanPainter;

    expect(painter().style.showMarks, isTrue);
    expect(painter().style.showScopes, isFalse);
    expect(find.text('Marks'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('plan-layer-scope')));
    await tester.pumpAndSettle();
    expect(painter().style.showMarks, isFalse);
    expect(painter().style.showScopes, isTrue);
    expect(find.text('Marks'), findsNothing);
    expect(find.widgetWithText(ActionChip, 'Suggest boxes'), findsOneWidget);
  });

  testWidgets('north is set from the menu and shown as a compass', (tester) async {
    final c = _home();
    await pumpEditor(tester, c);
    expect(find.byKey(const ValueKey('plan-compass')), findsNothing);

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Set north'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'E'));
    await tester.pumpAndSettle();
    expect(c.document.north, 90);
    await tester.tapAt(const Offset(195, 60));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('plan-compass')), findsOneWidget);
  });

  testWidgets('the walk order can be dragged into another order', (tester) async {
    final c = _home();
    await pumpEditor(tester, c);
    expect(c.floor.walkOrder.map((r) => r.id), ['bath', 'hall']);

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Walk order'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('plan-walk-order')), findsOneWidget);

    final handles = find.byIcon(Icons.drag_handle);
    final drag = await tester.startGesture(tester.getCenter(handles.first));
    await tester.pump(const Duration(milliseconds: 100));
    await drag.moveBy(const Offset(0, 30));
    await tester.pump(const Duration(milliseconds: 100));
    await drag.moveBy(const Offset(0, 40));
    await tester.pump(const Duration(milliseconds: 100));
    await drag.up();
    await tester.pumpAndSettle();
    expect(c.floor.walkOrder.map((r) => r.id), ['hall', 'bath']);
  });

  test('the export carries a compass, a scale bar and a footer line', () async {
    final c = _home()..setNorth(20);
    final plain = await PlanExport.toImage(c.document, 'f1', width: 600, compass: false, scaleBar: false);
    final full = await PlanExport.toImage(c.document, 'f1', width: 600, footer: '22 Sample Ave · Ground floor');
    expect(full!.width, 600);
    expect(full.height, greaterThan(plain!.height));
  });

  group('your own legend', () {
    test('a line can be renamed, recoloured, added and dropped', () {
      final catalog = PlanCatalog.standard
          .withFinding('moisture', const LegendEntry('Damp', Color(0xFF0EA5E9)))
          .withFinding('asbestos', const LegendEntry('Asbestos', Color(0xFF7C3AED)))
          .withSample('radon', const LegendEntry('Radon canister', Color(0xFF0F766E), code: 'R'))
          .without(samples: ['swab']);
      expect(catalog.findings['moisture']!.label, 'Damp');
      expect(catalog.findings.keys.first, 'moisture'); // keeps its place
      expect(catalog.findings.keys.last, 'asbestos');
      expect(catalog.samples.containsKey('swab'), isFalse);
      expect(PlanCatalog.standard.findings['moisture']!.label, 'Elevated Moisture');

      final c = PlanController(catalog: catalog);
      final room = c.addRoom(catalog.rooms.first);
      final mark = c.addMark(MarkKind.sample, 'radon', Offset(room.centerX, room.centerY));
      expect(mark.label, 'R1');
      expect(PlanDocument.fromJson(c.document.toJson()).floors.first.marks.single.type, 'radon');
    });

    test('the legend goes to JSON and back', () {
      final catalog = PlanCatalog.standard.withScope('seal', const LegendEntry('Seal and paint', Color(0xFF92400E)));
      final json = catalog.legendToJson();
      expect(json['scopes']['seal'], {'label': 'Seal and paint', 'color': '#92400E'});
      final back = PlanCatalog.standard.withLegendJson(json);
      expect(back.scopes, catalog.scopes);
      expect(back.samples['air'], catalog.samples['air']);
      // A part that is left out stays as it was.
      expect(PlanCatalog.standard.withLegendJson({'findings': <String, dynamic>{}}).samples, catalog.samples);
    });

    test('a new type gets a key that is free', () {
      expect(PlanCatalog.keyFor('Lead paint', ['moisture']), 'lead_paint');
      expect(PlanCatalog.keyFor('Lead paint!', ['lead_paint']), 'lead_paint_2');
      expect(PlanCatalog.keyFor('  ', const []), 'custom');
    });
  });

  testWidgets('a custom mark type is added from the palette and can be renamed', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = _home();
    PlanCatalog? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlanEditor(controller: c, onCatalogChanged: (catalog) => saved = catalog),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Marks'));
    await tester.pumpAndSettle();

    final add = find.byKey(const ValueKey('plan-custom-finding'));
    await tester.dragUntilVisible(add, find.byKey(const ValueKey('plan-palette-marks-0')), const Offset(-150, 0));
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('plan-legend-name')), 'Asbestos');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(saved!.findings['asbestos']!.label, 'Asbestos');
    expect(c.catalog.findings.containsKey('asbestos'), isTrue);
    expect(c.tool, isA<MarkTool>());
    expect(find.widgetWithText(ChoiceChip, 'Asbestos'), findsOneWidget);

    await tester.longPress(find.widgetWithText(ChoiceChip, 'Asbestos'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('plan-legend-name')), 'ACM');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(saved!.findings['asbestos']!.label, 'ACM');
  });

  testWidgets('without the callback the palette is fixed', (tester) async {
    await pumpEditor(tester, _home());
    await tester.tap(find.text('Marks'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('plan-custom-finding')), findsNothing);
  });
}
