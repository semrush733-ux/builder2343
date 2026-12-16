import 'package:flutter/material.dart';

import '../app/action_form.dart';
import '../app/json.dart';
import '../app/session.dart';
import '../app/ui.dart';
import '../theme.dart';

/// Bank, JazzCash, Easypaisa and Raast accounts customers pay into.
class AccountsScreen extends StatefulWidget {
  const AccountsScreen({super.key, required this.session});

  final RoyalAppSession session;

  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen> {
  final _loader = GlobalKey<LoaderState>();

  Future<void> _edit(Json? a) async {
    final s = widget.session;
    final options = await s.adminOptions();
    if (!mounted) return;
    final types = [for (final t in options.list('account_types')) (t.s('value'), t.s('label'))];
    final r = await showFormSheet<Json>(
      context,
      title: a == null ? 'New account' : 'Edit account',
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ActionForm(
            fields: [
              FieldSpec('type', 'Type', kind: FieldKind.picker, icon: Icons.category_rounded, options: types, initial: a?.s('type') ?? 'bank'),
              FieldSpec('name', 'Bank or wallet name', icon: Icons.account_balance_rounded, initial: a?.s('name') ?? '', help: 'e.g. Meezan Bank'),
              FieldSpec('title', 'Account title', icon: Icons.badge_rounded, initial: a?.s('title') ?? ''),
              FieldSpec('number', 'Account or mobile number', icon: Icons.numbers_rounded, initial: a?.s('number') ?? ''),
              FieldSpec('iban', 'IBAN (optional)', icon: Icons.tag_rounded, initial: a?.s('iban') ?? ''),
              FieldSpec('note', 'Note for customers (optional)', icon: Icons.notes_rounded, initial: a?.s('note') ?? ''),
              FieldSpec('sort_order', 'Order in list', kind: FieldKind.number, icon: Icons.sort_rounded, initial: a == null ? '0' : '${a.n('sort_order')}'),
              FieldSpec('active', 'Show to customers', kind: FieldKind.toggle, initial: (a == null || a.s('status') == 'active') ? '1' : ''),
            ],
            submitLabel: 'Save account',
            onSubmit: (v) => s.post('admin/accounts', {...v, if (a != null) 'id': a.n('id')}),
          ),
          if (a != null)
            TextButton.icon(
              onPressed: () async {
                final ok = await confirmAsk(ctx, title: 'Delete account?', message: 'Customers will no longer see it.', yes: 'Delete', danger: true);
                if (!ok || !ctx.mounted) return;
                final res = await runAction(ctx, () => s.post('admin/accounts/${a.n('id')}/delete'));
                if (res != null && ctx.mounted) Navigator.of(ctx).pop(res);
              },
              icon: const Icon(Icons.delete_rounded, color: RoyalColors.danger),
              label: const Text('Delete account', style: TextStyle(color: RoyalColors.danger)),
            ),
        ],
      ),
    );
    if (r != null) {
      s.clearOptions();
      _loader.currentState?.reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    return RoyalPage(
      title: 'Payment accounts',
      floating: FloatingActionButton.extended(
        backgroundColor: RoyalColors.gold,
        foregroundColor: RoyalColors.navy,
        onPressed: () => _edit(null),
        icon: const Icon(Icons.add_rounded),
        label: const Text('New account', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: Loader(
        key: _loader,
        load: () => widget.session.get('admin/accounts'),
        builder: (ctx, d, reload) => PageList(
          children: [
            if (d.list('accounts').isEmpty)
              const EmptyState(icon: Icons.account_balance_wallet_rounded, text: 'Add the accounts customers pay into. They see them with every bill.'),
            for (final a in d.list('accounts'))
              RoyalTile(
                leading: IconDisc(Icons.account_balance_wallet_rounded, color: a.s('status') == 'active' ? RoyalColors.gold : RoyalColors.muted),
                title: a.s('label'),
                subtitle: '${a.s('type_label')}${a.s('title').isEmpty ? '' : ' · ${a.s('title')}'}${a.s('status') == 'active' ? '' : ' · hidden'}',
                onTap: () => _edit(a),
              ),
          ],
        ),
      ),
    );
  }
}
