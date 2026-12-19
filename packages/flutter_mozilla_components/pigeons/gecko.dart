/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

import 'package:pigeon/pigeon.dart';

/// Translation options that map to the Gecko Translations Options.
///
/// @property downloadModel If the necessary models should be downloaded on request. If false, then
/// the translation will not complete and throw an exception if the models are not already available.
class TranslationOptions {
  final bool downloadModel;

  TranslationOptions({this.downloadModel = true});
}

/// A language supported by the translation engine.
class TranslationLanguage {
  final String code;
  final String localizedDisplayName;

  TranslationLanguage({required this.code, required this.localizedDisplayName});
}

/// Detected languages for a page.
class TranslationDetectedLanguages {
  final String? documentLangTag;
  final bool? supportedDocumentLang;
  final String? userPreferredLangTag;

  TranslationDetectedLanguages({
    this.documentLangTag,
    this.supportedDocumentLang,
    this.userPreferredLangTag,
  });
}

/// A from/to language pair for translation.
class TranslationPair {
  final String fromLanguage;
  final String toLanguage;

  TranslationPair({required this.fromLanguage, required this.toLanguage});
}

/// Browser-level translation engine state (global).
class TranslationEngineStateData {
  final bool? isEngineSupported;
  final List<TranslationLanguage?>? fromLanguages;
  final List<TranslationLanguage?>? toLanguages;

  TranslationEngineStateData({
    this.isEngineSupported,
    this.fromLanguages,
    this.toLanguages,
  });
}

/// Per-tab translation state.
class TabTranslationStateData {
  final String tabId;
  final bool isTranslated;
  final bool isTranslateProcessing;
  final bool isOfferTranslate;
  final bool isExpectedTranslate;
  final String? detectedLanguageCode;
  final String? userPreferredLanguageCode;
  final String? requestedFromLanguage;
  final String? requestedToLanguage;
  final String? translationErrorName;
  final bool? displayError;

  TabTranslationStateData({
    required this.tabId,
    required this.isTranslated,
    required this.isTranslateProcessing,
    required this.isOfferTranslate,
    required this.isExpectedTranslate,
    this.detectedLanguageCode,
    this.userPreferredLanguageCode,
    this.requestedFromLanguage,
    this.requestedToLanguage,
    this.translationErrorName,
    this.displayError,
  });
}

/// Value type that represents the state of reader mode/view.
class ReaderState {
  /// Whether or not the current page can be transformed to
  /// be displayed in a reader view.
  final bool readerable;

  /// Whether or not reader view is active.
  final bool active;

  /// Whether or not a readerable check is required for the
  /// current page.
  final bool checkRequired;

  /// Whether or not a new connection to the reader view
  /// content script is required.
  final bool connectRequired;

  /// The base URL of the reader view extension page.
  final String? baseUrl;

  /// The URL of the page currently displayed in reader view.
  final String? activeUrl;

  /// The vertical scroll position of the page currently
  /// displayed in reader view.
  final int? scrollY;

  const ReaderState({
    this.readerable = false,
    this.active = false,
    this.checkRequired = false,
    this.connectRequired = false,
    this.baseUrl,
    this.activeUrl,
    this.scrollY,
  });
}

/// Parameters for adding a new tab.
class AddTabParams {
  final String url;
  final bool startLoading;
  final String? parentId;
  final LoadUrlFlagsValue flags;
  final String? contextId;
  final SourceValue source;
  final bool private;
  final HistoryMetadataKey? historyMetadata;
  final Map<String, String>? additionalHeaders;

  /// The isolation hold of the open this tab is for: native records the tab
  /// on it as it creates the tab (`IsolationHold.tabId`).
  final String? isolationHoldId;

  const AddTabParams({
    required this.url,
    required this.startLoading,
    this.parentId,
    required this.flags,
    this.contextId,
    required this.source,
    required this.private,
    this.historyMetadata,
    this.additionalHeaders,
    this.isolationHoldId,
  });
}

/// Details about the last playing media in this tab.
class LastMediaAccessState {
  /// [TabContentState.url] when media started playing.
  /// This is not the URL of the media but of the page when media started.
  /// Defaults to "" (an empty String) if media hasn't started playing.
  /// This value is only updated when media starts playing.
  /// Can be used as a backup to [mediaSessionActive] for knowing the user is still on the same website
  /// on which media was playing before media started playing in another tab.
  final String lastMediaUrl;

  /// The last time media started playing in the current web document.
  /// Defaults to [0] if media hasn't started playing.
  /// This value is only updated when media starts playing.
  final int lastMediaAccess;

  /// Whether or not the last accessed media is still active.
  /// Can be used as a backup to [lastMediaUrl] on websites which allow media to continue playing
  /// even when the users accesses another page (with another URL) in that same HTML document.
  final bool mediaSessionActive;

  const LastMediaAccessState({
    this.lastMediaUrl = "",
    this.lastMediaAccess = 0,
    this.mediaSessionActive = false,
  });
}

/// Represents a set of history metadata values that uniquely identify a record. Note that
/// when recording observations, the same set of values may or may not cause a new record to be
/// created, depending on the de-bouncing logic of the underlying storage i.e. recording history
/// metadata observations with the exact same values may be combined into a single record.
class HistoryMetadataKey {
  /// A url of the page.
  final String url;

  /// An optional search term if this record was
  /// created as part of a search by the user.
  final String? searchTerm;

  /// An optional url of the parent/referrer if
  /// this record was created in response to a user opening
  /// a page in a new tab.
  final String? referrerUrl;

  const HistoryMetadataKey({
    required this.url,
    this.searchTerm,
    this.referrerUrl,
  });
}

class PackageCategoryValue {
  final int value;

  const PackageCategoryValue(this.value);
}

/// Describes an external package.
class ExternalPackage {
  /// An Android package id.
  final String packageId;

  /// A [PackageCategory] as defined by the application.
  final PackageCategoryValue category;

  const ExternalPackage(this.packageId, this.category);
}

class LoadUrlFlagsValue {
  final int value;

  const LoadUrlFlagsValue(this.value);
}

class SourceValue {
  final int id;
  final ExternalPackage? caller;

  const SourceValue(this.id, this.caller);
}

/// A tab that is no longer open and in the list of tabs, but that can be restored (recovered) at
/// any time if it's combined with an [EngineSessionState] to form a [RecoverableTab].
///
/// The values of this data class are usually filled with the values of a [TabSessionState] when
/// getting closed.
class TabState {
  /// Unique ID identifying this tab.
  final String id;

  /// The last URL of this tab.
  final String url;

  /// The unique ID of the parent tab if this tab was opened from another tab (e.g. via
  /// the context menu).
  final String? parentId;

  /// The last title of this tab (or an empty String).
  final String title;

  /// The last used search terms, or an empty string if no
  /// search was executed for this session.
  final String searchTerm;

  /// The context ID ("container") this tab used (or null).
  final String? contextId;

  /// The last [ReaderState] of the tab.
  final ReaderState readerState;

  /// The last time this tab was selected.
  final int lastAccess;

  /// Timestamp of the tab's creation.
  final int createdAt;

  /// Details about the last time was playing in this tab.
  final LastMediaAccessState lastMediaAccessState;

  /// If tab was private.
  final bool private;

  /// The last [HistoryMetadataKey] of the tab.
  final HistoryMetadataKey? historyMetadata;

  /// The last [IconSource] of the tab.
  final SourceValue source;

  /// The index the tab should be restored at.
  final int index;

  /// Whether the tab has form data.
  final bool hasFormData;

  TabState({
    required this.id,
    required this.url,
    this.parentId,
    this.title = "",
    this.searchTerm = "",
    this.contextId,
    this.readerState = const ReaderState(),
    this.lastAccess = 0,
    this.createdAt = 0,
    this.lastMediaAccessState = const LastMediaAccessState(),
    this.private = false,
    this.historyMetadata,
    required this.source, //= Internal.none,
    this.index = -1,
    this.hasFormData = false,
  });
}

/// A recoverable version of [TabState].
class RecoverableTab {
  /// The [EngineSessionState] needed for restoring the previous state of this tab.
  final String? engineSessionStateJson;

  /// A [TabState] instance containing basic tab state.
  final TabState state;

  const RecoverableTab({this.engineSessionStateJson, required this.state});
}

/// Indicates what location the tabs should be restored at
enum RestoreLocation {
  /// Restore tabs at the beginning of the tab list
  beginning,

  /// Restore tabs at the end of the tab list
  end,

  /// Restore tabs at a specific index in the tab list
  atIndex,
}

/// An icon resource type.
enum IconType {
  favicon,
  appleTouchIcon,
  fluidIcon,
  imageSrc,
  openGraph,
  twitter,
  microsoftTile,
  manifestIcon,
}

/// Supported sizes.
///
/// We are trying to limit the supported sizes in order to optimize our caching strategy.
enum IconSize { defaultSize, launcher, launcherAdaptive }

/// A request to load an [Icon].
class IconRequest {
  final String url;
  final IconSize size;
  final List<Resource?> resources;
  final int? color;
  final bool isPrivate;
  final bool waitOnNetworkLoad;

  IconRequest({
    required this.url,
    this.size = IconSize.defaultSize,
    this.resources = const [],
    this.color,
    this.isPrivate = false,
    this.waitOnNetworkLoad = true,
  });
}

class ResourceSize {
  final int height;
  final int width;

  const ResourceSize({required this.height, required this.width});
}

/// An icon resource that can be loaded.
class Resource {
  final String url;
  final IconType type;
  final List<ResourceSize?> sizes;
  final String? mimeType;
  final bool maskable;

  Resource({
    required this.url,
    required this.type,
    this.sizes = const [],
    this.mimeType,
    this.maskable = false,
  });
}

/// An [Icon] returned by [BrowserIcons] after processing an [IconRequest]
class IconResult {
  /// The loaded icon as an [Uint8List].
  final Uint8List image;

  /// The dominant color of the icon. Will be null if no color could be extracted.
  final int? color;

  /// The source of the icon.
  final IconSource source;

  /// True if the icon represents as full-bleed icon that can be cropped to other shapes.
  final bool maskable;

  IconResult({
    required this.image,
    this.color,
    required this.source,
    this.maskable = false,
  });
}

/// The source of an [Icon].
enum IconSource {
  /// This icon was generated.
  generator,

  /// This icon was downloaded.
  download,

  /// This icon was inlined in the document.
  inline,

  /// This icon was loaded from an in-memory cache.
  memory,

  /// This icon was loaded from a disk cache.
  disk,
}

enum CookieSameSiteStatus { noRestriction, lax, strict, unspecified }

class CookiePartitionKey {
  final String topLevelSite;

  CookiePartitionKey(this.topLevelSite);
}

class Cookie {
  final String domain;
  final int? expirationDate;
  final String firstPartyDomain;
  final bool hostOnly;
  final bool httpOnly;
  final String name;
  final CookiePartitionKey? partitionKey;
  final String path;
  final bool secure;
  final bool session;
  final CookieSameSiteStatus sameSite;
  final String storeId;
  final String value;

  Cookie(
    this.domain,
    this.expirationDate,
    this.firstPartyDomain,
    this.hostOnly,
    this.httpOnly,
    this.name,
    this.partitionKey,
    this.path,
    this.secure,
    this.session,
    this.sameSite,
    this.storeId,
    this.value,
  );
}

enum VisitType {
  /// The user followed a link and got a new toplevel window.
  link,

  /// The user typed the page's URL in the URL bar or selected it from
  /// URL bar autocomplete results, clicked on it from a history query
  /// (from the History sidebar, History menu, or history query in the
  /// personal toolbar or Places organizer.
  typed,

  /// The user followed a bookmark to get to the page.
  bookmark,

  /// Some inner content is loaded. This is true of all images on a
  /// page, and the contents of the iframe. It is also true of any
  /// content in a frame if the user did not explicitly follow a link
  /// to get there.
  embed,

  /// Set when the transition was a permanent redirect.
  redirectPermanent,

  /// Set when the transition was a temporary redirect.
  redirectTemporary,

  /// Set when the transition is a download.
  download,

  /// The user followed a link and got a visit in a frame.
  framedLink,

  /// The user reloaded a page.
  reload,
}

class VisitInfo {
  final String url;
  final String? title;
  final int visitTime;
  final VisitType visitType;
  final String? previewImageUrl;
  final bool isRemote;

  final String? contentId;

  /// For an entry of the engine's download list: how far it got. Null for a
  /// page visit.
  final DownloadStatus? downloadStatus;
  final int? downloadedBytes;

  /// The size the server announced, if it did.
  final int? downloadSize;

  VisitInfo(
    this.url,
    this.title,
    this.visitTime,
    this.visitType,
    this.previewImageUrl,
    this.isRemote,
    this.contentId,
    this.downloadStatus,
    this.downloadedBytes,
    this.downloadSize,
  );
}

class HistoryHighlightWeights {
  final double viewTime;
  final double frequency;

  HistoryHighlightWeights(this.viewTime, this.frequency);
}

class HistoryHighlight {
  final double score;
  final int placeId;
  final String url;
  final String? title;
  final String? previewImageUrl;

  HistoryHighlight(
    this.score,
    this.placeId,
    this.url,
    this.title,
    this.previewImageUrl,
  );
}

class TopFrecentSiteInfo {
  final String url;
  final String? title;

  TopFrecentSiteInfo(this.url, this.title);
}

enum FrecencyThresholdOption { none, skipOneTimePages }

/// Document type associated with a [HistoryMetadata] record.
enum DocumentType { regular, media }

/// Per-URL metadata maintained by Places. The unique identity of a record is
/// [HistoryMetadataKey] (url + searchTerm + referrerUrl); we surface only the
/// most recent record per URL via `getLatestHistoryMetadataForUrl`.
class HistoryMetadata {
  final HistoryMetadataKey key;
  final String? title;

  /// Unix milliseconds.
  final int createdAt;

  /// Unix milliseconds.
  final int updatedAt;

  /// Total view time in milliseconds.
  final int totalViewTime;

  final DocumentType documentType;
  final String? previewImageUrl;

  HistoryMetadata(
    this.key,
    this.title,
    this.createdAt,
    this.updatedAt,
    this.totalViewTime,
    this.documentType,
    this.previewImageUrl,
  );
}

/// Frecency-ranked autocomplete suggestion. Backs `getSuggestions`.
class HistorySuggestion {
  final String url;
  final String? title;

  /// Larger is more relevant. Unbounded; only meaningful relative to other
  /// suggestions returned in the same call.
  final int score;

  HistorySuggestion(this.url, this.title, this.score);
}

/// Optional metadata observation for a URL. `null` fields are not written.
class PageObservation {
  final String? title;
  final String? previewImageUrl;

  PageObservation({this.title, this.previewImageUrl});
}

class HistoryItem {
  final String url;
  final String title;

  HistoryItem(this.url, this.title);
}

class HistoryState {
  final List<HistoryItem?> items;
  final int currentIndex;

  final bool canGoBack;
  final bool canGoForward;

  HistoryState(
    this.items,
    this.currentIndex,
    this.canGoBack,
    this.canGoForward,
  );
}

class ReaderableState {
  /// Whether or not the current page can be transformed to
  /// be displayed in a reader view.
  final bool readerable;

  /// Whether or not reader view is active.
  final bool active;

  ReaderableState(this.readerable, this.active);
}

class SecurityInfoState {
  final bool secure;
  final String host;
  final String issuer;

  SecurityInfoState(this.secure, this.host, this.issuer);
}

class TabContentState {
  final String id;
  final String? parentId;
  final String? contextId;

  final String url;
  final String title;

  final int progress;

  final bool isPrivate;
  final bool isFullScreen;
  final bool isLoading;
  final bool showToolbarAsExpanded;

  TabContentState(
    this.id,
    this.parentId,
    this.contextId,
    this.url,
    this.title,
    this.progress,
    this.isPrivate,
    this.isFullScreen,
    this.isLoading,
    this.showToolbarAsExpanded,
  );
}

class FindResultState {
  final int activeMatchOrdinal;
  final int numberOfMatches;
  final bool isDoneCounting;

  FindResultState(
    this.activeMatchOrdinal,
    this.numberOfMatches,
    this.isDoneCounting,
  );
}

enum SelectionPattern { phone, email }

class CustomSelectionAction {
  final String id;
  final String title;
  final SelectionPattern? pattern;

  CustomSelectionAction(this.id, this.title, this.pattern);
}

enum WebExtensionActionType { browser, page }

class WebExtensionData {
  final String extensionId;
  final String? title;
  final bool? enabled;
  final String? badgeText;
  final int? badgeTextColor;
  final int? badgeBackgroundColor;

  WebExtensionData(
    this.extensionId,
    this.title,
    this.enabled,
    this.badgeText,
    this.badgeTextColor,
    this.badgeBackgroundColor,
  );
}

enum AddonDisabledReason {
  unsupported,
  blocklisted,
  userRequested,
  notCorrectlySigned,
  incompatible,
  softBlocked,
}

enum AddonIncognito { spanning, split, notAllowed }

enum AddonUpdateStatus {
  notInstalled,
  successfullyUpdated,
  noUpdateAvailable,
  error,

  /// Stopped to ask for new permissions; the request is on the add-on
  /// ([AddonInfo.pendingUpdatePermissions]).
  needsPermissions,
}

/// New permissions an update asked for, still waiting for an answer.
class AddonUpdatePermissionRequest {
  /// Identifies exactly these permissions; pass it back to accept them.
  final String id;
  final List<String> translatedPermissions;
  final List<String> translatedDataCollectionPermissions;

  const AddonUpdatePermissionRequest({
    required this.id,
    required this.translatedPermissions,
    required this.translatedDataCollectionPermissions,
  });
}

class AddonInfo {
  final String id;
  final String displayName;
  final String? summary;
  final String description;
  final String downloadUrl;
  final String version;
  final String? installedVersion;
  final List<String> translatedPermissions;
  final List<String> translatedRequiredDataCollectionPermissions;
  final String? authorName;
  final String? authorUrl;
  final String homepageUrl;
  final String detailUrl;
  final String ratingUrl;
  final double? ratingAverage;
  final int? ratingReviews;
  final String createdAt;
  final String updatedAt;
  final Uint8List? icon;
  final bool isInstalled;
  final bool isEnabled;
  final bool isSupported;
  final bool isAllowedInPrivateBrowsing;
  final bool isAutoUpdateEnabled;
  final bool isLocalFileInstalled;
  final String? optionsPageUrl;
  final bool openOptionsPageInTab;
  final AddonDisabledReason? disabledReason;
  final AddonIncognito incognito;
  final AddonUpdatePermissionRequest? pendingUpdatePermissions;

  const AddonInfo({
    required this.id,
    required this.displayName,
    this.summary,
    required this.description,
    required this.downloadUrl,
    required this.version,
    this.installedVersion,
    required this.translatedPermissions,
    required this.translatedRequiredDataCollectionPermissions,
    this.authorName,
    this.authorUrl,
    required this.homepageUrl,
    required this.detailUrl,
    required this.ratingUrl,
    this.ratingAverage,
    this.ratingReviews,
    required this.createdAt,
    required this.updatedAt,
    this.icon,
    required this.isInstalled,
    required this.isEnabled,
    required this.isSupported,
    required this.isAllowedInPrivateBrowsing,
    required this.isAutoUpdateEnabled,
    required this.isLocalFileInstalled,
    this.optionsPageUrl,
    required this.openOptionsPageInTab,
    this.disabledReason,
    this.incognito = AddonIncognito.spanning,
    this.pendingUpdatePermissions,
  });
}

enum AddonStoreApp { android, firefox }

enum AddonStorePromoted { none, recommended, line }

class AddonListingPreview {
  final String imageUrl;
  final String? thumbnailUrl;
  final String? caption;

  const AddonListingPreview({
    required this.imageUrl,
    this.thumbnailUrl,
    this.caption,
  });
}

class AddonListing {
  final String id;
  final String name;
  final String? summary;
  final String? description;
  final String? iconUrl;
  final String latestVersion;
  final String downloadUrl;
  final double? ratingAverage;
  final int? ratingReviews;
  final String? authorName;
  final String? authorUrl;
  final String? homepageUrl;
  final String detailUrl;
  final String? ratingUrl;
  final int? averageDailyUsers;
  final AddonStorePromoted promoted;
  final List<AddonListingPreview> previews;
  final List<String> permissions;
  final List<String> hostPermissions;
  final List<String> optionalPermissions;
  final List<String> dataCollectionPermissions;
  final int? fileSize;
  final String? lastUpdated;
  final String? licenseName;
  final String? licenseUrl;
  final String? supportUrl;
  final String? supportEmail;
  final List<String> categories;
  final bool hasPrivacyPolicy;
  final String? slug;

