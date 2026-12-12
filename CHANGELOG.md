## 0.4.1

- Taps land on what the finger meant. Every reach is measured on screen, about a fingertip (`kPlanTouchRadius`, 24 px) at any zoom, instead of in feet or at a size that shrank or grew with the zoom.
- The nearest thing wins: two marks side by side, a door near a corner, a room's corner or its wall's middle dot on a short wall.
- Doors, windows, marks and fixtures come before walls and rooms, so a door is picked even when the tap falls on the wall beside it or just inside the room. A big fixture is picked anywhere on it when zoomed in.
- A tap just outside a room's wall picks the room; between two rooms, the one whose wall is nearer.
- Handles of the selected room or removal box still win over everything else, now with the same fingertip reach.
- A zoomed-in plan keeps its zoom when the selection bar comes or goes, and nothing moves under the finger. It used to jump back to the whole floor on every tap.
- Landscape: when the editor is wider than tall, the floor tabs, layer switch and palette go down the right-hand side and the plan keeps the whole height. The palette's chips wrap there, so all of them are in sight. Portrait is unchanged.
- `hitTestPlan` takes a `reach`.

## 0.4.0

- Rooms of any shape. A selected room has its handles on its real corners, including the inside corner of an L, and a dot in the middle of each wall. Drag a corner to move it, drag a wall's dot to move the wall, hold a dot to add a corner, hold a corner to take it away.
- "Keep walls square" (in the menu, `PlanController.keepSquare`): level and upright walls stay so while a corner moves, so a rectangle stays a rectangle and an L stays an L. Off, a corner moves on its own.
- Curved walls: "Curve walls" on the selection bar, then drag a wall's dot to bow it out or in. "Straighten walls" takes the curves out again. Areas count the curves.
- The model: `RoomShape.poly` with `PlanRoom.points` (corners relative to the room's box, clockwise) and `PlanRoom.bulges` (per wall, feet the middle stands out). `PlanRoom.polygon(...)` builds one from corners. `PlanOpening.edge` says which wall of such a room a door is on. Rectangles, Ls and rounded rooms read and write exactly as before.
- `PlanController.moveRoomCorner`, `moveRoomWall`, `bendRoomWall`, `addRoomCorner`, `removeRoomCorner`, `setWallBulge` and `straightenWalls`. Doors and windows stay on their walls as a room changes shape.
- `outline.dart`: the arithmetic of such outlines (area, arcs, wall lengths), exported.
- A picture under a floor is drawn with the best filter, so a plan's small print stays readable when zoomed in.
- New words in `PlanLabels`: `keepSquare`, `curveWalls`, `curveHint`, `shapeHint`, `straightenWalls`, `cornerNotRemoved`.

## 0.3.2

- The editor's own Save buttons keep a normal size whatever the host app's theme says. An app whose filled buttons fill their width (`minimumSize: Size.fromHeight(...)`) could not lay out the "Not accessible" sheet for a room or a wall, so the reason could not be saved.
- Tests for duplicating and deleting rooms in every order, and for holding the plan to add a mark while something is selected.

## 0.3.1

- Your own marks, names and colours, made easy: `PlanCatalog.withFinding`, `withSample`, `withScope`, `without` and `copyWith` rename, recolour, add or drop a legend line.
- `PlanEditor(onCatalogChanged:)` lets people add their own finding, sample and box types from the palette ("Custom"), and rename or recolour any of them by holding its chip.
- `PlanCatalog.legendToJson` and `withLegendJson` keep a custom legend with your settings. `PlanController.catalog` can now be set while the editor is open.

## 0.3.0

- Two layers in the editor: "Findings & samples" and "Removal". One plan, two views of it, so marks and removal boxes never crowd each other. The Removal palette tab is replaced by the layer switch; open on either with `PlanEditor(initialLayer:)`.
- Hold a finger on the plan to add a mark right there: a sheet names the room and nearest wall and offers every finding and sample type.
- North: "Set north" in the menu, `PlanController.setNorth`, and a compass on the editor, on `PlanView` (`showCompass`) and in exports. `PlanCompass` and `paintPlanCompass` draw it anywhere else.
- Rotate the whole plan a quarter turn, every floor together, with north following (`PlanController.rotatePlan`, `canRotatePlan`).
- Walk order: a sheet to drag rooms into the order they are walked, and to number them again from the front door.
- `PlanExport` adds a north arrow, a scale bar in the plan's unit and a `footer` line (`compass`, `scaleBar`, `footer`). The picture is a little taller than before because of the scale bar strip; pass `scaleBar: false` for the old shape.
- New words in `PlanLabels` for all of the above.

## 0.2.0

- Sizes in metres: `PlanStyle.unit` (`PlanUnit.feet` or `PlanUnit.metres`) changes what is shown and typed. The stored plan stays in feet.
- Exact room size: a "Set the size" action on a selected room, and `PlanController.setRoomSize`.
- Duplicate a room with its doors, windows and fixtures (`duplicateRoom`), and copy a floor's layout to a new floor (`duplicateFloor`).
- The "FRONT" marker now has room when a floor is fitted to the screen or exported (`PlanGeometry.bounds(front:)`), and no longer overlaps its arrow on a west or east wall.
- Small rooms read better: the name moves beside the number badge, and the area line is left out when fixtures need the space.
- `PlanView` and the painter no longer import Material.
- Screenshots, a repository link and a fuller README.

## 0.1.0

- First release.
- `PlanDocument`: an immutable, JSON-serialisable plan of floors, rooms (rectangles and L shapes), wall openings, fixtures, finding and sample marks, and removal boxes.
- `PlanController`: every edit as a method, with undo and redo, room snapping and walk-order numbering from the front door.
- `PlanEditor`: a touch editor with floor tabs, a palette, drag to move, corner handles to resize, and pinch to zoom.
- `PlanView`: a read-only, zoomable viewer with room and mark taps.
- `PlanScopeRules`: draft removal boxes suggested from the marks on a floor.
- Freehand room drawing (`DrawRoomTool`, `PlanSketch`), rounded room corners (`RoomCorners`), a picture backdrop per floor (`PlanBackdrop`) with scale setting, and `PlanExport` for PNG output with a legend.
