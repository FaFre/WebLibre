// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'edited_search_bar_buttons.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The search bar buttons as their settings screen shows and changes them.
///
/// The edit layer. A change shows at once: the stored settings follow a few
/// frames later, and until then a dropped row would jump back.

@ProviderFor(EditedSearchBarButtons)
final editedSearchBarButtonsProvider = EditedSearchBarButtonsProvider._();

/// The search bar buttons as their settings screen shows and changes them.
///
/// The edit layer. A change shows at once: the stored settings follow a few
/// frames later, and until then a dropped row would jump back.
final class EditedSearchBarButtonsProvider
    extends
        $NotifierProvider<EditedSearchBarButtons, List<SearchBarButtonEntry>> {
  /// The search bar buttons as their settings screen shows and changes them.
  ///
  /// The edit layer. A change shows at once: the stored settings follow a few
  /// frames later, and until then a dropped row would jump back.
  EditedSearchBarButtonsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'editedSearchBarButtonsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$editedSearchBarButtonsHash();

  @$internal
  @override
  EditedSearchBarButtons create() => EditedSearchBarButtons();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<SearchBarButtonEntry> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<SearchBarButtonEntry>>(value),
    );
  }
}

String _$editedSearchBarButtonsHash() =>
    r'575e5369d48eef305ab163a483d1126394504c81';

/// The search bar buttons as their settings screen shows and changes them.
///
/// The edit layer. A change shows at once: the stored settings follow a few
/// frames later, and until then a dropped row would jump back.

abstract class _$EditedSearchBarButtons
    extends $Notifier<List<SearchBarButtonEntry>> {
  List<SearchBarButtonEntry> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref
            as $Ref<List<SearchBarButtonEntry>, List<SearchBarButtonEntry>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<
                List<SearchBarButtonEntry>,
                List<SearchBarButtonEntry>
              >,
              List<SearchBarButtonEntry>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
