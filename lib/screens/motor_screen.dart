import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_state.dart';
import '../theme/app_theme.dart';
import 'motor_service.dart';

class MotorScreen extends StatefulWidget {
  const MotorScreen({super.key});

  @override
  State<MotorScreen> createState() => _MotorScreenState();
}

class _MotorScreenState extends State<MotorScreen> {
  final _service = MotorService();

  bool isLoading = true;
  String? loadError;

  @override
  void initState() {
    super.initState();
    loadMotors();
  }

  Future<void> loadMotors() async {
    setState(() {
      isLoading = true;
      loadError = null;
    });

    final error = await _service.fetchMotors();
    if (!mounted) return;

    setState(() {
      isLoading = false;
      loadError = error;
    });
  }

  void showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  // Gaya field yang seragam (border selalu terlihat, label tidak terpotong)
  InputDecoration _fieldDecoration({
    required String label,
    required IconData icon,
    String? hint,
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
      hintText: hint,
      prefixIcon: Icon(icon),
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

  void showMotorForm({MotorItem? motor}) {
    final nameController = TextEditingController(text: motor?.name ?? '');
    final typeController = TextEditingController(
      text: motor == null ? '' : motor.type.toString(),
    );

    bool saving = false;
    String? errorText;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            Future<void> save() async {
              final name = nameController.text.trim();
              final type = int.tryParse(typeController.text.trim());

              if (name.isEmpty) {
                setDialogState(() => errorText = 'Nama motor wajib diisi');
                return;
              }
              if (type == null || type < 0) {
                setDialogState(
                  () => errorText = 'Tipe motor harus berupa angka',
                );
                return;
              }
              if (type > 65535) {
                setDialogState(
                  () => errorText = 'Tipe motor maksimal 65535',
                );
                return;
              }

              setDialogState(() {
                saving = true;
                errorText = null;
              });

              final error = motor == null
                  ? await _service.addMotor(name: name, type: type)
                  : await _service.updateMotor(
                      motor,
                      name: name,
                      type: type,
                    );

              if (!dialogContext.mounted) return;

              if (error != null) {
                setDialogState(() {
                  saving = false;
                  errorText = error;
                });
                return;
              }

              Navigator.pop(dialogContext);
            }

            return AlertDialog(
              backgroundColor: Theme.of(context).colorScheme.surface,
              surfaceTintColor: Colors.transparent,
              shape: _dialogShape,
              title: Text(motor == null ? 'Tambah Motor' : 'Ubah Motor'),
              content: SizedBox(
                width: 360,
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
                        label: 'Nama motor',
                        icon: Icons.motorcycle,
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: typeController,
                      enabled: !saving,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      onSubmitted: (_) {
                        if (!saving) save();
                      },
                      decoration: _fieldDecoration(
                        label: 'Tipe motor',
                        icon: Icons.tag,
                        hint: 'Contoh: 150',
                      ),
                    ),
                    if (errorText != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        errorText!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ],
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
                  child: saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Simpan'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void deleteMotor(MotorItem motor) {
    showDialog(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: Theme.of(context).colorScheme.surface,
          surfaceTintColor: Colors.transparent,
          shape: _dialogShape,
          title: const Text('Hapus Motor?'),
          content: Text(
            'Motor ${motor.name} akan dihapus. '
            'Riwayat sesi tetap ada.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              onPressed: () async {
                final error = await _service.deleteMotor(motor);

                if (dialogContext.mounted) Navigator.pop(dialogContext);
                if (error != null && mounted) showMessage(error);
              },
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(96, 44),
                backgroundColor: Colors.red.shade700,
                foregroundColor: Colors.white,
              ),
              child: const Text('Hapus'),
            ),
          ],
        );
      },
    );
  }

  // ---------- Tampilan ----------

  Widget _motorCard(MotorItem motor) {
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
        decoration: const BoxDecoration(
          border: Border(
            left: BorderSide(color: AppColors.primary, width: 5),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
        child: Row(
          children: [
            const CircleAvatar(child: Icon(Icons.motorcycle)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    motor.name.toUpperCase(),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Tipe: ${motor.type}',
                    style: TextStyle(
                      fontSize: 13,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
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
                  showMotorForm(motor: motor);
                } else {
                  deleteMotor(motor);
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(List<MotorItem> motors) {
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
                onPressed: loadMotors,
                icon: const Icon(Icons.refresh),
                label: const Text('Coba lagi'),
              ),
            ],
          ),
        ),
      );
    }

    if (motors.isEmpty) {
      return const Center(child: Text('Belum ada data motor.'));
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 90),
      itemCount: motors.length,
      itemBuilder: (context, index) => _motorCard(motors[index]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppState.instance,
      builder: (context, _) {
        final motors = AppState.instance.motors;

        return Scaffold(
          appBar: AppBar(
            title: const Text(
              'DATA MOTOR',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w900,
                fontStyle: FontStyle.italic,
              ),
            ),
            actions: [
              IconButton(
                tooltip: 'Muat ulang',
                onPressed: isLoading ? null : loadMotors,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => showMotorForm(),
            icon: const Icon(Icons.add),
            label: const Text('Tambah Motor'),
          ),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: _buildBody(motors),
            ),
          ),
        );
      },
    );
  }
}