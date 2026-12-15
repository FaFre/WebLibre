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
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Keeps the snackbars of the browser's [Scaffold] clear of what covers the
/// bottom of the window: its toolbar, the find bar and the keyboard.
///
/// That Scaffold does not resize for the keyboard
/// (`resizeToAvoidBottomInset: false`), so unlike every other screen's it
/// would leave its snackbars behind it. It shows the messages of the sheets
/// and dialogs over the browser too, which have no Scaffold of their own.
///
/// The keyboard reports a new height on every frame of its slide. Only what
/// reads [SnackBarTheme] follows it here, not [child], which an ambient
/// [Theme] would rebuild.
class BrowserSnackBarTheme extends StatelessWidget {
  /// The shown bottom toolbar's height above the system bar, 0 without one.
  final double toolbarHeight;

  /// The shown find bar's height, 0 without one. It sits on top of the
  /// toolbar, or of the keyboard.
  final double findInPageHeight;

  final Widget child;

  const BrowserSnackBarTheme({
    required this.toolbarHeight,
    required this.findInPageHeight,
    required this.child,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    // The Scaffold measures the margin from the top of the system bar, while
    // the keyboard's height starts at the bottom of the window. It covers the
    // toolbar rather than lifting it.
    final keyboardHeight =
        MediaQuery.viewInsetsOf(context).bottom -
        MediaQuery.viewPaddingOf(context).bottom;

    return SnackBarTheme(
      data: Theme.of(context).snackBarTheme.copyWith(
        behavior: SnackBarBehavior.floating,
        insetPadding: EdgeInsets.only(
          left: 16,
          right: 16,
          bottom:
              math.max(toolbarHeight, keyboardHeight) + findInPageHeight + 8,
        ),
      ),
      child: child,
    );
  }
}
