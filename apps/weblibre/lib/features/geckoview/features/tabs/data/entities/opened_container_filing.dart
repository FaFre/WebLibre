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

/// What came of filing a tab, whose open an earlier Dart run did not see
/// through, in the container that open named
/// (`TabDataRepository.fileInOpenedContainer`).
enum OpenedContainerFiling {
  /// Filed, or there already.
  filed,

  /// The user chose its container since: left where it is.
  superseded,

  /// That container is gone.
  containerGone,

  /// That container, or the one the tab is in, is being deleted.
  containerBeingDeleted,

  /// That container, or the one the tab is in, is frozen, or a freeze or
  /// Resume of it runs.
  containerFrozen,
}
