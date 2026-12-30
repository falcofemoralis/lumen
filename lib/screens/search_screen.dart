import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../api/providers.dart';
import '../api/rezka/rezka_api.dart';
import '../app/routes.dart';
import '../core/config.dart';
import '../core/i18n.dart';
import '../core/messages.dart';
import '../core/providers.dart';
import '../core/speech.dart';
import '../core/storage.dart';
import '../theme.dart';
import '../tv/tv_focusable.dart';
import '../widgets/film_card_tile.dart' show kFocusAnimation;
import '../widgets/film_pager.dart';
import '../widgets/phone_header.dart';
import '../widgets/press_ripple.dart';
import '../widgets/tv_button.dart';
import '../widgets/tv_dialog.dart';
import '../widgets/tv_picker.dart';
import '../widgets/tv_text_field.dart';
import 'category_screen.dart';
import 'collection_screen.dart';

/// The search history, newest first: same misc key and format as the RN app.
const String _historyKey = 'suggestions';
const int _maxHistory = 10;
const Duration _suggestionsDebounce = Duration(milliseconds: 500);

/// The pager's single hidden menu item: no tabs, just the results.
const MenuItem _searchMenu = MenuItem(
  id: 'search',
  title: 'Search',
  path: '/search',
  key: 'search',
  isHidden: true,
);

/// Search (port of the RN SearchScreen on TV): actions and the input on top, the history
/// or the site's suggestions below them, and the results grid once a query is applied.
/// The header scrolls away with the grid like the pager tabs.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => SearchScreenState();
}

class SearchScreenState extends ConsumerState<SearchScreen> {
  final TextEditingController _text = TextEditingController();
  final FocusNode _inputNode = FocusNode(debugLabel: 'search-input');
  final FocusNode _micNode = FocusNode(debugLabel: 'search-mic');

  late final RezkaApi _api = ref.read(apiProvider);
  late final StoreBox _misc = ref.read(storageProvider).misc;

  /// The applied query the grid shows results for; empty: no grid.
  String _query = '';
  late List<String> _history = _loadHistory();

  /// The site's suggestions for the text typed; null while there are none to show.
  List<String>? _remote;
  Timer? _debounce;
  bool _listening = false;

