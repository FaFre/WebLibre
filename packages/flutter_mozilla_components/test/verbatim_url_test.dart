import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:flutter_mozilla_components/src/pigeons/gecko.g.dart'
    show GeckoBrowserApi, GeckoTabsApi;
import 'package:flutter_test/flutter_test.dart';

/// Records the `url` each [method] call carries to native.
class _Recording implements GeckoTabsApi, GeckoBrowserApi {
  _Recording(this.method);

  final Symbol method;
  final urls = <String>[];

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName != method) return super.noSuchMethod(invocation);

    urls.add(invocation.namedArguments[#url]! as String);
    return Future.value('tab');
  }
}

void main() {
  // Uri lowercases the authority, which Android matches exactly: a content
  // URI another app granted only opens as it was sent.
  const sent =
      'content://com.mi.android.globalFileexplorer.myprovider/'
      'external_files/Download/Report.pdf';

  test('a new tab loads the verbatim address, not its parsed form', () async {
    final api = _Recording(#addTab);
    final service = GeckoTabService(api: api);

    await service.addTab(url: Uri.parse(sent), verbatimUrl: sent);
    await service.addTab(url: Uri.parse('https://weblibre.eu/a'));

    expect(Uri.parse(sent).toString(), isNot(sent));
    expect(api.urls, [sent, 'https://weblibre.eu/a']);
  });

  test('a custom tab loads the verbatim address too', () async {
    final api = _Recording(#openInCustomTab);
    final service = GeckoBrowserService(api: api);

    await service.openInCustomTab(
      url: Uri.parse(sent),
      verbatimUrl: sent,
      private: false,
      containerIds: const [],
      excludeFromHistory: false,
      exclusionOrder: null,
    );

    expect(api.urls, [sent]);
  });
}
