// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'bookmarks.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The storage behind [BookmarksRepository]; overridden in tests with an
/// in-memory one.

@ProviderFor(geckoBookmarksService)
final geckoBookmarksServiceProvider = GeckoBookmarksServiceProvider._();

/// The storage behind [BookmarksRepository]; overridden in tests with an
/// in-memory one.

final class GeckoBookmarksServiceProvider
    extends
        $FunctionalProvider<
          GeckoBookmarksService,
          GeckoBookmarksService,
          GeckoBookmarksService
        >
    with $Provider<GeckoBookmarksService> {
  /// The storage behind [BookmarksRepository]; overridden in tests with an
  /// in-memory one.
  GeckoBookmarksServiceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'geckoBookmarksServiceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$geckoBookmarksServiceHash();

  @$internal
  @override
  $ProviderElement<GeckoBookmarksService> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  GeckoBookmarksService create(Ref ref) {
    return geckoBookmarksService(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(GeckoBookmarksService value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<GeckoBookmarksService>(value),
    );
  }
}

String _$geckoBookmarksServiceHash() =>
    r'46a3d45cf121f3c49315e0fdc19d338f9755042c';

@ProviderFor(BookmarksRepository)
final bookmarksRepositoryProvider = BookmarksRepositoryProvider._();

final class BookmarksRepositoryProvider
    extends $NotifierProvider<BookmarksRepository, int> {
  BookmarksRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'bookmarksRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$bookmarksRepositoryHash();

  @$internal
  @override
  BookmarksRepository create() => BookmarksRepository();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(int value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<int>(value),
    );
  }
}

String _$bookmarksRepositoryHash() =>
    r'4ffd45f2e2748d9851ba7e5759a847cc7209c989';

abstract class _$BookmarksRepository extends $Notifier<int> {
  int build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<int, int>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<int, int>,
              int,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
