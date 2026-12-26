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

/// The tab to start on: [route], unless the user turned that one off. Then it is the first of
/// [tabs] that is left, in the user's [order], and the account when none is.
String startRoute(String route, List<String> tabs, List<String> order, List<String> hidden) =>
    hidden.contains(route) && tabs.contains(route)
        ? inOrder(tabs, order, (tab) => tab).where((tab) => !hidden.contains(tab)).firstOrNull ??
            'Account'
        : route;
