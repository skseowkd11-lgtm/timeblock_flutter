import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

class AuthGate extends StatelessWidget {
  const AuthGate({super.key, required this.signedInAppBuilder});

  final Widget Function(String uid) signedInAppBuilder;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        final user = snapshot.data;
        if (user != null) return signedInAppBuilder(user.uid);

        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'TimeBlock',
          home: snapshot.connectionState == ConnectionState.waiting
              ? const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          )
              : const _AuthPage(),
        );
      },
    );
  }
}

class _AuthPage extends StatefulWidget {
  const _AuthPage({this.registering = false});

  final bool registering;

  @override
  State<_AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<_AuthPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;

    final email = _email.text.trim();
    final password = _password.text;

    if (email.isEmpty || password.isEmpty) {
      setState(() => _error = '이메일과 비밀번호를 입력해 주세요.');
      return;
    }

    if (widget.registering && password != _confirmation.text) {
      setState(() => _error = '비밀번호 확인이 일치하지 않아요.');
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final auth = FirebaseAuth.instance;
      if (widget.registering) {
        await auth.createUserWithEmailAndPassword(
          email: email,
          password: password,
        );
      } else {
        await auth.signInWithEmailAndPassword(
          email: email,
          password: password,
        );
      }
    } on FirebaseAuthException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = switch (error.code) {
          'invalid-email' => '이메일 주소를 확인해 주세요.',
          'weak-password' => '비밀번호를 6자 이상 입력해 주세요.',
          'email-already-in-use' => '이미 가입된 이메일이에요. 로그인해 주세요.',
          'invalid-credential' || 'wrong-password' || 'user-not-found' =>
          '이메일 또는 비밀번호를 확인해 주세요.',
          'network-request-failed' => '인터넷 연결을 확인해 주세요.',
          _ => '요청을 완료하지 못했어요. (${error.code})',
        };
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final registering = widget.registering;

    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: Text(registering ? '회원가입' : 'TimeBlock'),
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                decoration: const InputDecoration(labelText: '이메일'),
              ),
              TextField(
                controller: _password,
                obscureText: true,
                decoration: const InputDecoration(labelText: '비밀번호'),
              ),
              if (registering)
                TextField(
                  controller: _confirmation,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: '비밀번호 확인'),
                ),
              const SizedBox(height: 16),
              if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _busy ? null : _submit,
                child: Text(
                  _busy ? '처리 중…' : (registering ? '가입하기' : '로그인'),
                ),
              ),
              if (!registering)
                TextButton(
                  onPressed: _busy
                      ? null
                      : () {
                    Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) => const _AuthPage(registering: true),
                      ),
                    );
                  },
                  child: const Text('회원가입'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}