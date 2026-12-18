import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../app/json.dart';
import '../app/ricons.dart';
import '../app/ui.dart';
import '../theme.dart';
import '../widgets/royal_emblem.dart';

const _whatsappGreen = Color(0xFF25D366);
const _channel = MethodChannel('royal_net/whatsapp');

/// Green full-width button above "Mark paid": one tap opens the customer's
/// WhatsApp chat with a picture of the bill and a Roman Urdu message.
class WhatsAppBillButton extends StatefulWidget {
  const WhatsAppBillButton({super.key, required this.invoice});

  final Json invoice;

  @override
  State<WhatsAppBillButton> createState() => _WhatsAppBillButtonState();
}

class _WhatsAppBillButtonState extends State<WhatsAppBillButton> {
  bool _busy = false;

  Future<void> _send() async {
    setState(() => _busy = true);
    try {
      await sendBillOnWhatsApp(context, widget.invoice);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Send the bill on WhatsApp',
      child: Material(
        color: _whatsappGreen,
        borderRadius: BorderRadius.circular(18),
        elevation: 6,
        shadowColor: _whatsappGreen.withValues(alpha: 0.5),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: _busy ? null : _send,
          child: SizedBox(
            height: 56,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (_busy)
                  const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                else
                  const RIcon(RI.chat, color: Colors.white, size: 22),
                const SizedBox(width: 10),
                const Text('WhatsApp par bill bhejein',
                    style: TextStyle(color: Colors.white, fontSize: 16.5, fontWeight: FontWeight.w800)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Customer's number in WhatsApp form (0304-7331077 becomes 923047331077).
String waNumber(Json inv) {
  final fromServer = (inv.o('whatsapp') ?? const <String, dynamic>{}).s('number');
  if (fromServer.isNotEmpty) return fromServer;
  var d = (inv.o('customer')?.s('phone') ?? '').replaceAll(RegExp(r'\D'), '');
  if (d.startsWith('00')) d = d.substring(2);
  if (d.startsWith('0')) d = '92${d.substring(1)}';
  if (d.length == 10 && d.startsWith('3')) d = '92$d';
  return d;
}

/// The amount in English words, e.g. "Rupees Two Hundred Only".
String amountInWords(int n) {
  const ones = ['', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine', 'Ten', 'Eleven', 'Twelve', 'Thirteen',
    'Fourteen', 'Fifteen', 'Sixteen', 'Seventeen', 'Eighteen', 'Nineteen'];
  const tens = ['', '', 'Twenty', 'Thirty', 'Forty', 'Fifty', 'Sixty', 'Seventy', 'Eighty', 'Ninety'];
  String below(int x) {
    final out = <String>[];
    if (x >= 100) {
      out.add('${ones[x ~/ 100]} Hundred');
      x %= 100;
    }
    if (x >= 20) {
      out.add(tens[x ~/ 10] + (x % 10 > 0 ? ' ${ones[x % 10]}' : ''));
    } else if (x > 0) {
      out.add(ones[x]);
    }
    return out.join(' ');
  }

  String words(int x) {
    if (x == 0) return 'Zero';
    final parts = <String>[];
    for (final (size, name) in [(10000000, 'Crore'), (100000, 'Lakh'), (1000, 'Thousand')]) {
      if (x >= size) {
        parts.add('${size == 10000000 ? words(x ~/ size) : below(x ~/ size)} $name');
        x %= size;
      }
    }
    if (x > 0) parts.add(below(x));
    return parts.join(' ');
  }

  return 'Rupees ${words(n.abs())} Only';
}

/// The Roman Urdu reminder message.
String billMessage(Json inv) {
  final name = inv.o('customer')?.s('name') ?? '';
  final wa = inv.o('whatsapp') ?? const <String, dynamic>{};
  final brand = wa.s('brand').isEmpty ? 'Royal Net' : wa.s('brand');
  final items = [for (final it in inv.list('items')) if (it.amount('amount') > 0) it.s('label')];
  final period = inv.o('period');
  final due = inv.o('credit_until') != null ? inv.date('credit_until') : inv.date('due_date');
  final late = inv.s('state') == 'overdue';
  final words = wa.s('amount_words').isNotEmpty ? wa.s('amount_words') : amountInWords(inv.amount('amount'));
  return [
    'Assalam o Alaikum${name.isEmpty ? '' : ' $name'},',
    '',
    '$brand ki taraf se yaad dihani: aap ka bill abhi tak *pending* hai.',
    '',
    '🧾 Bill no: ${inv.s('number')}',
    if (items.isNotEmpty) '📌 Bill kis cheez ka hai: ${items.join(', ')}',
    if (period != null) '🗓️ Muddat: ${period.date('start')} se ${period.date('end')} tak',
    '💰 Raqam: ${inv.money('amount')}',
    '✍️ Lafzon mein: $words',
    '📅 Aakhri tareekh: $due${late ? ' (tareekh guzar chuki hai)' : ''}',
    '',
    'Meharbani kar ke yeh bill jald az jald jama karwa dein taake aap ki service bina rukawat chalti rahe. '
        'Payment ke baad screenshot isi number par WhatsApp kar dein ya $brand app mein bhej dein.',
    '',
    'Bill ki tasveer saath lagi hai.',
    'Shukriya! 🙏',
    brand,
  ].join('\n');
}

/// One tap: picture of the bill + message, straight into the customer's chat.
Future<void> sendBillOnWhatsApp(BuildContext context, Json inv) async {
  final messenger = ScaffoldMessenger.of(context);
  final text = billMessage(inv);
  final number = waNumber(inv);
  File? picture;
  try {
    picture = await _capture(context, inv);
  } catch (_) {
    picture = null;
  }
  if (picture != null && Platform.isAndroid) {
    try {
      final opened = await _channel.invokeMethod<String>('sendImage', {'phone': number, 'path': picture.path, 'text': text});
      if (opened != null) return;
    } catch (_) {
      // Fall through to the share sheet.
    }
  }
  if (picture != null) {
    try {
      await SharePlus.instance.share(ShareParams(files: [XFile(picture.path, mimeType: 'image/png')], text: text));
      return;
    } catch (_) {
      // Fall through to a text-only message.
    }
  }
  if (number.isEmpty) {
    messenger.showSnackBar(const SnackBar(content: Text('This customer has no mobile number.')));
    return;
  }
  if (context.mounted) await openLink(context, 'https://wa.me/$number?text=${Uri.encodeComponent(text)}');
}

/// Draws the bill picture off screen and saves it as a PNG.
Future<File> _capture(BuildContext context, Json inv) async {
  final key = GlobalKey();
  final overlay = Overlay.of(context);
  final entry = OverlayEntry(
    builder: (_) => Positioned(
      left: -4000,
      top: 0,
      width: 380,
      child: Material(
        type: MaterialType.transparency,
        child: RepaintBoundary(key: key, child: BillPicture(inv: inv)),
      ),
    ),
  );
  overlay.insert(entry);
  try {
    await Future<void>.delayed(const Duration(milliseconds: 60));
    await WidgetsBinding.instance.endOfFrame;
    await Future<void>.delayed(const Duration(milliseconds: 120));
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 3);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/bill-${inv.s('number')}.png');
    await file.writeAsBytes(bytes!.buffer.asUint8List());
    return file;
  } finally {
    entry.remove();
  }
}

/// A clean picture of the bill, in Roman Urdu.
class BillPicture extends StatelessWidget {
  const BillPicture({super.key, required this.inv});

  final Json inv;

  @override
  Widget build(BuildContext context) {
    final wa = inv.o('whatsapp') ?? const <String, dynamic>{};
    final brand = wa.s('brand').isEmpty ? 'Royal Net' : wa.s('brand');
    final customer = inv.o('customer');
    final period = inv.o('period');
    const ink = Color(0xFF0F1B3D);
    const soft = Color(0xFF5B6585);
    const label = TextStyle(color: soft, fontSize: 12.5, fontWeight: FontWeight.w600);
    const value = TextStyle(color: ink, fontSize: 13.5, fontWeight: FontWeight.w800);
    Widget row(String a, String b) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Text(a, style: label),
            const SizedBox(width: 12),
            Expanded(child: Text(b, textAlign: TextAlign.right, style: value)),
          ]),
        );
    final due = inv.o('credit_until') != null ? inv.date('credit_until') : inv.date('due_date');
    final words = wa.s('amount_words').isNotEmpty ? wa.s('amount_words') : amountInWords(inv.amount('amount'));
    return Container(
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xFF0B1640), Color(0xFF1E2F7A)])),
            child: Row(
              children: [
                const RoyalEmblem(size: 40, interactive: false),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(brand, style: const TextStyle(color: RoyalColors.goldLight, fontSize: 17, fontWeight: FontWeight.w900)),
                      const Text('Bill', style: TextStyle(color: Colors.white70, fontSize: 12)),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(inv.s('number'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(color: const Color(0xFFDC2626), borderRadius: BorderRadius.circular(20)),
                      child: const Text('PENDING', style: TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w900, letterSpacing: 0.8)),
                    ),
                  ],
                ),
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
                row('Bill ki tareekh', inv.date('issue_date')),
                if (period != null) row('Muddat', '${period.date('start')} – ${period.date('end')}'),
                row('Aakhri tareekh', due),
                const Divider(height: 22, color: Color(0xFFE3E6EF)),
                const Text('Bill kis cheez ka hai', style: TextStyle(color: soft, fontSize: 12, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                for (final it in inv.list('items')) row(it.s('label'), it.money('amount')),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: const Color(0xFFFFF7DE), borderRadius: BorderRadius.circular(12)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Text('Jama karwani hai', style: TextStyle(color: soft, fontWeight: FontWeight.w700)),
                          const Spacer(),
                          Text(inv.money('amount'), style: const TextStyle(color: ink, fontSize: 22, fontWeight: FontWeight.w900)),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(words, style: const TextStyle(color: ink, fontSize: 12.5, fontStyle: FontStyle.italic)),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                const Text('Meharbani kar ke waqt par payment karein. Shukriya!',
                    textAlign: TextAlign.center, style: TextStyle(color: soft, fontSize: 11.5)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