  const AddonListing({
    required this.id,
    required this.name,
    this.summary,
    this.description,
    this.iconUrl,
    required this.latestVersion,
    required this.downloadUrl,
    this.ratingAverage,
    this.ratingReviews,
    this.authorName,
    this.authorUrl,
    this.homepageUrl,
    required this.detailUrl,
    this.ratingUrl,
    this.averageDailyUsers,
    this.promoted = AddonStorePromoted.none,
    this.previews = const [],
    this.permissions = const [],
    this.hostPermissions = const [],
    this.optionalPermissions = const [],
    this.dataCollectionPermissions = const [],
    this.fileSize,
    this.lastUpdated,
    this.licenseName,
    this.licenseUrl,
    this.supportUrl,
    this.supportEmail,
    this.categories = const [],
    this.hasPrivacyPolicy = false,
    this.slug,
  });
}

class AddonStoreInfo {
  final String latestVersion;
  final String latestXpiUrl;
  final double? ratingAverage;
  final int? ratingReviews;
  final String? summary;
  final String? description;
  final String? homepageUrl;
  final String? detailUrl;
  final String? ratingUrl;
  final String? authorName;
  final String? authorUrl;

  const AddonStoreInfo({
    required this.latestVersion,
    required this.latestXpiUrl,
    this.ratingAverage,
    this.ratingReviews,
    this.summary,
    this.description,
    this.homepageUrl,
    this.detailUrl,
    this.ratingUrl,
    this.authorName,
    this.authorUrl,
  });
}

class AddonUpdateAttemptInfo {
  final String addonId;
  final int dateMillisecondsSinceEpoch;
  final AddonUpdateStatus? status;
  final String? message;

  const AddonUpdateAttemptInfo({
    required this.addonId,
    required this.dateMillisecondsSinceEpoch,
    this.status,
    this.message,
  });
}

enum GeckoSuggestionType { session, clipboard, history }

class GeckoSuggestion {
  final String id;
  final GeckoSuggestionType type;
  final int score;
  final String? title;
  final String? description;
  final String? editSuggestion;
  final Uint8List? icon;

  GeckoSuggestion(
    this.id,
    this.type,
    this.score,
    this.title,
    this.description,
    this.editSuggestion,
    this.icon,
  );
}

class TabContent {
  final String tabId;
  final String? fullContentMarkdown;
  final String? fullContentPlain;
  final bool isProbablyReaderable;
  final String? extractedContentMarkdown;
  final String? extractedContentPlain;

  TabContent(
    this.tabId,
    this.fullContentMarkdown,
    this.fullContentPlain,
    this.isProbablyReaderable,
    this.extractedContentMarkdown,
    this.extractedContentPlain,
  );
}

enum TrackingProtectionPolicy { none, recommended, strict, custom }

enum HttpsOnlyMode { disabled, privateOnly, enabled }

enum QueryParameterStripping { disabled, privateOnly, enabled }

enum BounceTrackingProtectionMode {
  /// Fully disabled.
  disabled,

  /// Fully enabled.
  enabled,

  /// Disabled, but collects user interaction data. Use this mode as the
  /// "disabled" state when the feature can be toggled on and off, e.g. via
  /// preferences.
  enabledStandby,

  /// Feature enabled, but tracker purging is only simulated. Used for
  /// testing and telemetry collection.
  enabledDryRun,
}

enum ColorScheme { system, light, dark }

/// App links behavior mode - controls how external app links are handled
enum AppLinksMode {
  /// Always open links in their native apps without prompting
  always,

  /// Prompt user before opening in app (with "Always open" checkbox)
  ask,

  /// Never open links in external apps, always use browser
  never,
}

/// How images picked for upload are handled before a website receives them
/// (JPEG and PNG; other files are never changed).
enum UploadMetadataReviewMode {
  /// Show the review when an image carries metadata or can't be checked.
  ask,

  /// Remove metadata without asking; ask only when an image can't be cleaned.
  removeAutomatically,

  /// No review: the picked files go as Android Components copies them.
  off,
}

/// Cookie blocking policy for Custom tracking protection mode.
/// Note: These only apply when blockCookies is true.
enum CustomCookiePolicy {
  /// Total Cookie Protection - Dynamic First-Party Isolation (dFPI)
  /// Most private option, isolates cookies per site
  totalProtection,

  /// Block cross-site and social media tracker cookies
  /// Allows most cookies but blocks tracking cookies
  crossSiteTrackers,

  /// Block cookies from sites you haven't visited
  /// Balances privacy with functionality
  unvisited,

  /// Block all third-party cookies
  /// Only allows first-party cookies
  thirdParty,

  /// Block all cookies (may break many sites)
  allCookies,
}

/// Scope for applying tracking protection features
enum TrackingScope {
  /// Apply to all browsing (normal + private)
  all,

  /// Apply only to private browsing tabs
  privateOnly,
}

class ContentBlocking {
  QueryParameterStripping queryParameterStripping;
  String queryParameterStrippingAllowList;
  String queryParameterStrippingStripList;
  BounceTrackingProtectionMode bounceTrackingProtectionMode;

  ContentBlocking(
    this.queryParameterStripping,
    this.queryParameterStrippingAllowList,
    this.queryParameterStrippingStripList,
    this.bounceTrackingProtectionMode,
  );
}

enum DohSettingsMode { geckoDefault, increased, max, off }

class DohSettings {
  final DohSettingsMode dohSettingsMode;
  final String dohProviderUrl;
  final String dohDefaultProviderUrl;
  final List<String> dohExceptionsList;

  DohSettings(
    this.dohSettingsMode,
    this.dohProviderUrl,
    this.dohDefaultProviderUrl,
    this.dohExceptionsList,
  );
}

class GeckoEngineSettings {
  final bool? javascriptEnabled;
  final TrackingProtectionPolicy? trackingProtectionPolicy;
  final HttpsOnlyMode? httpsOnlyMode;
  final bool? globalPrivacyControlEnabled;
  final ColorScheme? preferredColorScheme;
  final String? userAgent;
  final ContentBlocking? contentBlocking;
  final bool? enterpriseRootsEnabled;
  final DohSettings? dohSettings;
  final String? fingerprintingProtectionOverrides;
  final List<String>? locales;

  /// Record blocked trackers in Gecko's content-blocking database: per-day
  /// counts by tracker category, for protection statistics. It does not
  /// change what is blocked. Applied when the engine is created, so it needs
  /// an app restart.
  final bool? useContentBlockingDatabase;

  // Custom Tracking Protection Settings
  /// Master toggle for cookie blocking in Custom mode
  final bool? blockCookies;

  /// Cookie policy selection (only applies when blockCookies is true)
  final CustomCookiePolicy? customCookiePolicy;

  /// Block tracking scripts and content
  final bool? blockTrackingContent;

  /// Scope for tracking content blocking
  final TrackingScope? trackingContentScope;

  /// Block cryptomining scripts
  final bool? blockCryptominers;

  /// Block known fingerprinters (FINGERPRINTING tracking category)
  final bool? blockFingerprinters;

  /// Block redirect trackers via cookie purging
  final bool? blockRedirectTrackers;

  /// Block suspected fingerprinters (separate from FINGERPRINTING category)
  /// Controls GeckoView's fingerprintingProtection settings
  final bool? blockSuspectedFingerprinters;

  /// Scope for suspected fingerprinters blocking
  final TrackingScope? suspectedFingerprintersScope;

  /// Allow baseline tracking protection exceptions (prevents major site breakage)
  final bool? allowListBaseline;

  /// Allow convenience tracking protection exceptions (fixes minor issues)
  final bool? allowListConvenience;

  /// Block advertising, analytics, social, and Mozilla social trackers
  final bool? blockAdsAnalyticsSocialTrackers;

  // Web Content Settings
  final bool? webFontsEnabled;
  final bool? automaticFontSizeAdjustment;
  final double? fontSizeFactor;
  final bool? fontInflationEnabled;
  final double? displayDensityOverride;
  final int? screenWidthOverride;
  final int? screenHeightOverride;
  final bool? inputAutoZoomEnabled;

  /// Forces pinch-to-zoom to work even on websites that set
  /// `user-scalable=no` (or a restrictive `maximum-scale`) on the viewport.
  final bool? forceUserScalableContent;

  // Process Isolation Settings (require app restart)
  final bool? fissionEnabled;
  final bool? isolatedProcessEnabled;
  final bool? appZygoteProcessEnabled;
  final bool? extensionsWebAPIEnabled;

  // Local Network Access (LNA) Settings
  final bool? lnaBlocking;
  final bool? lnaBlockTrackers;
  final bool? lnaEnabled;

  GeckoEngineSettings(
    this.javascriptEnabled,
    this.trackingProtectionPolicy,
    this.httpsOnlyMode,
    this.globalPrivacyControlEnabled,
    this.preferredColorScheme,
    this.userAgent,
    this.contentBlocking,
    this.enterpriseRootsEnabled,
    this.dohSettings,
    this.fingerprintingProtectionOverrides,
    this.locales,
    this.useContentBlockingDatabase,
    this.blockCookies,
    this.customCookiePolicy,
    this.blockTrackingContent,
    this.trackingContentScope,
    this.blockCryptominers,
    this.blockFingerprinters,
    this.blockRedirectTrackers,
    this.blockSuspectedFingerprinters,
    this.suspectedFingerprintersScope,
    this.allowListBaseline,
    this.allowListConvenience,
    this.blockAdsAnalyticsSocialTrackers,
    this.webFontsEnabled,
    this.automaticFontSizeAdjustment,
    this.fontSizeFactor,
    this.fontInflationEnabled,
    this.displayDensityOverride,
    this.screenWidthOverride,
    this.screenHeightOverride,
    this.inputAutoZoomEnabled,
    this.forceUserScalableContent,
    this.fissionEnabled,
    this.isolatedProcessEnabled,
    this.appZygoteProcessEnabled,
    this.extensionsWebAPIEnabled,
    this.lnaBlocking,
    this.lnaBlockTrackers,
    this.lnaEnabled,
  );
}

class AutocompleteResult {
  final String input;
  final String text;
  final String url;
  final String source;
  final int totalItems;

  AutocompleteResult(
    this.input,
    this.text,
    this.url,
    this.source,
    this.totalItems,
  );
}

/// Represents all the different supported types of data that can be found from long clicking
/// an element.
sealed class HitResult {}

/// Default type if we're unable to match the type to anything. It may or may not have a src.
class UnknownHitResult extends HitResult {
  final String src;
  final String? linkText;

  UnknownHitResult(this.src, {this.linkText});
}

/// If the HTML element was of type 'HTMLImageElement'.
class ImageHitResult extends HitResult {
  final String src;
  final String? title;

  ImageHitResult(this.src, {this.title});
}

/// If the HTML element was of type 'HTMLVideoElement'.
class VideoHitResult extends HitResult {
  final String src;
  final String? title;

  VideoHitResult(this.src, {this.title});
}

/// If the HTML element was of type 'HTMLAudioElement'.
class AudioHitResult extends HitResult {
  final String src;
  final String? title;

  AudioHitResult(this.src, {this.title});
}

/// If the HTML element was of type 'HTMLImageElement' and contained a URI.
class ImageSrcHitResult extends HitResult {
  final String src;
  final String uri;

  ImageSrcHitResult(this.src, this.uri);
}

/// The type used if the URI is prepended with 'tel:'.
class PhoneHitResult extends HitResult {
  final String src;

  PhoneHitResult(this.src);
}

/// The type used if the URI is prepended with 'mailto:'.
class EmailHitResult extends HitResult {
  final String src;

  EmailHitResult(this.src);
}

/// The type used if the URI is prepended with 'geo:'.
class GeoHitResult extends HitResult {
  final String src;

  GeoHitResult(this.src);
}

/// Status that represents every state that a download can be in.
enum DownloadStatus {
  /// Indicates that the download is in the first state after creation but not yet [DOWNLOADING].
  initiated,

  /// Indicates that an [INITIATED] download is now actively being downloaded.
  downloading,

  /// Indicates that the download that has been [DOWNLOADING] has been paused.
  paused,

  /// Indicates that the download that has been [DOWNLOADING] has been cancelled.
  cancelled,

  /// Indicates that the download that has been [DOWNLOADING] has moved to failed because
  /// something unexpected has happened.
  failed,

  /// Indicates that the [DOWNLOADING] download has been completed.
  completed,
}

class DownloadState {
  final String url;
  final String? fileName;
  final String? contentType;
  final int? contentLength;
  final int? currentBytesCopied;
  final DownloadStatus? status;
  final String? userAgent;
  final String? destinationDirectory;
  final String? directoryPath;
  final String? referrerUrl;
  final bool? skipConfirmation;
  final bool? openInApp;
  final String? id;
  final String? sessionId;
  final bool? private;
  final int? createdTime;
  //final Response? response;
  final int? notificationId;

  DownloadState(
    this.url,
    this.fileName,
    this.contentType,
    this.contentLength,
    this.currentBytesCopied,
    this.status,
    this.userAgent,
    this.destinationDirectory,
    this.directoryPath,
    this.referrerUrl,
    this.skipConfirmation,
    this.openInApp,
    this.id,
    this.sessionId,
    this.private,
    this.createdTime,
    this.notificationId,
  );
}

class ShareInternetResourceState {
  final String url;
  final String? contentType;
  final bool private;
  // final Response? response ;
  final String? referrerUrl;

  ShareInternetResourceState(
    this.url,
    this.contentType,
    this.private,
    this.referrerUrl,
  );
}

enum LogLevel { debug, info, warn, error }

class AddonCollection {
  final String serverURL;
  final String collectionUser;
  final String collectionName;

  AddonCollection({
    required this.serverURL,
    required this.collectionUser,
    required this.collectionName,
  });
}

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/src/pigeons/gecko.g.dart',
    dartOptions: DartOptions(),
    kotlinOut:
        'android/src/main/kotlin/eu/weblibre/flutter_mozilla_components/pigeons/Gecko.g.kt',
    kotlinOptions: KotlinOptions(
      package: 'eu.weblibre.flutter_mozilla_components.pigeons',
    ),
    dartPackageName: 'flutter_mozilla_components',
  ),
)
/// Versions of the Mozilla components the browser engine is built from.
class GeckoComponentVersions {
  GeckoComponentVersions({
    required this.gecko,
    required this.androidComponents,
    required this.applicationServices,
  });

  /// GeckoView, as `<version>-<build id>` (e.g. "159.0-20261020123456").
  final String gecko;

  /// Mozilla Android Components (e.g. "159.0").
  final String androidComponents;

  /// Mozilla Application Services that Android Components was built against.
  final String applicationServices;
}

@HostApi()
abstract class GeckoBrowserApi {
  GeckoComponentVersions getComponentVersions();
  // [startupUBlockFilterListsPref] is the JSON-encoded value to write to the
  // managed-storage pref read by uBlock Origin at extension startup. The pref
  // must be written before the extension registers, so it is plumbed through
  // initialize rather than set later.
  // If [clearStartupUBlockFilterListsPref] is true, the pref is cleared and
  // [startupUBlockFilterListsPref] is ignored. If both are unset/false, the
  // pref is left untouched.
  void initialize(
    String profileFolder,
    LogLevel logLevel,
    ContentBlocking contentBlocking,
    AddonCollection? addonCollection,
    String? fxaServerOverride,
    String? syncTokenServerOverride,
    GeckoEngineSettings? startupSettings,
    String? startupUBlockFilterListsPref,
    bool clearStartupUBlockFilterListsPref,
  );
  bool showNativeFragment();
  void onTrimMemory(int level);

  /// Names this native process: the same for every call while it runs, and
  /// different in any other. Android can recreate Flutter while the process,
  /// and Gecko with it, lives on, so a new Dart run does not mean the Gecko
  /// sessions and workers of the last one are gone.
  String processToken();

  /// Names the Dart app half about to make its first write into native: a
  /// number higher than any earlier one in this process. Each app half asks
  /// once, whether it replaced the last one by a hot restart or in a new
  /// engine, and every write it makes carries it
  /// (`HistoryExclusionReadOrder.epoch`, `IsolationHoldsSnapshot.epoch`).
  ///
  /// From the moment a new half is named, the writes of the earlier ones are
  /// ignored (`setHistoryExclusions`) or refused (`GeckoIsolationHoldsApi`,
  /// `stale-epoch`), though what they wrote stays until the new half writes
  /// over it. Works before Gecko is initialized, and before a profile is
  /// committed.
  int beginAppHalfEpoch();

  /// Opens [url] in a new Custom Tab window and returns the tab's id.
  String openInCustomTab({
    required String url,
    required bool private,
    required String? contextId,

    /// The containers the Custom Tab stays out of history for while any of
    /// them is excluded: the one it opens in and the one shown where it was
    /// opened. WebLibre keeps no row for a Custom Tab, and a container without
    /// cookie isolation gives it no [contextId] to be recognised by, so native
    /// keeps these to follow their exclusion from history while the tab is
    /// open (`setHistoryExclusions`' `excludedContainerIds`).
    required List<String> containerIds,

    /// Whether one of them is excluded from history now, as for
    /// `GeckoTabsApi.addTab`: holds from the first load, before a snapshot
    /// with their current state may have arrived.
    required bool excludeFromHistory,

    /// Where the read [excludeFromHistory] came from stands among Dart's
    /// reads, taken after it (`setHistoryExclusions`' `order`). Only a
    /// snapshot ordered after it knows at least as much, and takes over from
    /// it. Null with no containers.
    required HistoryExclusionReadOrder? exclusionOrder,
  });
  bool isDefaultBrowser();
  void requestDefaultBrowser();

  /// Completes once the engine is shut down; waits briefly before that for
  /// Gecko to take back a container's site permissions given without
  /// "Remember".
  @async
  void shutdown();
}

/// Where a read of the containers excluded from history stands among the
/// reads Dart makes for `GeckoEngineSettingsApi.setHistoryExclusions` and
/// `GeckoBrowserApi.openInCustomTab`.
///
/// A later read knows at least what an earlier one did. Within one Dart app
/// half, [generation] orders the reads. Across app halves, the later [epoch]
/// is later: an app half reads only after the one it replaces has stopped.
class HistoryExclusionReadOrder {
  /// The app half that read, as `GeckoBrowserApi.beginAppHalfEpoch` named
  /// it.
  final int epoch;

  /// Strictly increasing within [epoch]. A snapshot takes its generation
  /// before its read, a Custom Tab after.
  final int generation;

  HistoryExclusionReadOrder({required this.epoch, required this.generation});
}

enum SyncEngineValue { history, bookmarks, tabs }

class SyncEngineStatus {
  final SyncEngineValue engine;
  final bool enabled;

  SyncEngineStatus({required this.engine, required this.enabled});
}

class SyncAccountInfo {
  final bool authenticated;
  final bool syncing;
  final bool needsReauth;
  final String? email;
  final String? displayName;
  final int? lastSyncedAt;
  final List<SyncEngineStatus> engines;

  SyncAccountInfo({
    required this.authenticated,
    required this.syncing,
    required this.needsReauth,
    required this.email,
    required this.displayName,
    required this.lastSyncedAt,
    required this.engines,
  });
}

class SyncDevice {
  final String deviceId;
  final String displayName;
  final bool isCurrentDevice;
  final bool canSendTab;

  SyncDevice({
    required this.deviceId,
    required this.displayName,
    required this.isCurrentDevice,
    required this.canSendTab,
  });
}

class SyncIncomingTab {
  final String title;
  final String url;
  final String? fromDeviceId;
  final String? fromDeviceName;

  SyncIncomingTab({
    required this.title,
    required this.url,
    required this.fromDeviceId,
    required this.fromDeviceName,
  });
}

class SyncRemoteTab {
  final String title;
  final String url;
  final String? iconUrl;
  final int lastUsed;
  final bool inactive;

  SyncRemoteTab({
    required this.title,
    required this.url,
    required this.iconUrl,
    required this.lastUsed,
    required this.inactive,
  });
}

class SyncDeviceTabs {
  final String deviceId;
  final String deviceName;
  final List<SyncRemoteTab> tabs;

  SyncDeviceTabs({
    required this.deviceId,
    required this.deviceName,
    required this.tabs,
  });
}

@HostApi()
abstract class GeckoSyncApi {
  @async
  SyncAccountInfo getAccountInfo();

  @async
  void beginAuthentication();

  @async
  void beginPairingAuthentication(String pairingUrl);

  @async
  void logout();

  @async
  void syncNow();

  @async
  void setEngineEnabled(SyncEngineValue engine, bool enabled);

