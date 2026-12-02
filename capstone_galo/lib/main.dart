import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'app.dart';
import 'firebase_options.dart';
import 'services/menu_service.dart';
import 'state/student_provider.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final student = StudentProvider();
  await student.load();
  final firestore = await _openDatabase();
  final app = CanteenApp(
    firestore: firestore,
    student: student,
    isDemo: firestore is FakeFirebaseFirestore,
  );
  runApp(app);
}

/// Uses the real Firestore once `flutterfire configure` has generated
/// lib/firebase_options.dart. On a platform that wasn't configured it falls
/// back to an in-memory database with the sample menu, so the app still runs.
/// Demo data is lost when the app restarts.
Future<FirebaseFirestore> _openDatabase() async {
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    debugPrint(
      'Connected to Firebase project '
      '${DefaultFirebaseOptions.currentPlatform.projectId}.',
    );
    return FirebaseFirestore.instance;
  } catch (e) {
    // UnsupportedError: platform not configured. Anything else (e.g. a
    // FirebaseException): still open the app instead of crashing at launch.
    debugPrint('Firebase unavailable ($e): running with in-memory demo data.');
    final demo = FakeFirebaseFirestore();
    await MenuService(demo).seedSampleMenu();
    return demo;
  }
}
