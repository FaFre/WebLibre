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
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_session.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/entities/permission_type.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/entities/site_permissions.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/repositories/site_permissions.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/utils/permission_type_l10n.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/hooks/on_initialization.dart';

/// Section widget displaying site permissions with toggles
class PermissionsSection extends HookConsumerWidget {
  final String origin;
  final bool isPrivate;

  /// The tab's session context (a container's or an isolated tab's), whose
  /// own decisions the section shows; null for a normal tab.
  final String? contextId;

  const PermissionsSection({
    required this.origin,
    required this.isPrivate,
    required this.contextId,
    super.key,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final permissionsProvider = sitePermissionsRepositoryProvider(
      origin: origin,
      isPrivate: isPrivate,
      contextId: contextId,
    );
    final permissionsAsync = ref.watch(permissionsProvider);

    // The toolbar badge reads the site's permissions when the page loads and
    // keeps them, so an answer to a prompt since then was missing here.
    useOnInitialization(() {
      if (context.mounted) ref.invalidate(permissionsProvider);
    });

    return permissionsAsync.when(
      data: (permissions) => _PermissionsList(
        origin: origin,
        isPrivate: isPrivate,
        contextId: contextId,
        permissions: permissions,
      ),
      loading: () => const Padding(
        padding: EdgeInsets.all(16.0),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (error, stack) => Padding(
        padding: const EdgeInsets.all(16.0),
        child: Text(
          AppLocalizations.of(
            context,
          ).browser_errorLoadingPermissions(error.toString()),
        ),
      ),
    );
  }
}

class _PermissionsList extends HookConsumerWidget {
  final String origin;
  final bool isPrivate;
  final String? contextId;
  final SitePermissions? permissions;

  const _PermissionsList({
    required this.origin,
    required this.isPrivate,
    required this.contextId,
    required this.permissions,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final showAll = useState(false);

    // Memoize the update callback to avoid recreating closures
    Future<void> updatePermission(PermissionUpdater updater) async {
      await ref
          .read(
            sitePermissionsRepositoryProvider(
              origin: origin,
              isPrivate: isPrivate,
              contextId: contextId,
            ).notifier,
          )
          .updatePermission(updater);
      await ref.read(selectedTabSessionProvider).reload();
    }

    // Build permission entries - only recalculates when permissions change
    final allPermissions = useMemoized(
      () => PermissionType.values
          .map(
            (type) => _PermissionEntry(
              icon: type.icon,
              label: type.label(context),
              description: type.description(context),
              status: permissions.getStatus(type),
              onChanged: (status) =>
                  updatePermission((w) => w.withStatus(type, status)),
            ),
          )
          .toList(),
      [permissions, l10n],
    );

    // Filter to only show permissions that have been explicitly set (not noDecision)
    // Only recalculates when allPermissions changes
    final setPermissions = useMemoized(
      () => allPermissions
          .where(
            (p) =>
                p.status != null && p.status != SitePermissionStatus.noDecision,
          )
          .toList(),
      [allPermissions],
    );

    // In a context only the decisions it holds can be changed (Gecko offers
    // no way to create one there), so "Show all" and an autoplay control
    // without both of the context's autoplay decisions are not offered.
    final inContext = contextId != null;
    final permissionsToShow = showAll.value && !inContext
        ? allPermissions
        : setPermissions;
    final hiddenCount = inContext
        ? 0
        : allPermissions.length - setPermissions.length;
    final showAutoplay =
        !inContext ||
        (permissions?.autoplayAudible != null &&
            permissions?.autoplayInaudible != null);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
          child: Row(
            children: [
              Text(
                l10n.browser_permissionsSectionTitle,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
              const Spacer(),
              if (hiddenCount > 0)
                TextButton(
                  onPressed: () => showAll.value = !showAll.value,
                  child: Text(
                    showAll.value ? l10n.common_showLess : l10n.browser_showAll,
                  ),
                ),
            ],
          ),
        ),
        ...permissionsToShow.map(
          (entry) => _PermissionTile(
            icon: entry.icon,
            label: entry.label,
            description: entry.description,
            status: entry.status,
            onChanged: entry.onChanged,
          ),
        ),
        if (permissionsToShow.isEmpty && !showAll.value)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 16.0,
              vertical: 8.0,
            ),
            child: Text(
              l10n.browser_noPermissionsSetForSite,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        const SizedBox(height: 8.0),
        if (showAutoplay)
          _AutoplayTile(
            audibleStatus: permissions?.autoplayAudible,
            inaudibleStatus: permissions?.autoplayInaudible,
            onChanged: (audible, inaudible) => updatePermission(
              (p) => p.copyWith(
                autoplayAudible: audible,
                autoplayInaudible: inaudible,
              ),
            ),
          ),
      ],
    );
  }
}

class _PermissionEntry {
  final IconData icon;
  final String label;
  final String? description;
  final SitePermissionStatus? status;
  final ValueChanged<SitePermissionStatus> onChanged;

