import 'package:flutter/material.dart';
import 'package:stitchcraft/core/theme/app_theme.dart';
import 'package:stitchcraft/core/theme/design_tokens.dart';
import 'package:stitchcraft/core/widgets/neo_card.dart';
import 'package:stitchcraft/core/widgets/custom_app_bar.dart';
import 'package:stitchcraft/core/services/local_db_service.dart';
import 'package:stitchcraft/core/utils/currency_utils.dart';
import 'package:stitchcraft/core/localization/app_localizations_extension.dart';
import 'package:stitchcraft/core/widgets/state_views.dart';

class InvoiceScreen extends StatefulWidget {
  const InvoiceScreen({super.key});

  @override
  State<InvoiceScreen> createState() => _InvoiceScreenState();
}

class _InvoiceScreenState extends State<InvoiceScreen> {
  final _localDb = LocalDatabaseService();
  List<Map<String, dynamic>> _allInvoices = [];
  bool _isLoading = true;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _loadInvoices();
  }

  Future<void> _loadInvoices() async {
    setState(() => _isLoading = true);
    try {
      final orders = await _localDb.getAllOrders();
      if (mounted) {
        setState(() {
          _allInvoices = orders;
        });
      }
    } catch (e) {
      debugPrint("Error loading invoices: $e");
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  List<Map<String, dynamic>> get _filteredInvoices {
    if (_searchQuery.trim().isEmpty) return _allInvoices;
    final q = _searchQuery.toLowerCase();
    return _allInvoices.where((inv) {
      final name = (inv['customer_name'] ?? '').toString().toLowerCase();
      final id = (inv['id'] ?? '').toString().toLowerCase();
      return name.contains(q) || id.contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final displayed = _filteredInvoices;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: CustomAppBar(title: context.loc.invoices),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              onChanged: (val) => setState(() => _searchQuery = val),
              style: TextStyle(color: theme.colorScheme.onSurface),
              decoration: InputDecoration(
                hintText: 'Search invoices by customer or #ID...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.clear),
                        onPressed: () => setState(() => _searchQuery = ''),
                      )
                    : null,
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              ),
            ),
          ),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : displayed.isEmpty
                ? EmptyStateView(
                    icon: Icons.receipt_long_outlined,
                    title: _searchQuery.isEmpty ? 'No invoices found' : 'No matches',
                    subtitle: _searchQuery.isEmpty
                        ? 'Invoices appear here once you complete an order.'
                        : 'Try clearing the search or check a different status.',
                    actionLabel: _searchQuery.isEmpty ? 'Create order' : 'Clear search',
                    onAction: () {
                      if (_searchQuery.isNotEmpty) {
                        setState(() => _searchQuery = '');
                      } else {
                        Navigator.pushNamed(context, '/create_order_customer');
                      }
                    },
                  )
                : RefreshIndicator(
                    onRefresh: _loadInvoices,
                    color: theme.colorScheme.primary,
                    child: ListView.builder(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                      itemCount: displayed.length,
                      itemBuilder: (context, index) {
                        final inv = displayed[index];
                        final String rawId = inv['id']?.toString() ?? '';
                        final String invoiceNum = 'INV-${rawId.split('-').first.toUpperCase()}';
                        final String customerName = inv['customer_name'] ?? 'Walk-in Customer';
                        final double total = (inv['total_amount'] as num?)?.toDouble() ?? 0.0;
                        final double advance = (inv['advance_amount'] as num?)?.toDouble() ?? 0.0;
                        final double balance = (total - advance).clamp(0, double.infinity);
                        final bool isPaid = balance <= 0.01;

                        return NeoCard(
                          onTap: () {
                            Navigator.pushNamed(
                              context,
                              '/invoice_details',
                              arguments: rawId,
                            );
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        customerName,
                                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: isPaid
                                            ? AppTheme.done.withValues(alpha: 0.15)
                                            : AppTheme.late.withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(AppRadii.control),
                                      ),
                                      child: Text(
                                        isPaid ? 'Paid' : 'Due',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: isPaid ? AppTheme.done : AppTheme.late,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      invoiceNum,
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        color: theme.colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                    Text(
                                      CurrencyUtils.formatINR(total, showDecimals: false),
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: theme.colorScheme.onSurface,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Container(
                                  margin: const EdgeInsets.only(top: 4),
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: isPaid
                                        ? AppTheme.done.withValues(alpha: 0.15)
                                        : AppTheme.late.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(AppRadii.control),
                                  ),
                                  child: Text(
                                    isPaid ? 'PAID' : 'DUE ${CurrencyUtils.formatINR(balance, showDecimals: false)}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: isPaid ? AppTheme.done : AppTheme.late,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
