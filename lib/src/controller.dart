import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import 'package:flutter/foundation.dart';

import 'catalog.dart';
import 'geometry.dart';
import 'model.dart';
import 'outline.dart';
import 'rules.dart';
import 'sketch.dart';

/// What kind of thing is selected on the plan.
enum PlanElement { room, opening, fixture, mark, scope }

@immutable
class PlanSelection {
  final PlanElement element;
  final String id;
  const PlanSelection(this.element, this.id);

  @override
  bool operator ==(Object other) => other is PlanSelection && other.element == element && other.id == id;

  @override
  int get hashCode => Object.hash(element, id);
}

/// What the next tap on the plan does.
@immutable
sealed class PlanTool {
  const PlanTool();
}

/// Tap selects, drag moves.
class SelectTool extends PlanTool {
  const SelectTool();
}

/// Tap a wall to put an opening on it.
class OpeningTool extends PlanTool {
  final OpeningType type;
  const OpeningTool(this.type);
}

/// Tap to put a fixture down.
class FixtureTool extends PlanTool {
  final FixtureType type;
  const FixtureTool(this.type);
}

/// Tap to drop a finding or sample mark.
class MarkTool extends PlanTool {
  final MarkKind kind;
  final String type;
  const MarkTool(this.kind, this.type);
}

/// Tap to add a removal-diagram box.
class ScopeTool extends PlanTool {
  final String type;
  const ScopeTool(this.type);
}

/// Draw a room's outline with a finger; it is squared up on release.
class DrawRoomTool extends PlanTool {
  const DrawRoomTool();
}

/// Tap two points a known distance apart to set the scale of a floor.
class MeasureTool extends PlanTool {
  const MeasureTool();
}

/// Tap an outside wall to make it the front entry.
class FrontDoorTool extends PlanTool {
  const FrontDoorTool();
}

/// A corner of a box being resized.
enum PlanCorner { topLeft, topRight, bottomLeft, bottomRight }

/// Holds the plan being edited, the selection and the undo history.
///
/// Every change goes through a method here and produces a new immutable
/// [document]; listen to the controller and save [document] whenever it
/// changes.
class PlanController extends ChangeNotifier {
  PlanController({PlanDocument? document, PlanCatalog catalog = PlanCatalog.standard, String? floorId})
    : _catalog = catalog,
      _document = document == null || document.floors.isEmpty ? PlanDocument.blank() : document {
    _floorId = floorId != null && _document.floor(floorId) != null ? floorId : _document.floors.first.id;
  }

  PlanCatalog _catalog;

  /// The names and colours on offer. Set it to change them while the editor
  /// is open, for example after someone adds their own mark type. It is not
  /// part of the plan, so it is not undone or saved with it.
  PlanCatalog get catalog => _catalog;
  set catalog(PlanCatalog value) {
    if (identical(value, _catalog)) return;
    _catalog = value;
    notifyListeners();
  }

  PlanDocument _document;
  late String _floorId;
  PlanSelection? _selection;
  PlanTool _tool = const SelectTool();
  bool _snapToRooms = true;
  bool _keepSquare = true;
  bool _showFloorBelow = false;

  final List<PlanDocument> _undo = [];
  final List<PlanDocument> _redo = [];
  bool _inGesture = false;
  static const int _historyLimit = 80;

  PlanDocument get document => _document;
  String get floorId => _floorId;
  PlanFloor get floor => _document.floor(_floorId) ?? _document.floors.first;
  PlanSelection? get selection => _selection;
  PlanTool get tool => _tool;
  bool get snapToRooms => _snapToRooms;

  /// While a corner is dragged, walls that run level or upright stay so (the
  /// corner at their other end follows). Off, a corner moves on its own and
  /// the walls meeting there can slant.
  bool get keepSquare => _keepSquare;
  bool get showFloorBelow => _showFloorBelow;
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  /// The floor directly under the active one, for the faint underlay.
  PlanFloor? get floorBelow {
    PlanFloor? best;
    for (final f in _document.floors) {
      if (f.level < floor.level && (best == null || f.level > best.level)) best = f;
    }
    return best;
  }

  PlanRoom? get selectedRoom => _selection?.element == PlanElement.room ? floor.room(_selection!.id) : null;

  // ---- view state -----------------------------------------------------------

  set tool(PlanTool value) {
    _tool = value;
    notifyListeners();
  }

  set snapToRooms(bool value) {
    _snapToRooms = value;
    notifyListeners();
  }

  set keepSquare(bool value) {
    _keepSquare = value;
    notifyListeners();
  }

  set showFloorBelow(bool value) {
    _showFloorBelow = value;
    notifyListeners();
  }

  void select(PlanSelection? selection) {
    if (_selection == selection) return;
    _selection = selection;
    notifyListeners();
  }

  void setFloor(String id) {
    if (_document.floor(id) == null || id == _floorId) return;
    _floorId = id;
    _selection = null;
    notifyListeners();
  }

  /// Replaces the whole plan from outside (a sync, an import). Clears history.
  void load(PlanDocument document) {
    _document = document.floors.isEmpty ? PlanDocument.blank() : document;
    if (_document.floor(_floorId) == null) _floorId = _document.floors.first.id;
    _selection = null;
    _undo.clear();
    _redo.clear();
    notifyListeners();
  }

  // ---- history --------------------------------------------------------------

  void undo() {
    if (_undo.isEmpty) return;
    _redo.add(_document);
    _restore(_undo.removeLast());
  }

  void redo() {
    if (_redo.isEmpty) return;
    _undo.add(_document);
    _restore(_redo.removeLast());
  }

  void _restore(PlanDocument document) {
    _document = document;
    if (_document.floor(_floorId) == null) _floorId = _document.floors.first.id;
    _selection = null;
    notifyListeners();
  }

  /// Call before a drag: the whole drag then undoes as one step.
  void beginGesture() {
    if (_inGesture) return;
    _inGesture = true;
    _pushHistory();
  }

  void endGesture() => _inGesture = false;

  void _pushHistory() {
    _undo.add(_document);
    if (_undo.length > _historyLimit) _undo.removeAt(0);
    _redo.clear();
  }