  _PermissionEntry({
    required this.icon,
    required this.label,
    required this.description,
    required this.status,
    required this.onChanged,
  });
}

class _PermissionTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? description;
  final SitePermissionStatus? status;
  final ValueChanged<SitePermissionStatus> onChanged;

  const _PermissionTile({
    required this.icon,
    required this.label,
    required this.description,
    required this.status,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final currentStatus = status ?? SitePermissionStatus.noDecision;

    return ListTile(
      leading: Icon(icon),
      title: Text(label),
      subtitle: description == null ? null : Text(description!),
      trailing: DropdownButton<SitePermissionStatus>(
        value: currentStatus,
        underline: const SizedBox(),
        items: [
          DropdownMenuItem(
            value: SitePermissionStatus.noDecision,
            child: Text(l10n.browser_permissionAsk),
          ),
          DropdownMenuItem(
            value: SitePermissionStatus.allowed,
            child: Text(l10n.browser_permissionAllow),
          ),
          DropdownMenuItem(
            value: SitePermissionStatus.blocked,
            child: Text(l10n.browser_permissionBlock),
          ),
        ],
        onChanged: (value) {
          if (value != null) {
            onChanged(value);
          }
        },
      ),
    );
  }
}

class _AutoplayTile extends StatelessWidget {
  final AutoplayStatus? audibleStatus;
  final AutoplayStatus? inaudibleStatus;
  final void Function(AutoplayStatus?, AutoplayStatus?) onChanged;

  const _AutoplayTile({
    required this.audibleStatus,
    required this.inaudibleStatus,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // Determine the combined autoplay setting
    final combinedStatus = _getCombinedStatus();

    return ListTile(
      leading: const Icon(Icons.play_circle),
      title: Text(l10n.browser_autoplayTitle),
      trailing: DropdownButton<_AutoplayCombined>(
        value: combinedStatus,
        underline: const SizedBox(),
        items: [
          DropdownMenuItem(
            value: _AutoplayCombined.allowAll,
            child: Text(l10n.browser_autoplayAllowAll),
          ),
          DropdownMenuItem(
            value: _AutoplayCombined.blockAudible,
            child: Text(l10n.browser_autoplayBlockAudible),
          ),
          DropdownMenuItem(
            value: _AutoplayCombined.blockAll,
            child: Text(l10n.browser_autoplayBlockAll),
          ),
        ],
        onChanged: (value) {
          if (value == null) return;
          switch (value) {
            case _AutoplayCombined.allowAll:
              onChanged(AutoplayStatus.allowed, AutoplayStatus.allowed);
            case _AutoplayCombined.blockAudible:
              onChanged(AutoplayStatus.blocked, AutoplayStatus.allowed);
            case _AutoplayCombined.blockAll:
              onChanged(AutoplayStatus.blocked, AutoplayStatus.blocked);
          }
        },
      ),
    );
  }

  _AutoplayCombined _getCombinedStatus() {
    final audible = audibleStatus ?? AutoplayStatus.blocked;
    final inaudible = inaudibleStatus ?? AutoplayStatus.allowed;

    if (audible == AutoplayStatus.allowed &&
        inaudible == AutoplayStatus.allowed) {
      return _AutoplayCombined.allowAll;
    } else if (audible == AutoplayStatus.blocked &&
        inaudible == AutoplayStatus.allowed) {
      return _AutoplayCombined.blockAudible;
    } else {
      return _AutoplayCombined.blockAll;
    }
  }
}

enum _AutoplayCombined { allowAll, blockAudible, blockAll }
