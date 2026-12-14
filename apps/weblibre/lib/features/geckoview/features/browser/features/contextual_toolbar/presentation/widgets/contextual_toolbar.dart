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

import 'package:fast_equatable/fast_equatable.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_detail_state.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_state.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/entities/sheet.dart';
import 'package:weblibre/features/geckoview/features/browser/features/contextual_toolbar/data/providers/toolbar_button_configs.dart';
import 'package:weblibre/features/geckoview/features/browser/features/contextual_toolbar/domain/entities/toolbar_button_spec.dart';
import 'package:weblibre/features/geckoview/features/browser/features/contextual_toolbar/domain/entities/toolbar_config_location.dart';
import 'package:weblibre/features/geckoview/features/browser/features/contextual_toolbar/domain/services/toolbar_button_resolution.dart';
import 'package:weblibre/features/geckoview/features/browser/features/contextual_toolbar/presentation/models/contextual_toolbar_scope.dart';
import 'package:weblibre/features/geckoview/features/browser/features/contextual_toolbar/presentation/toolbar_button_registry.dart';
import 'package:weblibre/features/geckoview/features/browser/features/contextual_toolbar/presentation/widgets/resolved_toolbar_button.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';

/// Wraps one toolbar button; see [ContextualToolbar.wrapButton].
typedef ToolbarButtonWrapper = Widget Function(String buttonId, Widget button);

class ContextualToolbar extends HookConsumerWidget {
  const ContextualToolbar({
    super.key,
    required this.selectedTabId,
    required this.displayedSheet,
    this.axis = Axis.horizontal,
    this.wrap = false,
    this.showConfiguredButtons = true,
    this.trailing = const [],
    this.isPreview = false,
    this.previewTab,
    this.wrapButton,
  });

  /// Draws the buttons as previews that act on nothing, for the Toolbar &
  /// Layout preview. [selectedTabId] is then null.
  final bool isPreview;

  /// With [isPreview], the sample tab the buttons resolve against.
  final ToolbarPreviewTab? previewTab;

  /// Wraps each button, by the id of the button actually shown (a fallback's,
  /// when the configured one is unavailable). The preview marks the buttons
  /// that are parts of its own with it.
  final ToolbarButtonWrapper? wrapButton;

  final String? selectedTabId;
  final Sheet? displayedSheet;

  /// Layout direction, forwarded to [ContextualToolbarView]. Vertical for the
  /// side rail.
  final Axis axis;

  /// Forwarded to [ContextualToolbarView.wrap].
  final bool wrap;

  /// Whether the user's configured contextual buttons are included. Off when
  /// only [trailing] should show, for a wide side panel whose contextual bar
  /// is disabled but which still lays the main toolbar actions out here.
  final bool showConfiguredButtons;

  /// Forwarded to [ContextualToolbarView.trailing].
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final previewTab = isPreview ? this.previewTab : null;
    // A preview brings its own sample tab; the live one is only followed
    // without it.
    final liveTabId = previewTab == null ? selectedTabId : null;
    final liveTabState = ref.watch(tabStateProvider(liveTabId));
    final liveHistoryState = ref.watch(tabHistoryStateProvider(liveTabId));
    final livePageAsleep = ref.watch(isTabAsleepProvider(liveTabId));
    final tabState = previewTab?.tabState ?? liveTabState;
    final historyState = previewTab?.historyState ?? liveHistoryState;
    final configs = ref.watch(
      toolbarButtonConfigsShownBy(
        ToolbarConfigLocation.contextual,
        isPreview: isPreview,
      ),
    );
    final hiddenButtonIds = ref
        .watch(
          generalSettingsShownBy(
            isPreview: isPreview,
          ).select((s) => EquatableValue(hiddenToolbarButtonIds(s))),
        )
        .value;

    final scope = ContextualToolbarScope(
      selectedTabId: previewTab?.id ?? selectedTabId,
      displayedSheet: displayedSheet,
      tabState: tabState,
      historyState: historyState,
      isPreview: isPreview,
      pageAsleep: livePageAsleep,
    );