  void _apply(PlanDocument next) {
    if (next == _document) return;
    if (!_inGesture) _pushHistory();
    _document = next;
    notifyListeners();
  }

  void _applyFloor(PlanFloor next) => _apply(_document.withFloor(next));

  // ---- floors ---------------------------------------------------------------

  /// Adds a floor above the highest one and switches to it.
  String addFloor({String? name}) {
    final level = _document.floors.map((f) => f.level).fold<int>(-1, math.max) + 1;
    final floor = PlanFloor(id: newPlanId('f'), name: name ?? _defaultFloorName(level), level: level);
    _apply(_document.copyWith(floors: [..._document.floors, floor]));
    _floorId = floor.id;
    _selection = null;
    notifyListeners();
    return floor.id;
  }

  static String _defaultFloorName(int level) => switch (level) {
    0 => 'Ground floor',
    1 => 'Second floor',
    2 => 'Third floor',
    _ => level < 0 ? 'Basement' : 'Floor ${level + 1}',
  };

  void renameFloor(String id, String name) {
    final f = _document.floor(id);
    if (f == null || name.trim().isEmpty) return;
    _apply(_document.withFloor(f.copyWith(name: name.trim())));
  }

  /// Removes a floor. The last floor cannot be removed.
  void removeFloor(String id) {
    if (_document.floors.length <= 1) return;
    final floors = [
      for (final f in _document.floors)
        if (f.id != id) f,
    ];
    final front = _document.front?.floor == id ? null : _document.front;
    _apply(_document.copyWith(floors: floors, front: () => front));
    if (_floorId == id) _floorId = floors.first.id;
    _selection = null;
    notifyListeners();
  }

  /// Puts a picture under the active floor's drawing, or takes it away.
  void setBackdrop(PlanBackdrop? backdrop) => _applyFloor(floor.copyWith(backdrop: () => backdrop));

  /// Stretches everything on the active floor, picture included, about the
  /// origin. Used to set the scale of an imported plan from one known length.
  void scaleFloor(double factor) {
    if (!factor.isFinite || factor <= 0.01 || factor > 100 || factor == 1) return;
    final f = floor;
    double g(double v) => PlanGeometry.grid(v * factor, 0.25);
    final b = f.backdrop;
    _applyFloor(
      f.copyWith(
        rooms: [
          for (final r in f.rooms)
            if (r.isPolygon)
              r.withOutline(
                [for (final p in PlanGeometry.polygon(r)) p * factor],
                [for (final b in PlanGeometry.bulgesOf(r)) b * factor],
              )
            else
              r.copyWith(
                x: g(r.x),
                y: g(r.y),
                w: math.max(1, g(r.right) - g(r.x)),
                h: math.max(1, g(r.bottom) - g(r.y)),
                notch: () => r.notch == null
                    ? null
                    : RoomNotch(corner: r.notch!.corner, w: r.notch!.w * factor, h: r.notch!.h * factor),
                corners: RoomCorners(
                  nw: r.corners.nw * factor,
                  ne: r.corners.ne * factor,
                  se: r.corners.se * factor,
                  sw: r.corners.sw * factor,
                ),
              ),
        ],
        openings: [for (final o in f.openings) o.copyWith(offset: o.offset * factor, width: o.width * factor)],
        fixtures: [for (final x in f.fixtures) x.copyWith(x: x.x * factor, y: x.y * factor)],
        marks: [for (final m in f.marks) m.copyWith(x: m.x * factor, y: m.y * factor)],
        scopes: [
          for (final s in f.scopes)
            s.copyWith(x: g(s.x), y: g(s.y), w: math.max(1, s.w * factor), h: math.max(1, s.h * factor)),
        ],
        backdrop: () => b?.copyWith(x: b.x * factor, y: b.y * factor, w: b.w * factor, h: b.h * factor),
      ),
    );
  }

  /// Takes in a floor proposed from an uploaded plan. It fills the active
  /// floor when that is still blank, otherwise it becomes a new floor. Its
  /// rooms stay unconfirmed until someone accepts them. Returns the id of
  /// the floor it ended up on.
  String addImportedFloor(PlanFloor draft, {PlanSide? frontSide, String? frontRoom}) {
    final current = floor;
    final String id;
    if (current.isBlank) {
      id = current.id;
      _apply(
        _document.withFloor(
          current.copyWith(
            rooms: draft.rooms,
            openings: draft.openings,
            fixtures: draft.fixtures,
            marks: draft.marks,
            scopes: draft.scopes,
            backdrop: () => draft.backdrop,
          ),
        ),
      );
    } else {
      final level = _document.floors.map((f) => f.level).fold<int>(-1, math.max) + 1;
      id = newPlanId('f');
      final added = PlanFloor(
        id: id,
        name: draft.name.trim().isEmpty ? _defaultFloorName(level) : draft.name,
        level: level,
        rooms: draft.rooms,
        openings: draft.openings,
        fixtures: draft.fixtures,
        marks: draft.marks,
        scopes: draft.scopes,
        backdrop: draft.backdrop,
      );
      _apply(_document.copyWith(floors: [..._document.floors, added]));
      _floorId = id;
    }
    if (_document.front == null && frontRoom != null && frontSide != null && floor.room(frontRoom) != null) {
      final front = PlanFront(floor: id, room: frontRoom, side: frontSide);
      _document = _document.copyWith(
        front: () => front,
        floors: [for (final f in _document.floors) f.id == id ? PlanGeometry.assignWalkOrder(f, front) : f],
      );
    }
    _selection = null;
    notifyListeners();
    return id;
  }

  // ---- rooms ----------------------------------------------------------------

  /// Adds a room from a palette preset. With [at] it is centred there,
  /// otherwise it lands against the side of the existing rooms.
  PlanRoom addRoom(RoomPreset preset, {Offset? at, String? name, int? roomId, bool confirmed = true}) {
    final f = floor;
    final origin = at != null
        ? Offset(at.dx - preset.w / 2, at.dy - preset.h / 2)
        : PlanGeometry.placeBeside(f, preset.w, preset.h);
    var room = PlanRoom(
      id: newPlanId('r'),
      name: name ?? _uniqueName(f, preset.label),
      type: preset.type,
      x: origin.dx,
      y: origin.dy,
      w: preset.w,
      h: preset.h,
      shape: preset.lShaped ? RoomShape.l : RoomShape.rect,
      notch: preset.lShaped ? RoomNotch(corner: NotchCorner.ne, w: preset.w / 2, h: preset.h / 2) : null,
      roomId: roomId,
      order: f.rooms.length + 1,
      confirmed: confirmed,
    );
    room = PlanGeometry.snapMove(room, f.rooms, snapToRooms: _snapToRooms);
    _applyFloor(f.copyWith(rooms: [...f.rooms, room]));
    select(PlanSelection(PlanElement.room, room.id));
    return room;
  }

