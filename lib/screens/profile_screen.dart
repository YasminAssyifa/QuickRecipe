import 'package:flutter/material.dart';
import 'package:quick_recipe/utils/constants.dart';
import 'package:provider/provider.dart';
import 'package:quick_recipe/providers/profile_provider.dart';
import 'package:quick_recipe/widgets/shared_widgets.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _email;

  @override
  void initState() {
    super.initState();
    final profile = context.read<ProfileProvider>();
    _name = TextEditingController(text: profile.name);
    _email = TextEditingController(text: profile.email);
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final account = context.read<ProfileProvider>();
    if (account.busy || !_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final success = await account.save(name: _name.text);
    if (!mounted) return;
    showMessage(
      context,
      success ? 'Profile saved.' : account.error ?? 'Unable to save profile.',
      isError: !success,
    );
  }

  Future<void> _signOut() async {
    final account = context.read<ProfileProvider>();
    if (await showCustomDialog(
              context: context,
              title: 'Sign out?',
              icon: Icons.logout_rounded,
              iconColor: kprimaryColor,
              cancelText: 'Cancel',
              confirmText: 'Sign out',
              content: const Text(
                'You can sign in again anytime.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, color: Colors.black54),
              ),
            ) !=
            true ||
        !mounted) {
      return;
    }
    await account.signOut();
    if (!mounted) return;
    if (account.uid == null) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    } else {
      showMessage(
        context,
        account.error ?? 'Unable to save profile.',
        isError: true,
      );
    }
  }

  Future<void> _deleteAccount() async {
    final account = context.read<ProfileProvider>();

    final password = await showDialog<String>(
      context: context,
      builder: (_) => const _DeleteAccountDialog(),
    );

    if (password == null || !mounted) return;

    final success = await account.deleteAccount(password);

    if (!mounted) return;

    if (success) {
      Navigator.of(context).popUntil((route) => route.isFirst);
      showMessage(context, 'Your account has been deleted.');
    } else {
      showMessage(
        context,
        account.error ?? 'Unable to delete account.',
        isError: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = context.watch<ProfileProvider>();
    return Scaffold(
      backgroundColor: kbackgroundColor,
      appBar: AppBar(
        backgroundColor: kbackgroundColor,
        title: const Text('Profile'),
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Icon(
                Icons.account_circle_outlined,
                size: 80,
                color: kprimaryColor,
              ),
              const SizedBox(height: 24),
              const Text(
                'Your profile',
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                account.username.isEmpty
                    ? 'Manage your account details.'
                    : 'Signed in as @${account.username}',
                style: TextStyle(fontSize: 15, color: Colors.grey.shade600),
              ),
              const SizedBox(height: 28),
              const Text('Name', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              TextFormField(
                controller: _name,
                enabled: !account.busy,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _save(),
                maxLength: 60,
                decoration: InputDecoration(
                  hintText: 'Enter your name',
                  prefixIcon: const Icon(Icons.person_outline),
                  counterText: '',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                validator: (value) => (value ?? '').trim().length < 2
                    ? 'Enter a name with at least 2 characters.'
                    : null,
              ),
              const SizedBox(height: 20),
              const Text(
                'Email',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              // Shown greyed out: the email cannot be changed here.
              TextFormField(
                controller: _email,
                enabled: false,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.email_outlined),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 30),
              SizedBox(
                height: 52,
                child: ElevatedButton(
                  onPressed: account.busy ? null : _save,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kprimaryColor,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: account.busy
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text(
                          'Save profile',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 16),
              TextButton(
                onPressed: account.busy ? null : _signOut,
                child: const Text('Sign out'),
              ),
              // Admin accounts are managed in Firebase, so they cannot delete
              // themselves here.
              if (!account.isAdmin)
                TextButton(
                  onPressed: account.busy ? null : _deleteAccount,
                  style: TextButton.styleFrom(foregroundColor: Colors.red),
                  child: const Text('Delete account'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog();

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  final _password = TextEditingController();

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Delete account?'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Your profile, favorites, fridge, collections and chat history will '
          'be deleted. This cannot be undone.',
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _password,
          obscureText: true,
          autofocus: true,
          decoration: InputDecoration(
            labelText: 'Password',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      ListenableBuilder(
        listenable: _password,
        builder: (context, _) => TextButton(
          onPressed: _password.text.isEmpty
              ? null
              : () => Navigator.pop(context, _password.text),
          style: TextButton.styleFrom(foregroundColor: Colors.red),
          child: const Text('Delete'),
        ),
      ),
    ],
  );
}
