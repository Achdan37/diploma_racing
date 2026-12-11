import 'package:flutter/material.dart';

import '../data/app_state.dart';
import '../theme/app_theme.dart';
import 'auth_service.dart';
import 'login_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final app = AppState.instance;
  final _authService = AuthService();

  late TextEditingController nameController;
  late TextEditingController usernameController;

  final oldPasswordController = TextEditingController();
  final passwordController = TextEditingController();
  final confirmController = TextEditingController();

  bool obscureOld = true;
  bool obscureNew = true;
  bool obscureConfirm = true;
  bool isChangingPassword = false;
  bool isSavingProfile = false;

  @override
  void initState() {
    super.initState();
    nameController = TextEditingController(text: app.currentName);
    usernameController = TextEditingController(text: app.currentUsername);
  }

  @override
  void dispose() {
    nameController.dispose();
    usernameController.dispose();
    oldPasswordController.dispose();
    passwordController.dispose();
    confirmController.dispose();
    super.dispose();
  }

  // ---------- Simpan profil (nama & username) ----------
  Future<void> saveProfile() async {
    final name = nameController.text.trim();
    final username = usernameController.text.trim();

    if (name.isEmpty) {
      showMessage('Nama wajib diisi.');
      return;
    }
    if (name.length > 45) {
      showMessage('Nama maksimal 45 karakter.');
      return;
    }
    if (username.length < 3) {
      showMessage('Username minimal 3 karakter.');
      return;
    }
    if (!RegExp(r'^[A-Za-z0-9_.]+$').hasMatch(username)) {
      showMessage('Username hanya boleh huruf, angka, titik, dan underscore.');
      return;
    }

    final nameChanged = name != app.currentName;
    final usernameChanged = username != app.currentUsername;

    if (!nameChanged && !usernameChanged) {
      showMessage('Belum ada perubahan.');
      return;
    }

    setState(() => isSavingProfile = true);
    final error = await _authService.updateProfile(
      name: nameChanged ? name : null,
      username: usernameChanged ? username : null,
    );
    if (!mounted) return;
    setState(() => isSavingProfile = false);

    if (error != null) {
      showMessage(error);
      return;
    }

    if (usernameChanged) {
      await _logoutAfterChange(
        'Profil berhasil diperbarui. Silakan login dengan username baru.',
      );
      return;
    }

    // Hanya nama yang berubah: tetap login, perbarui judul di atas
    app.updateProfile(name: name);
    setState(() {});
    showMessage('Nama berhasil diperbarui.');
  }

  // ---------- Ganti password (wajib password lama) ----------
  Future<void> changePassword() async {
    final oldPassword = oldPasswordController.text;
    final password = passwordController.text;
    final confirm = confirmController.text;

    if (oldPassword.isEmpty) {
      showMessage('Password lama wajib diisi.');
      return;
    }
    if (password.isEmpty) {
      showMessage('Password baru wajib diisi.');
      return;
    }
    if (password.length < 6) {
      showMessage('Password baru minimal 6 karakter.');
      return;
    }
    if (password != confirm) {
      showMessage('Konfirmasi password tidak sama.');
      return;
    }
    if (password == oldPassword) {
      showMessage('Password baru harus berbeda dari password lama.');
      return;
    }

    setState(() => isChangingPassword = true);
    final error = await _authService.changePassword(
      oldPassword: oldPassword,
      newPassword: password,
    );
    if (!mounted) return;
    setState(() => isChangingPassword = false);

    if (error != null) {
      showMessage(error);
      return;
    }

    oldPasswordController.clear();
    passwordController.clear();
    confirmController.clear();
    await _logoutAfterChange(
      'Password berhasil diganti. Silakan login dengan password baru.',
    );
  }

  // ---------- Logout otomatis setelah ganti username / password ----------
  Future<void> _logoutAfterChange(String message) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    await _authService.logout(); // hapus token

    if (!mounted) return;

    navigator.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  // ---------- Logout ----------
  Future<void> logout() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(ctx).colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: Theme.of(ctx).colorScheme.outlineVariant),
        ),
        title: const Text('Logout'),
        content: const Text('Yakin ingin keluar dari akun ini?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              minimumSize: const Size(96, 44),
              backgroundColor: Colors.red.shade700,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Logout'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    await _authService.logout(); // hapus token

    if (!mounted) return;

    // Kembali ke halaman login dan hapus semua halaman sebelumnya
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  void showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  // ---------- Tampilan ----------

  // Gaya field yang seragam dengan halaman Kelola Akun
  InputDecoration _fieldDecoration({
    required String label,
    required IconData icon,
    Widget? suffixIcon,
    String? helper,
  }) {
    final scheme = Theme.of(context).colorScheme;

    OutlineInputBorder border(Color color, [double width = 1]) {
      return OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: color, width: width),
      );
    }

    return InputDecoration(
      labelText: label,
      helperText: helper,
      helperMaxLines: 2,
      prefixIcon: Icon(icon),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: scheme.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      border: border(scheme.outline),
      enabledBorder: border(scheme.outline),
      disabledBorder: border(scheme.outlineVariant),
      focusedBorder: border(scheme.primary, 2),
      errorBorder: border(scheme.error),
      focusedErrorBorder: border(scheme.error, 2),
    );
  }

  Widget _passwordField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    required bool obscure,
    required VoidCallback onToggle,
  }) {
    return TextField(
      controller: controller,
      enabled: !isChangingPassword,
      obscureText: obscure,
      decoration: _fieldDecoration(
        label: label,
        icon: icon,
        suffixIcon: IconButton(
          onPressed: onToggle,
          icon: Icon(
            obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
          ),
        ),
      ),
    );
  }

  Widget _spinner() {
    return const SizedBox(
      width: 18,
      height: 18,
      child: CircularProgressIndicator(strokeWidth: 2),
    );
  }

  // Kartu seksi dengan aksen garis kiri, sama seperti card Riwayat
  Widget _section({
    required String title,
    String? subtitle,
    required List<Widget> children,
  }) {
    final colors = Theme.of(context).colorScheme;

    return Card(
      color: colors.surface,
      surfaceTintColor: Colors.transparent,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Container(
        decoration: const BoxDecoration(
          border: Border(
            left: BorderSide(color: AppColors.primary, width: 5),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title.toUpperCase(),
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w900,
                fontStyle: FontStyle.italic,
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 12,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 16),
            ...children,
          ],
        ),
      ),
    );
  }

  // Pilihan tema: terang / gelap / ikuti sistem
  Widget _themeSection() {
    return _section(
      title: 'Tampilan',
      subtitle: 'Pilih mode terang atau gelap untuk aplikasi.',
      children: [
        ValueListenableBuilder<ThemeMode>(
          valueListenable: AppTheme.mode,
          builder: (context, mode, _) {
            return SizedBox(
              width: double.infinity,
              child: SegmentedButton<ThemeMode>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: ThemeMode.light,
                    icon: Icon(Icons.light_mode),
                    label: Text('Terang'),
                  ),
                  ButtonSegment(
                    value: ThemeMode.dark,
                    icon: Icon(Icons.dark_mode),
                    label: Text('Gelap'),
                  ),
                  ButtonSegment(
                    value: ThemeMode.system,
                    icon: Icon(Icons.brightness_auto),
                    label: Text('Sistem'),
                  ),
                ],
                selected: {mode},
                onSelectionChanged: (value) =>
                    AppTheme.mode.value = value.first,
              ),
            );
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final displayName = app.currentName.trim().isEmpty
        ? app.currentUsername
        : app.currentName;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'PROFIL',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w900,
            fontStyle: FontStyle.italic,
          ),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // ----- Header -----
                Center(
                  child: Text(
                    displayName,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Center(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      app.currentRole,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),

                // ----- Tampilan (mode terang / gelap) -----
                _themeSection(),
                const SizedBox(height: 14),

                // ----- Ubah profil -----
                _section(
                  title: 'Ubah Profil',
                  children: [
                    TextField(
                      controller: nameController,
                      enabled: !isSavingProfile,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      decoration: _fieldDecoration(
                        label: 'Nama',
                        icon: Icons.badge_outlined,
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: usernameController,
                      enabled: !isSavingProfile,
                      decoration: _fieldDecoration(
                        label: 'Username',
                        icon: Icons.alternate_email,
                        helper:
                            'Mengubah username akan membuat Anda logout otomatis.',
                      ),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      onPressed: isSavingProfile ? null : saveProfile,
                      icon: isSavingProfile ? _spinner() : const Icon(Icons.save),
                      label: const Text('Simpan Perubahan'),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // ----- Ganti password -----
                _section(
                  title: 'Ganti Password',
                  subtitle:
                      'Masukkan password lama untuk membuat password baru.',
                  children: [
                    _passwordField(
                      controller: oldPasswordController,
                      label: 'Password lama',
                      icon: Icons.lock_open,
                      obscure: obscureOld,
                      onToggle: () => setState(() => obscureOld = !obscureOld),
                    ),
                    const SizedBox(height: 16),
                    _passwordField(
                      controller: passwordController,
                      label: 'Password baru',
                      icon: Icons.lock,
                      obscure: obscureNew,
                      onToggle: () => setState(() => obscureNew = !obscureNew),
                    ),
                    const SizedBox(height: 16),
                    _passwordField(
                      controller: confirmController,
                      label: 'Konfirmasi password baru',
                      icon: Icons.lock_reset,
                      obscure: obscureConfirm,
                      onToggle: () =>
                          setState(() => obscureConfirm = !obscureConfirm),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      onPressed: isChangingPassword ? null : changePassword,
                      icon: isChangingPassword ? _spinner() : const Icon(Icons.key),
                      label: const Text('Ganti Password'),
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                // ----- Logout -----
                OutlinedButton.icon(
                  onPressed: logout,
                  icon: const Icon(Icons.logout),
                  label: const Text('Logout'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: scheme.error,
                    side: BorderSide(color: scheme.error),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}