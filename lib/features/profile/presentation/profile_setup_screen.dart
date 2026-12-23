import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../app/router/route_names.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../core/database/audit.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/money/money.dart';
import '../../authentication/application/session_controller.dart';
import '../../authentication/domain/credential_service.dart';
import '../data/profile_repository.dart';
import '../../../design_system/components/brand_loader.dart';

const _countries = [
  'Sri Lanka',
  'India',
  'United States',
  'United Kingdom',
  'Japan',
  'Germany',
  'France',
  'Australia',
  'Canada',
  'Other',
];

/// First-run profile setup, or (with [editing]) the Profile settings screen.
class ProfileSetupScreen extends ConsumerStatefulWidget {
  const ProfileSetupScreen({super.key, this.editing = false});
  final bool editing;
  @override
  ConsumerState<ProfileSetupScreen> createState() => _ProfileSetupScreenState();
}

class _ProfileSetupScreenState extends ConsumerState<ProfileSetupScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _showPassword = false;
  bool _hasCredentials = false;
  String? _country;
  Currency _currency = Currency.lkr;
  int _weekStart = DateTime.monday;
  bool _setupLock = false;
  String? _avatar;
  bool _saving = false;
  bool _loaded = false;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    if (widget.editing) {
      ref.read(credentialServiceProvider).hasCredentials().then((v) {
        if (mounted) setState(() => _hasCredentials = v);
      });
    }
  }

  /// The password is required when creating the profile (and when an older
  /// profile has none yet); when it already exists it can be left blank.
  bool get _passwordRequired => !widget.editing || !_hasCredentials;

  Future<void> _pickImage() async {
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 512,
      );
      if (picked == null) return;
      final dir = await getApplicationDocumentsDirectory();
      final dest = p.join(dir.path, 'avatar${p.extension(picked.path)}');
      await File(picked.path).copy(dest);
      if (mounted) setState(() => _avatar = dest);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not choose that image on this device.'),
          ),
        );
      }
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final email = _email.text.trim();
    final creds = ref.read(credentialServiceProvider);
    if (_password.text.isNotEmpty) {
      final had = await creds.hasCredentials();
      await creds.set(email, _password.text);
      await ref
          .read(appDatabaseProvider)
          .auditEvent(
            'security',
            had ? 'recovery_password_changed' : 'recovery_password_set',
          );
    } else {
      await creds.setEmail(email);
    }
    await ref
        .read(profileRepositoryProvider)
        .save(
          name: _name.text.trim(),
          email: email,
          avatarPath: _avatar,
          country: _country,
          currencyCode: _currency.code,
          weekStartDay: _weekStart,
        );
    if (!mounted) return;
    if (widget.editing) {
      ref.invalidate(profileProvider);
      context.pop();
      return;
    }
    if (_setupLock) {
      context.go('${RouteNames.pinSetup}?onboarding=1');
    } else {
      await ref.read(sessionProvider.notifier).completeProfile();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    if (widget.editing && !_loaded) {
      final p = ref.watch(profileProvider).value;
      if (p == null) {
        return Scaffold(
          appBar: AppBar(),
          body: const Center(child: BrandLoader()),
        );
      }
      _loaded = true;
      _name.text = p.name;
      _email.text = p.email ?? '';
      _country = _countries.contains(p.country) ? p.country : null;
      _currency = Currency.byCode(p.currencyCode);
      _weekStart = p.weekStartDay;
      _avatar = p.avatarPath;
    }
    return Scaffold(
      appBar: widget.editing ? AppBar(title: const Text('Profile')) : null,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Form(
              key: _form,
              child: ListView(
                padding: const EdgeInsets.all(AppSpacing.xl),
                children: [
                  Text(
                    widget.editing ? 'Your profile' : 'Set up your profile',
                    style: t.headlineMedium,
                  ),
                  const SizedBox(height: 4),
                  Text('Stored only on this device.', style: t.bodySmall),
                  const SizedBox(height: AppSpacing.xl),
                  Center(
                    child: GestureDetector(
                      onTap: _pickImage,
                      child: Semantics(
                        button: true,
                        label: 'Choose profile picture',
                        child: CircleAvatar(
                          radius: 44,
                          backgroundImage: _avatar == null || kIsWeb
                              ? null
                              : FileImage(File(_avatar!)),
                          child: _avatar == null
                              ? const Icon(Icons.add_a_photo_outlined)
                              : null,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  TextFormField(
                    controller: _name,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(labelText: 'Name'),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Please enter your name'
                        : null,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextFormField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Email',
                      helperText:
                          'Used with your password to recover a forgotten PIN.',
                      helperMaxLines: 2,
                    ),
                    validator: (v) {
                      final s = v?.trim() ?? '';
                      if (s.isEmpty) return 'Please enter your email';
                      return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(s)
                          ? null
                          : 'Enter a valid email';
                    },
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextFormField(
                    controller: _password,
                    obscureText: !_showPassword,
                    autocorrect: false,
                    enableSuggestions: false,
                    keyboardType: TextInputType.visiblePassword,
                    decoration: InputDecoration(
                      labelText: _passwordRequired
                          ? 'Password'
                          : 'New password (leave blank to keep)',
                      helperText:
                          'At least ${CredentialService.minPasswordLength} characters. Kept only as a salted hash on this device.',
                      helperMaxLines: 2,
                      suffixIcon: IconButton(
                        tooltip: _showPassword
                            ? 'Hide password'
                            : 'Show password',
                        icon: Icon(
                          _showPassword
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                        ),
                        onPressed: () =>
                            setState(() => _showPassword = !_showPassword),
                      ),
                    ),
                    validator: (v) {
                      final s = v ?? '';
                      if (s.isEmpty) {
                        return _passwordRequired
                            ? 'Please choose a password'
                            : null;
                      }
                      return s.length < CredentialService.minPasswordLength
                          ? 'Use at least ${CredentialService.minPasswordLength} characters'
                          : null;
                    },
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextFormField(
                    controller: _confirm,
                    obscureText: !_showPassword,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: const InputDecoration(
                      labelText: 'Confirm password',
                    ),
                    validator: (v) => (v ?? '') == _password.text
                        ? null
                        : 'Passwords do not match',
                  ),
                  const SizedBox(height: AppSpacing.md),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: _country,
                    decoration: const InputDecoration(labelText: 'Country'),
                    items: [
                      for (final c in _countries)
                        DropdownMenuItem(value: c, child: Text(c)),
                    ],
                    onChanged: (v) => setState(() => _country = v),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  DropdownButtonFormField<Currency>(
                    isExpanded: true,
                    initialValue: _currency,
                    decoration: const InputDecoration(
                      labelText: 'Primary currency',
                    ),
                    items: [
                      for (final c in Currency.supported)
                        DropdownMenuItem(value: c, child: Text(c.code)),
                    ],
                    onChanged: (v) => setState(() => _currency = v!),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  DropdownButtonFormField<int>(
                    isExpanded: true,
                    initialValue: _weekStart,
                    decoration: const InputDecoration(
                      labelText: 'Week starts on',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: DateTime.monday,
                        child: Text('Monday'),
                      ),
                      DropdownMenuItem(
                        value: DateTime.sunday,
                        child: Text('Sunday'),
                      ),
                      DropdownMenuItem(
                        value: DateTime.saturday,
                        child: Text('Saturday'),
                      ),
                    ],
                    onChanged: (v) => setState(() => _weekStart = v!),
                  ),
                  if (!widget.editing)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Protect with a PIN'),
                      subtitle: const Text(
                        'You can change this later in More.',
                      ),
                      value: _setupLock,
                      onChanged: (v) => setState(() => _setupLock = v),
                    ),
                  const SizedBox(height: AppSpacing.lg),
                  FilledButton(
                    onPressed: _saving ? null : _save,
                    child: Text(
                      widget.editing
                          ? 'Save'
                          : (_setupLock ? 'Continue' : 'Finish'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
