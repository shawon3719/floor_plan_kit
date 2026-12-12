import 'package:floor_plan_kit/floor_plan_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Two rooms side by side, a closet with short walls, a door on the shared
/// wall, a window, a tub and two marks close together.
PlanFloor _floor() => PlanDocument.fromJson({
  'version': 1,
  'floors': [
    {
      'id': 'f1',
      'name': 'Ground floor',
      'level': 0,
      'rooms': [
        {'id': 'living', 'name': 'Living', 'type': 'living', 'x': 0, 'y': 0, 'w': 16, 'h': 14},
        {'id': 'kitchen', 'name': 'Kitchen', 'type': 'kitchen', 'x': 16, 'y': 0, 'w': 12, 'h': 14},
        {'id': 'closet', 'name': 'Closet', 'type': 'closet', 'x': 28, 'y': 0, 'w': 3, 'h': 4},
      ],
      'openings': [
        {'id': 'door', 'type': 'door', 'room': 'kitchen', 'side': 'w', 'offset': 5, 'width': 3},
        {'id': 'window', 'type': 'window', 'room': 'living', 'side': 'n', 'offset': 6, 'width': 4},
      ],
      'fixtures': [
        {'id': 'tub', 'type': 'tub', 'room': 'living', 'x': 4, 'y': 11, 'rot': 0},
      ],
      'marks': [
        {'id': 'low', 'kind': 'finding', 'type': 'growth', 'room': 'kitchen', 'x': 22, 'y': 9},
        {'id': 'high', 'kind': 'finding', 'type': 'growth', 'room': 'kitchen', 'x': 22, 'y': 6},
      ],
    },
  ],
}).floors.single;

const _zooms = [6.0, 14.0, 22.0, 40.0, 80.0];

PlanViewport _at(double scale) => PlanViewport(scale: scale, origin: const Offset(30, 40));

PlanSelection? _pick(PlanFloor floor, PlanViewport v, Offset screen, {PlanSelection? selected}) =>
    hitTestPlan(floor, v, screen, selection: selected, scopes: false).selection;

const _living = PlanSelection(PlanElement.room, 'living');
const _closet = PlanSelection(PlanElement.room, 'closet');
const _door = PlanSelection(PlanElement.opening, 'door');
const _window = PlanSelection(PlanElement.opening, 'window');

