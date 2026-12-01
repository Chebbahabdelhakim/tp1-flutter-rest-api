import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  runApp(const MyApp());
}

final navigatorKey = GlobalKey<NavigatorState>();

// Client HTTP compatible Flutter Web
final http.Client httpClient = http.Client();

// Utilise API_HOST si passé via --dart-define, sinon 192.168.56.1 par défaut
const String apiHost = String.fromEnvironment(
  'API_HOST',
  defaultValue: '192.168.56.1',
);
const String baseUrl = 'https://$apiHost/tp1_api';

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TP1 - REST API Injection',
      navigatorKey: navigatorKey,
      home: const LoginPage(),
    );
  }
}

Future<void> forceLogout({String? message}) async {
  final prefs = await SharedPreferences.getInstance();
  final token = prefs.getString('token') ?? '';

  if (token.isNotEmpty) {
    try {
      await httpClient.post(
        Uri.parse('$baseUrl/logout.php'),
        headers: {'Authorization': 'Bearer $token'},
      );
    } catch (e) {}
  }

  await prefs.clear();
  navigatorKey.currentState?.pushAndRemoveUntil(
    MaterialPageRoute(builder: (context) => LoginPage(infoMessage: message)),
    (route) => false,
  );
}

Future<http.Response?> authenticatedRequest(
  Uri url, {
  String method = 'GET',
}) async {
  final prefs = await SharedPreferences.getInstance();
  final token = prefs.getString('token') ?? '';

  http.Response response;
  final headers = {'Authorization': 'Bearer $token'};

  if (method == 'POST') {
    response = await httpClient.post(url, headers: headers);
  } else {
    response = await httpClient.get(url, headers: headers);
  }

  if (response.statusCode == 401) {
    await forceLogout(
      message: 'Votre session a expiré. Veuillez vous reconnecter.',
    );
    return null;
  }

  return response;
}

// ----------------------------
// Écran 0 : Login
// ----------------------------
class LoginPage extends StatefulWidget {
  final String? infoMessage;

  const LoginPage({super.key, this.infoMessage});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final TextEditingController _userController = TextEditingController();
  final TextEditingController _passController = TextEditingController();
  String _error = '';
  bool _loading = false;

  Future<void> _login() async {
    setState(() {
      _loading = true;
      _error = '';
    });

    final url = Uri.parse('$baseUrl/login.php');

    try {
      final response = await httpClient.post(
        url,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'username': _userController.text,
          'password': _passController.text,
        }),
      );

      final data = jsonDecode(response.body);

      if (response.statusCode == 200) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('token', data['token']);
        await prefs.setString('role', data['role']);
        await prefs.setString('expires_at', data['expires_at']);

        if (!mounted) return;
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (context) => const SearchPage()),
        );
      } else {
        setState(() => _error = data['error'] ?? 'Erreur de connexion');
      }
    } catch (e) {
      setState(() => _error = 'Erreur: $e');
    } finally {
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Connexion')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (widget.infoMessage != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.orange.shade100,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.orange),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.info_outline, color: Colors.orange),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.infoMessage!,
                        style: const TextStyle(color: Colors.black87),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],
            TextField(
              controller: _userController,
              decoration: const InputDecoration(
                labelText: 'Nom d\'utilisateur',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _passController,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Mot de passe',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            if (_error.isNotEmpty)
              Text(_error, style: const TextStyle(color: Colors.red)),
            const SizedBox(height: 8),
            ElevatedButton(
              onPressed: _loading ? null : _login,
              child: _loading
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Se connecter'),
            ),
          ],
        ),
      ),
    );
  }
}

// ----------------------------
// Écran 1 : Recherche (Part 1)
// ----------------------------
class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final TextEditingController _controller = TextEditingController();
  List<dynamic> _products = [];
  bool _loading = false;
  String? _error;
  Timer? _expiryTimer;

  @override
  void initState() {
    super.initState();
    _scheduleAutoLogout();
  }

  @override
  void dispose() {
    _expiryTimer?.cancel();
    super.dispose();
  }

  Future<void> _scheduleAutoLogout() async {
    final prefs = await SharedPreferences.getInstance();
    final expiresAtStr = prefs.getString('expires_at');
    if (expiresAtStr == null) return;

    final expiresAt = DateTime.parse(expiresAtStr);
    final now = DateTime.now();
    final duration = expiresAt.difference(now);

    if (duration.isNegative) {
      await forceLogout(
        message: 'Votre session a expiré. Veuillez vous reconnecter.',
      );
      return;
    }

    _expiryTimer = Timer(duration, () async {
      await forceLogout(
        message: 'Votre session a expiré. Veuillez vous reconnecter.',
      );
    });
  }

  Future<void> _search() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    final term = _controller.text;
    final url = Uri.parse('$baseUrl/search.php?name=$term');

    final response = await authenticatedRequest(url);

    if (response == null) {
      setState(() => _loading = false);
      return;
    }

    if (response.statusCode == 200) {
      setState(() {
        _products = jsonDecode(response.body);
      });
    } else {
      setState(() => _error = 'Erreur serveur: ${response.statusCode}');
    }

    setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Recherche de produits'),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit),
            tooltip: 'Modifier un prix',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const UpdatePricePage(),
                ),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Déconnexion',
            onPressed: () => forceLogout(),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    decoration: const InputDecoration(
                      labelText: 'Nom du produit',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: _search,
                  child: const Text('Chercher'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (_loading) const CircularProgressIndicator(),
            if (_error != null)
              Text(_error!, style: const TextStyle(color: Colors.red)),
            Expanded(
              child: ListView.builder(
                itemCount: _products.length,
                itemBuilder: (context, index) {
                  final p = _products[index];
                  return ListTile(
                    title: Text(p['name']),
                    subtitle: Text('ID: ${p['id']}'),
                    trailing: Text('${p['price']} DA'),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// --------------------------------------
// Écran 2 : Mise à jour du prix (Part 2)
// --------------------------------------
class UpdatePricePage extends StatefulWidget {
  const UpdatePricePage({super.key});

  @override
  State<UpdatePricePage> createState() => _UpdatePricePageState();
}

class _UpdatePricePageState extends State<UpdatePricePage> {
  final TextEditingController _idController = TextEditingController();
  final TextEditingController _priceController = TextEditingController();
  String _result = '';
  bool _loading = false;

  Future<void> _updatePrice() async {
    setState(() => _loading = true);

    final id = _idController.text;
    final price = _priceController.text;
    final url = Uri.parse('$baseUrl/update_price.php?id=$id&price=$price');

    final response = await authenticatedRequest(url);

    if (response == null) {
      setState(() => _loading = false);
      return;
    }

    setState(() {
      _result = response.body;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Mise à jour du prix')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            TextField(
              controller: _idController,
              decoration: const InputDecoration(
                labelText: 'ID du produit',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _priceController,
              decoration: const InputDecoration(
                labelText: 'Nouveau prix',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: _loading ? null : _updatePrice,
              child: _loading
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Mettre à jour'),
            ),
            const SizedBox(height: 16),
            Text(_result),
          ],
        ),
      ),
    );
  }
}