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
import 'package:weblibre/features/geckoview/features/split_view/domain/providers/split_view.dart';
import 'package:weblibre/features/geckoview/features/split_view/domain/services/split_presentation.dart';
import 'package:weblibre/features/geckoview/features/split_view/presentation/utils/split_presentation_l10n.dart';
import 'package:weblibre/presentation/widgets/tab_badge_frame.dart';

/// The split glyph on a tab that belongs to the shown split pair (tab tray,
/// quick switcher): a window with this tab's half filled, so the two tabs of a
/// pair can be told apart. Takes no space for any other tab.
class SplitMemberMark extends ConsumerWidget {
  final String tabId;
  final double size;
  final EdgeInsetsGeometry padding;
  final bool withBackground;

  const SplitMemberMark({
    required this.tabId,
    this.size = 14,
    this.padding = EdgeInsets.zero,
    this.withBackground = false,
    super.key,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final position = ref.watch(splitMemberPositionProvider(tabId));
    if (position == null) return const SizedBox.shrink();

    final colorScheme = Theme.of(context).colorScheme;
    final icon = Icon(
      switch (position) {
        SplitPanePosition.left => MdiIcons.dockLeft,
        SplitPanePosition.right => MdiIcons.dockRight,
        SplitPanePosition.top => MdiIcons.dockTop,
        SplitPanePosition.bottom => MdiIcons.dockBottom,
      },
      size: size,
      color: colorScheme.primary,
      semanticLabel: position.memberMarkLabel(context),
    );

    return TabBadgeFrame(
      padding: padding,
      withBackground: withBackground,
      child: icon,
    );
  }
}