void main() {
  group('reach is the same on screen at every zoom', () {
    for (final scale in _zooms) {
      test('at $scale px per foot', () {
        final floor = _floor();
        final v = _at(scale);
        const near = kPlanTouchRadius - 4;
        const far = kPlanTouchRadius + 6;

        // Just outside a room's corner: the room, until the finger is clearly off it.
        final corner = v.toScreen(const Offset(0, 14));
        expect(_pick(floor, v, corner + const Offset(-near * 0.7, near * 0.7)), _living);
        expect(_pick(floor, v, corner + const Offset(-far, far)), isNull);

        // The closet's short east wall, from outside.
        final east = v.toScreen(const Offset(31, 2));
        expect(_pick(floor, v, east + const Offset(near, 0)), _closet);
        expect(_pick(floor, v, east + const Offset(far, 0)), isNull);

        // The window, from outside the house.
        final window = v.toScreen(const Offset(8, 0));
        expect(_pick(floor, v, window + const Offset(0, -near)), _window);
        expect(_pick(floor, v, window + const Offset(0, -far)), isNull);

        // The door, from inside the living room: the door, then the room.
        final door = v.toScreen(const Offset(16, 6.5));
        expect(_pick(floor, v, door + const Offset(-near, 0)), _door);
        expect(_pick(floor, v, door + const Offset(-far, 0)), _living);
      });
    }

    test('a big fixture is picked anywhere on it, zoomed in', () {
      final floor = _floor();
      final v = _at(60);
      // The tub is 5 ft long: its end is 150 px from its middle.
      final end = v.toScreen(const Offset(6.3, 11));
      expect(_pick(floor, v, end), const PlanSelection(PlanElement.fixture, 'tub'));
      expect(_pick(floor, v, end + const Offset(kPlanTouchRadius, 0)), _living);
    });

    test('a small fixture reaches a fingertip from its middle, zoomed out', () {
      final floor = _floor();
      final v = _at(4);
      final middle = v.toScreen(const Offset(4, 11));
      expect(
        _pick(floor, v, middle + const Offset(0, kPlanTouchRadius - 2)),
        const PlanSelection(PlanElement.fixture, 'tub'),
      );
    });
  });

  group('the nearest wins', () {
    test('between two marks, the closer one', () {
      final floor = _floor();
      for (final scale in [9.0, 14.0]) {
        final v = _at(scale);
        final spread = {for (final (m, shift) in spreadMarks(floor.marks, v)) m.id: shift};
        final low = v.toScreen(const Offset(22, 9)) + Offset(spread['low']!, 0);
        final high = v.toScreen(const Offset(22, 6)) + Offset(spread['high']!, 0);
        // "high" is later in the list (drawn on top) yet the finger is nearer "low".
        expect(_pick(floor, v, Offset.lerp(low, high, 0.4)!), const PlanSelection(PlanElement.mark, 'low'));
        expect(_pick(floor, v, Offset.lerp(low, high, 0.6)!), const PlanSelection(PlanElement.mark, 'high'));
      }
    });

    test('between two rooms\' walls, the closer one', () {
      final floor = _floor().copyWith(openings: const [], marks: const []);
      final v = _at(14);
      // Outside, below the shared corner of living and kitchen.
      final shared = v.toScreen(const Offset(16, 14));
      expect(_pick(floor, v, shared + const Offset(-6, 10)), _living);
      expect(_pick(floor, v, shared + const Offset(6, 10)), const PlanSelection(PlanElement.room, 'kitchen'));
    });

    test('inside a room, that room, however near another one\'s wall', () {
      final floor = _floor().copyWith(openings: const [], marks: const []);
      final v = _at(14);
      final wall = v.toScreen(const Offset(16, 3));
      expect(_pick(floor, v, wall + const Offset(-3, 0)), _living);
      expect(_pick(floor, v, wall + const Offset(3, 0)), const PlanSelection(PlanElement.room, 'kitchen'));
    });
  });

  group('small things before walls and rooms', () {
    test('a door on a wall wins over the wall and both rooms', () {
      final floor = _floor();
      final v = _at(14);
      final door = v.toScreen(const Offset(16, 6.5));
      expect(_pick(floor, v, door), _door);
      expect(_pick(floor, v, door + const Offset(10, 0)), _door);
      expect(_pick(floor, v, door + const Offset(-10, 0)), _door);
    });

    test('a mark on a wall wins over the wall', () {
      final floor = _floor().copyWith(
        marks: [const PlanMark(id: 'wet', kind: MarkKind.finding, type: 'moisture', x: 16, y: 11)],
      );
      final v = _at(14);
      final mark = v.toScreen(const Offset(16, 11));
      expect(_pick(floor, v, mark + const Offset(8, 8)), const PlanSelection(PlanElement.mark, 'wet'));
    });

    test('a mark over a fixture wins the tie', () {
      final floor = _floor().copyWith(
        marks: [const PlanMark(id: 'wet', kind: MarkKind.finding, type: 'moisture', x: 4, y: 11)],
      );
      final v = _at(22);
      expect(_pick(floor, v, v.toScreen(const Offset(4, 11))), const PlanSelection(PlanElement.mark, 'wet'));
    });
  });

  group('handles of the selected item win over everything', () {
    test('a room corner under a mark is the corner', () {
      final floor = _floor().copyWith(
        marks: [const PlanMark(id: 'corner', kind: MarkKind.finding, type: 'moisture', x: 16.3, y: 0.3)],
      );
      for (final scale in _zooms) {
        final v = _at(scale);
        final hit = hitTestPlan(floor, v, v.toScreen(const Offset(16, 0)) + const Offset(5, 5), selection: _living);
        expect(hit.corner, 1, reason: 'at $scale');
        expect(hit.selection, _living);
      }
    });

    test('a corner reaches a fingertip at every zoom', () {
      final floor = _floor();
      for (final scale in _zooms) {
        final v = _at(scale);
        final corner = v.toScreen(const Offset(0, 0));
        expect(
          hitTestPlan(floor, v, corner + const Offset(-15, -15), selection: _living).corner,
          0,
          reason: 'at $scale',
        );
        expect(hitTestPlan(floor, v, corner + const Offset(-20, -20), selection: _living).corner, isNull);
      }
    });

    test('on a short wall the nearest dot wins', () {
      final floor = _floor();
      const closet = PlanSelection(PlanElement.room, 'closet');
      final v = _at(10);
      // The closet's west wall is 4 ft: corners 40 px apart, its dot between.
      final top = v.toScreen(const Offset(28, 0));
      final middle = v.toScreen(const Offset(28, 2));
      expect(hitTestPlan(floor, v, top + const Offset(0, 6), selection: closet).corner, 0);
      expect(hitTestPlan(floor, v, middle + const Offset(0, -6), selection: closet).wall, 3);
    });

    test('a removal box corner beats the room under it', () {
      final floor = _floor().copyWith(
        scopes: [const PlanScope(id: 'box', type: 'removal', x: 2, y: 2, w: 4, h: 4, status: ScopeStatus.confirmed)],
      );
      const box = PlanSelection(PlanElement.scope, 'box');
      for (final scale in _zooms) {
        final v = _at(scale);
        final hit = hitTestPlan(floor, v, v.toScreen(const Offset(6, 6)) + const Offset(12, 12), selection: box);
        expect(hit.handle, PlanCorner.bottomRight, reason: 'at $scale');
      }
    });
  });

  group('in the editor', () {
    Future<PlanController> pump(WidgetTester tester, Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final controller = PlanController(document: PlanDocument(floors: [_floor()]));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PlanEditor(controller: controller)),
        ),
      );
      await tester.pump();
      return controller;
    }

    (Rect, PlanViewport) view(WidgetTester tester) {
      final canvas = find.byKey(const ValueKey('plan-canvas'));
      final paint = tester.widget<CustomPaint>(find.descendant(of: canvas, matching: find.byType(CustomPaint)).first);
      return (tester.getRect(canvas), (paint.painter! as PlanPainter).viewport);
    }

    testWidgets('a tap a fingertip off a door picks it, before and after zooming', (tester) async {
      final controller = await pump(tester, const Size(390, 800));
      var (canvas, v) = view(tester);
      await tester.tapAt(canvas.topLeft + v.toScreen(const Offset(16, 6.5)) + const Offset(-18, 0));
      await tester.pumpAndSettle();
      expect(controller.selection, _door);

      controller.select(null);
      await tester.pumpAndSettle();
      (canvas, v) = view(tester);
      final focal = canvas.topLeft + v.toScreen(const Offset(16, 6.5));
      final a = await tester.startGesture(focal - const Offset(30, 0), pointer: 1);
      final b = await tester.startGesture(focal + const Offset(30, 0), pointer: 2);
      for (var i = 1; i <= 10; i++) {
        await a.moveTo(focal - Offset(30.0 + 6 * i, 0));
        await b.moveTo(focal + Offset(30.0 + 6 * i, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
      (canvas, v) = view(tester);
      final zoom = v.scale;

      await tester.tapAt(canvas.topLeft + v.toScreen(const Offset(16, 6.5)) + const Offset(-18, 0));
      await tester.pumpAndSettle();
      expect(controller.selection, _door);
      // The selection bar took some of the canvas; the zoom and what is
      // under the finger stayed put.
      final (after, kept) = view(tester);
      expect(after.height, lessThan(canvas.height));
      expect(kept.scale, zoom);
      expect(kept.origin, v.origin);
    });

    for (final (name, portrait, landscape) in [
      ('phone', const Size(402, 874), const Size(874, 402)),
      ('tablet', const Size(820, 1180), const Size(1180, 820)),
    ]) {
      testWidgets('$name portrait keeps the bars above and below the plan', (tester) async {
        await pump(tester, portrait);
        expect(find.byKey(const ValueKey('plan-side-panel')), findsNothing);
        final canvas = tester.getRect(find.byKey(const ValueKey('plan-canvas')));
        expect(canvas.width, portrait.width);
      });

      testWidgets('$name landscape puts the bars down the side', (tester) async {
        final controller = await pump(tester, landscape);
        final panel = tester.getRect(find.byKey(const ValueKey('plan-side-panel')));
        final canvas = tester.getRect(find.byKey(const ValueKey('plan-canvas')));
        // The plan has the full height and most of the width, the panel the rest.
        expect(canvas.height, landscape.height);
        expect(canvas.width, greaterThan(landscape.width * 0.6));
        expect(panel.left, greaterThanOrEqualTo(canvas.right));
        expect(panel.height, landscape.height);

        // Every room preset is in sight in the panel, without scrolling sideways.
        for (final preset in controller.catalog.rooms) {
          final chip = tester.getRect(find.widgetWithText(ActionChip, preset.label));
          expect(chip.left, greaterThanOrEqualTo(panel.left), reason: preset.label);
          expect(chip.right, lessThanOrEqualTo(panel.right), reason: preset.label);
        }

        // A selection gets its bar under the plan, not across the panel.
        await tester.tapAt(canvas.topLeft + view(tester).$2.toScreen(const Offset(8, 4)));
        await tester.pumpAndSettle();
        expect(controller.selection, _living);
        final bar = tester.getRect(find.byKey(const ValueKey('plan-selection-actions')));
        expect(bar.right, lessThanOrEqualTo(panel.left));
        expect(find.byTooltip('Delete'), findsOneWidget);

        // Marks, and the scope layer, from the panel.
        await tester.tap(find.text('Marks'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('plan-palette-marks-1')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('plan-layer-scope')));
        await tester.pumpAndSettle();
        expect(find.text('Marks'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
