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
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nullability/nullability.dart';
import 'package:weblibre/domain/feature_policy/feature_policy.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/site_assignment.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/container.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/widgets/uri_breadcrumb.dart';
import 'package:weblibre/presentation/widgets/url_icon.dart';
import 'package:weblibre/utils/form_validators.dart';
import 'package:weblibre/utils/ui_helper.dart' as ui_helper;

final _wildcardHostRegex = RegExp(r'^\*\.([a-zA-Z0-9-]+\.)+[a-zA-Z]{2,63}$');

/// Parses a user-entered site-assignment value. Accepts:
/// - `example.com`, `https://example.com/path` → exact origin entry
/// - `*.example.com`, `https://*.example.com` → wildcard entry for all
///   subdomains (and the apex) of `example.com`
Uri? _parseSiteAssignmentInput(String? input) {
  if (input == null) return null;
  final trimmed = input.trim();
  if (trimmed.isEmpty) return null;

  // Strip scheme for wildcard detection.
  var rest = trimmed;
  var scheme = 'https';
  final schemeMatch = RegExp(
    r'^(https?):\/\/',
    caseSensitive: false,
  ).firstMatch(trimmed);
  if (schemeMatch != null) {
    scheme = schemeMatch.group(1)!.toLowerCase();
    rest = trimmed.substring(schemeMatch.end);
  }

  // Extract host portion (up to first path/query/fragment/port separator).
  final hostEnd = rest.indexOf(RegExp(r'[\/?#:]'));
  final host = (hostEnd == -1 ? rest : rest.substring(0, hostEnd))
      .toLowerCase();

  if (host.startsWith('*.')) {
    if (!_wildcardHostRegex.hasMatch(host)) return null;
    return Uri(scheme: scheme, host: host);
  }

  final parsed = parseValidatedUrl(
    trimmed,
    eagerParsing: true,
    onlyHttpProtocol: true,
  );
  if (parsed == null) return null;
  return Uri.parse(parsed.origin);
}

class ContainerSitesScreen extends HookConsumerWidget {
  final Set<Uri> initialSites;

  const ContainerSitesScreen({super.key, required this.initialSites});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final formKey = useMemoized(() => GlobalKey<FormState>());
    final textController = useTextEditingController();

    final sites = useState(initialSites);
    // `*.` entries still work and existing ones stay listed; only the hint
    // that offers them follows the feature (`container.wildcard_assignments`).
    final wildcardsShown = ref.watch(
      generalSettingsWithDefaultsProvider.select(
        (s) => s.isFeatureShown(FeatureId.containerWildcardAssignments),
      ),
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          context.pop(result ?? sites.value);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: BackButton(
            onPressed: () {
              context.pop(sites.value);
            },
          ),
          title: Text(l10n.tabs_siteAssignmentsTitle),
        ),
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                // Room for the field's label, which sits on its outline.
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Form(
                  key: formKey,
                  child: TextFormField(
                    decoration: InputDecoration(
                      label: Text(l10n.tabs_addSiteLabel),
                      hintText: wildcardsShown
                          ? l10n.tabs_addSiteHint
                          : l10n.tabs_addSiteHintSingle,
                      helperText: wildcardsShown
                          ? l10n.tabs_addSiteHelperText
                          : null,
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                      suffix: TextButton(
                        onPressed: () {
                          if (formKey.currentState?.validate() == true) {
                            formKey.currentState?.save();
                          }
                        },
                        child: Text(l10n.common_add),
                      ),
                    ),
                    controller: textController,
                    keyboardType: TextInputType.url,
                    validator: (value) {
                      if (value.isEmpty) {
                        return l10n.tabs_urlMustBeProvided;
                      }

                      final entry = _parseSiteAssignmentInput(value);
                      if (entry == null) {
                        return l10n.tabs_invalidUrl;
                      }

                      if (sites.value.contains(entry)) {
                        return l10n.tabs_siteAlreadyAssigned;
                      }

                      return null;
                    },
                    onSaved: (newValue) async {
                      final entry = _parseSiteAssignmentInput(newValue);
                      if (entry == null) {
                        return;
                      }

                      // Read once up front: the lookups below are database
                      // round trips, and the screen can be popped while they
                      // are in flight — a `WidgetRef` throws after that.
                      final containerRepository = ref.read(
                        containerRepositoryProvider.notifier,
                      );

                      // Exact-origin duplicate detection — wildcard overlaps
                      // with existing entries are the user's intent and are
                      // not flagged here.
                      final isAssigned =
                          !isWildcardSite(entry) &&
                          await containerRepository.isSiteAssignedToContainer(
                            entry,
                          );

                      if (!isAssigned) {
                        sites.value = {...sites.value, entry};
                      } else {
                        final assignedContainerId = await containerRepository
                            .siteAssignedContainerId(entry);
                        final assignedContainer = await assignedContainerId
                            .mapNotNull(containerRepository.getContainerData);

                        if (context.mounted) {
                          ui_helper.showErrorMessage(
                            context,
                            (assignedContainer?.name.isNotEmpty ?? false)
                                ? l10n.tabs_siteAlreadyAssignedToNamedContainer(
                                    '$entry',
                                    assignedContainer!.name!,
                                  )
                                : l10n.tabs_siteAlreadyAssignedToAnotherContainer(
                                    '$entry',
                                  ),
                          );
                        }
                      }

                      textController.clear();
                    },
                    onFieldSubmitted: (_) {
                      if (formKey.currentState?.validate() == true) {
                        formKey.currentState?.save();
                      }
                    },
                  ),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: sites.value.length,
                  itemBuilder: (context, index) {
                    final site = sites.value.elementAt(index);

                    return ListTile(
                      leading: UrlIcon([site], iconSize: 20),
                      title: Text(
                        site.host,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                      // Sites are origins: under the host title, the scheme (and
                      // port) is what sets one apart.
                      subtitle: UriBreadcrumb(uri: site),
                      trailing: IconButton(
                        onPressed: () {
                          sites.value = {...sites.value}..remove(site);
                        },
                        icon: const Icon(Icons.delete),
                      ),
                    );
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
