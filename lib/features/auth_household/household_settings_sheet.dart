import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/config/app_env.dart';
import '../../core/database/daos/household_dao.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/update/app_update_service.dart';

class HouseholdSettingsSheet extends ConsumerStatefulWidget {
  const HouseholdSettingsSheet({super.key});

  @override
  ConsumerState<HouseholdSettingsSheet> createState() =>
      _HouseholdSettingsSheetState();
}

class _HouseholdSettingsSheetState
    extends ConsumerState<HouseholdSettingsSheet> {
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _displayNameCtrl = TextEditingController();
  final _inviteCodeCtrl = TextEditingController();
  bool _isSignUp = false;
  bool _obscurePassword = true;
  bool _displayNameLoaded = false;
  String? _loadedForUserId;
  String? _loadedForHouseholdId;
  String? _lastSyncedHouseholdName;
  bool _busy = false;
  String? _statusMsg;

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      final saved = await ref
          .read(appDatabaseProvider)
          .householdDao
          .getMeta(HouseholdDao.metaMemberDisplayName);
      if (mounted &&
          !_displayNameLoaded &&
          saved != null &&
          saved.isNotEmpty &&
          saved != 'Pengelola Utama') {
        _displayNameCtrl.text = saved;
        _displayNameLoaded = true;
      }
    });
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _nameCtrl.dispose();
    _displayNameCtrl.dispose();
    _inviteCodeCtrl.dispose();
    super.dispose();
  }

  Future<void> _runAction(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _statusMsg = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) {
        setState(() => _statusMsg = e.toString());
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _scheduleControllerTextUpdate(
    TextEditingController controller,
    String nextText,
  ) {
    if (controller.text == nextText) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (controller.text != nextText) {
        controller.text = nextText;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final household = ref.watch(activeHouseholdProvider).valueOrNull;
    final members = ref.watch(householdMembersProvider).valueOrNull ?? const [];
    final collab = ref.watch(householdCollabServiceProvider);
    final user = collab.currentUser;

    if (household != null &&
        (_loadedForHouseholdId != household.id ||
            _lastSyncedHouseholdName != household.name)) {
      _lastSyncedHouseholdName = household.name;
      _scheduleControllerTextUpdate(_nameCtrl, household.name);
    }

    if (_loadedForUserId != user?.id || _loadedForHouseholdId != household?.id) {
      _loadedForUserId = user?.id;
      _loadedForHouseholdId = household?.id;
      _displayNameLoaded = false;
      if (user == null) {
        _scheduleControllerTextUpdate(_displayNameCtrl, '');
      }
    }

    if (!_displayNameLoaded && user != null) {
      final matchedMember =
          members.where((m) => m.userId == user.id).firstOrNull;
      if (matchedMember != null && matchedMember.displayName.isNotEmpty) {
        _displayNameLoaded = true;
        _scheduleControllerTextUpdate(
          _displayNameCtrl,
          matchedMember.displayName,
        );
      } else if (members.isNotEmpty) {
        // User has not linked to this cloud household yet: never pre-fill
        // another member's name or generic "Pengelola Utama" into their identity box.
        _displayNameLoaded = true;
      }
    }

    final alreadySyncedMember =
        user != null && members.any((m) => m.userId == user.id);

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          16 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Ruang Keluarga & Kolaborasi', style: textTheme.titleLarge),
              const SizedBox(height: 12),
              if (household != null) ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(household.name, style: textTheme.titleMedium),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.primarySage
                                    .withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                'Kode: ${household.inviteCode}',
                                style: textTheme.bodySmall?.copyWith(
                                  color: AppColors.primarySage,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Mulai periode tiap tanggal ${household.monthStartDay} • ${members.length} anggota terdaftar',
                          style: textTheme.bodySmall,
                        ),
                        if (members.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final m in members)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: (user != null && m.userId == user.id)
                                        ? AppColors.primarySageSoft
                                        : AppColors.lightSurfaceVariant,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: (user != null && m.userId == user.id)
                                          ? AppColors.primarySage
                                              .withValues(alpha: 0.45)
                                          : AppColors.lightBorder,
                                    ),
                                  ),
                                  child: Text(
                                    '${m.displayName} (${user != null && m.userId == user.id ? 'Anda • ' : ''}${m.role == "OWNER" ? "Utama" : "Pasangan"})',
                                    style: textTheme.labelSmall?.copyWith(
                                      color: AppColors.lightTextPrimary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            OutlinedButton.icon(
                              onPressed: () async {
                                await Clipboard.setData(
                                  ClipboardData(text: household.inviteCode),
                                );
                                if (!mounted) return;
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Kode undangan disalin!'),
                                    ),
                                  );
                                }
                              },
                              icon: const Icon(Icons.copy_rounded, size: 16),
                              label: const Text('Salin Kode'),
                            ),
                            const SizedBox(width: 8),
                            TextButton(
                              onPressed: () =>
                                  _showEditHouseholdDialog(context, household.id, household.name, household.monthStartDay),
                              child: const Text('Ubah Nama / Tgl Gajian'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (!collab.isCloudConfigured)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.warningAmber.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'Aplikasi sedang berjalan dalam Mode Offline Lokal penuh. Untuk mengaktifkan kolaborasi real-time antar HP pasangan, tambahkan SUPABASE_URL & SUPABASE_ANON_KEY saat build.',
                    style: textTheme.bodySmall,
                  ),
                )
              else if (user == null) ...[
                Text(
                  'Hubungkan Akun untuk Sinkronisasi Real-Time Pasangan',
                  style: textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Email',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _passCtrl,
                  obscureText: _obscurePassword,
                  decoration: InputDecoration(
                    labelText: 'Password',
                    border: const OutlineInputBorder(),
                    isDense: true,
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                      tooltip: _obscurePassword
                          ? 'Tampilkan password'
                          : 'Sembunyikan password',
                      onPressed: () => setState(
                        () => _obscurePassword = !_obscurePassword,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        onPressed: _busy
                            ? null
                            : () => _runAction(() async {
                                  final restoredId = await collab.signInWithEmail(
                                    email: _emailCtrl.text,
                                    password: _passCtrl.text,
                                    isSignUp: _isSignUp,
                                  );
                                  if (!mounted) return;
                                  if (restoredId != null) {
                                    _displayNameLoaded = false;
                                    _loadedForHouseholdId = null;
                                    _nameCtrl.clear();
                                    ref.invalidate(activeHouseholdIdProvider);
                                    setState(() {
                                      _statusMsg =
                                          'Berhasil masuk & memulihkan data keluarga dari cloud!';
                                    });
                                  } else if (_isSignUp &&
                                      collab.currentUser == null) {
                                    setState(() {
                                      _statusMsg =
                                          'Akun dibuat! Periksa inbox email untuk konfirmasi (atau matikan Confirm email di Supabase Authentication).';
                                    });
                                  } else if (collab.currentUser != null) {
                                    _displayNameLoaded = false;
                                    setState(() {
                                      _statusMsg =
                                          'Berhasil masuk! Ketuk "Sinkronkan Ruang Keluarga Ini ke Cloud" atau masukkan Kode Undangan pasangan.';
                                    });
                                  }
                                }),
                        child: Text(_isSignUp ? 'Daftar Akun' : 'Masuk Cloud'),
                      ),
                    ),
                    TextButton(
                      onPressed: () => setState(() => _isSignUp = !_isSignUp),
                      child: Text(_isSignUp ? 'Sudah punya akun' : 'Daftar baru'),
                    ),
                  ],
                ),
              ] else ...[
                Text(
                  'Masuk sebagai: ${user.email ?? user.id}',
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.safeGreen,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _displayNameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Nama Panggilan Anda di Keluarga',
                          hintText: 'Misal: Ayah / Ibu / Nama Anda',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: (_busy || household == null)
                          ? null
                          : () => _runAction(() async {
                                final nextName = _displayNameCtrl.text.trim();
                                if (nextName.isEmpty) {
                                  setState(() {
                                    _statusMsg =
                                        'Nama panggilan tidak boleh kosong.';
                                  });
                                  return;
                                }
                                await ref
                                    .read(appDatabaseProvider)
                                    .householdDao
                                    .updateMemberDisplayName(
                                      householdId: household.id,
                                      userId: user.id,
                                      displayName: nextName,
                                    );
                                await ref.read(syncServiceProvider).flushOutbox();
                                if (mounted) {
                                  setState(() {
                                    _displayNameLoaded = true;
                                    _statusMsg = alreadySyncedMember
                                        ? 'Nama panggilan "$nextName" disimpan!'
                                        : 'Nama panggilan "$nextName" disiapkan. Ketuk Sinkronkan atau Gabung untuk menyimpan ke cloud.';
                                  });
                                }
                              }),
                      child: const Text('Simpan'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (household != null && !alreadySyncedMember)
                  FilledButton.tonal(
                    onPressed: _busy
                        ? null
                        : () => _runAction(() async {
                              final nameToSave =
                                  _displayNameCtrl.text.trim().isEmpty
                                      ? 'Pengelola Utama'
                                      : _displayNameCtrl.text.trim();
                              await collab.upgradeGuestHouseholdToCloud(
                                currentLocalHouseholdId: household.id,
                                householdName: _nameCtrl.text.isEmpty
                                    ? household.name
                                    : _nameCtrl.text,
                                displayName: nameToSave,
                                monthStartDay: household.monthStartDay,
                              );
                              _displayNameLoaded = false;
                              _loadedForHouseholdId = null;
                              ref.invalidate(activeHouseholdIdProvider);
                              if (mounted) {
                                setState(
                                  () => _statusMsg =
                                      'Data lokal berhasil diunggah & siap kolaborasi!',
                                );
                              }
                            }),
                    child: const Text('Sinkronkan Ruang Keluarga Ini ke Cloud'),
                  )
                else if (household != null && alreadySyncedMember)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primarySageSoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.cloud_done_outlined,
                          size: 18,
                          color: AppColors.safeGreen,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Ruang keluarga terhubung ke cloud',
                            style: textTheme.bodySmall?.copyWith(
                              color: AppColors.safeGreen,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => _runAction(() async {
                                    final sync = ref.read(syncServiceProvider);
                                    await sync.flushOutbox();
                                    await sync.pullFullHouseholdSnapshot(
                                      household.id,
                                    );
                                    if (mounted) {
                                      setState(() {
                                        _statusMsg =
                                            'Sinkronisasi cloud selesai!';
                                      });
                                    }
                                  }),
                          child: const Text('Sinkronkan'),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 12),
                if (!alreadySyncedMember)
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _inviteCodeCtrl,
                          textCapitalization: TextCapitalization.characters,
                          decoration: const InputDecoration(
                            labelText: 'Kode Undangan Pasangan (6 digit)',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: _busy
                            ? null
                            : () => _runAction(() async {
                                  if (_displayNameCtrl.text.trim().isEmpty) {
                                    setState(() {
                                      _statusMsg =
                                          'Isi Nama Panggilan Anda terlebih dahulu sebelum gabung.';
                                    });
                                    return;
                                  }
                                  if (_inviteCodeCtrl.text.trim().isEmpty) {
                                    setState(() {
                                      _statusMsg =
                                          'Masukkan kode undangan 6 digit dari pasangan.';
                                    });
                                    return;
                                  }
                                  await collab.joinByInviteCode(
                                    inviteCode: _inviteCodeCtrl.text,
                                    displayName: _displayNameCtrl.text,
                                  );
                                  _displayNameLoaded = false;
                                  _loadedForHouseholdId = null;
                                  ref.invalidate(activeHouseholdIdProvider);
                                  if (!mounted) return;
                                  Navigator.of(this.context).pop();
                                }),
                        child: const Text('Gabung'),
                      ),
                    ],
                  )
                else
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(bottom: 8),
                    title: Text(
                      'Pindah / Gabung Ruang Keluarga Lain',
                      style: textTheme.bodySmall,
                    ),
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _inviteCodeCtrl,
                              textCapitalization: TextCapitalization.characters,
                              decoration: const InputDecoration(
                                labelText: 'Kode Undangan Baru (6 digit)',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed: _busy
                                ? null
                                : () => _runAction(() async {
                                      if (_displayNameCtrl.text.trim().isEmpty) {
                                        setState(() {
                                          _statusMsg =
                                              'Isi Nama Panggilan Anda terlebih dahulu.';
                                        });
                                        return;
                                      }
                                      await collab.joinByInviteCode(
                                        inviteCode: _inviteCodeCtrl.text,
                                        displayName: _displayNameCtrl.text,
                                      );
                                      _displayNameLoaded = false;
                                      _loadedForHouseholdId = null;
                                      ref.invalidate(activeHouseholdIdProvider);
                                      if (!mounted) return;
                                      Navigator.of(this.context).pop();
                                    }),
                            child: const Text('Gabung'),
                          ),
                        ],
                      ),
                    ],
                  ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => _runAction(() async {
                            await collab.signOut();
                            if (mounted) {
                              setState(() {
                                _displayNameLoaded = false;
                                _loadedForUserId = null;
                                _displayNameCtrl.clear();
                                _statusMsg = 'Berhasil keluar dari akun cloud.';
                              });
                            }
                          }),
                  child: const Text('Keluar Akun Cloud'),
                ),
              ],
              if (_statusMsg != null) ...[
                const SizedBox(height: 10),
                Text(
                  _statusMsg!,
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.primarySage,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.system_update_rounded,
                        color: AppColors.primarySage,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Versi Aplikasi',
                              style: textTheme.titleSmall,
                            ),
                            Text(
                              'v${AppEnv.appVersion} (Build ${AppEnv.appBuildNumber})',
                              style: textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      FilledButton.tonal(
                        onPressed: _busy ? null : () => _checkAppUpdate(context),
                        child: const Text('Cek Update'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _checkAppUpdate(BuildContext context) async {
    await _runAction(() async {
      final info = await AppUpdateService.checkLatestRelease();
      if (!context.mounted) return;

      if (!info.hasUpdate) {
        setState(() {
          _statusMsg =
              'Aplikasi sudah versi terbaru (v${info.currentVersion}).';
        });
        return;
      }

      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => _InAppUpdateDialog(info: info),
      );
    });
  }

  Future<void> _showEditHouseholdDialog(
    BuildContext context,
    String householdId,
    String currentName,
    int currentStartDay,
  ) async {
    final nameCtrl = TextEditingController(text: currentName);
    var startDay = currentStartDay;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Pengaturan Keluarga'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nama Keluarga',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: startDay,
                decoration: const InputDecoration(
                  labelText: 'Tanggal Mulai Siklus Bulanan (Gajian)',
                  border: OutlineInputBorder(),
                ),
                items: List.generate(
                  28,
                  (i) => DropdownMenuItem(
                    value: i + 1,
                    child: Text('Setiap tanggal ${i + 1}'),
                  ),
                ),
                onChanged: (v) {
                  if (v != null) setDialogState(() => startDay = v);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty) return;
                await ref.read(appDatabaseProvider).householdDao.updateHouseholdSettings(
                      householdId: householdId,
                      name: nameCtrl.text,
                      monthStartDay: startDay,
                    );
                await ref.read(syncServiceProvider).flushOutbox();
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );
  }
}

class _InAppUpdateDialog extends StatefulWidget {
  const _InAppUpdateDialog({required this.info});

  final AppUpdateInfo info;

  @override
  State<_InAppUpdateDialog> createState() => _InAppUpdateDialogState();
}

class _InAppUpdateDialogState extends State<_InAppUpdateDialog> {
  bool _downloading = false;
  bool _cancelled = false;
  bool _needsPermission = false;
  int _receivedBytes = 0;
  int _totalBytes = 0;
  String? _downloadedApkPath;
  String? _errorMsg;

  Future<void> _startDownloadAndInstall() async {
    final apkUrl = widget.info.downloadUrl;
    if (apkUrl == null || apkUrl.isEmpty) {
      await AppUpdateService.launchFallbackUrl(widget.info);
      if (mounted) Navigator.of(context).pop();
      return;
    }

    setState(() {
      _downloading = true;
      _cancelled = false;
      _needsPermission = false;
      _errorMsg = null;
      _receivedBytes = 0;
      _totalBytes = 0;
    });

    try {
      final path = await AppUpdateService.downloadApkWithProgress(
        url: apkUrl,
        isCancelled: () => _cancelled,
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _receivedBytes = received;
            _totalBytes = total;
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _downloadedApkPath = path;
      });
      await _triggerInstall(path);
    } catch (e) {
      if (!mounted) return;
      if (_cancelled) {
        await AppUpdateService.cleanupCachedInstallers();
        if (mounted) Navigator.of(context).pop();
        return;
      }
      setState(() {
        _downloading = false;
        _errorMsg = 'Gagal mengunduh update: $e';
      });
    }
  }

  Future<void> _triggerInstall(String path) async {
    try {
      final res = await AppUpdateService.installApk(path);
      if (!mounted) return;
      if (res == ApkInstallResult.needPermission) {
        setState(() => _needsPermission = true);
      } else {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMsg = 'Gagal membuka installer: $e');
    }
  }

  Future<void> _cancelAndCleanup() async {
    _cancelled = true;
    await AppUpdateService.cleanupCachedInstallers();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final progress = _totalBytes > 0
        ? (_receivedBytes / _totalBytes).clamp(0.0, 1.0)
        : null;
    final pctText = progress != null
        ? '${(progress * 100).toStringAsFixed(0)}%'
        : AppUpdateService.formatBytesMb(_receivedBytes);

    return AlertDialog(
      title: Text('Update Tersedia • v${widget.info.latestVersion}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Versi terpasang: v${widget.info.currentVersion}'
              '${widget.info.apkSizeBytes != null ? ' • Unduhan ${AppUpdateService.formatBytesMb(widget.info.apkSizeBytes!)}' : ''}',
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            if (_downloading) ...[
              Text(
                'Mengunduh pembaruan di dalam aplikasi... $pctText',
                style: textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 8,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _totalBytes > 0
                    ? '${AppUpdateService.formatBytesMb(_receivedBytes)} / ${AppUpdateService.formatBytesMb(_totalBytes)}'
                    : AppUpdateService.formatBytesMb(_receivedBytes),
                style: textTheme.bodySmall,
              ),
            ] else if (_needsPermission && _downloadedApkPath != null) ...[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.sunnyGoldSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'Aktifkan "Izinkan dari sumber ini" pada setelan Android yang terbuka, lalu kembali ke sini dan tekan Pasang Sekarang. File installer akan otomatis dihapus setelah selesai.',
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.lightTextPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ] else ...[
              if (widget.info.releaseNotes.trim().isNotEmpty)
                Text(widget.info.releaseNotes.trim()),
              const SizedBox(height: 8),
              Text(
                'File update akan menimpa versi lama secara efisien dan installer sementara otomatis dihapus setelah selesai agar memori HP tetap lega.',
                style: textTheme.bodySmall,
              ),
            ],
            if (_errorMsg != null) ...[
              const SizedBox(height: 10),
              Text(
                _errorMsg!,
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.overTerracotta,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _cancelAndCleanup,
          child: const Text('Batal'),
        ),
        if (!_needsPermission)
          TextButton(
            onPressed: () async {
              _cancelled = true;
              await AppUpdateService.launchFallbackUrl(widget.info);
              if (context.mounted) Navigator.of(context).pop();
            },
            child: const Text('Lewat Browser'),
          ),
        if (_needsPermission && _downloadedApkPath != null)
          FilledButton.icon(
            onPressed: () => _triggerInstall(_downloadedApkPath!),
            icon: const Icon(Icons.install_mobile_rounded, size: 18),
            label: const Text('Pasang Sekarang'),
          )
        else if (!_downloading)
          FilledButton.icon(
            onPressed: _startDownloadAndInstall,
            icon: const Icon(Icons.system_update_rounded, size: 18),
            label: const Text('Update Sekarang'),
          ),
      ],
    );
  }
}
