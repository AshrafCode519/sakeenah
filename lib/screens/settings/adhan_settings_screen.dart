import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../core/services/adhan_file_service.dart';
import '../../core/services/adhan_sounds.dart';
import '../../core/services/audio_service.dart';
import '../../core/services/storage_service.dart';
import '../../core/services/system_notification_service.dart';
import '../../core/services/update_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';

/// The adhan sound (one for Fajr, one for the other prayers), how each
/// prayer alerts, the reminder before the adhan, and the credits of the
/// bundled recordings.
class AdhanSettingsScreen extends StatefulWidget {
  const AdhanSettingsScreen({super.key});

  @override
  State<AdhanSettingsScreen> createState() => _AdhanSettingsScreenState();
}

class _AdhanSettingsScreenState extends State<AdhanSettingsScreen> {
  static const Map<String, String> _prayerNames = {
    'Fajr': 'الفجر',
    'Dhuhr': 'الظهر',
    'Asr': 'العصر',
    'Maghrib': 'المغرب',
    'Isha': 'العشاء',
  };

  final QuranAudioService _audio = QuranAudioService();
  bool _loaded = false;
  String _regular = AdhanSounds.defaultRegularId;
  String _fajr = AdhanSounds.defaultFajrId;
  String? _customPath;
  String? _customName;
  final Map<String, PrayerAlertMode> _modes = {};
  int _preMinutes = 0;
  bool _picking = false;

  static bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static bool get _isIOS =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    // A preview should not outlive the screen; a real adhan keeps playing.
    if (_audio.adhanTitle.value == null && _audio.adhanSource.value != null) {
      _audio.stopAdhan();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final storage = await StorageService.getInstance();
    if (!mounted) return;
    setState(() {
      _regular = storage.adhanSoundId;
      _fajr = storage.fajrAdhanSoundId;
      _customPath = storage.adhanCustomFilePath;
      _customName = storage.adhanCustomFileName;
      for (final p in StorageService.alertPrayers) {
        _modes[p] = storage.prayerAlertMode(p);
      }
      _preMinutes = storage.prePrayerReminderMinutes;
      _loaded = true;
    });
  }

  /// Saves a change and re-plans the OS alarms so it applies right away.
  Future<void> _apply(Future<void> Function(StorageService s) change) async {
    final storage = await StorageService.getInstance();
    await change(storage);
    await SystemNotificationService.instance.scheduleUpcomingPrayerAlarms();
  }

  Future<void> _selectSound({required bool fajr, required String id}) async {
    setState(() => fajr ? _fajr = id : _regular = id);
    await _apply((s) =>
        fajr ? s.setFajrAdhanSoundId(id) : s.setAdhanSoundId(id));
  }

