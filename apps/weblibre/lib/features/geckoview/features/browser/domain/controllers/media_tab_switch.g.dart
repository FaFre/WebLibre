// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'media_tab_switch.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Shows the tab a tap on the media notification is for (#738): selects it,
/// then asks the browser screen to come forward ([BrowserRevealRequests]),
/// as Fenix's `OpenSpecificTabIntentProcessor` opens the browser on it.
///
/// Through [TabRepository.selectTab], not natively, so that the tab's proxy
/// routing is checked, and its container comes back when it is the selected
/// tab already (#667). A tab Gecko no longer lists (closed, or another
/// profile's) leaves the user where they are.
///
/// Watched during app initialization, before the intent bus delivers, as
/// every consumer of `allIntents` is.

@ProviderFor(mediaTabSwitchController)
final mediaTabSwitchControllerProvider = MediaTabSwitchControllerProvider._();

/// Shows the tab a tap on the media notification is for (#738): selects it,
/// then asks the browser screen to come forward ([BrowserRevealRequests]),
/// as Fenix's `OpenSpecificTabIntentProcessor` opens the browser on it.
///
/// Through [TabRepository.selectTab], not natively, so that the tab's proxy
/// routing is checked, and its container comes back when it is the selected
/// tab already (#667). A tab Gecko no longer lists (closed, or another
/// profile's) leaves the user where they are.
///
/// Watched during app initialization, before the intent bus delivers, as
/// every consumer of `allIntents` is.

final class MediaTabSwitchControllerProvider
    extends $FunctionalProvider<void, void, void>
    with $Provider<void> {
  /// Shows the tab a tap on the media notification is for (#738): selects it,
  /// then asks the browser screen to come forward ([BrowserRevealRequests]),
  /// as Fenix's `OpenSpecificTabIntentProcessor` opens the browser on it.
  ///
  /// Through [TabRepository.selectTab], not natively, so that the tab's proxy
  /// routing is checked, and its container comes back when it is the selected
  /// tab already (#667). A tab Gecko no longer lists (closed, or another
  /// profile's) leaves the user where they are.
  ///
  /// Watched during app initialization, before the intent bus delivers, as
  /// every consumer of `allIntents` is.
  MediaTabSwitchControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'mediaTabSwitchControllerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$mediaTabSwitchControllerHash();

  @$internal
  @override
  $ProviderElement<void> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  void create(Ref ref) {
    return mediaTabSwitchController(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(void value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<void>(value),
    );
  }
}

String _$mediaTabSwitchControllerHash() =>
    r'9bd4772154ee2b72b69b5a0af4d1bc50bdc38760';
