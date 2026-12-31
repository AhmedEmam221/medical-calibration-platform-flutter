import 'package:material_ui/material_ui.dart';

import 'dart:convert';

import 'package:flutter/services.dart';

import 'model.dart';
import 'api.dart';
import 'repository.dart';
import 'common.dart';
import 'demo.dart';
import 'vault.dart';
import 'planner.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final url = demo ? 'demo.v1' : endpoint(base);
    final vault = await Vault.open();
    final stored = await Vault.secure.read(key: 'session.$url');
    runApp(FieldApp(vault, url, stored == null ? null : jsonDecode(stored)));
  } catch (e) {
    runApp(
      MaterialApp(
        theme: theme(),
        home: Scaffold(
          body: Center(
            child: Text(
              e is Fault
                  ? e.code
                  : 'Unable to unlock local storage. Restart to retry.',
            ),
          ),
        ),
      ),
    );
  }
}

class FieldApp extends StatefulWidget {
  final Vault vault;
  final String url;
  final Json? restored;
  const FieldApp(this.vault, this.url, this.restored, {super.key});
  @override
  State<FieldApp> createState() => _FieldAppState();
}

class _FieldAppState extends State<FieldApp> {
  Repository? repo;
  Json? user;
  String? error;
  bool loading = false;
  String get key => 'session.${widget.url}';
  @override
  void initState() {
    super.initState();
    if (widget.restored != null) enter(widget.restored!, Api(widget.url));
  }

  Future<void> enter(Json identity, Api api) async {
    setState(() => loading = true);
    try {
      final id = identity['id'] as int;
      final scope = '${widget.url}|$id';
      await widget.vault.tail;
      final data = await widget.vault.read(scope);
      api.token = identity['token'];
      final next = Repository(
        api,
        id,
        data,
        (s) => widget.vault.write(scope, s),
        simulate: demo,
      );
      api.expired = () {
        if (repo == next) leave(expired: true);
      };
      await Vault.secure.write(key: key, value: jsonEncode(identity));
      setState(() {
        user = identity;
        repo = next;
        error = null;
      });
    } catch (_) {
      setState(() => error = 'Could not open secure storage. Try again.');
    } finally {
      setState(() => loading = false);
    }
  }

  Future<void> leave({bool expired = false, bool reset = false}) async {
    final old = repo!;
    old.closed = true;
    setState(() {
      repo = null;
      loading = true;
      error = expired
          ? 'Session ended. Sign in as ${user!['name']} to recover pending work.'
          : null;
      user = null;
    });
    try {
      await Vault.secure.delete(key: key);
      if (reset && demo) {
        for (int i = 1; i <= people.length; i++) {
          await widget.vault.write('${widget.url}|$i', {});
        }
      }
      if (!expired && !demo) await old.api.post('auth/logout');
    } catch (_) {
      setState(
        () => error = 'Logout could not be confirmed. Check connectivity.',
      );
    } finally {
      old.api.client.close();
      setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    key: ObjectKey(repo),
    theme: theme(),
    debugShowCheckedModeBanner: false,
    title: 'MedCalibrate',

    home: repo != null
        ? Planner(repo!, user!['name'], (reset) => leave(reset: reset))
        : loading
        ? const Scaffold(body: Center(child: CircularProgressIndicator()))
        : Login(widget.url, enter, error),
  );
}

class Login extends StatefulWidget {
  final String url;
  final Future<void> Function(Json, Api) enter;
  final String? error;
  const Login(this.url, this.enter, this.error, {super.key});
  @override
  State<Login> createState() => _LoginState();
}

class _LoginState extends State<Login> {
  final email = TextEditingController(), password = TextEditingController();
  String? error;
  bool waiting = false;
  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> login([int? i]) async {
    if (waiting) return;
    setState(() => waiting = true);
    final api = Api(widget.url);
    try {
      final identity = i == null
          ? await api.login(email.text.trim(), password.text)
          : {'id': i + 1, 'name': people[i]};
      await widget.enter(identity, api);
    } catch (e) {
      api.client.close();
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => waiting = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: navy,
    body: AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'MedCalibrate',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 32,
                      letterSpacing: -1,
                    ),
                  ),
                  const Text(
                    'FIELD ENGINEERING',
                    style: TextStyle(color: mint, letterSpacing: 2),
                  ),
                  gap,
                  diagram('monitor'),
                  gap,
                  panel([
                    if (demo) ...[
                      Align(
                        alignment: Alignment.centerLeft,
                        child: tag('DEMO · OFFLINE SANDBOX'),
                      ),
                      gap,
                      heading('Choose an engineer', 23),
                      gap,
                      const Text(
                        'Fictional visits on this device. No data is sent.',
                      ),
                      gap,
                      for (final (i, name) in people.indexed) ...[
                        FilledButton.icon(
                          onPressed: waiting ? null : () => login(i),
                          icon: const Icon(Icons.person_outline),
                          label: Text(name),
                        ),
                        gap,
                      ],
                    ] else ...[
                      heading('Engineer sign in', 24),
                      gap,
                      TextField(
                        controller: email,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(labelText: 'Email'),
                      ),
                      gap,
                      TextField(
                        controller: password,
                        obscureText: true,
                        onSubmitted: (_) => login(),
                        decoration: const InputDecoration(
                          labelText: 'Password',
                        ),
                      ),
                      gap,
                      FilledButton(
                        onPressed: waiting ? null : () => login(),
                        child: Text(waiting ? 'Signing in…' : 'Sign in'),
                      ),
                      gap,
                      const Text(
                        'First sign in and starting a visit require a connection.',
                      ),
                    ],
                    if (error != null || widget.error != null)
                      Text(
                        error ?? widget.error!,
                        semanticsLabel: error ?? widget.error,
                      ),
                  ]),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
