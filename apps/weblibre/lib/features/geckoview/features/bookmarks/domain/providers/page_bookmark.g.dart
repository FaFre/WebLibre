// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'page_bookmark.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The address a bookmark of [tabId]'s page is saved under: the source of a
/// sandbox-captured page, otherwise the tab's own address.
///
/// Every place that adds, finds or removes the page's bookmark (the menu, the
/// toolbar, gestures and shortcuts, Small Web) asks this, so they agree on
/// whether the page is bookmarked.

@ProviderFor(pageBookmarkUrl)
final pageBookmarkUrlProvider = PageBookmarkUrlFamily._();

/// The address a bookmark of [tabId]'s page is saved under: the source of a
/// sandbox-captured page, otherwise the tab's own address.
///
/// Every place that adds, finds or removes the page's bookmark (the menu, the
/// toolbar, gestures and shortcuts, Small Web) asks this, so they agree on
/// whether the page is bookmarked.

final class PageBookmarkUrlProvider
    extends $FunctionalProvider<Uri?, Uri?, Uri?>
    with $Provider<Uri?> {
  /// The address a bookmark of [tabId]'s page is saved under: the source of a
  /// sandbox-captured page, otherwise the tab's own address.
  ///
  /// Every place that adds, finds or removes the page's bookmark (the menu, the
  /// toolbar, gestures and shortcuts, Small Web) asks this, so they agree on
  /// whether the page is bookmarked.
  PageBookmarkUrlProvider._({
    required PageBookmarkUrlFamily super.from,
    required String? super.argument,
  }) : super(
         retry: null,
         name: r'pageBookmarkUrlProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$pageBookmarkUrlHash();

  @override
  String toString() {
    return r'pageBookmarkUrlProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $ProviderElement<Uri?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  Uri? create(Ref ref) {
    final argument = this.argument as String?;
    return pageBookmarkUrl(ref, argument);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Uri? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Uri?>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is PageBookmarkUrlProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$pageBookmarkUrlHash() => r'544289ed1c0a25c42c7a72b3f88c9544eeb5fd66';

/// The address a bookmark of [tabId]'s page is saved under: the source of a
/// sandbox-captured page, otherwise the tab's own address.
///
/// Every place that adds, finds or removes the page's bookmark (the menu, the
/// toolbar, gestures and shortcuts, Small Web) asks this, so they agree on
/// whether the page is bookmarked.

final class PageBookmarkUrlFamily extends $Family
    with $FunctionalFamilyOverride<Uri?, String?> {
  PageBookmarkUrlFamily._()
    : super(
        retry: null,
        name: r'pageBookmarkUrlProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The address a bookmark of [tabId]'s page is saved under: the source of a
  /// sandbox-captured page, otherwise the tab's own address.
  ///
  /// Every place that adds, finds or removes the page's bookmark (the menu, the
  /// toolbar, gestures and shortcuts, Small Web) asks this, so they agree on
  /// whether the page is bookmarked.

  PageBookmarkUrlProvider call(String? tabId) =>
      PageBookmarkUrlProvider._(argument: tabId, from: this);

  @override
  String toString() => r'pageBookmarkUrlProvider';
}

/// Whether [tabId]'s page ([pageBookmarkUrl]) is bookmarked; null until
/// storage has said.
///
/// Answered by a storage lookup keyed on the URL, so it does not depend on the
/// whole bookmark tree being in memory. Until it settles an existing bookmark
/// is indistinguishable from none: a toggle that took null for "not
/// bookmarked" could add a second copy.

@ProviderFor(pageBookmarked)
final pageBookmarkedProvider = PageBookmarkedFamily._();

/// Whether [tabId]'s page ([pageBookmarkUrl]) is bookmarked; null until
/// storage has said.
///
/// Answered by a storage lookup keyed on the URL, so it does not depend on the
/// whole bookmark tree being in memory. Until it settles an existing bookmark
/// is indistinguishable from none: a toggle that took null for "not
/// bookmarked" could add a second copy.

final class PageBookmarkedProvider
    extends $FunctionalProvider<bool?, bool?, bool?>
    with $Provider<bool?> {
  /// Whether [tabId]'s page ([pageBookmarkUrl]) is bookmarked; null until
  /// storage has said.
  ///
  /// Answered by a storage lookup keyed on the URL, so it does not depend on the
  /// whole bookmark tree being in memory. Until it settles an existing bookmark
  /// is indistinguishable from none: a toggle that took null for "not
  /// bookmarked" could add a second copy.
  PageBookmarkedProvider._({
    required PageBookmarkedFamily super.from,
    required String? super.argument,
  }) : super(
         retry: null,
         name: r'pageBookmarkedProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$pageBookmarkedHash();

  @override
  String toString() {
    return r'pageBookmarkedProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $ProviderElement<bool?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool? create(Ref ref) {
    final argument = this.argument as String?;
    return pageBookmarked(ref, argument);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool?>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is PageBookmarkedProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$pageBookmarkedHash() => r'42c904978d27582c615308403dfed5d5292b74e9';

/// Whether [tabId]'s page ([pageBookmarkUrl]) is bookmarked; null until
/// storage has said.
///
/// Answered by a storage lookup keyed on the URL, so it does not depend on the
/// whole bookmark tree being in memory. Until it settles an existing bookmark
/// is indistinguishable from none: a toggle that took null for "not
/// bookmarked" could add a second copy.

final class PageBookmarkedFamily extends $Family
    with $FunctionalFamilyOverride<bool?, String?> {
  PageBookmarkedFamily._()
    : super(
        retry: null,
        name: r'pageBookmarkedProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Whether [tabId]'s page ([pageBookmarkUrl]) is bookmarked; null until
  /// storage has said.
  ///
  /// Answered by a storage lookup keyed on the URL, so it does not depend on the
  /// whole bookmark tree being in memory. Until it settles an existing bookmark
  /// is indistinguishable from none: a toggle that took null for "not
  /// bookmarked" could add a second copy.

  PageBookmarkedProvider call(String? tabId) =>
      PageBookmarkedProvider._(argument: tabId, from: this);

  @override
  String toString() => r'pageBookmarkedProvider';
}