  static String _uniqueName(PlanFloor floor, String base) {
    final names = {for (final r in floor.rooms) r.name.toLowerCase()};
    if (!names.contains(base.toLowerCase())) return base;
    var n = 2;
    while (names.contains('$base $n'.toLowerCase())) {
      n++;
    }
    return '$base $n';
  }

  void _updateRoom(String id, PlanRoom Function(PlanRoom) change) {
    final f = floor;
    _applyFloor(f.copyWith(rooms: [for (final r in f.rooms) r.id == id ? change(r) : r]));
  }

  /// Drags a room by a distance in feet. What is drawn in the room moves
  /// with it. Call [settleRoom] when the finger lifts.
  void moveRoom(String id, Offset delta) {
    final f = floor;
    if (f.room(id) == null) return;
    _applyFloor(
      f.copyWith(
        rooms: [for (final r in f.rooms) r.id == id ? r.copyWith(x: r.x + delta.dx, y: r.y + delta.dy) : r],
        fixtures: [for (final x in f.fixtures) x.room == id ? x.copyWith(x: x.x + delta.dx, y: x.y + delta.dy) : x],
        marks: [for (final m in f.marks) m.room == id ? m.copyWith(x: m.x + delta.dx, y: m.y + delta.dy) : m],
        scopes: [for (final s in f.scopes) s.room == id ? s.copyWith(x: s.x + delta.dx, y: s.y + delta.dy) : s],
      ),
    );
  }

  /// Snaps a room into place against its neighbours (or the grid).
  void settleRoom(String id) {
    final f = floor;
    final room = f.room(id);
    if (room == null) return;
    final snapped = PlanGeometry.snapMove(room, f.rooms.where((r) => r.id != id), snapToRooms: _snapToRooms);
    moveRoom(id, Offset(snapped.x - room.x, snapped.y - room.y));
  }

  /// Drags one corner of a room to [to] (plan feet). The opposite corner
  /// stays put.
  void resizeRoom(String id, PlanCorner corner, Offset to, {double min = 2}) {
    final f = floor;
    final room = f.room(id);
    if (room == null) return;
    final others = f.rooms.where((r) => r.id != id);
    final xs = [
      for (final o in others) ...[o.x, o.right],
    ];
    final ys = [
      for (final o in others) ...[o.y, o.bottom],
    ];
    final px = PlanGeometry.snapEdge(to.dx, xs, snapToRooms: _snapToRooms);
    final py = PlanGeometry.snapEdge(to.dy, ys, snapToRooms: _snapToRooms);
    var left = room.x, top = room.y, right = room.right, bottom = room.bottom;
    switch (corner) {
      case PlanCorner.topLeft:
        left = math.min(px, right - min);
        top = math.min(py, bottom - min);
      case PlanCorner.topRight:
        right = math.max(px, left + min);
        top = math.min(py, bottom - min);
      case PlanCorner.bottomLeft:
        left = math.min(px, right - min);
        bottom = math.max(py, top + min);
      case PlanCorner.bottomRight:
        right = math.max(px, left + min);
        bottom = math.max(py, top + min);
    }
    final w = right - left, h = bottom - top;
    if (room.isPolygon) return _fitRoom(room, Rect.fromLTWH(left, top, w, h));
    final notch = room.notch == null
        ? null
        : RoomNotch(
            corner: room.notch!.corner,
            w: room.notch!.w.clamp(0.5, w - 0.5),
            h: room.notch!.h.clamp(0.5, h - 0.5),
          );
    _updateRoom(id, (r) => r.copyWith(x: left, y: top, w: w, h: h, notch: () => notch));
  }

  void _fitRoom(PlanRoom room, Rect box) {
    final f = floor;
    final after = PlanGeometry.fitBox(room, box);
    _applyFloor(
      f.copyWith(
        rooms: [for (final r in f.rooms) r.id == room.id ? after : r],
        openings: PlanGeometry.stretchOpenings(room, after, f.openings),
      ),
    );
  }

  // ---- corners and walls ----------------------------------------------------

  /// Puts a reshaped room in place and moves its openings onto its new walls.
  void _reshaped(PlanRoom before, PlanRoom after, {required bool sameWalls}) {
    final f = floor;
    _applyFloor(
      f.copyWith(
        rooms: [for (final r in f.rooms) r.id == before.id ? after : r],
        openings: PlanGeometry.refitOpenings(before, after, f.openings, sameWalls: sameWalls),
      ),
    );
  }

  /// Lines a dragged value up with [own] values within half a foot, then
  /// with other rooms' edges (when snapping to rooms), else the grid.
  double _snapValue(double value, Iterable<double> own, Iterable<double> rooms) {
    double? best;
    for (final t in own) {
      final d = t - value;
      if (d.abs() <= 0.5 && (best == null || d.abs() < best.abs())) best = d;
    }
    if (best != null) return value + best;
    return PlanGeometry.snapEdge(value, rooms, snapToRooms: _snapToRooms);
  }

  ({List<double> xs, List<double> ys}) _otherEdges(String id) {
    final xs = <double>[], ys = <double>[];
    for (final o in floor.rooms) {
      if (o.id == id) continue;
      xs.addAll([o.x, o.right]);
      ys.addAll([o.y, o.bottom]);
      if (o.isPolygon) {
        for (final p in PlanGeometry.polygon(o)) {
          xs.add(p.dx);
          ys.add(p.dy);
        }
      }
    }
    return (xs: xs, ys: ys);
  }

