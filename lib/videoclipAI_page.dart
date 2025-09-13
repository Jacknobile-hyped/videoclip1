import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/cupertino.dart';
import 'package:lottie/lottie.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:http/http.dart' as http;
import 'package:video_player/video_player.dart';
import 'package:onesignal_flutter/onesignal_flutter.dart';
import 'dart:convert';
import '../services/swiftia_service.dart';
import '../services/firebase_job_service.dart';
import '../services/email_service.dart';
import 'dart:async';
import 'dart:ui'; // Added for ImageFilter
import 'dart:math' as math;
import 'home_page.dart';
import 'settings_page.dart';
import 'premium_page_wrapper.dart';
import 'widgets/unified_navigation_bar.dart';

// Enum for videoclip steps
enum VideoclipStep { input, processing, shorts, render, complete }

class SwiftiaVideoclipPage extends StatefulWidget {
  const SwiftiaVideoclipPage({super.key});

  static const String routeName = '/videoclip';

  @override
  State<SwiftiaVideoclipPage> createState() => _SwiftiaVideoclipPageState();
}

class _SwiftiaVideoclipPageState extends State<SwiftiaVideoclipPage>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  final _formKey = GlobalKey<FormState>();
  final _youtubeUrlController = TextEditingController();
  final _jobNameController = TextEditingController();
  final _watermarkUrlController = TextEditingController();
  final _textColorController = TextEditingController();
  final _textSizeController = TextEditingController();
  
  String? _selectedPreset;
  static const String _apiKey = 'NGEwMGZmMDItY2RkNy00ZDc3LWI0NzEtZGYzM2FhZWU1OGUz';
  bool _isLoading = false;
  bool _isJobCreated = false;
  bool _isJobCompleted = false;
  bool _isRendering = false;
  bool _isRenderCompleted = false;
  
  String? _currentJobId;
  String? _currentRenderId;
  List<Map<String, dynamic>> _generatedShorts = [];
  
  // OneSignal App ID from the documentation
  static const String _oneSignalAppId = '51dba83e-8c08-4e36-a2a4-ad456384aac0';
  Map<String, dynamic>? _selectedShort;
  String? _renderedVideoUrl;
  double _renderProgress = 0.0;
  
  // Video duration
  String? _videoDuration;
  bool _isLoadingDuration = false;
  
  Timer? _statusCheckTimer;
  Timer? _renderProgressTimer;
  
  late AnimationController _loadingAnimationController;
  late AnimationController _successAnimationController;
  late AnimationController _fadeController;
  late AnimationController _slideController;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;
  
  // Current step in the videoclip process
  VideoclipStep _currentStep = VideoclipStep.input;
  
 // AI Video is selected by default
  
  // PageController for horizontal swiping
  late PageController _pageController;
  
  // Page controller for shorts snapping and current index
  late PageController _shortsPageController;
  int _currentShortIndex = 0;
  
  // Video player controller for rendered video
  VideoPlayerController? _videoPlayerController;
  
  // Video controllers for shorts preview
  Map<String, VideoPlayerController> _shortsVideoControllers = {};
  Map<String, bool> _shortsVideoInitialized = {};
  Map<String, bool> _shortsVideoPlayingState = {};
  Map<String, bool> _shortsShowPauseIcon = {};
  
  // Video initialization queue for shorts
  List<MapEntry<String, String>> _shortsVideoInitQueue = [];
  bool _isShortsVideoInitInProgress = false;
  Set<String> _shortsQueuedOrInitializing = {};
  
  // Video controls state
  bool _showControls = false;
  bool _isFullScreen = false;
  bool _isVideoInitialized = false;
  Duration _currentPosition = Duration.zero;
  Duration _videoPlayerDuration = Duration.zero;
  
  // Original video details
  Map<String, dynamic>? _originalVideoDetails;
  bool _isLoadingOriginalVideo = false;
  
  // Firebase refs (for OneSignal player id lookup)
  final DatabaseReference _database = FirebaseDatabase.instance.ref();
  final User? _currentUser = FirebaseAuth.instance.currentUser;
  
  // Notification settings
  bool _notificationsEnabled = true;
  
  // Rendering customization options
  String _selectedRenderingPreset = 'DEFAULT'; // Will be synchronized with _selectedPreset
  bool _useCustomWatermark = false;
  String _watermarkUrl = '';
  String _watermarkPosition = 'bottom-right';
  double _watermarkOpacity = 0.9;
  int _maxWordsPerPage = 5;
  bool _useCustomTextStyle = false;
  String _textColor = '#ffffff';
  String _textSize = '24px';
  
  // Keyboard visibility state
  bool _isKeyboardVisible = false;
  
  @override
  void initState() {
    super.initState();
    
    // Load notification settings
    _loadNotificationSettings();
    
    // Set up notification settings listener
    _setupNotificationSettingsListener();
    
    // Initialize OneSignal
    OneSignal.initialize(_oneSignalAppId);
    
    // Set up OneSignal player ID listener and save to Firebase
    OneSignal.Notifications.addPermissionObserver((state) {
      print('[OneSignal] Permission state changed: $state');
    });
    
    OneSignal.User.pushSubscription.addObserver((state) {
      print('[OneSignal] Push subscription state changed: $state');
      final playerId = state.current.id;
      if (playerId != null) {
        _saveOneSignalPlayerId(playerId);
      }
    });
    
    // Get current player ID if available
    OneSignal.User.pushSubscription.optIn();
    
    _loadingAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    );
    _successAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    );
    
    _fadeController = AnimationController(
      duration: const Duration(milliseconds: 800),
      vsync: this,
    );
    
    _slideController = AnimationController(
      duration: const Duration(milliseconds: 600),
      vsync: this,
    );
    
    _fadeAnimation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(
      parent: _fadeController,
      curve: Curves.easeOut,
    ));
    
    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.3),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _slideController,
      curve: Curves.easeOutCubic,
    ));
    
    _fadeController.forward();
    _slideController.forward();
    
    // Initialize the PageController
    _pageController = PageController(initialPage: _currentStep.index);
    _shortsPageController = PageController(viewportFraction: 0.9);
    
    // Add listener to URL controller for real-time button state updates and duration calculation
    _youtubeUrlController.addListener(() {
      setState(() {});
      _checkAndGetVideoDuration();
    });
    
    // Add listeners to rendering customization controllers for real-time button state updates
    _watermarkUrlController.addListener(() {
      setState(() {});
    });
    _textColorController.addListener(() {
      setState(() {});
    });
    _textSizeController.addListener(() {
      setState(() {});
    });
    
    _setupInitialJobName();
    
    // Inizializza i controller con i valori di default
    _watermarkUrlController.text = _watermarkUrl;
    _textColorController.text = _textColor;
    _textSizeController.text = _textSize;
    
    // Controlla se c'è un processo in corso e riprendi il controllo
    _checkForOngoingProcess();
    
    // Add observer for app lifecycle
    WidgetsBinding.instance.addObserver(this);
  }
  
  // Metodo per controllare se c'è un processo in corso
  Future<void> _checkForOngoingProcess() async {
    // Carica lo stato salvato
    await _loadProcessState();
    
    // Se c'è un job ID salvato, controlla il suo stato
    if (_currentJobId != null && _isJobCreated && !_isJobCompleted) {
      // Riprendi il controllo del processo
      _startStatusCheck();
      
      // Vai al step di processing
      setState(() {
        _currentStep = VideoclipStep.processing;
      });
      _pageController.animateToPage(
        _currentStep.index,
        duration: Duration(milliseconds: 400),
        curve: Curves.easeInOut,
      );
    }
  }
  
  // Metodo per salvare lo stato del processo
  Future<void> _saveProcessState() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('swiftia_job_id', _currentJobId ?? '');
    await prefs.setBool('swiftia_job_created', _isJobCreated);
    await prefs.setBool('swiftia_job_completed', _isJobCompleted);
    await prefs.setString('swiftia_current_step', _currentStep.name);
  }
  
  // Metodo per caricare lo stato del processo
  Future<void> _loadProcessState() async {
    final prefs = await SharedPreferences.getInstance();
    final jobId = prefs.getString('swiftia_job_id');
    final jobCreated = prefs.getBool('swiftia_job_created') ?? false;
    final jobCompleted = prefs.getBool('swiftia_job_completed') ?? false;
    final stepName = prefs.getString('swiftia_current_step');
    
    if (jobId != null && jobId.isNotEmpty) {
      setState(() {
        _currentJobId = jobId;
        _isJobCreated = jobCreated;
        _isJobCompleted = jobCompleted;
        if (stepName != null) {
          _currentStep = VideoclipStep.values.firstWhere(
            (step) => step.name == stepName,
            orElse: () => VideoclipStep.input,
          );
        }
      });
    }
  }
  
  // Metodo per pulire lo stato salvato
  Future<void> _clearProcessState() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('swiftia_job_id');
    await prefs.remove('swiftia_job_created');
    await prefs.remove('swiftia_job_completed');
    await prefs.remove('swiftia_current_step');
  }
  
  // Metodo per avviare il controllo dello stato
  void _startStatusCheck() {
    // Controlla se il timer è già attivo
    if (_statusCheckTimer?.isActive == true) {
      print('[UI] Status check timer already active, skipping');
      return;
    }
    
    _statusCheckTimer?.cancel();
    print('[UI] Starting status check with 30 second interval');
    _statusCheckTimer = Timer.periodic(const Duration(seconds: 30), (timer) {
      _checkJobStatus();
    });
  }
  
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      // Ferma tutti i video quando l'app va in background o viene chiusa
      _stopAllShortsVideos();
    }
  }

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _loadingAnimationController.dispose();
    _successAnimationController.dispose();
    _fadeController.dispose();
    _slideController.dispose();
    
    // Non cancellare i timer se c'è un processo in corso
    // Questo permette al processo di continuare in background
    if (!_isJobCreated || _isJobCompleted) {
    _statusCheckTimer?.cancel();
    _renderProgressTimer?.cancel();
    }
    
    _youtubeUrlController.dispose();
    _jobNameController.dispose();
    _watermarkUrlController.dispose();
    _textColorController.dispose();
    _textSizeController.dispose();
    _pageController.dispose();
    _shortsPageController.dispose();
    _videoPlayerController?.dispose();
    
    // Dispose shorts video controllers
    for (var controller in _shortsVideoControllers.values) {
      controller.dispose();
    }
    _shortsVideoControllers.clear();
    _shortsVideoInitialized.clear();
    _shortsVideoPlayingState.clear();
    _shortsShowPauseIcon.clear();
    
    super.dispose();
  }
  
  
  void _setupInitialJobName() {
    final now = DateTime.now();
    _jobNameController.text = 'Videoclip_${now.day}_${now.month}_${now.year}';
  }
  
  Future<void> _checkAndGetVideoDuration() async {
    final url = _youtubeUrlController.text.trim();
    if (url.isEmpty) {
      setState(() {
        _videoDuration = null;
        _isLoadingDuration = false;
      });
      return;
    }
    
    if (!SwiftiaService.isValidYouTubeUrl(url)) {
      setState(() {
        _videoDuration = null;
        _isLoadingDuration = false;
      });
      return;
    }
    
    setState(() {
      _isLoadingDuration = true;
    });
    
    try {
      final videoId = SwiftiaService.extractYouTubeVideoId(url);
      if (videoId != null) {
        final duration = await SwiftiaService.getYouTubeVideoDuration(videoId);
        setState(() {
          _videoDuration = duration;
          _isLoadingDuration = false;
        });
      }
    } catch (e) {
      print('Error getting video duration: $e');
      setState(() {
        _videoDuration = null;
        _isLoadingDuration = false;
      });
    }
  }

  // Load original video details for display in step 2
  Future<void> _loadOriginalVideoDetails() async {
    if (_youtubeUrlController.text.trim().isEmpty) return;
    
    final videoId = SwiftiaService.extractYouTubeVideoId(_youtubeUrlController.text.trim());
    if (videoId == null) return;
    
    setState(() {
      _isLoadingOriginalVideo = true;
    });
    
    try {
      final details = await SwiftiaService.getYouTubeVideoDetails(videoId);
      setState(() {
        _originalVideoDetails = details;
        _isLoadingOriginalVideo = false;
      });
    } catch (e) {
      print('Error loading original video details: $e');
      setState(() {
        _originalVideoDetails = null;
        _isLoadingOriginalVideo = false;
      });
    }
  }

  // Metodo per verificare se il form di rendering è valido
  bool _isRenderFormValid() {
    // Verifica che sia stato selezionato uno short valido
    if (_selectedShort == null || !_selectedShort!.containsKey('id')) return false;
    
    // Se non ci sono opzioni personalizzate abilitate, il form è sempre valido
    if (!_useCustomWatermark && !_useCustomTextStyle && _maxWordsPerPage == 5) return true;
    
    // Verifica watermark se abilitato
    if (_useCustomWatermark) {
      if (_watermarkUrlController.text.trim().isEmpty) return false;
      if (!_isValidWatermarkUrl(_watermarkUrlController.text.trim())) return false;
    }
    
    // Verifica testo personalizzato se abilitato
    if (_useCustomTextStyle) {
      if (_textColorController.text.trim().isEmpty || _textSizeController.text.trim().isEmpty) return false;
      if (!_isValidColor(_textColorController.text.trim())) return false;
      if (!_isValidFontSize(_textSizeController.text.trim())) return false;
    }
    
    // Verifica maxWordsPerPage (deve essere un numero positivo)
    if (_maxWordsPerPage <= 0 || _maxWordsPerPage > 20) return false;
    
    return true;
  }

  // Metodo per validare il formato del colore (esadecimale CSS)
  bool _isValidColor(String color) {
    // Formato esadecimale CSS: #ffffff, #ffffffed (con alpha)
    final colorRegex = RegExp(r'^#([A-Fa-f0-9]{6}|[A-Fa-f0-9]{8})$');
    return colorRegex.hasMatch(color);
  }

  // Metodo per validare il formato della dimensione font (CSS)
  bool _isValidFontSize(String fontSize) {
    // Formato CSS: 24px, 32px, 1.5em, 2rem, ecc.
    final fontSizeRegex = RegExp(r'^\d+(\.\d+)?(px|em|rem|pt|%|vw|vh)$');
    return fontSizeRegex.hasMatch(fontSize);
  }

  // Metodo per validare l'URL del watermark
  bool _isValidWatermarkUrl(String url) {
    try {
      final uri = Uri.parse(url);
      // Verifica che sia un URL valido e che punti a un'immagine
      return uri.hasScheme && 
             (uri.scheme == 'http' || uri.scheme == 'https') &&
             uri.hasAuthority &&
             _isImageUrl(url);
    } catch (e) {
      return false;
    }
  }

  // Metodo per verificare se l'URL punta a un'immagine
  bool _isImageUrl(String url) {
    final imageExtensions = ['.png', '.jpg', '.jpeg', '.gif', '.webp', '.svg'];
    final lowerUrl = url.toLowerCase();
    return imageExtensions.any((ext) => lowerUrl.endsWith(ext));
  }
  
  Future<void> _createJob() async {
    if (!_formKey.currentState!.validate()) return;
    
    final youtubeUrl = _youtubeUrlController.text.trim();
    final videoId = SwiftiaService.extractYouTubeVideoId(youtubeUrl);
    
    if (videoId == null) {
      _showErrorSnackBar('Invalid YouTube URL');
      return;
    }
    
    setState(() {
      _isLoading = true;
    });
    
    try {
      print('[UI] Creating job for YouTube ID: $videoId');
      print('[UI] Job name: ${_jobNameController.text.trim()}');
      
      final result = await SwiftiaService.createVideoShortsJob(
        youtubeVideoId: videoId,
        jobName: _jobNameController.text.trim(),
      );
      
      print('[UI] Job created successfully: $result');
      
      setState(() {
        _currentJobId = result['jobId'];
        _isJobCreated = true;
        _isLoading = false;
        _currentStep = VideoclipStep.processing;
      });
      
      // Carica i dettagli del video originale per il secondo step
      _loadOriginalVideoDetails();
      
      // Salva il job in Firebase
      await _saveJobToFirebase(
        jobId: result['jobId'],
        youtubeVideoId: videoId,
        youtubeUrl: _youtubeUrlController.text.trim(),
        jobName: _jobNameController.text.trim(),
        status: 'PROCESSING',
        shorts: [],
        preset: _selectedPreset,
      );
      
      // Salva lo stato del processo
      await _saveProcessState();
      
      _startStatusChecking();
      
      // Navigate to processing step
      _pageController.animateToPage(
        _currentStep.index,
        duration: Duration(milliseconds: 400),
        curve: Curves.easeInOut,
      );
      
    } catch (e) {
      print('[UI] Error creating job: $e');
      setState(() {
        _isLoading = false;
      });
      
      // Parse error message for better user experience
      String errorMessage = 'Error creating job: $e';
      if (e.toString().contains('201')) {
        errorMessage = 'Job created with warning. Please check the job status.';
        // Even with warning, we might have a job ID
        if (e.toString().contains('jobId')) {
          // Try to extract job ID from error message
          final match = RegExp(r'jobId[:\s]+([a-zA-Z0-9_-]+)').firstMatch(e.toString());
          if (match != null) {
            final extractedJobId = match.group(1);
            setState(() {
              _currentJobId = extractedJobId;
              _isJobCreated = true;
            });
            
            // Salva il job in Firebase anche se con warning
            await _saveJobToFirebase(
              jobId: extractedJobId!,
              youtubeVideoId: videoId,
              youtubeUrl: _youtubeUrlController.text.trim(),
              jobName: _jobNameController.text.trim(),
              status: 'PROCESSING',
              shorts: [],
              preset: _selectedPreset,
            );
            
            _startStatusChecking();
            return;
          }
        }
      } else {
        // Salva l'errore in Firebase se abbiamo un job ID
        if (_currentJobId != null) {
          await _updateJobInFirebase(
            jobId: _currentJobId!,
            status: 'FAILED',
            error: {
              'message': e.toString(),
              'code': 'JOB_CREATION_FAILED',
              'timestamp': DateTime.now().toIso8601String(),
            },
          );
        }
      }
      
      _showErrorSnackBar(errorMessage);
    }
  }
  
  void _startStatusChecking() {
    // Controlla se il timer è già attivo
    if (_statusCheckTimer?.isActive == true) {
      print('[UI] Status checking timer already active, skipping');
      return;
    }
    
    _statusCheckTimer?.cancel();
    print('[UI] Starting status checking with 30 second interval');
    _statusCheckTimer = Timer.periodic(const Duration(seconds: 30), (timer) {
      _checkJobStatus();
    });
  }
  
  // Metodo per fermare il processo di generazione
  void _stopGenerationProcess() {
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (context) => AlertDialog(
        backgroundColor: Colors.grey[900],
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: ShaderMask(
          shaderCallback: (Rect bounds) {
            return const LinearGradient(
              colors: [Color(0xFF667eea), Color(0xFF764ba2)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ).createShader(bounds);
          },
          child: const Text(
            'Stop Generation',
            style: TextStyle(color: Colors.white, fontFamily: 'Ethnocentric'),
          ),
        ),
        content: const Text(
          'Are you sure you want to stop the video generation process? This action cannot be undone and you will lose your current progress.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel', style: TextStyle(color: Colors.grey)),
          ),
          ShaderMask(
            shaderCallback: (Rect bounds) {
              return const LinearGradient(
                colors: [Color(0xFF667eea), Color(0xFF764ba2)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ).createShader(bounds);
            },
            child: TextButton(
              onPressed: () {
                Navigator.pop(context);
                _confirmStopGeneration();
              },
              child: const Text('Stop Process', style: TextStyle(color: Colors.white)),
            ),
          ),
        ],
      ),
    );
  }

  // Metodo per confermare lo stop del processo
  void _confirmStopGeneration() async {
    try {
      print('[UI] Stopping generation process...');
      
      // Cancella i timer immediatamente
      _statusCheckTimer?.cancel();
      _renderProgressTimer?.cancel();
      _statusCheckTimer = null;
      _renderProgressTimer = null;
      
      print('[UI] Timers cancelled');
      
      // Reset dello stato
      setState(() {
        _isJobCreated = false;
        _isJobCompleted = false;
        _isRendering = false;
        _isRenderCompleted = false;
        _currentJobId = null;
        _currentRenderId = null;
        _generatedShorts = [];
        _selectedShort = null;
        _renderedVideoUrl = null;
        _renderProgress = 0.0;
        _currentStep = VideoclipStep.input;
      });
      
      // Pulisci lo stato salvato
      await _clearProcessState();
      
      // Naviga al primo step
      _pageController.animateToPage(
        _currentStep.index,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeInOut,
      );
      
      print('[UI] Generation process stopped successfully');
      _showSuccessSnackBar('Generation process stopped successfully');
      
    } catch (e) {
      print('[UI] Error stopping generation process: $e');
      _showErrorSnackBar('Error stopping process: $e');
    }
  }

  Future<void> _checkJobStatus() async {
    if (_currentJobId == null) return;
    
    // Controlla se il processo è stato fermato
    if (_statusCheckTimer?.isActive != true) {
      print('[UI] Status check timer not active, skipping job status check');
      return;
    }
    
    print('[UI] Checking job status for ID: $_currentJobId');
    try {
      final status = await SwiftiaService.getJobStatus(_currentJobId!);
      
      if (status['status'] == 'COMPLETED') {
        _statusCheckTimer?.cancel();
        setState(() {
          _isJobCompleted = true;
          _generatedShorts = _extractShorts(status['data']['shorts'] ?? []);
          _currentStep = VideoclipStep.shorts;
        });
        
        if (_generatedShorts.isNotEmpty) {
          _selectedShort = _generatedShorts.first;
          
          // Carica i dati completi dal Firebase per ogni short
          for (int i = 0; i < _generatedShorts.length; i++) {
            final short = _generatedShorts[i];
            _loadShortDataFromFirebase(
              _currentJobId!,
              short,
              '${short['id']}_${_currentJobId}',
            );
          }
        }
        
        // Sottrai i crediti video basati sulla durata del video YouTube
        await _deductVideoCredits();
        
        // Aggiorna il job in Firebase con i shorts generati
        await _updateJobInFirebase(
          jobId: _currentJobId!,
          status: 'COMPLETED',
          shorts: _generatedShorts,
        );
        
        // Salva lo stato del processo completato
        await _saveProcessState();
        
        // Invia una notifica push tramite OneSignal all'utente corrente
        await _sendAnalysisCompletedNotification();
        
        // Invia una notifica email all'utente corrente
        await _sendVideoGenerationCompletedEmail();
        
        // Salva le informazioni di completamento dell'analisi in Firebase
        await _saveAnalysisCompletionToFirebase();
        
        _showSuccessSnackBar('Job completed! ${_generatedShorts.length} shorts generated.');
        
        // Navigate to shorts step
        _pageController.animateToPage(
          _currentStep.index,
          duration: Duration(milliseconds: 400),
          curve: Curves.easeInOut,
        );
        
      } else if (status['status'] == 'FAILED') {
        _statusCheckTimer?.cancel();
        
        // Aggiorna il job in Firebase con l'errore
        await _updateJobInFirebase(
          jobId: _currentJobId!,
          status: 'FAILED',
          error: {
            'message': status['error']?['message'] ?? 'Unknown error',
            'code': status['error']?['code'] ?? 'JOB_FAILED',
            'timestamp': DateTime.now().toIso8601String(),
          },
        );
        
        _showErrorSnackBar('Job failed: ${status['error']?['message'] ?? 'Unknown error'}');
      }
      // If still processing, continue checking
      
    } catch (e) {
      print('Error checking job status: $e');
    }
  }
  
  // Method to load notification settings from Firebase
  Future<void> _loadNotificationSettings() async {
    if (_currentUser == null) return;
    
    try {
      final userRef = _database.child('users').child(_currentUser!.uid);
      final profileSnapshot = await userRef.child('profile').get();
      
      if (profileSnapshot.exists && profileSnapshot.value is Map) {
        final profileData = Map<String, dynamic>.from(profileSnapshot.value as Map);
        setState(() {
          _notificationsEnabled = profileData['notificationsEnabled'] ?? true;
        });
        print('[Notifications] Settings loaded: $_notificationsEnabled');
      }
    } catch (e) {
      print('[Notifications] Error loading notification settings: $e');
      // Keep default value (true) if loading fails
    }
  }
  
  // Method to set up real-time listener for notification settings
  void _setupNotificationSettingsListener() {
    if (_currentUser == null) return;
    
    _database
        .child('users')
        .child(_currentUser!.uid)
        .child('profile')
        .child('notificationsEnabled')
        .onValue
        .listen((DatabaseEvent event) {
      if (event.snapshot.exists) {
        final enabled = event.snapshot.value as bool? ?? true;
        setState(() {
          _notificationsEnabled = enabled;
        });
        print('[Notifications] Settings updated in real-time: $_notificationsEnabled');
      }
    });
  }
  
  // Method to send email notification when video generation is completed
  Future<void> _sendVideoGenerationCompletedEmail() async {
    try {
      if (_currentUser == null || _currentJobId == null) return;
      
      // Check if notifications are enabled
      if (!_notificationsEnabled) {
        print('[Email] Notifications disabled, skipping email notification');
        return;
      }
      
      // Get user's email and name from Firebase
      final userRef = _database.child('users').child(_currentUser!.uid);
      final profileSnapshot = await userRef.child('profile').get();
      
      if (!profileSnapshot.exists) {
        print('[Email] User profile not found');
        return;
      }
      
      final profileData = Map<String, dynamic>.from(profileSnapshot.value as Map);
      final userEmail = profileData['email'] as String?;
      
      // Get user name from profile displayName
      String userName = profileData['displayName'] as String? ?? '';
      
      if (userEmail == null || userEmail.isEmpty) {
        print('[Email] User email not found in profile');
        return;
      }
      
      // Send email notification
      final success = await EmailService.sendVideoGenerationCompletedEmail(
        email: userEmail,
        userName: userName,
        shortsCount: _generatedShorts.length,
        jobId: _currentJobId!,
      );
      
      if (success) {
        print('[Email] Video generation completed email sent successfully to: $userEmail');
      } else {
        print('[Email] Failed to send video generation completed email');
      }
      
    } catch (e) {
      print('[Email] Error sending video generation completed email: $e');
    }
  }

  // Method to send OneSignal push notification when video analysis is completed
  Future<void> _sendAnalysisCompletedNotification() async {
    try {
      // Check if notifications are enabled
      if (!_notificationsEnabled) {
        print('[OneSignal] Notifications disabled, skipping push notification');
        return;
      }
      
      // Get user's OneSignal player ID from Firebase
      String? playerId;
      if (_currentUser != null) {
        final userRef = _database.child('users').child(_currentUser!.uid);
        final snapshot = await userRef.child('onesignal_player_id').get();
        if (snapshot.exists) {
          playerId = snapshot.value as String?;
        }
      }
      
      // Send notification using OneSignal REST API
      final url = Uri.parse('https://onesignal.com/api/v1/notifications');
      final headers = {
        'Content-Type': 'application/json; charset=utf-8',
        'Authorization': 'Basic NGEwMGZmMDItY2RkNy00ZDc3LWI0NzEtZGYzM2FhZWU1OGUz', // Base64 encoded REST API Key
      };
      
      Map<String, dynamic> body = {
        'app_id': _oneSignalAppId,
        'headings': {'en': 'Video Analysis Complete'},
        'contents': {'en': '🎉 Your video analysis is complete! Check out your generated shorts.'},
        'data': {
          'jobId': _currentJobId,
          'shortsCount': _generatedShorts.length,
          'type': 'video_analysis_complete'
        },
      };
      
      // Target specific user if player ID is available, otherwise send to all
      if (playerId != null && playerId.isNotEmpty) {
        body['include_player_ids'] = [playerId];
        print('[OneSignal] Sending analysis notification to specific user: $playerId');
      } else {
        body['included_segments'] = ['All'];
        print('[OneSignal] Sending analysis notification to all users (no player ID found)');
      }
      
      final response = await http.post(url, headers: headers, body: jsonEncode(body));
      
      if (response.statusCode == 200) {
        print('[OneSignal] Analysis notification sent successfully for job: $_currentJobId');
      } else {
        print('[OneSignal] Error sending analysis notification: ${response.statusCode} - ${response.body}');
      }
    } catch (e) {
      print('[OneSignal] Error sending analysis notification: $e');
    }
  }
  
  // Method to send OneSignal push notification when video rendering is completed
  Future<void> _sendRenderCompletedNotification() async {
    try {
      // Check if notifications are enabled
      if (!_notificationsEnabled) {
        print('[OneSignal] Notifications disabled, skipping render notification');
        return;
      }
      
      // Get user's OneSignal player ID from Firebase
      String? playerId;
      if (_currentUser != null) {
        final userRef = _database.child('users').child(_currentUser!.uid);
        final snapshot = await userRef.child('onesignal_player_id').get();
        if (snapshot.exists) {
          playerId = snapshot.value as String?;
        }
      }
      
      // Send notification using OneSignal REST API
      final url = Uri.parse('https://onesignal.com/api/v1/notifications');
      final headers = {
        'Content-Type': 'application/json; charset=utf-8',
        'Authorization': 'Basic NGEwMGZmMDItY2RkNy00ZDc3LWI0NzEtZGYzM2FhZWU1OGUz', // Base64 encoded REST API Key
      };
      
      Map<String, dynamic> body = {
        'app_id': _oneSignalAppId,
        'headings': {'en': 'Video Rendering Complete'},
        'contents': {'en': '🎬 Your video is ready! Download and share your AI-generated video short.'},
        'data': {
          'jobId': _currentJobId,
          'renderId': _currentRenderId,
          'videoUrl': _renderedVideoUrl,
          'type': 'video_render_complete'
        },
      };
      
      // Target specific user if player ID is available, otherwise send to all
      if (playerId != null && playerId.isNotEmpty) {
        body['include_player_ids'] = [playerId];
        print('[OneSignal] Sending render notification to specific user: $playerId');
      } else {
        body['included_segments'] = ['All'];
        print('[OneSignal] Sending render notification to all users (no player ID found)');
      }
      
      final response = await http.post(url, headers: headers, body: jsonEncode(body));
      
      if (response.statusCode == 200) {
        print('[OneSignal] Render completion notification sent successfully for job: $_currentJobId');
      } else {
        print('[OneSignal] Error sending render completion notification: ${response.statusCode} - ${response.body}');
      }
    } catch (e) {
      print('[OneSignal] Error sending render completion notification: $e');
    }
  }
  
  // Method to save OneSignal player ID to Firebase
  Future<void> _saveOneSignalPlayerId(String playerId) async {
    try {
      if (_currentUser != null) {
        final userRef = _database.child('users').child(_currentUser!.uid);
        await userRef.child('onesignal_player_id').set(playerId);
        print('[OneSignal] Player ID saved to Firebase: $playerId');
      }
    } catch (e) {
      print('[OneSignal] Error saving player ID to Firebase: $e');
    }
  }
  
  // Method to completely reset the page and stop any ongoing processes
  Future<void> _resetPage() async {
    try {
      // Stop all timers
      _statusCheckTimer?.cancel();
      _renderProgressTimer?.cancel();
      
      // Stop video player if playing
      if (_videoPlayerController != null) {
        await _videoPlayerController!.dispose();
        _videoPlayerController = null;
      }
      
      // Stop and dispose shorts video players
      _stopAllShortsVideos();
      for (var controller in _shortsVideoControllers.values) {
        controller.dispose();
      }
      _shortsVideoControllers.clear();
      _shortsVideoInitialized.clear();
      _shortsVideoPlayingState.clear();
      _shortsShowPauseIcon.clear();
      
      // Reset all state variables
      setState(() {
        _isLoading = false;
        _isJobCreated = false;
        _isJobCompleted = false;
        _isRendering = false;
        _isRenderCompleted = false;
        _currentJobId = null;
        _currentRenderId = null;
        _generatedShorts.clear();
        _selectedShort = null;
        _renderedVideoUrl = null;
        _renderProgress = 0.0;
        _currentStep = VideoclipStep.input;
        _videoDuration = null;
        _originalVideoDetails = null;
        _isLoadingOriginalVideo = false;
        _isVideoInitialized = false;
        _currentPosition = Duration.zero;
        _videoPlayerDuration = Duration.zero;
      });
      
      // Clear form controllers
      _youtubeUrlController.clear();
      _jobNameController.clear();
      _watermarkUrlController.clear();
      _textColorController.clear();
      _textSizeController.clear();
      _selectedPreset = null;
      
      // Clear saved process state
      await _clearProcessState();
      
      // Navigate to first step
      _pageController.animateToPage(
        0,
        duration: Duration(milliseconds: 400),
        curve: Curves.easeInOut,
      );
      
      print('[Reset] Page completely reset to initial state');
    } catch (e) {
      print('[Reset] Error resetting page: $e');
    }
  }
  
  // Method to show reset confirmation dialog
  void _showResetConfirmationDialog() {
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (context) => AlertDialog(
        backgroundColor: Colors.grey[900],
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: ShaderMask(
          shaderCallback: (Rect bounds) {
            return const LinearGradient(
              colors: [Color(0xFF667eea), Color(0xFF764ba2)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ).createShader(bounds);
          },
          child: const Text(
            'Reset Page',
            style: TextStyle(color: Colors.white, fontFamily: 'Ethnocentric'),
          ),
        ),
        content: const Text(
          'Are you sure you want to reset the page? This will:\n\n• Stop any ongoing video generation\n• Clear all progress and data\n• Return to the first step\n\nThis action cannot be undone.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel', style: TextStyle(color: Colors.grey)),
          ),
          ShaderMask(
            shaderCallback: (Rect bounds) {
              return const LinearGradient(
                colors: [Color(0xFF667eea), Color(0xFF764ba2)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ).createShader(bounds);
            },
            child: TextButton(
              onPressed: () {
                Navigator.pop(context);
                _resetPage();
              },
              child: const Text('Reset', style: TextStyle(color: Colors.white)),
            ),
          ),
        ],
      ),
    );
  }
  
  // Build the minimal reset icon
  Widget _buildResetIcon() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.8),
        borderRadius: BorderRadius.circular(15),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.3),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(15),
          onTap: _showResetConfirmationDialog,
          child: Container(
            width: 30,
            height: 30,
            child: Icon(
              Icons.refresh,
              color: Colors.white,
              size: 16,
            ),
          ),
        ),
      ),
    );
  }
  
  Future<void> _renderVideo() async {
    if (_selectedShort == null || _currentJobId == null) return;
    
    // Verify that the selected short has a valid ID
    if (!_selectedShort!.containsKey('id')) {
      _showErrorSnackBar('Selected short is missing ID. Please select a short again.');
      return;
    }
    
    // Validate form fields if custom options are enabled
    if (_formKey.currentState != null && !_formKey.currentState!.validate()) return;
    
    setState(() {
      _isRendering = true;
    });
    
    try {
      // Extract the short ID from the selected short
      print('[UI] Selected short data: $_selectedShort');
      print('[UI] Generated shorts: $_generatedShorts');
      
      final shortId = _selectedShort!['id'] as int?;
      if (shortId == null) {
        throw Exception('Selected short does not have a valid ID. Short data: $_selectedShort');
      }
      
      print('[UI] Starting render for short ID: $shortId');
      
      // Build rendering options based on user customization
      Map<String, dynamic>? renderOptions;
      
      if (_useCustomWatermark || _useCustomTextStyle || _maxWordsPerPage != 5) {
        renderOptions = {};
        
        // Add watermark options if enabled
        if (_useCustomWatermark && _watermarkUrl.isNotEmpty) {
          renderOptions['waterMark'] = {
            'waterMarkUrl': _watermarkUrl,
            'left': _getWatermarkPosition(_watermarkPosition),
            'bottom': '80%',
            'blendMode': 'normal',
            'opacity': _watermarkOpacity.toString(),
            'width': '400px'
          };
        }
        
        // Add text style options if enabled
        if (_useCustomTextStyle) {
          renderOptions['style'] = [
            {
              'property': 'color',
              'value': _textColor,
              'active': {
                'value': _textColor,
                'duration': 0.3,
              },
              'past': {
                'value': _textColor,
                'duration': 0.7,
              },
            },
            {
              'property': 'font-size',
              'value': _textSize,
              'active': {
                'value': _textSize,
                'duration': 0.3,
              },
            },
          ];
        }
        
        // Add words per page option
        if (_maxWordsPerPage != 5) {
          renderOptions['maxWordsInPage'] = _maxWordsPerPage;
        }
      }
      
      final result = await SwiftiaService.renderVideo(
        jobId: _currentJobId!,
        target: shortId,  // Use the actual short ID from the API response
        preset: _selectedPreset, // Use the preset selected in step 1
        options: renderOptions,
      );
      
      print('[UI] Render started successfully: $result');
      
      // Aggiorna il job in Firebase con le informazioni di rendering
      await _updateJobInFirebase(
        jobId: _currentJobId!,
        status: 'RENDERING',
        renderId: result['renderId'],
        renderStatus: 'PROCESSING',
      );
      
      setState(() {
        _currentRenderId = result['renderId'];
        _isRendering = false;
        _currentStep = VideoclipStep.render;
      });
      
      _startRenderProgressChecking();
      
      // Navigate to render step
      _pageController.animateToPage(
        _currentStep.index,
        duration: Duration(milliseconds: 400),
        curve: Curves.easeInOut,
      );
      
      // Verify that we have a valid selected short for rendering
      if (_selectedShort == null || !_selectedShort!.containsKey('id')) {
        print('[UI] Warning: No valid short selected for rendering');
        _showErrorSnackBar('Please select a valid short before rendering');
        // Go back to shorts step
        setState(() {
          _currentStep = VideoclipStep.shorts;
        });
        _pageController.animateToPage(
          _currentStep.index,
          duration: Duration(milliseconds: 400),
          curve: Curves.easeInOut,
        );
        return;
      }
      
    } catch (e) {
      print('[UI] Error starting render: $e');
      setState(() {
        _isRendering = false;
      });
      _showErrorSnackBar('Error starting render: $e');
    }
  }
  
  void _startRenderProgressChecking() {
    // Controlla se il timer è già attivo
    if (_renderProgressTimer?.isActive == true) {
      print('[UI] Render progress timer already active, skipping');
      return;
    }
    
    _renderProgressTimer?.cancel();
    print('[UI] Starting render progress check with 15 second interval');
    _renderProgressTimer = Timer.periodic(const Duration(seconds: 15), (timer) {
      _checkRenderStatus();
    });
  }
  
  Future<void> _checkRenderStatus() async {
    if (_currentRenderId == null) return;
    
    // Controlla se il processo è stato fermato
    if (_renderProgressTimer?.isActive != true) {
      print('[UI] Render progress timer not active, skipping render status check');
      return;
    }
    
    try {
      final status = await SwiftiaService.getRenderStatus(_currentRenderId!);
      
      if (status['type'] == 'progress') {
        setState(() {
          _renderProgress = status['progress'] ?? 0.0;
        });
      } else if (status['type'] == 'done') {
        _renderProgressTimer?.cancel();
        setState(() {
          _isRendering = false;
          _isRenderCompleted = true;
          _renderedVideoUrl = status['url'];
          _currentStep = VideoclipStep.complete;
        });
        
        // Aggiorna il job in Firebase con il video finale
        await _updateJobInFirebase(
          jobId: _currentJobId!,
          status: 'COMPLETED',
          renderStatus: 'COMPLETED',
          renderUrl: status['url'],
          renderSize: status['size'],
        );
        
        // Inizializza il video player per il video renderizzato
        await _initializeVideoPlayer();
        
        // Invia una notifica push tramite OneSignal per il completamento del rendering
        await _sendRenderCompletedNotification();
        
        // Pulisci lo stato salvato quando il processo è completamente completato
        await _clearProcessState();
        
        _showSuccessSnackBar('Video rendered successfully!');
        
        // Navigate to complete step
        _pageController.animateToPage(
          _currentStep.index,
          duration: Duration(milliseconds: 400),
          curve: Curves.easeInOut,
        );
        
      } else if (status['type'] == 'failed') {
        _renderProgressTimer?.cancel();
        setState(() {
          _isRendering = false;
        });
        
        // Aggiorna il job in Firebase con l'errore
        await _updateJobInFirebase(
          jobId: _currentJobId!,
          status: 'FAILED',
          renderStatus: 'FAILED',
          error: {
            'message': status['message'] ?? 'Unknown error',
            'code': status['code'] ?? 'RENDER_FAILED',
            'timestamp': DateTime.now().toIso8601String(),
          },
        );
        
        _showErrorSnackBar('Render failed: ${status['message'] ?? 'Unknown error'}');
      }
      
    } catch (e) {
      print('Error checking render status: $e');
    }
  }
  
  void _showErrorSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.red,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
  
  void _showSuccessSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.green,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
  

  
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    
    // Check keyboard visibility
    final mediaQuery = MediaQuery.of(context);
    final isKeyboardVisible = mediaQuery.viewInsets.bottom > 0;
    
    // Update keyboard state if changed
    if (_isKeyboardVisible != isKeyboardVisible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        setState(() {
          _isKeyboardVisible = isKeyboardVisible;
        });
      });
    }
    
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: null,
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: [
          // Animated Background
          _buildAnimatedBackground(),
          
          // Floating Particles
          ...List.generate(20, (index) => _buildFloatingParticle(index)),
          
          // Main content area with PageView for horizontal swiping
          SafeArea(
            child: Padding(
              padding: EdgeInsets.only(top: 70, bottom: 100),
              child: PageView(
              controller: _pageController,
              physics: NeverScrollableScrollPhysics(), // Disable horizontal swiping
              onPageChanged: (index) {
                // Ferma tutti i video degli shorts quando si cambia step
                _stopAllShortsVideos();
                setState(() {
                  _currentStep = VideoclipStep.values[index];
                });
              },
                      children: [
                // Step 1: Input Form
                _buildInputStep(theme),
                
                // Step 2: Processing
                _buildProcessingStep(theme),
                
                // Step 3: Generated Shorts
                _buildShortsStep(theme),
                
                // Step 4: Render
                _buildRenderStep(theme),
                
                // Step 5: Complete
                _buildCompleteStep(theme),
              ],
            ),
            ),
          ),
          
          
          // Step indicator
          Positioned(
            top: 25,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: _buildStepIndicator(context),
              ),
            ),
          ),
          
          // Bottom navigation bar - hide when keyboard is visible
          
          // Fixed Reset Icon - positioned at the top level to be clickable
          Positioned(
            top: 140,
            left: 30,
            child: _buildResetIcon(),
          ),
        ],
      ),
    );
  }
  
  Widget _buildInputStep(ThemeData theme) {
    final isDark = theme.brightness == Brightness.dark;
    
    return Column(
      children: [
        // Main content area
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 30, 24, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header with AI animation
                _buildHeader(theme),
                const SizedBox(height: 30),
                
                // Main Form
                _buildMainForm(theme),
              ],
            ),
          ),
        ),
        
        // Fixed bottom button
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: (_youtubeUrlController.text.trim().isNotEmpty && SwiftiaService.isValidYouTubeUrl(_youtubeUrlController.text.trim()))
                    ? [
                        Color(0xFF667eea),
                        Color(0xFF764ba2),
                      ]
                    : [
                        Colors.grey.withOpacity(0.3),
                        Colors.grey.withOpacity(0.3),
                      ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
              boxShadow: (_youtubeUrlController.text.trim().isNotEmpty && SwiftiaService.isValidYouTubeUrl(_youtubeUrlController.text.trim()))
                  ? [
                      BoxShadow(
                        color: Color(0xFF667eea).withOpacity(0.3),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ]
                  : null,
            ),
            child: ElevatedButton(
              onPressed: (_isLoading || _youtubeUrlController.text.trim().isEmpty || !SwiftiaService.isValidYouTubeUrl(_youtubeUrlController.text.trim())) ? null : _createJob,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.transparent,
                foregroundColor: Colors.white,
                shadowColor: Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                elevation: 0,
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
              child: _isLoading
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                          ),
                        ),
                        const SizedBox(width: 16), 
                        Text(
                          'Analyzing video...',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Generate Videoclips',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHeader(ThemeData theme) {
    final isDark = theme.brightness == Brightness.dark;
    
    return Container(
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.08),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Dynamic content based on current step
          if (_currentStep == VideoclipStep.input) ...[
            // Step 1: Input - Original design
          ShaderMask(
            shaderCallback: (Rect bounds) {
              return LinearGradient(
                colors: [
                  Color(0xFF667eea),
                  Color(0xFF764ba2),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                transform: GradientRotation(135 * 3.14159 / 180),
              ).createShader(bounds);
            },
            child: Text(
              'AI Video Shorts Creator',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
                color: Colors.white,
                fontFamily: 'Ethnocentric',
                letterSpacing: 0.5,
                fontSize: 18,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Save 90% of your time, create video shorts from a YouTube video',
            style: TextStyle(
              color: Colors.white.withOpacity(0.7),
            ),
            textAlign: TextAlign.center,
          ),
          ] else if (_currentStep == VideoclipStep.processing) ...[
            // Step 2: Processing - Shorts creation step
            ShaderMask(
              shaderCallback: (Rect bounds) {
                return LinearGradient(
                  colors: [
                    Color(0xFF667eea),
                    Color(0xFF764ba2),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  transform: GradientRotation(135 * 3.14159 / 180),
                ).createShader(bounds);
              },
              child: Text(
                'Creating AI Video Shorts',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                  fontFamily: 'Ethnocentric',
                  letterSpacing: 0.5,
                  fontSize: 18,
                ),
              ),
            ),
            const SizedBox(height: 8),
            ShaderMask(
              shaderCallback: (Rect bounds) {
                return LinearGradient(
                  colors: [
                    Color(0xFF667eea),
                    Color(0xFF764ba2),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  transform: GradientRotation(135 * 3.14159 / 180),
                ).createShader(bounds);
              },
              child: Text(
                _isJobCompleted 
                    ? 'AI analyzed the video and created your personalized shorts.'
                    : 'AI is analyzing and generating clips.                                      You can navigate away or close the app while processing continues.',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                ),
                textAlign: TextAlign.center,
              ),
            ),
            
          ] else if (_currentStep == VideoclipStep.shorts) ...[
            // Step 3: Shorts - Generated content
            ShaderMask(
              shaderCallback: (Rect bounds) {
                return LinearGradient(
                  colors: [
                    Color(0xFF667eea),
                    Color(0xFF764ba2),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  transform: GradientRotation(135 * 3.14159 / 180),
                ).createShader(bounds);
              },
              child: Text(
                'Select Your Short',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                  fontFamily: 'Ethnocentric',
                  letterSpacing: 0.5,
                  fontSize: 18,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Select your preferred short and customize style, watermark, and text settings',
                style: TextStyle(
                  color: Colors.white.withOpacity(0.7),
                ),
              textAlign: TextAlign.center,
            ),
          ] else if (_currentStep == VideoclipStep.render) ...[
            // Step 4: Render - Video rendering
            ShaderMask(
              shaderCallback: (Rect bounds) {
                return LinearGradient(
                  colors: [
                    Color(0xFF667eea),
                    Color(0xFF764ba2),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  transform: GradientRotation(135 * 3.14159 / 180),
                ).createShader(bounds);
              },
              child: Text(
                'Rendering Video',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                  fontFamily: 'Ethnocentric',
                  letterSpacing: 0.5,
                  fontSize: 18,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Render your video with the selected       preset and settings',
                style: TextStyle(
                  color: Colors.white.withOpacity(0.7),
                ),
              textAlign: TextAlign.center,
            ),
          ] else if (_currentStep == VideoclipStep.complete) ...[
            // Step 5: Complete - Final result
            ShaderMask(
              shaderCallback: (Rect bounds) {
                return LinearGradient(
                  colors: [
                    Color(0xFF667eea),
                    Color(0xFF764ba2),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  transform: GradientRotation(135 * 3.14159 / 180),
                ).createShader(bounds);
              },
              child: Text(
                'Video Ready!',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                  fontFamily: 'Ethnocentric',
                  letterSpacing: 0.5,
                  fontSize: 18,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Your AI-generated video short is ready for download and sharing',
                style: TextStyle(
                  color: Colors.white.withOpacity(0.7),
                ),
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }
  
  
  Widget _buildProcessingStep(ThemeData theme) {
    final isDark = theme.brightness == Brightness.dark;
    
    return Column(
      children: [
        // Main content area
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 30, 24, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header with AI animation
                _buildHeader(theme),
                const SizedBox(height: 30),
                
                // Original Video Preview
                if (_isJobCreated && _originalVideoDetails != null) 
                  _buildOriginalVideoPreview(theme),
                
                // Job Status
                if (_isJobCreated) _buildJobStatus(theme),
              ],
            ),
          ),
        ),
        
        // Fixed bottom button
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              
              // Next button (only if job is completed)
              if (_isJobCompleted)
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        transform: GradientRotation(135 * 3.14159 / 180), // 135 gradi
                        colors: [
                          Color(0xFF667eea), // Colore iniziale: blu violaceo al 0%
                          Color(0xFF764ba2), // Colore finale: viola al 100%
                        ],
                      ),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF667eea).withOpacity(0.3),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () {
                          setState(() {
                            _currentStep = VideoclipStep.shorts;
                          });
                          _pageController.animateToPage(
                            _currentStep.index,
                            duration: Duration(milliseconds: 400),
                            curve: Curves.easeInOut,
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Center(
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  'Next',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Icon(Icons.arrow_forward, color: Colors.white, size: 18),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              else
                // Show processing status message - styled like Generate Videoclips button
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Colors.grey.withOpacity(0.3),
                          Colors.grey.withOpacity(0.3),
                        ],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Center(
                        child: Text(
                          'We are currently experiencing high usage levels.                  You will be notified when ready.',
                          style: TextStyle(
                            color: isDark ? Colors.white.withOpacity(0.8) : Colors.black87.withOpacity(0.7),
                            fontSize: 13,
                            fontWeight: FontWeight.w400,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildShortsStep(ThemeData theme) {
    final isDark = theme.brightness == Brightness.dark;
    
    return Column(
      children: [
        // Main content area
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 30, 24, 150),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header with AI animation
                _buildHeader(theme),
                const SizedBox(height: 30),
                
                // Generated Shorts
                if (_isJobCompleted && _generatedShorts.isNotEmpty) ...[
                  _buildGeneratedShorts(theme),
                ],
              ],
            ),
          ),
        ),
        
        // Fixed bottom button
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              // Previous button
              Container(
                width: 48,
                height: 40,
                margin: EdgeInsets.only(right: 12),
                decoration: BoxDecoration(
                  color: isDark 
                      ? Colors.white.withOpacity(0.15) 
                      : Colors.white.withOpacity(0.25),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isDark 
                        ? Colors.white.withOpacity(0.4)
                        : Colors.grey.withOpacity(0.6),
                    width: 1,
                  ),
                ),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      setState(() {
                        _currentStep = VideoclipStep.processing;
                      });
                      _pageController.animateToPage(
                        _currentStep.index,
                        duration: Duration(milliseconds: 400),
                        curve: Curves.easeInOut,
                      );
                    },
                    child: Center(
                      child: Icon(
                        Icons.arrow_back,
                        color: isDark ? Colors.white : Colors.black87,
                        size: 20,
                      ),
                    ),
                  ),
                ),
              ),
              
              const SizedBox(width: 16),
              
              // Next button (only if short is selected)
              if (_selectedShort != null)
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        transform: GradientRotation(135 * 3.14159 / 180), // 135 gradi
                        colors: [
                          Color(0xFF667eea), // Colore iniziale: blu violaceo al 0%
                          Color(0xFF764ba2), // Colore finale: viola al 100%
                        ],
                      ),
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF667eea).withOpacity(0.3),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          setState(() {
                            _currentStep = VideoclipStep.render;
                          });
                          _pageController.animateToPage(
                            _currentStep.index,
                            duration: Duration(milliseconds: 400),
                            curve: Curves.easeInOut,
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Center(
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  'Next',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Icon(Icons.arrow_forward, color: Colors.white, size: 18),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              else
                // Show "Select Short" message when no short is selected
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: isDark 
                          ? Colors.white.withOpacity(0.15) 
                          : Colors.white.withOpacity(0.25),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isDark 
                            ? Colors.white.withOpacity(0.4)
                            : Colors.grey.withOpacity(0.6),
                        width: 1,
                      ),
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Center(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.info, size: 20, color: isDark ? Colors.white : Colors.black87),
                            const SizedBox(width: 8),
                            Text(
                              'Select a Short First',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: isDark ? Colors.white : Colors.black87,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRenderStep(ThemeData theme) {
    final isDark = theme.brightness == Brightness.dark;
    
    return Column(
      children: [
        // Main content area
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 30, 24, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header with AI animation
                _buildHeader(theme),
                const SizedBox(height: 30),
                
                // Render Section
                if (_selectedShort != null) ...[
                  _buildRenderSection(theme),
                  
                  // Rendering customization options
                  _buildRenderingCustomization(theme),
                ],
              ],
            ),
          ),
        ),
        
        // Fixed bottom button
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              // Previous button
              Container(
                width: 48,
                height: 40,
                margin: EdgeInsets.only(right: 12),
                decoration: BoxDecoration(
                  color: isDark 
                      ? Colors.white.withOpacity(0.15) 
                      : Colors.white.withOpacity(0.25),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isDark 
                        ? Colors.white.withOpacity(0.4)
                        : Colors.grey.withOpacity(0.6),
                    width: 1,
                  ),
                ),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      setState(() {
                        _currentStep = VideoclipStep.shorts;
                      });
                      _pageController.animateToPage(
                        _currentStep.index,
                        duration: Duration(milliseconds: 400),
                        curve: Curves.easeInOut,
                      );
                    },
                    child: Center(
                      child: Icon(
                        Icons.arrow_back,
                        color: isDark ? Colors.white : Colors.black87,
                        size: 20,
                      ),
                    ),
                  ),
                ),
              ),
              
              const SizedBox(width: 16),
              
              // Next button (only if render is completed)
              if (_isRenderCompleted)
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        transform: GradientRotation(135 * 3.14159 / 180), // 135 gradi
                        colors: [
                          Color(0xFF667eea), // Colore iniziale: blu violaceo al 0%
                          Color(0xFF764ba2), // Colore finale: viola al 100%
                        ],
                      ),
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF667eea).withOpacity(0.3),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          setState(() {
                            _currentStep = VideoclipStep.complete;
                          });
                          _pageController.animateToPage(
                            _currentStep.index,
                            duration: Duration(milliseconds: 400),
                            curve: Curves.easeInOut,
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Center(
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  'Next',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Icon(Icons.arrow_forward, color: Colors.white, size: 18),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              else
                // Show "Render Video" button when render is not started
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        transform: GradientRotation(135 * 3.14159 / 180),
                                              colors: _isRendering
                          ? [
                              Color(0xFF667eea).withOpacity(0.7),
                              Color(0xFF764ba2).withOpacity(0.7),
                            ]
                          : _isRenderFormValid() 
                              ? [
                                  Color(0xFF667eea),
                                  Color(0xFF764ba2),
                                ]
                              : [
                                  Color(0xFF667eea).withOpacity(0.5),
                                  Color(0xFF764ba2).withOpacity(0.5),
                                ],
                      ),
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                                                  color: _isRendering
                            ? const Color(0xFF667eea).withOpacity(0.2)
                            : _isRenderFormValid() 
                                ? const Color(0xFF667eea).withOpacity(0.3)
                                : const Color(0xFF667eea).withOpacity(0.1),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: (_isRenderFormValid() && !_isRendering) ? _renderVideo : null,
                        splashColor: (_isRenderFormValid() && !_isRendering) ? Colors.white.withOpacity(0.3) : Colors.transparent,
                        highlightColor: (_isRenderFormValid() && !_isRendering) ? Colors.white.withOpacity(0.1) : Colors.transparent,
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Center(
                            child: _isRendering
                                ? Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                                      SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Text(
                                        'Rendering...',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 16,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  )
                                : Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.play_arrow, 
                                        color: _isRenderFormValid() ? Colors.white : Colors.white.withOpacity(0.5), 
                                        size: 20
                                      ),
                            const SizedBox(width: 8),
                            Text(
                                        _selectedShort == null || !_selectedShort!.containsKey('id')
                                            ? 'Select a Short First'
                                            : 'Render Video',
                              style: TextStyle(
                                          color: _isRenderFormValid() ? Colors.white : Colors.white.withOpacity(0.5),
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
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
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCompleteStep(ThemeData theme) {
    final isDark = theme.brightness == Brightness.dark;
    
    return Column(
      children: [
        // Main content area
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 30, 24, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header with AI animation
                _buildHeader(theme),
                const SizedBox(height: 30),
                
                // Final Video
                if (_isRenderCompleted && _renderedVideoUrl != null) ...[
                  _buildFinalVideo(theme),
                ],
              ],
            ),
          ),
        ),
        
        // Fixed bottom button
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              // Previous button
              Container(
                width: 48,
                height: 40,
                margin: EdgeInsets.only(right: 12),
                decoration: BoxDecoration(
                  color: isDark 
                      ? Colors.white.withOpacity(0.15) 
                      : Colors.white.withOpacity(0.25),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isDark 
                        ? Colors.white.withOpacity(0.4)
                        : Colors.grey.withOpacity(0.6),
                    width: 1,
                  ),
                ),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      setState(() {
                        _currentStep = VideoclipStep.render;
                      });
                      _pageController.animateToPage(
                        _currentStep.index,
                        duration: Duration(milliseconds: 400),
                        curve: Curves.easeInOut,
                      );
                    },
                    child: Center(
                      child: Icon(
                        Icons.arrow_back,
                        color: isDark ? Colors.white : Colors.black87,
                        size: 20,
                      ),
                    ),
                  ),
                ),
              ),
              
              const SizedBox(width: 16),
              
              // Restart button
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      transform: GradientRotation(135 * 3.14159 / 180), // 135 gradi
                      colors: [
                        Colors.green[600]!, // Colore iniziale: verde al 0%
                        Colors.green[700]!, // Colore finale: verde scuro al 100%
                      ],
                    ),
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.green.withOpacity(0.3),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () async {
                        if (_renderedVideoUrl != null) {
                          final uri = Uri.parse(_renderedVideoUrl!);
                          if (await canLaunchUrl(uri)) {
                            await launchUrl(uri, mode: LaunchMode.externalApplication);
                          }
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              Color(0xFF667eea), // #667eea (blu violaceo) al 0%
                              Color(0xFF764ba2), // #764ba2 (viola) al 100%
                            ],
                            transform: GradientRotation(135 * 3.14159 / 180), // 135 gradi
                          ),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Center(
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.download, color: Colors.white, size: 20),
                              const SizedBox(width: 8),
                              Text(
                                'Download Video',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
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
            ],
          ),
        ),
      ],
    );
  }
  
  
  Widget _buildMainForm(ThemeData theme) {
    final isDark = theme.brightness == Brightness.dark;
    
    return Container(
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.08),
        borderRadius: BorderRadius.circular(24),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          
          Form(
            key: _formKey,
            child: Column(
              children: [
                // YouTube URL Input
                TextFormField(
                  controller: _youtubeUrlController,
                  style: TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    labelText: 'YouTube Video URL',
                    labelStyle: TextStyle(color: Colors.white.withOpacity(0.7)),
                    hintText: 'https://www.youtube.com/watch?v=...',
                    hintStyle: TextStyle(color: Colors.white.withOpacity(0.5)),
                    prefixIcon: Icon(
                        Icons.link,
                      color: Colors.white.withOpacity(0.7),
                      size: 22,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide(
                        color: Colors.purple.withOpacity(0.3),
                        width: 1,
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide(
                        color: Colors.purple.withOpacity(0.3),
                        width: 1,
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide(
                        color: Color(0xFF667eea),
                        width: 2,
                      ),
                    ),
                    filled: true,
                    fillColor: Colors.white.withOpacity(0.08),
                    contentPadding: EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Please enter a YouTube URL';
                    }
                    if (!SwiftiaService.isValidYouTubeUrl(value.trim())) {
                      return 'Please enter a valid YouTube URL';
                    }
                    return null;
                  },
                ),
                
                // Video Duration Display
                if (_isLoadingDuration) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF667eea)),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        'Getting video duration...',
                        style: TextStyle(
                          color: isDark ? Colors.grey[400] : Colors.grey[600],
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ] else if (_videoDuration != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    decoration: BoxDecoration(
                      color: Color(0xFF667eea).withOpacity(0.1),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Color(0xFF667eea).withOpacity(0.3),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.access_time,
                          color: Color(0xFF667eea),
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Duration: $_videoDuration',
                          style: TextStyle(
                            color: Color(0xFF667eea),
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                
                const SizedBox(height: 20),
                
                // Job Name Input
                TextFormField(
                  controller: _jobNameController,
                  style: TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    labelText: 'Name (Optional)',
                    labelStyle: TextStyle(color: Colors.white.withOpacity(0.7)),
                    hintText: 'My Videoclip',
                    hintStyle: TextStyle(color: Colors.white.withOpacity(0.5)),
                    prefixIcon: Icon(
                        Icons.edit,
                      color: Colors.white.withOpacity(0.7),
                      size: 22,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide(
                        color: Colors.purple.withOpacity(0.3),
                        width: 1,
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide(
                        color: Colors.purple.withOpacity(0.3),
                        width: 1,
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide(
                        color: Color(0xFF667eea),
                        width: 2,
                      ),
                    ),
                    filled: true,
                    fillColor: Colors.white.withOpacity(0.08),
                    contentPadding: EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                  ),
                ),
                const SizedBox(height: 20),
                
                // Preset Selection
                GestureDetector(
                  onTap: _showPresetPicker,
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                      decoration: BoxDecoration(
                      border: Border.all(
                        color: Colors.purple.withOpacity(0.3),
                        width: 1.5,
                      ),
                      borderRadius: BorderRadius.circular(16),
                      color: Colors.white.withOpacity(0.08),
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
                    child: Row(
                      children: [
                        Icon(
                        Icons.style,
                          color: isDark ? Colors.grey[400] : Colors.grey[600],
                          size: 22,
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Style (Optional)',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: isDark ? Colors.grey[400] : Colors.grey[600],
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _selectedPreset ?? 'Select Style Preset',
                                style: TextStyle(
                                  fontSize: 16,
                                  color: isDark ? Colors.white : Colors.black87,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.arrow_drop_down,
                          color: isDark ? Colors.grey[400] : Colors.grey[600],
                          size: 24,
                        ),
                      ],
                    ),
                  ),
                ),


              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStepIndicator(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.transparent,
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
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(5, (index) {
              final isActive = index == _currentStep.index;
              final isCompleted = index < _currentStep.index;
              return Row(
                children: [
                  // Circle indicator
                  GestureDetector(
                    onTap: () {
                      // Allow navigation to completed steps, current step, or next available step
                      bool canNavigate = false;
                      
                      if (isCompleted || isActive) {
                        canNavigate = true;
                      } else if (index == 1 && _isJobCreated) {
                        canNavigate = true; // Can go to processing if job is created
                      } else if (index == 2 && _isJobCompleted) {
                        canNavigate = true; // Can go to shorts if job is completed
                      } else if (index == 3 && _selectedShort != null) {
                        canNavigate = true; // Can go to render if short is selected
                      } else if (index == 4 && _isRenderCompleted) {
                        canNavigate = true; // Can go to complete if render is completed
                      }
                      
                      if (canNavigate) {
                    setState(() {
                          _currentStep = VideoclipStep.values[index];
                        });
                        _pageController.animateToPage(
                          index,
                          duration: Duration(milliseconds: 400),
                          curve: Curves.easeInOut,
                        );
                      } else {
                        // Show message about what needs to be completed first
                        String message = _getStepPrerequisiteMessage(index);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              message,
                              style: TextStyle(color: Colors.black),
                            ),
                            backgroundColor: Colors.white,
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      }
                    },
                    child: Container(
                      width: 32,
                      height: 32,
                      margin: EdgeInsets.symmetric(horizontal: 4),
                      decoration: BoxDecoration(
                        color: isActive 
                            ? null
                            : isCompleted 
                                ? null
                                : Colors.grey.withOpacity(0.3),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isActive 
                              ? Colors.transparent
                              : isCompleted 
                                  ? Colors.transparent
                                  : Colors.grey.withOpacity(0.4),
                          width: 2,
                        ),
                        gradient: (isActive || isCompleted) ? LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          transform: GradientRotation(135 * 3.14159 / 180),
                          colors: [
                            Color(0xFF667eea), // Colore iniziale: blu violaceo al 0%
                            Color(0xFF764ba2), // Colore finale: viola al 100%
                          ],
                        ) : null,
                      ),
                      child: Icon(
                        isCompleted 
                            ? Icons.check
                            : _getStepIcon(index),
                        color: Colors.white,
                        size: 16,
                      ),
                    ),
                  ),
                  
                  // Line connector (except for last item)
                  if (index < 4)
                Container(
                      width: 20,
                      height: 2,
                      margin: EdgeInsets.symmetric(horizontal: 2),
                  decoration: BoxDecoration(
                        color: isCompleted 
                            ? null
                            : Colors.grey.withOpacity(0.3),
                        borderRadius: BorderRadius.circular(1),
                        gradient: isCompleted ? LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          transform: GradientRotation(135 * 3.14159 / 180),
                          colors: [
                            Color(0xFF667eea), // Colore iniziale: blu violaceo al 0%
                            Color(0xFF764ba2), // Colore finale: viola al 100%
                          ],
                        ) : null,
                      ),
                    ),
                ],
              );
            }),
          ),
        ),
      ),
    );
  }

  IconData _getStepIcon(int stepIndex) {
    switch (stepIndex) {
      case 0: return Icons.input;
      case 1: return Icons.sync;
      case 2: return Icons.video_library;
      case 3: return Icons.movie_creation;
      case 4: return Icons.check_circle;
      default: return Icons.circle;
    }
  }

  String _getStepPrerequisiteMessage(int stepIndex) {
    switch (stepIndex) {
      case 1: return 'Complete the input form first';
      case 2: return 'Wait for the job to complete processing';
      case 3: return 'Select a generated short first';
      case 4: return 'Complete the render process first';
      default: return 'Complete previous steps first';
    }
  }



  void _showPresetPicker() {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    
    // Get available presets
    final availablePresets = SwiftiaService.getAvailablePresets();
    final currentIndex = _selectedPreset != null ? availablePresets.indexOf(_selectedPreset!) : 0;
    
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) {
        return Container(
          decoration: BoxDecoration(
            color: isDark ? Colors.grey[900] : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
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
          padding: const EdgeInsets.only(top: 16, bottom: 24),
          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
              Container(
                width: 40,
                height: 5,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Colors.grey[400],
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              ShaderMask(
                shaderCallback: (Rect bounds) {
                  return LinearGradient(
                    colors: [
                      Color(0xFF667eea),
                      Color(0xFF764ba2),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    transform: GradientRotation(135 * 3.14159 / 180),
                  ).createShader(bounds);
                },
                child: Text(
                  'Select Style Preset',
                                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
              SizedBox(
                height: 180,
                child: CupertinoPicker(
                  backgroundColor: Colors.transparent,
                  itemExtent: 40,
                  scrollController: FixedExtentScrollController(
                    initialItem: currentIndex >= 0 ? currentIndex : 0,
                  ),
                                      onSelectedItemChanged: (int index) {
                      final preset = availablePresets[index];
                      setState(() {
                        _selectedPreset = preset;
                      });
                    },
                                    children: availablePresets.map((preset) => Center(
                    child: Text(
                      preset,
                      style: TextStyle(
                        fontSize: 18,
                        color: isDark ? Colors.white : Colors.black87,
                      ),
                    ),
                  )).toList(),
                ),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(
                  'Close',
                  style: TextStyle(
                    color: Color(0xFF667eea),
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        ],
      ),
        );
      },
    );
  }

  
  Widget _buildJobStatus(ThemeData theme) {
    final isDark = theme.brightness == Brightness.dark;
    
    return Stack(
      children: [
        Container(
          padding: const EdgeInsets.all(32),
          decoration: BoxDecoration(
            // Effetto vetro semi-trasparente opaco
            color: Colors.white.withOpacity(0.08),
            borderRadius: BorderRadius.circular(24),
            // Bordo con effetto vetro più sottile
            border: Border.all(
              color: Colors.purple.withOpacity(0.3),
              width: 1.5,
            ),
            // Ombra per effetto profondità e vetro
            boxShadow: [
              BoxShadow(
                color: isDark 
                    ? Colors.black.withOpacity(0.4)
                    : Colors.black.withOpacity(0.15),
                blurRadius: isDark ? 25 : 20,
                spreadRadius: isDark ? 1 : 0,
                offset: const Offset(0, 10),
              ),
              // Ombra interna per effetto vetro
              BoxShadow(
                color: isDark 
                    ? Colors.white.withOpacity(0.1)
                    : Colors.white.withOpacity(0.6),
                blurRadius: 2,
                spreadRadius: -2,
                offset: const Offset(0, 2),
              ),
            ],
            // Gradiente più sottile per effetto vetro
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: isDark 
                  ? [
                      Colors.white.withOpacity(0.2),
                      Colors.white.withOpacity(0.1),
                    ]
                  : [
                      Colors.white.withOpacity(0.3),
                      Colors.white.withOpacity(0.2),
                    ],
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (!_isJobCompleted) ...[
            // AI Analysis Icon and Text
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF667eea)),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    'Video analysis in progress...',
                    style: TextStyle(
                      color: isDark 
                          ? Colors.white.withOpacity(0.8)
                          : Color(0xFF667eea),
                      fontStyle: FontStyle.italic,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 24),
            // Robot Animation
            Center(
              child: Container(
                width: 180,
                height: 160,
                child: Lottie.asset(
                  'assets/animations/RobotFuturisticAianimated.json',
                  fit: BoxFit.contain,
                ),
              ),
            ),
          ] else ...[
            // Completion message
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
              
                const SizedBox(width: 16),
                Expanded(
                  child: ShaderMask(
                    shaderCallback: (Rect bounds) {
                      return LinearGradient(
                        colors: [
                          Color(0xFF667eea),
                          Color(0xFF764ba2),
                        ],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        transform: GradientRotation(135 * 3.14159 / 180),
                      ).createShader(bounds);
                    },
                    child: Text(
                      'Analysis completed successfully!',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            // Additional completion info
            Text(
              'Your video has been analyzed and ${_generatedShorts.length} shorts have been generated.',
              style: TextStyle(
                color: isDark 
                    ? Colors.white.withOpacity(0.7)
                    : Colors.grey[600],
                fontSize: 14,
                fontWeight: FontWeight.w400,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            // Success icon
            Center(
              child: Container(
                width: 120,
                height: 120,
                child: ShaderMask(
                  shaderCallback: (Rect bounds) {
                    return LinearGradient(
                      colors: [
                        Color(0xFF667eea),
                        Color(0xFF764ba2),
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      transform: GradientRotation(135 * 3.14159 / 180),
                    ).createShader(bounds);
                  },
                  child: Icon(
                    Icons.video_library,
                    color: Colors.white,
                    size: 80,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
        ),
        // Stop button icon in top-right corner
        if (!_isJobCompleted)
          Positioned(
            top: 12,
            right: 12,
            child: GestureDetector(
              onTap: _stopGenerationProcess,
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: Colors.grey[800]?.withOpacity(0.3),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: Colors.grey[600]?.withOpacity(0.4) ?? Colors.grey,
                    width: 1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.2),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Icon(
                  Icons.stop,
                  color: Colors.grey[600],
                  size: 16,
                ),
              ),
            ),
          ),
      ],
    );
  }
  
  Widget _buildGeneratedShorts(ThemeData theme) {
    final isDark = theme.brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [

        SizedBox(
          height: 700, // Aumentata per mostrare video verticale, tutte le informazioni e reason completa dinamica
          child: PageView.builder(
            controller: _shortsPageController,
          itemCount: _generatedShorts.length,
            onPageChanged: (index) {
              // Ferma tutti i video degli shorts quando si cambia short
              _stopAllShortsVideos();
              setState(() {
                _currentShortIndex = index;
                _selectedShort = _generatedShorts[index];
              });
            },
          itemBuilder: (context, index) {
            final short = _generatedShorts[index];
            final isSelected = _selectedShort == short;
            return Container(
                margin: EdgeInsets.only(right: 12, left: 4),
              decoration: BoxDecoration(
                  // Effetto vetro semi-trasparente opaco come le card AI
                  color: isDark 
                      ? const Color(0xFF1A1A1A).withOpacity(0.95)
                      : const Color(0xFFFAFAFA).withOpacity(0.95),
                  borderRadius: BorderRadius.circular(20),
                  // Bordo con effetto vetro più sottile
                border: Border.all(
                    color: isSelected 
                        ? Color(0xFF667eea).withOpacity(0.6)
                        : (isDark 
                            ? Colors.white.withOpacity(0.08)
                            : Colors.black.withOpacity(0.06)),
                  width: isSelected ? 2 : 1,
                ),
                  // Ombra per effetto profondità e vetro
                  boxShadow: [
                    BoxShadow(
                      color: isDark 
                          ? Colors.black.withOpacity(0.3)
                          : Colors.black.withOpacity(0.08),
                      blurRadius: 20,
                      spreadRadius: 0,
                      offset: const Offset(0, 8),
                    ),
                    if (!isDark)
                      BoxShadow(
                        color: Colors.white.withOpacity(0.8),
                        blurRadius: 1,
                        spreadRadius: -1,
                        offset: const Offset(0, 1),
                      ),
                  ],
                  // Gradiente sottile per effetto vetro
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: isDark 
                        ? [
                            const Color(0xFF2A2A2A).withOpacity(0.3),
                            const Color(0xFF1A1A1A).withOpacity(0.1),
                          ]
                        : [
                            Colors.white.withOpacity(0.4),
                            Colors.white.withOpacity(0.2),
                          ],
                  ),
                ),
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(20),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () {
                      // Ferma tutti i video degli shorts quando si seleziona un short
                      _stopAllShortsVideos();
                      setState(() {
                        _selectedShort = short;
                      });
                    },
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Video preview container - aumentato per video verticale
                          Container(
                            height: 250,
                            width: double.infinity,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              color: Colors.black,
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: short['preview_url'] != null && short['preview_url'].isNotEmpty
                                  ? _buildShortsVideoPreview(
                                      '${short['id']}_${_currentJobId ?? ''}',
                                      short['preview_url'],
                                      theme,
                                    )
                                  : _buildShortsPlaceholderPreview(theme),
                            ),
                          ),
                          
                          // Carica i dati dal Firebase se non sono già presenti
                          if (short['preview_url'] == null || short['preview_url'].isEmpty)
                            FutureBuilder(
                              future: _loadShortDataFromFirebase(
                                _currentJobId ?? '',
                                short,
                                '${short['id']}_${_currentJobId ?? ''}',
                              ),
                              builder: (context, snapshot) {
                                return Container();
                              },
                            ),
                          
                          const SizedBox(height: 16),
                          
                          // Header row with title and radio button
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                  short['title'] ?? 'Short ${short['id']}',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Radio<String>(
                                value: short['id'].toString(),
                                groupValue: _selectedShort?['id'].toString(),
                                onChanged: (value) {
                                  // Ferma tutti i video degli shorts quando si seleziona un short
                                  _stopAllShortsVideos();
                                  setState(() {
                                    _selectedShort = short;
                                  });
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          // Duration and time range info
                          Row(
                  children: [
                              Icon(
                                Icons.access_time,
                                size: 16,
                                color: isDark ? Colors.white.withOpacity(0.8) : Colors.grey[700],
                              ),
                              const SizedBox(width: 8),
                    Text(
                      'Duration: ${_formatDuration(Duration(seconds: _calculateShortDuration(short)))}',
                                style: TextStyle(
                                  fontSize: 14,
                                  color: isDark ? Colors.white.withOpacity(0.8) : Colors.grey[700],
                    ),
                              ),
                            ],
                          ),
                          
                          const SizedBox(height: 8),
                          
                          // Time range info
                          Row(
                            children: [
                              Icon(
                                Icons.play_circle_outline,
                                size: 16,
                                color: isDark ? Colors.white.withOpacity(0.8) : Colors.grey[700],
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Range: ${_formatTimeWithMinutes(_safeDouble(short['start_time']))} - ${_formatTimeWithMinutes(_safeDouble(short['end_time']))}',
                                style: TextStyle(
                                  fontSize: 14,
                                  color: isDark ? Colors.white.withOpacity(0.8) : Colors.grey[700],
                                ),
                              ),
                            ],
                          ),
                          // AI Reason section (if present)
                    if (short['reason'] != null) ...[
                            const SizedBox(height: 12),
                            Container(
                              constraints: BoxConstraints(
                                minHeight: 80, // Altezza minima
                                maxHeight: 200, // Altezza massima per evitare overflow
                              ),
                              child: Container(
                                padding: EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  // Sfondo neutro che non cambia con la selezione
                                  color: isDark 
                                      ? Colors.white.withOpacity(0.05)
                                      : Colors.grey.withOpacity(0.05),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: isDark 
                                        ? Colors.white.withOpacity(0.1)
                                        : Colors.grey.withOpacity(0.2),
                                    width: 1,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                      Row(
                        children: [
                                        Icon(
                                          Icons.psychology,
                                          size: 16,
                                          color: isDark ? Colors.white.withOpacity(0.8) : Colors.grey[700],
                                        ),
                                        const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                                            'AI Analysis',
                              style: TextStyle(
                                fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              color: isDark ? Colors.white.withOpacity(0.8) : Colors.grey[700],
                              ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          // Pulsante per copiare la trascrizione
                          GestureDetector(
                            onTap: () {
                              Clipboard.setData(ClipboardData(text: short['transcript'] ?? ''));
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Transcription copied to clipboard',
                                    style: TextStyle(color: Colors.black),
                                  ),
                                  backgroundColor: Colors.white,
                                  behavior: SnackBarBehavior.floating,
                                  duration: Duration(seconds: 2),
                                ),
                              );
                            },
                            child: Container(
                              padding: EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: isDark 
                                    ? Colors.white.withOpacity(0.1)
                                    : Colors.grey.withOpacity(0.1),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Icon(
                                Icons.content_copy,
                                size: 14,
                                color: isDark 
                                    ? Colors.white.withOpacity(0.6)
                                    : Colors.grey[500],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          // Pulsante per copiare la reason
                          GestureDetector(
                            onTap: () {
                              Clipboard.setData(ClipboardData(text: short['reason'] ?? ''));
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'AI Reason copied to clipboard',
                                    style: TextStyle(color: Colors.black),
                                  ),
                                  backgroundColor: Colors.white,
                                  behavior: SnackBarBehavior.floating,
                                  duration: Duration(seconds: 2),
                                ),
                              );
                            },
                            child: Container(
                                            padding: EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: isDark 
                                    ? Colors.white.withOpacity(0.1)
                                    : Colors.grey.withOpacity(0.1),
                                              borderRadius: BorderRadius.circular(6),
                              ),
                              child: Icon(
                                Icons.copy,
                                size: 14,
                                color: isDark 
                                    ? Colors.white.withOpacity(0.6)
                                    : Colors.grey[500],
                              ),
                            ),
                          ),
                        ],
                                    ),
                                    const SizedBox(height: 6),
                                    Flexible(
                                      child: SingleChildScrollView(
                                        physics: BouncingScrollPhysics(),
                                        child: Text(
                                          short['reason'],
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontStyle: FontStyle.italic,
                                            color: isDark ? Colors.white.withOpacity(0.9) : Colors.grey[800],
                                            height: 1.4,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                      ),
                    ],
                  ],
                ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        
        // Punti di indicazione dello scorrimento orizzontale
        if (_generatedShorts.length > 1) ...[
          const SizedBox(height: 8),
          Container(
            padding: EdgeInsets.only(top: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(_generatedShorts.length, (index) {
                return Container(
                  width: 8,
                  height: 8,
                  margin: EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: index == _currentShortIndex 
                        ? const Color(0xFF6C63FF)
                        : theme.colorScheme.outline.withOpacity(0.3),
                  ),
                );
              }),
            ),
          ),
        ],

      ],
    );
  }
  
  /// Show watermark position picker modal
  void _showWatermarkPositionPicker() {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    
    // Get available positions
    final availablePositions = [
      'bottom-right', 'bottom-left', 'top-right', 'top-left', 'center'
    ];
    final currentIndex = availablePositions.indexOf(_watermarkPosition);
    
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) {
        return Container(
          decoration: BoxDecoration(
            color: isDark ? Colors.grey[900] : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.08),
                blurRadius: 10,
                offset: const Offset(0, -2),
              ),
            ],
          ),
          padding: const EdgeInsets.only(top: 16, bottom: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 5,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Colors.grey[400],
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              ShaderMask(
                shaderCallback: (Rect bounds) {
                  return LinearGradient(
                    colors: [
                      Color(0xFF667eea),
                      Color(0xFF764ba2),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    transform: GradientRotation(135 * 3.14159 / 180),
                  ).createShader(bounds);
                },
                child: Text(
                  'Select Watermark Position',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
              SizedBox(
                height: 180,
                child: CupertinoPicker(
                  backgroundColor: isDark ? Colors.grey[900] : Colors.white,
                  itemExtent: 40,
                  scrollController: FixedExtentScrollController(
                    initialItem: currentIndex >= 0 ? currentIndex : 0,
                  ),
                  onSelectedItemChanged: (int index) {
                    final position = availablePositions[index];
                  setState(() {
                      _watermarkPosition = position;
                    });
                  },
                  children: availablePositions.map((position) => Center(
                    child: Text(
                      position.replaceAll('-', ' ').toUpperCase(),
                      style: TextStyle(
                        fontSize: 18,
                        color: isDark ? Colors.white : Colors.black87,
                      ),
                    ),
                  )).toList(),
                ),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(
                  'Close',
                  style: TextStyle(
                    color: Color(0xFF667eea),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
              ),
            );
          },
    );
  }

  /// Show rendering preset picker modal
  void _showRenderingPresetPicker() {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    
    // Get available presets
    final availablePresets = [
      'DEFAULT', 'VIRAL', 'GRAPES', 'BLURRY', 'FAST',
      'DEEP DIVER', 'GLOW VIOLET', '70S RADIATION', 'BILL GREEN', 'ETHEREAL UNDERLINE'
    ];
    final currentIndex = availablePresets.indexOf(_selectedPreset ?? 'DEFAULT');
    
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) {
        return Container(
          decoration: BoxDecoration(
            color: isDark ? Colors.grey[900] : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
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
          padding: const EdgeInsets.only(top: 16, bottom: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 5,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Colors.grey[400],
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              ShaderMask(
                shaderCallback: (Rect bounds) {
                  return LinearGradient(
                    colors: [
                      Color(0xFF667eea),
                      Color(0xFF764ba2),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    transform: GradientRotation(135 * 3.14159 / 180),
                  ).createShader(bounds);
                },
                child: Text(
                  'Select Rendering Style Preset',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
              SizedBox(
                height: 180,
                child: CupertinoPicker(
                  backgroundColor: isDark ? Colors.grey[900] : Colors.white,
                  itemExtent: 40,
                  scrollController: FixedExtentScrollController(
                    initialItem: currentIndex >= 0 ? currentIndex : 0,
                  ),
                  onSelectedItemChanged: (int index) {
                    final preset = availablePresets[index];
                    setState(() {
                      _selectedPreset = preset;
                      _selectedRenderingPreset = preset; // Keep in sync
                    });
                  },
                  children: availablePresets.map((preset) => Center(
                    child: Text(
                      preset,
                      style: TextStyle(
                        fontSize: 18,
                        color: isDark ? Colors.white : Colors.black87,
                      ),
                    ),
                  )).toList(),
                ),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(
                  'Close',
                  style: TextStyle(
                    color: Color(0xFF667eea),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Helper function to convert watermark position to CSS value
  String _getWatermarkPosition(String position) {
    switch (position) {
      case 'bottom-right':
        return 'calc(100% - 200px)';
      case 'bottom-left':
        return '200px';
      case 'top-right':
        return 'calc(100% - 200px)';
      case 'top-left':
        return '200px';
      case 'center':
        return 'calc(50% - 200px)';
      default:
        return 'calc(100% - 200px)';
    }
  }

  Widget _buildRenderingCustomization(ThemeData theme) {
    final isDark = theme.brightness == Brightness.dark;
    
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: isDark 
            ? Colors.white.withOpacity(0.1)
            : Colors.white.withOpacity(0.2),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark 
              ? Colors.white.withOpacity(0.2)
              : Colors.grey.withOpacity(0.3),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            children: [
              Icon(
                Icons.tune,
                color: Color(0xFF667eea),
                size: 24,
              ),
              const SizedBox(width: 12),
              Text(
                'Rendering Customization',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF667eea),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          
                    // Preset Selection
          GestureDetector(
            onTap: _showRenderingPresetPicker,
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              decoration: BoxDecoration(
                border: Border.all(
                  color: Colors.purple.withOpacity(0.3),
                  width: 1.5,
                ),
                borderRadius: BorderRadius.circular(16),
                color: Colors.white.withOpacity(0.08),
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
              child: Row(
              children: [
                  Icon(
                    Icons.style,
                    color: isDark ? Colors.grey[400] : Colors.grey[600],
                    size: 22,
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [

                        const SizedBox(height: 4),
                Text(
                          _selectedPreset ?? 'DEFAULT',
                  style: TextStyle(
                            fontSize: 16,
                            color: isDark ? Colors.white : Colors.black87,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
                  ),
                  Icon(
                    Icons.arrow_drop_down,
                    color: isDark ? Colors.grey[400] : Colors.grey[600],
                    size: 24,
                  ),
                ],
              ),
            ),
          ),
          
          const SizedBox(height: 20),
          
          // Watermark Options
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Checkbox(
                    value: _useCustomWatermark,
                    onChanged: (value) {
                      setState(() {
                        _useCustomWatermark = value ?? false;
                      });
                    },
                    activeColor: Color(0xFF667eea),
                  ),
                  Text(
                    'Custom Watermark',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 16,
                      color: isDark ? Colors.white : Colors.black87,
                    ),
                  ),
                ],
              ),
              if (_useCustomWatermark) ...[
                const SizedBox(height: 12),
                TextFormField(
                  controller: _watermarkUrlController,
                  style: TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    labelText: 'Watermark URL',
                    labelStyle: TextStyle(fontSize: 12, color: Colors.white.withOpacity(0.7)),
                    hintText: 'https://example.com/logo.png',
                    hintStyle: TextStyle(color: Colors.white.withOpacity(0.5)),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    filled: true,
                    fillColor: Colors.white.withOpacity(0.08),
                  ),
                  onChanged: (value) {
                    setState(() {
                      _watermarkUrl = value;
                    });
                  },
                  onFieldSubmitted: (value) {
                    setState(() {
                      _watermarkUrl = value;
                    });
                  },
                                          validator: (value) {
                          if (_useCustomWatermark && (value == null || value.trim().isEmpty)) {
                            return 'Please enter watermark URL';
                          }
                          if (_useCustomWatermark && !_isValidWatermarkUrl(value ?? '')) {
                            return 'Please enter a valid image URL (e.g., https://example.com/logo.png)';
                          }
                          return null;
                        },
                ),
                const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
                  child: GestureDetector(
                    onTap: _showWatermarkPositionPicker,
                    child: Container(
                      padding: EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: isDark ? Colors.grey[600]! : Colors.grey[300]!,
                          width: 1,
                        ),
                        borderRadius: BorderRadius.circular(16),
                        color: isDark ? Colors.grey[800] : Colors.grey[50],
                ),
                child: Row(
                  children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const SizedBox(height: 4),
                                Text(
                                  _watermarkPosition,
                                  style: TextStyle(
                                    fontSize: 16,
                                    color: isDark ? Colors.white : Colors.black87,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                  ],
                ),
              ),
                          Icon(
                            Icons.arrow_drop_down,
                            color: isDark ? Colors.grey[400] : Colors.grey[600],
                            size: 20,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                
                const SizedBox(height: 16),
                
                // Opacity slider
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Opacity',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 16,
                        color: isDark ? Colors.white : Colors.black87,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Slider(
                      value: _watermarkOpacity,
                      min: 0.0,
                      max: 1.0,
                      divisions: 10,
                      activeColor: Color(0xFF667eea),
                      onChanged: (value) {
                        setState(() {
                          _watermarkOpacity = value;
                        });
                      },
                      onChangeEnd: (value) {
                        setState(() {
                          _watermarkOpacity = value;
                        });
                      },
                    ),
                    Text(
                      '${(_watermarkOpacity * 100).toStringAsFixed(0)}%',
                      style: TextStyle(
                        color: isDark ? Colors.white70 : Colors.black54,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
          
          const SizedBox(height: 20),
          
          // Text Style Options
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Checkbox(
                    value: _useCustomTextStyle,
                    onChanged: (value) {
                      setState(() {
                        _useCustomTextStyle = value ?? false;
                      });
                    },
                    activeColor: Color(0xFF667eea),
                  ),
                  Text(
                    'Custom Text Style',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 16,
                      color: isDark ? Colors.white : Colors.black87,
                    ),
                  ),
                ],
              ),
              if (_useCustomTextStyle) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _textColorController,
                        style: TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          labelText: 'Color',
                          labelStyle: TextStyle(fontSize: 12, color: Colors.white.withOpacity(0.7)),
                          hintText: '#ffffff',
                          hintStyle: TextStyle(color: Colors.white.withOpacity(0.5)),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          filled: true,
                          fillColor: Colors.white.withOpacity(0.08),
                        ),
                        onChanged: (value) {
                          setState(() {
                            _textColor = value;
                          });
                        },
                        onFieldSubmitted: (value) {
                          setState(() {
                            _textColor = value;
                          });
                        },
                        validator: (value) {
                          if (_useCustomTextStyle && (value == null || value.trim().isEmpty)) {
                            return 'Please enter text color';
                          }
                          if (_useCustomTextStyle && !_isValidColor(value ?? '')) {
                            return 'Please enter a valid hex color (e.g., #ffffff)';
                          }
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _textSizeController,
                        style: TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          labelText: 'Size',
                          labelStyle: TextStyle(fontSize: 12, color: Colors.white.withOpacity(0.7)),
                          hintText: '24px',
                          hintStyle: TextStyle(color: Colors.white.withOpacity(0.5)),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          filled: true,
                          fillColor: Colors.white.withOpacity(0.08),
                        ),
                        onChanged: (value) {
                          setState(() {
                            _textSize = value;
                          });
                        },
                        onFieldSubmitted: (value) {
                          setState(() {
                            _textSize = value;
                          });
                        },
                        validator: (value) {
                          if (_useCustomTextStyle && (value == null || value.trim().isEmpty)) {
                            return 'Please enter text size';
                          }
                          if (_useCustomTextStyle && !_isValidFontSize(value ?? '')) {
                            return 'Please enter a valid font size (e.g., 24px, 1.5em)';
                          }
                          return null;
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
          
          const SizedBox(height: 20),
          
          // Words per page
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Words per Page',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 16,
                  color: isDark ? Colors.white : Colors.black87,
                ),
              ),
              const SizedBox(height: 8),
              Slider(
                value: _maxWordsPerPage.toDouble(),
                min: 1,
                max: 10,
                divisions: 9,
                activeColor: Color(0xFF667eea),
                onChanged: (value) {
                  setState(() {
                    _maxWordsPerPage = value.toInt();
                  });
                },
                onChangeEnd: (value) {
                  setState(() {
                    _maxWordsPerPage = value.toInt();
                  });
                },
              ),
              Text(
                '${_maxWordsPerPage} words',
                style: TextStyle(
                  color: isDark ? Colors.white70 : Colors.black54,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
  
  Widget _buildRenderSection(ThemeData theme) {
    if (!_isRendering) return SizedBox.shrink();
    
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.movie_creation,
              color: Color(0xFF667eea),
            ),
            const SizedBox(width: 12),
            Text(
              'Render Status',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: Color(0xFF667eea),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Column(
          children: [
            LinearProgressIndicator(
              value: _renderProgress,
              backgroundColor: Colors.grey[300],
              valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF667eea)),
            ),
            const SizedBox(height: 8),
            Text(
              'Rendering: ${(_renderProgress * 100).toStringAsFixed(1)}%',
              style: TextStyle(
                color: Color(0xFF667eea),
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ],
    );
  }
  
  Widget _buildFinalVideo(ThemeData theme) {
    final isDark = theme.brightness == Brightness.dark;
    
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.08),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [

          
          // Video Player Container
          if (_renderedVideoUrl != null) ...[
            Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.3),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // Calcola l'altezza basata sul rapporto del video
                  double videoHeight = 300; // Altezza di default
                  
                  if (_videoPlayerController?.value.isInitialized == true) {
                    final aspectRatio = _videoPlayerController!.value.aspectRatio;
                    if (aspectRatio > 0) {
                      // Calcola l'altezza basata sulla larghezza disponibile e il rapporto del video
                      videoHeight = constraints.maxWidth / aspectRatio;
                      
                      // Limita l'altezza massima e minima
                      videoHeight = videoHeight.clamp(200.0, 400.0);
                    }
                  }
                  
                  return Container(
                    height: videoHeight,
                                         child: Stack(
            children: [
                         // Video Player
                         GestureDetector(
                           onTap: () {
                             setState(() {
                               _showControls = !_showControls;
                             });
                           },
                           child: _buildVideoPlayer(),
                         ),
                         
                         // Video Controls
                         AnimatedOpacity(
                           opacity: _showControls ? 1.0 : 0.0,
                           duration: Duration(milliseconds: 300),
                           child: LayoutBuilder(
                             builder: (context, constraints) {
                               final isSmallScreen = constraints.maxHeight < 300;
                               
                               return Stack(
                                 children: [
                                   // Overlay semi-trasparente
                                   Container(
                                     width: constraints.maxWidth,
                                     height: constraints.maxHeight,
                                     decoration: BoxDecoration(
                                       gradient: LinearGradient(
                                         begin: Alignment.topCenter,
                                         end: Alignment.bottomCenter,
                                         colors: [
                                           Colors.black.withOpacity(0.3),
                                           Colors.transparent,
                                           Colors.transparent,
                                           Colors.black.withOpacity(0.4),
                                         ],
                                         stops: [0.0, 0.2, 0.8, 1.0],
                                       ),
                                     ),
                                   ),
                                   
                                   // Pulsante Play/Pause al centro
                                   Center(
                                     child: Container(
                                       decoration: BoxDecoration(
                                         color: Colors.black.withOpacity(0.2),
                                         shape: BoxShape.circle,
                                         border: Border.all(
                                           color: Colors.white.withOpacity(0.4),
                                           width: 1.5,
                                         ),
                                       ),
                                                                                child: IconButton(
                                           icon: Icon(
                                             _videoPlayerController != null && _isVideoInitialized && _videoPlayerController!.value.isPlaying
                                                 ? Icons.pause 
                                                 : Icons.play_arrow,
                                             color: Colors.white,
                                             size: isSmallScreen ? 32 : 40,
                                           ),
                                           padding: EdgeInsets.all(isSmallScreen ? 6 : 8),
                                           onPressed: () {
                                             if (_videoPlayerController != null && _isVideoInitialized) {
                                               _toggleVideoPlayback();
                                             }
                                           },
                                         ),
                                     ),
                                   ),
                                   
                                   // Controlli in alto (fullscreen)
                                   Positioned(
                                     top: 8,
                                     right: 8,
                                     child: Container(
                                       decoration: BoxDecoration(
                                         color: Colors.black.withOpacity(0.2),
                                         borderRadius: BorderRadius.circular(15),
                                       ),
                                       child: IconButton(
                                         icon: Icon(
                                           _isFullScreen ? Icons.fullscreen_exit : Icons.fullscreen,
                                           color: Colors.white,
                                           size: 24,
                                         ),
                                         padding: EdgeInsets.all(isSmallScreen ? 2 : 4),
                                         constraints: BoxConstraints(minWidth: 32, minHeight: 32),
                                         onPressed: _toggleFullScreen,
                                       ),
                                     ),
                                   ),
                                   
                                   // Controlli in basso (slider e tempo)
                                   Positioned(
                                     left: 0,
                                     right: 0,
                                     bottom: 0,
                                     child: Container(
                                       padding: EdgeInsets.only(top: 20),
                                       decoration: BoxDecoration(
                                         gradient: LinearGradient(
                                           begin: Alignment.bottomCenter,
                                           end: Alignment.topCenter,
                                           colors: [
                                             Colors.black.withOpacity(0.6),
                                             Colors.black.withOpacity(0.2),
                                             Colors.transparent,
                                           ],
                                           stops: [0.0, 0.5, 1.0],
                                         ),
                                       ),
                                       child: Column(
                                         mainAxisSize: MainAxisSize.min,
                                         children: [
                                           // Time indicators
                                           Padding(
                                             padding: const EdgeInsets.symmetric(horizontal: 16.0),
                                             child: Row(
                                               mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                               children: [
              Text(
                                                   _formatDuration(_currentPosition),
                                                   style: TextStyle(
                                                     color: Colors.white,
                                                     fontSize: 11,
                  fontWeight: FontWeight.bold,
                                                   ),
                                                 ),
                                                 Text(
                                                   _formatDuration(_videoPlayerDuration),
                                                   style: TextStyle(
                                                     color: Colors.white,
                                                     fontSize: 11,
                                                     fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
                                           ),
                                           
                                           // Progress bar
                                           SliderTheme(
                                             data: SliderThemeData(
                                               thumbShape: RoundSliderThumbShape(enabledThumbRadius: isSmallScreen ? 3 : 5),
                                               trackHeight: isSmallScreen ? 2 : 3,
                                               trackShape: RoundedRectSliderTrackShape(),
                                               activeTrackColor: Colors.white,
                                               inactiveTrackColor: Colors.white.withOpacity(0.3),
                                               thumbColor: Colors.white,
                                               overlayColor: Color(0xFF667eea).withOpacity(0.3),
                                             ),
                                             child: Slider(
                                               value: _currentPosition.inSeconds.toDouble(),
                                               min: 0.0,
                                               max: _videoPlayerDuration.inSeconds.toDouble() > 0 
                                                   ? _videoPlayerDuration.inSeconds.toDouble() 
                                                   : 1.0,
                                               onChanged: (value) {
                                                 if (_videoPlayerController != null && _isVideoInitialized) {
                                                   _videoPlayerController!.seekTo(Duration(seconds: value.toInt()));
                                                   setState(() {
                                                     _showControls = true;
                                                   });
                                                 }
                                               },
                                             ),
                                           ),
                                           SizedBox(height: 2),
                                         ],
                                       ),
                                     ),
                                   ),
                                 ],
                               );
                             },
                           ),
                         ),
                       ],
                     ),
                  );
                },
              ),
            ),
            
          const SizedBox(height: 16),
          
            // Video info
                      Container(
              padding: EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isDark 
                    ? Colors.white.withOpacity(0.05)
                    : Colors.grey.withOpacity(0.05),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isDark 
                      ? Colors.white.withOpacity(0.1)
                      : Colors.grey.withOpacity(0.2),
                  width: 1,
                ),
              ),
              child: Row(
                      children: [
                        Icon(
                    Icons.info_outline,
                    size: 20,
                          color: Color(0xFF667eea),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                      'Video format: MP4',
                            style: TextStyle(
                        fontSize: 14,
                        color: isDark ? Colors.white.withOpacity(0.8) : Colors.grey[700],
                        fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ] else ...[
            // Fallback container if video URL is not available
          Container(
            width: double.infinity,
              padding: EdgeInsets.all(24),
            decoration: BoxDecoration(
                color: isDark 
                    ? Colors.white.withOpacity(0.05)
                    : Colors.grey.withOpacity(0.05),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isDark 
                      ? Colors.white.withOpacity(0.1)
                      : Colors.grey.withOpacity(0.2),
                  width: 1,
                ),
              ),
              child: Column(
                        children: [
                          Icon(
                    Icons.video_file,
                    size: 48,
                    color: Color(0xFF667eea),
                  ),
                  const SizedBox(height: 16),
                          Text(
                    'Video Processing Complete',
                            style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : Colors.black87,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                      Text(
                        'Your personalized video short has been successfully rendered with AI-generated captions and styling. The video is ready for download and sharing on social media platforms.',
                        style: TextStyle(
                          fontSize: 14,
                      color: isDark ? Colors.white.withOpacity(0.7) : Colors.grey[600],
                          height: 1.4,
                        ),
                    textAlign: TextAlign.center,
                      ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  // Widget per mostrare il video originale nel secondo step
  Widget _buildOriginalVideoPreview(ThemeData theme) {
    final isDark = theme.brightness == Brightness.dark;
    
    if (_isLoadingOriginalVideo) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: isDark ? Colors.white.withOpacity(0.05) : Colors.grey.withOpacity(0.05),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isDark ? Colors.white.withOpacity(0.1) : Colors.grey.withOpacity(0.2),
            width: 1,
          ),
        ),
        child: Column(
          children: [
            CircularProgressIndicator(
              valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF667eea)),
            ),
            const SizedBox(height: 16),
            Text(
              'Loading video details...',
              style: TextStyle(
                color: isDark ? Colors.white.withOpacity(0.7) : Colors.grey[600],
                fontSize: 14,
              ),
            ),
          ],
        ),
      );
    }
    
    if (_originalVideoDetails == null) return SizedBox.shrink();
    
    final title = _originalVideoDetails!['title'] as String? ?? 'Unknown Title';
    final channelTitle = _originalVideoDetails!['channelTitle'] as String? ?? 'Unknown Channel';
    final thumbnailUrl = _originalVideoDetails!['thumbnailUrl'] as String? ?? '';
    final duration = _originalVideoDetails!['duration'] as String? ?? 'Unknown Duration';
    final viewCount = _originalVideoDetails!['viewCount'] as String? ?? '0';
    final youtubeUrl = _originalVideoDetails!['youtubeUrl'] as String? ?? '';
    
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 24),
      decoration: BoxDecoration(
        color: isDark ? Colors.white.withOpacity(0.05) : Colors.grey.withOpacity(0.05),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? Colors.white.withOpacity(0.1) : Colors.grey.withOpacity(0.2),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(
                  Icons.play_circle_outline,
                  color: Color(0xFF667eea),
                  size: 20,
                ),
                const SizedBox(width: 8),
                Text(
                  'Original Video',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : Colors.black87,
                  ),
                ),
              ],
            ),
          ),
          
          // Video thumbnail and info
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Thumbnail
                Container(
                  width: 120,
                  height: 68,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    color: isDark ? Colors.grey[800] : Colors.grey[300],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: thumbnailUrl.isNotEmpty
                        ? Image.network(
                            thumbnailUrl,
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) {
                              return Container(
                                color: isDark ? Colors.grey[800] : Colors.grey[300],
                                child: Icon(
                                  Icons.video_library,
                                  color: isDark ? Colors.white.withOpacity(0.5) : Colors.grey[600],
                                  size: 32,
                                ),
                              );
                            },
                          )
                        : Container(
                            color: isDark ? Colors.grey[800] : Colors.grey[300],
                            child: Icon(
                              Icons.video_library,
                              color: isDark ? Colors.white.withOpacity(0.5) : Colors.grey[600],
                              size: 32,
                            ),
                          ),
                  ),
                ),
                
                const SizedBox(width: 12),
                
                // Video info
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: isDark ? Colors.white : Colors.black87,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        channelTitle,
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? Colors.white.withOpacity(0.7) : Colors.grey[600],
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            Icons.access_time,
                            size: 12,
                            color: isDark ? Colors.white.withOpacity(0.5) : Colors.grey[500],
                          ),
                          const SizedBox(width: 4),
                          Text(
                            duration,
                            style: TextStyle(
                              fontSize: 11,
                              color: isDark ? Colors.white.withOpacity(0.5) : Colors.grey[500],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Icon(
                            Icons.visibility,
                            size: 12,
                            color: isDark ? Colors.white.withOpacity(0.5) : Colors.grey[500],
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _formatViewCount(viewCount),
                            style: TextStyle(
                              fontSize: 11,
                              color: isDark ? Colors.white.withOpacity(0.5) : Colors.grey[500],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          
          // YouTube link button
          if (youtubeUrl.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () {
                    // Open YouTube URL
                    launchUrl(Uri.parse(youtubeUrl));
                  },
                  icon: Icon(Icons.open_in_new, size: 16),
                  label: Text('Watch on YouTube'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Color(0xFF667eea).withOpacity(0.1),
                    foregroundColor: Color(0xFF667eea),
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // Helper per formattare il numero di visualizzazioni
  String _formatViewCount(String viewCount) {
    try {
      final count = int.parse(viewCount);
      if (count >= 1000000) {
        return '${(count / 1000000).toStringAsFixed(1)}M views';
      } else if (count >= 1000) {
        return '${(count / 1000).toStringAsFixed(1)}K views';
      } else {
        return '$count views';
      }
    } catch (e) {
      return '0 views';
    }
  }

  // Metodo per inizializzare il video player
  Future<void> _initializeVideoPlayer() async {
    if (_renderedVideoUrl == null) return;
    
    try {
      // Dispose del controller precedente se esiste
      if (_videoPlayerController != null) {
        _videoPlayerController!.removeListener(_onVideoPositionChanged);
        _videoPlayerController!.dispose();
      }
      
      setState(() {
        _isVideoInitialized = false;
        _showControls = true;
      });
      
      print('[UI] Creating video controller for: $_renderedVideoUrl');
      
      // Crea un nuovo controller per il video renderizzato
      _videoPlayerController = VideoPlayerController.network(_renderedVideoUrl!);
      
      // Inizializza il controller
      await _videoPlayerController!.initialize();
      
      if (!mounted) return;
      
      // Imposta il loop
      _videoPlayerController!.setLooping(true);
      
      // Imposta la durata del video
      _videoPlayerDuration = _videoPlayerController!.value.duration;
      _currentPosition = Duration.zero;
      
      // Aggiungi listener per aggiornare l'UI e la posizione
      _videoPlayerController!.addListener(_onVideoPositionChanged);
      
      // Aggiorna lo stato
      setState(() {
        _isVideoInitialized = true;
        _showControls = true;
      });
      
      print('[UI] Video player initialized successfully for rendered video: $_renderedVideoUrl');
      print('[UI] Video duration: $_videoPlayerDuration');
      print('[UI] Video aspect ratio: ${_videoPlayerController!.value.aspectRatio}');
    } catch (e) {
      print('[UI] Error initializing video player: $e');
        if (mounted) {
        setState(() {
          _isVideoInitialized = false;
        });
        
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error loading video: ${e.toString().substring(0, e.toString().length > 50 ? 50 : e.toString().length)}...'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  // Metodo per gestire i cambiamenti di posizione del video
  void _onVideoPositionChanged() {
    if (mounted && _videoPlayerController != null) {
      setState(() {
        _currentPosition = _videoPlayerController!.value.position;
      });
    }
  }
  
  // Metodo per toggle del fullscreen
  void _toggleFullScreen() {
    setState(() {
      _isFullScreen = !_isFullScreen;
    });
    // Qui puoi implementare la logica per il fullscreen reale
  }
  
  // Metodo per toggle della riproduzione
  void _toggleVideoPlayback() {
    if (_videoPlayerController != null && _isVideoInitialized) {
      setState(() {
        if (_videoPlayerController!.value.isPlaying) {
          _videoPlayerController!.pause();
        } else {
          _videoPlayerController!.play();
        }
      });
    }
  }

  // Metodi per gestire i video player degli shorts
  Future<void> _initializeShortsVideoPlayer(String shortId, String previewUrl) async {
    if (previewUrl.isEmpty) return;
    if (_shortsVideoControllers.containsKey(shortId)) return;
    if (_shortsQueuedOrInitializing.contains(shortId)) return;

    _shortsQueuedOrInitializing.add(shortId);
    _shortsVideoInitQueue.add(MapEntry(shortId, previewUrl));
    _processNextShortsVideoInit();
  }

  Future<void> _processNextShortsVideoInit() async {
    if (_isShortsVideoInitInProgress) return;
    if (_shortsVideoInitQueue.isEmpty) return;

    _isShortsVideoInitInProgress = true;
    final MapEntry<String, String> item = _shortsVideoInitQueue.removeAt(0);
    final String shortId = item.key;
    final String previewUrl = item.value;

    try {
      if (_shortsVideoControllers.containsKey(shortId) || previewUrl.isEmpty) return;

      final controller = VideoPlayerController.networkUrl(
        Uri.parse(previewUrl),
        videoPlayerOptions: VideoPlayerOptions(
          mixWithOthers: false,
          allowBackgroundPlayback: false,
        ),
      );

      await controller.initialize().timeout(
        Duration(seconds: 10),
        onTimeout: () {
          print('Shorts video initialization timeout for $shortId');
          throw TimeoutException('Shorts video initialization timeout', Duration(seconds: 10));
        },
      );

      if (!controller.value.isInitialized) {
        print('Shorts video controller not properly initialized for $shortId');
        controller.dispose();
        return;
      }

      controller.setLooping(true);

      controller.addListener(() {
        if (mounted) {
          try {
            setState(() {
              _shortsVideoPlayingState[shortId] = controller.value.isPlaying;
              if (controller.value.isPlaying) {
                _shortsShowPauseIcon[shortId] = false;
              }
            });
          } catch (e) {
            print('Error updating shorts video state for $shortId: $e');
          }
        }
      });

      setState(() {
        _shortsVideoControllers[shortId] = controller;
        _shortsVideoInitialized[shortId] = true;
      });
    } catch (e) {
      print('Error initializing shorts video for short $shortId: $e');
      if (_shortsVideoControllers.containsKey(shortId)) {
        _shortsVideoControllers[shortId]?.dispose();
        _shortsVideoControllers.remove(shortId);
      }
      _shortsVideoInitialized.remove(shortId);
      _shortsVideoPlayingState.remove(shortId);
      _shortsShowPauseIcon.remove(shortId);
    } finally {
      _isShortsVideoInitInProgress = false;
      _shortsQueuedOrInitializing.remove(shortId);
      if (_shortsVideoInitQueue.isNotEmpty) {
        _processNextShortsVideoInit();
      }
    }
  }

  // Dispose di un video player specifico per shorts
  void _disposeShortsVideoPlayer(String shortId) {
    if (_shortsVideoControllers.containsKey(shortId)) {
      _shortsVideoControllers[shortId]!.dispose();
      _shortsVideoControllers.remove(shortId);
      _shortsVideoInitialized.remove(shortId);
      _shortsVideoPlayingState.remove(shortId);
      _shortsShowPauseIcon.remove(shortId);
    }
  }

  // Ferma tutti i video degli shorts
  void _stopAllShortsVideos() {
    for (var entry in _shortsVideoControllers.entries) {
      if (entry.value.value.isPlaying) {
        entry.value.pause();
      }
    }
    if (mounted) {
      setState(() {
        _shortsVideoPlayingState.clear();
        _shortsShowPauseIcon.clear();
      });
    }
  }

  // Widget per il preview del video degli shorts
  Widget _buildShortsVideoPreview(String shortId, String previewUrl, ThemeData theme) {
    if (!_shortsVideoInitialized.containsKey(shortId)) {
      // Inizializza il video player
      _initializeShortsVideoPlayer(shortId, previewUrl);
    }
    
    if (_shortsVideoControllers.containsKey(shortId) && _shortsVideoInitialized[shortId] == true) {
      final controller = _shortsVideoControllers[shortId]!;
      
      // Verifica che il controller sia ancora valido
      if (!controller.value.isInitialized) {
        return _buildShortsPlaceholderPreview(theme);
      }
      
      return Stack(
        fit: StackFit.expand,
        children: [
          // Video player con aspect ratio corretto
          _buildShortsVideoPlayer(controller),
          
          // Overlay con controlli
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withOpacity(0.3),
                    Colors.transparent,
                    Colors.transparent,
                    Colors.black.withOpacity(0.3),
                  ],
                ),
              ),
            ),
          ),
          
          // GestureDetector per tap su tutto il video
          Positioned.fill(
            child: GestureDetector(
              onTap: () {
                try {
                  if (controller.value.isPlaying) {
                    controller.pause();
                    setState(() {
                      _shortsVideoPlayingState[shortId] = false;
                      _shortsShowPauseIcon[shortId] = true;
                    });
                  } else {
                    controller.play();
                    setState(() {
                      _shortsVideoPlayingState[shortId] = true;
                      _shortsShowPauseIcon[shortId] = false;
                    });
                  }
                } catch (e) {
                  print('Error toggling shorts video: $e');
                }
              },
              child: Container(
                color: Colors.transparent,
              ),
            ),
          ),
          
          // Pulsante play (solo quando in pausa e non si mostra l'icona di pausa)
          if (!controller.value.isPlaying && !(_shortsShowPauseIcon[shortId] ?? false))
            Center(
              child: GestureDetector(
                onTap: () {
                  try {
                    controller.play();
                    setState(() {
                      _shortsVideoPlayingState[shortId] = true;
                      _shortsShowPauseIcon[shortId] = false;
                    });
                  } catch (e) {
                    print('Error playing shorts video: $e');
                  }
                },
                child: Icon(
                  Icons.play_arrow_rounded,
                  size: 40,
                  color: Colors.white.withOpacity(0.9),
                ),
              ),
            ),
          
          // Icona di pausa triangolare (solo quando in pausa e si deve mostrare)
          if (!controller.value.isPlaying && (_shortsShowPauseIcon[shortId] ?? false))
            Center(
              child: GestureDetector(
                onTap: () {
                  try {
                    controller.play();
                    setState(() {
                      _shortsVideoPlayingState[shortId] = true;
                      _shortsShowPauseIcon[shortId] = false;
                    });
                  } catch (e) {
                    print('Error playing shorts video: $e');
                  }
                },
                child: Icon(
                  Icons.play_arrow_rounded,
                  size: 40,
                  color: Colors.white.withOpacity(0.9),
                ),
              ),
            ),
          
          // Indicatore di caricamento
          if (controller.value.isBuffering)
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.7),
                      shape: BoxShape.circle,
                    ),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                      ),
                    ),
                  ),
                  SizedBox(height: 8),
                  Text(
                    'Loading...',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
    } else {
      return _buildShortsPlaceholderPreview(theme);
    }
  }

  // Metodo per costruire il video player degli shorts con gestione frame verdi
  Widget _buildShortsVideoPlayer(VideoPlayerController controller) {
    try {
      // Verifica che il controller sia valido
      if (!controller.value.isInitialized) {
        return Container(
          color: Colors.black,
          child: Center(
            child: Text(
              'Video not available',
              style: TextStyle(color: Colors.white),
            ),
          ),
        );
      }
      
      // Check if the video is horizontal (aspect ratio > 1)
      final bool isHorizontalVideo = controller.value.aspectRatio > 1.0;
      
      if (isHorizontalVideo) {
        // For horizontal videos, show them full screen with FittedBox
        return Container(
          width: double.infinity,
          height: double.infinity,
          color: Colors.black, // Black background to avoid empty spaces
          child: FittedBox(
            fit: BoxFit.contain, // Scale to preserve aspect ratio
            child: SizedBox(
              width: controller.value.size.width,
              height: controller.value.size.height,
              child: VideoPlayer(controller),
            ),
          ),
        );
      } else {
        // For vertical videos, maintain the standard AspectRatio
        return Center(
          child: AspectRatio(
            aspectRatio: controller.value.aspectRatio,
            child: VideoPlayer(controller),
          ),
        );
      }
    } catch (e) {
      print('Error building shorts video player: $e');
      return Container(
        color: Colors.black,
        child: Center(
          child: Text(
            'Video error',
            style: TextStyle(color: Colors.white),
          ),
        ),
      );
    }
  }

  // Widget placeholder quando non c'è video per shorts
  Widget _buildShortsPlaceholderPreview(ThemeData theme) {
    return Container(
      color: theme.brightness == Brightness.dark 
          ? Color(0xFF2A2A2A) 
          : Color(0xFFF5F5F5),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.video_library_outlined,
              size: 30,
              color: theme.textTheme.bodyMedium?.color?.withOpacity(0.5),
            ),
            const SizedBox(height: 4),
            Text(
              'Loading...',
              style: TextStyle(
                fontSize: 12,
                color: theme.textTheme.bodyMedium?.color?.withOpacity(0.5),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Metodo per costruire il video player
  Widget _buildVideoPlayer() {
    if (_renderedVideoUrl == null) {
      return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.video_file,
                    size: 48,
              color: Colors.white.withOpacity(0.6),
                  ),
                  const SizedBox(height: 8),
                  Text(
              'Video not available',
                    style: TextStyle(
                color: Colors.white.withOpacity(0.6),
                fontSize: 14,
                    ),
                  ),
                ],
              ),
      );
    }
    
    if (_videoPlayerController == null || !_isVideoInitialized) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Loading video...',
              style: TextStyle(
                color: Colors.white,
                fontSize: 14,
              ),
            ),
          ],
        ),
      );
    }

    // Verify if video is horizontal (aspect ratio > 1)
    final bool isHorizontalVideo = _videoPlayerController!.value.aspectRatio > 1.0;
    
    if (isHorizontalVideo) {
      // For horizontal videos, show them full screen with FittedBox
      return Container(
        width: double.infinity,
        height: double.infinity,
        color: Colors.black, // Black background to avoid empty spaces
        child: FittedBox(
          fit: BoxFit.contain, // Scale to preserve aspect ratio
          child: SizedBox(
            width: _videoPlayerController!.value.size.width,
            height: _videoPlayerController!.value.size.height,
            child: VideoPlayer(_videoPlayerController!),
          ),
        ),
      );
                      } else {
      // For vertical videos, maintain standard AspectRatio
      return Center(
        child: AspectRatio(
          aspectRatio: _videoPlayerController!.value.aspectRatio,
          child: VideoPlayer(_videoPlayerController!),
        ),
      );
    }
  }
  
  String _formatDuration(Duration duration) {
    if (duration.inSeconds <= 0) return '0:00';
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds % 60;
    return '${minutes}:${seconds.toString().padLeft(2, '0')}';
  }
  
  // Helper per formattare il tempo in formato minuti.secondi (es: 75.5s -> 1.15m)
  String _formatTimeWithMinutes(double timeInSeconds) {
    if (timeInSeconds < 60) {
      return '${timeInSeconds.toStringAsFixed(1)}s';
    } else {
      final minutes = (timeInSeconds / 60).floor();
      final remainingSeconds = timeInSeconds % 60;
      final decimalMinutes = minutes + (remainingSeconds / 60);
      return '${decimalMinutes.toStringAsFixed(2)}m';
    }
  }

  // Helper sicuro per cast di double
  double _safeDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is double) return value;
    if (value is int) return value.toDouble();
    return double.tryParse(value.toString()) ?? 0.0;
  }

  // Normalizza e converte dinamiche varianti di mappa/lista shorts in List<Map<String, dynamic>>
  List<Map<String, dynamic>> _extractShorts(dynamic shortsData) {
    final List<Map<String, dynamic>> result = [];

    if (shortsData is Map) {
      shortsData.forEach((key, value) {
        if (value is Map) {
          // Converte Map<dynamic, dynamic> in Map<String, dynamic>
          final normalized = value.map((k, v) => MapEntry(k.toString(), v));
          // Allego la chiave originale come 'key' per riferimenti futuri
          normalized['key'] = key.toString();
          result.add(normalized);
        }
      });
    } else if (shortsData is List) {
      for (int i = 0; i < shortsData.length; i++) {
        final value = shortsData[i];
        if (value is Map) {
          final normalized = value.map((k, v) => MapEntry(k.toString(), v));
          // Allego l'indice come key se manca
          normalized['key'] = (normalized['key'] ?? i).toString();
          result.add(normalized);
        }
      }
    }

    return result;
  }

  // Carica da Firebase i dati completi dello short (preview_url, transcript, reason)
  Future<void> _loadShortDataFromFirebase(String jobId, Map<String, dynamic> short, String shortId) async {
    try {
      final User? user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      // Determina la chiave dello short (indice nella lista o chiave della mappa)
      final dynamic rawKey = short['key'] ?? short['id'];
      if (rawKey == null) return;
      final String shortKey = rawKey.toString();

      // Carica preview_url
      final DatabaseReference previewRef = FirebaseDatabase.instance
          .ref()
          .child('users')
          .child(user.uid)
          .child('videos')
          .child(jobId)
          .child('shorts')
          .child(shortKey)
          .child('preview_url');

      final DataSnapshot previewSnapshot = await previewRef.get();
      if (previewSnapshot.exists && previewSnapshot.value != null) {
        final String url = previewSnapshot.value.toString();
        if (url.isNotEmpty) {
          setState(() {
            short['preview_url'] = url;
          });
          await _initializeShortsVideoPlayer(shortId, url);
        }
      }

      // Carica transcript
      final DatabaseReference transcriptRef = FirebaseDatabase.instance
          .ref()
          .child('users')
          .child(user.uid)
          .child('videos')
          .child(jobId)
          .child('shorts')
          .child(shortKey)
          .child('transcript');

      final DataSnapshot transcriptSnapshot = await transcriptRef.get();
      if (transcriptSnapshot.exists && transcriptSnapshot.value != null) {
        final String transcript = transcriptSnapshot.value.toString();
        if (transcript.isNotEmpty) {
          setState(() {
            short['transcript'] = transcript;
          });
        }
      }

      // Carica reason
      final DatabaseReference reasonRef = FirebaseDatabase.instance
          .ref()
          .child('users')
          .child(user.uid)
          .child('videos')
          .child(jobId)
          .child('shorts')
          .child(shortKey)
          .child('reason');

      final DataSnapshot reasonSnapshot = await reasonRef.get();
      if (reasonSnapshot.exists && reasonSnapshot.value != null) {
        final String reason = reasonSnapshot.value.toString();
        if (reason.isNotEmpty) {
          setState(() {
            short['reason'] = reason;
          });
        }
      }

      // Carica start_time
      final DatabaseReference startTimeRef = FirebaseDatabase.instance
          .ref()
          .child('users')
          .child(user.uid)
          .child('videos')
          .child(jobId)
          .child('shorts')
          .child(shortKey)
          .child('start_time');

      final DataSnapshot startTimeSnapshot = await startTimeRef.get();
      if (startTimeSnapshot.exists && startTimeSnapshot.value != null) {
        final dynamic startTime = startTimeSnapshot.value;
        setState(() {
          short['start_time'] = startTime;
        });
      }

      // Carica end_time
      final DatabaseReference endTimeRef = FirebaseDatabase.instance
          .ref()
          .child('users')
          .child(user.uid)
          .child('videos')
          .child(jobId)
          .child('shorts')
          .child(shortKey)
          .child('end_time');

      final DataSnapshot endTimeSnapshot = await endTimeRef.get();
      if (endTimeSnapshot.exists && endTimeSnapshot.value != null) {
        final dynamic endTime = endTimeSnapshot.value;
        setState(() {
          short['end_time'] = endTime;
        });
      }

    } catch (e) {
      print('Error loading short data from Firebase for $shortId: $e');
    }
  }
  
  // Metodo helper per calcolare la durata di un short (come in history_page.dart)
  int _calculateShortDuration(Map<String, dynamic> short) {
    try {
      final startTime = short['start_time'];
      final endTime = short['end_time'];
      
      if (startTime == null || endTime == null) return 0;
      
      final start = startTime is int ? startTime.toDouble() : double.tryParse(startTime.toString()) ?? 0.0;
      final end = endTime is int ? endTime.toDouble() : double.tryParse(endTime.toString()) ?? 0.0;
      
      final duration = end - start;
      return duration > 0 ? duration.round() : 0;
    } catch (e) {
      print('[UI] Error calculating short duration: $e');
      return 0;
    }
  }

  // Metodo helper per convertire la durata del video YouTube in minuti
  double _parseVideoDurationToMinutes(String? duration) {
    if (duration == null || duration.isEmpty) return 0.0;
    
    try {
      // Formato: "MMm SSs" o "HHh MMm SSs"
      final regex = RegExp(r'(?:(\d+)h\s*)?(?:(\d+)m\s*)?(?:(\d+)s)?');
      final match = regex.firstMatch(duration);
      
      if (match != null) {
        final hours = int.tryParse(match.group(1) ?? '0') ?? 0;
        final minutes = int.tryParse(match.group(2) ?? '0') ?? 0;
        final seconds = int.tryParse(match.group(3) ?? '0') ?? 0;
        
        // Converti tutto in minuti
        return hours * 60.0 + minutes + (seconds / 60.0);
      }
      
      return 0.0;
    } catch (e) {
      print('[UI] Error parsing video duration: $e');
      return 0.0;
    }
  }

  // Metodo per calcolare il costo in base alla durata del video
  double _calculateVideoCost(String? duration) {
    final minutes = _parseVideoDurationToMinutes(duration);
    return minutes * 0.06; // 6 centesimi per minuto
  }

  // Metodo per sottrarre i crediti video dall'utente
  Future<void> _deductVideoCredits() async {
    if (_currentUser == null || _videoDuration == null) return;
    
    try {
      final cost = _calculateVideoCost(_videoDuration);
      if (cost <= 0) return;
      
      print('[UI] Deducting video credits: \$${cost.toStringAsFixed(2)} for ${_videoDuration}');
      
      final userId = _currentUser!.uid;
      final userRef = _database.child('users').child(userId);
      
      // Recupera i dati attuali dell'utente
      final snapshot = await userRef.get();
      if (!snapshot.exists) {
        print('[UI] User data not found');
        return;
      }
      
      final userData = Map<String, dynamic>.from(snapshot.value as Map);
      final currentCredits = userData['credits'] as int? ?? 0;
      final newCredits = (currentCredits - cost).round();
      
      // Aggiorna i crediti dell'utente
      await userRef.update({
        'credits': newCredits,
      });
      
      // Aggiorna anche il video_quota se esiste
      if (userData.containsKey('video_quota')) {
        final videoQuota = Map<String, dynamic>.from(userData['video_quota'] as Map);
        final currentUsedMinutes = videoQuota['used_minutes'] as double? ?? 0.0;
        final currentAvailableMinutes = videoQuota['available_minutes'] as double? ?? 0.0;
        final videoMinutes = _parseVideoDurationToMinutes(_videoDuration);
        
        final newUsedMinutes = currentUsedMinutes + videoMinutes;
        final newAvailableMinutes = (currentAvailableMinutes - videoMinutes).clamp(0.0, double.infinity);
        
        await userRef.child('video_quota').update({
          'used_minutes': newUsedMinutes,
          'available_minutes': newAvailableMinutes,
          'last_updated': DateTime.now().millisecondsSinceEpoch,
        });
        
        print('[UI] Video quota updated: ${videoMinutes.toStringAsFixed(2)} minutes deducted from available, added to used');
      }
      
      print('[UI] Video credits deducted successfully. New credits: $newCredits');
      
      // Mostra un messaggio di conferma
      if (mounted) {
        _showSuccessSnackBar('Video credits deducted: \$${cost.toStringAsFixed(2)}');
      }
      
    } catch (e) {
      print('[UI] Error deducting video credits: $e');
      if (mounted) {
        _showErrorSnackBar('Error processing video credits: $e');
      }
    }
  }

  /// Salva un job Swiftia in Firebase
  Future<void> _saveJobToFirebase({
    required String jobId,
    required String youtubeVideoId,
    required String youtubeUrl,
    required String jobName,
    required String status,
    required List<Map<String, dynamic>> shorts,
    String? preset,
  }) async {
    try {
      await FirebaseJobService.saveSwiftiaJob(
        jobId: jobId,
        youtubeVideoId: youtubeVideoId,
        youtubeUrl: youtubeUrl,
        jobName: jobName,
        status: status,
        shorts: shorts,
        preset: preset,
      );
      
      print('[UI] Job saved to Firebase: $jobId');
    } catch (e) {
      print('[UI] Error saving job to Firebase: $e');
    }
  }

  /// Aggiorna un job esistente in Firebase
  Future<void> _updateJobInFirebase({
    required String jobId,
    required String status,
    List<Map<String, dynamic>>? shorts,
    String? renderId,
    String? renderStatus,
    String? renderUrl,
    int? renderSize,
    Map<String, dynamic>? error,
  }) async {
    try {
      await FirebaseJobService.updateJobStatus(
        jobId: jobId,
        status: status,
        shorts: shorts,
        renderId: renderId,
        renderStatus: renderStatus,
        renderUrl: renderUrl,
        renderSize: renderSize,
        error: error,
      );
      
      print('[UI] Job updated in Firebase: $jobId, status: $status');
    } catch (e) {
      print('[UI] Error updating job in Firebase: $e');
    }
  }

  /// Salva le informazioni di completamento dell'analisi in Firebase
  Future<void> _saveAnalysisCompletionToFirebase() async {
    try {
      if (_currentUser == null) return;
      
      final String userId = _currentUser!.uid;
      final String jobId = _currentJobId ?? '';
      final int shortsCount = _generatedShorts.length;
      final DateTime completionTime = DateTime.now();
      
      // Crea la struttura del database per i processi completati
      final DatabaseReference processRef = _database
          .child('users')
          .child('users')
          .child(userId)
          .child('profile')
          .child('completed_processes');
      
      // Genera una chiave unica per questo processo
      final String processKey = processRef.push().key ?? DateTime.now().millisecondsSinceEpoch.toString();
      
      // Dati del processo completato
      final Map<String, dynamic> processData = {
        'job_id': jobId,
        'shorts_count': shortsCount,
        'completion_timestamp': ServerValue.timestamp,
        'completion_date': completionTime.toIso8601String(),
        'process_type': 'video_analysis',
        'status': 'completed',
        'youtube_url': _youtubeUrlController.text.trim(),
        'job_name': _jobNameController.text.trim(),
        'preset_used': _selectedPreset ?? 'default',
      };
      
      // Salva i dati del processo
      await processRef.child(processKey).set(processData);
      
      // Aggiorna il conteggio totale dei processi completati
      final DatabaseReference totalCountRef = _database
          .child('users')
          .child('users')
          .child(userId)
          .child('profile')
          .child('process_stats');
      
      // Recupera il conteggio attuale e incrementalo
      final snapshot = await totalCountRef.child('total_completed_analyses').get();
      int currentCount = 0;
      if (snapshot.exists && snapshot.value != null) {
        currentCount = int.tryParse(snapshot.value.toString()) ?? 0;
      }
      
      final int newCount = currentCount + 1;
      
      // Aggiorna il conteggio totale
      await totalCountRef.child('total_completed_analyses').set(newCount);
      
      // Aggiorna anche l'ultima data di completamento
      await totalCountRef.child('last_analysis_completion').set(ServerValue.timestamp);
      
      print('[Firebase] Analysis completion saved for user $userId, job $jobId, shorts count: $shortsCount');
      print('[Firebase] Total completed analyses updated to: $newCount');
      
    } catch (e) {
      print('[Firebase] Error saving analysis completion: $e');
    }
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

