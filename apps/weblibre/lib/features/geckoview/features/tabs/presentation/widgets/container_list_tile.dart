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
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/presentation/widgets/container_title.dart';
import 'package:weblibre/features/geckoview/features/tabs/utils/container_colors.dart';
import 'package:weblibre/features/geckoview/features/tabs/utils/container_icons.dart';

class ContainerListTile extends HookWidget {
  final ContainerData container;
  final GestureTapCallback? onTap;
  final bool isSelected;

  const ContainerListTile(
    this.container, {
    required this.onTap,
    required this.isSelected,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final palette = ContainerColors.palette(
      context,
      container.color,
      useCustomColor: container.metadata.useCustomColor,
    );

    return ListTileTheme(
      selectedColor: palette.onContainerColor,
      selectedTileColor: palette.containerColor,
      child: ListTile(
        selected: isSelected,
        leading: CircleAvatar(
          backgroundColor: palette.avatarBackgroundColor,
          foregroundColor: palette.avatarForegroundColor,
          child: Icon(resolveContainerIcon(container.metadata.iconData)),
        ),
        title: ContainerTitle(container: container),
        onTap: onTap,
      ),
    );
  }
}
