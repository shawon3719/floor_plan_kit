import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import 'catalog.dart';
import 'controller.dart';
import 'geometry.dart';
import 'model.dart';
import 'painter.dart';

/// What lies under a screen point.
class PlanHit {
  final PlanSelection? selection;

  /// Set when the point is on a resize handle of the selected removal box.
  final PlanCorner? handle;

  /// Set when the point is on a corner of the selected room: its number in
  /// [PlanGeometry.polygon].
  final int? corner;

  /// Set when the point is on the middle of a wall of the selected room:
  /// the wall's number (wall `i` runs from corner `i` to the next).
  final int? wall;

  const PlanHit({this.selection, this.handle, this.corner, this.wall});

  static const none = PlanHit();
  bool get isEmpty => selection == null && handle == null && corner == null && wall == null;
}

/// How far a tap reaches, in screen pixels, whatever the zoom: about a
/// fingertip. A tap this close to an item picks it.
const double kPlanTouchRadius = 24;

/// Screen radius around a wall's middle dot that picks it.
const double kPlanWallHandleReach = kPlanTouchRadius;

/// Finds the element under [screen].
///
/// Every distance is measured on screen, so a tap reaches [reach] pixels
/// (a fingertip) at any zoom. In order:
///
/// 1. A handle of the selected room or removal box: its corners, then its
///    walls' middle dots, the nearest one winning.
/// 2. Small things: marks, doors and windows, fixtures. The nearest wins,
///    measured to what is drawn, and each reaches at least [reach] from its
///    middle.
/// 3. Removal boxes (with [scopes]): the smallest one under the finger, else
///    the nearest edge.
/// 4. Rooms: the room under the finger, else the room whose wall is nearest.
PlanHit hitTestPlan(
  PlanFloor floor,
  PlanViewport viewport,
  Offset screen, {
  PlanSelection? selection,
  bool marks = true,
  bool scopes = true,
  bool fixtures = true,
  double reach = kPlanTouchRadius,
}) {
  final handle = _handleAt(floor, viewport, screen, selection, reach);
  if (handle != null) return handle;

  final small = _smallAt(floor, viewport, screen, reach, marks: marks, fixtures: fixtures);
  if (small != null) return PlanHit(selection: small);

  if (scopes) {
    final scope = _scopeAt(floor, viewport, screen, reach);
    if (scope != null) return PlanHit(selection: PlanSelection(PlanElement.scope, scope));
  }

  final room = _roomAt(floor, viewport, screen, reach);
  if (room != null) return PlanHit(selection: PlanSelection(PlanElement.room, room));
  return PlanHit.none;
}

PlanHit? _handleAt(PlanFloor floor, PlanViewport viewport, Offset screen, PlanSelection? selection, double reach) {
  if (selection == null) return null;
  if (selection.element == PlanElement.room) {
    final room = floor.room(selection.id);
    if (room == null) return null;
    final corners = PlanGeometry.polygon(room);
    int? corner, wall;
    var best = reach;
    for (var i = 0; i < corners.length; i++) {
      final distance = (viewport.toScreen(corners[i]) - screen).distance;
      if (distance <= best) {
        best = distance;
        corner = i;
      }
    }
    // A wall's dot wins only when it is nearer than every corner, so on a
    // short wall the finger gets whichever dot it is closest to.
    for (var i = 0; i < corners.length; i++) {
      final distance = (viewport.toScreen(PlanGeometry.wallMiddle(room, i)) - screen).distance;
      if (distance < best) {
        best = distance;
        wall = i;
        corner = null;
      }
    }
    if (corner != null) return PlanHit(selection: selection, corner: corner);
    if (wall != null) return PlanHit(selection: selection, wall: wall);
    return null;
  }
  if (selection.element == PlanElement.scope) {
    for (final s in floor.scopes) {
      if (s.id != selection.id) continue;
      final box = Rect.fromPoints(viewport.toScreen(Offset(s.x, s.y)), viewport.toScreen(Offset(s.x + s.w, s.y + s.h)));
      PlanCorner? nearest;
      var best = reach;
      for (final (corner, at) in [
        (PlanCorner.topLeft, box.topLeft),
        (PlanCorner.topRight, box.topRight),
        (PlanCorner.bottomLeft, box.bottomLeft),
        (PlanCorner.bottomRight, box.bottomRight),
      ]) {
        final distance = (at - screen).distance;
        if (distance <= best) {
          best = distance;
          nearest = corner;
        }
      }
      if (nearest != null) return PlanHit(selection: selection, handle: nearest);
    }
  }
  return null;
}