  Future<void> _pickCustom({required bool fajr}) async {
    if (_picking) return;
    setState(() => _picking = true);
    try {
      final picked = await AdhanFileService.pick();
      if (picked == null || !mounted) return;
      setState(() {
        _customPath = picked.path;
        _customName = picked.name;
        fajr ? _fajr = AdhanSounds.customId : _regular = AdhanSounds.customId;
      });
      await _apply((s) async {
        await s.setAdhanCustomFile(path: picked.path, name: picked.name);
        fajr
            ? await s.setFajrAdhanSoundId(AdhanSounds.customId)
            : await s.setAdhanSoundId(AdhanSounds.customId);
      });
    } on AdhanFileException catch (e) {
      _toast(e.message);
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _removeCustom() async {
    final path = _customPath;
    if (path == null) return;
    if (_audio.adhanSource.value == path) await _audio.stopAdhan();
    final resetRegular = _regular == AdhanSounds.customId;
    final resetFajr = _fajr == AdhanSounds.customId;
    setState(() {
      _customPath = null;
      _customName = null;
      if (resetRegular) _regular = AdhanSounds.defaultRegularId;
      if (resetFajr) _fajr = AdhanSounds.defaultFajrId;
    });
    await AdhanFileService.delete(path);
    await _apply((s) async {
      await s.setAdhanCustomFile(path: null);
      if (resetRegular) await s.setAdhanSoundId(AdhanSounds.defaultRegularId);
      if (resetFajr) await s.setFajrAdhanSoundId(AdhanSounds.defaultFajrId);
    });
  }

  Future<void> _togglePreview({String? asset, String? file, required String title}) async {
    final source = file ?? asset;
    if (source != null && _audio.adhanSource.value == source) {
      await _audio.stopAdhan();
      return;
    }
    final ok = await _audio.playAdhan(
      asset: asset,
      file: file,
      title: title,
      preview: true,
    );
    if (!ok) _toast('تعذّر تشغيل هذا الصوت على هذا الجهاز.');
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: AppTypography.cairo(color: Colors.white)),
        backgroundColor: AppColors.primary,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            'صوت الأذان والتنبيهات',
            style: AppTypography.cairo(fontWeight: FontWeight.bold, fontSize: 18),
          ),
        ),
        body: !_loaded
            ? const Center(child: CircularProgressIndicator())
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
                    children: [
                      _sectionTitle('أذان الظهر والعصر والمغرب والعشاء'),
                      _soundCard(fajr: false),
                      const SizedBox(height: 18),
                      _sectionTitle('أذان الفجر'),
                      _soundCard(fajr: true),
                      const SizedBox(height: 18),
                      _sectionTitle('تنبيه كل صلاة'),
                      _modesCard(),
                      const SizedBox(height: 18),
                      _sectionTitle('تذكير قبل الأذان'),
                      _preReminderCard(),
                      const SizedBox(height: 18),
                      _notesCard(),
                      const SizedBox(height: 18),
                      _sectionTitle('حقوق التسجيلات'),
                      _creditsCard(),
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  Widget _sectionTitle(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8, right: 4),
        child: Text(
          text,
          style: AppTypography.cairo(
            fontSize: 14,
            fontWeight: FontWeight.bold,
            color: AppColors.goldDark,
          ),
        ),
      );

  Widget _card(List<Widget> children) => Card(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Column(children: children),
      );

  Widget _radio(bool selected) => Icon(
        selected
            ? Icons.radio_button_checked_rounded
            : Icons.radio_button_unchecked_rounded,
        color: selected ? AppColors.primary : AppColors.textMuted,
      );

  Widget _soundCard({required bool fajr}) {
    final selected = fajr ? _fajr : _regular;
    final options = [
      ...AdhanSounds.recordingsFor(fajr: fajr),
      AdhanSounds.chime,
      AdhanSounds.device,
    ];
    return _card([
      for (int i = 0; i < options.length; i++) ...[
        if (i > 0) const Divider(height: 1),
        _soundTile(options[i], selected: selected == options[i].id, fajr: fajr),
      ],
      if (AdhanFileService.supportsCustomSound) ...[
        const Divider(height: 1),
        _customTile(fajr: fajr, selected: selected == AdhanSounds.customId),
      ],
    ]);
  }

  Widget _soundTile(AdhanSound sound, {required bool selected, required bool fajr}) {
    Widget? trailing;
    final asset = sound.asset;
    if (asset != null) {
      trailing = _previewButton(asset: asset, title: sound.nameArabic);
    } else if (sound.id == AdhanSounds.chimeId) {
      trailing = IconButton(
        tooltip: 'استماع',
        icon: const Icon(Icons.play_circle_outline_rounded, color: AppColors.primary),
        onPressed: () => _audio.playPrayerAlertSound(),
      );
    }
    return ListTile(
      key: ValueKey('adhan_sound_${fajr ? 'fajr' : 'regular'}_${sound.id}'),
      leading: _radio(selected),
      title: Text(
        sound.nameArabic,
        style: AppTypography.cairo(fontWeight: FontWeight.w600, fontSize: 14),
      ),
      subtitle: Text(sound.detailArabic, style: AppTypography.cairo(fontSize: 11.5)),
      trailing: trailing,
      onTap: () => _selectSound(fajr: fajr, id: sound.id),
    );
  }

