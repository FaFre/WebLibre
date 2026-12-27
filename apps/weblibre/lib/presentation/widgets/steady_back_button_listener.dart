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
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

/// A [BackButtonListener] that keeps its turn: rebuilding it does not put it
/// ahead of listeners that came later, such as an open menu's (`app_menu.dart`).
///
/// Flutter's takes the first turn again whenever it is given a new callback,
/// and a closure is a new one on every build. The browser rebuilds whenever a
/// page starts or finishes loading, and Back then closed the tab tray instead
/// of the menu open in it.
class SteadyBackButtonListener extends HookWidget {
  final ValueGetter<Future<bool>> onBackButtonPressed;
  final Widget child;

  const SteadyBackButtonListener({
    super.key,
    required this.onBackButtonPressed,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final latest = useRef(onBackButtonPressed);
    latest.value = onBackButtonPressed;
    final onBack = useCallback(() => latest.value(), const []);

    return BackButtonListener(onBackButtonPressed: onBack, child: child);
  }
}
