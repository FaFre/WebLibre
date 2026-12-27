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
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Brings [sliver] into view when its content changes, in a scroll view that
/// runs from the bottom up.
///
/// Such a view keeps its place measured from the bottom, so rows added to a
/// section push the section's top away, header included. For a section that is
/// read from its top this lands on that top instead: as far down the page as
/// shows the whole section, or with the top at the viewport's top edge when the
/// section is taller than the viewport.
///
/// It lands when [landing] changes, and on the first layout if [landOnOpen]. It
/// then stays there until the page is scrolled, because the content may still
/// be loading and the keyboard may still be sliding in. Both the landing and
/// the holding happen during layout, so no frame shows the page elsewhere.
class SliverLandOnTop extends SingleChildRenderObjectWidget {
  /// What the user opened: lands again whenever this changes.
  final Object landing;

  /// Read once, when the section appears.
  final bool landOnOpen;

  const SliverLandOnTop({
    super.key,
    required this.landing,
    required this.landOnOpen,
    required Widget sliver,
  }) : super(child: sliver);

  @override
  RenderSliverLandOnTop createRenderObject(BuildContext context) =>
      RenderSliverLandOnTop(
        position: Scrollable.of(context).position,
        landing: landing,
        landOnOpen: landOnOpen,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderSliverLandOnTop renderObject,
  ) {
    renderObject
      ..position = Scrollable.of(context).position
      ..landing = landing;
  }
}

class RenderSliverLandOnTop extends RenderProxySliver {
  RenderSliverLandOnTop({
    required ScrollPosition position,
    required Object landing,
    required bool landOnOpen,
  }) : _position = position,
       _landing = landing,
       _holding = landOnOpen;

  ScrollPosition get position => _position;
  ScrollPosition _position;
  set position(ScrollPosition value) {
    if (identical(_position, value)) return;
    if (attached) {
      _position.removeListener(_release);
      value.addListener(_release);
    }
    _position = value;
  }

  Object get landing => _landing;
  Object _landing;
  set landing(Object value) {
    if (_landing == value) return;
    _landing = value;
    _holding = true;
    markNeedsLayout();
  }

  bool _holding;

  /// The position notifies of scrolls only, by whatever means, and not of the
  /// corrections made here.
  void _release() => _holding = false;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _position.addListener(_release);
  }

  @override
  void detach() {
    _position.removeListener(_release);
    super.detach();
  }

  @override
  void performLayout() {
    super.performLayout();
    if (!_holding || geometry!.scrollOffsetCorrection != null) return;

    // How far the page is scrolled past the section's bottom edge, which is
    // its leading one here. At `top` the section's top edge meets the
    // viewport's; it is negative when the section is the shorter of the two.
    final offset = _position.pixels - constraints.precedingScrollExtent;
    final top = geometry!.scrollExtent - constraints.viewportMainAxisExtent;
    final correction = clampDouble(offset, top, math.max(top, 0)) - offset;

    // The viewport lays out again after a correction. A lazy list only knows
    // its exact extent once its last row is laid out, so a long one takes a
    // second correction to settle.
    if (correction.abs() > precisionErrorTolerance) {
      geometry = SliverGeometry(scrollOffsetCorrection: correction);
    }
  }
}
