import 'dart:async';

import 'package:flutter/material.dart';

import '../api.dart';
import '../app/json.dart';
import '../app/ui.dart';
import '../client/bills_tab.dart';
import '../theme.dart';
import 'admin_home.dart';
import 'admin_invoice_screen.dart';

/// All bills with totals, search and filter.
class AdminInvoicesTab extends StatefulWidget {
  const AdminInvoicesTab({super.key, required this.home});

  final AdminHomeState home;

  @override
  State<AdminInvoicesTab> createState() => AdminInvoicesTabState();
}

class AdminInvoicesTabState extends State<AdminInvoicesTab> {
  final _search = TextEditingController();
  Timer? _debounce;
  String _status = 'unpaid';
  final List<Json> _rows = [];
  Json _head = {};
  int _page = 1;
  int _pages = 1;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  void dispose() {
    _search.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> reload() => _load(1);

  Future<void> _load(int page) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final d = await widget.home.s.get('admin/invoices', query: {
        'status': _status,
        'search': _search.text.trim(),
        'page': '$page',
      });
      if (!mounted) return;
      setState(() {
        if (page == 1) _rows.clear();
        _rows.addAll(d.list('rows'));
        _head = d;
        _page = d.n('page');
        _pages = d.n('pages');
      });
    } on RoyalApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final unpaid = _head.o('unpaid');
    final overdue = _head.o('overdue');
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: TextField(
            controller: _search,
            style: const TextStyle(color: RoyalColors.ink),
            textInputAction: TextInputAction.search,
            onChanged: (_) {
              _debounce?.cancel();
              _debounce = Timer(const Duration(milliseconds: 450), reload);
            },
            onSubmitted: (_) => reload(),
            decoration: royalInputDecoration('Search bill number, name, mobile', Icons.search_rounded),
          ),
        ),
        FilterChips(
          options: const [('unpaid', 'Unpaid'), ('overdue', 'Overdue'), ('paid', 'Paid'), ('cancelled', 'Cancelled'), ('', 'All')],
          value: _status,
          onChanged: (v) {
            setState(() => _status = v);
            reload();
          },
        ),
        if (_busy) const LinearProgressIndicator(minHeight: 2, backgroundColor: Colors.transparent),
        Expanded(
          child: _error != null && _rows.isEmpty
              ? ErrorRetry(message: _error!, onRetry: reload)
              : RefreshIndicator(
                  color: RoyalColors.navy,
                  backgroundColor: RoyalColors.gold,
                  onRefresh: reload,
                  child: PageList(
                    children: [
                      if (unpaid != null && overdue != null) ...[
                        TileGrid(
                          ratio: 1.55,
                          children: [
                            StatTile(label: 'Unpaid', value: unpaid.money('total'), sub: '${unpaid.n('count')} bills', icon: Icons.pending_actions_rounded),
                            StatTile(
                              label: 'Overdue',
                              value: overdue.money('total'),
                              sub: '${overdue.n('count')} bills',
                              icon: Icons.warning_rounded,
                              color: RoyalColors.danger,
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                      ],
                      if (!_busy && _rows.isEmpty) const EmptyState(icon: Icons.receipt_long_rounded, text: 'No bills found.'),
                      for (final inv in _rows)
                        InvoiceTile(
                          invoice: inv,
                          showCustomer: true,
                          onTap: () async {
                            final changed = await Navigator.of(context).push<bool>(
                              MaterialPageRoute(builder: (_) => AdminInvoiceScreen(home: widget.home, id: inv.n('id'))),
                            );
                            if (changed == true) widget.home.refreshAll();
                          },
                        ),
                      if (_page < _pages)
                        TextButton(
                          onPressed: _busy ? null : () => _load(_page + 1),
                          child: const Text('Load more', style: TextStyle(color: RoyalColors.goldLight)),
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}
