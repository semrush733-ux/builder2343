import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../theme.dart';
import '../widgets/glass_card.dart';
import '../widgets/royal_background.dart';
import '../widgets/royal_button.dart';
import 'json.dart';
import 'ricons.dart';

/* -------------------------------------------------------------------------- */
/* Page scaffolding                                                            */
/* -------------------------------------------------------------------------- */

/// A page on the royal backdrop with a transparent app bar.
class RoyalPage extends StatelessWidget {
  const RoyalPage({
    super.key,
    required this.title,
    required this.body,
    this.actions,
    this.floating,
    this.bottom,
  });

  final String title;
  final Widget body;
  final List<Widget>? actions;
  final Widget? floating;
  final Widget? bottom;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        systemOverlayStyle: SystemUiOverlayStyle.light,
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20)),
        actions: actions,
      ),
      floatingActionButton: floating,
      bottomNavigationBar: bottom,
      body: RoyalBackground(
        showFloor: false,
        child: SafeArea(bottom: false, child: body),
      ),
    );
  }
}

/// Bottom navigation in the royal style.
class RoyalNavBar extends StatelessWidget {
  const RoyalNavBar({super.key, required this.index, required this.onTap, required this.items});

  final int index;
  final ValueChanged<int> onTap;
  final List<(String, String, int)> items; // icon, label, badge count

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: RoyalColors.night,
        border: Border(top: BorderSide(color: RoyalColors.gold.withValues(alpha: 0.18))),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.5), blurRadius: 20, offset: const Offset(0, -6))],
      ),
      child: NavigationBar(
        backgroundColor: Colors.transparent,
        indicatorColor: RoyalColors.gold,
        height: 68,
        selectedIndex: index,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        onDestinationSelected: onTap,
        destinations: [
          for (final it in items)
            NavigationDestination(
              icon: Badge(
                isLabelVisible: it.$3 > 0,
                label: Text('${it.$3}'),
                child: RIcon(it.$1, color: RoyalColors.muted),
              ),
              selectedIcon: Badge(
                isLabelVisible: it.$3 > 0,
                label: Text('${it.$3}'),
                child: RIcon(it.$1, color: RoyalColors.navy),
              ),
              label: it.$2,
            ),
        ],
      ),
    );
  }
}

/* -------------------------------------------------------------------------- */
/* Loading data                                                                */
/* -------------------------------------------------------------------------- */

/// Loads data from the website and shows it, with pull-to-refresh and retry.
class Loader extends StatefulWidget {
  const Loader({super.key, required this.load, required this.builder, this.cacheKey});

  final Future<Json> Function() load;

  /// Keep the last answer on the phone and show it at once next time.
  final String? cacheKey;

  /// Builds the content. Call [reload] after a change.
  final Widget Function(BuildContext context, Json data, Future<void> Function() reload) builder;

  @override
  State<Loader> createState() => LoaderState();
}

class LoaderState extends State<Loader> {
  Json? _data;
  String? _error;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _fromCache();
    reload();
  }

  String get _cacheName => 'rn_cache_${widget.cacheKey}';

  Future<void> _fromCache() async {
    if (widget.cacheKey == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheName);
      if (raw != null && _data == null && mounted) {
        setState(() => _data = Map<String, dynamic>.from(jsonDecode(raw) as Map));
      }
    } catch (_) {}
  }

  Future<void> reload() async {
    if (mounted) setState(() => _busy = true);
    try {
      final d = await widget.load();
      if (mounted) {
        setState(() {
          _data = d;
          _error = null;
        });
      }
      if (widget.cacheKey != null) {
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(_cacheName, jsonEncode(d));
        } catch (_) {}
      }
    } on RoyalApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'Something went wrong. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_data == null) {
      if (_error != null) return ErrorRetry(message: _error!, onRetry: reload);
      return const Center(child: CircularProgressIndicator());
    }
    return Stack(
      children: [
        RefreshIndicator(
          color: RoyalColors.navy,
          backgroundColor: RoyalColors.gold,
          onRefresh: reload,
          child: widget.builder(context, _data!, reload),
        ),
        if (_busy)
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: LinearProgressIndicator(minHeight: 2, backgroundColor: Colors.transparent),
          ),
      ],
    );
  }
}

