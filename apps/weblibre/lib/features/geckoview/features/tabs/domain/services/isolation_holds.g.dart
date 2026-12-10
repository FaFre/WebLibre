// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'isolation_holds.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Names the native process, Gecko's, that this Dart run talks to
/// (`GeckoBrowserService.processToken`): the same for every Dart run it
/// hosts, as Android can recreate Flutter while it lives on. Asked of native
/// until it answers once, since it never changes after.

@ProviderFor(nativeProcessToken)
final nativeProcessTokenProvider = NativeProcessTokenProvider._();

/// Names the native process, Gecko's, that this Dart run talks to
/// (`GeckoBrowserService.processToken`): the same for every Dart run it
/// hosts, as Android can recreate Flutter while it lives on. Asked of native
/// until it answers once, since it never changes after.

final class NativeProcessTokenProvider
    extends
        $FunctionalProvider<
          Future<String> Function(),
          Future<String> Function(),
          Future<String> Function()
        >
    with $Provider<Future<String> Function()> {
  /// Names the native process, Gecko's, that this Dart run talks to
  /// (`GeckoBrowserService.processToken`): the same for every Dart run it
  /// hosts, as Android can recreate Flutter while it lives on. Asked of native
  /// until it answers once, since it never changes after.
  NativeProcessTokenProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'nativeProcessTokenProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$nativeProcessTokenHash();

  @$internal
  @override
  $ProviderElement<Future<String> Function()> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  Future<String> Function() create(Ref ref) {
    return nativeProcessToken(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Future<String> Function() value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Future<String> Function()>(value),
    );
  }
}

String _$nativeProcessTokenHash() =>
    r'27cde3d36f8a45c672404487cb3a0edf0316048c';

/// The holds an earlier version kept in Dart, each context to the containers it
/// is held in and to the native process that held it ([nativeProcessToken]),
/// null when that could not be read. Native holds them now
/// ([IsolationHolds]), which adopts those of this process once and clears
/// them here; nothing adds to them any more.

@ProviderFor(HeldIsolationRoutes)
final heldIsolationRoutesProvider = HeldIsolationRoutesProvider._();

/// The holds an earlier version kept in Dart, each context to the containers it
/// is held in and to the native process that held it ([nativeProcessToken]),
/// null when that could not be read. Native holds them now
/// ([IsolationHolds]), which adopts those of this process once and clears
/// them here; nothing adds to them any more.
final class HeldIsolationRoutesProvider
    extends
        $AsyncNotifierProvider<
          HeldIsolationRoutes,
          Map<String, Map<String, String?>>
        > {
  /// The holds an earlier version kept in Dart, each context to the containers it
  /// is held in and to the native process that held it ([nativeProcessToken]),
  /// null when that could not be read. Native holds them now
  /// ([IsolationHolds]), which adopts those of this process once and clears
  /// them here; nothing adds to them any more.
  HeldIsolationRoutesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'heldIsolationRoutesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$heldIsolationRoutesHash();

  @$internal
  @override
  HeldIsolationRoutes create() => HeldIsolationRoutes();
}

String _$heldIsolationRoutesHash() =>
    r'67f65f7ce145ccecf75214038d29e3744fb8d813';

/// The holds an earlier version kept in Dart, each context to the containers it
/// is held in and to the native process that held it ([nativeProcessToken]),
/// null when that could not be read. Native holds them now
/// ([IsolationHolds]), which adopts those of this process once and clears
/// them here; nothing adds to them any more.

