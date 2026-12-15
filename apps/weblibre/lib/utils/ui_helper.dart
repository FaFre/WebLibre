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
import 'package:nullability/nullability.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/core/providers/provider_read.dart';
import 'package:weblibre/domain/entities/remembered_prompt.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/widgets/app_scaffold_messenger.dart';
import 'package:weblibre/presentation/widgets/remembered_prompt.dart';
import 'package:weblibre/utils/clipboard.dart';

/// Creates a floating snackbar.
/// The margin is controlled by the scaffold's snackBarTheme for proper
/// positioning above bottom app bars of varying heights.
SnackBar _createFloatingSnackBar({
  required Widget content,
  Color? backgroundColor,
  SnackBarAction? action,
  required Duration duration,
  required bool persist,
}) {
  return SnackBar(
    content: content,
    backgroundColor: backgroundColor,
    action: action,
    duration: duration,
    persist: persist,
    behavior: SnackBarBehavior.floating,
  );
}

/// Maximum number of lines an error/info snackbar will render before
/// truncating with an ellipsis. Long error messages (e.g. raw exception
/// dumps) would otherwise overflow the floating snackbar layout.
const int _kSnackBarMaxLines = 4;

/// Maximum number of characters of a raw error string included in a
/// snackbar before it is truncated. Keeps stack-trace-like blobs from
/// dominating the screen while still leaving the full error available
/// in the log output.
const int _kSnackBarErrorMaxChars = 240;

String _truncateForSnackBar(String message) {
  if (message.length <= _kSnackBarErrorMaxChars) return message;
  return '${message.substring(0, _kSnackBarErrorMaxChars).trimRight()}…';
}

/// Shows a failure. An [action] (such as Retry) is drawn in the error color
/// unless it sets its own `textColor`.
void showErrorMessage(
  BuildContext context,
  String message, {
  Duration duration = const Duration(seconds: 4),
  bool persist = false,
  SnackBarAction? action,
}) {
  errorMessengerFor(
    context,
    duration: duration,
    persist: persist,
    action: action,
  )(message);
}

/// [showErrorMessage] for an outcome known only after an await, when
/// [context] may be gone by then (a list tile that moved to another list, a
/// menu that closed): resolves the messenger and colors from [context] now,
/// and shows the message whenever the returned function is called, as long
/// as the messenger is still there.
void Function(String message) errorMessengerFor(
  BuildContext context, {
  Duration duration = const Duration(seconds: 4),
  bool persist = false,
  SnackBarAction? action,
}) {
  final messenger = ScaffoldMessenger.of(context);
  final colorScheme = Theme.of(context).colorScheme;

  return (message) {
    if (!messenger.mounted) return;
    messenger.showSnackBar(
      _errorSnackBar(
        colorScheme,
        message,
        action: action,
        duration: duration,
        persist: persist,
      ),
    );
  };
}

SnackBar _errorSnackBar(
  ColorScheme colorScheme,
  String message, {
  SnackBarAction? action,
  required Duration duration,
  required bool persist,
  Widget Function(Widget content) wrapContent = _unwrapped,
}) {
  // The default action color is meant for the inverse surface of an info
  // snackbar and is hard to read on the error snackbar's background.
  final themedAction = action == null || action.textColor != null
      ? action
      : SnackBarAction(
          label: action.label,
          onPressed: action.onPressed,
          textColor: colorScheme.error,
        );

  return _createFloatingSnackBar(
    content: wrapContent(
      Text(
        _truncateForSnackBar(message),
        maxLines: _kSnackBarMaxLines,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: colorScheme.error),
      ),
    ),
    backgroundColor: colorScheme.onError,
    action: themedAction,
    duration: duration,
    persist: persist,
  );
}

Widget _unwrapped(Widget content) => content;

/// Shows a failure with a Retry button, like [showErrorMessage]. Completes
/// with whether Retry was tapped before the snackbar went away, for whatever
/// reason it went, as [showUndoMessage] does for Undo.
Future<bool> showRetryErrorMessage(BuildContext context, String message) =>
    retryErrorMessengerFor(context)(message);

/// [showRetryErrorMessage] for failures known only after an await, like
/// [errorMessengerFor]: resolves the messenger, colors and label from
/// [context] now. Each call shows its message, and completes false at once
/// when the messenger is gone. With [persist], the snackbar stays until
/// Retry is tapped or it is dismissed: for a failure Retry is the only way
/// back from.
Future<bool> Function(String message) retryErrorMessengerFor(
  BuildContext context, {
  Duration duration = const Duration(seconds: 4),
  bool persist = false,
}) {
  final l10n = AppLocalizations.of(context);
  final colorScheme = Theme.of(context).colorScheme;
  final messenger = ScaffoldMessenger.of(context);

  return (message) {
    if (!messenger.mounted) return Future.value(false);
    return _showActionSnackBar(
      messenger,
      actionLabel: l10n.common_retry,
      (action, wrap) => _errorSnackBar(
        colorScheme,
        message,
        action: action,
        duration: duration,
        persist: persist,
        wrapContent: wrap,
      ),
    );
  };
}