/// Scrolling column with page padding (works with pull-to-refresh).
class PageList extends StatelessWidget {
  const PageList({super.key, required this.children, this.padding = const EdgeInsets.fromLTRB(16, 8, 16, 110)});

  final List<Widget> children;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: padding,
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
          ),
        ),
      ],
    );
  }
}

class ErrorRetry extends StatelessWidget {
  const ErrorRetry({super.key, required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const RIcon(RI.wifiOff, color: RoyalColors.gold, size: 52),
            const SizedBox(height: 14),
            Text(message, textAlign: TextAlign.center, style: const TextStyle(color: RoyalColors.ink, height: 1.4)),
            const SizedBox(height: 18),
            SizedBox(width: 210, child: RoyalButton(label: 'Try again', icon: RI.refresh, onPressed: onRetry)),
          ],
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.text});

  final String icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
      child: Column(
        children: [
          RIcon(icon, size: 46, color: RoyalColors.muted.withValues(alpha: 0.7)),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center, style: const TextStyle(color: RoyalColors.muted)),
        ],
      ),
    );
  }
}

/* -------------------------------------------------------------------------- */
/* Content pieces                                                              */
/* -------------------------------------------------------------------------- */

/// Glass card with an optional heading row.
class Section extends StatelessWidget {
  const Section({super.key, this.title, this.icon, this.trailing, required this.child, this.padding});

  final String? title;
  final String? icon;
  final Widget? trailing;
  final Widget child;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: GlassCard(
        padding: padding ?? const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null) ...[
              Row(
                children: [
                  if (icon != null) ...[RIcon(icon!, color: RoyalColors.gold, size: 20), const SizedBox(width: 8)],
                  Expanded(
                    child: Text(title!,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16.5)),
                  ),
                  if (trailing != null) trailing!,
                ],
              ),
              const SizedBox(height: 12),
            ],
            child,
          ],
        ),
      ),
    );
  }
}

/// Coloured status label.
class StatusPill extends StatelessWidget {
  const StatusPill(this.status, this.label, {super.key});

  final String status;
  final String label;

  static Color colorOf(String status) {
    switch (status) {
      case 'active':
      case 'paid':
      case 'approved':
      case 'clear':
        return RoyalColors.success;
      case 'pending':
      case 'due':
      case 'unpaid':
        return RoyalColors.gold;
      case 'review':
        return const Color(0xFFA78BFA);
      case 'credit':
        return RoyalColors.teal;
      case 'suspended':
        return const Color(0xFFFB923C);
      case 'overdue':
      case 'rejected':
        return RoyalColors.danger;
      default:
        return RoyalColors.muted;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = colorOf(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: c.withValues(alpha: 0.55)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 7, height: 7, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: 12)),
        ],
      ),
    );
  }
}

/// "Label ........ value" line, optionally copyable.
class InfoRow extends StatelessWidget {
  const InfoRow(this.label, this.value, {super.key, this.copy = false, this.strong = false});

  final String label;
  final String value;
  final bool copy;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    if (value.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 4, child: Text(label, style: const TextStyle(color: RoyalColors.muted, fontSize: 14))),
          Expanded(
            flex: 6,
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                color: strong ? Colors.white : RoyalColors.ink,
                fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
                fontSize: 14.5,
              ),
            ),
          ),
          if (copy)
            InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () {
                Clipboard.setData(ClipboardData(text: value));
                toast(context, 'Copied');
              },
              child: const Padding(
                padding: EdgeInsets.only(left: 8, top: 1),
                child: RIcon(RI.copy, size: 17, color: RoyalColors.gold),
              ),
            ),
        ],
      ),
    );
  }
}

