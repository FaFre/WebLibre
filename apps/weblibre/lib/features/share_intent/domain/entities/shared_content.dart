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
import 'package:weblibre/features/share_intent/domain/entities/intent_container_mode.dart';
import 'package:weblibre/utils/input_classification.dart';
import 'package:weblibre/utils/uri_input_parser.dart';
import 'package:weblibre/utils/uri_policy.dart';

sealed class SharedContent with FastEquatable {
  final String? contextId;
  final IntentContainerMode containerMode;

  SharedContent({
    this.contextId,
    this.containerMode = IntentContainerMode.useSelected,
  });

  /// A link or text another app sent: it opens only as an http(s) link and is
  /// otherwise text to search for.
  factory SharedContent.parse(
    String content, {
    String? contextId,
    IntentContainerMode containerMode = IntentContainerMode.useSelected,
  }) {
    if (parseSharedIntentUrl(content) case final Uri uri) {
      return SharedUrl(uri, contextId: contextId, containerMode: containerMode);
    } else {
      return SharedText(
        content,
        contextId: contextId,
        containerMode: containerMode,
      );
    }
  }

  /// A file the intent pipeline let through as one to open, a `content:`
  /// address ([SchemePolicy.localFile]). Null for anything else: a file's
  /// address names the user's file, and is never text to search for.
  ///
  /// The address goes to the engine as it was sent ([SharedUrl.verbatimUrl]).
  static SharedUrl? localFile(
    String content, {
    String? contextId,
    IntentContainerMode containerMode = IntentContainerMode.useSelected,
  }) {
    final uri = parseSharedIntentUrl(content, policy: SchemePolicy.localFile);
    if (uri == null) return null;

    return SharedUrl(
      uri,
      verbatimUrl: normalizeInput(content),
      contextId: contextId,
      containerMode: containerMode,
    );
  }

  @override
  List<Object?> get hashParameters => [contextId, containerMode];
}

final class SharedUrl extends SharedContent {
  final Uri url;

  /// [url] as the sending app wrote it, for the engine to load in place of
  /// [url]'s serialisation. Set for a local file only.
  ///
  /// Dart's [Uri] lowercases a host and rewrites escapes. A web server does not
  /// mind, but Android matches a `content:` authority and the grant on its URI
  /// exactly: `com.mi.android.globalFileexplorer.myprovider` lowercased names
  /// no provider at all. Everything on this side still reads [url].
  final String? verbatimUrl;

  SharedUrl(this.url, {this.verbatimUrl, super.contextId, super.containerMode});

  @override
  String toString() => verbatimUrl ?? url.toString();

  @override
  List<Object?> get hashParameters => [
    url,
    verbatimUrl,
    ...super.hashParameters,
  ];
}

final class SharedText extends SharedContent {
  final String text;

  SharedText(this.text, {super.contextId, super.containerMode});

  @override
  String toString() => text;

  @override
  List<Object?> get hashParameters => [text, ...super.hashParameters];
}
