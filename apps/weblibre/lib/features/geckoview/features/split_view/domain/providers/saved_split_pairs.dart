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

import 'package:riverpod/experimental/persist.dart';
import 'package:riverpod_annotation/experimental/json_persist.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/core/storage_options.dart';
import 'package:weblibre/features/geckoview/domain/providers/restore_complete.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_state.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/services/startup_browsing_data_cleanup.dart';
import 'package:weblibre/features/geckoview/features/split_view/domain/entities/saved_split_pairs.dart';
import 'package:weblibre/features/geckoview/features/split_view/domain/entities/split_pair.dart';
import 'package:weblibre/features/geckoview/features/split_view/domain/providers/split_view.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_mode.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/pending_isolation_contexts.dart';
import 'package:weblibre/features/user/data/providers.dart';

part 'saved_split_pairs.g.dart';

@Riverpod(keepAlive: true)
@JsonPersist()
class SavedSplitPairsNotifier extends _$SavedSplitPairsNotifier {
  @override
  SavedSplitPairs build() {
    persist(
      ref.watch(riverpodDatabaseStorageProvider),
      key: 'SavedSplitPairs',
      options: foreverStorageOptions,
    );

    return stateOrNull ?? SavedSplitPairs();
  }

  void saveCurrent(SplitPair? pair) => state = state.withCurrent(pair);

  void retainOpen(Set<String> openTabIds) =>
      state = state.retainOpen(openTabIds);
}

/// Saves the split pair whenever it changes, and brings the saved ones back
/// once the engine has restored its tabs.
///
/// Started with the browser (`SplitViewHost`) rather than by the controller,
/// so a widget that only shows membership opens no database.
@Riverpod(keepAlive: true)
void splitViewPersistence(Ref ref) {
  ref.listen(splitViewControllerProvider, (_, pair) {
    // Private tabs do not come back, and leave nothing behind. Both members
    // are private or neither is.
    final isPrivate =
        pair != null &&
        ref.read(tabStatesProvider)[pair.firstTabId]?.tabMode is PrivateTabMode;
    ref
        .read(savedSplitPairsProvider.notifier)
        .saveCurrent(isPrivate ? null : pair);
  });

  ref.listen(browserRestoreCompleteProvider, fireImmediately: true, (
    previous,
    restoreComplete,
  ) {
    if (restoreComplete && !(previous ?? false)) unawaited(_restore(ref));
  });
}

Future<void> _restore(Ref ref) async {
  SplitPair? pair;
  try {
    // The pair puts its second page on screen, which loads it. The startup
    // cleanup deletes the previous session's cookies and site data, which the
    // page would otherwise load with, or the tab itself.
    await ref.read(startupBrowsingDataCleanupProvider.notifier).waitUntilDone();
    if (!ref.mounted) return;

    final openTabIds = await ref.read(engineTabIdsProvider)();
    if (!ref.mounted) return;
    ref.read(savedSplitPairsProvider.notifier).retainOpen(openTabIds.toSet());

    final saved = ref.read(savedSplitPairsProvider);
    pair = saved.current;
    await ref.read(splitViewControllerProvider.notifier).restore(saved);
  } on SplitViewError catch (error) {
    // The tabs stay, each on its own, and the split toggle still pairs them.
    logger.i('Saved split pair not brought back: $error');
    // Native did not take the pair, so the controller gave it up, which was
    // saved like a split the user ended. The next start tries again.
    if (error.kind == SplitViewErrorKind.notApplied &&
        ref.mounted &&
        ref.read(splitViewControllerProvider) == null) {
      ref.read(savedSplitPairsProvider.notifier).saveCurrent(pair);
    }
  } catch (error, stackTrace) {
    logger.w(
      'Bringing back the saved split pair failed',
      error: error,
      stackTrace: stackTrace,
    );
  }
}
