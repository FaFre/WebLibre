// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'last_filed_folder.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The folder a bookmark or folder was last saved or moved into, or null
/// before the first time.
///
/// Where quick add files a page and where the editor and the folder picker
/// start, so filing into the same folder twice does not mean finding it twice.
/// Only a write that succeeded sets it: confirming the picker and then
/// cancelling the editor leaves it as it was, and so does pinning a folder to
/// a module, which is a choice of what to show, not where to file.
///
/// It may name a folder that has since been deleted; every reader falls back
/// to Mobile then.

@ProviderFor(LastFiledBookmarkFolder)
final lastFiledBookmarkFolderProvider = LastFiledBookmarkFolderProvider._();

/// The folder a bookmark or folder was last saved or moved into, or null
/// before the first time.
///
/// Where quick add files a page and where the editor and the folder picker
/// start, so filing into the same folder twice does not mean finding it twice.
/// Only a write that succeeded sets it: confirming the picker and then
/// cancelling the editor leaves it as it was, and so does pinning a folder to
/// a module, which is a choice of what to show, not where to file.
///
/// It may name a folder that has since been deleted; every reader falls back
/// to Mobile then.
final class LastFiledBookmarkFolderProvider
    extends $NotifierProvider<LastFiledBookmarkFolder, String?> {
  /// The folder a bookmark or folder was last saved or moved into, or null
  /// before the first time.
  ///
  /// Where quick add files a page and where the editor and the folder picker
  /// start, so filing into the same folder twice does not mean finding it twice.
  /// Only a write that succeeded sets it: confirming the picker and then
  /// cancelling the editor leaves it as it was, and so does pinning a folder to
  /// a module, which is a choice of what to show, not where to file.
  ///
  /// It may name a folder that has since been deleted; every reader falls back
  /// to Mobile then.
  LastFiledBookmarkFolderProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'lastFiledBookmarkFolderProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$lastFiledBookmarkFolderHash();

  @$internal
  @override
  LastFiledBookmarkFolder create() => LastFiledBookmarkFolder();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String?>(value),
    );
  }
}

String _$lastFiledBookmarkFolderHash() =>
    r'be2f3ae79ed5cc266d8c1ab84309c4186837e2b6';

/// The folder a bookmark or folder was last saved or moved into, or null
/// before the first time.
///
/// Where quick add files a page and where the editor and the folder picker
/// start, so filing into the same folder twice does not mean finding it twice.
/// Only a write that succeeded sets it: confirming the picker and then
/// cancelling the editor leaves it as it was, and so does pinning a folder to
/// a module, which is a choice of what to show, not where to file.
///
/// It may name a folder that has since been deleted; every reader falls back
/// to Mobile then.

abstract class _$LastFiledBookmarkFolder extends $Notifier<String?> {
  String? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<String?, String?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<String?, String?>,
              String?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
