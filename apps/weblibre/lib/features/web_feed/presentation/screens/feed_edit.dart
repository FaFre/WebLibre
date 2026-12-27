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
import 'package:fast_equatable/fast_equatable.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nullability/nullability.dart';
import 'package:weblibre/extensions/uri.dart';
import 'package:weblibre/features/web_feed/data/database/definitions.drift.dart';
import 'package:weblibre/features/web_feed/data/models/feed_category.dart';
import 'package:weblibre/features/web_feed/domain/providers.dart';
import 'package:weblibre/features/web_feed/domain/repositories/feed_repository.dart';
import 'package:weblibre/features/web_feed/presentation/dialogs/delete_feed_dialog.dart';
import 'package:weblibre/features/web_feed/presentation/widgets/tag_field.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/widgets/failure_widget.dart';
import 'package:weblibre/presentation/widgets/url_icon.dart';
import 'package:weblibre/utils/form_validators.dart';

enum _DialogMode { create, edit }

class FeedEditScreen extends HookConsumerWidget {
  final _DialogMode _mode;

  final Uri feedId;

  const FeedEditScreen._({required _DialogMode mode, required this.feedId})
    : _mode = mode;

  factory FeedEditScreen.create({required Uri feedId}) {
    return FeedEditScreen._(mode: _DialogMode.create, feedId: feedId);
  }

