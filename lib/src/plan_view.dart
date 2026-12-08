import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'catalog.dart';
import 'controller.dart';
import 'geometry.dart';
import 'hit_test.dart';
import 'model.dart';
import 'painter.dart';

/// A read-only, zoomable picture of one floor of a plan.
///
/// Pinch to zoom, drag to pan. Taps and long presses are reported with what
/// was under the finger, so a host can open a room, show a mark, or add a
/// mark where the plan was held.
class PlanView extends StatefulWidget {
  final PlanDocument document;

  /// The floor to show. Defaults to the first floor that has rooms.
  final String? floorId;
  final PlanStyle style;
  final PlanCatalog catalog;

  /// Fill colour per room, for example by progress.
  final Color? Function(PlanRoom room)? roomColor;

  /// Text under a room's name instead of its area.
  final String? Function(PlanRoom room)? roomCaption;

  /// Rooms to ring in the accent colour.
  final Set<String> highlighted;
  final PlanSelection? selection;
  final ValueChanged<PlanRoom>? onRoomTap;
  final ValueChanged<PlanMark>? onMarkTap;

  /// Held on the plan: the point in plan feet and the room there, if any.
  final void Function(Offset point, PlanRoom? room)? onLongPress;

  /// Decoded backdrop pictures by [PlanBackdrop.reportId].
  final Map<int, ui.Image> backdrops;

  /// Draw a compass in the top right corner when the plan says where north
  /// is.
  final bool showCompass;

  /// Whether pinch and drag move the picture. Turn off inside a scrollable
  /// that should keep its own gestures.
  final bool interactive;

  const PlanView({
    super.key,
    required this.document,
    this.floorId,
    this.style = const PlanStyle(),
    this.catalog = PlanCatalog.standard,
    this.roomColor,
    this.roomCaption,
    this.highlighted = const {},
    this.selection,
    this.onRoomTap,
    this.onMarkTap,
    this.onLongPress,
    this.interactive = true,
    this.showCompass = true,
    this.backdrops = const {},
  });

  @override
  State<PlanView> createState() => _PlanViewState();
}

class _PlanViewState extends State<PlanView> {
  PlanViewport? _viewport;
  Size _size = Size.zero;
  String? _fittedFloor;
  double _startScale = 1;

  PlanFloor? get _floor {
    final doc = widget.document;
    if (doc.floors.isEmpty) return null;
    return doc.floor(widget.floorId ?? '') ??
        doc.floors.firstWhere((f) => f.rooms.isNotEmpty, orElse: () => doc.floors.first);
  }

  PlanViewport _fitted(PlanFloor floor, Size size) {
    // Refit when the floor changes or the box is first laid out; otherwise
    // keep wherever the reader has zoomed to.
    if (_viewport == null || _fittedFloor != floor.id || _size != size) {
      _viewport = PlanViewport.fit(PlanGeometry.bounds(floor, front: widget.document.front), size);
      _fittedFloor = floor.id;
      _size = size;
    }
    return _viewport!;
  }

  @override
  Widget build(BuildContext context) {
    final floor = _floor;
    if (floor == null) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final viewport = _fitted(floor, size);
        final painter = CustomPaint(
          size: size,
          painter: PlanPainter(
            floor: floor,
            document: widget.document,
            viewport: viewport,
            style: widget.style,
            catalog: widget.catalog,
            selection: widget.selection,
            roomColor: widget.roomColor,
            roomCaption: widget.roomCaption,
            highlighted: widget.highlighted,
            backdrop: widget.backdrops[floor.backdrop?.reportId],
          ),
        );
        final north = widget.document.north;
        final gestures = GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) {
            final hit = hitTestPlan(floor, viewport, details.localPosition);
            final selected = hit.selection;
            if (selected == null) return;
            if (selected.element == PlanElement.mark) {
              for (final mark in floor.marks) {
                if (mark.id == selected.id) widget.onMarkTap?.call(mark);
              }
            } else {
              final room = selected.element == PlanElement.room
                  ? floor.room(selected.id)
                  : PlanGeometry.roomAt(floor, viewport.toPlan(details.localPosition));
              if (room != null) widget.onRoomTap?.call(room);
            }
          },
          onLongPressStart: widget.onLongPress == null
              ? null
              : (details) {
                  final point = viewport.toPlan(details.localPosition);
                  widget.onLongPress!(point, PlanGeometry.roomAt(floor, point));
                },
          onScaleStart: widget.interactive ? (_) => _startScale = viewport.scale : null,
          onScaleUpdate: widget.interactive
              ? (details) => setState(() {
                  var next = viewport.panned(details.focalPointDelta);
                  if (details.pointerCount > 1) {
                    next = next.zoomed(_startScale * details.scale / next.scale, details.localFocalPoint);
                  }
                  _viewport = next;
                })
              : null,
          child: painter,
        );
        if (north == null || !widget.showCompass) return gestures;
        return Stack(
          children: [
            gestures,
            Positioned(
              top: 6,
              right: 6,
              child: IgnorePointer(
                child: PlanCompass(north: north, size: 36, style: widget.style),
              ),
            ),
          ],
        );
      },
    );
  }
}
