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
import 'package:fast_equatable/fast_equatable.dart';
import 'package:riverpod/riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:weblibre/domain/entities/search_bar_button.dart';
import 'package:weblibre/features/settings/presentation/controllers/save_settings.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/utils/ordered_layout.dart';

part 'edited_search_bar_buttons.g.dart';

/// The search bar buttons as their settings screen shows and changes them.
///
/// The edit layer. A change shows at once: the stored settings follow a few
/// frames later, and until then a dropped row would jump back.
@Riverpod()
class EditedSearchBarButtons extends _$EditedSearchBarButtons {
  @override
  List<SearchBarButtonEntry> build() => ref
      .watch(
        storedGeneralSettingsProvider.select(
          (settings) => EquatableValue(settings.searchBarButtons),
        ),
      )
      .value;

  /// [newIndex] counts after the moved button's removal.
  Future<void> move(int oldIndex, int newIndex) => _set(
    moveAmongShown(
      state,
      (entry) => entry.button,
      [for (final entry in state) entry.button],
      oldIndex,
      newIndex,
    ),
  );

  Future<void> toggleVisibility(SearchBarButton button) => _set([
    for (final entry in state)
      if (entry.button == button)
        entry.copyWith(visible: !entry.visible)
      else
        entry,
  ]);

  Future<void> resetToDefaults() => _set(defaultSearchBarButtons);

  Future<void> _set(List<SearchBarButtonEntry> buttons) async {
    state = buttons;

    final saved = await ref
        .read(saveGeneralSettingsControllerProvider.notifier)
        .save((settings) => settings.copyWith.searchBarButtons(buttons));
    // Back to what is stored.
    if (!saved && ref.mounted) ref.invalidateSelf();
  }
}
