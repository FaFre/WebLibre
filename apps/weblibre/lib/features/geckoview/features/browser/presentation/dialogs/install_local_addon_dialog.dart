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
import 'package:file_picker/file_picker.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:weblibre/core/design/display_features.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/services/browser_addon.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/widgets/sheet_snack_bar_host.dart';
import 'package:weblibre/utils/ui_helper.dart';

Future<bool?> showInstallLocalAddonDialog(BuildContext context) {
  return showAppBottomSheet<bool?>(
    context: context,
    anchorPoint: preferredAnchorPoint(MediaQuery.of(context)),
    isScrollControlled: true,
    builder: (context) => const _InstallLocalAddonSheet(),
  );
}

class _InstallLocalAddonSheet extends HookConsumerWidget {
  const _InstallLocalAddonSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedFile = useState<String?>(null);
    final isInstalling = useState(false);
    final errorMessage = useState<String?>(null);
    final l10n = AppLocalizations.of(context);

    Future<void> pickFile() async {
      try {
        final result = await FilePicker.pickFiles();

        if (result.isNotEmpty) {
          final path = result.single.path;
          if (path != null) {
            final extension = p.extension(path).toLowerCase();
            if (extension == '.xpi') {
              selectedFile.value = path;
              errorMessage.value = null;
            } else {
              errorMessage.value = l10n.browser_installAddonNotXpiError;
            }
          }
        }
      } catch (e) {
        errorMessage.value = l10n.browser_installAddonPickFileFailed(
          e.toString(),
        );
      }
    }

    Future<void> install() async {
      if (selectedFile.value == null) return;

      isInstalling.value = true;
      errorMessage.value = null;

      try {
        await ref
            .read(browserAddonServiceProvider.notifier)
            .installFromFile(selectedFile.value!);

        if (context.mounted) {
          showInfoMessage(context, l10n.browser_installAddonInstalledMessage);
          context.pop(true);
        }
      } catch (e) {
        final errorString = e.toString();
        if (errorString.contains('NotSigned') ||
            errorString.contains('SIGNEDSTATE')) {
          errorMessage.value = l10n.browser_installAddonNotSignedError;
        } else {
          errorMessage.value = l10n.browser_installAddonInstallFailed(
            errorString,
          );
        }
      } finally {
        isInstalling.value = false;
      }
    }

    final fileName = selectedFile.value != null
        ? p.basename(selectedFile.value!)
        : l10n.browser_installAddonNoFileSelected;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 16,
          bottom: MediaQuery.of(context).viewInsets.bottom + 16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.browser_installAddonSheetTitle,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: isInstalling.value ? null : pickFile,
              icon: const Icon(Icons.folder_open),
              label: Text(l10n.browser_installAddonSelectFileButton),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(
                    selectedFile.value != null
                        ? Icons.extension
                        : Icons.file_present_outlined,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      fileName,
                      style: TextStyle(
                        color: selectedFile.value != null
                            ? null
                            : Theme.of(context).colorScheme.outline,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              l10n.browser_installAddonPinnedNotice,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (errorMessage.value != null) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  errorMessage.value!,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onErrorContainer,
                  ),
                  maxLines: 10,
                ),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: selectedFile.value == null || isInstalling.value
                  ? null
                  : install,
              child: isInstalling.value
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(l10n.browser_actionInstall),
            ),
          ],
        ),
      ),
    );
  }
}
