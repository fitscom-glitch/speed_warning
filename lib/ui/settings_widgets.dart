import 'package:flutter/material.dart';

import '../settings.dart';
import '../tracker.dart';
import 'theme.dart';

/// Khung chung của mọi trang cài đặt: thanh tiêu đề có nút quay lại (vuốt mép màn hình cũng quay lại được),
/// nội dung cuộn, tự cập nhật theo cài đặt và trạng thái app.
class SettingsScaffold extends StatelessWidget {
  const SettingsScaffold({
    super.key,
    required this.tracker,
    required this.title,
    required this.builder,
  });

  final Tracker tracker;
  final String title;
  final List<Widget> Function(BuildContext context) builder;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([tracker.settings, tracker]),
          builder: (context, _) => Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                padding: EdgeInsets.fromLTRB(16, 4, 16, 28 + MediaQuery.of(context).viewInsets.bottom),
                children: builder(context),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Một nhóm cài đặt: tiêu đề nhỏ phía trên và khung bo tròn chứa các dòng.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, this.title, required this.children});

  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
            child: Text(
              title!.toUpperCase(),
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.accent,
                letterSpacing: 0.8,
              ),
            ),
          )
        else
          const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ],
    );
  }
}

/// Dòng công tắc bật / tắt.
Widget settingsSwitch(
  String title,
  bool value,
  void Function(bool) apply,
  AppSettings s, {
  String? subtitle,
}) =>
    SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle, style: const TextStyle(fontSize: 12)),
      value: value,
      onChanged: (v) => s.update(() => apply(v)),
    );

/// Dòng chữ nhỏ giải thích, màu mờ.
Widget settingsHint(String text, {Color color = AppColors.textDim, double top = 6, double bottom = 4}) => Padding(
      padding: EdgeInsets.only(top: top, bottom: bottom),
      child: Text(text, style: TextStyle(color: color, fontSize: 12)),
    );

/// Nhãn nhỏ đậm phía trên một điều khiển.
Widget settingsLabel(String text) => Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 6),
      child: Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
    );

/// Ô điều hướng sang trang con (dùng ở menu chính và trong trang Giới hạn tốc độ).
class SettingsNavTile extends StatelessWidget {
  const SettingsNavTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.color = AppColors.accent,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: AppColors.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: AppColors.border),
        ),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: color.withAlpha(34),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: color, size: 22),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: AppColors.textDim),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: AppColors.textDim),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Mở một trang cài đặt con; vuốt mép màn hình hoặc bấm nút quay lại để về menu trước đó.
void openSettingsPage(BuildContext context, WidgetBuilder builder) {
  Navigator.of(context).push(MaterialPageRoute<void>(builder: builder));
}
