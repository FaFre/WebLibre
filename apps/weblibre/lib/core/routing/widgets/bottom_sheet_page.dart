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
import 'package:weblibre/core/design/display_features.dart';
import 'package:weblibre/presentation/widgets/sheet_snack_bar_host.dart';

/// A bottom sheet page with Material entrance and exit animations.
/// Similar to DialogPage but displays content as a modal bottom sheet.
class BottomSheetPage<T> extends Page<T> {
  final WidgetBuilder builder;

  /// Which sub-screen to use when a hinge or fold divides the window.
  ///
  /// Left null by callers: resolved in [createRoute] from the window's display
  /// features, so no call site has to think about foldables.
  final Offset? anchorPoint;
  final Color? barrierColor;
  final bool barrierDismissible;
  final String? barrierLabel;
  final bool isScrollControlled;
  final bool useSafeArea;

  const BottomSheetPage({
    required this.builder,
    this.anchorPoint,
    this.barrierColor,
    this.barrierDismissible = true,
    this.barrierLabel,
    this.isScrollControlled = true,
    this.useSafeArea = true,
    super.key,
    super.name,
    super.arguments,
    super.restorationId,
  });

  @override
  Route<T> createRoute(BuildContext context) => ModalBottomSheetRoute<T>(
    settings: this,
    builder: (context) => SheetSnackBarHost(child: builder(context)),
    anchorPoint: anchorPoint ?? preferredAnchorPoint(MediaQuery.of(context)),
    barrierLabel:
        barrierLabel ??
        MaterialLocalizations.of(context).modalBarrierDismissLabel,
    backgroundColor: Theme.of(context).bottomSheetTheme.modalBackgroundColor,
    elevation: Theme.of(context).bottomSheetTheme.modalElevation,
    shape: Theme.of(context).bottomSheetTheme.shape,
    clipBehavior: Clip.antiAlias,
    constraints: Theme.of(context).bottomSheetTheme.constraints,
    modalBarrierColor:
        barrierColor ?? Theme.of(context).bottomSheetTheme.modalBarrierColor,
    isScrollControlled: isScrollControlled,
    isDismissible: barrierDismissible,
    useSafeArea: useSafeArea,
  );
}
