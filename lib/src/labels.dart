/// The words the editor shows. Pass your own to translate or reword it.
class PlanLabels {
  final String rooms;
  final String walls;
  final String fixtures;
  final String marks;
  final String removal;
  final String addFloor;
  final String undo;
  final String redo;
  final String rotate;
  final String delete;
  final String more;
  final String showFloorBelow;
  final String snapRooms;
  final String renameFloor;
  final String removeFloor;
  final String fitToScreen;
  final String rename;
  final String name;
  final String save;
  final String cancel;
  final String notAccessible;
  final String accessible;
  final String whyNotAccessible;
  final String note;
  final String addPhoto;
  final String photoAdded;
  final String frontDoor;
  final String setFrontDoor;
  final String tapFrontWall;
  final String details;
  final String confirm;
  final String confirmAll;
  final String dismiss;
  final String suggestBoxes;
  final String nothingToSuggest;
  final String wider;
  final String narrower;
  final String findings;
  final String samples;
  final String emptyHint;
  final String tapWall;
  final String tapToPlace;
  final String notNearWall;
  final String draw;
  final String drawHint;
  final String drawTooSmall;
  final String whatRoom;
  final String roundCorners;
  final String keepSquare;
  final String curveWalls;
  final String curveHint;
  final String shapeHint;
  final String straightenWalls;
  final String cornerNotRemoved;
  final String cornerRadius;
  final String topLeft;
  final String topRight;
  final String bottomLeft;
  final String bottomRight;
  final String setScale;
  final String scaleFirst;
  final String scaleSecond;
  final String howLong;
  final String feet;
  final String metres;
  final String setSize;
  final String width;
  final String length;
  final String duplicate;
  final String copyFloor;
  final String Function(String floor) copyOf;
  final String rotatePlan;
  final String setNorth;
  final String northHint;
  final String northNotSet;
  final String degrees;
  final String walkOrder;
  final String walkOrderHint;
  final String renumber;
  final String addMark;
  final String outside;
  final String layerMarks;
  final String layerScope;
  final String Function(String side) wallOf;
  final String custom;
  final String newType;
  final String editType;
  final String letter;
  final String colour;
  final String fadePicture;
  final String removePicture;
  final String Function(int count) roomsToConfirm;
  final String Function(int count) boxesToConfirm;

  const PlanLabels({
    this.rooms = 'Rooms',
    this.walls = 'Walls',
    this.fixtures = 'Fixtures',
    this.marks = 'Marks',
    this.removal = 'Removal',
    this.addFloor = 'Floor',
    this.undo = 'Undo',
    this.redo = 'Redo',
    this.rotate = 'Rotate',
    this.delete = 'Delete',
    this.more = 'More',
    this.showFloorBelow = 'Show the floor below',
    this.snapRooms = 'Snap rooms to each other',
    this.renameFloor = 'Rename this floor',
    this.removeFloor = 'Remove this floor',
    this.fitToScreen = 'Fit to screen',
    this.rename = 'Rename',
    this.name = 'Name',
    this.save = 'Save',
    this.cancel = 'Cancel',
    this.notAccessible = 'Not accessible',
    this.accessible = 'Accessible',
    this.whyNotAccessible = 'Why could it not be assessed?',
    this.note = 'Note',
    this.addPhoto = 'Add a photo',
    this.photoAdded = 'Photo added',
    this.frontDoor = 'Front door',
    this.setFrontDoor = 'Set the front door',
    this.tapFrontWall = 'Tap the wall with the front door',
    this.details = 'Details',
    this.confirm = 'Confirm',
    this.confirmAll = 'Confirm all',
    this.dismiss = 'Dismiss',
    this.suggestBoxes = 'Suggest boxes',
    this.nothingToSuggest = 'Nothing to suggest yet. Mark findings first.',
    this.wider = 'Wider',
    this.narrower = 'Narrower',
    this.findings = 'Findings',
    this.samples = 'Samples',
    this.emptyHint = 'Tap a room below to add it, then drag it into place.',
    this.tapWall = 'Tap a wall to place it',
    this.tapToPlace = 'Tap the plan to place it',
    this.notNearWall = 'Tap closer to a wall.',
    this.draw = 'Draw',
    this.drawHint = 'Draw the outline of the room with your finger',
    this.drawTooSmall = 'Draw it a little bigger.',
    this.whatRoom = 'What room is this?',
    this.roundCorners = 'Round corners',
    this.keepSquare = 'Keep walls square',
    this.curveWalls = 'Curve walls',
    this.curveHint = "Drag a wall's middle dot to curve it. Drag it back to straighten it.",
    this.shapeHint = "Drag a corner, or a wall's middle dot, to reshape. Hold a dot to add or remove a corner.",
    this.straightenWalls = 'Straighten walls',
    this.cornerNotRemoved = 'A room needs at least three corners.',
    this.cornerRadius = 'How round',
    this.topLeft = 'Top left',
    this.topRight = 'Top right',
    this.bottomLeft = 'Bottom left',
    this.bottomRight = 'Bottom right',
    this.setScale = 'Set the scale',
    this.scaleFirst = 'Tap one end of a wall you know the length of',
    this.scaleSecond = 'Now tap the other end',
    this.howLong = 'How long is that?',
    this.feet = 'Feet',
    this.metres = 'Metres',
    this.setSize = 'Set the size',
    this.width = 'Width',
    this.length = 'Length',
    this.duplicate = 'Duplicate',
    this.copyFloor = 'Copy this floor to a new floor',
    this.copyOf = _copyOf,
    this.rotatePlan = 'Rotate the plan',
    this.setNorth = 'Set north',
    this.northHint = 'Which way does the top of the plan face?',
    this.northNotSet = 'Not set',
    this.degrees = 'Degrees from north',
    this.walkOrder = 'Walk order',
    this.walkOrderHint = 'Drag a room to change the order the rooms are walked in.',
    this.renumber = 'Number from the front door',
    this.addMark = 'Add a mark',
    this.outside = 'Outside',
    this.layerMarks = 'Findings & samples',
    this.layerScope = 'Removal',
    this.wallOf = _wallOf,
    this.custom = 'Custom',
    this.newType = 'Add your own',
    this.editType = 'Name and colour',
    this.letter = 'Letter on the mark',
    this.colour = 'Colour',
    this.fadePicture = 'Fade the picture',
    this.removePicture = 'Remove the picture',
    this.roomsToConfirm = _roomsToConfirm,
    this.boxesToConfirm = _boxesToConfirm,
  });

  /// [side] is `n`, `e`, `s` or `w`: the wall a mark sits nearest to.
  static String _wallOf(String side) => switch (side) {
    'n' => 'top wall',
    'e' => 'right wall',
    's' => 'bottom wall',
    _ => 'left wall',
  };

  static String _copyOf(String floor) => '$floor (copy)';

  static String _roomsToConfirm(int count) =>
      count == 1 ? '1 imported room to check' : '$count imported rooms to check';

  static String _boxesToConfirm(int count) =>
      count == 1 ? '1 suggested box to check' : '$count suggested boxes to check';
}
