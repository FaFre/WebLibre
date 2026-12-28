/*
 * Copyright (c) 2024-2026 Fabian Freund.
 *
 * This file is part of WebLibre
 * (see https://weblibre.eu).
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU Affero General Public License as
 * published by the Free Software Foundation, either version 3 of the
 * License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU Affero General Public License for more details.
 *
 * You should have received a copy of the GNU Affero General Public License
 * along with this program. If not, see <http://www.gnu.org/licenses/>.
 */
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/features/bangs/domain/providers/search.dart';
import 'package:weblibre/features/bangs/domain/services/bang_query.dart';
import 'package:weblibre/features/geckoview/features/search/domain/providers/search_modules_view.dart';
import 'package:weblibre/features/geckoview/features/search/domain/providers/search_suggestions.dart';
import 'package:weblibre/features/geckoview/features/search/presentation/widgets/search_modules/search_module_section.dart';
import 'package:weblibre/features/geckoview/features/search/presentation/widgets/search_modules/search_query_chips.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

class SearchTermSuggestionsSection extends HookConsumerWidget {
  /// The search screen this belongs to, whose bang it reads ([InlineBang]).
  final Object searchScreen;

  final TextEditingController searchTextController;
  final Future<void> Function(String query) submitSearch;

  /// Whether the typed text may be sent to the remote suggestion provider.
  ///
  /// When false the section still offers the typed text as a search, but never
  /// asks the provider — nor even builds its request stream. Give the section a
  /// key that changes with this flag, so a switch rebuilds it from scratch
  /// rather than carrying a subscription across (see `SearchSourcePolicy`).
  final bool fetchRemoteSuggestions;

  const SearchTermSuggestionsSection({
    required this.searchScreen,
    required this.searchTextController,
    required this.submitSearch,
    required this.fetchRemoteSuggestions,
    super.key,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final searchText = useListenableSelector(
      searchTextController,
      () => searchTextController.text,
    );
    final searchSuggestions = ref.watch(
      remoteSearchSuggestionsProvider(enabled: fetchRemoteSuggestions),
    );
    final hasInlineBang = ref.watch(
      inlineBangProvider(searchScreen).select((match) => match != null),
    );

    // A resolved bang says where to search, not what for: it is neither shown
    // nor sent to the provider, but the chips keep it in what they submit and
    // write into the field. An unresolved `!foo` is a word like any other.
    final bangInput = hasInlineBang ? parseBangInput(searchText) : null;
    final query = bangInput?.query ?? searchText;

    // Keyed by the query rather than the field's changes: a bang resolves
    // after the change that wrote it, and the query changes with it.
    useEffect(() {
      if (fetchRemoteSuggestions) {
        ref.read(searchSuggestionsProvider().notifier).addQuery(query);
      }
      return null;
    }, [query, fetchRemoteSuggestions]);

    final queries = [
      if (query.isNotEmpty) query,
      ...searchSuggestions.where((suggestion) => suggestion != query),
    ];

    return SearchModuleSection(
      title: l10n.search_moduleLabelSearchSuggestions,
      moduleType: SearchModuleType.searchSuggestions,
      totalCount: queries.length,
      contentSliverBuilder:
          ({required bool isCollapsed, required int visibleCount}) => [
            SliverToBoxAdapter(
              child: SearchQueryChips(
                queries: queries,
                showHistory: false,
                visibleCount: visibleCount,
                searchTextController: searchTextController,
                submitSearch: submitSearch,
                inputFor: bangInput?.inputFor,
              ),
            ),
          ],
    );
  }
}