  @async
  List<SyncDeviceTabs> getSyncedTabs();

  @async
  List<SyncDevice> getDevices();

  @async
  bool sendTabToDevice(String deviceId, String title, String url, bool private);

  @async
  void refreshDevices();

  @async
  void pollDeviceCommands();

  @async
  List<SyncIncomingTab> drainIncomingTabs();

  @async
  String? getDeviceName();

  @async
  bool setDeviceName(String newName);
}

/// The download manager remembered from the chooser's "Always use this app".
class PreferredDownloadManager {
  /// The app's Android package id.
  final String packageName;

  /// The app's current name, or null when it is no longer installed.
  final String? label;

  /// Whether the remembered app is this browser itself.
  final bool isThisApp;

  const PreferredDownloadManager(this.packageName, this.label, this.isThisApp);
}

/// Whether and how a pull down at the top of a page reloads it.
class PullToRefreshSettings {
  final bool enabled;

  /// How far the refresh indicator has to be pulled before letting go reloads
  /// the page, in density-independent pixels. The finger travels twice as far:
  /// the indicator follows the drag at half its speed.
  final double triggerDistanceDp;

  const PullToRefreshSettings(this.enabled, this.triggerDistanceDp);
}

@HostApi()
abstract class GeckoEngineSettingsApi {
  void setDefaultSettings(GeckoEngineSettings settings);
  void updateRuntimeSettings(GeckoEngineSettings settings);

  /// Stores all of [settings] natively, profile-scoped, for the starts that run
  /// without Dart: a Custom Tab, a web app or a push creates the engine from
  /// them. Changes nothing in the running engine; Dart sends them on every start
  /// and after every change.
  void storeSettingsForStart(GeckoEngineSettings settings);
  void setScreenshotProtectionEnabled(bool enabled);

  /// Lifts the secure-window restriction that private tabs apply by default,
  /// allowing system screenshots and screen recording of private tabs.
  /// [setScreenshotProtectionEnabled] still wins when both are enabled.
  void setAllowPrivateTabScreenshots(bool allow);

  /// Both values in one call, so a window never applies a distance from one
  /// update together with the enabled flag from another.
  void setPullToRefreshSettings(PullToRefreshSettings settings);

  /// The language of the app's own UI as a BCP 47 tag, or null while it
  /// follows the system. Custom Tab and PWA windows show their own UI in it.
  /// It does not change the languages websites are asked for.
  void setAppLocale(String? languageTag);

  /// How images picked for upload are reviewed. Stored natively and
  /// profile-scoped, so a Custom Tab or web app window started before Dart
  /// reads the last value; Dart replicates it on every start.
  void setUploadMetadataReviewMode(UploadMetadataReviewMode mode);

  /// Sets whether to use external download managers for downloads.
  /// When enabled, downloads are forwarded to third-party apps like ADM, 1DM, AB DM.
  void setUseExternalDownloadManager(bool enabled);

  bool getUseExternalDownloadManager();

  /// The download manager the user chose to always use from the chooser, or
  /// null while every download asks. Profile-scoped.
  PreferredDownloadManager? getPreferredDownloadManager();

  /// Forgets the remembered download manager, so the chooser asks again.
  void clearPreferredDownloadManager();

  /// Sets the browser-wide default desktop mode (BrowserState.desktopMode).
  /// Newly opened tabs inherit this default; a per-tab requestDesktopSite
  /// still overrides it for that tab.
  ///
  /// When [applyToExistingTabs] is true, the new value is also applied to all
  /// currently open tabs (loaded tabs are reloaded, suspended tabs are updated
  /// in place). This should only be requested for an explicit user toggle, not
  /// during startup/replication restore, to avoid clobbering per-tab overrides.
  void setGlobalDesktopMode(bool enable, bool applyToExistingTabs);

  /// Sets whether the reader view dark color scheme should be rendered as pure
  /// black (AMOLED). Mirrors WebLibre's "pure black" theme setting into
  /// Mozilla's reader view extension. Persisted in SharedPreferences so a
  /// cold-started reader view resolves the right value before Flutter runs.
  void setReaderViewPureBlack(bool enabled);

  /// Snapshot of which sessions must NOT write to Mozilla Places (hard
  /// exclude-from-history / "incognito container"). Every engine session runs a
  /// tab-scoped history delegate that consults this snapshot, so the decision is
  /// made per tab rather than guessed from the visited URL.
  ///
  /// [excludedTabIds] are the tabs whose container has exclude-from-history on.
  /// [knownTabIds] is every tab WebLibre has a row for: a tab outside this set is
  /// one Dart hasn't seen yet (e.g. a `window.open` child), for which native
  /// falls back to inheriting the opener's exclusion. [excludedContextIds] are
  /// the Gecko contextual identities of excluded containers, used as a
  /// fallback before the first snapshot arrives (cold start / headless path).
  /// [excludedContainerIds] are the excluded containers' ids, for the Custom
  /// Tabs `openInCustomTab` opened for a container: they have no row, so they
  /// follow their container's exclusion through these. [order] places the
  /// snapshot's read of them, its generation taken before it, among the reads
  /// Dart makes for Custom Tabs (`openInCustomTab`' `exclusionOrder`).
  ///
  /// Native ignores a snapshot from an app half older than the newest one
  /// `GeckoBrowserApi.beginAppHalfEpoch` named: that half has been replaced.
  /// The policy and Custom Tab launch marks native holds stay until the
  /// first snapshot of the new epoch, which takes over from every earlier
  /// one.
  void setHistoryExclusions(
    List<String> excludedTabIds,
    List<String> knownTabIds,
    List<String> excludedContextIds,
    List<String> excludedContainerIds,
    HistoryExclusionReadOrder order,
  );
}

@HostApi()
abstract class GeckoSessionApi {
  void loadUrl({
    required String? tabId, //If null = current tab
    required String url,
    required LoadUrlFlagsValue flags, //== LoadUrlFlagsBuilder.NONE,
    required Map<String, String>? additionalHeaders,
  });

  void loadData({
    required String? tabId, //If null = current tab
    required String data,
    required String mimeType,
    required String encoding,
  });

  void reload({
    required String? tabId, //If null = current tab
    required LoadUrlFlagsValue flags, //== LoadUrlFlagsBuilder.NONE,
  });

  void stopLoading({
    required String? tabId, //If null = current tab
  });

  void goBack({
    required String? tabId, //If null = current tab
    required bool userInteraction,
  });

  void goForward({
    required String? tabId, //If null = current tab
    required bool userInteraction,
  });

  void goToHistoryIndex({
    required int index,
    required String? tabId, //If null = current tab
  });

  void requestDesktopSite({
    required String? tabId, //If null = current tab
    required bool enable,
  });

  void exitFullscreen({
    required String? tabId, //If null = current tab
  });

  void saveToPdf({
    required String? tabId, //If null = current tab
  });

  void printContent({
    required String? tabId, //If null = current tab
  });

  void translate({
    required String? tabId, //If null = current tab
    required String fromLanguage,
    required String toLanguage,
    required TranslationOptions? options,
  });

  void translateRestore({
    required String? tabId, //If null = current tab
  });

  void crashRecovery({required List<String>? tabIds});

  void purgeHistory();

  void updateLastAccess({
    required String? tabId, //If null = current tab
    required int? lastAccess, //If null datetime.now
  });

  @async
  Uint8List? requestScreenshot(bool sendBack);

  void dispatchKeyEvent({required int keyCode});
}

/// A closed tab on the recently closed list. Private and isolated tabs and
/// tabs of containers excluded from history are never on it.
class RecentlyClosedTab {
  final String id;
  final String url;
  final String title;

  /// When the tab was last selected, in milliseconds since the epoch. The
  /// engine orders the list by it, and drops the oldest past ten.
  final int lastAccess;

  RecentlyClosedTab({
    required this.id,
    required this.url,
    required this.title,
    required this.lastAccess,
  });
}

@HostApi()
abstract class GeckoRecentlyClosedTabsApi {
  /// The recently closed tabs, most recently selected first.
  @async
  List<RecentlyClosedTab> getRecentlyClosedTabs();

  /// Reopens the closed tab [id] with its back history, under the same id, and
  /// takes it off the list. Returns the id, or null when it is no longer on
  /// the list.
  ///
  /// The list does not keep a tab's [contextId], so the caller passes it.
  /// [excludeFromHistory] as for `GeckoTabsApi.addTab`.
  @async
  String? restoreRecentlyClosedTab({
    required String id,
    required String? contextId,
    required bool selectTab,
    required bool excludeFromHistory,
  });

  @async
  void removeRecentlyClosedTab(String id);

  @async
  void removeAllRecentlyClosedTabs();

  /// Keeps the tabs [ids] off the list when they are removed next, for tabs
  /// WebLibre closes itself rather than the user. Call it before the removal.
  void keepOffRecentlyClosed(List<String> ids);
}

/// What a removal did to the tabs it was asked to remove.
///
/// A tab in none of the lists is still open although it is not locked: native
/// refused its removal for another reason. Callers count it as a survivor.
class TabRemovalResult {
  /// Open before the removal, gone after it.
  final List<String> removedTabIds;

  /// Still open because they are locked.
  final List<String> lockedTabIds;

  /// Not open when the removal began.
  final List<String> missingTabIds;

  const TabRemovalResult({
    required this.removedTabIds,
    required this.lockedTabIds,
    required this.missingTabIds,
  });
}

/// Why native did not apply a lock.
enum TabLockRejection {
  /// No such tab is open.
  unknownTab,

  /// Private tabs cannot be locked.
  privateTab,

  /// Custom tabs and web apps cannot be locked.
  customTab,

  /// The lock, or the session file that has to hold the tab, could not be
  /// written. The previous value stays in force.
  notPersisted,
}

/// The answer to [GeckoTabLockApi.setTabLocked].
class TabLockChange {
  /// Whether native held the tab locked before the call, for a revert.
  final bool previouslyLocked;

  /// Null when the change was applied.
  final TabLockRejection? rejection;

  const TabLockChange({required this.previouslyLocked, this.rejection});
}

/// How long an [IsolationHold] may have to last.
enum IsolationHoldLifetime {
  /// An open in flight: it ends once the open's tab has its row, or once the
  /// engine created no tab for it ([IsolationHold.tabId]). An app half that
  /// replaced the one that asked for it may end it on those grounds.
  open,

  /// A session may use the context without a row for as long as Gecko's
  /// process runs (a Custom Tab, a web app window, a tab whose row could not
  /// be written): only the app half that asked for it ends it.
  process,
}

/// Where the page a service worker's `clients.openWindow()` opened goes,
/// decided by the notification click native let the window open on
/// (`PendingNotificationClicks.Approval`), and carried to the tab's added
/// event: the tab is filed by it as it gets its row, never by a later lookup
/// of who owns its storage or which hold names it.
class NotificationWindowFiling {
  /// The container the window's tab belongs to, null for none: the
  /// container its click was held into, or the one that owned the storage
  /// when the click was delivered.
  final String? ownerContainerId;

  /// The isolation hold native recorded the window's tab on before the tab
  /// was added, null when its storage needs none: the reservation Dart took
  /// for the click, which waits for this tab's row.
  final String? holdId;

  const NotificationWindowFiling({
    required this.ownerContainerId,
    required this.holdId,
  });
}

/// One hold on an isolation context in native's registry
/// ([GeckoIsolationHoldsApi]): while it lasts, the context keeps the route of
/// [containerId] although no tab row may carry it.
class IsolationHold {
  /// Names the hold, stable for the operation that asks for it: a hold asked
  /// for again under the same id changes nothing, and a release names what it
  /// ends.
  final String holdId;

  /// The `iso1_` isolation context.
  final String contextId;

  /// The container whose route the context keeps while held; null for none.
  final String? containerId;

  final IsolationHoldLifetime lifetime;

  /// The tab the engine created for the open that asked for the hold,
  /// recorded by native as it creates the tab, before it can load; null
  /// while it created none. An app half that replaced the one that opened it
  /// judges the open by this tab: the engine answers every call in order, so
  /// none of the replaced half's is still running once the replacement has
  /// bound the registry.
  final String? tabId;

  const IsolationHold({
    required this.holdId,
    required this.contextId,
    required this.containerId,
    required this.lifetime,
    this.tabId,
  });
}

/// Native's isolation holds for the committed profile, as of [revision].
class IsolationHoldsSnapshot {
  /// The newest app half (`GeckoBrowserApi.beginAppHalfEpoch`): a mutation
  /// under an older one is refused.
  final int epoch;

  /// Raised by every change: a snapshot with a lower one is older.
  final int revision;

  final List<IsolationHold> holds;

  const IsolationHoldsSnapshot({
    required this.epoch,
    required this.revision,
    required this.holds,
  });
}

/// The isolation contexts Gecko may serve while no tab row carries them: an
/// isolated Custom Tab, an isolation group a Resume lets run for a web app
/// window, and an open between the engine creating its tab and the tab's row
/// being written. Each keeps the route of the container it is held in.
///
/// Native's, because it lives as long as Gecko's process does: Android can
/// recreate Flutter while Gecko keeps running, and a hold has to be there
/// before Gecko can use its context. Kept per profile, for the life of the
/// process: a Flutter detach, a hot restart and a components rebuild keep it.
///
/// Every mutation carries the epoch of the app half that asks
/// (`GeckoBrowserApi.beginAppHalfEpoch`), and is refused once a newer half
/// has been named (`stale-epoch`): no late mutation of a replaced half can
/// land after the read that replaced it without being in it. An app half
/// binds it before its first read. Every call is refused with `no-profile`
/// until a profile is committed.
///
/// Registered when the plugin attaches, before the engine starts: both
/// routing producers read it before their first push.
@HostApi()
abstract class GeckoIsolationHoldsApi {
  /// Binds the registry to the app half [epoch] names and returns the holds;
  /// `stale-epoch` once a newer half has been named. Its first bind also ends
  /// the windows of the notification clicks delivered with a hold
  /// (`GeckoPushApi.deliverNotificationClick`), which the replaced halves'
  /// handed out: this half judges their holds by what it reads now. A bind
  /// again by the same half (a rebuild, a retry) ends nothing.
  IsolationHoldsSnapshot bindIsolationHolds(int epoch);

  /// The holds now, without binding: for an app half that lost a reply.
  IsolationHoldsSnapshot readIsolationHolds();

  /// Adds [holds] for the app half [epoch] names. A hold whose id is
  /// there already stays as it is, except that one asked for again with the
  /// [IsolationHoldLifetime.process] lifetime keeps it from then on.
  IsolationHoldsSnapshot holdIsolationContexts(
    int epoch,
    List<IsolationHold> holds,
  );

  /// Ends the holds [holdIds] names for the app half [epoch] names. An id
  /// that is not there changes nothing.
  IsolationHoldsSnapshot releaseIsolationHolds(int epoch, List<String> holdIds);

  /// Ends those of the holds [holdIds] names that no tab is recorded on
  /// yet ([IsolationHold.tabId]), for the app half [epoch] names, and
  /// keeps the rest: for the holds of notification clicks
  /// ([GeckoPushApi.deliverNotificationClick]) before a freeze or deletion of
  /// their container reads what runs in it. On the main thread, where a
  /// click's window is checked against its hold and recorded on it, so from
  /// then on no window opens on an ended one, and the snapshot names every
  /// window recorded on one that stays.
  IsolationHoldsSnapshot releaseIsolationHoldsWithoutTab(
    int epoch,
    List<String> holdIds,
  );

  /// The isolation contexts of the web apps installed in every profile (the
  /// `iso1_` ids their launcher shortcuts carry). Native launches a web app
  /// with no Dart call and no tab row (`IntentReceiverActivity`), one of
  /// another profile too once the user chooses to open it in this one, so
  /// both routing producers count these contexts known, each by the rows and
  /// holds it has, or in no container. Read from the shortcuts alone, so it
  /// needs no browser components.
  List<String> webAppIsolationContexts();
}

/// Native's copy of the tab locks, which it enforces for every removal
/// (`TabCloseProtection`). Dart's `tab.is_locked` is the record of what the user
/// asked for; native's set always contains it.
///
/// Registered when the plugin attaches: [bootstrapLockedTabs] runs before the
/// engine starts.
@HostApi()
abstract class GeckoTabLockApi {
  /// The trusted, profile-scoped startup snapshot from the database. Not
  /// checked against open tabs, which are not restored yet; works before the
  /// browser components exist. Replaces the persisted set. Throws when it could
  /// not be persisted, and the previous set stays in force.
  void bootstrapLockedTabs(List<String> tabIds);

  /// An interactive change, checked against the open tabs. Locking also writes
  /// the session file before answering, so a tab that was just opened cannot
  /// be locked and then lost to process death before the next autosave.
  @async
  TabLockChange setTabLocked(String tabId, bool locked);

  /// Which of [tabIds] native holds locked right now.
  List<String> lockedTabIdsAmong(List<String> tabIds);

  /// After the session restore and Dart's catch-up only: native's set becomes
  /// [tabIds] limited to the open tabs. Returns the ids that were dropped.
  /// Throws when the new set could not be persisted, and the old one stays.
  List<String> reconcileLockedTabs(List<String> tabIds);
}

/// Whether a tab's page is in memory (section 3.3 of
/// `plans/TAB_LOCK_AND_FREEZE_IMPLEMENTATION_PLAN.md`).
enum TabResidency {
  /// No engine session: the page loads when something asks for it.
  unloaded,

  /// A session is being created.
  initializing,

  /// The page is in memory.
  resident,

  /// The page's content process crashed.
  crashed,
}

/// A tab's own sleep hold: while it has one, nothing loads the page until the
/// tab is woken. Independent of any restriction of its container (D26).
enum TabSleepHold { none, manual, automatic }

/// What native is doing to a tab, or to a container's contexts, right now.
enum LifecycleOperationState { idle, sleeping, freezing, resuming }

/// Why a lifecycle operation did not do what was asked.
enum LifecycleFailure {
  /// No such tab is open.
  unknownTab,

  /// Something the tab is doing would be cut off; see the blockers.
  protectedActivity,

  /// The page's state did not reach native in time, so it was left loaded.
  flushTimedOut,

  /// GeckoView could not save the page's state, so it was left loaded.
  flushFailed,

  /// The tab's session was replaced while it was being put to sleep.
  sessionChanged,

  /// A newer sleep or wake of the same tab took over.
  superseded,

  /// The browser components were rebuilt while the operation ran.
  componentsReplaced,

  /// An automatic sleep found the tab no longer eligible right before its
  /// teardown: shown, selected, kept awake, the policy turned off, or no
  /// longer over the resident limit. An automatic freeze found its container
  /// used, kept awake, busy or no longer scheduled; nothing stays restricted.
  noLongerEligible,

  /// A tab outside the container uses one of its contexts, or a context is
  /// another container's or is being deleted.
  contextShared,

  /// A tab joined the container's contexts after Dart's check.
  membershipChanged,

  /// A tab Dart counts in the container runs outside its contexts (an
  /// extension's tab in the default storage), so the freeze would not stop
  /// it.
  memberOutsideContexts,

  /// A custom tab or web app runs in one of the contexts (D18).
  openInExternalWindow,

  /// The engine refused the restriction, and it was rolled back: nothing is
  /// restricted.
  engineRefused,

  /// The engine's restriction could not be confirmed either way, and neither
  /// could its rollback: the contexts stay restricted (D22).
  rollbackUnconfirmed,

  /// Something of the contexts was still running when the quiescence wait
  /// ended; see `FreezeOperationResult.stillRunning`.
  quiescenceTimedOut,

  /// The registry could not be written, so the step that needed it did not
  /// run.
  notPersisted,

  /// The registry was found damaged; every container is frozen until the
  /// containers have been reconstructed (D23).
  recoveryPending,

  /// The operation needs the browser components, and there are none.
  componentsUnavailable,

  /// A release could not remove the context's push subscriptions or clear its
  /// data yet; it stays restricted and is retried (D32).
  cleanupFailed,
}

/// Activity that putting a tab to sleep would cut off (D13).
enum ProtectedActivity {
  /// Media is playing. Asks: confirmed with `stopMedia`.
  media,

  /// Camera, microphone or screen sharing is in use. Refuses.
  recording,

  /// The page holds form input. Asks: confirmed per tab with
  /// `discardFormDataTabIds`. An automatic sleep or freeze takes it only from
  /// a tab off screen, or a container unused, for an hour.
  formData,

  /// A file was chosen for upload on this page. Refuses.
  upload,

  /// The page is being printed or saved as PDF. Refuses.
  printOrPdf,

  /// A download started from this tab is still running. Refuses.
  download,

