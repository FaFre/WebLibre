// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'tab_view_controllers.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(TabsViewModeController)
final tabsViewModeControllerProvider = TabsViewModeControllerProvider._();

final class TabsViewModeControllerProvider
    extends $NotifierProvider<TabsViewModeController, TabsViewMode> {
  TabsViewModeControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tabsViewModeControllerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tabsViewModeControllerHash();

  @$internal
  @override
  TabsViewModeController create() => TabsViewModeController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(TabsViewMode value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<TabsViewMode>(value),
    );
  }
}

String _$tabsViewModeControllerHash() =>
    r'f1da070a3cd00dbdc75f36120e202fa4f822fd5b';

abstract class _$TabsViewModeController extends $Notifier<TabsViewMode> {
  TabsViewMode build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<TabsViewMode, TabsViewMode>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<TabsViewMode, TabsViewMode>,
              TabsViewMode,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Whether the Tree layout is offered (`tabs.tree_view_mode`, guarded by
/// `switch.tree_tabs`).

@ProviderFor(treeViewModeShown)
final treeViewModeShownProvider = TreeViewModeShownProvider._();

/// Whether the Tree layout is offered (`tabs.tree_view_mode`, guarded by
/// `switch.tree_tabs`).

final class TreeViewModeShownProvider
    extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  /// Whether the Tree layout is offered (`tabs.tree_view_mode`, guarded by
  /// `switch.tree_tabs`).
  TreeViewModeShownProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'treeViewModeShownProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$treeViewModeShownHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return treeViewModeShown(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$treeViewModeShownHash() => r'e9055e52943f0dda21d26deeee459d7b52ab9de7';

/// The layout the tab view draws: the saved [TabsViewModeController] choice,
/// except that a hidden Tree layout is drawn as List. The saved choice is left
/// alone, so Tree comes back when it is shown again (acceptance scenario 18).
/// Tree relationships are recorded either way; Tab Groups read them.

@ProviderFor(effectiveTabsViewMode)
final effectiveTabsViewModeProvider = EffectiveTabsViewModeProvider._();

/// The layout the tab view draws: the saved [TabsViewModeController] choice,
/// except that a hidden Tree layout is drawn as List. The saved choice is left
/// alone, so Tree comes back when it is shown again (acceptance scenario 18).
/// Tree relationships are recorded either way; Tab Groups read them.

final class EffectiveTabsViewModeProvider
    extends $FunctionalProvider<TabsViewMode, TabsViewMode, TabsViewMode>
    with $Provider<TabsViewMode> {
  /// The layout the tab view draws: the saved [TabsViewModeController] choice,
  /// except that a hidden Tree layout is drawn as List. The saved choice is left
  /// alone, so Tree comes back when it is shown again (acceptance scenario 18).
  /// Tree relationships are recorded either way; Tab Groups read them.
  EffectiveTabsViewModeProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'effectiveTabsViewModeProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$effectiveTabsViewModeHash();

  @$internal
  @override
  $ProviderElement<TabsViewMode> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  TabsViewMode create(Ref ref) {
    return effectiveTabsViewMode(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(TabsViewMode value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<TabsViewMode>(value),
    );
  }
}

String _$effectiveTabsViewModeHash() =>
    r'061ec5cf4ad1d0d5a98f5b9f08cec3d448cd4556';

/// Whether List and Grid draw the tab hierarchy: the saved filter choice,
/// while `tabs.hierarchy_display` is shown. The choice is kept while hidden,
/// like a hidden Tree layout.

@ProviderFor(effectiveShowHierarchicalTabs)
final effectiveShowHierarchicalTabsProvider =
    EffectiveShowHierarchicalTabsProvider._();

/// Whether List and Grid draw the tab hierarchy: the saved filter choice,
/// while `tabs.hierarchy_display` is shown. The choice is kept while hidden,
/// like a hidden Tree layout.

final class EffectiveShowHierarchicalTabsProvider
    extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  /// Whether List and Grid draw the tab hierarchy: the saved filter choice,
  /// while `tabs.hierarchy_display` is shown. The choice is kept while hidden,
  /// like a hidden Tree layout.
  EffectiveShowHierarchicalTabsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'effectiveShowHierarchicalTabsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$effectiveShowHierarchicalTabsHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return effectiveShowHierarchicalTabs(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$effectiveShowHierarchicalTabsHash() =>
    r'6f8a38f4e9d09a894547501c80c1805e3bb60a83';

/// The filter options as they apply. While the tab type filter is switched off
/// ([GeneralSettings.tabTrayShowTypeFilter]) every kind of tab is listed; the
/// stored selection is kept for when it is switched on again.

@ProviderFor(effectiveTabViewFilterOptions)
final effectiveTabViewFilterOptionsProvider =
    EffectiveTabViewFilterOptionsProvider._();

/// The filter options as they apply. While the tab type filter is switched off
/// ([GeneralSettings.tabTrayShowTypeFilter]) every kind of tab is listed; the
/// stored selection is kept for when it is switched on again.

final class EffectiveTabViewFilterOptionsProvider
    extends
        $FunctionalProvider<
          TabViewFilterOptions,
          TabViewFilterOptions,
          TabViewFilterOptions
        >
    with $Provider<TabViewFilterOptions> {
  /// The filter options as they apply. While the tab type filter is switched off
  /// ([GeneralSettings.tabTrayShowTypeFilter]) every kind of tab is listed; the
  /// stored selection is kept for when it is switched on again.
  EffectiveTabViewFilterOptionsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'effectiveTabViewFilterOptionsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$effectiveTabViewFilterOptionsHash();

  @$internal
  @override
  $ProviderElement<TabViewFilterOptions> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  TabViewFilterOptions create(Ref ref) {
    return effectiveTabViewFilterOptions(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(TabViewFilterOptions value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<TabViewFilterOptions>(value),
    );
  }
}

String _$effectiveTabViewFilterOptionsHash() =>
    r'9dcdc703d5d09e4b5e6b7a973f7baa239921823c';

@ProviderFor(TabViewFilterController)
@JsonPersist()
final tabViewFilterControllerProvider = TabViewFilterControllerProvider._();

@JsonPersist()
final class TabViewFilterControllerProvider
    extends $NotifierProvider<TabViewFilterController, TabViewFilterOptions> {
  TabViewFilterControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tabViewFilterControllerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tabViewFilterControllerHash();

  @$internal
  @override
  TabViewFilterController create() => TabViewFilterController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(TabViewFilterOptions value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<TabViewFilterOptions>(value),
    );
  }
}

String _$tabViewFilterControllerHash() =>
    r'bbed4900c337629061550b6595d0fa0e0d52362d';

@JsonPersist()
abstract class _$TabViewFilterControllerBase
    extends $Notifier<TabViewFilterOptions> {
  TabViewFilterOptions build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<TabViewFilterOptions, TabViewFilterOptions>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<TabViewFilterOptions, TabViewFilterOptions>,
              TabViewFilterOptions,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Tracks which parent groups are *collapsed* in the grouped list/grid views.
///
/// Stored as the collapsed set so groups default to expanded for fresh
/// sessions. In-memory only — group expansion is treated as ephemeral UI
/// state, not a persisted setting.

@ProviderFor(CollapsedGroups)
final collapsedGroupsProvider = CollapsedGroupsProvider._();

/// Tracks which parent groups are *collapsed* in the grouped list/grid views.
///
/// Stored as the collapsed set so groups default to expanded for fresh
/// sessions. In-memory only — group expansion is treated as ephemeral UI
/// state, not a persisted setting.
final class CollapsedGroupsProvider
    extends $NotifierProvider<CollapsedGroups, Set<String>> {
  /// Tracks which parent groups are *collapsed* in the grouped list/grid views.
  ///
  /// Stored as the collapsed set so groups default to expanded for fresh
  /// sessions. In-memory only — group expansion is treated as ephemeral UI
  /// state, not a persisted setting.
  CollapsedGroupsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'collapsedGroupsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$collapsedGroupsHash();

  @$internal
  @override
  CollapsedGroups create() => CollapsedGroups();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Set<String> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Set<String>>(value),
    );
  }
}

String _$collapsedGroupsHash() => r'f2434cc008720240513a41bd11eea6656aeb0c13';

/// Tracks which parent groups are *collapsed* in the grouped list/grid views.
///
/// Stored as the collapsed set so groups default to expanded for fresh
/// sessions. In-memory only — group expansion is treated as ephemeral UI
/// state, not a persisted setting.

abstract class _$CollapsedGroups extends $Notifier<Set<String>> {
  Set<String> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Set<String>, Set<String>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Set<String>, Set<String>>,
              Set<String>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(TabsReorderableController)
final tabsReorderableControllerProvider = TabsReorderableControllerProvider._();

final class TabsReorderableControllerProvider
    extends $NotifierProvider<TabsReorderableController, bool> {
  TabsReorderableControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tabsReorderableControllerProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tabsReorderableControllerHash();

  @$internal
  @override
  TabsReorderableController create() => TabsReorderableController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$tabsReorderableControllerHash() =>
    r'f169e9dc04055ef611f17ebe121f0f51f6a294cb';

abstract class _$TabsReorderableController extends $Notifier<bool> {
  bool build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<bool, bool>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<bool, bool>,
              bool,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Whether the tab tray's search field replaces its action row.
///
/// Shared rather than local to the header because the action row that opens
/// the search can sit at the bottom of the tray (#651) while the field itself
/// always opens at the top, clear of the keyboard.

@ProviderFor(TabViewSearchModeController)
final tabViewSearchModeControllerProvider =
    TabViewSearchModeControllerProvider._();

/// Whether the tab tray's search field replaces its action row.
///
/// Shared rather than local to the header because the action row that opens
/// the search can sit at the bottom of the tray (#651) while the field itself
/// always opens at the top, clear of the keyboard.
final class TabViewSearchModeControllerProvider
    extends $NotifierProvider<TabViewSearchModeController, bool> {
  /// Whether the tab tray's search field replaces its action row.
  ///
  /// Shared rather than local to the header because the action row that opens
  /// the search can sit at the bottom of the tray (#651) while the field itself
  /// always opens at the top, clear of the keyboard.
  TabViewSearchModeControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tabViewSearchModeControllerProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tabViewSearchModeControllerHash();

  @$internal
  @override
  TabViewSearchModeController create() => TabViewSearchModeController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$tabViewSearchModeControllerHash() =>
    r'9aeb035d250d62728efac531291d1328fe7701f2';

/// Whether the tab tray's search field replaces its action row.
///
/// Shared rather than local to the header because the action row that opens
/// the search can sit at the bottom of the tray (#651) while the field itself
/// always opens at the top, clear of the keyboard.

abstract class _$TabViewSearchModeController extends $Notifier<bool> {
  bool build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<bool, bool>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<bool, bool>,
              bool,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

// **************************************************************************
// JsonGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
abstract class _$TabViewFilterController extends _$TabViewFilterControllerBase {
  /// The default key used by [persist].
  String get key {
    const resolvedKey = "TabViewFilterController";
    return resolvedKey;
  }

  /// A variant of [persist], for JSON-specific encoding.
  ///
  /// You can override [key] to customize the key used for storage.
  PersistResult persist(
    FutureOr<Storage<String, String>> storage, {
    String? key,
    String Function(TabViewFilterOptions state)? encode,
    TabViewFilterOptions Function(String encoded)? decode,
    StorageOptions options = const StorageOptions(),
  }) {
    return NotifierPersistX(this).persist<String, String>(
      storage,
      key: key ?? this.key,
      encode: encode ?? $jsonCodex.encode,
      decode:
          decode ??
          (encoded) {
            final e = $jsonCodex.decode(encoded);
            return TabViewFilterOptions.fromJson(e as Map<String, Object?>);
          },
      options: options,
    );
  }
}
