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

import 'package:flutter_test/flutter_test.dart';
import 'package:simple_intent_receiver/simple_intent_receiver.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/providers/intent.dart';
import 'package:weblibre/features/share_intent/domain/entities/shared_content.dart';
import 'package:weblibre/features/share_intent/domain/services/sharing_intent.dart';

const _view = 'android.intent.action.VIEW';
const _send = 'android.intent.action.SEND';
const _stream = 'android.intent.extra.STREAM';
const _text = 'android.intent.extra.TEXT';

/// A file in the downloads provider: no extension, as most `content:` URIs.
const _download =
    'content://com.android.providers.downloads.documents/document/msf%3A1234';

Intent _intent({
  required String action,
  String? data,
  String? mimeType,
  Map<String, Object?> extra = const {},
}) => Intent(
  action: action,
  data: data,
  mimeType: mimeType,
  categories: const [],
  extra: extra,
);

/// What the browser opens for [intent]: the sharing pipeline once the
/// gatekeeper let it through, then the engine-bound stream's parsing.
SharedContent? _opens(Intent intent) {
  final parameter = receivedIntentParameterOf(intent);
  return parameter == null ? null : sharedContentOf(parameter);
}

/// The address the engine is asked to load for [content].
String? _loaded(SharedContent? content) => switch (content) {
  SharedUrl(:final verbatimUrl, :final url) => verbatimUrl ?? url.toString(),
  _ => null,
};

void main() {
  group('a file another app hands over to view', () {
    test('opens by the very URI it was granted', () {
      // An extension added to name a copy changed the URI the provider was
      // asked for, and only an exact `application/pdf` recovered from that.
      final opened = _opens(
        _intent(action: _view, data: _download, mimeType: 'application/pdf'),
      );

      expect(opened, isA<SharedUrl>());
      expect(_loaded(opened), _download);
    });

    test('opens whatever type the sender declares: the engine reads only a '
        'PDF, from its bytes', () {
      for (final mimeType in [null, 'application/octet-stream']) {
        expect(
          _loaded(
            _opens(_intent(action: _view, data: _download, mimeType: mimeType)),
          ),
          _download,
          reason: '$mimeType',
        );
      }
    });

    test('keeps the case of its provider authority', () {
      // Uri lowercases the authority; Android matches it exactly.
      const sent =
          'content://com.mi.android.globalFileexplorer.myprovider/'
          'external_files/Download/Report.pdf';

      expect(
        _loaded(
          _opens(
            _intent(action: _view, data: sent, mimeType: 'application/pdf'),
          ),
        ),
        sent,
      );
    });

    test('a PDF shared as a stream opens too', () {
      final opened = _opens(
        _intent(
          action: _send,
          mimeType: 'application/pdf',
          extra: {_stream: _download},
        ),
      );

      expect(_loaded(opened), _download);
    });

    test('a web link still opens as parsed', () {
      final opened = _opens(
        _intent(action: _view, data: 'https://weblibre.eu/a'),
      );

      expect((opened! as SharedUrl).url, Uri.parse('https://weblibre.eu/a'));
      expect((opened as SharedUrl).verbatimUrl, isNull);
    });
  });

  group('text another app sends stays text', () {
    // Only a VIEW intent's data and a stream carry a grant to a file. Text
    // that reads like one names whatever this app can reach, on the sender's
    // say-so.
    const sent = 'content://com.example.provider/report.pdf';

    test('shared text', () {
      final opened = _opens(
        _intent(action: _send, mimeType: 'text/plain', extra: {_text: sent}),
      );

      expect(opened, isA<SharedText>());
      expect((opened! as SharedText).text, sent);
    });

    test('selected text and a web search', () {
      expect(
        _opens(
          _intent(
            action: 'android.intent.action.PROCESS_TEXT',
            extra: {'android.intent.extra.PROCESS_TEXT': sent},
          ),
        ),
        isA<SharedText>(),
      );
      expect(
        _opens(
          _intent(
            action: 'android.intent.action.WEB_SEARCH',
            extra: {'query': sent},
          ),
        ),
        isA<SharedText>(),
      );
    });
  });

  group('a file the browser does not open is dropped, never searched for', () {
    test('a file: path, which the engine refuses to load', () {
      // Searching sent the path to the search engine; opening it gave a tab
      // whose load Android Components aborts.
      for (final data in [
        'file:///storage/emulated/0/Download/Report.pdf',
        'file:///data/user/0/eu.weblibre.gecko/cache/brokered_launches/a/data',
        // Threw out of the stream handler on its way to a file path.
        'file:///storage/emulated/0/Download/Report.pdf#page=2',
        'file:///storage/emulated/0/Download/Report.pdf?x=1',
      ]) {
        expect(
          _opens(
            _intent(action: _view, data: data, mimeType: 'application/pdf'),
          ),
          isNull,
          reason: data,
        );
      }
    });

    test('a content: address that is not one', () {
      expect(_opens(_intent(action: _view, data: 'content://')), isNull);
    });

    test('a stream of another type', () {
      final intent = _intent(
        action: _send,
        mimeType: 'text/plain',
        extra: {_stream: _download},
      );

      expect(_opens(intent), isNull);
      expect(isOpenableLaunch(intent), isFalse);
    });

    test('the link shared alongside such a stream opens', () {
      final opened = _opens(
        _intent(
          action: _send,
          mimeType: 'text/plain',
          extra: {_stream: _download, _text: 'https://weblibre.eu/shared'},
        ),
      );

      expect(
        (opened! as SharedUrl).url,
        Uri.parse('https://weblibre.eu/shared'),
      );
    });
  });
}
