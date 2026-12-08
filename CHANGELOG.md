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
