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
import 'dart:typed_data';

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:weblibre/extensions/uri.dart';
import 'package:weblibre/features/geckoview/domain/entities/tab_container_selection.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_state.dart';
import 'package:weblibre/features/geckoview/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/features/browser/utils/certificate_viewer.dart';
import 'package:weblibre/features/geckoview/features/tabs/presentation/utils/container_actions.dart';
import 'package:weblibre/features/web_search/domain/controllers/sandbox_capture_controller.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

class CertificateTile extends HookConsumerWidget {
  /// Dismisses the enclosing sheet before the certificate viewer opens.
  final VoidCallback onClose;

  const CertificateTile({super.key, required this.onClose});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final tabState = ref.watch(selectedTabStateProvider);
    final sandboxSourceUri = ref.watch(
      sandboxSourceUriForTabProvider(tabId: tabState?.id),
    );

    // Re-read on every security change: the engine only reports a certificate
    // for verified connections and sites loaded through a security exception.
    final certificateFuture = useMemoized(
      () async => (tabState != null)
          ? await GeckoTabService().getSecurityCertificate(tabId: tabState.id)
          : null,
      [tabState?.id, tabState?.securityInfoState, tabState?.isLoading],
    );
    final certificate = useFuture(certificateFuture, preserveState: false).data;

    if (tabState == null) {
      return const SizedBox.shrink();
    }

    Future<void> openCertificateViewer(Uint8List derCertificate) async {
      // Before onClose, which can take this widget and its ref away.
      final tabs = ref.read(tabRepositoryProvider.notifier);

      // The refusal message is resolved before onClose as well. Closed once,
      // though the viewer is asked for again after "Resume and open".
      var open = true;
      await openUnlessContainerRefuses(context, ref.read, () {
        if (open) {
          open = false;
          onClose();
        }
        return tabs.addTab(
          url: certificateViewerUri(derCertificate),
          parentId: tabState.id,
          selectTab: true,
          tabMode: tabState.tabMode,
          // Beside the page it describes, in that page's container.
          containerSelection: TabContainerSelection.openedFrom(tabState.id),
          // The viewer is the browser's page, not one the site links to;
          // Gecko refuses about:certificate from web content.
          parentIsReferrer: false,
        );
      });
    }

    final onCertificateTap = (certificate != null)
        ? () => openCertificateViewer(certificate)
        : null;
    final certificateTrailing = (certificate != null)
        ? const Icon(Icons.chevron_right)
        : null;

    if (sandboxSourceUri != null) {
      // Sandbox-captured page is served from a loopback server; the cert
      // chain shown would be for localhost, not the canonical site.
      return ListTile(
        leading: Icon(
          MdiIcons.archiveLockOutline,
          color: Theme.of(context).colorScheme.tertiary,
        ),
        title: Text(l10n.browser_certSandboxedCaptureTitle),
        subtitle: Text(l10n.browser_certSandboxedCaptureSubtitle),
      );
    }

    final icon = useMemoized(() {
      if (tabState.url.isHttp) {
        return ListTile(
          leading: Icon(
            MdiIcons.lockOff,
            color: Theme.of(context).colorScheme.error,
          ),
          title: Text(
            l10n.browser_certConnectionNotSecure,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        );
      } else if (tabState.readerableState.active) {
        return const SizedBox.shrink();
      } else if (!tabState.securityInfoState.secure) {
        return ListTile(
          leading: Icon(
            MdiIcons.lockAlert,
            color: Theme.of(context).colorScheme.errorContainer,
          ),
          title: Text(
            l10n.browser_certConnectionNotSecure,
            style: TextStyle(
              color: Theme.of(context).colorScheme.errorContainer,
            ),
          ),
          trailing: certificateTrailing,
          onTap: onCertificateTap,
        );
      } else if (!tabState.isLoading) {
        return ListTile(
          leading: const Icon(MdiIcons.lock),
          title: Text(l10n.browser_certConnectionSecure),
          subtitle: Text(
            l10n.browser_certVerifiedBy(tabState.securityInfoState.issuer),
          ),
          trailing: certificateTrailing,
          onTap: onCertificateTap,
        );
      } else {
        return Skeletonizer(
          child: ListTile(
            leading: const Skeleton.keep(child: Icon(MdiIcons.timerSand)),
            title: Text(BoneMock.title),
            subtitle: Text(BoneMock.subtitle),
          ),
        );
      }
    }, [tabState, certificate]);

    return icon;
  }
}
