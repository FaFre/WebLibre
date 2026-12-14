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

class ToolbarButton extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;
  final VoidCallback? onLongPress;

  /// Padding around the icon. Defaults to the horizontal-bar spacing; the
  /// vertical rail passes a tighter value so the favicon sits as close to the
  /// address field as the pinned extension icons do.
  final EdgeInsetsGeometry padding;

  /// What the button does, for screen readers. Without it the button is
  /// announced only by whatever its [child] says, which for a favicon is
  /// nothing.
  final String? semanticLabel;

  const ToolbarButton({
    super.key,
    required this.child,
    this.onTap,
    this.onDoubleTap,
    this.onLongPress,
    this.padding = const EdgeInsets.symmetric(horizontal: 8.0, vertical: 15.0),
    this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final iconColor = theme.colorScheme.onSurfaceVariant;

    final button = InkWell(
      onTap: onTap,
      onDoubleTap: onDoubleTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: padding,
        child: IconTheme(
          data: IconThemeData(color: iconColor),
          child: child,
        ),
      ),
    );

    final semanticLabel = this.semanticLabel;
    if (semanticLabel == null) return button;

    return Semantics(
      button: true,
      label: semanticLabel,
      // The label replaces the child's own semantics (an unlabeled image).
      excludeSemantics: true,
      onTap: onTap,
      onLongPress: onLongPress,
      child: button,
    );
  }
}
