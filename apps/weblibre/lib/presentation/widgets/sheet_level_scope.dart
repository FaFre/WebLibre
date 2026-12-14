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
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// A [PopScope] for a modal bottom sheet with levels: Back and a tap outside
/// step up a level, dragging the sheet down closes it from any level.
///
/// A modal bottom sheet asks its [PopScope] about a drag as well as about
/// Back, through the same `maybePop`, so the two are told apart here.
///
/// Only for the content of a [ModalBottomSheetRoute]: it closes the sheet by
/// popping the enclosing route, which for a sheet that is not a route of its
/// own (the browser's in-stack sheets) would be the page under it.
class SheetLevelScope extends StatelessWidget {
  /// Whether there is no level to step up, so anything that closes may.
  final bool atRoot;

  final VoidCallback onStepUp;
  final Widget child;

  const SheetLevelScope({
    required this.atRoot,
    required this.onStepUp,
    required this.child,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final route = ModalRoute.of(context)!;
    assert(
      route is ModalBottomSheetRoute,
      'SheetLevelScope must be the content of a modal bottom sheet route, '
      'not of ${route.runtimeType}.',
    );

    // A [DraggableScrollableSheet] inside the sheet is dragged by its content,
    // which leaves the route where it is.
    return NotificationListener<DraggableScrollableNotification>(
      onNotification: (notification) {
        // At the minimum, as BottomSheet judges it: the drag ends a rounding
        // error away.
        final atMinExtent =
            (notification.extent - notification.minExtent).abs() <
            precisionErrorTolerance;
        if (!atRoot &&
            route.isCurrent &&
            notification.shouldCloseOnMinExtent &&
            atMinExtent) {
          Navigator.pop(context);
        }
        return false;
      },
      child: PopScope(
        canPop: atRoot,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;

          // The sheet itself dragged down: its route is partway out. The
          // route is also partway in while the sheet opens, so Back in those
          // first moments closes it rather than stepping up.
          if (route.animation!.value < 1) {
            Navigator.pop(context);
          } else {
            onStepUp();
          }
        },
        child: child,
      ),
    );
  }
}
