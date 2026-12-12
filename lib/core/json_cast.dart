import 'package:flutter/foundation.dart';

/// Convert dynamic JSON to `Map<String, dynamic>` safely.
Map<String, dynamic> asJsonMap(dynamic value, String path) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return Map<String, dynamic>.from(value);
  }
  debugPrint('[json] $path expected Map, got ${value.runtimeType}');
  throw FormatException('JSON $path expected Map, got ${value.runtimeType}');
}

Map<String, dynamic>? asJsonMapOrNull(dynamic value, String path) {
  if (value == null || value == '' || value == false) return null;
  if (value is! Map) {
    debugPrint('[json] $path expected Map or null, got ${value.runtimeType}');
    return null;
  }
  return asJsonMap(value, path);
}

/// Normalize PHP 0-based JSON arrays (`__output=11`) or indexed maps into `Map<String, dynamic>`.
Map<String, dynamic> asJsonIndexedMap(dynamic value, String path) {
  if (value is List) {
    return {for (var i = 0; i < value.length; i++) '$i': value[i]};
  }
  return asJsonMap(value, path);
}

Map<String, dynamic>? asJsonIndexedMapOrNull(dynamic value, String path) {
  if (value == null || value == '' || value == false) return null;
  if (value is! Map && value is! List) {
    debugPrint(
      '[json] $path expected Map/List or null, got ${value.runtimeType}',
    );
    return null;
  }
  return asJsonIndexedMap(value, path);
}

int? asJsonInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}
