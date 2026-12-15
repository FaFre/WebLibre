// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'browser_reveal_requests.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// A reveal asked for by something without a screen of its own (a
/// notification tap), for the browser screen to carry out with `BrowserReveal`
/// (`useBrowserRevealRequests`): it is mounted under every screen pushed over
/// it.
///
/// One slot, the latest wins: every producer selects its tab before it asks,
/// so a newer request means a newer selection, and only that one is worth
/// showing.

@ProviderFor(BrowserRevealRequests)
final browserRevealRequestsProvider = BrowserRevealRequestsProvider._();

/// A reveal asked for by something without a screen of its own (a
/// notification tap), for the browser screen to carry out with `BrowserReveal`
/// (`useBrowserRevealRequests`): it is mounted under every screen pushed over
/// it.
///
/// One slot, the latest wins: every producer selects its tab before it asks,
/// so a newer request means a newer selection, and only that one is worth
/// showing.
final class BrowserRevealRequestsProvider
    extends $NotifierProvider<BrowserRevealRequests, BrowserRevealKind?> {
  /// A reveal asked for by something without a screen of its own (a
  /// notification tap), for the browser screen to carry out with `BrowserReveal`
  /// (`useBrowserRevealRequests`): it is mounted under every screen pushed over
  /// it.
  ///
  /// One slot, the latest wins: every producer selects its tab before it asks,
  /// so a newer request means a newer selection, and only that one is worth
  /// showing.
  BrowserRevealRequestsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'browserRevealRequestsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$browserRevealRequestsHash();

  @$internal
  @override
  BrowserRevealRequests create() => BrowserRevealRequests();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(BrowserRevealKind? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<BrowserRevealKind?>(value),
    );
  }
}

String _$browserRevealRequestsHash() =>
    r'80357f34f606e8c9ed1531255745760536d6d34a';

/// A reveal asked for by something without a screen of its own (a
/// notification tap), for the browser screen to carry out with `BrowserReveal`
/// (`useBrowserRevealRequests`): it is mounted under every screen pushed over
/// it.
///
/// One slot, the latest wins: every producer selects its tab before it asks,
/// so a newer request means a newer selection, and only that one is worth
/// showing.

abstract class _$BrowserRevealRequests extends $Notifier<BrowserRevealKind?> {
  BrowserRevealKind? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<BrowserRevealKind?, BrowserRevealKind?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<BrowserRevealKind?, BrowserRevealKind?>,
              BrowserRevealKind?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
