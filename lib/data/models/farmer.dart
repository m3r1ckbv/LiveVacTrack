import '../../core/utils/date_utils.dart';

class Farmer {
  const Farmer({
    required this.id,
    required this.fullName,
    required this.barangay,
    required this.areaId,
    this.contactNo,
    this.registeredBy,
    this.createdAt,
    this.animalCount = 0,
  });

  final String id;
  final String fullName;
  final String barangay;
  final String areaId;
  final String? contactNo;
  final String? registeredBy;
  final DateTime? createdAt;

  /// Number of animals registered to this farmer. A counter kept on the
  /// farmer (denormalized): `animals` where farmerId == id is the source of
  /// truth, and adding an animal increments it in the same batch.
  final int animalCount;

  String get initials {
    final List<String> parts =
        fullName.trim().split(RegExp(r'\s+')).where((String p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts.first.substring(0, 1)}${parts.last.substring(0, 1)}'.toUpperCase();
  }

  Farmer copyWith({
    String? fullName,
    String? barangay,
    String? areaId,
    String? contactNo,
  }) {
    return Farmer(
      id: id,
      fullName: fullName ?? this.fullName,
      barangay: barangay ?? this.barangay,
      areaId: areaId ?? this.areaId,
      contactNo: contactNo ?? this.contactNo,
      registeredBy: registeredBy,
      createdAt: createdAt,
      animalCount: animalCount,
    );
  }

  factory Farmer.fromMap(String id, Map<String, dynamic> map) {
    return Farmer(
      id: id,
      fullName: (map['fullName'] as String?) ?? 'Unnamed farmer',
      barangay: (map['barangay'] as String?) ?? '',
      areaId: (map['areaId'] as String?) ?? '',
      contactNo: map['contactNo'] as String?,
      registeredBy: map['registeredBy'] as String?,
      createdAt: dateFromValue(map['createdAt']),
      animalCount: (map['animalCount'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
        'fullName': fullName,
        'barangay': barangay,
        'areaId': areaId,
        if (contactNo != null && contactNo!.isNotEmpty) 'contactNo': contactNo,
        'registeredBy': registeredBy,
        'createdAt': createdAt ?? DateTime.now(),
        'animalCount': animalCount,
      };
}
