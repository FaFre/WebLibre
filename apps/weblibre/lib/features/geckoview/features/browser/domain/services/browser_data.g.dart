// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'browser_data.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// For a clear of a container's storage that failed
/// ([BrowserDataService.clearContainerStorage]): how long it is waited for
/// until Gecko ends it, past native's own bound on each clear, while no tab
/// moves between containers (`TabRepository.closeAndReopenContainerTabs`);
/// and how long after Gecko could not say whether it ended it is asked
/// again.

@ProviderFor(containerClearTimeouts)
final containerClearTimeoutsProvider = ContainerClearTimeoutsProvider._();

/// For a clear of a container's storage that failed
/// ([BrowserDataService.clearContainerStorage]): how long it is waited for
/// until Gecko ends it, past native's own bound on each clear, while no tab
/// moves between containers (`TabRepository.closeAndReopenContainerTabs`);
/// and how long after Gecko could not say whether it ended it is asked
/// again.

final class ContainerClearTimeoutsProvider
    extends
        $FunctionalProvider<
          ({Duration settleRetry, Duration settleWait}),
          ({Duration settleRetry, Duration settleWait}),
          ({Duration settleRetry, Duration settleWait})
        >
    with $Provider<({Duration settleRetry, Duration settleWait})> {
  /// For a clear of a container's storage that failed
  /// ([BrowserDataService.clearContainerStorage]): how long it is waited for
  /// until Gecko ends it, past native's own bound on each clear, while no tab
  /// moves between containers (`TabRepository.closeAndReopenContainerTabs`);
  /// and how long after Gecko could not say whether it ended it is asked
  /// again.
  ContainerClearTimeoutsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'containerClearTimeoutsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$containerClearTimeoutsHash();

  @$internal
  @override
  $ProviderElement<({Duration settleRetry, Duration settleWait})>
  $createElement($ProviderPointer pointer) => $ProviderElement(pointer);

  @override
  ({Duration settleRetry, Duration settleWait}) create(Ref ref) {
    return containerClearTimeouts(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(
    ({Duration settleRetry, Duration settleWait}) value,
  ) {
    return $ProviderOverride(
      origin: this,
      providerOverride:
          $SyncValueProvider<({Duration settleRetry, Duration settleWait})>(
            value,
          ),
    );
  }
}

String _$containerClearTimeoutsHash() =>
    r'36f23e2134c144f57b3368d83f4f46b175ba1289';

@ProviderFor(BrowserDataService)
final browserDataServiceProvider = BrowserDataServiceProvider._();

final class BrowserDataServiceProvider
    extends $NotifierProvider<BrowserDataService, void> {
  BrowserDataServiceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'browserDataServiceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$browserDataServiceHash();

  @$internal
  @override
  BrowserDataService create() => BrowserDataService();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(void value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<void>(value),
    );
  }
}

String _$browserDataServiceHash() =>
    r'364074aa36f6a40d703d71d6b1dd0614def1b8b3';

abstract class _$BrowserDataService extends $Notifier<void> {
  void build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<void, void>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<void, void>,
              void,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
