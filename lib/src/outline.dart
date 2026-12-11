import 'dart:math' as math;
import 'dart:ui' show Offset;

/// A room outline given by its corners, put in a standard form: clockwise on
/// the page, corners relative to the top left of their box.
class NormalizedOutline {
  /// Top left of the box around the corners, in plan feet.
  final Offset origin;

  /// Width and height of that box.
  final Offset size;

  /// Corners relative to [origin], clockwise on the page.
  final List<Offset> points;

  /// Bulge per wall (empty when every wall is straight).
  final List<double> bulges;

  const NormalizedOutline(this.origin, this.size, this.points, this.bulges);
}

/// The most corners a room can have.
const int kMaxRoomCorners = 64;

/// The smallest box side, in feet, a room drawn by its corners can have.
const double kMinRoomSide = 1;

/// Cleans up a room's corners (plan feet) and the bulge of each wall: drops
/// repeated corners, puts them in clockwise order and keeps every bulge to
/// at most half its wall (a half circle). Null when what is left is not a
/// room: fewer than three corners, no area, or a box side under a foot.
NormalizedOutline? normalizeOutline(List<Offset> corners, List<double> bulges) {
  final points = <Offset>[];
  final bows = <double>[];
  for (var i = 0; i < corners.length && points.length < kMaxRoomCorners; i++) {
    final p = corners[i];
    if (!p.dx.isFinite || !p.dy.isFinite) continue;
    final bow = i < bulges.length && bulges[i].isFinite ? bulges[i] : 0.0;
    if (points.isNotEmpty && (points.last - p).distance < 0.01) {
      // The wall between the two was empty; the next one starts here.
      bows[bows.length - 1] = bow;
      continue;
    }
    points.add(p);
    bows.add(bow);
  }
  while (points.length > 1 && (points.last - points.first).distance < 0.01) {
    points.removeLast();
    bows.removeLast();
  }
  if (points.length < 3) return null;
  final signed = _twiceSignedArea(points);
  if (signed.abs() < 0.02) return null;
  var ordered = points;
  var orderedBows = bows;
  if (signed < 0) {
    // Counter-clockwise: walk it the other way. A bulge means "out of the
    // room" either way round, so it only moves to the reversed wall.
    final n = points.length;
    ordered = [for (var j = 0; j < n; j++) points[n - 1 - j]];
    orderedBows = [for (var j = 0; j < n; j++) bows[((n - 2 - j) % n + n) % n]];
  }
  var left = double.infinity, top = double.infinity, right = -double.infinity, bottom = -double.infinity;
  for (final p in ordered) {
    left = math.min(left, p.dx);
    top = math.min(top, p.dy);
    right = math.max(right, p.dx);
    bottom = math.max(bottom, p.dy);
  }
  if (right - left < kMinRoomSide || bottom - top < kMinRoomSide) return null;
  final n = ordered.length;
  final clamped = [
    for (var i = 0; i < n; i++) _clampBulge(orderedBows[i], (ordered[(i + 1) % n] - ordered[i]).distance),
  ];
  return NormalizedOutline(Offset(left, top), Offset(right - left, bottom - top), [
    for (final p in ordered) Offset(p.dx - left, p.dy - top),
  ], clamped.any((b) => b != 0) ? clamped : const []);
}

double _clampBulge(double bulge, double chord) {
  final limit = chord / 2;
  final b = bulge.clamp(-limit, limit).toDouble();
  return b.abs() < 0.01 ? 0 : b;
}

/// Twice the signed area: positive when the corners run clockwise on the
/// page (y pointing down).
double _twiceSignedArea(List<Offset> points) {
  var twice = 0.0;
  for (var i = 0; i < points.length; i++) {
    final a = points[i], b = points[(i + 1) % points.length];
    twice += a.dx * b.dy - b.dx * a.dy;
  }
  return twice;
}

/// Whether corners run clockwise on the page.
bool isClockwise(List<Offset> points) => _twiceSignedArea(points) > 0;

/// Area of an outline in square feet: the corners' polygon, plus what each
/// wall bowing out adds, less what each bowing in takes away.
double polygonArea(List<Offset> points, List<double> bulges) {
  var area = _twiceSignedArea(points).abs() / 2;
  for (var i = 0; i < points.length && i < bulges.length; i++) {
    final bulge = bulges[i];
    if (bulge == 0) continue;
    final chord = (points[(i + 1) % points.length] - points[i]).distance;
    area += bulge.sign * segmentArea(chord, bulge.abs());
  }
  return math.max(0, area);
}

/// Area between a chord of [chord] feet and the circular arc whose middle is
/// [sagitta] feet from it.
double segmentArea(double chord, double sagitta) {
  if (chord <= 0 || sagitta <= 0) return 0;
  final radius = (chord * chord / 4 + sagitta * sagitta) / (2 * sagitta);
  final angle = 4 * math.atan(2 * sagitta / chord);
  return radius * radius / 2 * (angle - math.sin(angle));
}

