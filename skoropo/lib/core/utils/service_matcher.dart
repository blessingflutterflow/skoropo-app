import '../models/service_model.dart';

class ServiceMatcher {
  /// Matches a natural language input string to an exact Firestore document ID
  static String? identify(String input, List<ServiceModel> activeServices) {
    if (activeServices.isEmpty) return null;

    final lower = input.toLowerCase().trim();

    // 0. Exact match (handles clicks directly from the dynamic bottom sheet pills)
    try {
      final exactMatch = activeServices.firstWhere((svc) => svc.name.toLowerCase() == lower);
      return exactMatch.id;
    } catch (_) {}

    String? intentSlug;

    // 1. Basic keyword intent matching
    if (lower.contains('hair') || lower.contains('barber') || lower.contains('cut')) {
      intentSlug = 'barber';
    } else if (lower.contains('car') && (lower.contains('wash') || lower.contains('clean'))) {
      intentSlug = 'car_wash'; // Check this before laundry, since both can use 'wash'
    } else if (lower.contains('laundry') || lower.contains('wash') || lower.contains('clothes')) {
      intentSlug = 'laundry';
    } else if (lower.contains('clean') || lower.contains('maid') || lower.contains('sweep')) {
      intentSlug = 'cleaning';
    }
    
    // 2. Fallback matching against service names directly
    if (intentSlug == null) {
      for (final svc in activeServices) {
        if (lower.contains(svc.name.toLowerCase())) {
          intentSlug = svc.slug;
          break;
        }
      }
    }

    if (intentSlug == null) return null;

    // 3. Find the actual Firestore document ID that matches this slug
    try {
      final matched = activeServices.firstWhere((svc) => svc.slug == intentSlug);
      return matched.id;
    } catch (_) {
      return null;
    }
  }
}
