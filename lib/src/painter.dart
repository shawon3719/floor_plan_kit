import 'dart:math' as math;

import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'catalog.dart';
import 'controller.dart';
import 'geometry.dart';
import 'model.dart';
import 'outline.dart';
import 'units.dart';

/// Maps plan feet to screen pixels.
@immutable
class PlanViewport {
  /// Pixels per foot.
  final double scale;

  /// Where the plan's (0, 0) sits on screen.
  final Offset origin;

  const PlanViewport({this.scale = 14, this.origin = Offset.zero});

  Offset toScreen(Offset plan) => origin + plan * scale;
  Offset toPlan(Offset screen) => (screen - origin) / scale;

  /// A viewport that shows [bounds] (feet) centred in [size] with a margin.
  factory PlanViewport.fit(Rect bounds, Size size, {double margin = 3, double maxScale = 34}) {
    if (size.isEmpty) return const PlanViewport();
    final box = bounds.inflate(margin);
    final scale = math.min(math.min(size.width / box.width, size.height / box.height), maxScale);
    return PlanViewport(
      scale: scale,
      origin: Offset(
        (size.width - box.width * scale) / 2 - box.left * scale,
        (size.height - box.height * scale) / 2 - box.top * scale,
      ),
    );
  }

  /// Zooms by [factor] keeping the screen point [focal] fixed.
  PlanViewport zoomed(double factor, Offset focal, {double min = 4, double max = 80}) {
    final next = (scale * factor).clamp(min, max);
    final anchor = toPlan(focal);
    return PlanViewport(scale: next, origin: focal - anchor * next);
  }

  PlanViewport panned(Offset delta) => PlanViewport(scale: scale, origin: origin + delta);

  @override
  bool operator ==(Object other) => other is PlanViewport && other.scale == scale && other.origin == origin;

  @override
  int get hashCode => Object.hash(scale, origin);
}

/// Colours and switches for drawing a plan.
@immutable
class PlanStyle {
  final Color background;
  final Color grid;
  final Color wall;
  final Color roomFill;
  final Color label;
  final Color muted;
  final Color accent;
  final Color blocked;
  final bool showGrid;
  final bool showMarks;
  final bool showScopes;
  final bool showFixtures;
  final bool showNumbers;
  final bool showAreas;

  /// Over a backdrop picture, draw rooms as light outlines (for lining them
  /// up) rather than not at all. The editor wants this on, a print off.
  final bool outlineOverBackdrop;

  /// Draw removal boxes nobody has confirmed yet (as dashed drafts). Off for
  /// anything printed or shared.
  final bool showSuggested;

  /// Font for the labels on the plan. Null uses the platform default.
  final String? fontFamily;

  /// The unit sizes and areas are shown in. The plan itself stays in feet.
  final PlanUnit unit;

  const PlanStyle({
    this.background = const Color(0xFFFFFFFF),
    this.grid = const Color(0xFFE8ECF3),
    this.wall = const Color(0xFF0F172A),
    this.roomFill = const Color(0xFFF8FAFC),
    this.label = const Color(0xFF0F172A),
    this.muted = const Color(0xFF64748B),
    this.accent = const Color(0xFF2563EB),
    this.blocked = const Color(0xFFB91C1C),
    this.showGrid = false,
    this.showMarks = true,
    this.showScopes = true,
    this.showFixtures = true,
    this.showNumbers = true,
    this.showAreas = true,
    this.fontFamily,
    this.outlineOverBackdrop = true,
    this.showSuggested = true,
    this.unit = PlanUnit.feet,
  });

