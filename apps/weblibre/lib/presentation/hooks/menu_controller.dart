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
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_ui/material_ui.dart';

MenuController useMenuController() {
  return useMemoized(() => MenuController());
}

/// What a [MenuAnchor] passes to its [MenuAnchor.onOpen] and
/// [MenuAnchor.onClose] for [useBackClosesMenu].
typedef MenuOpenCallbacks = ({VoidCallback onOpen, VoidCallback onClose});

/// Lets Back close [controller]'s menu, and only the menu.
///
/// A [MenuAnchor] opens no route. With its menu open, Back popped the route
/// under it, and the menu closed only because its anchor went with that
/// route. While the menu is open this keeps the route from popping, and a
/// Back closes the menu instead. That holds for the predictive back gesture
/// too: a route that may not pop starts no gesture, and the gesture's end
/// arrives as a plain Back.
///
/// Pass the callbacks to the anchor's [MenuAnchor.onOpen] and
/// [MenuAnchor.onClose]. Whether the menu is open is read from [controller]
/// each time, not from them: an anchor removed with its menu open (a row
/// that drops its ⋮ button) reports no close.
///
/// Every [PopScope] of the route is told about a Back this turns into a
/// close. One that acts on a Back it blocked has to leave this one alone.
MenuOpenCallbacks useBackClosesMenu(MenuController controller) {
  final route = ModalRoute.of(useContext());
  final entry = useMemoized(() => _ClosesMenu(controller), [controller]);
  useEffect(() => entry.canPopNotifier.dispose, [entry]);
  useEffect(() {
    if (route == null) return null;
    route.registerPopEntry(entry);
    return () => route.unregisterPopEntry(entry);
  }, [route, entry]);
  return (
    onOpen: entry.canPopNotifier.changed,
    onClose: entry.canPopNotifier.changed,
  );
}

class _ClosesMenu extends PopEntry<Object?> {
  _ClosesMenu(this._controller) : canPopNotifier = _WhileClosed(_controller);

  final MenuController _controller;

  @override
  final _WhileClosed canPopNotifier;

  @override
  void onPopInvokedWithResult(bool didPop, Object? result) {
    if (!didPop) _controller.close();
  }
}

/// True while [_controller]'s menu is closed. [changed] tells the route when
/// that may have changed, so it can tell Android whether it handles Back.
class _WhileClosed extends ChangeNotifier implements ValueListenable<bool> {
  _WhileClosed(this._controller);

  final MenuController _controller;

  @override
  bool get value => !_controller.isOpen;

  void changed() => notifyListeners();
}
