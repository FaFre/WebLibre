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
import 'dart:async';

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/features/onboarding/domain/services/setup_steps.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/widgets/browser_page.dart';

class UBlockOptInPage extends HookConsumerWidget {
  /// Saved by the onboarding on Next and Done (`formKeyOf`).
  final GlobalKey<FormState> formKey;

  const UBlockOptInPage({super.key, required this.formKey});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final installUBlock = useState(true);

    return BrowserPage(
      child: BrowserPageContent(
        child: Form(
          key: formKey,
          child: Column(
            children: [
              const SizedBox(height: 24),
              SvgPicture.asset('assets/images/ublock.svg'),
              const SizedBox(height: 8),
              Center(
                child: Text(
                  l10n.onboarding_ublockTitle,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineMedium,
                ),
              ),
              const SizedBox(height: 24),
              MarkdownBody(data: l10n.onboarding_ublockDescription),
              const SizedBox(height: 24),
              FormField(
                initialValue: true,
                onSaved: (newValue) {
                  installUBlock.value = newValue ?? false;
                  if (newValue == true) {
                    unawaited(
                      ref
                          .read(setupStepRunnerProvider.notifier)
                          .runOnce(SetupStep.installUBlock),
                    );
                  }
                },
                builder: (field) => SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: field.value ?? false,
                  title: Text(l10n.onboarding_ublockInstallTitle),
                  onChanged: (value) {
                    field.didChange(value);
                    installUBlock.value = value;
                  },
                ),
              ),
              FormField(
                initialValue: true,
                onSaved: (newValue) {
                  if (newValue != true || !installUBlock.value) return;

                  unawaited(
                    ref
                        .read(setupStepRunnerProvider.notifier)
                        .runOnce(SetupStep.optimizedUBlockFilters),
                  );
                },
                builder: (field) => SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: field.value ?? false,
                  title: Text(l10n.onboarding_ublockApplyDefaultsTitle),
                  subtitle: Text(l10n.onboarding_ublockApplyDefaultsSubtitle),
                  onChanged: installUBlock.value
                      ? (value) {
                          field.didChange(value);
                        }
                      : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
