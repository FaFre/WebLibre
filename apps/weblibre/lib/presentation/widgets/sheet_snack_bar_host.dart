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
import 'package:flutter/rendering.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_ui/material_ui.dart';

/// Shows a modal bottom sheet, as Material's [showModalBottomSheet] does, with
/// the app's messages on top of it ([SheetSnackBarHost]).
///
/// Every sheet of the app goes through here or wraps its content itself, as a
/// test checks: behind Material's, a message is hidden on a phone.
@awaitNotRequired
Future<T?> showAppBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  Color? backgroundColor,
  double? elevation,
  ShapeBorder? shape,
  Clip? clipBehavior,
  bool isScrollControlled = false,
  bool useSafeArea = false,
  bool? showDragHandle,
  RouteSettings? routeSettings,
  Offset? anchorPoint,
}) {
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: backgroundColor,
    elevation: elevation,
    shape: shape,
    clipBehavior: clipBehavior,
    isScrollControlled: isScrollControlled,
    useSafeArea: useSafeArea,
    showDragHandle: showDragHandle,
    routeSettings: routeSettings,
    anchorPoint: anchorPoint,
    builder: (context) => SheetSnackBarHost(child: builder(context)),
  );
}

/// Shows the snackbars of the enclosing [ScaffoldMessenger] above the modal
/// bottom sheet whose content is [child].
///
/// A snackbar is drawn by the Scaffold of the screen, so a sheet over that
/// screen covers it: all of it on a phone, where the sheet is as wide as the
/// window. A [Scaffold] of its own, in front of the sheet, shows the same
/// message there. It is the messenger's one message in two places, so it is
/// answered once, and it stays on the screen when the sheet closes.
///
/// Only what the snackbar covers takes touches from the sheet.
class SheetSnackBarHost extends HookWidget {
  final Widget child;

  const SheetSnackBarHost({required this.child, super.key});

  @override
  Widget build(BuildContext context) {
    final controller = useMemoized(() => OverlayPortalController()..show());

    // From the moment the sheet starts to close, the screen's own copy of the
    // message is the one to show.
    final animation = ModalRoute.of(context)?.animation;
    final closing = useState(false);
    useEffect(() {
      void onStatus(AnimationStatus status) =>
          closing.value = status == AnimationStatus.reverse;
      animation?.addStatusListener(onStatus);
      return () => animation?.removeStatusListener(onStatus);
    }, [animation]);

    return OverlayPortal(
      controller: controller,
      overlayChildBuilder: (context) {
        if (closing.value) return const SizedBox.shrink();

        return SnackBarTheme(
          // The window's edge, and the keyboard the Scaffold makes room for,
          // are all there is to keep clear of: the sheet covers the screen's
          // bars. Not the ambient theme, which the sheet took along from the
          // browser with the height of its toolbar in it.
          data: Theme.of(context).snackBarTheme.copyWith(
            insetPadding: const EdgeInsets.only(left: 16, right: 16, bottom: 8),
          ),
          child: const _SnackBarTouchesOnly(
            child: Scaffold(backgroundColor: Colors.transparent),
          ),
        );
      },
      child: child,
    );
  }
}

/// Lets the touches a [Scaffold] would take for its background through to what
/// is behind it, and keeps those on its snackbar.
class _SnackBarTouchesOnly extends SingleChildRenderObjectWidget {
  const _SnackBarTouchesOnly({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSnackBarTouchesOnly();
}

class _RenderSnackBarTouchesOnly extends RenderProxyBox {
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    // A Scaffold places its parts in a multi-child layout, which is hit only
    // when one of them is. This one has no part but the snackbar.
    final probe = BoxHitTestResult();
    return super.hitTest(probe, position: position) &&
        probe.path.any(
          (entry) => entry.target is RenderCustomMultiChildLayoutBox,
        ) &&
        super.hitTest(result, position: position);
  }
}
