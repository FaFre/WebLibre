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
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/design/display_features.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/features/proxy/data/models/proxy_share.dart';
import 'package:weblibre/features/proxy/data/proxy_connection.dart';
import 'package:weblibre/features/proxy/domain/repositories/singbox_proxy_credentials.dart';
import 'package:weblibre/features/proxy/domain/repositories/singbox_proxy_runtime.dart';
import 'package:weblibre/features/proxy/domain/services/proxy_health.dart';
import 'package:weblibre/features/proxy/domain/services/proxy_latency_tester.dart';
import 'package:weblibre/features/proxy/domain/services/singbox_start_retry.dart';
import 'package:weblibre/features/proxy/presentation/utils/proxy_failure_l10n.dart';
import 'package:weblibre/features/proxy/presentation/utils/singbox_proxy_profile_type_l10n.dart';
import 'package:weblibre/features/proxy/presentation/widgets/profile_list/menu_row.dart';
import 'package:weblibre/features/proxy/presentation/widgets/profile_list/profile_subtitle.dart';
import 'package:weblibre/features/proxy/presentation/widgets/profile_list/protocol_badge.dart';
import 'package:weblibre/features/proxy/presentation/widgets/profile_list/run_switch.dart';
import 'package:weblibre/features/proxy/presentation/widgets/profile_list/share_profile_dialog.dart';
import 'package:weblibre/features/user/data/database/definitions.drift.dart'
    show ProxyProfile;
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/widgets/hidden_feature_gate.dart';
import 'package:weblibre/utils/ui_helper.dart';

enum ProfileAction { edit, testLatency, share, delete }

class ProfileTile extends ConsumerWidget {
  final ProxyProfile profile;
  final bool isRunning;

  /// On its way up: started a moment ago, or restarted because another
  /// connection started or stopped. See [RunSwitch.isStarting].
  final bool isStarting;
  final bool isDeleting;
  final bool runtimeBusy;
  final void Function(String profileId, bool deleting) onDeletingChanged;

