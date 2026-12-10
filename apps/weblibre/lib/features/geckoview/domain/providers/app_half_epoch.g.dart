// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_half_epoch.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// This app half's [AppHalfEpoch], for as long as its provider container
/// lives: keepAlive and built from nothing, so it never rebuilds. A
/// container that replaces this one is a new app half, and asks anew.
///
/// Tests replace it with one that asks a fake native shared by every Dart
/// run of one test, as native is by every app half of a process.

@ProviderFor(appHalfEpoch)
final appHalfEpochProvider = AppHalfEpochProvider._();

/// This app half's [AppHalfEpoch], for as long as its provider container
/// lives: keepAlive and built from nothing, so it never rebuilds. A
/// container that replaces this one is a new app half, and asks anew.
///
/// Tests replace it with one that asks a fake native shared by every Dart
/// run of one test, as native is by every app half of a process.

final class AppHalfEpochProvider
    extends $FunctionalProvider<AppHalfEpoch, AppHalfEpoch, AppHalfEpoch>
    with $Provider<AppHalfEpoch> {
  /// This app half's [AppHalfEpoch], for as long as its provider container
  /// lives: keepAlive and built from nothing, so it never rebuilds. A
  /// container that replaces this one is a new app half, and asks anew.
  ///
  /// Tests replace it with one that asks a fake native shared by every Dart
  /// run of one test, as native is by every app half of a process.
  AppHalfEpochProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'appHalfEpochProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$appHalfEpochHash();

  @$internal
  @override
  $ProviderElement<AppHalfEpoch> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  AppHalfEpoch create(Ref ref) {
    return appHalfEpoch(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(AppHalfEpoch value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<AppHalfEpoch>(value),
    );
  }
}

String _$appHalfEpochHash() => r'18f827b652a748484a7bbc9e7872369f442a9ad0';