  PlanStyle copyWith({
    Color? background,
    Color? accent,
    bool? showGrid,
    bool? showMarks,
    bool? showScopes,
    bool? showFixtures,
    bool? showNumbers,
    bool? showAreas,
    String? fontFamily,
    bool? outlineOverBackdrop,
    bool? showSuggested,
    PlanUnit? unit,
  }) => PlanStyle(
    background: background ?? this.background,
    grid: grid,
    wall: wall,
    roomFill: roomFill,
    label: label,
    muted: muted,
    accent: accent ?? this.accent,
    blocked: blocked,
    showGrid: showGrid ?? this.showGrid,
    showMarks: showMarks ?? this.showMarks,
    showScopes: showScopes ?? this.showScopes,
    showFixtures: showFixtures ?? this.showFixtures,
    showNumbers: showNumbers ?? this.showNumbers,
    showAreas: showAreas ?? this.showAreas,
    fontFamily: fontFamily ?? this.fontFamily,
    outlineOverBackdrop: outlineOverBackdrop ?? this.outlineOverBackdrop,
    showSuggested: showSuggested ?? this.showSuggested,
    unit: unit ?? this.unit,
  );
}

/// Screen radius of a mark, also used for hit testing.
const double kPlanMarkRadius = 12;

/// Screen size of a resize handle's touch area.
const double kPlanHandleSize = 36;

/// Paints one floor of a plan.
class PlanPainter extends CustomPainter {
  final PlanFloor floor;
  final PlanDocument document;
  final PlanViewport viewport;
  final PlanStyle style;
  final PlanCatalog catalog;
  final PlanSelection? selection;

  /// Faint outline of another floor (usually the one below).
  final PlanFloor? underlay;

  /// The decoded picture for this floor's backdrop, if it has one.
  final ui.Image? backdrop;

  /// Fill colour per room, for example by assessment status. Null keeps the
  /// default fill.
  final Color? Function(PlanRoom room)? roomColor;

  /// Text drawn under a room's name instead of its area.
  final String? Function(PlanRoom room)? roomCaption;

  /// Room ids ringed in the accent colour ("you are here").
  final Set<String> highlighted;

  PlanPainter({
    required this.floor,
    required this.document,
    required this.viewport,
    this.style = const PlanStyle(),
    this.catalog = PlanCatalog.standard,
    this.selection,
    this.underlay,
    this.backdrop,
    this.roomColor,
    this.roomCaption,
    this.highlighted = const {},
  });