  /// The page is the result of a form submission, which cannot be restored as
  /// it was. Asks: confirmed with `discardPostResult`.
  postResult,

  /// A download whose context is not known is running, and it cannot be told
  /// apart from one of the container's (5.11). Refuses a freeze.
  unattributedDownload,
}

/// A tab's lifecycle as native enforces it. Sent on every change and on
/// `syncEvents`.
class TabLifecycleState {
  final String tabId;
  final TabResidency residency;
  final TabSleepHold sleepHold;
  final LifecycleOperationState operation;

  /// The tab's context is restricted (its container is frozen, or the
  /// registry is in recovery): nothing loads it until Resume.
  final bool contextFrozen;

  const TabLifecycleState({
    required this.tabId,
    required this.residency,
    required this.sleepHold,
    required this.operation,
    required this.contextFrozen,
  });
}

/// What [GeckoTabLifecycleApi.sleepTabs] did to one tab.
class TabSleepResult {
  final String tabId;

  /// The tab is held asleep now (also when it already was).
  final bool asleep;

  /// Null when [asleep].
  final LifecycleFailure? failure;

  /// With [LifecycleFailure.protectedActivity]: everything that kept the tab
  /// awake, the askable ones included.
  final List<ProtectedActivity> blockers;

  const TabSleepResult({
    required this.tabId,
    required this.asleep,
    required this.failure,
    required this.blockers,
  });
}

/// Automatic tab sleep (5.9), built in Dart from the effective settings. Off
/// unless [enabled]; evaluated only while WebLibre is in the foreground.
class TabSleepPolicy {
  final bool enabled;

  /// A tab off screen this long is put to sleep.
  final int idleMinutes;

  /// When set, the tabs off screen longest are put to sleep while more than
  /// this many have their page loaded. Soft: tabs that cannot sleep stay.
  final int? residentLimit;

  /// "Keep awake" tabs (D30), never put to sleep automatically. A container
  /// with one of them as a member is never frozen automatically either.
  final List<String> exemptTabIds;

  /// Containers to freeze automatically (phase C2). Evaluated whether or not
  /// [enabled] is set: that switch is automatic tab sleep only.
  final List<ContainerAutoFreeze> containers;

  const TabSleepPolicy({
    required this.enabled,
    required this.idleMinutes,
    required this.residentLimit,
    required this.exemptTabIds,
    required this.containers,
  });
}

/// One container that freezes automatically after [afterMinutes] unused,
/// counted while WebLibre is in the foreground (5.9). Native only detects
/// that it is due and tells Dart (`onContainerFreezeDue`); only Dart's gated
/// preflight starts the freeze (D21).
class ContainerAutoFreeze {
  final String ownerId;

  /// Its own context and those of its isolated tabs, as Dart last saw them.
  /// For detection only: the freeze itself uses the contexts Dart passes.
  final List<String> contextIds;

  final int afterMinutes;

  const ContainerAutoFreeze({
    required this.ownerId,
    required this.contextIds,
    required this.afterMinutes,
  });
}

/// Where a context stands in a container freeze (5.4–5.6). The registry
/// stores only the restricted phases; [unrestricted] appears in replies.
enum ContextFreezePhase {
  unrestricted,
  freezing,
  frozen,
  failed,
  resuming,
  deletionPending,
  releasing,
  orphaned,
}

/// Whether the registry could be read (D23). In [recovery] every
/// non-default context is restricted until the containers are reconstructed.
enum LifecycleRegistryMode { normal, recovery }

/// The last engine command acknowledged for a context (D33): what the UI says
/// about background activity follows this, never the stored phase alone.
enum EngineEnforcement { enforced, uncertain, lifted }

/// What can still be running in a context when a quiescence wait ends.
enum FreezeActivity {
  serviceWorkers,
  documents,
  processes,
  channels,
  connections,
  webSockets,
  sockets,
}

/// One restricted context, as the registry holds it.
class ContextFreezeState {
  final String contextId;

  /// The container the context belongs to; null for an orphaned context.
  final String? ownerId;

  final ContextFreezePhase phase;

  /// With [ContextFreezePhase.deletionPending]: the phase it had before.
  final ContextFreezePhase? previousPhase;

  /// Why the last operation on it did not finish, while it has not since.
  final LifecycleFailure? failure;

  final EngineEnforcement enforcement;

  /// A freeze or Resume of its container is running.
  final LifecycleOperationState operation;

  /// Frozen by the reconstruction after the registry was found damaged, not
  /// by the user (5.6).
  final bool recovered;

  /// Push messages consumed unread while it was restricted (5.8).
  final int undeliveredPushCount;

  const ContextFreezeState({
    required this.contextId,
    required this.ownerId,
    required this.phase,
    required this.previousPhase,
    required this.failure,
    required this.enforcement,
    required this.operation,
    required this.recovered,
    required this.undeliveredPushCount,
  });
}

/// A container its contexts' records hold: frozen, being frozen, resumed or
/// deleted, or a freeze or Resume of it did not finish. A `releasing` record
/// only waits for its data to be deleted and an `orphaned` one has no
/// container, so neither holds one. Computed natively from the records.
class OwnerFreezeState {
  final String ownerId;

  /// When its contexts differ (a Resume confirmed for some), the phase that
  /// needs attention first.
  final ContextFreezePhase phase;

  /// The weakest of its contexts'.
  final EngineEnforcement enforcement;

  /// A freeze or Resume of it is running.
  final LifecycleOperationState operation;

  /// Frozen by the reconstruction after the registry was found damaged (5.6).
  final bool recovered;

  /// Push messages consumed unread while it was restricted, over its
  /// contexts (5.8).
  final int undeliveredPushCount;

  /// The contexts whose records hold it.
  final List<String> contextIds;

  const OwnerFreezeState({
    required this.ownerId,
    required this.phase,
    required this.enforcement,
    required this.operation,
    required this.recovered,
    required this.undeliveredPushCount,
    required this.contextIds,
  });
}

/// The registry as a whole. [revision] increases with every change in this
/// process; a snapshot with a lower one is older (D27).
class LifecycleSnapshot {
  final LifecycleRegistryMode mode;
  final int revision;
  final List<ContextFreezeState> contexts;

  /// The containers [contexts] hold, by the same records.
  final List<OwnerFreezeState> owners;

  const LifecycleSnapshot({
    required this.mode,
    required this.revision,
    required this.contexts,
    required this.owners,
  });
}

/// One thing that kept a container from being frozen: a tab's activity, or a
/// running download.
class FreezeBlocker {
  final String? tabId;
  final String? downloadId;
  final ProtectedActivity activity;

  const FreezeBlocker({
    required this.tabId,
    required this.downloadId,
    required this.activity,
  });
}

/// What a container operation did. For messages only: the membership gate
/// rebuilds its state from a fresh snapshot, never from this (D27).
class FreezeOperationResult {
  final String ownerId;

  /// The owner's phase afterwards; [ContextFreezePhase.unrestricted] when it
  /// has no restricted context left.
  final ContextFreezePhase phase;

  final int revision;
  final LifecycleFailure? failure;

  /// With [LifecycleFailure.protectedActivity].
  final List<FreezeBlocker> blockers;

  /// With [LifecycleFailure.quiescenceTimedOut].
  final List<FreezeActivity> stillRunning;

  /// The contexts the operation could not settle.
  final List<String> unsettledContextIds;

  const FreezeOperationResult({
    required this.ownerId,
    required this.phase,
    required this.revision,
    required this.failure,
    required this.blockers,
    required this.stillRunning,
    required this.unsettledContextIds,
  });
}

/// What one release (D32) did to one context.
class ContextReleaseResult {
  final String contextId;

  /// The record is gone and the engine no longer restricts the context.
  final bool released;

  final LifecycleFailure? failure;

  /// Native deleted the context's data, acknowledged. False for a context
  /// without a record: it is released at once and its caller's own cleanup
  /// applies.
  final bool dataCleared;

  const ContextReleaseResult({
    required this.contextId,
    required this.released,
    required this.failure,
    required this.dataCleared,
  });
}

/// A container with its own context, and the isolation contexts of its tabs,
/// for the reconstruction after a damaged registry (5.6).
class ContainerContexts {
  final String ownerId;
  final List<String> contextIds;

  const ContainerContexts({required this.ownerId, required this.contextIds});
}

/// Tab sleep (phase T1 of `plans/TAB_LOCK_AND_FREEZE_IMPLEMENTATION_PLAN.md`).
/// The holds are process-wide in native (`TabLifecycleRegistry`); the
/// operations need the browser components and fail with `componentsReplaced`
/// when those are rebuilt meanwhile.
@HostApi()
abstract class GeckoTabLifecycleApi {
  /// Puts [tabIds] to sleep: holds each, checks what it is doing (D13), saves
  /// its state and unloads its page. Media and a POST result only refuse
  /// unless confirmed with [stopMedia] and [discardPostResult]; form input
  /// only for the tabs of [discardFormDataTabIds], the ones the user was
  /// asked about, so input found in another tab on the retry still refuses.
  @async
  List<TabSleepResult> sleepTabs(
    List<String> tabIds,
    bool stopMedia,
    bool discardPostResult,
    List<String> discardFormDataTabIds,
  );

  /// Clears [tabId]'s sleep hold (the placeholder's Wake, the menus' Wake, a
  /// navigation): only while the routing this process installed covers the
  /// tab's context (D34), so nothing of it goes out another way. A tab on
  /// screen loads at once; any other loads when it is shown or something
  /// reaches it. A sleeping tab never wakes by coming on screen (D10).
  /// Returns whether it was woken; false for a tab that is not open. Waiting
  /// out the install window at a cold start is the caller's.
  bool wakeTab(String tabId);

  /// [tabId]'s lifecycle as native has it now. `onTabLifecycleChange`
  /// reaches Dart some time after a hold is placed, so a decision that must
  /// not miss one (a navigation the user asked for, 5.2.1) asks here. Null
  /// for a tab that is not open.
  TabLifecycleState? getTabLifecycleState(String tabId);

  /// Replaces the automatic sleep policy. Process-wide: kept across a
  /// components rebuild, and accepted before the components exist.
  void setSleepPolicy(TabSleepPolicy policy);

  /// Freezes a container's contexts (5.4). Called only from Dart's gated
  /// preflight (D21). [memberTabIds] are the tabs Dart found in the
  /// container; a tab of [contextIds] outside them refuses the freeze.
  /// [stopMedia], [discardPostResult] and [discardFormDataTabIds] (the tabs
  /// whose form input the user agreed to lose) confirm what the user was
  /// asked.
  @async
  FreezeOperationResult freezeContexts(
    String ownerId,
    List<String> contextIds,
    List<String> memberTabIds,
    bool stopMedia,
    bool discardPostResult,
    List<String> discardFormDataTabIds,
    bool automatic,
  );

  /// Resumes [ownerId]'s contexts (5.5): lifts the restriction, drains the
  /// deferred subscription changes and wakes [wakeTabId]. Routing for every
  /// context is the caller's to check first (D34). Also stops a running
  /// freeze of the owner ("Stop freezing and resume").
  @async
  FreezeOperationResult resumeContexts(String ownerId, String? wakeTabId);

  /// Before the container's row is deleted: its contexts become
  /// `deletionPending` and stay restricted (D28), and [deleteDataOf], storage
  /// of it without a record whose data the user asked to delete with it
  /// (D29), is written down as a data deletion, which restricts nothing
  /// until the row is gone.
  @async
  FreezeOperationResult beginContextDeletion(
    String ownerId,
    List<String> deleteDataOf,
  );

  /// The row delete did not happen: back to the phase each context had.
  @async
  FreezeOperationResult cancelContextDeletion(String ownerId);

  /// After the row delete: the release procedure for each of its contexts,
  /// also the storage of its data deletions, recorded as releasing first, so
  /// its push subscriptions go too and every start retries what is left.
  @async
  FreezeOperationResult completeContextDeletion(String ownerId);

  /// FULL start, normal mode, when the gate is seeded: matches the records
  /// against the containers that exist (5.5), starts pending releases in the
  /// background, and returns the snapshot afterwards.
  @async
  LifecycleSnapshot reconcileOwners(List<String> existingOwnerIds);

  /// The one release procedure (D32): releasing, push subscriptions removed,
  /// data cleared with an acknowledgment, then lifted and forgotten.
  @async
  List<ContextReleaseResult> releaseContexts(List<String> contextIds);

  /// Recovery mode only (D23): freezes each of [owners]' contexts explicitly,
  /// keeps every other context that has a registration or subscription as
  /// orphaned, releases [unfreezableContextIds] (used by tabs no freezable
  /// container owns), and ends the recovery. Refused in normal mode.
  @async
  LifecycleSnapshot reconstructFrozenContexts(
    List<ContainerContexts> owners,
    List<String> unfreezableContextIds,
  );

  /// The registry now. Works before the components exist (it is
  /// process-wide). Seeds the membership gate (5.7).
  LifecycleSnapshot getLifecycleSnapshot();

  /// What "Open WebLibre to resume" in a web app or custom tab window of a
  /// frozen context (D18) left for the browser, taken once; null when
  /// nothing is waiting. Kept in the process, never on an intent, so no
  /// other app can choose the storage it names.
  FrozenWindowHandoff? takeFrozenWindowHandoff();
}

/// The page a web app or custom tab window of a frozen context held, and the
/// storage it held it in, for the browser to open there (D18).
class FrozenWindowHandoff {
  /// The window's storage context: a container's or an isolation group's.
  final String contextId;

  /// The page; null when the window had none to give.
  final String? url;

  /// Whether the window was a private one: the page then opens in a private
  /// tab, kept out of the session and the history as the window kept it.
  final bool private;

  const FrozenWindowHandoff({
    required this.contextId,
    this.url,
    required this.private,
  });
}

/// A tab the pending undo close would bring back.
class PendingUndoTab {
  final String tabId;

  /// The context it ran in; null for the default one.
  final String? contextId;

  const PendingUndoTab({required this.tabId, this.contextId});
}

@HostApi()
abstract class GeckoTabsApi {
  /// The ids of every tab in the store right now, in its order — what the
  /// next `onTabListChange` will report, without its debounce.
  List<String> getTabIds();

  /// The selected tab in the store right now — what the next
  /// `onSelectedTabChange` will report, without its debounce.
  String? getSelectedTabId();

  /// The ids of the tabs in the store right now that run in session context
  /// [contextId], private ones included. Read straight from the store, so a
  /// tab the engine opened a moment ago is in it before any event reports it.
  List<String> getTabIdsInContext(String contextId);

  /// The ids of the custom tabs and web app windows in the store right now
  /// that run in one of [contextIds]. They are not tabs: closing tabs never
  /// reaches them.
  List<String> getCustomTabIdsInContexts(List<String> contextIds);

  void syncEvents({
    required bool onSelectedTabChange,
    required bool onTabListChange,
    required bool onRestoreComplete,
    required bool onTabContentStateChange,
    required bool onIconChange,
    required bool onSecurityInfoStateChange,
    required bool onReaderableStateChange,
    required bool onHistoryStateChange,
    required bool onFindResults,
    required bool onThumbnailChange,
    required bool onBrowserExtensionsChange,
    required bool onPageExtensionsChange,
    required bool onBrowserExtensionIcons,
    required bool onPageExtensionIcons,
    required bool onTranslationStateChange,
    required bool onTabLifecycleChange,
  });

  void selectTab({required String tabId});

  /// Removes [tabId] unless it is locked, and reports what happened.
  TabRemovalResult removeTab({required String tabId});

  /// Removes [tabId], a tab WebLibre could not write a row for after it was
  /// created: not undoable and kept off recently closed, since a copy brought
  /// back would have no container to load in. Its engine session's close is
  /// started before returning rather than later, as a removal does; Gecko
  /// tears it down on its own thread afterwards and reports nothing when
  /// done. The session file is written before it returns: an autosave may
  /// have saved the tab already, and a process that ended before the next
  /// one would restore it without a row. True when the tab is gone, false
  /// when a lock keeps it or it was gone already. Throws when the removal
  /// could not be written, the tab gone from memory.
  @async
  bool removeUnsavedTab({required String tabId});

  String addTab({
    required String url,
    required bool selectTab,
    required bool startLoading,
    required String? parentId,
    required LoadUrlFlagsValue flags,
    required String? contextId,
    //engineSession: EngineSession? = null,
    required SourceValue source, //Internal.NewTab
    //searchTerms: String = "",
    required bool private,
    required HistoryMetadataKey? historyMetadata,
    //isSearch: Boolean = false,
    //searchEngineName: String? = null,
    required Map<String, String>? additionalHeaders,

    /// Whether the container this tab is being created in is excluded from
    /// history. Applied before the tab starts loading, so the first visit can't
    /// outrun the exclusion snapshot Dart pushes once the tab is persisted.
    required bool excludeFromHistory,

    /// Whether the parent tab's page is the load's referrer, so it loads as if
    /// that page had linked to it (its principal and referrer policy). False
    /// for pages the browser itself opens beside the parent, such as
    /// about:certificate, which web content may not link to.
    required bool parentIsReferrer,

    /// The isolation hold of the open this tab is for: native records the
    /// tab on it as it creates the tab (`IsolationHold.tabId`).
    required String? isolationHoldId,
  });

  List<String> addMultipleTabs({
    required List<AddTabParams> tabs,
    required String? selectTabId,

    /// Whether the container these tabs are being created in is excluded from
    /// history. One value for the batch: they all land in the same container.
    /// See `addTab`.
    required bool excludeFromHistory,
  });

  void removeAllTabs({required bool recoverable});

  /// Removes [ids], keeping locked tabs, and reports what happened.
  TabRemovalResult removeTabs({required List<String> ids});

  void removeNormalTabs();

  void removePrivateTabs();

  /// The tabs the pending undo close would bring back, each with the context
  /// it ran in; empty when there is none.
  List<PendingUndoTab> pendingUndoTabs();

  /// Restores the most recently closed tabs, if the engine still has them,
  /// and answers once they are back in the store: AC restores them in a
  /// coroutine of its own, after the undo was dispatched.
  ///
  /// Only when the pending undo close brings back exactly [expectedTabIds]
  /// (as [pendingUndoTabs] listed them), so that what the caller checked is
  /// what comes back: a close in between replaced it otherwise.
  ///
  /// Returns the ids of the tabs that came back; empty when the engine had
  /// none to restore, or other ones, and then the tab list does not change
  /// at all.
  @async
  List<String> undo(List<String> expectedTabIds);

  /// Drops the pending undo close when it would bring back one of [tabIds] or
  /// a tab that ran in one of [contextIds], so that nothing comes back into a
  /// deleted container. Its other tabs go on the recently closed list, as
  /// they would once the undo ran out. Returns whether it dropped it.
  bool discardUndoOf(List<String> tabIds, List<String> contextIds);

  //restoreTabs invokes splitted
  void restoreTabsByList({
    required List<RecoverableTab> tabs,
    required String? selectTabId,
    required RestoreLocation restoreLocation,
  });
  //The calls with engin storage for restore are not supported at the moment

  //selectOrAddTab invokes splitted
  /// Selects an already existing tab with the matching [HistoryMetadataKey] or otherwise
  /// creates a new tab with the given [url].
  String selectOrAddTabByHistory({
    required String url,
    required HistoryMetadataKey historyMetadata,
  });

  /// Selects an already existing tab displaying [url] or otherwise creates a new tab.
  String selectOrAddTabByUrl({
    required String url,
    required bool private,
    required SourceValue source, // = Internal.newTab,
    required LoadUrlFlagsValue flags,
    required bool ignoreFragment,
  });

  String duplicateTab({
    required String? selectTabId,
    required bool selectNewTab,
    required String? newContextId,

    /// Whether the container the duplicate is being created in is excluded from
    /// history. Cannot be inherited from the source tab: a duplicate can be sent
    /// to a different container than the one it was copied from. See `addTab`.
    required bool excludeFromHistory,

    /// See `addTab`.
    required String? isolationHoldId,
  });

  void moveTabs({
    required List<String> tabIds,
    required String targetTabId,
    required bool placeAfter,
  });

  String migratePrivateTabUseCase({
    required String tabId,
    required String? alternativeUrl,
  });

  /// DER encoding of the server certificate the engine reports for [tabId].
  ///
  /// Null when the engine has none: plain http, an unknown identity, a
  /// certificate error page, or a page with loaded mixed active content.
  /// A site loaded through a security exception still has one.
  Uint8List? getSecurityCertificate({required String tabId});
}

@HostApi()
abstract class GeckoFindApi {
  void findAll(String? tabId, String text);
  void findNext(String? tabId, bool forward);
  void clearMatches(String? tabId);
}

