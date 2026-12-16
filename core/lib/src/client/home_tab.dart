import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app/json.dart';
import '../app/session.dart';
import '../app/ui.dart';
import '../theme.dart';
import '../widgets/royal_button.dart';
import 'bills_tab.dart';
import 'client_home.dart';
import 'request_screen.dart';
import '../app/ricons.dart';

/// Customer home: connection, billing cycle, amount due, updates, recent bills.
class HomeTab extends StatelessWidget {
  const HomeTab({super.key, required this.home, required this.session, required this.me});

  final ClientHomeState home;
  final RoyalAppSession session;
  final Json me;

  @override
  Widget build(BuildContext context) {
    final conn = me.o('connection');
    final status = conn?.s('status') ?? '';
    final summary = me.o('summary') ?? const <String, dynamic>{};
    final support = me.o('support') ?? const <String, dynamic>{};

    String hello;
    switch (status) {
      case 'active':
        hello = 'Here is your connection and billing at a glance.';
        break;
      case 'pending':
        hello = 'Your connection request is being processed.';
        break;
      case 'suspended':
        hello = 'Your connection is on hold.';
        break;
      default:
        hello = 'Choose a package to get connected.';
    }

    return PageList(
      children: [
        Text('Assalam o Alaikum, ${firstName(me)}',
            style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900)),
        const SizedBox(height: 4),
        Text(hello, style: const TextStyle(color: RoyalColors.muted, fontSize: 15)),
        const SizedBox(height: 18),
        if (conn == null || status == 'cancelled' || status == 'rejected')
          _NoConnection(home: home, session: session, me: me, conn: conn)
        else if (status == 'pending')
          _PendingCard(conn: conn, support: support)
        else ...[
          ConnectionCard(conn: conn),
          const SizedBox(height: 14),
          _DueCard(home: home, session: session, summary: summary),
          if (conn.o('cycle') != null) _CycleCard(conn: conn),
          if (conn.o('login') != null) _LoginCard(login: conn.o('login')!),
        ],
        _QuickRow(me: me, support: support),
        const SizedBox(height: 14),
        if (me.list('updates').isNotEmpty)
          Section(
            title: 'Updates from Royal Net',
            icon: RI.campaign,
            child: Column(children: [for (final u in me.list('updates').take(5)) _UpdateRow(u)]),
          ),
        if (me.list('recent').isNotEmpty)
          Section(
            title: 'Recent bills',
            icon: RI.receiptLong,
            trailing: TextButton(
              onPressed: () => home.goTo(2),
              child: const Text('See all', style: TextStyle(color: RoyalColors.goldLight)),
            ),
            child: Column(
              children: [
                for (final inv in me.list('recent'))
                  InvoiceTile(
                    invoice: inv,
                    onTap: () => openInvoice(context, session, inv.n('id'), home.refreshAll),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// The big 3D connection card.
class ConnectionCard extends StatelessWidget {
  const ConnectionCard({super.key, required this.conn});

  final Json conn;

  @override
  Widget build(BuildContext context) {
    final status = conn.s('status');
    final days = conn['days_left'];
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF2D44C9), Color(0xFF2A1F8C), Color(0xFF14104F)],
        ),
        border: Border.all(color: RoyalColors.gold.withValues(alpha: 0.35)),
        boxShadow: [
          BoxShadow(color: RoyalColors.indigo.withValues(alpha: 0.55), blurRadius: 34, offset: const Offset(0, 18)),
          BoxShadow(color: Colors.black.withValues(alpha: 0.5), blurRadius: 12, offset: const Offset(0, 6)),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -10,
            bottom: -16,
            child: RIcon(RI.wifi, size: 130, color: Colors.white.withValues(alpha: 0.07)),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text('YOUR CONNECTION',
                      style: TextStyle(color: Color(0xFFC7D0FF), letterSpacing: 1.6, fontWeight: FontWeight.w800, fontSize: 12)),
                  const Spacer(),
                  StatusPill(status, conn.s('status_label')),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  ShaderMask(
                    blendMode: BlendMode.srcIn,
                    shaderCallback: (r) => RoyalColors.goldGradient.createShader(r),
                    child: Text('${conn.n('speed')}',
                        style: const TextStyle(fontSize: 64, height: 0.95, fontWeight: FontWeight.w900, color: Colors.white)),
                  ),
                  const Padding(
                    padding: EdgeInsets.only(left: 8, bottom: 8),
                    child: Text('Mbps', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text('${conn.s('package_name')}  ·  ${conn.money('price')}/month',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15)),
              const SizedBox(height: 14),
              Wrap(
                spacing: 18,
                runSpacing: 10,
                children: [
                  if (conn.date('activated_at').isNotEmpty)
                    _Meta('Active since', conn.date('activated_at'), conn.s('since')),
                  if (conn.date('valid_till').isNotEmpty)
                    _Meta('Valid till', conn.date('valid_till'), days is num ? '${days.toInt()} days left' : ''),
                  if (conn.date('next_bill').isNotEmpty) _Meta('Next bill', conn.date('next_bill'), ''),
                ],
              ),
              if (status == 'suspended' && conn.s('reason').isNotEmpty) ...[
                const SizedBox(height: 12),
                Text('On hold: ${conn.s('reason')}', style: const TextStyle(color: Color(0xFFFFC9A3))),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _Meta extends StatelessWidget {
  const _Meta(this.label, this.value, this.sub);

  final String label, value, sub;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: Color(0xFFB9C3F5), fontSize: 12)),
        Text(value, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
        if (sub.isNotEmpty) Text(sub, style: const TextStyle(color: RoyalColors.goldLight, fontSize: 12)),
      ],
    );
  }
}

class _DueCard extends StatelessWidget {
  const _DueCard({required this.home, required this.session, required this.summary});

  final ClientHomeState home;
  final RoyalAppSession session;
  final Json summary;

  @override
  Widget build(BuildContext context) {
    final state = summary.s('state');
    final oldest = summary.o('oldest_invoice');
    String title;
    String text;
    switch (state) {
      case 'overdue':
        title = 'Payment overdue';
        text = 'Please pay now to keep your internet running.';
        break;
      case 'due':
        title = 'Amount due';
        text = oldest == null ? '' : 'Due on ${oldest.date('due_date')}';
        break;
      case 'review':
        title = 'Payment in review';
        text = 'We received your payment details and are checking them.';
        break;
      case 'credit':
        title = 'Bill on credit';
        text = oldest == null || oldest.o('credit_until') == null
            ? 'Your internet keeps working. Please pay soon.'
            : 'Please pay by ${oldest.date('credit_until')}. Your internet keeps working till then.';
        break;
      default:
        title = 'All paid';
        text = 'You have no unpaid bills. Thank you!';
    }
    return Section(
      child: Row(
        children: [
          IconDisc(
            state == 'clear' ? RI.verified : (state == 'review' ? RI.hourglassTop : (state == 'credit' ? RI.handshake : RI.payments)),
            color: StatusPill.colorOf(state),
            size: 48,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(color: RoyalColors.muted, fontWeight: FontWeight.w700)),
                if (state != 'clear')
                  Text(summary.money('due'),
                      style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w900)),
                if (text.isNotEmpty) Text(text, style: const TextStyle(color: RoyalColors.ink, fontSize: 13)),
              ],
            ),
          ),
          if ((state == 'due' || state == 'overdue' || state == 'credit') && oldest != null)
            SizedBox(
              width: 112,
              child: RoyalButton(
                label: 'Pay',
                icon: RI.arrowForward,
                onPressed: () => openInvoice(context, session, oldest.n('id'), home.refreshAll),
              ),
            ),
        ],
      ),
    );
  }
}

class _CycleCard extends StatelessWidget {
  const _CycleCard({required this.conn});

