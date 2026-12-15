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
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:weblibre/core/providers/router.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/features/geckoview/domain/controllers/bottom_sheet.dart';
import 'package:weblibre/presentation/widgets/browser_sheet_surface.dart';

part 'browser_reveal.g.dart';

/// What showing the browser for a tab opened from outside the app does, as
/// decided by [decideBrowserReveal].
enum BrowserRevealDecision {
  /// Nothing protected: the browser's sheets close and the browser shows.
  /// Changes nothing when the browser is on top already.
  reveal,

  /// A protected page anywhere in the stack, or a dialog or sheet on top that
  /// is not the browser's own: everything stays as it is.
  blocked,

  /// The lock screen or onboarding is up, which always come first: nothing
  /// navigates.
  refused,
}

/// Whether the browser may be brought forward over [pageNames], the names of
/// GoRouter's displayed pages from bottom to top. [overlayOnTop]: the top
/// route is a dialog or sheet a reveal must not close
/// ([isBlockingOverlay]).
///
/// A stack without the browser in it reveals too: the jump puts it there.
BrowserRevealDecision decideBrowserReveal({
  required List<String?> pageNames,
  required bool overlayOnTop,
}) {
  if (pageNames.contains(LockRoute.name) ||
      pageNames.contains(OnboardingRoute.name)) {
    return BrowserRevealDecision.refused;
  }
  if (overlayOnTop || pageNames.any(protectedRouteNames.contains)) {
    return BrowserRevealDecision.blocked;
  }
  return BrowserRevealDecision.reveal;
}

/// [navigator]'s top route, read without popping anything: Flutter has no
/// list of a navigator's routes, but `popUntil` hands its predicate the top
/// one first, and pops nothing when that one satisfies it. A route already
/// leaving (popped, in its exit animation) is not on top.
Route<Object?>? peekTopRoute(NavigatorState navigator) {
  Route<Object?>? top;
  navigator.popUntil((route) {
    top = route;
    return true;
  });
  return top;
}

/// Whether [top], the navigator's top route over the pages [pageNames], is a
/// dialog or sheet a reveal must leave alone: any popup, with a page or
/// without, except the two a reveal closes itself, the browser's own sheets
/// ([browserSheetRouteName]) and the full-screen tab tray.
bool isBlockingOverlay(Route<Object?>? top, List<String?> pageNames) {
  if (top is! PopupRoute<Object?>) return false;
  if (top.settings.name == browserSheetRouteName) return false;
  // A popup with a page is the top page's own route.
  if (top.settings is Page<Object?> &&
      pageNames.lastOrNull == TabViewRoute.name) {
    return false;
  }
  return true;
}

/// Brings the browser forward for a tab opened from outside the app (a link,
/// a notification), unless that would discard work or skip the lock or
/// onboarding.
///
/// It closes the browser's own sheets and goes to the browser, which
/// discards the screens over it, but never a protected one
/// ([protectedRouteNames]) and never a dialog on top. Callers reveal only
/// once their tab is open, and say so themselves when it is blocked.
@Riverpod(keepAlive: true)
class BrowserReveal extends _$BrowserReveal {
  @override
  void build() {}

  /// What [reveal] would do now. [BrowserRevealDecision.refused] while there
  /// is no router yet.
  BrowserRevealDecision decide() {
    final router = ref.read(routerProvider).value;
    if (router == null) return BrowserRevealDecision.refused;
    return _decide(router);
  }

  /// Decides, and when the decision is [BrowserRevealDecision.reveal],
  /// closes the tab tray, site settings and the browser's sheets and goes to
  /// the browser. Otherwise nothing changes.
  Future<BrowserRevealDecision> reveal() async {
    final router = await ref.read(routerProvider.future);
    if (!ref.mounted) return BrowserRevealDecision.refused;

    final decision = _decide(router);
    if (decision != BrowserRevealDecision.reveal) return decision;

    ref.read(bottomSheetControllerProvider.notifier).requestDismiss();
    _closeBrowserSheets(router);

    if (_pageNames(router).lastOrNull != BrowserRoute.name) {
      router.go(const BrowserRoute().location);
      // A sheet without a page belongs to the page under it. One opened over
      // the browser before a screen was pushed over it (the ⋮ menu under the
      // search screen shared text opened) is on top again once the screen
      // is gone, which is when the navigator has built the new pages.
      await WidgetsBinding.instance.endOfFrame;
      if (ref.mounted) _closeBrowserSheets(router);
    }
    return decision;
  }

  BrowserRevealDecision _decide(GoRouter router) {
    final pageNames = _pageNames(router);
    final navigator = router.routerDelegate.navigatorKey.currentState;
    return decideBrowserReveal(
      pageNames: pageNames,
      overlayOnTop:
          navigator != null &&
          isBlockingOverlay(peekTopRoute(navigator), pageNames),
    );
  }

  /// Pops the browser's sheets while one is on top. They have no page, so a
  /// plain pop is right for them.
  void _closeBrowserSheets(GoRouter router) {
    final navigator = router.routerDelegate.navigatorKey.currentState;
    if (navigator == null) return;
    while (peekTopRoute(navigator)?.settings.name == browserSheetRouteName) {
      navigator.pop();
    }
  }
}

/// The names of GoRouter's displayed pages, bottom to top. A pushed route's
/// match is already the leaf route, the page shown.
List<String?> _pageNames(GoRouter router) => [
  for (final match in router.routerDelegate.currentConfiguration.matches)
    switch (match.route) {
      final GoRoute route => route.name,
      _ => null,
    },
];