@HostApi()
abstract class GeckoIconsApi {
  @async
  IconResult loadIcon(IconRequest request);
}

class GeckoPref {
  final String name;
  final Object? value;
  final Object? defaultValue;
  final Object? userValue;
  final bool hasUserChangedValue;

  GeckoPref(
    this.name,
    this.value,
    this.defaultValue,
    this.userValue,
    this.hasUserChangedValue,
  );
}

@HostApi()
abstract class GeckoPrefApi {
  @async
  Map<String, GeckoPref> getPrefs(List<String> preferenceFilter);
  @async
  Map<String, GeckoPref> applyPrefs(Map<String, Object> prefs);

  /// Writes [prefs] to Gecko's default branch instead of the user branch.
  ///
  /// Default values are not persisted, so they must be written on every
  /// start, and dropping one leaves nothing behind. A user-branch value of the
  /// same preference still wins over it.
  @async
  Map<String, GeckoPref> applyDefaultPrefs(Map<String, Object> prefs);
  @async
  void resetPrefs(List<String> preferenceNames);

  void startObserveChanges();
  void stopObserveChanges();
  @async
  void registerPrefForObservation(String name);
  @async
  void unregisterPrefForObservation(String name);
}

/// Type of ML model operation
enum MlProgressType { downloading, loadingFromCache, runningInference }

/// Status of the ML operation
enum MlProgressStatus { initiate, sizeEstimate, inProgress, done }

/// Progress information for ML model operations
class MlProgressData {
  /// The type of ML model being loaded
  final String modelType;

  /// Percentage of completion (0-100)
  final double progress;

  /// Type of operation (download, cache load, or inference)
  final MlProgressType type;

  /// Current status of the operation
  final MlProgressStatus status;

  /// Total bytes loaded so far
  final int totalLoaded;

  /// Bytes loaded in current update
  final int currentLoaded;

  /// Total size estimate
  final int total;

  /// Units of measurement (e.g., "bytes")
  final String units;

  /// Whether the operation completed successfully
  final bool ok;

  /// Unique identifier for this operation
  final String? id;

  const MlProgressData({
    required this.modelType,
    required this.progress,
    required this.type,
    required this.status,
    required this.totalLoaded,
    required this.currentLoaded,
    required this.total,
    required this.units,
    required this.ok,
    this.id,
  });
}

@HostApi()
abstract class GeckoMlApi {
  @async
  String predictDocumentTopic(List<String> documents);
  @async
  List generateDocumentEmbeddings(List<String> documents);
  @async
  void clearMlCache();
}

@HostApi()
abstract class GeckoBrowserExtensionApi {
  @async
  List<Object> getMarkdown(List<String> htmlList);
}

class GeckoProxySettings {
  final String id;
  final String title;
  final String type;
  final String host;
  final int port;
  final String? username;
  final String? password;
  final bool proxyDNS;
  final bool doNotProxyLocal;

  const GeckoProxySettings({
    required this.id,
    required this.title,
    required this.type,
    required this.host,
    required this.port,
    this.username,
    this.password,
    this.proxyDNS = true,
    this.doNotProxyLocal = true,
  });
}

/// The complete container routing state, as owned by the app.
///
/// The proxy extension's store is memory-only: it dies with the background
/// script and starts empty, and an empty store routes every request directly.
/// Incremental mutation messages can therefore never establish routing safely —
/// they are unacknowledged, and a store that lost them looks identical to one
/// that was deliberately configured for direct connections. A snapshot replaces
/// the extension's whole state at once and is acknowledged, so both sides can
/// agree on what is installed.
class GeckoProxyRoutingSnapshot {
  /// Monotonic counter identifying this snapshot. Echoed back on acknowledgement.
  final int generation;

  /// Every proxy endpoint currently available, keyed by [GeckoProxySettings.id].
  final List<GeckoProxySettings> proxies;

  /// Cookie-store context to the proxy ids it routes through. An empty list is
  /// an explicit direct connection, which is distinct from having no entry.
  final Map<String, List<String>> relations;

  /// Scope ids for explicitly-direct contexts, used to decide which direct
  /// contexts count as equivalent for site-assignment purposes.
  final Map<String, String> directScopes;

  /// Assigned site origin to the context it belongs to.
  final Map<String, String> siteAssignments;

  /// Strict-mode enforcement map. Keys are Gecko cookie-store contexts to
  /// enforce (a strict container's base context plus its isolated tabs'
  /// isolation contexts); each value contains the container base contexts that
  /// site assignments are keyed on. Tabs in these contexts may only load
  /// origins assigned to one of the mapped base contexts (exact match, no proxy
  /// equivalence); any other top-level navigation is cancelled and reported
  /// back with `strict = true`.
  final Map<String, List<String>> strictContexts;

  /// Ids named by [relations] but absent from [proxies] whose endpoint is still
  /// expected to appear — proxy backends the app is bringing up right now
  /// (autostart, or a start the user just asked for).
  ///
  /// Routing is published before its endpoints on purpose, so a slow Tor
  /// bootstrap costs the containers that use Tor their connectivity rather than
  /// costing the whole browser its routing. The extension blocks a relation
  /// with no live endpoint; this tells it the difference between "blocked
  /// because the backend is not running" and "blocked because it has not
  /// finished starting", so the second one can be waited out instead of turned
  /// into an error page.
  ///
  /// Per id, not per snapshot: a container routed through a sing-box profile
  /// nobody is starting must fail immediately even while Tor happens to be
  /// bootstrapping for some other container.
  final List<String> awaitingProxyIds;

  /// The `iso1_` isolation contexts whose policy this snapshot decided, sorted:
  /// their membership, assignments and overrides are in it, a context
  /// decided to be in no container included (it takes the general route).
  /// An isolated context it does not list is unknown, which is neither
  /// direct nor the general route: the extension holds its requests until a
  /// snapshot lists it, and blocks them if none does in time
  /// (`shared/routing/README.md`).
  final List<String> knownIsolationContexts;

  /// Those of [knownIsolationContexts] whose policy depends on what only
  /// this process holds (a native isolation hold, an open in flight), sorted.
  /// A seed filed from this snapshot for a later process does not list them
  /// as known: their holds end with this process.
  final List<String> heldIsolationContexts;

  const GeckoProxyRoutingSnapshot({
    required this.generation,
    required this.proxies,
    required this.relations,
    required this.directScopes,
    required this.siteAssignments,
    required this.strictContexts,
    required this.awaitingProxyIds,
    required this.knownIsolationContexts,
    required this.heldIsolationContexts,
  });
}

/// A launch that cannot be served until a proxy it needs is running.
///
/// Custom Tab and PWA launches are decided natively, before — and often
/// without — the app half existing. When the container a launch belongs to
/// routes through a proxy that is not running, the launch is blocked and
/// nothing in the launch path can change that: sing-box and Tor both live in
/// the Flutter isolate. So the need is recorded natively and handed to the app
/// half, which is the half that can act on it.
class GeckoRoutingDemand {
  /// The cookie-store context the waiting launch's traffic is keyed on.
  final String contextId;

  /// Encoded proxy connection ids that context routes through and that have no
  /// live endpoint — everything that has to come up for the launch to load.
  final List<String> proxyIds;

  const GeckoRoutingDemand({required this.contextId, required this.proxyIds});
}

/// What the extension is currently known to have installed.
class GeckoProxyRoutingStatus {
  /// Whether the extension has acknowledged the most recently pushed snapshot.
  /// While false, the extension blocks every request rather than connecting
  /// directly, so this is the signal for "routing is safe to use".
  final bool ready;

  /// Generation the extension last acknowledged, or null if it never has.
  final int? acknowledgedGeneration;

  const GeckoProxyRoutingStatus({
    required this.ready,
    this.acknowledgedGeneration,
  });
}

@HostApi()
abstract class GeckoContainerProxyApi {
  /// Replaces the extension's entire routing state and waits for it to be
  /// acknowledged. Returns the generation the extension applied.
  ///
  /// The snapshot is cached natively and replayed whenever the extension's
  /// native port reconnects, so a background-script restart cannot leave the
  /// extension running with state the app believes it still has.
  @async
  int applySnapshot(GeckoProxyRoutingSnapshot snapshot);

  /// Liveness only: whether the extension's port answers. Says nothing about
  /// whether routing is configured — use [routingStatus] for that.
  @async
  bool healthcheck();

  /// Locally cached view of what the extension acknowledged. Does not talk to
  /// the extension, so it is safe to call on a hot path.
  GeckoProxyRoutingStatus routingStatus();

  /// Whether the routing this process installed covers every one of
  /// [contextIds] the way a pane requires before it wakes a tab: a direct
  /// relation, a live proxy, or one that is still starting. False while none
  /// is installed, and for a context whose proxy has no endpoint. Reads the
  /// same cached state as [routingStatus].
  bool routingCoversContexts(List<String> contextIds);

  /// The oldest launch waiting for a proxy to be started, or null when none is.
  /// Consumes it: a demand is answered by starting what it names.
  ///
  /// Answers immediately, including when there is nothing to answer with. That
  /// is what lets startup resolve "no launch is waiting" without holding every
  /// endpoint-less route open while it finds out.
  GeckoRoutingDemand? takeRoutingDemand();

  /// Completes when a launch registers a demand, consuming it as
  /// [takeRoutingDemand] does. Never completes on its own.
  ///
  /// A launch into a proxied container can arrive at any point in the life of
  /// the process, long after startup has settled what it brings up, and the
  /// window in which it can be served is the few seconds it spends waiting. A
  /// push would be lost whenever it arrived before the app half was listening —
  /// which is every cold start, the case this exists for — so the app half asks
  /// and native answers when there is something to say.
  @async
  GeckoRoutingDemand nextRoutingDemand();
}

@HostApi()
abstract class GeckoCookieApi {
  @async
  Cookie getCookie(
    String? firstPartyDomain,
    String name,
    CookiePartitionKey? partitionKey,
    String? storeId,
    String url,
  );

  @async
  List<Cookie> getAllCookies(
    String? domain,
    String? firstPartyDomain,
    String? name,
    CookiePartitionKey? partitionKey,
    String? storeId,
    String url,
  );

  @async
  void setCookie(
    String? domain,
    int? expirationDate,
    String? firstPartyDomain,
    bool? httpOnly,
    String? name,
    CookiePartitionKey? partitionKey,
    String? path,
    CookieSameSiteStatus? sameSite,
    bool? secure,
    String? storeId,
    String url,
    String? value,
  );

  @async
  void removeCookie(
    String? firstPartyDomain,
    String name,
    CookiePartitionKey? partitionKey,
    String? storeId,
    String url,
  );
}

class ContainerSiteAssignment {
  final String requestId;
  final String? tabId;
  final String? originUrl;
  final String url;
  final bool blocked;

  /// True when the navigation was cancelled because the tab's container is in
  /// strict mode and the target origin is not assigned to it (as opposed to an
  /// ordinary re-open-in-assigned-container block). Strict blocks have no
  /// destination container; the app just surfaces a message.
  final bool strict;

  ContainerSiteAssignment({
    required this.requestId,
    required this.tabId,
    required this.originUrl,
    required this.url,
    required this.blocked,
    required this.strict,
  });
}

class ProxyLoadError {
  final String? tabId;
  final String? contextId;
  final String? url;
  final String errorType;

  ProxyLoadError({
    required this.tabId,
    required this.contextId,
    required this.url,
    required this.errorType,
  });
}

@FlutterApi()
abstract class GeckoStateEvents {
  @asyncCallback
  void onViewReadyStateChange(int sequence, bool state);
  @asyncCallback
  void onEngineReadyStateChange(int sequence, bool state);
  @asyncCallback
  void onIconUpdate(int sequence, String url, Uint8List bytes);

  /// [parentId] is the engine's opener for the tab — set for a tab opened
  /// from a page (`window.open`, `target="_blank"`) — so the app can place the
  /// row beside its opener the moment it is inserted.
  ///
  /// [contextId] is the session context the tab runs in (null for the default
  /// storage), so a tab with no opener, such as the page a notification's
  /// service worker opens, can be filed under the container whose storage it
  /// uses rather than whichever one is selected.
  ///
  /// [notificationWindow] is set for the page a service worker's
  /// `clients.openWindow()` opened, which Gecko allows only while the worker
  /// handles a notification click: the engine created and selected it with
  /// nothing in Dart asking for it, and it goes where the click's approval
  /// decided. Null for any other tab.
  @asyncCallback
  void onTabAdded(
    int sequence,
    String tabId,
    String? parentId,
    String? contextId,
    NotificationWindowFiling? notificationWindow,
  );

  @asyncCallback
  void onTabListChange(int sequence, List<String> tabIds);

  @asyncCallback
  void onSelectedTabChange(int sequence, String? id);

  /// Mirrors `BrowserState.restoreComplete`: false until the native session
  /// restore has dispatched all persisted tabs into the store.
  @asyncCallback
  void onRestoreCompleteChange(int sequence, bool restoreComplete);

  @asyncCallback
  void onTabContentStateChange(int sequence, TabContentState state);
  @asyncCallback
  void onHistoryStateChange(int sequence, String id, HistoryState state);
  @asyncCallback
  void onReaderableStateChange(int sequence, String id, ReaderableState state);
  @asyncCallback
  void onSecurityInfoStateChange(
    int sequence,
    String id,
    SecurityInfoState state,
  );
  @asyncCallback
  void onIconChange(int sequence, String id, Uint8List? bytes);
  @asyncCallback
  void onThumbnailChange(int sequence, String id, Uint8List? bytes);

  @asyncCallback
  void onFindResults(int sequence, String id, List<FindResultState> results);
  @asyncCallback
  void onLongPress(int sequence, String id, HitResult hitResult);

  // void onScrollChange(int sequence, String tabId, int scrollY);
  @asyncCallback
  void onPreferenceChange(int sequence, GeckoPref value);

  @asyncCallback
  void onContainerSiteAssignment(int sequence, ContainerSiteAssignment details);

  @asyncCallback
  void onProxyLoadError(int sequence, ProxyLoadError details);

  @asyncCallback
  void onMlProgress(int sequence, MlProgressData progress);

  @asyncCallback
  void onDownloadStopped(int sequence, DownloadState state);

  @asyncCallback
  void onManifestUpdate(int sequence, String tabId, PwaManifest? manifest);

  @asyncCallback
  void onTranslationEngineStateChange(
    int sequence,
    TranslationEngineStateData state,
  );
  @asyncCallback
  void onTabTranslationStateChange(int sequence, TabTranslationStateData state);

  /// A tab's lifecycle changed: its residency, its sleep hold, or an operation
  /// on it began or ended.
  @asyncCallback
  void onTabLifecycleChange(int sequence, TabLifecycleState state);

  /// The user pressed Wake on a sleeping tab's placeholder. Native does not
  /// wake it: Dart checks the tab's routing first (D34), then calls
  /// `GeckoTabLifecycleApi.wakeTab`.
  @asyncCallback
  void onWakeRequested(int sequence, String tabId);

  /// The registry changed. For what the user sees; the membership gate reads
  /// its own snapshot (D27).
  @asyncCallback
  void onContextFreezeChange(int sequence, LifecycleSnapshot snapshot);

  /// The user pressed Resume on a frozen tab's placeholder. Native does not
  /// resume: Dart checks routing for every context first (D34).
  @asyncCallback
  void onResumeRequested(int sequence, String tabId);

  /// A freeze tore down [done] of [total] tabs (barrier 4).
  @asyncCallback
  void onContextFreezeProgress(
    int sequence,
    String ownerId,
    int done,
    int total,
  );

  /// No member of [ownerId] has been used for its automatic freeze time
  /// (5.9). Native freezes nothing on its own: Dart runs its gated preflight
  /// with `automatic` (D21). Sent again at the next evaluation while it stays
  /// due.
  @asyncCallback
  void onContainerFreezeDue(int sequence, String ownerId);
}

@FlutterApi()
abstract class GeckoSyncStateEvents {
  @asyncCallback
  void onAuthStateChanged(int sequence, SyncAccountInfo accountInfo);
  @asyncCallback
  void onSyncStarted(int sequence);
  @asyncCallback
  void onSyncCompleted(int sequence);
  @asyncCallback
  void onSyncError(int sequence, String? errorMessage);
}

@FlutterApi()
abstract class GeckoLogging {
  @asyncCallback
  void onLog(LogLevel level, String message);
}

@HostApi()
abstract class ReaderViewEvents {
  void onToggleReaderView(bool enable);
  void onAppearanceButtonTap();
}

@FlutterApi()
abstract class ReaderViewController {
  @asyncCallback
  void appearanceButtonVisibility(int sequence, bool visible);
}

@HostApi()
abstract class GeckoSelectionActionController {
  void setActions(List<CustomSelectionAction> actions);
}

@FlutterApi()
abstract class GeckoSelectionActionEvents {
  @asyncCallback
  void performSelectionAction(String id, String selectedText);
}

@HostApi()
abstract class GeckoAddonsApi {
  @async
  List<AddonInfo> getAddons(bool allowCache);

  @async
  AddonInfo? getAddonById(String addonId, bool allowCache);

  @async
  AddonStoreInfo? getAddonStoreInfo(String addonId);

  @async
  List<AddonListing> searchAddonListings(
    String query,
    AddonStoreApp app,
    int page,
    int pageSize,
  );

  @async
  List<AddonListing> getFeaturedAddonListings(AddonStoreApp app, int pageSize);

  void invokeAddonAction(String extensionId, WebExtensionActionType actionType);

  @async
  AddonInfo enableAddon(String addonId);

  @async
  AddonInfo disableAddon(String addonId);

  @async
  AddonInfo setAddonAllowedInPrivateBrowsing(String addonId, bool allowed);

  @async
  AddonInfo setAddonAutoUpdateEnabledForAddon(String addonId, bool enabled);

  @async
  void uninstallAddon(String addonId);

  @async
  AddonUpdateAttemptInfo? triggerAddonUpdate(String addonId);

  @async
  void triggerAllAddonUpdates();

  @async
  AddonUpdateAttemptInfo? getLastAddonUpdateAttempt(String addonId);

  /// Allows the new permissions of the request [requestId] names, the one the
  /// user saw, and runs the update. Null, allowing nothing, when that request
  /// is no longer the pending one.
  @async
  AddonUpdateAttemptInfo? acceptAddonUpdatePermissions(
    String addonId,
    String requestId,
  );

  /// Puts off the request [requestId] names until the next check asks again.
  /// Does nothing once a later check replaced it.
  @async
  void declineAddonUpdatePermissions(String addonId, String requestId);

  @async
  void installAddon(String url);

  @async
  bool isAddonAutoUpdateEnabled();

  @async
  void setAddonAutoUpdateEnabled(bool enabled);
}

@FlutterApi()
abstract class GeckoAddonEvents {
  @asyncCallback
  void onUpsertWebExtensionAction(
    int sequence,
    String extensionId,
    WebExtensionActionType actionType,
    WebExtensionData extensionData,
  );

  @asyncCallback
  void onRemoveWebExtensionAction(
    int sequence,
    String extensionId,
    WebExtensionActionType actionType,
  );

  @asyncCallback
  void onUpdateWebExtensionIcon(
    int sequence,
    String extensionId,
    WebExtensionActionType actionType,
    Uint8List icon,
  );

  @asyncCallback
  void onWebExtensionPopupRequested(String extensionId, String extensionName);

  @asyncCallback
  void onOpenAddonSettingsRequested(String addonId);
}

@HostApi()
abstract class GeckoSuggestionApi {
  @async
  AutocompleteResult? getAutocompleteSuggestion(String query);
  void querySuggestions(String text, List<GeckoSuggestionType> providers);
}

@FlutterApi()
abstract class GeckoSuggestionEvents {
  @asyncCallback
  void onSuggestionResult(
    int sequence,
    GeckoSuggestionType suggestionType,
    List<GeckoSuggestion> suggestions,
  );
}

@FlutterApi()
abstract class GeckoTabContentEvents {
  @asyncCallback
  void onContentUpdate(int sequence, TabContent content);
}

@HostApi()
abstract class GeckoDeleteBrowsingDataController {
  @async
  void deleteTabs();

  /// The ids of every tab the next session restore could bring back: the open
  /// normal tabs, and those still in the saved session, which lags behind
  /// (private tabs are never saved).
  @async
  List<String> getSessionTabIds();

  /// Deletes only the tabs the session restore brought back, once it has
  /// completed — never a tab opened since the engine started. With
  /// [onlyTabIds], only those of them listed there.
  @async
  void deletePreviousSessionTabs(List<String>? onlyTabIds);
  @async
  void deleteBrowsingHistory();
  @async
  void deleteCookiesAndSiteData();
  @async
  void deleteCachedFiles();
  @async
  void deleteSitePermissions();
  @async
  void deleteDownloads();