  /// Bumped per suggestions request so a slow answer for older text is dropped.
  int _suggestionsRequest = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    if (_listening) cancelSpeech();
    _text.dispose();
    _inputNode.dispose();
    _micNode.dispose();
    for (final FocusNode node in _suggestionNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  List<String> _loadHistory() {
    final Object? stored = _misc.load(_historyKey);
    return stored is List ? stored.whereType<String>().toList() : <String>[];
  }

  void _remember(String query) {
    final List<String> history = {query, ..._loadHistory()}.take(_maxHistory).toList();
    _misc.save(_historyKey, history);
    _history = history;
  }

  /// While there is text, the site's suggestions for it; otherwise the history.
  List<String> get _suggestions => _text.text.isEmpty ? _history : (_remote ?? _history);

  void _onChanged(String text) {
    _debounce?.cancel();
    _stopListening();
    setState(() {
      // editing the text drops the results shown for the previous query
      _query = '';
      if (text.isEmpty) _remote = null;
    });
    if (text.isEmpty) return;
    _debounce = Timer(_suggestionsDebounce, () => _loadSuggestions(text));
  }

  Future<void> _loadSuggestions(String text) async {
    final int request = ++_suggestionsRequest;
    try {
      final List<String> suggestions = await _api.searchSuggestions(text);
      if (!mounted || request != _suggestionsRequest || _text.text != text) return;
      setState(() => _remote = suggestions);
    } catch (_) {
      // suggestions are a nicety: the history stays up instead
    }
  }

  void _apply(String raw) {
    final String query = raw.trim();
    if (query.isEmpty) return;
    _debounce?.cancel();
    _stopListening();
    if (_text.text != query) _text.text = query;
    // The results are under the keyboard.
    if (!ref.read(isTvProvider)) _inputNode.unfocus();
    setState(() {
      _query = query;
      _remember(query);
    });
  }

  /// Searches for something asked for outside the page (the TV's search box).
  void open(String query) {
    if (ref.read(isTvProvider)) _inputNode.requestFocus();
    _apply(query);
  }

  /// Something else is being searched for: what is said does not matter any more.
  void _stopListening() {
    if (!_listening) return;
    setState(() => _listening = false);
    cancelSpeech();
  }

  /// The words appear in the field as they are heard. Pressed again, it searches for those.
  Future<void> _listen() async {
    if (_listening) return stopSpeech();
    final String before = _text.text;
    _debounce?.cancel();
    if (!ref.read(isTvProvider)) _inputNode.unfocus();
    setState(() {
      _listening = true;
      _text.clear();
    });
    String? said;
    try {
      said = await recognizeSpeech(onWords: (words) {
        if (mounted && _listening) setState(() => _text.text = words);
      });
    } on SpeechUnavailable {
      Messages.show(t('Not available'));
    } on SpeechFailed {
      Messages.show(t('Could not make out what was said. Try again.'));
    } catch (error) {
      Messages.error(error);
    }
    if (!mounted || !_listening) return;
    setState(() {
      _listening = false;
      if (said == null) _text.text = before;
    });
    if (said != null) _apply(said);
  }

  Future<void> _removeFromHistory(String suggestion) async {
    if (!_history.contains(suggestion)) return;
    final int index = _suggestions.indexOf(suggestion);
    final bool confirmed = await showTvConfirm(
      context,
      title: t('Are you sure?'),
      message: t('Do you want to remove this suggestion from history?'),
      confirmLabel: t('Remove'),
    );
    if (!confirmed || !mounted) return;
    final List<String> history = _loadHistory()..remove(suggestion);
    _misc.save(_historyKey, history);
    setState(() => _history = history);
    if (!ref.read(isTvProvider)) return;
    // The confirmation hands focus back to the removed button: give it to the one that
    // took its place, or to the actions once the list is empty.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final List<String> left = _suggestions;
      if (left.isEmpty) {
        _inputNode.requestFocus();
      } else {
        _suggestionNodes[left[index.clamp(0, left.length - 1)]]?.requestFocus();
      }
    });
  }

  /// One node per suggestion text, so focus can be handed to a given one.
  final Map<String, FocusNode> _suggestionNodes = {};

  FocusNode _nodeFor(String suggestion) =>
      _suggestionNodes.putIfAbsent(suggestion, () => FocusNode(debugLabel: 'suggestion:$suggestion'));

  Future<void> _openFilters() async {
    final String? link = await showTvDialog<String>(
      context,
      label: t('Choose format'),
      maxWidth: 440,
      builder: (context) => _FiltersPanel(api: _api),
    );
    if (link == null || !mounted) return;
    Navigator.of(context).push(tvRoute<void>(CategoryScreen(link: link), safeArea: false));
  }

  void _openCollections() {
    Navigator.of(context).push(tvRoute<void>(const CollectionScreen(), safeArea: false));
  }

  /// A phone's field was tapped: from the results back to picking what to search for.
  void _onFieldTap() {
    if (_query.isEmpty) return;
    setState(() => _query = '');
    if (_text.text.isNotEmpty) _loadSuggestions(_text.text);
  }

  void _clear() {
    _text.clear();
    _onChanged('');
    _inputNode.requestFocus();
  }

  Widget _buildPhone() {
    final List<String> suggestions = _suggestions;
    final bool showingHistory = _text.text.isEmpty || _remote == null;
    return Scaffold(
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: Row(
              spacing: 4,
              children: [
                PhoneRoundButton(
                  icon: LucideIcons.mic,
                  label: t('Voice search'),
                  size: 40,
                  color: _listening ? AppColors.secondary : AppColors.button,
                  onTap: _listen,
                ),
                Expanded(
                  child: _PhoneSearchField(
                    hint: t(_listening ? 'Listening…' : 'Search'),
                    controller: _text,
                    focusNode: _inputNode,
                    onTap: _onFieldTap,
                    onChanged: _onChanged,
                    onSubmitted: _apply,
                    onClear: _clear,
                  ),
                ),
                PhoneRoundButton(
                  icon: LucideIcons.settings2,
                  label: t('Choose format'),
                  size: 40,
                  color: AppColors.button,
                  onTap: _openFilters,
                ),
                PhoneRoundButton(
                  icon: LucideIcons.layoutGrid,
                  label: t('Collections'),
                  size: 40,
                  color: AppColors.button,
                  onTap: _openCollections,
                ),
              ],
            ),
          ),
          Expanded(
            child: _query.isNotEmpty
                ? FilmPager(
                    menu: const [_searchMenu],
                    fetch: (_, page, _) => _api.search(_query, page),
                    resetKey: _query,
                    emptyTitle: t('No results found'),
                    emptySubtitle: t('Try searching for something else'),
                  )
                : ListView.builder(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    itemCount: suggestions.length,
                    itemBuilder: (context, index) {
                      final String suggestion = suggestions[index];
                      final bool known = showingHistory && _history.contains(suggestion);
                      return _PhoneSuggestion(
                        text: suggestion,
                        fromHistory: known,
                        onTap: () => _apply(suggestion),
                        onLongPress: known ? () => _removeFromHistory(suggestion) : null,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(isTvProvider)) return _buildPhone();
    final List<String> suggestions = _suggestions;
    // Forget the nodes of suggestions that are gone; disposed once their chips are.
    final List<FocusNode> gone = [];
    _suggestionNodes.removeWhere((text, node) {
      final bool remove = !suggestions.contains(text);
      if (remove) gone.add(node);
      return remove;
    });
    if (gone.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final FocusNode node in gone) {
          node.dispose();
        }
      });
    }
    // History entries can be removed, the site's suggestions cannot.
    final bool showingHistory = _text.text.isEmpty || _remote == null;
    return Scaffold(
      body: FilmPager(
        menu: const [_searchMenu],
        fetch: (_, page, _) => _api.search(_query, page),
        enabled: _query.isNotEmpty,
        resetKey: _query,
        focusOnLoad: true,
        emptyTitle: t('No results found'),
        emptySubtitle: t('Try searching for something else'),
        header: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 16,
          children: [
            Row(
              spacing: 16,
              children: [
                _RoundAction(
                  icon: LucideIcons.mic,
                  focusNode: _micNode,
                  active: _listening,
                  onSelect: _listen,
                ),
                _RoundAction(icon: LucideIcons.settings2, onSelect: _openFilters),
                Expanded(
                  child: TvTextField(
                    controller: _text,
                    focusNode: _inputNode,
                    autofocus: true,
                    placeholder: t(_listening ? 'Listening…' : 'Search'),
                    onChanged: _onChanged,
                    onSubmitted: _apply,
                  ),
                ),
                _RoundAction(icon: LucideIcons.search, onSelect: () => _apply(_text.text)),
                _RoundAction(icon: LucideIcons.layoutGrid, onSelect: _openCollections),
              ],
            ),
            if (suggestions.isNotEmpty)
              SizedBox(
                height: 40,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  clipBehavior: Clip.none,
                  itemCount: suggestions.length,
                  separatorBuilder: (context, index) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final String suggestion = suggestions[index];
                    final bool removable = showingHistory && _history.contains(suggestion);
                    return _SuggestionChip(
                      key: ValueKey(suggestion),
                      label: suggestion,
                      focusNode: _nodeFor(suggestion),
                      onSelect: () => _apply(suggestion),
                      onLongSelect: removable ? () => _removeFromHistory(suggestion) : null,
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PhoneSearchField extends StatelessWidget {
  const _PhoneSearchField({
    required this.hint,
    required this.controller,
    required this.focusNode,
    required this.onTap,
    required this.onChanged,
    required this.onSubmitted,
    required this.onClear,
  });

  final String hint;
  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onTap;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 40,
      padding: const EdgeInsets.only(left: 12),
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh,
        borderRadius: const BorderRadius.all(Radius.circular(20)),
      ),
      child: Row(
        children: [
          Icon(LucideIcons.search, size: 20, color: AppColors.textSecondary),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              onTap: onTap,
              onChanged: onChanged,
              onSubmitted: onSubmitted,
              textInputAction: TextInputAction.search,
              style: TextStyle(fontSize: 14, color: AppColors.text),
              cursorColor: AppColors.secondary,
              decoration: InputDecoration.collapsed(
                hintText: hint,
                hintStyle: TextStyle(fontSize: 14, color: AppColors.textSecondary),
              ),
            ),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) => value.text.isEmpty
                ? const SizedBox(width: 12)
                : IconButton(
                    onPressed: onClear,
                    icon: Icon(LucideIcons.x, size: 20, color: AppColors.textSecondary),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Something to search for: from the history (held down: removed from it) or the site.
class _PhoneSuggestion extends StatelessWidget {
  const _PhoneSuggestion({
    required this.text,
    required this.fromHistory,
    required this.onTap,
    required this.onLongPress,
  });

  final String text;
  final bool fromHistory;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return PressRipple(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: BorderRadius.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
        child: Row(
          spacing: 16,
          children: [
            Icon(
              fromHistory ? LucideIcons.history : LucideIcons.search,
              size: 20,
              color: AppColors.textSecondary,
            ),
            Expanded(child: Text(text, style: const TextStyle(fontSize: 14))),
            Icon(LucideIcons.arrowUpLeft, size: 18, color: AppColors.textSecondary),
          ],
        ),
      ),
    );
  }
}

/// Round icon button of the search bar (mic, filters, search, collections).
class _RoundAction extends StatelessWidget {
  const _RoundAction({
    required this.icon,
    required this.onSelect,
    this.focusNode,
    this.active = false,
  });

  final IconData icon;
  final VoidCallback onSelect;
  final FocusNode? focusNode;

  /// Listening: the mic stays highlighted while the recognizer is up.
  final bool active;

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      focusNode: focusNode,
      onSelect: onSelect,
      builder: (context, focused) {
        final Color background = active
            ? AppColors.secondary
            : focused
                ? AppColors.focused
                : AppColors.surfaceHigh;
        return AnimatedContainer(
          duration: kFocusAnimation,
          width: 48,
          height: 48,
          decoration: BoxDecoration(color: background, shape: BoxShape.circle),
          child: Icon(
            icon,
            size: 22,
            color: focused && !active ? AppColors.textFocused : AppColors.text,
          ),
        );
      },
    );
  }
}

class _SuggestionChip extends StatelessWidget {
  const _SuggestionChip({
    super.key,
    required this.label,
    required this.focusNode,
    required this.onSelect,
    this.onLongSelect,
  });

  final String label;
  final FocusNode focusNode;
  final VoidCallback onSelect;
  final VoidCallback? onLongSelect;

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      focusNode: focusNode,
      onSelect: onSelect,
      onLongSelect: onLongSelect,
      builder: (context, focused) => AnimatedContainer(
        duration: kFocusAnimation,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: focused ? AppColors.focused : AppColors.surfaceHigh,
          borderRadius: const BorderRadius.all(Radius.circular(20)),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 14,
            color: focused ? AppColors.textFocused : AppColors.text,
          ),
        ),
      ),
    );
  }
}

