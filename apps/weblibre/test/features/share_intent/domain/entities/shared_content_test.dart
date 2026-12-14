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
import 'package:weblibre/features/share_intent/domain/entities/shared_content.dart';

void main() {
  group('SharedContent.parse', () {
    test('returns SharedUrl for explicit https uri', () {
      final parsed = SharedContent.parse('https://weblibre.eu/path');

      expect(parsed, isA<SharedUrl>());
      expect((parsed as SharedUrl).url.host, 'weblibre.eu');
    });

    test('returns SharedText for explicit non-http scheme', () {
      final parsed = SharedContent.parse('moz-extension://abc/index.html');

      expect(parsed, isA<SharedText>());
    });

    test('returns SharedText for plain sentence', () {
      final parsed = SharedContent.parse('WebLibre README.md');

      expect(parsed, isA<SharedText>());
    });

    test('a content or file address shared as text stays text', () {
      expect(
        SharedContent.parse(
          'content://com.android.providers.downloads.documents/document/1',
        ),
        isA<SharedText>(),
      );
      expect(
        SharedContent.parse('file:///sdcard/Download/a.pdf'),
        isA<SharedText>(),
      );
    });
  });

  group('SharedContent.localFile', () {
    test('opens a content address', () {
      const content =
          'content://com.android.providers.downloads.documents/document/msf%3A1234';

      expect(SharedContent.localFile(content)?.url, Uri.parse(content));
    });

    test('keeps the address as it was sent, for the engine', () {
      // Uri lowercases the authority, which Android matches exactly.
      const sent =
          'content://com.mi.android.globalFileexplorer.myprovider/'
          'external_files/Download/Report.pdf';

      final shared = SharedContent.localFile(sent)!;

      expect(shared.url.toString(), isNot(sent));
      expect(shared.verbatimUrl, sent);
    });

    test('is nothing rather than text for anything else', () {
      // A file's address is never searched for.
      for (final content in [
        // The engine refuses file: loads.
        'file:///data/user/0/eu.weblibre/cache/x/data',
        'https://weblibre.eu',
        'moz-extension://abc/x.pdf',
        'content://',
        'not an address',
      ]) {
        expect(SharedContent.localFile(content), isNull, reason: content);
      }
    });
  });
}