  const ProfileTile({
    super.key,
    required this.profile,
    required this.isRunning,
    this.isStarting = false,
    required this.isDeleting,
    required this.runtimeBusy,
    required this.onDeletingChanged,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final isBusy = runtimeBusy || isDeleting;
    final latencyResult = ref.watch(
      proxyLatencyResultsProvider.select(
        (map) => map[SingboxProxyConnectionId(profile.id)],
      ),
    );
    final condition = ref.watch(
      proxyConnectionConditionProvider(SingboxProxyConnectionId(profile.id)),
    );

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: isDeleting
          ? const SizedBox.square(
              dimension: 36,
              child: Padding(
                padding: EdgeInsets.all(6),
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : ProtocolBadge(type: profile.type, active: isRunning || isStarting),
      title: Text(
        profile.name,
        style: TextStyle(
          fontWeight: isRunning || isStarting
              ? FontWeight.w600
              : FontWeight.w500,
        ),
      ),
      subtitle: ProfileSubtitle(
        typeLabel: profile.type.label(context),
        latency: latencyResult,
        autostart: profile.autostart,
        condition: condition,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PopupMenuButton<ProfileAction>(
            enabled: !isBusy,
            onSelected: (action) => _onAction(context, ref, action),
            itemBuilder: (context) => [
              PopupMenuItem(
                value: ProfileAction.edit,
                child: MenuRow(
                  icon: Icons.edit_outlined,
                  label: l10n.common_edit,
                ),
              ),
              PopupMenuItem(
                value: ProfileAction.testLatency,
                enabled: isRunning,
                child: MenuRow(
                  icon: latencyResult is AsyncLoading
                      ? Icons.hourglass_bottom
                      : Icons.network_check,
                  label: l10n.proxy_actionTestConnection,
                ),
              ),
              PopupMenuItem(
                value: ProfileAction.share,
                child: MenuRow(
                  icon: Icons.share_outlined,
                  label: l10n.proxy_actionShare,
                ),
              ),
              PopupMenuItem(
                value: ProfileAction.delete,
                child: MenuRow(
                  icon: Icons.delete_outline,
                  label: l10n.common_delete,
                ),
              ),
            ],
          ),
          // Grayed out with the screen's scope; a running or starting
          // connection can always be stopped (P5).
          HiddenFeatureGate(
            inForce: isRunning || isStarting,
            child: RunSwitch(
              isRunning: isRunning,
              isStarting: isStarting,
              disabled: isBusy,
              onTap: () => _toggleRunState(context, ref),
            ),
          ),
        ],
      ),
      onTap: () =>
          SingboxProxyProfileEditorRoute(profileId: profile.id).push(context),
    );
  }

  Future<void> _toggleRunState(BuildContext context, WidgetRef ref) async {
    try {
      final notifier = ref.read(singboxProxyRuntimeRepositoryProvider.notifier);
      if (isRunning) {
        await notifier.stopProfiles([profile.id]);
        ref
            .read(proxyLatencyResultsProvider.notifier)
            .clear(SingboxProxyConnectionId(profile.id));
      } else {
        await notifier.startProfile(profile.id);
      }
    } catch (error, stackTrace) {
      logger.e(
        'Failed to toggle singbox proxy run state for ${profile.id}',
        error: error,
        stackTrace: stackTrace,
      );
      if (context.mounted) {
        final l10n = AppLocalizations.of(context);
        showErrorMessage(
          context,
          describeProxyFailure(
            l10n,
            error,
            framed: isRunning
                ? l10n.proxy_stopProxyFailed
                : l10n.proxy_startProxyFailed,
          ),
        );
      }
    }
  }

  Future<void> _onAction(
    BuildContext context,
    WidgetRef ref,
    ProfileAction action,
  ) async {
    switch (action) {
      case ProfileAction.edit:
        await _handleEdit(context);
      case ProfileAction.testLatency:
        await _handleTestLatency(ref);
      case ProfileAction.share:
        await _handleShare(context, ref);
      case ProfileAction.delete:
        await _handleDelete(context, ref);
    }
  }

  Future<void> _handleEdit(BuildContext context) {
    return SingboxProxyProfileEditorRoute(profileId: profile.id).push(context);
  }

  Future<void> _handleTestLatency(WidgetRef ref) {
    return ref.read(proxyLatencyResultsProvider.notifier).test(profile.id);
  }

  Future<void> _handleShare(BuildContext context, WidgetRef ref) async {
    final secret = await ref
        .read(singboxProxyCredentialsRepositoryProvider.notifier)
        .readSecretJson(profile.id);
    final shareUri = encodeProxyShareUri(
      ProxyShareEnvelope(
        name: profile.name,
        type: profile.type,
        configJson: profile.configJson,
        secretJson: secret,
        dnsOverrideJson: profile.dnsOverrideJson,
      ),
    );
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      anchorPoint: preferredAnchorPoint(MediaQuery.of(context)),
      builder: (context) =>
          ShareProfileDialog(profileName: profile.name, shareUri: shareUri),
    );
  }

  Future<void> _handleDelete(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      anchorPoint: preferredAnchorPoint(MediaQuery.of(context)),
      builder: (context) => AlertDialog(
        title: Text(l10n.proxy_deleteProfileTitle),
        content: Text(
          isRunning
              ? l10n.proxy_deleteProfileConfirmRunning(profile.name)
              : l10n.proxy_deleteProfileConfirm(profile.name),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.common_cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              isRunning ? l10n.proxy_actionStopAndDelete : l10n.common_delete,
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    onDeletingChanged(profile.id, true);
    try {
      ref.read(singboxStartRetriesProvider.notifier).cancel([profile.id]);
      await ref
          .read(singboxProxyRuntimeRepositoryProvider.notifier)
          .deleteProfile(profile.id);
      ref
          .read(proxyLatencyResultsProvider.notifier)
          .clear(SingboxProxyConnectionId(profile.id));
    } catch (error, stackTrace) {
      logger.e(
        'Failed to delete singbox proxy profile ${profile.id}',
        error: error,
        stackTrace: stackTrace,
      );
      if (context.mounted) {
        final l10n = AppLocalizations.of(context);
        showErrorMessage(
          context,
          describeProxyFailure(
            l10n,
            error,
            framed: l10n.proxy_deleteProfileFailed,
          ),
        );
      }
    } finally {
      if (context.mounted) onDeletingChanged(profile.id, false);
    }
  }
}
