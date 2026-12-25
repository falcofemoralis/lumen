import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../api/providers.dart';
import '../api/rezka/parsers.dart';
import '../api/rezka/rezka_api.dart';
import '../widgets/film_pager.dart';

/// Films of a genre, country, year... (a link from a film page): the category's own
/// menu (Last Additions, Popular...) over the grid, no sorting.
class CategoryScreen extends ConsumerWidget {
  const CategoryScreen({super.key, required this.link});

  /// The category's URL or path, e.g. `https://host/films/fantasy/`.
  final String link;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final RezkaApi api = ref.read(apiProvider);
    // Pages are fetched as `<path>/page/N/`.
    final String path = removeUrlHost(link).replaceFirst(RegExp(r'/+$'), '');
    return Scaffold(
      body: FilmPager(
        menu: api.categoryMenu(path),
        fetch: (item, page, _) => api.getFilms(page, path: item.path, variables: item.variables),
      ),
    );
  }
}