  /// Drags corner [index] of a room's outline (see [PlanGeometry.polygon]) to
  /// [to], in plan feet. The corner lines up with the room's other corners,
  /// then with other rooms, then the half-foot grid. With [keepSquare] the
  /// level and upright walls meeting there stay so. A rectangle or an L that
  /// is still one keeps its shape; otherwise the room becomes one drawn by
  /// its corners. Returns the corner's number afterwards (it changes when a
  /// rounded room turns into corners), for the next step of the drag.
  int moveRoomCorner(String id, int index, Offset to) {
    final room = floor.room(id);
    if (room == null) return index;
    final points = PlanGeometry.polygon(room);
    if (index < 0 || index >= points.length) return index;
    final bulges = PlanGeometry.bulgesOf(room);
    final edges = _otherEdges(id);
    // Line up with the room's other corners, but not with a neighbour that
    // follows this corner (it would hold the corner where it already is).
    final corner = points[index];
    final n = points.length;
    bool follows(int i, bool alongX) {
      if (!_keepSquare || (i != (index + 1) % n && i != (index - 1 + n) % n)) return false;
      return alongX ? (points[i].dx - corner.dx).abs() < 1e-6 : (points[i].dy - corner.dy).abs() < 1e-6;
    }

    final snapped = Offset(
      _snapValue(to.dx, [
        for (var i = 0; i < n; i++)
          if (i != index && !follows(i, true)) points[i].dx,
      ], edges.xs),
      _snapValue(to.dy, [
        for (var i = 0; i < n; i++)
          if (i != index && !follows(i, false)) points[i].dy,
      ], edges.ys),
    );
    final moved = PlanGeometry.movedCorner(points, bulges, index, snapped, keepSquare: _keepSquare);
    if (moved == null) return index;
    final after = PlanGeometry.reshape(room, moved, bulges);
    _reshaped(room, after, sameWalls: room.isPolygon);
    if (room.isPolygon || !after.isPolygon) return index;
    return PlanGeometry.shapeOf(room, sharp: PlanGeometry.movedCorners(room, moved)).corners[index];
  }

  /// Drags wall [wall] of a room sideways so it passes under [to] (plan
  /// feet). The walls on either side keep their direction, so dragging a
  /// wall of a rectangle resizes it. Returns the wall's number afterwards.
  int moveRoomWall(String id, int wall, Offset to) {
    final room = floor.room(id);
    if (room == null) return wall;
    final points = PlanGeometry.polygon(room);
    if (wall < 0 || wall >= points.length) return wall;
    final (a, b, _) = PlanGeometry.wall(room, wall);
    final normal = wallNormal(a, b);
    final apex = PlanGeometry.wallMiddle(room, wall);
    var distance = (to - apex).dx * normal.dx + (to - apex).dy * normal.dy;
    final edges = _otherEdges(id);
    if (normal.dx.abs() < 1e-6) {
      // A level wall: line its new height up like a dragged edge.
      final y = a.dy + normal.dy * distance;
      final own = [
        for (var i = 0; i < points.length; i++)
          if (i != wall && i != (wall + 1) % points.length) points[i].dy,
      ];
      distance = (_snapValue(y, own, edges.ys) - a.dy) * normal.dy;
    } else if (normal.dy.abs() < 1e-6) {
      final x = a.dx + normal.dx * distance;
      final own = [
        for (var i = 0; i < points.length; i++)
          if (i != wall && i != (wall + 1) % points.length) points[i].dx,
      ];
      distance = (_snapValue(x, own, edges.xs) - a.dx) * normal.dx;
    } else {
      distance = PlanGeometry.grid(distance, 0.25);
    }
    final moved = PlanGeometry.movedWall(points, wall, distance);
    if (moved == null) return wall;
    final after = PlanGeometry.reshape(room, moved, PlanGeometry.bulgesOf(room));
    _reshaped(room, after, sameWalls: room.isPolygon);
    if (room.isPolygon || !after.isPolygon) return wall;
    return PlanGeometry.shapeOf(room, sharp: PlanGeometry.movedCorners(room, moved)).walls[wall];
  }

  /// Bends wall [wall] of a room so its middle passes under [to]: a curved
  /// wall. Close to straight it snaps straight. Returns the wall's number
  /// afterwards.
  int bendRoomWall(String id, int wall, Offset to) {
    final room = floor.room(id);
    if (room == null) return wall;
    final points = PlanGeometry.polygon(room);
    if (wall < 0 || wall >= points.length) return wall;
    final bulges = PlanGeometry.bulgesOf(room);
    bulges[wall] = PlanGeometry.bulgeToward(points, wall, to);
    final after = PlanGeometry.reshape(room, points, bulges);
    _reshaped(room, after, sameWalls: room.isPolygon);
    if (room.isPolygon || !after.isPolygon) return wall;
    return PlanGeometry.shapeOf(room).walls[wall];
  }

  /// Sets how far wall [wall] bows out of the room, in feet (negative bows it
  /// in, zero straightens it).
  void setWallBulge(String id, int wall, double bulge) {
    final room = floor.room(id);
    if (room == null) return;
    final shape = PlanGeometry.shapeOf(room);
    final count = PlanGeometry.wallCount(room);
    if (wall < 0 || wall >= count) return;
    final index = room.isPolygon ? wall : shape.walls[wall];
    final bulges = [...shape.bulges];
    bulges[index] = bulge;
    final after = room.isPolygon
        ? room.withOutline(shape.points, bulges)
        : PlanGeometry.reshape(room, PlanGeometry.polygon(room), [
            for (var i = 0; i < count; i++) i == wall ? bulge : 0.0,
          ]);
    _reshaped(room, after, sameWalls: room.isPolygon);
  }

  /// Makes every wall of a room straight again.
  void straightenWalls(String id) {
    final room = floor.room(id);
    if (room == null || !room.isPolygon || room.bulges.isEmpty) return;
    _reshaped(room, room.withOutline(PlanGeometry.polygon(room)), sameWalls: true);
  }

  /// Adds a corner in the middle of wall [wall], ready to be dragged. The
  /// room becomes one drawn by its corners. Returns the new corner's number,
  /// or null.
  int? addRoomCorner(String id, int wall) {
    final room = floor.room(id);
    if (room == null) return null;
    final shape = PlanGeometry.shapeOf(room);
    if (wall < 0 || wall >= PlanGeometry.wallCount(room) || shape.points.length >= kMaxRoomCorners) return null;
    final index = room.isPolygon ? wall : shape.walls[wall];
    final (points, bulges) = PlanGeometry.splitWall(shape.points, shape.bulges, index);
    final after = room.withOutline(points, bulges);
    if (identical(after, room)) return null;
    _reshaped(room, after, sameWalls: false);
    return index + 1;
  }

