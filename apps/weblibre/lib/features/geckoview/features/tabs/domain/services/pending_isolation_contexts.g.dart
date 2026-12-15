// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'pending_isolation_contexts.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The ids of the tabs in the engine's store right now, asked of native, not
/// the debounced list [tabListProvider] mirrors, which can be behind (or
/// ahead) of a tab just opened.

@ProviderFor(engineTabIds)
final engineTabIdsProvider = EngineTabIdsProvider._();

/// The ids of the tabs in the engine's store right now, asked of native, not
/// the debounced list [tabListProvider] mirrors, which can be behind (or
/// ahead) of a tab just opened.

final class EngineTabIdsProvider
    extends
        $FunctionalProvider<
          Future<List<String>> Function(),
          Future<List<String>> Function(),
          Future<List<String>> Function()
        >
    with $Provider<Future<List<String>> Function()> {
  /// The ids of the tabs in the engine's store right now, asked of native, not
  /// the debounced list [tabListProvider] mirrors, which can be behind (or
  /// ahead) of a tab just opened.
  EngineTabIdsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'engineTabIdsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$engineTabIdsHash();

  @$internal
  @override
  $ProviderElement<Future<List<String>> Function()> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  Future<List<String>> Function() create(Ref ref) {
    return engineTabIds(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Future<List<String>> Function() value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Future<List<String>> Function()>(
        value,
      ),
    );
  }
}

String _$engineTabIdsHash() => r'83866c44203dd9575f2f816a1a48692f460d26c1';

/// The tab selected in the engine's store right now, asked of native, not
/// the Dart selection (`selectedTabProvider`), which can be behind it, as
/// [tabListProvider] can be for [engineTabIds].

@ProviderFor(engineSelectedTabId)
final engineSelectedTabIdProvider = EngineSelectedTabIdProvider._();

/// The tab selected in the engine's store right now, asked of native, not
/// the Dart selection (`selectedTabProvider`), which can be behind it, as
/// [tabListProvider] can be for [engineTabIds].

final class EngineSelectedTabIdProvider
    extends
        $FunctionalProvider<
          Future<String?> Function(),
          Future<String?> Function(),
          Future<String?> Function()
        >
    with $Provider<Future<String?> Function()> {
  /// The tab selected in the engine's store right now, asked of native, not
  /// the Dart selection (`selectedTabProvider`), which can be behind it, as
  /// [tabListProvider] can be for [engineTabIds].
  EngineSelectedTabIdProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'engineSelectedTabIdProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$engineSelectedTabIdHash();

  @$internal
  @override
  $ProviderElement<Future<String?> Function()> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  Future<String?> Function() create(Ref ref) {
    return engineSelectedTabId(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Future<String?> Function() value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Future<String?> Function()>(value),
    );
  }
}

String _$engineSelectedTabIdHash() =>
    r'b084968f75fa4b19aee993a778fa007cd4f71c06';

/// The ids of the tabs in the engine's store that run in a context, asked of
/// native, which knows every tab's context: that of a window whose row has
/// not arrived, or whose tab mode has not, included.

@ProviderFor(engineTabIdsInContext)
final engineTabIdsInContextProvider = EngineTabIdsInContextProvider._();

/// The ids of the tabs in the engine's store that run in a context, asked of
/// native, which knows every tab's context: that of a window whose row has
/// not arrived, or whose tab mode has not, included.