  @async
  void clearDataForSessionContext(String contextId);

  /// Completes once Gecko has answered every clear of [contextIds] that
  /// [clearDataForSessionContext] started, done or failed. One reported failed
  /// for taking too long is not cancelled, and goes on deleting: a caller
  /// waits for it before anything uses the context again. Not bounded.
  @async
  void awaitSessionContextClearsSettled(List<String> contextIds);

  /// The contexts Gecko has not answered every clear of yet
  /// ([clearDataForSessionContext]): kept for the process, so that a Dart run
  /// replacing another holds them as that one did, before it lets anything
  /// use them.
  List<String> contextsBeingCleared();

  /// Clear browsing data for a specific host/domain
  @async
  void clearDataForHost(String host, List<ClearDataType> dataTypes);
}

/// Types of browsing data that can be cleared
enum ClearDataType {
  /// Authentication sessions
  authSessions,

  /// All site data (cookies, storage, etc.)
  /// WARNING: If this is set it already includes cookies and allCaches. Passing the additionally will lead to issues
  allSiteData,

  /// Cookies only
  onlyCookies,

  /// Cache only
  onlyCaches,
}

/// Native -> Dart history visit notifications. Fired from the tab-scoped history
/// delegate on each recorded Mozilla Places visit so WebLibre can persist the one
/// thing Places can't store: which container the visit belonged to. The visit
/// itself (title, visit type, exact time) stays owned by Places.
@FlutterApi()
abstract class GeckoHistoryEvents {
  /// [tabId] is the session that produced the visit — the engine session's own
  /// history delegate reports it, so it is exact rather than inferred. Dart maps
  /// the tab to its WebLibre container and writes the visit→container relation,
  /// keyed on ([url], [visitTime]) to join back to the Places visit. A tab
  /// WebLibre has no row for (custom tab, not yet synced) simply stays untagged.
  @asyncCallback
  void onVisitRecorded(String url, int visitTime, String tabId);
}

@HostApi()
abstract class GeckoHistoryApi {
  @async
  List<VisitInfo> getDetailedVisits(
    int startMillis,
    int endMillis,
    List<VisitType> excludeTypes,
  );

  @async
  List<VisitInfo> getVisitsPaginated(
    int offset,
    int count,
    List<VisitType> excludeTypes,
  );

  @async
  void deleteVisit(String url, int timestamp);

  @async
  void deleteDownload(String id);

  /// Remove every finished, failed or cancelled download created between
  /// [startMillis] and [endMillis] (inclusive) from the download list,
  /// keeping the files. Unlike the list [getDetailedVisits] returns, this is
  /// not deduplicated by file name. Active downloads are left alone.
  @async
  void deleteDownloadsBetween(int startMillis, int endMillis);

  @async
  void deleteVisitsBetween(int startMillis, int endMillis);

  @async
  List<HistoryHighlight> getHistoryHighlights(
    HistoryHighlightWeights weights,
    int limit,
  );

  @async
  List<TopFrecentSiteInfo> getTopFrecentSites(
    int limit,
    FrecencyThresholdOption frecencyThreshold,
  );

  /// Returns the most recent [HistoryMetadata] record for [url], or `null` if
  /// no metadata has been recorded for that URL.
  @async
  HistoryMetadata? getLatestHistoryMetadataForUrl(String url);

  /// Bulk variant of [getLatestHistoryMetadataForUrl]. Returns one entry per
  /// input URL aligned by index; entries are `null` for URLs Places has no
  /// metadata for. Used by the local search re-rank to collapse N IPC
  /// roundtrips into one.
  @async
  List<HistoryMetadata?> getLatestHistoryMetadataForUrls(List<String> urls);

  /// Bulk visited check: returns booleans aligned with [urls] indicating
  /// whether Places has any visit recorded for each URL.
  @async
  List<bool> getVisited(List<String> urls);

  /// Every address with a visit in the history that contains [text], such
  /// as a host: how a page's other spellings (a `#fragment`) are found.
  @async
  List<String> getVisitedUrlsContaining(String text);

  /// Frecency-ranked autocomplete results. Mirrors Places' awesomebar input.
  @async
  List<HistorySuggestion> getSuggestions(String query, int limit);

  /// Places' built-in metadata text search (matches title / url / searchTerm).
  /// Useful as a comparison baseline against the local content FTS.
  @async
  List<HistoryMetadata> queryHistoryMetadata(String query, int limit);

  /// Records a title / preview-image observation for [url] without recording
  /// a visit. Intended for manual flows; the engine middleware records these
  /// automatically as the user browses.
  @async
  void recordObservation(String url, PageObservation observation);

  /// Records a view-time observation against the metadata record identified
  /// by [key]. View time is added to the existing total.
  @async
  void noteHistoryMetadataViewTime(HistoryMetadataKey key, int viewTimeMs);

  /// Records a document-type observation against the metadata record
  /// identified by [key].
  @async
  void noteHistoryMetadataDocumentType(
    HistoryMetadataKey key,
    DocumentType documentType,
  );

  /// Removes all visits for [url]. May propagate to remote devices via Sync.
  @async
  void deleteVisitsFor(String url);

  /// Removes all visits since [sinceMillis] (inclusive). May propagate to
  /// remote devices via Sync.
  @async
  void deleteVisitsSince(int sinceMillis);

  /// Removes all locally stored history. Sync will not remove remote history,
  /// but it will prevent deleted entries from returning.
  @async
  void deleteEverything();

  /// Prunes history metadata older than [olderThanMillis] (exclusive).
  @async
  void deleteHistoryMetadataOlderThan(int olderThanMillis);
}

/// What the downloads list can ask of a download, as its notification can.
enum DownloadControl { pause, resume, cancel, retry }

@HostApi()
abstract class GeckoDownloadsApi {
  void requestDownload(String tabId, DownloadState state);

  /// Sends [control] to the download service for [downloadId]. The service
  /// acts only on downloads it is running or has failed this session, as it
  /// does for its notification's buttons.
  void controlDownload(String downloadId, DownloadControl control);
  void copyInternetResource(String tabId, ShareInternetResourceState state);
  void shareInternetResource(String tabId, ShareInternetResourceState state);
  bool openDownloadedFile(
    String fileName,
    String directoryPath,
    String? contentType,
  );

  /// Sets the folder new downloads are written to.
  ///
  /// [directoryUri] is a Storage Access Framework tree URI (`content://…`) the
  /// app holds a persisted write grant for, or null for the public Downloads
  /// folder. Replicated rather than asked for: the download service and the
  /// Custom Tab / PWA activity resolve the folder with no Flutter engine
  /// attached, so native keeps its own copy of the choice.
  void setDownloadDirectory(String? directoryUri);
}

@FlutterApi()
abstract class BrowserExtensionEvents {
  @asyncCallback
  void onFeedRequested(int sequence, String url);
}

class GeckoHeader {
  final String key;
  final String value;

  GeckoHeader({required this.key, required this.value});
}

enum GeckoFetchMethod { get, head, post, put, delete, connect, options, trace }

enum GeckoFetchRedircet { follow, manual }

enum GeckoFetchCookiePolicy { include, omit }

class GeckoFetchRequest {
  final String url;
  final GeckoFetchMethod method;
  final List<GeckoHeader> headers;
  final int? connectTimeoutMillis;
  final int? readTimeoutMillis;
  final String? body;
  final GeckoFetchRedircet redirect;
  final GeckoFetchCookiePolicy cookiePolicy;
  final bool useCaches;
  final bool private;
  final bool useOhttp;
  final String? referrerUrl;
  final bool conservative;

  /// The most body bytes read; a larger body fails the fetch rather than
  /// being read whole. Null reads any size.
  final int? maxBodyBytes;

  GeckoFetchRequest({
    required this.url,
    required this.method,
    required this.headers,
    required this.connectTimeoutMillis,
    required this.readTimeoutMillis,
    required this.body,
    required this.redirect,
    required this.cookiePolicy,
    required this.useCaches,
    required this.private,
    required this.useOhttp,
    required this.referrerUrl,
    required this.conservative,
    required this.maxBodyBytes,
  });
}

class GeckoFetchResponse {
  final String url;
  final int status;
  final List<GeckoHeader> headers;
  final Uint8List body;

  GeckoFetchResponse({
    required this.url,
    required this.status,
    required this.headers,
    required this.body,
  });
}

@HostApi()
abstract class GeckoFetchApi {
  @async
  GeckoFetchResponse fetch(GeckoFetchRequest request);
}

enum BookmarkNodeType { item, folder, separator }

class BookmarkNode {
  final BookmarkNodeType type;
  final String guid;
  final String? parentGuid;
  final int? position;
  final String? title;
  final String? url;
  final int dateAdded;
  final int lastModified;
  final List<BookmarkNode>? children;

  BookmarkNode({
    required this.type,
    required this.guid,
    required this.parentGuid,
    required this.position,
    required this.title,
    required this.url,
    required this.dateAdded,
    required this.lastModified,
    required this.children,
  });
}

/// A node of a bookmark tree that is about to be bulk-inserted into storage.
///
/// Unlike [BookmarkNode] this carries no guids or parent links: the tree is
/// described purely by nesting, and storage assigns guids while inserting.
///
/// @property type Whether this node is an item, a folder or a separator.
/// @property title The title of the item or folder. Ignored for separators.
/// @property url The URL of the item. Must be non-null for items, ignored otherwise.
/// @property dateAdded Creation timestamp in milliseconds since epoch, or 0 if unknown.
/// @property lastModified Modification timestamp in milliseconds since epoch, or 0 if unknown.
/// @property children Child nodes of a folder, in insertion order. Empty for items and separators.
class BookmarkImportNode {
  final BookmarkNodeType type;
  final String? title;
  final String? url;
  final int dateAdded;
  final int lastModified;
  final List<BookmarkImportNode> children;

  BookmarkImportNode({
    required this.type,
    required this.title,
    required this.url,
    required this.dateAdded,
    required this.lastModified,
    required this.children,
  });
}

/// Outcome of a bulk bookmark tree insertion.
///
/// @property insertedItemCount The number of bookmark items (not folders or
/// separators) that were inserted.
/// @property failedNodeCount The number of top-level nodes that could not be
/// inserted. Their subtrees are missing entirely.
class BookmarkInsertTreeResult {
  final int insertedItemCount;
  final int failedNodeCount;

  BookmarkInsertTreeResult({
    required this.insertedItemCount,
    required this.failedNodeCount,
  });
}

/// Native -> Dart progress for a bulk bookmark insertion.
///
/// A large import is a single [GeckoBookmarksApi.insertTree] call that can run
/// for a long time, so it reports how far along it is rather than leaving the
/// app with nothing to show. Emission is throttled natively, so this fires
/// far less often than once per bookmark.
@FlutterApi()
abstract class GeckoBookmarksEvents {
  /// [insertedItemCount] is the running number of bookmark items written by the
  /// insertion currently in progress, counted from the start of that one call.
  /// Dart adds the offset of any earlier calls to get an overall figure.
  @asyncCallback
  void onImportProgress(int insertedItemCount);
}

/// Native -> Dart: bookmarks changed in storage without the app writing them,
/// through a WebExtension's `browser.bookmarks` (Floccus and the like).
///
/// Separate from [GeckoBookmarksEvents], which the importer sets up and clears
/// around each import: clearing that one must not silence this. Dart's
/// `GeckoBookmarksService` is the only owner. Throttled natively: at most one
/// event per window, and the last write of a burst is always followed by one.
/// The app's own writes do not signal; Dart refreshes after those itself.
@FlutterApi()
abstract class GeckoBookmarksChangeEvents {
  @asyncCallback
  void onExternalBookmarksChanged(int sequence);
}

/// Class for making alterations to any bookmark node
class BookmarkInfo {
  final String? parentGuid;
  final int? position;
  final String? title;
  final String? url;

  BookmarkInfo({
    required this.parentGuid,
    required this.position,
    required this.title,
    required this.url,
  });
}

// =============================================================================
// Viewport & Dynamic Toolbar APIs
// =============================================================================

/// Controls GeckoView's viewport behavior for dynamic toolbar and keyboard handling.
///
/// This API allows Flutter to control how GeckoView adjusts its internal viewport
/// without resizing the platform view itself, avoiding visual flickering.
///
/// The dynamic toolbar system works by:
/// 1. Setting the maximum toolbar height via [setDynamicToolbarMaxHeight]
/// 2. Updating the vertical clipping as toolbar animates via [setVerticalClipping]
/// 3. GeckoView internally adjusts viewport and notifies the website
@HostApi()
abstract class GeckoViewportApi {
  /// Sets the maximum height that dynamic toolbars (top + bottom) can occupy.
  ///
  /// GeckoView will adjust its internal viewport calculations to account for
  /// this space. The website will receive proper viewport dimensions through
  /// standard web APIs (CSS viewport units, window.innerHeight).
  ///
  /// Call this once when toolbar dimensions are known, and again if they change.
  ///
  /// [heightPx] Combined height of top and bottom toolbars in pixels.
  void setDynamicToolbarMaxHeight(int heightPx);

  /// Sets the vertical clipping offset for the GeckoView content.
  ///
  /// Use this as the toolbar animates to clip content at the bottom.
  /// Negative values clip from the bottom (for bottom toolbar sliding up).
  /// Positive values clip from the top (for top toolbar sliding down).
  ///
  /// Call this during toolbar animation frames to smoothly adjust the visible area.
  ///
  /// [clippingPx] The clipping offset in pixels. Negative = bottom clip.
  void setVerticalClipping(int clippingPx);
}

/// Events from native side about viewport and input-related changes.
///
/// These events allow Flutter to react to native viewport changes,
/// particularly keyboard visibility which is detected natively.
@FlutterApi()
abstract class GeckoViewportEvents {
  /// Called when keyboard visibility changes.
  ///
  /// This is detected natively using WindowInsets API and provides
  /// accurate keyboard height information.
  ///
  /// [sequence] Event sequence number for ordering.
  /// [heightPx] Keyboard height in pixels (0 when hidden).
  /// [isVisible] Whether the keyboard is currently visible.
  /// [isAnimating] Whether the keyboard is currently animating.
  @asyncCallback
  void onKeyboardVisibilityChanged(
    int sequence,
    int heightPx,
    bool isVisible,
    bool isAnimating,
  );

  /// Called when GeckoView scroll-handling eligibility changes.
  ///
  /// [sequence] Event sequence number for ordering.
  /// [isHandling] True when browser content can consume scrolling for
  /// dynamic toolbar behavior. False when content is not scrollable or
  /// the page consumed touch input.
  @asyncCallback
  void onBrowserHandlingScrollChanged(int sequence, bool isHandling);
}

// =============================================================================
// Bookmarks API
// =============================================================================

@HostApi()
abstract class GeckoBookmarksApi {
  /// Produces a bookmarks tree for the given guid string.
  ///
  /// @param guid The bookmark guid to obtain.
  /// @param recursive Whether to recurse and obtain all levels of children.
  /// @return The populated root starting from the guid.
  @async
  BookmarkNode? getTree(String guid, bool recursive);

  /// Obtains the details of a bookmark without children, if one exists with that guid. Otherwise, null.
  ///
  /// @param guid The bookmark guid to obtain.
  /// @return The bookmark node or null if it does not exist.
  @async
  BookmarkNode? getBookmark(String guid);

  /// Produces a list of all bookmarks with the given URL.
  ///
  /// @param url The URL string.
  /// @return The list of bookmarks that match the URL
  @async
  List<BookmarkNode> getBookmarksWithUrl(String url);

  /// Produces a list of the most recently added bookmarks.
  ///
  /// @param limit The maximum number of entries to return.
  /// @param maxAge Optional parameter used to filter out entries older than this number of milliseconds.
  /// @param currentTime Optional parameter for current time. Defaults toSystem.currentTimeMillis()
  /// @return The list of bookmarks that have been recently added up to the limit number of items.
  @async
  List<BookmarkNode> getRecentBookmarks(
    int limit,
    int? maxAge,
    int currentTime,
  );

  /// Searches bookmarks with a query string.
  ///
  /// @param query The query string to search.
  /// @param limit The maximum number of entries to return.
  /// @return The list of matching bookmark nodes up to the limit number of items.
  @async
  List<BookmarkNode> searchBookmarks(String query, int limit);

  /// Adds a new bookmark item to a given node.
  ///
  /// Sync behavior: will add new bookmark item to remote devices.
  ///
  /// @param parentGuid The parent guid of the new node.
  /// @param url The URL of the bookmark item to add.
  /// @param title The title of the bookmark item to add.
  /// @param position The optional position to add the new node or null to append.
  /// @return The guid of the newly inserted bookmark item.
  @async
  String addItem(String parentGuid, String url, String title, int? position);

  /// Adds a new bookmark folder to a given node.
  ///
  /// Sync behavior: will add new separator to remote devices.
  ///
  /// @param parentGuid The parent guid of the new node.
  /// @param title The title of the bookmark folder to add.
  /// @param position The optional position to add the new node or null to append.
  /// @return The guid of the newly inserted bookmark item.
  @async
  String addFolder(String parentGuid, String title, int? position);

  /// Edits the properties of an existing bookmark item and/or moves an existing one underneath a new parent guid.
  ///
  /// Sync behavior: will alter bookmark item on remote devices.
  ///
  /// @param guid The guid of the item to update.
  /// @param info The info to change in the bookmark.
  @async
  void updateNode(String guid, BookmarkInfo info);

  /// Deletes a bookmark node and all of its children, if any.
  ///
  /// Sync behavior: will remove bookmark from remote devices.
  ///
  /// @return Whether the bookmark existed or not.
  @async
  bool deleteNode(String guid);

  /// Bulk-inserts [children] underneath [parentGuid], appending them after any
  /// nodes the parent already contains.
  ///
  /// Each top-level folder is handed to the storage layer as a single tree
  /// insertion, so importing a large bookmark file costs one platform channel
  /// call instead of one per node. Separators are preserved.
  ///
  /// Timestamps survive in full for everything nested inside a top-level
  /// folder. Loose top-level items and separators keep their [dateAdded], but
  /// their [lastModified] is set to the time of import: the only storage call
  /// that accepts timestamps creates a folder, so nodes landing directly in
  /// [parentGuid] have to be moved into place afterwards.
  ///
  /// Sync behavior: will add the inserted bookmarks to remote devices.
  ///
  /// Unlike [addItem] and [addFolder] this does *not* emit a
  /// `bookmarks.onCreated` extension event per node, since a large import would
  /// otherwise flood every installed WebExtension.
  ///
  /// @param parentGuid The guid of the existing folder to insert underneath.
  /// @param children The nodes to insert, in the order they should appear.
  /// @return The number of inserted bookmark items and failed top-level nodes.
  @async
  BookmarkInsertTreeResult insertTree(
    String parentGuid,
    List<BookmarkImportNode> children,
  );

  /// Counts the bookmark items contained in the trees rooted at [guids].
  ///
  /// Folders and separators are not counted, and a guid that does not exist
  /// contributes nothing. Lets the app report how much a destructive action
  /// affects without loading the subtrees into Dart.
  ///
  /// @param guids The guids of the folders to count within.
  /// @return The total number of bookmark items across all trees.
  @async
  int countBookmarksInTrees(List<String> guids);
}

// =============================================================================
// Site Permissions API
// =============================================================================

/// Permission status for a site permission
enum SitePermissionStatus {
  /// Permission has been granted
  allowed,

  /// Permission has been denied
  blocked,

  /// No decision has been made yet (ask to allow)
  noDecision,
}

/// Autoplay permission values (matches Fenix's 4 states)
enum AutoplayStatus {
  /// Allow all autoplay (audible and inaudible)
  allowed,

  /// Block all autoplay
  blocked,

  /// Block audible autoplay only (allow inaudible)
  blockAudible,

  /// Allow autoplay on WiFi only
  allowOnWifi,
}

/// Site permissions data structure
class SitePermissions {
  final String origin;
  final SitePermissionStatus? camera;
  final SitePermissionStatus? microphone;
  final SitePermissionStatus? location;
  final SitePermissionStatus? notification;
  final SitePermissionStatus? persistentStorage;
  final SitePermissionStatus? crossOriginStorageAccess;
  final SitePermissionStatus? mediaKeySystemAccess;
  final SitePermissionStatus? localDeviceAccess;
  final SitePermissionStatus? localNetworkAccess;
  final AutoplayStatus? autoplayAudible;
  final AutoplayStatus? autoplayInaudible;

