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
import 'package:weblibre/core/sort_field.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_item.dart';

enum BookmarkSortType {
  manual(null),
  titleAsc(SortField.titleAsc),
  titleDesc(SortField.titleDesc),
  urlAsc(SortField.urlAsc),
  urlDesc(SortField.urlDesc),
  dateAddedDesc(SortField.dateDesc),
  dateAddedAsc(SortField.dateAsc);

  final SortField? sortField;

  const BookmarkSortType(this.sortField);
}

/// The title a bookmark item is sorted by: the one it is shown with, which
/// for a built-in or unnamed folder is not its stored title.
typedef BookmarkTitleOf = String Function(BookmarkItem item);

String _storedTitle(BookmarkItem item) => item.title;

int compareBookmarkItems(
  BookmarkItem a,
  BookmarkItem b,
  BookmarkSortType sort, {
  BookmarkTitleOf titleOf = _storedTitle,
}) {
  final sortField = sort.sortField;
  if (sortField == null) {
    return 0;
  }

  String titleKey(BookmarkItem item) => titleOf(item).toLowerCase();
  String urlKey(BookmarkItem item) =>
      item is BookmarkEntry ? item.url.toString() : titleKey(item);

  return switch (sortField) {
    SortField.titleAsc => titleKey(a).compareTo(titleKey(b)),
    SortField.titleDesc => titleKey(b).compareTo(titleKey(a)),
    SortField.urlAsc => urlKey(a).compareTo(urlKey(b)),
    SortField.urlDesc => urlKey(b).compareTo(urlKey(a)),
    SortField.dateAsc => a.dateAdded.compareTo(b.dateAdded),
    SortField.dateDesc => b.dateAdded.compareTo(a.dateAdded),
  };
}
