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

import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/branding/proxy_brands.dart';
import 'package:weblibre/core/design/app_colors.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/core/providers/persisted_bool.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/domain/feature_policy/feature_policy.dart';
import 'package:weblibre/features/geckoview/features/browser/features/menu/presentation/widgets/menu_card.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/isolation_context.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/container.dart';
import 'package:weblibre/features/geckoview/features/tabs/presentation/dialogs/container_isolation_required_dialog.dart';
import 'package:weblibre/features/geckoview/features/tabs/utils/container_icons.dart';
import 'package:weblibre/features/proxy/data/models/singbox_proxy_profile.dart';
import 'package:weblibre/features/proxy/data/proxy_connection.dart';
import 'package:weblibre/features/proxy/domain/providers/connection_activity.dart';
import 'package:weblibre/features/proxy/domain/providers/effective_tab_routing.dart';
import 'package:weblibre/features/proxy/domain/providers/proxy_connection_options.dart';
import 'package:weblibre/features/proxy/domain/repositories/singbox_proxy_profiles.dart';
import 'package:weblibre/features/proxy/domain/repositories/singbox_proxy_runtime.dart';
import 'package:weblibre/features/proxy/domain/services/connection_usage.dart';
import 'package:weblibre/features/proxy/domain/services/container_routing_snapshot.dart';
import 'package:weblibre/features/proxy/domain/services/proxy_health.dart';
import 'package:weblibre/features/proxy/domain/services/tab_routing.dart';
import 'package:weblibre/features/proxy/presentation/controllers/ensure_proxy_started.dart';
import 'package:weblibre/features/proxy/presentation/utils/proxy_failure_l10n.dart';
import 'package:weblibre/features/proxy/presentation/utils/proxy_health_l10n.dart';
import 'package:weblibre/features/proxy/presentation/utils/tab_routing_l10n.dart';
import 'package:weblibre/features/proxy/presentation/widgets/proxy_connection_picker_sheet.dart';
import 'package:weblibre/features/tor/domain/services/tor_proxy.dart';
import 'package:weblibre/features/tor/presentation/controllers/start_tor_proxy.dart';
import 'package:weblibre/features/user/data/models/proxy_routing_settings.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/proxy_routing_settings.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/icons/tor_icons.dart';
import 'package:weblibre/utils/ui_helper.dart' as ui_helper;

/// How the current tab is routed, the settings that decide it, and the backends
/// those settings name.
///
/// The routing rows edit the narrowest setting that applies (the tab's own
/// container before the global route), and the backend rows below say what each
/// connection is used *for* — a proxy that is off while a route names it blocks
/// that route rather than falling back to a direct connection, which is the one
/// failure the browser cannot otherwise explain.
class ConnectionSection extends ConsumerWidget {
  final String? selectedTabId;

