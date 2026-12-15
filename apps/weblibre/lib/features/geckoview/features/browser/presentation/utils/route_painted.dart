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

/// Whether the navigator still paints the route [context] is in, rebuilding
/// [context] when that changes.
///
/// It stops once an opaque route above has finished its transition, whatever
/// lies between the two: the overlay then turns off the tickers of every
/// route below that one, and this reads that. A dialog or a sheet is not
/// opaque, so it neither stops the painting nor keeps a page above it from
/// doing so. This route's secondary animation would miss that page, as it
/// only follows the route directly above.
bool isRoutePainted(BuildContext context) =>
    TickerMode.valuesOf(context).enabled;
