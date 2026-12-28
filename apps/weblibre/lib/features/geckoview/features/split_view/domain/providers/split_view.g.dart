// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'split_view.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The one split pair.
///
/// Keep-alive so the pair outlives every widget, route and sheet. Rotation
/// and resizing keep it (handled in place). An engine recreation or process
/// death loses it here; `splitViewPersistence` saves it and brings it back
/// ([restore]).

@ProviderFor(SplitViewController)
final splitViewControllerProvider = SplitViewControllerProvider._();

/// The one split pair.
///
/// Keep-alive so the pair outlives every widget, route and sheet. Rotation
/// and resizing keep it (handled in place). An engine recreation or process
/// death loses it here; `splitViewPersistence` saves it and brings it back
/// ([restore]).
final class SplitViewControllerProvider
    extends $NotifierProvider<SplitViewController, SplitPair?> {
  /// The one split pair.
  ///
  /// Keep-alive so the pair outlives every widget, route and sheet. Rotation
  /// and resizing keep it (handled in place). An engine recreation or process
  /// death loses it here; `splitViewPersistence` saves it and brings it back
  /// ([restore]).
  SplitViewControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'splitViewControllerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$splitViewControllerHash();

  @$internal
  @override
  SplitViewController create() => SplitViewController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SplitPair? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SplitPair?>(value),
    );
  }
}

String _$splitViewControllerHash() =>
    r'3f7b67b234cd6f5b839364c962a4ecb07d807c15';

/// The one split pair.
///
/// Keep-alive so the pair outlives every widget, route and sheet. Rotation
/// and resizing keep it (handled in place). An engine recreation or process
/// death loses it here; `splitViewPersistence` saves it and brings it back
/// ([restore]).

