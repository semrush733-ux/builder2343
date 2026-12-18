import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../app/json.dart';
import '../app/ricons.dart';
import '../app/ui.dart';
import '../theme.dart';
import '../widgets/royal_button.dart';
import '../widgets/royal_emblem.dart';

const _whatsappGreen = Color(0xFF25D366);

/// The green WhatsApp button that sits next to "Mark paid".
class WhatsAppBillButton extends StatelessWidget {
  const WhatsAppBillButton({super.key, required this.invoice});

  final Json invoice;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: _whatsappGreen,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => showBillWhatsApp(context, invoice),
        child: const SizedBox(
          height: 56,
          width: 64,
          child: Center(child: RIcon(RI.chat, color: Colors.white, size: 26)),
        ),
      ),
    );
  }
}

/// Shows the bill picture and the ways to send it on WhatsApp.
Future<void> showBillWhatsApp(BuildContext context, Json inv) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: RoyalColors.navy,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (ctx) => _BillWhatsAppSheet(inv: inv),
  );
}

class _BillWhatsAppSheet extends StatefulWidget {
  const _BillWhatsAppSheet({required this.inv});

  final Json inv;

  @override
  State<_BillWhatsAppSheet> createState() => _BillWhatsAppSheetState();
}

class _BillWhatsAppSheetState extends State<_BillWhatsAppSheet> {
  final _card = GlobalKey();
  bool _busy = false;

  Json get wa => widget.inv.o('whatsapp') ?? const <String, dynamic>{};

  Future<void> _sendPicture() async {
    setState(() => _busy = true);
    try {
      final boundary = _card.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/bill-${widget.inv.s('number')}.png');
      await file.writeAsBytes(bytes!.buffer.asUint8List());
      await SharePlus.instance.share(ShareParams(
        files: [XFile(file.path, mimeType: 'image/png')],
        text: wa.s('text'),
        subject: 'Bill ${widget.inv.s('number')}',
      ));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not make the bill picture. Try "Send as text".')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final url = wa.s('url');
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(width: 44, height: 4, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(4))),
            ),
            const SizedBox(height: 14),
            const Text('Bill reminder on WhatsApp',
                style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            const Text('This picture of the bill and a message with the amount in words go to the customer.',
                style: TextStyle(color: RoyalColors.muted, height: 1.4)),
            const SizedBox(height: 16),
            RepaintBoundary(key: _card, child: BillPicture(inv: widget.inv)),
            const SizedBox(height: 18),
            RoyalButton(label: 'Send bill picture + message', icon: RI.image, loading: _busy, onPressed: _sendPicture),
            const SizedBox(height: 6),
            const Text('Choose WhatsApp, then the customer.', textAlign: TextAlign.center, style: TextStyle(color: RoyalColors.muted, fontSize: 12.5)),
            if (url.isNotEmpty) ...[
              const SizedBox(height: 12),
              RoyalButton(
                secondary: true,
                label: 'Send as text to ${wa.s('number').isEmpty ? 'customer' : '+${wa.s('number')}'}',
                icon: RI.chat,
                onPressed: () => openLink(context, url),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A clean, printable picture of the bill.
class BillPicture extends StatelessWidget {
  const BillPicture({super.key, required this.inv});

  final Json inv;

  @override
  Widget build(BuildContext context) {
    final wa = inv.o('whatsapp') ?? const <String, dynamic>{};
    final customer = inv.o('customer');
    final period = inv.o('period');
    const ink = Color(0xFF0F1B3D);
    const soft = Color(0xFF5B6585);
    TextStyle label() => const TextStyle(color: soft, fontSize: 12.5, fontWeight: FontWeight.w600);
    TextStyle value() => const TextStyle(color: ink, fontSize: 13.5, fontWeight: FontWeight.w800);
    Widget row(String a, String b) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [Text(a, style: label()), const Spacer(), Flexible(child: Text(b, textAlign: TextAlign.right, style: value()))]),
        );
    final due = inv.o('credit_until') != null ? inv.date('credit_until') : inv.date('due_date');
    return Container(
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            decoration: const BoxDecoration(
              gradient: LinearGradient(colors: [Color(0xFF0B1640), Color(0xFF1E2F7A)]),
            ),
            child: Row(
              children: [
                const RoyalEmblem(size: 40, interactive: false),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(wa.s('brand').isEmpty ? 'Royal Net' : wa.s('brand'),
                          style: const TextStyle(color: RoyalColors.goldLight, fontSize: 17, fontWeight: FontWeight.w900)),
                      const Text('Internet bill', style: TextStyle(color: Colors.white70, fontSize: 12)),
                    ],
                  ),
                ),
                Text(inv.s('number'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (customer != null) row('Customer', customer.s('name')),
                if (customer != null) row('Mobile', customer.s('phone')),
                if (period != null) row('Period', '${period.date('start')} – ${period.date('end')}'),
                row('Due date', due),
                const Divider(height: 22, color: Color(0xFFE3E6EF)),
                for (final it in inv.list('items')) row(it.s('label'), it.money('amount')),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: const Color(0xFFFFF7DE), borderRadius: BorderRadius.circular(12)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Text('Amount to pay', style: TextStyle(color: soft, fontWeight: FontWeight.w700)),
                          const Spacer(),
                          Text(inv.money('amount'), style: const TextStyle(color: ink, fontSize: 22, fontWeight: FontWeight.w900)),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(wa.s('amount_words'), style: const TextStyle(color: ink, fontSize: 12.5, fontStyle: FontStyle.italic)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