  Widget _previewButton({String? asset, String? file, required String title}) {
    final source = file ?? asset;
    return ValueListenableBuilder<String?>(
      valueListenable: _audio.adhanSource,
      builder: (context, playing, _) {
        final isPlaying = playing != null && playing == source;
        return IconButton(
          tooltip: isPlaying ? 'إيقاف' : 'استماع',
          icon: Icon(
            isPlaying ? Icons.stop_circle_rounded : Icons.play_circle_outline_rounded,
            color: isPlaying ? AppColors.goldDark : AppColors.primary,
          ),
          onPressed: () => _togglePreview(asset: asset, file: file, title: title),
        );
      },
    );
  }

  Widget _customTile({required bool fajr, required bool selected}) {
    final path = _customPath;
    final name = _customName;
    return ListTile(
      key: ValueKey('adhan_sound_${fajr ? 'fajr' : 'regular'}_custom'),
      leading: _radio(selected && path != null),
      title: Text(
        'ملف من جهازك',
        style: AppTypography.cairo(fontWeight: FontWeight.w600, fontSize: 14),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            path == null
                ? 'أذان تحبه بصوت مؤذن تختاره (MP3 أو M4A أو WAV)'
                : (name == null || name.isEmpty ? 'الملف المختار' : name),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.cairo(fontSize: 11.5),
          ),
          Wrap(
            spacing: 4,
            children: [
              TextButton.icon(
                onPressed: _picking ? null : () => _pickCustom(fajr: fajr),
                icon: const Icon(Icons.folder_open_rounded, size: 18),
                label: Text(
                  path == null ? 'اختيار ملف' : 'تغيير الملف',
                  style: AppTypography.cairo(fontSize: 12),
                ),
              ),
              if (path != null)
                TextButton.icon(
                  onPressed: _removeCustom,
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: Text('إزالة', style: AppTypography.cairo(fontSize: 12)),
                ),
            ],
          ),
        ],
      ),
      trailing: path == null ? null : _previewButton(file: path, title: 'ملف من جهازك'),
      onTap: path == null
          ? () => _pickCustom(fajr: fajr)
          : () => _selectSound(fajr: fajr, id: AdhanSounds.customId),
    );
  }

  Widget _modesCard() {
    final modes = [
      PrayerAlertMode.adhan,
      if (_isAndroid) PrayerAlertMode.vibrate,
      PrayerAlertMode.silent,
      PrayerAlertMode.off,
    ];
    final prayers = StorageService.alertPrayers;
    return _card([
      for (int i = 0; i < prayers.length; i++) ...[
        if (i > 0) const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Row(
            children: [
              SizedBox(
                width: 64,
                child: Text(
                  _prayerNames[prayers[i]]!,
                  style: AppTypography.cairo(fontWeight: FontWeight.w600, fontSize: 14),
                ),
              ),
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final m in modes)
                      ChoiceChip(
                        key: ValueKey('alert_mode_${prayers[i]}_${m.name}'),
                        label: Text(m.labelArabic, style: AppTypography.cairo(fontSize: 12)),
                        selected: _shownMode(prayers[i]) == m,
                        selectedColor: AppColors.primary.withValues(alpha: 0.2),
                        onSelected: (_) async {
                          final prayer = prayers[i];
                          setState(() => _modes[prayer] = m);
                          await _apply((s) => s.setPrayerAlertMode(prayer, m));
                        },
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    ]);
  }

  /// Vibrate-only exists on Android; elsewhere it behaves as silent.
  PrayerAlertMode _shownMode(String prayer) {
    final m = _modes[prayer] ?? PrayerAlertMode.adhan;
    return !_isAndroid && m == PrayerAlertMode.vibrate ? PrayerAlertMode.silent : m;
  }

  Widget _preReminderCard() {
    return _card([
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'إشعار قبل كل أذان مُفعَّل، للاستعداد والوضوء',
              style: AppTypography.cairo(fontSize: 12.5, color: AppColors.textMuted),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final m in StorageService.prePrayerReminderOptions)
                  ChoiceChip(
                    key: ValueKey('pre_prayer_$m'),
                    label: Text(
                      m == 0 ? 'بلا تذكير' : SystemNotificationService.minutesLabel(m),
                      style: AppTypography.cairo(fontSize: 12),
                    ),
                    selected: _preMinutes == m,
                    selectedColor: AppColors.primary.withValues(alpha: 0.2),
                    onSelected: (_) async {
                      setState(() => _preMinutes = m);
                      await _apply((s) => s.setPrePrayerReminderMinutes(m));
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    ]);
  }

  Widget _note(IconData icon, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: AppColors.textMuted),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: AppTypography.cairo(fontSize: 12, color: AppColors.textMuted),
              ),
            ),
          ],
        ),
      );

  Widget _notesCard() {
    final notes = <Widget>[
      if (_isAndroid) ...[
        _note(
          Icons.volume_up_rounded,
          'يُرفع الأذان كاملاً بمستوى صوت الإشعارات. أوقفه بزر «إيقاف الأذان» في الإشعار، أو بالضغط على الإشعار.',
        ),
        _note(
          Icons.do_not_disturb_on_rounded,
          'لا يُرفع الأذان والهاتف صامت أو في وضع «عدم الإزعاج» أو أثناء مكالمة؛ يصلك الإشعار حينها دون أذان.',
        ),
      ] else if (_isIOS)
        _note(
          Icons.phone_iphone_rounded,
          'لا يسمح iOS بصوت إشعار أطول من ٣٠ ثانية، فيُسمع مطلع الأذان مع الإشعار. المعاينة هنا تُسمعك الأذان كاملاً.',
        )
      else
        _note(
          Icons.desktop_windows_rounded,
          'يُرفع الأذان كاملاً ما دام التطبيق يعمل، ولو كان مصغّراً في شريط النظام، ويظهر زر لإيقافه في أعلى الشاشة.',
        ),
      _note(
        Icons.graphic_eq_rounded,
        'التسجيلات المدمجة تسجيلات ميدانية من مكبّرات المساجد، فقد تُسمع فيها أصوات ما حولها.',
      ),
    ];
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
        child: Column(children: notes),
      ),
    );
  }

  Widget _creditsCard() {
    final credited = AdhanSounds.recordings.where((r) => r.credit != null).toList();
    return _card([
      for (int i = 0; i < credited.length; i++) ...[
        if (i > 0) const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                credited[i].nameArabic,
                style: AppTypography.cairo(fontWeight: FontWeight.w600, fontSize: 13),
              ),
              const SizedBox(height: 2),
              Text(
                '«${credited[i].credit!.work}» من تسجيل ${credited[i].credit!.author}، '
                'برخصة ${credited[i].credit!.licence}. قُصّ ودُمج في قناة واحدة وضُبط مستوى صوته.',
                textDirection: TextDirection.rtl,
                style: AppTypography.cairo(fontSize: 11.5, color: AppColors.textMuted),
              ),
              Wrap(
                spacing: 4,
                children: [
                  TextButton(
                    onPressed: () => UpdateService.openUrl(credited[i].credit!.sourceUrl),
                    child: Text('التسجيل الأصلي', style: AppTypography.cairo(fontSize: 12)),
                  ),
                  TextButton(
                    onPressed: () => UpdateService.openUrl(credited[i].credit!.licenceUrl),
                    child: Text('نص الرخصة', style: AppTypography.cairo(fontSize: 12)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    ]);
  }
}
