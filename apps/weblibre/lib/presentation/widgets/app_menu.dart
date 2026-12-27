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

/// The app's [DropdownMenu], as wide as its parent.
class AppDropdownMenu<T> extends StatelessWidget {
  final Widget? label;
  final Widget? leadingIcon;
  final T? initialSelection;
  final List<DropdownMenuEntry<T>> dropdownMenuEntries;
  final ValueChanged<T?> onSelected;

  const AppDropdownMenu({
    super.key,
    this.label,
    this.leadingIcon,
    required this.initialSelection,
    required this.dropdownMenuEntries,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return DropdownMenu<T>(
      label: label,
      initialSelection: initialSelection,
      expandedInsets: EdgeInsets.zero,
      // Centered: the field gives its icon a 48 dp box to fill.
      leadingIcon: leadingIcon == null
          ? null
          : Center(widthFactor: 1, heightFactor: 1, child: leadingIcon),
      dropdownMenuEntries: dropdownMenuEntries,
      onSelected: onSelected,
    );
  }
}

/// One of a menu's choices, of which one is in force: its own icon, and a
/// check mark on the chosen one, which screen readers announce as selected.
///
/// Material 3 marks a menu's selected item this way; radio buttons belong in
/// lists and dialogs. Choices that combine use a [CheckboxMenuButton].
class MenuChoiceItem extends StatelessWidget {
  final bool selected;
  final Widget? leadingIcon;
  final VoidCallback? onPressed;
  final Widget child;

  const MenuChoiceItem({
    super.key,
    required this.selected,
    this.leadingIcon,
    required this.onPressed,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return MenuItemButton(
      leadingIcon: leadingIcon,
      trailingIcon: selected ? const Icon(Icons.check) : null,
      onPressed: onPressed,
      // Inside the button, which merges its content into one node.
      child: Semantics(selected: selected, child: child),
    );
  }
}