/// 3D number tile for dashboards.
class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.sub = '',
    this.color = RoyalColors.gold,
    this.onTap,
  });

  final String label;
  final String value;
  final String sub;
  final String icon;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Ink(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF1C2C72), Color(0xFF0E1645)],
            ),
            border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
            boxShadow: [
              BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 16, offset: const Offset(0, 10)),
              BoxShadow(color: color.withValues(alpha: 0.12), blurRadius: 18, spreadRadius: -4),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconDisc(icon, color: color, size: 38),
              const SizedBox(height: 10),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(value, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 22)),
              ),
              const SizedBox(height: 2),
              Text(label, maxLines: 2, style: const TextStyle(color: RoyalColors.muted, fontSize: 12.5, fontWeight: FontWeight.w600)),
              if (sub.isNotEmpty)
                Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Two-column grid of tiles.
class TileGrid extends StatelessWidget {
  const TileGrid({super.key, required this.children, this.ratio = 1.25});

  final List<Widget> children;
  final double ratio;

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      crossAxisCount: MediaQuery.of(context).size.width > 600 ? 3 : 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: ratio,
      children: children,
    );
  }
}

/// A tappable row in a list (invoice, connection, payment...).
class RoyalTile extends StatelessWidget {
  const RoyalTile({
    super.key,
    required this.title,
    this.subtitle = '',
    this.leading,
    this.trailing,
    this.onTap,
  });

  final String title;
  final String subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Ink(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              color: Colors.white.withValues(alpha: 0.06),
              border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
            ),
            child: Row(
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: 12)],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15)),
                      if (subtitle.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(subtitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: RoyalColors.muted, fontSize: 13)),
                      ],
                    ],
                  ),
                ),
                if (trailing != null) ...[const SizedBox(width: 8), trailing!],
                if (onTap != null) const RIcon(RI.chevronRight, color: RoyalColors.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// App-style icon: a solid colour squircle with a soft 3D shine and a crisp glyph.
class IconDisc extends StatelessWidget {
  const IconDisc(this.icon, {super.key, this.color = RoyalColors.gold, this.size = 40});

  final String icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final hsl = HSLColor.fromColor(color);
    final top = hsl.withLightness((hsl.lightness + 0.12).clamp(0.0, 1.0).toDouble()).toColor();
    final bottom = hsl.withLightness((hsl.lightness - 0.16).clamp(0.0, 1.0).toDouble()).toColor();
    final glyph = color.computeLuminance() > 0.45 ? RoyalColors.navy : Colors.white;
    final r = size * 0.3;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(r),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [top, bottom]),
        boxShadow: [
          BoxShadow(color: bottom.withValues(alpha: 0.55), blurRadius: size * 0.3, offset: Offset(0, size * 0.12)),
        ],
      ),
      child: Stack(
        children: [
          // Glossy top highlight.
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: size * 0.5,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.vertical(top: Radius.circular(r)),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.white.withValues(alpha: 0.28), Colors.white.withValues(alpha: 0.0)],
                ),
              ),
            ),
          ),
          Center(child: RIcon(icon, color: glyph, size: size * 0.52)),
        ],
      ),
    );
  }
}

/// A row in a grouped menu: coloured icon tile, title, subtitle, chevron.
class MenuRow extends StatelessWidget {
  const MenuRow({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    this.subtitle = '',
    this.onTap,
    this.badge = 0,
    this.last = false,
  });

  final String icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final int badge;
  final bool last;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        decoration: BoxDecoration(
          border: last ? null : Border(bottom: BorderSide(color: Colors.white.withValues(alpha: 0.07))),
        ),
        child: Row(
          children: [
            IconDisc(icon, color: color, size: 42),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15.5)),
                  if (subtitle.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(subtitle, style: const TextStyle(color: RoyalColors.muted, fontSize: 12.5)),
                    ),
                ],
              ),
            ),
            if (badge > 0)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                margin: const EdgeInsets.only(right: 6),
                decoration: BoxDecoration(color: RoyalColors.danger, borderRadius: BorderRadius.circular(20)),
                child: Text('$badge', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
              ),
            const RIcon(RI.chevronRight, color: RoyalColors.muted, size: 20),
          ],
        ),
      ),
    );
  }
}

