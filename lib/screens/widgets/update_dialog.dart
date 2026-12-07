import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/theme/app_typography.dart';
import '../../core/services/storage_service.dart';
import '../../core/services/update_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/arabic_numbers.dart';
import '../../models/app_update_info.dart';

class UpdateDialog extends StatefulWidget {
  final AppUpdateInfo updateInfo;
  final VoidCallback? onSkipped;

  const UpdateDialog({
    super.key,
    required this.updateInfo,
    this.onSkipped,
  });

  static Future<void> show(
    BuildContext context,
    AppUpdateInfo updateInfo, {
    VoidCallback? onSkipped,
  }) {
    return showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) => UpdateDialog(
        updateInfo: updateInfo,
        onSkipped: onSkipped,
      ),
    );
  }

  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog> {
  bool _isDownloading = false;
  bool _isCancelled = false;
  int _receivedBytes = 0;
  int _totalBytes = 0;
  String? _downloadedPath;
  String? _downloadedSha256;
  bool? _sha256Verified;
  String? _downloadError;

  @override
  void dispose() {
    _isCancelled = true;
    super.dispose();
  }

  UpdateAsset? get _bestAsset =>
      UpdateService.pickBestAssetForPlatform(widget.updateInfo);

  Future<void> _startDownloadOrOpen() async {
    final asset = _bestAsset;
    if (asset != null && UpdateService.supportsDirectDownload) {
      setState(() {
        _isDownloading = true;
        _isCancelled = false;
        _receivedBytes = 0;
        _totalBytes = asset.sizeBytes;
        _downloadedPath = null;
        _downloadedSha256 = null;
        _sha256Verified = null;
        _downloadError = null;
      });

      final path = await UpdateService.downloadUpdateAsset(
        asset: asset,
        isCancelled: () => _isCancelled,
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _receivedBytes = received;
            if (total > 0) _totalBytes = total;
          });
        },
      );

      if (!mounted) return;
      if (_isCancelled) {
        setState(() {
          _isDownloading = false;
        });
        return;
      }

      String? sha;
      bool? shaOk;
      if (path != null) {
        sha = await UpdateService.computeDownloadedFileSha256(path);
        final expected = asset.sha256Digest;
        if (expected != null && expected.trim().isNotEmpty) {
          shaOk = await UpdateService.verifyDownloadedFileSha256(path, expected);
        }
      }

      if (!mounted) return;
      final hashMismatch = shaOk == false;
      setState(() {
        _isDownloading = false;
        _downloadedPath = hashMismatch ? null : path;
        _downloadedSha256 = sha;
        _sha256Verified = shaOk;
        if (hashMismatch) {
          _downloadError =
              'تحذير أمني: بصمة SHA-256 للملف المُنزّل لا تطابق الإصدار الرسمي. يرجى التحميل من GitHub.';
        } else if (path == null) {
          _downloadError =
              'تعذّر تنزيل حزمة التحديث مباشرة. يمكنك فتح صفحة الإصدار على GitHub.';
        }
      });
      // Android: go straight to the system installer (it asks to confirm).
      if (_isAndroid && _downloadedPath != null) await _installAndroidUpdate();
      return;
    }

    final urlToOpen = asset?.downloadUrl.isNotEmpty == true
        ? asset!.downloadUrl
        : widget.updateInfo.htmlUrl;
    await _openUrlWithFallback(urlToOpen);
  }

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> _installAndroidUpdate() async {
    final path = _downloadedPath;
    if (path == null) return;
    final status = await UpdateService.installAndroidUpdate(path);
    if (!mounted || status == 'started') return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          status == 'permission_required'
              ? 'اسمح لسَكِينة بتثبيت التطبيقات من الصفحة التي فُتحت، ثم عُد واضغط "تثبيت التحديث" مرة أخرى'
              : 'تعذّر فتح مثبّت التحديث. يمكنك تنزيله من صفحة GitHub',
          style: AppTypography.cairo(),
        ),
        backgroundColor: AppColors.primary,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 6),
      ),
    );
  }

  Future<void> _openUrlWithFallback(String url) async {
    final opened = await UpdateService.openUrl(url);
    if (!opened && mounted) {
      await Clipboard.setData(ClipboardData(text: url));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'تم نسخ رابط التحديث، يمكنك فتحه في المتصفح',
            style: AppTypography.cairo(),
          ),
          backgroundColor: AppColors.primary,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _skipThisVersion() async {
    final storage = await StorageService.getInstance();
    await storage.setSkippedUpdateVersion(widget.updateInfo.version);
    widget.onSkipped?.call();
    if (mounted) Navigator.pop(context);
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 MB';
    final mb = bytes / (1024 * 1024);
    if (mb >= 1) return '${mb.toStringAsFixed(1)} MB';
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final info = widget.updateInfo;
    final asset = _bestAsset;
    final progress = (_totalBytes > 0)
        ? (_receivedBytes / _totalBytes).clamp(0.0, 1.0)
        : null;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      backgroundColor: isDark ? AppColors.darkSurface : Colors.white,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 460,
          maxHeight: MediaQuery.sizeOf(context).height * 0.88,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
            // Islamic Header Banner
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: AppColors.islamicGradient,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                border: Border(
                  bottom: BorderSide(color: AppColors.gold.withValues(alpha: 0.45)),
                ),
              ),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.gold.withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.gold.withValues(alpha: 0.5)),
                    ),
                    child: const Icon(
                      Icons.system_update_rounded,
                      color: AppColors.goldLight,
                      size: 30,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'يتوفر تحديث جديد لتطبيق سَكِينة',
                    textAlign: TextAlign.center,
                    style: AppTypography.cairo(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: AppColors.goldLight,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppColors.gold.withValues(alpha: 0.35)),
                    ),
                    child: Text(
                      'الإصدار ${ArabicUtils.toArabicDigits(UpdateService.currentVersion)}  ←  ${ArabicUtils.toArabicDigits(info.version)}',
                      style: AppTypography.cairo(
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          info.releaseName,
                          style: AppTypography.cairo(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: isDark ? AppColors.goldLight : AppColors.primary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (info.publishedAt != null) ...[
                        Text(
                          '${info.publishedAt!.toLocal().year}/${info.publishedAt!.toLocal().month.toString().padLeft(2, '0')}/${info.publishedAt!.toLocal().day.toString().padLeft(2, '0')}',
                          style: AppTypography.cairo(fontSize: 11.5, color: AppColors.textMuted),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'ما الجديد في هذا الإصدار:',
                    style: AppTypography.cairo(
                      fontSize: 12.5,
                      fontWeight: FontWeight.bold,
                      color: AppColors.goldDark,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    constraints: const BoxConstraints(maxHeight: 150),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isDark ? AppColors.darkCard : AppColors.parchment,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.gold.withValues(alpha: 0.2)),
                    ),
                    child: SingleChildScrollView(
                      child: Text(
                        UpdateService.formatChangelogForDisplay(info.changelog)
                                .isNotEmpty
                            ? UpdateService.formatChangelogForDisplay(
                                info.changelog,
                              )
                            : 'تحسينات عامة في الأداء وإصلاحات لثبات التطبيق.',
                        style: AppTypography.cairo(
                          fontSize: 12.5,
                          color: isDark ? Colors.white70 : AppColors.textDark,
                          height: 1.6,
                        ),
                      ),
                    ),
                  ),
                  if (asset != null) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Icon(Icons.inventory_2_outlined, size: 16, color: AppColors.gold),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'الحزمة (${UpdateService.platformName}): ${asset.name}${asset.formattedSize.isNotEmpty ? ' • ${asset.formattedSize}' : ''}',
                            style: AppTypography.cairo(fontSize: 11.5, color: AppColors.textMuted),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ],

                  // Download Progress Section
                  if (_isDownloading) ...[
                    const SizedBox(height: 16),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 8,
                        backgroundColor: isDark ? Colors.white12 : Colors.black12,
                        valueColor: const AlwaysStoppedAnimation<Color>(AppColors.primaryAccent),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          _totalBytes > 0
                              ? 'جاري التنزيل: ${_formatBytes(_receivedBytes)} / ${_formatBytes(_totalBytes)}'
                              : 'جاري التنزيل: ${_formatBytes(_receivedBytes)}',
                          style: AppTypography.cairo(fontSize: 11.5, color: AppColors.textMuted),
                        ),
                        if (progress != null)
                          Text(
                            '${ArabicUtils.toArabicDigits((progress * 100).round())}%',
                            style: AppTypography.cairo(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: AppColors.primaryAccent,
                            ),
                          ),
                      ],
                    ),
                  ],

                  if (_downloadError != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _downloadError!,
                      style: AppTypography.cairo(fontSize: 12, color: AppColors.error),
                    ),
                  ],

                  if (_downloadedPath != null) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.success.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.success.withValues(alpha: 0.35)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'تم تنزيل التحديث بنجاح:',
                            style: AppTypography.cairo(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: AppColors.success,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _downloadedPath!,
                            style: AppTypography.cairo(fontSize: 11, color: AppColors.textMuted),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (_downloadedSha256 != null) ...[
                            const SizedBox(height: 6),
                            Text(
                              '${_sha256Verified == true ? 'تم التحقق ✓ ' : ''}SHA-256: ${_downloadedSha256!.substring(0, 16)}...${_downloadedSha256!.substring(_downloadedSha256!.length - 8)}',
                              style: AppTypography.cairo(
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                                color: isDark ? AppColors.goldLight : AppColors.primaryDark,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],

                  const SizedBox(height: 18),

                  // Action Buttons
                  if (_downloadedPath != null)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (UpdateService.supportsSilentInstall &&
                            _downloadedPath!.toLowerCase().endsWith('.exe')) ...[
                          ElevatedButton.icon(
                            onPressed: () => UpdateService.installSilentlyAndExit(_downloadedPath!),
                            icon: const Icon(Icons.auto_mode_rounded, size: 18),
                            label: Text(
                              'تثبيت تلقائي فوري وإعادة التشغيل',
                              style: AppTypography.cairo(fontWeight: FontWeight.bold),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: AppColors.goldLight,
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                        if (_isAndroid)
                          ElevatedButton.icon(
                            key: const ValueKey('install_android_update'),
                            onPressed: _installAndroidUpdate,
                            icon: const Icon(Icons.system_update_rounded, size: 18),
                            label: Text(
                              'تثبيت التحديث',
                              style: AppTypography.cairo(fontWeight: FontWeight.bold),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: AppColors.goldLight,
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          )
                        else
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () => UpdateService.openContainingFolder(_downloadedPath!),
                                icon: const Icon(Icons.folder_open_rounded, size: 18),
                                label: Text('فتح المجلد', style: AppTypography.cairo(fontWeight: FontWeight.bold)),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: isDark ? AppColors.goldLight : AppColors.primary,
                                  side: BorderSide(color: isDark ? AppColors.goldLight : AppColors.primary),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: () => UpdateService.openDownloadedFile(_downloadedPath!),
                                icon: const Icon(Icons.install_desktop_rounded, size: 18),
                                label: Text('تشغيل المثبّت', style: AppTypography.cairo(fontWeight: FontWeight.bold)),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.gold,
                                  foregroundColor: AppColors.primaryDark,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    )
                  else
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ElevatedButton.icon(
                          onPressed: _isDownloading ? null : _startDownloadOrOpen,
                          icon: Icon(
                            (asset != null && UpdateService.supportsDirectDownload)
                                ? Icons.download_rounded
                                : Icons.open_in_new_rounded,
                            size: 18,
                          ),
                          label: Text(
                            _isDownloading
                                ? 'جاري التحميل...'
                                : (asset != null && UpdateService.supportsDirectDownload)
                                    ? 'تحميل التحديث الآن'
                                    : 'فتح صفحة التحميل',
                            style: AppTypography.cairo(fontWeight: FontWeight.bold),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: AppColors.goldLight,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                        if (_downloadError != null) ...[
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: () => _openUrlWithFallback(info.htmlUrl),
                            icon: const Icon(Icons.open_in_browser_rounded, size: 18),
                            label: Text('فتح صفحة GitHub', style: AppTypography.cairo()),
                            style: OutlinedButton.styleFrom(
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                        ],
                        const SizedBox(height: 8),
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            TextButton(
                              onPressed: _isDownloading ? null : _skipThisVersion,
                              child: Text(
                                'تخطي هذا الإصدار',
                                style: AppTypography.cairo(fontSize: 12, color: AppColors.textMuted),
                              ),
                            ),
                            TextButton(
                              onPressed: () {
                                if (_isDownloading) {
                                  setState(() => _isCancelled = true);
                                } else {
                                  Navigator.pop(context);
                                }
                              },
                              child: Text(
                                _isDownloading ? 'إلغاء التحميل' : 'لاحقاً',
                                style: AppTypography.cairo(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.bold,
                                  color: isDark ? AppColors.goldLight : AppColors.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
        ),
      ),
    );
  }
}