final class EngineTabIdsInContextProvider
    extends
        $FunctionalProvider<
          Future<List<String>> Function(String contextId),
          Future<List<String>> Function(String contextId),
          Future<List<String>> Function(String contextId)
        >
    with $Provider<Future<List<String>> Function(String contextId)> {
  /// The ids of the tabs in the engine's store that run in a context, asked of
  /// native, which knows every tab's context: that of a window whose row has
  /// not arrived, or whose tab mode has not, included.
  EngineTabIdsInContextProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'engineTabIdsInContextProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$engineTabIdsInContextHash();

  @$internal
  @override
  $ProviderElement<Future<List<String>> Function(String contextId)>
  $createElement($ProviderPointer pointer) => $ProviderElement(pointer);

  @override
  Future<List<String>> Function(String contextId) create(Ref ref) {
    return engineTabIdsInContext(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(
    Future<List<String>> Function(String contextId) value,
  ) {
    return $ProviderOverride(
      origin: this,
      providerOverride:
          $SyncValueProvider<Future<List<String>> Function(String contextId)>(
            value,
          ),
    );
  }
}

String _$engineTabIdsInContextHash() =>
    r'3dbefd6bdb5da028fc3c9a7db09d021de0f27311';

/// Isolation contexts of isolated tabs being opened into a container, each to
/// the containers it is being opened into, while the tabs have no rows that
/// carry them.
///
/// [isolatedContextContainerMapProvider] reads the rows, and a tab's row is
/// written only after the engine has created the tab and started its load.
/// Until then the routing snapshot would route the context as if the tab were
/// not there: a new context as if it were in no container, past the
/// container's proxy, and one reused from a tab in another container (a child
/// of an isolated tab) by that container alone. Held here first, the context
/// gets the route its new container brings before the tab exists
/// (`TabRepository.addTab`).
///
/// An open in no container can reserve too: a duplicate whose group route
/// it waits for (`TabRepository.duplicateTab`). Its reservation is no pair,
/// as no container routes the context; native's hold keeps the context
/// decided for both snapshots (`decidedIsolationContextsProvider`), which
/// an isolated context its rows do not carry yet is not, and ends as an
/// open's does.
///
/// Each open holds its own reservation, whatever another holds or a row
/// carries: another open can fail, and another tab can close. One ends when
/// its open fails before the engine created its tab ([release]) or, once its
/// own row is [written], when the rows carry its pair or the engine confirms
/// its tab is closed. One whose context may be making requests without a row
/// ever carrying its pair is [hold]: it stays for as long as Gecko's process
/// runs, a later Dart run included, as native's hold ([IsolationHolds]).
/// That is the tab of an open whose row failed (`TabRepository._endFailedOpen`),
/// an isolated Custom Tab, which never gets a row
/// (`TabRepository.openIsolatedCustomTab`), and an isolation group a Resume
/// lets run with no tab of its own, kept by a web app window
/// (`ContainerFreezeService.resume`). Gecko tears a closed session down on its
/// own thread and reports nothing when it is done, and a service worker of
/// the context can outlive its windows, so nothing says when the context
/// stops making requests.
///
/// Every reservation is held in native ([IsolationHolds]) before [reserve]
/// returns, so before the engine can create a tab under it, and ends there with
/// it. Native's holds are part of the pairs, those of an earlier Dart run
/// included. That run's holds for opens it did not see through are ended here
/// by what became of each open's own tab, which is filed in the container its
/// open named first ([_endStaleOpenHolds]).

@ProviderFor(PendingIsolationContexts)
final pendingIsolationContextsProvider = PendingIsolationContextsProvider._();

/// Isolation contexts of isolated tabs being opened into a container, each to
/// the containers it is being opened into, while the tabs have no rows that
/// carry them.
///
/// [isolatedContextContainerMapProvider] reads the rows, and a tab's row is
/// written only after the engine has created the tab and started its load.
/// Until then the routing snapshot would route the context as if the tab were
/// not there: a new context as if it were in no container, past the
/// container's proxy, and one reused from a tab in another container (a child
/// of an isolated tab) by that container alone. Held here first, the context
/// gets the route its new container brings before the tab exists
/// (`TabRepository.addTab`).
///
/// An open in no container can reserve too: a duplicate whose group route
/// it waits for (`TabRepository.duplicateTab`). Its reservation is no pair,
/// as no container routes the context; native's hold keeps the context
/// decided for both snapshots (`decidedIsolationContextsProvider`), which
/// an isolated context its rows do not carry yet is not, and ends as an
/// open's does.
///
/// Each open holds its own reservation, whatever another holds or a row
/// carries: another open can fail, and another tab can close. One ends when
/// its open fails before the engine created its tab ([release]) or, once its
/// own row is [written], when the rows carry its pair or the engine confirms
/// its tab is closed. One whose context may be making requests without a row
/// ever carrying its pair is [hold]: it stays for as long as Gecko's process
/// runs, a later Dart run included, as native's hold ([IsolationHolds]).
/// That is the tab of an open whose row failed (`TabRepository._endFailedOpen`),
/// an isolated Custom Tab, which never gets a row
/// (`TabRepository.openIsolatedCustomTab`), and an isolation group a Resume
/// lets run with no tab of its own, kept by a web app window
/// (`ContainerFreezeService.resume`). Gecko tears a closed session down on its
/// own thread and reports nothing when it is done, and a service worker of
/// the context can outlive its windows, so nothing says when the context
/// stops making requests.
///
/// Every reservation is held in native ([IsolationHolds]) before [reserve]
/// returns, so before the engine can create a tab under it, and ends there with
/// it. Native's holds are part of the pairs, those of an earlier Dart run
/// included. That run's holds for opens it did not see through are ended here
/// by what became of each open's own tab, which is filed in the container its
/// open named first ([_endStaleOpenHolds]).
final class PendingIsolationContextsProvider
    extends
        $NotifierProvider<PendingIsolationContexts, Map<String, Set<String>>> {
  /// Isolation contexts of isolated tabs being opened into a container, each to
  /// the containers it is being opened into, while the tabs have no rows that
  /// carry them.
  ///
  /// [isolatedContextContainerMapProvider] reads the rows, and a tab's row is
  /// written only after the engine has created the tab and started its load.
  /// Until then the routing snapshot would route the context as if the tab were
  /// not there: a new context as if it were in no container, past the
  /// container's proxy, and one reused from a tab in another container (a child
  /// of an isolated tab) by that container alone. Held here first, the context
  /// gets the route its new container brings before the tab exists
  /// (`TabRepository.addTab`).
  ///
  /// An open in no container can reserve too: a duplicate whose group route
  /// it waits for (`TabRepository.duplicateTab`). Its reservation is no pair,
  /// as no container routes the context; native's hold keeps the context
  /// decided for both snapshots (`decidedIsolationContextsProvider`), which
  /// an isolated context its rows do not carry yet is not, and ends as an
  /// open's does.
  ///
  /// Each open holds its own reservation, whatever another holds or a row
  /// carries: another open can fail, and another tab can close. One ends when
  /// its open fails before the engine created its tab ([release]) or, once its
  /// own row is [written], when the rows carry its pair or the engine confirms
  /// its tab is closed. One whose context may be making requests without a row
  /// ever carrying its pair is [hold]: it stays for as long as Gecko's process
  /// runs, a later Dart run included, as native's hold ([IsolationHolds]).
  /// That is the tab of an open whose row failed (`TabRepository._endFailedOpen`),
  /// an isolated Custom Tab, which never gets a row
  /// (`TabRepository.openIsolatedCustomTab`), and an isolation group a Resume
  /// lets run with no tab of its own, kept by a web app window
  /// (`ContainerFreezeService.resume`). Gecko tears a closed session down on its
  /// own thread and reports nothing when it is done, and a service worker of
  /// the context can outlive its windows, so nothing says when the context
  /// stops making requests.
  ///
  /// Every reservation is held in native ([IsolationHolds]) before [reserve]
  /// returns, so before the engine can create a tab under it, and ends there with
  /// it. Native's holds are part of the pairs, those of an earlier Dart run
  /// included. That run's holds for opens it did not see through are ended here
  /// by what became of each open's own tab, which is filed in the container its
  /// open named first ([_endStaleOpenHolds]).
  PendingIsolationContextsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'pendingIsolationContextsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$pendingIsolationContextsHash();

  @$internal
  @override
  PendingIsolationContexts create() => PendingIsolationContexts();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Map<String, Set<String>> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Map<String, Set<String>>>(value),
    );
  }
}

