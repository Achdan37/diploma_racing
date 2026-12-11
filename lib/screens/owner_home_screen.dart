import 'package:flutter/material.dart';

import '../data/app_state.dart';
import '../theme/app_theme.dart';
import 'account_service.dart';
import 'history_screen.dart';
import 'profile_screen.dart';

class OwnerHomeScreen extends StatefulWidget {
  const OwnerHomeScreen({super.key});

  @override
  State<OwnerHomeScreen> createState() => _OwnerHomeScreenState();
}

class _OwnerHomeScreenState extends State<OwnerHomeScreen> {
  int selectedIndex = 0;

  final pages = const [HistoryScreen(), ManageAccountScreen(), ProfileScreen()];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: pages[selectedIndex],
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: selectedIndex,
        type: BottomNavigationBarType.fixed,
        onTap: (index) {
          setState(() {
            selectedIndex = index;
          });
        },
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.history), label: 'Riwayat'),
          BottomNavigationBarItem(
            icon: Icon(Icons.manage_accounts),
            label: 'Akun',
          ),
          BottomNavigationBarItem(icon: Icon(Icons.person), label: 'Profil'),
        ],
      ),
    );
  }
}

class ManageAccountScreen extends StatefulWidget {
  const ManageAccountScreen({super.key});

  @override
  State<ManageAccountScreen> createState() => _ManageAccountScreenState();
}

class _ManageAccountScreenState extends State<ManageAccountScreen> {
  final _service = AccountService();

  bool isLoading = true;
  String? loadError;

  @override
  void initState() {
    super.initState();
    loadAccounts();
  }

  Future<void> loadAccounts() async {
    setState(() {
      isLoading = true;
      loadError = null;
    });

    final error = await _service.fetchAccounts();
    if (!mounted) return;

    setState(() {
      isLoading = false;
      loadError = error;
    });
  }

  void showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  // Gaya field yang seragam (border selalu terlihat)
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

