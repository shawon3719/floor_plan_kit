# floor_plan_kit

[![pub package](https://img.shields.io/pub/v/floor_plan_kit.svg)](https://pub.dev/packages/floor_plan_kit)
[![pub points](https://img.shields.io/pub/points/floor_plan_kit)](https://pub.dev/packages/floor_plan_kit/score)
[![license: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

A phone-first floor plan editor for Flutter. Tap rooms onto a grid or draw
them with a finger, add doors, windows and fixtures, mark what you found and
where, and box the areas that need work. The whole plan is one plain JSON
document, and the package has no dependencies beyond Flutter.

<p>
  <img src="https://raw.githubusercontent.com/shawon3719/floor_plan_kit/main/screenshots/1-editor.webp" width="24%" alt="A floor plan with rooms, doors, fixtures and marks in the editor" />
  <img src="https://raw.githubusercontent.com/shawon3719/floor_plan_kit/main/screenshots/3-draw.webp" width="24%" alt="Drawing a room's outline with a finger" />
  <img src="https://raw.githubusercontent.com/shawon3719/floor_plan_kit/main/screenshots/4-marks.webp" width="24%" alt="Finding and sample marks on the plan" />
  <img src="https://raw.githubusercontent.com/shawon3719/floor_plan_kit/main/screenshots/6-trace.webp" width="24%" alt="Marking up an existing plan laid under the floor" />
</p>

## Why this one

It is built for the person standing in the building with a phone, who has a
couple of minutes to get the layout down and then needs it in a report. It is
an editor first, not a viewer or a desktop CAD canvas shrunk to fit.

- **Fast on a phone.** A room is one tap, or one rough stroke with a finger
  that is squared up into a rectangle or an L. Rooms snap to their
  neighbours. Sizes show while you drag, or type them exactly.
- **Made for inspections.** Finding marks, numbered samples, rooms and wall
  stretches that could not be accessed, and removal boxes are part of the
  model, with a key drawn for you. Nothing like it has to be built on top.
- **Works with a plan you already have.** Lay a scan, a photo or an exported
  plan under a floor, set the scale from one wall you know, and mark it up as
  it is.
- **Yours to store.** One immutable document that round-trips through
  `toJson` and `fromJson`. No backend, no account, no platform code. It runs
  on Android, iOS, web, macOS, Windows and Linux.
- **Yours to restyle.** Every word (`PlanLabels`), colour (`PlanStyle`), room
  preset and legend entry (`PlanCatalog`) can be replaced, and sizes can be
  shown in feet or metres.
- **Usable without the editor.** `PlanController` exposes every edit as a
  method with undo and redo, `PlanView` shows a plan read-only, and
  `PlanExport` turns a floor into a PNG with a title and a key.

<p>
  <img src="https://raw.githubusercontent.com/shawon3719/floor_plan_kit/main/screenshots/7-export.webp" width="70%" alt="An exported floor with a title and a key to the marks used" />
</p>

## What is in it

- **`PlanEditor`**: the editor. Floor tabs, a palette (rooms, walls, fixtures,
  marks), drag to move, corner handles to resize with live dimensions, exact
  size entry, pinch to zoom, undo and redo.
- **Two layers**: findings and samples on one, removal boxes on the other, so
  neither hides the other. One plan underneath.
- **North and walk order**: set where north is and a compass follows the plan
  into every view and export. Rooms are numbered from the front door, and the
  order can be dragged into the one actually walked.
- **Freehand**: draw a room's outline with a finger and it is squared up into
  a rectangle or an L, selected and ready to correct by its handles.
- **A picture underneath**: lay a scan or an exported plan under a floor, set
  its scale from one known wall, and mark it up. The picture stays the
  drawing; rooms become light outlines over it.
- **Several floors**: add floors, show the floor below while lining up the one
  above, or copy a whole floor's layout to a new one.
- **`PlanView`**: a read-only, zoomable picture of a floor, with taps on rooms
  and marks and a long press that reports the point in plan feet.
- **`PlanController`**: every edit as a method. Use it without the editor to
  build a plan in code or to drive your own UI.
- **`PlanDocument`**: the immutable model. `toJson` and `fromJson` round-trip
  it; unknown keys from a newer version are tolerated.
- **`PlanExport`**: one floor as an image or PNG bytes, with a title, a north
  arrow, a scale bar, a footer line and a key to the marks used, for saving
  or sharing.
- **`PlanScopeRules`**: draft removal boxes from fixed rules (growth or
  moisture suggests removal with containment, a stain or thermal anomaly
  suggests further investigation). They stay drafts until a person confirms.
- **`PlanUnit`**: show and type sizes in feet or metres. The stored plan does
  not change.

## Use

```dart
final controller = PlanController(document: PlanDocument.fromJson(saved));

controller.addListener(() => save(controller.document.toJson()));

PlanEditor(
  controller: controller,
  onMarkPlaced: (mark) => askForReading(mark),
);
```

Show a finished plan:

```dart
PlanView(
  document: document,
  roomColor: (room) => visited.contains(room.id) ? Colors.green.shade50 : null,
  onRoomTap: (room) => openRoom(room),
);
```

Build one in code:

```dart
final controller = PlanController();
final living = controller.addRoom(controller.catalog.roomPreset('living')!);
controller.addOpening(OpeningType.door, Offset(living.centerX, living.bottom));
controller.addMark(MarkKind.sample, 'air', Offset(living.centerX, living.centerY));
```

Export a floor and put a picture under one:

```dart
final png = await PlanExport.toPng(document, floorId, title: 'Ground floor');

controller.setBackdrop(const PlanBackdrop(reportId: 7, w: 52, h: 40));
PlanEditor(controller: controller, backdrops: {7: decodedImage});
```

The package never loads a backdrop itself. `reportId` is your own id for the
picture; you decode it and hand it over, so it can come from a file, your
server or the camera.

Show and type sizes in metres:

```dart
PlanEditor(
  controller: controller,
  style: const PlanStyle(showGrid: true, unit: PlanUnit.metres),
);
```

Start an upper floor from the one below, or repeat a room:

```dart
controller.duplicateFloor();          // same rooms, doors and fixtures, one level up
controller.duplicateRoom(bedroom.id); // lands beside the original
controller.setRoomSize(bedroom.id, w: 12, h: 10.5);
```

## The plan

Coordinates are feet, x to the right and y down, per floor, whatever unit the
editor shows. Sizes are approximate by design: this is a sketch, not a survey.

| Part | What it holds |
|---|---|
| Room | A rectangle or an L (optionally with rounded corners), or any outline drawn by its corners with straight or curved walls; a name and type, its place in the walk order, and optionally why it could not be assessed |
| Opening | A door, window, stairs, plain opening or an inaccessible stretch, on one side of a room |
| Fixture | Tub, shower, toilet, sink, dishwasher, washer/dryer, water heater, air handler |
| Mark | A finding (moisture, water damage, thermal, growth) or a numbered sample (air, swab, tape lift, wall cavity) |
| Scope | A box for the removal diagram: removal, containment, investigate, cleaning and variants |

Rooms carry an optional `roomId`, marks an optional `sampleId` and `photoKey`,
so a plan can point at your own records.

## Make it yours

Nothing about the wording or the colours is fixed.

### Your own marks, names and colours

The marks on offer ("Elevated Moisture", "Air Cassette" and the rest) are only
the defaults in `PlanCatalog`. Rename one, recolour it, add your own or drop
the ones you do not use:

```dart
final catalog = PlanCatalog.standard
    // Rename and recolour a built-in line.
    .withFinding('moisture', const LegendEntry('Damp', Color(0xFF0EA5E9)))
    // Add your own finding.
    .withFinding('asbestos', const LegendEntry('Asbestos', Color(0xFF7C3AED)))
    // Add your own sample; the code is the letter on the mark (R1, R2, ...).
    .withSample('radon', const LegendEntry('Radon canister', Color(0xFF0F766E), code: 'R'))
    // Add your own box type.
    .withScope('seal', const LegendEntry('Seal and paint', Color(0xFF92400E)))
    // Drop what you do not use.
    .without(samples: ['wall_cavity']);

final controller = PlanController(catalog: catalog);
```

Pass the same catalogue to `PlanView` and `PlanExport` and the plan, the
palette and the exported key all follow it. Or start from nothing:
`PlanCatalog(findings: {...}, samples: {...}, scopes: {...})`.

To let the people using your app add their own, give the editor
`onCatalogChanged`. A "Custom" chip appears at the end of each palette row
(name, colour, and a letter for samples), and holding any chip renames or
recolours it:

```dart
PlanEditor(
  controller: controller,
  onCatalogChanged: (catalog) => settings.save(catalog.legendToJson()),
);

// Next time:
final catalog = PlanCatalog.standard.withLegendJson(settings.load());
```

A mark stores the key of its type (`asbestos`), not its label or colour, so
old plans follow a rename.

### Everything else

`PlanCatalog` also holds the room presets and the reasons a room can be
inaccessible. `PlanLabels` holds every word the editor shows, for translating
or rewording. `PlanStyle` holds the colours, the font, the unit and what is
drawn. Pass your own to any of them.

## Gestures

- Tap a palette item to add it. Rooms land beside the last one; everything
  else waits for a tap on the plan.
- Tap an element to select it. Drag a selected element to move it. A tap
  reaches about a fingertip (`kPlanTouchRadius`) at any zoom; the nearest
  thing wins, and doors, windows, marks and fixtures come before walls and
  rooms. Handles of the selected item come first of all.
- A selected room has a handle on each of its real corners (also the inside
  corner of an L) and a dot in the middle of each wall. Drag a corner to move
  it; with "Keep walls square" on (the menu), level and upright walls stay so
  and a rectangle stays a rectangle. Drag a wall's dot to move that wall.
- Hold a wall's dot to add a corner there; hold a corner to take it away.
- "Curve walls" on the selection bar: then dragging a wall's dot bows the wall
  out or in. Drag it back near straight and it snaps straight.
- One finger on empty space pans. Two fingers zoom.
- With the Draw tool, one finger draws a room's outline. Lift to square it up.
- "Set the scale": tap both ends of a wall, then type its real length.
- With a room selected: type its exact size, round its corners, rotate it,
  duplicate it, or mark it as not accessible.
- Hold a finger on the plan to add a mark at that spot.
- In the menu: set north, change the walk order, or turn the whole plan a
  quarter.
- Turn the phone on its side and the bars move down the right-hand side, so
  the plan keeps the whole height.

## Author

Built and maintained by **Masudul Hasan Shawon**
([@shawon3719](https://github.com/shawon3719)).

If this package saves you time, a like on
[pub.dev](https://pub.dev/packages/floor_plan_kit) or a star on
[GitHub](https://github.com/shawon3719/floor_plan_kit) helps other people find
it. Bugs and ideas are welcome in the
[issue tracker](https://github.com/shawon3719/floor_plan_kit/issues).

## Licence

MIT. See [LICENSE](LICENSE).
