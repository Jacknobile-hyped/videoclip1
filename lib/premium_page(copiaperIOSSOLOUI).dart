import 'package:flutter/material.dart';
import 'dart:ui';
import 'dart:math' as math;
import 'dart:io';
import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:url_launcher/url_launcher.dart';
import 'home_page.dart';
import 'videoclipAI_page.dart';
import 'settings_page.dart';
import 'payment_success_page.dart';

class PremiumPage extends StatefulWidget {
  const PremiumPage({super.key});

  static const String routeName = '/premium-ios';

  @override
  State<PremiumPage> createState() => _PremiumPageState();
}

class _PremiumPageState extends State<PremiumPage> with TickerProviderStateMixin {
  final PageController _pageController = PageController(viewportFraction: 0.85);
  final ScrollController _scrollController = ScrollController();
  int _currentPage = 0;
  int _selectedPlan = 0; // 0: Gratuito, 1: Premium
  bool _isMenuExpanded = true; // Sempre aperta
  bool _isLoading = false;
  bool _isAnnual = false; // false: monthly, true: annual
  
  // Navigation state
  int _selectedNavIndex = 3; // Premium page index
  
  // Animation controllers
  late AnimationController _fadeController;
  late Animation<double> _fadeAnimation;
  
  // Apple Pay / In-App Purchase
  final InAppPurchase _inAppPurchase = InAppPurchase.instance;
  StreamSubscription<List<PurchaseDetails>>? _purchaseSub;
  bool _storeAvailable = false;
  bool _isQueryingProducts = false;
  List<ProductDetails> _products = [];
  
  // Product IDs from prodottiIOS.md
  static const Set<String> _kProductIds = {
    'com.starter.sub',           // Starter monthly
    'com.premium.sub',           // Premium monthly  
    'com.enterprise.sub',        // Enterprise monthly
    'com.starter.annual.sub',    // Starter annual
    'com.premium.annual.sub',    // Premium annual
  };
  
  // User subscription data
  String? _currentPlanKey;
  bool _isPremium = false;

