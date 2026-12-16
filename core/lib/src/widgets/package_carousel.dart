import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../api.dart';
import '../theme.dart';

/// Packages as 3D cards that turn as you swipe. The centred card is selected.
class PackageCarousel extends StatefulWidget {
  const PackageCarousel({
    super.key,
    required this.packages,
    required this.selectedId,
    required this.onSelected,
  });

  final List<RoyalPackage> packages;
  final int? selectedId;
  final ValueChanged<int> onSelected;

  @override
  State<PackageCarousel> createState() => _PackageCarouselState();
}

class _PackageCarouselState extends State<PackageCarousel> {
  late final PageController _pc;

  @override
  void initState() {
    super.initState();
    var start = widget.packages.indexWhere((p) => p.id == widget.selectedId);
    if (start < 0) start = widget.packages.indexWhere((p) => p.popular);
    if (start < 0) start = 0;
    _pc = PageController(viewportFraction: 0.66, initialPage: start);
    if (widget.selectedId == null && widget.packages.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => widget.onSelected(widget.packages[start].id));
    }
  }

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 236,
      child: PageView.builder(
        controller: _pc,
        itemCount: widget.packages.length,
        onPageChanged: (i) => widget.onSelected(widget.packages[i].id),
        itemBuilder: (context, i) => AnimatedBuilder(
          animation: _pc,
          builder: (context, child) {
            double page = i.toDouble();
            if (_pc.hasClients && _pc.position.haveDimensions) {
              page = _pc.page ?? page;
            } else {
              page = _pc.initialPage.toDouble();
            }
            final d = (i - page).clamp(-1.5, 1.5).toDouble();
            return Transform(
              alignment: d > 0 ? Alignment.centerLeft : Alignment.centerRight,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.0014)
                ..rotateY(-d * 0.55)
                ..multiply(Matrix4.diagonal3Values(1 - d.abs() * 0.12, 1 - d.abs() * 0.12, 1)),
              child: Opacity(opacity: (1 - d.abs() * 0.35).clamp(0.3, 1.0).toDouble(), child: child),
            );
          },
          child: _PackageCard(
            package: widget.packages[i],
            selected: widget.packages[i].id == widget.selectedId,
            onTap: () {
              _pc.animateToPage(i, duration: const Duration(milliseconds: 380), curve: Curves.easeOutCubic);
              widget.onSelected(widget.packages[i].id);
            },
          ),
        ),
      ),
    );
  }
}

class _PackageCard extends StatelessWidget {
  const _PackageCard({required this.package, required this.selected, required this.onTap});

  final RoyalPackage package;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = package;
    return Semantics(
      button: true,
      selected: selected,
      label: '${p.name}, ${p.speed} Mbps, ${p.priceLabel} per month',
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: selected
                  ? const [Color(0xFF2B3CA8), Color(0xFF1B1F7A)]
                  : const [Color(0xFF17245F), Color(0xFF0E1645)],
            ),
            border: Border.all(
              color: selected ? RoyalColors.gold : Colors.white.withValues(alpha: 0.12),
              width: selected ? 2 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: (selected ? RoyalColors.gold : Colors.black).withValues(alpha: selected ? 0.28 : 0.4),
                blurRadius: selected ? 26 : 18,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      p.name.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: RoyalColors.muted, fontWeight: FontWeight.w800, letterSpacing: 1.4, fontSize: 12),
                    ),
                  ),
                  if (p.popular)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(gradient: RoyalColors.goldGradient, borderRadius: BorderRadius.circular(20)),
                      child: const Text('POPULAR',
                          style: TextStyle(color: RoyalColors.navy, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 0.8)),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  ShaderMask(
                    blendMode: BlendMode.srcIn,
                    shaderCallback: (r) => RoyalColors.goldGradient.createShader(r),
                    child: Text('${p.speed}',
                        style: const TextStyle(fontSize: 46, fontWeight: FontWeight.w900, height: 1, color: Colors.white)),
                  ),
                  const Padding(
                    padding: EdgeInsets.only(left: 6, bottom: 6),
                    child: Text('Mbps', style: TextStyle(color: RoyalColors.ink, fontWeight: FontWeight.w700)),
                  ),
                  const Spacer(),
                  Icon(
                    selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                    color: selected ? RoyalColors.gold : RoyalColors.muted,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text('${p.priceLabel} / month',
                  style: const TextStyle(color: RoyalColors.ink, fontWeight: FontWeight.w700, fontSize: 15)),
              const SizedBox(height: 8),
              for (final f in p.features.take(math.min(3, p.features.length)))
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Row(
                    children: [
                      const Icon(Icons.bolt_rounded, size: 14, color: RoyalColors.gold),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(f,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: RoyalColors.muted, fontSize: 12.5)),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
