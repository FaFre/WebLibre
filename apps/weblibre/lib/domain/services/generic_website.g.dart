// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'generic_website.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// How lookups leave the device: through Gecko, for Secure DNS, when that is
/// their route, and through Dart's client otherwise ([RoutedFaviconTransport]).

@ProviderFor(faviconTransport)
final faviconTransportProvider = FaviconTransportProvider._();

/// How lookups leave the device: through Gecko, for Secure DNS, when that is
/// their route, and through Dart's client otherwise ([RoutedFaviconTransport]).

final class FaviconTransportProvider
    extends
        $FunctionalProvider<
          FaviconTransport,
          FaviconTransport,
          FaviconTransport
        >
    with $Provider<FaviconTransport> {
  /// How lookups leave the device: through Gecko, for Secure DNS, when that is
  /// their route, and through Dart's client otherwise ([RoutedFaviconTransport]).
  FaviconTransportProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'faviconTransportProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$faviconTransportHash();

  @$internal
  @override
  $ProviderElement<FaviconTransport> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  FaviconTransport create(Ref ref) {
    return faviconTransport(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(FaviconTransport value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<FaviconTransport>(value),
    );
  }
}

String _$faviconTransportHash() => r'92ef189ea2afdc5a687761a2931bdc7ccf140afa';

/// The resolver [lookup] asks, or null for [FaviconLookup.off], which asks
/// no one.

@ProviderFor(faviconResolver)
final faviconResolverProvider = FaviconResolverFamily._();

/// The resolver [lookup] asks, or null for [FaviconLookup.off], which asks
/// no one.

final class FaviconResolverProvider
    extends
        $FunctionalProvider<
          FaviconResolver?,
          FaviconResolver?,
          FaviconResolver?
        >
    with $Provider<FaviconResolver?> {
  /// The resolver [lookup] asks, or null for [FaviconLookup.off], which asks
  /// no one.
  FaviconResolverProvider._({
    required FaviconResolverFamily super.from,
    required FaviconLookup super.argument,
  }) : super(
         retry: null,
         name: r'faviconResolverProvider',
         isAutoDispose: false,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$faviconResolverHash();

  @override
  String toString() {
    return r'faviconResolverProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $ProviderElement<FaviconResolver?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  FaviconResolver? create(Ref ref) {
    final argument = this.argument as FaviconLookup;
    return faviconResolver(ref, argument);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(FaviconResolver? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<FaviconResolver?>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is FaviconResolverProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$faviconResolverHash() => r'f338fe308aaaaaa9d14cd5370374a32c1cb0bb00';

/// The resolver [lookup] asks, or null for [FaviconLookup.off], which asks
/// no one.

final class FaviconResolverFamily extends $Family
    with $FunctionalFamilyOverride<FaviconResolver?, FaviconLookup> {
  FaviconResolverFamily._()
    : super(
        retry: null,
        name: r'faviconResolverProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: false,
      );

  /// The resolver [lookup] asks, or null for [FaviconLookup.off], which asks
  /// no one.

  FaviconResolverProvider call(FaviconLookup lookup) =>
      FaviconResolverProvider._(argument: lookup, from: this);

  @override
  String toString() => r'faviconResolverProvider';
}

/// The favicon lookup choice once the settings have loaded; null before, when
/// no lookup runs whatever the stored choice is.

@ProviderFor(faviconLookupSetting)
final faviconLookupSettingProvider = FaviconLookupSettingProvider._();

/// The favicon lookup choice once the settings have loaded; null before, when
/// no lookup runs whatever the stored choice is.

final class FaviconLookupSettingProvider
    extends $FunctionalProvider<FaviconLookup?, FaviconLookup?, FaviconLookup?>
    with $Provider<FaviconLookup?> {
  /// The favicon lookup choice once the settings have loaded; null before, when
  /// no lookup runs whatever the stored choice is.
  FaviconLookupSettingProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'faviconLookupSettingProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$faviconLookupSettingHash();

  @$internal
  @override
  $ProviderElement<FaviconLookup?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  FaviconLookup? create(Ref ref) {
    return faviconLookupSetting(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(FaviconLookup? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<FaviconLookup?>(value),
    );
  }
}

String _$faviconLookupSettingHash() =>
    r'844a21d499849e56da9df77016700fcc190a1948';

@ProviderFor(geckoIconService)
final geckoIconServiceProvider = GeckoIconServiceProvider._();

final class GeckoIconServiceProvider
    extends
        $FunctionalProvider<
          GeckoIconService,
          GeckoIconService,
          GeckoIconService
        >
    with $Provider<GeckoIconService> {
  GeckoIconServiceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'geckoIconServiceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$geckoIconServiceHash();

  @$internal
  @override
  $ProviderElement<GeckoIconService> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  GeckoIconService create(Ref ref) {
    return geckoIconService(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(GeckoIconService value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<GeckoIconService>(value),
    );
  }
}

String _$geckoIconServiceHash() => r'e7d2862992c6dfaa031499de06c2d6af04e30fba';

@ProviderFor(GenericWebsiteService)
final genericWebsiteServiceProvider = GenericWebsiteServiceProvider._();

final class GenericWebsiteServiceProvider
    extends $NotifierProvider<GenericWebsiteService, void> {
  GenericWebsiteServiceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'genericWebsiteServiceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$genericWebsiteServiceHash();

  @$internal
  @override
  GenericWebsiteService create() => GenericWebsiteService();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(void value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<void>(value),
    );
  }
}

String _$genericWebsiteServiceHash() =>
    r'28e3daa39e61b1a62e97321f43edf3c45f3f78ae';

abstract class _$GenericWebsiteService extends $Notifier<void> {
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
