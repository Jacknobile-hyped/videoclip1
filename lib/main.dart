import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:ui';
import 'dart:math' as math;
import 'dart:io'; // Per Directory
import 'package:path_provider/path_provider.dart'; // Per gestione cache
import 'home_page.dart';
import 'onboarding_page.dart';
import 'videoclipAI_page.dart';
import 'settings_page.dart';
import 'premium_page_wrapper.dart';
import 'widgets/unified_navigation_bar.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  // Set system UI overlay style for Android navigation bar
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Colors.black,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  
  // Initialize Firebase
  await Firebase.initializeApp();
  
  // Set the database URL
  FirebaseDatabase.instance.databaseURL = 'https://clipia-86fb4-default-rtdb.europe-west1.firebasedatabase.app';
  
  // LOG e CANCELLA tutte le cache note dell'app (temp, cache, support, immagini)
  Future<void> logAndDeleteDir(Directory dir, String label) async {
    if (await dir.exists()) {
      final files = await dir.list(recursive: true).toList();
      print('[$label] Contenuto PRIMA della cancellazione:');
      for (final f in files) {
        print('[$label]   ${f.path}');
      }
      try {
        await dir.delete(recursive: true);
        print('[$label] Directory eliminata con successo');
      } catch (e) {
        print('[$label] Errore durante la cancellazione: $e');
      }
    } else {
      print('[$label] Directory non esistente');
    }
    // Dopo la cancellazione, logga di nuovo
    if (await dir.exists()) {
      final files = await dir.list(recursive: true).toList();
      print('[$label] Contenuto DOPO la cancellazione:');
      for (final f in files) {
        print('[$label]   ${f.path}');
      }
    } else {
      print('[$label] Directory non esistente DOPO la cancellazione');
    }
  }

  try {
    final tempDir = await getTemporaryDirectory();
    final appCacheDir = await getApplicationCacheDirectory();
    final appSupportDir = await getApplicationSupportDirectory();
    final imageCacheDir1 = Directory('${tempDir.path}/libCachedImageData');
    final imageCacheDir2 = Directory('${appCacheDir.path}/libCachedImageData');
    final videoCacheDir1 = Directory('${tempDir.path}/video_cache');
    final videoCacheDir2 = Directory('${appCacheDir.path}/video_cache');

    await logAndDeleteDir(tempDir, 'TEMP');
    await logAndDeleteDir(appCacheDir, 'APP_CACHE');
    await logAndDeleteDir(appSupportDir, 'APP_SUPPORT');
    await logAndDeleteDir(imageCacheDir1, 'IMG_CACHE_TEMP');
    await logAndDeleteDir(imageCacheDir2, 'IMG_CACHE_APP');
    await logAndDeleteDir(videoCacheDir1, 'VIDEO_CACHE_TEMP');
    await logAndDeleteDir(videoCacheDir2, 'VIDEO_CACHE_APP');
  } catch (e) {
    print('[CACHE] Errore generale durante la pulizia: $e');
  }
  
  runApp(const ClipGenApp());
}

class ClipGenApp extends StatelessWidget {
  const ClipGenApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ClipGen AI',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        primarySwatch: Colors.purple,
        scaffoldBackgroundColor: Colors.black,
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.transparent,
          elevation: 0,
          iconTheme: IconThemeData(color: Colors.white),
          titleTextStyle: TextStyle(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      routes: {
        '/': (context) => const AuthWrapper(),
        HomePage.routeName: (context) => const MainNavigationWrapper(initialIndex: 0),
        SwiftiaVideoclipPage.routeName: (context) => const MainNavigationWrapper(initialIndex: 1),
        SettingsPage.routeName: (context) => const MainNavigationWrapper(initialIndex: 2),
        PremiumPageWrapper.routeName: (context) => const MainNavigationWrapper(initialIndex: 3),
      },
    );
  }
}

class AuthWrapper extends StatefulWidget {
  const AuthWrapper({super.key});

  @override
  State<AuthWrapper> createState() => _AuthWrapperState();
}

class _AuthWrapperState extends State<AuthWrapper> with TickerProviderStateMixin {
  late AnimationController _fadeController;
  late AnimationController _scaleController;
  late Animation<double> _fadeAnimation;
  late Animation<double> _scaleAnimation;
  
  bool _isLoading = true;
  bool _isFirstTime = true;

  @override
  void initState() {
    super.initState();
    _initializeAnimations();
    _checkAuthStatus();
  }

  void _initializeAnimations() {
    _fadeController = AnimationController(
      duration: const Duration(milliseconds: 1200),
      vsync: this,
    );
    
    _scaleController = AnimationController(
      duration: const Duration(milliseconds: 1000),
      vsync: this,
    );
    
    _fadeAnimation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(
      parent: _fadeController,
      curve: Curves.easeOutCubic,
    ));
    
