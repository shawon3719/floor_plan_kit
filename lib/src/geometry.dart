import 'dart:math' as math;
import 'dart:ui' show Offset, Path, Radius, Rect;

import 'model.dart';
import 'outline.dart';

/// Geometry of a plan: outlines, walls, snapping and the walk order. Pure
/// functions over the model, in plan feet.
abstract final class PlanGeometry {
  /// Corner points of a room, clockwise from its top-left.
  static List<Offset> polygon(PlanRoom r) {
    if (r.isPolygon) return [for (final p in r.points) Offset(r.x + p.dx, r.y + p.dy)];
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
    if (r.isPolygon) {
      final path = Path();
      final start = at(points.first);
      path.moveTo(start.dx, start.dy);
      for (var i = 0; i < points.length; i++) {
        final a = points[i], b = points[(i + 1) % points.length];
        final to = at(b);
        final arc = wallArc(a, b, r.bulge(i));
        if (arc == null) {
          path.lineTo(to.dx, to.dy);
        } else {
          path.arcToPoint(to, radius: Radius.circular(arc.radius * scale), clockwise: arc.sweep > 0);
        }
      }
      return path..close();
    }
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
    if (r.isPolygon) return _inside(flatOutline(r), p);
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
    return segmentOn(r, o);
  }

