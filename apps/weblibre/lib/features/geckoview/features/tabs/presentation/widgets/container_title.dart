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
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nullability/nullability.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/container_filter.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/gecko_inference.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

class ContainerTitle extends StatelessWidget {
  final ContainerData container;

  const ContainerTitle({super.key, required this.container});

  @override
  Widget build(BuildContext context) {
    if (container.name.isNotEmpty) {
      return Text(
        container.name!,
        overflow: TextOverflow.ellipsis,
        maxLines: 1,
      );
    }

    // Predicting a topic runs the on-device model: only for unnamed
    // containers.
    return _UnnamedContainerTitle(container: container);
  }
}

class _UnnamedContainerTitle extends ConsumerWidget {
  final ContainerData container;

  const _UnnamedContainerTitle({required this.container});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final topicAsync = ref.watch(containerTopicProvider(container.id));
    final containerHasTabs = ref.watch(
      containerTabCountProvider(
        // ignore: provider_parameters
        ContainerFilterById(containerId: container.id),
      ).select((value) => (value.value ?? 0) > 0),
    );

    return topicAsync.when(
      skipLoadingOnReload: true,
      data: (data) =>
          data.mapNotNull(
            (name) => Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: name),
                  const WidgetSpan(child: SizedBox(width: 4)),
                  const WidgetSpan(child: Icon(MdiIcons.creation, size: 16)),
                ],
              ),
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
            ),
          ) ??
          Text(
            containerHasTabs
                ? l10n.tabs_untitledContainer
                : l10n.tabs_emptyContainerLabel,
            style: const TextStyle(fontStyle: FontStyle.italic),
          ),
      error: (error, stackTrace) {
        logger.e(
          'Could not determine container name ${container.id}',
          error: error,
          stackTrace: stackTrace,
        );

        return Text(l10n.tabs_untitledContainer);
      },
      loading: () => Skeletonizer(
        child: Text(topicAsync.value ?? l10n.tabs_untitledContainer),
      ),
    );
  }
}
