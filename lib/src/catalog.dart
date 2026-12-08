import 'dart:ui' show Color;

import 'model.dart';

/// The string keys a plan may use. They are plain strings in the model so a
/// plan written by a newer version still loads; these lists are what the
/// editor offers.
abstract final class PlanCatalogKeys {
  static const roomTypes = [
    'bedroom',
    'bathroom',
    'kitchen',
    'living',
    'dining',
    'hall',
    'closet',
    'garage',
    'laundry',
    'office',
    'utility',
    'attic',
    'basement',
    'crawlspace',
    'stairs',
    'porch',
    'custom',
  ];
  static const accessReasons = ['furniture', 'stored_items', 'locked', 'occupant_request', 'unsafe', 'other'];
  static const surfaces = ['wall', 'ceiling', 'floor', 'duct', 'other'];
  static const findingTypes = ['moisture', 'water_damage', 'thermal', 'growth'];
  static const sampleTypes = ['air', 'swab', 'tape_lift', 'wall_cavity'];
  static const scopeTypes = [
    'removal',
    'containment',
    'investigate',
    'removal_flooring',
    'removal_ceiling',
    'removal_duct',
    'removal_ceiling_flooring',
    'cleaning',
  ];
}

/// A room the palette can add: its name and the size it arrives at.
class RoomPreset {
  final String type;
  final String label;
  final double w;
  final double h;
  final bool lShaped;
  const RoomPreset(this.type, this.label, this.w, this.h, {this.lShaped = false});
}

/// One line of a diagram key.
class LegendEntry {
  final String label;
  final Color color;

  /// Short code printed on a sample mark (`A`, `S`, `L`, `WC`).
  final String code;
  const LegendEntry(this.label, this.color, {this.code = ''});

  LegendEntry copyWith({String? label, Color? color, String? code}) =>
      LegendEntry(label ?? this.label, color ?? this.color, code: code ?? this.code);

  /// `{"label": "Asbestos", "color": "#7C3AED", "code": "AS"}`. A missing or
  /// unreadable colour falls back to [fallback].
  factory LegendEntry.fromJson(Map<String, dynamic> json, {Color fallback = const Color(0xFF64748B)}) {
    final text = '${json['color'] ?? ''}'.replaceFirst('#', '');
    final rgb = text.length == 6 ? int.tryParse(text, radix: 16) : null;
    return LegendEntry(
      '${json['label'] ?? ''}',
      rgb == null ? fallback : Color(0xFF000000 | rgb),
      code: '${json['code'] ?? ''}',
    );
  }

  Map<String, dynamic> toJson() => {
    'label': label,
    'color': '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}',
    if (code.isNotEmpty) 'code': code,
  };

  @override
  bool operator ==(Object other) =>
      other is LegendEntry && other.label == label && other.color == color && other.code == code;

  @override
  int get hashCode => Object.hash(label, color, code);
}

/// Names, sizes and colours used by the editor and the painter. Pass your own
/// to change wording or colours; the defaults follow common mould and
/// moisture assessment report conventions.
///
/// Nothing here is fixed. Rename or recolour a line, add your own, or start
/// from an empty map:
///
/// ```dart
/// final catalog = PlanCatalog.standard
///     .withFinding('moisture', const LegendEntry('Damp', Color(0xFF0EA5E9)))
///     .withFinding('asbestos', const LegendEntry('Asbestos', Color(0xFF7C3AED)))
///     .withSample('radon', const LegendEntry('Radon canister', Color(0xFF0F766E), code: 'R'));
/// ```
///
/// A mark keeps the key of its type (`asbestos`), so a plan stays readable
/// when a label or colour changes later.
class PlanCatalog {
  final List<RoomPreset> rooms;
  final Map<String, LegendEntry> findings;
  final Map<String, LegendEntry> samples;
  final Map<String, LegendEntry> scopes;
  final Map<String, String> accessReasons;
  final Map<OpeningType, String> openings;
  final Map<FixtureType, String> fixtures;

  const PlanCatalog({
    this.rooms = defaultRooms,
    this.findings = defaultFindings,
    this.samples = defaultSamples,
    this.scopes = defaultScopes,
    this.accessReasons = defaultAccessReasons,
    this.openings = defaultOpenings,
    this.fixtures = defaultFixtures,
  });

  static const standard = PlanCatalog();

