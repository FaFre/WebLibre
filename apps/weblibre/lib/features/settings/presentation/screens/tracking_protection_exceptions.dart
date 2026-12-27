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

import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/repositories/tracking_protection.dart';
import 'package:weblibre/features/settings/presentation/dialogs/delete_all_exceptions_dialog.dart';
import 'package:weblibre/features/settings/presentation/widgets/settings_detail.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/widgets/app_menu.dart';
import 'package:weblibre/presentation/widgets/uri_breadcrumb.dart';
import 'package:weblibre/presentation/widgets/url_icon.dart';
import 'package:weblibre/utils/ui_helper.dart';

/// Screen to view and manage tracking protection exceptions
///
/// Shows list of all sites where ETP is disabled, with options
/// to remove individual exceptions or remove all exceptions.
class TrackingProtectionExceptionsScreen extends HookConsumerWidget {
  const TrackingProtectionExceptionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final exceptionsAsync = ref.watch(trackingProtectionRepositoryProvider);
    final search = useSettingsSearch();

    return SettingsCustomScrollScaffold(
      title: l10n.settings_trackingProtectionExceptionsTitle,
      searchController: search.controller,
      searchHintText: l10n.settings_trackingProtectionExceptionsSearchHint,
      actions: [
        exceptionsAsync.maybeWhen(
          data: (exceptions) => exceptions.isNotEmpty
              ? AppMenuAnchor(
                  builder: (context, controller, child) => IconButton(
                    icon: const Icon(Icons.more_vert),
                    onPressed: () {
                      if (controller.isOpen) {
                        controller.close();
                      } else {
                        controller.open();
                      }
                    },
                  ),
                  menuChildren: [
                    MenuItemButton(
                      leadingIcon: const Icon(Icons.delete_sweep),
                      onPressed: () => _showDeleteAllDialog(context, ref),
                      child: Text(
                        l10n.settings_trackingProtectionExceptionsDeleteAll,
                      ),
                    ),
                  ],
                )
              : const SizedBox.shrink(),
          orElse: () => const SizedBox.shrink(),
        ),
      ],
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 20),
          sliver: SliverToBoxAdapter(
            child: exceptionsAsync.when(
              data: (exceptions) {
                final filteredExceptions = exceptions.where((exception) {
                  if (search.normalizedQuery.isEmpty) return true;
                  return exception.url.toLowerCase().contains(
                    search.normalizedQuery,
                  );
                }).toList();

                if (exceptions.isEmpty) {
                  return const _EmptyState();
                }

                if (filteredExceptions.isEmpty) {
                  return SettingsSectionList(
                    sections: const [],
                    query: search.rawQuery,
                  );
                }

                return SettingsSectionList(
                  sections: [
                    SettingsSectionDefinition(
                      title: l10n
                          .settings_trackingProtectionExceptionsSectionTitle,
                      entries: [
                        for (final exception in filteredExceptions)
                          SettingsEntryDefinition(
                            title: exception.url,
                            subtitle: l10n
                                .settings_trackingProtectionExceptionsEntrySubtitle,
                            child: _ExceptionTile(
                              exception: exception,
                              onDelete: () =>
                                  _deleteException(context, ref, exception),
                            ),
                          ),
                      ],
                    ),
                  ],
                  query: search.rawQuery,
                );
              },
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, stack) => _ErrorState(error: error.toString()),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _showDeleteAllDialog(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDeleteAllExceptionsDialog(context);

    if (confirmed == true) {
      try {
        await ref
            .read(trackingProtectionRepositoryProvider.notifier)
            .removeAllExceptions();
      } catch (e, s) {
        logger.e(
          'Failed to delete tracking protection exceptions',
          error: e,
          stackTrace: s,
        );
        if (context.mounted) {
          showErrorMessage(
            context,
            AppLocalizations.of(
              context,
            ).settings_trackingProtectionExceptionsDeleteAllFailed('$e'),
          );
        }
      }
    }
  }

  Future<void> _deleteException(
    BuildContext context,
    WidgetRef ref,
    TrackingProtectionException exception,
  ) async {
    try {
      await ref
          .read(trackingProtectionRepositoryProvider.notifier)
          .removeExceptionByUrl(exception.url);
    } catch (e, s) {
      logger.e(
        'Failed to remove tracking protection exception',
        error: e,
        stackTrace: s,
      );
      if (context.mounted) {
        showErrorMessage(
          context,
          AppLocalizations.of(
            context,
          ).settings_trackingProtectionExceptionsRemoveFailed('$e'),
        );
      }
    }
  }
}

class _ExceptionTile extends StatelessWidget {
  final TrackingProtectionException exception;
  final VoidCallback onDelete;

  const _ExceptionTile({required this.exception, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final uri = Uri.tryParse(exception.url);

    return ListTile(
      leading: uri != null
          ? UrlIcon([uri], iconSize: 24)
          : const Icon(MdiIcons.shieldOutline),
      title: UrlStringBreadcrumb(url: exception.url, showHttpScheme: false),
      trailing: IconButton(
        icon: const Icon(Icons.close),
        onPressed: onDelete,
        tooltip: l10n.settings_trackingProtectionExceptionsRemoveTooltip,
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.shield_outlined,
            size: 64,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 16),
          Text(
            l10n.settings_trackingProtectionExceptionsEmptyTitle,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(
            l10n.settings_trackingProtectionExceptionsEmptySubtitle,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  final String error;

  const _ErrorState({required this.error});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.error_outline, size: 64),
          const SizedBox(height: 16),
          Text(
            l10n.settings_trackingProtectionExceptionsErrorTitle,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(
            error,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.error,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
