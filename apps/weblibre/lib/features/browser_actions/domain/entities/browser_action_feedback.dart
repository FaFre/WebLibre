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
import 'package:weblibre/features/browser_actions/data/models/browser_action.dart';

/// What a [BrowserAction] tells the user when its result would otherwise go
/// unseen: a change nothing on screen shows, or an action that could not run.
///
/// Gestures and keyboard shortcuts leave no button or menu behind to reflect
/// the outcome, so the dispatcher reports it through one of these.
enum BrowserActionFeedback {
  gesturesEnabled,
  gesturesDisabled,

  /// Font size changes are ignored while automatic font sizing is on.
  fontSizeAutomatic,
  tabPinned,
  tabUnpinned,
  tabLocked,
  tabUnlocked,

  /// Locking did not happen; nothing changed.
  tabLockFailed,

  /// Private tabs cannot be locked.
  tabLockPrivate,

  /// Unlocking did not happen; the tab is still locked.
  tabUnlockFailed,

  /// The unlock's last step failed; the tab stays locked until it is retried.
  tabUnlockIncomplete,

  /// A locked tab cannot move to a container with other cookie storage.
  lockedTabCannotMove,

  /// Such a move did not happen: the tab locks could not be read.
  tabMoveFailed,

  /// The container a tab was to move into or out of is being deleted.
  containerBeingDeleted,

  /// The container a tab was to move into or out of is frozen (D19).
  containerFrozen,

  /// The container a tab was to open in, or move into or out of, still has
  /// its data being deleted after a clear that ran past its bound.
  containerStorageClearing,

  /// A new isolated tab did not open: its connection (its container's, or
  /// the route of the group it was duplicated from) was not ready for it.
  containerRoutingNotReady,

  /// The page is not one a home screen shortcut can be made for.
  homeScreenUnavailable,
  readerViewUnavailable,

  /// The action works on the page's content, and the tab is asleep: there is
  /// no page loaded to scroll, search, translate or print until it is woken.
  pageAsleep,
  noClosedTabs,

  /// A split view action ran while no split view is shown.
  noSplitView;

  /// Whether the action ran and failed, shown as an error; the others are
  /// confirmations, or refusals that say what to do next. A switch, so a new
  /// feedback has to pick one.
  bool get failed => switch (this) {
    tabLockFailed ||
    tabUnlockFailed ||
    tabUnlockIncomplete ||
    tabMoveFailed => true,
    gesturesEnabled ||
    gesturesDisabled ||
    fontSizeAutomatic ||
    tabPinned ||
    tabUnpinned ||
    tabLocked ||
    tabUnlocked ||
    tabLockPrivate ||
    lockedTabCannotMove ||
    containerBeingDeleted ||
    containerFrozen ||
    containerStorageClearing ||
    containerRoutingNotReady ||
    homeScreenUnavailable ||
    readerViewUnavailable ||
    pageAsleep ||
    noClosedTabs ||
    noSplitView => false,
  };
}
