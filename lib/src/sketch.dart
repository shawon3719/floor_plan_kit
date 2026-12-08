import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import 'geometry.dart';
import 'model.dart';

/// What a finger-drawn outline was read as.
class SketchedRoom {
  /// The room's bounding box, on the half-foot grid.
  final Rect box;

  /// Set when the outline is an L: the corner that is cut away.
  final RoomNotch? notch;
  const SketchedRoom(this.box, this.notch);
}

/// Reads a rough, hand-drawn outline as a room.
///
/// The stroke does not have to be neat or even closed. Its extent becomes the
/// room, so a quick diagonal drag gives a rectangle too. When the outline
/// reaches three corners of that extent and clearly stays away from the
/// fourth, it is read as an L with that corner cut out.
abstract final class PlanSketch {
  /// The smallest room a stroke can mean, in feet.
  static const double minSide = 2;

  static SketchedRoom? recognize(List<Offset> stroke) {
    if (stroke.length < 2) return null;
    var left = stroke.first.dx, right = left, top = stroke.first.dy, bottom = top;
    for (final p in stroke) {
      left = math.min(left, p.dx);
      right = math.max(right, p.dx);
      top = math.min(top, p.dy);
      bottom = math.max(bottom, p.dy);
    }
    final box = Rect.fromLTRB(
      PlanGeometry.grid(left),
      PlanGeometry.grid(top),
      PlanGeometry.grid(right),
      PlanGeometry.grid(bottom),
    );
    if (box.width < minSide || box.height < minSide) return null;
    return SketchedRoom(box, _notch(stroke, Rect.fromLTRB(left, top, right, bottom), box));
  }

  static RoomNotch? _notch(List<Offset> stroke, Rect raw, Rect box) {
    if (stroke.length < 12) return null;
    // An outline that does not come back to where it began is a quick drag,
    // not a shape.
    final gap = (stroke.first - stroke.last).distance;
    if (gap > 0.3 * math.max(raw.width, raw.height)) return null;
    // An L covers visibly less than its extent.
    if (_area(stroke) > 0.9 * raw.width * raw.height) return null;

    final corners = {
      NotchCorner.nw: raw.topLeft,
      NotchCorner.ne: raw.topRight,
      NotchCorner.se: raw.bottomRight,
      NotchCorner.sw: raw.bottomLeft,
    };
    // How close the stroke comes to each corner, as a share of the room.
    double reach(Offset corner) {
      var best = double.infinity;
      for (final p in stroke) {
        best = math.min(best, math.max((p.dx - corner.dx).abs() / raw.width, (p.dy - corner.dy).abs() / raw.height));
      }
      return best;
    }

    NotchCorner? empty;
    for (final entry in corners.entries) {
      if (reach(entry.value) > 0.2) {
        if (empty != null) return null; // two corners missing: not an L
        empty = entry.key;
      }
    }
    if (empty == null) return null;

    // The cut runs from the corner to where the stroke leaves each of the two
    // walls that would have met there.
    final corner = corners[empty]!;
    final nearX = 0.12 * raw.width, nearY = 0.12 * raw.height;
    var cutW = double.infinity, cutH = double.infinity;
    for (final p in stroke) {
      if ((p.dy - corner.dy).abs() <= nearY) cutW = math.min(cutW, (p.dx - corner.dx).abs());
      if ((p.dx - corner.dx).abs() <= nearX) cutH = math.min(cutH, (p.dy - corner.dy).abs());
    }
    if (!cutW.isFinite || !cutH.isFinite) return null;
    final w = PlanGeometry.grid(cutW), h = PlanGeometry.grid(cutH);
    if (w < 1 || h < 1 || w > box.width - 1 || h > box.height - 1) return null;
    return RoomNotch(corner: empty, w: w, h: h);
  }

  /// Area enclosed by the stroke, closing it back to its start.
  static double _area(List<Offset> stroke) {
    var twice = 0.0;
    for (var i = 0; i < stroke.length; i++) {
      final a = stroke[i], b = stroke[(i + 1) % stroke.length];
      twice += a.dx * b.dy - b.dx * a.dy;
    }
    return twice.abs() / 2;
  }
}
