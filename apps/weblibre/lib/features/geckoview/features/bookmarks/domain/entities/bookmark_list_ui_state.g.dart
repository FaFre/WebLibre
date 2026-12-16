// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'bookmark_list_ui_state.dart';

// **************************************************************************
// CopyWithGenerator
// **************************************************************************

abstract class _$BookmarkListUiStateCWProxy {
  BookmarkListUiState sortType(BookmarkSortType sortType);

  BookmarkListUiState foldersOnly(bool foldersOnly);

  BookmarkListUiState hideEmptyRoots(bool hideEmptyRoots);

  BookmarkListUiState expandedGuids(Set<String> expandedGuids);

  /// Creates a new instance with the provided field values.
  /// Omitted fields keep their values; explicit `null` clears nullable fields.
  /// The public API rejects `null` for non-nullable fields. To update a single field use `BookmarkListUiState(...).copyWith.fieldName(value)`.
  ///
  /// Example:
  /// ```dart
  /// BookmarkListUiState(...).copyWith(id: 12, name: "My name")
  /// ```
  BookmarkListUiState call({
    BookmarkSortType sortType,
    bool foldersOnly,
    bool hideEmptyRoots,
    Set<String> expandedGuids,
  });
}

/// Callable proxy for `copyWith` functionality.
/// Use as `instanceOfBookmarkListUiState.copyWith(...)` or call `instanceOfBookmarkListUiState.copyWith.fieldName(value)` for a single field.
class _$BookmarkListUiStateCWProxyImpl implements _$BookmarkListUiStateCWProxy {
  const _$BookmarkListUiStateCWProxyImpl(this._value);

  final BookmarkListUiState _value;

  @override
  BookmarkListUiState sortType(BookmarkSortType sortType) =>
      call(sortType: sortType);

  @override
  BookmarkListUiState foldersOnly(bool foldersOnly) =>
      call(foldersOnly: foldersOnly);

  @override
  BookmarkListUiState hideEmptyRoots(bool hideEmptyRoots) =>
      call(hideEmptyRoots: hideEmptyRoots);

  @override
  BookmarkListUiState expandedGuids(Set<String> expandedGuids) =>
      call(expandedGuids: expandedGuids);

  /// Creates a new instance with the provided field values.
  /// Omitted fields keep their values; explicit `null` clears nullable fields.
  /// The public API rejects `null` for non-nullable fields. To update a single field use `BookmarkListUiState(...).copyWith.fieldName(value)`.
  ///
  /// Example:
  /// ```dart
  /// BookmarkListUiState(...).copyWith(id: 12, name: "My name")
  /// ```
  @override
  BookmarkListUiState call({
    Object? sortType = const $CopyWithPlaceholder(),
    Object? foldersOnly = const $CopyWithPlaceholder(),
    Object? hideEmptyRoots = const $CopyWithPlaceholder(),
    Object? expandedGuids = const $CopyWithPlaceholder(),
  }) {
    return BookmarkListUiState(
      sortType: sortType == const $CopyWithPlaceholder() || sortType == null
          ? _value.sortType
          // ignore: cast_nullable_to_non_nullable
          : sortType as BookmarkSortType,
      foldersOnly:
          foldersOnly == const $CopyWithPlaceholder() || foldersOnly == null
          ? _value.foldersOnly
          // ignore: cast_nullable_to_non_nullable
          : foldersOnly as bool,
      hideEmptyRoots:
          hideEmptyRoots == const $CopyWithPlaceholder() ||
              hideEmptyRoots == null
          ? _value.hideEmptyRoots
          // ignore: cast_nullable_to_non_nullable
          : hideEmptyRoots as bool,
      expandedGuids:
          expandedGuids == const $CopyWithPlaceholder() || expandedGuids == null
          ? _value.expandedGuids
          // ignore: cast_nullable_to_non_nullable
          : expandedGuids as Set<String>,
    );
  }
}

extension $BookmarkListUiStateCopyWith on BookmarkListUiState {
  /// Returns a callable class used to build a new instance with modified fields.
  /// Example: `instanceOfBookmarkListUiState.copyWith(...)` or `instanceOfBookmarkListUiState.copyWith.fieldName(...)`.
  // ignore: library_private_types_in_public_api
  _$BookmarkListUiStateCWProxy get copyWith =>
      _$BookmarkListUiStateCWProxyImpl(this);
}

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

BookmarkListUiState _$BookmarkListUiStateFromJson(Map<String, dynamic> json) =>
    BookmarkListUiState(
      sortType:
          $enumDecodeNullable(_$BookmarkSortTypeEnumMap, json['sortType']) ??
          BookmarkSortType.manual,
      foldersOnly: json['foldersOnly'] as bool? ?? false,
      hideEmptyRoots: json['hideEmptyRoots'] as bool? ?? true,
      expandedGuids:
          (json['expandedGuids'] as List<dynamic>?)
              ?.map((e) => e as String)
              .toSet() ??
          {},
    );

Map<String, dynamic> _$BookmarkListUiStateToJson(
  BookmarkListUiState instance,
) => <String, dynamic>{
  'sortType': _$BookmarkSortTypeEnumMap[instance.sortType]!,
  'foldersOnly': instance.foldersOnly,
  'hideEmptyRoots': instance.hideEmptyRoots,
  'expandedGuids': instance.expandedGuids.toList(),
};

const _$BookmarkSortTypeEnumMap = {
  BookmarkSortType.manual: 'manual',
  BookmarkSortType.titleAsc: 'titleAsc',
  BookmarkSortType.titleDesc: 'titleDesc',
  BookmarkSortType.urlAsc: 'urlAsc',
  BookmarkSortType.urlDesc: 'urlDesc',
  BookmarkSortType.dateAddedDesc: 'dateAddedDesc',
  BookmarkSortType.dateAddedAsc: 'dateAddedAsc',
};
