/// [items] in the order the user gave them: [order] holds ids. What it does not name (an
/// item added to the app later) stays where it is by default, after the item it follows
/// there; ids of what is gone are skipped.
List<T> inOrder<T>(List<T> items, List<String> order, String Function(T item) idOf) {
  if (order.isEmpty) return items;
  final List<T> result = [
    for (final String id in {...order}) ...items.where((item) => idOf(item) == id),
  ];
  for (int i = 0; i < items.length; i++) {
    if (result.contains(items[i])) continue;
    result.insert(i == 0 ? 0 : result.indexOf(items[i - 1]) + 1, items[i]);
  }
  return result;
}
