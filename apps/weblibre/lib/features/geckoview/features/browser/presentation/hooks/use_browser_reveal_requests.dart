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

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/services/browser_reveal.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/services/browser_reveal_requests.dart';
import 'package:weblibre/utils/ui_helper.dart' as ui_helper;

/// Carries out the reveals asked for by taps without a screen of their own
/// ([BrowserRevealRequests]): a web notification's window, the media
/// notification's tab. Each once, also when it was asked for before this
/// screen first built, as `useContainerFreezeNotices` shows its notices.
///
/// The browser screen stays mounted under every screen pushed over it, so a
/// request is carried out while settings covers the browser, and waits while
/// the browser is not mounted (onboarding).
void useBrowserRevealRequests(BuildContext context, WidgetRef ref) {
  void reveal() {
    if (!context.mounted) return;
    final kind = ref.read(browserRevealRequestsProvider.notifier).take();
    if (kind == null) return;
    unawaited(_reveal(context, ref.read(browserRevealProvider.notifier), kind));
  }

  ref.listen(browserRevealRequestsProvider, (previous, next) {
    // Taking the request changes the provider: after it has notified, and
    // without waiting for a frame that an idle screen does not schedule.
    if (next != null) scheduleMicrotask(reveal);
  });

  // Asked for before this screen built: the listener above came too late.
  useEffect(() {
    WidgetsBinding.instance.addPostFrameCallback((_) => reveal());
    return null;
  }, const []);
}

/// Reveals for [kind], and when work that a jump would discard keeps the
/// browser hidden, says what happened, without a Show, which would be
/// blocked again. Quiet on the lock screen and onboarding.
Future<void> _reveal(
  BuildContext context,
  BrowserReveal reveal,
  BrowserRevealKind kind,
) async {
  final decision = await reveal.reveal();
  if (decision != BrowserRevealDecision.blocked || !context.mounted) return;

  switch (kind) {
    case BrowserRevealKind.opened:
      ui_helper.showTabOpenedMessage(context);
    case BrowserRevealKind.switched:
      ui_helper.showMediaTabSelectedMessage(context);
  }
}
