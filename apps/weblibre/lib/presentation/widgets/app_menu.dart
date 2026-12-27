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
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_ui/material_ui.dart';

/// The app's [MenuAnchor]: Back closes its menu, and only the menu.
///
/// A [MenuAnchor] opens no route. With its menu open, Back popped the route
/// under it (or walked the page's history, or closed the tab tray), and the
/// menu closed only because its anchor went along. Use this instead of
/// [MenuAnchor], and [AppDropdownMenu] instead of [DropdownMenu]; a test
/// enforces it. Menus that are routes of their own ([PopupMenuButton],
/// [showMenu]) need neither.
class AppMenuAnchor extends StatelessWidget {
  final MenuController? controller;
  final bool consumeOutsideTap;
  final VoidCallback? onClose;
  final List<Widget> menuChildren;
  final MenuAnchorChildBuilder? builder;
  final Widget? child;

  const AppMenuAnchor({
    super.key,
    this.controller,
    this.consumeOutsideTap = false,
    this.onClose,
    required this.menuChildren,
    this.builder,
    this.child,
  });

  @override
  Widget build(BuildContext context) {
    return MenuAnchor(
      controller: controller,
      consumeOutsideTap: consumeOutsideTap,
      onClose: onClose,
      menuChildren: [
        // In the menu itself, so it exists exactly while the menu is open.
        _BackClosesMenu(consumeOutsideTap: consumeOutsideTap),
        ...menuChildren,
      ],
      builder: builder,
      child: child,
    );
  }
}

/// The app's [DropdownMenu], as wide as its parent. Back closes its menu, and
/// only the menu, as for [AppMenuAnchor].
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
      // [DropdownMenu] reports neither opening nor closing, but shows this
      // icon only while its menu is open.
      selectedTrailingIcon: const _BackClosesMenu(
        child: Icon(Icons.arrow_drop_up),
      ),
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

/// Closes the open menu it is part of on Back. Exists only while that menu is
/// open.
///
/// It takes Back ahead of the navigator ([BackButtonListener]), so neither
/// the route's [PopScope]s nor the browser's own listener hear of a Back that
/// closed a menu. Its [PopEntry] keeps the route from popping meanwhile:
/// Android would otherwise start a predictive back gesture, or take the Back
/// itself where the route is the last one. The entry also closes the menu
/// where there is no [Router].
class _BackClosesMenu extends HookWidget {
  final bool consumeOutsideTap;
  final Widget child;

  const _BackClosesMenu({
    this.consumeOutsideTap = false,
    this.child = const SizedBox.shrink(),
  });

  @override
  Widget build(BuildContext context) {
    final menu = MenuController.maybeOf(context)!;
    final route = ModalRoute.of(context);
    final router = Router.maybeOf(context);
    final gestureInsets = MediaQuery.systemGestureInsetsOf(context);

    useEffect(() {
      if (route == null) return null;
      final entry = _ClosesMenu(menu);
      route.registerPopEntry(entry);
      return () => route.unregisterPopEntry(entry);
    }, [route, menu]);

    final onBack = useCallback(() {
      // An item can open a dialog and leave the menu open under it (a date
      // filter): Back is the dialog's then.
      final closes = menu.isOpen && (route?.isCurrent ?? true);
      if (closes) menu.close();
      return SynchronousFuture(closes);
    }, [menu, route]);

    final edges = useMemoized(() => OverlayPortalController()..show());

    final content = OverlayPortal(
      controller: edges,
      overlayLocation: OverlayChildLocation.rootOverlay,
      overlayChildBuilder: (context) => Stack(
        children: [
          for (final (left, width) in [
            (true, gestureInsets.left),
            (false, gestureInsets.right),
          ])
            // None with three-button navigation.
            if (width > 0)
              Positioned(
                top: 0,
                bottom: 0,
                left: left ? 0 : null,
                right: left ? null : 0,
                width: width,
                child: _BackSwipeEdge(
                  menu: menu,
                  consumeTap: consumeOutsideTap,
                ),
              ),
        ],
      ),
      child: child,
    );

    if (router?.backButtonDispatcher == null) return content;
    return BackButtonListener(onBackButtonPressed: onBack, child: content);
  }
}

/// Keeps the route from popping while [_menu] is open, and closes it instead.
class _ClosesMenu extends PopEntry<Object?> {
  final MenuController _menu;

  _ClosesMenu(this._menu) : canPopNotifier = _MenuClosed(_menu);

  @override
  final _MenuClosed canPopNotifier;

  @override
  void onPopInvokedWithResult(bool didPop, Object? result) {
    if (!didPop) _menu.close();
  }
}

/// Whether [_menu] is closed, read live: a tap on an app bar's back arrow
/// closes the menu and pops the route, possibly within one frame. It
/// announces no change, as the entry it belongs to goes with the menu.
class _MenuClosed implements ValueListenable<bool> {
  final MenuController _menu;

  const _MenuClosed(this._menu);

  @override
  bool get value => !_menu.isOpen;

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}

/// A strip at the side of the screen that Android's back swipe starts in.
///
/// The app sees the swipe's touch down before Android takes the swipe over. A
/// menu closes on any touch down outside it, and as soon as the page under it
/// scrolls, which a touch down there alone can start: by the time the swipe
/// became a Back, there was no menu left to close, and the route popped.
///
/// So the strip counts as part of the menu, and its touches start no scroll
/// before they move. A swipe, which ends in a cancel for the app, leaves the
/// menu to Back. Anything else is a touch outside the menu as elsewhere: it
/// closes the menu, on lifting the finger, and reaches what is under it.
class _BackSwipeEdge extends StatelessWidget {
  final MenuController menu;

  /// See [MenuAnchor.consumeOutsideTap].
  final bool consumeTap;

  const _BackSwipeEdge({required this.menu, required this.consumeTap});

  /// Whether [event] is on the menu or its anchor, which handle it
  /// themselves: both can reach into the strip.
  bool _isOnMenu(BuildContext context, PointerEvent event) {
    final strip = context.findRenderObject();
    final result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(result, event.position, event.viewId);
    return result.path.any(
      (entry) => switch (entry.target) {
        final RenderTapRegion region =>
          region != strip && region.groupId == menu,
        _ => false,
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return TapRegion(
      groupId: menu,
      behavior: HitTestBehavior.translucent,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (event) {
          if (_isOnMenu(context, event)) return;
          final recognizer = consumeTap
              // Wins at once, so nothing under the strip acts on the touch.
              ? EagerGestureRecognizer()
              // Never wins: no touch is held that long. Alone, a scrollable
              // would win on touch down; next to this one it waits for the
              // finger to move, and a tap or a long press goes to whoever
              // wants it.
              : (LongPressGestureRecognizer(duration: const Duration(days: 1))
                  ..onLongPress = () {});
          recognizer.addPointer(event);
        },
        onPointerUp: (event) {
          // What was held may have taken the menu away already.
          if (!context.mounted) return;
          if (!_isOnMenu(context, event)) menu.close();
        },
      ),
    );
  }
}
