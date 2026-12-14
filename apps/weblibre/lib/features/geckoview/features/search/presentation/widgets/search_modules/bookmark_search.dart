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
import 'package:fast_equatable/fast_equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_item.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/providers/bookmarks.dart';
import 'package:weblibre/features/geckoview/features/search/domain/providers/search_modules_view.dart';
import 'package:weblibre/features/geckoview/features/search/presentation/widgets/search_modules/search_module_section.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/hooks/on_listenable_change_selector.dart';
import 'package:weblibre/presentation/widgets/uri_breadcrumb.dart';
import 'package:weblibre/presentation/widgets/url_icon.dart';

class BookmarkSearch extends HookConsumerWidget {
  final ValueListenable<TextEditingValue> searchTextListenable;
  final void Function(Uri uri) onUriSelected;

  const BookmarkSearch({
    super.key,
    required this.searchTextListenable,
    required this.onUriSelected,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final query = useState(searchTextListenable.value.text);
    final searchResults = ref
        .watch(
          bookmarkSearchProvider(
            query.value,
          ).select((value) => EquatableValue(value.value)),
        )
        .value;
    final searchFailed = ref.watch(
      bookmarkSearchProvider(
        query.value,
      ).select((value) => value.hasError && !value.isLoading),
    );

    useOnListenableChangeSelector(
      searchTextListenable,
      () => searchTextListenable.value.text,
      () => query.value = searchTextListenable.value.text,
    );

    // While the next query loads, keep showing the last results rather than
    // collapsing the section on every keystroke. A query that failed shows
    // nothing: the last results do not match what was typed.
    final lastResults = useRef(const <BookmarkEntry>[]);
    if (searchResults != null) lastResults.value = searchResults;
    final bookmarkResults = query.value.isEmpty || searchFailed
        ? const <BookmarkEntry>[]
        : searchResults ?? lastResults.value;
    final totalResults = bookmarkResults.length;

    if (bookmarkResults.isEmpty) {
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    }

    return SearchModuleSection(
      title: l10n.search_moduleLabelBookmarks,
      moduleType: SearchModuleType.bookmarks,
      totalCount: totalResults,
      contentSliverBuilder:
          ({required bool isCollapsed, required int visibleCount}) => [
            if (!isCollapsed)
              SliverList.builder(
                itemCount: visibleCount,
                itemBuilder: (context, index) {
                  final bookmark = bookmarkResults[index];

                  return ListTile(
                    leading: RepaintBoundary(
                      child: UrlIcon([bookmark.url], iconSize: 24),
                    ),
                    title: Text(
                      bookmark.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: UriBreadcrumb(
                      uri: bookmark.url,
                      showHttpScheme: false,
                    ),
                    onTap: () => onUriSelected(bookmark.url),
                  );
                },
              ),
          ],
    );
  }
}
