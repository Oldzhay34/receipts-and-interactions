/// Preparation-time class of a recipe (`minutes_bin` of the API contract).
enum MinutesBin {
  quick('quick', 'Quick'),
  medium('medium', 'Medium'),
  long('long', 'Long');

  const MinutesBin(this.wireValue, this.label);

  /// Value sent to / received from the API.
  final String wireValue;

  /// Text shown to the user.
  final String label;

  /// The class of an API value; null for null or an unknown value.
  static MinutesBin? fromWire(String? value) {
    for (final bin in values) {
      if (bin.wireValue == value) return bin;
    }
    return null;
  }
}
