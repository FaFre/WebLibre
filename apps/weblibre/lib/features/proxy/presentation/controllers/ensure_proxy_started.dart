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
import 'package:flutter_singbox_proxy/flutter_singbox_proxy.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/core/providers/provider_read.dart';
import 'package:weblibre/domain/entities/remembered_prompt.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/proxy/data/proxy_connection.dart';
import 'package:weblibre/features/proxy/domain/providers/proxy_connection_options.dart';
import 'package:weblibre/features/proxy/domain/repositories/singbox_proxy_profiles.dart';
import 'package:weblibre/features/proxy/domain/repositories/singbox_proxy_runtime.dart';
import 'package:weblibre/features/proxy/domain/services/proxy_autostart.dart';
import 'package:weblibre/features/proxy/presentation/utils/proxy_failure_l10n.dart';
import 'package:weblibre/features/tor/presentation/controllers/start_tor_proxy.dart';
import 'package:weblibre/features/tor/presentation/widgets/tor_dialog.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/widgets/remembered_prompt.dart';
import 'package:weblibre/utils/ui_helper.dart';

/// Single entry point that prompts the user to start whichever proxy backend
/// a container is configured to use. No-op when the container has no proxy
/// assigned or when the relevant backend is already running.
Future<bool> ensureProxyStartedForContainer(
  BuildContext context,
  WidgetRef ref,
  ContainerData container,
) {
  return ensureProxyStartedForConnection(
    context,
    ref.read,
    container.metadata.proxyConnectionId,
  );
}

Future<bool> ensureProxyStartedForConnection(
  BuildContext context,
  ProviderRead read,
  ProxyConnectionId? proxyConnectionId,
) async {
  if (proxyConnectionId == null) return true;

  // An autostart triggered at app launch may still be in flight. Wait it out
  // rather than reading a "not running yet" snapshot and prompting the user to
  // start what is already starting.
  final pendingAutostart = read(
    proxyAutostartServiceProvider.notifier,
  ).pendingStartFor(proxyConnectionId);
  if (pendingAutostart != null) {
    await pendingAutostart;
    if (!context.mounted) return false;
  }

  if (proxyConnectionId is TorProxyConnectionId) {
    return await _ensureTorStarted(context, read);
  }

  if (proxyConnectionId is SingboxProxyConnectionId) {
    return await _maybeStartSingboxProxy(context, read, proxyConnectionId);
  }

  return true;
}

Future<bool> _ensureTorStarted(BuildContext context, ProviderRead read) async {
  final shouldPrompt = await read(
    startProxyControllerProvider.notifier,
  ).shouldPromptProxyStart();
  if (!context.mounted) return false;
  if (!shouldPrompt) return true;

  final answer = await askUnlessRemembered<PromptConfirmation>(
    context,
    read,
    RememberedPrompt.startTor,
    builder: (context) => const TorDialog(),
  );

  if (answer == PromptConfirmation.confirmed) {
    await read(startProxyControllerProvider.notifier).startProxy();
    return true;
  }

  return false;
}

Future<bool> _maybeStartSingboxProxy(
  BuildContext context,
  ProviderRead read,
  SingboxProxyConnectionId proxyConnectionId,
) async {
  // Await any start/stop in flight so we don't prompt the user a second time
  // while a start they already triggered is still resolving. If the runtime
  // provider is already in AsyncError, keep treating that as "not running" so
  // the user can retry from the container entry point.
  final runtimeState = read(singboxProxyRuntimeRepositoryProvider);
  final resolvedRuntimeState = await switch (runtimeState) {
    AsyncData(:final value) => Future.value(value),
    AsyncLoading() => _resolveRuntimeStateForPrompt(read),
    AsyncError(:final error, :final stackTrace) => Future.value(
      _runtimeStateRetryFallback(
        error: error,
        stackTrace: stackTrace,
        message:
            'Singbox proxy runtime is in error state; continuing so the user can retry startup',
      ),
    ),
  };
  if (!context.mounted) return false;

  // Not any endpoint the state names: after a failed start native keeps the
  // last ones in its ERROR state, and a profile that was down read as started
  // — nothing was started or asked, and the tab reloaded into the block again.
  final isRunning = resolvedRuntimeState.runningProfileIds.contains(
    proxyConnectionId.profileId,
  );

  if (isRunning) return true;

  final proxyTitle = await _proxyConnectionTitleForPrompt(
    read,
    proxyConnectionId,
    AppLocalizations.of(context),
  );

  if (!context.mounted) return false;

  final l10n = AppLocalizations.of(context);
  // Remembered for every connection: the question is whether to start one
  // without asking, not which.
  final shouldStart = await confirmUnlessRemembered(
    context,
    read,
    RememberedPrompt.startProxyConnection,
    icon: const Icon(Icons.route_outlined),
    title: l10n.proxy_startConnectionDialogTitle,
    content: l10n.proxy_startConnectionDialogContent(proxyTitle),
    confirmLabel: l10n.proxy_actionStart,
  );

  if (!shouldStart) return false;

  try {
    await read(
      singboxProxyRuntimeRepositoryProvider.notifier,
    ).startProfile(proxyConnectionId.profileId);
    return true;
  } catch (error, stackTrace) {
    logger.e(
      'Failed to start singbox proxy profile ${proxyConnectionId.profileId}',
      error: error,
      stackTrace: stackTrace,
    );
    if (context.mounted) {
      final l10n = AppLocalizations.of(context);
      showErrorMessage(
        context,
        describeProxyFailure(l10n, error, framed: l10n.proxy_startProxyFailed),
      );
    }
    return false;
  }
}

Future<String> _proxyConnectionTitleForPrompt(
  ProviderRead read,
  ProxyConnectionId proxyConnectionId,
  AppLocalizations l10n,
) async {
  final options = read(proxyConnectionOptionsProvider);
  if (proxyConnectionOptionExists(options, proxyConnectionId)) {
    return proxyConnectionTitle(options, proxyConnectionId, l10n);
  }

  if (proxyConnectionId is SingboxProxyConnectionId) {
    try {
      final profile = await read(
        singboxProxyProfilesRepositoryProvider.notifier,
      ).findProfile(proxyConnectionId.profileId);
      if (profile != null) return profile.name;
    } catch (error, stackTrace) {
      logger.w(
        'Failed to resolve sing-box proxy profile ${proxyConnectionId.profileId} for prompt title',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  return proxyConnectionTitle(options, proxyConnectionId, l10n);
}

Future<SingboxProxyRuntimeState> _resolveRuntimeStateForPrompt(
  ProviderRead read,
) async {
  try {
    return await read(singboxProxyRuntimeRepositoryProvider.future);
  } catch (error, stackTrace) {
    return _runtimeStateRetryFallback(
      error: error,
      stackTrace: stackTrace,
      message:
          'Singbox proxy runtime is unresolved; continuing so the user can retry startup',
    );
  }
}

SingboxProxyRuntimeState _runtimeStateRetryFallback({
  required Object error,
  required StackTrace stackTrace,
  required String message,
}) {
  logger.w(message, error: error, stackTrace: stackTrace);
  return SingboxProxyRuntimeState(
    status: SingboxProxyRuntimeStatus.error,
    endpoints: const [],
    message: error.toString(),
  );
}
