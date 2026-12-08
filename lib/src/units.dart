/// The unit lengths and areas are shown and typed in.
///
/// A plan is always stored in feet, so a document reads the same whatever
/// the editor shows. This only changes what people see and type.
enum PlanUnit {
  feet('ft', 'sq ft'),
  metres('m', 'm²');

  /// Short name after a length, for example `ft`.
  final String symbol;

  /// Short name after an area, for example `sq ft`.
  final String areaSymbol;

  const PlanUnit(this.symbol, this.areaSymbol);

  static const double _feetPerMetre = 3.280839895;

  /// A length in feet, in this unit.
  double fromFeet(double feet) => this == PlanUnit.feet ? feet : feet / _feetPerMetre;

  /// A length in this unit, in feet.
  double toFeet(double value) => this == PlanUnit.feet ? value : value * _feetPerMetre;

  /// A length for a label: `12 ft`, `11.5 ft`, `3.7 m`.
  String length(double feet) => '${number(feet)} $symbol';

  /// The bare figure of [length], as it is put into a text field.
  String number(double feet) {
    if (this == PlanUnit.feet) {
      final halves = (feet * 2).round() / 2;
      return halves == halves.roundToDouble() ? '${halves.round()}' : '$halves';
    }
    final tenths = (fromFeet(feet) * 10).round() / 10;
    return tenths == tenths.roundToDouble() ? '${tenths.round()}' : '$tenths';
  }

  /// An area for a label: `132 sq ft`, `12.3 m²`.
  String area(double squareFeet) {
    if (this == PlanUnit.feet) return '${squareFeet.round()} $areaSymbol';
    final value = squareFeet / (_feetPerMetre * _feetPerMetre);
    return '${value < 100 ? (value * 10).round() / 10 : value.round()} $areaSymbol';
  }
}
