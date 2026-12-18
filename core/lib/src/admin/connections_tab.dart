import 'dart:async';

import 'package:flutter/material.dart';

import '../api.dart';
import '../app/json.dart';
import '../app/ui.dart';
import '../theme.dart';
import 'add_customer_screen.dart';
import 'admin_home.dart';
import 'connection_screen.dart';
import '../app/ricons.dart';

/// All connections with search, status filter and paging.
class ConnectionsTab extends StatefulWidget {
  const ConnectionsTab({super.key, required this.home});

  final AdminHomeState home;

  @override
  State<ConnectionsTab> createState() => ConnectionsTabState();
}

class ConnectionsTabState extends State<ConnectionsTab> {
  final _search = TextEditingController();
  Timer? _debounce;
  String _status = '';
  final List<Json> _rows = [];
  Json _counts = {};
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

  void setStatus(String status) {
    setState(() => _status = status);
    reload();
  }

  Future<void> reload() => _load(1);

  Future<void> _load(int page) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final d = await widget.home.s.get('admin/connections', query: {
        'status': _status,
        'search': _search.text.trim(),
        'page': '$page',
      });
      if (!mounted) return;
      setState(() {
        if (page == 1) _rows.clear();
        _rows.addAll(d.list('rows'));
        _counts = d.o('counts') ?? {};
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
    String count(String k) => _counts.isEmpty ? '' : ' (${_counts.n(k)})';
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(bottom: 80),
        child: FloatingActionButton.extended(
          heroTag: 'add-customer',
          backgroundColor: RoyalColors.gold,
          foregroundColor: RoyalColors.navy,
          onPressed: () => openAddCustomer(context, widget.home),
          icon: const RIcon(RI.personAdd),
          label: const Text('Add customer', style: TextStyle(fontWeight: FontWeight.w800)),
        ),
      ),
      body: Column(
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
              decoration: royalInputDecoration('Search name, mobile, area, ID', RI.search),
            ),
          ),
          FilterChips(
            options: [
              ('', 'All${count('all')}'),
              ('pending', 'Pending${count('pending')}'),
              ('active', 'Active${count('active')}'),
              ('suspended', 'Suspended${count('suspended')}'),
              ('changes', 'Change requests${count('changes')}'),
              ('cancelled', 'Cancelled${count('cancelled')}'),
              ('rejected', 'Rejected${count('rejected')}'),
            ],
            value: _status,
            onChanged: setStatus,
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
                        if (!_busy && _rows.isEmpty) const EmptyState(icon: RI.router, text: 'No connections found.'),
                        for (final c in _rows) ConnectionTile(c: c, onTap: () => openConnection(context, widget.home, c.n('id'))),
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
      ),
    );
  }
}

class ConnectionTile extends StatelessWidget {
  const ConnectionTile({super.key, required this.c, this.onTap});

  final Json c;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final parts = <String>[
      c.s('phone'),
      '${c.n('speed')} Mbps · ${c.money('price')}',
      if (c.s('area').isNotEmpty) c.s('area'),
    ];
    final balance = c.amount('balance');
    final company = c.o('net_company');
    return RoyalTile(
      leading: company != null ? CompanyLogo(company) : IconDisc(RI.person, color: StatusPill.colorOf(c.s('status'))),
      title: c.s('name'),
      subtitle: [
        parts.join(' · '),
        if (balance > 0) 'Balance ${c.money('balance')}',
        if (c.b('change_requested')) 'Package change requested',
      ].join('\n'),
      trailing: StatusPill(c.s('status'), c.s('status_label')),
      onTap: onTap,
    );
  }
}
