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
import 'package:material_ui/material_ui.dart';

/// Menus get the rounded corners dialogs and sheets already have (#651);
/// Material 3 leaves them at a near-square 4dp.
const _menuShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.all(Radius.circular(12)),
);

/// One tone above Material's own menu color, [ColorScheme.surfaceContainer]:
/// the app's cards have that one, and a menu over a card had no visible edge
/// in the dark theme, where its shadow does not show.
Color _menuColor(ColorScheme colorScheme) => colorScheme.surfaceContainerHigh;

/// The menus of [MenuAnchor] and [DropdownMenu].
MenuThemeData appMenuTheme(ColorScheme colorScheme) => MenuThemeData(
  style: MenuStyle(
    shape: const WidgetStatePropertyAll(_menuShape),
    backgroundColor: WidgetStatePropertyAll(_menuColor(colorScheme)),
  ),
);

/// The menus of [PopupMenuButton] and [showMenu].
PopupMenuThemeData appPopupMenuTheme(ColorScheme colorScheme) =>
    PopupMenuThemeData(shape: _menuShape, color: _menuColor(colorScheme));

/// Text fields are outlined unless they say otherwise. Flutter's default, an
/// underline without a fill, is none of Material 3's text fields.
const appInputDecorationTheme = InputDecorationThemeData(
  border: OutlineInputBorder(),
);