  @override
  void initState() {
    super.initState();
    _initializeAnimations();
    _loadUserSubscription();
    _initIAP();
    
    // Scrolla la pagina verso il basso dopo che il widget è stato costruito
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollToBottom();
    });
  }

  void _initializeAnimations() {
    _fadeController = AnimationController(
      duration: const Duration(milliseconds: 800),
      vsync: this,
    );
    
    _fadeAnimation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(
      parent: _fadeController,
      curve: Curves.easeOut,
    ));
    
    _fadeController.forward();
  }

  @override
  void dispose() {
    _pageController.dispose();
    _scrollController.dispose();
    _fadeController.dispose();
    _purchaseSub?.cancel();
    super.dispose();
  }

  /// Scrolla la pagina verso il basso per mostrare i piani
  void _scrollToBottom() {
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeInOut,
      );
    }
  }

  Future<void> _loadUserSubscription() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      final subscriptionSnap = await FirebaseDatabase.instance
          .ref()
          .child('users/${user.uid}/subscription')
          .get();

      if (subscriptionSnap.exists && subscriptionSnap.value is Map) {
        final subscriptionData = Map<String, dynamic>.from(subscriptionSnap.value as Map);
        setState(() {
          _currentPlanKey = subscriptionData['plan_key'];
          _isPremium = subscriptionData['isPremium'] == true;
        });
        debugPrint('[PremiumPage] Current plan: $_currentPlanKey, isPremium: $_isPremium');
      }
    } catch (e) {
      debugPrint('[PremiumPage] Error loading subscription: $e');
    }
  }

  Future<void> _initIAP() async {
    if (!Platform.isIOS) return;
    
    try {
      final available = await _inAppPurchase.isAvailable();
      setState(() {
        _storeAvailable = available;
      });
      
      if (!available) return;

      // Ascolta gli aggiornamenti degli acquisti
      _purchaseSub = _inAppPurchase.purchaseStream.listen(
        _onPurchaseUpdated,
        onError: (Object error) {
          _showErrorSnackBar('Purchase error: $error');
        },
        onDone: () {},
      );

      await _queryProducts();
    } catch (e) {
      _showErrorSnackBar('Store not available: $e');
    }
  }

  Future<void> _queryProducts() async {
    if (_isQueryingProducts) return;
    setState(() {
      _isQueryingProducts = true;
    });
    
    try {
      final response = await _inAppPurchase.queryProductDetails(_kProductIds);
      if (response.error != null) {
        _showErrorSnackBar('Products error: ${response.error!.message}');
      }
      if (response.productDetails.isEmpty) {
        if (response.notFoundIDs.isNotEmpty) {
          _showErrorSnackBar('Products not found: ${response.notFoundIDs.join(', ')}');
        }
      }
      setState(() {
        _products = response.productDetails;
      });
    } catch (e) {
      _showErrorSnackBar('Failed to fetch products: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isQueryingProducts = false;
        });
      }
    }
  }

  ProductDetails? _productForSelectedPlan() {
    final String id = _isAnnual
        ? (_selectedPlan == 0
            ? 'com.starter.annual.sub'
            : _selectedPlan == 1
                ? 'com.premium.annual.sub'
                : '') // Enterprise annual non disponibile per Apple Pay
        : (_selectedPlan == 0
            ? 'com.starter.sub'
            : _selectedPlan == 1
                ? 'com.premium.sub'
                : _selectedPlan == 2
                    ? 'com.enterprise.sub'
                    : '');
    
    if (id.isEmpty) return null;
    
    try {
      return _products.firstWhere((p) => p.id == id);
    } catch (_) {
      return null;
    }
  }

  bool _isCurrentPlan() {
    if (_currentPlanKey == null) return false;
    
    final selectedPlanKey = _isAnnual
        ? (_selectedPlan == 0
            ? 'starter_annual'
            : _selectedPlan == 1
                ? 'premium_annual'
                : 'enterprise_annual')
        : (_selectedPlan == 0
            ? 'starter'
            : _selectedPlan == 1
                ? 'premium'
                : 'enterprise');
    
    return _currentPlanKey == selectedPlanKey;
  }

  bool _isEnterpriseAnnual() {
    return _isAnnual && _selectedPlan == 2;
  }

  Future<void> _startPurchaseForSelectedPlan() async {
    if (!Platform.isIOS) {
      _showErrorSnackBar('Available on iOS only.');
      return;
    }
    if (!_storeAvailable) {
      _showErrorSnackBar('App Store not available.');
      return;
    }
    if (_isEnterpriseAnnual()) {
      _showErrorSnackBar('Enterprise Annual plan requires contact us.');
      return;
    }
    if (_products.isEmpty) {
      await _queryProducts();
      if (_products.isEmpty) {
        _showErrorSnackBar('No products available.');
        return;
      }
    }
    
    final product = _productForSelectedPlan();
    if (product == null) {
      _showErrorSnackBar('Product not available for the selected plan.');
      return;
    }

    setState(() {
      _isLoading = true;
    });

    try {
      final purchaseParam = PurchaseParam(productDetails: product);
      final success = await _inAppPurchase.buyNonConsumable(purchaseParam: purchaseParam);
      if (!success) {
        _showErrorSnackBar('Purchase not started.');
      }
    } catch (e) {
      _showErrorSnackBar('Purchase failed: $e');
      setState(() {
        _isLoading = false;
      });
    }
  }

  Future<void> _onPurchaseUpdated(List<PurchaseDetails> purchases) async {
    for (final purchase in purchases) {
      switch (purchase.status) {
        case PurchaseStatus.pending:
          setState(() {
            _isLoading = true;
          });
          break;
        case PurchaseStatus.canceled:
          _showErrorSnackBar('Purchase cancelled.');
          if (mounted) {
            setState(() {
              _isLoading = false;
            });
          }
          if (purchase.pendingCompletePurchase) {
            await _inAppPurchase.completePurchase(purchase);
          }
          break;
        case PurchaseStatus.error:
          _showErrorSnackBar('Error: ${purchase.error?.message ?? 'unknown'}');
          if (mounted) {
            setState(() {
              _isLoading = false;
            });
          }
          if (purchase.pendingCompletePurchase) {
            await _inAppPurchase.completePurchase(purchase);
          }
          break;
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          try {
            final product = _products.firstWhere(
              (p) => p.id == purchase.productID,
              orElse: () => _productForSelectedPlan() ?? (throw Exception('Product not found')),
            );
            
            final planKey = _isAnnual
                ? (_selectedPlan == 0
                    ? 'starter_annual'
                    : _selectedPlan == 1
                        ? 'premium_annual'
                        : 'enterprise_annual')
                : (_selectedPlan == 0
                    ? 'starter'
                    : _selectedPlan == 1
                        ? 'premium'
                        : 'enterprise');
            
            await _deliverPurchaseToUser(purchase, planKey, product);
            
            if (mounted) {
              setState(() {
                _isLoading = false;
                _currentPlanKey = planKey;
                _isPremium = true;
              });
              _showSuccessSnackBar('Purchase successful. Premium activated.');
            }
          } catch (e) {
            _showErrorSnackBar('Failed to deliver purchase: $e');
          } finally {
            if (purchase.pendingCompletePurchase) {
              await _inAppPurchase.completePurchase(purchase);
            }
          }
          break;
      }
    }
  }

  Future<void> _deliverPurchaseToUser(
    PurchaseDetails purchase,
    String planKey,
    ProductDetails product,
  ) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    // Determina crediti inclusi per piano
    final creditsByPlan = <String, int>{
      'starter': 150,
      'premium': 600,
      'enterprise': 5000,
      'starter_annual': 1800,
      'premium_annual': 7200,
      'enterprise_annual': 60000,
    };
    final includedMinutes = creditsByPlan[planKey] ?? 0;

    // Aggiorna subscription info
    final subscriptionPath = FirebaseDatabase.instance.ref()
        .child('users/${user.uid}/subscription');
    
    await subscriptionPath.set({
      'subscription_id': purchase.purchaseID,
      'status': 'active',
      'current_period_end': DateTime.now().add(Duration(days: _isAnnual ? 365 : 30)).millisecondsSinceEpoch,
      'cancel_at_period_end': false,
      'plan_key': planKey,
      'isPremium': true,
      'platform': 'ios_iap',
      'product_id': product.id,
      'updated_at': ServerValue.timestamp,
    });

    // Aggiorna quota crediti
    final quotaPath = FirebaseDatabase.instance.ref()
        .child('users/${user.uid}/video_quota');

    final availableSnap = await quotaPath.child('available_minutes').get();
    final currentAvailable = (availableSnap.exists && availableSnap.value is int)
        ? (availableSnap.value as int)
        : 0;
    await quotaPath.update({
      'available_minutes': currentAvailable + includedMinutes,
    });

    // Naviga alla pagina di successo
    if (mounted) {
      final subscriptionData = {
        'id': purchase.purchaseID,
        'status': 'active',
        'current_period_end': DateTime.now().add(Duration(days: _isAnnual ? 365 : 30)).millisecondsSinceEpoch,
        'cancel_at_period_end': false,
      };
      
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => PaymentSuccessPage(
            subscriptionData: subscriptionData,
            planKey: planKey,
          ),
        ),
      );
    }
  }

  void _showErrorSnackBar(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.error_outline, color: Colors.white, size: 20),
              const SizedBox(width: 12),
              Expanded(child: Text(message)),
            ],
          ),
          backgroundColor: Colors.red[600],
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          margin: const EdgeInsets.all(16),
        ),
      );
    }
  }

  void _showSuccessSnackBar(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.check_circle_outline, color: Colors.white, size: 20),
              const SizedBox(width: 12),
              Expanded(child: Text(message)),
            ],
          ),
          backgroundColor: Colors.green[600],
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          margin: const EdgeInsets.all(16),
        ),
      );
    }
  }

  Future<void> _contactUs() async {
    const email = 'support@clipgen.com';
    const subject = 'Enterprise Annual Plan Inquiry';
    const body = 'Hello,\n\nI am interested in the Enterprise Annual plan. Please contact me with more information.\n\nThank you.';
    
    final Uri emailUri = Uri(
      scheme: 'mailto',
      path: email,
      query: 'subject=${Uri.encodeComponent(subject)}&body=${Uri.encodeComponent(body)}',
    );
    
    if (await canLaunchUrl(emailUri)) {
      await launchUrl(emailUri);
    } else {
      _showErrorSnackBar('Could not open email client');
    }
  }

  String? _getPriceForPlan(String productId) {
    try {
      final product = _products.firstWhere((p) => p.id == productId);
      return product.price;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final plans = [
      {
        'title': 'Starter',
        'price': '€8,90',
        'period': '/month',
        'gradient': [const Color(0xFF667eea), const Color(0xFF764ba2)],
      },
      {
        'title': 'Premium',
        'price': '€29,90',
        'period': '/month',
        'gradient': [const Color(0xFFFF6B6B), const Color(0xFFEE0979)],
      },
      {
        'title': 'Enterprise',
        'price': '€200',
        'period': '/month',
        'gradient': [const Color(0xFF00C9FF), const Color(0xFF92FE9D)],
      },
    ];

    final selectedGradient = plans[_selectedPlan]['gradient'] as List<Color>;
    
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // Animated background like home page
          _buildAnimatedBackground(),
          
          // Floating Particles
          ...List.generate(20, (index) => _buildFloatingParticle(index)),
          CustomScrollView(
            controller: _scrollController,
            slivers: [
              SliverToBoxAdapter(
                child: _buildHeroHeader(context),
              ),
              SliverToBoxAdapter(
                child: _buildPlansCarousel(context),
              ),
              SliverPadding(
                padding: EdgeInsets.only(
                  bottom: 180 + MediaQuery.of(context).size.height * 0.13, // 160px + 7% dell'altezza dello schermo
                ),
              ),
            ],
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _buildStickyCTA(context),
          ),
        ],
      ),
    );
  }

  Widget _buildHeroHeader(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      height: 192,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(top: 40),
        child: Center(
          child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 32),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.08),
                borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: Colors.purple.withOpacity(0.3),
                width: 1.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.purple.withOpacity(0.15),
                    blurRadius: 20,
                    spreadRadius: 6,
                ),
                BoxShadow(
                  color: Colors.black.withOpacity(0.1),
                  blurRadius: 6,
                  offset: const Offset(0, 1),
                ),
              ],
            ),
            child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                      Text(
                        'Unlock the full potential',
                        style: TextStyle(
                          fontSize: 14,
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'Ethnocentric',
                          shadows: [
                            Shadow(
                              color: Colors.black.withOpacity(0.3),
                              offset: const Offset(0, 2),
                              blurRadius: 4,
                            ),
                          ],
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      // Toggle button for monthly/annual
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: Colors.purple.withOpacity(0.3),
                            width: 1,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _buildToggleOption('Monthly', !_isAnnual),
                            _buildToggleOption('Annual', _isAnnual),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildToggleOption(String text, bool isSelected) {
    return GestureDetector(
      onTap: () {
        setState(() {
          _isAnnual = text == 'Annual';
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? Colors.purple.withOpacity(0.3) : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          text,
          style: TextStyle(
            color: Colors.white,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
            fontSize: 12,
          ),
        ),
      ),
    );
  }

  Widget _buildPlansCarousel(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final plans = _isAnnual ? [
      {
        'name': 'Starter',
        'price': _getPriceForPlan('com.starter.annual.sub') ?? '€99/year',
        'features': [
          {
            'text': 'Minutes included: 1800',
            'icon': Icons.timer_outlined,
            'isAvailable': true,
          },
          {
            'text': 'Storage: 6 GB',
            'icon': Icons.storage_outlined,
            'isAvailable': true,
          },
          {
            'text': 'Max upload: 200 MB',
            'icon': Icons.upload_outlined,
            'isAvailable': true,
          },
          {
            'text': 'Resolution: 1080x1920',
            'icon': Icons.high_quality_outlined,
            'isAvailable': true,
          },
          {
            'text': 'Extra minute price: €0,06/min',
            'icon': Icons.euro_outlined,
            'isAvailable': true,
          },
        ],
      },
      {
        'name': 'Premium',
        'price': _getPriceForPlan('com.premium.annual.sub') ?? '€349/year',
        'features': [
          {
            'text': 'Minutes included: 7200',
            'icon': Icons.timer,
            'isAvailable': true,
          },
          {
            'text': 'Storage: 12 GB',
            'icon': Icons.storage,
            'isAvailable': true,
          },
          {
            'text': 'Max file upload: 300 MB',
            'icon': Icons.upload,
            'isAvailable': true,
          },
          {
            'text': 'Resolution: 1080x1920',
            'icon': Icons.high_quality,
            'isAvailable': true,
          },
          {
            'text': '5 organization members',
            'icon': Icons.group,
            'isAvailable': true,
          },
          {
            'text': 'Extra minute price: €0,05/min',
            'icon': Icons.euro,
            'isAvailable': true,
          },
        ],
      },
      {
        'name': 'Enterprise',
        'price': 'Contact Us',
        'features': [
          {
            'text': 'Minutes included: 60000',
            'icon': Icons.timer,
            'isAvailable': true,
          },
          {
            'text': 'Storage: 120 GB',
            'icon': Icons.storage,
            'isAvailable': true,
          },
          {
            'text': 'Max upload: 500 MB',
            'icon': Icons.upload,
            'isAvailable': true,
          },
          {
            'text': 'Resolution: 1080x1920',
            'icon': Icons.high_quality,
            'isAvailable': true,
          },
          {
            'text': '10 organization members',
            'icon': Icons.group,
            'isAvailable': true,
          },
          {
            'text': 'Extra minute price: €0,04/min',
            'icon': Icons.euro,
            'isAvailable': true,
          },
        ],
      },
    ] : [
      {
        'name': 'Starter',
        'price': _getPriceForPlan('com.starter.sub') ?? '€8,90/month',
        'features': [
          {
            'text': 'Minutes included: 150',
            'icon': Icons.timer_outlined,
            'isAvailable': true,
          },
          {
            'text': 'Storage: 500 MB',
            'icon': Icons.storage_outlined,
            'isAvailable': true,
          },
          {
            'text': 'Max upload: 200 MB',
            'icon': Icons.upload_outlined,
            'isAvailable': true,
          },
          {
            'text': 'Resolution: 1080x1920',
            'icon': Icons.high_quality_outlined,
            'isAvailable': true,
          },
          {
            'text': 'Extra minute price: €0,06/min',
            'icon': Icons.euro_outlined,
            'isAvailable': true,
          },
        ],
      },
      {
        'name': 'Premium',
        'price': _getPriceForPlan('com.premium.sub') ?? '€29,90/month',
        'features': [
          {
            'text': 'Minutes included: 600',
            'icon': Icons.timer,
            'isAvailable': true,
          },
          {
            'text': 'Storage: 1 GB',
            'icon': Icons.storage,
            'isAvailable': true,
          },
          {
            'text': 'Max file upload: 300 MB',
            'icon': Icons.upload,
            'isAvailable': true,
          },
          {
            'text': 'Resolution: 1080x1920',
            'icon': Icons.high_quality,
            'isAvailable': true,
          },
          {
            'text': '5 organization members',
            'icon': Icons.group,
            'isAvailable': true,
          },
          {
            'text': 'Extra minute price: €0,05/min',
            'icon': Icons.euro,
            'isAvailable': true,
          },
        ],
      },
      {
        'name': 'Enterprise',
        'price': _getPriceForPlan('com.enterprise.sub') ?? '€200/month',
        'features': [
          {
            'text': 'Minutes included: 5000',
            'icon': Icons.timer,
            'isAvailable': true,
          },
          {
            'text': 'Storage: 10 GB',
            'icon': Icons.storage,
            'isAvailable': true,
          },
          {
            'text': 'Max upload: 500 MB',
            'icon': Icons.upload,
            'isAvailable': true,
          },
          {
            'text': 'Resolution: 1080x1920',
            'icon': Icons.high_quality,
            'isAvailable': true,
          },
          {
            'text': '10 organization members',
            'icon': Icons.group,
            'isAvailable': true,
          },
          {
            'text': 'Extra minute price: €0,04/min',
            'icon': Icons.euro,
            'isAvailable': true,
          },
        ],
      },
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 30),
        SizedBox(
          height: 330,
          child: PageView.builder(
            controller: _pageController,
            onPageChanged: (index) {
              setState(() {
                _currentPage = index;
                _selectedPlan = index;
                _isMenuExpanded = true;
              });
            },
            padEnds: true,
            itemCount: plans.length,
            itemBuilder: (context, index) {
              final plan = plans[index];
              return Container(
                margin: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(25),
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
                  borderRadius: BorderRadius.circular(25),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            plan['name'] as String,
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.bold,
            color: Colors.white,
            fontFamily: 'Ethnocentric',
          ),
        ),
                      const SizedBox(height: 4),
                      ShaderMask(
                        shaderCallback: (Rect bounds) {
                          return LinearGradient(
                            colors: [
                              Color(0xFF667eea), // Colore iniziale: blu violaceo
                              Color(0xFF764ba2), // Colore finale: viola
                            ],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            transform: GradientRotation(135 * 3.14159 / 180), // 135 gradi
                          ).createShader(bounds);
                        },
                        child: Text(
                          plan['price'] as String,
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      ...(plan['features'] as List<Map<String, dynamic>>).asMap().entries.map((entry) {
                        final index = entry.key;
                        final feature = entry.value;
                        final isLast = index == (plan['features'] as List).length - 1;
                        return Padding(
                          padding: EdgeInsets.only(bottom: isLast ? 0 : 8),
                          child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: feature['isAvailable'] as bool
                                  ? ShaderMask(
                                      shaderCallback: (Rect bounds) {
                                        return LinearGradient(
                                          colors: [
                                            Color(0xFF667eea), // Colore iniziale: blu violaceo
                                            Color(0xFF764ba2), // Colore finale: viola
                                          ],
                                          begin: Alignment.topLeft,
                                          end: Alignment.bottomRight,
                                          transform: GradientRotation(135 * 3.14159 / 180), // 135 gradi
                                        ).createShader(bounds);
                                      },
                                      child: Icon(
                                        feature['icon'] as IconData,
            color: Colors.white,
                                        size: 18,
                                      ),
                                    )
                                  : Icon(
                                      feature['icon'] as IconData,
                                      color: Colors.grey[400],
                                      size: 18,
                                    ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                feature['text'] as String,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                      }).toList(),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(
            plans.length,
            (index) => AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              width: _currentPage == index ? 24 : 8,
              height: 8,
              margin: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(4),
                color: _currentPage == index
                    ? Colors.white
                    : Colors.white.withOpacity(0.4),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStickyCTA(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final plans = _isAnnual ? [
      {
        'title': 'Starter',
        'price': _getPriceForPlan('com.starter.annual.sub')?.replaceAll('/year', '') ?? '€99',
        'period': '/year',
        'gradient': [const Color(0xFF667eea), const Color(0xFF764ba2)],
      },
      {
        'title': 'Premium',
        'price': _getPriceForPlan('com.premium.annual.sub')?.replaceAll('/year', '') ?? '€349',
        'period': '/year',
        'gradient': [const Color(0xFFFF6B6B), const Color(0xFFEE0979)],
      },
      {
        'title': 'Enterprise',
        'price': 'Contact Us',
        'period': '',
        'gradient': [const Color(0xFF00C9FF), const Color(0xFF92FE9D)],
      },
    ] : [
      {
        'title': 'Starter',
        'price': _getPriceForPlan('com.starter.sub')?.replaceAll('/month', '') ?? '€8,90',
        'period': '/month',
        'gradient': [const Color(0xFF667eea), const Color(0xFF764ba2)],
      },
      {
        'title': 'Premium',
        'price': _getPriceForPlan('com.premium.sub')?.replaceAll('/month', '') ?? '€29,90',
        'period': '/month',
        'gradient': [const Color(0xFFFF6B6B), const Color(0xFFEE0979)],
      },
      {
        'title': 'Enterprise',
        'price': _getPriceForPlan('com.enterprise.sub')?.replaceAll('/month', '') ?? '€200',
        'period': '/month',
        'gradient': [const Color(0xFF00C9FF), const Color(0xFF92FE9D)],
      },
    ];

    final selectedPlan = plans[_selectedPlan];

    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.08),
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(20),
          topRight: Radius.circular(20),
        ),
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
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              selectedPlan['title'] as String,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                            if (selectedPlan['savings'] != null) ...[
                              const SizedBox(height: 4),
                              Text(
                                selectedPlan['savings'] as String,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: const Color(0xFF667eea),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 16),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          ShaderMask(
                            shaderCallback: (Rect bounds) {
                              return LinearGradient(
                                colors: [
                                  Color(0xFF667eea), // Colore iniziale: blu violaceo
                                  Color(0xFF764ba2), // Colore finale: viola
                                ],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                transform: GradientRotation(135 * 3.14159 / 180), // 135 gradi
                              ).createShader(bounds);
                            },
        child: Text(
                              selectedPlan['price'] as String,
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          Text(
                            selectedPlan['period'] as String,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: Colors.white.withOpacity(0.7),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 500),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topRight,
                          end: Alignment.bottomLeft,
                          colors: selectedPlan['gradient'] as List<Color>,
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: ElevatedButton(
                        onPressed: _isLoading ? null : () async {
                          if (_isCurrentPlan()) {
                            // Se è il piano corrente, mostra un messaggio
                            _showSuccessSnackBar('This is your current plan');
                          } else if (_isEnterpriseAnnual()) {
                            // Per Enterprise Annual, apri email
                            await _contactUs();
                          } else {
                            // Altrimenti procedi con Apple Pay
                            await _startPurchaseForSelectedPlan();
                          }
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.transparent,
                          shadowColor: Colors.transparent,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: _isLoading
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                                ),
                              )
                            : Text(
                                _isCurrentPlan() 
                                    ? 'Current Plan'
                                    : _isEnterpriseAnnual()
                                        ? 'Contact Us'
                                        : 'Select this plan',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                      ),
                    ),
                  ),
                  // Spazio ridotto sotto i pulsanti (ridotto di 1cm = 40px)
                  SizedBox(height: MediaQuery.of(context).size.height * 0.10 - 75),
                  // Spazio aggiuntivo per posizionare il menu più in basso come nella home page
                  SizedBox(height: 20),
                  // Menu di navigazione fisso in basso DENTRO la tendina
                  _buildFloatingNavBar(theme, isDark),
                ],
            ),
          ],
        ),
      ),
    );
  }

  // Navigation methods
  void _onNavItemTapped(int index) {
    setState(() {
      _selectedNavIndex = index;
    });
    
    switch (index) {
      case 0:
        // Navigate to home page
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (context) => const HomePage()),
        );
        break;
      case 1:
        // Navigate to AI Video page
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (context) => const SwiftiaVideoclipPage()),
        );
        break;
      case 2:
        // Navigate to settings page
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (context) => const SettingsPage()),
        );
        break;
      case 3:
        // Premium - stay on current page
        break;
    }
  }

  Widget _buildFloatingNavBar(ThemeData theme, bool isDark) {
    return Container(
      margin: const EdgeInsets.only(left: 10, right: 10, bottom: 5),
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
              _buildNavItem(0, Icons.home_outlined, Icons.home, theme, isDark, 'Home'),
              _buildNavItem(1, Icons.video_library_outlined, Icons.video_library, theme, isDark, 'AI Video'),
              _buildNavItem(2, Icons.settings_outlined, Icons.settings, theme, isDark, 'Settings'),
              _buildNavItem(3, Icons.star_outline, Icons.star, theme, isDark, 'Premium'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem(int index, IconData icon, IconData activeIcon, ThemeData theme, bool isDark, String label) {
    final isSelected = _selectedNavIndex == index;
    
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _onNavItemTapped(index),
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              isSelected 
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
                      color: Colors.white,
                      size: 22,
                    ),
              const SizedBox(height: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                  color: isSelected 
                      ? const Color(0xFF667eea)
                      : Colors.white,
                  shadows: isSelected ? null : [
                    Shadow(
                      color: Colors.black.withOpacity(0.5),
                      offset: const Offset(0, 1),
                      blurRadius: 2,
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
        ...List.generate(8, (index) => _buildGeometricShape(index)),
      ],
    );
  }

  Widget _buildGeometricShape(int index) {
    final random = math.Random(index);
    final size = random.nextDouble() * 100 + 50;
    final opacity = random.nextDouble() * 0.1 + 0.05;
    final color = index % 2 == 0 ? Colors.purple : Colors.blue;
    final speed = random.nextDouble() * 0.3 + 0.1;
    
    return Positioned(
      left: random.nextDouble() * MediaQuery.of(context).size.width,
      top: random.nextDouble() * MediaQuery.of(context).size.height * 2,
      child: AnimatedBuilder(
        animation: _fadeController,
        builder: (context, child) {
          return Transform.translate(
            offset: Offset(0, -_fadeController.value * speed * 100),
            child: Transform.rotate(
              angle: _fadeController.value * 0.002 * (index + 1),
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  color: color.withOpacity(opacity),
                  shape: index % 3 == 0 ? BoxShape.circle : BoxShape.rectangle,
                  borderRadius: index % 3 == 0 ? null : BorderRadius.circular(20),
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
    final size = random.nextDouble() * 6 + 3;
    final speed = random.nextDouble() * 0.5 + 0.1;
    
    return Positioned(
      left: random.nextDouble() * MediaQuery.of(context).size.width,
      top: random.nextDouble() * MediaQuery.of(context).size.height * 2,
      child: AnimatedBuilder(
        animation: _fadeController,
        builder: (context, child) {
          return Transform.translate(
            offset: Offset(0, -_fadeController.value * speed * 100),
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: Colors.purple.withOpacity(0.4),
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.purple.withOpacity(0.6),
                    blurRadius: 15,
                    spreadRadius: 3,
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