abstract class _$HeldIsolationRoutes
    extends $AsyncNotifier<Map<String, Map<String, String?>>> {
  FutureOr<Map<String, Map<String, String?>>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref
            as $Ref<
              AsyncValue<Map<String, Map<String, String?>>>,
              Map<String, Map<String, String?>>
            >;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<
                AsyncValue<Map<String, Map<String, String?>>>,
                Map<String, Map<String, String?>>
              >,
              AsyncValue<Map<String, Map<String, String?>>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Native's isolation holds, as one keepAlive instance so tests can replace it.

@ProviderFor(geckoIsolationHoldsService)
final geckoIsolationHoldsServiceProvider =
    GeckoIsolationHoldsServiceProvider._();

/// Native's isolation holds, as one keepAlive instance so tests can replace it.

final class GeckoIsolationHoldsServiceProvider
    extends
        $FunctionalProvider<
          GeckoIsolationHoldsService,
          GeckoIsolationHoldsService,
          GeckoIsolationHoldsService
        >
    with $Provider<GeckoIsolationHoldsService> {
  /// Native's isolation holds, as one keepAlive instance so tests can replace it.
  GeckoIsolationHoldsServiceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'geckoIsolationHoldsServiceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$geckoIsolationHoldsServiceHash();

  @$internal
  @override
  $ProviderElement<GeckoIsolationHoldsService> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  GeckoIsolationHoldsService create(Ref ref) {
    return geckoIsolationHoldsService(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(GeckoIsolationHoldsService value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<GeckoIsolationHoldsService>(value),
    );
  }
}

String _$geckoIsolationHoldsServiceHash() =>
    r'b646e63a045b7235911c8b1f99bbfb27c8b75834';

/// How long [IsolationHolds] waits: [load] for this app half's first read of
/// native's holds, [reply] for each call after it. A call past it counts as
/// a lost reply, which says nothing about what native did. [reply] bounds
/// too the engine's answer a hand-over waits for with the tab database held
/// (`PendingIsolationContexts._handOverClosed`).

@ProviderFor(isolationHoldsTimeouts)
final isolationHoldsTimeoutsProvider = IsolationHoldsTimeoutsProvider._();

/// How long [IsolationHolds] waits: [load] for this app half's first read of
/// native's holds, [reply] for each call after it. A call past it counts as
/// a lost reply, which says nothing about what native did. [reply] bounds
/// too the engine's answer a hand-over waits for with the tab database held
/// (`PendingIsolationContexts._handOverClosed`).

final class IsolationHoldsTimeoutsProvider
    extends
        $FunctionalProvider<
          ({Duration load, Duration reply}),
          ({Duration load, Duration reply}),
          ({Duration load, Duration reply})
        >
    with $Provider<({Duration load, Duration reply})> {
  /// How long [IsolationHolds] waits: [load] for this app half's first read of
  /// native's holds, [reply] for each call after it. A call past it counts as
  /// a lost reply, which says nothing about what native did. [reply] bounds
  /// too the engine's answer a hand-over waits for with the tab database held
  /// (`PendingIsolationContexts._handOverClosed`).
  IsolationHoldsTimeoutsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'isolationHoldsTimeoutsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$isolationHoldsTimeoutsHash();

  @$internal
  @override
  $ProviderElement<({Duration load, Duration reply})> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  ({Duration load, Duration reply}) create(Ref ref) {
    return isolationHoldsTimeouts(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(({Duration load, Duration reply}) value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<({Duration load, Duration reply})>(
        value,
      ),
    );
  }
}

String _$isolationHoldsTimeoutsHash() =>
    r'55c10bcdad33f0302c48fdba0fa22b4fce4b7d5a';

/// The isolation contexts Gecko may serve while no tab row carries them, each
/// held in the container whose route it keeps (`GeckoIsolationHoldsApi`).
/// Native's, because they live as long as Gecko's process does, which can
/// outlive this Dart run; `PendingIsolationContexts` adds them to the pairs
/// both routing snapshots take.
///
/// Loading until this app half has bound native's registry under its epoch
/// ([AppHalfEpoch]), which refuses every mutation of the half it replaces
/// from the moment it was named, and has adopted what an
/// earlier version saved in Dart ([HeldIsolationRoutes]). Both routing
/// producers wait for it, so their first push carries every hold. An error
/// while native is unreachable, which they wait out too: a hold left out would
/// route its context by the general route.

@ProviderFor(IsolationHolds)
final isolationHoldsProvider = IsolationHoldsProvider._();

/// The isolation contexts Gecko may serve while no tab row carries them, each
/// held in the container whose route it keeps (`GeckoIsolationHoldsApi`).
/// Native's, because they live as long as Gecko's process does, which can
/// outlive this Dart run; `PendingIsolationContexts` adds them to the pairs
/// both routing snapshots take.
///
/// Loading until this app half has bound native's registry under its epoch
/// ([AppHalfEpoch]), which refuses every mutation of the half it replaces
/// from the moment it was named, and has adopted what an
/// earlier version saved in Dart ([HeldIsolationRoutes]). Both routing
/// producers wait for it, so their first push carries every hold. An error
/// while native is unreachable, which they wait out too: a hold left out would
/// route its context by the general route.
final class IsolationHoldsProvider
    extends $AsyncNotifierProvider<IsolationHolds, IsolationHoldsState> {
  /// The isolation contexts Gecko may serve while no tab row carries them, each
  /// held in the container whose route it keeps (`GeckoIsolationHoldsApi`).
  /// Native's, because they live as long as Gecko's process does, which can
  /// outlive this Dart run; `PendingIsolationContexts` adds them to the pairs
  /// both routing snapshots take.
  ///
  /// Loading until this app half has bound native's registry under its epoch
  /// ([AppHalfEpoch]), which refuses every mutation of the half it replaces
  /// from the moment it was named, and has adopted what an
  /// earlier version saved in Dart ([HeldIsolationRoutes]). Both routing
  /// producers wait for it, so their first push carries every hold. An error
  /// while native is unreachable, which they wait out too: a hold left out would
  /// route its context by the general route.
  IsolationHoldsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'isolationHoldsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$isolationHoldsHash();

  @$internal
  @override
  IsolationHolds create() => IsolationHolds();
}

String _$isolationHoldsHash() => r'1a2e7829fb5f5536fb16d849cf1980eb41857ebc';

/// The isolation contexts Gecko may serve while no tab row carries them, each
/// held in the container whose route it keeps (`GeckoIsolationHoldsApi`).
/// Native's, because they live as long as Gecko's process does, which can
/// outlive this Dart run; `PendingIsolationContexts` adds them to the pairs
/// both routing snapshots take.
///
/// Loading until this app half has bound native's registry under its epoch
/// ([AppHalfEpoch]), which refuses every mutation of the half it replaces
/// from the moment it was named, and has adopted what an
/// earlier version saved in Dart ([HeldIsolationRoutes]). Both routing
/// producers wait for it, so their first push carries every hold. An error
/// while native is unreachable, which they wait out too: a hold left out would
/// route its context by the general route.

abstract class _$IsolationHolds extends $AsyncNotifier<IsolationHoldsState> {
  FutureOr<IsolationHoldsState> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<IsolationHoldsState>, IsolationHoldsState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<IsolationHoldsState>, IsolationHoldsState>,
              AsyncValue<IsolationHoldsState>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
