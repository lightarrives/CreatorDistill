import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../config/client_assets.dart';
import 'creator_roundtable_seat_layer.dart';

/// The room and the table are independent layers. Seat IDs stay stable when
/// the layout compacts, so existing portraits never depend on display order.
class StudioScene extends StatelessWidget {
  const StudioScene({super.key, required this.portraits, required this.badges});
  final Map<int, Future<File?>?> portraits;
  final Map<int, Widget> badges;

  Widget _layer(String name) => IgnorePointer(
          child: Image.asset(
        ClientAssets.path('assets/images/studio_$name.png'),
        fit: BoxFit.fill,
        excludeFromSemantics: true,
        filterQuality: FilterQuality.medium,
      ));

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final slots = portraits.keys.toList()..sort();
        final count = slots.length;
        final wide = count >= 6, small = count <= 3;
        // Keep the silhouettes, desk and shadows on one 1280 x 860 plane.
        final scale = math.min(box.maxWidth / 1280, (box.maxHeight - 65) / 720);
        final width = 1280 * scale, height = 860 * scale;
        final x0 = (box.maxWidth - width) / 2;
        final y0 = (box.maxHeight - height) / 2 - 30 * scale;
        final seats = <({int slot, double x, double y, double h})>[];
        for (final (i, slot) in slots.indexed) {
          final k = count == 1 ? 0.0 : i * 2 / (count - 1) - 1;
          final d = k.abs();
          final x = wide
              ? 0.5 + .404 * k * (1 + .24 * (1 - d * d))
              : .5 + k * (small ? 0.309 : .373);
          final h = wide
              ? (.309 + (8 - count) * .026) * (1 + .29 * d * d)
              : (small ? 0.535 : .482) * (1 + .082 * d * d);
          final y = wide
              ? 0.406 - h * .58 + .305 * math.pow(d, 3.1)
              : .487 - h * .586 + .119 * math.pow(d, 3);
          seats.add((
            slot: slot,
            x: x0 + x * width,
            y: y0 + y * height,
            h: h * height
          ));
        }
        seats.sort((a, b) => a.y.compareTo(b.y));
        final badgeWidth = math.min(132.0, width / (count + 1) * .95);
        return Stack(
            key: const ValueKey('roundtable-scene'),
            fit: StackFit.expand,
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned(
                  top: -box.maxHeight * 66 / 794,
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: _layer('room')),
              for (final shadow in [true, false])
                for (final p in seats)
                  Positioned(
                      key: ValueKey('person-${p.slot}-$shadow'),
                      left: p.x - p.h * .325,
                      top: p.y,
                      width: p.h * .65,
                      height: p.h,
                      child: CreatorRoundtableSeatLayer(
                          slot: p.slot,
                          portrait: portraits[p.slot],
                          shadowOnly: shadow)),
              Positioned(
                  left: x0,
                  top: y0,
                  width: width,
                  height: height,
                  child: _layer(wide
                      ? 'desk8'
                      : small
                          ? 'desk3'
                          : 'desk5')),
              for (final p in seats)
                if (badges[p.slot] != null)
                  Positioned(
                      left: p.x - badgeWidth / 2,
                      top: math.max(0, p.y - 43 * scale),
                      width: badgeWidth,
                      height: 36 * scale,
                      child: Center(
                          child: FittedBox(
                              fit: BoxFit.scaleDown, child: badges[p.slot]))),
            ]);
      });
}
