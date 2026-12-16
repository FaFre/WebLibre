// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'saved_split_pairs.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

SavedSplitPairs _$SavedSplitPairsFromJson(Map<String, dynamic> json) =>
    SavedSplitPairs(
      current: json['current'] == null
          ? null
          : SplitPair.fromJson(json['current'] as Map<String, dynamic>),
      remembered:
          (json['remembered'] as List<dynamic>?)
              ?.map((e) => SplitPair.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
    );

Map<String, dynamic> _$SavedSplitPairsToJson(SavedSplitPairs instance) =>
    <String, dynamic>{
      'current': instance.current?.toJson(),
      'remembered': instance.remembered.map((e) => e.toJson()).toList(),
    };
