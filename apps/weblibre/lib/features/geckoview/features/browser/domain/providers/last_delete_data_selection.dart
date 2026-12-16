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
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/data/providers.dart';

part 'last_delete_data_selection.g.dart';

/// What was ticked the last time Delete was tapped in "Delete Browsing Data";
/// empty before the first time (#719). Kept when the deletion failed, so the
/// same choice can be tried again.
///
/// Only a choice to start from: the sheet still deletes nothing until it is
/// confirmed. Not the automatic deletion
/// ([GeneralSettings.autoDeleteBrowsingData]), which is a setting of its own.
@Riverpod(keepAlive: true)
class LastDeleteDataSelection extends _$LastDeleteDataSelection {
  // ignore: use_setters_to_change_properties
  void remember(Set<DeleteBrowsingDataType> types) => state = types;

  @override
  Set<DeleteBrowsingDataType> build() {
    persist(
      ref.watch(riverpodDatabaseStorageProvider),
      key: 'LastDeleteDataSelection',
      options: foreverStorageOptions,
      encode: (state) => state.map((type) => type.name).join(','),
      decode: (encoded) {
        final types = DeleteBrowsingDataType.values.asNameMap();
        return {for (final name in encoded.split(',')) ?types[name]};
      },
    );

    return stateOrNull ?? const {};
  }
}