  // Bentuk dialog yang seragam dengan card
  ShapeBorder get _dialogShape => RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      );

  Widget _errorText(String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Text(
        text,
        style: TextStyle(
          color: Theme.of(context).colorScheme.error,
          fontSize: 13,
        ),
      ),
    );
  }

  Widget _savingIndicator() {
    return const SizedBox(
      width: 18,
      height: 18,
      child: CircularProgressIndicator(strokeWidth: 2),
    );
  }

  // ---------- Tambah / Ubah akun ----------
  // account == null -> mode tambah, account != null -> mode ubah
  void showAccountForm({MechanicAccount? account}) {
    final isEdit = account != null;

    final nameController = TextEditingController(text: account?.name ?? '');
    final usernameController =
        TextEditingController(text: account?.username ?? '');
    final passwordController = TextEditingController();
    final oldPasswordController = TextEditingController();

    bool saving = false;
    bool obscure = true;
    String? errorText;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            Future<void> save() async {
              final name = nameController.text.trim();
              final username = usernameController.text.trim();
              final password = passwordController.text;
              final oldPassword = oldPasswordController.text;

              if (name.isEmpty || username.isEmpty) {
                setDialogState(
                  () => errorText = 'Nama dan username wajib diisi.',
                );
                return;
              }
              if (name.length > 45) {
                setDialogState(() => errorText = 'Nama maksimal 45 karakter.');
                return;
              }
              if (username.length > 50) {
                setDialogState(
                  () => errorText = 'Username maksimal 50 karakter.',
                );
                return;
              }
              if (!isEdit && password.length < 6) {
                setDialogState(() => errorText = 'Password minimal 6 karakter.');
                return;
              }
              if (isEdit && password.isNotEmpty) {
                if (oldPassword.isEmpty) {
                  setDialogState(
                    () => errorText = 'Password lama wajib diisi.',
                  );
                  return;
                }
                if (password.length < 6) {
                  setDialogState(
                    () => errorText = 'Password baru minimal 6 karakter.',
                  );
                  return;
                }
              }

              setDialogState(() {
                saving = true;
                errorText = null;
              });

              String? error;
              if (isEdit) {
                // Cek password lebih dulu: kalau password lama salah,
                // nama dan username tidak ikut berubah.
                if (password.isNotEmpty) {
                  error = await _service.resetPassword(
                    account,
                    oldPassword: oldPassword,
                    newPassword: password,
                  );
                }
                if (error == null) {
                  error = await _service.updateAccount(
                    account,
                    name: name,
                    username: username,
                  );
                }
              } else {
                error = await _service.addAccount(
                  name: name,
                  username: username,
                  password: password,
                );
              }

              if (!dialogContext.mounted) return;

              if (error != null) {
                setDialogState(() {
                  saving = false;
                  errorText = error;
                });
                return;
              }

              Navigator.pop(dialogContext);
              if (mounted) {
                showMessage(
                  isEdit
                      ? 'Akun berhasil diubah.'
                      : 'Akun berhasil ditambahkan.',
                );
              }
            }

            return AlertDialog(
              backgroundColor: Theme.of(context).colorScheme.surface,
              surfaceTintColor: Colors.transparent,
              shape: _dialogShape,
              title: Text(isEdit ? 'Ubah Akun Mekanik' : 'Tambah Akun Mekanik'),
              content: SizedBox(
                width: 360,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 4),
                      TextField(
                        controller: nameController,
                        enabled: !saving,
                        textInputAction: TextInputAction.next,
                        decoration: _fieldDecoration(
                          label: 'Nama',
                          icon: Icons.badge_outlined,
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: usernameController,
                        enabled: !saving,
                        textInputAction: TextInputAction.next,
                        decoration: _fieldDecoration(
                          label: 'Username',
                          icon: Icons.alternate_email,
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (isEdit) ...[
                        TextField(
                          controller: oldPasswordController,
                          enabled: !saving,
                          obscureText: obscure,
                          textInputAction: TextInputAction.next,
                          decoration: _fieldDecoration(
                            label: 'Password lama',
                            icon: Icons.lock_outline,
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                      TextField(
                        controller: passwordController,
                        enabled: !saving,
                        obscureText: obscure,
                        decoration: _fieldDecoration(
                          label: isEdit ? 'Password baru' : 'Password',
                          icon: Icons.lock,
                          helper:
                              isEdit ? 'Kosongkan jika tidak diganti' : null,
                          suffixIcon: IconButton(
                            onPressed: () =>
                                setDialogState(() => obscure = !obscure),
                            icon: Icon(
                              obscure
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                      ),
                      if (errorText != null) _errorText(errorText!),
                    ],
                  ),
                ),
              ),
              actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
              actions: [
                TextButton(
                  onPressed: saving ? null : () => Navigator.pop(dialogContext),
                  child: const Text('Batal'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size(96, 44),
                  ),
                  onPressed: saving ? null : save,
                  child: saving ? _savingIndicator() : const Text('Simpan'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // ---------- Hapus ----------
  void deleteAccount(MechanicAccount account) {
    bool deleting = false;
    String? errorText;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            Future<void> confirmDelete() async {
              setDialogState(() {
                deleting = true;
                errorText = null;
              });

              final error = await _service.deleteAccount(account);

              if (!dialogContext.mounted) return;

              if (error != null) {
                setDialogState(() {
                  deleting = false;
                  errorText = error;
                });
                return;
              }

              Navigator.pop(dialogContext);
              if (mounted) showMessage('Akun berhasil dihapus.');
            }

            return AlertDialog(
              backgroundColor: Theme.of(context).colorScheme.surface,
              surfaceTintColor: Colors.transparent,
              shape: _dialogShape,
              title: const Text('Hapus Akun?'),
              content: SizedBox(
                width: 360,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Akun ${_displayName(account)} (@${account.username}) '
                      'akan dihapus permanen beserta seluruh riwayat sesinya. '
                      'Motor yang ditambahkan akun ini tetap ada. '
                      'Tindakan ini tidak bisa dibatalkan.\n\n'
                      'Kalau hanya ingin mencabut akses sementara, '
                      'gunakan saklar Status Akun untuk menonaktifkan.',
                    ),
                    if (errorText != null) _errorText(errorText!),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: deleting ? null : () => Navigator.pop(dialogContext),
                  child: const Text('Batal'),
                ),
                ElevatedButton(
                  onPressed: deleting ? null : confirmDelete,
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size(96, 44),
                    backgroundColor: Colors.red.shade700,
                    foregroundColor: Colors.white,
                  ),
                  child: deleting ? _savingIndicator() : const Text('Hapus'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> toggleAccount(MechanicAccount account) async {
    final error = await _service.toggleAccount(account);
    if (error != null && mounted) showMessage(error);
  }

  // Kalau nama kosong di database, tampilkan username
  String _displayName(MechanicAccount account) {
    return account.name.trim().isEmpty ? account.username : account.name;
  }

  // ---------- Tampilan ----------

  Widget _accountCard(MechanicAccount account) {
    final colors = Theme.of(context).colorScheme;

    return Card(
      color: colors.surface,
      surfaceTintColor: Colors.transparent,
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(
              color: account.active ? AppColors.primary : colors.outline,
              width: 5,
            ),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
        child: Row(
          children: [
            CircleAvatar(
              child: Icon(account.active ? Icons.person : Icons.person_off),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _displayName(account),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    '@${account.username}',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Chip(
                    label: Text(account.active ? 'Aktif' : 'Nonaktif'),
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    labelStyle: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            Switch(
              value: account.active,
              onChanged: (_) => toggleAccount(account),
            ),
            PopupMenuButton<String>(
              color: colors.surface,
              surfaceTintColor: Colors.transparent,
              elevation: 4,
              position: PopupMenuPosition.under,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: colors.outlineVariant),
              ),
              itemBuilder: (context) => [
                const PopupMenuItem(value: 'edit', child: Text('Ubah')),
                PopupMenuItem(
                  value: 'delete',
                  child: Text('Hapus', style: TextStyle(color: colors.error)),
                ),
              ],
              onSelected: (value) {
                if (value == 'edit') {
                  showAccountForm(account: account);
                } else {
                  deleteAccount(account);
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(List<MechanicAccount> accounts) {
    if (isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, size: 48, color: Colors.grey),
              const SizedBox(height: 12),
              Text(loadError!, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: loadAccounts,
                icon: const Icon(Icons.refresh),
                label: const Text('Coba lagi'),
              ),
            ],
          ),
        ),
      );
    }

    if (accounts.isEmpty) {
      return const Center(child: Text('Belum ada akun mekanik.'));
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 90),
      itemCount: accounts.length,
      itemBuilder: (context, index) => _accountCard(accounts[index]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppState.instance,
      builder: (context, _) {
        final accounts = AppState.instance.accounts;

        return Scaffold(
          appBar: AppBar(
            title: const Text(
              'KELOLA AKUN',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w900,
                fontStyle: FontStyle.italic,
              ),
            ),
            actions: [
              IconButton(
                tooltip: 'Muat ulang',
                onPressed: isLoading ? null : loadAccounts,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => showAccountForm(),
            icon: const Icon(Icons.person_add),
            label: const Text('Tambah Akun'),
          ),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: _buildBody(accounts),
            ),
          ),
        );
      },
    );
  }
}