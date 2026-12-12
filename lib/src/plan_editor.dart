import 'dart:ui' as ui;

// Flutter 3.47 moved Material to package:material_ui. This import still works
// there and keeps the package usable on older Flutter versions.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'catalog.dart';
import 'controller.dart';
import 'geometry.dart';
import 'hit_test.dart';
import 'labels.dart';
import 'model.dart';
import 'painter.dart';
import 'units.dart';

/// The floor plan editor: floor tabs, the drawing surface and a palette.
///
/// Tap a palette item to add it, tap an element to select it, drag a selected
/// element to move it and drag its corners to resize. One finger on empty
/// space pans, two fingers zoom. Every change lands in [controller]; listen
/// to it and save `controller.document`.
class PlanEditor extends StatefulWidget {
  final PlanController controller;
  final PlanStyle style;
  final PlanLabels labels;

  /// A room was added from the palette.
  final ValueChanged<PlanRoom>? onRoomAdded;

  /// A fixture was put down.
  final ValueChanged<PlanFixture>? onFixturePlaced;

  /// A mark was dropped: the moment to ask for its reading, photo or sample.
  final ValueChanged<PlanMark>? onMarkPlaced;

  /// "Details" was pressed on a selected mark. Without it the button is hidden.
  final ValueChanged<PlanMark>? onMarkDetails;

  /// Decoded backdrop pictures by [PlanBackdrop.reportId]. The host loads
  /// them; a floor whose picture is not here is drawn without it.
  final Map<int, ui.Image> backdrops;

  /// Asked when a "not accessible" record wants a photo. Answer the key the
  /// plan should store for it, or null when nothing was taken.
  final Future<String?> Function()? onPickPhoto;

  /// The layer the editor opens on.
  final PlanLayer initialLayer;

  /// Lets people add their own finding, sample and box types, and rename or
  /// recolour the ones on offer (hold a chip in the palette). Called with
  /// the changed catalogue, which is already on the [controller]; keep it
  /// with your settings (`catalog.legendToJson()`) and pass it back next
  /// time. Without it the palette is fixed to what the catalogue holds.
  final ValueChanged<PlanCatalog>? onCatalogChanged;

  const PlanEditor({
    super.key,
    required this.controller,
    this.style = const PlanStyle(showGrid: true),
    this.labels = const PlanLabels(),
    this.onRoomAdded,
    this.onFixturePlaced,
    this.onMarkPlaced,
    this.onMarkDetails,
    this.onPickPhoto,
    this.backdrops = const {},
    this.initialLayer = PlanLayer.marks,
    this.onCatalogChanged,
  });

  @override
  State<PlanEditor> createState() => _PlanEditorState();
}

/// What the editor is showing on top of the rooms. One plan, two layers:
/// findings and samples on one, removal boxes on the other.
enum PlanLayer { marks, scope }

enum _Palette { rooms, walls, fixtures, marks, removal }

enum _Legend { finding, sample, scope }

/// The editor's own buttons keep a normal size whatever the host app's
/// theme says: a theme that makes filled buttons full width (a common
/// choice for forms) would otherwise break one placed in a row.
const _compactButton = ButtonStyle(minimumSize: WidgetStatePropertyAll(Size(64, 40)));

class _Drag {
  final PlanSelection selection;

  /// A removal box's corner being dragged.
  final PlanCorner? handle;

  /// A room corner being dragged; its number can change mid-drag.
  int? corner;

  /// A room wall being dragged (or bent).
  int? wall;

  _Drag(this.selection, {this.handle, this.corner, this.wall});

  bool get reshaping => handle != null || corner != null || wall != null;
}

class _PlanEditorState extends State<PlanEditor> {
  PlanViewport? _viewport;
  Size _size = Size.zero;

  /// The plan was panned or zoomed since it was last fitted to the screen.
  bool _moved = false;
  String? _fittedFloor;
  double _startScale = 1;
  _Drag? _drag;

  /// First end of the length being measured with the scale tool, in feet.
  Offset? _measureFrom;

  /// The outline being drawn with the draw tool, in screen points.
  List<Offset>? _stroke;

  /// Where the finger went down. A drag only starts once the finger has
  /// moved a little, so handles are looked for here, not where it started.
  Offset? _downAt;
  _Palette _palette = _Palette.rooms;
  late PlanLayer _layer = widget.initialLayer;

  /// Dragging a wall's middle dot bends it instead of moving it.
  bool _curveWalls = false;

  /// The reshaping hint was closed; it stays closed while the editor is open.
  bool _shapeHintClosed = false;

  bool get _onScope => _layer == PlanLayer.scope;

  PlanHit _hit(PlanViewport viewport, Offset screen) =>
      hitTestPlan(_c.floor, viewport, screen, selection: _c.selection, marks: !_onScope, scopes: _onScope);

  void _setLayer(PlanLayer layer) {
    if (layer == _layer) return;
    final hidden = layer == PlanLayer.scope ? PlanElement.mark : PlanElement.scope;
    if (_c.selection?.element == hidden) _c.select(null);
    if (_c.tool is MarkTool || _c.tool is ScopeTool) _c.tool = const SelectTool();
    setState(() => _layer = layer);
  }

  PlanController get _c => widget.controller;
  PlanLabels get _l => widget.labels;

  PlanViewport _ensureViewport(Size size) {
    final viewport = _viewport;
    if (viewport == null || _fittedFloor != _c.floorId || _size.isEmpty || (_size != size && !_moved)) {
      _viewport = _fit(size);
    } else if (_size != size) {
      // A zoomed plan keeps its zoom when the canvas changes size. When only
      // the height changed (the selection bar came or went) nothing moves,
      // so what was just tapped stays under the finger; when the device
      // turned, the middle stays in the middle.
      _viewport = size.width == _size.width
          ? viewport
          : PlanViewport(
              scale: viewport.scale,
              origin: viewport.origin + Offset(size.width - _size.width, size.height - _size.height) / 2,
            );
    }
    _fittedFloor = _c.floorId;
    _size = size;
    return _viewport!;
  }

  PlanViewport _fit(Size size) {
    _moved = false;
    final below = _c.showFloorBelow ? _c.floorBelow : null;
    final hasRooms = _c.floor.rooms.isNotEmpty;
    if (!hasRooms && (below == null || below.rooms.isEmpty)) {
      return PlanViewport(scale: 14, origin: Offset(size.width / 2 - 140, size.height / 2 - 112));
    }
    // With the floor below showing, keep it in the picture: it is what the
    // new floor is being lined up against.
    var bounds = hasRooms ? PlanGeometry.bounds(_c.floor, front: _c.document.front) : PlanGeometry.bounds(below!);
    if (hasRooms && below != null && below.rooms.isNotEmpty) {
      bounds = bounds.expandToInclude(PlanGeometry.bounds(below));
    }
    return PlanViewport.fit(bounds, size, maxScale: 22);
  }

