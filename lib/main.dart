import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'screens/role_selection_page.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kIsWeb) {
    await Firebase.initializeApp(
      options: FirebaseOptions(
        apiKey: "AIzaSyBAWwXFMwx_FNLgvI3pD6tvy-x5N8EQ1qA",
        authDomain: "smart-medicine-reminder-2ae74.firebaseapp.com",
        databaseURL: "https://smart-medicine-reminder-2ae74-default-rtdb.asia-southeast1.firebasedatabase.app",
        projectId: "smart-medicine-reminder-2ae74",
        storageBucket: "smart-medicine-reminder-2ae74.firebasestorage.app",
        messagingSenderId: "520562334497",
        appId: "1:520562334497:web:958c51b38cadb29522fc60"
      ) 
    );
  } else {
    await Firebase.initializeApp();
  }   
  
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return  const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: RoleSelectionPage(),
    );
  }
}

