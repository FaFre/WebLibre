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
import 'package:riverpod_annotation/experimental/persist.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:weblibre/core/storage_options.dart';
import 'package:weblibre/features/user/data/providers.dart';

part 'last_filed_folder.g.dart';

/// The folder a bookmark or folder was last saved or moved into, or null
/// before the first time.
///
/// Where quick add files a page and where the editor and the folder picker
/// start, so filing into the same folder twice does not mean finding it twice.
/// Only a write that succeeded sets it: confirming the picker and then
/// cancelling the editor leaves it as it was, and so does pinning a folder to
/// a module, which is a choice of what to show, not where to file.
///
/// It may name a folder that has since been deleted; every reader falls back
/// to Mobile then.
@Riverpod(keepAlive: true)
class LastFiledBookmarkFolder extends _$LastFiledBookmarkFolder {
  // ignore: use_setters_to_change_properties
  void remember(String folderGuid) => state = folderGuid;

  @override
  String? build() {
    persist(
      ref.watch(riverpodDatabaseStorageProvider),
      key: 'lastFiledBookmarkFolderGuid',
      options: foreverStorageOptions,
      encode: (state) => state ?? '',
      decode: (encoded) => encoded.isEmpty ? null : encoded,
    );

    return stateOrNull;
  }
}
