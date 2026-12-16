// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'saved_split_pairs.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(SavedSplitPairsNotifier)
@JsonPersist()
final savedSplitPairsProvider = SavedSplitPairsNotifierProvider._();

@JsonPersist()
final class SavedSplitPairsNotifierProvider
    extends $NotifierProvider<SavedSplitPairsNotifier, SavedSplitPairs> {
  SavedSplitPairsNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'savedSplitPairsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$savedSplitPairsNotifierHash();

  @$internal
  @override
  SavedSplitPairsNotifier create() => SavedSplitPairsNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SavedSplitPairs value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SavedSplitPairs>(value),
    );
  }
}

String _$savedSplitPairsNotifierHash() =>
    r'f4e81103f5106762329295e0ea603b363b336d11';

@JsonPersist()
abstract class _$SavedSplitPairsNotifierBase
    extends $Notifier<SavedSplitPairs> {
  SavedSplitPairs build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<SavedSplitPairs, SavedSplitPairs>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<SavedSplitPairs, SavedSplitPairs>,
              SavedSplitPairs,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Saves the split pair whenever it changes, and brings the saved ones back
/// once the engine has restored its tabs.
///
/// Started with the browser (`SplitViewHost`) rather than by the controller,
/// so a widget that only shows membership opens no database.

@ProviderFor(splitViewPersistence)
final splitViewPersistenceProvider = SplitViewPersistenceProvider._();

/// Saves the split pair whenever it changes, and brings the saved ones back
/// once the engine has restored its tabs.
///
/// Started with the browser (`SplitViewHost`) rather than by the controller,
/// so a widget that only shows membership opens no database.

final class SplitViewPersistenceProvider
    extends $FunctionalProvider<void, void, void>
    with $Provider<void> {
  /// Saves the split pair whenever it changes, and brings the saved ones back
  /// once the engine has restored its tabs.
  ///
  /// Started with the browser (`SplitViewHost`) rather than by the controller,
  /// so a widget that only shows membership opens no database.
  SplitViewPersistenceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'splitViewPersistenceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$splitViewPersistenceHash();

  @$internal
  @override
  $ProviderElement<void> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  void create(Ref ref) {
    return splitViewPersistence(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(void value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<void>(value),
    );
  }
}

String _$splitViewPersistenceHash() =>
    r'9d8c85395f03320def02f25f4eead6e0b854fdc4';

// **************************************************************************
// JsonGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
abstract class _$SavedSplitPairsNotifier extends _$SavedSplitPairsNotifierBase {
  /// The default key used by [persist].
  String get key {
    const resolvedKey = "SavedSplitPairsNotifier";
    return resolvedKey;
  }

  /// A variant of [persist], for JSON-specific encoding.
  ///
  /// You can override [key] to customize the key used for storage.
  PersistResult persist(
    FutureOr<Storage<String, String>> storage, {
    String? key,
    String Function(SavedSplitPairs state)? encode,
    SavedSplitPairs Function(String encoded)? decode,
    StorageOptions options = const StorageOptions(),
  }) {
    return NotifierPersistX(this).persist<String, String>(
      storage,
      key: key ?? this.key,
      encode: encode ?? $jsonCodex.encode,
      decode:
          decode ??
          (encoded) {
            final e = $jsonCodex.decode(encoded);
            return SavedSplitPairs.fromJson(e as Map<String, Object?>);
          },
      options: options,
    );
  }
}