  /// Takes corner [index] away; the walls on either side become one. A room
  /// keeps at least three corners. Returns whether it was removed.
  bool removeRoomCorner(String id, int index) {
    final room = floor.room(id);
    if (room == null) return false;
    if (index < 0 || index >= PlanGeometry.wallCount(room)) return false;
    final shape = PlanGeometry.shapeOf(room, sharp: {index});
    final at = room.isPolygon ? index : shape.corners[index];
    final result = PlanGeometry.withoutCorner(shape.points, shape.bulges, at);
    if (result == null) return false;
    final after = room.withOutline(result.$1, result.$2);
    if (identical(after, room)) return false;
    _reshaped(room, after, sameWalls: false);
    return true;
  }

  /// Sets a room's size in feet, keeping its top left corner where it is.
  /// For when the size is known from a tape or a laser, not judged by eye.
  void setRoomSize(String id, {double? w, double? h, double min = 2}) {
    final room = floor.room(id);
    if (room == null) return;
    final width = math.max(min, w ?? room.w), height = math.max(min, h ?? room.h);
    if (room.isPolygon) return _fitRoom(room, Rect.fromLTWH(room.x, room.y, width, height));
    final notch = room.notch == null
        ? null
        : RoomNotch(
            corner: room.notch!.corner,
            w: room.notch!.w.clamp(0.5, width - 0.5),
            h: room.notch!.h.clamp(0.5, height - 0.5),
          );
    _updateRoom(id, (r) => r.copyWith(w: width, h: height, notch: () => notch));
  }

  /// Adds a copy of a room beside it, with its doors, windows and fixtures.
  /// Marks and removal boxes are findings of the original room and stay there.
  PlanRoom? duplicateRoom(String id) {
    final f = floor;
    final room = f.room(id);
    if (room == null) return null;
    final shift = Offset(room.w, 0);
    final copy = PlanRoom.fromJson({
      ...room.toJson(),
      'id': newPlanId('r'),
      'name': _uniqueName(f, room.name),
      'x': room.x + shift.dx,
      'room_id': null,
      'order': f.rooms.length + 1,
    });
    _applyFloor(
      f.copyWith(
        rooms: [...f.rooms, copy],
        openings: [
          ...f.openings,
          for (final o in f.openings)
            if (o.room == id) PlanOpening.fromJson({...o.toJson(), 'id': newPlanId('o'), 'room': copy.id}),
        ],
        fixtures: [
          ...f.fixtures,
          for (final x in f.fixtures)
            if (x.room == id)
              PlanFixture.fromJson({...x.toJson(), 'id': newPlanId('x'), 'room': copy.id, 'x': x.x + shift.dx}),
        ],
      ),
    );
    select(PlanSelection(PlanElement.room, copy.id));
    return copy;
  }

  /// Adds a floor above the highest one with the same rooms, doors, windows
  /// and fixtures as [floorId] (the current floor when null), and switches to
  /// it. Marks, removal boxes and a picture underneath are not copied.
  String? duplicateFloor({String? floorId, String? name}) {
    final source = floorId == null ? floor : _document.floor(floorId);
    if (source == null) return null;
    final level = _document.floors.map((f) => f.level).fold<int>(-1, math.max) + 1;
    final ids = {for (final r in source.rooms) r.id: newPlanId('r')};
    final copy = PlanFloor(
      id: newPlanId('f'),
      name: name ?? _defaultFloorName(level),
      level: level,
      rooms: [
        for (final r in source.rooms) PlanRoom.fromJson({...r.toJson(), 'id': ids[r.id], 'room_id': null}),
      ],
      openings: [
        for (final o in source.openings)
          if (ids.containsKey(o.room)) PlanOpening.fromJson({...o.toJson(), 'id': newPlanId('o'), 'room': ids[o.room]}),
      ],
      fixtures: [
        for (final x in source.fixtures)
          PlanFixture.fromJson({...x.toJson(), 'id': newPlanId('x'), 'room': ids[x.room]}),
      ],
    );
    _apply(_document.copyWith(floors: [..._document.floors, copy]));
    _floorId = copy.id;
    _selection = null;
    notifyListeners();
    return copy.id;
  }

  /// Turns a room a quarter turn clockwise about its centre.
  void rotateRoom(String id) {
    final f = floor;
    final room = f.room(id);
    if (room == null) return;
    final cx = room.centerX, cy = room.centerY;
    final notch = room.notch == null
        ? null
        : RoomNotch(
            corner: switch (room.notch!.corner) {
              NotchCorner.ne => NotchCorner.se,
              NotchCorner.se => NotchCorner.sw,
              NotchCorner.sw => NotchCorner.nw,
              NotchCorner.nw => NotchCorner.ne,
            },
            w: room.notch!.h,
            h: room.notch!.w,
          );
    final nx = PlanGeometry.grid(cx - room.h / 2), ny = PlanGeometry.grid(cy - room.w / 2);
    final turned = room.isPolygon
        ? room.withOutline([for (final p in room.points) Offset(nx + room.h - p.dy, ny + p.dx)], room.bulges)
        : room.copyWith(x: nx, y: ny, w: room.h, h: room.w, notch: () => notch, corners: room.corners.turned);
    // Openings turn with their wall and keep their distance from its start.
    PlanSide turn(PlanSide s) => switch (s) {
      PlanSide.n => PlanSide.e,
      PlanSide.e => PlanSide.s,
      PlanSide.s => PlanSide.w,
      PlanSide.w => PlanSide.n,
    };
    _applyFloor(
      f.copyWith(
        rooms: [for (final r in f.rooms) r.id == id ? turned : r],
        openings: [
          for (final o in f.openings)
            if (o.room == id)
              o.copyWith(
                side: turn(o.side),
                // n->e and s->w keep direction; e->s and w->n run the other way.
                // On a wall of a room drawn by its corners the wall turns as a whole.
                offset: o.edge != null || o.side.horizontal ? o.offset : math.max(0, room.h - o.offset - o.width),
              )
            else
              o,
        ],
      ),
    );
  }

