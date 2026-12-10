// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'bookmark_module_folder.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The folder the Bookmarks module of [surface] shows; Mobile until one is
/// chosen.
///
/// Its own setting, not the folder last filed into: what a page shows is a
/// choice the user made once, while filing moves on with every save. Kept
/// forever, unlike the two days `persist()` keeps a value by default, since
/// the whole point is that the folder is still there next week.
///
/// "Reset to Defaults" on the surface leaves it alone. The reset hides the
/// module anyway, and showing it again should bring back the folder it had.
/// The folder may since have been deleted; the module then says so and
/// offers to choose another.

@ProviderFor(BookmarkModuleFolder)
final bookmarkModuleFolderProvider = BookmarkModuleFolderFamily._();

/// The folder the Bookmarks module of [surface] shows; Mobile until one is
/// chosen.
///
/// Its own setting, not the folder last filed into: what a page shows is a
/// choice the user made once, while filing moves on with every save. Kept
/// forever, unlike the two days `persist()` keeps a value by default, since
/// the whole point is that the folder is still there next week.
///
/// "Reset to Defaults" on the surface leaves it alone. The reset hides the
/// module anyway, and showing it again should bring back the folder it had.
/// The folder may since have been deleted; the module then says so and
/// offers to choose another.
final class BookmarkModuleFolderProvider
    extends $NotifierProvider<BookmarkModuleFolder, String> {
  /// The folder the Bookmarks module of [surface] shows; Mobile until one is
  /// chosen.
  ///
  /// Its own setting, not the folder last filed into: what a page shows is a
  /// choice the user made once, while filing moves on with every save. Kept
  /// forever, unlike the two days `persist()` keeps a value by default, since
  /// the whole point is that the folder is still there next week.
  ///
  /// "Reset to Defaults" on the surface leaves it alone. The reset hides the
  /// module anyway, and showing it again should bring back the folder it had.
  /// The folder may since have been deleted; the module then says so and
  /// offers to choose another.
  BookmarkModuleFolderProvider._({
    required BookmarkModuleFolderFamily super.from,
    required ModuleSurface super.argument,
  }) : super(
         retry: null,
         name: r'bookmarkModuleFolderProvider',
         isAutoDispose: false,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$bookmarkModuleFolderHash();

  @override
  String toString() {
    return r'bookmarkModuleFolderProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  BookmarkModuleFolder create() => BookmarkModuleFolder();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is BookmarkModuleFolderProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$bookmarkModuleFolderHash() =>
    r'99f9ed8117abe31400b9012d0dce6fa92d5a1178';

/// The folder the Bookmarks module of [surface] shows; Mobile until one is
/// chosen.
///
/// Its own setting, not the folder last filed into: what a page shows is a
/// choice the user made once, while filing moves on with every save. Kept
/// forever, unlike the two days `persist()` keeps a value by default, since
/// the whole point is that the folder is still there next week.
///
/// "Reset to Defaults" on the surface leaves it alone. The reset hides the
/// module anyway, and showing it again should bring back the folder it had.
/// The folder may since have been deleted; the module then says so and
/// offers to choose another.

final class BookmarkModuleFolderFamily extends $Family
    with
        $ClassFamilyOverride<
          BookmarkModuleFolder,
          String,
          String,
          String,
          ModuleSurface
        > {
  BookmarkModuleFolderFamily._()
    : super(
        retry: null,
        name: r'bookmarkModuleFolderProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: false,
      );

  /// The folder the Bookmarks module of [surface] shows; Mobile until one is
  /// chosen.
  ///
  /// Its own setting, not the folder last filed into: what a page shows is a
  /// choice the user made once, while filing moves on with every save. Kept
  /// forever, unlike the two days `persist()` keeps a value by default, since
  /// the whole point is that the folder is still there next week.
  ///
  /// "Reset to Defaults" on the surface leaves it alone. The reset hides the
  /// module anyway, and showing it again should bring back the folder it had.
  /// The folder may since have been deleted; the module then says so and
  /// offers to choose another.

  BookmarkModuleFolderProvider call(ModuleSurface surface) =>
      BookmarkModuleFolderProvider._(argument: surface, from: this);

  @override
  String toString() => r'bookmarkModuleFolderProvider';
}

/// The folder the Bookmarks module of [surface] shows; Mobile until one is
/// chosen.
///
/// Its own setting, not the folder last filed into: what a page shows is a
/// choice the user made once, while filing moves on with every save. Kept
/// forever, unlike the two days `persist()` keeps a value by default, since
/// the whole point is that the folder is still there next week.
///
/// "Reset to Defaults" on the surface leaves it alone. The reset hides the
/// module anyway, and showing it again should bring back the folder it had.
/// The folder may since have been deleted; the module then says so and
/// offers to choose another.

abstract class _$BookmarkModuleFolder extends $Notifier<String> {
  late final _$args = ref.$arg as ModuleSurface;
  ModuleSurface get surface => _$args;

  String build(ModuleSurface surface);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<String, String>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<String, String>,
              String,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}
