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

class ReceivedIntentParameter with FastEquatable {
  final String? content;
  final String? tool;
  final String? contextId;
  final IntentContainerMode containerMode;

  /// Whether [content] is a file another app handed over as one, which the
  /// sharing pipeline let through to open, rather than a link or text it sent.
  /// Only then may it be a `content:` address (`SchemePolicy.localFile`), and
  /// it is then never text to search for.
  final bool isLocalFile;

  ReceivedIntentParameter(
    this.content,
    this.tool, {
    this.contextId,
    this.containerMode = IntentContainerMode.useSelected,
    this.isLocalFile = false,
  });

  @override
  List<Object?> get hashParameters => [
    content,
    tool,
    contextId,
    containerMode,
    isLocalFile,
  ];
}
