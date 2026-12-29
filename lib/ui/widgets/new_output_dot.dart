import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

class NewOutputDot extends StatefulWidget {
  const NewOutputDot({super.key});

  @override
  State<NewOutputDot> createState() => _NewOutputDotState();
}

class _NewOutputDotState extends State<NewOutputDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(
        begin: 0.35,
        end: 1,
      ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut)),
      child: Container(
        width: 7,
        height: 7,
        decoration: BoxDecoration(
          color: AppColors.infoDot,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: AppColors.infoDot.withValues(alpha: 0.55),
              blurRadius: 5,
            ),
          ],
        ),
      ),
    );
  }
}
