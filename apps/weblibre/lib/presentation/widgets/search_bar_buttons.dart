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
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/domain/entities/search_bar_button.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/presentation/widgets/qr_scanner_button.dart';
import 'package:weblibre/presentation/widgets/speech_to_text_button.dart';

/// The buttons at the end of a search bar: the ones the user kept, in their
/// order (`GeneralSettings.searchBarButtons`).
class SearchBarButtons extends ConsumerWidget {
  const SearchBarButtons({
    super.key,
    required this.onText,
    this.offered = SearchBarButton.values,
    this.compact = false,
  }) : isPreview = false;

  /// As the Toolbar & Layout preview draws them: the displayed settings'
  /// buttons, which do nothing. In Try the preview's widgets take taps, and
  /// one here must not ask for the camera.
  const SearchBarButtons.preview({super.key})
    : onText = null,
      offered = SearchBarButton.values,
      compact = true,
      isPreview = true;

  /// Receives what was scanned or said. Not called once the bar is gone.
  final ValueChanged<String>? onText;

  /// The buttons that make sense in this bar. The user's choice applies on
  /// top.
  final List<SearchBarButton> offered;

  /// For a bar lower than a button's 48px tap target, which the buttons would
  /// otherwise force taller.
  final bool compact;

  final bool isPreview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final shown = ref
        .watch(
          generalSettingsShownBy(isPreview: isPreview).select(
            (settings) => EquatableValue([
              for (final entry in settings.searchBarButtons)
                if (entry.visible) entry.button,
            ]),
          ),
        )
        .value;

    void submit(String text) {
      if (context.mounted) onText?.call(text);
    }

    Widget buttonFor(SearchBarButton button) => switch (button) {
      _ when isPreview => IconButton(
        onPressed: () {},
        icon: Icon(button.action.icon),
      ),
      SearchBarButton.scanQrCode => QrScannerButton(
        onScanResult: (scanResult) {
          if (scanResult?.code case final code?) submit(code);
        },
      ),
      SearchBarButton.voiceSearch => SpeechToTextButton(onTextReceived: submit),
    };

    final row = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: compact ? 4 : 0,
      children: [
        for (final button in shown)
          if (offered.contains(button)) buttonFor(button),
      ],
    );
    if (!compact) return row;

    return IconButtonTheme(
      data: IconButtonThemeData(
        style: IconButton.styleFrom(
          padding: EdgeInsets.zero,
          minimumSize: const Size.square(32),
          iconSize: 18,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          foregroundColor: colorScheme.onSurfaceVariant,
        ),
      ),
      child: row,
    );
  }
}
