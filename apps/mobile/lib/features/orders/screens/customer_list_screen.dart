import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stitchcraft/core/models/household_model.dart';
import 'package:stitchcraft/core/repositories/household_repository.dart';
import 'package:stitchcraft/core/services/database_service.dart';
import 'package:stitchcraft/core/services/device_contacts_service.dart';
import 'package:stitchcraft/core/services/sync_service.dart';
import 'package:stitchcraft/core/theme/design_tokens.dart';
import 'package:stitchcraft/core/utils/currency_utils.dart';
import 'package:stitchcraft/core/widgets/primary_button.dart';
import 'package:stitchcraft/features/orders/screens/family_details_screen.dart';

/// Families list screen per docs/StitchCraft mobile app build document.md (Section 5.6):
/// Shows family name, area, member count, and total balance.
/// Reads exclusively from local encrypted SQLite via HouseholdRepository.
class CustomerListScreen extends StatefulWidget {
  final bool isTab;
  const CustomerListScreen({super.key, this.isTab = false});

  @override
  State<CustomerListScreen> createState() => _CustomerListScreenState();
}

class _CustomerListScreenState extends State<CustomerListScreen> {
  final _repo = HouseholdRepository();
  final _searchCtrl = TextEditingController();

  List<HouseholdModel> _families = [];
  bool _isLoading = true;
  String _shopId = '';
  StreamSubscription<void>? _customerSub;
  StreamSubscription<void>? _orderSub;

  @override
  void initState() {
    super.initState();
    _loadFamilies();
    _customerSub = DatabaseService.customerSignal.stream.listen((_) {
      if (mounted) _loadFamilies();
    });
    _orderSub = DatabaseService.orderSignal.stream.listen((_) {
      if (mounted) _loadFamilies();
    });
  }

  @override
  void dispose() {
    _customerSub?.cancel();
    _orderSub?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadFamilies() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final shopId = prefs.getString('shopId') ?? '';
      final list = await _repo.listHouseholds(
        shopId: shopId,
        query: _searchCtrl.text,
      );
      if (!mounted) return;
      setState(() {
        _shopId = shopId;
        _families = list;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
      });
    }
  }

  Future<void> _showAddFamilySheet() async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final areaCtrl = TextEditingController();
    final addressCtrl = TextEditingController();

    final created = await showModalBottomSheet<HouseholdModel>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.only(
            left: AppSpacing.medium,
            right: AppSpacing.medium,
            top: AppSpacing.medium,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + AppSpacing.medium,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Add family',
                        style: Theme.of(ctx).textTheme.titleMedium),
                    TextButton.icon(
                      onPressed: () async {
                        final picked = await DeviceContactsService().pickContact(ctx);
                        if (picked != null) {
                          nameCtrl.text = picked.fullName;
                          phoneCtrl.text = picked.phoneNumber;
                        }
                      },
                      icon: const Icon(Icons.contacts_outlined),
                      label: const Text('Import'),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.small),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Family name *'),
                  textInputAction: TextInputAction.next,
                ),
                const SizedBox(height: AppSpacing.insideCard),
                TextField(
                  controller: phoneCtrl,
                  decoration: const InputDecoration(labelText: 'Phone number'),
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.next,
                ),
                const SizedBox(height: AppSpacing.insideCard),
                TextField(
                  controller: areaCtrl,
                  decoration: const InputDecoration(labelText: 'Area'),
                  textInputAction: TextInputAction.next,
                ),
                const SizedBox(height: AppSpacing.insideCard),
                TextField(
                  controller: addressCtrl,
                  decoration: const InputDecoration(labelText: 'Address'),
                  maxLines: 2,
                ),
                const SizedBox(height: AppSpacing.medium),
                PrimaryButton(
                  text: 'Save family',
                  onPressed: () async {
                    final name = nameCtrl.text.trim();
                    if (name.length < 2) return;
                    final model = await _repo.createHousehold(
                      shopId: _shopId,
                      familyName: name,
                      phone: phoneCtrl.text.trim(),
                      area: areaCtrl.text.trim(),
                      address: addressCtrl.text.trim(),
                    );
                    DatabaseService.customerSignal.add(null);
                    if (ctx.mounted) Navigator.pop(ctx, model);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );

    Future.delayed(const Duration(milliseconds: 400), () {
      nameCtrl.dispose();
      phoneCtrl.dispose();
      areaCtrl.dispose();
      addressCtrl.dispose();
    });

    if (created != null && mounted) {
      await _loadFamilies();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final lateColor = isDark ? AppColors.darkLate : AppColors.late;
    final doneColor = isDark ? AppColors.darkDone : AppColors.done;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        automaticallyImplyLeading: !widget.isTab,
        title: const Text('Families'),
        actions: [
          IconButton(
            tooltip: 'Add family',
            icon: const Icon(Icons.group_add_outlined),
            onPressed: _showAddFamilySheet,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(AppSpacing.medium),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (_) => _loadFamilies(),
              decoration: const InputDecoration(
                hintText: 'Search family, phone or area',
                prefixIcon: Icon(Icons.search),
              ),
            ),
          ),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _families.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.large),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'No families yet',
                                style: theme.textTheme.titleMedium,
                              ),
                              const SizedBox(height: AppSpacing.small),
                              Text(
                                'Group household members under one phone number.',
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodySmall,
                              ),
                              const SizedBox(height: AppSpacing.medium),
                              PrimaryButton(
                                text: 'Add family',
                                onPressed: _showAddFamilySheet,
                              ),
                            ],
                          ),
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: () async {
                          try {
                            await SyncService().syncAll();
                          } catch (_) {}
                          await _loadFamilies();
                        },
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(
                            AppSpacing.medium,
                            0,
                            AppSpacing.medium,
                            AppSpacing.large,
                          ),
                          itemCount: _families.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: AppSpacing.small),
                          itemBuilder: (_, index) {
                            final f = _families[index];
                            final subtitleParts = <String>[
                              if (f.area != null && f.area!.isNotEmpty) f.area!,
                              '${f.memberCount} ${f.memberCount == 1 ? 'member' : 'members'}',
                            ];
                            return Material(
                              color: theme.colorScheme.surface,
                              borderRadius:
                                  BorderRadius.circular(AppRadii.card),
                              child: InkWell(
                                borderRadius:
                                    BorderRadius.circular(AppRadii.card),
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        FamilyDetailsScreen(householdId: f.id),
                                  ),
                                ),
                                child: Container(
                                  constraints:
                                      const BoxConstraints(minHeight: 68),
                                  padding: const EdgeInsets.all(
                                      AppSpacing.insideCard),
                                  decoration: BoxDecoration(
                                    borderRadius:
                                        BorderRadius.circular(AppRadii.card),
                                    border: Border.all(
                                        color: theme.colorScheme.outline),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              f.familyName,
                                              style: theme.textTheme.bodyLarge
                                                  ?.copyWith(
                                                      fontWeight:
                                                          FontWeight.w600),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              subtitleParts.join(' • '),
                                              style: theme.textTheme.bodySmall,
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (f.balancePaise > 0)
                                        Text(
                                          CurrencyUtils.formatINR(
                                              f.balancePaise / 100.0),
                                          style: AppTypography.financialFigures
                                              .copyWith(color: lateColor),
                                        )
                                      else
                                        Text(
                                          'Paid',
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(color: doneColor),
                                        ),
                                    ],
                                  ),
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
