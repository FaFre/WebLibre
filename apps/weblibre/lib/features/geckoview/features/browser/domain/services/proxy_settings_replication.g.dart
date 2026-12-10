// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'proxy_settings_replication.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// How often to re-check that the extension still holds the snapshot this
/// notifier believes it installed, as one keepAlive instance so tests can
/// replace it.
///
/// Everything else here is edge-driven: a snapshot is pushed when its inputs
/// change. The extension can lose one without any input changing — its
/// background script restarts and the native replay fails, or its
/// acknowledgement never arrives — and an extension with no snapshot blocks
/// every request. Without a probe that state persists until the user happens to
/// change a container setting, or restarts the app.

@ProviderFor(proxyReadinessProbeInterval)
final proxyReadinessProbeIntervalProvider =
    ProxyReadinessProbeIntervalProvider._();

/// How often to re-check that the extension still holds the snapshot this
/// notifier believes it installed, as one keepAlive instance so tests can
/// replace it.
///
/// Everything else here is edge-driven: a snapshot is pushed when its inputs
/// change. The extension can lose one without any input changing — its
/// background script restarts and the native replay fails, or its
/// acknowledgement never arrives — and an extension with no snapshot blocks
/// every request. Without a probe that state persists until the user happens to
/// change a container setting, or restarts the app.

final class ProxyReadinessProbeIntervalProvider
    extends $FunctionalProvider<Duration, Duration, Duration>
    with $Provider<Duration> {
  /// How often to re-check that the extension still holds the snapshot this
  /// notifier believes it installed, as one keepAlive instance so tests can
  /// replace it.
  ///
  /// Everything else here is edge-driven: a snapshot is pushed when its inputs
  /// change. The extension can lose one without any input changing — its
  /// background script restarts and the native replay fails, or its
  /// acknowledgement never arrives — and an extension with no snapshot blocks
  /// every request. Without a probe that state persists until the user happens to
  /// change a container setting, or restarts the app.
  ProxyReadinessProbeIntervalProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'proxyReadinessProbeIntervalProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$proxyReadinessProbeIntervalHash();

  @$internal
  @override
  $ProviderElement<Duration> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  Duration create(Ref ref) {
    return proxyReadinessProbeInterval(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Duration value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Duration>(value),
    );
  }
}

String _$proxyReadinessProbeIntervalHash() =>
    r'9be5ec5243463b0c8a4c98770030d4a770640791';

/// The routing state to install, or null while the inputs that decide it are
/// still loading.
///
/// Waiting is what keeps startup fail-closed. Every routing input defaults to
/// empty while its stream loads, and an empty routing state reads as "every
/// container connects directly" — pushing that would tell the extension to
/// unproxy the very containers it is meant to protect, for as long as it takes
/// the databases to answer. Until then no snapshot exists, the extension holds
/// none, and it blocks rather than guesses.
///
/// Proxy *endpoints* are deliberately not waited on. A relation whose backend
/// is not running yet stays in the snapshot with no matching endpoint, which
/// the extension blocks — so a slow Tor bootstrap costs the containers that use
/// Tor their connectivity, not the whole browser its routing. What the snapshot
/// does carry is whether such an endpoint is still *coming*
/// ([ProxyStartExpectation]), which is the difference between blocking a
/// container and holding its requests for the second it takes its backend to
/// finish starting.
///
/// Waiting forever is a different matter: see [containerRoutingInputProviders].

@ProviderFor(containerRoutingSnapshot)
final containerRoutingSnapshotProvider = ContainerRoutingSnapshotProvider._();

/// The routing state to install, or null while the inputs that decide it are
/// still loading.
///
/// Waiting is what keeps startup fail-closed. Every routing input defaults to
/// empty while its stream loads, and an empty routing state reads as "every
/// container connects directly" — pushing that would tell the extension to
/// unproxy the very containers it is meant to protect, for as long as it takes
/// the databases to answer. Until then no snapshot exists, the extension holds
/// none, and it blocks rather than guesses.
///
/// Proxy *endpoints* are deliberately not waited on. A relation whose backend
/// is not running yet stays in the snapshot with no matching endpoint, which
/// the extension blocks — so a slow Tor bootstrap costs the containers that use
/// Tor their connectivity, not the whole browser its routing. What the snapshot
/// does carry is whether such an endpoint is still *coming*
/// ([ProxyStartExpectation]), which is the difference between blocking a
/// container and holding its requests for the second it takes its backend to
/// finish starting.
///
/// Waiting forever is a different matter: see [containerRoutingInputProviders].

