import 'package:cloud_firestore/cloud_firestore.dart';

class ServiceOption {
  final String id;
  final String label;
  final String? description;
  final double price;

  ServiceOption({
    required this.id,
    required this.label,
    this.description,
    required this.price,
  });

  factory ServiceOption.fromMap(Map<String, dynamic> map) {
    return ServiceOption(
      id: map['id'] as String? ?? '',
      label: map['label'] as String? ?? '',
      description: map['description'] as String?,
      price: (map['price'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class ServiceStep {
  final String id;
  final String title;
  final String type; // 'single_select', 'multi_select', 'toggle', 'schedule'
  final bool required;
  final double? price;
  final List<String>? appliesTo;
  final List<ServiceOption> options;

  ServiceStep({
    required this.id,
    required this.title,
    required this.type,
    required this.required,
    this.price,
    this.appliesTo,
    required this.options,
  });

  factory ServiceStep.fromMap(Map<String, dynamic> map) {
    final optsList = map['options'] as List<dynamic>? ?? [];
    return ServiceStep(
      id: map['id'] as String? ?? '',
      title: map['title'] as String? ?? '',
      type: map['type'] as String? ?? 'single_select',
      required: map['required'] as bool? ?? false,
      price: (map['price'] as num?)?.toDouble(),
      appliesTo: (map['appliesTo'] as List<dynamic>?)?.cast<String>(),
      options: optsList.map((o) => ServiceOption.fromMap(o as Map<String, dynamic>)).toList(),
    );
  }
}

class ServiceModel {
  final String id;
  final String name;
  final String slug;
  final String icon;
  final bool isActive;
  final double commissionRate;
  final double callOutFee;
  final List<ServiceStep> steps;

  ServiceModel({
    required this.id,
    required this.name,
    required this.slug,
    required this.icon,
    required this.isActive,
    required this.commissionRate,
    required this.callOutFee,
    required this.steps,
  });

  factory ServiceModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    final stepsList = data['steps'] as List<dynamic>? ?? [];
    return ServiceModel(
      id: doc.id,
      name: data['name'] as String? ?? '',
      slug: data['slug'] as String? ?? '',
      icon: data['icon'] as String? ?? '',
      isActive: data['isActive'] as bool? ?? false,
      commissionRate: (data['commissionRate'] as num?)?.toDouble() ?? 0.0,
      callOutFee: (data['callOutFee'] as num?)?.toDouble() ?? 0.0,
      steps: stepsList.map((s) => ServiceStep.fromMap(s as Map<String, dynamic>)).toList(),
    );
  }
}
