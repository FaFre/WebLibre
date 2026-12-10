// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'storage_owners.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The containers of the isolation groups of the web apps installed in this
/// profile, as they were when each was installed ([install]): none for
/// a new isolated context, the containers of its tabs for an inherited one.
/// [StorageOwners] goes by them for a group with no tab: an installed app's
/// window keeps its group with none for as long as the app is installed,
/// restarts included, and a tap on one of its notifications is checked
/// against the containers its pages took.
///
/// In the profile's own storage, so it names only this profile's installs:
/// the installed web apps' contexts ([WebAppIsolationContexts]) are those of
/// every profile and say nothing of their containers. Installs from before it
/// was kept have no entry, and their groups stay unknown while they have no
/// tab: their taps are refused rather than routed on a guess.
///
/// Kept when a group's data is deleted: the app's window opens it again, in
/// the containers recorded for the install. An entry of an app the user
/// removed routes nothing, as no notification of it comes any more.

@ProviderFor(InstalledWebAppStorages)
final installedWebAppStoragesProvider = InstalledWebAppStoragesProvider._();

/// The containers of the isolation groups of the web apps installed in this
/// profile, as they were when each was installed ([install]): none for
/// a new isolated context, the containers of its tabs for an inherited one.
/// [StorageOwners] goes by them for a group with no tab: an installed app's
/// window keeps its group with none for as long as the app is installed,
/// restarts included, and a tap on one of its notifications is checked
/// against the containers its pages took.
///
/// In the profile's own storage, so it names only this profile's installs:
/// the installed web apps' contexts ([WebAppIsolationContexts]) are those of
/// every profile and say nothing of their containers. Installs from before it
/// was kept have no entry, and their groups stay unknown while they have no
/// tab: their taps are refused rather than routed on a guess.
///
/// Kept when a group's data is deleted: the app's window opens it again, in
/// the containers recorded for the install. An entry of an app the user
/// removed routes nothing, as no notification of it comes any more.
final class InstalledWebAppStoragesProvider
    extends
        $AsyncNotifierProvider<
          InstalledWebAppStorages,
          Map<String, Set<String?>>
        > {
  /// The containers of the isolation groups of the web apps installed in this
  /// profile, as they were when each was installed ([install]): none for
  /// a new isolated context, the containers of its tabs for an inherited one.
  /// [StorageOwners] goes by them for a group with no tab: an installed app's
  /// window keeps its group with none for as long as the app is installed,
  /// restarts included, and a tap on one of its notifications is checked
  /// against the containers its pages took.
  ///
  /// In the profile's own storage, so it names only this profile's installs:
  /// the installed web apps' contexts ([WebAppIsolationContexts]) are those of
  /// every profile and say nothing of their containers. Installs from before it
  /// was kept have no entry, and their groups stay unknown while they have no
  /// tab: their taps are refused rather than routed on a guess.
  ///
  /// Kept when a group's data is deleted: the app's window opens it again, in
  /// the containers recorded for the install. An entry of an app the user
  /// removed routes nothing, as no notification of it comes any more.
  InstalledWebAppStoragesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'installedWebAppStoragesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$installedWebAppStoragesHash();

  @$internal
  @override
  InstalledWebAppStorages create() => InstalledWebAppStorages();
}

String _$installedWebAppStoragesHash() =>
    r'1e344f51a1ab2ae5f26122f4620904df0e7905cb';

/// The containers of the isolation groups of the web apps installed in this
/// profile, as they were when each was installed ([install]): none for
/// a new isolated context, the containers of its tabs for an inherited one.
/// [StorageOwners] goes by them for a group with no tab: an installed app's
/// window keeps its group with none for as long as the app is installed,
/// restarts included, and a tap on one of its notifications is checked
/// against the containers its pages took.
///
/// In the profile's own storage, so it names only this profile's installs:
/// the installed web apps' contexts ([WebAppIsolationContexts]) are those of
/// every profile and say nothing of their containers. Installs from before it
/// was kept have no entry, and their groups stay unknown while they have no
/// tab: their taps are refused rather than routed on a guess.
///
/// Kept when a group's data is deleted: the app's window opens it again, in
/// the containers recorded for the install. An entry of an app the user
/// removed routes nothing, as no notification of it comes any more.

abstract class _$InstalledWebAppStorages
    extends $AsyncNotifier<Map<String, Set<String?>>> {
  FutureOr<Map<String, Set<String?>>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref
            as $Ref<
              AsyncValue<Map<String, Set<String?>>>,
              Map<String, Set<String?>>
            >;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<
                AsyncValue<Map<String, Set<String?>>>,
                Map<String, Set<String?>>
              >,
              AsyncValue<Map<String, Set<String?>>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Which container a storage (session context) belongs to, for a page that
/// opens in it with nothing else to say: the page a notification's service
/// worker opens, or the page of a frozen web app window.

@ProviderFor(StorageOwners)
final storageOwnersProvider = StorageOwnersProvider._();

/// Which container a storage (session context) belongs to, for a page that
/// opens in it with nothing else to say: the page a notification's service
/// worker opens, or the page of a frozen web app window.
final class StorageOwnersProvider
    extends $NotifierProvider<StorageOwners, void> {
  /// Which container a storage (session context) belongs to, for a page that
  /// opens in it with nothing else to say: the page a notification's service
  /// worker opens, or the page of a frozen web app window.
  StorageOwnersProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'storageOwnersProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$storageOwnersHash();

  @$internal
  @override
  StorageOwners create() => StorageOwners();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(void value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<void>(value),
    );
  }
}

String _$storageOwnersHash() => r'0038c7a6d17b1e8e1892f4ece7d257967338a1f5';

/// Which container a storage (session context) belongs to, for a page that
/// opens in it with nothing else to say: the page a notification's service
/// worker opens, or the page of a frozen web app window.

abstract class _$StorageOwners extends $Notifier<void> {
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