/// Shows an Undo or Retry snackbar on [messenger], which has to be the app's
/// ([AppScaffoldMessenger]): only that one keeps it through a clear and
/// answers it in every case. Any other is a mistake in how the app is put
/// together, and is told "not tapped" at once, with nothing shown, rather than
/// waiting on a `closed` that a clear may never complete.
Future<bool> _showActionSnackBar(
  ScaffoldMessengerState messenger,
  ActionSnackBarBuilder build, {
  required String actionLabel,
}) {
  if (messenger is AppScaffoldMessengerState) {
    return messenger.showActionSnackBar(build, actionLabel: actionLabel);
  }
  logger.e(
    'An Undo or Retry snackbar was shown outside AppScaffoldMessenger; it is '
    'answered "not tapped" without being shown',
    stackTrace: StackTrace.current,
  );
  return Future.value(false);
}

void showInfoMessage(
  BuildContext context,
  String message, {
  Duration duration = const Duration(seconds: 4),
  bool persist = false,
  SnackBarAction? action,
}) {
  infoMessengerFor(
    context,
    duration: duration,
    persist: persist,
    action: action,
  )(message);
}

/// [showInfoMessage] for an outcome known only after an await, like
/// [errorMessengerFor].
void Function(String message) infoMessengerFor(
  BuildContext context, {
  Duration duration = const Duration(seconds: 4),
  bool persist = false,
  SnackBarAction? action,
}) {
  final messenger = ScaffoldMessenger.of(context);

  return (message) {
    if (!messenger.mounted) return;
    messenger.showSnackBar(
      _createFloatingSnackBar(
        content: Text(
          _truncateForSnackBar(message),
          maxLines: _kSnackBarMaxLines,
          overflow: TextOverflow.ellipsis,
        ),
        action: action,
        duration: duration,
        persist: persist,
      ),
    );
  };
}

/// Shows an outcome's [message]: with [showErrorMessage] when the operation
/// [failed], with [showInfoMessage] when it was refused or only needs a hint.
void showOutcomeMessage(
  BuildContext context,
  String message, {
  required bool failed,
  SnackBarAction? action,
}) => failed
    ? showErrorMessage(context, message, action: action)
    : showInfoMessage(context, message, action: action);

