// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'last_delete_data_selection.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// What was ticked the last time Delete was tapped in "Delete Browsing Data";
/// empty before the first time (#719). Kept when the deletion failed, so the
/// same choice can be tried again.
///
/// Only a choice to start from: the sheet still deletes nothing until it is
/// confirmed. Not the automatic deletion
/// ([GeneralSettings.autoDeleteBrowsingData]), which is a setting of its own.

@ProviderFor(LastDeleteDataSelection)
final lastDeleteDataSelectionProvider = LastDeleteDataSelectionProvider._();

/// What was ticked the last time Delete was tapped in "Delete Browsing Data";
/// empty before the first time (#719). Kept when the deletion failed, so the
/// same choice can be tried again.
///
/// Only a choice to start from: the sheet still deletes nothing until it is
/// confirmed. Not the automatic deletion
/// ([GeneralSettings.autoDeleteBrowsingData]), which is a setting of its own.
final class LastDeleteDataSelectionProvider
    extends
        $NotifierProvider<
          LastDeleteDataSelection,
          Set<DeleteBrowsingDataType>
        > {
  /// What was ticked the last time Delete was tapped in "Delete Browsing Data";
  /// empty before the first time (#719). Kept when the deletion failed, so the
  /// same choice can be tried again.
  ///
  /// Only a choice to start from: the sheet still deletes nothing until it is
  /// confirmed. Not the automatic deletion
  /// ([GeneralSettings.autoDeleteBrowsingData]), which is a setting of its own.
  LastDeleteDataSelectionProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'lastDeleteDataSelectionProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$lastDeleteDataSelectionHash();

  @$internal
  @override
  LastDeleteDataSelection create() => LastDeleteDataSelection();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Set<DeleteBrowsingDataType> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Set<DeleteBrowsingDataType>>(value),
    );
  }
}

String _$lastDeleteDataSelectionHash() =>
    r'6ebcca7599f7a8f8e7d71e5a7e33d3dd1eab764b';

/// What was ticked the last time Delete was tapped in "Delete Browsing Data";
/// empty before the first time (#719). Kept when the deletion failed, so the
/// same choice can be tried again.
///
/// Only a choice to start from: the sheet still deletes nothing until it is
/// confirmed. Not the automatic deletion
/// ([GeneralSettings.autoDeleteBrowsingData]), which is a setting of its own.

abstract class _$LastDeleteDataSelection
    extends $Notifier<Set<DeleteBrowsingDataType>> {
  Set<DeleteBrowsingDataType> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref
            as $Ref<Set<DeleteBrowsingDataType>, Set<DeleteBrowsingDataType>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<
                Set<DeleteBrowsingDataType>,
                Set<DeleteBrowsingDataType>
              >,
              Set<DeleteBrowsingDataType>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
