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
