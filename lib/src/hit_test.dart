import 'dart:ui' show Offset, Rect;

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

/// Screen radius around a wall's middle dot that picks it.
const double kPlanWallHandleReach = 14;

/// Finds the element under [screen], topmost first: a handle of the selected
/// box, then marks, fixtures, openings, removal boxes and finally rooms.
PlanHit hitTestPlan(
  PlanFloor floor,
  PlanViewport viewport,
  Offset screen, {
  PlanSelection? selection,
  bool marks = true,
  bool scopes = true,
  bool fixtures = true,
}) {
  final scale = viewport.scale;

  // Handles win over everything, with a finger-sized target: the corners
  // of the selected room where they really are, then its walls' middles.
  Rect? selectedBox;
  if (selection?.element == PlanElement.room) {
    final room = floor.room(selection!.id);
    if (room != null) {
      const reach = kPlanHandleSize / 2;
      final corners = PlanGeometry.polygon(room);
      int? nearest;
      var best = reach;
      for (var i = 0; i < corners.length; i++) {
        final distance = (viewport.toScreen(corners[i]) - screen).distance;
        if (distance <= best) {
          best = distance;
          nearest = i;
        }
      }
      if (nearest != null) return PlanHit(selection: selection, corner: nearest);
      var bestWall = kPlanWallHandleReach;
      int? wall;
      for (var i = 0; i < corners.length; i++) {
        final distance = (viewport.toScreen(PlanGeometry.wallMiddle(room, i)) - screen).distance;
        if (distance <= bestWall) {
          bestWall = distance;
          wall = i;
        }
      }
      if (wall != null) return PlanHit(selection: selection, wall: wall);
    }
  } else if (selection?.element == PlanElement.scope) {
    for (final s in floor.scopes) {
      if (s.id == selection!.id) {
        selectedBox = Rect.fromPoints(
          viewport.toScreen(Offset(s.x, s.y)),
          viewport.toScreen(Offset(s.x + s.w, s.y + s.h)),
        );
      }
    }
  }
  if (selectedBox != null) {
    const reach = kPlanHandleSize / 2;
    final corners = {
      PlanCorner.topLeft: selectedBox.topLeft,
      PlanCorner.topRight: selectedBox.topRight,
      PlanCorner.bottomLeft: selectedBox.bottomLeft,
      PlanCorner.bottomRight: selectedBox.bottomRight,
    };
    for (final entry in corners.entries) {
      if ((entry.value - screen).distance <= reach) {
        return PlanHit(selection: selection, handle: entry.key);
      }
    }
  }

  if (marks) {
    for (final (mark, shift) in spreadMarks(floor.marks, viewport).reversed) {
      final at = viewport.toScreen(Offset(mark.x, mark.y)) + Offset(shift, 0);
      if ((at - screen).distance <= kPlanMarkRadius + 8) {
        return PlanHit(selection: PlanSelection(PlanElement.mark, mark.id));
      }
    }
  }
  if (fixtures) {
    for (final fixture in floor.fixtures.reversed) {
      final at = viewport.toScreen(Offset(fixture.x, fixture.y));
      if ((at - screen).distance <= (1.5 * scale).clamp(16.0, 40.0)) {
        return PlanHit(selection: PlanSelection(PlanElement.fixture, fixture.id));
      }
    }
  }
  for (final opening in floor.openings.reversed) {
    final segment = PlanGeometry.openingSegment(opening, floor);
    if (segment == null) continue;
    if (_distanceToSegment(screen, viewport.toScreen(segment.$1), viewport.toScreen(segment.$2)) <= 14) {
      return PlanHit(selection: PlanSelection(PlanElement.opening, opening.id));
    }
  }
  final plan = viewport.toPlan(screen);
  if (scopes) {
    // Smallest box first, so a removal box inside a containment box can be picked.
    final ordered = [...floor.scopes]..sort((a, b) => (a.w * a.h).compareTo(b.w * b.h));
    for (final scope in ordered) {
      if (Rect.fromLTWH(scope.x, scope.y, scope.w, scope.h).contains(plan)) {
        return PlanHit(selection: PlanSelection(PlanElement.scope, scope.id));
      }
    }
  }
  final room = PlanGeometry.roomAt(floor, plan);
  if (room != null) return PlanHit(selection: PlanSelection(PlanElement.room, room.id));
  return PlanHit.none;
}

double _distanceToSegment(Offset p, Offset a, Offset b) {
  final ab = b - a;
  final lengthSquared = ab.dx * ab.dx + ab.dy * ab.dy;
  if (lengthSquared == 0) return (p - a).distance;
  final t = (((p.dx - a.dx) * ab.dx + (p.dy - a.dy) * ab.dy) / lengthSquared).clamp(0.0, 1.0);
  return (p - (a + ab * t)).distance;
}
