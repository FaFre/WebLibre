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
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/design/display_features.dart';
import 'package:weblibre/domain/feature_policy/feature_policy.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_state.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/isolation_context.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/widgets/sheet_snack_bar_host.dart';
import 'package:weblibre/presentation/widgets/uri_breadcrumb.dart';
import 'package:weblibre/presentation/widgets/url_icon.dart';

/// The type of home screen shortcut the user chose.
enum ShortcutInstallType { shortcut, app }

/// The storage the user chose for the shortcut, which its context id alone
/// does not say: an inherited isolated context and a new one look alike.
enum ShortcutStorage {
  /// The default storage, no context id.
  browserDefault,

  /// The source tab's container's storage.
  container,

  /// The source tab's isolated context, shared with its group's tabs.
  inheritIsolated,

  /// A fresh isolated context no tab has used.
  newIsolated,
}

/// Result of the shortcut choice sheet (basic vs app + config).
class ShortcutInstallConfig {
  final ShortcutInstallType type;
  final String name;
  final String? contextId;
  final ShortcutStorage storage;

  const ShortcutInstallConfig({
    required this.type,
    required this.name,
    required this.contextId,
    required this.storage,
  });
}

/// Shows a bottom sheet to confirm adding a site with a valid manifest, with
/// an editable name and a storage (contextId) selection.
///
/// A manifest makes "Install as App" the expected choice, but it does not rule
/// out a plain shortcut: a site being installable is no reason to withhold the
/// option of just pinning it as a normal tab, so both rows are offered.
///
/// [tabId] is the tab being installed. Its container or isolated context is
/// what the storage choice starts from, so the installed page opens with the
/// cookies and logins it has in that tab.
Future<ShortcutInstallConfig?> showPwaInstallBottomSheet(
  BuildContext context, {
  required String? tabId,
  required String defaultName,
  required Uri url,
}) {
  return showAppBottomSheet<ShortcutInstallConfig>(
    context: context,
    anchorPoint: preferredAnchorPoint(MediaQuery.of(context)),
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (context) => Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: _InstallConfigSheet(
        tabId: tabId,
        defaultName: defaultName,
        url: url,
        showAppOption: true,
        showShortcutOption: true,
      ),
    ),
  );
}

/// Shows a bottom sheet for non-manifest sites offering a choice between
/// "Add Shortcut" (opens in browser) and "Install as App" (standalone mode).
///
/// [showAppOption] controls whether the "Install as App" option is visible
/// (requires the allowNonManifestPwaInstall setting to be enabled).
Future<ShortcutInstallConfig?> showShortcutChoiceBottomSheet(
  BuildContext context, {
  required String? tabId,
  required String defaultName,
  required Uri url,
  required bool showAppOption,
}) {
  return showAppBottomSheet<ShortcutInstallConfig>(
    context: context,
    anchorPoint: preferredAnchorPoint(MediaQuery.of(context)),
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (context) => Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: _InstallConfigSheet(
        tabId: tabId,
        defaultName: defaultName,
        url: url,
        showAppOption: showAppOption,
        showShortcutOption: true,
      ),
    ),
  );
}

/// Internal storage options backing the radio selector.
sealed class _StorageOption {
  const _StorageOption();
  String? get contextId;
  ShortcutStorage get kind;
}

class _StorageDefault extends _StorageOption {
  const _StorageDefault();
  @override
  String? get contextId => null;
  @override
  ShortcutStorage get kind => ShortcutStorage.browserDefault;
}

class _StorageContainer extends _StorageOption {
  final String label;
  @override
  final String contextId;
  const _StorageContainer({required this.label, required this.contextId});
  @override
  ShortcutStorage get kind => ShortcutStorage.container;
}

class _StorageInheritIsolated extends _StorageOption {
  @override
  final String contextId;
  const _StorageInheritIsolated(this.contextId);
  @override
  ShortcutStorage get kind => ShortcutStorage.inheritIsolated;
}

class _StorageNewIsolated extends _StorageOption {
  @override
  final String contextId;
  _StorageNewIsolated() : contextId = newIsolatedContextId();
  @override
  ShortcutStorage get kind => ShortcutStorage.newIsolated;
}

class _InstallConfigSheet extends HookConsumerWidget {
  /// The tab being installed. Not necessarily the selected one: a gesture on a
  /// tab card installs that card's page.
  final String? tabId;
  final String defaultName;
  final Uri url;
  final bool showAppOption;
  final bool showShortcutOption;

