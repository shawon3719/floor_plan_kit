import 'dart:math' as math;

import 'dart:ui' show Offset;

import 'geometry.dart';
import 'model.dart';

/// Suggests removal-diagram boxes from the findings marked on a floor.
///
/// These are fixed rules, written down below, not a judgement: the same
/// marks always give the same suggestions, and every suggestion is a draft
/// ([ScopeStatus.suggested]) until a person confirms it.
///
///  - microbial growth or elevated moisture on a wall (or with no surface
///    given): removal around the mark, and containment of the room;
///  - the same on a ceiling, floor or duct: the matching removal type, and
///    containment of the room;
///  - a water stain or a thermal anomaly: further investigation around it.
abstract final class PlanScopeRules {
  /// Half-size, in feet, of the box drawn around a mark.
  static const double reach = 2;

  /// New suggestions for [floor]. Marks that already have a box from these
  /// rules (confirmed, or still suggested) are skipped, so calling this again
  /// never duplicates or resurrects anything.
  static List<PlanScope> suggest(PlanFloor floor) {
    final existing = {for (final s in floor.scopes) s.source};
    final out = <PlanScope>[];
    final contained = <String>{
      for (final s in floor.scopes)
        if (s.type == 'containment' && s.room != null) s.room!,
    };

    for (final mark in floor.marks) {
      if (mark.kind != MarkKind.finding || mark.outdoor) continue;
      final room = floor.room(mark.room) ?? PlanGeometry.roomAt(floor, Offset(mark.x, mark.y));
      final source = 'rule:${mark.id}';
      if (existing.contains(source)) continue;

      final String? type = switch (mark.type) {
        'growth' || 'moisture' => switch (mark.surface) {
          'ceiling' => 'removal_ceiling',
          'floor' => 'removal_flooring',
          'duct' => 'removal_duct',
          _ => 'removal',
        },
        'water_damage' || 'thermal' => 'investigate',
        _ => null,
      };
      if (type == null) continue;

      out.add(_around(mark, room, type, source));

      final needsContainment = mark.type == 'growth' || mark.type == 'moisture';
      if (needsContainment && room != null && contained.add(room.id)) {
        final containSource = 'rule:${mark.id}:containment';
        if (!existing.contains(containSource)) {
          out.add(
            PlanScope(
              id: newPlanId('s'),
              type: 'containment',
              x: room.x,
              y: room.y,
              w: room.w,
              h: room.h,
              room: room.id,
              source: containSource,
            ),
          );
        }
      }
    }
    return out;
  }

  static PlanScope _around(PlanMark mark, PlanRoom? room, String type, String source) {
    var left = mark.x - reach;
    var top = mark.y - reach;
    var right = mark.x + reach;
    var bottom = mark.y + reach;
    if (room != null) {
      // Kept inside the room: a mark on a wall gives a box against that wall.
      if (left < room.x) {
        right = math.min(room.right, right + (room.x - left));
        left = room.x;
      }
      if (top < room.y) {
        bottom = math.min(room.bottom, bottom + (room.y - top));
        top = room.y;
      }
      if (right > room.right) {
        left = math.max(room.x, left - (right - room.right));
        right = room.right;
      }
      if (bottom > room.bottom) {
        top = math.max(room.y, top - (bottom - room.bottom));
        bottom = room.bottom;
      }
    }
    return PlanScope(
      id: newPlanId('s'),
      type: type,
      x: left,
      y: top,
      w: math.max(0.5, right - left),
      h: math.max(0.5, bottom - top),
      room: room?.id,
      source: source,
    );
  }
}
