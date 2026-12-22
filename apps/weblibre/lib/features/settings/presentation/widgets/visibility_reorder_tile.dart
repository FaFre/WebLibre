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

/// A row of a [SliverReorderableList] whose element can also be switched off:
/// its name, a switch and a drag handle.
class VisibilityReorderTile extends StatelessWidget {
  const VisibilityReorderTile({
    super.key,
    required this.index,
    required this.label,
    required this.visible,
    required this.onToggleVisibility,
    this.icon,
  });

  /// The row's index in the list, for the drag handle.
  final int index;
  final String label;
  final bool visible;
  final VoidCallback onToggleVisibility;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Material(
      color: Colors.transparent,
      child: ListTile(
        leading: icon == null ? null : Icon(icon),
        title: Text(
          label,
          style: TextStyle(
            color: visible ? null : colorScheme.onSurfaceVariant,
          ),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Switch.adaptive(
              value: visible,
              onChanged: (_) => onToggleVisibility(),
            ),
            const SizedBox(width: 8),
            ReorderableDragStartListener(
              index: index,
              child: Icon(
                Icons.drag_handle,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