  const ConnectionSection({super.key, required this.selectedTabId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final appColors = AppColors.of(context);
    final l10n = AppLocalizations.of(context);

    final connectionsExpanded = ref.watch(
      persistedBoolProvider(PersistedBoolKey.connectionsExpanded),
    );

    final routing = ref.watch(effectiveTabRoutingProvider(selectedTabId));
    final routingSettings = ref.watch(proxyRoutingSettingsWithDefaultsProvider);
    final proxyOptions = ref.watch(proxyConnectionOptionsProvider);
    final container = ref.watch(
      watchTabContainerDataProvider(
        selectedTabId,
      ).select((value) => value.value),
    );
    final containers =
        ref.watch(
          watchContainersWithCountProvider.select((value) => value.value),
        ) ??
        const [];

    final isTorActive = ref.watch(
      torProxyServiceProvider.select((value) => value.value?.isRunning == true),
    );
    final isTorBusy = ref.watch(startProxyControllerProvider);

    final profiles =
        ref.watch(
          singboxProxyProfilesRepositoryProvider.select((value) => value.value),
        ) ??
        const [];
    // Profiles on their way up — every start or stop reloads all of them, and
    // for the duration none has an endpoint — so their rows read as starting
    // rather than flick to stopped (and to blocked, for a used one).
    final startingConnectionIds = ref.watch(
      singboxProxyStartingConnectionsProvider,
    );
    // Not the runtime's raw endpoints: after a failed start it keeps the last
    // ones while their instance is closed, and a profile that was down read as
    // on — tapping it stopped it instead of starting it.
    final runningProfileIds = ref.watch(runningSingboxProfileIdsProvider);

    // Routing all regular or private tabs is `connections.global_routing`. A
    // global route already in place keeps its row, which is how it is seen and
    // undone (P5).
    final globalRoutingShown = ref.watch(
      generalSettingsWithDefaultsProvider.select(
        (s) => s.isFeatureShown(FeatureId.connectionsGlobalRouting),
      ),
    );

    // The section can be here only because a connection is running or a tab
    // needs one (P5). Then the rows for hidden features stay only where they
    // are in use: a container's own route, and Tor while it is set up
    // ([torInUse]) or starting.
    final containerRoutingShown = ref.watch(
      generalSettingsWithDefaultsProvider.select(
        (s) => s.isFeatureShown(FeatureId.containerProxyRouting),
      ),
    );
    // A route of its own for one isolated tab is
    // `connections.isolated_tab_routing`; a route the tab already has
    // keeps its row (P5).
    final isolatedTabRoutingShown = ref.watch(
      generalSettingsWithDefaultsProvider.select(
        (s) => s.isFeatureShown(FeatureId.connectionsIsolatedTabRouting),
      ),
    );
    final torFeatureShown = ref.watch(
      generalSettingsWithDefaultsProvider.select(
        (s) => s.isFeatureShown(FeatureId.connectionsTorBasic),
      ),
    );
    final torInUse = ref.watch(torInUseProvider);
    final torShown = torFeatureShown || torInUse;
    final torUsage = proxyConnectionUsage(
      id: const TorProxyConnectionId(),
      routingSettings: routingSettings,
      containers: containers,
    );

    final routeRows = <Widget>[
      // The global route, which every container without its own route inherits.
      if (globalRoutingShown ||
          routingSettings.regularTabsMode == ProxyRegularTabRoutingMode.all)
        _RouteRow(
          icon: MdiIcons.tab,
          label: l10n.menu_connectionRegularTabs,
          value:
              routingSettings.regularTabsMode ==
                      ProxyRegularTabRoutingMode.all &&
                  routingSettings.regularTabsProxyConnectionId != null
              ? l10n.menu_connectionAllThrough(
                  proxyConnectionTitle(
                    proxyOptions,
                    routingSettings.regularTabsProxyConnectionId!,
                    l10n,
                  ),
                )
              : l10n.menu_connectionPerContainer,
          onTap: () async {
            // Read before the picker opens. The sheet can outlive this row —
            // the menu behind it closes on a drag or an external navigation —
            // and a `WidgetRef` throws once its widget is gone.
            final repository = ref.read(
              proxyRoutingSettingsRepositoryProvider.notifier,
            );

            final outcome = await showProxyConnectionPicker(
              context,
              title: l10n.menu_connectionRegularTabs,
              selectedProxyConnectionId:
                  routingSettings.regularTabsMode ==
                      ProxyRegularTabRoutingMode.all
                  ? routingSettings.regularTabsProxyConnectionId
                  : null,
              noneTitle: l10n.menu_connectionPerContainer,
              noneSubtitle: l10n.menu_connectionPerContainerSubtitle,
            );

            switch (outcome) {
              case null:
                break;
              case ProxyPickerCleared() || ProxyPickerDirect():
                await repository.updateSettings(
                  (current) => current.copyWith(
                    regularTabsMode: ProxyRegularTabRoutingMode.container,
                  ),
                );
              case ProxyPickerSelected(:final id):
                await repository.updateSettings(
                  (current) => current.copyWith(
                    regularTabsMode: ProxyRegularTabRoutingMode.all,
                    regularTabsProxyConnectionId: id,
                  ),
                );
                if (context.mounted) {
                  await ensureProxyStartedForConnection(context, ref.read, id);
                }
            }
          },
        ),
      // Private tabs have their own route and never inherit the global one, so
      // it is only worth a row while a private tab is in front.
      if (routing.contextId == privateContextId &&
          (globalRoutingShown ||
              routingSettings.privateTabsProxyConnectionId != null))
        _RouteRow(
          icon: MdiIcons.dominoMask,
          iconColor: appColors.privateTabPurple,
          label: l10n.menu_connectionPrivateTabs,
          value: switch (routingSettings.privateTabsProxyConnectionId) {
            final id? => proxyConnectionTitle(proxyOptions, id, l10n),
            null => l10n.menu_connectionDirect,
          },
          onTap: () async {
            final repository = ref.read(
              proxyRoutingSettingsRepositoryProvider.notifier,
            );

            final outcome = await showProxyConnectionPicker(
              context,
              title: l10n.menu_connectionPrivateTabs,
              selectedProxyConnectionId:
                  routingSettings.privateTabsProxyConnectionId,
              noneTitle: l10n.menu_connectionDirect,
              noneSubtitle: l10n.menu_connectionPrivateNeverInheritSubtitle,
            );

            final proxyConnectionId = switch (outcome) {
              null => null,
              ProxyPickerSelected(:final id) => id,
              ProxyPickerCleared() || ProxyPickerDirect() => null,
            };
            if (outcome == null) return;

            await repository.updateSettings(
              (current) => current.copyWith(
                privateTabsProxyConnectionId: proxyConnectionId,
              ),
            );

            if (context.mounted) {
              await ensureProxyStartedForConnection(
                context,
                ref.read,
                proxyConnectionId,
              );
            }
          },
        ),
      // An isolated tab has a cookie store of its own, so it can be routed
      // independently of the container it sits in.
      if (routing.contextId case final isolationContextId?
          when isIsolatedContextId(isolationContextId) &&
              (isolatedTabRoutingShown ||
                  routingSettings.isolationContextRoutes.containsKey(
                    isolationContextId,
                  )))
        _RouteRow(
          icon: MdiIcons.snowflake,
          iconColor: appColors.isolatedTabTeal,
          label: l10n.menu_connectionThisIsolatedTab,
          value: switch (routingSettings
              .isolationContextRoutes[isolationContextId]) {
            final id? => proxyConnectionTitle(proxyOptions, id, l10n),
            null =>
              routingSettings.isolationContextRoutes.containsKey(
                    isolationContextId,
                  )
                  ? l10n.menu_connectionDirect
                  : l10n.menu_connectionFollowsContainer,
          },
          onTap: () async {
            final routes = routingSettings.isolationContextRoutes;
            final repository = ref.read(
              proxyRoutingSettingsRepositoryProvider.notifier,
            );

            final outcome = await showProxyConnectionPicker(
              context,
              title: l10n.menu_connectionThisIsolatedTab,
              selectedProxyConnectionId: routes[isolationContextId],
              isDirectSelected:
                  routes.containsKey(isolationContextId) &&
                  routes[isolationContextId] == null,
              noneTitle: l10n.menu_connectionFollowContainerOption,
              noneSubtitle: l10n.menu_connectionFollowContainerOptionSubtitle,
              directTitle: l10n.menu_connectionDirect,
              directSubtitle: l10n.menu_connectionIsolatedDirectSubtitle,
            );
            if (outcome == null) return;

            switch (outcome) {
              case ProxyPickerCleared():
                await repository.clearIsolationContextRoute(isolationContextId);
              case ProxyPickerDirect():
                await repository.setIsolationContextRoute(
                  isolationContextId,
                  null,
                );
              case ProxyPickerSelected(:final id):
                await repository.setIsolationContextRoute(
                  isolationContextId,
                  id,
                );
                if (context.mounted) {
                  await ensureProxyStartedForConnection(context, ref.read, id);
                }
            }
          },
        ),
      // Only a container with a cookie-store context of its own can carry a
      // route; the others share the general context. Those still get a row,
      // so the menu says why instead of leaving the container out (#678).
      if (containerRoutingShown &&
          container != null &&
          container.metadata.contextualIdentity == null)
        _RouteRow(
          icon: resolveContainerIcon(container.metadata.iconData),
          label: container.name ?? l10n.menu_connectionThisContainer,
          value: l10n.menu_connectionContainerNotIsolated,
          onTap: () => showContainerIsolationRequiredDialog(context),
        )
      else if (container != null &&
          (containerRoutingShown ||
              container.metadata.proxyConnectionId != null ||
              container.metadata.bypassGlobalProxy))
        _RouteRow(
          icon: resolveContainerIcon(container.metadata.iconData),
          label: container.name ?? l10n.menu_connectionThisContainer,
          value: switch (container.metadata.proxyConnectionId) {
            final id? => proxyConnectionTitle(proxyOptions, id, l10n),
            null when container.metadata.bypassGlobalProxy =>
              l10n.menu_connectionDirect,
            null => l10n.menu_connectionFollowsGlobalRouting,
          },
          onTap: () async {
            final containerRepository = ref.read(
              containerRepositoryProvider.notifier,
            );
            // "Direct" here is bypassing the global route,
            // `container.bypass_global_proxy` (Expert), as in the container
            // editor; a container that already bypasses keeps the choice.
            final offerBypass =
                container.metadata.bypassGlobalProxy ||
                ref
                    .read(generalSettingsWithDefaultsProvider)
                    .isFeatureShown(FeatureId.containerBypassGlobalProxy);

            final outcome = await showProxyConnectionPicker(
              context,
              title:
                  container.name ?? l10n.menu_connectionContainerFallbackTitle,
              selectedProxyConnectionId: container.metadata.proxyConnectionId,
              isDirectSelected: container.metadata.bypassGlobalProxy,
              noneTitle: l10n.menu_connectionFollowGlobalRoutingOption,
              noneSubtitle:
                  l10n.menu_connectionFollowGlobalRoutingOptionSubtitle,
              directTitle: offerBypass ? l10n.menu_connectionDirect : null,
              directSubtitle: offerBypass
                  ? l10n.menu_connectionContainerDirectSubtitle
                  : null,
            );
            if (outcome == null) return;

            final proxyConnectionId = switch (outcome) {
              ProxyPickerSelected(:final id) => id,
              ProxyPickerCleared() || ProxyPickerDirect() => null,
            };

            try {
              await containerRepository.replaceContainer(
                container.copyWith.metadata(
                  container.metadata
                      .copyWith(
                        proxyConnectionId: proxyConnectionId,
                        // Bypass only applies while no proxy is assigned;
                        // the snapshot reads the two in that order.
                        bypassGlobalProxy:
                            proxyConnectionId == null &&
                            outcome is ProxyPickerDirect,
                      )
                      .sanitized(),
                ),
              );
            } catch (error, stackTrace) {
              logger.e(
                'Failed to change container route from the browser menu',
                error: error,
                stackTrace: stackTrace,
              );
              if (context.mounted) {
                ui_helper.showErrorMessage(
                  context,
                  l10n.menu_connectionFailedToChangeRoute('$error'),
                );
              }
              return;
            }

            if (context.mounted) {
              await ensureProxyStartedForConnection(
                context,
                ref.read,
                proxyConnectionId,
              );
            }
          },
        ),
    ];

    // A subscription import can leave dozens of profiles behind, so the menu
    // lists only the ones this browser is actually using — plus anything
    // running, which has to stay stoppable from here.
    final relevantProfiles =
        [
          for (final profile in profiles)
            (
              profile,
              proxyConnectionUsage(
                id: profile.proxyConnection,
                routingSettings: routingSettings,
                containers: containers,
              ),
            ),
        ].where((entry) {
          final (profile, usage) = entry;
          return !usage.isUnused ||
              runningProfileIds.contains(profile.id) ||
              startingConnectionIds.contains(profile.proxyConnectionId);
        }).toList();

    final connectionRows = <Widget>[
      if (torShown || isTorBusy)
        _ConnectionRow(
          icon: TorIcons.onionAlt,
          label: l10n.tor_proxyLabel(torBrand),
          active: isTorActive,
          starting: isTorBusy,
          enabled: !isTorBusy,
          connectionId: const TorProxyConnectionId(),
          usage: torUsage,
          onToggle: () async {
            if (isTorBusy) return;
            if (isTorActive) {
              await ref.read(torProxyServiceProvider.notifier).disconnect();
            } else {
              await ref
                  .read(startProxyControllerProvider.notifier)
                  .startProxy();
            }
          },
          onEdit: () async {
            Navigator.pop(context);
            await const TorProxyRoute().push(context);
          },
        ),
      for (final (profile, usage) in relevantProfiles)
        _ConnectionRow(
          icon: MdiIcons.lanConnect,
          label: profile.name,
          active: runningProfileIds.contains(profile.id),
          starting: startingConnectionIds.contains(profile.proxyConnectionId),
          connectionId: profile.proxyConnection,
          usage: usage,
          onToggle: () async {
            final runtime = ref.read(
              singboxProxyRuntimeRepositoryProvider.notifier,
            );
            final isRunning = runningProfileIds.contains(profile.id);

            try {
              if (isRunning) {
                await runtime.stopProfiles([profile.id]);
              } else {
                await runtime.startProfile(profile.id);
              }
            } catch (error, stackTrace) {
              logger.e(
                'Failed to toggle proxy profile ${profile.id} from menu',
                error: error,
                stackTrace: stackTrace,
              );
              if (context.mounted) {
                ui_helper.showErrorMessage(
                  context,
                  describeProxyFailure(
                    l10n,
                    error,
                    framed: l10n.menu_connectionProxyError,
                  ),
                );
              }
            }
          },
          onEdit: () async {
            Navigator.pop(context);
            await SingboxProxyProfileEditorRoute(
              profileId: profile.id,
            ).push(context);
          },
        ),
    ];

    final (headerIcon, headerColor) = routing.statusIcon(context);

    return buildMenuCard(
      context,
      children: [
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            leading: Icon(headerIcon, color: headerColor),
            title: Text(l10n.menu_connectionTitle),
            subtitle: Text(
              routing.describe(context),
              style: routing.isRoutingProblem
                  ? TextStyle(color: colorScheme.error)
                  : null,
            ),
            initiallyExpanded: connectionsExpanded,
            onExpansionChanged: (_) => ref
                .read(
                  persistedBoolProvider(
                    PersistedBoolKey.connectionsExpanded,
                  ).notifier,
                )
                .toggle(),
            children: [
              // The fix for a blocked route is always to start the backend it
              // names, so offer that before the routing rows.
              if (routing.status == TabRoutingStatus.blocked &&
                  routing.proxyConnectionId != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(56, 4, 16, 8),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FilledButton.tonalIcon(
                      onPressed: () => ensureProxyStartedForConnection(
                        context,
                        ref.read,
                        routing.proxyConnectionId,
                      ),
                      icon: const Icon(Icons.play_arrow),
                      label: Text(
                        l10n.menu_connectionStartProxy(routing.proxyTitle!),
                      ),
                    ),
                  ),
                ),
              if (routeRows.isNotEmpty) ...[
                for (final row in routeRows) row,
                const Divider(indent: 56, endIndent: 16),
              ],
              for (final row in connectionRows) row,
              const Divider(indent: 56, endIndent: 16),
              // One way out of the menu: the proxy settings screen forks into
              // routing and connection management itself, so offering both
              // here only asks the user to pick before they know which they
              // want.
              buildMenuSubTile(
                l10n.menu_connectionProxySettings,
                icon: Icons.settings_outlined,
                onTap: () async {
                  Navigator.pop(context);
                  await const ProxySettingsRoute().push<void>(context);
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A routing *decision* — which connection carries a class of tabs — as opposed
/// to a [_ConnectionRow], which starts and stops a backend.
class _RouteRow extends StatelessWidget {
  final IconData icon;

  /// Tab types carry their own colour throughout the app (private purple,
  /// isolated teal); null keeps the neutral list-tile tint.
  final Color? iconColor;

  final String label;
  final String value;
  final Future<void> Function() onTap;

  const _RouteRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ListTile(
      contentPadding: const EdgeInsets.only(left: 56, right: 16),
      leading: Icon(
        icon,
        size: 20,
        color: iconColor ?? colorScheme.onSurfaceVariant,
      ),
      title: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 14),
      ),
      subtitle: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis),
      dense: true,
      trailing: const Icon(Icons.chevron_right),
      onTap: () => onTap(),
    );
  }
}

class _ConnectionRow extends ConsumerWidget {
  final IconData icon;
  final String label;
  final bool active;

  /// On its way up, or back up. Drawn as on, with progress for the dot.
  final bool starting;
  final bool enabled;

  /// What routes name this connection, if any. A used connection that is off
  /// blocks those routes, which the row says outright.
  final ProxyConnectionUsage usage;

  /// The connection the row is for, whose condition it shows: what is wrong
  /// with it beyond on or off, like a running connection whose traffic fails,
  /// or one that could not be started on its own.
  final ProxyConnectionId connectionId;

  final Future<void> Function() onToggle;
  final Future<void> Function() onEdit;

  const _ConnectionRow({
    required this.icon,
    required this.label,
    required this.active,
    required this.usage,
    required this.onToggle,
    required this.onEdit,
    required this.connectionId,
    this.starting = false,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final activeColor = AppColors.of(context).torActiveGreen;
    final condition = ref.watch(proxyConnectionConditionProvider(connectionId));

    final isStarting = starting && !active;
    final isBlocking = !usage.isUnused && !active && !isStarting;
    // A running connection that carries nothing is no better than a stopped
    // one, and must not be drawn in the colour that says it works.
    final isFaulty = condition != null || isBlocking;
    final isOn = active || isStarting;
    final (iconColor, dotColor) = switch ((isFaulty, isOn)) {
      (true, _) => (colorScheme.error, colorScheme.error),
      (false, true) => (activeColor, activeColor),
      (false, false) => (colorScheme.onSurfaceVariant, colorScheme.outline),
    };

    return ListTile(
      contentPadding: const EdgeInsets.only(left: 56, right: 16),
      leading: Icon(icon, size: 20, color: iconColor),
      title: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 14),
      ),
      subtitle: _ConnectionUsageLine(
        usage: usage,
        isBlocking: isBlocking,
        condition: condition,
      ),
      onTap: enabled ? () => onToggle() : null,
      dense: true,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isStarting)
            SizedBox.square(
              dimension: 12,
              child: CircularProgressIndicator(
                strokeWidth: 1.5,
                color: dotColor,
                semanticsLabel: AppLocalizations.of(
                  context,
                ).proxy_connectionStarting,
              ),
            )
          else
            Icon(
              active ? Icons.circle : Icons.circle_outlined,
              size: 12,
              color: dotColor,
            ),
          const SizedBox(width: 16),
          const VerticalDivider(indent: 4, endIndent: 4),
          IconButton(
            icon: const Icon(Icons.chevron_right),
            tooltip: AppLocalizations.of(context).common_edit,
            onPressed: () => onEdit(),
          ),
        ],
      ),
    );
  }
}

