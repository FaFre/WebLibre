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

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/providers/provider_read.dart';
import 'package:weblibre/features/geckoview/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/services/browser_reveal.dart';
import 'package:weblibre/utils/ui_helper.dart' as ui_helper;

/// Shows the browser for a tab just opened and selected ([BrowserReveal]).
///
/// Blocked by work the jump would discard, it leaves the screens as they
/// are and says the tab opened in the background, without a Show: the tab
/// is selected, so leaving the protected screen lands on it, and a Show
/// would only be blocked again. Refused (the lock screen, onboarding), it
/// says nothing.
///
/// [screenRoute] is the route of the screen that opened the tab, such as the
/// search screen, read before its first await. When blocked, that screen
/// closes, but only while it is still the current route and a page of its
/// own: a screen without one (a page preview over the search screen) and one
/// under a newer route stay. A page leaves through GoRouter's pop, which is
/// what removes it from GoRouter's pages too.
Future<void> revealOpenedTab(
  BuildContext context,
  ProviderRead read, {
  ModalRoute<Object?>? screenRoute,
}) async {
  if (!context.mounted) return;
  final decision = await read(browserRevealProvider.notifier).reveal();
  if (decision != BrowserRevealDecision.blocked || !context.mounted) return;

  ui_helper.showTabOpenedMessage(context);
  if (screenRoute != null &&
      screenRoute.isCurrent &&
      screenRoute.settings is Page<Object?>) {
    GoRouter.of(context).pop();
  }
}

/// Says how many of the tabs other devices sent opened ([tabIds], in the
/// order they arrived), in the background, with a Show for the last of them.
///
/// Show is offered only while showing the browser is allowed, and asks again
/// when tapped: it never discards the work that keeps the browser hidden.
/// It shows that tab, or the one that took its place (a redirect into
/// another container's site reopens it there), not whichever is selected by
/// then, and nothing when the tab has closed meanwhile.
///
/// Everything Show needs is read now, from keep-alive providers: the screen
/// or sheet that shows the message can be gone by the time it is tapped (the
/// ⋮ menu's Sync now closes the menu right after).
void showReceivedTabsMessage(
  BuildContext context,
  ProviderRead read,
  List<String> tabIds,
) {
  if (tabIds.isEmpty) return;

  final reveal = read(browserRevealProvider.notifier);
  final tabs = read(tabRepositoryProvider.notifier);
  final tabId = tabIds.last;

  Future<void> show() async {
    if (reveal.decide() != BrowserRevealDecision.reveal) return;
    final openTabId = await tabs.openTabStandingFor(tabId);
    if (openTabId == null) return;
    if (await tabs.selectTab(openTabId)) await reveal.reveal();
  }

  ui_helper.showOpenedTabsFromAnotherDeviceMessage(
    context,
    tabIds.length,
    onShow: reveal.decide() == BrowserRevealDecision.reveal
        ? () => unawaited(show())
        : null,
  );
}
