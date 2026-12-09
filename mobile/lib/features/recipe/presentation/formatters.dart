// Display formats shared by the recipe list and the recipe detail.

/// `25 min`, `1 h`, `1 h 5 min`; `Time unknown` when the API has no value.
String formatMinutes(int? minutes) {
  if (minutes == null) return 'Time unknown';
  if (minutes < 60) return '$minutes min';
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  return rest == 0 ? '$hours h' : '$hours h $rest min';
}

/// One decimal: `4.3`.
String formatRating(double value) => value.toStringAsFixed(1);

/// `0.823` -> `82%`.
String formatPercent(double fraction) => '${(fraction * 100).round()}%';

/// `total_fat_pdv` -> `Total fat (% daily value)`, `calories` -> `Calories`.
String nutrientLabel(String key) {
  var base = key;
  var suffix = '';
  if (base.endsWith('_pdv')) {
    base = base.substring(0, base.length - 4);
    suffix = ' (% daily value)';
  }
  base = base.replaceAll('_', ' ').trim();
  if (base.isEmpty) return key;
  return '${base[0].toUpperCase()}${base.substring(1)}$suffix';
}

/// Whole numbers without decimals, others with one: `120`, `12.5`.
String formatNutrient(double value) => value == value.roundToDouble()
    ? value.round().toString()
    : value.toStringAsFixed(1);
