import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';

import 'outline.dart';

/// The plan of a building: one or more floors, each a sketch of rooms with
/// what was drawn or marked on them.
///
/// Everything is immutable and round-trips through plain JSON
/// ([PlanDocument.fromJson] / [PlanDocument.toJson]), so a host app can store
/// the plan wherever it likes and send it to a server unchanged.
///
/// Coordinates are feet, x to the right and y down, per floor. Sizes are
/// approximate by design: this is a field sketch, not a survey.
@immutable
class PlanDocument {
  static const int currentVersion = 1;

  final int version;

  /// Compass bearing (0 to 359) of the top of the page, or null when unknown.
  final int? north;

  /// The front entry. The walk order starts here.
  final PlanFront? front;
  final List<PlanFloor> floors;

  const PlanDocument({this.version = currentVersion, this.north, this.front, this.floors = const []});

  /// A plan with a single empty ground floor, ready to draw on.
  factory PlanDocument.blank({String floorName = 'Ground floor'}) => PlanDocument(
    floors: [PlanFloor(id: newPlanId('f'), name: floorName)],
  );

  /// True when no floor has a room: there is nothing to show yet.
  bool get isEmpty => floors.every((f) => f.rooms.isEmpty);

  PlanFloor? floor(String id) {
    for (final f in floors) {
      if (f.id == id) return f;
    }
    return null;
  }

  PlanDocument copyWith({int? Function()? north, PlanFront? Function()? front, List<PlanFloor>? floors}) =>
      PlanDocument(
        version: version,
        north: north != null ? north() : this.north,
        front: front != null ? front() : this.front,
        floors: floors ?? this.floors,
      );

  /// Replaces the floor with the same id.
  PlanDocument withFloor(PlanFloor floor) => copyWith(
    floors: [
      for (final f in floors)
        if (f.id == floor.id) floor else f,
    ],
  );

  factory PlanDocument.fromJson(Map<String, dynamic> json) => PlanDocument(
    version: _int(json['version']) ?? currentVersion,
    north: _int(json['north']),
    front: json['front'] is Map ? PlanFront.fromJson(Map<String, dynamic>.from(json['front'] as Map)) : null,
    floors: _list(json['floors'], PlanFloor.fromJson),
  );

