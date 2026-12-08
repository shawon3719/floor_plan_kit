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
}

/// Names, sizes and colours used by the editor and the painter. Pass your own
/// to change wording or colours; the defaults follow common mould and
/// moisture assessment report conventions.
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