abstract class _$SplitViewController extends $Notifier<SplitPair?> {
  SplitPair? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<SplitPair?, SplitPair?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<SplitPair?, SplitPair?>,
              SplitPair?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Ends the pair when one of its tabs is closed. Started with the browser
/// (`SplitViewHost`), the only place a pair can be formed.

@ProviderFor(splitViewReconciliation)
final splitViewReconciliationProvider = SplitViewReconciliationProvider._();

/// Ends the pair when one of its tabs is closed. Started with the browser
/// (`SplitViewHost`), the only place a pair can be formed.

final class SplitViewReconciliationProvider
    extends $FunctionalProvider<void, void, void>
    with $Provider<void> {
  /// Ends the pair when one of its tabs is closed. Started with the browser
  /// (`SplitViewHost`), the only place a pair can be formed.
  SplitViewReconciliationProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'splitViewReconciliationProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$splitViewReconciliationHash();

  @$internal
  @override
  $ProviderElement<void> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  void create(Ref ref) {
    return splitViewReconciliation(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(void value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<void>(value),
    );
  }
}

String _$splitViewReconciliationHash() =>
    r'66d8bd95b0a9b0fff8cfda85183f5006f16953db';

/// The pair while split view is shown, whatever is selected; else null.

@ProviderFor(splitPairShown)
final splitPairShownProvider = SplitPairShownProvider._();

/// The pair while split view is shown, whatever is selected; else null.

final class SplitPairShownProvider
    extends $FunctionalProvider<SplitPair?, SplitPair?, SplitPair?>
    with $Provider<SplitPair?> {
  /// The pair while split view is shown, whatever is selected; else null.
  SplitPairShownProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'splitPairShownProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$splitPairShownHash();

  @$internal
  @override
  $ProviderElement<SplitPair?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  SplitPair? create(Ref ref) {
    return splitPairShown(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SplitPair? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SplitPair?>(value),
    );
  }
}

String _$splitPairShownHash() => r'7751c51f16e0d28051e8b1792c68276901f6dcd9';

/// The shown pair while it contains the selected tab; else null, and the
/// browser shows one page as usual.

@ProviderFor(activeSplitPair)
final activeSplitPairProvider = ActiveSplitPairProvider._();

/// The shown pair while it contains the selected tab; else null, and the
/// browser shows one page as usual.

final class ActiveSplitPairProvider
    extends $FunctionalProvider<SplitPair?, SplitPair?, SplitPair?>
    with $Provider<SplitPair?> {
  /// The shown pair while it contains the selected tab; else null, and the
  /// browser shows one page as usual.
  ActiveSplitPairProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'activeSplitPairProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$activeSplitPairHash();

  @$internal
  @override
  $ProviderElement<SplitPair?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  SplitPair? create(Ref ref) {
    return activeSplitPair(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SplitPair? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SplitPair?>(value),
    );
  }
}

String _$activeSplitPairHash() => r'9a8f2fc6dc475f0502440da78e0dc743b190ab8c';

/// Where [tabId]'s page is in the shown pair, for badges; null for a tab that
/// is not in it.

@ProviderFor(splitMemberPosition)
final splitMemberPositionProvider = SplitMemberPositionFamily._();

/// Where [tabId]'s page is in the shown pair, for badges; null for a tab that
/// is not in it.

final class SplitMemberPositionProvider
    extends
        $FunctionalProvider<
          SplitPanePosition?,
          SplitPanePosition?,
          SplitPanePosition?
        >
    with $Provider<SplitPanePosition?> {
  /// Where [tabId]'s page is in the shown pair, for badges; null for a tab that
  /// is not in it.
  SplitMemberPositionProvider._({
    required SplitMemberPositionFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'splitMemberPositionProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$splitMemberPositionHash();

  @override
  String toString() {
    return r'splitMemberPositionProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $ProviderElement<SplitPanePosition?> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  SplitPanePosition? create(Ref ref) {
    final argument = this.argument as String;
    return splitMemberPosition(ref, argument);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SplitPanePosition? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SplitPanePosition?>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is SplitMemberPositionProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$splitMemberPositionHash() =>
    r'3c1ea3e0bbd8d9a0310774658b07216a464b84f1';

/// Where [tabId]'s page is in the shown pair, for badges; null for a tab that
/// is not in it.

final class SplitMemberPositionFamily extends $Family
    with $FunctionalFamilyOverride<SplitPanePosition?, String> {
  SplitMemberPositionFamily._()
    : super(
        retry: null,
        name: r'splitMemberPositionProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Where [tabId]'s page is in the shown pair, for badges; null for a tab that
  /// is not in it.

  SplitMemberPositionProvider call(String tabId) =>
      SplitMemberPositionProvider._(argument: tabId, from: this);

  @override
  String toString() => r'splitMemberPositionProvider';
}

/// The containers of both members of the shown pair (null: unassigned).
///
/// Depends on the members only, not on which one is selected, so it does not
/// reload when focus moves between the panes: the home predicate reads it in
/// exactly that moment.

@ProviderFor(splitPairContainerIds)
final splitPairContainerIdsProvider = SplitPairContainerIdsProvider._();

/// The containers of both members of the shown pair (null: unassigned).
///
/// Depends on the members only, not on which one is selected, so it does not
/// reload when focus moves between the panes: the home predicate reads it in
/// exactly that moment.

final class SplitPairContainerIdsProvider
    extends
        $FunctionalProvider<
          AsyncValue<Set<String?>>,
          Set<String?>,
          FutureOr<Set<String?>>
        >
    with $FutureModifier<Set<String?>>, $FutureProvider<Set<String?>> {
  /// The containers of both members of the shown pair (null: unassigned).
  ///
  /// Depends on the members only, not on which one is selected, so it does not
  /// reload when focus moves between the panes: the home predicate reads it in
  /// exactly that moment.
  SplitPairContainerIdsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'splitPairContainerIdsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$splitPairContainerIdsHash();

  @$internal
  @override
  $FutureProviderElement<Set<String?>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<Set<String?>> create(Ref ref) {
    return splitPairContainerIds(ref);
  }
}

String _$splitPairContainerIdsHash() =>
    r'c71e891184182644d23296d75d5b0849181441e7';
