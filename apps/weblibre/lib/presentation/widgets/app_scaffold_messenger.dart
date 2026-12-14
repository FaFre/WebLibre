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
import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// Builds an Undo or Retry snackbar around [action], its content passed
/// through [wrapContent].
typedef ActionSnackBarBuilder =
    SnackBar Function(
      SnackBarAction action,
      Widget Function(Widget content) wrapContent,
    );

/// The app's [ScaffoldMessenger], around every route of the browser shell
/// (`main_app.dart`). Its state keeps the Undo and Retry snackbars that are
/// not answered yet ([AppScaffoldMessengerState.showActionSnackBar]), so that
/// clearing the snackbars does not drop them.
///
/// A [Scaffold] shows the snackbars of its nearest messenger, so this has to
/// enclose every context that shows or clears one: one shown on a messenger
/// further out would never appear.
class AppScaffoldMessenger extends ScaffoldMessenger {
  const AppScaffoldMessenger({super.key, required super.child});

  @override
  AppScaffoldMessengerState createState() => AppScaffoldMessengerState();
}

/// What [ScaffoldMessenger.of] finds below an [AppScaffoldMessenger].
///
/// Flutter's [ScaffoldMessengerState.clearSnackBars] drops the queued
/// snackbars without completing their `closed`, so a queued Undo would never
/// answer, and the deleted bookmark it holds would never be restored or let
/// go. [clearSnackBars] here puts the unanswered Undo and Retry snackbars back
/// in the queue instead, behind the message the caller shows next.
class AppScaffoldMessengerState extends ScaffoldMessengerState {
  /// The Undo and Retry snackbars given and not answered yet, oldest first.
  final _pending = <_ActionSnackBar>[];

  /// Those a clear took off, until they are put back in the queue. Not empty
  /// while that is scheduled.
  final _cleared = <_ActionSnackBar>{};

  /// Shows the snackbar [build] makes, with an action labelled
  /// [actionLabel]. Completes with whether the action was tapped before the
  /// snackbar went for good: on a tap at once, and false when it times out,
  /// is dismissed or removed, or this messenger goes. A clear does not answer
  /// it: it comes back after the message that replaced it.
  Future<bool> showActionSnackBar(
    ActionSnackBarBuilder build, {
    required String actionLabel,
  }) {
    final entry = _ActionSnackBar(this, build, actionLabel);
    _pending.add(entry);
    entry.show();
    return entry.answer;
  }

  /// Hides the snackbar shown and drops the queued ones, as Flutter's does,
  /// for a message that replaces them, then puts the Undo and Retry snackbars
  /// not answered yet back in the queue, in the order they were first shown,
  /// once whatever the caller shows right after this is queued. Repeated
  /// clears before that put each back once.
  @override
  void clearSnackBars() {
    final scheduled = _cleared.isNotEmpty;
    // Before the clear: with accessible navigation on, the snackbar on screen
    // goes without its exit animation, and its `closed` completes within the
    // clear, which would answer "not tapped" before it is put back.
    for (final entry in _pending) {
      if (_cleared.add(entry)) entry.supersede();
    }
    super.clearSnackBars();
    if (!scheduled && _cleared.isNotEmpty) scheduleMicrotask(_requeue);
  }

  void _requeue() {
    final cleared = [
      for (final entry in _pending)
        if (_cleared.contains(entry)) entry,
    ];
    _cleared.clear();
    for (final entry in cleared) {
      if (mounted) {
        entry.show();
      } else {
        entry.complete(tapped: false);
      }
    }
  }

  @override
  void dispose() {
    // Nothing can show them any more: every caller still waiting is told its
    // action was not tapped, so it can finish.
    for (final entry in [..._pending]) {
      entry.complete(tapped: false);
    }
    _cleared.clear();
    super.dispose();
  }
}

/// One Undo or Retry snackbar and its answer: whether its action was tapped.
///
/// A tap answers at once, and its going any other way answers "not tapped",
/// except when [AppScaffoldMessengerState.clearSnackBars] takes it off to put
/// it back in the queue. Each time it is shown counts as a showing of its
/// own, and only the current one's `closed` answers: the clear completes it
/// for the snackbar on screen, and never for a queued one, which Flutter
/// drops.
class _ActionSnackBar {
  final AppScaffoldMessengerState _messenger;
  final ActionSnackBarBuilder _build;
  final String _actionLabel;
  final _answer = Completer<bool>();

  /// The current showing ([show]).
  int _showing = 0;

  /// The showings that came on screen: queued ones are not built.
  final _built = <int>{};

  _ActionSnackBar(this._messenger, this._build, this._actionLabel);

  Future<bool> get answer => _answer.future;

  bool get answered => _answer.isCompleted;

  void complete({required bool tapped}) {
    if (_answer.isCompleted) return;
    _messenger._pending.remove(this);
    _answer.complete(tapped);
  }

  /// Ends the current showing: its `closed` no longer answers.
  void supersede() => _showing++;

  /// Puts it in the messenger's queue, as a new showing.
  void show() {
    final showing = ++_showing;
    final controller = _messenger.showSnackBar(
      _build(
        SnackBarAction(
          label: _actionLabel,
          // The tap is the answer, not the reason the snackbar closes with:
          // anything hiding it again while it animates out (the back hint
          // clearing the snackbars) replaces that reason, and the tap would be
          // lost with it.
          onPressed: () => complete(tapped: true),
        ),
        (content) => _ActionSnackBarContent(
          entry: this,
          showing: showing,
          child: content,
        ),
      ),
    );
    unawaited(
      controller.closed.then((_) {
        if (_showing == showing) complete(tapped: false);
      }),
    );
  }
}

/// Takes its snackbar off at once when it comes on screen with nothing left
/// to do: answered already, or a showing a clear replaced. That can happen
/// only when the clear finds Flutter's queue between one snackbar going and
/// the next coming, where Flutter's own clear returns early and keeps the
/// queue as it is.
class _ActionSnackBarContent extends StatelessWidget {
  final _ActionSnackBar entry;
  final int showing;
  final Widget child;

  const _ActionSnackBarContent({
    required this.entry,
    required this.showing,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (entry._built.add(showing) &&
        (entry.answered || showing != entry._showing)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) {
          ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
        }
      });
    }
    return child;
  }
}