/// Row of choice chips (filters).
class FilterChips extends StatelessWidget {
  const FilterChips({super.key, required this.options, required this.value, required this.onChanged});

  final List<(String, String)> options; // value, label
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          for (final o in options)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(o.$2),
                selected: value == o.$1,
                onSelected: (_) => onChanged(o.$1),
                showCheckmark: false,
                selectedColor: RoyalColors.gold,
                backgroundColor: Colors.white.withValues(alpha: 0.06),
                side: BorderSide(color: value == o.$1 ? RoyalColors.gold : Colors.white.withValues(alpha: 0.14)),
                labelStyle: TextStyle(
                  color: value == o.$1 ? RoyalColors.navy : RoyalColors.ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Small text button with an icon, used in rows of quick actions.
class QuickAction extends StatelessWidget {
  const QuickAction({super.key, required this.icon, required this.label, required this.onTap, this.color = RoyalColors.gold});

  final String icon;
  final String label;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Ink(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            color: Colors.white.withValues(alpha: 0.06),
            border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconDisc(icon, color: color, size: 40),
              const SizedBox(height: 8),
              Text(label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  style: const TextStyle(color: RoyalColors.ink, fontSize: 12, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bars for the last months: money collected (gold) and billed (blue).
class TrendChart extends StatelessWidget {
  const TrendChart({super.key, required this.points});

  final List<Json> points; // label, collected, billed

  @override
  Widget build(BuildContext context) {
    var max = 1;
    for (final p in points) {
      if (p.n('collected') > max) max = p.n('collected');
      if (p.n('billed') > max) max = p.n('billed');
    }
    return Column(
      children: [
        SizedBox(
          height: 150,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final p in points)
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          _bar(p.n('billed') / max, RoyalColors.blue),
                          const SizedBox(width: 3),
                          _bar(p.n('collected') / max, RoyalColors.gold),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(p.s('label'), style: const TextStyle(color: RoyalColors.muted, fontSize: 11.5)),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _Legend(RoyalColors.gold, 'Collected'),
            SizedBox(width: 18),
            _Legend(RoyalColors.blue, 'Billed'),
          ],
        ),
      ],
    );
  }

  Widget _bar(double f, Color c) => Container(
        width: 11,
        height: 4 + 116 * f.clamp(0.0, 1.0).toDouble(),
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(5)),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color.lerp(c, Colors.white, 0.35)!, c],
          ),
          boxShadow: [BoxShadow(color: c.withValues(alpha: 0.35), blurRadius: 8)],
        ),
      );
}

class _Legend extends StatelessWidget {
  const _Legend(this.color, this.label);

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(color: RoyalColors.muted, fontSize: 12)),
      ],
    );
  }
}

/* -------------------------------------------------------------------------- */
/* Form pieces                                                                 */
/* -------------------------------------------------------------------------- */

/// A field that opens a list to choose from.
class RoyalPicker extends StatelessWidget {
  const RoyalPicker({
    super.key,
    required this.label,
    required this.icon,
    required this.options,
    required this.value,
    required this.onChanged,
    this.error,
  });

  final String label;
  final String icon;
  final List<(String, String)> options; // value, label
  final String? value;
  final ValueChanged<String> onChanged;
  final String? error;

