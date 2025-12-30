import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter/foundation.dart';
import '../utils/navigation_helper.dart';
import 'generate_report_page.dart';
import 'user_history_page.dart';
import 'user_profile_page.dart';
import 'medication_schedule_page.dart';
import 'add_medication_page.dart';
import 'role_selection_page.dart';

class UserHomePage extends StatefulWidget {
  const UserHomePage({super.key});

  @override
  State<UserHomePage> createState() => _UserHomePageState();
}

class _UserHomePageState extends State<UserHomePage> {
  final int _selectedIndex = 0; 

  List<Map<String, dynamic>> _dueMedications = [];

  final Map<String, DateTime> _snoozedMeds = {};

  final Set<String> _notifiedMeds = {};
  
  bool _isProcessingLidOpen = false; 

  String? _deviceId;
  Timer? _timer;
  StreamSubscription<DatabaseEvent>? _lidSubscription;

  final FlutterLocalNotificationsPlugin _notificationsPlugin = FlutterLocalNotificationsPlugin();

  final String _rtdbUrl = "https://smart-medicine-reminder-2ae74-default-rtdb.asia-southeast1.firebasedatabase.app";

  @override
  void initState() {
    super.initState();
    if (!kIsWeb) {
      _initNotifications(); 
    }
    _initData();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lidSubscription?.cancel();
    super.dispose();
  }

  Future<void> _initNotifications() async {
    if (kIsWeb) return;

    const AndroidInitializationSettings initializationSettingsAndroid = AndroidInitializationSettings('@mipmap/ic_launcher'); 

    const DarwinInitializationSettings initializationSettingsDarwin = DarwinInitializationSettings(
      requestSoundPermission: true,
      requestBadgePermission: true,
      requestAlertPermission: true,
    );

    const InitializationSettings initializationSettings = InitializationSettings(
      android: initializationSettingsAndroid,
      iOS: initializationSettingsDarwin,
    );

    await _notificationsPlugin.initialize(initializationSettings);

    if (!kIsWeb && Platform.isAndroid) {
      final androidImplementation = _notificationsPlugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      if (androidImplementation != null) {
        await androidImplementation.requestNotificationsPermission();
      }
    }
  }

  Future<void> _sendSystemNotification(String title, String body) async {
    if (kIsWeb) return;

    const AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
      'medication_channel', 
      'Medication Reminders', 
      channelDescription: 'Notifications for medication reminders',
      importance: Importance.max,
      priority: Priority.high,
      ticker: 'ticker',
      color: Color(0xFFD32F2F), 
    );

    const NotificationDetails notificationDetails = NotificationDetails(
      android: androidDetails,
      iOS: DarwinNotificationDetails(),
    );