  /// Whether [rotatePlan] can run: a floor with a picture under it cannot be
  /// turned, because the picture would stay where it was.
  bool get canRotatePlan =>
      _document.floors.any((f) => f.rooms.isNotEmpty) && _document.floors.every((f) => f.backdrop == null);

  /// Turns the whole plan a quarter clockwise: every floor, about the middle
  /// of the active one, so the floors stay lined up. North turns with it.
  void rotatePlan() {
    if (!canRotatePlan) return;
    final rooms = (floor.rooms.isEmpty ? _document.floors.firstWhere((f) => f.rooms.isNotEmpty) : floor).rooms;
    final left = rooms.map((r) => r.x).reduce(math.min), right = rooms.map((r) => r.right).reduce(math.max);
    final top = rooms.map((r) => r.y).reduce(math.min), bottom = rooms.map((r) => r.bottom).reduce(math.max);
    final cx = PlanGeometry.grid((left + right) / 2), cy = PlanGeometry.grid((top + bottom) / 2);
    PlanSide turn(PlanSide s) => switch (s) {
      PlanSide.n => PlanSide.e,
      PlanSide.e => PlanSide.s,
      PlanSide.s => PlanSide.w,
      PlanSide.w => PlanSide.n,
    };
    Offset point(double x, double y) => Offset(cx + cy - y, cy - cx + x);
    Offset corner(double x, double y, double h) => Offset(cx + cy - y - h, cy - cx + x);
    PlanFloor turned(PlanFloor f) {
      final heights = {for (final r in f.rooms) r.id: r.h};
      return f.copyWith(
        rooms: [
          for (final r in f.rooms)
            if (r.isPolygon)
              r.withOutline([for (final p in PlanGeometry.polygon(r)) point(p.dx, p.dy)], r.bulges)
            else
              r.copyWith(
                x: corner(r.x, r.y, r.h).dx,
                y: corner(r.x, r.y, r.h).dy,
                w: r.h,
                h: r.w,
                notch: () => r.notch == null
                    ? null
                    : RoomNotch(
                        corner: switch (r.notch!.corner) {
                          NotchCorner.ne => NotchCorner.se,
                          NotchCorner.se => NotchCorner.sw,
                          NotchCorner.sw => NotchCorner.nw,
                          NotchCorner.nw => NotchCorner.ne,
                        },
                        w: r.notch!.h,
                        h: r.notch!.w,
                      ),
                corners: r.corners.turned,
              ),
        ],
        openings: [
          for (final o in f.openings)
            o.copyWith(
              side: turn(o.side),
              offset: o.edge != null || o.side.horizontal
                  ? o.offset
                  : math.max(0, (heights[o.room] ?? 0) - o.offset - o.width),
            ),
        ],
        fixtures: [
          for (final x in f.fixtures) x.copyWith(x: point(x.x, x.y).dx, y: point(x.x, x.y).dy, rot: (x.rot + 90) % 360),
        ],
        marks: [for (final m in f.marks) m.copyWith(x: point(m.x, m.y).dx, y: point(m.x, m.y).dy)],
        scopes: [
          for (final s in f.scopes)
            s.copyWith(x: corner(s.x, s.y, s.h).dx, y: corner(s.x, s.y, s.h).dy, w: s.h, h: s.w),
        ],
      );
    }

    final front = _document.front;
    final north = _document.north;
    _apply(
      _document.copyWith(
        north: () => north == null ? null : (north + 270) % 360,
        front: () => front == null ? null : PlanFront(floor: front.floor, room: front.room, side: turn(front.side)),
        floors: [for (final f in _document.floors) turned(f)],
      ),
    );
  }

  /// Sets the compass bearing of the top of the page (0 to 359). Null means
  /// it was not set.
  void setNorth(int? bearing) {
    final next = bearing == null ? null : (bearing % 360 + 360) % 360;
    if (next == _document.north) return;
    _apply(_document.copyWith(north: () => next));
  }

  /// Rounds (or squares, with zero) the corners of a room.
  void setRoomCorners(String id, RoomCorners corners) => _updateRoom(id, (r) => r.copyWith(corners: corners));

  /// Gives a room the name and type of a palette preset, keeping its size.
  void setRoomKind(String id, RoomPreset preset) {
    final f = floor;
    final others = f.copyWith(
      rooms: [
        for (final r in f.rooms)
          if (r.id != id) r,
      ],
    );
    _updateRoom(id, (r) => r.copyWith(name: _uniqueName(others, preset.label), type: preset.type));
  }

  /// Turns a finger-drawn outline (plan feet) into a room: a rectangle, or an
  /// L when one corner of the outline is clearly cut away. The room is
  /// selected, ready to be corrected by its handles. Returns null when the
  /// stroke is too small to mean a room.
  PlanRoom? addSketchedRoom(List<Offset> stroke, {String name = 'Room'}) {
    final sketch = PlanSketch.recognize(stroke);
    if (sketch == null) return null;
    final f = floor;
    var room = PlanRoom(
      id: newPlanId('r'),
      name: _uniqueName(f, name),
      x: sketch.box.left,
      y: sketch.box.top,
      w: sketch.box.width,
      h: sketch.box.height,
      shape: sketch.notch == null ? RoomShape.rect : RoomShape.l,
      notch: sketch.notch,
      order: f.rooms.length + 1,
    );
    room = PlanGeometry.snapMove(room, f.rooms, snapToRooms: _snapToRooms);
    _applyFloor(f.copyWith(rooms: [...f.rooms, room]));
    select(PlanSelection(PlanElement.room, room.id));
    return room;
  }

  void renameRoom(String id, String name) {
    if (name.trim().isEmpty) return;
    _updateRoom(id, (r) => r.copyWith(name: name.trim()));
  }

  /// Marks a room as not assessed (or clears that with null).
  void setRoomAccess(String id, RoomAccess? access) => _updateRoom(id, (r) => r.copyWith(access: () => access));

  /// Ties a drawn room to the host app's own room record.
  void linkRoom(String id, int? roomId) => _updateRoom(id, (r) => r.copyWith(roomId: () => roomId));