  PlanCatalog copyWith({
    List<RoomPreset>? rooms,
    Map<String, LegendEntry>? findings,
    Map<String, LegendEntry>? samples,
    Map<String, LegendEntry>? scopes,
    Map<String, String>? accessReasons,
    Map<OpeningType, String>? openings,
    Map<FixtureType, String>? fixtures,
  }) => PlanCatalog(
    rooms: rooms ?? this.rooms,
    findings: findings ?? this.findings,
    samples: samples ?? this.samples,
    scopes: scopes ?? this.scopes,
    accessReasons: accessReasons ?? this.accessReasons,
    openings: openings ?? this.openings,
    fixtures: fixtures ?? this.fixtures,
  );

  /// Adds a finding type, or replaces the one already under [key].
  PlanCatalog withFinding(String key, LegendEntry entry) => copyWith(findings: {...findings, key: entry});

  /// Adds a sample type, or replaces the one already under [key]. Give the
  /// entry a short [LegendEntry.code]: it is the letter on the mark.
  PlanCatalog withSample(String key, LegendEntry entry) => copyWith(samples: {...samples, key: entry});

  /// Adds a box type, or replaces the one already under [key].
  PlanCatalog withScope(String key, LegendEntry entry) => copyWith(scopes: {...scopes, key: entry});

  /// This catalogue without the named types.
  PlanCatalog without({
    Iterable<String> findings = const [],
    Iterable<String> samples = const [],
    Iterable<String> scopes = const [],
  }) {
    Map<String, LegendEntry> drop(Map<String, LegendEntry> from, Iterable<String> keys) {
      final gone = keys.toSet();
      return {
        for (final e in from.entries)
          if (!gone.contains(e.key)) e.key: e.value,
      };
    }

    return copyWith(
      findings: drop(this.findings, findings),
      samples: drop(this.samples, samples),
      scopes: drop(this.scopes, scopes),
    );
  }

  /// The legend (findings, samples and boxes) as JSON, to keep with your
  /// own settings. Read it back with [withLegendJson].
  Map<String, dynamic> legendToJson() => {
    'findings': {for (final e in findings.entries) e.key: e.value.toJson()},
    'samples': {for (final e in samples.entries) e.key: e.value.toJson()},
    'scopes': {for (final e in scopes.entries) e.key: e.value.toJson()},
  };

  /// This catalogue with the legend from [json]. A part that is missing
  /// keeps what this catalogue has; a part that is there replaces it whole,
  /// in the order it was written.
  PlanCatalog withLegendJson(Map<String, dynamic> json) {
    Map<String, LegendEntry>? read(Object? value, Map<String, LegendEntry> current) {
      if (value is! Map) return null;
      return {
        for (final e in value.entries)
          if (e.value is Map)
            '${e.key}': LegendEntry.fromJson(
              Map<String, dynamic>.from(e.value as Map),
              fallback: current['${e.key}']?.color ?? const Color(0xFF64748B),
            ),
      };
    }

    return copyWith(
      findings: read(json['findings'], findings),
      samples: read(json['samples'], samples),
      scopes: read(json['scopes'], scopes),
    );
  }

  /// A key for a new type named [label] that is not in [taken]:
  /// `Lead paint` becomes `lead_paint`, then `lead_paint_2`.
  static String keyFor(String label, Iterable<String> taken) {
    final used = taken.toSet();
    var base = label.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
    if (base.isEmpty) base = 'custom';
    var key = base;
    for (var n = 2; used.contains(key); n++) {
      key = '${base}_$n';
    }
    return key;
  }

  RoomPreset? roomPreset(String type) {
    for (final r in rooms) {
      if (r.type == type) return r;
    }
    return null;
  }

  LegendEntry? markEntry(PlanMark mark) => mark.kind == MarkKind.finding ? findings[mark.type] : samples[mark.type];

  static const defaultRooms = [
    RoomPreset('bedroom', 'Bedroom', 12, 11),
    RoomPreset('bathroom', 'Bath', 8, 6),
    RoomPreset('kitchen', 'Kitchen', 12, 11),
    RoomPreset('living', 'Living', 16, 14),
    RoomPreset('dining', 'Dining', 12, 11),
    RoomPreset('hall', 'Hall', 12, 4),
    RoomPreset('closet', 'Closet', 5, 4),
    RoomPreset('garage', 'Garage', 20, 20),
    RoomPreset('laundry', 'Laundry', 7, 6),
    RoomPreset('office', 'Office', 10, 10),
    RoomPreset('living', 'L-shape', 16, 14, lShaped: true),
    RoomPreset('custom', 'Custom', 10, 10),
  ];

