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
import 'dart:async';

import 'package:weblibre/core/providers/provider_read.dart';
import 'package:weblibre/features/geckoview/domain/providers/selected_tab.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/controllers/tab_view_controllers.dart';
import 'package:weblibre/features/geckoview/features/find_in_page/presentation/controllers/find_in_page.dart';
import 'package:weblibre/features/geckoview/features/search/domain/providers/search_modules_view.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers/selected_container.dart';

/// Ends the tab tray's search, if one is open, and says whether it did: Back
/// closes the search before the tray.
bool endTabTraySearch(ProviderRead read) {
  if (!read(tabViewSearchModeControllerProvider)) return false;
  read(tabViewSearchModeControllerProvider.notifier).hide();
  return true;
}

/// Ends the mode on top of the home page or the page on screen, if there is
/// one, and says whether it did.
///
/// None of them is a route, so Back has to leave them here: the browser's own
/// Back would otherwise navigate the tab, or close it, out from under a user
/// who was only reordering or searching. The search screen's surfaces answer
/// Back themselves.
bool endBrowserPageMode(ProviderRead read) {
  if (read(shouldShowBrowserHomeProvider)) {
    if (read(searchReorderModeProvider(ModuleSurface.home))) {
      read(searchReorderModeProvider(ModuleSurface.home).notifier).deactivate();
      return true;
    }
    if (read(topSitesReorderModeProvider(ModuleSurface.home))) {
      read(
        topSitesReorderModeProvider(ModuleSurface.home).notifier,
      ).deactivate();
      return true;
    }
    return false;
  }

  final tabId = read(selectedTabProvider);
  if (tabId == null || !read(findInPageVisibleProvider(tabId))) return false;
  unawaited(read(findInPageControllerProvider(tabId).notifier).hide());
  return true;
}