  /// Accepts a room proposed by an import.
  void confirmRoom(String id) => _updateRoom(id, (r) => r.copyWith(confirmed: true));

  /// Rooms on the active floor still waiting to be accepted.
  int get unconfirmedRooms => floor.rooms.where((r) => !r.confirmed).length;

  /// Accepts every proposed room on the active floor.
  void confirmAllRooms() {
    final f = floor;
    if (f.rooms.every((r) => r.confirmed)) return;
    _applyFloor(f.copyWith(rooms: [for (final r in f.rooms) r.confirmed ? r : r.copyWith(confirmed: true)]));
  }

  /// Suggested removal boxes on the active floor that nobody has confirmed.
  int get suggestedScopes => floor.scopes.where((s) => s.status == ScopeStatus.suggested).length;

  /// Moves a room within the walk order (positions are zero-based).
  void reorderRoom(int from, int to) => _applyFloor(PlanGeometry.reorder(floor, from, to));

  // ---- front door and walk order -------------------------------------------

  /// Sets the front entry and renumbers every floor's walk order from it.
  void setFront(String roomId, PlanSide side) {
    final front = PlanFront(floor: _floorId, room: roomId, side: side);
    _apply(
      _document.copyWith(
        front: () => front,
        floors: [for (final f in _document.floors) PlanGeometry.assignWalkOrder(f, front)],
      ),
    );
  }

  /// Renumbers the active floor's walk order from the front entry.
  void renumber() => _applyFloor(PlanGeometry.assignWalkOrder(floor, _document.front));

  // ---- openings -------------------------------------------------------------

  /// Puts an opening on the wall nearest to [at]. Returns null when the tap
  /// was not near a wall.
  PlanOpening? addOpening(OpeningType type, Offset at, {String? reason, double tolerance = 1.5}) {
    final f = floor;
    final wall = PlanGeometry.nearestWall(f, at, tolerance: tolerance);
    if (wall == null) return null;
    final length = wall.edge != null
        ? PlanGeometry.wallLengthOf(wall.room, wall.edge!)
        : (wall.side.horizontal ? wall.room.w : wall.room.h);
    final width = math.min(defaultOpeningWidth(type), length);
    final offset = PlanGeometry.grid((wall.along - width / 2).clamp(0.0, length - width), 0.25);
    final opening = PlanOpening(
      id: newPlanId('o'),
      type: type,
      room: wall.room.id,
      side: wall.side,
      edge: wall.edge,
      offset: offset,
      width: width,
      reason: type == OpeningType.inaccessible ? (reason ?? 'other') : null,
    );
    _applyFloor(f.copyWith(openings: [...f.openings, opening]));
    select(PlanSelection(PlanElement.opening, opening.id));
    return opening;
  }

  /// Slides an opening along its wall so its centre sits nearest to [to].
  void slideOpening(String id, Offset to) {
    final f = floor;
    _applyFloor(
      f.copyWith(
        openings: [
          for (final o in f.openings)
            if (o.id == id) _slid(o, f, to) else o,
        ],
      ),
    );
  }

  static PlanOpening _slid(PlanOpening o, PlanFloor f, Offset to) {
    final room = f.room(o.room);
    if (room == null) return o;
    final edge = o.edge;
    if (room.isPolygon && edge != null && edge < room.points.length) {
      final (a, b, bulge) = PlanGeometry.wall(room, edge);
      final length = wallLength(a, b, bulge);
      final along = nearestOnWall(to, a, b, bulge).t * length;
      return o.copyWith(
        offset: PlanGeometry.grid((along - o.width / 2).clamp(0.0, math.max(0.0, length - o.width)), 0.25),
      );
    }
    final length = o.side.horizontal ? room.w : room.h;
    final along = o.side.horizontal ? to.dx - room.x : to.dy - room.y;
    return o.copyWith(
      offset: PlanGeometry.grid((along - o.width / 2).clamp(0.0, math.max(0.0, length - o.width)), 0.25),
    );
  }

  void updateOpening(String id, PlanOpening Function(PlanOpening) change) {
    final f = floor;
    _applyFloor(f.copyWith(openings: [for (final o in f.openings) o.id == id ? change(o) : o]));
  }

  // ---- fixtures -------------------------------------------------------------

  PlanFixture addFixture(FixtureType type, Offset at) {
    final f = floor;
    final fixture = PlanFixture(
      id: newPlanId('x'),
      type: type,
      room: PlanGeometry.roomAt(f, at)?.id,
      x: PlanGeometry.grid(at.dx, 0.25),
      y: PlanGeometry.grid(at.dy, 0.25),
    );
    _applyFloor(f.copyWith(fixtures: [...f.fixtures, fixture]));
    select(PlanSelection(PlanElement.fixture, fixture.id));
    return fixture;
  }

  void moveFixture(String id, Offset delta) {
    final f = floor;
    _applyFloor(
      f.copyWith(
        fixtures: [
          for (final x in f.fixtures)
            if (x.id == id)
              x.copyWith(
                x: x.x + delta.dx,
                y: x.y + delta.dy,
                room: () => PlanGeometry.roomAt(f, Offset(x.x + delta.dx, x.y + delta.dy))?.id,
              )
            else
              x,
        ],
      ),
    );
  }

  void rotateFixture(String id) {
    final f = floor;
    _applyFloor(
      f.copyWith(fixtures: [for (final x in f.fixtures) x.id == id ? x.copyWith(rot: (x.rot + 90) % 360) : x]),
    );
  }

  // ---- marks ----------------------------------------------------------------

  /// The label a new sample mark gets: the type's code and the next free
  /// number across the whole plan (`A1`, `A2`, `WC1`).
  String nextSampleLabel(String type) {
    final code = catalog.samples[type]?.code ?? '';
    var highest = 0;
    for (final f in _document.floors) {
      for (final m in f.marks) {
        if (m.kind == MarkKind.sample && m.type == type && m.label.startsWith(code)) {
          highest = math.max(highest, int.tryParse(m.label.substring(code.length)) ?? 0);
        }
      }
    }
    return '$code${highest + 1}';
  }