    await _notificationsPlugin.show(
      DateTime.now().millisecond, 
      title, 
      body, 
      notificationDetails,
    );
  }

  Future<void> _initData() async {
    await _fetchUserDeviceId();
    
    if (!mounted) return; 

    _checkDueMedications();
    _markOverdueAsMissed();

    _timer = Timer.periodic(const Duration(minutes: 1), (timer) {
      _checkDueMedications();
    });
    
    // Check for missed medications 
    Timer.periodic(const Duration(hours: 1), (timer) {
      _markOverdueAsMissed();
    });
  }

  Future<void> _fetchUserDeviceId() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      final doc = await FirebaseFirestore.instance
          .collection('users account')
          .doc(user.uid)
          .get();
      
      if (doc.exists && doc.data() != null && mounted) {
        setState(() {
          _deviceId = doc.data()!['deviceId'];
        });
        debugPrint("Bind medicine box ID: $_deviceId");
        if (_deviceId != null && _deviceId!.isNotEmpty) {
          _listenToLidStatus();
        }
      }
    } catch (e) {
      debugPrint("Failed to get Device ID: $e");
    }
  }

  void _listenToLidStatus() async {
    await _lidSubscription?.cancel();

    try {
      final database = FirebaseDatabase.instanceFor(
        app: Firebase.app(),
        databaseURL: _rtdbUrl,
      );

      final ref = database.ref("devices/$_deviceId/state");

      String? previousState;
      _lidSubscription = ref.onValue.listen((event) {
        final state = event.snapshot.value as String?;
        debugPrint("IoT Box Status: $state");

        if (state == "OPENED" && previousState != "OPENED" && _dueMedications.isNotEmpty) {
          if (!_isProcessingLidOpen) {
             debugPrint("Lid open detected. Locking process and confirming...");
             _isProcessingLidOpen = true; 
             _markAllAsTakenBatch(isAuto: true);
          } else {
             debugPrint("Duplicate lid signal ignored (Locked).");
          }
        }
        previousState = state;
      });
    } catch (e) {
      debugPrint("Error listening to lid status: $e");
    }
  }

  Future<void> _markOverdueAsMissed() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      final now = DateTime.now();
      final yesterday = DateTime(now.year, now.month, now.day).subtract(const Duration(days: 1));
      final startOfYesterday = DateTime(yesterday.year, yesterday.month, yesterday.day);
      final endOfYesterday = DateTime(yesterday.year, yesterday.month, yesterday.day, 23, 59, 59);

      final medSnapshot = await FirebaseFirestore.instance
          .collection('users account')
          .doc(user.uid)
          .collection('medications')
          .get();

      final historySnapshot = await FirebaseFirestore.instance
          .collection('users account')
          .doc(user.uid)
          .collection('history')
          .where('takenTime', isGreaterThanOrEqualTo: Timestamp.fromDate(startOfYesterday))
          .where('takenTime', isLessThanOrEqualTo: Timestamp.fromDate(endOfYesterday))
          .get();

      final Set<String> processedKeys = {};
      for (var doc in historySnapshot.docs) {
        final data = doc.data();
        final status = data['status'] as String?;
        if (status == 'Taken' || status == 'Skipped') {
          processedKeys.add("${data['medicationName']}_${data['scheduledTime']}");
        }
      }

      final batch = FirebaseFirestore.instance.batch();
      int missedCount = 0;

      for (var doc in medSnapshot.docs) {
        final data = doc.data();
        if (!_shouldTakeOnDate(data, yesterday)) continue;

        final reminderTime = data['reminderTime'] as String;
        final medName = data['medicationName'] as String;
        final uniqueKey = "${medName}_$reminderTime";
        final uniqueDocId = "${medName}_${reminderTime}_${yesterday.year}-${yesterday.month}-${yesterday.day}";

        // mark as Missed
        if (!processedKeys.contains(uniqueKey)) {
          final existingDoc = await FirebaseFirestore.instance
              .collection('users account')
              .doc(user.uid)
              .collection('history')
              .doc(uniqueDocId)
              .get();

          if (!existingDoc.exists) {
            final historyRef = FirebaseFirestore.instance
                .collection('users account')
                .doc(user.uid)
                .collection('history')
                .doc(uniqueDocId);

            batch.set(historyRef, {
              'medicationName': medName,
              'dosage': data['dosage'],
              'scheduledTime': reminderTime,
              'takenTime': Timestamp.fromDate(endOfYesterday),
              'status': 'Missed',
              'method': 'System (Auto)',
            });
            missedCount++;
          }
        }
      }

      if (missedCount > 0) {
        await batch.commit();
        debugPrint("Marked $missedCount medication(s) as Missed for yesterday");
      }
    } catch (e) {
      debugPrint("Failed to mark overdue as missed: $e");
    }
  }

  bool _shouldTakeOnDate(Map<String, dynamic> data, DateTime date) {
    final frequency = data['frequency'] as String?;
    final startDate = (data['startDate'] as Timestamp?)?.toDate();
    final endDate = (data['endDate'] as Timestamp?)?.toDate();
    final customRepeatDays = data['customRepeatDays'] as List<dynamic>?;

    if (startDate != null && date.isBefore(DateTime(startDate.year, startDate.month, startDate.day))) {
      return false;
    }

    if (endDate != null && date.isAfter(DateTime(endDate.year, endDate.month, endDate.day))) {
      return false;
    }

    switch (frequency) {
      case 'Daily':
        return true;
      case 'Every 2 days':
        if (startDate == null) return false;
        final daysSinceStart = date.difference(DateTime(startDate.year, startDate.month, startDate.day)).inDays;
        return daysSinceStart % 2 == 0;
      case 'Custom':
        if (customRepeatDays == null || customRepeatDays.isEmpty) return false;
        final dayOfWeek = date.weekday; 
        return customRepeatDays.contains(dayOfWeek);
      default:
        return false;
    }
  }

  Future<void> _checkDueMedications() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    final now = DateTime.now();
    final currentTimeStr = "${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}";
    final startOfDay = DateTime(now.year, now.month, now.day);

    try {
      final medSnapshot = await FirebaseFirestore.instance
          .collection('users account')
          .doc(user.uid)
          .collection('medications')
          .get();

      final historySnapshot = await FirebaseFirestore.instance
          .collection('users account')
          .doc(user.uid)
          .collection('history')
          .where('takenTime', isGreaterThanOrEqualTo: Timestamp.fromDate(startOfDay))
          .get();

      final Set<String> completedKeys = {};
      for (var doc in historySnapshot.docs) {
        final data = doc.data();
        completedKeys.add("${data['medicationName']}_${data['scheduledTime']}");
      }

      List<Map<String, dynamic>> newDueList = [];

      for (var doc in medSnapshot.docs) {
        final data = doc.data();
        final reminderTime = data['reminderTime'] as String;
        final medName = data['medicationName'] as String;
        final uniqueKey = "${medName}_$reminderTime";

        if (_snoozedMeds.containsKey(uniqueKey)) {
          final wakeUpTime = _snoozedMeds[uniqueKey]!;
          if (now.isBefore(wakeUpTime)) {
            continue; 
          } else {
            _snoozedMeds.remove(uniqueKey);
            _notifiedMeds.remove(uniqueKey); 
          }
        }

        if (!_shouldTakeToday(data)) continue;

        if (reminderTime.compareTo(currentTimeStr) <= 0) {
          if (!completedKeys.contains(uniqueKey)) {
            newDueList.add({
              'id': doc.id,
              ...data
            });

            if (!_notifiedMeds.contains(uniqueKey)) {
              debugPrint("Sending notification for: $medName");
              _sendSystemNotification(
                "Time to take medicine!", 
                "Please take $medName now."
              );
              _notifiedMeds.add(uniqueKey); 
            }
          }
        }
      }

      newDueList.sort((a, b) => (a['reminderTime'] as String).compareTo(b['reminderTime']));

      if (mounted) {
        setState(() {
          _dueMedications = newDueList;
        });
      }

    } catch (e) {
      debugPrint("Check due medications failed: $e");
    }
  }

  bool _shouldTakeToday(Map<String, dynamic> data) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    
    final startDate = (data['startDate'] as Timestamp).toDate();
    final endDate = data['endDate'] != null ? (data['endDate'] as Timestamp).toDate() : null;

    if (today.isBefore(DateTime(startDate.year, startDate.month, startDate.day))) return false;
    if (endDate != null && today.isAfter(DateTime(endDate.year, endDate.month, endDate.day))) return false;

    final frequency = data['frequency'];
    final customDays = data['customRepeatDays'];
    
    final daysDifference = today.difference(DateTime(startDate.year, startDate.month, startDate.day)).inDays;

    if (frequency == 'Daily') return true;
    if (frequency == 'Every 2 days') return daysDifference % 2 == 0;
    if (frequency == 'Custom' && customDays != null) return daysDifference % customDays == 0;
    
    return false;
  }

  Future<void> _markAllAsTakenBatch({bool isAuto = false}) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || _dueMedications.isEmpty) return;

    try {
      final batch = FirebaseFirestore.instance.batch();
      final historyRef = FirebaseFirestore.instance
          .collection('users account')
          .doc(user.uid)
          .collection('history');

      final now = DateTime.now();
      final dateStr = "${now.year}-${now.month}-${now.day}";

      int newRecordsCount = 0;

      for (var med in _dueMedications) {
        final uniqueDocId = "${med['medicationName']}_${med['reminderTime']}_$dateStr";
        
        final docRef = historyRef.doc(uniqueDocId); 

        batch.set(docRef, {
          'medicationName': med['medicationName'],
          'dosage': med['dosage'],
          'scheduledTime': med['reminderTime'],
          'takenTime': FieldValue.serverTimestamp(),
          'status': 'Taken',
          'method': isAuto ? 'Auto (Lid Sensor)' : 'Manual (All)',
        });
        newRecordsCount++;
      }

      await batch.commit();

      if (!mounted) return;
      
      setState(() {
        _dueMedications.clear();
      });
      
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(isAuto 
              ? "Lid opened ! $newRecordsCount medications marked as taken ." 
              : "$newRecordsCount medications marked as taken !"
            ),
            backgroundColor: const Color(0xFF00C16A),
            duration: const Duration(seconds: 3),
          ),
        );
      }
      
      if (mounted && Navigator.canPop(context)) {
        Navigator.of(context).pop(); 
      }

    } catch (e) {
      debugPrint("Batch write failed: $e");
    } finally {
      if (isAuto) {
        Future.delayed(const Duration(seconds: 3), () {
          if (mounted) {
            _isProcessingLidOpen = false;
            debugPrint("Lid processing unlocked.");
          }
        });
      }
    }
  }

  Future<void> _markAsTakenSingle(Map<String, dynamic> medication) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      final now = DateTime.now();
      final dateStr = "${now.year}-${now.month}-${now.day}";
      final uniqueDocId = "${medication['medicationName']}_${medication['reminderTime']}_$dateStr";

      await FirebaseFirestore.instance
          .collection('users account')
          .doc(user.uid)
          .collection('history')
          .doc(uniqueDocId) 
          .set({
            'medicationName': medication['medicationName'],
            'dosage': medication['dosage'],
            'scheduledTime': medication['reminderTime'],
            'takenTime': FieldValue.serverTimestamp(),
            'status': 'Taken',
            'method': 'Manual (App)',
          });

      if (!mounted) return;

      setState(() {
        _dueMedications.removeWhere((m) => 
          m['medicationName'] == medication['medicationName'] && 
          m['reminderTime'] == medication['reminderTime']
        );
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Medication marked as already taken ."),
          backgroundColor: Color(0xFF00C16A), 
          duration: Duration(seconds: 2),
        ),
      );

    } catch (e) {
      debugPrint("Failed to record history: $e");
    }
  }

  void _snoozeMedication(Map<String, dynamic> medication) {
    final key = "${medication['medicationName']}_${medication['reminderTime']}";
    final wakeUpTime = DateTime.now().add(const Duration(minutes: 10)); 

    setState(() {
      _snoozedMeds[key] = wakeUpTime;
      _dueMedications.removeWhere((m) => 
          m['medicationName'] == medication['medicationName'] && 
          m['reminderTime'] == medication['reminderTime']
      );
    });

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text("Reminder deferred for 10 minutes .")),
    );
  }

  Future<void> _markAsSkipped(Map<String, dynamic> medication) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      final now = DateTime.now();
      final dateStr = "${now.year}-${now.month}-${now.day}";
      final uniqueDocId = "${medication['medicationName']}_${medication['reminderTime']}_$dateStr";

      await FirebaseFirestore.instance
          .collection('users account')
          .doc(user.uid)
          .collection('history')
          .doc(uniqueDocId)
          .set({
            'medicationName': medication['medicationName'],
            'dosage': medication['dosage'],
            'scheduledTime': medication['reminderTime'],
            'takenTime': FieldValue.serverTimestamp(),
            'status': 'Skipped',
            'method': 'Manual (App)',
          });

      if (!mounted) return;
      
      setState(() {
        _dueMedications.removeWhere((m) => 
          m['medicationName'] == medication['medicationName'] && 
          m['reminderTime'] == medication['reminderTime']
        );
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Medication skipped this time ."),
          duration: Duration(seconds: 2),
        ),
      );

    } catch (e) {
      debugPrint("Failed to record skip: $e");
    }
  }

  void _showSignOutDialog() {
    if (!mounted) return;
    
    bool isSigningOut = false;
    
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: const Text("Sign Out", style: TextStyle(color: Color(0xFF003366), fontWeight: FontWeight.bold)),
              content: const Text("Are you sure you want to sign out?"),
              actions: [
                TextButton(
                  onPressed: isSigningOut ? null : () => Navigator.of(dialogContext).pop(),
                  child: Text("Cancel", style: TextStyle(color: isSigningOut ? Colors.grey.shade300 : Colors.grey)),
                ),
                
                // Sign Out 
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFD32F2F),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    minimumSize: const Size(100, 40), 
                  ),
                  onPressed: isSigningOut ? null : () async {
                    setDialogState(() {
                      isSigningOut = true;
                    });
                    
                    _timer?.cancel();
                    _lidSubscription?.cancel();
                    
                    try {
                      await FirebaseAuth.instance.signOut();
                      
                      await Future.delayed(const Duration(milliseconds: 1800));
                      
                      if (!context.mounted) return;
                      
                      Navigator.of(dialogContext).pop();
                      
                      if (!mounted) return;

                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Signed out successfully'),
                          duration: Duration(seconds: 3),
                        ),
                      );

                      navigateWithLoading(context, const RoleSelectionPage());

                    } catch (e) {
                      debugPrint("Sign out error: $e");
                      setDialogState(() {
                        isSigningOut = false;
                      });
                    }
                  },
                  child: isSigningOut 
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text("Sign Out", style: TextStyle(color: Colors.white)),
                ),
              ],
            );
          }
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;

    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFFEAF4FF), Color(0xFFE8FFF4)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      // TOP BAR 
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: StreamBuilder<User?>(
                                stream: FirebaseAuth.instance.authStateChanges(),
                                builder: (context, authSnapshot) {
                                  final greeting = _getGreetingEnglishForMalaysia();

                                  if (!authSnapshot.hasData || authSnapshot.data == null) {
                                    return Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          greeting, 
                                          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Color(0xFF003366)),
                                        ),
                                        const Text(
                                          "Stay on track with your medications",
                                          style: TextStyle(fontSize: 14, color: Color(0xFF6C757D)),
                                        )
                                      ],
                                    );
                                  }

                                  final user = authSnapshot.data!;

                                  return StreamBuilder<DocumentSnapshot>(
                                    stream: FirebaseFirestore.instance
                                        .collection('users account')
                                        .doc(user.uid)
                                        .snapshots(),
                                    builder: (context, firestoreSnapshot) {
                                      String displayName = '';

                                      if (firestoreSnapshot.hasData && firestoreSnapshot.data != null && firestoreSnapshot.data!.exists) {
                                        final data = firestoreSnapshot.data!.data() as Map<String, dynamic>?;
                                        
                                        displayName = data?['fullName'] ?? ''; 
                                      }

                                      if (displayName.isEmpty) {
                                        displayName = user.email?.split('@').first ?? 'User';
                                      }
                                      
                                      return Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '$greeting, $displayName', 
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 22,
                                              fontWeight: FontWeight.bold,
                                              color: Color(0xFF003366),
                                            ),
                                          ),
                                          const Text(
                                            "Stay on track with your medications",
                                            style: TextStyle(
                                              fontSize: 14,
                                              color: Color(0xFF6C757D),
                                            ),
                                          )
                                        ],
                                      );
                                    },
                                  );
                                },
                              ),
                            ),
                            // Sign Out 
                            GestureDetector(
                              onTap: _showSignOutDialog,
                              child: Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(12),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(alpha: 0.1),
                                      blurRadius: 8,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                                child: const Icon(
                                  Icons.logout_rounded,
                                  color: Color(0xFF0061FF),
                                  size: 24,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      _buildHomeContent(user),
                    ],
                  ),
                ),
              ),
              
              _buildBottomNavBar(),
            ],
          ),
        ),
      ),
    );
  }

  String _getGreetingEnglishForMalaysia() {
    final hour = DateTime.now().toUtc().add(const Duration(hours: 8)).hour;
    if (hour < 5) return 'Good Evening';
    if (hour < 12) return 'Good Morning';
    if (hour < 18) return 'Good Afternoon';
    return 'Good Evening';
  }

  Widget _buildHomeContent(User? user) {
    if (user == null) return const SizedBox();

    final startOfDay = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);

    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('users account')
          .doc(user.uid)
          .collection('medications')
          .snapshots(),
      builder: (context, medSnapshot) {
        
        int totalScheduledToday = 0;
        if (medSnapshot.hasData) {
          for (var doc in medSnapshot.data!.docs) {
            if (_shouldTakeToday(doc.data() as Map<String, dynamic>)) {
              totalScheduledToday++;
            }
          }
        }

        return StreamBuilder<QuerySnapshot>(
          stream: FirebaseFirestore.instance
              .collection('users account')
              .doc(user.uid)
              .collection('history')
              .where('takenTime', isGreaterThanOrEqualTo: Timestamp.fromDate(startOfDay))
              .snapshots(),
          builder: (context, historySnapshot) {
            
            int takenCount = 0;
            final Set<String> processedKeys = {}; 

            if (historySnapshot.hasData) {
              for (var doc in historySnapshot.data!.docs) {
                final data = doc.data() as Map<String, dynamic>;
                final status = data['status'];
                final key = "${data['medicationName']}_${data['scheduledTime']}";
                
                if (!processedKeys.contains(key)) {
                  processedKeys.add(key);
                  if (status == 'Taken') {
                    takenCount++;
                  }
                }
              }
            }
            
            int processedCount = processedKeys.length;

            int pendingCount = totalScheduledToday - processedCount;
            if (pendingCount < 0) pendingCount = 0;

            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ALERT BANNER 
                  if (_dueMedications.isNotEmpty) ...[
                    GestureDetector(
                      onTap: () {
                        _showMultiReminderPopup(context);
                      },
                      child: Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 20),
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFD32F2F), 
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFFD32F2F).withValues(alpha: 0.3),
                              blurRadius: 8,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.notifications_active_rounded, color: Colors.white, size: 28),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _dueMedications.length > 1 
                                      ? "${_dueMedications.length} Medications Due Now!"
                                      : "Time to take your medicine!",
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    _dueMedications.length > 1
                                      ? "Tap to view and take them one by one"
                                      : "Tap to view details",
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.9),
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(Icons.arrow_forward_ios_rounded, color: Colors.white, size: 16),
                          ],
                        ),
                      ),
                    ),
                  ],

                  // Stats Cards
                  Row(
                    children: [
                      Expanded(
                        child: _buildStatCard(
                          'Taken Today',
                          takenCount.toString(), 
                          Icons.check_circle_rounded,
                          const Color(0xFF00C16A),
                        ),
                      ),
                      const SizedBox(width: 15),
                      Expanded(
                        child: _buildStatCard(
                          'Pending Doses',
                          pendingCount.toString(),
                          Icons.access_time_rounded,
                          const Color(0xFFFFB800),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // Today Reminders 
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Today Reminders',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF003366),
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          navigateWithLoading(context, const MedicationSchedulePage());
                        },
                        child: const Text(
                          'View Detail',
                          style: TextStyle(
                            fontSize: 14,
                            color: Color(0xFF0061FF),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 15),

                  _buildTodayReminders(medSnapshot, historySnapshot, processedKeys),
                  const SizedBox(height: 20),

                  const Text(
                    'Quick Actions',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF003366),
                    ),
                  ),
                  const SizedBox(height: 15),
                  Row(
                    children: [
                      Expanded(
                        child: _buildQuickActionCard(
                          'Add Medication',
                          Icons.add_circle_outline_rounded,
                          const Color(0xFF0061FF),
                          () {
                            navigateWithLoading(context, const AddMedicationPage());
                          },
                        ),
                      ),
                      const SizedBox(width: 15),
                      Expanded(
                        child: _buildQuickActionCard(
                          'Generate Report',
                          Icons.assessment_rounded,
                          const Color(0xFF00C16A),
                          () {
                            navigateWithLoading(context, const GenerateReportPage());
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 30),
                ],
              ),
            );
          }
        );
      }
    );
  }

  void _showMultiReminderPopup(BuildContext context) {
    if (_dueMedications.isEmpty) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        int currentIndex = 0;

        return StatefulBuilder(
          builder: (context, setDialogState) {
            if (_dueMedications.isEmpty) {
              Navigator.of(context).pop();
              return const SizedBox();
            }

            if (currentIndex >= _dueMedications.length) {
              currentIndex = 0;
            }

            final currentMed = _dueMedications[currentIndex];
            final totalDue = _dueMedications.length;

            return Dialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              backgroundColor: Colors.white,
              insetPadding: const EdgeInsets.symmetric(horizontal: 65),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min, 
                  children: [
                    // Header
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: const BoxDecoration(
                            color: Color(0xFFFF3B30),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.notifications_active, color: Colors.white, size: 20),
                        ),
                        GestureDetector(
                          onTap: () => Navigator.of(context).pop(),
                          child: const Icon(Icons.close, color: Colors.grey),
                        ),
                      ],
                    ),
                    const SizedBox(height: 15),
                    
                    Text(
                      totalDue > 1 
                        ? "Time to Take Your Medicine ($totalDue Due)"
                        : "Time to Take Your Medicine",
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: Color(0xFF003366)),
                    ),
                    const SizedBox(height: 20),

                    // Content Area
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        // Left Arrow
                        if (totalDue > 1)
                          IconButton(
                            onPressed: currentIndex > 0 
                              ? () => setDialogState(() => currentIndex--) 
                              : null, 
                            icon: Icon(
                              Icons.arrow_back_ios_rounded, 
                              size: 20, 
                              color: currentIndex > 0 ? const Color(0xFF0061FF) : Colors.grey.shade300
                            ),
                          )
                        else 
                          const SizedBox(width: 40),

                        // Medication Info
                        Expanded(
                          child: Column(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0061FF).withValues(alpha: 0.1),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(Icons.medication_rounded, color: Color(0xFF0061FF), size: 32),
                              ),
                              const SizedBox(height: 15), 
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center, 
                                children: [
                                  Text(
                                    currentMed['medicationName'] ?? 'Med',
                                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Color(0xFF003366)),
                                  ),
          
                                  const SizedBox(width: 12), 

                                  Text(
                                    currentMed['dosage'] ?? '',
                                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: Color(0xFF003366)),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8), 
                              Text(
                                "Scheduled: ${currentMed['reminderTime']}",
                                style: const TextStyle(fontSize: 14, color: Color(0xFF6C757D)),
                              ),
                            ],
                          ),
                        ),

                        // Right Arrow
                        if (totalDue > 1)
                          IconButton(
                            onPressed: currentIndex < totalDue - 1 
                              ? () => setDialogState(() => currentIndex++) 
                              : null, 
                            icon: Icon(
                              Icons.arrow_forward_ios_rounded, 
                              size: 20, 
                              color: currentIndex < totalDue - 1 ? const Color(0xFF0061FF) : Colors.grey.shade300
                            ),
                          )
                        else 
                          const SizedBox(width: 40), 
                      ],
                    ),

                    const SizedBox(height: 25),

                    // Actions
                    SizedBox(
                      width: double.infinity, 
                      height: 50,
                      child: ElevatedButton(
                        onPressed: () {
                          Navigator.of(context).pop();
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0061FF),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            SizedBox(width: 8),
                            Text("Take Now", style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white)),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    
                    // Row for Remind Later & Already Taken
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 45, 
                            child: OutlinedButton(
                              onPressed: () {
                                Navigator.of(context).pop();
                                // Remind Later = Snooze 10 mins
                                _snoozeMedication(currentMed);
                              },
                              style: OutlinedButton.styleFrom(
                                side: const BorderSide(color: Color(0xFFFF9500)), 
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                padding: EdgeInsets.zero, 
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(Icons.access_time_rounded, color: Color(0xFFFF9500), size: 18),
                                  const SizedBox(width: 6),
                                  const Flexible(
                                    child: Text(
                                      "Remind Later",
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: Color(0xFFB36200), 
                                        fontWeight: FontWeight.w600,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: SizedBox(
                            height: 45, 
                            child: OutlinedButton(
                              onPressed: () async {
                                // Already Taken 
                                await _markAsTakenSingle(currentMed);
                                if (_dueMedications.isEmpty) {
                                  if (context.mounted) Navigator.of(context).pop();
                                } else {
                                  setDialogState(() {});
                                }
                              },
                              style: OutlinedButton.styleFrom(
                                side: const BorderSide(color: Color(0xFF00C16A)), 
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                padding: EdgeInsets.zero,
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(Icons.check_circle_outline_rounded, color: Color(0xFF00C16A), size: 18),
                                  const SizedBox(width: 6),
                                  const Flexible(
                                    child: Text(
                                      "Already Taken",
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: Color(0xFF008F4D), 
                                        fontWeight: FontWeight.w600,
                                        fontSize: 12,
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
                    const SizedBox(height: 12),
                    
                    // Skip This Time
                    GestureDetector(
                      onTap: () async {
                        await _markAsSkipped(currentMed);
                        if (_dueMedications.isEmpty) {
                          if (context.mounted) Navigator.of(context).pop();
                        } else {
                          setDialogState(() {});
                        }
                      },
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.grey.shade300),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Center(
                          child: Text(
                            "Skip This Time",
                            style: TextStyle(
                              color: Color(0xFF003366),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }
        );
      },
    );
  }

  Widget _buildStatCard(String title, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color, size: 24),
          ),
          const SizedBox(height: 12),
          Text(
            value,
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            title,
            style: const TextStyle(
              fontSize: 13,
              color: Color(0xFF6C757D),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickActionCard(
    String title,
    IconData icon,
    Color color,
    VoidCallback onTap,
  ) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.08),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: color, size: 28),
            ),
            const SizedBox(height: 10),
            Text(
              title,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: Color(0xFF003366),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTodayReminders(
    AsyncSnapshot<QuerySnapshot> medSnapshot,
    AsyncSnapshot<QuerySnapshot> historySnapshot,
    Set<String> processedKeys,
  ) {
    // No medications added yet
    if (!medSnapshot.hasData || medSnapshot.data!.docs.isEmpty) {
    return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
        child: Column(
        children: [
            Icon(Icons.medication_liquid_rounded, size: 48, color: Colors.grey.shade400),
            const SizedBox(height: 12),
            const Text(
              "No medication schedule added yet",
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: Color(0xFF003366),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              "Go to Add Medication to create one",
              style: TextStyle(
                fontSize: 14,
                color: Color(0xFF6C757D),
              ),
            ),
          ],
        ),
      );
    }

    // Get today medications
    final now = DateTime.now();
    final currentTimeStr = "${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}";

    List<Map<String, dynamic>> todayMedications = [];
    List<Map<String, dynamic>> upcomingMedications = [];

    for (var doc in medSnapshot.data!.docs) {
      final data = doc.data() as Map<String, dynamic>;
      
      if (!_shouldTakeToday(data)) continue;

      final reminderTime = data['reminderTime'] as String;
      final medName = data['medicationName'] as String;
      final uniqueKey = "${medName}_$reminderTime";

      if (processedKeys.contains(uniqueKey)) continue;

      final medData = {
        'id': doc.id,
        ...data,
      };

      if (reminderTime.compareTo(currentTimeStr) <= 0) {
        todayMedications.add(medData);
      } else {
        upcomingMedications.add(medData);
      }
    }

    // Sort by reminder time
    todayMedications.sort((a, b) => (a['reminderTime'] as String).compareTo(b['reminderTime'] as String));
    upcomingMedications.sort((a, b) => (a['reminderTime'] as String).compareTo(b['reminderTime'] as String));

    final allTodayMedications = [...todayMedications, ...upcomingMedications];

    // All medications completed
    if (allTodayMedications.isEmpty) {
      bool hasScheduledToday = false;
      for (var doc in medSnapshot.data!.docs) {
        if (_shouldTakeToday(doc.data() as Map<String, dynamic>)) {
          hasScheduledToday = true;
          break;
        }
      }

      if (hasScheduledToday) {
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.08),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
            child: Column(
              children: [
              Icon(Icons.check_circle_rounded, size: 48, color: const Color(0xFF00C16A)),
              const SizedBox(height: 12),
              const Text(
                "All medication schedules for today are completed",
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF003366),
                  ),
                ),
            ],
          ),
        );
      } else {
        // No medications scheduled for today
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.08),
                blurRadius: 10,
                offset: const Offset(0, 4),
                ),
              ],
            ),
          child: Column(
            children: [
              Icon(Icons.calendar_today_rounded, size: 48, color: Colors.grey.shade400),
              const SizedBox(height: 12),
              const Text(
                "No medication schedule added yet",
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF003366),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                "Go to Add Medication to create one",
                style: TextStyle(
                  fontSize: 14,
                  color: Color(0xFF6C757D),
                ),
          ),
        ],
      ),
    );
      }
    }

    // Show today medication schedule
    String? nextMedicationKey;
    if (todayMedications.isNotEmpty) {
      nextMedicationKey = "${todayMedications[0]['medicationName']}_${todayMedications[0]['reminderTime']}";
    } else if (upcomingMedications.isNotEmpty) {
      nextMedicationKey = "${upcomingMedications[0]['medicationName']}_${upcomingMedications[0]['reminderTime']}";
    }

    return Column(
      children: allTodayMedications.asMap().entries.map((entry) {
        final index = entry.key;
        final medication = entry.value;
        final medicationKey = "${medication['medicationName']}_${medication['reminderTime']}";
        final isNext = medicationKey == nextMedicationKey;

    return Container(
          margin: EdgeInsets.only(bottom: index < allTodayMedications.length - 1 ? 12 : 0),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.08),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: isNext ? const Color(0xFF0061FF).withValues(alpha: 0.1): Colors.grey.shade100, 
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.medication_rounded,
                  color: isNext ? const Color(0xFF0061FF) : Colors.grey.shade600, 
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            medication['medicationName'] ?? '', style: TextStyle(
                              fontSize: 16,
                              fontWeight: isNext ? FontWeight.bold : FontWeight.w600,
                              color: isNext ? const Color(0xFF0061FF) : const Color(0xFF003366),
                            ),
                          ),
                        ),
                        if (isNext)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0061FF).withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text(
                            'Next',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF0061FF),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      medication['reminderTime'] ?? '',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: isNext ? FontWeight.w600 : FontWeight.normal,
                        color: isNext ? const Color(0xFF0061FF) : const Color(0xFF6C757D),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${medication['dosage'] ?? ''} • ${_getFrequencyText(medication['frequency'] ?? '', medication['customRepeatDays'])}', style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF6C757D),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  String _getFrequencyText(String frequency, dynamic customRepeatDays) {
    switch (frequency) {
      case 'Daily':
        return 'Daily';
      case 'Every 2 days':
        return 'Every 2 days';
      case 'Custom':
        return 'Every $customRepeatDays days';
      default:
        return frequency;
    }
  }

  Widget _buildBottomNavBar() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 10,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: BottomNavigationBar(
        currentIndex: _selectedIndex,
        onTap: (index) {
          if (index == 0) return;
          if (index == 1) {
            navigateWithLoading(context, const MedicationSchedulePage());
          } else if (index == 2) {
            navigateWithLoading(context, const HistoryPage());
          } else if (index == 3) {
            navigateWithLoading(context, const ProfilePage());
          }
        },
        type: BottomNavigationBarType.fixed,
        selectedItemColor: const Color(0xFF0061FF),
        unselectedItemColor: const Color(0xFF6C757D),
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.home_rounded),
            label: 'Home',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.calendar_today_rounded),
            label: 'Schedule',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.history_rounded),
            label: 'History',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.person_rounded),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}