import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../tracker.dart';
import 'theme.dart';

/// Chẩn đoán việc cập nhật giới hạn tốc độ: cho biết app đang hỏi hay không, kết quả lần gần nhất, TomTom và
/// các máy chủ OpenStreetMap có dùng được không. Khi giới hạn không cập nhật, chụp màn hình này gửi đi để tìm nguyên nhân.
class LimitDiagScreen extends StatelessWidget {
  const LimitDiagScreen({super.key, required this.tracker});

  final Tracker tracker;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Chẩn đoán giới hạn tốc độ')),
      body: ListenableBuilder(
        listenable: tracker,
        builder: (context, _) {
          final text = tracker.limitDiagnostics();
          return Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: SelectableText(
                    text,
                    style: const TextStyle(fontSize: 13, height: 1.4, fontFamily: 'monospace'),
                  ),
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: tracker.retryLimit,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Hỏi lại ngay'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: text));
                          if (context.mounted) {
                            ScaffoldMessenger.of(context)
                              ..hideCurrentSnackBar()
                              ..showSnackBar(const SnackBar(content: Text('Đã sao chép')));
                          }
                        },
                        icon: const Icon(Icons.copy),
                        label: const Text('Sao chép'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
      backgroundColor: AppColors.bg,
    );
  }
}