  /// Drops a mark at [at]. A point outside every room becomes an outdoor
  /// sample (or an unplaced finding).
  PlanMark addMark(MarkKind kind, String type, Offset at) {
    final f = floor;
    final room = PlanGeometry.roomAt(f, at);
    final mark = PlanMark(
      id: newPlanId('m'),
      kind: kind,
      type: type,
      label: kind == MarkKind.sample ? nextSampleLabel(type) : '',
      room: room?.id,
      x: at.dx,
      y: at.dy,
      outdoor: kind == MarkKind.sample && room == null,
    );
    _applyFloor(f.copyWith(marks: [...f.marks, mark]));
    select(PlanSelection(PlanElement.mark, mark.id));
    return mark;
  }

  void moveMark(String id, Offset delta) {
    final f = floor;
    _applyFloor(
      f.copyWith(
        marks: [
          for (final m in f.marks)
            if (m.id == id) _movedMark(m, f, delta) else m,
        ],
      ),
    );
  }

  static PlanMark _movedMark(PlanMark m, PlanFloor f, Offset delta) {
    final at = Offset(m.x + delta.dx, m.y + delta.dy);
    final room = PlanGeometry.roomAt(f, at);
    return m.copyWith(x: at.dx, y: at.dy, room: () => room?.id, outdoor: m.kind == MarkKind.sample && room == null);
  }

  /// Replaces a mark, for example after the host filled in its details.
  void updateMark(PlanMark mark) {
    final f = floor;
    _applyFloor(f.copyWith(marks: [for (final m in f.marks) m.id == mark.id ? mark : m]));
  }

  // ---- removal boxes --------------------------------------------------------

  /// Adds a confirmed box: over the whole room when the tap lands in one,
  /// otherwise a small box around the point.
  PlanScope addScope(String type, Offset at) {
    final f = floor;
    final room = PlanGeometry.roomAt(f, at);
    final scope = room != null && type == 'containment'
        ? PlanScope(
            id: newPlanId('s'),
            type: type,
            x: room.x,
            y: room.y,
            w: room.w,
            h: room.h,
            room: room.id,
            status: ScopeStatus.confirmed,
          )
        : PlanScope(
            id: newPlanId('s'),
            type: type,
            x: PlanGeometry.grid(at.dx - 2),
            y: PlanGeometry.grid(at.dy - 2),
            w: 4,
            h: 4,
            room: room?.id,
            status: ScopeStatus.confirmed,
          );
    _applyFloor(f.copyWith(scopes: [...f.scopes, scope]));
    select(PlanSelection(PlanElement.scope, scope.id));
    return scope;
  }

  void _updateScope(String id, PlanScope Function(PlanScope) change) {
    final f = floor;
    _applyFloor(f.copyWith(scopes: [for (final s in f.scopes) s.id == id ? change(s) : s]));
  }

  void moveScope(String id, Offset delta) => _updateScope(id, (s) => s.copyWith(x: s.x + delta.dx, y: s.y + delta.dy));

  void settleScope(String id) =>
      _updateScope(id, (s) => s.copyWith(x: PlanGeometry.grid(s.x), y: PlanGeometry.grid(s.y)));

  void resizeScope(String id, PlanCorner corner, Offset to, {double min = 1}) {
    _updateScope(id, (s) {
      var left = s.x, top = s.y, right = s.x + s.w, bottom = s.y + s.h;
      final px = PlanGeometry.grid(to.dx), py = PlanGeometry.grid(to.dy);
      switch (corner) {
        case PlanCorner.topLeft:
          left = math.min(px, right - min);
          top = math.min(py, bottom - min);
        case PlanCorner.topRight:
          right = math.max(px, left + min);
          top = math.min(py, bottom - min);
        case PlanCorner.bottomLeft:
          left = math.min(px, right - min);
          bottom = math.max(py, top + min);
        case PlanCorner.bottomRight:
          right = math.max(px, left + min);
          bottom = math.max(py, top + min);
      }
      return s.copyWith(x: left, y: top, w: right - left, h: bottom - top);
    });
  }

  /// Accepts a suggested box: only confirmed boxes are printed.
  void confirmScope(String id) => _updateScope(id, (s) => s.copyWith(status: ScopeStatus.confirmed));

  void setScopeType(String id, String type) => _updateScope(id, (s) => s.copyWith(type: type));

  /// Adds draft boxes from the fixed rules in [PlanScopeRules]. Returns how
  /// many were added.
  int suggestScopes() {
    final f = floor;
    final suggestions = PlanScopeRules.suggest(f);
    if (suggestions.isEmpty) return 0;
    _applyFloor(f.copyWith(scopes: [...f.scopes, ...suggestions]));
    return suggestions.length;
  }

  // ---- delete ---------------------------------------------------------------

  /// Removes the selected element. Removing a room also removes its
  /// openings; marks and fixtures stay on the plan, unattached.
  void deleteSelected() {
    final selection = _selection;
    if (selection == null) return;
    final f = floor;
    final id = selection.id;
    final next = switch (selection.element) {
      PlanElement.room => f.copyWith(
        rooms: [
          for (final r in f.rooms)
            if (r.id != id) r,
        ],
        openings: [
          for (final o in f.openings)
            if (o.room != id) o,
        ],
        fixtures: [for (final x in f.fixtures) x.room == id ? x.copyWith(room: () => null) : x],
        marks: [for (final m in f.marks) m.room == id ? m.copyWith(room: () => null) : m],
      ),
      PlanElement.opening => f.copyWith(
        openings: [
          for (final o in f.openings)
            if (o.id != id) o,
        ],
      ),
      PlanElement.fixture => f.copyWith(
        fixtures: [
          for (final x in f.fixtures)
            if (x.id != id) x,
        ],
      ),
      PlanElement.mark => f.copyWith(
        marks: [
          for (final m in f.marks)
            if (m.id != id) m,
        ],
      ),
      PlanElement.scope => f.copyWith(
        scopes: [
          for (final s in f.scopes)
            if (s.id != id) s,
        ],
      ),
    };
    var document = _document.withFloor(next);
    if (selection.element == PlanElement.room && document.front?.room == id) {
      document = document.copyWith(front: () => null);
    }
    _selection = null;
    _apply(document);
    notifyListeners();
  }
}
