/*
 * Copyright (c) 2024-2026 Fabian Freund.
 *
 * This file is part of WebLibre
 * (see https://weblibre.eu).
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU Affero General Public License as
 * published by the Free Software Foundation, either version 3 of the
 * License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU Affero General Public License for more details.
 *
 * You should have received a copy of the GNU Affero General Public License
 * along with this program. If not, see <http://www.gnu.org/licenses/>.
 */
import 'package:riverpod/experimental/persist.dart';
import 'package:riverpod_annotation/experimental/persist.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:weblibre/domain/feature_policy/feature_policy.dart';
import 'package:weblibre/features/user/data/providers.dart';

part 'search_modules_view.g.dart';

enum SearchModuleType {
  recentSearches,
  searchProviders,
  searchSuggestions,
  tabs,
  articles,
  bookmarks,

  /// Engine "History" suggestions, frecency-ranked from Places. Engine-only;
  /// no local FTS hits. Superseded in the default ordering by
  /// [combinedHistory] but kept as a separate module for users who want a
  /// pure engine view.
  history,

  /// Local FTS5 hits over the indexed `extracted_content` /
  /// `full_content`. Pure local view; complementary to [history].
  /// Superseded in the default ordering by [combinedHistory] which folds
  /// these hits in alongside engine results — enabling both [localHistory]
  /// and [combinedHistory] will surface the same local URLs in two
  /// consecutive sections.
  localHistory,

  /// Default "History" module: engine frecency results in their existing
  /// order, augmented with local content snippets where available, then
  /// padded with local-only matches at the tail. Prefer this over
  /// enabling [history] and [localHistory] separately.
  combinedHistory,

  /// Popular-domain prefix completions from the bundled Tranco-derived
  /// `sites.db` asset (filtered against adult/gambling + tracker/CDN lists).
  /// Static popularity data, ranked below history and bookmarks so
  /// visited/saved sites always win. Domain autocomplete: typing "git"
  /// suggests github.com even with no local history.
  popularSites,

  historyHighlights,
  topSites,
  recentHistory,
  recentArticles,
  recentTabs,
  containers,
  frequentBangs,

  /// The daily quote card. Carries no list of its own, so it neither paginates
  /// nor reports a count; the header's trailing slot holds the reroll button.
  quote,

  /// Browser actions (reload, history, settings, ...). On the search surface,
  /// the ones whose name matches the query; on the new-tab page, all of them.
  /// Tapping a row runs it; submitting the query never does.
  actions,

  /// One bookmark folder, chosen per surface (`BookmarkModuleFolder`), with
  /// its subfolders opening in place. Home and new tab only.
  bookmarkFolder,

  /// New tab / View tabs / Resume last tab. These act on the browser shell
  /// around the surface, so they are only offered on [ModuleSurface.home] —
  /// on the new-tab page "New tab" is the page you are already looking at.
  quickActions,
}

/// The policy feature a module shows, for the modules that follow a feature's
/// visibility (`home.module_feature_filter`). A module whose feature is hidden
/// is skipped when drawn; its slot in the saved layout is kept, so it returns
/// where it was once the feature is shown again.
///
/// Only Containers today: bangs, feeds and the Actions section are always
/// shown, and Actions filters its rows by each action's owning feature.
FeatureId? searchModuleFeature(SearchModuleType module) => switch (module) {
  SearchModuleType.containers => FeatureId.containerCore,
  _ => null,
};

/// Whether [module] follows a feature that is in [shownFeatures], or follows
/// none. Everything that lists modules — the surfaces that draw them and the
/// screens that arrange them — asks this, so a module never draws or offers a
/// switch for a hidden feature.
bool isSearchModuleFeatureShown(
  SearchModuleType module,
  Set<FeatureId> shownFeatures,
) => switch (searchModuleFeature(module)) {
  final feature? => shownFeatures.contains(feature),
  null => true,
};

/// One module slot on a surface: which module, and whether it starts enabled.
typedef ModuleSurfaceDefault = ({SearchModuleType type, bool visible});

/// An independently-configured module list.
///
/// Each surface persists its own order and visibility under [key] while sharing
/// one module catalogue ([SearchModuleType]), one section chrome
/// ([SearchModuleSection]) and one customization UI — the same split
/// `ToolbarConfigLocation` uses for the two toolbars.
///
/// A module may appear on several surfaces, so the surface cannot be derived
/// from the module. It is supplied by the host instead, via `ModuleSurfaceScope`.
enum ModuleSurface {
  /// The browser home shown when no tab is selected.
  home(
    key: 'HomeModuleOrder',
    defaultModules: [
      (type: SearchModuleType.quickActions, visible: true),
      (type: SearchModuleType.topSites, visible: true),
      (type: SearchModuleType.recentTabs, visible: true),
      (type: SearchModuleType.quote, visible: true),
      (type: SearchModuleType.recentHistory, visible: false),
      (type: SearchModuleType.historyHighlights, visible: false),
      (type: SearchModuleType.recentArticles, visible: false),
      (type: SearchModuleType.containers, visible: false),
      // Off until the user picks a folder to show.
      (type: SearchModuleType.bookmarkFolder, visible: false),
    ],
  ),

