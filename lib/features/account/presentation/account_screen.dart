import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../friends/data/friends_store.dart';
import '../../notifications/data/push_registrar.dart';
import '../../sync/data/position_sync.dart';
import '../data/account_service.dart';

/// Settings → Account: sign in (Google or email), sign out, delete the
/// account. An account is needed only to sync the last read page between
/// devices and for reading friends; everything else in the app works without
/// one and stays on this device.
class AccountScreen extends ConsumerStatefulWidget {
  const AccountScreen({super.key});

  @override
  ConsumerState<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends ConsumerState<AccountScreen> {
  bool _busy = false;

  AccountService get _accounts => ref.read(accountServiceProvider);

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// Runs [body] with the screen marked busy; reports failures.
  Future<void> _run(Future<void> Function() body) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await body();
    } on AccountException catch (e) {
      if (e.error != AccountError.cancelled) _snack(accountErrorText(e.error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signInWithGoogle() =>
      _run(() async => _accounts.signInWithGoogle());

  Future<void> _signInWithEmail() async {
    final result = await showDialog<(String, String, bool)>(
      context: context,
      builder: (_) => const _EmailDialog(),
    );
    if (result == null) return;
    final (email, password, create) = result;
    if (password.isEmpty && !create) {
      await _run(() async {
        await _accounts.sendPasswordReset(email);
        _snack('أُرسل رابط إعادة تعيين كلمة المرور إلى $email.');
      });
      return;
    }
    await _run(() async {
      create
          ? await _accounts.createAccount(email, password)
          : await _accounts.signInWithEmail(email, password);
    });
  }

  Future<void> _signOut() => _run(() async {
    // This device stops receiving the account's pushes first, while the
    // rules still allow it.
    final push = ref.read(pushRegistrarProvider);
    try {
      await push.signOut();
      await _accounts.signOut();
    } finally {
      await push.resume();
    }
  });

  Future<void> _deleteAccount(Account a) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف الحساب؟'),
        content: const Text(
          'يُحذف حسابك وموضع قراءتك المحفوظ في السحابة وقائمة أصدقائك وكل ما شاركته معهم نهائياً. '
          'يبقى وِردك وعلاماتك وكتابتك على هذا الجهاز.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() async {
      // Friends data first, while still signed in (the rules need it):
      // friendships, nudges, challenges, invite code, summary, profile.
      try {
        await ref.read(friendsStoreProvider).deleteAll(a.uid);
      } on FriendsException catch (e) {
        debugPrint('$e');
        _snack(
          'تعذّر حذف بيانات الأصدقاء، فلم يُحذف الحساب. تحقّق من الاتصال ثم أعد المحاولة.',
        );
        return;
      }
      final sync = ref.read(positionSyncProvider);
      final push = ref.read(pushRegistrarProvider);
      try {
        try {
          await sync.erase(a.uid);
          await push.erase(a.uid);
        } on Exception catch (e) {
          debugPrint('$e');
          _snack(
            'تعذّر حذف بياناتك السحابية، فلم يُحذف الحساب. تحقّق من الاتصال ثم أعد المحاولة.',
          );
          return;
        }
        await _accounts.deleteUser(askPassword: _askPassword);
        _snack('حُذف الحساب.');
      } finally {
        // Deletion cancelled or failed: keep syncing.
        sync.resume();
        await push.resume();
      }
    });
  }

  Future<String?> _askPassword() {
    final ctl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('أكّد كلمة المرور'),
        content: TextField(
          controller: ctl,
          obscureText: true,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'كلمة المرور'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctl.text),
            child: const Text('متابعة'),
          ),
        ],
      ),
    ).whenComplete(ctl.dispose);
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(accountProvider).value;
    final available = _accounts.available;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('الحساب'),
        bottom: _busy
            ? const PreferredSize(
                preferredSize: Size.fromHeight(4),
                child: LinearProgressIndicator(),
              )
            : null,
      ),
      body: AbsorbPointer(
        absorbing: _busy,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: const EdgeInsets.only(top: 8, bottom: 32),
              children: [
                if (!available)
                  const ListTile(
                    leading: Icon(Icons.cloud_off_outlined),
                    title: Text('الحسابات غير متاحة في هذه النسخة'),
                    subtitle: Text(
                      'يعمل التطبيق كاملاً بدون حساب. الحساب مطلوب فقط لمزامنة موضع القراءة ومتابعة القراءة مع الأصدقاء.',
                    ),
                  )
                else if (account == null) ...[
                  const ListTile(
                    leading: Icon(Icons.group_outlined),
                    subtitle: Text(
                      'سجّل الدخول لتتابع القراءة من حيث وقفت على أي جهاز، '
                      'ولتشارك وِردك اليومي مع أصدقائك ويتشجّع بعضكم ببعض. '
                      'لا يلزم الحساب لبقية التطبيق، وتبقى علاماتك وكتابتك على جهازك.',
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                    child: FilledButton.icon(
                      onPressed: _signInWithGoogle,
                      icon: const Icon(Icons.account_circle_outlined),
                      label: const Text('المتابعة بحساب Google'),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                    child: OutlinedButton.icon(
                      onPressed: _signInWithEmail,
                      icon: const Icon(Icons.mail_outline),
                      label: const Text('بالبريد الإلكتروني'),
                    ),
                  ),
                ] else ...[
                  ListTile(
                    leading: const Icon(Icons.account_circle),
                    title: Text(
                      account.email ?? 'حساب',
                      textDirection: account.email == null
                          ? null
                          : TextDirection.ltr,
                      textAlign: TextAlign.start,
                    ),
                    subtitle: const Text('مسجّل الدخول'),
                  ),
                  ListTile(
                    leading: const Icon(Icons.logout),
                    title: const Text('تسجيل الخروج'),
                    onTap: _signOut,
                  ),
                  ListTile(
                    leading: Icon(
                      Icons.delete_forever_outlined,
                      color: scheme.error,
                    ),
                    title: Text(
                      'حذف الحساب',
                      style: TextStyle(color: scheme.error),
                    ),
                    onTap: () => _deleteAccount(account),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String accountErrorText(AccountError e) => switch (e) {
  AccountError.network => 'لا يوجد اتصال بالإنترنت.',
  AccountError.wrongCredentials => 'البريد أو كلمة المرور غير صحيحة.',
  AccountError.emailInUse =>
    'هذا البريد مستخدم بحساب آخر. سجّل الدخول بدلاً من ذلك.',
  AccountError.weakPassword => 'كلمة المرور ضعيفة: استخدم 8 أحرف على الأقل.',
  AccountError.invalidEmail => 'البريد الإلكتروني غير صالح.',
  AccountError.tooManyRequests =>
    'محاولات كثيرة. انتظر قليلاً ثم أعد المحاولة.',
  AccountError.unavailable => 'الحسابات غير متاحة في هذه النسخة من التطبيق.',
  AccountError.cancelled || AccountError.unknown => 'تعذّر ذلك. أعد المحاولة.',
};

/// Email sign-in / sign-up form. Pops (email, password, create); an empty
/// password with create == false means "send a reset link".
class _EmailDialog extends StatefulWidget {
  const _EmailDialog();

  @override
  State<_EmailDialog> createState() => _EmailDialogState();
}

class _EmailDialogState extends State<_EmailDialog> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _create = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  bool get _emailOk => RegExp(r'^\S+@\S+\.\S+$').hasMatch(_email.text.trim());

  @override
  Widget build(BuildContext context) {
    final valid = _emailOk && _password.text.length >= (_create ? 8 : 1);
    return AlertDialog(
      title: Text(_create ? 'إنشاء حساب' : 'تسجيل الدخول'),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                textDirection: TextDirection.ltr,
                decoration: const InputDecoration(
                  labelText: 'البريد الإلكتروني',
                ),
                onChanged: (_) => setState(() {}),
              ),
              TextField(
                controller: _password,
                obscureText: true,
                autofillHints: [
                  _create ? AutofillHints.newPassword : AutofillHints.password,
                ],
                decoration: InputDecoration(
                  labelText: 'كلمة المرور',
                  helperText: _create ? '8 أحرف على الأقل' : null,
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: () => setState(() => _create = !_create),
                    child: Text(_create ? 'لدي حساب' : 'حساب جديد'),
                  ),
                  if (!_create)
                    TextButton(
                      onPressed: _emailOk
                          ? () => Navigator.pop(context, (
                              _email.text.trim(),
                              '',
                              false,
                            ))
                          : null,
                      child: const Text('نسيت كلمة المرور'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: valid
              ? () => Navigator.pop(context, (
                  _email.text.trim(),
                  _password.text,
                  _create,
                ))
              : null,
          child: Text(_create ? 'إنشاء' : 'دخول'),
        ),
      ],
    );
  }
}