  double get _s => viewport.scale;
  Offset _p(Offset plan) => viewport.toScreen(plan);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = style.background);
    if (style.showGrid) _grid(canvas, size);
    if (underlay != null) _underlay(canvas, underlay!);

    // Over a picture of the plan the picture is the drawing: rooms are only
    // outlined (or left out), so it stays readable.
    final picture = floor.backdrop;
    final overPicture = picture != null && backdrop != null;
    if (overPicture) _backdrop(canvas, picture, backdrop!);
    final fullRooms = !overPicture || picture.showRooms;
    final outlineRooms = overPicture && !picture.showRooms && style.outlineOverBackdrop;

    for (final room in floor.rooms) {
      _roomFill(canvas, room, solid: fullRooms);
    }
    final wallPaint = Paint()
      ..color = style.wall
      ..style = PaintingStyle.stroke
      ..strokeWidth = _wallWidth
      ..strokeJoin = StrokeJoin.miter;
    if (outlineRooms) {
      wallPaint
        ..color = style.accent.withValues(alpha: 0.85)
        ..strokeWidth = 1.6;
    }
    if (fullRooms || outlineRooms) {
      for (final room in floor.rooms) {
        final path = _path(room);
        if (room.confirmed) {
          canvas.drawPath(path, wallPaint);
        } else {
          final solid = wallPaint.color;
          _dashed(canvas, path, wallPaint..color = outlineRooms ? solid : style.muted, 8, 5);
          wallPaint.color = solid;
        }
      }
    }
    for (final opening in floor.openings) {
      if (fullRooms || opening.type == OpeningType.inaccessible) _opening(canvas, opening);
    }
    if (style.showFixtures && fullRooms) {
      for (final fixture in floor.fixtures) {
        _fixture(canvas, fixture);
      }
    }
    if (style.showScopes) {
      final scopes = [...floor.scopes]..sort((a, b) => (b.w * b.h).compareTo(a.w * a.h));
      for (final scope in scopes) {
        if (!style.showSuggested && scope.status != ScopeStatus.confirmed) continue;
        _scope(canvas, scope);
      }
    }
    final order = {for (final (i, r) in floor.walkOrder.indexed) r.id: i + 1};
    for (final room in floor.rooms) {
      fullRooms ? _roomLabel(canvas, room, order[room.id] ?? 0) : _roomTag(canvas, room, named: outlineRooms);
    }
    final front = document.front;
    if (front != null && front.floor == floor.id && fullRooms) {
      final room = floor.room(front.room);
      if (room != null) _front(canvas, room, front.side);
    }
    if (style.showMarks) {
      for (final (mark, shift) in spreadMarks(floor.marks, viewport)) {
        _mark(canvas, mark, shift);
      }
    }
    _selection(canvas);
  }

  double get _wallWidth => (_s * 0.22).clamp(2.5, 5.0);

  Path _path(PlanRoom room) => PlanGeometry.outline(room, transform: _p, scale: _s);

  void _grid(Canvas canvas, Size size) {
    if (_s < 5) return;
    final paint = Paint()
      ..color = style.grid
      ..strokeWidth = 1;
    final strong = Paint()
      ..color = style.grid.withValues(alpha: 1)
      ..strokeWidth = 1.6;
    final topLeft = viewport.toPlan(Offset.zero);
    final bottomRight = viewport.toPlan(Offset(size.width, size.height));
    final step = _s >= 10 ? 1 : 5;
    for (var x = (topLeft.dx / step).floor() * step; x <= bottomRight.dx; x += step) {
      final sx = _p(Offset(x.toDouble(), 0)).dx;
      canvas.drawLine(Offset(sx, 0), Offset(sx, size.height), x % 5 == 0 ? strong : paint);
    }
    for (var y = (topLeft.dy / step).floor() * step; y <= bottomRight.dy; y += step) {
      final sy = _p(Offset(0, y.toDouble())).dy;
      canvas.drawLine(Offset(0, sy), Offset(size.width, sy), y % 5 == 0 ? strong : paint);
    }
  }

  void _underlay(Canvas canvas, PlanFloor below) {
    final paint = Paint()
      ..color = style.muted.withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final room in below.rooms) {
      _dashed(canvas, _path(room), paint, 6, 5);
    }
  }

  void _backdrop(Canvas canvas, PlanBackdrop picture, ui.Image image) {
    final target = Rect.fromPoints(
      _p(Offset(picture.x, picture.y)),
      _p(Offset(picture.x + picture.w, picture.y + picture.h)),
    );
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      target,
      Paint()
        // Zoomed into a room the picture is enlarged: the best filter keeps
        // the small print of a plan readable.
        ..filterQuality = FilterQuality.high
        ..color = Color.fromRGBO(0, 0, 0, picture.opacity),
    );
  }

  void _roomFill(Canvas canvas, PlanRoom room, {bool solid = true}) {
    final path = _path(room);
    final tint = roomColor?.call(room);
    if (solid) {
      canvas.drawPath(path, Paint()..color = tint ?? style.roomFill);
    } else if (tint != null) {
      // Over a picture a status colour is a wash, not a cover.
      canvas.drawPath(path, Paint()..color = tint.withValues(alpha: 0.35));
    }
    if (room.access != null) {
      // Hatched: nobody got in here.
      canvas.save();
      canvas.clipPath(path);
      final hatch = Paint()
        ..color = style.blocked.withValues(alpha: 0.28)
        ..strokeWidth = 1.2;
      final box = path.getBounds();
      for (var d = -box.height; d < box.width; d += 9) {
        canvas.drawLine(Offset(box.left + d, box.bottom), Offset(box.left + d + box.height, box.top), hatch);
      }
      canvas.restore();
    }
    if (highlighted.contains(room.id)) {
      canvas.drawPath(
        path,
        Paint()
          ..color = style.accent.withValues(alpha: 0.14)
          ..style = PaintingStyle.fill,
      );
    }
  }

  /// Over a picture the picture carries the room names. Ours go in a small
  /// tag at the corner of the outline, and a room nobody got into still says so.
  void _roomTag(Canvas canvas, PlanRoom room, {required bool named}) {
    if (named) {
      final painter = TextPainter(
        text: TextSpan(
          text: room.confirmed ? room.name : '${room.name} ?',
          style: TextStyle(
            color: const Color(0xFFFFFFFF),
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            fontFamily: style.fontFamily,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: math.max(24, room.w * _s - 6));
      final at = _p(Offset(room.x, room.y)) + const Offset(1, 1);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(at.dx, at.dy, painter.width + 8, painter.height + 4),
          const Radius.circular(3),
        ),
        Paint()..color = style.accent.withValues(alpha: room.confirmed ? 0.9 : 0.6),
      );
      painter.paint(canvas, at + const Offset(4, 2));
      painter.dispose();
    }
    if (room.access != null) {
      _text(
        canvas,
        'NOT ACCESSIBLE',
        _p(Offset(room.centerX, room.centerY)),
        (room.w * _s / 10).clamp(8.5, 12.0),
        style.blocked,
        bold: true,
        maxWidth: room.w * _s - 8,
      );
    }
  }

  void _roomLabel(Canvas canvas, PlanRoom room, int number) {
    var cy = room.centerY;
    var cx = room.centerX;
    var corner = Offset(room.x, room.y);
    final notch = room.shape == RoomShape.l ? room.notch : null;
    if (notch != null) {
      final north = notch.corner == NotchCorner.ne || notch.corner == NotchCorner.nw;
      cy = north ? room.y + notch.h + (room.h - notch.h) / 2 : room.y + (room.h - notch.h) / 2;
      if (notch.corner == NotchCorner.nw) corner = Offset(room.x + notch.w, room.y);
    }
    if (room.isPolygon) {
      final at = PlanGeometry.labelPoint(room);
      cx = at.dx;
      cy = at.dy;
      // The badge sits just inside the corner nearest the top left.
      corner = PlanGeometry.polygon(room).reduce((a, b) => a.dx + a.dy <= b.dx + b.dy ? a : b);
    }
    var centre = _p(Offset(cx, cy));
    final pixelW = room.w * _s, pixelH = room.h * _s;
    final numbered = style.showNumbers && number > 0;
    // In a short room the name would sit on the number badge: centre it in
    // what is left of the room beside the badge instead.
    final beside = numbered && notch == null && !room.isPolygon && pixelH < 74 && pixelW >= 70;
    final labelW = beside ? pixelW - 28 : pixelW;
    if (beside) centre = centre.translate(14, 0);
    final size = (labelW / math.max(6, room.name.length) * 1.5).clamp(9.0, 15.0);

    if (numbered) {
      final at = _p(corner) + const Offset(15, 15);
      canvas.drawCircle(at, 9.5, Paint()..color = style.wall);
      _text(canvas, '$number', at, 10.5, const Color(0xFFFFFFFF), bold: true);
    }
    if (pixelW < 34 || pixelH < 22) return;
    _text(canvas, room.name, centre, size, style.label, bold: true, maxWidth: labelW - 8);
    final caption =
        roomCaption?.call(room) ??
        (room.access != null
            ? 'NOT ACCESSIBLE'
            : !room.confirmed
            ? 'Tap to confirm'
            : style.showAreas
            ? '≈ ${style.unit.area(room.area)}'
            : null);
    // A small room with fixtures in it has no space left for a second line.
    final crowded = math.min(pixelW, pixelH) < 110 && floor.fixtures.any((f) => f.room == room.id);
    if (caption != null && (room.access != null || (pixelH >= 64 && !crowded))) {
      _text(
        canvas,
        caption,
        centre + Offset(0, size + 4),
        math.max(8.5, size - 3.5),
        room.access != null ? style.blocked : style.muted,
        maxWidth: pixelW - 8,
      );
    }
  }

  void _opening(Canvas canvas, PlanOpening opening) {
    final segment = PlanGeometry.openingSegment(opening, floor);
    if (segment == null) return;
    final a = _p(segment.$1), b = _p(segment.$2);
    final inward = PlanGeometry.openingInward(opening, floor);
    final gap = Paint()
      ..color = style.background
      ..strokeWidth = _wallWidth + 2.5;
    final thin = Paint()
      ..color = style.wall
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final arc = Paint()
      ..color = style.muted
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    void swing(Offset hinge, Offset tip) {
      final radius = (tip - hinge).distance;
      final open = hinge + inward * radius;
      canvas.drawLine(hinge, open, thin);
      final start = math.atan2(open.dy - hinge.dy, open.dx - hinge.dx);
      final end = math.atan2(tip.dy - hinge.dy, tip.dx - hinge.dx);
      var sweep = end - start;
      if (sweep > math.pi) sweep -= 2 * math.pi;
      if (sweep < -math.pi) sweep += 2 * math.pi;
      canvas.drawArc(Rect.fromCircle(center: hinge, radius: radius), start, sweep, false, arc);
    }

    switch (opening.type) {
      case OpeningType.door:
        canvas.drawLine(a, b, gap);
        swing(a, b);
      case OpeningType.doubleDoor:
        final mid = Offset.lerp(a, b, 0.5)!;
        canvas.drawLine(a, b, gap);
        swing(a, mid);
        swing(b, mid);
      case OpeningType.slidingDoor:
        canvas.drawLine(a, b, gap);
        final mid = Offset.lerp(a, b, 0.5)!;
        final lap = (b - a) * 0.08;
        canvas.drawLine(a + inward * 2, mid + lap + inward * 2, thin);
        canvas.drawLine(mid - lap - inward * 2, b - inward * 2, thin);
      case OpeningType.window:
        canvas.drawLine(a, b, gap);
        canvas.drawLine(
          a,
          b,
          Paint()
            ..color = const Color(0xFF38BDF8)
            ..strokeWidth = _wallWidth + 1,
        );
        canvas.drawLine(
          a,
          b,
          Paint()
            ..color = style.background
            ..strokeWidth = 1.4,
        );
      case OpeningType.garageDoor:
        canvas.drawLine(a, b, gap);
        _dashed(
          canvas,
          Path()
            ..moveTo(a.dx, a.dy)
            ..lineTo(b.dx, b.dy),
          thin,
          7,
          4,
        );
      case OpeningType.stairs:
        canvas.drawLine(a, b, gap);
        final length = (b - a).distance;
        final count = math.max(3, (length / 9).floor());
        final depth = (length * 0.9).clamp(18.0, 44.0);
        for (var i = 0; i <= count; i++) {
          final p = Offset.lerp(a, b, i / count)!;
          canvas.drawLine(p, p + inward * depth, thin);
        }
        canvas.drawLine(a + inward * depth, b + inward * depth, thin);
      case OpeningType.opening:
        canvas.drawLine(a, b, gap);
      case OpeningType.inaccessible:
        final red = Paint()
          ..color = const Color(0xFFDC2626)
          ..style = PaintingStyle.stroke
          ..strokeWidth = _wallWidth + 1.5;
        _dashed(
          canvas,
          Path()
            ..moveTo(a.dx, a.dy)
            ..lineTo(b.dx, b.dy),
          red,
          6,
          4,
        );
        final mid = Offset.lerp(a, b, 0.5)! + inward * 11;
        _text(canvas, 'INACCESSIBLE', mid, 8.5, style.blocked, bold: true, vertical: inward.dx.abs() > inward.dy.abs());
    }
  }

  void _fixture(Canvas canvas, PlanFixture fixture) {
    var (w, d) = fixtureSize(fixture.type);
    if (fixture.rot == 90 || fixture.rot == 270) (w, d) = (d, w);
    final centre = _p(Offset(fixture.x, fixture.y));
    final pw = math.max(16.0, w * _s), pd = math.max(14.0, d * _s);
    final fill = Paint()..color = style.background;
    final stroke = Paint()
      ..color = style.muted
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    if (fixture.type == FixtureType.waterHeater) {
      final radius = math.min(pw, pd) / 2;
      canvas.drawCircle(centre, radius, fill);
      canvas.drawCircle(centre, radius, stroke);
    } else {
      final box = RRect.fromRectAndRadius(
        Rect.fromCenter(center: centre, width: pw, height: pd),
        const Radius.circular(3),
      );
      canvas.drawRRect(box, fill);
      canvas.drawRRect(box, stroke);
    }
    if (pw >= 20) {
      _text(canvas, fixtureAbbreviation(fixture.type), centre, math.min(9, pw / 4.2), style.muted, maxWidth: pw - 2);
    }
  }

  void _scope(Canvas canvas, PlanScope scope) {
    final color = catalog.scopes[scope.type]?.color ?? style.blocked;
    final box = Rect.fromPoints(
      _p(Offset(scope.x, scope.y)),
      _p(Offset(scope.x + scope.w, scope.y + scope.h)),
    ).deflate(4);
    if (box.width <= 0 || box.height <= 0) return;
    final confirmed = scope.status == ScopeStatus.confirmed;
    canvas.drawRect(box, Paint()..color = color.withValues(alpha: confirmed ? 0.14 : 0.06));
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    if (confirmed) {
      canvas.drawRect(box, stroke);
    } else {
      // A suggestion: dashed until a person confirms it.
      _dashed(canvas, Path()..addRect(box), stroke, 8, 6);
    }
  }

  void _mark(Canvas canvas, PlanMark mark, double shift) {
    final at = _p(Offset(mark.x, mark.y)) + Offset(shift, 0);
    final entry = catalog.markEntry(mark);
    final color = entry?.color ?? style.muted;
    if (mark.kind == MarkKind.finding) {
      final box = RRect.fromRectAndRadius(Rect.fromCenter(center: at, width: 17, height: 17), const Radius.circular(3));
      canvas.drawRRect(box, Paint()..color = color);
      canvas.drawRRect(
        box,
        Paint()
          ..color = const Color(0xFFFFFFFF)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
      return;
    }
    final label = mark.label.isNotEmpty ? mark.label : (entry?.code ?? '');
    final radius = math.max(kPlanMarkRadius, 5.5 + label.length * 3.2);
    canvas.drawCircle(at, radius, Paint()..color = const Color(0xFFFFFFFF));
    canvas.drawCircle(
      at,
      radius,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
    _text(canvas, label, at, 11, color, bold: true);
  }

  void _front(Canvas canvas, PlanRoom room, PlanSide side) {
    final out = -PlanGeometry.inward(side);
    final wall = PlanGeometry.frontPoint(room, side);
    final tip = _p(wall) + out * 8;
    final base = _p(wall) + out * 22;
    final across = Offset(-out.dy, out.dx) * 7;
    canvas.drawPath(Path()..addPolygon([tip, base + across, base - across], true), Paint()..color = style.wall);
    // Beside a west or east wall the word lies along the arrow, so it needs its own half width clear.
    _text(canvas, 'FRONT', base + out * (side.horizontal ? 12 : 24), 10, style.label, bold: true);
  }

  void _selection(Canvas canvas) {
    final selected = selection;
    if (selected == null) return;
    final accent = Paint()
      ..color = style.accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;
    void handles(Rect box) {
      for (final corner in [box.topLeft, box.topRight, box.bottomLeft, box.bottomRight]) {
        canvas.drawCircle(corner, 9, Paint()..color = const Color(0xFFFFFFFF));
        canvas.drawCircle(corner, 9, accent);
      }
    }

    switch (selected.element) {
      case PlanElement.room:
        final room = floor.room(selected.id);
        if (room == null) return;
        canvas.drawPath(_path(room), accent);
        final box = _path(room).getBounds();
        final corners = PlanGeometry.polygon(room);
        // Each wall's length beside it, and a dot in its middle to drag it
        // (or bend it, or hold it for a new corner).
        for (var i = 0; i < corners.length; i++) {
          final (a, b, bulge) = PlanGeometry.wall(room, i);
          final middle = _p(PlanGeometry.wallMiddle(room, i));
          final length = wallLength(a, b, bulge);
          if (length * _s >= 46) {
            final out = -wallInward(a, b, bulge, 0.5);
            _text(canvas, style.unit.length(length), middle + out * 16, 10, style.accent, bold: true);
          }
          final dot = Path()
            ..addPolygon([
              middle + const Offset(0, -6.5),
              middle + const Offset(6.5, 0),
              middle + const Offset(0, 6.5),
              middle + const Offset(-6.5, 0),
            ], true);
          canvas.drawPath(dot, Paint()..color = style.accent);
          canvas.drawPath(
            dot,
            Paint()
              ..color = const Color(0xFFFFFFFF)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5,
          );
        }
        // The corners where they really are, so each can be dragged.
        for (final corner in corners) {
          canvas.drawCircle(_p(corner), 9, Paint()..color = const Color(0xFFFFFFFF));
          canvas.drawCircle(_p(corner), 9, accent);
        }
        // Live size, so the room can be drawn to a known dimension.
        final square = room.shape == RoomShape.rect;
        _pill(
          canvas,
          square
              ? '${style.unit.length(room.w)} × ${style.unit.length(room.h)}  ·  ≈ ${style.unit.area(room.area)}'
              : '≈ ${style.unit.area(room.area)}',
          Offset(box.center.dx, box.top - 34),
        );
      case PlanElement.scope:
        for (final scope in floor.scopes) {
          if (scope.id != selected.id) continue;
          final box = Rect.fromPoints(_p(Offset(scope.x, scope.y)), _p(Offset(scope.x + scope.w, scope.y + scope.h)));
          canvas.drawRect(box, accent);
          handles(box);
          _pill(canvas, catalog.scopes[scope.type]?.label ?? scope.type, Offset(box.center.dx, box.top - 20));
        }
      case PlanElement.opening:
        for (final opening in floor.openings) {
          if (opening.id != selected.id) continue;
          final segment = PlanGeometry.openingSegment(opening, floor);
          if (segment == null) return;
          canvas.drawLine(
            _p(segment.$1),
            _p(segment.$2),
            accent
              ..strokeWidth = _wallWidth + 4
              ..color = style.accent.withValues(alpha: 0.55),
          );
        }
      case PlanElement.fixture:
        for (final fixture in floor.fixtures) {
          if (fixture.id != selected.id) continue;
          canvas.drawCircle(_p(Offset(fixture.x, fixture.y)), math.max(18, 1.6 * _s), accent);
        }
      case PlanElement.mark:
        for (final (mark, shift) in spreadMarks(floor.marks, viewport)) {
          if (mark.id != selected.id) continue;
          canvas.drawCircle(_p(Offset(mark.x, mark.y)) + Offset(shift, 0), kPlanMarkRadius + 7, accent);
        }
    }
  }

  void _pill(Canvas canvas, String text, Offset centre) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: const Color(0xFFFFFFFF),
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          fontFamily: style.fontFamily,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final box = Rect.fromCenter(center: centre, width: painter.width + 16, height: painter.height + 8);
    canvas.drawRRect(RRect.fromRectAndRadius(box, const Radius.circular(10)), Paint()..color = style.accent);
    painter.paint(canvas, box.center - Offset(painter.width / 2, painter.height / 2));
  }

  void _text(
    Canvas canvas,
    String text,
    Offset centre,
    double size,
    Color color, {
    bool bold = false,
    double? maxWidth,
    bool vertical = false,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: size,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
          height: 1.1,
          fontFamily: style.fontFamily,
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: maxWidth == null ? double.infinity : math.max(12, maxWidth));
    if (vertical) {
      canvas.save();
      canvas.translate(centre.dx, centre.dy);
      canvas.rotate(-math.pi / 2);
      painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
      canvas.restore();
    } else {
      painter.paint(canvas, centre - Offset(painter.width / 2, painter.height / 2));
    }
  }

  void _dashed(Canvas canvas, Path path, Paint paint, double dash, double gap) {
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        canvas.drawPath(metric.extractPath(distance, math.min(metric.length, distance + dash)), paint);
        distance += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(PlanPainter old) =>
      old.floor != floor ||
      old.document.front != document.front ||
      old.viewport != viewport ||
      old.selection != selection ||
      old.underlay != underlay ||
      old.backdrop != backdrop ||
      old.style != style ||
      old.roomColor != roomColor ||
      old.roomCaption != roomCaption ||
      !setEquals(old.highlighted, highlighted);
}

/// Marks dropped on the same spot are fanned out sideways so each one stays
/// readable and tappable, the way samples stack along a wall. Returns each
/// mark with its sideways shift in screen pixels.
List<(PlanMark, double)> spreadMarks(List<PlanMark> marks, PlanViewport viewport) {
  final placed = <Offset>[];
  final out = <(PlanMark, double)>[];
  for (final mark in marks) {
    final base = viewport.toScreen(Offset(mark.x, mark.y));
    var shift = 0.0;
    var clash = true;
    while (clash) {
      clash = false;
      for (final p in placed) {
        if ((base.dx + shift - p.dx).abs() < 24 && (base.dy - p.dy).abs() < 22) {
          shift += 26;
          clash = true;
          break;
        }
      }
    }
    placed.add(base + Offset(shift, 0));
    out.add((mark, shift));
  }
  return out;
}

/// Draws a compass: a ring, an arrow pointing north and an "N".
///
/// [north] is the compass bearing (0 to 359) of the top of the page, as kept
/// in [PlanDocument.north]: with 90 the top faces east, so the arrow points
/// left.
void paintPlanCompass(
  Canvas canvas,
  Offset centre,
  double radius,
  int north, {
  Color ink = const Color(0xFF0F172A),
  Color paper = const Color(0xFFFFFFFF),
  String? fontFamily,
}) {
  final unit = radius / 26;
  canvas.save();
  canvas.translate(centre.dx, centre.dy);
  canvas.rotate(-north * math.pi / 180);
  canvas.drawCircle(Offset.zero, radius, Paint()..color = paper);
  canvas.drawCircle(
    Offset.zero,
    radius,
    Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1, 1.5 * unit),
  );
  canvas.drawPath(
    Path()
      ..moveTo(0, -21 * unit)
      ..lineTo(7 * unit, 3 * unit)
      ..lineTo(0, -2 * unit)
      ..lineTo(-7 * unit, 3 * unit)
      ..close(),
    Paint()..color = ink,
  );
  final letter = TextPainter(
    text: TextSpan(
      text: 'N',
      style: TextStyle(color: ink, fontSize: 12 * unit, fontWeight: FontWeight.w700, height: 1, fontFamily: fontFamily),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  letter.paint(canvas, Offset(-letter.width / 2, 6 * unit));
  letter.dispose();
  canvas.restore();
}

/// A small compass showing where north is on a plan. See [paintPlanCompass].
class PlanCompass extends StatelessWidget {
  /// The compass bearing of the top of the page.
  final int north;
  final double size;
  final PlanStyle style;

  const PlanCompass({super.key, required this.north, this.size = 44, this.style = const PlanStyle()});

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _CompassPainter(north, style));
}

class _CompassPainter extends CustomPainter {
  final int north;
  final PlanStyle style;
  const _CompassPainter(this.north, this.style);

  @override
  void paint(Canvas canvas, Size size) => paintPlanCompass(
    canvas,
    size.center(Offset.zero),
    size.shortestSide / 2 - 1,
    north,
    ink: style.label,
    paper: style.background,
    fontFamily: style.fontFamily,
  );

  @override
  bool shouldRepaint(_CompassPainter old) => old.north != north || old.style != style;
}