/// Format, genre and year to browse by (RN "additional content" overlay). Pops the
/// category link to open, or nothing on Back.
class _FiltersPanel extends StatefulWidget {
  const _FiltersPanel({required this.api});

  final RezkaApi api;

  @override
  State<_FiltersPanel> createState() => _FiltersPanelState();
}

class _FiltersPanelState extends State<_FiltersPanel> {
  /// Loaded once per app run, like the RN query with an infinite stale time.
  static Future<List<SearchableCategory>>? _categories;

  late final Future<List<SearchableCategory>> _load =
      _categories ??= widget.api.loadAdditionalContent().catchError((Object _) {
        // not cached, so the next opening tries again
        _categories = null;
        return <SearchableCategory>[];
      });

  SearchableCategory? _category;
  String? _genre;
  String? _year;

  String _link() {
    final String genre = _genre ?? '';
    // RN handleApplyAdditionalContent: -1 is "best of all time", 0 "all years"
    return switch (_year) {
      '-1' => genre.replaceAll('/best', ''),
      '0' || null => genre,
      _ => '$genre$_year',
    };
  }

  Future<void> _pick(
    String title,
    List<SearchableCategoryItem> items,
    String? selected,
    ValueChanged<String> onPicked,
  ) async {
    final String? value = await showTvPicker<String>(
      context,
      title: title,
      options: [for (final i in items) TvPickerOption(i.name, i.value)],
      selected: selected,
    );
    if (value != null && mounted) setState(() => onPicked(value));
  }