  Future<void> _open(BuildContext context) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: RoyalColors.navy,
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.65),
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(label, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Colors.white)),
              ),
              for (final o in options)
                ListTile(
                  leading: RIcon(o.$1 == value ? RI.checkCircle : RI.circle,
                      color: o.$1 == value ? RoyalColors.gold : RoyalColors.muted),
                  title: Text(o.$2, style: const TextStyle(color: RoyalColors.ink)),
                  onTap: () => Navigator.of(ctx).pop(o.$1),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    String shown = '';
    for (final o in options) {
      if (o.$1 == value) shown = o.$2;
    }
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => _open(context),
      child: InputDecorator(
        isEmpty: shown.isEmpty,
        decoration: royalInputDecoration(label, icon, error: error)
            .copyWith(suffixIcon: const RIcon(RI.expandMore, color: RoyalColors.muted)),
        child: Text(shown, style: const TextStyle(color: RoyalColors.ink, fontSize: 16)),
      ),
    );
  }
}

/// Date field (value as yyyy-mm-dd).
class RoyalDateField extends StatelessWidget {
  const RoyalDateField({super.key, required this.label, required this.value, required this.onChanged, this.error});

  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  final String? error;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () async {
        final now = DateTime.now();
        final initial = DateTime.tryParse(value) ?? now;
        final d = await showDatePicker(
          context: context,
          initialDate: initial,
          firstDate: DateTime(now.year - 10),
          lastDate: DateTime(now.year + 2),
        );
        if (d != null) onChanged(ymd(d));
      },
      child: InputDecorator(
        isEmpty: value.isEmpty,
        decoration: royalInputDecoration(label, RI.event, error: error),
        child: Text(value.isEmpty ? '' : niceDate(value), style: const TextStyle(color: RoyalColors.ink, fontSize: 16)),
      ),
    );
  }
}

/// On/off row.
class RoyalSwitch extends StatelessWidget {
  const RoyalSwitch({super.key, required this.label, required this.value, required this.onChanged, this.help});

  final String label;
  final String? help;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      value: value,
      onChanged: onChanged,
      activeThumbColor: RoyalColors.navy,
      activeTrackColor: RoyalColors.gold,
      title: Text(label, style: const TextStyle(color: RoyalColors.ink, fontWeight: FontWeight.w600)),
      subtitle: help == null ? null : Text(help!, style: const TextStyle(color: RoyalColors.muted, fontSize: 12.5)),
    );
  }
}

/// Decoration matching RoyalField.
InputDecoration royalInputDecoration(String label, String icon, {String? error}) {
  OutlineInputBorder border(Color c, [double w = 1]) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: c, width: w));
  return InputDecoration(
    labelText: label,
    errorText: error,
    errorMaxLines: 3,
    filled: true,
    fillColor: RoyalColors.night.withValues(alpha: 0.55),
    labelStyle: const TextStyle(color: RoyalColors.muted),
    floatingLabelStyle: const TextStyle(color: RoyalColors.gold, fontWeight: FontWeight.w600),
    errorStyle: const TextStyle(color: RoyalColors.danger),
    prefixIcon: RIcon(icon, color: RoyalColors.gold),
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    enabledBorder: border(Colors.white.withValues(alpha: 0.12)),
    focusedBorder: border(RoyalColors.gold, 1.6),
    errorBorder: border(RoyalColors.danger.withValues(alpha: 0.8)),
    focusedErrorBorder: border(RoyalColors.danger, 1.6),
  );
}

/* -------------------------------------------------------------------------- */
/* Dialogs, sheets, messages                                                   */
/* -------------------------------------------------------------------------- */

void toast(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Yes/no question.
Future<bool> confirmAsk(
  BuildContext context, {
  required String title,
  required String message,
  String yes = 'Yes',
  bool danger = false,
}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: RoyalColors.deep,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
      content: Text(message, style: const TextStyle(color: RoyalColors.ink, height: 1.4)),
      actions: [
        TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Not now', style: TextStyle(color: RoyalColors.muted))),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: danger ? RoyalColors.danger : RoyalColors.gold,
            foregroundColor: RoyalColors.navy,
          ),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(yes, style: const TextStyle(fontWeight: FontWeight.w800)),
        ),
      ],
    ),
  );
  return r == true;
}