  Map<String, dynamic> toJson() => {
    'version': version,
    'unit': 'ft',
    'north': north,
    'front': front?.toJson(),
    'floors': [for (final f in floors) f.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is PlanDocument &&
      other.version == version &&
      other.north == north &&
      other.front == front &&
      listEquals(other.floors, floors);

  @override
  int get hashCode => Object.hash(version, north, front, Object.hashAll(floors));
}

/// Which wall of which room is the front entry.
@immutable
class PlanFront {
  final String floor;
  final String room;
  final PlanSide side;
  const PlanFront({required this.floor, required this.room, required this.side});

  factory PlanFront.fromJson(Map<String, dynamic> json) =>
      PlanFront(floor: '${json['floor'] ?? ''}', room: '${json['room'] ?? ''}', side: PlanSide.parse(json['side']));

  Map<String, dynamic> toJson() => {'floor': floor, 'room': room, 'side': side.name};

  @override
  bool operator ==(Object other) =>
      other is PlanFront && other.floor == floor && other.room == room && other.side == side;

  @override
  int get hashCode => Object.hash(floor, room, side);
}

@immutable
class PlanFloor {
  final String id;
  final String name;

  /// 0 for the ground floor, 1 above it, -1 below.
  final int level;
  final List<PlanRoom> rooms;
  final List<PlanOpening> openings;
  final List<PlanFixture> fixtures;
  final List<PlanMark> marks;
  final List<PlanScope> scopes;

  /// A picture of an existing plan shown under the drawing.
  final PlanBackdrop? backdrop;

  const PlanFloor({
    required this.id,
    required this.name,
    this.level = 0,
    this.rooms = const [],
    this.openings = const [],
    this.fixtures = const [],
    this.marks = const [],
    this.scopes = const [],
    this.backdrop,
  });

  /// Nothing drawn and no picture.
  bool get isBlank => rooms.isEmpty && marks.isEmpty && scopes.isEmpty && fixtures.isEmpty && backdrop == null;

  PlanRoom? room(String? id) {
    if (id == null) return null;
    for (final r in rooms) {
      if (r.id == id) return r;
    }
    return null;
  }

  /// Rooms in the order they are walked: by [PlanRoom.order], then as drawn.
  List<PlanRoom> get walkOrder {
    final indexed = [for (var i = 0; i < rooms.length; i++) (i, rooms[i])];
    indexed.sort((a, b) {
      final byOrder = (a.$2.order ?? 1 << 30).compareTo(b.$2.order ?? 1 << 30);
      return byOrder != 0 ? byOrder : a.$1.compareTo(b.$1);
    });
    return [for (final e in indexed) e.$2];
  }

  PlanFloor copyWith({
    String? name,
    int? level,
    List<PlanRoom>? rooms,
    List<PlanOpening>? openings,
    List<PlanFixture>? fixtures,
    List<PlanMark>? marks,
    List<PlanScope>? scopes,
    PlanBackdrop? Function()? backdrop,
  }) => PlanFloor(
    id: id,
    name: name ?? this.name,
    level: level ?? this.level,
    rooms: rooms ?? this.rooms,
    openings: openings ?? this.openings,
    fixtures: fixtures ?? this.fixtures,
    marks: marks ?? this.marks,
    scopes: scopes ?? this.scopes,
    backdrop: backdrop != null ? backdrop() : this.backdrop,
  );

  factory PlanFloor.fromJson(Map<String, dynamic> json) => PlanFloor(
    id: _id(json['id'], 'f'),
    name: '${json['name'] ?? 'Floor'}',
    level: _int(json['level']) ?? 0,
    rooms: _list(json['rooms'], PlanRoom.fromJson),
    openings: _list(json['openings'], PlanOpening.fromJson),
    fixtures: _list(json['fixtures'], PlanFixture.fromJson),
    marks: _list(json['marks'], PlanMark.fromJson),
    scopes: _list(json['scopes'], PlanScope.fromJson),
    backdrop: json['backdrop'] is Map
        ? PlanBackdrop.fromJson(Map<String, dynamic>.from(json['backdrop'] as Map))
        : null,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'level': level,
    'rooms': [for (final r in rooms) r.toJson()],
    'openings': [for (final o in openings) o.toJson()],
    'fixtures': [for (final f in fixtures) f.toJson()],
    'marks': [for (final m in marks) m.toJson()],
    'scopes': [for (final s in scopes) s.toJson()],
    'backdrop': backdrop?.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      other is PlanFloor &&
      other.id == id &&
      other.name == name &&
      other.level == level &&
      listEquals(other.rooms, rooms) &&
      listEquals(other.openings, openings) &&
      listEquals(other.fixtures, fixtures) &&
      listEquals(other.marks, marks) &&
      listEquals(other.scopes, scopes) &&
      other.backdrop == backdrop;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    level,
    Object.hashAll(rooms),
    Object.hashAll(openings),
    Object.hashAll(fixtures),
    Object.hashAll(marks),
    Object.hashAll(scopes),
    backdrop,
  );
}

/// A side of a room's bounding box, as page directions.
enum PlanSide {
  n,
  e,
  s,
  w;

  static PlanSide parse(Object? value) => values.firstWhere((s) => s.name == value, orElse: () => PlanSide.s);

  bool get horizontal => this == n || this == s;
}

/// How a room's outline is described: its bounding box ([rect]), the box
/// with one corner cut out ([l]), or its own corner points ([poly]).
enum RoomShape { rect, l, poly }

enum NotchCorner { ne, nw, se, sw }

/// The corner cut out of an L-shaped room.
@immutable
class RoomNotch {
  final NotchCorner corner;
  final double w;
  final double h;
  const RoomNotch({required this.corner, required this.w, required this.h});

  factory RoomNotch.fromJson(Map<String, dynamic> json) => RoomNotch(
    corner: NotchCorner.values.firstWhere((c) => c.name == json['corner'], orElse: () => NotchCorner.ne),
    w: _double(json['w']) ?? 1,
    h: _double(json['h']) ?? 1,
  );

  Map<String, dynamic> toJson() => {'corner': corner.name, 'w': w, 'h': h};

  @override
  bool operator ==(Object other) => other is RoomNotch && other.corner == corner && other.w == w && other.h == h;

  @override
  int get hashCode => Object.hash(corner, w, h);
}

/// A picture (a scan, a photo, an exported plan) laid under a floor's
/// drawing, placed in plan feet.
class PlanBackdrop {
  /// The host's own id for the picture. The package never loads it; the host
  /// hands the decoded image to the editor and viewer.
  final int? reportId;
  final double x;
  final double y;
  final double w;
  final double h;
  final double opacity;

  /// Whether rooms are drawn in full over the picture when it is printed.
  /// Off by default: the picture already shows them.
  final bool showRooms;

  const PlanBackdrop({
    this.reportId,
    this.x = 0,
    this.y = 0,
    required this.w,
    required this.h,
    this.opacity = 1,
    this.showRooms = false,
  });

  PlanBackdrop copyWith({double? x, double? y, double? w, double? h, double? opacity, bool? showRooms}) => PlanBackdrop(
    reportId: reportId,
    x: x ?? this.x,
    y: y ?? this.y,
    w: w ?? this.w,
    h: h ?? this.h,
    opacity: opacity ?? this.opacity,
    showRooms: showRooms ?? this.showRooms,
  );

  factory PlanBackdrop.fromJson(Map<String, dynamic> json) => PlanBackdrop(
    reportId: _int(json['report_id']),
    x: _double(json['x']) ?? 0,
    y: _double(json['y']) ?? 0,
    w: math.max(1, _double(json['w']) ?? 40),
    h: math.max(1, _double(json['h']) ?? 30),
    opacity: (_double(json['opacity']) ?? 1).clamp(0.2, 1.0).toDouble(),
    showRooms: json['show_rooms'] == true,
  );

  Map<String, dynamic> toJson() => {
    'report_id': reportId,
    'x': _round(x),
    'y': _round(y),
    'w': _round(w),
    'h': _round(h),
    'opacity': _round(opacity),
    'show_rooms': showRooms,
  };

  @override
  bool operator ==(Object other) =>
      other is PlanBackdrop &&
      other.reportId == reportId &&
      other.x == x &&
      other.y == y &&
      other.w == w &&
      other.h == h &&
      other.opacity == opacity &&
      other.showRooms == showRooms;

  @override
  int get hashCode => Object.hash(reportId, x, y, w, h, opacity, showRooms);
}

/// How far each corner of a room is rounded, in feet. Zero is a square
/// corner.
class RoomCorners {
  final double nw;
  final double ne;
  final double se;
  final double sw;
  const RoomCorners({this.nw = 0, this.ne = 0, this.se = 0, this.sw = 0});

  static const square = RoomCorners();

  bool get isSquare => nw <= 0 && ne <= 0 && se <= 0 && sw <= 0;

  double of(NotchCorner corner) => switch (corner) {
    NotchCorner.nw => nw,
    NotchCorner.ne => ne,
    NotchCorner.se => se,
    NotchCorner.sw => sw,
  };

  RoomCorners withCorner(NotchCorner corner, double radius) => RoomCorners(
    nw: corner == NotchCorner.nw ? radius : nw,
    ne: corner == NotchCorner.ne ? radius : ne,
    se: corner == NotchCorner.se ? radius : se,
    sw: corner == NotchCorner.sw ? radius : sw,
  );

  /// The same corners after the room is turned a quarter clockwise.
  RoomCorners get turned => RoomCorners(nw: sw, ne: nw, se: ne, sw: se);

  factory RoomCorners.fromJson(Map<String, dynamic> json) => RoomCorners(
    nw: math.max(0, _double(json['nw']) ?? 0),
    ne: math.max(0, _double(json['ne']) ?? 0),
    se: math.max(0, _double(json['se']) ?? 0),
    sw: math.max(0, _double(json['sw']) ?? 0),
  );

  Map<String, dynamic> toJson() => {'nw': _round(nw), 'ne': _round(ne), 'se': _round(se), 'sw': _round(sw)};

  @override
  bool operator ==(Object other) =>
      other is RoomCorners && other.nw == nw && other.ne == ne && other.se == se && other.sw == sw;

  @override
  int get hashCode => Object.hash(nw, ne, se, sw);
}

/// Why a room, or a stretch of wall, could not be assessed.
@immutable
class RoomAccess {
  /// One of [PlanCatalogKeys.accessReasons].
  final String reason;
  final String note;
  final String? photoKey;
  const RoomAccess({required this.reason, this.note = '', this.photoKey});

  factory RoomAccess.fromJson(Map<String, dynamic> json) => RoomAccess(
    reason: '${json['reason'] ?? 'other'}',
    note: '${json['note'] ?? ''}',
    photoKey: json['photo_key'] as String?,
  );

  Map<String, dynamic> toJson() => {'reason': reason, 'note': note, 'photo_key': photoKey};

  @override
  bool operator ==(Object other) =>
      other is RoomAccess && other.reason == reason && other.note == note && other.photoKey == photoKey;

  @override
  int get hashCode => Object.hash(reason, note, photoKey);
}

@immutable
class PlanRoom {
  final String id;
  final String name;

  /// A room type key such as `bedroom` or `kitchen`; `custom` when free-form.
  final String type;
  final double x;
  final double y;
  final double w;
  final double h;
  final RoomShape shape;
  final RoomNotch? notch;

  /// The host app's own id for this room, if the drawing stands for one.
  final int? roomId;

  /// Position in the walk order, 1 first.
  final int? order;

  /// False for a room proposed by an import until someone accepts it.
  final bool confirmed;

  /// Set when the room could not be assessed.
  final RoomAccess? access;

  /// Rounded corners (a curved wall), as a radius in feet per corner.
  final RoomCorners corners;

  /// For [RoomShape.poly]: the corners, in feet from the room's top left
  /// ([x], [y]), clockwise on the page. Empty for the other shapes.
  final List<Offset> points;

  /// For [RoomShape.poly]: per wall (wall `i` runs from corner `i` to the
  /// next), how far in feet its middle bows out of the room. Negative bows
  /// it in, zero is straight. Empty when every wall is straight.
  final List<double> bulges;

  const PlanRoom({
    required this.id,
    required this.name,
    this.type = 'custom',
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    this.shape = RoomShape.rect,
    this.notch,
    this.roomId,
    this.order,
    this.confirmed = true,
    this.access,
    this.corners = RoomCorners.square,
    this.points = const [],
    this.bulges = const [],
  });

  /// A room drawn from its own corners, given in plan feet (not relative to
  /// the room). The box, [x], [y], [w] and [h], is worked out from them, and
  /// the corners are put in clockwise order. [bulges] go with the walls as
  /// listed. Returns null for fewer than three distinct corners.
  static PlanRoom? polygon({
    required String id,
    required String name,
    required List<Offset> corners,
    List<double> bulges = const [],
    String type = 'custom',
    int? roomId,
    int? order,
    bool confirmed = true,
    RoomAccess? access,
  }) {
    final outline = normalizeOutline(corners, bulges);
    if (outline == null) return null;
    return PlanRoom(
      id: id,
      name: name,
      type: type,
      x: outline.origin.dx,
      y: outline.origin.dy,
      w: outline.size.dx,
      h: outline.size.dy,
      shape: RoomShape.poly,
      points: outline.points,
      bulges: outline.bulges,
      roomId: roomId,
      order: order,
      confirmed: confirmed,
      access: access,
    );
  }

  /// This room with a new outline from corners in plan feet; see [polygon].
  /// The room keeps its name, links and access. Returns itself unchanged when
  /// the corners do not make a room.
  PlanRoom withOutline(List<Offset> corners, [List<double> bulges = const []]) {
    final outline = normalizeOutline(corners, bulges);
    if (outline == null) return this;
    return PlanRoom(
      id: id,
      name: name,
      type: type,
      x: outline.origin.dx,
      y: outline.origin.dy,
      w: outline.size.dx,
      h: outline.size.dy,
      shape: RoomShape.poly,
      points: outline.points,
      bulges: outline.bulges,
      roomId: roomId,
      order: order,
      confirmed: confirmed,
      access: access,
    );
  }

  bool get isPolygon => shape == RoomShape.poly && points.length >= 3;

  /// The bulge of wall [edge], zero when straight.
  double bulge(int edge) => edge >= 0 && edge < bulges.length ? bulges[edge] : 0;

  double get right => x + w;
  double get bottom => y + h;
  double get centerX => x + w / 2;
  double get centerY => y + h / 2;

  /// Approximate floor area in square feet.
  double get area {
    if (isPolygon) return polygonArea([for (final p in points) p], bulges);
    final cut = shape == RoomShape.l && notch != null ? notch!.w * notch!.h : 0.0;
    // A rounded corner takes (1 - pi/4) r^2 off the square one.
    var rounded = 0.0;
    for (final corner in NotchCorner.values) {
      final r = cornerRadius(corner);
      rounded += (1 - math.pi / 4) * r * r;
    }
    return math.max(0, w * h - cut - rounded);
  }

  /// The radius actually drawn at a corner: never more than half the shorter
  /// side, and none where an L shape has its corner cut out.
  double cornerRadius(NotchCorner corner) {
    if (shape == RoomShape.poly) return 0;
    if (shape == RoomShape.l && notch?.corner == corner) return 0;
    return math.max(0, math.min(corners.of(corner), math.min(w, h) / 2));
  }

  PlanRoom copyWith({
    String? name,
    String? type,
    double? x,
    double? y,
    double? w,
    double? h,
    RoomShape? shape,
    RoomNotch? Function()? notch,
    int? Function()? roomId,
    int? Function()? order,
    bool? confirmed,
    RoomAccess? Function()? access,
    RoomCorners? corners,
  }) => PlanRoom(
    id: id,
    name: name ?? this.name,
    type: type ?? this.type,
    x: x ?? this.x,
    y: y ?? this.y,
    w: w ?? this.w,
    h: h ?? this.h,
    shape: shape ?? this.shape,
    notch: notch != null ? notch() : this.notch,
    roomId: roomId != null ? roomId() : this.roomId,
    order: order != null ? order() : this.order,
    confirmed: confirmed ?? this.confirmed,
    access: access != null ? access() : this.access,
    corners: corners ?? this.corners,
    points: points,
    bulges: bulges,
  );

  factory PlanRoom.fromJson(Map<String, dynamic> json) {
    if (json['shape'] == 'poly' && json['points'] is List) {
      final x = _double(json['x']) ?? 0, y = _double(json['y']) ?? 0;
      final corners = <Offset>[
        for (final p in json['points'] as List)
          if (p is List && p.length >= 2 && _double(p[0]) != null && _double(p[1]) != null)
            Offset(x + _double(p[0])!, y + _double(p[1])!),
      ];
      final bulges = json['bulge'] is List
          ? [for (final b in json['bulge'] as List) _double(b) ?? 0.0]
          : const <double>[];
      final room = PlanRoom.polygon(
        id: _id(json['id'], 'r'),
        name: '${json['name'] ?? 'Room'}',
        type: '${json['type'] ?? 'custom'}',
        corners: corners,
        bulges: bulges,
        roomId: _int(json['room_id']),
        order: _int(json['order']),
        confirmed: json['confirmed'] != false,
        access: json['access'] is Map ? RoomAccess.fromJson(Map<String, dynamic>.from(json['access'] as Map)) : null,
      );
      if (room != null) return room;
    }
    final notch = json['notch'] is Map ? RoomNotch.fromJson(Map<String, dynamic>.from(json['notch'] as Map)) : null;
    return PlanRoom(
      id: _id(json['id'], 'r'),
      name: '${json['name'] ?? 'Room'}',
      type: '${json['type'] ?? 'custom'}',
      x: _double(json['x']) ?? 0,
      y: _double(json['y']) ?? 0,
      w: math.max(1, _double(json['w']) ?? 10),
      h: math.max(1, _double(json['h']) ?? 10),
      shape: json['shape'] == 'l' && notch != null ? RoomShape.l : RoomShape.rect,
      notch: json['shape'] == 'l' ? notch : null,
      roomId: _int(json['room_id']),
      order: _int(json['order']),
      confirmed: json['confirmed'] != false,
      access: json['access'] is Map ? RoomAccess.fromJson(Map<String, dynamic>.from(json['access'] as Map)) : null,
      corners: json['round'] is Map
          ? RoomCorners.fromJson(Map<String, dynamic>.from(json['round'] as Map))
          : RoomCorners.square,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'type': type,
    'x': _round(x),
    'y': _round(y),
    'w': _round(w),
    'h': _round(h),
    'shape': shape.name,
    'notch': notch?.toJson(),
    'room_id': roomId,
    'order': order,
    'confirmed': confirmed,
    'access': access?.toJson(),
    'round': corners.isSquare || shape == RoomShape.poly ? null : corners.toJson(),
    if (shape == RoomShape.poly) ...{
      'points': [
        for (final p in points) [_round(p.dx), _round(p.dy)],
      ],
      'bulge': bulges.any((b) => b != 0) ? [for (final b in bulges) _round(b)] : null,
    },
  };

  @override
  bool operator ==(Object other) =>
      other is PlanRoom &&
      other.id == id &&
      other.name == name &&
      other.type == type &&
      other.x == x &&
      other.y == y &&
      other.w == w &&
      other.h == h &&
      other.shape == shape &&
      other.notch == notch &&
      other.roomId == roomId &&
      other.order == order &&
      other.confirmed == confirmed &&
      other.access == access &&
      other.corners == corners &&
      listEquals(other.points, points) &&
      listEquals(other.bulges, bulges);

  @override
  int get hashCode => Object.hash(
    id,
    name,
    type,
    x,
    y,
    w,
    h,
    shape,
    notch,
    roomId,
    order,
    confirmed,
    access,
    corners,
    Object.hashAll(points),
    Object.hashAll(bulges),
  );
}

/// Something in a wall: a door, a window, or a stretch nobody could reach.
enum OpeningType {
  door('door'),
  doubleDoor('double_door'),
  slidingDoor('sliding_door'),
  window('window'),
  garageDoor('garage_door'),
  stairs('stairs'),
  opening('opening'),
  inaccessible('inaccessible');

  final String key;
  const OpeningType(this.key);

  static OpeningType parse(Object? value) =>
      values.firstWhere((t) => t.key == value, orElse: () => OpeningType.opening);
}

@immutable
class PlanOpening {
  final String id;
  final OpeningType type;

  /// The room whose wall carries it. A wall shared with a neighbour is drawn
  /// once, so the opening serves both rooms.
  final String room;
  final PlanSide side;

  /// Feet from the start of the side: its left end for n/s, top end for e/w.
  /// On a wall of a [RoomShape.poly] room ([edge] set): feet along the wall
  /// from its first corner.
  final double offset;
  final double width;

  /// For a room drawn by its corners: which wall (wall `i` runs from corner
  /// `i` to the next). Null on a rectangle or an L, which use [side].
  final int? edge;

  /// For [OpeningType.inaccessible]: one of [PlanCatalogKeys.accessReasons].
  final String? reason;
  final String note;
  final String? photoKey;

  const PlanOpening({
    required this.id,
    required this.type,
    required this.room,
    required this.side,
    this.offset = 0,
    this.width = 3,
    this.edge,
    this.reason,
    this.note = '',
    this.photoKey,
  });

  PlanOpening copyWith({
    double? offset,
    double? width,
    PlanSide? side,
    int? Function()? edge,
    String? room,
    String? Function()? reason,
    String? note,
    String? Function()? photoKey,
  }) => PlanOpening(
    id: id,
    type: type,
    room: room ?? this.room,
    side: side ?? this.side,
    offset: offset ?? this.offset,
    width: width ?? this.width,
    edge: edge != null ? edge() : this.edge,
    reason: reason != null ? reason() : this.reason,
    note: note ?? this.note,
    photoKey: photoKey != null ? photoKey() : this.photoKey,
  );

  factory PlanOpening.fromJson(Map<String, dynamic> json) => PlanOpening(
    id: _id(json['id'], 'o'),
    type: OpeningType.parse(json['type']),
    room: '${json['room'] ?? ''}',
    side: PlanSide.parse(json['side']),
    offset: _double(json['offset']) ?? 0,
    width: _double(json['width']) ?? 3,
    edge: _int(json['edge']) != null && _int(json['edge'])! >= 0 ? _int(json['edge']) : null,
    reason: json['reason'] as String?,
    note: '${json['note'] ?? ''}',
    photoKey: json['photo_key'] as String?,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type.key,
    'room': room,
    'side': side.name,
    'offset': _round(offset),
    'width': _round(width),
    if (edge != null) 'edge': edge,
    'reason': reason,
    'note': note,
    'photo_key': photoKey,
  };

  @override
  bool operator ==(Object other) =>
      other is PlanOpening &&
      other.id == id &&
      other.type == type &&
      other.room == room &&
      other.side == side &&
      other.offset == offset &&
      other.width == width &&
      other.edge == edge &&
      other.reason == reason &&
      other.note == note &&
      other.photoKey == photoKey;

  @override
  int get hashCode => Object.hash(id, type, room, side, offset, width, edge, reason, note, photoKey);
}

enum FixtureType {
  tub('tub'),
  shower('shower'),
  toilet('toilet'),
  sink('sink'),
  dishwasher('dishwasher'),
  washerDryer('washer_dryer'),
  waterHeater('water_heater'),
  airHandler('air_handler');

  final String key;
  const FixtureType(this.key);

  static FixtureType? parse(Object? value) {
    for (final t in values) {
      if (t.key == value) return t;
    }
    return null;
  }
}

@immutable
class PlanFixture {
  final String id;
  final FixtureType type;
  final String? room;

  /// Centre of the fixture.
  final double x;
  final double y;

  /// 0, 90, 180 or 270.
  final int rot;

  const PlanFixture({required this.id, required this.type, this.room, required this.x, required this.y, this.rot = 0});

  PlanFixture copyWith({double? x, double? y, int? rot, String? Function()? room}) => PlanFixture(
    id: id,
    type: type,
    room: room != null ? room() : this.room,
    x: x ?? this.x,
    y: y ?? this.y,
    rot: rot ?? this.rot,
  );

  static PlanFixture? tryFromJson(Map<String, dynamic> json) {
    final type = FixtureType.parse(json['type']);
    if (type == null) return null;
    return PlanFixture(
      id: _id(json['id'], 'x'),
      type: type,
      room: json['room'] as String?,
      x: _double(json['x']) ?? 0,
      y: _double(json['y']) ?? 0,
      rot: const [0, 90, 180, 270].contains(_int(json['rot'])) ? _int(json['rot'])! : 0,
    );
  }

  factory PlanFixture.fromJson(Map<String, dynamic> json) =>
      tryFromJson(json) ?? PlanFixture(id: _id(json['id'], 'x'), type: FixtureType.sink, x: 0, y: 0);

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type.key,
    'room': room,
    'x': _round(x),
    'y': _round(y),
    'rot': rot,
  };

  @override
  bool operator ==(Object other) =>
      other is PlanFixture &&
      other.id == id &&
      other.type == type &&
      other.room == room &&
      other.x == x &&
      other.y == y &&
      other.rot == rot;

  @override
  int get hashCode => Object.hash(id, type, room, x, y, rot);
}

enum MarkKind { finding, sample }

/// A point of interest on the plan: something observed, or a sample taken.
@immutable
class PlanMark {
  final String id;
  final MarkKind kind;

  /// A finding type (`moisture`, `water_damage`, `thermal`, `growth`) or a
  /// sample type (`air`, `swab`, `tape_lift`, `wall_cavity`).
  final String type;

  /// What is printed on a sample mark, for example `A1`.
  final String label;
  final String? room;
  final double x;
  final double y;

  /// `wall`, `ceiling`, `floor`, `duct`, `other`, or null.
  final String? surface;

  /// An outdoor sample, placed outside the building's footprint.
  final bool outdoor;

  /// The host app's own sample record, if any.
  final int? sampleId;
  final String sampleCode;
  final String? photoKey;
  final String reading;

  /// A sample's lab result in a word or two.
  final String result;

  /// Internal note. Never meant for a client.
  final String note;

  const PlanMark({
    required this.id,
    required this.kind,
    required this.type,
    this.label = '',
    this.room,
    required this.x,
    required this.y,
    this.surface,
    this.outdoor = false,
    this.sampleId,
    this.sampleCode = '',
    this.photoKey,
    this.reading = '',
    this.result = '',
    this.note = '',
  });

  PlanMark copyWith({
    String? label,
    String? Function()? room,
    double? x,
    double? y,
    String? Function()? surface,
    bool? outdoor,
    int? Function()? sampleId,
    String? sampleCode,
    String? Function()? photoKey,
    String? reading,
    String? result,
    String? note,
  }) => PlanMark(
    id: id,
    kind: kind,
    type: type,
    label: label ?? this.label,
    room: room != null ? room() : this.room,
    x: x ?? this.x,
    y: y ?? this.y,
    surface: surface != null ? surface() : this.surface,
    outdoor: outdoor ?? this.outdoor,
    sampleId: sampleId != null ? sampleId() : this.sampleId,
    sampleCode: sampleCode ?? this.sampleCode,
    photoKey: photoKey != null ? photoKey() : this.photoKey,
    reading: reading ?? this.reading,
    result: result ?? this.result,
    note: note ?? this.note,
  );

  factory PlanMark.fromJson(Map<String, dynamic> json) => PlanMark(
    id: _id(json['id'], 'm'),
    kind: json['kind'] == 'sample' ? MarkKind.sample : MarkKind.finding,
    type: '${json['type'] ?? ''}',
    label: '${json['label'] ?? ''}',
    room: json['room'] as String?,
    x: _double(json['x']) ?? 0,
    y: _double(json['y']) ?? 0,
    surface: json['surface'] as String?,
    outdoor: json['outdoor'] == true,
    sampleId: _int(json['sample_id']),
    sampleCode: '${json['sample_code'] ?? ''}',
    photoKey: json['photo_key'] as String?,
    reading: '${json['reading'] ?? ''}',
    result: '${json['result'] ?? ''}',
    note: '${json['note'] ?? ''}',
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.name,
    'type': type,
    'label': label,
    'room': room,
    'x': _round(x),
    'y': _round(y),
    'surface': surface,
    'outdoor': outdoor,
    'sample_id': sampleId,
    'sample_code': sampleCode,
    'photo_key': photoKey,
    'reading': reading,
    'result': result,
    'note': note,
  };

  @override
  bool operator ==(Object other) =>
      other is PlanMark &&
      other.id == id &&
      other.kind == kind &&
      other.type == type &&
      other.label == label &&
      other.room == room &&
      other.x == x &&
      other.y == y &&
      other.surface == surface &&
      other.outdoor == outdoor &&
      other.sampleId == sampleId &&
      other.sampleCode == sampleCode &&
      other.photoKey == photoKey &&
      other.reading == reading &&
      other.result == result &&
      other.note == note;

  @override
  int get hashCode => Object.hash(
    id,
    kind,
    type,
    label,
    room,
    x,
    y,
    surface,
    outdoor,
    sampleId,
    sampleCode,
    photoKey,
    reading,
    result,
    note,
  );
}

enum ScopeStatus { suggested, confirmed }

/// A box on the removal diagram: what is to be removed, contained, cleaned
/// or looked at again.
@immutable
class PlanScope {
  final String id;

  /// One of [PlanCatalogKeys.scopeTypes].
  final String type;
  final double x;
  final double y;
  final double w;
  final double h;
  final String? room;

  /// A suggestion stays a draft until a person confirms it.
  final ScopeStatus status;

  /// Where a suggestion came from, for example `rule:<mark id>`.
  final String source;
  final String note;

  const PlanScope({
    required this.id,
    required this.type,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    this.room,
    this.status = ScopeStatus.suggested,
    this.source = '',
    this.note = '',
  });

  PlanScope copyWith({String? type, double? x, double? y, double? w, double? h, ScopeStatus? status, String? note}) =>
      PlanScope(
        id: id,
        type: type ?? this.type,
        x: x ?? this.x,
        y: y ?? this.y,
        w: w ?? this.w,
        h: h ?? this.h,
        room: room,
        status: status ?? this.status,
        source: source,
        note: note ?? this.note,
      );

  factory PlanScope.fromJson(Map<String, dynamic> json) => PlanScope(
    id: _id(json['id'], 's'),
    type: '${json['type'] ?? 'removal'}',
    x: _double(json['x']) ?? 0,
    y: _double(json['y']) ?? 0,
    w: math.max(0.5, _double(json['w']) ?? 4),
    h: math.max(0.5, _double(json['h']) ?? 4),
    room: json['room'] as String?,
    status: json['status'] == 'confirmed' ? ScopeStatus.confirmed : ScopeStatus.suggested,
    source: '${json['source'] ?? ''}',
    note: '${json['note'] ?? ''}',
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type,
    'x': _round(x),
    'y': _round(y),
    'w': _round(w),
    'h': _round(h),
    'room': room,
    'status': status.name,
    'source': source,
    'note': note,
  };

  @override
  bool operator ==(Object other) =>
      other is PlanScope &&
      other.id == id &&
      other.type == type &&
      other.x == x &&
      other.y == y &&
      other.w == w &&
      other.h == h &&
      other.room == room &&
      other.status == status &&
      other.source == source &&
      other.note == note;

  @override
  int get hashCode => Object.hash(id, type, x, y, w, h, room, status, source, note);
}

// ---- helpers ----------------------------------------------------------------

final math.Random _random = math.Random();
const String _alphabet = 'abcdefghijklmnopqrstuvwxyz0123456789';

/// A short random id, unique enough for one plan: `r_k3x9a2bq`.
String newPlanId(String prefix) {
  final buffer = StringBuffer('${prefix}_');
  for (var i = 0; i < 8; i++) {
    buffer.write(_alphabet[_random.nextInt(_alphabet.length)]);
  }
  return buffer.toString();
}

final RegExp _validId = RegExp(r'^[A-Za-z0-9_-]{1,36}$');

String _id(Object? value, String prefix) => value is String && _validId.hasMatch(value) ? value : newPlanId(prefix);

int? _int(Object? value) => switch (value) {
  final int v => v,
  final num v => v.round(),
  final String v => int.tryParse(v),
  _ => null,
};

double? _double(Object? value) => switch (value) {
  final num v when v.isFinite => v.toDouble(),
  final String v => double.tryParse(v),
  _ => null,
};

/// Two decimals is plenty for a sketch, and keeps the JSON stable.
double _round(double value) => (value * 100).round() / 100;

List<T> _list<T>(Object? value, T Function(Map<String, dynamic>) parse) => [
  if (value is List)
    for (final item in value)
      if (item is Map) parse(Map<String, dynamic>.from(item)),
];
