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
import 'package:weblibre/presentation/widgets/browser_system_bars_style.dart';

/// The style of both system bars for every screen that doesn't set its own.
///
/// Wraps an app shell's routes. Flutter takes the style of each bar from the
/// topmost [AnnotatedRegion] under it, so the browser's `BrowserSystemBars`
/// overrides this while it is painted, and so does an app bar that reaches
/// behind the status bar.
///
/// Many screens have none there: the settings screens keep clear of the
/// status bar, and only their background shows behind it. Without a style for
/// it here, its icons kept the brightness the last screen asked for, and
/// could not be seen after a theme change.
class SystemBarsStyle extends StatelessWidget {
  final Widget child;

  const SystemBarsStyle({required this.child, super.key});

  @override
  Widget build(BuildContext context) {
    return BrowserSystemBarsRegion(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: child,
    );
  }
}