  void _useCategory(SearchableCategory category) {
    _category = category;
    _genre = category.genres.firstOrNull?.value;
    _year = category.years.firstOrNull?.value;
  }

  static String _nameOf(List<SearchableCategoryItem> items, String? value) =>
      items.where((i) => i.value == value).firstOrNull?.name ?? '';

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<SearchableCategory>>(
      future: _load,
      builder: (context, snapshot) {
        final List<SearchableCategory>? categories = snapshot.data;
        if (categories == null) {
          return SizedBox(
            height: 200,
            child: Center(child: CircularProgressIndicator(color: AppColors.text)),
          );
        }
        if (categories.isEmpty) {
          return Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 16,
              children: [
                Text(t('No results found'), style: const TextStyle(fontSize: 16)),
                TvButton(
                  label: t('OK'),
                  autofocus: true,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          );
        }
        final SearchableCategory category = _category ?? categories.first;
        if (_category == null) _useCategory(category);
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              _FilterRow(
                label: t('Choose format'),
                value: category.name,
                onSelect: () async {
                  final String? name = await showTvPicker<String>(
                    context,
                    title: t('Format'),
                    options: [for (final c in categories) TvPickerOption(c.name, c.name)],
                    selected: category.name,
                  );
                  if (name == null || !mounted || name == category.name) return;
                  setState(() => _useCategory(categories.firstWhere((c) => c.name == name)));
                },
              ),
              _FilterRow(
                label: t('Choose genre'),
                value: _nameOf(category.genres, _genre),
                onSelect: () => _pick(t('Genre'), category.genres, _genre, (v) => _genre = v),
              ),
              _FilterRow(
                label: t('Choose year'),
                value: _nameOf(category.years, _year),
                onSelect: () => _pick(t('Year'), category.years, _year, (v) => _year = v),
              ),
              const SizedBox(height: 8),
              Center(
                child: TvButton(
                  label: t('Lets search!'),
                  icon: LucideIcons.search,
                  autofocus: true,
                  onPressed: () {
                    final String link = _link();
                    Navigator.of(context).pop(link.isEmpty ? null : link);
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// A label with the current value on a focusable row; OK opens its picker.
class _FilterRow extends StatelessWidget {
  const _FilterRow({required this.label, required this.value, required this.onSelect});

  final String label;
  final String value;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      onSelect: onSelect,
      ripple: const BorderRadius.all(Radius.circular(12)),
      builder: (context, focused) {
        final Color color = focused ? AppColors.textFocused : AppColors.text;
        return AnimatedContainer(
          duration: kFocusAnimation,
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: focused ? AppColors.focused : AppColors.surfaceHigh,
            borderRadius: const BorderRadius.all(Radius.circular(12)),
          ),
          child: Row(
            spacing: 12,
            children: [
              Text(label, style: TextStyle(fontSize: 13, color: color.withValues(alpha: 0.7))),
              Expanded(
                child: Text(
                  value,
                  textAlign: TextAlign.end,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: color),
                ),
              ),
              Icon(LucideIcons.chevronDown, size: 20, color: color),
            ],
          ),
        );
      },
    );
  }
}