  static const defaultFindings = {
    'moisture': LegendEntry('Elevated Moisture', Color(0xFF00B4D8)),
    'water_damage': LegendEntry('Water Stain/Damage', Color(0xFFF28C28)),
    'thermal': LegendEntry('Thermal Anomaly', Color(0xFFD6249F)),
    'growth': LegendEntry('Microbial Growth', Color(0xFF2E9E44)),
  };

  static const defaultSamples = {
    'air': LegendEntry('Air Cassette', Color(0xFF1D4ED8), code: 'A'),
    'swab': LegendEntry('Swab', Color(0xFF7E22CE), code: 'S'),
    'tape_lift': LegendEntry('Lift Tape', Color(0xFFDC2626), code: 'L'),
    'wall_cavity': LegendEntry('Wall Cavity', Color(0xFF15803D), code: 'WC'),
  };

  static const defaultScopes = {
    'removal': LegendEntry('Removal', Color(0xFFDC2626)),
    'containment': LegendEntry('Containment', Color(0xFFEAB308)),
    'investigate': LegendEntry('Further Investigation', Color(0xFF2563EB)),
    'removal_flooring': LegendEntry('Removal: Flooring', Color(0xFF6B7280)),
    'removal_ceiling': LegendEntry('Removal: Ceiling', Color(0xFFD6249F)),
    'removal_duct': LegendEntry('Removal: Duct Work', Color(0xFFF28C28)),
    'removal_ceiling_flooring': LegendEntry('Removal: Ceiling and Flooring', Color(0xFF00B4D8)),
    'cleaning': LegendEntry('Cleaning', Color(0xFF2E9E44)),
  };

  static const defaultAccessReasons = {
    'furniture': 'Blocked by furniture',
    'stored_items': 'Blocked by stored items',
    'locked': 'Locked',
    'occupant_request': 'Occupant asked us not to enter',
    'unsafe': 'Unsafe to enter',
    'other': 'Other',
  };

  static const defaultOpenings = {
    OpeningType.door: 'Door',
    OpeningType.doubleDoor: 'Double door',
    OpeningType.slidingDoor: 'Sliding glass',
    OpeningType.window: 'Window',
    OpeningType.garageDoor: 'Garage door',
    OpeningType.stairs: 'Stairs',
    OpeningType.opening: 'Opening',
    OpeningType.inaccessible: 'Inaccessible',
  };

  static const defaultFixtures = {
    FixtureType.tub: 'Tub',
    FixtureType.shower: 'Shower',
    FixtureType.toilet: 'Toilet',
    FixtureType.sink: 'Sink / vanity',
    FixtureType.dishwasher: 'Dishwasher',
    FixtureType.washerDryer: 'Washer / dryer',
    FixtureType.waterHeater: 'Water heater',
    FixtureType.airHandler: 'Air handler',
  };
}

/// Width a new opening arrives at, in feet.
double defaultOpeningWidth(OpeningType type) => switch (type) {
  OpeningType.door => 3,
  OpeningType.doubleDoor => 5,
  OpeningType.slidingDoor => 6,
  OpeningType.window => 4,
  OpeningType.garageDoor => 9,
  OpeningType.stairs => 3.5,
  OpeningType.opening => 4,
  OpeningType.inaccessible => 4,
};

/// Footprint of a fixture (width, depth) in feet, before rotation.
(double, double) fixtureSize(FixtureType type) => switch (type) {
  FixtureType.tub => (5, 2.5),
  FixtureType.shower => (3, 3),
  FixtureType.toilet => (1.6, 2.4),
  FixtureType.sink => (2, 1.6),
  FixtureType.dishwasher => (2, 2),
  FixtureType.washerDryer => (4.5, 2.5),
  FixtureType.waterHeater => (2, 2),
  FixtureType.airHandler => (2.5, 2.5),
};

/// Short text drawn inside a fixture.
String fixtureAbbreviation(FixtureType type) => switch (type) {
  FixtureType.tub => 'TUB',
  FixtureType.shower => 'SHWR',
  FixtureType.toilet => 'TOILET',
  FixtureType.sink => 'SINK',
  FixtureType.dishwasher => 'DW',
  FixtureType.washerDryer => 'W/D',
  FixtureType.waterHeater => 'WH',
  FixtureType.airHandler => 'AHU',
};
