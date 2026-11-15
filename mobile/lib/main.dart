import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'resident_auth.dart';
import 'resident_sign_in.dart';
import 'resident_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const url = String.fromEnvironment('SUPABASE_URL');
  const key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  if (url.isEmpty && key.isEmpty) {
    runApp(const HulamApp());
    return;
  }

  final endpoint = Uri.tryParse(url);
  SupabaseClient? client;
  if (endpoint != null &&
      endpoint.scheme == 'https' &&
      endpoint.host.isNotEmpty &&
      key.startsWith('sb_publishable_')) {
    await Supabase.initialize(url: url, publishableKey: key);
    client = Supabase.instance.client;
  }
  runApp(HulamApp(client: client, preview: false));
}

class HulamApp extends StatelessWidget {
  const HulamApp({super.key, this.client, this.preview = true});

  final SupabaseClient? client;
  final bool preview;

  @override
  Widget build(BuildContext context) {
    final auth = client?.auth;
    return MaterialApp(
      title: 'HULAM',
      debugShowCheckedModeBanner: false,
      theme: residentTheme(),
      home: preview
          ? const ResidentSignIn()
          : auth == null
          ? const AuthScreen(auth: null, session: null, sessionError: false)
          : StreamBuilder<AuthState>(
              stream: auth.onAuthStateChange,
              builder: (context, snapshot) => AuthScreen(
                auth: auth,
                listingsClient: client,
                session: auth.currentSession,
                sessionError: snapshot.hasError,
              ),
            ),
    );
  }
}
