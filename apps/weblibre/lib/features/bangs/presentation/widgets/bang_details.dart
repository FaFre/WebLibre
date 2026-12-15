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
import 'dart:convert';

import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nullability/nullability.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/features/bangs/data/models/bang_data.dart';
import 'package:weblibre/features/bangs/data/models/bang_group.dart';
import 'package:weblibre/features/bangs/domain/providers/bangs.dart';
import 'package:weblibre/features/geckoview/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_mode.dart';
import 'package:weblibre/features/geckoview/features/tabs/presentation/utils/container_actions.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/widgets/url_icon.dart';

class BangDetails extends HookConsumerWidget {
  final BangData bangData;
  final void Function()? onTap;

  const BangDetails(this.bangData, {this.onTap, super.key});

  String? _categoryString(BangData bang) {
    if (bang.category == null) {
      return null;
    } else if (bang.subCategory == null) {
      return bang.category;
    } else {
      return '${bang.category} / ${bang.subCategory}';
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);

    final isPinned = ref.watch(
      generalSettingsWithDefaultsProvider.select(
        (settings) => settings.pinnedBangs.contains(bangData.toKey()),
      ),
    );

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  UrlIcon([bangData.getDefaultUrl()], iconSize: 34.0),
                  const SizedBox(width: 12.0),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          bangData.websiteName.trim(),
                          style: theme.textTheme.titleMedium,
                        ),
                        if (bangData.category != null)
                          Text(
                            _categoryString(bangData)!,
                            style: theme.textTheme.titleSmall,
                          ),
                      ],
                    ),
                  ),
                  if (bangData.group == BangGroup.weblibre)
                    Tooltip(
                      message: l10n.bangs_tooltipOfficialSearch,
                      child: const Icon(
                        MdiIcons.crown,
                        color: Colors.amber,
                        size: 20.0,
                      ),
                    ),
                  if (bangData.group != BangGroup.user)
                    IconButton(
                      tooltip: l10n.bangs_tooltipCustomizeAsOwn,
                      icon: const Icon(MdiIcons.pencilBoxOutline),
                      onPressed: () async {
                        // Seeds a user bang from this one. With user bangs
                        // taking precedence, keeping the same trigger is how
                        // a synced bang gets overridden.
                        await EditUserBangRoute(
                          initialBang: jsonEncode(bangData.toJson()),
                          fork: true,
                        ).push(context);
                      },
                    ),
                  IconButton(
                    tooltip: isPinned
                        ? l10n.bangs_tooltipUnpin
                        : l10n.bangs_tooltipPin,
                    icon: Icon(
                      isPinned ? MdiIcons.pin : MdiIcons.pinOutline,
                      color: isPinned ? theme.colorScheme.primary : null,
                    ),
                    onPressed: () async {
                      await ref
                          .read(pinnedBangsProvider.notifier)
                          .toggle(bangData.toKey());
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8.0),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  FilledButton.tonalIcon(
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () async {
                      final url = Uri.parse(bangData.getDefaultUrl().origin);
                      final tabMode = TabMode.fromTabType(
                        ref
                            .read(generalSettingsWithDefaultsProvider)
                            .effectiveDefaultCreateTabType,
                      );

                      // Read now: opened again after "Resume and open".
                      final tabs = ref.read(tabRepositoryProvider.notifier);
                      final tabId = await openUnlessContainerRefuses(
                        context,
                        ref.read,
                        () => tabs.addTab(
                          url: url,
                          tabMode: tabMode,
                          selectTab: true,
                        ),
                      );

                      if (tabId != null && context.mounted) {
                        const BrowserRoute().go(context);
                      }
                    },
                    label: Text(bangData.domain),
                    icon: const Icon(Icons.open_in_new),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Tooltip(
                      message: l10n.bangs_tooltipTriggers(
                        '${bangData.trigger}${bangData.additionalTriggers.mapNotNull((triggers) => ', ${triggers.map((trigger) => '!$trigger').join(', ')}') ?? ''}',
                      ),
                      child: Text(
                        '!${bangData.trigger}',
                        style: theme.textTheme.titleSmall,
                        textAlign: TextAlign.right,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
