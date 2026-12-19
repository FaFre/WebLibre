import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/repositories/site_permissions.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/widgets/sheets/permissions_section.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

class _SitePermissionsRepository extends SitePermissionsRepository {
  @override
  Future<SitePermissions?> build({
    required String origin,
    required bool isPrivate,
    required String? contextId,
  }) async => SitePermissions(
    origin: origin,
    savedAt: 0,
    persistentStorage: SitePermissionStatus.allowed,
  );
}

class _LocalNetworkAnswersRepository extends SitePermissionsRepository {
  @override
  Future<SitePermissions?> build({
    required String origin,
    required bool isPrivate,
    required String? contextId,
  }) async => SitePermissions(
    origin: origin,
    savedAt: 0,
    localDeviceAccess: SitePermissionStatus.allowed,
    localNetworkAccess: SitePermissionStatus.blocked,
  );
}

/// What the native side returns for a container: only the decisions it holds,
/// here a location answer and no autoplay decision.
class _ContainerRepository extends SitePermissionsRepository {
  @override
  Future<SitePermissions?> build({
    required String origin,
    required bool isPrivate,
    required String? contextId,
  }) async => SitePermissions(
    origin: origin,
    savedAt: 0,
    location: SitePermissionStatus.allowed,
  );
}

/// Nothing decided at the first read, as when the page loads; then the prompt
/// the user answered meanwhile.
class _AnsweredMeanwhileRepository extends SitePermissionsRepository {
  static var _reads = 0;

  @override
  Future<SitePermissions?> build({
    required String origin,
    required bool isPrivate,
    required String? contextId,
  }) async => _reads++ == 0
      ? null
      : SitePermissions(
          origin: origin,
          savedAt: 0,
          location: SitePermissionStatus.allowed,
        );
}

void main() {
  // The toolbar badge keeps the provider alive with what it read at page load.
  testWidgets('shows a prompt answered since the page loaded', (tester) async {
    final permissions = sitePermissionsRepositoryProvider(
      origin: 'https://example.com',
      isPrivate: false,
      contextId: null,
    );
    final container = ProviderContainer(
      overrides: [permissions.overrideWith(_AnsweredMeanwhileRepository.new)],
    );
    addTearDown(container.dispose);
    container.listen(permissions, (_, _) {});
    await container.read(permissions.future);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: PermissionsSection(
                origin: 'https://example.com',
                isPrivate: false,
                contextId: null,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Location'), findsOneWidget);
    expect(find.text('Allow'), findsOneWidget);
  });

  // A container can only change decisions it holds: Gecko offers no way to
  // create one there, so the sheet must not offer the others.
  testWidgets('in a container offers only the decisions it holds', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sitePermissionsRepositoryProvider(
            origin: 'https://example.com',
            isPrivate: false,
            contextId: 'container-work',
          ).overrideWith(_ContainerRepository.new),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: PermissionsSection(
                origin: 'https://example.com',
                isPrivate: false,
                contextId: 'container-work',
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Location'), findsOneWidget);
    expect(find.text('Show all'), findsNothing);
    expect(find.text('Autoplay'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  // A remembered answer to a local network prompt could not be seen or
  // revoked on its own.
  testWidgets('shows remembered local network and device answers', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sitePermissionsRepositoryProvider(
            origin: 'https://example.com',
            isPrivate: false,
            contextId: null,
          ).overrideWith(_LocalNetworkAnswersRepository.new),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: PermissionsSection(
                origin: 'https://example.com',
                isPrivate: false,
                contextId: null,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Apps on This Device'), findsOneWidget);
    expect(find.text('Devices on Your Network'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'explains saved site data protection and updates with the locale',
    (tester) async {
      final locale = ValueNotifier(const Locale('en'));
      addTearDown(locale.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sitePermissionsRepositoryProvider(
              origin: 'https://example.com',
              isPrivate: false,
              contextId: null,
            ).overrideWith(_SitePermissionsRepository.new),
          ],
          child: ValueListenableBuilder<Locale>(
            valueListenable: locale,
            builder: (context, locale, child) => MaterialApp(
              locale: locale,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const Scaffold(
                body: SingleChildScrollView(
                  child: PermissionsSection(
                    origin: 'https://example.com',
                    isPrivate: false,
                    contextId: null,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Protect Saved Site Data'), findsOneWidget);
      expect(
        find.text("Keep this site's data even when storage space is low."),
        findsOneWidget,
      );

      locale.value = const Locale('de');
      await tester.pumpAndSettle();

      expect(find.text('Protect Saved Site Data'), findsNothing);
      expect(find.text('Gespeicherte Website-Daten schützen'), findsOneWidget);
      expect(
        find.text(
          'Website-Daten auch bei wenig freiem Speicherplatz behalten.',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
