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

/// What back does in a tab the "open in..." sheet opened, once the tab has
/// run out of page history: where the sheet was asked from decides.
enum OpenedTabBack {
  /// Leaves the app, as for a link another app sent: back belongs to it.
  leaveApp,

  /// Shows the browser home, which the sheet was asked from (a bookmark on
  /// Home or on the new tab screen).
  browserHome,

  /// What it does in any tab opened inside the app: nothing of its own, as
  /// for a bookmark the library opens directly.
  tabDefault,
}