final class ContainerRoutingSnapshotProvider
    extends
        $FunctionalProvider<
          ContainerRoutingSnapshot?,
          ContainerRoutingSnapshot?,
          ContainerRoutingSnapshot?
        >
    with $Provider<ContainerRoutingSnapshot?> {
  /// The routing state to install, or null while the inputs that decide it are
  /// still loading.
  ///
  /// Waiting is what keeps startup fail-closed. Every routing input defaults to
  /// empty while its stream loads, and an empty routing state reads as "every
  /// container connects directly" — pushing that would tell the extension to
  /// unproxy the very containers it is meant to protect, for as long as it takes
  /// the databases to answer. Until then no snapshot exists, the extension holds
  /// none, and it blocks rather than guesses.
  ///
  /// Proxy *endpoints* are deliberately not waited on. A relation whose backend
  /// is not running yet stays in the snapshot with no matching endpoint, which
  /// the extension blocks — so a slow Tor bootstrap costs the containers that use
  /// Tor their connectivity, not the whole browser its routing. What the snapshot
  /// does carry is whether such an endpoint is still *coming*
  /// ([ProxyStartExpectation]), which is the difference between blocking a
  /// container and holding its requests for the second it takes its backend to
  /// finish starting.
  ///
  /// Waiting forever is a different matter: see [containerRoutingInputProviders].
  ContainerRoutingSnapshotProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'containerRoutingSnapshotProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$containerRoutingSnapshotHash();

  @$internal
  @override
  $ProviderElement<ContainerRoutingSnapshot?> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  ContainerRoutingSnapshot? create(Ref ref) {
    return containerRoutingSnapshot(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ContainerRoutingSnapshot? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ContainerRoutingSnapshot?>(value),
    );
  }
}

String _$containerRoutingSnapshotHash() =>
    r'e54aaf8d4b632e95f03dc5075f5189a1993a59cd';

/// Single serialised writer that installs [containerRoutingSnapshotProvider]
/// into Gecko's proxy extension.
///
/// Side-effect-only and `keepAlive`, mounted from app startup rather than from
/// a widget: routing must not depend on any part of the UI being built, and
/// must survive it being torn down.

@ProviderFor(ProxySettingsReplication)
final proxySettingsReplicationProvider = ProxySettingsReplicationProvider._();

/// Single serialised writer that installs [containerRoutingSnapshotProvider]
/// into Gecko's proxy extension.
///
/// Side-effect-only and `keepAlive`, mounted from app startup rather than from
/// a widget: routing must not depend on any part of the UI being built, and
/// must survive it being torn down.
final class ProxySettingsReplicationProvider
    extends $NotifierProvider<ProxySettingsReplication, void> {
  /// Single serialised writer that installs [containerRoutingSnapshotProvider]
  /// into Gecko's proxy extension.
  ///
  /// Side-effect-only and `keepAlive`, mounted from app startup rather than from
  /// a widget: routing must not depend on any part of the UI being built, and
  /// must survive it being torn down.
  ProxySettingsReplicationProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'proxySettingsReplicationProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$proxySettingsReplicationHash();

  @$internal
  @override
  ProxySettingsReplication create() => ProxySettingsReplication();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(void value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<void>(value),
    );
  }
}

String _$proxySettingsReplicationHash() =>
    r'12242b72d79fade5159192ff2c2ed9db8642918c';

/// Single serialised writer that installs [containerRoutingSnapshotProvider]
/// into Gecko's proxy extension.
///
/// Side-effect-only and `keepAlive`, mounted from app startup rather than from
/// a widget: routing must not depend on any part of the UI being built, and
/// must survive it being torn down.

abstract class _$ProxySettingsReplication extends $Notifier<void> {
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
