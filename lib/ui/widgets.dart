import 'package:flutter/material.dart';

import 'theme.dart';

/// Nút tròn nổi dùng trên bản đồ và thanh trên cùng.
class RoundIconButton extends StatelessWidget {
  const RoundIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.active = false,
    this.size = 46,
  });

  final IconData icon;
  final VoidCallback onTap;
  final bool active;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active ? AppColors.accent : const Color(0xE6131A22),
      shape: const CircleBorder(side: BorderSide(color: AppColors.border)),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: size,
          height: size,
          child: Icon(icon, size: size * 0.48, color: active ? Colors.black : Colors.white),
        ),
      ),
    );
  }
}
