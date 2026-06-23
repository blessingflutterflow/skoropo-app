import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/service_model.dart';

class ServiceRepository {
  static final _db = FirebaseFirestore.instance;

  static Future<List<ServiceModel>> getActiveServices() async {
    final snap = await _db.collection('services').where('isActive', isEqualTo: true).get();
    return snap.docs.map((d) => ServiceModel.fromFirestore(d)).toList();
  }

  static Future<ServiceModel?> getService(String id) async {
    final doc = await _db.collection('services').doc(id).get();
    if (!doc.exists) return null;
    return ServiceModel.fromFirestore(doc);
  }

  static Stream<ServiceModel?> getServiceStream(String id) {
    return _db.collection('services').doc(id).snapshots().map((doc) {
      if (!doc.exists) return null;
      return ServiceModel.fromFirestore(doc);
    });
  }
}
