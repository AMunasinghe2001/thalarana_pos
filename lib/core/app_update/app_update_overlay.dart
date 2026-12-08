import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../theme/app_theme.dart';

const _updateMuted = Color(0xFF65736A);
const _updateSurface = Color(0xFFFFFEFA);
const _updateBorder = Color(0xFFE3E9DF);
const _updateSoftGreen = Color(0xFFE9F4E9);

const _releaseOwner = 'AMunasinghe2001';
const _releaseRepository = 'thalarana_pos';
const _updateChannel = MethodChannel('com.thalarana.thalarana_pos/app_update');

class _AvailableUpdate {
  const _AvailableUpdate({
    required this.versionName,
    required this.versionCode,
    required this.apkUrl,
    required this.sha256,
    required this.notes,
    required this.releaseTag,
  });

  final String versionName;
  final int versionCode;
  final String apkUrl;
  final String sha256;
  final String notes;
  final String releaseTag;
}

/// Checks the public GitHub releases feed and offers a user-confirmed APK update.
class AppUpdateOverlay extends StatefulWidget {
  const AppUpdateOverlay({required this.child, super.key});

  final Widget child;

  @override
  State<AppUpdateOverlay> createState() => _AppUpdateOverlayState();
}

class _AppUpdateOverlayState extends State<AppUpdateOverlay>
    with WidgetsBindingObserver {
  _AvailableUpdate? _update;
  String? _apkPath;
  String? _dismissedTag;
  String? _error;
  double? _downloadProgress;
  bool _checking = false;
  bool _installPermissionRequired = false;
  DateTime? _lastCheck;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_checkForUpdate());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final checked = _lastCheck;
      if (checked == null || DateTime.now().difference(checked).inHours >= 6) {
        unawaited(_checkForUpdate());
      }
    }
  }

  Future<void> _checkForUpdate() async {
    if (!Platform.isAndroid || _checking) return;
    setState(() {
      _checking = true;
      _error = null;
    });
    _lastCheck = DateTime.now();
    try {
      final currentCode = await _updateChannel.invokeMethod<int>(
        'getVersionCode',
      );
      if (currentCode == null) {
        throw const FormatException('Missing app version');
      }
      final response = await http
          .get(
            Uri.https(
              'api.github.com',
              '/repos/$_releaseOwner/$_releaseRepository/releases/latest',
            ),
            headers: const {
              'Accept': 'application/vnd.github+json',
              'X-GitHub-Api-Version': '2022-11-28',
              'User-Agent': 'Thalarana-POS-Updater',
            },
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        throw HttpException('GitHub returned ${response.statusCode}');
      }
      final release = jsonDecode(response.body) as Map<String, dynamic>;
      if (release['draft'] == true || release['prerelease'] == true) {
        throw const FormatException('No stable release available');
      }
      final assets = (release['assets'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList(growable: false);
      final manifestAsset = assets
          .where((asset) => asset['name'] == 'thalarana-update.json')
          .firstOrNull;
      final apkAsset = assets
          .where((asset) => asset['name'] == 'app-release.apk')
          .firstOrNull;
      final checksumAsset = assets
          .where((asset) => asset['name'] == 'app-release.apk.sha256')
          .firstOrNull;
      if (manifestAsset == null || apkAsset == null || checksumAsset == null) {
        throw const FormatException('Release is missing update files');
      }
      final manifestUrl = manifestAsset['browser_download_url'] as String?;
      final apkUrl = apkAsset['browser_download_url'] as String?;
      final checksumUrl = checksumAsset['browser_download_url'] as String?;
      if (manifestUrl == null || apkUrl == null || checksumUrl == null) {
        throw const FormatException('Release download link is missing');
      }
      final manifestResponse = await http
          .get(
            Uri.parse(manifestUrl),
            headers: const {'User-Agent': 'Thalarana-POS-Updater'},
          )
          .timeout(const Duration(seconds: 15));
      final checksumResponse = await http
          .get(
            Uri.parse(checksumUrl),
            headers: const {'User-Agent': 'Thalarana-POS-Updater'},
          )
          .timeout(const Duration(seconds: 15));
      if (manifestResponse.statusCode != 200 ||
          checksumResponse.statusCode != 200) {
        throw HttpException('Could not read release update files');
      }
      final manifest =
          jsonDecode(manifestResponse.body) as Map<String, dynamic>;
      final versionCode = (manifest['versionCode'] as num?)?.toInt();
      final versionName = manifest['versionName'] as String?;
      final checksum = (manifest['sha256'] as String?)?.toLowerCase();
      final checksumAssetValue = checksumResponse.body
          .trim()
          .split(RegExp(r'\s+'))
          .first
          .toLowerCase();
      if (versionCode == null ||
          versionName == null ||
          checksum == null ||
          !RegExp(r'^[a-f0-9]{64}$').hasMatch(checksum) ||
          !RegExp(r'^[a-f0-9]{64}$').hasMatch(checksumAssetValue) ||
          checksumAssetValue != checksum) {
        throw const FormatException('Release manifest is invalid');
      }
      if (!mounted) return;
      setState(() {
        _update = versionCode > currentCode
            ? _AvailableUpdate(
                versionName: versionName,
                versionCode: versionCode,
                apkUrl: apkUrl,
                sha256: checksum,
                notes: (release['body'] as String? ?? '').trim(),
                releaseTag: release['tag_name'] as String? ?? versionName,
              )
            : null;
        if (_update?.releaseTag != _dismissedTag) _dismissedTag = null;
        _lastCheck = DateTime.now();
      });
    } catch (_) {
      // Update checks are best-effort and must not block app startup or sales.
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _downloadUpdate() async {
    final update = _update;
    if (update == null || _downloadProgress != null) return;
    setState(() {
      _downloadProgress = 0;
      _error = null;
    });
    final client = http.Client();
    File? partial;
    try {
      final request = http.Request('GET', Uri.parse(update.apkUrl))
        ..headers['User-Agent'] = 'Thalarana-POS-Updater';
      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 30));
      if (response.statusCode != 200) {
        throw HttpException('APK download failed (${response.statusCode})');
      }
      final directory = await getTemporaryDirectory();
      final updateDirectory = Directory('${directory.path}/updates');
      await updateDirectory.create(recursive: true);
      partial = File('${updateDirectory.path}/app-release.apk.part');
      final output = partial.openWrite();
      var received = 0;
      final total = response.contentLength;
      await for (final chunk in response.stream) {
        output.add(chunk);
        received += chunk.length;
        if (mounted && total != null && total > 0) {
          setState(() => _downloadProgress = received / total);
        }
      }
      await output.flush();
      await output.close();
      final fileHash = await sha256.bind(partial.openRead()).first;
      if (fileHash.toString() != update.sha256) {
        throw const FormatException('Downloaded APK checksum did not match');
      }
      final apk = File('${updateDirectory.path}/app-release.apk');
      if (await apk.exists()) await apk.delete();
      final saved = await partial.rename(apk.path);
      if (!mounted) return;
      setState(() {
        _apkPath = saved.path;
        _downloadProgress = null;
      });
    } catch (_) {
      if (partial != null && await partial.exists()) await partial.delete();
      if (mounted) {
        setState(() {
          _downloadProgress = null;
          _error = 'Download failed. Check your connection and try again.';
        });
      }
    } finally {
      client.close();
    }
  }

  Future<void> _installUpdate() async {
    final path = _apkPath;
    if (path == null) return;
    try {
      final canInstall = await _updateChannel.invokeMethod<bool>(
        'canInstallPackages',
      );
      if (canInstall != true) {
        await _updateChannel.invokeMethod<void>('openInstallSettings');
        if (mounted) setState(() => _installPermissionRequired = true);
        return;
      }
      await _updateChannel.invokeMethod<void>('installApk', {'path': path});
      if (mounted) setState(() => _installPermissionRequired = false);
    } on PlatformException {
      if (mounted) {
        setState(() => _error = 'Could not open Android package installer.');
      }
    }
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      widget.child,
      if (_update != null && _dismissedTag != _update!.releaseTag)
        Positioned(
          left: 14,
          right: 14,
          bottom: 14,
          child: SafeArea(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: _UpdateCard(
                  update: _update!,
                  downloading: _downloadProgress,
                  downloaded: _apkPath != null,
                  permissionRequired: _installPermissionRequired,
                  error: _error,
                  onDismiss: () =>
                      setState(() => _dismissedTag = _update?.releaseTag),
                  onDownload: _downloadUpdate,
                  onInstall: _installUpdate,
                  onRetry: _downloadUpdate,
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

class _UpdateCard extends StatelessWidget {
  const _UpdateCard({
    required this.update,
    required this.downloading,
    required this.downloaded,
    required this.permissionRequired,
    required this.error,
    required this.onDismiss,
    required this.onDownload,
    required this.onInstall,
    required this.onRetry,
  });

  final _AvailableUpdate update;
  final double? downloading;
  final bool downloaded, permissionRequired;
  final String? error;
  final VoidCallback onDismiss, onDownload, onInstall, onRetry;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: _updateSurface,
      elevation: 18,
      shadowColor: const Color(0x33202C24),
      borderRadius: BorderRadius.circular(22),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        decoration: BoxDecoration(
          border: Border.all(color: _updateBorder),
          borderRadius: BorderRadius.circular(22),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: _updateSoftGreen,
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: const Icon(
                    Icons.system_update_alt_rounded,
                    color: AppTheme.posGreen,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Update available · ${update.versionName}',
                    style: const TextStyle(
                      color: Color(0xFF26362E),
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Dismiss update',
                  onPressed: onDismiss,
                  style: IconButton.styleFrom(
                    foregroundColor: _updateMuted,
                    minimumSize: const Size(40, 40),
                    padding: const EdgeInsets.all(8),
                  ),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Text(
              'A new version of Thal Arana POS is ready. Download it to get the latest improvements.',
              style: TextStyle(color: _updateMuted, fontSize: 13, height: 1.4),
            ),
            if (permissionRequired) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF3E7),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 18,
                      color: Color(0xFFB85B1B),
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Allow installs from Thal Arana POS in Android settings, then return and tap Install.',
                        style: TextStyle(
                          color: Color(0xFF78441F),
                          fontSize: 12,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (error != null) ...[
              const SizedBox(height: 10),
              Text(
                error!,
                style: const TextStyle(
                  color: Color(0xFF9B351B),
                  fontSize: 12,
                  height: 1.35,
                ),
              ),
            ],
            if (downloading != null) ...[
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: LinearProgressIndicator(
                  value: downloading,
                  minHeight: 6,
                  backgroundColor: _updateSoftGreen,
                  color: AppTheme.posGreen,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                downloading! > 0
                    ? 'Downloading ${(downloading! * 100).round()}%'
                    : 'Preparing download…',
                style: const TextStyle(color: _updateMuted, fontSize: 12),
              ),
            ] else ...[
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: onDismiss,
                    style: TextButton.styleFrom(
                      foregroundColor: _updateMuted,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                    child: const Text('Later'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: downloaded
                        ? onInstall
                        : (error == null ? onDownload : onRetry),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.posGreen,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(0, 46),
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: Icon(
                      downloaded
                          ? Icons.install_mobile_rounded
                          : Icons.download_rounded,
                      size: 19,
                    ),
                    label: Text(
                      downloaded ? 'Install update' : 'Download update',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
