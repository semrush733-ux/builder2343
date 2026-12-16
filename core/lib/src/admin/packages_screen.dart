import 'package:flutter/material.dart';

import '../app/action_form.dart';
import '../app/json.dart';
import '../app/session.dart';
import '../app/ui.dart';
import '../theme.dart';

/// Internet packages: add, edit, hide, delete.
class PackagesScreen extends StatefulWidget {
  const PackagesScreen({super.key, required this.session});

  final RoyalAppSession session;

  @override
  State<PackagesScreen> createState() => _PackagesScreenState();
}

class _PackagesScreenState extends State<PackagesScreen> {
  final _loader = GlobalKey<LoaderState>();

  Future<void> _edit(Json? p) async {
    final s = widget.session;
    final r = await showFormSheet<Json>(
      context,
      title: p == null ? 'New package' : 'Edit package',
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ActionForm(
            fields: [
              FieldSpec('name', 'Name', icon: Icons.label_rounded, initial: p?.s('name') ?? '', help: 'e.g. Home 10'),
              FieldSpec('speed', 'Speed (Mbps)', kind: FieldKind.number, icon: Icons.speed_rounded, initial: p == null ? '' : '${p.n('speed')}'),
              FieldSpec('price', 'Monthly price', kind: FieldKind.number, icon: Icons.payments_rounded, initial: p == null ? '' : '${p.amount('price')}'),
              FieldSpec('features', 'Features (one per line)', kind: FieldKind.multiline, icon: Icons.list_rounded, initial: p?.s('features_raw') ?? ''),
              FieldSpec('sort_order', 'Order in list', kind: FieldKind.number, icon: Icons.sort_rounded, initial: p == null ? '0' : '${p.n('sort_order')}'),
              FieldSpec('is_popular', 'Mark as popular', kind: FieldKind.toggle, initial: (p?.b('popular') ?? false) ? '1' : ''),
              FieldSpec('active', 'Show to customers', kind: FieldKind.toggle, initial: (p == null || p.s('status') == 'active') ? '1' : ''),
              if (p != null)
                const FieldSpec('apply_existing', 'Bill current customers the new price', kind: FieldKind.toggle, help: 'From their next invoice.'),
            ],
            submitLabel: 'Save package',
            onSubmit: (v) {
              final body = Map<String, dynamic>.from(v);
              body['status'] = v['active'] == 1 ? 'active' : 'hidden';
              body.remove('active');
              if (p != null) body['id'] = p.n('id');
              return s.post('admin/packages', body);
            },
          ),
          if (p != null)
            TextButton.icon(
              onPressed: () async {
                final ok = await confirmAsk(ctx, title: 'Delete package?', message: 'Only packages no customer uses can be deleted.', yes: 'Delete', danger: true);
                if (!ok || !ctx.mounted) return;
                final res = await runAction(ctx, () => s.post('admin/packages/${p.n('id')}/delete'));
                if (res != null && ctx.mounted) Navigator.of(ctx).pop(res);
              },
              icon: const Icon(Icons.delete_rounded, color: RoyalColors.danger),
              label: const Text('Delete package', style: TextStyle(color: RoyalColors.danger)),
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
      title: 'Packages',
      floating: FloatingActionButton.extended(
        backgroundColor: RoyalColors.gold,
        foregroundColor: RoyalColors.navy,
        onPressed: () => _edit(null),
        icon: const Icon(Icons.add_rounded),
        label: const Text('New package', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: Loader(
        key: _loader,
        load: () => widget.session.get('admin/packages'),
        builder: (ctx, d, reload) => PageList(
          children: [
            for (final p in d.list('packages'))
              RoyalTile(
                leading: IconDisc(Icons.speed_rounded, color: p.s('status') == 'active' ? RoyalColors.gold : RoyalColors.muted),
                title: '${p.n('speed')} Mbps · ${p.s('name')}',
                subtitle: '${p.money('price')}/month${p.s('status') == 'hidden' ? ' · hidden' : ''}',
                trailing: p.b('popular') ? const StatusPill('due', 'Popular') : null,
                onTap: () => _edit(p),
              ),
          ],
        ),
      ),
    );
  }
}
