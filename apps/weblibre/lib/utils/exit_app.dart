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
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:riverpod/riverpod.dart';
import 'package:weblibre/core/database_registry.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/core/providers/pending_writes.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/repositories/pending_quit_deletion.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/services/browser_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/container.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/tab.dart';
import 'package:weblibre/features/tor/domain/services/tor_proxy.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';

/// How long an explicit Quit waits for the data of the containers that clear
/// on exit to be cleared before it shuts the engine down anyway: the next
/// start clears them again.
const _quitContainerClearWait = Duration(seconds: 5);

/// Tears down the app and ends the process.
///
/// With [restart] the process is ended natively instead of by `exit(0)`, so the
/// armed relaunch runs: the trampoline has to be started from a process that is
/// still alive, and `exit(0)` from Dart skips that.
///
/// [deleteBrowsingData] is what an explicit Quit deletes: the automatic
/// deletion plus anything picked for that Quit. Only Quit passes it — never a
/// restart, nor a settings prompt asking to quit so a change can take effect.
Future<void> exitApp(
  ProviderContainer container, {
  bool restart = false,
  Set<DeleteBrowsingDataType>? deleteBrowsingData,
}) async {
  logger.i(restart ? 'Preparing restart' : 'Preparing exit');

  // 1. Close private tabs (clears browsing data for private contexts).
  //    Isolated tabs are persistent and should survive app exit.
  try {
    await container
        .read(tabDataRepositoryProvider.notifier)
        .closeAllTabs(includeRegular: false, includeIsolated: false);
    logger.i('Private tabs closed');
  } catch (e, st) {
    logger.e('Failed to close tabs', error: e, stackTrace: st);
  }

  // 1b. The browsing data this Quit deletes.
  if (deleteBrowsingData != null) {
    await deleteBrowsingDataOnQuit(container, deleteBrowsingData);
  }

  // 1c. Explicit-Quit cleanup for containers with "Clear Data on Exit" enabled.
  //     Done here — while the databases and Gecko engine are still alive — so the
  //     clear gets a chance to run on a deliberate Quit rather than only on the
  //     next launch.
  //
  //     The clear completes once Gecko confirms it
  //     (GeckoDeleteBrowsingDataControllerImpl.clearDataForSessionContext),
  //     which native bounds at 30s per context. Quit waits for it only up to
  //     [_quitContainerClearWait] in all, then shuts the engine down in step 3
  //     regardless. The next start's cleanup (StartupBrowsingDataCleanup) is the
  //     actual guarantee — it covers force-stop/process death and a clear this wait
  //     gave up on.
  try {
    final containersToClear = await container
        .read(containerRepositoryProvider.notifier)
        .getContainersToClearOnExit();

    if (containersToClear.isNotEmpty) {
      var finished = true;
      await container
          .read(browserDataServiceProvider.notifier)
          .clearContainerData(containersToClear)
          .timeout(
            _quitContainerClearWait,
            onTimeout: () {
              finished = false;
            },
          );
      if (finished) {
        logger.i(
          'Finished clearing data of ${containersToClear.length} on-exit '
          'container(s)',
        );
      } else {
        logger.w(
          'Clearing on-exit container data did not finish within '
          '$_quitContainerClearWait; the next start clears it',
        );
      }
    }
  } catch (e, st) {
    logger.e(
      'Failed to clear container data on exit',
      error: e,
      stackTrace: st,
    );
  }

  // 2. Stop Tor proxy (only if it was initialized)
  if (container.read(torProxyServiceProvider.exists)) {
    try {
      await container.read(torProxyServiceProvider.notifier).disconnect();
      logger.i('Tor proxy stopped');
    } catch (e, st) {
      logger.e('Failed to stop Tor proxy', error: e, stackTrace: st);
    }
  }

  // 3. Shutdown GeckoView engine. Must happen while the activity is still
  //    attached so shutdown() can access the FragmentManager. Internally it:
  //    a) removes the BrowserFragment via commitNow() (view teardown with
  //       the runtime still alive),
  //    b) stops component-level services (FxA, account manager),
  //    c) shuts down GeckoRuntime (safe — no views reference it anymore).
  try {
    await GeckoBrowserService().shutdown();
    logger.i('GeckoView engine shut down');
  } catch (e, st) {
    logger.e('Failed to shut down GeckoView', error: e, stackTrace: st);
  }

  // 3b. Debounced writes (tab state, including step 1's) before the
  //     databases close; disposing the container would drop them.
  await container.read(pendingWritesProvider).flushAll();

  // 4. Close all registered databases
  try {
    await DatabaseRegistry.instance.closeAll();
  } catch (e, st) {
    logger.e('Failed to close databases', error: e, stackTrace: st);
  }

  // 5. Dispose the Riverpod container (remaining sync cleanup).
  //    This fires async onDispose callbacks (e.g. stream cancellations in
  //    GeckoView services, viewport service) as fire-and-forget futures.
  container.dispose();
  logger.i('Provider container disposed');

  // 6. Give fire-and-forget async onDispose callbacks time to settle.
  //
  //    Finishing the Activity is skipped when restarting. There is nothing to
  //    return to — the process is about to die and the trampoline is already
  //    waiting for it — and popping first leaves a detached engine in the cache
  //    that the relaunch would attach to if the exit below ever failed to run.
  if (!restart) {
    await SystemNavigator.pop();
  }
  await Future.delayed(const Duration(seconds: 1));

  logger.i('Bye !!1');

  if (restart) {
    // Best effort, and deliberately not allowed to throw past this point. The
    // channel runs through an engine this teardown has been dismantling, so it
    // can fail — and an exception here used to skip `exit(0)` entirely, leaving a
    // live process for the trampoline to relaunch into once it gave up waiting.
    // Exiting is what actually matters; the native call only saves a moment.
    try {
      await GeckoProfileService().completeProfileRestart();
    } catch (error, stackTrace) {
      logger.w(
        'Native restart exit was unreachable; exiting from Dart',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  exit(0);
}

/// Deletes [types] for an explicit Quit, recorded first: if a type fails or
/// the process dies half way, the next start finishes the deletion, even when
/// automatic deletion does not run on start. Never throws.
///
/// Each type is recorded as its own request, added next to whatever an earlier
/// Quit left outstanding, and completed as soon as it is deleted, so a later
/// start never repeats a deletion that succeeded. The tab request names every
/// tab the next restore could bring back — those open now, and those the saved
/// session still holds: a later start deletes those if they are still there,
/// and never a tab opened since.
@visibleForTesting
Future<void> deleteBrowsingDataOnQuit(
  ProviderContainer container,
  Set<DeleteBrowsingDataType> types,
) async {
  if (types.isEmpty) return;

  final record = container.read(pendingQuitDeletionRepositoryProvider.notifier);
  final browserData = container.read(browserDataServiceProvider.notifier);

  Set<String>? tabIds;
  if (types.contains(DeleteBrowsingDataType.tabs)) {
    try {
      tabIds = await browserData.sessionTabIds();
    } catch (e, st) {
      // Without them the tab deletion goes unrecorded; it is still attempted.
      logger.e('Failed to read the open tabs', error: e, stackTrace: st);
    }
  }

  PendingDeletions requests = const {};
  try {
    requests = await record.request(types, tabIds: tabIds);
  } catch (e, st) {
    // Deleting matters more than the record of it.
    logger.e('Failed to record the deletion on quit', error: e, stackTrace: st);
  }

  var failed = false;
  for (final type in types) {
    try {
      await browserData.deleteDataType(type);
    } catch (e, st) {
      // The others are still attempted; this one stays recorded for the next
      // start.
      failed = true;
      logger.e(
        'Failed to delete ${type.name} on quit',
        error: e,
        stackTrace: st,
      );
      continue;
    }

    if (requests[type] case final request?) {
      try {
        await record.complete(type, request.requestId);
      } catch (e, st) {
        // The next start repeats this deletion, which does no harm: it is
        // scoped like the request.
        logger.e(
          'Failed to complete the record of ${type.name} on quit',
          error: e,
          stackTrace: st,
        );
      }
    }
  }

  if (!failed) logger.i('Deleted browsing data on quit');
}
