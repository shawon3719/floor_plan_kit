import 'dart:math' as math;
import 'dart:ui' show Offset, Path, Radius, Rect;

import 'model.dart';

/// Geometry of a plan: outlines, walls, snapping and the walk order. Pure
/// functions over the model, in plan feet.
abstract final class PlanGeometry {
  /// Corner points of a room, clockwise from its top-left.
  static List<Offset> polygon(PlanRoom r) {
    final n = r.shape == RoomShape.l ? r.notch : null;
    if (n == null) {
      return [Offset(r.x, r.y), Offset(r.right, r.y), Offset(r.right, r.bottom), Offset(r.x, r.bottom)];
    }
    return switch (n.corner) {
      NotchCorner.ne => [
        Offset(r.x, r.y),
        Offset(r.right - n.w, r.y),
        Offset(r.right - n.w, r.y + n.h),
        Offset(r.right, r.y + n.h),
        Offset(r.right, r.bottom),
        Offset(r.x, r.bottom),
      ],
      NotchCorner.nw => [
        Offset(r.x + n.w, r.y),
        Offset(r.right, r.y),
        Offset(r.right, r.bottom),
        Offset(r.x, r.bottom),
        Offset(r.x, r.y + n.h),
        Offset(r.x + n.w, r.y + n.h),
      ],
      NotchCorner.se => [
        Offset(r.x, r.y),
        Offset(r.right, r.y),
        Offset(r.right, r.bottom - n.h),
        Offset(r.right - n.w, r.bottom - n.h),
        Offset(r.right - n.w, r.bottom),
        Offset(r.x, r.bottom),
      ],
      NotchCorner.sw => [
        Offset(r.x, r.y),
        Offset(r.right, r.y),
        Offset(r.right, r.bottom),
        Offset(r.x + n.w, r.bottom),
        Offset(r.x + n.w, r.bottom - n.h),
        Offset(r.x, r.bottom - n.h),
      ],
    };
  }

  static Rect rect(PlanRoom r) => Rect.fromLTWH(r.x, r.y, r.w, r.h);