/// Shows [message] with an Undo button. Completes with whether Undo was
/// tapped before the snackbar went for good: a clear does not end it, it
/// comes back after the message that replaced it
/// ([AppScaffoldMessengerState.clearSnackBars]).
Future<bool> showUndoMessage(
  BuildContext context,
  String message, {
  Duration duration = const Duration(seconds: 4),
}) {
  final l10n = AppLocalizations.of(context);

  return _showActionSnackBar(
    ScaffoldMessenger.of(context),
    actionLabel: l10n.common_undo,
    (action, wrap) => _createFloatingSnackBar(
      content: wrap(
        Text(
          _truncateForSnackBar(message),
          maxLines: _kSnackBarMaxLines,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      action: action,
      duration: duration,
      persist: false,
    ),
  );
}

void showFindInPageSuggestion(
  BuildContext context, {
  required String query,
  required VoidCallback onFind,
  Duration duration = const Duration(seconds: 5),
  bool persist = false,
}) {
  final l10n = AppLocalizations.of(context);

  final snackBar = _createFloatingSnackBar(
    content: Text(
      l10n.uiHelper_findInPageSuggestion(_truncateForSnackBar(query)),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    ),
    action: SnackBarAction(label: l10n.uiHelper_actionFind, onPressed: onFind),
    duration: duration,
    persist: persist,
  );

  ScaffoldMessenger.of(context).showSnackBar(snackBar);
}

/// Says how many tabs other devices sent were opened, with a Show action when
/// [onShow] is given.
void showOpenedTabsFromAnotherDeviceMessage(
  BuildContext context,
  int openedTabs, {
  VoidCallback? onShow,
  Duration duration = const Duration(seconds: 4),
  bool persist = false,
}) {
  if (openedTabs <= 0) {
    return;
  }

  final l10n = AppLocalizations.of(context);
  final message = l10n.uiHelper_openedTabsFromAnotherDevice(openedTabs);

  showInfoMessage(
    context,
    message,
    duration: duration,
    persist: persist,
    action: onShow.mapNotNull(
      (onPressed) =>
          SnackBarAction(label: l10n.uiHelper_actionShow, onPressed: onPressed),
    ),
  );
}

void showTabBackButtonMessage(
  BuildContext context,
  bool closesTab,
  Duration duration, {
  bool persist = false,
}) {
  final l10n = AppLocalizations.of(context);

  final snackbar = _createFloatingSnackBar(
    content: Text(
      closesTab
          ? l10n.uiHelper_navigateBackToCloseTab
          : l10n.uiHelper_navigateBackToExitApp,
    ),
    duration: duration,
    persist: persist,
  );

  ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(snackbar);
}

void showTabOpenedMessage(
  BuildContext context, {
  String? tabName,
  void Function()? onShow,
  Duration duration = const Duration(seconds: 3),
  bool persist = false,
}) {
  final l10n = AppLocalizations.of(context);

  final message = switch (tabName.whenNotEmpty) {
    String() => l10n.uiHelper_newTabOpenedInBackgroundNamed(tabName!),
    null => l10n.uiHelper_newTabOpenedInBackground,
  };

  final snackBar = _createFloatingSnackBar(
    content: Text(message),
    action: onShow.mapNotNull(
      (onPressed) =>
          SnackBarAction(label: l10n.uiHelper_actionShow, onPressed: onPressed),
    ),
    duration: duration,
    persist: persist,
  );

  ScaffoldMessenger.of(context).showSnackBar(snackBar);
}

/// Says the tab playing media was selected, for a tap on its notification
/// while a screen with unsaved work keeps the browser hidden.
void showMediaTabSelectedMessage(BuildContext context) {
  showInfoMessage(
    context,
    AppLocalizations.of(context).uiHelper_mediaTabSelectedReturnToBrowser,
  );
}

Future<void> showSuggestNewTabMessage(
  BuildContext context, {
  required void Function(String? searchText) onAdd,
  Duration duration = const Duration(seconds: 3),
  bool persist = false,
}) async {
  final clipboardUrl = await tryGetUriFromClipboard();

  if (clipboardUrl != null) {
    if (!context.mounted) return;
    final l10n = AppLocalizations.of(context);

    final snackBar = _createFloatingSnackBar(
      content: Text(l10n.uiHelper_wantToOpenLinkFromClipboard),
      action: SnackBarAction(
        label: l10n.common_open,
        onPressed: () {
          onAdd(clipboardUrl.toString());
        },
      ),
      duration: duration,
      persist: persist,
    );

    ScaffoldMessenger.of(context).showSnackBar(snackBar);
  }
}

void showTabSwitchMessage(
  BuildContext context, {
  String? tabName,
  void Function()? onSwitch,
  Duration duration = const Duration(seconds: 3),
  bool persist = false,
}) {
  ScaffoldMessenger.of(context).clearSnackBars();

  final l10n = AppLocalizations.of(context);

  final message = switch (tabName.whenNotEmpty) {
    String() => l10n.uiHelper_newTabOpenedNamed(tabName!),
    null => l10n.uiHelper_newTabOpened,
  };

  final snackBar = _createFloatingSnackBar(
    content: Text(message),
    action: onSwitch.mapNotNull(
      (onPressed) => SnackBarAction(
        label: l10n.uiHelper_actionSwitch,
        onPressed: onPressed,
      ),
    ),
    duration: duration,
    persist: persist,
  );

  ScaffoldMessenger.of(context).showSnackBar(snackBar);
}

Future<void> launchUrlFeedback(
  BuildContext context,
  Uri url, {
  LaunchMode mode = LaunchMode.externalApplication,
}) async {
  if (await canLaunchUrl(url)) {
    try {
      if (!await launchUrl(url, mode: mode)) {
        if (context.mounted) {
          showErrorMessage(
            context,
            AppLocalizations.of(context).uiHelper_couldNotLaunchUrl('$url'),
          );
        }
      }
    } catch (e, s) {
      logger.e('Failed to launch URL: $url', error: e, stackTrace: s);
      if (context.mounted) {
        showErrorMessage(
          context,
          AppLocalizations.of(context).uiHelper_couldNotLaunchUrl('$url'),
        );
      }
    }
  } else {
    if (context.mounted) {
      showErrorMessage(
        context,
        AppLocalizations.of(context).uiHelper_canNotHandleScheme(url.scheme),
      );
    }
  }
}

void showTabUndoClose(
  BuildContext context,
  VoidCallback onUndo, {
  int count = 1,
  Duration duration = const Duration(seconds: 3),
  bool persist = false,
}) {
  ScaffoldMessenger.of(context).clearSnackBars();

  final l10n = AppLocalizations.of(context);

  final snackBar = _createFloatingSnackBar(
    content: Text(l10n.uiHelper_tabsClosedCount(count)),
    action: SnackBarAction(label: l10n.common_undo, onPressed: onUndo),
    duration: duration,
    persist: persist,
  );

  ScaffoldMessenger.of(context).showSnackBar(snackBar);
}

/// Shows a confirmation dialog before closing isolated tabs whose data
/// will be permanently cleared. Returns `true` if the user confirms, or without
/// asking once "Don't ask again" was ticked
/// ([RememberedPrompt.closeIsolatedTabs]).
Future<bool> confirmIsolatedTabClose(
  BuildContext context,
  ProviderRead read, {
  int groupCount = 1,
}) {
  final l10n = AppLocalizations.of(context);

  return confirmUnlessRemembered(
    context,
    read,
    RememberedPrompt.closeIsolatedTabs,
    title: l10n.uiHelper_closeIsolatedTabsTitle,
    content: l10n.uiHelper_closeIsolatedTabsConfirm(groupCount),
    confirmLabel: l10n.common_close,
  );
}
