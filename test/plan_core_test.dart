import 'dart:convert';

import 'package:floor_plan_kit/floor_plan_kit.dart';
import 'package:flutter_test/flutter_test.dart';

PlanRoom room(String id, double x, double y, double w, double h, {int? order}) =>
    PlanRoom(id: id, name: id, x: x, y: y, w: w, h: h, order: order);

void main() {
  group('model', () {
    test('a plan survives a JSON round trip unchanged', () {
      const plan = PlanDocument(
        north: 20,
        front: PlanFront(floor: 'f1', room: 'living', side: PlanSide.s),
        floors: [
          PlanFloor(
            id: 'f1',
            name: 'Ground floor',
            rooms: [
              PlanRoom(
                id: 'living',
                name: 'Living room',
                type: 'living',
                x: 0,
                y: 0,
                w: 16,
                h: 12,
                order: 1,
                roomId: 41,
              ),
              PlanRoom(
                id: 'kitchen',
                name: 'Kitchen',
                type: 'kitchen',
                x: 16,
                y: 0,
                w: 12,
                h: 12,
                order: 2,
                shape: RoomShape.l,
                notch: RoomNotch(corner: NotchCorner.ne, w: 4, h: 4),
                access: RoomAccess(reason: 'locked', note: 'No key', photoKey: 'r:9'),
              ),
            ],
            openings: [
              PlanOpening(
                id: 'o1',
                type: OpeningType.slidingDoor,
                room: 'living',
                side: PlanSide.w,
                offset: 2,
                width: 6,
              ),
              PlanOpening(
                id: 'o2',
                type: OpeningType.inaccessible,
                room: 'kitchen',
                side: PlanSide.e,
                reason: 'furniture',
              ),
            ],
            fixtures: [PlanFixture(id: 'x1', type: FixtureType.washerDryer, room: 'kitchen', x: 20, y: 2, rot: 90)],
            marks: [
              PlanMark(
                id: 'm1',
                kind: MarkKind.finding,
                type: 'growth',
                room: 'kitchen',
                x: 18,
                y: 6,
                surface: 'wall',
                reading: '24% WME',
              ),
              PlanMark(
                id: 'm2',
                kind: MarkKind.sample,
                type: 'air',
                label: 'A1',
                x: -3,
                y: 4,
                outdoor: true,
                sampleId: 7,
                result: 'Normal',
              ),
            ],
            scopes: [
              PlanScope(
                id: 's1',
                type: 'removal',
                x: 16,
                y: 4,
                w: 4,
                h: 4,
                room: 'kitchen',
                status: ScopeStatus.confirmed,
                source: 'rule:m1',
              ),
            ],
          ),
        ],
      );

      final decoded = PlanDocument.fromJson(jsonDecode(jsonEncode(plan.toJson())) as Map<String, dynamic>);

      expect(decoded, plan);
      expect(plan.toJson()['floors'][0]['openings'][0]['type'], 'sliding_door');
      expect(plan.toJson()['floors'][0]['fixtures'][0]['type'], 'washer_dryer');
      expect(plan.toJson()['unit'], 'ft');
    });

    test('loads a sloppy document without throwing', () {
      final plan = PlanDocument.fromJson({
        'floors': [
          {
            'id': 'bad id!',
            'rooms': [
              {'name': 'No size'},
              {'id': 'r1', 'x': '4', 'y': 2.5, 'w': 0, 'h': -3, 'shape': 'l'},
              'not a room',
            ],
            'openings': [
              {'type': 'portal', 'room': 'r1', 'side': 'q'},
            ],
            'marks': null,
          },
        ],
      });

      final floor = plan.floors.single;
      expect(floor.id, isNot('bad id!'));
      expect(floor.rooms, hasLength(2));
      expect(floor.rooms[1].x, 4);
      expect(floor.rooms[1].w, 1);
      expect(floor.rooms[1].shape, RoomShape.rect); // an L needs its notch
      expect(floor.openings.single.type, OpeningType.opening);
      expect(floor.marks, isEmpty);
    });

    test('area subtracts the notch of an L-shaped room', () {
      const l = PlanRoom(
        id: 'k',
        name: 'Kitchen',
        x: 0,
        y: 0,
        w: 12,
        h: 12,
        shape: RoomShape.l,
        notch: RoomNotch(corner: NotchCorner.ne, w: 4, h: 4),
      );
      expect(l.area, 128);
      expect(PlanGeometry.polygon(l), hasLength(6));
      expect(PlanGeometry.contains(l, const Offset(11, 1)), isFalse); // in the notch
      expect(PlanGeometry.contains(l, const Offset(11, 6)), isTrue);
      expect(PlanGeometry.contains(l, const Offset(2, 1)), isTrue);
    });

    test('an empty plan knows it is empty', () {
      expect(PlanDocument.blank().isEmpty, isTrue);
      expect(const PlanDocument().isEmpty, isTrue);
    });
  });

  group('geometry', () {
    test('a room dropped near a neighbour snaps flush against it', () {
      final neighbours = [room('a', 0, 0, 10, 10)];
      final dropped = PlanGeometry.snapMove(room('b', 10.6, 0.4, 8, 8), neighbours);
      expect(dropped.x, 10);
      expect(dropped.y, 0);

      // Too far to snap: it lands on the half-foot grid instead.
      final loose = PlanGeometry.snapMove(room('c', 13.3, 4.2, 8, 8), neighbours);
      expect(loose.x, 13.5);
      expect(loose.y, 4);

      // Snapping switched off: grid only.
      final free = PlanGeometry.snapMove(room('d', 10.6, 0.4, 8, 8), neighbours, snapToRooms: false);
      expect(free.x, 10.5);
    });

    test('finds the wall under a tap and how far along it', () {
      final floor = PlanFloor(id: 'f', name: 'F', rooms: [room('a', 0, 0, 10, 8)]);
      final wall = PlanGeometry.nearestWall(floor, const Offset(4, 7.6))!;
      expect(wall.side, PlanSide.s);
      expect(wall.along, 4);
      expect(PlanGeometry.nearestWall(floor, const Offset(5, 4)), isNull); // middle of the room
    });

    test('an opening on a shared wall knows the room on the other side', () {
      final floor = PlanFloor(
        id: 'f',
        name: 'F',
        rooms: [room('a', 0, 0, 10, 10), room('b', 10, 0, 8, 10)],
        openings: const [
          PlanOpening(id: 'o', type: OpeningType.door, room: 'a', side: PlanSide.e, offset: 3, width: 3),
          PlanOpening(id: 'p', type: OpeningType.window, room: 'a', side: PlanSide.n, offset: 3, width: 3),
        ],
      );
      expect(PlanGeometry.neighbourThrough(floor.openings[0], floor)?.id, 'b');
      expect(PlanGeometry.neighbourThrough(floor.openings[1], floor), isNull);
      expect(PlanGeometry.openingSegment(floor.openings[0], floor), (const Offset(10, 3), const Offset(10, 6)));
    });

    test('walk order starts at the entry and runs clockwise from its left', () {
      // Front door at the bottom of "entry". Facing in, left is the west side.
      //   nw | ne
      //   ---+---
      //   sw | entry
      final floor = PlanFloor(
        id: 'f',
        name: 'F',
        rooms: [
          room('ne', 10, 0, 10, 10),
          room('entry', 10, 10, 10, 10),
          room('nw', 0, 0, 10, 10),
          room('sw', 0, 10, 10, 10),
        ],
      );
      final ordered = PlanGeometry.assignWalkOrder(floor, const PlanFront(floor: 'f', room: 'entry', side: PlanSide.s));
      expect([for (final r in ordered.walkOrder) r.id], ['entry', 'sw', 'nw', 'ne']);
      // The drawn order is untouched; only the numbers change.
      expect([for (final r in ordered.rooms) r.id], ['ne', 'entry', 'nw', 'sw']);

      final moved = PlanGeometry.reorder(ordered, 3, 1);
      expect([for (final r in moved.walkOrder) r.id], ['entry', 'ne', 'sw', 'nw']);
      expect([for (final r in moved.walkOrder) r.order], [1, 2, 3, 4]);
    });
  });

  group('removal box rules', () {
    PlanFloor floorWith(List<PlanMark> marks, {List<PlanScope> scopes = const []}) =>
        PlanFloor(id: 'f', name: 'F', rooms: [room('kitchen', 0, 0, 12, 10)], marks: marks, scopes: scopes);

    test('growth on a wall suggests removal against that wall and containment of the room', () {
      final suggestions = PlanScopeRules.suggest(
        floorWith(const [
          PlanMark(id: 'm1', kind: MarkKind.finding, type: 'growth', room: 'kitchen', x: 0, y: 5, surface: 'wall'),
        ]),
      );

      expect([for (final s in suggestions) s.type], ['removal', 'containment']);
      expect(suggestions.every((s) => s.status == ScopeStatus.suggested), isTrue);
      final removal = suggestions.first;
      expect((removal.x, removal.y, removal.w, removal.h), (0.0, 3.0, 4.0, 4.0)); // pushed inside the room
      final containment = suggestions.last;
      expect((containment.x, containment.y, containment.w, containment.h), (0.0, 0.0, 12.0, 10.0));
    });

    test('the surface picks the removal type; stains and thermal ask for investigation', () {
      List<String> types(String type, String? surface) => [
        for (final s in PlanScopeRules.suggest(
          floorWith([
            PlanMark(id: 'm', kind: MarkKind.finding, type: type, room: 'kitchen', x: 6, y: 5, surface: surface),
          ]),
        ))
          s.type,
      ];
      expect(types('moisture', 'ceiling'), ['removal_ceiling', 'containment']);
      expect(types('growth', 'floor'), ['removal_flooring', 'containment']);
      expect(types('growth', 'duct'), ['removal_duct', 'containment']);
      expect(types('moisture', null), ['removal', 'containment']);
      expect(types('water_damage', 'wall'), ['investigate']);
      expect(types('thermal', null), ['investigate']);
    });

    test('never suggests twice, contains a room once, and ignores samples', () {
      const marks = [
        PlanMark(id: 'm1', kind: MarkKind.finding, type: 'growth', room: 'kitchen', x: 3, y: 5),
        PlanMark(id: 'm2', kind: MarkKind.finding, type: 'moisture', room: 'kitchen', x: 8, y: 5),
        PlanMark(id: 'a1', kind: MarkKind.sample, type: 'air', label: 'A1', room: 'kitchen', x: 6, y: 2),
      ];
      final first = PlanScopeRules.suggest(floorWith(marks));
      expect([for (final s in first) s.type], ['removal', 'containment', 'removal']);

      // Applied (even if a person then confirmed or reshaped them), a second
      // pass has nothing left to add.
      expect(PlanScopeRules.suggest(floorWith(marks, scopes: first)), isEmpty);
    });
  });

  group('controller', () {
    PlanController filled() {
      final c = PlanController();
      c.addRoom(const RoomPreset('living', 'Living', 16, 12), at: const Offset(8, 6));
      c.addRoom(const RoomPreset('kitchen', 'Kitchen', 12, 12));
      return c;
    }

    test('rooms added one after another line up and get unique names', () {
      final c = filled();
      c.addRoom(const RoomPreset('kitchen', 'Kitchen', 12, 12));
      final rooms = c.floor.rooms;
      expect([for (final r in rooms) r.name], ['Living', 'Kitchen', 'Kitchen 2']);
      expect((rooms[0].x, rooms[0].y), (0.0, 0.0));
      expect(rooms[1].x, rooms[0].right);
      expect(rooms[2].x, rooms[1].right);
      expect(c.selection, PlanSelection(PlanElement.room, rooms[2].id));
    });

    test('a drag undoes as one step, and redo brings it back', () {
      final c = filled();
      final id = c.floor.rooms[1].id;
      final before = c.document;

      c.beginGesture();
      for (var i = 0; i < 20; i++) {
        c.moveRoom(id, const Offset(0.31, 0.2));
      }
      c.settleRoom(id);
      c.endGesture();
      final after = c.document;
      expect(after, isNot(before));

      c.undo();
      expect(c.document, before);
      c.redo();
      expect(c.document, after);
    });

    test('what is drawn in a room moves with it', () {
      final c = filled();
      final kitchen = c.floor.rooms[1];
      c.addFixture(FixtureType.sink, Offset(kitchen.x + 2, kitchen.y + 2));
      c.addMark(MarkKind.finding, 'growth', Offset(kitchen.x + 5, kitchen.y + 5));

      c.moveRoom(kitchen.id, const Offset(4, 10));

      expect(c.floor.fixtures.single.x, kitchen.x + 6);
      expect(c.floor.fixtures.single.y, kitchen.y + 12);
      expect(c.floor.marks.single.x, kitchen.x + 9);
    });

    test('resizing drags one corner, keeps the opposite one, and snaps', () {
      final c = filled();
      final living = c.floor.rooms[0];
      c.resizeRoom(living.id, PlanCorner.bottomRight, const Offset(15.7, 14.2));
      final resized = c.floor.room(living.id)!;
      expect((resized.x, resized.y), (0.0, 0.0));
      expect(resized.w, 16); // snapped back to the kitchen's wall
      expect(resized.h, 14);

      c.resizeRoom(living.id, PlanCorner.bottomRight, const Offset(-50, -50));
      expect(c.floor.room(living.id)!.w, 2); // never collapses
    });

    test('an opening lands on the tapped wall and slides along it', () {
      final c = filled();
      final living = c.floor.rooms[0];
      final door = c.addOpening(OpeningType.door, Offset(living.x + 8, living.bottom + 0.3))!;
      expect(door.side, PlanSide.s);
      expect(door.offset, 6.5);
      expect(c.addOpening(OpeningType.door, const Offset(8, 6)), isNull); // not near a wall

      c.slideOpening(door.id, Offset(living.x + 100, living.bottom));
      expect(c.floor.openings.single.offset, living.w - door.width);
    });

    test('rotating a room turns its openings with their walls', () {
      final c = PlanController();
      final r = c.addRoom(const RoomPreset('bedroom', 'Bedroom', 12, 8), at: const Offset(6, 4));
      c.addOpening(OpeningType.door, Offset(r.x + 2.5, r.y)); // north wall, near its left end
      c.addOpening(OpeningType.window, Offset(r.right, r.y + 2)); // east wall, near its top

      c.rotateRoom(r.id);

      final turned = c.floor.room(r.id)!;
      expect((turned.w, turned.h), (8.0, 12.0));
      final door = c.floor.openings[0];
      final window = c.floor.openings[1];
      expect(door.side, PlanSide.e);
      expect(door.offset, 1); // still 1 ft from what was the left end
      expect(window.side, PlanSide.s);
      expect(window.offset, 8 - 0 - window.width); // top end became the right end
    });

    test('samples are numbered per type across floors; outdoor ones are flagged', () {
      final c = filled();
      final a1 = c.addMark(MarkKind.sample, 'air', const Offset(4, 4));
      final a2 = c.addMark(MarkKind.sample, 'air', const Offset(-6, 4));
      final wc1 = c.addMark(MarkKind.sample, 'wall_cavity', const Offset(5, 5));
      c.addFloor();
      c.addRoom(const RoomPreset('bedroom', 'Bedroom', 12, 11), at: const Offset(6, 6));
      final a3 = c.addMark(MarkKind.sample, 'air', const Offset(6, 6));

      expect([a1.label, a2.label, wc1.label, a3.label], ['A1', 'A2', 'WC1', 'A3']);
      expect(a1.outdoor, isFalse);
      expect(a2.outdoor, isTrue);
      expect(a2.room, isNull);
    });

    test('setting the front door numbers the walk on every floor', () {
      final c = filled();
      final living = c.floor.rooms[0];
      c.setFront(living.id, PlanSide.s);

      expect(c.document.front, PlanFront(floor: c.floorId, room: living.id, side: PlanSide.s));
      expect([for (final r in c.floor.walkOrder) r.name], ['Living', 'Kitchen']);

      c.select(PlanSelection(PlanElement.room, living.id));
      c.deleteSelected();
      expect(c.document.front, isNull);
    });

    test('suggested boxes are drafts until confirmed', () {
      final c = filled();
      final kitchen = c.floor.rooms[1];
      c.addMark(MarkKind.finding, 'growth', Offset(kitchen.x + 6, kitchen.y + 6));

      expect(c.suggestScopes(), 2);
      expect(c.floor.scopes.every((s) => s.status == ScopeStatus.suggested), isTrue);
      expect(c.suggestScopes(), 0);

      c.confirmScope(c.floor.scopes.first.id);
      expect(c.floor.scopes.first.status, ScopeStatus.confirmed);
    });

    test('deleting a room takes its openings and leaves its marks unattached', () {
      final c = filled();
      final kitchen = c.floor.rooms[1];
      c.addOpening(OpeningType.window, Offset(kitchen.x + 6, kitchen.y));
      c.addMark(MarkKind.finding, 'moisture', Offset(kitchen.x + 6, kitchen.y + 6));

      c.select(PlanSelection(PlanElement.room, kitchen.id));
      c.deleteSelected();

      expect(c.floor.rooms, hasLength(1));
      expect(c.floor.openings, isEmpty);
      expect(c.floor.marks.single.room, isNull);
      expect(c.selection, isNull);
    });

    test('the last floor cannot be removed', () {
      final c = PlanController();
      final ground = c.floorId;
      c.removeFloor(ground);
      expect(c.document.floors, hasLength(1));

      final upper = c.addFloor();
      expect(c.floor.name, 'Second floor');
      expect(c.floorBelow?.id, ground);
      c.removeFloor(upper);
      expect(c.floorId, ground);
    });
  });
}
