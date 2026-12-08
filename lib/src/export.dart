import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'catalog.dart';
import 'geometry.dart';
import 'model.dart';
import 'painter.dart';

/// Turns a floor of a plan into a picture, for saving or sharing.
abstract final class PlanExport {
  /// Draws one floor as an image [width] pixels wide. The height follows the
  /// plan's shape. Returns null when the floor does not exist.
  ///
  /// The grid, selection handles and editing outlines are left out. Pass the
  /// decoded [backdrop] when the floor has a picture under it. [title] is
  /// printed along the top, and with [legend] a key to the marks and boxes
  /// used on this floor along the bottom.
  ///
  /// With [compass] a north arrow is drawn top right when the plan says
  /// where north is. With [scaleBar] a bar showing real lengths sits under
  /// the plan, next to [footer] (an address, a date, "not to scale").
  static Future<ui.Image?> toImage(
    PlanDocument document,
    String floorId, {
    PlanStyle style = const PlanStyle(),
    PlanCatalog catalog = PlanCatalog.standard,
    ui.Image? backdrop,
    double width = 2000,
    String? title,
    bool legend = true,
    bool compass = true,
    bool scaleBar = true,
    String? footer,
  }) async {
    final floor = document.floor(floorId);
    if (floor == null) return null;
    final bounds = PlanGeometry.bounds(floor, front: document.front).inflate(3);
    final north = compass ? document.north : null;
    final titled = title != null && title.isNotEmpty;
    final header = north != null ? width * 0.075 : (titled ? width * 0.045 : 0.0);
    // Keep very tall plans from producing an enormous picture.
    final height = (width * bounds.height / bounds.width).clamp(width * 0.3, width * 2.2);
    final size = ui.Size(width, height);
    final entries = legend ? _legend(floor, catalog) : const <_Key>[];
    final unit = width / 1000;
    final columns = width >= 900 ? 3 : 2;
    final noted = footer != null && footer.isNotEmpty;
    final strip = scaleBar || noted ? 40 * unit : 0.0;
    final key = entries.isEmpty ? 0.0 : ((entries.length / columns).ceil() * 26 + 24) * unit;
    final total = height + header + strip + key;

    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final printed = style.copyWith(showGrid: false, outlineOverBackdrop: false, showSuggested: false);
    canvas.drawRect(ui.Rect.fromLTWH(0, 0, width, total), ui.Paint()..color = printed.background);
    canvas.save();
    canvas.translate(0, header);
    final viewport = PlanViewport.fit(bounds, size, margin: 0, maxScale: 400);
    PlanPainter(
      floor: floor,
      document: document,
      viewport: viewport,
      style: printed,
      catalog: catalog,
      backdrop: backdrop,
    ).paint(canvas, size);
    canvas.restore();
    if (north != null) {
      paintPlanCompass(
        canvas,
        ui.Offset(width - header * 0.62, header * 0.56),
        header * 0.4,
        north,
        ink: printed.label,
        paper: printed.background,
        fontFamily: printed.fontFamily,
      );
    }
    if (titled) {
      final painter = TextPainter(
        text: TextSpan(
          text: title,
          style: TextStyle(
            color: printed.label,
            fontSize: width * 0.019,
            fontWeight: FontWeight.w700,
            fontFamily: printed.fontFamily,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: width - width * 0.045 - (north == null ? 0 : header * 1.2));
      painter.paint(canvas, ui.Offset(width * 0.0225, (header - painter.height) / 2 + width * 0.007));
      painter.dispose();
    }
    if (scaleBar) {
      _scaleBar(canvas, ui.Offset(20 * unit, header + height + 8 * unit), viewport.scale, width, unit, printed);
    }
    if (noted) {
      final painter = TextPainter(
        text: TextSpan(
          text: footer,
          style: TextStyle(color: printed.muted, fontSize: 12 * unit, fontFamily: printed.fontFamily),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: width * (scaleBar ? 0.62 : 1) - 40 * unit);
      painter.paint(
        canvas,
        ui.Offset(width - 20 * unit - painter.width, header + height + (strip - painter.height) / 2),
      );
      painter.dispose();
    }
    for (final (index, entry) in entries.indexed) {
      final cell = (width - 40 * unit) / columns;
      final at = ui.Offset(
        20 * unit + (index % columns) * cell,
        header + height + strip + 10 * unit + (index ~/ columns) * 26 * unit,
      );
      final icon = ui.Rect.fromLTWH(at.dx, at.dy, 18 * unit, 18 * unit);
      switch (entry.kind) {
        case _KeyKind.finding:
          canvas.drawRRect(
            ui.RRect.fromRectAndRadius(icon.deflate(2 * unit), ui.Radius.circular(3 * unit)),
            ui.Paint()..color = entry.color,
          );
        case _KeyKind.sample:
          canvas.drawCircle(icon.center, 8 * unit, ui.Paint()..color = const ui.Color(0xFFFFFFFF));
          canvas.drawCircle(
            icon.center,
            8 * unit,
            ui.Paint()
              ..color = entry.color
              ..style = ui.PaintingStyle.stroke
              ..strokeWidth = 2 * unit,
          );
        case _KeyKind.scope:
          canvas.drawRect(icon.deflate(1.5 * unit), ui.Paint()..color = entry.color.withValues(alpha: 0.14));
          canvas.drawRect(
            icon.deflate(1.5 * unit),
            ui.Paint()
              ..color = entry.color
              ..style = ui.PaintingStyle.stroke
              ..strokeWidth = 2 * unit,
          );
      }
      final text = TextPainter(
        text: TextSpan(
          text: entry.label,
          style: TextStyle(color: printed.label, fontSize: 13 * unit, fontFamily: printed.fontFamily),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: cell - 34 * unit);
      text.paint(canvas, ui.Offset(at.dx + 26 * unit, at.dy + (18 * unit - text.height) / 2));
      text.dispose();
    }
    final picture = recorder.endRecording();
    final image = await picture.toImage(width.round(), total.round());
    picture.dispose();
    return image;
  }

  /// A bar of two equal steps with their lengths written under it, in the
  /// unit the plan is shown in: `0 · 10 · 20 ft`.
  static void _scaleBar(
    ui.Canvas canvas,
    ui.Offset at,
    double pixelsPerFoot,
    double width,
    double unit,
    PlanStyle style,
  ) {
    const steps = [0.5, 1.0, 2.0, 5.0, 10.0, 20.0, 50.0, 100.0, 200.0, 500.0];
    final shown = style.unit;
    // The longest round step whose two lengths still fit a third of the page.
    var step = steps.first;
    for (final candidate in steps) {
      if (shown.toFeet(candidate) * pixelsPerFoot * 2 <= width * 0.32) step = candidate;
    }
    final length = shown.toFeet(step) * pixelsPerFoot;
    final ink = ui.Paint()..color = style.label;
    final bar = 6 * unit;
    canvas.drawRect(ui.Rect.fromLTWH(at.dx, at.dy, length, bar), ink);
    canvas.drawRect(
      ui.Rect.fromLTWH(at.dx + length, at.dy, length, bar),
      ui.Paint()
        ..color = style.label
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = 1.2 * unit,
    );
    String number(double value) => value == value.roundToDouble() ? value.toStringAsFixed(0) : value.toStringAsFixed(1);
    for (final (index, text) in ['0', number(step), '${number(step * 2)} ${shown.symbol}'].indexed) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(color: style.label, fontSize: 11 * unit, fontFamily: style.fontFamily),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final x = at.dx + length * index - (index == 0 ? 0 : (index == 1 ? painter.width / 2 : 0));
      painter.paint(canvas, ui.Offset(x, at.dy + bar + 3 * unit));
      painter.dispose();
    }
  }

  /// The key for what is actually on a floor: each mark type and each
  /// confirmed box type once, in catalogue order.
  static List<_Key> _legend(PlanFloor floor, PlanCatalog catalog) {
    final keys = <_Key>[];
    for (final entry in catalog.findings.entries) {
      if (floor.marks.any((m) => m.kind == MarkKind.finding && m.type == entry.key)) {
        keys.add(_Key(_KeyKind.finding, entry.value.label, entry.value.color));
      }
    }
    for (final entry in catalog.samples.entries) {
      if (floor.marks.any((m) => m.kind == MarkKind.sample && m.type == entry.key)) {
        keys.add(_Key(_KeyKind.sample, '${entry.value.label} (${entry.value.code})', entry.value.color));
      }
    }
    for (final entry in catalog.scopes.entries) {
      if (floor.scopes.any((s) => s.type == entry.key && s.status == ScopeStatus.confirmed)) {
        keys.add(_Key(_KeyKind.scope, entry.value.label, entry.value.color));
      }
    }
    return keys;
  }

  /// The same picture as PNG bytes.
  static Future<Uint8List?> toPng(
    PlanDocument document,
    String floorId, {
    PlanStyle style = const PlanStyle(),
    PlanCatalog catalog = PlanCatalog.standard,
    ui.Image? backdrop,
    double width = 2000,
    String? title,
    bool legend = true,
    bool compass = true,
    bool scaleBar = true,
    String? footer,
  }) async {
    final image = await toImage(
      document,
      floorId,
      style: style,
      catalog: catalog,
      backdrop: backdrop,
      width: width,
      title: title,
      legend: legend,
      compass: compass,
      scaleBar: scaleBar,
      footer: footer,
    );
    if (image == null) return null;
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return bytes?.buffer.asUint8List();
  }
}

enum _KeyKind { finding, sample, scope }

class _Key {
  final _KeyKind kind;
  final String label;
  final ui.Color color;
  const _Key(this.kind, this.label, this.color);
}
