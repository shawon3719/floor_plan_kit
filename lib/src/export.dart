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
  static Future<ui.Image?> toImage(
    PlanDocument document,
    String floorId, {
    PlanStyle style = const PlanStyle(),
    PlanCatalog catalog = PlanCatalog.standard,
    ui.Image? backdrop,
    double width = 2000,
    String? title,
    bool legend = true,
  }) async {
    final floor = document.floor(floorId);
    if (floor == null) return null;
    final bounds = PlanGeometry.bounds(floor, front: document.front).inflate(3);
    final header = title == null || title.isEmpty ? 0.0 : width * 0.045;
    // Keep very tall plans from producing an enormous picture.
    final height = (width * bounds.height / bounds.width).clamp(width * 0.3, width * 2.2);
    final size = ui.Size(width, height);
    final entries = legend ? _legend(floor, catalog) : const <_Key>[];
    final unit = width / 1000;
    final columns = width >= 900 ? 3 : 2;
    final footer = entries.isEmpty ? 0.0 : ((entries.length / columns).ceil() * 26 + 24) * unit;

    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final printed = style.copyWith(showGrid: false, outlineOverBackdrop: false, showSuggested: false);
    canvas.drawRect(ui.Rect.fromLTWH(0, 0, width, height + header + footer), ui.Paint()..color = printed.background);
    canvas.save();
    canvas.translate(0, header);
    PlanPainter(
      floor: floor,
      document: document,
      viewport: PlanViewport.fit(bounds, size, margin: 0, maxScale: 400),
      style: printed,
      catalog: catalog,
      backdrop: backdrop,
    ).paint(canvas, size);
    canvas.restore();
    if (header > 0) {
      final painter = TextPainter(
        text: TextSpan(
          text: title,
          style: TextStyle(
            color: printed.label,
            fontSize: header * 0.42,
            fontWeight: FontWeight.w700,
            fontFamily: printed.fontFamily,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: width - header);
      painter.paint(canvas, ui.Offset(header * 0.5, (header - painter.height) / 2 + header * 0.15));
      painter.dispose();
    }
    for (final (index, entry) in entries.indexed) {
      final cell = (width - 40 * unit) / columns;
      final at = ui.Offset(
        20 * unit + (index % columns) * cell,
        header + height + 10 * unit + (index ~/ columns) * 26 * unit,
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
    final image = await picture.toImage(width.round(), (height + header + footer).round());
    picture.dispose();
    return image;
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
