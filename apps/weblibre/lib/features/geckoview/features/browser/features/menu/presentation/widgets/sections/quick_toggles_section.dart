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
import 'dart:async';

import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/features/browser_actions/data/models/browser_action.dart';
import 'package:weblibre/features/browser_actions/domain/services/browser_action_dispatcher.dart';
import 'package:weblibre/features/geckoview/domain/entities/states/readerable.dart';
import 'package:weblibre/features/geckoview/domain/providers/desktop_mode.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_detail_state.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_state.dart';
import 'package:weblibre/features/geckoview/features/browser/features/menu/domain/entities/menu_layout.dart';
import 'package:weblibre/features/geckoview/features/browser/features/menu/presentation/utils/menu_layout_l10n.dart';
import 'package:weblibre/features/geckoview/features/browser/features/menu/presentation/widgets/menu_card.dart';
import 'package:weblibre/features/geckoview/features/readerview/presentation/controllers/readerable.dart';
import 'package:weblibre/features/geckoview/features/split_view/domain/providers/split_view.dart';
import 'package:weblibre/features/geckoview/features/split_view/presentation/utils/split_view_actions.dart';
import 'package:weblibre/features/gestures/data/models/gesture_settings.dart';
import 'package:weblibre/features/gestures/domain/repositories/gesture_settings.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

/// The segmented Desktop / Reader / Split / Gestures bar at the top of the
/// sheet.
///
/// Only the toggles the user kept are built, and each watches its own state,
/// so a toggle left out of the layout costs nothing: the reader, desktop and
/// gesture state it would otherwise watch is never subscribed to. Renders nothing at all when none of its toggles apply, so the sheet is
/// not left with a gap where the bar would have been.
class QuickTogglesSection extends ConsumerWidget {
  final String selectedTabId;
  final List<MenuItemType> items;

  const QuickTogglesSection({
    super.key,
    required this.selectedTabId,
    required this.items,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Only whether gestures are on decides if their toggle exists; the
    // segment itself watches the rest.
    final gesturesEnabled = ref.watch(
      gestureSettingsWithDefaultsProvider.select((value) => value.enabled),
    );

    // Each segment watches its own state, so a toggle left out of the layout
    // subscribes to nothing.
    final segments = [
      for (final item in items)
        ?switch (item) {
          MenuItemType.desktopMode => _DesktopModeToggle(
            selectedTabId: selectedTabId,
          ),
          MenuItemType.readerMode => const _ReaderModeToggle(),
          MenuItemType.splitView => _SplitViewToggle(
            selectedTabId: selectedTabId,
          ),
          MenuItemType.gestures when gesturesEnabled => const _GesturesToggle(),
          _ => null,
        },
    ];

    if (segments.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: menuSectionSpacing),
      child: _QuickToggleBar(segments: segments),
    );
  }
}

class _DesktopModeToggle extends ConsumerWidget {
  final String selectedTabId;

  const _DesktopModeToggle({required this.selectedTabId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final desktopEnabled = ref.watch(desktopModeProvider(selectedTabId));

    return _QuickToggleSegment(
      toggle: _QuickToggle(
        icon: MdiIcons.monitor,
        label: MenuItemType.desktopMode.label(context),
        active: desktopEnabled,
        onTap: () {
          unawaited(
            ref
                .read(desktopModeProvider(selectedTabId).notifier)
                .enabled(!desktopEnabled),
          );
        },
      ),
    );
  }
}

class _ReaderModeToggle extends ConsumerWidget {
  const _ReaderModeToggle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isReaderLoading = ref.watch(
      readerableScreenControllerProvider.select((value) => value.isLoading),
    );
    // No page to show in reader view until the tab is woken.
    final asleep = ref.watch(isSelectedTabAsleepProvider);
    final readerabilityState = ref.watch(
      selectedTabStateProvider.select(
        (state) => state?.readerableState ?? ReaderableState.$default(),
      ),
    );
    final enableReadability = ref.watch(
      generalSettingsWithDefaultsProvider.select(
        (value) => value.enableReadability,
      ),
    );
    final enforceReadability = ref.watch(
      generalSettingsWithDefaultsProvider.select(
        (value) => value.enforceReadability,
      ),
    );

    final isReaderActive = readerabilityState.active;
    final readerVisible =
        (readerabilityState.readerable &&
            (enableReadability || readerabilityState.active)) ||
        (enforceReadability && enableReadability);

    return _QuickToggleSegment(
      toggle: _QuickToggle(
        icon: (readerVisible && isReaderActive)
            ? MdiIcons.bookOpen
            : MdiIcons.bookOpenOutline,
        label: MenuItemType.readerMode.label(context),
        active: readerVisible && isReaderActive,
        enabled: readerVisible && !isReaderLoading && !asleep,
        onTap: () async {
          await ref
              .read(readerableScreenControllerProvider.notifier)
              .toggleReaderView(!isReaderActive);
        },
      ),
    );
  }
}

