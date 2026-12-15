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

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/features/geckoview/domain/providers.dart';
import 'package:weblibre/features/geckoview/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/providers/intent.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/services/browser_reveal_requests.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/services/startup_browsing_data_cleanup.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/pending_isolation_contexts.dart';
import 'package:weblibre/features/share_intent/domain/services/sharing_intent.dart';

part 'media_tab_switch.g.dart';

/// Shows the tab a tap on the media notification is for (#738): selects it,
/// then asks the browser screen to come forward ([BrowserRevealRequests]),
/// as Fenix's `OpenSpecificTabIntentProcessor` opens the browser on it.
///
/// Through [TabRepository.selectTab], not natively, so that the tab's proxy
/// routing is checked, and its container comes back when it is the selected
/// tab already (#667). A tab Gecko no longer lists (closed, or another
/// profile's) leaves the user where they are.
///
/// Watched during app initialization, before the intent bus delivers, as
/// every consumer of `allIntents` is.
@Riverpod(keepAlive: true)
void mediaTabSwitchController(Ref ref) {
  final stream = ref.watch(mediaTabSwitchStreamProvider);

  final subscription = stream.listen((tabId) async {
    try {
      await _show(ref, tabId);
    } catch (error, stackTrace) {
      logger.e(
        'Failed to switch to the media notification tab',
        error: error,
        stackTrace: stackTrace,
      );
    }
  });

  ref.onDispose(subscription.cancel);
}

Future<void> _show(Ref ref, String tabId) async {
  // Before the first await: the startup home target waits for this claim,
  // and would otherwise put home or another tab over the one asked for.
  final claim = ref.read(intentLaunchClaimProvider.notifier)..claim();
  try {
    await ref.read(engineReadyStateProvider.notifier).waitUntilReady();
    if (!ref.mounted) return;

    // As for a tab the user opens: the startup cleanup deletes the previous
    // session's cookies and site data, which the page would otherwise load
    // with, or the tab itself. A cold start's tap can come before the browser
    // screen starts the cleanup, and the wait only waits for one that began.
    final cleanup = ref.read(startupBrowsingDataCleanupProvider.notifier);
    unawaited(cleanup.start());
    await cleanup.waitUntilDone();
    if (!ref.mounted) return;

    final tabIds = await ref.read(engineTabIdsProvider)();
    if (!ref.mounted || !tabIds.contains(tabId)) return;

    final tabs = ref.read(tabRepositoryProvider.notifier);
    if (!await tabs.selectTab(tabId) || !ref.mounted) return;

    ref
        .read(browserRevealRequestsProvider.notifier)
        .request(BrowserRevealKind.switched);
  } finally {
    claim.release();
  }
}
