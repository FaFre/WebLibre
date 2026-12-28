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

/// Starts the scroll view of [controller] at [start], its beginning by
/// default, whenever it goes on to show another [list]. The first one starts
/// where [controller] says.
///
/// This happens in the build that switches, so the new list is laid out from
/// there at once and may land elsewhere by itself (`SliverLandOnTop`).
/// A `jumpTo` after the frame would show the old offset first and then, being a
/// scroll, undo that landing.
void useListStart(
  ScrollController controller,
  Object? list, {
  double start = 0,
}) {
  useEffect(() {
    // Nothing is attached yet when the first list is built.
    if (controller.hasClients) {
      controller.position
        // Ends a fling, whose momentum would carry on in the new list.
        ..hold(() {}).cancel()
        ..correctPixels(start);
    }
    return null;
  }, [list]);
}
