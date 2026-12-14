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

import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_write_result.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/repositories/bookmarks.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/utils/ui_helper.dart' as ui_helper;

/// Where a bookmark action shows what it did: a context that outlives the
/// menu, sheet or editor it started from, such as the root navigator's.
///
/// Asynchronous and nullable, like the gesture dispatcher's own lookup. It is
/// asked again after every await, and null means there is nowhere to show
/// anything.
typedef BookmarkHostResolver = Future<BuildContext?> Function();

/// A [BookmarkHostResolver] for a widget: the root navigator of [context],
/// taken now, while [context] is still mounted.
BookmarkHostResolver rootNavigatorHost(BuildContext context) {
  final host = Navigator.of(context, rootNavigator: true).context;
  return () async => host;
}

extension BookmarkHostMessage on BookmarkHostResolver {
  /// Shows [text] from the host, when there is one: as an error when
  /// [failed], else as information.
  Future<void> say(
    String Function(AppLocalizations l10n) text, {
    bool failed = false,
  }) => sayOutcome((l10n) => (text: text(l10n), failed: failed));

  /// Shows an [outcome], such as `BookmarkBatchResult.describeMove`, from the
  /// host, when there is one.
  Future<void> sayOutcome(
    ({String text, bool failed}) Function(AppLocalizations l10n) outcome,
  ) async {
    final host = await this();
    if (host == null || !host.mounted) return;
    final (:text, :failed) = outcome(AppLocalizations.of(host));
    ui_helper.showOutcomeMessage(host, text, failed: failed);
  }
}

/// Deletes the bookmark entries [guids] and offers to undo it.
///
/// [message] says what was deleted, given how many were. When some deletes
/// failed, the message gives the real count instead. Completes once the
/// entries are deleted; the Undo snackbar carries on from [resolveHost], so it
/// survives whatever started the delete closing.
///
/// Takes the [repository] rather than a `ProviderRead`: the caller reads it
/// before its first await, since a widget's `ref` may be disposed by the time
/// Undo is tapped. The repository itself is kept alive.
///
/// [onlyWithUrl] is passed on to [BookmarksRepository.deleteEntriesRestorable]:
/// an entry whose address changed since it was chosen is left alone.
Future<BookmarkEntryRestorePoint?> deleteBookmarkEntriesWithUndo(
  BookmarksRepository repository,
  BookmarkHostResolver resolveHost,
  Iterable<String> guids, {
  required String Function(AppLocalizations l10n, int count) message,
  Uri? onlyWithUrl,
}) async {
  final BookmarkEntryRestorePoint point;
  try {
    point = await repository.deleteEntriesRestorable(
      guids,
      onlyWithUrl: onlyWithUrl,
    );
  } catch (e, s) {
    logger.e('Deleting bookmarks failed', error: e, stackTrace: s);
    await resolveHost.say((l10n) => l10n.bookmarks_deleteFailed, failed: true);
    return null;
  }

  final host = await resolveHost();
  if (host == null || !host.mounted) {
    // Nowhere to offer Undo.
    repository.forget(point);
    return point;
  }
  final l10n = AppLocalizations.of(host);

  if (point.count == 0) {
    if (point.failed > 0) {
      ui_helper.showErrorMessage(host, l10n.bookmarks_deleteFailed);
    }
    return point;
  }

  final text = point.failed > 0
      ? l10n.bookmarks_deletedPartialCount(
          point.count,
          point.count + point.failed,
        )
      : message(l10n, point.count);

  unawaited(
    ui_helper.showUndoMessage(host, text).then((undone) async {
      if (undone) {
        await _restore(repository, resolveHost, point);
      } else {
        repository.forget(point);
      }
    }),
  );

  return point;
}

/// Restores [point] and says how it went. A partial restore offers Retry,
/// which resumes where it stopped; the point lives as long as that snackbar,
/// and the repository forgets the rest once Retry is no longer offered.
Future<void> _restore(
  BookmarksRepository repository,
  BookmarkHostResolver resolveHost,
  BookmarkEntryRestorePoint point,
) async {
  try {
    await repository.restore(point);
  } catch (e, s) {
    logger.e('Restoring deleted bookmarks failed', error: e, stackTrace: s);
  }

  final host = await resolveHost();
  if (host == null || !host.mounted) {
    // Nowhere to offer Retry.
    repository.forget(point);
    return;
  }
  final l10n = AppLocalizations.of(host);

  if (point.isFullyRestored) {
    ui_helper.showInfoMessage(
      host,
      point.relocatedCount > 0
          ? l10n.bookmarks_restoredSomeToMobile(point.relocatedCount)
          : l10n.bookmarks_restoredCount(point.count),
    );
    return;
  }

  final retry = await ui_helper.showRetryErrorMessage(
    host,
    l10n.bookmarks_restoredPartialCount(point.restoredCount, point.count),
  );
  if (retry) {
    await _restore(repository, resolveHost, point);
  } else {
    repository.forget(point);
  }
}
