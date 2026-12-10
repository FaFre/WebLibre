// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'decided_isolation_contexts.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The isolation contexts of the web apps installed, which native launches
/// with no Dart call and no tab row: both routing snapshots count them decided
/// ([decideIsolationContexts]). Those of every profile: one installed in
/// another opens in this one once the user chooses to open it here, as a
/// context in no container.
///
/// Read from native's record of the installs, their launcher shortcuts. An
/// install goes through the app, which adds its context as it asks for the
/// shortcut ([add]): the launcher pins it whenever the user confirms. A
/// shortcut the user removes stays decided until the next start, which routes
/// nothing that is not launched.
///
/// A read that fails gives none: their launches then wait for this app half's
/// routing, or are refused, rather than every request of the browser waiting
/// on a launcher record.

@ProviderFor(WebAppIsolationContexts)
final webAppIsolationContextsProvider = WebAppIsolationContextsProvider._();

/// The isolation contexts of the web apps installed, which native launches
/// with no Dart call and no tab row: both routing snapshots count them decided
/// ([decideIsolationContexts]). Those of every profile: one installed in
/// another opens in this one once the user chooses to open it here, as a
/// context in no container.
///
/// Read from native's record of the installs, their launcher shortcuts. An
/// install goes through the app, which adds its context as it asks for the
/// shortcut ([add]): the launcher pins it whenever the user confirms. A
/// shortcut the user removes stays decided until the next start, which routes
/// nothing that is not launched.
///
/// A read that fails gives none: their launches then wait for this app half's
/// routing, or are refused, rather than every request of the browser waiting
/// on a launcher record.
final class WebAppIsolationContextsProvider
    extends $AsyncNotifierProvider<WebAppIsolationContexts, Set<String>> {
  /// The isolation contexts of the web apps installed, which native launches
  /// with no Dart call and no tab row: both routing snapshots count them decided
  /// ([decideIsolationContexts]). Those of every profile: one installed in
  /// another opens in this one once the user chooses to open it here, as a
  /// context in no container.
  ///
  /// Read from native's record of the installs, their launcher shortcuts. An
  /// install goes through the app, which adds its context as it asks for the
  /// shortcut ([add]): the launcher pins it whenever the user confirms. A
  /// shortcut the user removes stays decided until the next start, which routes
  /// nothing that is not launched.
  ///
  /// A read that fails gives none: their launches then wait for this app half's
  /// routing, or are refused, rather than every request of the browser waiting
  /// on a launcher record.
  WebAppIsolationContextsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'webAppIsolationContextsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$webAppIsolationContextsHash();

  @$internal
  @override
  WebAppIsolationContexts create() => WebAppIsolationContexts();
}

String _$webAppIsolationContextsHash() =>
    r'01607ac756a11e4d0e5ec4e78e05feac82760872';

/// The isolation contexts of the web apps installed, which native launches
/// with no Dart call and no tab row: both routing snapshots count them decided
/// ([decideIsolationContexts]). Those of every profile: one installed in
/// another opens in this one once the user chooses to open it here, as a
/// context in no container.
///
/// Read from native's record of the installs, their launcher shortcuts. An
/// install goes through the app, which adds its context as it asks for the
/// shortcut ([add]): the launcher pins it whenever the user confirms. A
/// shortcut the user removes stays decided until the next start, which routes
/// nothing that is not launched.
///
/// A read that fails gives none: their launches then wait for this app half's
/// routing, or are refused, rather than every request of the browser waiting
/// on a launcher record.

abstract class _$WebAppIsolationContexts extends $AsyncNotifier<Set<String>> {
  FutureOr<Set<String>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AsyncValue<Set<String>>, Set<String>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<Set<String>>, Set<String>>,
              AsyncValue<Set<String>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// The isolated contexts both routing snapshots decided
/// ([decideIsolationContexts]): from the same tab rows and holds the
/// membership is read from ([IsolatedContextContainerMap]), the reservations of
/// opens in flight, and the installed web apps.
///
/// Loading until the rows, native's holds and the web apps are read: until
/// then a snapshot would leave out contexts it routes, and their traffic
/// would wait for a snapshot that may list them only after the deadline.

@ProviderFor(decidedIsolationContexts)
final decidedIsolationContextsProvider = DecidedIsolationContextsProvider._();

/// The isolated contexts both routing snapshots decided
/// ([decideIsolationContexts]): from the same tab rows and holds the
/// membership is read from ([IsolatedContextContainerMap]), the reservations of
/// opens in flight, and the installed web apps.
///
/// Loading until the rows, native's holds and the web apps are read: until
/// then a snapshot would leave out contexts it routes, and their traffic
/// would wait for a snapshot that may list them only after the deadline.

final class DecidedIsolationContextsProvider
    extends
        $FunctionalProvider<
          AsyncValue<DecidedIsolationContexts>,
          AsyncValue<DecidedIsolationContexts>,
          AsyncValue<DecidedIsolationContexts>
        >
    with $Provider<AsyncValue<DecidedIsolationContexts>> {
  /// The isolated contexts both routing snapshots decided
  /// ([decideIsolationContexts]): from the same tab rows and holds the
  /// membership is read from ([IsolatedContextContainerMap]), the reservations of
  /// opens in flight, and the installed web apps.
  ///
  /// Loading until the rows, native's holds and the web apps are read: until
  /// then a snapshot would leave out contexts it routes, and their traffic
  /// would wait for a snapshot that may list them only after the deadline.
  DecidedIsolationContextsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'decidedIsolationContextsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$decidedIsolationContextsHash();

  @$internal
  @override
  $ProviderElement<AsyncValue<DecidedIsolationContexts>> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  AsyncValue<DecidedIsolationContexts> create(Ref ref) {
    return decidedIsolationContexts(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(AsyncValue<DecidedIsolationContexts> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride:
          $SyncValueProvider<AsyncValue<DecidedIsolationContexts>>(value),
    );
  }
}

String _$decidedIsolationContextsHash() =>
    r'13e8f18b4957ecc36fc8365865edd2724ac07515';
