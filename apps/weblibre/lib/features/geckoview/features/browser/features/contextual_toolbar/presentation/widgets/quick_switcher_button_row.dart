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
import 'package:weblibre/features/geckoview/features/browser/features/contextual_toolbar/presentation/widgets/contextual_toolbar.dart';
import 'package:weblibre/features/geckoview/features/browser/features/contextual_toolbar/presentation/widgets/resolved_toolbar_button.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';

/// The switcher bar's cross-axis extent (height when horizontal, width on the
/// side rail). Mirrors `BrowserTabBar.quickTabSwitcherHeight`; kept as a local
/// const to avoid a circular import with the bar widget that hosts this row.
const double _switcherExtent = 48.0;

/// Trailing fixed button cluster for the quick tab switcher bar. Reuses the
/// contextual toolbar's button registry and resolution logic against the
/// independently-persisted [ToolbarConfigLocation.quickSwitcher] configuration.
///
/// Pins to the trailing end of the bar while the tab chips keep the remaining
/// scrollable space. Each button is scaled to fit the bar's cross-axis extent
/// (reused [ToolbarButton]s are taller than the 48px bar), and the cluster
/// scrolls along the bar axis so enabling many buttons can never overflow — the
/// hosting bar additionally caps how much room the cluster may claim. Renders
/// nothing when no buttons are enabled.
class QuickSwitcherButtonRow extends HookConsumerWidget {
  const QuickSwitcherButtonRow({
    super.key,
    required this.selectedTabId,
    required this.displayedSheet,
    this.axis = Axis.horizontal,
    this.wrap = false,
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

  /// Layout direction of the switcher bar; vertical for the side rail.
  final Axis axis;

  /// Lays the buttons out in wrapping rows instead of a scrolling strip, for
  /// a side panel wide enough to show them all.
  final bool wrap;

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
        ToolbarConfigLocation.quickSwitcher,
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
      location: ToolbarConfigLocation.quickSwitcher,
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

    if (resolvedButtons.isEmpty) {
      return const SizedBox.shrink();
    }

    final isVertical = axis == Axis.vertical;

    final buttons = resolvedButtons.map((button) {
      final built = buildResolvedToolbarButton(
        scope,
        context,
        ref,
        button,
        configById,
      );
      return wrapButton?.call(button.buttonId, built) ?? built;
    }).toList();

    if (wrap) {
      return Wrap(
        children: [
          for (final button in buttons)
            SizedBox.square(
              dimension: _switcherExtent,
              child: FittedBox(fit: BoxFit.scaleDown, child: button),
            ),
        ],
      );
    }

    // Bound each button to the bar's cross-axis extent and scale down (never
    // clip) so a taller [ToolbarButton] can't overflow the switcher bar.
    final fittedButtons = [
      for (final button in buttons)
        SizedBox(
          height: isVertical ? null : _switcherExtent,
          width: isVertical ? _switcherExtent : null,
          child: FittedBox(fit: BoxFit.scaleDown, child: button),
        ),
    ];

    // Scroll along the bar axis: the host caps the cluster's main-axis extent,
    // and anything beyond that scrolls instead of stealing the chips' space.
    return SizedBox(
      height: isVertical ? null : _switcherExtent,
      width: isVertical ? _switcherExtent : null,
      child: SingleChildScrollView(
        scrollDirection: axis,
        child: isVertical
            ? Column(mainAxisSize: MainAxisSize.min, children: fittedButtons)
            : Row(mainAxisSize: MainAxisSize.min, children: fittedButtons),
      ),
    );
  }
}
