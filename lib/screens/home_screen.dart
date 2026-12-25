import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/widgets.dart';

import '../api/models.dart';
import '../api/providers.dart';
import '../api/rezka/rezka_api.dart';
import '../core/config.dart';
import '../widgets/film_pager.dart';

/// Home: the provider's home menu (Hot New Releases, New Releases...) with sorting,
/// starting on the tab picked in the settings.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final RezkaApi api = ref.read(apiProvider);
    final List<MenuItem> menu = api.homeMenu;
    final String defaultTab = ref.read(configProvider).homeDefaultTab;
    return FilmPager(
      menu: menu,
      sorting: api.sortingOptions,
      initialIndex: max(0, menu.indexWhere((m) => m.id == defaultTab)),
      fetch: (item, page, sort) => api.getHomeMenuFilms(item, page, sort: sort),
    );
  }
}