String _$pendingIsolationContextsHash() =>
    r'dae6ee2ff5f139fcfb037e6863eee5e18e36f8c7';

/// Isolation contexts of isolated tabs being opened into a container, each to
/// the containers it is being opened into, while the tabs have no rows that
/// carry them.
///
/// [isolatedContextContainerMapProvider] reads the rows, and a tab's row is
/// written only after the engine has created the tab and started its load.
/// Until then the routing snapshot would route the context as if the tab were
/// not there: a new context as if it were in no container, past the
/// container's proxy, and one reused from a tab in another container (a child
/// of an isolated tab) by that container alone. Held here first, the context
/// gets the route its new container brings before the tab exists
/// (`TabRepository.addTab`).
///
/// An open in no container can reserve too: a duplicate whose group route
/// it waits for (`TabRepository.duplicateTab`). Its reservation is no pair,
/// as no container routes the context; native's hold keeps the context
/// decided for both snapshots (`decidedIsolationContextsProvider`), which
/// an isolated context its rows do not carry yet is not, and ends as an
/// open's does.
///
/// Each open holds its own reservation, whatever another holds or a row
/// carries: another open can fail, and another tab can close. One ends when
/// its open fails before the engine created its tab ([release]) or, once its
/// own row is [written], when the rows carry its pair or the engine confirms
/// its tab is closed. One whose context may be making requests without a row
/// ever carrying its pair is [hold]: it stays for as long as Gecko's process
/// runs, a later Dart run included, as native's hold ([IsolationHolds]).
/// That is the tab of an open whose row failed (`TabRepository._endFailedOpen`),
/// an isolated Custom Tab, which never gets a row
/// (`TabRepository.openIsolatedCustomTab`), and an isolation group a Resume
/// lets run with no tab of its own, kept by a web app window
/// (`ContainerFreezeService.resume`). Gecko tears a closed session down on its
/// own thread and reports nothing when it is done, and a service worker of
/// the context can outlive its windows, so nothing says when the context
/// stops making requests.
///
/// Every reservation is held in native ([IsolationHolds]) before [reserve]
/// returns, so before the engine can create a tab under it, and ends there with
/// it. Native's holds are part of the pairs, those of an earlier Dart run
/// included. That run's holds for opens it did not see through are ended here
/// by what became of each open's own tab, which is filed in the container its
/// open named first ([_endStaleOpenHolds]).

abstract class _$PendingIsolationContexts
    extends $Notifier<Map<String, Set<String>>> {
  Map<String, Set<String>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<Map<String, Set<String>>, Map<String, Set<String>>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Map<String, Set<String>>, Map<String, Set<String>>>,
              Map<String, Set<String>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
