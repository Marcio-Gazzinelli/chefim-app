part of '../main.dart';

SupabaseClient get _client => Supabase.instance.client;
void _message(BuildContext c, String text) {
  ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(text)));
}

Future<bool> _confirm(
  BuildContext c,
  String title,
  String text,
  String action,
) async =>
    await showDialog<bool>(
      context: c,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('Agora não'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

Future<String?> _input(
  BuildContext context,
  String title, {
  bool secret = false,
  String initial = '',
}) async {
  var value = initial;
  return showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(title),
      content: TextFormField(
        initialValue: initial,
        autofocus: true,
        obscureText: secret,
        onChanged: (s) => value = s,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(d),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(d, value),
          child: const Text('Continuar'),
        ),
      ],
    ),
  );
}

class _Account {
  static Future<void> logout() async {
    _Plans.clear();
    if (SupabaseCatalogService.isAvailable) {
      await _client.auth.signOut(scope: SignOutScope.local);
    }
  }

  static Future<bool> verify(String pass) async {
    final u = _client.auth.currentUser!;
    try {
      final res = await _client.auth.signInWithPassword(
        email: u.email!,
        password: pass,
      );
      return res.user?.id == u.id;
    } on AuthException {
      return false;
    }
  }

  static Future<AppUser?> restore() async {
    if (!SupabaseCatalogService.isAvailable) return null;
    final u = _client.auth.currentUser;
    if (u == null || u.isAnonymous) return null;
    final db = await DatabaseService.instance.database;
    final rows = await db.query(
      'users',
      where: 'remote_id=?',
      whereArgs: [u.id],
    );
    if (rows.isEmpty) return null;
    return AppUser.fromMap(rows.single);
  }

  static Future<AppUser> enter(
    BuildContext c,
    String email,
    String password, {
    String? name,
  }) async {
    if (!SupabaseCatalogService.isAvailable) {
      throw StateError('Configure o Supabase antes de entrar.');
    }
    final db = await DatabaseService.instance.database;
    final existing = await db.query(
      'users',
      where: 'email=?',
      whereArgs: [email],
    );
    final legacy = existing.isNotEmpty && existing.first['remote_id'] == null;
    if (legacy &&
        !PasswordService.verify(
          password,
          existing.first['password_hash'] as String,
        )) {
      if (!c.mounted) throw StateError('Acesso interrompido.');
      final old = await _input(
        c,
        'Senha antiga para vincular a despensa local',
        secret: true,
      );
      if (old == null ||
          !PasswordService.verify(
            old,
            existing.first['password_hash'] as String,
          )) {
        throw StateError('Não foi possível confirmar a senha local.');
      }
    }
    if (legacy && name == null) {
      if (!c.mounted ||
          !await _confirm(
            c,
            'Migrar conta local',
            'Usar o e-mail e a senha informados na conta online, mantendo seus dados neste aparelho? Se você já tem conta online, tentaremos entrar primeiro.',
            'Continuar',
          )) {
        throw StateError('Migração cancelada.');
      }
    }
    AuthResponse response;
    if (name != null) {
      response = await _client.auth.signUp(
        email: email,
        password: password,
        data: {'name': name},
      );
    } else {
      try {
        response = await _client.auth.signInWithPassword(
          email: email,
          password: password,
        );
      } on AuthException catch (e) {
        if (!legacy || e.code != 'invalid_credentials') rethrow;
        response = await _client.auth.signUp(
          email: email,
          password: password,
          data: {'name': existing.first['name']},
        );
      }
    }
    final u = response.session?.user;
    if (u == null || u.isAnonymous) {
      throw StateError('Confirme seu e-mail antes de entrar.');
    }
    bool move = name != null;
    final guest = await db.query(
      'products',
      where: 'user_id IS NULL',
      limit: 1,
    );
    if (!move && guest.isNotEmpty && c.mounted) {
      move = await _confirm(
        c,
        'Importar despensa?',
        'Transferir os produtos de visitante para esta conta?',
        'Importar',
      );
    }
    if (!c.mounted) throw StateError('Acesso interrompido.');
    return db.transaction((tx) async {
      final rows = await tx.query(
        'users',
        where: 'remote_id=?',
        whereArgs: [u.id],
      );
      final label = (u.userMetadata?['name'] as String?)?.trim();
      final values = <String, Object?>{
        'name': label == null || label.isEmpty ? email.split('@').first : label,
        'email': email,
        'remote_id': u.id,
        'password_hash': 'remote',
      };
      int id;
      if (rows.isNotEmpty || legacy) {
        id = (rows.isNotEmpty ? rows : existing).first['id'] as int;
        await tx.update('users', values, where: 'id=?', whereArgs: [id]);
      } else {
        id = await tx.insert('users', {
          ...values,
          'created_at': DateTime.now().millisecondsSinceEpoch,
        });
      }
      if (move) {
        for (final table in ['products', 'shopping_items', 'saved_recipes']) {
          await tx.update(table, {'user_id': id}, where: 'user_id IS NULL');
        }
      }
      return AppUser.fromMap(
        (await tx.query('users', where: 'id=?', whereArgs: [id])).single,
      );
    });
  }