  const _InstallConfigSheet({
    required this.tabId,
    required this.defaultName,
    required this.url,
    required this.showAppOption,
    required this.showShortcutOption,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final nameController = useTextEditingController(text: defaultName);

    // Without the picker (`webapps.storage_picker`, hidden with
    // `switch.webapp_storage`) the app keeps the source tab's storage, and the
    // sheet says plainly which one that is.
    final storagePickerShown = ref.watch(
      generalSettingsWithDefaultsProvider.select(
        (s) => s.isFeatureShown(FeatureId.webappsStoragePicker),
      ),
    );

    // Both come from the tab being installed — not the selected tab, and not
    // the container picked in the tab bar, which the tab need not belong to.
    final tabContextId = ref.watch(
      tabStateProvider(tabId).select((state) => state?.contextId),
    );
    final containerData = ref
        .watch(watchTabContainerDataProvider(tabId))
        .asData
        ?.value;

    final options = useMemoized<List<_StorageOption>>(
      () {
        final list = <_StorageOption>[const _StorageDefault()];

        // If the tab is in an isolated context, offer to inherit it.
        if (isIsolatedContextId(tabContextId)) {
          list.add(_StorageInheritIsolated(tabContextId!));
        }

        // If the tab is in a regular (non-isolated) container, offer it.
        final containerContextId = containerData?.metadata.contextualIdentity;
        if (containerData != null &&
            containerContextId != null &&
            !isIsolatedContextId(containerContextId)) {
          list.add(
            _StorageContainer(
              label: containerData.name ?? l10n.pwa_defaultContainerLabel,
              contextId: containerContextId,
            ),
          );
        }

        list.add(_StorageNewIsolated());
        return list;
      },
      [
        tabContextId,
        containerData?.id,
        containerData?.metadata.contextualIdentity,
      ],
    );

    // Pick sensible default selection based on current context.
    final defaultIndex = useMemoized(() {
      for (var i = 0; i < options.length; i++) {
        final o = options[i];
        if (o is _StorageInheritIsolated) return i;
        if (o is _StorageContainer) return i;
      }
      return 0;
    }, [options]);

    final selectedIndex = useState(defaultIndex);
    final userTouched = useRef(false);

    // When options resolve async (e.g. selected container stream arrives
    // after first build), re-sync the radio to the computed default — unless
    // the user has already made a choice.
    useEffect(() {
      if (!userTouched.value) {
        selectedIndex.value = defaultIndex;
      }
      return null;
    }, [defaultIndex]);

    void submit(ShortcutInstallType type) {
      final name = nameController.text.trim();
      Navigator.of(context).pop(
        ShortcutInstallConfig(
          type: type,
          name: name.isEmpty ? defaultName : name,
          contextId: options[selectedIndex.value].contextId,
          storage: options[selectedIndex.value].kind,
        ),
      );
    }

    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHighest,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(16),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.pwa_addToHomeScreenTitle,
                    style: textTheme.titleMedium,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      // The tab's own site, which may be private: never
                      // looked up (#739).
                      RepaintBoundary(
                        child: UrlIcon([url], iconSize: 32, cacheOnly: true),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: UriBreadcrumb(
                          uri: url,
                          style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: TextField(
                controller: nameController,
                decoration: InputDecoration(
                  labelText: l10n.pwa_nameFieldLabel,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                textInputAction: TextInputAction.done,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text(
                l10n.pwa_storageLabel,
                style: textTheme.labelLarge?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            if (storagePickerShown)
              RadioGroup<int>(
                groupValue: selectedIndex.value,
                onChanged: (v) {
                  if (v != null) {
                    userTouched.value = true;
                    selectedIndex.value = v;
                  }
                },
                child: Column(
                  children: [
                    for (var i = 0; i < options.length; i++)
                      _StorageTile(option: options[i], value: i),
                  ],
                ),
              )
            else
              _StorageSummary(option: options[selectedIndex.value]),
            const SizedBox(height: 8),
            const Divider(height: 1),
            if (showAppOption)
              ListTile(
                leading: const Icon(Icons.install_mobile),
                title: Text(l10n.pwa_installAsAppTitle),
                subtitle: Text(l10n.pwa_installAsAppSubtitle),
                onTap: () => submit(ShortcutInstallType.app),
              ),
            if (showShortcutOption)
              ListTile(
                leading: const Icon(Icons.shortcut),
                title: Text(l10n.pwa_addShortcutTitle),
                subtitle: Text(l10n.pwa_addShortcutSubtitle),
                onTap: () => submit(ShortcutInstallType.shortcut),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

(String, String, IconData) _storageOptionTexts(
  BuildContext context,
  _StorageOption option,
) {
  final l10n = AppLocalizations.of(context);
  return switch (option) {
    _StorageDefault() => (
      l10n.pwa_storageDefaultTitle,
      l10n.pwa_storageDefaultSubtitle,
      Icons.public,
    ),
    _StorageContainer(:final label) => (
      l10n.pwa_storageContainerTitle(label),
      l10n.pwa_storageContainerSubtitle,
      Icons.folder_outlined,
    ),
    _StorageInheritIsolated() => (
      l10n.pwa_storageInheritIsolatedTitle,
      l10n.pwa_storageInheritIsolatedSubtitle,
      Icons.link,
    ),
    _StorageNewIsolated() => (
      l10n.pwa_storageNewIsolatedTitle,
      l10n.pwa_storageNewIsolatedSubtitle,
      Icons.shield_outlined,
    ),
  };
}

/// The storage the app will use, when there is no choice to offer.
class _StorageSummary extends StatelessWidget {
  final _StorageOption option;

  const _StorageSummary({required this.option});

  @override
  Widget build(BuildContext context) {
    final (title, subtitle, icon) = _storageOptionTexts(context, option);
    return ListTile(
      dense: true,
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(subtitle),
    );
  }
}

class _StorageTile extends StatelessWidget {
  final _StorageOption option;
  final int value;

  const _StorageTile({required this.option, required this.value});

  @override
  Widget build(BuildContext context) {
    final (title, subtitle, icon) = _storageOptionTexts(context, option);
    return RadioListTile<int>(
      value: value,
      dense: true,
      secondary: Icon(icon),
      title: Text(title),
      subtitle: Text(subtitle),
    );
  }
}
