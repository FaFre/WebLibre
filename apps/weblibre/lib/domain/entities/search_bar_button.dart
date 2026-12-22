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
import 'package:copy_with_extension/copy_with_extension.dart';
import 'package:fast_equatable/fast_equatable.dart';
import 'package:json_annotation/json_annotation.dart';
import 'package:weblibre/features/browser_actions/data/models/browser_action.dart';
import 'package:weblibre/utils/ordered_layout.dart';

part 'search_bar_button.g.dart';

/// A button offered at the end of a search bar, in the default order. Each
/// fills in the search text and never submits it.
///
/// Persisted by name: renaming a value resets its place and visibility. Adding
/// one takes a value here and its widget in `SearchBarButtons`; existing
/// arrangements get it at its place in this order.
enum SearchBarButton {
  scanQrCode(BrowserAction.scanQrCode),
  voiceSearch(BrowserAction.voiceSearch);

  /// The action that does the same from a toolbar, a gesture or a shortcut. It
  /// gives the button its name and icon in the settings, so one thing never
  /// shows up under two names.
  final BrowserAction action;

  const SearchBarButton(this.action);
}

@CopyWith()
@JsonSerializable()
class SearchBarButtonEntry with FastEquatable {
  @CopyWithField(immutable: true)
  final SearchBarButton button;
  final bool visible;

  SearchBarButtonEntry({required this.button, required this.visible});

  factory SearchBarButtonEntry.fromJson(Map<String, dynamic> json) =>
      _$SearchBarButtonEntryFromJson(json);

  Map<String, dynamic> toJson() => _$SearchBarButtonEntryToJson(this);

  @override
  List<Object?> get hashParameters => [button, visible];
}

/// Every button, shown.
final defaultSearchBarButtons = parseSearchBarButtons(null);

/// Reads `GeneralSettings.searchBarButtons`, merged with the buttons this
/// version offers (see [mergeOrderedLayout]).
List<SearchBarButtonEntry> parseSearchBarButtons(List<dynamic>? json) =>
    mergeOrderedLayout(
      persisted: json == null
          ? null
          : layoutEntriesFromJson(json, SearchBarButtonEntry.fromJson),
      defaults: SearchBarButton.values,
      entryKey: (entry) => entry.button,
      defaultKey: (button) => button,
      fromDefault: (button) =>
          SearchBarButtonEntry(button: button, visible: true),
    );