  static Future<void> recover(BuildContext c, String mail) async {
    final email = (await _input(c, 'E-mail da conta', initial: mail))?.trim();
    if (email == null || email.isEmpty) return;
    try {
      await _client.auth.resetPasswordForEmail(email);
      if (!c.mounted) return;
      final token = await _input(c, 'Código recebido por e-mail');
      if (token == null || !c.mounted) return;
      final pass = await _input(
        c,
        'Nova senha (8 ou mais caracteres)',
        secret: true,
      );
      if (pass == null) return;
      if (pass.length < 8) throw StateError('Senha curta');
      await _client.auth.verifyOTP(
        email: email,
        token: token.trim(),
        type: OtpType.recovery,
      );
      try {
        await _client.auth.updateUser(UserAttributes(password: pass));
      } finally {
        await logout();
      }
      if (c.mounted) _message(c, 'Senha atualizada. Entre com a nova senha.');
    } catch (_) {
      if (c.mounted) {
        _message(
          c,
          'Não foi possível redefinir a senha. Confira o código e a nova senha.',
        );
      }
    }
  }
}

extension _RemoteSession on _ChefimShellState {
  Future<void> authenticatePage(
    BuildContext c,
    String mail,
    String pass, {
    String? fullName,
  }) async {
    try {
      if (!await requestTermsAcceptance(c, mail) || !c.mounted) return;
      final user = await _Account.enter(c, mail, pass, name: fullName);
      if (!c.mounted) {
        await _Account.logout();
        return;
      }
      await startUserSession(user);
      if (!c.mounted) return;
      await _Plans.ensure(c);
      if (c.mounted) Navigator.of(c).popUntil((r) => r.isFirst);
    } catch (e) {
      if (currentUserId == null) {
        try {
          await _Account.logout();
        } catch (_) {}
      }
      if (c.mounted) {
        _message(
          c,
          e is StateError
              ? e.message
              : e is AuthException
              ? switch (e.code) {
                  'invalid_credentials' => 'E-mail ou senha incorretos.',
                  'user_already_exists' => 'Este e-mail já foi cadastrado.',
                  'weak_password' => 'Escolha uma senha mais forte.',
                  'over_email_send_rate_limit' =>
                    'Aguarde antes de solicitar outro e-mail.',
                  _ => 'Confira seu e-mail e sua senha e tente novamente.',
                }
              : 'Não foi possível acessar a conta. Verifique a conexão.',
        );
      }
    }
  }

  Future<void> editName(
    BuildContext c,
    void Function(VoidCallback) refresh,
  ) async {
    final label = (await _input(c, 'Editar nome', initial: name ?? ''))?.trim();
    if (label == null || label.isEmpty) return;
    try {
      await _client.auth.updateUser(UserAttributes(data: {'name': label}));
      final db = await DatabaseService.instance.database;
      await db.update(
        'users',
        {'name': label},
        where: 'id=?',
        whereArgs: [currentUserId],
      );
      if (mounted) _rename(label);
      if (c.mounted) refresh(() {});
      await _Plans.refresh();
    } catch (_) {
      if (c.mounted) _message(c, 'Não foi possível atualizar o nome.');
    }
  }

  Future<bool> authorizeRecipe() async {
    if (currentUserId == null) {
      if (!await _confirm(
            context,
            'Vamos cozinhar juntos?',
            'Entre ou crie uma conta gratuita para gerar até 3 receitas por dia.',
            'Entrar ou criar conta',
          ) ||
          !mounted) {
        return false;
      }
      await open(loginPage());
      if (!mounted || currentUserId == null) return false;
    }
    return _Plans.generation(context);
  }

  Future<void> premiumPage(bool shopping) async {
    if (currentUserId == null) {
      if (!await _confirm(
            context,
            'Recurso premium',
            'Disponível para Cozinheiro e Chefe. Entre para conhecer os planos.',
            'Entrar',
          ) ||
          !mounted) {
        return;
      }
      await open(loginPage());
    }
    if (!mounted || currentUserId == null) return;
    if (await _Plans.permission(
          context,
          shopping ? 'shopping_list' : 'save_recipes',
        ) &&
        mounted) {
      await open(
        shopping
            ? ShoppingListPage(userId: currentUserId)
            : ScaledRecipesPage(userId: currentUserId),
      );
    }
  }
}
