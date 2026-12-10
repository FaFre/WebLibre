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
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:riverpod_annotation/experimental/persist.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:weblibre/core/storage_options.dart';
import 'package:weblibre/features/geckoview/features/search/domain/providers/search_modules_view.dart';
import 'package:weblibre/features/user/data/providers.dart';

part 'bookmark_module_folder.g.dart';

/// The storage key of the folder [surface]'s Bookmarks module shows. Built
/// from [ModuleSurface.key], which is already a compatibility contract.
String bookmarkModuleFolderKey(ModuleSurface surface) =>
    '${surface.key}:bookmarkFolder:guid';

/// The folder the Bookmarks module of [surface] shows; Mobile until one is
/// chosen.
///
/// Its own setting, not the folder last filed into: what a page shows is a
/// choice the user made once, while filing moves on with every save. Kept
/// forever, unlike the two days `persist()` keeps a value by default, since
/// the whole point is that the folder is still there next week.
///
/// "Reset to Defaults" on the surface leaves it alone. The reset hides the
/// module anyway, and showing it again should bring back the folder it had.
/// The folder may since have been deleted; the module then says so and
/// offers to choose another.
@Riverpod(keepAlive: true)
class BookmarkModuleFolder extends _$BookmarkModuleFolder {
  // ignore: use_setters_to_change_properties
  void pin(String folderGuid) => state = folderGuid;

  @override
  String build(ModuleSurface surface) {
    persist(
      ref.watch(riverpodDatabaseStorageProvider),
      key: bookmarkModuleFolderKey(surface),
      options: foreverStorageOptions,
      encode: (state) => state,
      decode: (encoded) => encoded,
    );

    return stateOrNull ?? BookmarkRoot.mobile.id;
  }
}
