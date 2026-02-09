class Vehicle {
  final int? id;
  final String? name;
  final String? plateNumber;
  final String? type;
  final String? status;
  final double? latitude;
  final double? longitude;

  Vehicle({
    this.id,
    this.name,
    this.plateNumber,
    this.type,
    this.status,
    this.latitude,
    this.longitude,
  });

  factory Vehicle.fromJson(Map<String, dynamic> json) {
    return Vehicle(
      id: json['id'] as int?,
      name: json['name'] as String?,
      plateNumber: json['plate_number'] as String?,
      type: json['type'] as String?,
      status: json['status'] as String?,
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'plate_number': plateNumber,
      'type': type,
      'status': status,
      'latitude': latitude,
      'longitude': longitude,
    };
  }
}

class VehicleInfo {
  final int? vehicleId;
  final String? name;
  final String? plateNumber;
  final String? status;
  final double? latitude;
  final double? longitude;
  final double? speed;
  final double? heading;
  final int? timestamp;

  VehicleInfo({
    this.vehicleId,
    this.name,
    this.plateNumber,
    this.status,
    this.latitude,
    this.longitude,
    this.speed,
    this.heading,
    this.timestamp,
  });

  factory VehicleInfo.fromJson(Map<String, dynamic> json) {
    return VehicleInfo(
      vehicleId: json['vehicle_id'] as int?,
      name: json['name'] as String?,
      plateNumber: json['plate_number'] as String?,
      status: json['status'] as String?,
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      speed: (json['speed'] as num?)?.toDouble(),
      heading: (json['heading'] as num?)?.toDouble(),
      timestamp: json['timestamp'] as int?,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'vehicle_id': vehicleId,
      'name': name,
      'plate_number': plateNumber,
      'status': status,
      'latitude': latitude,
      'longitude': longitude,
      'speed': speed,
      'heading': heading,
      'timestamp': timestamp,
    };
  }
}

class VehicleInfoResult {
  final int? totalCount;
  final List<VehicleInfo>? items;

  VehicleInfoResult({this.totalCount, this.items});

  factory VehicleInfoResult.fromJson(Map<String, dynamic> json) {
    List<VehicleInfo>? items;
    final dynamic itemsJson = json['items'];
    if (itemsJson is List) {
      items = <VehicleInfo>[];
      for (final dynamic element in itemsJson) {
        if (element is Map) {
          try {
            items.add(VehicleInfo.fromJson(Map<String, dynamic>.from(element)));
          } catch (_) {}
        }
      }
    }

    return VehicleInfoResult(
      totalCount: json['totalCount'] as int?,
      items: items,
    );
  }
}

class VehicleInfoHistory {
  final int? vehicleId;
  final double? latitude;
  final double? longitude;
  final double? speed;
  final double? heading;
  final int? timestamp;
  final String? status;

  VehicleInfoHistory({
    this.vehicleId,
    this.latitude,
    this.longitude,
    this.speed,
    this.heading,
    this.timestamp,
    this.status,
  });

  factory VehicleInfoHistory.fromJson(Map<String, dynamic> json) {
    return VehicleInfoHistory(
      vehicleId: json['vehicle_id'] as int?,
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      speed: (json['speed'] as num?)?.toDouble(),
      heading: (json['heading'] as num?)?.toDouble(),
      timestamp: json['timestamp'] as int?,
      status: json['status'] as String?,
    );
  }
}

class VehicleInfoHistoryResult {
  final int? totalCount;
  final List<VehicleInfoHistory>? items;

  VehicleInfoHistoryResult({this.totalCount, this.items});

  factory VehicleInfoHistoryResult.fromJson(Map<String, dynamic> json) {
    List<VehicleInfoHistory>? items;
    final dynamic itemsJson = json['items'];
    if (itemsJson is List) {
      items = <VehicleInfoHistory>[];
      for (final dynamic element in itemsJson) {
        if (element is Map) {
          try {
            items.add(VehicleInfoHistory.fromJson(Map<String, dynamic>.from(element)));
          } catch (_) {}
        }
      }
    }

    return VehicleInfoHistoryResult(
      totalCount: json['totalCount'] as int?,
      items: items,
    );
  }
}
