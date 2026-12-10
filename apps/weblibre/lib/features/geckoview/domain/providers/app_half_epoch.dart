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
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'app_half_epoch.g.dart';

/// Native's name for this Dart app half
/// ([GeckoBrowserService.beginAppHalfEpoch]), which every write it makes into
/// native carries: the history exclusions
/// (`HistoryExclusionGenerations`) and the isolation holds
/// (`IsolationHolds`). Android can recreate Flutter while Gecko's process
/// lives on, and from the moment a new half is named, native refuses or
/// ignores the writes of the ones before it, in both alike.
///
/// Asked for once, by whichever needs it first (normally the startup history
/// push, before Gecko is initialized); everything after shares that ask. A
/// failed one is asked again by the next caller. Asked twice by one half, the
/// second would refuse the half's own writes under the first.
final class AppHalfEpoch {
  final Future<int> Function() _begin;
  Future<int>? _epoch;

  AppHalfEpoch(this._begin);

  /// This app half's epoch.
  Future<int> get epoch =>
      _epoch ??= _begin().onError<Object>((error, stackTrace) {
        _epoch = null;
        Error.throwWithStackTrace(error, stackTrace);
      });
}

/// This app half's [AppHalfEpoch], for as long as its provider container
/// lives: keepAlive and built from nothing, so it never rebuilds. A
/// container that replaces this one is a new app half, and asks anew.
///
/// Tests replace it with one that asks a fake native shared by every Dart
/// run of one test, as native is by every app half of a process.
@Riverpod(keepAlive: true)
AppHalfEpoch appHalfEpoch(Ref ref) =>
    AppHalfEpoch(GeckoBrowserService().beginAppHalfEpoch);