  final Json conn;

  @override
  Widget build(BuildContext context) {
    final c = conn.o('cycle')!;
    final pct = (c.n('percent') / 100).clamp(0.0, 1.0).toDouble();
    return Section(
      title: 'Billing cycle',
      icon: RI.donutLarge,
      child: Row(
        children: [
          SizedBox(
            width: 92,
            height: 92,
            child: CustomPaint(
              painter: _RingPainter(pct),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('${c.n('left')}', style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900)),
                    const Text('days left', style: TextStyle(color: RoyalColors.muted, fontSize: 11)),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InfoRow('Started', c.date('start')),
                InfoRow('Ends', c.date('end')),
                InfoRow('Day', '${c.n('day')} of ${c.n('days')}'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.value);

  final double value;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final stroke = size.width * 0.11;
    final r = rect.deflate(stroke / 2);
    canvas.drawArc(r, 0, math.pi * 2, false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..color = Colors.white.withValues(alpha: 0.1));
    canvas.drawArc(
      r,
      -math.pi / 2,
      math.pi * 2 * value,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..shader = const SweepGradient(
          colors: [RoyalColors.goldLight, RoyalColors.gold, RoyalColors.goldDeep],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.value != value;
}

class _LoginCard extends StatefulWidget {
  const _LoginCard({required this.login});

  final Json login;

  @override
  State<_LoginCard> createState() => _LoginCardState();
}

class _LoginCardState extends State<_LoginCard> {
  bool _show = false;

  @override
  Widget build(BuildContext context) {
    final l = widget.login;
    return Section(
      title: 'Router login details',
      icon: RI.router,
      trailing: IconButton(
        tooltip: _show ? 'Hide password' : 'Show password',
        onPressed: () => setState(() => _show = !_show),
        icon: RIcon(_show ? RI.visibilityOff : RI.visibility, color: RoyalColors.muted),
      ),
      child: Column(
        children: [
          InfoRow('Connection ID', l.s('connection_id'), copy: true),
          InfoRow('Username', l.s('username'), copy: true),
          if (l.s('password').isNotEmpty) InfoRow('Password', _show ? l.s('password') : '••••••••', copy: _show),
        ],
      ),
    );
  }
}

class _PendingCard extends StatelessWidget {
  const _PendingCard({required this.conn, required this.support});

  final Json conn;
  final Json support;

  @override
  Widget build(BuildContext context) {
    const steps = [
      ('Request received', 'We have your request.', RI.check),
      ('Confirmation call', 'Our team will call you to confirm the details.', RI.call),
      ('Installation', 'A technician sets up your connection.', RI.build),
      ('Connection active', 'Your billing cycle starts.', RI.wifi),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Section(
          title: 'Connection request',
          icon: RI.timeline,
          trailing: StatusPill('pending', conn.s('status_label')),
          child: Column(
            children: [
              for (var i = 0; i < steps.length; i++)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Column(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: i == 0 ? RoyalColors.goldGradient : null,
                            color: i == 0 ? null : Colors.white.withValues(alpha: 0.08),
                            border: Border.all(color: i == 1 ? RoyalColors.gold : Colors.white24),
                          ),
                          child: RIcon(steps[i].$3, size: 18, color: i == 0 ? RoyalColors.navy : RoyalColors.ink),
                        ),
                        if (i < steps.length - 1) Container(width: 2, height: 26, color: Colors.white24),
                      ],
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(steps[i].$1, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                            Text(steps[i].$2, style: const TextStyle(color: RoyalColors.muted, fontSize: 13)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
        Section(
          title: 'Your request',
          icon: RI.assignment,
          child: Column(
            children: [
              InfoRow('Package', '${conn.n('speed')} Mbps · ${conn.money('price')}/month', strong: true),
              InfoRow('Area', conn.s('area')),
              InfoRow('Address', conn.s('address')),
              InfoRow('Requested', conn.s('requested_at')),
            ],
          ),
        ),
      ],
    );
  }
}

class _NoConnection extends StatelessWidget {
  const _NoConnection({required this.home, required this.session, required this.me, required this.conn});

  final ClientHomeState home;
  final RoyalAppSession session;
  final Json me;
  final Json? conn;

  @override
  Widget build(BuildContext context) {
    final status = conn?.s('status') ?? '';
    return Section(
      title: status == 'rejected'
          ? 'Your request was not accepted'
          : (status == 'cancelled' ? 'Your connection was cancelled' : 'Get connected'),
      icon: status.isEmpty ? RI.wifi : RI.info,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if ((conn?.s('reason') ?? '').isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text('Reason: ${conn!.s('reason')}', style: const TextStyle(color: Color(0xFFFFC9A3))),
            ),
          const Text('Choose a package and send a request. Our team will call you to confirm.',
              style: TextStyle(color: RoyalColors.ink, height: 1.4)),
          const SizedBox(height: 16),
          RoyalButton(
            label: 'Choose a package',
            icon: RI.speed,
            onPressed: () async {
              final sent = await Navigator.of(context).push<bool>(
                MaterialPageRoute(builder: (_) => RequestScreen(session: session, me: me)),
              );
              if (sent == true) home.refreshAll();
            },
          ),
        ],
      ),
    );
  }
}

class _QuickRow extends StatelessWidget {
  const _QuickRow({required this.me, required this.support});

  final Json me;
  final Json support;

  @override
  Widget build(BuildContext context) {
    final phone = support.s('phone');
    final wa = support.s('whatsapp');
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Expanded(
            child: QuickAction(
              icon: RI.networkCheck,
              label: 'Speed test',
              onTap: () => openLink(context, me.s('speedtest_url'), inApp: true),
            ),
          ),
          if (wa.isNotEmpty) ...[
            const SizedBox(width: 10),
            Expanded(
              child: QuickAction(
                icon: RI.chat,
                label: 'WhatsApp us',
                color: const Color(0xFF25D366),
                onTap: () => openLink(context, wa),
              ),
            ),
          ],
          if (phone.isNotEmpty) ...[
            const SizedBox(width: 10),
            Expanded(
              child: QuickAction(
                icon: RI.call,
                label: 'Call us',
                color: RoyalColors.blue,
                onTap: () => openLink(context, 'tel:$phone'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _UpdateRow extends StatelessWidget {
  const _UpdateRow(this.u);

  final Json u;

  @override
  Widget build(BuildContext context) {
    String icon;
    switch (u.s('type')) {
      case 'no_answer':
        icon = RI.phoneMissed;
        break;
      case 'activated':
        icon = RI.checkCircle;
        break;
      case 'suspended':
        icon = RI.pauseCircle;
        break;
      case 'resumed':
        icon = RI.playCircle;
        break;
      case 'rejected':
      case 'cancelled':
        icon = RI.cancel;
        break;
      default:
        icon = RI.campaign;
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconDisc(icon, size: 34),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(u.s('message'), style: const TextStyle(color: RoyalColors.ink, height: 1.35)),
                const SizedBox(height: 3),
                Text(u.s('at'), style: const TextStyle(color: RoyalColors.muted, fontSize: 12)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
