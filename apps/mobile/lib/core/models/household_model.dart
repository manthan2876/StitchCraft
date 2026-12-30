class HouseholdModel {
  final String id;
  final String shopId;
  final String familyName;
  final String? phone;
  final String? address;
  final String? area;
  final int version;
  final int seq;
  final int memberCount;
  final int balancePaise;
  final int createdAt;
  final int updatedAt;
  final int? deletedAt;

  const HouseholdModel({
    required this.id,
    required this.shopId,
    required this.familyName,
    this.phone,
    this.address,
    this.area,
    this.version = 1,
    this.seq = 0,
    this.memberCount = 0,
    this.balancePaise = 0,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  });

  factory HouseholdModel.fromMap(Map<String, dynamic> map) {
    return HouseholdModel(
      id: (map['id'] ?? '').toString(),
      shopId: (map['shop_id'] ?? map['shopId'] ?? '').toString(),
      familyName: (map['family_name'] ?? map['familyName'] ?? '').toString(),
      phone: map['phone']?.toString(),
      address: map['address']?.toString(),
      area: map['area']?.toString(),
      version: (map['version'] as num?)?.toInt() ?? 1,
      seq: (map['seq'] as num?)?.toInt() ?? 0,
      memberCount: (map['member_count'] ?? map['memberCount'] as num?)?.toInt() ?? 0,
      balancePaise: (map['balance_paise'] ?? map['balancePaise'] as num?)?.toInt() ?? 0,
      createdAt: (map['created_at'] is num)
          ? (map['created_at'] as num).toInt()
          : DateTime.now().millisecondsSinceEpoch,
      updatedAt: (map['updated_at'] is num)
          ? (map['updated_at'] as num).toInt()
          : DateTime.now().millisecondsSinceEpoch,
      deletedAt: (map['deleted_at'] is num) ? (map['deleted_at'] as num).toInt() : null,
    );
  }

  Map<String, dynamic> toDbMap({int syncStatus = 1}) => {
        'id': id,
        'shop_id': shopId,
        'family_name': familyName,
        'phone': phone,
        'address': address,
        'area': area,
        'version': version,
        'seq': seq,
        'sync_status': syncStatus,
        'created_at': createdAt,
        'updated_at': updatedAt,
        'deleted_at': deletedAt,
      };
}