/// Opens a bottom sheet with a form. [builder] gets a close callback.
Future<T?> showFormSheet<T>(BuildContext context, {required String title, required Widget Function(BuildContext ctx) builder}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: RoyalColors.navy,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Colors.white)),
              const SizedBox(height: 16),
              builder(ctx),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Opens a link outside the app (phone, WhatsApp, browser).
Future<void> openLink(BuildContext context, String url, {bool inApp = false}) async {
  if (url.isEmpty) return;
  try {
    final ok = await launchUrl(
      Uri.parse(url),
      mode: inApp ? LaunchMode.inAppBrowserView : LaunchMode.externalApplication,
    );
    if (!ok && context.mounted) toast(context, 'No app found to open this.');
  } catch (_) {
    if (context.mounted) toast(context, 'No app found to open this.');
  }
}

/// Runs a website action, shows its message, and returns the answer (null on error).
Future<Json?> runAction(BuildContext context, Future<Json> Function() action) async {
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const Center(child: CircularProgressIndicator()),
  );
  try {
    final r = await action();
    if (context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      final m = r.s('message');
      if (m.isNotEmpty) toast(context, m);
    }
    return r;
  } on RoyalApiException catch (e) {
    if (context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      toast(context, e.message);
    }
    return null;
  }
}

/// Shows new login details with copy and WhatsApp buttons.
Future<void> showCredentials(BuildContext context, Json creds) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: RoyalColors.deep,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: const Text('Login details', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InfoRow('Mobile', creds.s('phone'), copy: true),
          InfoRow('Password', creds.s('password'), copy: true, strong: true),
          const SizedBox(height: 8),
          const Text('This password is shown only once.', style: TextStyle(color: RoyalColors.muted, fontSize: 12.5)),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: creds.s('text')));
            toast(context, 'Message copied');
          },
          child: const Text('Copy message', style: TextStyle(color: RoyalColors.goldLight)),
        ),
        if (creds.s('whatsapp').isNotEmpty)
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF25D366), foregroundColor: Colors.white),
            onPressed: () => openLink(context, creds.s('whatsapp')),
            icon: const RIcon(RI.chat),
            label: const Text('WhatsApp'),
          ),
        TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Done', style: TextStyle(color: RoyalColors.muted))),
      ],
    ),
  );
}

/* -------------------------------------------------------------------------- */
/* Dates                                                                       */
/* -------------------------------------------------------------------------- */

String ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String niceDate(String value) {
  final d = DateTime.tryParse(value);
  if (d == null) return value;
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${d.day} ${months[d.month - 1]} ${d.year}';
}

String today() => ymd(DateTime.now());

/// A net company's logo (uploaded by the admin), or its initials.
class CompanyLogo extends StatelessWidget {
  const CompanyLogo(this.company, {super.key, this.size = 40});

  final Json company;
  final double size;

  @override
  Widget build(BuildContext context) {
    final name = company.s('name');
    final logo = company.s('logo');
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final initials = words.isEmpty ? '?' : words.take(2).map((w) => w[0].toUpperCase()).join();
    final fallback = Center(
      child: Text(initials, style: TextStyle(color: RoyalColors.navy, fontWeight: FontWeight.w900, fontSize: size * 0.36)),
    );
    return Semantics(
      label: name,
      image: true,
      child: Container(
        width: size,
        height: size,
        padding: EdgeInsets.all(size * 0.1),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(size * 0.28),
          border: Border.all(color: RoyalColors.gold.withValues(alpha: 0.6), width: 1.2),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: size * 0.2, offset: Offset(0, size * 0.08))],
        ),
        child: logo.isEmpty
            ? fallback
            : ClipRRect(
                borderRadius: BorderRadius.circular(size * 0.18),
                child: Image.network(
                  logo,
                  fit: BoxFit.contain,
                  errorBuilder: (context, error, stack) => fallback,
                ),
              ),
      ),
    );
  }
}
