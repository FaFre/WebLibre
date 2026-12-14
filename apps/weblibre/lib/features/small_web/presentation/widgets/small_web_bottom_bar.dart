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
import 'dart:math';

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/providers/page_bookmark.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/bookmark_undo.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/page_bookmark_actions.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

// What words does the wanderer whisper?
const _incantations = [
  'Discover',
  'Explore',
  'Uncover',
  'Venture',
  'Stumble',
  'Unearth',
  'Surface',
  'Traverse',
  'Journey',
  'Wander',
  'Drift',
  'Roam',
  'Seek',
  'Delve',
  'Forage',
  'Glimpse',
  'Meander',
  'Rummage',
  'Saunter',
  'Unveil',
  'Excavate',
  'Fathom',
  'Unravel',
  'Summon',
  'Conjure',
  'Invoke',
  'Divine',
  'Beckon',
  'Emerge',
  'Ascend',
  'Leap',
  'Untangle',
  'Illuminate',
  'Whisper',
  'Ponder',
  'Stray',
  'Ramble',
  'Chart',
  'Prowl',
  'Unwind',
  'Foray',
  'Plunge',
  'Scout',
  'Pilgrimage',
  'Gallivant',
  'Sift',
  'Decode',
  'Unfurl',
  'Kindle',
  'Peruse',
  'Dabble',
  'Peer',
  'Freefall',
  'Vault',
  'Burrow',
  'Glean',
  'Transmute',
  'Decipher',
  'Unmask',
  'Plumb',
  'Unseal',
  'Ignite',
  'Evoke',
  'Manifest',
  'Enchant',
  'Entrance',
  'Lure',
  'Coax',
  'Entice',
  'Eclipse',
  'Transcend',
  'Migrate',
  'Flit',
  'Tumble',
  'Cascade',
  'Zigzag',
  'Spiral',
  'Orbit',
  'Converge',
  'Gravitate',
  'Bloom',
  'Unfold',
  'Blossom',
  'Awaken',
  'Weave',
  'Channel',
  'Envision',
  'Muse',
  'Wonder',
  'Marvel',
  'Dream',
  'Reflect',
  'Behold',
  'Witness',
  'Unlock',
  'Pry',
  'Release',
  'Glide',
  'Soar',
  'Slip',
  'Navigate',
  'Bound',
  'Sweep',
  'Phase',
  'Warp',
  'Shift',
  'Blink',
  'Tiptoe',
  'Breeze',
  'Descend',
  'Immerse',
  'Wade',
  'Launch',
  'Spark',
  'Morph',
];

final _random = Random();

class SmallWebBottomBar extends HookConsumerWidget {
  final bool isLoading;

  /// The tab Small Web shows, whose page the bookmark button saves.
  final String? currentTabId;
  final String? currentTabTitle;
  final VoidCallback onDiscover;
  final VoidCallback onMenuTap;
  final VoidCallback onExit;

  const SmallWebBottomBar({
    super.key,
    required this.isLoading,
    required this.currentTabId,
    required this.currentTabTitle,
    required this.onDiscover,
    required this.onMenuTap,
    required this.onExit,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final label = useState(_incantations.first);

    final tabUrl = ref.watch(pageBookmarkUrlProvider(currentTabId));
    final bookmarked = ref.watch(pageBookmarkedProvider(currentTabId));
    final isBookmarked = bookmarked ?? false;

    // Not before the lookup settles ([pageBookmarked]).
    final canToggleBookmark = tabUrl != null && bookmarked != null;

    Future<void> toggleBookmark(Uri url) => togglePageBookmark(
      ref.read,
      rootNavigatorHost(context),
      url: url,
      title: currentTabTitle ?? url.host,
      shownBookmarked: isBookmarked,
    );

    return SizedBox(
      height: 56,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          IconButton(
            icon: const Icon(Icons.menu),
            tooltip: l10n.smallWeb_menuTooltip,
            onPressed: onMenuTap,
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8.0),
              child: FilledButton.icon(
                onPressed: isLoading
                    ? null
                    : () {
                        onDiscover();
                        label.value =
                            _incantations[_random.nextInt(
                              _incantations.length,
                            )];
                      },
                icon: isLoading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.explore, size: 20),
                label: Text(label.value),
              ),
            ),
          ),
          IconButton(
            icon: Icon(isBookmarked ? Icons.bookmark : Icons.bookmark_border),
            tooltip: isBookmarked
                ? l10n.smallWeb_removeBookmarkTooltip
                : l10n.smallWeb_addBookmarkTooltip,
            onPressed: !canToggleBookmark ? null : () => toggleBookmark(tabUrl),
          ),
          IconButton(
            icon: const Icon(Icons.close),
            tooltip: l10n.smallWeb_exitTooltip,
            onPressed: onExit,
          ),
        ],
      ),
    );
  }
}
