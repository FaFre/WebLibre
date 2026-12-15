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
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/domain/feature_policy/feature_policy.dart';
import 'package:weblibre/features/geckoview/features/contextmenu/extensions/hit_result.dart';
import 'package:weblibre/features/geckoview/features/split_view/presentation/utils/split_view_actions.dart';
import 'package:weblibre/features/geckoview/features/tabs/presentation/utils/container_actions.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

/// "Open in split view": the link opens in a new tab shown next to the page
/// it was long-pressed in. That page keeps focus, as with "Open in new tab".
class OpenInSplitView extends ConsumerWidget {
  final HitResult hitResult;

  /// The tab the long press happened in.
  final String sourceTabId;

  const OpenInSplitView({
    super.key,
    required this.hitResult,
    required this.sourceTabId,
  });

  static bool isSupported(HitResult hitResult) => hitResult.isHttpLink();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final shown = ref.watch(
      generalSettingsWithDefaultsProvider.select(
        (settings) => settings.isFeatureShown(FeatureId.tabsSplitView),
      ),
    );
    if (!shown) return const SizedBox.shrink();

    return ListTile(
      leading: const Icon(MdiIcons.viewSplitVertical),
      title: Text(l10n.contextmenu_openInSplitView),
      onTap: () async {
        final url = hitResult.tryGetLink();
        if (url == null) return;
        final onError = splitErrorReporter(context);
        // Started before the dialog closes, while its ref is still usable;
        // the work itself does not depend on the dialog. A container being
        // deleted refuses the new tab. A freeze does not: the tab takes its
        // source's mode and storage, which the source's container holds, and
        // a regular one goes into its site's container, which holds a regular
        // tab while frozen. Only a gate that could not read the registry
        // refuses it as frozen, which restricts every container; asked again
        // after a Resume, this ref is gone by then, and nothing opens.
        final opening = openUnlessContainerRefuses(
          context,
          ref.read,
          () => openLinkInSplitView(
            ref,
            sourceTabId: sourceTabId,
            url: url,
            onError: onError,
          ),
        );
        context.pop();
        await opening;
      },
    );
  }
}
