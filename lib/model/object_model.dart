class DetectedObject {
  int? detectedObjectId;
  int? objectId;
  int? age;
  double? score;
  int? objectType;
  double? width;
  double? depth;
  double? height;
  double? positionX;
  double? positionY;
  double? positionZ;
  double? orientationHeading;
  double? linearVelocityX;
  double? linearVelocityY;
  double? linearVelocityZ;
  double? rotationRateX;
  double? rotationRateY;
  double? rotationRateZ;
  int? timeStampMs;
  String? createdTs;
  String? updatedTs;

  DetectedObject({
    this.detectedObjectId,
    this.objectId,
    this.age,
    this.score,
    this.objectType,
    this.width,
    this.depth,
    this.height,
    this.positionX,
    this.positionY,
    this.positionZ,
    this.orientationHeading,
    this.linearVelocityX,
    this.linearVelocityY,
    this.linearVelocityZ,
    this.rotationRateX,
    this.rotationRateY,
    this.rotationRateZ,
    this.timeStampMs,
    this.createdTs,
    this.updatedTs,
  });

  DetectedObject.fromJson(Map<String, dynamic> json) {
    detectedObjectId = _parseInt(json['detected_object_id']);
    objectId = _parseInt(json['object_id']);
    age = _parseInt(json['age']);
    score = _parseDouble(json['score']);
    objectType = _parseInt(json['object_type']);
    width = _parseDouble(json['width']);
    depth = _parseDouble(json['depth']);
    height = _parseDouble(json['height']);
    positionX = _parseDouble(json['position_x']);
    positionY = _parseDouble(json['position_y']);
    positionZ = _parseDouble(json['position_z']);
    orientationHeading = _parseDouble(json['orientation_heading']);
    linearVelocityX = _parseDouble(json['linear_velocity_x']);
    linearVelocityY = _parseDouble(json['linear_velocity_y']);
    linearVelocityZ = _parseDouble(json['linear_velocity_z']);
    rotationRateX = _parseDouble(json['rotation_rate_x']);
    rotationRateY = _parseDouble(json['rotation_rate_y']);
    rotationRateZ = _parseDouble(json['rotation_rate_z']);
    timeStampMs = _parseInt(json['time_stamp_ms']);
    createdTs = json['created_ts']?.toString();
    updatedTs = json['updated_ts']?.toString();
  }

  static int? _parseInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return int.tryParse(value.toString());
  }

  static double? _parseDouble(dynamic value) {
    if (value == null) return null;
    if (value is double) return value;
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return double.tryParse(value.toString());
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'detected_object_id': detectedObjectId,
      'object_id': objectId,
      'age': age,
      'score': score,
      'object_type': objectType,
      'width': width,
      'depth': depth,
      'height': height,
      'position_x': positionX,
      'position_y': positionY,
      'position_z': positionZ,
      'orientation_heading': orientationHeading,
      'linear_velocity_x': linearVelocityX,
      'linear_velocity_y': linearVelocityY,
      'linear_velocity_z': linearVelocityZ,
      'rotation_rate_x': rotationRateX,
      'rotation_rate_y': rotationRateY,
      'rotation_rate_z': rotationRateZ,
      'time_stamp_ms': timeStampMs,
      'created_ts': createdTs,
      'updated_ts': updatedTs,
    };
  }
}
