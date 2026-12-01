class DiscoveredTv {
  const DiscoveredTv({
    required this.ip,
    required this.name,
    required this.model,
    required this.manufacturer,
    required this.location,
    required this.isLgWebOs,
  });

  final String ip;
  final String name;
  final String model;
  final String manufacturer;
  final String location;
  final bool isLgWebOs;

  String get displayTitle {
    if (name.isNotEmpty && name != ip) {
      return name;
    }
    if (model.isNotEmpty) {
      return model;
    }
    return 'Устройство $ip';
  }

  String get subtitle {
    final parts = <String>[ip];
    if (model.isNotEmpty && model != displayTitle) {
      parts.add(model);
    }
    if (manufacturer.isNotEmpty &&
        !displayTitle.toLowerCase().contains(manufacturer.toLowerCase())) {
      parts.add(manufacturer);
    }
    return parts.join(' · ');
  }
}
