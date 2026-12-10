// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'isolation_context_cleanup.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Deleting the data of isolation contexts no tab uses any more, for the tab
/// repository: an isolated tab's context is cleared once its group's last
/// tab is gone, through native's release procedure while the context is
/// restricted (D32 of `plans/TAB_LOCK_AND_FREEZE_IMPLEMENTATION_PLAN.md`).
///
/// Contexts are queued ([add]) as their tabs close or their rows go, and
/// cleaned up by [drain] once the rows are gone. One whose cleanup has to
/// wait stays queued for the next [drain].
///
/// The state is the queue, kept across restarts: a context that has to wait
/// (a web app window still uses its storage, or its container is frozen) has
/// no tab row left that would queue it again, and lost with the process, its
/// cookies and site data would stay for good.

@ProviderFor(IsolationContextCleanup)
final isolationContextCleanupProvider = IsolationContextCleanupProvider._();

/// Deleting the data of isolation contexts no tab uses any more, for the tab
/// repository: an isolated tab's context is cleared once its group's last
/// tab is gone, through native's release procedure while the context is
/// restricted (D32 of `plans/TAB_LOCK_AND_FREEZE_IMPLEMENTATION_PLAN.md`).
///
/// Contexts are queued ([add]) as their tabs close or their rows go, and
/// cleaned up by [drain] once the rows are gone. One whose cleanup has to
/// wait stays queued for the next [drain].
///
/// The state is the queue, kept across restarts: a context that has to wait
/// (a web app window still uses its storage, or its container is frozen) has
/// no tab row left that would queue it again, and lost with the process, its
/// cookies and site data would stay for good.
final class IsolationContextCleanupProvider
    extends $NotifierProvider<IsolationContextCleanup, List<String>> {
  /// Deleting the data of isolation contexts no tab uses any more, for the tab
  /// repository: an isolated tab's context is cleared once its group's last
  /// tab is gone, through native's release procedure while the context is
  /// restricted (D32 of `plans/TAB_LOCK_AND_FREEZE_IMPLEMENTATION_PLAN.md`).
  ///
  /// Contexts are queued ([add]) as their tabs close or their rows go, and
  /// cleaned up by [drain] once the rows are gone. One whose cleanup has to
  /// wait stays queued for the next [drain].
  ///
  /// The state is the queue, kept across restarts: a context that has to wait
  /// (a web app window still uses its storage, or its container is frozen) has
  /// no tab row left that would queue it again, and lost with the process, its
  /// cookies and site data would stay for good.
  IsolationContextCleanupProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'isolationContextCleanupProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$isolationContextCleanupHash();

  @$internal
  @override
  IsolationContextCleanup create() => IsolationContextCleanup();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<String> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<String>>(value),
    );
  }
}

String _$isolationContextCleanupHash() =>
    r'af21d5e8a75c4f45a19d14d64e37096cdc8d6a40';

/// Deleting the data of isolation contexts no tab uses any more, for the tab
/// repository: an isolated tab's context is cleared once its group's last
/// tab is gone, through native's release procedure while the context is
/// restricted (D32 of `plans/TAB_LOCK_AND_FREEZE_IMPLEMENTATION_PLAN.md`).
///
/// Contexts are queued ([add]) as their tabs close or their rows go, and
/// cleaned up by [drain] once the rows are gone. One whose cleanup has to
/// wait stays queued for the next [drain].
///
/// The state is the queue, kept across restarts: a context that has to wait
/// (a web app window still uses its storage, or its container is frozen) has
/// no tab row left that would queue it again, and lost with the process, its
/// cookies and site data would stay for good.

abstract class _$IsolationContextCleanup extends $Notifier<List<String>> {
  List<String> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<List<String>, List<String>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<List<String>, List<String>>,
              List<String>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// The isolation groups whose cleanup is done and whose own route, the one
/// the user set on the group (`ProxyRoutingSettings.isolationContextRoutes`),
/// is to go, each with the native process that cleaned it up
/// ([nativeProcessToken]). Not while that process runs: Gecko reports
/// neither when a context's sessions are torn down nor when the clearing of
/// its data is done, and a worker of the group could still make requests,
/// which without the route would go out on its container's route or the
/// general one. A new Dart run is no sign of that: Android can recreate
/// Flutter while Gecko lives on. The first [IsolationContextCleanup.drain]
/// in another native process drops them.
///
/// Kept across restarts, as the cleanup queue is.

@ProviderFor(RetiredIsolationRoutes)
final retiredIsolationRoutesProvider = RetiredIsolationRoutesProvider._();

/// The isolation groups whose cleanup is done and whose own route, the one
/// the user set on the group (`ProxyRoutingSettings.isolationContextRoutes`),
/// is to go, each with the native process that cleaned it up
/// ([nativeProcessToken]). Not while that process runs: Gecko reports
/// neither when a context's sessions are torn down nor when the clearing of
/// its data is done, and a worker of the group could still make requests,
/// which without the route would go out on its container's route or the
/// general one. A new Dart run is no sign of that: Android can recreate
/// Flutter while Gecko lives on. The first [IsolationContextCleanup.drain]
/// in another native process drops them.
///
/// Kept across restarts, as the cleanup queue is.
final class RetiredIsolationRoutesProvider
    extends $NotifierProvider<RetiredIsolationRoutes, Map<String, String>> {
  /// The isolation groups whose cleanup is done and whose own route, the one
  /// the user set on the group (`ProxyRoutingSettings.isolationContextRoutes`),
  /// is to go, each with the native process that cleaned it up
  /// ([nativeProcessToken]). Not while that process runs: Gecko reports
  /// neither when a context's sessions are torn down nor when the clearing of
  /// its data is done, and a worker of the group could still make requests,
  /// which without the route would go out on its container's route or the
  /// general one. A new Dart run is no sign of that: Android can recreate
  /// Flutter while Gecko lives on. The first [IsolationContextCleanup.drain]
  /// in another native process drops them.
  ///
  /// Kept across restarts, as the cleanup queue is.
  RetiredIsolationRoutesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'retiredIsolationRoutesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$retiredIsolationRoutesHash();

  @$internal
  @override
  RetiredIsolationRoutes create() => RetiredIsolationRoutes();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Map<String, String> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Map<String, String>>(value),
    );
  }
}

String _$retiredIsolationRoutesHash() =>
    r'fb07946595be817f77c8a25642bd153f8a85ba9d';

/// The isolation groups whose cleanup is done and whose own route, the one
/// the user set on the group (`ProxyRoutingSettings.isolationContextRoutes`),
/// is to go, each with the native process that cleaned it up
/// ([nativeProcessToken]). Not while that process runs: Gecko reports
/// neither when a context's sessions are torn down nor when the clearing of
/// its data is done, and a worker of the group could still make requests,
/// which without the route would go out on its container's route or the
/// general one. A new Dart run is no sign of that: Android can recreate
/// Flutter while Gecko lives on. The first [IsolationContextCleanup.drain]
/// in another native process drops them.
///
/// Kept across restarts, as the cleanup queue is.

abstract class _$RetiredIsolationRoutes extends $Notifier<Map<String, String>> {
  Map<String, String> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Map<String, String>, Map<String, String>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Map<String, String>, Map<String, String>>,
              Map<String, String>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
