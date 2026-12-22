// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'search_bar_button.dart';

// **************************************************************************
// CopyWithGenerator
// **************************************************************************

abstract class _$SearchBarButtonEntryCWProxy {
  SearchBarButtonEntry visible(bool visible);

  /// Creates a new instance with the provided field values.
  /// Omitted fields keep their values; explicit `null` clears nullable fields.
  /// The public API rejects `null` for non-nullable fields. To update a single field use `SearchBarButtonEntry(...).copyWith.fieldName(value)`.
  ///
  /// Example:
  /// ```dart
  /// SearchBarButtonEntry(...).copyWith(id: 12, name: "My name")
  /// ```
  SearchBarButtonEntry call({bool visible});
}

/// Callable proxy for `copyWith` functionality.
/// Use as `instanceOfSearchBarButtonEntry.copyWith(...)` or call `instanceOfSearchBarButtonEntry.copyWith.fieldName(value)` for a single field.
class _$SearchBarButtonEntryCWProxyImpl
    implements _$SearchBarButtonEntryCWProxy {
  const _$SearchBarButtonEntryCWProxyImpl(this._value);

  final SearchBarButtonEntry _value;

  @override
  SearchBarButtonEntry visible(bool visible) => call(visible: visible);

  /// Creates a new instance with the provided field values.
  /// Omitted fields keep their values; explicit `null` clears nullable fields.
  /// The public API rejects `null` for non-nullable fields. To update a single field use `SearchBarButtonEntry(...).copyWith.fieldName(value)`.
  ///
  /// Example:
  /// ```dart
  /// SearchBarButtonEntry(...).copyWith(id: 12, name: "My name")
  /// ```
  @override
  SearchBarButtonEntry call({Object? visible = const $CopyWithPlaceholder()}) {
    return SearchBarButtonEntry(
      button: _value.button,
      visible: visible == const $CopyWithPlaceholder() || visible == null
          ? _value.visible
          // ignore: cast_nullable_to_non_nullable
          : visible as bool,
    );
  }
}

extension $SearchBarButtonEntryCopyWith on SearchBarButtonEntry {
  /// Returns a callable class used to build a new instance with modified fields.
  /// Example: `instanceOfSearchBarButtonEntry.copyWith(...)` or `instanceOfSearchBarButtonEntry.copyWith.fieldName(...)`.
  // ignore: library_private_types_in_public_api
  _$SearchBarButtonEntryCWProxy get copyWith =>
      _$SearchBarButtonEntryCWProxyImpl(this);
}

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

SearchBarButtonEntry _$SearchBarButtonEntryFromJson(
  Map<String, dynamic> json,
) => SearchBarButtonEntry(
  button: $enumDecode(_$SearchBarButtonEnumMap, json['button']),
  visible: json['visible'] as bool,
);

Map<String, dynamic> _$SearchBarButtonEntryToJson(
  SearchBarButtonEntry instance,
) => <String, dynamic>{
  'button': _$SearchBarButtonEnumMap[instance.button]!,
  'visible': instance.visible,
};

const _$SearchBarButtonEnumMap = {
  SearchBarButton.scanQrCode: 'scanQrCode',
  SearchBarButton.voiceSearch: 'voiceSearch',
};