/// The nearest mark, door, window or fixture within reach. Distances are to
/// the drawn shape (0 on it); a small shape still reaches [reach] from its
/// middle, a big one a little past its edge. On a tie the one drawn on top
/// wins: marks, then openings, then fixtures, later ones first.
PlanSelection? _smallAt(
  PlanFloor floor,
  PlanViewport viewport,
  Offset screen,
  double reach, {
  required bool marks,
  required bool fixtures,
}) {
  PlanSelection? best;
  var bestGap = double.infinity;
  void consider(PlanElement element, String id, double gap, double half) {
    if (gap > math.max(6.0, reach - half)) return;
    if (gap < bestGap) {
      bestGap = gap;
      best = PlanSelection(element, id);
    }
  }

  if (marks) {
    for (final (mark, shift) in spreadMarks(floor.marks, viewport).reversed) {
      final at = viewport.toScreen(Offset(mark.x, mark.y)) + Offset(shift, 0);
      final radius = mark.kind == MarkKind.finding ? 8.5 : math.max(kPlanMarkRadius, 5.5 + mark.label.length * 3.2);
      consider(PlanElement.mark, mark.id, math.max(0, (at - screen).distance - radius), radius);
    }
  }
  for (final opening in floor.openings.reversed) {
    final segment = PlanGeometry.openingSegment(opening, floor);
    if (segment == null) continue;
    final gap = _distanceToSegment(screen, viewport.toScreen(segment.$1), viewport.toScreen(segment.$2));
    consider(PlanElement.opening, opening.id, gap, 0);
  }
  if (fixtures) {
    for (final fixture in floor.fixtures.reversed) {
      var (w, d) = fixtureSize(fixture.type);
      if (fixture.rot == 90 || fixture.rot == 270) (w, d) = (d, w);
      // The size it is drawn at: never smaller than a fingertip's mark.
      final box = Rect.fromCenter(
        center: viewport.toScreen(Offset(fixture.x, fixture.y)),
        width: math.max(16.0, w * viewport.scale),
        height: math.max(14.0, d * viewport.scale),
      );
      consider(PlanElement.fixture, fixture.id, _distanceToRect(screen, box), math.min(box.width, box.height) / 2);
    }
  }
  return best;
}

String? _scopeAt(PlanFloor floor, PlanViewport viewport, Offset screen, double reach) {
  String? inside;
  var insideArea = double.infinity;
  String? near;
  var nearGap = reach;
  for (final scope in floor.scopes) {
    final box = Rect.fromPoints(
      viewport.toScreen(Offset(scope.x, scope.y)),
      viewport.toScreen(Offset(scope.x + scope.w, scope.y + scope.h)),
    );
    final gap = _distanceToRect(screen, box);
    // Smallest box first, so a removal box inside a containment box can be picked.
    if (gap == 0 && scope.w * scope.h < insideArea) {
      insideArea = scope.w * scope.h;
      inside = scope.id;
    } else if (gap > 0 && gap <= nearGap) {
      nearGap = gap;
      near = scope.id;
    }
  }
  return inside ?? near;
}

/// The room under the point (the one drawn on top), else the room with a
/// wall within reach, nearest first.
String? _roomAt(PlanFloor floor, PlanViewport viewport, Offset screen, double reach) {
  final under = PlanGeometry.roomAt(floor, viewport.toPlan(screen));
  if (under != null) return under.id;
  String? near;
  var best = reach;
  for (final room in floor.rooms.reversed) {
    final outline = [for (final p in PlanGeometry.flatOutline(room)) viewport.toScreen(p)];
    for (var i = 0; i < outline.length; i++) {
      final distance = _distanceToSegment(screen, outline[i], outline[(i + 1) % outline.length]);
      if (distance < best) {
        best = distance;
        near = room.id;
      }
    }
  }
  return near;
}

double _distanceToRect(Offset p, Rect r) {
  final dx = math.max(0.0, math.max(r.left - p.dx, p.dx - r.right));
  final dy = math.max(0.0, math.max(r.top - p.dy, p.dy - r.bottom));
  return math.sqrt(dx * dx + dy * dy);
}

double _distanceToSegment(Offset p, Offset a, Offset b) {
  final ab = b - a;
  final lengthSquared = ab.dx * ab.dx + ab.dy * ab.dy;
  if (lengthSquared == 0) return (p - a).distance;
  final t = (((p.dx - a.dx) * ab.dx + (p.dy - a.dy) * ab.dy) / lengthSquared).clamp(0.0, 1.0);
  return (p - (a + ab * t)).distance;
}