  /// The stretch of [r]'s wall an opening occupies.
  static (Offset, Offset) segmentOn(PlanRoom r, PlanOpening o) {
    final edge = o.edge;
    if (r.isPolygon && edge != null && edge < r.points.length) {
      final (a, b, bulge) = wall(r, edge);
      final length = wallLength(a, b, bulge);
      final from = o.offset.clamp(0.0, math.max(0.0, length - 0.5));
      final to = math.min(length, from + o.width);
      if (length <= 0) return (a, b);
      return (wallPoint(a, b, bulge, from / length), wallPoint(a, b, bulge, to / length));
    }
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

  /// Unit vector pointing from an opening's wall into its room, at its middle.
  static Offset openingInward(PlanOpening o, PlanFloor floor) {
    final r = floor.room(o.room);
    final edge = o.edge;
    if (r == null || !r.isPolygon || edge == null || edge >= r.points.length) return inward(o.side);
    final (a, b, bulge) = wall(r, edge);
    final length = wallLength(a, b, bulge);
    if (length <= 0) return inward(o.side);
    final mid = (o.offset + o.width / 2).clamp(0.0, length) / length;
    return wallInward(a, b, bulge, mid);
  }

  // ---- walls of a room --------------------------------------------------------

  /// How many walls (and corners) a room's outline has.
  static int wallCount(PlanRoom r) => polygon(r).length;

  /// Wall [i] of a room: its two ends (clockwise) and its bulge.
  static (Offset, Offset, double) wall(PlanRoom r, int i) {
    final points = polygon(r);
    final n = points.length;
    final k = ((i % n) + n) % n;
    return (points[k], points[(k + 1) % n], r.bulge(k));
  }

  /// The length of wall [i] along its curve.
  static double wallLengthOf(PlanRoom r, int i) {
    final (a, b, bulge) = wall(r, i);
    return wallLength(a, b, bulge);
  }

  /// The length of the wall an opening sits on.
  static double openingWallLength(PlanOpening o, PlanFloor floor) {
    final r = floor.room(o.room);
    if (r == null) return 40;
    final edge = o.edge;
    if (r.isPolygon && edge != null && edge < r.points.length) return wallLengthOf(r, edge);
    return o.side.horizontal ? r.w : r.h;
  }

  /// The middle of wall [i], on its curve.
  static Offset wallMiddle(PlanRoom r, int i) {
    final (a, b, bulge) = wall(r, i);
    return wallPoint(a, b, bulge, 0.5);
  }

  /// Which side of the page a wall faces, judged by its outward normal.
  static PlanSide sideOf(Offset a, Offset b) {
    final n = wallNormal(a, b);
    if (n.dx.abs() > n.dy.abs() + 1e-9) return n.dx > 0 ? PlanSide.e : PlanSide.w;
    return n.dy < 0 ? PlanSide.n : PlanSide.s;
  }

  /// The outline as a list of points, with curved walls broken into short
  /// straight pieces. Rounded corners of a box room are left square.
  static List<Offset> flatOutline(PlanRoom r) {
    final points = polygon(r);
    if (!r.isPolygon) return points;
    return [
      for (var i = 0; i < points.length; i++) ...flattenWall(points[i], points[(i + 1) % points.length], r.bulge(i)),
    ];
  }

  /// The box around the outline, curved walls included.
  static Rect outlineBounds(PlanRoom r) {
    if (!r.isPolygon || r.bulges.isEmpty) return rect(r);
    final points = flatOutline(r);
    var box = Rect.fromPoints(points.first, points.first);
    for (final p in points) {
      box = box.expandToInclude(Rect.fromPoints(p, p));
    }
    return box;
  }

  /// Where a room's name goes: the middle of its outline when that lies
  /// inside the room, otherwise the middle of its box.
  static Offset labelPoint(PlanRoom r) {
    final box = Offset(r.centerX, r.centerY);
    if (!r.isPolygon) return box;
    final points = flatOutline(r);
    var twice = 0.0, cx = 0.0, cy = 0.0;
    for (var i = 0; i < points.length; i++) {
      final a = points[i], b = points[(i + 1) % points.length];
      final cross = a.dx * b.dy - b.dx * a.dy;
      twice += cross;
      cx += (a.dx + b.dx) * cross;
      cy += (a.dy + b.dy) * cross;
    }
    if (twice.abs() < 1e-6) return box;
    final centroid = Offset(cx / (3 * twice), cy / (3 * twice));
    if (contains(r, centroid)) return centroid;
    return contains(r, box) ? box : centroid;
  }

  /// Where the front marker of a room sits on the given side: the middle of
  /// that side, or for a room drawn by its corners the nearest point of its
  /// outline to that.
  static Offset frontPoint(PlanRoom r, PlanSide side) {
    final middle = switch (side) {
      PlanSide.n => Offset(r.centerX, r.y),
      PlanSide.s => Offset(r.centerX, r.bottom),
      PlanSide.w => Offset(r.x, r.centerY),
      PlanSide.e => Offset(r.right, r.centerY),
    };
    if (!r.isPolygon) return middle;
    Offset? best;
    var bestDistance = double.infinity;
    for (var i = 0; i < r.points.length; i++) {
      final (a, b, bulge) = wall(r, i);
      final near = nearestOnWall(middle, a, b, bulge);
      if (near.distance < bestDistance) {
        bestDistance = near.distance;
        best = wallPoint(a, b, bulge, near.t);
      }
    }
    return best ?? middle;
  }

  static bool _inside(List<Offset> polygon, Offset p) {
    var inside = false;
    for (var i = 0, j = polygon.length - 1; i < polygon.length; j = i++) {
      final a = polygon[i], b = polygon[j];
      if ((a.dy > p.dy) != (b.dy > p.dy) && p.dx < (b.dx - a.dx) * (p.dy - a.dy) / (b.dy - a.dy) + a.dx) {
        inside = !inside;
      }
    }
    return inside;
  }

  /// The wall nearest to a point, if one is within [tolerance] feet: the
  /// room, its side, and how far along the side the point falls.
  ///
  /// On a room drawn by its corners [edge] is the wall's number and [along]
  /// is measured along that wall from its first corner.
  static ({PlanRoom room, PlanSide side, double along, int? edge})? nearestWall(
    PlanFloor floor,
    Offset p, {
    double tolerance = 1.5,
  }) {
    ({PlanRoom room, PlanSide side, double along, int? edge})? best;
    var bestDistance = tolerance;
    for (final r in floor.rooms) {
      if (r.isPolygon) {
        final inside = contains(r, p) ? 0.01 : 0.0;
        for (var i = 0; i < r.points.length; i++) {
          final (a, b, bulge) = wall(r, i);
          final near = nearestOnWall(p, a, b, bulge);
          if (near.distance - inside < bestDistance) {
            bestDistance = near.distance - inside;
            best = (room: r, side: sideOf(a, b), along: near.t * wallLength(a, b, bulge), edge: i);
          }
        }
        continue;
      }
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
          best = (room: r, side: side, along: along, edge: null);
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
    final outside = mid - openingInward(o, floor) * 0.5;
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
      add(outlineBounds(r));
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
        final at = frontPoint(r, front.side);
        add(Rect.fromPoints(at, at - inward(front.side) * reach));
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

  // ---- reshaping a room ------------------------------------------------------

  /// The shortest wall a reshaped room may have, in feet.
  static const double minWall = 0.5;

  /// Whether corners (plan feet, clockwise) still make a usable room: no
  /// wall shorter than [minWall], none crossing another, still clockwise and
  /// at least a foot across.
  static bool usableOutline(List<Offset> points) {
    if (points.length < 3) return false;
    for (var i = 0; i < points.length; i++) {
      if ((points[(i + 1) % points.length] - points[i]).distance < minWall) return false;
    }
    if (!isClockwise(points) || polygonArea(points, const []) < 0.5) return false;
    var left = double.infinity, top = double.infinity, right = -double.infinity, bottom = -double.infinity;
    for (final p in points) {
      left = math.min(left, p.dx);
      top = math.min(top, p.dy);
      right = math.max(right, p.dx);
      bottom = math.max(bottom, p.dy);
    }
    if (right - left < kMinRoomSide || bottom - top < kMinRoomSide) return false;
    return isSimpleOutline(points);
  }

  /// The bulge of every wall of a room, zero where straight.
  static List<double> bulgesOf(PlanRoom r) => [for (var i = 0; i < wallCount(r); i++) r.bulge(i)];

  /// Moves corner [index] of a room's corners to [to]. With [keepSquare] a
  /// straight wall that runs level or upright stays so: the corner at its
  /// other end follows. Returns null when the result would not be a usable
  /// room.
  static List<Offset>? movedCorner(
    List<Offset> points,
    List<double> bulges,
    int index,
    Offset to, {
    bool keepSquare = true,
  }) {
    final n = points.length;
    if (index < 0 || index >= n) return null;
    final next = [...points];
    final old = points[index];
    next[index] = to;
    final before = (index - 1 + n) % n, after = (index + 1) % n;
    // A corner in the middle of a straight run (one just added) moves on its
    // own: following would drag the whole wall with it.
    final through =
        ((points[after] - old).dx * (old - points[before]).dy - (points[after] - old).dy * (old - points[before]).dx)
            .abs() <
        1e-6;
    if (keepSquare && !through) {
      double bow(int i) => i < bulges.length ? bulges[i] : 0;
      void follow(int other, int wallIndex) {
        if (bow(wallIndex) != 0) return;
        final p = points[other];
        if ((p.dy - old.dy).abs() < 0.01) {
          next[other] = Offset(p.dx, to.dy);
        } else if ((p.dx - old.dx).abs() < 0.01) {
          next[other] = Offset(to.dx, p.dy);
        }
      }

      follow(before, before);
      if (after != before) follow(after, index);
    }
    return usableOutline(next) ? next : null;
  }

  /// Slides wall [index] sideways by [distance] feet (out of the room when
  /// positive). Its ends slide along the walls on either side, so those
  /// keep their direction and a rectangle stays a rectangle.
  static List<Offset>? movedWall(List<Offset> points, int index, double distance) {
    final n = points.length;
    if (index < 0 || index >= n || distance == 0) return null;
    final a = points[index], b = points[(index + 1) % n];
    final shift = wallNormal(a, b) * distance;
    final a2 = a + shift, b2 = b + shift;
    final next = [...points];
    next[index] = _meet(points[(index - 1 + n) % n], a, a2, b2) ?? a2;
    next[(index + 1) % n] = _meet(points[(index + 2) % n], b, a2, b2) ?? b2;
    return usableOutline(next) ? next : null;
  }

  /// Where the line through [p] and [q] meets the line through [r] and [s],
  /// or null when they run parallel.
  static Offset? _meet(Offset p, Offset q, Offset r, Offset s) {
    final d1 = q - p, d2 = s - r;
    final cross = d1.dx * d2.dy - d1.dy * d2.dx;
    if (cross.abs() < 1e-9) return null;
    final t = ((r.dx - p.dx) * d2.dy - (r.dy - p.dy) * d2.dx) / cross;
    return p + d1 * t;
  }

  /// The bulge that puts the middle of wall [index] under [to]: how far the
  /// point is from the straight wall, out of the room when positive. Small
  /// bends straighten the wall; never more than a half circle.
  static double bulgeToward(List<Offset> points, int index, Offset to) {
    final n = points.length;
    final a = points[index % n], b = points[(index + 1) % n];
    final chord = (b - a).distance;
    final raw = (to - (a + b) / 2).dx * wallNormal(a, b).dx + (to - (a + b) / 2).dy * wallNormal(a, b).dy;
    if (raw.abs() < 0.25) return 0;
    return (raw.clamp(-chord / 2, chord / 2) * 10).round() / 10;
  }

  /// Splits wall [index] in two at its middle, adding a corner there. A bowed
  /// wall stays on the same curve. Returns the new corners and bulges.
  static (List<Offset>, List<double>) splitWall(List<Offset> points, List<double> bulges, int index) {
    final n = points.length;
    final a = points[index], b = points[(index + 1) % n];
    final bulge = index < bulges.length ? bulges[index] : 0.0;
    final middle = wallPoint(a, b, bulge, 0.5);
    var half = 0.0;
    final arc = wallArc(a, b, bulge);
    if (arc != null) {
      final chord = (middle - a).distance;
      half = bulge.sign * (arc.radius - math.sqrt(math.max(0, arc.radius * arc.radius - chord * chord / 4)));
    }
    final full = [for (var i = 0; i < n; i++) i < bulges.length ? bulges[i] : 0.0];
    full[index] = half;
    full.insert(index + 1, half);
    return ([...points]..insert(index + 1, middle), full);
  }

  /// Takes corner [index] away; the walls on either side become one straight
  /// wall. Null when the room would have fewer than three corners or the
  /// result is not usable.
  static (List<Offset>, List<double>)? withoutCorner(List<Offset> points, List<double> bulges, int index) {
    final n = points.length;
    if (n <= 3 || index < 0 || index >= n) return null;
    final full = [for (var i = 0; i < n; i++) i < bulges.length ? bulges[i] : 0.0];
    full[(index - 1 + n) % n] = 0;
    full.removeAt(index);
    final next = [...points]..removeAt(index);
    return usableOutline(next) ? (next, full) : null;
  }

  /// A room as corners and bulges, with any rounded corners of a box room
  /// turned into short curved walls (the same curve, so it looks and
  /// measures the same). [sharp] lists corners whose rounding is dropped.
  /// Also answers, for each old corner, its new number (for a rounded one,
  /// the start of its curve) and, for each old wall, its new number.
  static ({List<Offset> points, List<double> bulges, List<int> corners, List<int> walls}) shapeOf(
    PlanRoom r, {
    Set<int> sharp = const {},
  }) {
    final points = polygon(r);
    final n = points.length;
    final bulges = bulgesOf(r);
    final radii = List<double>.filled(n, 0);
    if (!r.isPolygon && !r.corners.isSquare) {
      final box = {
        NotchCorner.nw: Offset(r.x, r.y),
        NotchCorner.ne: Offset(r.right, r.y),
        NotchCorner.se: Offset(r.right, r.bottom),
        NotchCorner.sw: Offset(r.x, r.bottom),
      };
      for (var i = 0; i < n; i++) {
        if (sharp.contains(i)) continue;
        for (final entry in box.entries) {
          if ((entry.value - points[i]).distance > 0.001) continue;
          final before = points[(i - 1 + n) % n], after = points[(i + 1) % n];
          final most = math.min((points[i] - before).distance, (after - points[i]).distance) / 2 - 0.02;
          radii[i] = math.max(0, math.min(r.cornerRadius(entry.key), most));
        }
      }
    }
    final outPoints = <Offset>[];
    final outBulges = <double>[];
    final corners = <int>[];
    final walls = List<int>.filled(n, 0);
    for (var i = 0; i < n; i++) {
      final p = points[i];
      final radius = radii[i];
      corners.add(outPoints.length);
      if (radius > 0.01) {
        final before = points[(i - 1 + n) % n], after = points[(i + 1) % n];
        final from = p + (before - p) / (before - p).distance * radius;
        final to = p + (after - p) / (after - p).distance * radius;
        final chord = (to - from).distance;
        outPoints.add(from);
        outBulges.add(radius - math.sqrt(math.max(0, radius * radius - chord * chord / 4)));
        outPoints.add(to);
      } else {
        outPoints.add(p);
      }
      walls[i] = outPoints.length - 1;
      outBulges.add(bulges[i]);
    }
    return (points: outPoints, bulges: outBulges, corners: corners, walls: walls);
  }

  /// Gives a room a new outline. A rectangle or an L whose corners were only
  /// moved so that it is still the same kind of shape stays that kind (its
  /// rounded corners kept); anything else becomes a room drawn by its
  /// corners. [corners] and [bulges] follow the order of [polygon].
  static PlanRoom reshape(PlanRoom r, List<Offset> corners, List<double> bulges) {
    if (r.isPolygon) return r.withOutline(corners, bulges);
    final straight = bulges.every((b) => b == 0);
    if (straight && r.shape == RoomShape.rect && corners.length == 4) {
      final box = _asBox(corners);
      if (box != null) {
        return r.copyWith(x: box.left, y: box.top, w: box.width, h: box.height);
      }
    }
    final notch = r.notch;
    if (straight && r.shape == RoomShape.l && notch != null && corners.length == 6) {
      final shaped = _asL(r, corners, notch.corner);
      if (shaped != null) return shaped;
    }
    final moved = movedCorners(r, corners);
    final turned = shapeOf(r, sharp: moved);
    // A corner that was moved loses its rounding and is one point; the
    // others keep theirs as short curved walls.
    final points = [...turned.points];
    final bows = [...turned.bulges];
    final old = polygon(r);
    for (var i = 0; i < old.length; i++) {
      if (moved.contains(i)) points[turned.corners[i]] = corners[i];
      bows[turned.walls[i]] = bulges[i];
    }
    return r.withOutline(points, bows);
  }

  /// The corners of a room that [corners] moves.
  static Set<int> movedCorners(PlanRoom r, List<Offset> corners) {
    final old = polygon(r);
    return {
      for (var i = 0; i < old.length && i < corners.length; i++)
        if ((corners[i] - old[i]).distance > 0.001) i,
    };
  }

  static Rect? _asBox(List<Offset> c) {
    const e = 0.001;
    final level =
        (c[0].dy - c[1].dy).abs() < e &&
        (c[1].dx - c[2].dx).abs() < e &&
        (c[2].dy - c[3].dy).abs() < e &&
        (c[3].dx - c[0].dx).abs() < e;
    if (!level || c[0].dx >= c[2].dx || c[0].dy >= c[2].dy) return null;
    return Rect.fromLTRB(c[0].dx, c[0].dy, c[2].dx, c[2].dy);
  }

  static PlanRoom? _asL(PlanRoom r, List<Offset> c, NotchCorner corner) {
    var left = double.infinity, top = double.infinity, right = -double.infinity, bottom = -double.infinity;
    for (final p in c) {
      left = math.min(left, p.dx);
      top = math.min(top, p.dy);
      right = math.max(right, p.dx);
      bottom = math.max(bottom, p.dy);
    }
    final (nw, nh) = switch (corner) {
      NotchCorner.ne => (right - c[2].dx, c[2].dy - top),
      NotchCorner.nw => (c[5].dx - left, c[5].dy - top),
      NotchCorner.se => (right - c[3].dx, bottom - c[3].dy),
      NotchCorner.sw => (c[4].dx - left, bottom - c[4].dy),
    };
    final w = right - left, h = bottom - top;
    if (nw < 0.5 || nh < 0.5 || nw > w - 0.5 || nh > h - 0.5) return null;
    final candidate = r.copyWith(
      x: left,
      y: top,
      w: w,
      h: h,
      notch: () => RoomNotch(corner: corner, w: nw, h: nh),
    );
    final expected = polygon(candidate);
    for (var i = 0; i < 6; i++) {
      if ((expected[i] - c[i]).distance > 0.001) return null;
    }
    return candidate;
  }

  /// Puts a room's openings back on its walls after its outline changed
  /// from [before] to [after]. With [sameWalls] the walls kept their numbers
  /// (corners were only moved), so an opening stays on its wall at the same
  /// distance from the wall's start. Otherwise each opening goes to the wall
  /// of the new outline nearest to where it was.
  static List<PlanOpening> refitOpenings(
    PlanRoom before,
    PlanRoom after,
    List<PlanOpening> openings, {
    bool sameWalls = false,
  }) {
    if (!after.isPolygon && !before.isPolygon) return openings;
    return [
      for (final o in openings)
        if (o.room != after.id) o else _refit(before, after, o, sameWalls),
    ];
  }

  static PlanOpening _refit(PlanRoom before, PlanRoom after, PlanOpening o, bool sameWalls) {
    final edge = o.edge;
    if (sameWalls && after.isPolygon && before.isPolygon && edge != null && edge < after.points.length) {
      final (a, b, bulge) = wall(after, edge);
      final length = wallLength(a, b, bulge);
      final width = math.min(o.width, length);
      return o.copyWith(width: width, offset: o.offset.clamp(0.0, math.max(0.0, length - width)), side: sideOf(a, b));
    }
    final (from, to) = segmentOn(before, o);
    final middle = (from + to) / 2;
    if (!after.isPolygon) {
      // Back to a box: the nearest side of it.
      final wall = nearestWall(PlanFloor(id: '_', name: '', rooms: [after]), middle, tolerance: 1e9);
      if (wall == null) return o.copyWith(edge: () => null);
      final length = wall.side.horizontal ? after.w : after.h;
      final width = math.min(o.width, length);
      return o.copyWith(
        edge: () => null,
        side: wall.side,
        width: width,
        offset: (wall.along - width / 2).clamp(0.0, math.max(0.0, length - width)),
      );
    }
    var best = 0;
    var bestScore = double.infinity;
    for (var i = 0; i < after.points.length; i++) {
      final (a, b, bulge) = wall(after, i);
      final score = nearestOnWall(from, a, b, bulge).distance + nearestOnWall(to, a, b, bulge).distance;
      if (score < bestScore - 1e-6) {
        bestScore = score;
        best = i;
      }
    }
    final (a, b, bulge) = wall(after, best);
    final length = wallLength(a, b, bulge);
    final width = math.min(o.width, length);
    final along = nearestOnWall(middle, a, b, bulge).t * length;
    return o.copyWith(
      edge: () => best,
      side: sideOf(a, b),
      width: width,
      offset: (along - width / 2).clamp(0.0, math.max(0.0, length - width)),
    );
  }

  /// Fits a room into a new box, stretching a room drawn by its corners (and
  /// its curves) to match. Box rooms just take the box.
  static PlanRoom fitBox(PlanRoom r, Rect box) {
    if (!r.isPolygon) return r.copyWith(x: box.left, y: box.top, w: box.width, h: box.height);
    final sx = box.width / r.w, sy = box.height / r.h;
    final corners = [for (final p in r.points) Offset(box.left + p.dx * sx, box.top + p.dy * sy)];
    final bulges = [
      for (var i = 0; i < r.points.length; i++)
        if (r.bulge(i) == 0)
          0.0
        else
          r.bulge(i) *
              (wallNormal(r.points[i], r.points[(i + 1) % r.points.length]).dx.abs() * sx +
                  wallNormal(r.points[i], r.points[(i + 1) % r.points.length]).dy.abs() * sy),
    ];
    return r.withOutline(corners, bulges);
  }

  /// After [fitBox], keeps each opening at the same share of its wall.
  static List<PlanOpening> stretchOpenings(PlanRoom before, PlanRoom after, List<PlanOpening> openings) {
    if (!before.isPolygon || !after.isPolygon) return openings;
    return [
      for (final o in openings)
        if (o.room != after.id || o.edge == null || o.edge! >= after.points.length)
          o
        else
          () {
            final (a0, b0, bulge0) = wall(before, o.edge!);
            final (a1, b1, bulge1) = wall(after, o.edge!);
            final l0 = wallLength(a0, b0, bulge0), l1 = wallLength(a1, b1, bulge1);
            final ratio = l0 <= 0 ? 1.0 : l1 / l0;
            final width = math.min(o.width * ratio, l1);
            return o.copyWith(width: width, offset: (o.offset * ratio).clamp(0.0, math.max(0.0, l1 - width)));
          }(),
    ];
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
