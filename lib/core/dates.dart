import 'i18n.dart';

const Map<String, List<String>> _months = {
  'en': [
    'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September',
    'October', 'November', 'December',
  ],
  'ru': [
    'января', 'февраля', 'марта', 'апреля', 'мая', 'июня', 'июля', 'августа', 'сентября',
    'октября', 'ноября', 'декабря',
  ],
  'uk': [
    'січня', 'лютого', 'березня', 'квітня', 'травня', 'червня', 'липня', 'серпня', 'вересня',
    'жовтня', 'листопада', 'грудня',
  ],
  'es': [
    'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre',
    'octubre', 'noviembre', 'diciembre',
  ],
};

/// "5 March 2026" in the app's language.
String formatDate(DateTime date) {
  final String month = (_months[I18n.language] ?? _months['en']!)[date.month - 1];
  return '${date.day} $month ${date.year}';
}

/// "5 March 2026, 09:07" in the app's language.
String formatDateTime(DateTime date) {
  String two(int value) => '$value'.padLeft(2, '0');
  return '${formatDate(date)}, ${two(date.hour)}:${two(date.minute)}';
}
