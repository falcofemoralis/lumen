/// A rating or a share without needless zeros: 8.70 -> "8.7", 8.13 -> "8.13", 8.00 -> "8".
String formatRating(double value) =>
    value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
