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
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_write_result.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

extension BookmarkDestinationCheckL10n on BookmarkDestinationCheck {
  /// Why a folder was refused as a destination, or null when it was not.
  ({String text, bool failed})? describe(AppLocalizations l10n) =>
      switch (this) {
        BookmarkDestinationCheck.ok => null,
        BookmarkDestinationCheck.missing => (
          text: l10n.bookmarks_destinationMissing,
          failed: false,
        ),
        BookmarkDestinationCheck.structuralRoot => (
          text: l10n.bookmarks_destinationRoot,
          failed: false,
        ),
        BookmarkDestinationCheck.insideMovedFolder => (
          text: l10n.bookmarks_destinationInsideMoved,
          failed: false,
        ),
      };
}

extension BookmarkBatchResultL10n on BookmarkBatchResult {
  /// The outcome of a move, with the real count when only part of it went.
  /// A move into the folder everything already was in says so rather than
  /// claim it moved anything.
  ({String text, bool failed}) describeMove(AppLocalizations l10n) =>
      isComplete && changed == 0
      ? (text: l10n.bookmarks_alreadyInFolder, failed: false)
      : isComplete
      ? (text: l10n.bookmarks_movedItemsCount(done), failed: false)
      : (
          text: l10n.bookmarks_movedPartialCount(done, total),
          failed: failed > 0,
        );

  /// The outcome of a delete, with the real count when only part of it went.
  ({String text, bool failed}) describeDelete(AppLocalizations l10n) =>
      isComplete
      ? (text: l10n.bookmarks_deletedItemsCount(done), failed: false)
      : (
          text: l10n.bookmarks_deletedPartialCount(done, total),
          failed: failed > 0,
        );

  /// The outcome of saving several pages into one folder.
  ({String text, bool failed}) describeAdd(AppLocalizations l10n) => isComplete
      ? (text: l10n.bookmarks_addedItemsCount(done), failed: false)
      : (
          text: l10n.bookmarks_addedPartialCount(done, total),
          failed: failed > 0,
        );
}