/// Split view as a toggle ([toggleSplitView]). On shows this tab beside its
/// last partner, as that split was arranged, or else beside the tab used
/// before it; with no such tab it lets the user pick one. Off ends the split:
/// both tabs stay open. While "Show only this page" hides the other page the
/// toggle reads "Show both" and brings it back, rather than ending a split
/// the user cannot see. A long press opens the split controls, or, without a
/// split, the picker.
class _SplitViewToggle extends ConsumerWidget {
  final String selectedTabId;

  const _SplitViewToggle({required this.selectedTabId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final split = ref.watch(activeSplitPairProvider.select(splitToggleStateOf));

    /// Closes the menu, then lets the user pick the page beside this one.
    void pickPartner() {
      Navigator.pop(context);
      unawaited(
        showSplitPartnerPicker(context, ref.read, sourceTabId: selectedTabId),
      );
    }

    return _QuickToggleSegment(
      toggle: _QuickToggle(
        icon: MdiIcons.viewSplitVertical,
        label: split == SplitToggleState.collapsed
            ? AppLocalizations.of(context).splitView_showBothPages
            : MenuItemType.splitView.label(context),
        // Not highlighted while collapsed: a highlighted toggle reads as one
        // a tap turns off, and this one turns the split back on screen.
        active: split == SplitToggleState.shown,
        onTap: () async {
          final done = await toggleSplitView(
            ref.read,
            tabId: selectedTabId,
            state: split,
            onError: splitErrorReporter(context),
          );
          if (!done && context.mounted) pickPartner();
        },
        // The same actions as the toolbar button's long press.
        onLongPress: () {
          Navigator.pop(context);
          unawaited(
            ref
                .read(browserActionDispatcherProvider.notifier)
                .run(
                  split == SplitToggleState.off
                      ? BrowserAction.splitWithAnotherTab
                      : BrowserAction.showSplitControls,
                  tabId: selectedTabId,
                ),
          );
        },
      ),
    );
  }
}

class _GesturesToggle extends ConsumerWidget {
  const _GesturesToggle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gesturesActive = ref.watch(
      gestureSettingsWithDefaultsProvider.select((value) => value.active),
    );

    return _QuickToggleSegment(
      toggle: _QuickToggle(
        icon: MdiIcons.gestureSwipe,
        label: MenuItemType.gestures.label(context),
        active: gesturesActive,
        onTap: () async {
          await ref
              .read(gestureSettingsRepositoryProvider.notifier)
              .updateSettings((s) => s.copyWith(active: !gesturesActive));
        },
        onLongPress: () {
          Navigator.pop(context);
          unawaited(GestureSettingsRoute().push(context));
        },
      ),
    );
  }
}

/// A single quick toggle's display + behavior, rendered as one segment of a
/// [_QuickToggleBar].
class _QuickToggle {
  final IconData icon;
  final String label;
  final bool active;
  final bool enabled;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const _QuickToggle({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
    this.enabled = true,
    this.onLongPress,
  });
}

/// Connected, equal-width segmented bar (icon over label) for the quick
/// toggles. Segments are split across rows of at most [_maxPerRow] so the bar
/// stays compact and resizes to however many toggles are present.
class _QuickToggleBar extends StatelessWidget {
  final List<Widget> segments;

  static const int _maxPerRow = 4;

  const _QuickToggleBar({required this.segments});

  @override
  Widget build(BuildContext context) {
    final rows = <List<Widget>>[];
    for (var i = 0; i < segments.length; i += _maxPerRow) {
      final end = i + _maxPerRow <= segments.length
          ? i + _maxPerRow
          : segments.length;
      rows.add(segments.sublist(i, end));
    }

    return Column(
      children: [
        for (var r = 0; r < rows.length; r++) ...[
          if (r > 0) const SizedBox(height: 8),
          _buildRow(context, rows[r]),
        ],
      ],
    );
  }

  Widget _buildRow(BuildContext context, List<Widget> items) {
    final colorScheme = Theme.of(context).colorScheme;

    return Material(
      color: colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0)
                VerticalDivider(
                  width: 1,
                  thickness: 1,
                  color: colorScheme.outlineVariant,
                ),
              Expanded(child: items[i]),
            ],
          ],
        ),
      ),
    );
  }
}

class _QuickToggleSegment extends StatelessWidget {
  final _QuickToggle toggle;

  const _QuickToggleSegment({required this.toggle});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    final foregroundColor = !toggle.enabled
        ? colorScheme.onSurface.withValues(alpha: 0.38)
        : toggle.active
        ? colorScheme.onSecondaryContainer
        : colorScheme.onSurfaceVariant;

    return Material(
      color: toggle.active
          ? colorScheme.secondaryContainer
          : Colors.transparent,
      child: InkWell(
        onTap: toggle.enabled ? toggle.onTap : null,
        onLongPress: toggle.enabled ? toggle.onLongPress : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(toggle.icon, color: foregroundColor, size: 22),
              const SizedBox(height: 6),
              // Four toggles leave a phone about 65dp per label, which
              // some languages' labels exceed by a few dp ("Leseansicht"):
              // such a label shrinks a little rather than losing its end.
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  toggle.label,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: foregroundColor,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