  factory FeedEditScreen.edit({required Uri feedId}) {
    return FeedEditScreen._(mode: _DialogMode.edit, feedId: feedId);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final initialFeedAsync = ref.watch(
      feedEditorInitialFeedProvider(feedId, fetch: _mode == _DialogMode.create),
    );

    return initialFeedAsync.when(
      skipLoadingOnReload: true,
      data: (initialFeed) {
        if (initialFeed == null) {
          return Scaffold(
            key: const ValueKey('data'),
            appBar: AppBar(),
            body: Center(
              child: FailureWidget(title: l10n.webFeed_loadFeedFailedTitle),
            ),
          );
        }

        return _FeedEditContent(mode: _mode, initialFeed: initialFeed);
      },
      error: (error, stackTrace) => Scaffold(
        key: const ValueKey('error'),
        appBar: AppBar(),
        body: Center(
          child: FailureWidget(
            title: l10n.webFeed_loadFeedFailedTitle,
            exception: error,
          ),
        ),
      ),
      loading: () => Scaffold(
        key: const ValueKey('loading'),
        appBar: AppBar(
          title: Text(switch (_mode) {
            _DialogMode.create => l10n.webFeed_newFeedTitle,
            _DialogMode.edit => l10n.webFeed_editFeedTitle,
          }),
        ),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const CircularProgressIndicator(),
              Padding(
                padding: const EdgeInsets.only(top: 8.0),
                child: Text(l10n.webFeed_fetchingFeedMessage),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FeedEditContent extends HookConsumerWidget {
  final _DialogMode _mode;

  final FeedData initialFeed;

  const _FeedEditContent({required _DialogMode mode, required this.initialFeed})
    : _mode = mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final formKey = useMemoized(() => GlobalKey<FormState>());
    final initialTags = useMemoized(
      () => initialFeed.tags?.map((tag) => tag.id).toSet(),
      [EquatableValue(initialFeed.tags)],
    );
    final tags = useRef(initialTags ?? {});

    final titleTextController = useTextEditingController(
      text: initialFeed.title ?? initialFeed.url.host,
    );
    final descriptionTextController = useTextEditingController(
      text: initialFeed.description,
    );
    final urlTextController = useTextEditingController(
      text: initialFeed.url.toString(),
    );
    final iconUrlTextController = useTextEditingController(
      text: initialFeed.icon?.toString(),
    );
    final siteLinkTextController = useTextEditingController(
      text: initialFeed.siteLink?.toString(),
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(switch (_mode) {
          _DialogMode.create => l10n.webFeed_newFeedTitle,
          _DialogMode.edit => l10n.webFeed_editFeedTitle,
        }),
        actions: [
          IconButton(
            onPressed: () async {
              if (formKey.currentState?.validate() ?? false) {
                final feedData = FeedData(
                  url: parseValidatedUrl(
                    urlTextController.text,
                    eagerParsing: false,
                    onlyHttpProtocol: true,
                  )!,
                  authors: initialFeed.authors,
                  description: descriptionTextController.text.whenNotEmpty,
                  icon: parseValidatedUrl(
                    iconUrlTextController.text,
                    eagerParsing: false,
                    onlyHttpProtocol: true,
                  ),
                  siteLink: parseValidatedUrl(
                    siteLinkTextController.text,
                    eagerParsing: false,
                    onlyHttpProtocol: true,
                  ),
                  tags: tags.value.map((tag) => FeedCategory(id: tag)).toList(),
                  title: titleTextController.text.whenNotEmpty,
                );

                await ref
                    .read(feedRepositoryProvider.notifier)
                    .upsertFeed(feedData);

                if (context.mounted) {
                  context.pop();
                }
              }
            },
            icon: const Icon(Icons.check),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0),
          child: Column(
            children: [
              Expanded(
                child: Form(
                  key: formKey,
                  child: ListView(
                    // Room for the first field's label, which sits on its
                    // outline.
                    padding: const EdgeInsets.only(top: 8),
                    children: [
                      TextFormField(
                        decoration: InputDecoration(
                          prefixIcon: Padding(
                            padding: const EdgeInsets.all(10.0),
                            child: UrlIcon([
                              initialFeed.icon ??
                                  initialFeed.siteLink ??
                                  initialFeed.url.base,
                            ], iconSize: 24.0),
                          ),
                          label: Text(l10n.webFeed_fieldTitleLabel),
                        ),
                        controller: titleTextController,
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        decoration: InputDecoration(
                          label: Text(l10n.webFeed_fieldDescriptionLabel),
                          prefixIcon: const Icon(Icons.short_text),
                        ),
                        minLines: 1,
                        maxLines: 3,
                        controller: descriptionTextController,
                      ),
                      const SizedBox(height: 32),
                      TextFormField(
                        decoration: InputDecoration(
                          label: Text(l10n.webFeed_fieldIconUrlLabel),
                          prefixIcon: const Icon(Icons.image),
                        ),
                        keyboardType: TextInputType.url,
                        minLines: 1,
                        maxLines: 10,
                        controller: iconUrlTextController,
                        autovalidateMode: AutovalidateMode.onUserInteraction,
                        validator: (value) {
                          return validateUrl(
                            value,
                            onlyHttpProtocol: true,
                            required: false,
                            eagerParsing: false,
                            l10n: l10n,
                          );
                        },
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        decoration: InputDecoration(
                          label: Text(l10n.webFeed_fieldSiteLinkLabel),
                          prefixIcon: const Icon(Icons.link),
                        ),
                        keyboardType: TextInputType.url,
                        minLines: 1,
                        maxLines: 10,
                        controller: siteLinkTextController,
                        autovalidateMode: AutovalidateMode.onUserInteraction,
                        validator: (value) {
                          return validateUrl(
                            value,
                            onlyHttpProtocol: true,
                            required: false,
                            eagerParsing: false,
                            l10n: l10n,
                          );
                        },
                      ),
                      const SizedBox(height: 32),
                      TagField(
                        initialTags: tags.value,
                        onTagsUpdate: (newTags) {
                          tags.value = newTags;
                        },
                      ),
                      const SizedBox(height: 32),
                      TextFormField(
                        decoration: InputDecoration(
                          label: Text(l10n.webFeed_fieldFeedUrlLabel),
                          prefixIcon: const Icon(MdiIcons.rss),
                        ),
                        keyboardType: TextInputType.url,
                        minLines: 1,
                        maxLines: 10,
                        controller: urlTextController,
                        autovalidateMode: AutovalidateMode.onUserInteraction,
                        validator: (value) {
                          return validateUrl(
                            value,
                            onlyHttpProtocol: true,
                            eagerParsing: false,
                            l10n: l10n,
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
              if (_mode == _DialogMode.edit)
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(
                        color: Theme.of(context).colorScheme.error,
                      ),
                      foregroundColor: Theme.of(context).colorScheme.error,
                      iconColor: Theme.of(context).colorScheme.error,
                    ),
                    label: Text(l10n.common_delete),
                    icon: const Icon(Icons.delete),
                    onPressed: () async {
                      final result = await showDeleteFeedDialog(context);

                      if (result == true) {
                        await ref
                            .read(feedRepositoryProvider.notifier)
                            .deleteFeed(initialFeed.url);

                        if (context.mounted) {
                          context.pop();
                        }
                      }
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
