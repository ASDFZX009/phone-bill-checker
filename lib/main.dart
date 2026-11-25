import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'admin_home.dart';
import 'admin_login.dart';
import 'config.dart';
import 'user_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: supabaseUrl, anonKey: supabaseKey);
  runApp(const PhoneBillApp());
}

class PhoneBillApp extends StatelessWidget {
  const PhoneBillApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF0F766E);
    return MaterialApp(
      title: 'เช็กบิลมือถือ',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: seed),
        scaffoldBackgroundColor: const Color(0xFFF4F7F6),
        cardTheme: const CardThemeData(elevation: 0, margin: EdgeInsets.zero),
        inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
      ),
      home: const HomeShell(),
    );
  }
}

class HomeShell extends StatelessWidget {
  const HomeShell({super.key});

  void _openAdmin(BuildContext context) {
    final loggedIn = Supabase.instance.client.auth.currentSession != null;
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => loggedIn ? const AdminHome() : const AdminLoginPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Row(children: [
          Icon(Icons.phone_iphone),
          SizedBox(width: 8),
          Text('เช็กบิลมือถือ', style: TextStyle(fontWeight: FontWeight.bold)),
        ]),
        actions: [
          TextButton.icon(
            onPressed: () => _openAdmin(context),
            icon: const Icon(Icons.admin_panel_settings_outlined),
            label: const Text('Admin'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: const UserPage(),
    );
  }
}
