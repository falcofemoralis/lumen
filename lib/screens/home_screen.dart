import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/widgets.dart';

import '../api/providers.dart';
import '../api/rezka/rezka_api.dart';
import '../core/config.dart';
import '../core/ordering.dart';
import '../widgets/film_pager.dart';

/// Home: the provider's home menu (Hot New Releases, New Releases...) with sorting,
/// its tabs in the order picked in the settings. It opens on the first one.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final RezkaApi api = ref.read(apiProvider);
    final String order =
        ref.watch(configProvider.select((c) => c.strings('homeTabOrder').join(',')));
    return FilmPager(
      // Starts over with its tabs in another order.
      key: ValueKey(order),
      menu: inOrder(api.homeMenu, order.split(','), (tab) => tab.id),
      sorting: api.sortingOptions,
      fetch: (item, page, sort) => api.getHomeMenuFilms(item, page, sort: sort),
    );
  }
}
