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
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nullability/nullability.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/features/web_feed/domain/providers.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/widgets/failure_widget.dart';
import 'package:weblibre/presentation/widgets/uri_breadcrumb.dart';

/// Bottom sheet widget to select a feed from discovered feeds.
class SelectFeedDialog extends HookConsumerWidget {
  final Set<Uri> feedUris;

  const SelectFeedDialog({super.key, required this.feedUris});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.webFeed_addFeedTitle,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            ...feedUris.map(
              (uri) => HookConsumer(
                builder: (context, ref, child) {
                  final feedAsync = ref.watch(fetchWebFeedProvider(uri));

                  return feedAsync.when(
                    skipLoadingOnReload: true,
                    data: (data) {
                      return ListTile(
                        title: Text(
                          data.feedData.title.whenNotEmpty ??
                              l10n.webFeed_unnamedFeedTitle,
                        ),
                        // The query can be all that tells two feeds of a page
                        // apart (`?format=atom`).
                        subtitle: UriBreadcrumb(
                          uri: uri,
                          showHttpScheme: false,
                          showQuery: true,
                        ),
                        trailing: const Icon(Icons.add),
                        onTap: () {
                          FeedCreateRoute(feedId: uri).pushReplacement(context);
                        },
                      );
                    },
                    error: (error, stackTrace) => FailureWidget(
                      title: l10n.webFeed_fetchFeedFailedTitle,
                      exception: error,
                      onRetry: () {
                        // ignore: unused_result
                        ref.refresh(fetchWebFeedProvider(uri));
                      },
                    ),
                    loading: () => Skeletonizer(
                      child: ListTile(
                        title: Text(BoneMock.title),
                        subtitle: Skeleton.keep(
                          child: UriBreadcrumb(
                            uri: uri,
                            showHttpScheme: false,
                            showQuery: true,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