    _scaleAnimation = Tween<double>(
      begin: 0.8,
      end: 1.0,
    ).animate(CurvedAnimation(
      parent: _scaleController,
      curve: Curves.elasticOut,
    ));
  }

  Future<void> _checkAuthStatus() async {
    try {
      // Start animations immediately when splash screen is shown
      _fadeController.forward();
      _scaleController.forward();
      
      // Check if it's the first time opening the app
      final prefs = await SharedPreferences.getInstance();
      _isFirstTime = prefs.getBool('isFirstTime') ?? true;
      
      // Check Firebase Auth status
      final user = FirebaseAuth.instance.currentUser;
      
      await Future.delayed(const Duration(milliseconds: 2000)); // Show splash screen
      
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    } catch (e) {
      print('Error checking auth status: $e');
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _fadeController.dispose();
    _scaleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return _buildSplashScreen();
    }

    // Check authentication and first time status
    final user = FirebaseAuth.instance.currentUser;
    
    if (user != null) {
      // User is authenticated, go to main navigation wrapper
      return const MainNavigationWrapper(initialIndex: 0);
    } else if (_isFirstTime) {
      // First time user, show onboarding
      return const OnboardingPage();
    } else {
      // Returning user but not authenticated, show onboarding
      return const OnboardingPage();
    }
  }

  Widget _buildSplashScreen() {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // Animated Background
          _buildAnimatedBackground(),
          
          // Floating Particles
          ...List.generate(20, (index) => _buildFloatingParticle(index)),
          
          // Main Content
          Center(
            child: FadeTransition(
              opacity: _fadeAnimation,
              child: ScaleTransition(
                scale: _scaleAnimation,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // App Icon with rounded borders
                    Container(
                      width: 120,
                      height: 120,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(30),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF667eea).withOpacity(0.3),
                            blurRadius: 25,
                            spreadRadius: 8,
                          ),
                          BoxShadow(
                            color: const Color(0xFF764ba2).withOpacity(0.2),
                            blurRadius: 40,
                            spreadRadius: 12,
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(30),
                        child: Image.asset(
                          'assets/appicon.png',
                          width: 120,
                          height: 120,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) {
                            return Container(
                              width: 120,
                              height: 120,
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: [Color(0xFF667eea), Color(0xFF764ba2)],
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                ),
                                borderRadius: BorderRadius.circular(30),
                              ),
                              child: const Icon(
                                Icons.video_library,
                                size: 60,
                                color: Colors.white,
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    
                    const SizedBox(height: 32),
                    
                    // App Title
                    ShaderMask(
                      shaderCallback: (Rect bounds) {
                        return const LinearGradient(
                          colors: [
                            Color(0xFF667eea),
                            Color(0xFF764ba2),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          transform: GradientRotation(135 * 3.14159 / 180),
                        ).createShader(bounds);
                      },
                      child: const Text(
                        'ClipGen AI',
                        style: TextStyle(
                          fontSize: 32,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                          fontFamily: 'Ethnocentric',
                          letterSpacing: 1.0,
                        ),
                      ),
                    ),
                    
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAnimatedBackground() {
    return Stack(
      children: [
        // Base gradient layer
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: Container(
            height: MediaQuery.of(context).size.height * 2,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.purple.withOpacity(0.15),
                  Colors.blue.withOpacity(0.08),
                  Colors.transparent,
                  Colors.purple.withOpacity(0.12),
                  Colors.blue.withOpacity(0.06),
                ],
                stops: const [0.0, 0.2, 0.5, 0.8, 1.0],
              ),
            ),
          ),
        ),
        
        // Animated geometric shapes
        ...List.generate(6, (index) => _buildGeometricShape(index)),
      ],
    );
  }

  Widget _buildGeometricShape(int index) {
    final random = math.Random(index);
    final size = random.nextDouble() * 80 + 40;
    final opacity = random.nextDouble() * 0.08 + 0.03;
    final color = index % 2 == 0 ? Colors.purple : Colors.blue;
    final speed = random.nextDouble() * 0.2 + 0.1;
    
    return Positioned(
      left: random.nextDouble() * MediaQuery.of(context).size.width,
      top: random.nextDouble() * MediaQuery.of(context).size.height * 2,
      child: AnimatedBuilder(
        animation: _fadeController,
        builder: (context, child) {
          return Transform.translate(
            offset: Offset(0, -_fadeController.value * speed * 50),
            child: Transform.rotate(
              angle: _fadeController.value * 0.001 * (index + 1),
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  color: color.withOpacity(opacity),
                  shape: index % 3 == 0 ? BoxShape.circle : BoxShape.rectangle,
                  borderRadius: index % 3 == 0 ? null : BorderRadius.circular(15),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildFloatingParticle(int index) {
    final random = math.Random(index);
    final size = random.nextDouble() * 4 + 2;
    final speed = random.nextDouble() * 0.3 + 0.1;
    
    return Positioned(
      left: random.nextDouble() * MediaQuery.of(context).size.width,
      top: random.nextDouble() * MediaQuery.of(context).size.height * 2,
      child: AnimatedBuilder(
        animation: _fadeController,
        builder: (context, child) {
          return Transform.translate(
            offset: Offset(0, -_fadeController.value * speed * 30),
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: Colors.purple.withOpacity(0.3),
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.purple.withOpacity(0.4),
                    blurRadius: 8,
                    spreadRadius: 2,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class MainNavigationWrapper extends StatefulWidget {
  final int initialIndex;
  
  const MainNavigationWrapper({
    super.key,
    required this.initialIndex,
  });

  @override
  State<MainNavigationWrapper> createState() => _MainNavigationWrapperState();
}

class _MainNavigationWrapperState extends State<MainNavigationWrapper> {
  late int _selectedIndex;
  late List<Widget> _pages;

  @override
  void initState() {
    super.initState();
    _selectedIndex = widget.initialIndex;
    _initializePages();
  }

  void _initializePages() {
    _pages = [
      const HomePage(),
      const SwiftiaVideoclipPage(),
      const SettingsPage(),
      const PremiumPageWrapper(),
    ];
  }

  void _onItemTapped(int index) {
    setState(() {
      _selectedIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          // Main content area
          SafeArea(
            child: IndexedStack(
              index: _selectedIndex,
              children: _pages,
            ),
          ),
          
          // Bottom navigation bar
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: UnifiedNavigationBar(
              currentIndex: _selectedIndex,
              onItemTapped: _onItemTapped,
            ),
          ),
        ],
      ),
    );
  }
}