/// The routes a connection carries, on one line of a dense tile.
///
/// The counted kinds are drawn as their icon with the number beside it rather
/// than spelled out — "2 containers · 1 isolated tab" is 29 characters where
/// the row has room for about thirty in total. The icons are the same ones the
/// routing rows above use for those scopes, so the line can be read off the
/// card it sits in; tooltips carry the words for anyone who needs them, and
/// give the screen reader something to say.
///
/// Built as spans rather than a `Row` so the whole line still truncates with an
/// ellipsis instead of overflowing when even this does not fit.
class _ConnectionUsageLine extends StatelessWidget {
  final ProxyConnectionUsage usage;

  /// The connection is off while routes still name it: they are not falling
  /// back to a direct connection, they are stopped.
  final bool isBlocking;

  /// Said first when present, in place of "blocked": it is the reason.
  final ProxyConnectionCondition? condition;

  const _ConnectionUsageLine({
    required this.usage,
    required this.isBlocking,
    this.condition,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final condition = this.condition;
    final isAlert = isBlocking || condition != null;
    final color = isAlert ? colorScheme.error : colorScheme.onSurfaceVariant;
    final l10n = AppLocalizations.of(context);

    if (usage.isUnused) {
      return Text(
        condition?.label(context) ?? l10n.menu_connectionUnused,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: isAlert ? TextStyle(color: colorScheme.error) : null,
      );
    }

    InlineSpan countSpan(IconData icon, int count, String tooltipMessage) {
      return TextSpan(
        children: [
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Tooltip(
              message: tooltipMessage,
              child: Icon(icon, size: 14, color: color),
            ),
          ),
          TextSpan(text: ' $count'),
        ],
      );
    }

    final parts = <InlineSpan>[
      // Leads rather than trails: it is the one word that must survive the
      // ellipsis, and the icons say nothing about it.
      if (condition != null)
        TextSpan(text: condition.label(context))
      else if (isBlocking)
        TextSpan(text: l10n.menu_connectionUsageBlocked),
      if (usage.routesRegularTabs)
        TextSpan(text: l10n.menu_connectionRegularTabs),
      if (usage.routesPrivateTabs)
        TextSpan(text: l10n.menu_connectionPrivateTabs),
      if (usage.containerCount > 0)
        countSpan(
          defaultContainerIcon,
          usage.containerCount,
          l10n.menu_connectionUsageContainerCount(usage.containerCount),
        ),
      if (usage.isolatedGroupCount > 0)
        countSpan(
          MdiIcons.snowflake,
          usage.isolatedGroupCount,
          l10n.menu_connectionUsageIsolatedTabCount(usage.isolatedGroupCount),
        ),
    ];

    return Text.rich(
      TextSpan(
        children: [
          for (final (index, part) in parts.indexed) ...[
            if (index > 0) const TextSpan(text: ' · '),
            part,
          ],
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: isAlert ? TextStyle(color: colorScheme.error) : null,
    );
  }
}
