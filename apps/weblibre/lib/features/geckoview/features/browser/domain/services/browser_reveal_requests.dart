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
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'browser_reveal_requests.g.dart';

/// What a reveal request was for, which decides what a blocked one says.
enum BrowserRevealKind {
  /// A tab a web notification opened (E12).
  opened,

  /// An existing tab the media notification switched to (#738).
  switched,
}

/// A reveal asked for by something without a screen of its own (a
/// notification tap), for the browser screen to carry out with `BrowserReveal`
/// (`useBrowserRevealRequests`): it is mounted under every screen pushed over
/// it.
///
/// One slot, the latest wins: every producer selects its tab before it asks,
/// so a newer request means a newer selection, and only that one is worth
/// showing.
@Riverpod(keepAlive: true)
class BrowserRevealRequests extends _$BrowserRevealRequests {
  @override
  BrowserRevealKind? build() => null;

  // ignore: use_setters_to_change_properties the latest request wins
  void request(BrowserRevealKind kind) => state = kind;

  /// The request to carry out now; it is not handed out again.
  BrowserRevealKind? take() {
    final taken = state;
    if (taken != null) state = null;
    return taken;
  }
}