/// The unit normal of the wall from [a] to [b] pointing out of a room whose
/// corners run clockwise on the page.
Offset wallNormal(Offset a, Offset b) {
  final d = b - a;
  final length = d.distance;
  if (length == 0) return const Offset(0, -1);
  return Offset(d.dy / length, -d.dx / length);
}

/// The circle a bowed wall lies on, or null for a straight one. [sweep] is
/// in radians, positive clockwise on the page.
({Offset centre, double radius, double start, double sweep})? wallArc(Offset a, Offset b, double bulge) {
  final chord = (b - a).distance;
  if (bulge.abs() < 0.001 || chord < 0.001) return null;
  final s = bulge.abs();
  final radius = (chord * chord / 4 + s * s) / (2 * s);
  final normal = wallNormal(a, b);
  final mid = (a + b) / 2;
  final centre = mid + normal * (bulge - bulge.sign * radius);
  final start = math.atan2(a.dy - centre.dy, a.dx - centre.dx);
  final sweep = bulge.sign * 4 * math.atan(2 * s / chord);
  return (centre: centre, radius: radius, start: start, sweep: sweep);
}

/// The point a share [t] (0 to 1) of the way along a wall, bowed or not.
Offset wallPoint(Offset a, Offset b, double bulge, double t) {
  final arc = wallArc(a, b, bulge);
  if (arc == null) return Offset.lerp(a, b, t)!;
  final angle = arc.start + arc.sweep * t;
  return arc.centre + Offset(math.cos(angle), math.sin(angle)) * arc.radius;
}

/// The length of a wall along its curve.
double wallLength(Offset a, Offset b, double bulge) {
  final arc = wallArc(a, b, bulge);
  return arc == null ? (b - a).distance : arc.radius * arc.sweep.abs();
}

/// The unit vector pointing into the room at a share [t] along a wall.
Offset wallInward(Offset a, Offset b, double bulge, double t) {
  final arc = wallArc(a, b, bulge);
  if (arc == null) return -wallNormal(a, b);
  final p = wallPoint(a, b, bulge, t);
  final radial = (p - arc.centre) / arc.radius;
  return bulge > 0 ? -radial : radial;
}

/// Points along a wall from [a] up to (not including) [b]: just [a] for a
/// straight wall, enough points to look round for a bowed one.
List<Offset> flattenWall(Offset a, Offset b, double bulge, {double step = 0.5, int most = 48}) {
  final arc = wallArc(a, b, bulge);
  if (arc == null) return [a];
  final count = (arc.radius * arc.sweep.abs() / step).ceil().clamp(6, most);
  return [for (var i = 0; i < count; i++) wallPoint(a, b, bulge, i / count)];
}

/// Where on a wall a point is nearest: the distance to it and the share of
/// the way along the wall.
({double distance, double t}) nearestOnWall(Offset p, Offset a, Offset b, double bulge) {
  final arc = wallArc(a, b, bulge);
  if (arc == null) {
    final ab = b - a;
    final lengthSquared = ab.dx * ab.dx + ab.dy * ab.dy;
    if (lengthSquared == 0) return (distance: (p - a).distance, t: 0);
    final t = (((p.dx - a.dx) * ab.dx + (p.dy - a.dy) * ab.dy) / lengthSquared).clamp(0.0, 1.0);
    return (distance: (p - (a + ab * t)).distance, t: t);
  }
  // The angle of the point, measured along the sweep from the wall's start.
  final angle = math.atan2(p.dy - arc.centre.dy, p.dx - arc.centre.dx);
  var along = (angle - arc.start) * arc.sweep.sign;
  along = ((along % (2 * math.pi)) + 2 * math.pi) % (2 * math.pi);
  final span = arc.sweep.abs();
  double t;
  if (along <= span) {
    t = along / span;
  } else {
    // Beyond one end: whichever end is closer round the circle.
    t = (along - span) < (2 * math.pi - along) ? 1 : 0;
  }
  return (distance: (p - wallPoint(a, b, bulge, t)).distance, t: t);
}

/// Whether two straight segments cross (touching at a shared end does not
/// count).
bool segmentsCross(Offset a, Offset b, Offset c, Offset d) {
  double cross(Offset o, Offset p, Offset q) => (p.dx - o.dx) * (q.dy - o.dy) - (p.dy - o.dy) * (q.dx - o.dx);
  final d1 = cross(c, d, a), d2 = cross(c, d, b), d3 = cross(a, b, c), d4 = cross(a, b, d);
  return ((d1 > 1e-9 && d2 < -1e-9) || (d1 < -1e-9 && d2 > 1e-9)) &&
      ((d3 > 1e-9 && d4 < -1e-9) || (d3 < -1e-9 && d4 > 1e-9));
}

/// Whether the corners make a plain outline: no wall crosses another.
bool isSimpleOutline(List<Offset> points) {
  final n = points.length;
  for (var i = 0; i < n; i++) {
    for (var j = i + 1; j < n; j++) {
      if ((j - i).abs() <= 1 || (i == 0 && j == n - 1)) continue;
      if (segmentsCross(points[i], points[(i + 1) % n], points[j], points[(j + 1) % n])) return false;
    }
  }
  return true;
}