  /// What autoplay without a decision gets in a session context, for telling a
  /// changed setting from an unchanged one: Gecko also keeps WebLibre's own
  /// answer there. Set only for a context, and never written back.
  final AutoplayStatus? autoplayAudibleDefault;
  final AutoplayStatus? autoplayInaudibleDefault;
  final int savedAt;

  SitePermissions({
    required this.origin,
    this.camera,
    this.microphone,
    this.location,
    this.notification,
    this.persistentStorage,
    this.crossOriginStorageAccess,
    this.mediaKeySystemAccess,
    this.localDeviceAccess,
    this.localNetworkAccess,
    this.autoplayAudible,
    this.autoplayInaudible,
    this.autoplayAudibleDefault,
    this.autoplayInaudibleDefault,
    this.savedAt = 0,
  });
}

/// API for managing site permissions stored in GeckoView
@HostApi()
abstract class GeckoSitePermissionsApi {
  /// Get permissions for origin (single source of truth from GeckoView).
  ///
  /// With a [contextId] (a container's or an isolated tab's session context),
  /// only that context's decisions Gecko holds and the sheet can change:
  /// no camera or microphone, no storage access, no answer given without
  /// "Remember".
  @async
  SitePermissions? getSitePermissions(
    String origin,
    bool private,
    String? contextId,
  );

  /// Save/update permissions (persisted by GeckoView). With a [contextId],
  /// changes only decisions that context already holds.
  @async
  void setSitePermissions(
    SitePermissions permissions,
    bool private,
    String? contextId,
  );

  /// Delete permissions for origin (removed from GeckoView storage)
  @async
  void deleteSitePermissions(String origin, bool private);
}

// =============================================================================
// Public Suffix List API
// =============================================================================

/// Native wrapper for Mozilla's Public Suffix List
@HostApi()
abstract class GeckoPublicSuffixListApi {
  /// Get base domain (eTLD+1) from host using Mozilla's Public Suffix List
  /// Returns the host unchanged if PSL lookup fails
  @async
  String getPublicSuffixPlusOne(String host);
}

/// Tracking protection exception for a site
///
/// This represents a site that has been added to the exceptions list,
/// meaning tracking protection is disabled for this specific site.
class TrackingProtectionException {
  final String url;

  TrackingProtectionException({required this.url});
}

/// A tracking category as the engine reports it in a page's tracker log
/// (AC `TrackingCategory`). Grouping into what the UI shows happens in Dart.
enum TrackerLogCategory {
  ad,
  analytics,
  social,
  content,
  cryptomining,
  fingerprinting,
  mozillaSocial,
  email,
  scriptsAndSubResources,

  /// A category with no meaning of its own in a log (test lists, the
  /// composite policies).
  other,
}

/// One third-party origin the current page tried to load that matched a
/// tracking list (AC `TrackerLog`).
class TrackerLogEntry {
  /// The tracker's origin, e.g. `https://tracker.example`.
  final String url;

  /// Categories this origin was blocked for.
  final List<TrackerLogCategory> blockedCategories;

  /// Categories this origin was allowed to load for.
  final List<TrackerLogCategory> loadedCategories;

  /// Whether its cross-site tracking cookies were blocked.
  final bool cookiesBlocked;

  /// Whether SmartBlock let part of the blocked content load to keep the page
  /// working.
  final bool unblockedBySmartBlock;

  TrackerLogEntry({
    required this.url,
    required this.blockedCategories,
    required this.loadedCategories,
    required this.cookiesBlocked,
    required this.unblockedBySmartBlock,
  });
}

/// The kind of blocked item a tracker-statistics record counts
/// (`nsITrackingDBService` types).
enum TrackingStatisticsType {
  /// Cookies blocked by the cookie policy that are not known trackers.
  otherCookies,
  trackers,
  trackingCookies,
  cryptominers,
  fingerprinters,
  social,
  suspiciousFingerprinters,
  bounceTrackers,
}

/// How many items of [type] were blocked on [date].
class TrackingStatisticsRecord {
  final TrackingStatisticsType type;
  final int count;

  /// The day, as `YYYY-MM-DD`, or null when the engine does not know it.
  final String? date;

  TrackingStatisticsRecord({
    required this.type,
    required this.count,
    required this.date,
  });
}

/// Everything in the engine's tracker-statistics database
/// (`useContentBlockingDatabase`).
class TrackingStatistics {
  /// When the oldest record was written, in milliseconds since the epoch, or
  /// null when there are none.
  final int? earliestRecordMillis;

  /// Every daily record from [earliestRecordMillis] until now.
  final List<TrackingStatisticsRecord> records;

  TrackingStatistics({
    required this.earliestRecordMillis,
    required this.records,
  });
}

/// API for managing per-site tracking protection exceptions
///
/// This API wraps Mozilla Android Components' TrackingProtectionUseCases
/// to allow Flutter code to add/remove/check tracking protection exceptions
/// on a per-site basis.
@HostApi()
abstract class GeckoTrackingProtectionApi {
  /// Check if a tab has a tracking protection exception
  ///
  /// Uses callback pattern to match Mozilla Android Components API.
  /// Returns true if the site is in the exceptions list (ETP disabled).
  @async
  bool containsException(String tabId);

  /// Add tracking protection exception for a tab (disable ETP for this site)
  ///
  /// This adds the current tab's URL to the exceptions list.
  /// ETP will be disabled for this site until the exception is removed.
  void addException(String tabId);

  /// Remove tracking protection exception for a tab (enable ETP for this site)
  ///
  /// This removes the current tab's URL from the exceptions list.
  /// ETP will be re-enabled for this site.
  void removeException(String tabId);

  /// Remove a specific exception by URL
  ///
  /// Alternative to removeException(tabId) for cases where you
  /// have a URL rather than a tabId.
  @async
  void removeExceptionByUrl(String url);

  /// Fetch all tracking protection exceptions
  ///
  /// Returns list of all sites that have exceptions (ETP disabled).
  @async
  List<TrackingProtectionException> fetchExceptions();

  /// Remove all tracking protection exceptions
  ///
  /// This re-enables ETP for all exception sites.
  @async
  void removeAllExceptions();

  /// The trackers the page in [tabId] has tried to load so far, blocked or
  /// not. Fails when the tab has no engine session (it is suspended).
  @async
  List<TrackerLogEntry> fetchTrackerLog(String tabId);

  /// Every record in the tracker-statistics database. Empty while
  /// `useContentBlockingDatabase` is off and nothing was recorded before.
  @async
  TrackingStatistics fetchTrackingStatistics();
}

// =============================================================================
// App Links API
// =============================================================================

/// Resolved external-app target for a URL (see APP_LINKS_OWN_IMPLEMENTATION_PLAN.md §2.8).
class AppLinkTarget {
  /// The URL that was resolved.
  final String url;

  /// User-facing app label (control/bidi-sanitised), or null when unknown.
  final String? appName;

  /// Resolved package name, or null when ambiguous / unknown.
  final String? packageName;

  /// Pre-validated http(s) fallback URL, or null.
  final String? fallbackUrl;

  /// True when the only offer is a marketplace (install-app) intent.
  final bool isMarketplace;

  /// True when resolution is ambiguous (chooser / multiple handlers / no default).
  final bool isAmbiguous;

  /// True when the Gecko engine can load the URL scheme itself.
  final bool engineSupportsScheme;

  /// Canonical native-owned rule scope key ("host:youtube.com" | "pkg:...").
  final String scopeKey;

  const AppLinkTarget({
    required this.url,
    this.appName,
    this.packageName,
    this.fallbackUrl,
    required this.isMarketplace,
    required this.isAmbiguous,
    required this.engineSupportsScheme,
    required this.scopeKey,
  });
}

/// Target-side protection pattern replicated to native (§2.3/§2.8). Any target
/// assigned to an effectively-proxied or strict container is protected
/// independent of the source tab.
class ProtectedTargetPattern {
  final String scheme;
  final String hostOrSuffix;
  final bool includeSubdomains;

  /// Effective port for exact entries; null for wildcard entries (ignore port).
  final int? port;

  const ProtectedTargetPattern({
    required this.scheme,
    required this.hostOrSuffix,
    required this.includeSubdomains,
    this.port,
  });
}

enum NativeAppLinkRuleDecision { alwaysOpen, neverOpen }

/// A remembered per-scope rule replicated to native (§2.8). Distinct from the
/// Dart-persisted `PersistedAppLinkRule`; explicit mappers bridge the two.
class NativeAppLinkRule {
  final NativeAppLinkRuleDecision decision;
  final String scope;
  final String? packageName;

  const NativeAppLinkRule({
    required this.decision,
    required this.scope,
    this.packageName,
  });
}

/// A container's self-contained app-link policy override (§ container isolation).
/// Present only for containers with "isolated app link settings" enabled; when a
/// navigation's source contextId has an entry here, it fully *replaces* the
/// global mode + rules for that navigation (no layering with the global policy).
class NativeContextAppLinkPolicy {
  final AppLinksMode mode;

  /// The container's own remembered rules keyed by canonical scope.
  final Map<String, NativeAppLinkRule> rules;

  const NativeContextAppLinkPolicy({required this.mode, required this.rules});
}

/// Complete, last-write-wins policy snapshot pushed from the single Dart writer
/// to native (§2.8). Native persists it to the profile-scoped prefs record
/// before swapping the in-memory reference.
class AppLinkPolicySnapshot {
  final AppLinksMode globalMode;

  /// Remembered rules keyed by canonical scope.
  final Map<String, NativeAppLinkRule> rules;

  final bool marketplaceFallbackEnabled;

  /// Allows same-caller Custom Tab / ActionView authentication callbacks to
  /// return to their app even when the general app-link mode is `never`.
  final bool authExceptionsEnabled;

  /// Hold an engine-supported (http(s)) navigation while its prompt is up
  /// instead of letting the page load behind the banner (§2.2). Declining
  /// re-issues the load. Opt-in; native seeds it `false`.
  final bool blockWhilePrompting;

  /// Regular / no-contextId tabs are proxied via the `general` scope.
  final bool protectGeneralContext;

  /// contextIds that resolve to a proxy after inherit/bypass/alias.
  final List<String> protectedContextIds;

  /// strictMode containers, independent of routing.
  final List<String> strictContextIds;

  final List<ProtectedTargetPattern> protectedTargetPatterns;

  /// Per-container app-link policy overrides keyed by contextId. Only isolated
  /// containers appear here; a navigation whose source contextId is a key uses
  /// the entry's mode + rules in place of the global ones (replace semantics).
  final Map<String, NativeContextAppLinkPolicy> contextOverrides;

  /// The `iso1_` isolation contexts whose policy this snapshot decided: their
  /// protection, strict rule and override are in it. A navigation in an
  /// isolated context it does not list hands nothing off to an app on its
  /// own: native keeps an engine-supported URL in Gecko and refuses an
  /// external target, and replays nothing once the context is known.
  final List<String> knownIsolationContexts;

  /// Those of [knownIsolationContexts] whose policy depends on what only
  /// this process holds (a native isolation hold, an open in flight). The
  /// policy native persists for a later process does not list them as known.
  final List<String> heldIsolationContexts;

  const AppLinkPolicySnapshot({
    required this.globalMode,
    required this.rules,
    required this.marketplaceFallbackEnabled,
    required this.authExceptionsEnabled,
    required this.blockWhilePrompting,
    required this.protectGeneralContext,
    required this.protectedContextIds,
    required this.strictContextIds,
    required this.protectedTargetPatterns,
    required this.contextOverrides,
    required this.knownIsolationContexts,
    required this.heldIsolationContexts,
  });
}

/// Which surface owns a pending prompt (§2.6). Fixed at creation, never transfers.
enum AppLinkPromptOwner { flutterBrowser, nativeExternal }

/// A pending app-link prompt request held in the native `PendingAppLinkStore`
/// until resolved, invalidated, or expired (§2.6/§2.8). Holds only stable
/// identifiers and sanitised data — never engine/store references.
class AppLinkPromptRequest {
  /// Monotonic per-process id (Kotlin Long).
  final int requestId;
  final AppLinkPromptOwner owner;
  final String tabId;
  final String? contextId;
  final String? sourceUrl;
  final bool isPrivate;
  final bool isWallet;
  final bool isProtectedContext;
  final bool canRemember;

  /// false for the http(s) banner class (non-modal); true for the modal
  /// unsupported-scheme prompt.
  final bool isModal;
  final AppLinkTarget target;

  /// Milliseconds until the native store drops this request, measured at query
  /// time. The surface showing it must stop offering it by then: resolving an
  /// expired request is a no-op, so a prompt left on screen past this becomes a
  /// button that silently does nothing.
  final int expiresInMs;

  const AppLinkPromptRequest({
    required this.requestId,
    required this.owner,
    required this.tabId,
    this.contextId,
    this.sourceUrl,
    required this.isPrivate,
    required this.isWallet,
    required this.isProtectedContext,
    required this.canRemember,
    required this.isModal,
    required this.target,
    required this.expiresInMs,
  });
}

/// User decision on a pending prompt (§2.6).
enum AppLinkDecision { open, cancel, dismiss }

/// Result of resolving a pending prompt (§2.8).
class AppLinkResolutionResult {
  final bool launched;
  final bool loadedFallback;

  /// "stale" | "dead_session" | "launch_failed" | null.
  final String? failureReason;

  const AppLinkResolutionResult({
    required this.launched,
    required this.loadedFallback,
    this.failureReason,
  });
}

/// API for detecting and launching external applications that can handle URLs.
///
/// WebLibre-owned resolution/launch surface (replaces the Mozilla AC use-case
/// wrappers). Policy lives in Dart; this surface owns PackageManager resolution
/// and Intent launch.
@HostApi()
abstract class GeckoAppLinksApi {
  /// Push the complete policy snapshot to native (last-write-wins). Native
  /// persists it durably to the active profile's prefs record before acking.
  ///
  /// For the app half [epoch] names (`GeckoBrowserApi.beginAppHalfEpoch`):
  /// refused with `stale-epoch`, writing nothing, once a newer one has been
  /// named. Native commits on a worker thread, so a replaced half's write
  /// still under way could otherwise land after its replacement's.
  @async
  void setAppLinkPolicy(int epoch, AppLinkPolicySnapshot snapshot);

  /// Non-consuming query of pending prompts for [owner] (§2.6). Surfaces call
  /// this on attach/resume/rotation and when the availability event fires, and
  /// render idempotently by requestId.
  @async
  List<AppLinkPromptRequest> getPendingAppLinkPrompts(AppLinkPromptOwner owner);

  /// Atomically resolve a pending prompt: validate it still exists and its tab
  /// is alive, consume it (double-resolve is a no-op), then perform side effects
  /// after releasing the store lock (§2.6).
  @async
  AppLinkResolutionResult resolvePendingAppLink(
    int requestId,
    AppLinkDecision decision,
  );

  /// Resolve [url] to an external-app target.
  ///
  /// Returns null when no external app is available, on any resolution error, or
  /// for always-denied schemes — callers cannot distinguish "nothing installed"
  /// from "resolution failed", matching the previous `hasExternalApp` contract.
  ///
  /// [includeHttpAppLinks] when true, an app resolving an engine-supported
  /// (http(s)) URL is surfaced (e.g. the YouTube app for a youtube.com link).
  @async
  AppLinkTarget? resolveAppLink(String url, bool includeHttpAppLinks);

  /// Re-resolve [url] and launch it in an external app.
  ///
  /// Re-resolves internally immediately before launch and returns false on
  /// no-app or ActivityNotFoundException/SecurityException; never throws across
  /// the channel for expected conditions.
  @async
  bool launchAppLink(String url);
}

/// Optimisation-only availability signal for pending app-link prompts (§2.8).
///
/// A Pigeon `@FlutterApi()` callback has no buffering or replay: an event
/// emitted while Flutter is detached is lost. The `PendingAppLinkStore` is the
/// source of truth; surfaces query on attach/resume and dedupe by requestId.
@FlutterApi()
abstract class GeckoAppLinkEvents {
  @asyncCallback
  void onAppLinkPromptAvailable(int sequence, AppLinkPromptOwner owner);
}

// =============================================================================
// PWA API
// =============================================================================

/// Represents an icon from a PWA manifest.
class PwaIcon {
  final String src;
  final String? sizes;
  final String? type;

  const PwaIcon({required this.src, this.sizes, this.type});
}

/// Represents a file entry in share target params.
class ShareTargetFiles {
  final String name;
  final List<String?> accept;

  const ShareTargetFiles({required this.name, required this.accept});
}

/// Represents share target params.
class ShareTargetParams {
  final String? title;
  final String? text;
  final String? url;
  final List<ShareTargetFiles?> files;

  const ShareTargetParams({
    this.title,
    this.text,
    this.url,
    this.files = const [],
  });
}

/// Represents a share target for PWA.
class ShareTarget {
  final String action;
  final String? method;
  final String? encType;
  final ShareTargetParams? params;

  const ShareTarget({
    required this.action,
    this.method,
    this.encType,
    this.params,
  });
}

/// Represents an external application resource.
class ExternalApplicationResource {
  final String platform;
  final String? url;
  final String? id;
  final String? minVersion;

  const ExternalApplicationResource({
    required this.platform,
    this.url,
    this.id,
    this.minVersion,
  });
}

/// Represents a PWA web app manifest.
///
/// Mirrors Mozilla Android Components' WebAppManifest structure.
/// https://firefox-source-docs.mozilla.org/mobile/android/geckoview/api/mozilla.components.concept.engine.manifest.WebAppManifest.html
class PwaManifest {
  final String startUrl;
  final String? name;
  final String? shortName;
  final String? display;
  final String? themeColor;
  final String? backgroundColor;
  final String? scope;
  final String? description;
  final List<PwaIcon?> icons;
  final String? dir;
  final String? lang;
  final String? orientation;
  final List<ExternalApplicationResource?> relatedApplications;
  final bool preferRelatedApplications;
  final ShareTarget? shareTarget;

  /// The URL of the page when the manifest was detected.
  /// Used for HTTPS/installability checks.
  final String currentUrl;

  /// Storage context (container contextualIdentity or isolated `iso1_…` id)
  /// that this install was pinned with. Only populated by
  /// `getInstalledWebApps` — read from the pinned shortcut's intent extras,
  /// not from the manifest itself, because the same URL can have multiple
  /// installs that differ only in contextId.
  final String? contextId;

  /// User-chosen launcher label for this specific install (from the pinned
  /// shortcut's shortLabel). May differ from `name`/`shortName` because the
  /// underlying manifest is shared across install variants of the same URL.
  /// Only populated by `getInstalledWebApps`.
  final String? installLabel;

  const PwaManifest({
    required this.startUrl,
    required this.currentUrl,
    this.name,
    this.shortName,
    this.display,
    this.themeColor,
    this.backgroundColor,
    this.scope,
    this.description,
    this.icons = const [],
    this.dir,
    this.lang,
    this.orientation,
    this.relatedApplications = const [],
    this.preferRelatedApplications = false,
    this.shareTarget,
    this.contextId,
    this.installLabel,
  });
}

/// API for PWA (Progressive Web App) installation and management.
///
/// Wraps Mozilla Android Components' WebAppUseCases and ManifestStorage
/// to provide PWA install and query functionality to Flutter.
@HostApi()
abstract class GeckoPwaApi {
  /// Installs the current page as a PWA (adds to home screen).
  ///
  /// Creates an Android shortcut with profile and container metadata embedded
  /// in the intent extras. This ensures the PWA opens with the same profile
  /// and container context that was active during installation.
  ///
  /// The [tabId] identifies which tab to install from. If null, uses the selected tab.
  /// The [profileUuid] is the UUID of the current user profile.
  /// The [contextId] is the container's contextual identity (optional, null for default container).
  /// The [overrideAppName] customizes the installed app's displayed name and persists in the saved manifest.
  /// Returns true if installation was successful.
  @async
  bool installWebApp(
    String? tabId,
    String profileUuid,
    String? contextId,
    String? overrideAppName,
  );

  /// Returns a list of all installed PWA manifests.
  @async
  List<PwaManifest> getInstalledWebApps();

  /// Creates a basic bookmark shortcut on the home screen (no manifest required).
  ///
  /// Unlike [installWebApp], this creates a simple shortcut that opens
  /// in a regular browser tab rather than standalone PWA mode.
  /// Uses the page title and favicon for the shortcut.
  ///
  /// The [tabId] identifies which tab to create the shortcut for. If null, uses the selected tab.
  /// The [profileUuid] is the UUID of the current user profile.
  /// The [contextId] is the container's contextual identity (optional).
  /// The [overrideShortcutName] allows customizing the shortcut label.
  /// Returns true if the shortcut was created successfully.
  @async
  bool installBasicShortcut(
    String? tabId,
    String profileUuid,
    String? contextId,
    String? overrideShortcutName,
  );
}

