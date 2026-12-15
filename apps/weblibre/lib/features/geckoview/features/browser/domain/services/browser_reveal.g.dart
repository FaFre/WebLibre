// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'browser_reveal.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Brings the browser forward for a tab opened from outside the app (a link,
/// a notification), unless that would discard work or skip the lock or
/// onboarding.
///
/// It closes the browser's own sheets and goes to the browser, which
/// discards the screens over it, but never a protected one
/// ([protectedRouteNames]) and never a dialog on top. Callers reveal only
/// once their tab is open, and say so themselves when it is blocked.

@ProviderFor(BrowserReveal)
final browserRevealProvider = BrowserRevealProvider._();

/// Brings the browser forward for a tab opened from outside the app (a link,
/// a notification), unless that would discard work or skip the lock or
/// onboarding.
///
/// It closes the browser's own sheets and goes to the browser, which
/// discards the screens over it, but never a protected one
/// ([protectedRouteNames]) and never a dialog on top. Callers reveal only
/// once their tab is open, and say so themselves when it is blocked.
final class BrowserRevealProvider
    extends $NotifierProvider<BrowserReveal, void> {
  /// Brings the browser forward for a tab opened from outside the app (a link,
  /// a notification), unless that would discard work or skip the lock or
  /// onboarding.
  ///
  /// It closes the browser's own sheets and goes to the browser, which
  /// discards the screens over it, but never a protected one
  /// ([protectedRouteNames]) and never a dialog on top. Callers reveal only
  /// once their tab is open, and say so themselves when it is blocked.
  BrowserRevealProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'browserRevealProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$browserRevealHash();

  @$internal
  @override
  BrowserReveal create() => BrowserReveal();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(void value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<void>(value),
    );
  }
}

String _$browserRevealHash() => r'e2052f524520f4bf2c0aaa08f16f95f40913f39e';

/// Brings the browser forward for a tab opened from outside the app (a link,
/// a notification), unless that would discard work or skip the lock or
/// onboarding.
///
/// It closes the browser's own sheets and goes to the browser, which
/// discards the screens over it, but never a protected one
/// ([protectedRouteNames]) and never a dialog on top. Callers reveal only
/// once their tab is open, and say so themselves when it is blocked.

abstract class _$BrowserReveal extends $Notifier<void> {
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
