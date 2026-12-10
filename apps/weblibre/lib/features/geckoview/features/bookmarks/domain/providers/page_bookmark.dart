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
import 'package:riverpod/riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_state.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/providers/bookmarks.dart';
import 'package:weblibre/features/web_search/domain/controllers/sandbox_capture_controller.dart';

part 'page_bookmark.g.dart';

/// The address a bookmark of [tabId]'s page is saved under: the source of a
/// sandbox-captured page, otherwise the tab's own address.
///
/// Every place that adds, finds or removes the page's bookmark (the menu, the
/// toolbar, gestures and shortcuts, Small Web) asks this, so they agree on
/// whether the page is bookmarked.
@Riverpod()
Uri? pageBookmarkUrl(Ref ref, String? tabId) {
  // No tab (a toolbar preview, an empty browser): nothing to look up.
  if (tabId == null) return null;

  final sandboxSource = ref.watch(sandboxSourceUriForTabProvider(tabId: tabId));
  if (sandboxSource != null) return sandboxSource;
  return ref.watch(tabStateProvider(tabId).select((state) => state?.url));
}

/// Whether [tabId]'s page ([pageBookmarkUrl]) is bookmarked; null until
/// storage has said.
///
/// Answered by a storage lookup keyed on the URL, so it does not depend on the
/// whole bookmark tree being in memory. Until it settles an existing bookmark
/// is indistinguishable from none: a toggle that took null for "not
/// bookmarked" could add a second copy.
@Riverpod()
bool? pageBookmarked(Ref ref, String? tabId) {
  final url = ref.watch(pageBookmarkUrlProvider(tabId));
  return ref.watch(
    bookmarkGuidsForUrlProvider(url).select((value) => value.value?.isNotEmpty),
  );
}