  /// Brings a newly added room into view when it landed off screen.
  void _reveal(PlanRoom room) {
    final viewport = _viewport;
    if (viewport == null || _size.isEmpty) return;
    final box = Rect.fromPoints(
      viewport.toScreen(Offset(room.x, room.y)),
      viewport.toScreen(Offset(room.right, room.bottom)),
    );
    if (!(Offset.zero & _size).deflate(8).contains(box.topLeft) ||
        !(Offset.zero & _size).deflate(8).contains(box.bottomRight)) {
      setState(() => _viewport = _fit(_size));
    }
  }

  void _say(String message) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 2)));
  }

  // ---- gestures -------------------------------------------------------------

  Future<void> _onTap(Offset screen) async {
    final viewport = _viewport!;
    final at = viewport.toPlan(screen);
    // A finger is about 22 px wide whatever the zoom.
    final reach = (22 / viewport.scale).clamp(1.5, 6.0);
    final tool = _c.tool;
    switch (tool) {
      case SelectTool():
        _c.select(_hit(viewport, screen).selection);
      case OpeningTool(:final type):
        final opening = _c.addOpening(type, at, tolerance: reach);
        if (opening == null) return _say(_l.notNearWall);
        _c.tool = const SelectTool();
        if (type == OpeningType.inaccessible) await _editOpeningReason(opening);
      case FixtureTool(:final type):
        final fixture = _c.addFixture(type, at);
        _c.tool = const SelectTool();
        widget.onFixturePlaced?.call(fixture);
      case MarkTool(:final kind, :final type):
        final mark = _c.addMark(kind, type, at);
        _c.tool = const SelectTool();
        widget.onMarkPlaced?.call(mark);
      case ScopeTool(:final type):
        _c.addScope(type, at);
        _c.tool = const SelectTool();
      case DrawRoomTool():
        // Drawing is a drag; a tap does nothing.
        break;
      case MeasureTool():
        final from = _measureFrom;
        if (from == null) {
          setState(() => _measureFrom = at);
          return;
        }
        final drawn = (at - from).distance;
        setState(() => _measureFrom = null);
        _c.tool = const SelectTool();
        if (drawn < 0.5) return;
        final answer = await _askText(_l.howLong, _unit.number(drawn), label: _unitName, number: true);
        final typed = _parse(answer);
        if (typed == null || typed <= 0) return;
        _c.scaleFloor(_unit.toFeet(typed) / drawn);
        setState(() => _viewport = _fit(_size));
      case FrontDoorTool():
        final wall = PlanGeometry.nearestWall(_c.floor, at, tolerance: reach);
        if (wall == null) return _say(_l.notNearWall);
        _c.setFront(wall.room.id, wall.side);
        _c.tool = const SelectTool();
    }
  }

  void _onScaleStart(ScaleStartDetails details) {
    final viewport = _viewport!;
    _startScale = viewport.scale;
    _drag = null;
    final down = _downAt ?? details.localFocalPoint;
    if (details.pointerCount == 1 && _c.tool is DrawRoomTool) {
      setState(() => _stroke = [down, details.localFocalPoint]);
      return;
    }
    final selection = _c.selection;
    if (details.pointerCount != 1 || _c.tool is! SelectTool || selection == null) return;
    final hit = _hit(viewport, down);
    if (hit.handle != null || hit.corner != null || hit.wall != null) {
      _drag = _Drag(selection, handle: hit.handle, corner: hit.corner, wall: hit.wall);
    } else if (hit.selection == selection) {
      _drag = _Drag(selection);
    }
    if (_drag != null) _c.beginGesture();
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    final viewport = _viewport!;
    if (details.pointerCount > 1) {
      _endDrag();
      // A second finger turns a stroke into a zoom: drop what was drawn.
      _stroke = null;
      setState(() {
        _moved = true;
        final panned = viewport.panned(details.focalPointDelta);
        _viewport = panned.zoomed(_startScale * details.scale / panned.scale, details.localFocalPoint);
      });
      return;
    }
    if (_stroke != null) {
      setState(() => _stroke!.add(details.localFocalPoint));
      return;
    }
    final drag = _drag;
    if (drag == null) {
      setState(() {
        _moved = true;
        _viewport = viewport.panned(details.focalPointDelta);
      });
      return;
    }
    final id = drag.selection.id;
    final point = viewport.toPlan(details.localFocalPoint);
    final delta = details.focalPointDelta / viewport.scale;
    switch (drag.selection.element) {
      case PlanElement.room:
        if (drag.corner != null) {
          drag.corner = _c.moveRoomCorner(id, drag.corner!, point);
        } else if (drag.wall != null) {
          drag.wall = _curveWalls ? _c.bendRoomWall(id, drag.wall!, point) : _c.moveRoomWall(id, drag.wall!, point);
        } else {
          _c.moveRoom(id, delta);
        }
      case PlanElement.scope:
        drag.handle != null ? _c.resizeScope(id, drag.handle!, point) : _c.moveScope(id, delta);
      case PlanElement.opening:
        _c.slideOpening(id, point);
      case PlanElement.fixture:
        _c.moveFixture(id, delta);
      case PlanElement.mark:
        _c.moveMark(id, delta);
    }
  }

  Future<void> _endStroke() async {
    final stroke = _stroke;
    if (stroke == null) return;
    setState(() => _stroke = null);
    final viewport = _viewport!;
    final room = _c.addSketchedRoom([for (final p in stroke) viewport.toPlan(p)]);
    if (room == null) return _say(_l.drawTooSmall);
    _c.tool = const SelectTool();
    widget.onRoomAdded?.call(room);
    final preset = await _askRoomKind();
    if (preset != null) _c.setRoomKind(room.id, preset);
  }

  void _endDrag() {
    final drag = _drag;
    if (drag == null) return;
    _drag = null;
    if (!drag.reshaping) {
      if (drag.selection.element == PlanElement.room) _c.settleRoom(drag.selection.id);
      if (drag.selection.element == PlanElement.scope) _c.settleScope(drag.selection.id);
    }
    _c.endGesture();
  }

  /// Adds a type to the legend ([key] null) or changes the one under [key].
  Future<void> _editLegend(_Legend kind, [String? key]) async {
    final catalog = _c.catalog;
    final entries = switch (kind) {
      _Legend.finding => catalog.findings,
      _Legend.sample => catalog.samples,
      _Legend.scope => catalog.scopes,
    };
    final entry = await showDialog<LegendEntry>(
      context: context,
      builder: (context) => _LegendDialog(
        title: key == null ? _l.newType : _l.editType,
        current: entries[key],
        withCode: kind == _Legend.sample,
        labels: _l,
      ),
    );
    if (entry == null || entry.label.trim().isEmpty) return;
    final id = key ?? PlanCatalog.keyFor(entry.label, entries.keys);
    final next = switch (kind) {
      _Legend.finding => catalog.withFinding(id, entry),
      _Legend.sample => catalog.withSample(id, entry),
      _Legend.scope => catalog.withScope(id, entry),
    };
    _c.catalog = next;
    widget.onCatalogChanged?.call(next);
    // A new type is most likely about to be used.
    if (key == null) {
      _c.tool = switch (kind) {
        _Legend.finding => MarkTool(MarkKind.finding, id),
        _Legend.sample => MarkTool(MarkKind.sample, id),
        _Legend.scope => ScopeTool(id),
      };
    }
  }

  /// A palette chip for a legend line: hold it to rename or recolour.
  Widget _legendChip(_Legend kind, String key, LegendEntry entry, PlanTool tool, bool active) {
    final chip = _toolChip(entry.label, tool, active, avatar: _Swatch(entry.color, square: kind != _Legend.sample));
    if (widget.onCatalogChanged == null) return chip;
    return GestureDetector(onLongPress: () => _editLegend(kind, key), child: chip);
  }

  /// The chip that adds a type, when the host lets the legend change.
  List<Widget> _customChip(_Legend kind) => [
    if (widget.onCatalogChanged != null)
      Padding(
        padding: const EdgeInsets.only(right: 6),
        child: ActionChip(
          key: ValueKey('plan-custom-${kind.name}'),
          avatar: const Icon(Icons.add, size: 18),
          label: Text(_l.custom),
          onPressed: () => _editLegend(kind),
        ),
      ),
  ];

  /// Held on the plan: offer the marks, and drop the chosen one right there.
  Future<void> _onHold(Offset screen) async {
    final viewport = _viewport;
    if (viewport == null || _c.tool is! SelectTool) return;
    // Holding a dot of the selected room adds a corner (on a wall's middle)
    // or takes one away.
    final handle = _hit(viewport, screen);
    final selected = _c.selectedRoom;
    if (selected != null && handle.corner != null) {
      if (!_c.removeRoomCorner(selected.id, handle.corner!)) _say(_l.cornerNotRemoved);
      return;
    }
    if (selected != null && handle.wall != null) {
      _c.addRoomCorner(selected.id, handle.wall!);
      return;
    }
    if (_onScope || _c.floor.rooms.isEmpty) return;
    if (_hit(viewport, screen).selection?.element == PlanElement.mark) return;
    final at = viewport.toPlan(screen);
    final room = PlanGeometry.roomAt(_c.floor, at);
    final wall = room == null ? null : PlanGeometry.nearestWall(_c.floor.copyWith(rooms: [room]), at, tolerance: 400);
    final where = room == null ? _l.outside : [room.name, if (wall != null) _l.wallOf(wall.side.name)].join(' · ');
    final picked = await showModalBottomSheet<(MarkKind, String)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        final theme = Theme.of(context);
        Widget group(String title, MarkKind kind, Map<String, LegendEntry> entries) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 4),
              child: Text(
                title,
                style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final entry in entries.entries)
                  ActionChip(
                    avatar: _Swatch(entry.value.color, square: kind == MarkKind.finding),
                    label: Text(entry.value.label),
                    onPressed: () => Navigator.of(context).pop((kind, entry.key)),
                  ),
              ],
            ),
          ],
        );
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_l.addMark, style: theme.textTheme.titleMedium),
                Text(where, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                group(_l.findings, MarkKind.finding, _c.catalog.findings),
                group(_l.samples, MarkKind.sample, _c.catalog.samples),
              ],
            ),
          ),
        );
      },
    );
    if (picked == null || !mounted) return;
    final mark = _c.addMark(picked.$1, picked.$2, at);
    widget.onMarkPlaced?.call(mark);
  }

  /// The rooms of this floor in the order they are walked, to drag into a
  /// better one.
  Future<void> _editWalkOrder() {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => ListenableBuilder(
        listenable: _c,
        builder: (context, _) {
          final theme = Theme.of(context);
          final rooms = _c.floor.walkOrder;
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                    child: Text('${_l.walkOrder}: ${_c.floor.name}', style: theme.textTheme.titleMedium),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                    child: Text(
                      _l.walkOrderHint,
                      style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ),
                  Flexible(
                    child: ReorderableListView.builder(
                      key: const ValueKey('plan-walk-order'),
                      shrinkWrap: true,
                      buildDefaultDragHandles: false,
                      itemCount: rooms.length,
                      // onReorderItem only exists from Flutter 3.41.
                      // ignore: deprecated_member_use
                      onReorder: (from, to) => _c.reorderRoom(from, to > from ? to - 1 : to),
                      itemBuilder: (context, index) => ListTile(
                        key: ValueKey(rooms[index].id),
                        dense: true,
                        leading: CircleAvatar(
                          radius: 14,
                          backgroundColor: widget.style.label,
                          child: Text(
                            '${index + 1}',
                            style: TextStyle(color: widget.style.background, fontSize: 13, fontWeight: FontWeight.w700),
                          ),
                        ),
                        title: Text(rooms[index].name),
                        trailing: ReorderableDragStartListener(index: index, child: const Icon(Icons.drag_handle)),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                    child: TextButton.icon(
                      icon: const Icon(Icons.door_front_door_outlined),
                      label: Text(_l.renumber),
                      onPressed: _c.renumber,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// Which way the top of the plan faces.
  Future<void> _editNorth() {
    const points = {'N': 0, 'NE': 45, 'E': 90, 'SE': 135, 'S': 180, 'SW': 225, 'W': 270, 'NW': 315};
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => ListenableBuilder(
        listenable: _c,
        builder: (context, _) {
          final theme = Theme.of(context);
          final north = _c.document.north;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(_l.setNorth, style: theme.textTheme.titleMedium),
                            Text(
                              _l.northHint,
                              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      if (north != null) PlanCompass(north: north, size: 64, style: widget.style),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final point in points.entries)
                        ChoiceChip(
                          label: Text(point.key),
                          selected: north == point.value,
                          showCheckmark: false,
                          onSelected: (_) => _c.setNorth(point.value),
                        ),
                      ChoiceChip(
                        label: Text(_l.northNotSet),
                        selected: north == null,
                        showCheckmark: false,
                        onSelected: (_) => _c.setNorth(null),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text('${_l.degrees}: ${north == null ? _l.northNotSet : '$north°'}'),
                  Slider(
                    key: const ValueKey('plan-north-slider'),
                    value: (north ?? 0).toDouble(),
                    max: 355,
                    divisions: 71,
                    onChangeStart: (_) => _c.beginGesture(),
                    onChangeEnd: (_) => _c.endGesture(),
                    onChanged: (value) => _c.setNorth(value.round()),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // ---- dialogs --------------------------------------------------------------

  Future<String?> _askText(String title, String initial, {String? label, bool number = false}) {
    final text = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: text,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : null,
          decoration: InputDecoration(labelText: label ?? _l.name),
          onSubmitted: (value) => Navigator.of(context).pop(value),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(_l.cancel)),
          FilledButton(
            style: _compactButton,
            onPressed: () => Navigator.of(context).pop(text.text),
            child: Text(_l.save),
          ),
        ],
      ),
    );
  }

  PlanUnit get _unit => widget.style.unit;

  String get _unitName => _unit == PlanUnit.feet ? _l.feet : _l.metres;

  static double? _parse(String? text) => double.tryParse((text ?? '').replaceAll(',', '.').trim());

  /// Type a room's exact width and length, in the unit the plan is shown in.
  Future<void> _editRoomSize(PlanRoom room) async {
    final width = TextEditingController(text: _unit.number(room.w));
    final length = TextEditingController(text: _unit.number(room.h));
    const keyboard = TextInputType.numberWithOptions(decimal: true);
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${room.name}: ${_l.setSize.toLowerCase()}'),
        content: Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('plan-size-width'),
                controller: width,
                autofocus: true,
                keyboardType: keyboard,
                decoration: InputDecoration(labelText: _l.width, suffixText: _unit.symbol),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: TextField(
                key: const ValueKey('plan-size-length'),
                controller: length,
                keyboardType: keyboard,
                decoration: InputDecoration(labelText: _l.length, suffixText: _unit.symbol),
                onSubmitted: (_) => Navigator.of(context).pop(true),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(_l.cancel)),
          FilledButton(style: _compactButton, onPressed: () => Navigator.of(context).pop(true), child: Text(_l.save)),
        ],
      ),
    );
    if (saved != true) return;
    final w = _parse(width.text), h = _parse(length.text);
    if (w == null || h == null || w <= 0 || h <= 0) return;
    _c.setRoomSize(room.id, w: _unit.toFeet(w), h: _unit.toFeet(h));
  }

  /// After a room is drawn by hand: which kind is it?
  Future<RoomPreset?> _askRoomKind() {
    return showModalBottomSheet<RoomPreset>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_l.whatRoom, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final preset in _c.catalog.rooms)
                    if (!preset.lShaped)
                      ActionChip(label: Text(preset.label), onPressed: () => Navigator.of(context).pop(preset)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _editCorners(PlanRoom room) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => ListenableBuilder(
        listenable: _c,
        builder: (context, _) {
          final current = _c.floor.room(room.id);
          if (current == null) return const SizedBox.shrink();
          final limit = (current.w < current.h ? current.w : current.h) / 2;
          var radius = 0.0;
          for (final corner in NotchCorner.values) {
            if (current.corners.of(corner) > radius) radius = current.corners.of(corner);
          }
          final top = limit < 1 ? 1.0 : limit;
          final shown = (radius <= 0 ? 2.0 : radius).clamp(0.5, top);
          final names = {
            NotchCorner.nw: _l.topLeft,
            NotchCorner.ne: _l.topRight,
            NotchCorner.sw: _l.bottomLeft,
            NotchCorner.se: _l.bottomRight,
          };
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_l.roundCorners, style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final entry in names.entries)
                        if (!(current.shape == RoomShape.l && current.notch?.corner == entry.key))
                          FilterChip(
                            label: Text(entry.value),
                            selected: current.corners.of(entry.key) > 0,
                            onSelected: (on) =>
                                _c.setRoomCorners(room.id, current.corners.withCorner(entry.key, on ? shown : 0)),
                          ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text('${_l.cornerRadius}: ${_unit.length(shown)}'),
                  Slider(
                    value: shown,
                    min: 0.5,
                    max: top,
                    divisions: (top * 2 - 1).round().clamp(1, 80),
                    onChangeStart: (_) => _c.beginGesture(),
                    onChangeEnd: (_) => _c.endGesture(),
                    onChanged: current.corners.isSquare
                        ? null
                        : (value) {
                            var next = current.corners;
                            for (final corner in NotchCorner.values) {
                              if (next.of(corner) > 0) next = next.withCorner(corner, value);
                            }
                            _c.setRoomCorners(room.id, next);
                          },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// Asks why something could not be reached. Answers null when dismissed,
  /// and a record with an empty reason when "Accessible" was chosen.
  Future<RoomAccess?> _askAccess(RoomAccess? current, {required bool canClear}) {
    return showModalBottomSheet<RoomAccess>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => _AccessSheet(
        current: current,
        canClear: canClear,
        reasons: _c.catalog.accessReasons,
        labels: _l,
        onPickPhoto: widget.onPickPhoto,
      ),
    );
  }

  Future<void> _editRoomAccess(PlanRoom room) async {
    final answer = await _askAccess(room.access, canClear: room.access != null);
    if (answer == null) return;
    _c.setRoomAccess(room.id, answer.reason.isEmpty ? null : answer);
  }

  Future<void> _editOpeningReason(PlanOpening opening) async {
    final answer = await _askAccess(
      RoomAccess(reason: opening.reason ?? 'other', note: opening.note, photoKey: opening.photoKey),
      canClear: false,
    );
    if (answer == null || answer.reason.isEmpty) return;
    _c.updateOpening(
      opening.id,
      (o) => o.copyWith(reason: () => answer.reason, note: answer.note, photoKey: () => answer.photoKey),
    );
  }

  // ---- build ----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _c,
      builder: (context, _) => LayoutBuilder(
        builder: (context, constraints) {
          if (!_sideways(constraints)) {
            return Column(
              children: [
                _floorBar(context),
                _layerBar(context),
                Expanded(child: _canvas(context)),
                _selectionBar(context),
                _paletteBar(context),
              ],
            );
          }
          // Wider than tall: the bars go down the right-hand side, so the
          // plan keeps the whole height.
          final theme = Theme.of(context);
          final inset = MediaQuery.paddingOf(context).right;
          final width = (constraints.maxWidth * 0.34).clamp(260.0, 380.0) + inset;
          return Row(
            children: [
              Expanded(
                child: SafeArea(
                  top: false,
                  right: false,
                  bottom: false,
                  child: Column(
                    children: [
                      Expanded(child: _canvas(context)),
                      // Clear of the home bar when shown; without it the plan runs to the edge.
                      if (_c.selection != null)
                        SafeArea(top: false, left: false, right: false, child: _selectionBar(context)),
                    ],
                  ),
                ),
              ),
              Material(
                key: const ValueKey('plan-side-panel'),
                color: theme.colorScheme.surface,
                elevation: 6,
                child: SizedBox(
                  width: width,
                  child: SafeArea(
                    left: false,
                    child: Column(
                      children: [
                        _floorBar(context),
                        _layerBar(context),
                        Expanded(child: _paletteBar(context, side: true)),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Landscape, with room for a side panel beside a usable plan.
  static bool _sideways(BoxConstraints c) => c.maxWidth > c.maxHeight && c.maxWidth >= 560;

  Widget _layerBar(BuildContext context) {
    final theme = Theme.of(context);
    Widget segment(PlanLayer layer, String label) {
      final on = _layer == layer;
      return Expanded(
        child: InkWell(
          key: ValueKey('plan-layer-${layer.name}'),
          borderRadius: BorderRadius.circular(8),
          onTap: () => _setLayer(layer),
          child: Container(
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? theme.colorScheme.surface : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              boxShadow: on ? const [BoxShadow(color: Color(0x1F000000), blurRadius: 2, offset: Offset(0, 1))] : null,
            ),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelLarge?.copyWith(
                color: on ? theme.colorScheme.onSurface : theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(children: [segment(PlanLayer.marks, _l.layerMarks), segment(PlanLayer.scope, _l.layerScope)]),
      ),
    );
  }

  Widget _floorBar(BuildContext context) {
    final floors = [..._c.document.floors]..sort((a, b) => a.level.compareTo(b.level));
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          Expanded(
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              children: [
                for (final floor in floors)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(floor.name),
                      selected: floor.id == _c.floorId,
                      showCheckmark: false,
                      onSelected: (_) => _c.setFloor(floor.id),
                    ),
                  ),
                ActionChip(avatar: const Icon(Icons.add, size: 18), label: Text(_l.addFloor), onPressed: _c.addFloor),
              ],
            ),
          ),
          IconButton(tooltip: _l.undo, icon: const Icon(Icons.undo), onPressed: _c.canUndo ? _c.undo : null),
          IconButton(tooltip: _l.redo, icon: const Icon(Icons.redo), onPressed: _c.canRedo ? _c.redo : null),
          PopupMenuButton<String>(
            tooltip: _l.more,
            onSelected: _onMenu,
            itemBuilder: (context) => [
              CheckedPopupMenuItem(value: 'below', checked: _c.showFloorBelow, child: Text(_l.showFloorBelow)),
              CheckedPopupMenuItem(value: 'snap', checked: _c.snapToRooms, child: Text(_l.snapRooms)),
              CheckedPopupMenuItem(value: 'square', checked: _c.keepSquare, child: Text(_l.keepSquare)),
              const PopupMenuDivider(),
              PopupMenuItem(value: 'fit', child: Text(_l.fitToScreen)),
              PopupMenuItem(value: 'front', child: Text(_l.setFrontDoor)),
              PopupMenuItem(value: 'scale', child: Text(_l.setScale)),
              PopupMenuItem(value: 'north', child: Text(_l.setNorth)),
              if (_c.floor.rooms.length > 1) PopupMenuItem(value: 'walk', child: Text(_l.walkOrder)),
              if (_c.canRotatePlan) PopupMenuItem(value: 'turn', child: Text(_l.rotatePlan)),
              if (_c.floor.backdrop != null) ...[
                CheckedPopupMenuItem(
                  value: 'fade',
                  checked: _c.floor.backdrop!.opacity < 1,
                  child: Text(_l.fadePicture),
                ),
                PopupMenuItem(value: 'nopicture', child: Text(_l.removePicture)),
              ],
              if (_c.floor.rooms.isNotEmpty) PopupMenuItem(value: 'copy', child: Text(_l.copyFloor)),
              PopupMenuItem(value: 'rename', child: Text(_l.renameFloor)),
              if (_c.document.floors.length > 1) PopupMenuItem(value: 'remove', child: Text(_l.removeFloor)),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _onMenu(String value) async {
    switch (value) {
      case 'below':
        _c.showFloorBelow = !_c.showFloorBelow;
      case 'snap':
        _c.snapToRooms = !_c.snapToRooms;
      case 'square':
        _c.keepSquare = !_c.keepSquare;
      case 'fit':
        setState(() => _viewport = _fit(_size));
      case 'front':
        _c.tool = const FrontDoorTool();
      case 'scale':
        setState(() => _measureFrom = null);
        _c.tool = const MeasureTool();
      case 'north':
        await _editNorth();
      case 'walk':
        await _editWalkOrder();
      case 'turn':
        _c.rotatePlan();
        setState(() => _viewport = _fit(_size));
      case 'fade':
        final picture = _c.floor.backdrop;
        if (picture != null) _c.setBackdrop(picture.copyWith(opacity: picture.opacity < 1 ? 1 : 0.45));
      case 'nopicture':
        _c.setBackdrop(null);
      case 'rename':
        final floor = _c.floor;
        final name = await _askText(_l.renameFloor, floor.name);
        if (name != null) _c.renameFloor(floor.id, name);
      case 'copy':
        _c.duplicateFloor();
        setState(() => _viewport = _fit(_size));
      case 'remove':
        _c.removeFloor(_c.floorId);
    }
  }

  Widget _canvas(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final viewport = _ensureViewport(size);
        final floor = _c.floor;
        final toolHint = switch (_c.tool) {
          SelectTool() => null,
          OpeningTool() => _l.tapWall,
          DrawRoomTool() => _l.drawHint,
          MeasureTool() => _measureFrom == null ? _l.scaleFirst : _l.scaleSecond,
          FrontDoorTool() => _l.tapFrontWall,
          _ => _l.tapToPlace,
        };
        final shaping = _c.tool is SelectTool && _c.selectedRoom != null;
        final shapeHint = !shaping
            ? null
            : _curveWalls
            ? _l.curveHint
            : _shapeHintClosed
            ? null
            : _l.shapeHint;
        final toCheckRooms = _c.unconfirmedRooms;
        final toCheckBoxes = _onScope ? _c.suggestedScopes : 0;
        return Stack(
          children: [
            Positioned.fill(
              child: Listener(
                behavior: HitTestBehavior.translucent,
                onPointerDown: (event) => _downAt = event.localPosition,
                child: GestureDetector(
                  key: const ValueKey('plan-canvas'),
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (details) => _onTap(details.localPosition),
                  onLongPressStart: (details) => _onHold(details.localPosition),
                  onScaleStart: _onScaleStart,
                  onScaleUpdate: _onScaleUpdate,
                  onScaleEnd: (_) {
                    _endDrag();
                    _endStroke();
                  },
                  child: CustomPaint(
                    size: size,
                    painter: PlanPainter(
                      floor: floor,
                      document: _c.document,
                      viewport: viewport,
                      style: widget.style.copyWith(showMarks: !_onScope, showScopes: _onScope),
                      catalog: _c.catalog,
                      selection: _c.selection,
                      underlay: _c.showFloorBelow ? _c.floorBelow : null,
                      backdrop: widget.backdrops[floor.backdrop?.reportId],
                    ),
                    foregroundPainter: _stroke == null ? null : _StrokePainter(List.of(_stroke!), widget.style.accent),
                  ),
                ),
              ),
            ),
            if (_measureFrom != null && _c.tool is MeasureTool)
              Positioned(
                left: viewport.toScreen(_measureFrom!).dx - 7,
                top: viewport.toScreen(_measureFrom!).dy - 7,
                child: IgnorePointer(
                  child: Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: widget.style.accent,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                  ),
                ),
              ),
            if (_c.document.north != null)
              Positioned(
                top: 8,
                right: 8,
                child: GestureDetector(
                  key: const ValueKey('plan-compass'),
                  onTap: _editNorth,
                  child: PlanCompass(north: _c.document.north!, style: widget.style),
                ),
              ),
            if (floor.isBlank && toolHint == null)
              Positioned.fill(
                child: IgnorePointer(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        _l.emptyHint,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyLarge?.copyWith(color: widget.style.muted),
                      ),
                    ),
                  ),
                ),
              ),
            if (toolHint != null)
              Positioned(
                top: 8,
                left: 0,
                right: 0,
                child: Center(
                  child: InputChip(
                    label: Text(toolHint),
                    onDeleted: () => _c.tool = const SelectTool(),
                    backgroundColor: theme.colorScheme.inverseSurface,
                    labelStyle: TextStyle(color: theme.colorScheme.onInverseSurface),
                    deleteIconColor: theme.colorScheme.onInverseSurface,
                    side: BorderSide.none,
                  ),
                ),
              ),
            if (toolHint == null && shapeHint != null)
              Positioned(
                top: 8,
                left: 12,
                right: _c.document.north != null ? 60 : 12,
                child: Center(
                  child: InputChip(
                    key: const ValueKey('plan-shape-hint'),
                    label: Text(shapeHint, maxLines: 2, softWrap: true),
                    deleteButtonTooltipMessage: _l.dismiss,
                    onDeleted: () => setState(() {
                      if (_curveWalls) {
                        _curveWalls = false;
                      } else {
                        _shapeHintClosed = true;
                      }
                    }),
                    backgroundColor: theme.colorScheme.inverseSurface,
                    labelStyle: TextStyle(color: theme.colorScheme.onInverseSurface, fontSize: 12.5),
                    deleteIconColor: theme.colorScheme.onInverseSurface,
                    side: BorderSide.none,
                  ),
                ),
              ),
            if (toolHint == null && (toCheckRooms > 0 || toCheckBoxes > 0))
              Positioned(
                left: 12,
                right: 12,
                bottom: 8,
                child: Material(
                  elevation: 2,
                  borderRadius: BorderRadius.circular(12),
                  color: theme.colorScheme.secondaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            toCheckRooms > 0 ? _l.roomsToConfirm(toCheckRooms) : _l.boxesToConfirm(toCheckBoxes),
                            style: TextStyle(color: theme.colorScheme.onSecondaryContainer),
                          ),
                        ),
                        if (toCheckRooms > 0) TextButton(onPressed: _c.confirmAllRooms, child: Text(_l.confirmAll)),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  // ---- selection bar --------------------------------------------------------

  Widget _selectionBar(BuildContext context) {
    final selection = _c.selection;
    if (selection == null) return const SizedBox.shrink();
    final floor = _c.floor;
    final id = selection.id;
    String title = '';
    final actions = <Widget>[];

    // Things that change what the plan says get a worded chip; the everyday
    // verbs are icons, so the whole bar fits a phone without scrolling.
    Widget action(IconData icon, String label, VoidCallback onPressed) => Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ActionChip(avatar: Icon(icon, size: 18), label: Text(label), onPressed: onPressed),
    );
    Widget verb(IconData icon, String label, VoidCallback onPressed) =>
        IconButton(tooltip: label, icon: Icon(icon), visualDensity: VisualDensity.compact, onPressed: onPressed);

    switch (selection.element) {
      case PlanElement.room:
        final room = floor.room(id);
        if (room == null) return const SizedBox.shrink();
        title = room.name;
        if (!room.confirmed) actions.add(action(Icons.check, _l.confirm, () => _c.confirmRoom(id)));
        actions
          ..add(
            action(
              Icons.block,
              room.access == null
                  ? _l.notAccessible
                  : _c.catalog.accessReasons[room.access!.reason] ?? _l.notAccessible,
              () => _editRoomAccess(room),
            ),
          )
          ..add(
            IconButton(
              key: const ValueKey('plan-curve-walls'),
              tooltip: _l.curveWalls,
              icon: const Icon(Icons.looks),
              isSelected: _curveWalls,
              color: _curveWalls ? widget.style.accent : null,
              visualDensity: VisualDensity.compact,
              onPressed: () => setState(() => _curveWalls = !_curveWalls),
            ),
          )
          ..add(
            verb(Icons.edit_outlined, _l.rename, () async {
              final name = await _askText(_l.rename, room.name);
              if (name != null) _c.renameRoom(id, name);
            }),
          )
          ..add(verb(Icons.straighten, _l.setSize, () => _editRoomSize(room)))
          ..add(verb(Icons.rotate_90_degrees_cw_outlined, _l.rotate, () => _c.rotateRoom(id)));
        if (room.isPolygon && room.bulges.isNotEmpty) {
          actions.add(verb(Icons.horizontal_rule, _l.straightenWalls, () => _c.straightenWalls(id)));
        }
        if (!room.isPolygon) actions.add(verb(Icons.rounded_corner, _l.roundCorners, () => _editCorners(room)));
        actions.add(verb(Icons.copy_outlined, _l.duplicate, () => _c.duplicateRoom(id)));
      case PlanElement.opening:
        PlanOpening? opening;
        for (final o in floor.openings) {
          if (o.id == id) opening = o;
        }
        if (opening == null) return const SizedBox.shrink();
        final found = opening;
        title = _c.catalog.openings[found.type] ?? '';
        if (found.type == OpeningType.inaccessible) {
          actions.add(
            action(
              Icons.block,
              _c.catalog.accessReasons[found.reason] ?? _l.notAccessible,
              () => _editOpeningReason(found),
            ),
          );
        }
        actions
          ..add(
            verb(
              Icons.remove,
              _l.narrower,
              () => _c.updateOpening(id, (o) => o.copyWith(width: (o.width - 0.5).clamp(1.0, 40.0))),
            ),
          )
          ..add(
            verb(Icons.add, _l.wider, () {
              final length = PlanGeometry.openingWallLength(found, floor);
              _c.updateOpening(
                id,
                (o) => o.copyWith(width: (o.width + 0.5).clamp(1.0, (length - o.offset).clamp(1.0, 400.0))),
              );
            }),
          );
      case PlanElement.fixture:
        PlanFixture? fixture;
        for (final x in floor.fixtures) {
          if (x.id == id) fixture = x;
        }
        if (fixture == null) return const SizedBox.shrink();
        title = _c.catalog.fixtures[fixture.type] ?? '';
        actions.add(verb(Icons.rotate_90_degrees_cw_outlined, _l.rotate, () => _c.rotateFixture(id)));
      case PlanElement.mark:
        PlanMark? mark;
        for (final m in floor.marks) {
          if (m.id == id) mark = m;
        }
        if (mark == null) return const SizedBox.shrink();
        final found = mark;
        final entry = _c.catalog.markEntry(found);
        title = [if (found.label.isNotEmpty) found.label, entry?.label ?? found.type].join(' · ');
        if (widget.onMarkDetails != null) {
          actions.add(action(Icons.tune, _l.details, () => widget.onMarkDetails!(found)));
        }
      case PlanElement.scope:
        PlanScope? scope;
        for (final s in floor.scopes) {
          if (s.id == id) scope = s;
        }
        if (scope == null) return const SizedBox.shrink();
        final found = scope;
        title = _c.catalog.scopes[found.type]?.label ?? found.type;
        if (found.status == ScopeStatus.suggested) {
          actions.add(action(Icons.check, _l.confirm, () => _c.confirmScope(id)));
        }
        actions.add(
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: PopupMenuButton<String>(
              onSelected: (type) => _c.setScopeType(id, type),
              itemBuilder: (context) => [
                for (final entry in _c.catalog.scopes.entries)
                  PopupMenuItem(
                    value: entry.key,
                    child: Row(
                      children: [
                        _Swatch(entry.value.color, square: true),
                        const SizedBox(width: 10),
                        Text(entry.value.label),
                      ],
                    ),
                  ),
              ],
              child: Chip(avatar: const Icon(Icons.swap_horiz, size: 18), label: Text(title)),
            ),
          ),
        );
    }

    final suggested =
        selection.element == PlanElement.scope &&
        floor.scopes.any((s) => s.id == id && s.status == ScopeStatus.suggested);
    actions.add(verb(Icons.delete_outline, suggested ? _l.dismiss : _l.delete, _c.deleteSelected));

    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerHigh,
      child: SizedBox(
        height: 52,
        // Every action is built (not only those on screen), so each is there
        // to find and scroll to.
        child: SingleChildScrollView(
          key: const ValueKey('plan-selection-actions'),
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Row(
            children: [
              // A scope's name is already on its type chip.
              if (selection.element != PlanElement.scope)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 110),
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                  ),
                ),
              for (final a in actions) Center(child: a),
            ],
          ),
        ),
      ),
    );
  }

  // ---- palette --------------------------------------------------------------

  Widget _paletteBar(BuildContext context, {bool side = false}) {
    final theme = Theme.of(context);
    final names = {
      _Palette.rooms: _l.rooms,
      _Palette.walls: _l.walls,
      _Palette.fixtures: _l.fixtures,
      _Palette.marks: _l.marks,
    };
    final tabs = _onScope
        ? null
        : SizedBox(
            height: 40,
            child: Row(
              children: [
                for (final entry in names.entries)
                  Expanded(
                    child: InkWell(
                      onTap: () => setState(() => _palette = entry.key),
                      child: Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              width: 2,
                              color: _palette == entry.key ? theme.colorScheme.primary : Colors.transparent,
                            ),
                          ),
                        ),
                        child: Text(
                          entry.value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: _palette == entry.key
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
    if (side) {
      // Beside the plan the chips wrap down the panel instead of scrolling
      // sideways, so every one is in sight.
      return Column(
        children: [
          ?tabs,
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(12, 10, 6, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (index, row) in _paletteRows().indexed)
                    Padding(
                      padding: EdgeInsets.only(top: index == 0 ? 0 : 12),
                      child: Wrap(key: ValueKey('plan-palette-${_palette.name}-$index'), runSpacing: 6, children: row),
                    ),
                ],
              ),
            ),
          ),
        ],
      );
    }
    return Material(
      color: theme.colorScheme.surface,
      elevation: 6,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ?tabs,
            // Marks get a row each for findings and samples, so both kinds
            // are in sight without scrolling past the other.
            for (final (index, row) in _paletteRows().indexed)
              SizedBox(
                height: 52,
                child: ListView(
                  key: ValueKey('plan-palette-${_palette.name}-$index'),
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  children: row,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _toolChip(String label, PlanTool tool, bool active, {Widget? avatar}) => Padding(
    padding: const EdgeInsets.only(right: 6),
    child: ChoiceChip(
      avatar: avatar,
      label: Text(label),
      selected: active,
      showCheckmark: false,
      onSelected: (_) => _c.tool = active ? const SelectTool() : tool,
    ),
  );

  List<List<Widget>> _paletteRows() {
    final catalog = _c.catalog;
    final tool = _c.tool;
    switch (_onScope ? _Palette.removal : _palette) {
      case _Palette.rooms:
        return [
          [
            _toolChip(_l.draw, const DrawRoomTool(), tool is DrawRoomTool, avatar: const Icon(Icons.gesture, size: 18)),
            for (final preset in catalog.rooms)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ActionChip(
                  avatar: Icon(preset.lShaped ? Icons.space_dashboard_outlined : Icons.add, size: 18),
                  label: Text(preset.label),
                  onPressed: () {
                    _c.tool = const SelectTool();
                    final room = _c.addRoom(preset);
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) _reveal(room);
                    });
                    widget.onRoomAdded?.call(room);
                  },
                ),
              ),
          ],
        ];
      case _Palette.walls:
        return [
          [
            for (final entry in catalog.openings.entries)
              _toolChip(entry.value, OpeningTool(entry.key), tool is OpeningTool && tool.type == entry.key),
            _toolChip(
              _l.frontDoor,
              const FrontDoorTool(),
              tool is FrontDoorTool,
              avatar: const Icon(Icons.door_front_door_outlined, size: 18),
            ),
          ],
        ];
      case _Palette.fixtures:
        return [
          [
            for (final entry in catalog.fixtures.entries)
              _toolChip(entry.value, FixtureTool(entry.key), tool is FixtureTool && tool.type == entry.key),
          ],
        ];
      case _Palette.marks:
        return [
          [
            for (final entry in catalog.findings.entries)
              _legendChip(
                _Legend.finding,
                entry.key,
                entry.value,
                MarkTool(MarkKind.finding, entry.key),
                tool is MarkTool && tool.kind == MarkKind.finding && tool.type == entry.key,
              ),
            ..._customChip(_Legend.finding),
          ],
          [
            for (final entry in catalog.samples.entries)
              _legendChip(
                _Legend.sample,
                entry.key,
                entry.value,
                MarkTool(MarkKind.sample, entry.key),
                tool is MarkTool && tool.kind == MarkKind.sample && tool.type == entry.key,
              ),
            ..._customChip(_Legend.sample),
          ],
        ];
      case _Palette.removal:
        return [
          [
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ActionChip(
                avatar: const Icon(Icons.auto_fix_high_outlined, size: 18),
                label: Text(_l.suggestBoxes),
                onPressed: () {
                  if (_c.suggestScopes() == 0) _say(_l.nothingToSuggest);
                },
              ),
            ),
            for (final entry in catalog.scopes.entries)
              _legendChip(
                _Legend.scope,
                entry.key,
                entry.value,
                ScopeTool(entry.key),
                tool is ScopeTool && tool.type == entry.key,
              ),
            ..._customChip(_Legend.scope),
          ],
        ];
    }
  }
}

class _StrokePainter extends CustomPainter {
  final List<Offset> points;
  final Color color;
  const _StrokePainter(this.points, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final p in points.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_StrokePainter old) => old.points.length != points.length;
}

class _Swatch extends StatelessWidget {
  final Color color;
  final bool square;
  const _Swatch(this.color, {this.square = false});

  @override
  Widget build(BuildContext context) => Container(
    width: 14,
    height: 14,
    decoration: BoxDecoration(
      color: square ? color.withValues(alpha: 0.25) : color,
      border: Border.all(color: color, width: 2),
      shape: square ? BoxShape.rectangle : BoxShape.circle,
      borderRadius: square ? BorderRadius.circular(3) : null,
    ),
  );
}

/// Name, colour and (for a sample) the letter of one legend line.
class _LegendDialog extends StatefulWidget {
  final String title;
  final LegendEntry? current;
  final bool withCode;
  final PlanLabels labels;
  const _LegendDialog({required this.title, required this.current, required this.withCode, required this.labels});

  static const colours = [
    Color(0xFFDC2626),
    Color(0xFFF28C28),
    Color(0xFFEAB308),
    Color(0xFF2E9E44),
    Color(0xFF0F766E),
    Color(0xFF00B4D8),
    Color(0xFF2563EB),
    Color(0xFF7C3AED),
    Color(0xFFD6249F),
    Color(0xFF92400E),
    Color(0xFF6B7280),
    Color(0xFF0F172A),
  ];

  @override
  State<_LegendDialog> createState() => _LegendDialogState();
}

class _LegendDialogState extends State<_LegendDialog> {
  late final _name = TextEditingController(text: widget.current?.label ?? '');
  late final _code = TextEditingController(text: widget.current?.code ?? '');
  late Color _color = widget.current?.color ?? _LegendDialog.colours[7];

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    var code = _code.text.trim().toUpperCase();
    if (widget.withCode && code.isEmpty) code = name.substring(0, 1).toUpperCase();
    Navigator.of(context).pop(LegendEntry(name, _color, code: widget.withCode ? code : ''));
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.labels;
    final colours = [if (!_LegendDialog.colours.contains(_color)) _color, ..._LegendDialog.colours];
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: const ValueKey('plan-legend-name'),
              controller: _name,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(labelText: l.name),
              onSubmitted: (_) => _save(),
            ),
            if (widget.withCode)
              TextField(
                key: const ValueKey('plan-legend-code'),
                controller: _code,
                maxLength: 3,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(labelText: l.letter, counterText: ''),
              ),
            const SizedBox(height: 16),
            Text(l.colour, style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final colour in colours)
                  InkWell(
                    key: ValueKey('plan-legend-colour-${colour.toARGB32().toRadixString(16)}'),
                    customBorder: const CircleBorder(),
                    onTap: () => setState(() => _color = colour),
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: colour,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: colour == _color ? Theme.of(context).colorScheme.onSurface : Colors.transparent,
                          width: 3,
                        ),
                      ),
                      child: colour == _color ? const Icon(Icons.check, size: 18, color: Colors.white) : null,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l.cancel)),
        FilledButton(style: _compactButton, onPressed: _save, child: Text(l.save)),
      ],
    );
  }
}

class _AccessSheet extends StatefulWidget {
  final RoomAccess? current;
  final bool canClear;
  final Map<String, String> reasons;
  final PlanLabels labels;
  final Future<String?> Function()? onPickPhoto;

  const _AccessSheet({
    required this.current,
    required this.canClear,
    required this.reasons,
    required this.labels,
    required this.onPickPhoto,
  });

  @override
  State<_AccessSheet> createState() => _AccessSheetState();
}

class _AccessSheetState extends State<_AccessSheet> {
  late String _reason = widget.current?.reason ?? widget.reasons.keys.first;
  late String? _photoKey = widget.current?.photoKey;
  late final _note = TextEditingController(text: widget.current?.note ?? '');

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.labels;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.whyNotAccessible, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final entry in widget.reasons.entries)
                  ChoiceChip(
                    label: Text(entry.value),
                    selected: _reason == entry.key,
                    onSelected: (_) => setState(() => _reason = entry.key),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              minLines: 1,
              maxLines: 3,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(labelText: l.note, border: const OutlineInputBorder()),
            ),
            if (widget.onPickPhoto != null) ...[
              const SizedBox(height: 8),
              TextButton.icon(
                icon: Icon(_photoKey == null ? Icons.photo_camera_outlined : Icons.check_circle_outline),
                label: Text(_photoKey == null ? l.addPhoto : l.photoAdded),
                onPressed: () async {
                  final key = await widget.onPickPhoto!();
                  if (key != null && mounted) setState(() => _photoKey = key);
                },
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                if (widget.canClear)
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(const RoomAccess(reason: '')),
                    child: Text(l.accessible),
                  ),
                const Spacer(),
                FilledButton(
                  style: _compactButton,
                  onPressed: () => Navigator.of(
                    context,
                  ).pop(RoomAccess(reason: _reason, note: _note.text.trim(), photoKey: _photoKey)),
                  child: Text(l.save),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
