import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:ui';
import '../home_page.dart';
import '../videoclipAI_page.dart';
import '../settings_page.dart';
import '../premium_page_wrapper.dart';

class UnifiedNavigationBar extends StatelessWidget {
  final int currentIndex;
  final Function(int) onItemTapped;

  const UnifiedNavigationBar({
    super.key,
    required this.currentIndex,
    required this.onItemTapped,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.08),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(
          color: Colors.purple.withOpacity(0.3),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.purple.withOpacity(0.15),
            blurRadius: 25,
            spreadRadius: 8,
          ),
          BoxShadow(
            color: Colors.black.withOpacity(0.1),
            blurRadius: 6,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(30),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _buildNavItem(0, Icons.home_outlined, Icons.home),
              _buildNavItem(1, Icons.video_library_outlined, Icons.video_library),
              _buildNavItem(2, Icons.settings_outlined, Icons.settings),
              _buildNavItem(3, Icons.star_outline, Icons.star),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem(int index, IconData icon, IconData activeIcon) {
    final isSelected = currentIndex == index;
    
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => onItemTapped(index),
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(20),
          ),
          child: isSelected 
              ? ShaderMask(
                  shaderCallback: (Rect bounds) {
                    return LinearGradient(
                      colors: [
                        const Color(0xFF667eea),
                        const Color(0xFF764ba2),
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      transform: GradientRotation(135 * 3.14159 / 180),
                    ).createShader(bounds);
                  },
                  child: Icon(
                    activeIcon,
                    color: Colors.white,
                    size: 24,
                  ),
                )
              : Icon(
                  icon,
                  color: Colors.white.withOpacity(0.6),
                  size: 22,
                ),
        ),
      ),
    );
  }
}

class NavigationHandler {
  static void handleNavigation(BuildContext context, int index) {
    // Check if we're already on the target page
    final currentRoute = ModalRoute.of(context)?.settings.name;
    String targetRoute;
    
    switch (index) {
      case 0:
        targetRoute = HomePage.routeName;
        if (currentRoute == targetRoute) return;
        Navigator.pushNamedAndRemoveUntil(context, targetRoute, (route) => false);
        break;
      case 1:
        targetRoute = SwiftiaVideoclipPage.routeName;
        if (currentRoute == targetRoute) return;
        Navigator.pushNamedAndRemoveUntil(context, targetRoute, (route) => false);
        break;
      case 2:
        targetRoute = SettingsPage.routeName;
        if (currentRoute == targetRoute) return;
        Navigator.pushNamedAndRemoveUntil(context, targetRoute, (route) => false);
        break;
      case 3:
        targetRoute = PremiumPageWrapper.routeName;
        if (currentRoute == targetRoute) return;
        Navigator.pushNamedAndRemoveUntil(context, targetRoute, (route) => false);
        break;
    }
  }
}