  /// The room's outline as a closed path, with its rounded corners.
  /// [transform] maps plan feet to wherever it is drawn; [scale] is how many
  /// of those units a foot is.
  static Path outline(PlanRoom r, {Offset Function(Offset)? transform, double scale = 1}) {
    final points = polygon(r);
    Offset at(Offset p) => transform == null ? p : transform(p);
    final corners = {
      Offset(r.x, r.y): NotchCorner.nw,
      Offset(r.right, r.y): NotchCorner.ne,
      Offset(r.right, r.bottom): NotchCorner.se,
      Offset(r.x, r.bottom): NotchCorner.sw,
    };
    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      final before = points[(i - 1 + points.length) % points.length];
      final after = points[(i + 1) % points.length];
      final corner = corners[p];
      var radius = corner == null ? 0.0 : r.cornerRadius(corner);
      // Never round past the middle of either wall that meets here.
      radius = math.min(radius, math.min((p - before).distance, (after - p).distance) / 2);
      if (radius <= 0) {
        i == 0 ? path.moveTo(at(p).dx, at(p).dy) : path.lineTo(at(p).dx, at(p).dy);
        continue;
      }
      final from = at(p + (before - p) / (before - p).distance * radius);
      final to = at(p + (after - p) / (after - p).distance * radius);
      i == 0 ? path.moveTo(from.dx, from.dy) : path.lineTo(from.dx, from.dy);
      path.arcToPoint(to, radius: Radius.circular(radius * scale));
    }
    return path..close();
  }

  /// Whether a point lies inside the room's outline.
  static bool contains(PlanRoom r, Offset p) {
    if (p.dx < r.x || p.dx > r.right || p.dy < r.y || p.dy > r.bottom) return false;
    final n = r.shape == RoomShape.l ? r.notch : null;
    if (n == null) return true;
    final inNotchX = switch (n.corner) {
      NotchCorner.ne || NotchCorner.se => p.dx > r.right - n.w,
      _ => p.dx < r.x + n.w,
    };
    final inNotchY = switch (n.corner) {
      NotchCorner.ne || NotchCorner.nw => p.dy < r.y + n.h,
      _ => p.dy > r.bottom - n.h,
    };
    return !(inNotchX && inNotchY);
  }

  /// The topmost room under a point, or null.
  static PlanRoom? roomAt(PlanFloor floor, Offset p) {
    for (final room in floor.rooms.reversed) {
      if (contains(room, p)) return room;
    }
    return null;
  }

  /// The stretch of wall an opening occupies, as its two ends.
  static (Offset, Offset)? openingSegment(PlanOpening o, PlanFloor floor) {
    final r = floor.room(o.room);
    if (r == null) return null;
    final length = o.side.horizontal ? r.w : r.h;
    final from = o.offset.clamp(0.0, math.max(0.0, length - 0.5));
    final to = math.min(length, from + o.width);
    return switch (o.side) {
      PlanSide.n => (Offset(r.x + from, r.y), Offset(r.x + to, r.y)),
      PlanSide.s => (Offset(r.x + from, r.bottom), Offset(r.x + to, r.bottom)),
      PlanSide.w => (Offset(r.x, r.y + from), Offset(r.x, r.y + to)),
      PlanSide.e => (Offset(r.right, r.y + from), Offset(r.right, r.y + to)),
    };
  }

  /// Unit vector pointing from a side into the room.
  static Offset inward(PlanSide side) => switch (side) {
    PlanSide.n => const Offset(0, 1),
    PlanSide.s => const Offset(0, -1),
    PlanSide.w => const Offset(1, 0),
    PlanSide.e => const Offset(-1, 0),
  };

  /// The wall nearest to a point, if one is within [tolerance] feet: the
  /// room, its side, and how far along the side the point falls.
  static ({PlanRoom room, PlanSide side, double along})? nearestWall(
    PlanFloor floor,
    Offset p, {
    double tolerance = 1.5,
  }) {
    ({PlanRoom room, PlanSide side, double along})? best;
    var bestDistance = tolerance;
    for (final r in floor.rooms) {
      final candidates = <(PlanSide, double, double)>[
        if (p.dx >= r.x - tolerance && p.dx <= r.right + tolerance) ...[
          (PlanSide.n, (p.dy - r.y).abs(), p.dx - r.x),
          (PlanSide.s, (p.dy - r.bottom).abs(), p.dx - r.x),
        ],
        if (p.dy >= r.y - tolerance && p.dy <= r.bottom + tolerance) ...[
          (PlanSide.w, (p.dx - r.x).abs(), p.dy - r.y),
          (PlanSide.e, (p.dx - r.right).abs(), p.dy - r.y),
        ],
      ];
      for (final (side, distance, along) in candidates) {
        // Prefer the room the point is inside of when two rooms share a wall.
        final inside = contains(r, p) ? 0.01 : 0.0;
        if (distance - inside < bestDistance) {
          bestDistance = distance - inside;
          best = (room: r, side: side, along: along);
        }
      }
    }
    return best;
  }

  /// The other room on a shared wall, if the opening sits on one.
  static PlanRoom? neighbourThrough(PlanOpening o, PlanFloor floor) {
    final segment = openingSegment(o, floor);
    if (segment == null) return null;
    final mid = Offset((segment.$1.dx + segment.$2.dx) / 2, (segment.$1.dy + segment.$2.dy) / 2);
    final outside = mid - inward(o.side) * 0.5;
    for (final r in floor.rooms) {
      if (r.id != o.room && contains(r, outside)) return r;
    }
    return null;
  }

  /// Bounds of everything on a floor, or a small default box when empty.
  ///
  /// Pass the document's [front] so the "FRONT" marker outside that wall has
  /// room when the floor is fitted to a screen or a picture.
  static Rect bounds(PlanFloor floor, {PlanFront? front}) {
    Rect? box;
    void add(Rect r) => box = box == null ? r : box!.expandToInclude(r);
    for (final r in floor.rooms) {
      add(rect(r));
    }
    for (final m in floor.marks) {
      add(Rect.fromCircle(center: Offset(m.x, m.y), radius: 0.5));
    }
    for (final s in floor.scopes) {
      add(Rect.fromLTWH(s.x, s.y, s.w, s.h));
    }
    final b = floor.backdrop;
    if (b != null) add(Rect.fromLTWH(b.x, b.y, b.w, b.h));
    if (front != null && front.floor == floor.id && (b == null || b.showRooms)) {
      for (final r in floor.rooms) {
        if (r.id != front.room) continue;
        const reach = 3.0;
        add(switch (front.side) {
          PlanSide.n => Rect.fromLTWH(r.centerX, r.y - reach, 0, reach),
          PlanSide.s => Rect.fromLTWH(r.centerX, r.bottom, 0, reach),
          PlanSide.w => Rect.fromLTWH(r.x - reach, r.centerY, reach, 0),
          PlanSide.e => Rect.fromLTWH(r.right, r.centerY, reach, 0),
        });
      }
    }
    return box ?? const Rect.fromLTWH(0, 0, 20, 16);
  }

  // ---- snapping -------------------------------------------------------------

  /// Rounds to the half-foot grid.
  static double grid(double value, [double step = 0.5]) => (value / step).round() * step;

  /// Moves a room so its edges line up with a neighbour's when they come
  /// within [threshold] feet, otherwise lands it on the grid.
  static PlanRoom snapMove(
    PlanRoom room,
    Iterable<PlanRoom> others, {
    double threshold = 0.9,
    bool snapToRooms = true,
  }) {
    var x = grid(room.x);
    var y = grid(room.y);
    if (snapToRooms) {
      final dx = _bestSnap(
        [room.x, room.right],
        [
          for (final o in others) ...[o.x, o.right],
        ],
        threshold,
      );
      final dy = _bestSnap(
        [room.y, room.bottom],
        [
          for (final o in others) ...[o.y, o.bottom],
        ],
        threshold,
      );
      if (dx != null) x = room.x + dx;
      if (dy != null) y = room.y + dy;
    }
    return room.copyWith(x: x, y: y);
  }

  /// Snaps one moving edge value (while resizing) to neighbours or the grid.
  static double snapEdge(double value, Iterable<double> targets, {double threshold = 0.9, bool snapToRooms = true}) {
    if (snapToRooms) {
      final delta = _bestSnap([value], targets, threshold);
      if (delta != null) return value + delta;
    }
    return grid(value);
  }

  static double? _bestSnap(List<double> moving, Iterable<double> targets, double threshold) {
    double? best;
    for (final m in moving) {
      for (final t in targets) {
        final d = t - m;
        if (d.abs() <= threshold && (best == null || d.abs() < best.abs())) best = d;
      }
    }
    return best;
  }

  /// A spot for a new room: against the right-hand side of the plan, top
  /// aligned, so rooms added one after another form a row to tidy up.
  static Offset placeBeside(PlanFloor floor, double w, double h, {Offset? near}) {
    if (floor.rooms.isEmpty) return near ?? Offset.zero;
    final box = Rect.fromLTRB(
      floor.rooms.map((r) => r.x).reduce(math.min),
      floor.rooms.map((r) => r.y).reduce(math.min),
      floor.rooms.map((r) => r.right).reduce(math.max),
      floor.rooms.map((r) => r.bottom).reduce(math.max),
    );
    return Offset(box.right, box.top);
  }

  // ---- walk order -----------------------------------------------------------

  /// Numbers a floor's rooms in the order they are walked: the entry room
  /// first, then clockwise around the floor starting to the left of the way
  /// in. Without a front entry on this floor the bottom edge of the page
  /// stands in for the front.
  static PlanFloor assignWalkOrder(PlanFloor floor, PlanFront? front) {
    if (floor.rooms.isEmpty) return floor;
    final box = Rect.fromLTRB(
      floor.rooms.map((r) => r.x).reduce(math.min),
      floor.rooms.map((r) => r.y).reduce(math.min),
      floor.rooms.map((r) => r.right).reduce(math.max),
      floor.rooms.map((r) => r.bottom).reduce(math.max),
    );
    final centre = box.center;
    final entry = front != null && front.floor == floor.id ? floor.room(front.room) : null;
    final door = entry == null
        ? Offset(centre.dx, box.bottom)
        : switch (front!.side) {
            PlanSide.n => Offset(entry.centerX, entry.y),
            PlanSide.s => Offset(entry.centerX, entry.bottom),
            PlanSide.w => Offset(entry.x, entry.centerY),
            PlanSide.e => Offset(entry.right, entry.centerY),
          };
    // Screen angles grow clockwise because y points down.
    final start = math.atan2(door.dy - centre.dy, door.dx - centre.dx);
    double sweep(PlanRoom r) {
      final angle = math.atan2(r.centerY - centre.dy, r.centerX - centre.dx);
      var delta = (angle - start) % (2 * math.pi);
      if (delta < 0) delta += 2 * math.pi;
      return delta;
    }

    final ordered = [...floor.rooms]
      ..sort((a, b) {
        if (a.id == entry?.id) return -1;
        if (b.id == entry?.id) return 1;
        final byAngle = sweep(a).compareTo(sweep(b));
        if (byAngle.abs() > 0) return byAngle;
        final da = (Offset(a.centerX, a.centerY) - door).distance;
        final db = (Offset(b.centerX, b.centerY) - door).distance;
        return da.compareTo(db);
      });
    final position = {for (var i = 0; i < ordered.length; i++) ordered[i].id: i + 1};
    return floor.copyWith(rooms: [for (final r in floor.rooms) r.copyWith(order: () => position[r.id])]);
  }

  /// Moves a room within the walk order and renumbers the rest.
  static PlanFloor reorder(PlanFloor floor, int from, int to) {
    final ordered = floor.walkOrder;
    if (from < 0 || from >= ordered.length) return floor;
    final moved = ordered.removeAt(from);
    ordered.insert(to.clamp(0, ordered.length), moved);
    final position = {for (var i = 0; i < ordered.length; i++) ordered[i].id: i + 1};
    return floor.copyWith(rooms: [for (final r in floor.rooms) r.copyWith(order: () => position[r.id])]);
  }
}