/// Per-tab sandbox capture state shared with the native side. The Kotlin
/// [AppRequestInterceptor] consults an in-memory registry populated from
/// these entries to decide how to handle loads in sandbox tabs.
///
/// [redirectUrl] is precomputed by Dart and always points at a loopback URL
/// (loader or capture). Dart is responsible for keeping it current; Kotlin
/// never calls back into Dart to resolve it.
class SandboxCaptureEntry {
  final String tabId;
  final String captureId;
  final String sourceUrl;

  /// `http://127.0.0.1:<port>/loader?…` while pending/failed, or
  /// `http://127.0.0.1:<port>/captures/…?t=<token>` once ready.
  final String redirectUrl;

  /// `pending` | `ready` | `failed`.
  final String status;

  SandboxCaptureEntry({
    required this.tabId,
    required this.captureId,
    required this.sourceUrl,
    required this.redirectUrl,
    required this.status,
  });
}

/// Dart → Kotlin. Mutates the native [SandboxCaptureRegistry] that the
/// request interceptor consults on every load.
@HostApi()
abstract class SandboxCaptureApi {
  /// Replaces the entire registry with [entries]. Called at startup after
  /// Dart has brought up [CaptureServer] and reconciled local artifacts with
  /// the `capture_tab` rows.
  void resetAll(List<SandboxCaptureEntry> entries);

  /// Inserts or updates the registry entry for [entry.tabId].
  void mark(SandboxCaptureEntry entry);

  /// Removes the registry entry for [tabId].
  void unmark(String tabId);
}

/// Kotlin → Dart. Fire-and-forget notifications from the request
/// interceptor / BrowserStore middleware. All handlers are non-blocking;
/// the interceptor never waits for a Dart response.
@FlutterApi()
abstract class SandboxCaptureHostEvents {
  /// Emitted when a sandbox tab attempted to navigate to a non-loopback,
  /// non-source URL (e.g., user clicked a link or typed a new URL into the
  /// address bar). Dart should open a new sandbox tab and capture [targetUrl].
  /// [selectTab] is false for a load the user did not start from the sandbox
  /// tab in view, which must not take focus from what they are looking at.
  @asyncCallback
  void onSandboxLinkClick(
    int sequence,
    String parentTabId,
    String targetUrl,
    bool selectTab,
  );

  /// Emitted when GeckoView created a new tab (via `window.open`,
  /// `target="_blank"`, or a middle-click) whose parent is a sandbox tab.
  /// The native middleware has already rewritten the new tab's URL to
  /// `about:blank`; Dart should register it as sandbox and run the capture
  /// pipeline for [targetUrl].
  @asyncCallback
  void onSandboxNewTab(
    int sequence,
    String parentTabId,
    String newTabId,
    String targetUrl,
  );
}

// =============================================================================
// Touch Gestures API
// =============================================================================

/// Configuration for native touch-gesture recognition.
///
/// Pushed from Dart whenever the user's gesture settings change. Native
/// recognition is purely observational: it assembles a canonical stroke key
/// (start-position prefix + finger-count prefix + dash-joined directions, e.g.
/// `R:2:D-L`) and only emits when that key matches an entry in
/// [activeGestureKeys]. Strokes that do not match are ignored, so normal
/// scrolling, tapping and pinch-zoom are never affected.
class GestureConfig {
  final bool enabled;

  /// Base stroke length in logical pixels, scaled at runtime by
  /// `min(viewWidth, viewHeight) / 320` to match the reference gesture add-on.
  final int strokeSize;

  /// Milliseconds of inactivity after which an in-progress gesture is
  /// discarded.
  final int timeoutMs;

  /// Maximum number of simultaneous pointers a gesture may use.
  final int maxFingers;

  /// Minimum milliseconds required between two consecutive direction changes
  /// within a single gesture. A new direction registered faster than this
  /// aborts the in-progress gesture, so accidental fast scribbles match
  /// nothing. `0` disables the check.
  final int minStrokeIntervalMs;

  /// Canonical keys that currently have an action bound, e.g. `D-R`,
  /// `R:2:D-L`. Native only emits [GeckoGestureEvents.onGestureRecognized]
  /// when an assembled stroke matches one of these.
  final List<String> activeGestureKeys;

  GestureConfig({
    this.enabled = false,
    this.strokeSize = 50,
    this.timeoutMs = 1500,
    this.maxFingers = 1,
    this.minStrokeIntervalMs = 0,
    this.activeGestureKeys = const [],
  });
}

/// Dart → Kotlin. Pushes the current gesture-recognition configuration.
@HostApi()
abstract class GeckoGestureApi {
  void setGestureConfig(GestureConfig config);
}

/// Kotlin → Dart. Emitted when an assembled touch stroke matches a configured
/// gesture key.
@FlutterApi()
abstract class GeckoGestureEvents {
  /// [sequence] Event sequence number for ordering.
  /// [gestureKey] Canonical key of the recognized gesture, e.g. `D-R`.
  @asyncCallback
  void onGestureRecognized(int sequence, String gestureKey);

  /// Emitted while a stroke is being drawn, each time a new direction arrow is
  /// appended. Drives the live feedback overlay.
  ///
  /// [sequence] Event sequence number for ordering.
  /// [partialKey] Current partial canonical key including start/finger
  /// prefixes, e.g. `R:D`.
  @asyncCallback
  void onGestureProgress(int sequence, String partialKey);

  /// Emitted when an in-progress stroke ends (release, cancel or idle timeout)
  /// so the live feedback overlay can be hidden.
  ///
  /// [sequence] Event sequence number for ordering.
  @asyncCallback
  void onGestureReset(int sequence);

  /// Emitted when native text selection appears or disappears, tracked from the
  /// selection action mode (the floating copy/paste toolbar) the engine starts
  /// on the host activity.
  ///
  /// Selection handles are drawn by the compositor, not as Android views, so
  /// dragging one produces an ordinary touch stream that the toolbar auto-hide
  /// accumulator would otherwise read as a swipe. Consumers latch this flag on
  /// pointer-down and ignore the stream for its duration. See
  /// https://github.com/FaFre/WebLibre/issues/578.
  ///
  /// [sequence] Event sequence number for ordering.
  /// [active] Whether a text selection is currently on screen.
  @asyncCallback
  void onTextSelectionActiveChange(int sequence, bool active);
}

/// How the two pages of a split pair are arranged, as resolved by Dart for the
/// current content size.
enum SplitPaneMode {
  /// Left and right of a vertical divider.
  sideBySide,

  /// Above and below a horizontal divider.
  stacked,

  /// Only the focused page is shown; the other stays bound but hidden.
  focusedOnly,
}

/// The axis a divider ratio belongs to. Each axis keeps its own ratio.
enum SplitAxis { sideBySide, stacked }

/// The one split pair, with its presentation already resolved by Dart.
///
/// Carried even while neither member is selected, so native can show the pair
/// the moment a member is selected natively (from the tab tray) without a
/// round trip.
class SplitPairState {
  /// Changes whenever a new pair is formed, so stale events can be recognized.
  final String pairId;

  /// The tab in the left or top slot.
  final String firstTabId;

  /// The tab in the right or bottom slot.
  final String secondTabId;

  final SplitPaneMode mode;

  /// The first pane's share of the space on [mode]'s axis, 0..1.
  final double ratio;

  /// Gap between the panes: the standard divider, or a hinge's thickness.
  final double dividerDp;

  /// False when the divider sits on a hinge.
  final bool draggable;

  /// Focus outline color for each slot (the tab's identity color).
  final int firstAccentArgb;
  final int secondAccentArgb;

  SplitPairState({
    required this.pairId,
    required this.firstTabId,
    required this.secondTabId,
    required this.mode,
    required this.ratio,
    required this.dividerDp,
    required this.draggable,
    required this.firstAccentArgb,
    required this.secondAccentArgb,
  });
}

/// Localized strings native draws itself, so the app-language override applies
/// and the plugin needs no string resources.
class SplitViewLabels {
  /// Accessibility description of the divider.
  final String dividerDescription;

  /// Accessibility action on the divider that opens the split view controls.
  final String dividerOptionsAction;

  /// Title of the placeholder shown in place of a crashed page.
  final String crashedTitle;

  /// Button on that placeholder that restores the page.
  final String crashedReload;

  /// Title of the placeholder shown in place of a sleeping tab's page.
  final String sleepingTitle;

  /// Button on that placeholder that wakes the tab; also its accessible name.
  final String sleepingWake;

  /// Title of the placeholder shown in place of a frozen container's tab,
  /// when [frozenContainers] has no entry for its container.
  final String frozenTitle;

  /// Button on that placeholder that asks to resume the container; also its
  /// accessible name.
  final String frozenResume;

  /// Per frozen container: its own title and detail line.
  final List<FrozenPlaceholderLabel> frozenContainers;

  SplitViewLabels({
    required this.dividerDescription,
    required this.dividerOptionsAction,
    required this.crashedTitle,
    required this.crashedReload,
    required this.sleepingTitle,
    required this.sleepingWake,
    required this.frozenTitle,
    required this.frozenResume,
    required this.frozenContainers,
  });
}

/// What the frozen placeholder says for the tabs of one container, which
/// native finds through the registry's owner of the tab's context.
class FrozenPlaceholderLabel {
  final String ownerId;

  /// "{container} is frozen", or how far a freeze or Resume got.
  final String title;

  /// The line under it, such as how many background messages were skipped;
  /// null for none.
  final String? detail;

  FrozenPlaceholderLabel({
    required this.ownerId,
    required this.title,
    required this.detail,
  });
}

/// Everything native needs to present split view.
class SplitViewState {
  /// One per Dart producer instance. Native accepts any new epoch, and within
  /// an epoch only a higher [revision], so a restarted Dart half takes over
  /// with its first push instead of being rejected as stale.
  final String epoch;

  /// Strictly increasing within [epoch].
  final int revision;

  /// Null while there is no pair or the feature is hidden.
  final SplitPairState? pair;

  /// The smallest panes the split is shown with at all; below them only the
  /// focused page is shown.
  final double minPaneWidthDp;
  final double minPaneHeightDp;

  /// How small a pane may be dragged once the split is shown. A release past
  /// this toward the edge collapses that pane instead
  /// ([GeckoSplitViewEvents.onDividerCollapsed]).
  final double dragMinPaneWidthDp;
  final double dragMinPaneHeightDp;
  final int dividerColorArgb;
  final int gripColorArgb;
  final int dragPreviewColorArgb;

  /// Background of the crashed-page placeholder and its text color.
  final int placeholderColorArgb;
  final int onPlaceholderColorArgb;
  final SplitViewLabels labels;

  SplitViewState({
    required this.epoch,
    required this.revision,
    this.pair,
    required this.minPaneWidthDp,
    required this.minPaneHeightDp,
    required this.dragMinPaneWidthDp,
    required this.dragMinPaneHeightDp,
    required this.dividerColorArgb,
    required this.gripColorArgb,
    required this.dragPreviewColorArgb,
    required this.placeholderColorArgb,
    required this.onPlaceholderColorArgb,
    required this.labels,
  });
}

/// Dart → Kotlin. Pushes the split view state.
@HostApi()
abstract class GeckoSplitViewApi {
  /// Completes once the main thread has applied [state] and laid the panes out
  /// for it, so a caller that selects a tab afterwards reaches native after
  /// the pair does.
  @async
  void setSplitState(SplitViewState state);
}

/// Kotlin → Dart. Interactions with the native split view chrome.
@FlutterApi()
abstract class GeckoSplitViewEvents {
  /// The divider was released at [ratio] on [axis].
  @asyncCallback
  void onRatioCommitted(
    int sequence,
    String epoch,
    String pairId,
    SplitAxis axis,
    double ratio,
  );

  /// The divider was released at the edge, past the drag minimum: the pane
  /// it squeezed is put away and [keptTabId]'s pane is shown alone. Native
  /// has already selected [keptTabId] (reported through [onPaneActivated]);
  /// no ratio is committed, so showing both again restores the last one.
  @asyncCallback
  void onDividerCollapsed(
    int sequence,
    String epoch,
    String pairId,
    String keptTabId,
  );

  /// The divider grip was tapped (or its accessibility action was used).
  @asyncCallback
  void onHandleTapped(int sequence, String epoch, String pairId);

  /// A pane was touched or received input focus and its tab was selected.
  ///
  /// Sent at once, bypassing the debounce of
  /// [GeckoStateEvents.onSelectedTabChange], so a Flutter action right after a
  /// pane touch targets that pane.
  @asyncCallback
  void onPaneActivated(int sequence, String epoch, String tabId);
}

/// Lifecycle state of the selected UnifiedPush distributor.
enum PushDistributorStatus {
  /// No distributor app is installed on the device.
  noneAvailable,

  /// Distributors are installed but the user has not chosen one.
  notSelected,

  /// A distributor is chosen but has not acknowledged our registration yet.
  pending,

  /// A distributor is chosen and has acknowledged our registration.
  ready,

  /// A distributor was chosen previously but is no longer installed. Web push
  /// is dead in this state and there is no fallback transport.
  unavailable,
}

class PushDistributor {
  final String packageName;

  /// Human-readable app label, or null if the package is no longer installed.
  final String? label;

  PushDistributor({required this.packageName, required this.label});
}

class PushStatus {
  final PushDistributorStatus status;
  final PushDistributor? current;
  final List<PushDistributor> available;

  /// Most recent distributor registration failure, or null if none.
  ///
  /// Held natively rather than delivered as a one-shot event: registrations are
  /// attempted at startup and from background broadcasts, both of which can run
  /// long before any Dart listener exists.
  final String? lastError;

  PushStatus({
    required this.status,
    required this.current,
    required this.available,
    required this.lastError,
  });
}

class PushSubscription {
  /// Subscription identifier, which for web push is the site's origin.
  final String scope;

  /// Whether the distributor has handed back an endpoint for this scope.
  final bool hasEndpoint;

  PushSubscription({required this.scope, required this.hasEndpoint});
}

/// Dart → Kotlin. UnifiedPush distributor management and web push introspection.
@HostApi()
abstract class GeckoPushApi {
  @async
  PushStatus getPushStatus();

  /// Selects [packageName], which must be one of [PushStatus.available].
  ///
  /// The picker is built in Dart rather than delegated to the connector's own
  /// dialog, which would save the selection against a non-profile context.
  @async
  void setDistributor(String packageName);

  /// Forgets the current distributor. This is the off switch for web push.
  @async
  void removeDistributor();

  @async
  void renewRegistration();

  /// Pauses push transport for this profile ahead of a restart, taking the
  /// profile lock so an in-flight delivery cannot straddle the boundary. Site
  /// subscriptions and the chosen distributor are retained for restoration when
  /// this profile becomes active again.
  ///
  /// Writes no profile state: under the restart protocol the target lives in the
  /// durable restart request and is applied by the next process.
  @async
  void suspendPushForRestart();

  /// Subscriptions Gecko has created, read from the UnifiedPush store. Read-only:
  /// there is no app→Gecko channel to revoke a subscription, so removal has to go
  /// through the site's notification permission instead.
  @async
  List<PushSubscription> getSubscriptions();

  /// The web-notification tap that is waiting for the browser, taken once; null
  /// when none waits (E12). Kept in the process, never on an intent, so no
  /// other app can choose which notification Gecko is told was clicked. A tap
  /// whose notification no longer shows (replaced under its tag, or closed) is
  /// skipped. The tap stays answerable by its id until
  /// [deliverNotificationClick] or [releaseNotificationClick] ends it.
  NotificationClickHandoff? takeNotificationClick();

  /// Hands the tap [clickId] to Gecko, which wakes the site's service worker or
  /// fires the page's own `onclick`, and cancels the Android notification for
  /// a tap on the notification itself (a button leaves it). The worker's
  /// `clients.openWindow()` then opens a tab in the tap's storage. Dart calls
  /// it once routing is ready for that storage, with the generation of the
  /// routing snapshot it checked ([routingGeneration]); native checks that it
  /// still holds that snapshot, and that it carries that storage's traffic.
  ///
  /// [holdId] names the isolation hold Dart took for the window the worker
  /// may open ([GeckoIsolationHoldsApi]), keeping the storage in its
  /// container: that window opens only while the hold lasts, and native
  /// records the window's tab on it ([IsolationHold.tabId]) as it adds it.
  /// Null for a storage that needs none: one not isolated, a private one, or
  /// an isolated one in no container.
  ///
  /// [excludeFromHistory] is whether the container that owns the storage
  /// keeps its tabs out of history: the window's tab is marked so as native
  /// adds it, before its first navigation can commit, as Dart files it only
  /// later. An isolated storage's context is no container's own, which the
  /// replicated exclusions would name. [ownerContainerId] is that container,
  /// null for none: native asks the replicated exclusions about it again as
  /// the window opens, which can be well after the click.
  @async
  NotificationClickOutcome deliverNotificationClick(
    String clickId,
    int routingGeneration,
    String? holdId,
    bool excludeFromHistory,
    String? ownerContainerId,
  );

  /// Ends the tap [clickId] without delivering it, because Dart decided not to:
  /// the user declined to resume its storage, or the storage's data is being
  /// deleted. The Android notification stays showing, to be tapped again,
  /// unless [dismissNotification] is true (nothing is left for it to open).
  void releaseNotificationClick(String clickId, bool dismissNotification);

  /// Ends the windows that the taps delivered in the storages [contextIds]
  /// (session contexts, not private browsing) may still have their service
  /// workers open: for a deletion of the container they belong to, before it
  /// reads what runs there. On the main thread, where such a window is
  /// checked and added, so none opens after it.
  void endNotificationWindows(List<String> contextIds);
}

/// A web-notification tap taken from the process (E12).
class NotificationClickHandoff {
  /// What [GeckoPushApi.deliverNotificationClick] takes.
  final String clickId;

  /// The session context the notification came from; null for the default
  /// storage.
  final String? contextId;

  /// Whether the notification came from private browsing, whose worker runs in
  /// private storage and takes the private route.
  final bool private;

  /// How long after it is delivered the tap lets its service worker open a
  /// window ([GeckoPushApi.deliverNotificationClick]), in milliseconds. A
  /// window asked for later is refused.
  final int windowMillis;

  const NotificationClickHandoff({
    required this.clickId,
    this.contextId,
    required this.private,
    required this.windowMillis,
  });
}

/// What became of a tap handed to [GeckoPushApi.deliverNotificationClick].
///
/// Unless it says otherwise, nothing was delivered and the tap is still held
/// by its id: Dart releases it ([GeckoPushApi.releaseNotificationClick]), and
/// its notification stays showing, to be tapped again.
enum NotificationClickOutcome {
  /// Gecko was given the click, and a tap on the notification itself took the
  /// notification away. The tap is over.
  delivered,

  /// Its storage is restricted by a freeze (or the frozen state is being
  /// restored).
  contextRestricted,

  /// The routing this process installed does not carry its storage's traffic:
  /// it names a proxy with no endpoint that nothing is starting, or none is
  /// installed yet. Native's verdict, the one a pane goes by before it wakes a
  /// tab.
  routeUnavailable,

  /// The routing this process holds is no longer the snapshot Dart checked:
  /// another one was installed since, or none is.
  routingChanged,

  /// Its notification no longer shows: the site replaced it under the same
  /// tag, which Gecko would take the click for, or closed it. The tap is
  /// over, and a replacement is left showing.
  superseded,

  /// No such tap: it was delivered already, belongs to another profile, or
  /// the process lost it. Nothing is held.
  notFound,

  /// There is no engine to deliver to yet.
  engineUnavailable,

  /// The isolation hold Dart took for its window has ended: a freeze or
  /// deletion of its container ended it before it could be delivered
  /// (`releaseIsolationHoldsWithoutTab`). Delivered, it would wake the
  /// worker in storage nothing holds in the container any more.
  windowHoldEnded,

  /// Gecko is still deleting the data of its storage (a clear Gecko has not
  /// answered, `UnsettledContextClears`): woken there, the worker would lose
  /// what it stores to the clear.
  contextClearing,
}

/// Kotlin → Dart. Push registration lifecycle.
///
/// Registration failures reach Dart through [PushStatus.lastError] rather than a
/// dedicated event, so a failure raised before any Dart listener is attached is
/// still visible the first time the settings screen reads the status.
@FlutterApi()
abstract class GeckoPushEvents {
  /// [sequence] Event sequence number for ordering.
  @asyncCallback
  void onPushStatusChanged(int sequence, PushStatus status);
}