    // Resolved on every build, not memoized: isPrimaryAvailable watches
    // providers (a hidden feature's button falls back), and a watch inside a
    // memoized callback subscribes once and then lapses.
    final resolvedButtons = resolveVisibleContextualToolbarButtons(
      configs: configs.value,
      knownButtonIds: knownToolbarButtonIds,
      isPrimaryAvailable: (buttonId) {
        final def = toolbarButtonRegistryById[buttonId];
        return def?.isPrimaryAvailable?.call(scope, ref) ?? true;
      },
      isHidden: hiddenButtonIds.contains,
    );
    final configById = useMemoized(
      () => {for (final config in configs.value) config.buttonId: config},
      [configs],
    );

    final buttons = showConfiguredButtons
        ? resolvedButtons.map((button) {
            final built = buildResolvedToolbarButton(
              scope,
              context,
              ref,
              button,
              configById,
            );
            return wrapButton?.call(button.buttonId, built) ?? built;
          }).toList()
        : <Widget>[];

    return ContextualToolbarView(
      buttons: buttons,
      axis: axis,
      wrap: wrap,
      trailing: trailing,
    );
  }
}

class ContextualToolbarView extends StatelessWidget {
  const ContextualToolbarView({
    super.key,
    required this.buttons,
    this.axis = Axis.horizontal,
    this.wrap = false,
    this.trailing = const [],
  });

  final List<Widget> buttons;

  /// Layout direction of the contextual button strip. Horizontal for the
  /// top/bottom tab bar, vertical for the side rail.
  final Axis axis;

  /// Lays every button out in rows that wrap, ignoring [axis].
  ///
  /// For a side panel wide enough for several buttons per row: a single column
  /// would spend a row of height on each, and a scrolling row would hide some
  /// of the buttons the user configured.
  final bool wrap;

  /// Buttons placed after [buttons] in the same wrap. Only used with [wrap].
  final List<Widget> trailing;

  static const _minButtonWidth = 48.0;

  @override
  Widget build(BuildContext context) {
    if (wrap) {
      final children = [...buttons, ...trailing];
      if (children.isEmpty) return const SizedBox.shrink();

      return Wrap(
        // Spread across the panel rather than packed to one side. Each row is
        // spaced on its own, so a short last row spreads out too; a zero-width
        // child would still take a share of the gaps, so callers leave out
        // buttons that render nothing.
        alignment: WrapAlignment.spaceEvenly,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          // A Wrap offers each child the whole row, and some buttons (the
          // tab-count box) centre themselves in whatever width they get,
          // claiming a row of their own. Free the width so each shrink-wraps,
          // as the narrow rail's column does.
          for (final child in children)
            UnconstrainedBox(constrainedAxis: Axis.vertical, child: child),
        ],
      );
    }

    if (buttons.isEmpty) return const SizedBox.shrink();

    if (axis == Axis.vertical) {
      return LayoutBuilder(
        builder: (context, constraints) {
          // spaceEvenly needs a bounded height; in the rail the contextual
          // strip usually sits in an intrinsic (unbounded) slot, so fall back
          // to a min-sized fixed-height column there.
          final fitsEvenly =
              constraints.maxHeight.isFinite &&
              constraints.maxHeight >= _minButtonWidth * buttons.length;

          if (fitsEvenly) {
            return Column(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: buttons,
            );
          }

          // Let buttons size to their natural height instead of clamping them
          // into fixed _minButtonWidth-tall slots: some buttons (e.g. the
          // tab-count box, which carries its own ToolbarButton padding) are
          // taller than that, and a short SizedBox + Center would clip them.
          //
          // UnconstrainedBox frees the horizontal axis so each button
          // shrink-wraps its content instead of stretching to the rail width
          // (the tab-count box's inner Center would otherwise fill it); the
          // Column then centers each on the cross axis.
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final button in buttons)
                UnconstrainedBox(constrainedAxis: Axis.vertical, child: button),
            ],
          );
        },
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final fitsEvenly =
            constraints.maxWidth >= _minButtonWidth * buttons.length;

        if (fitsEvenly) {
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: buttons,
          );
        }

        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: buttons
                .map(
                  (button) => SizedBox(
                    width: _minButtonWidth,
                    child: Center(child: button),
                  ),
                )
                .toList(),
          ),
        );
      },
    );
  }
}