  /// The new-tab page: the search screen before anything has been typed.
  ///
  /// [key] is a compatibility contract — this order has shipped to users under
  /// that exact string, and renaming it resets every existing layout.
  newTab(
    key: 'EmptyStateModuleOrder',
    defaultModules: [
      (type: SearchModuleType.recentSearches, visible: true),
      (type: SearchModuleType.frequentBangs, visible: true),
      (type: SearchModuleType.topSites, visible: true),
      // Off: before anything is typed it can only list every action, which
      // is noise on the new-tab page. It comes up on its own once there is a
      // query and a match (see the search surface), and stays offered here so
      // it can still be switched on and moved.
      (type: SearchModuleType.actions, visible: false),
      (type: SearchModuleType.recentArticles, visible: true),
      (type: SearchModuleType.recentTabs, visible: true),
      (type: SearchModuleType.recentHistory, visible: true),
      (type: SearchModuleType.historyHighlights, visible: true),
      (type: SearchModuleType.containers, visible: true),
      // Offered but off, so adding it leaves existing new-tab pages untouched.
      (type: SearchModuleType.quote, visible: false),
      (type: SearchModuleType.bookmarkFolder, visible: false),
    ],
  ),

  /// The search screen once a query has been entered.
  search(
    key: 'SearchModuleOrder',
    defaultModules: [
      (type: SearchModuleType.searchProviders, visible: true),
      (type: SearchModuleType.searchSuggestions, visible: true),
      (type: SearchModuleType.tabs, visible: true),
      (type: SearchModuleType.actions, visible: true),
      (type: SearchModuleType.bookmarks, visible: true),
      (type: SearchModuleType.articles, visible: true),
      (type: SearchModuleType.combinedHistory, visible: true),
      (type: SearchModuleType.popularSites, visible: true),
    ],
  );

  const ModuleSurface({required this.key, required this.defaultModules});

  /// Storage key for this surface's persisted order. Never change a shipped one.
  final String key;

  final List<ModuleSurfaceDefault> defaultModules;

  /// Whether [module] is offered on this surface at all.
  bool offers(SearchModuleType module) =>
      defaultModules.any((d) => d.type == module);
}

enum SearchModuleDisplayState { preview, expanded, collapsed }

/// Reads back a persisted [SearchModuleDisplayState].
///
/// Defensive about the name, like the module order's own decode: a state
/// written by a build that had a value this one does not is a reason to fall
/// back to the default, not to lose the whole surface's layout.
SearchModuleDisplayState parseSearchModuleDisplayState(String? name) {
  return SearchModuleDisplayState.values.firstWhere(
    (value) => value.name == name,
    orElse: () => SearchModuleDisplayState.preview,
  );
}

/// The storage key for one module's display state on one surface.
///
/// Built from [ModuleSurface.key], which is already a compatibility contract —
/// see its own doc.
String searchModuleDisplayStateKey(
  ModuleSurface surface,
  SearchModuleType module,
) => '${surface.key}:${module.name}:display';

/// How much of one module is shown, and for how long.
///
/// Persisted: "Show all" is how the user says a section is worth the room, and
/// having to say it again on every visit made the affordance look broken
/// (#623). Collapsing persists by the same argument, and stays recoverable
/// because a collapsed section keeps its header — see [SearchModuleSection].
@Riverpod(keepAlive: true)
class SearchModuleDisplayStateController
    extends _$SearchModuleDisplayStateController {
  void cycle() {
    state = switch (state) {
      SearchModuleDisplayState.preview => SearchModuleDisplayState.expanded,
      SearchModuleDisplayState.expanded => SearchModuleDisplayState.collapsed,
      SearchModuleDisplayState.collapsed => SearchModuleDisplayState.preview,
    };
  }

  void toggleCollapse() {
    state = switch (state) {
      SearchModuleDisplayState.collapsed => SearchModuleDisplayState.preview,
      _ => SearchModuleDisplayState.collapsed,
    };
  }

  void toggleExpansion() {
    state = switch (state) {
      SearchModuleDisplayState.preview => SearchModuleDisplayState.expanded,
      SearchModuleDisplayState.expanded => SearchModuleDisplayState.preview,
      _ => state,
    };
  }

  /// Puts the module back to the surface's default.
  ///
  /// For "Reset to Defaults", which resets the order and visibility and would
  /// otherwise leave a section the user had collapsed or expanded exactly as it
  /// was — a reset that visibly does not reset.
  void reset() => state = SearchModuleDisplayState.preview;

  /// Keyed by surface as well as module: the same module can be on screen on
  /// two surfaces at once (home stays mounted underneath the pushed search
  /// screen), and collapsing it in one place must not collapse it in the other.
  /// The storage key carries both for the same reason.
  @override
  SearchModuleDisplayState build(
    ModuleSurface surface,
    SearchModuleType module,
  ) {
    persist(
      ref.watch(riverpodDatabaseStorageProvider),
      key: searchModuleDisplayStateKey(surface, module),
      options: const StorageOptions(cacheTime: StorageCacheTime.unsafe_forever),
      encode: (state) => state.name,
      decode: parseSearchModuleDisplayState,
    );

    return stateOrNull ?? SearchModuleDisplayState.preview;
  }
}

@Riverpod()
class SearchReorderMode extends _$SearchReorderMode {
  void activate() => state = true;
  void deactivate() => state = false;

  /// Keyed by surface, like [SearchModuleDisplayStateController] — and here the
  /// key also bounds the state's lifetime. The browser home stays mounted
  /// underneath the pushed search screen and would keep a single shared
  /// instance alive, so a reorder started on the search screen and left by the
  /// system back gesture (rather than "Done") would survive the pop and still
  /// be active the next time that screen opened. Per surface, the search
  /// screen's own instance is disposed with the screen.
  @override
  bool build(ModuleSurface surface) => false;
}

/// Whether the shortcuts of [surface] are being reordered. Keyed by surface
/// for the same reason as [SearchReorderMode], and a provider for the same
/// use: Back ends it before it leaves the page.
@Riverpod()
class TopSitesReorderMode extends _$TopSitesReorderMode {
  void toggle() => state = !state;
  void deactivate() => state = false;

  @override
  bool build(ModuleSurface surface) => false;
}
