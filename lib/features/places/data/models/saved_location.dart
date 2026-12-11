class SavedLocation {
  const SavedLocation({
    required this.id,
    required this.name,
    required this.subqueue,
    required this.isPrimary,
    this.address,
    this.notificationsEnabled = true,
  });

  factory SavedLocation.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final name = json['name'];
    final subqueue = json['subqueue'];
    final isPrimary = json['isPrimary'];
    final address = json['address'];
    final notificationsEnabled = json['notificationsEnabled'];
    if (id is! String ||
        name is! String ||
        subqueue is! String ||
        isPrimary is! bool ||
        (address != null && address is! String) ||
        (notificationsEnabled != null && notificationsEnabled is! bool)) {
      throw const FormatException('Invalid saved location');
    }

    return SavedLocation(
      id: id,
      name: name,
      subqueue: subqueue,
      isPrimary: isPrimary,
      address: address is String ? address : null,
      notificationsEnabled: notificationsEnabled is bool
          ? notificationsEnabled
          : true,
    );
  }

  final String id;
  final String name;
  final String subqueue;
  final bool isPrimary;
  final String? address;
  final bool notificationsEnabled;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'subqueue': subqueue,
    'isPrimary': isPrimary,
    'address': address,
    'notificationsEnabled': notificationsEnabled,
  };
}
