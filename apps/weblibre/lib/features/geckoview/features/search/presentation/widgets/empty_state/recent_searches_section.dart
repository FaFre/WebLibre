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
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/features/bangs/domain/providers/bangs.dart';
import 'package:weblibre/features/bangs/domain/providers/search.dart';
import 'package:weblibre/features/geckoview/features/search/domain/providers/search_modules_view.dart';
import 'package:weblibre/features/geckoview/features/search/presentation/widgets/search_modules/search_module_section.dart';
import 'package:weblibre/features/geckoview/features/search/presentation/widgets/search_modules/search_query_chips.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

class RecentSearchesSection extends ConsumerWidget {
  final TextEditingController searchTextController;
  final Future<void> Function(String query) submitSearch;

  const RecentSearchesSection({
    required this.searchTextController,
    required this.submitSearch,
    super.key,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final searchHistory = ref.watch(
      searchHistoryProvider.select((value) => value.value ?? const []),
    );
    final queries = searchHistory.map((entry) => entry.searchQuery).toList();

    return SearchModuleSection(
      title: l10n.search_moduleLabelRecentSearches,
      moduleType: SearchModuleType.recentSearches,
      totalCount: queries.length,
      contentSliverBuilder:
          ({required bool isCollapsed, required int visibleCount}) => [
            SliverToBoxAdapter(
              child: SearchQueryChips(
                queries: queries,
                showHistory: true,
                visibleCount: visibleCount,
                searchTextController: searchTextController,
                submitSearch: submitSearch,
                onDeleteHistory: (query) => ref
                    .read(bangSearchProvider.notifier)
                    .removeSearchEntry(query),
              ),
            ),
          ],
    );
  }
}
