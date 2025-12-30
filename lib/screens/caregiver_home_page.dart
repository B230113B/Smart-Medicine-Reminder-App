import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import '../utils/navigation_helper.dart';
import 'caregiver_profile_page.dart';
import 'role_selection_page.dart';

class CaregiverHomePage extends StatefulWidget {
  final String? autoConnectCode; 

  const CaregiverHomePage({super.key, this.autoConnectCode});

  @override
  State<CaregiverHomePage> createState() => _CaregiverHomePageState();
}

class _CaregiverHomePageState extends State<CaregiverHomePage> {
  final TextEditingController _codeController = TextEditingController();
  bool _isLoading = false; 
  bool _isHistoryLoading = false; 

  String? _connectedUserUid;
  String? _connectedUserName;
  
  String _selectedRange = 'Last 7 Days';
  DateTime? _customStartDate;
  DateTime? _customEndDate;
  List<Map<String, dynamic>> _historyRecords = [];
  int _takenCount = 0;
  int _skippedCount = 0;
  int _missedCount = 0;

  bool _isFilterExpanded = true; 

  final List<String> _rangeOptions = [
    'Last 7 Days',
    'Last 30 Days',
    'Last 90 Days',
    'Custom Range',
  ];

  @override
  void initState() {
    super.initState();
    if (widget.autoConnectCode != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _codeController.text = widget.autoConnectCode!;
        _verifyAndConnect(); 
      });
    }
  }

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  String _getGreetingEnglishForMalaysia() {
    final hour = DateTime.now().toUtc().add(const Duration(hours: 8)).hour;
    if (hour < 5) { return 'Good Evening'; }
    if (hour < 12) { return 'Good Morning'; }
    if (hour < 18) { return 'Good Afternoon'; }
    return 'Good Evening';
  }

  void _showSignOutDialog(BuildContext context) {
    bool isSigningOut = false;
    
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text("Sign Out", style: TextStyle(color: Color(0xFF003366), fontWeight: FontWeight.bold)),
          content: const Text("Are you sure you want to sign out?"),
          actions: [
            TextButton(
              onPressed: isSigningOut ? null : () => Navigator.of(dialogContext).pop(),
              child: Text("Cancel", style: TextStyle(color: isSigningOut ? Colors.grey.shade300 : Colors.grey)),
            ),
            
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
                
                try {
                  await FirebaseAuth.instance.signOut();
                  
                  await Future.delayed(const Duration(milliseconds: 1800));
                  
                  if (!context.mounted) {
                    return;
                  }
                  
                  Navigator.of(dialogContext).pop();
                  
                  if (!mounted) {
                    return;
                  }
                  
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text("Signed out successfully"),
                      duration: Duration(seconds: 3),
                    ),
                  );
                  
                  navigateWithLoading(context, const RoleSelectionPage());

                } catch (e) {
                  debugPrint("Sign out error: $e");
                  setDialogState(() => isSigningOut = false);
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
        ),
      ),
    );
  }

  Future<void> _verifyAndConnect() async {
    final code = _codeController.text.trim().toUpperCase();
    if (code.length != 6) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Please enter a valid 6-digit code")));
      return;
    }

    setState(() => _isLoading = true);
    final caregiverUser = FirebaseAuth.instance.currentUser;

    try {
      final querySnapshot = await FirebaseFirestore.instance
          .collection('users account')
          .where('caregiverAccessCode', isEqualTo: code)
          .limit(1)
          .get();

      if (querySnapshot.docs.isEmpty) {
        throw Exception("Invalid Access Code. User not found.");
      }

      final targetUserDoc = querySnapshot.docs.first;
      final targetUserId = targetUserDoc.id;
      final targetUserData = targetUserDoc.data();
      final targetUserName = targetUserData['fullName'] ?? targetUserData['username'] ?? 'User';

      String caregiverName = 'Caregiver';
      if (caregiverUser != null) {
        final cgDoc = await FirebaseFirestore.instance.collection('caregivers account').doc(caregiverUser.uid).get();
        if (cgDoc.exists) {
          caregiverName = cgDoc.data()?['fullName'] ?? caregiverUser.displayName ?? 'Caregiver';
        }
      }

      final requestRef = FirebaseFirestore.instance
          .collection('users account')
          .doc(targetUserId)
          .collection('caregiverRequests')
          .doc(caregiverUser!.uid);

      final requestDoc = await requestRef.get();

      if (!requestDoc.exists) {
        await requestRef.set({
          'caregiverUid': caregiverUser.uid,
          'caregiverName': caregiverName,
          'caregiverEmail': caregiverUser.email,
          'status': 'pending',
          'requestTime': FieldValue.serverTimestamp(),
        });
        
        if (mounted) {
          _showStatusDialog("Request Sent", "Waiting for $targetUserName to approve your access.");
        }
      } else {
        final status = requestDoc.data()?['status'];
        if (status == 'pending') {
          if (mounted) {
            _showStatusDialog("Pending Approval", "Please remind $targetUserName to approve your request.");
          }
        } else if (status == 'approved') {
          setState(() {
            _connectedUserUid = targetUserId;
            _connectedUserName = targetUserName;
            _codeController.clear();
          });
          _loadConnectedUserHistory();
        } else {
           if (mounted) {
             _showStatusDialog("Access Denied", "Your request was rejected.");
           }
        }
      }

    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Error: ${e.toString()}")));
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _showStatusDialog(String title, String content) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(title, style: const TextStyle(color: Color(0xFF003366), fontWeight: FontWeight.bold)),
        content: Text(content),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text("OK"))],
      ),
    );
  }

  void _disconnect() {
    setState(() {
      _connectedUserUid = null;
      _connectedUserName = null;
      _historyRecords = []; 
    });
  }

  Future<void> _loadConnectedUserHistory() async {
    if (_connectedUserUid == null) {
      return;
    }
    
    setState(() => _isHistoryLoading = true);
    
    try {
      final now = DateTime.now();
      final todayMidnight = DateTime(now.year, now.month, now.day);
      
      DateTime startDate;
      DateTime endDate = DateTime(now.year, now.month, now.day, 23, 59, 59);

      switch (_selectedRange) {
        case 'Last 7 Days':
          startDate = todayMidnight.subtract(const Duration(days: 7));
          break;
        case 'Last 30 Days':
          startDate = todayMidnight.subtract(const Duration(days: 30));
          break;
        case 'Last 90 Days':
          startDate = todayMidnight.subtract(const Duration(days: 90));
          break;
        case 'Custom Range':
          if (_customStartDate == null || _customEndDate == null) {
            setState(() {
              _historyRecords = [];
              _takenCount = 0; _skippedCount = 0; _missedCount = 0;
              _isHistoryLoading = false;
            });
            return;
          }
          startDate = DateTime(_customStartDate!.year, _customStartDate!.month, _customStartDate!.day);
          endDate = DateTime(_customEndDate!.year, _customEndDate!.month, _customEndDate!.day, 23, 59, 59);
          break;
        default:
          startDate = todayMidnight.subtract(const Duration(days: 7));
      }

      final historySnapshot = await FirebaseFirestore.instance
          .collection('users account')
          .doc(_connectedUserUid) 
          .collection('history')
          .where('takenTime', isGreaterThanOrEqualTo: Timestamp.fromDate(startDate))
          .where('takenTime', isLessThanOrEqualTo: Timestamp.fromDate(endDate))
          .orderBy('takenTime', descending: true)
          .get();

      final List<Map<String, dynamic>> records = [];
      int taken = 0, skipped = 0, missed = 0;

      for (var doc in historySnapshot.docs) {
        final data = doc.data();
        records.add({'id': doc.id, ...data});

        final status = data['status'] as String?;
        if (status == 'Taken') {
          taken++;
        } else if (status == 'Skipped') {
          skipped++;
        } else if (status == 'Missed') {
          missed++;
        }
      }

      if (mounted) {
        setState(() {
          _historyRecords = records;
          _takenCount = taken;
          _skippedCount = skipped;
          _missedCount = missed;
          _isHistoryLoading = false;
        });
      }
    } catch (e) {
      debugPrint("Error loading history: $e");
      if (mounted) {
        setState(() => _isHistoryLoading = false);
      }
    }
  }

  Future<void> _selectCustomDate(bool isStart) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: isStart 
          ? (_customStartDate ?? DateTime.now().subtract(const Duration(days: 7)))
          : (_customEndDate ?? DateTime.now()),
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: Color(0xFF0061FF),
              onPrimary: Colors.white,
              surface: Colors.white,
              onSurface: Colors.black,
            ),
          ),
          child: child!,
        );
      },
    );
    
    if (picked != null) {
      setState(() {
        if (isStart) {
          _customStartDate = picked;
          if (_customEndDate != null && _customEndDate!.isBefore(picked)) {
            _customEndDate = null;
          }
        } else {
          _customEndDate = picked;
          if (_customStartDate != null && _customStartDate!.isAfter(picked)) {
            _customStartDate = null;
          }
        }
      });
      
      if (_customStartDate != null && _customEndDate != null) {
        _loadConnectedUserHistory();
      }
    }
  }

  // UI
  @override
  Widget build(BuildContext context) {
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
              // Top Bar 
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
                                  '$greeting, ', 
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Color(0xFF003366)),
                                ),
                                const Text(
                                  "Manage your patient's health",
                                  style: TextStyle(fontSize: 14, color: Color(0xFF6C757D)),
                                )
                              ],
                            );
                          }

                          final user = authSnapshot.data!;
                          
                          return StreamBuilder<DocumentSnapshot>(
                            stream: FirebaseFirestore.instance
                                .collection('caregivers account')
                                .doc(user.uid)
                                .snapshots(),
                            builder: (context, snapshot) {
                              String displayName = '';
                              if (snapshot.hasData && snapshot.data != null && snapshot.data!.exists) {
                                final data = snapshot.data!.data() as Map<String, dynamic>?;
                                displayName = data?['fullName'] ?? '';
                              }
                              if (displayName.isEmpty) {
                                displayName = user.displayName ?? user.email?.split('@').first ?? 'Caregiver';
                              }

                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '$greeting, $displayName',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Color(0xFF003366)),
                                  ),
                                  const Text(
                                    "Manage your patient's health",
                                    style: TextStyle(fontSize: 14, color: Color(0xFF6C757D)),
                                  )
                                ],
                              );
                            },
                          );
                        },
                      ),
                    ),
                    GestureDetector(
                      onTap: () => _showSignOutDialog(context),
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.1), blurRadius: 8, offset: const Offset(0, 2))],
                        ),
                        child: const Icon(Icons.logout_rounded, color: Color(0xFF0061FF), size: 24),
                      ),
                    ),
                  ],
                ),
              ),

              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  child: _connectedUserUid == null 
                      ? _buildInputCard() 
                      : _buildConnectedStatusBar(),
                ),
              ),
              
              const SizedBox(height: 15),

              Expanded(
                child: _connectedUserUid == null
                    ? _buildEmptyStatePlaceholder()
                    : _buildHistoryContent(),
              ),

              _buildBottomNavBar(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInputCard() {
    return Container(
      key: const ValueKey('input'),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 10, offset: const Offset(0, 4))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text("Enter Access Code", style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF003366))),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _codeController,
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(
                    hintText: "6-Digit Code",
                    filled: true,
                    fillColor: Colors.grey.shade50,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              ElevatedButton(
                onPressed: _isLoading ? null : _verifyAndConnect,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0061FF),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                ),
                child: _isLoading 
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                  : const Icon(Icons.arrow_forward_rounded, color: Colors.white),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildConnectedStatusBar() {
    return Container(
      key: const ValueKey('status'),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF0061FF), 
        borderRadius: BorderRadius.circular(12),
        boxShadow: [BoxShadow(color: const Color(0xFF0061FF).withValues(alpha: 0.3), blurRadius: 8, offset: const Offset(0, 4))],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              const Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
              const SizedBox(width: 8),
              Text(
                "Viewing: $_connectedUserName",
                style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white, fontSize: 16),
              ),
            ],
          ),
          InkWell(
            onTap: _disconnect,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(20)),
              child: const Text("Change", style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyStatePlaceholder() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.connect_without_contact_rounded, size: 80, color: const Color(0xFF0061FF).withValues(alpha: 0.2)),
          const SizedBox(height: 20),
          const Text("Connect to a Patient", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFF003366))),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 40),
            child: Text(
              "Get the code from the patient's Profile Page to view their medication history.",
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.shade600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHistoryContent() {
    Map<String, List<Map<String, dynamic>>> groupedRecords = {};
    for (var record in _historyRecords) {
      final timestamp = record['takenTime'] as Timestamp?;
      if (timestamp == null) { continue; }
      final dateHeader = _getDateHeader(timestamp.toDate());
      if (!groupedRecords.containsKey(dateHeader)) { groupedRecords[dateHeader] = []; }
      groupedRecords[dateHeader]!.add(record);
    }

    return Column(
      children: [
        // Filter Section 
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 10, offset: const Offset(0, 4))],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header 
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Filter by Date', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF003366))),
                    
                    GestureDetector(
                      onTap: () {
                        setState(() {
                          _isFilterExpanded = !_isFilterExpanded;
                        });
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Text(
                          _isFilterExpanded ? "Hide" : "Show",
                          style: const TextStyle(
                            color: Color(0xFF0061FF),
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                
                if (_isFilterExpanded) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _selectedRange,
                    decoration: InputDecoration(
                      filled: true, 
                      fillColor: Colors.grey.shade50,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)),
                      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFF0061FF))),
                    ),
                    icon: const Icon(Icons.keyboard_arrow_down, color: Color(0xFF0061FF)),
                    dropdownColor: Colors.white,
                    items: _rangeOptions.map((String option) => DropdownMenuItem(value: option, child: Text(option))).toList(),
                    onChanged: (String? newValue) {
                      if (newValue != null) {
                        setState(() {
                          _selectedRange = newValue;
                          if (newValue != 'Custom Range') { _customStartDate = null; _customEndDate = null; }
                        });
                        _loadConnectedUserHistory();
                      }
                    },
                  ),
                  if (_selectedRange == 'Custom Range') ...[
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(child: _buildCustomDateBtn(true)),
                        const SizedBox(width: 12),
                        Expanded(child: _buildCustomDateBtn(false)),
                      ],
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),

        const SizedBox(height: 17),

        Divider(
          height: 1, 
          thickness: 1, 
          color: Colors.black.withValues(alpha: 0.17), 
          indent: 20,      
          endIndent: 20,   
        ),

        const SizedBox(height: 17),

        // Summary + List
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(child: _buildSummaryCard('Taken', _takenCount, const Color(0xFF00C16A), Icons.check_circle_outline)),
                    const SizedBox(width: 12),
                    Expanded(child: _buildSummaryCard('Skipped', _skippedCount, const Color(0xFFFFB800), Icons.remove_circle_outline)),
                    const SizedBox(width: 12),
                    Expanded(child: _buildSummaryCard('Missed', _missedCount, const Color(0xFFFF6B6B), Icons.highlight_off_rounded)),
                  ],
                ),

                const SizedBox(height: 12),

                if (_isHistoryLoading)
                   const Center(child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator()))
                else if (_historyRecords.isEmpty)
                   Center(child: Padding(padding: const EdgeInsets.only(top: 40), child: Column(children: [Icon(Icons.history_toggle_off_rounded, size: 60, color: Colors.grey.shade300), const SizedBox(height: 10), Text('No records found', style: TextStyle(color: Colors.grey.shade500)) ])))
                else
                   Column(
                     children: groupedRecords.entries.map((entry) {
                       return Column(
                         crossAxisAlignment: CrossAxisAlignment.start,
                         children: [
                           Padding(
                             padding: const EdgeInsets.symmetric(vertical: 12),
                             child: Text(entry.key, style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.grey.shade600)),
                           ),
                           ...entry.value.map((record) => _buildHistoryCard(record)),
                         ],
                       );
                     }).toList(),
                   ),
                const SizedBox(height: 30),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCustomDateBtn(bool isStart) {
    final date = isStart ? _customStartDate : _customEndDate;
    final label = isStart ? 'Start Date' : 'End Date';
    return GestureDetector(
      onTap: () => _selectCustomDate(isStart),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(color: Colors.grey.shade50, borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.grey.shade300)),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(date == null ? label : DateFormat('MM/dd').format(date), style: TextStyle(color: date == null ? Colors.grey : Colors.black, fontSize: 13, fontWeight: FontWeight.w500)),
            const Icon(Icons.calendar_today_rounded, color: Color(0xFF0061FF), size: 16),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryCard(String label, int count, Color color, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 10, offset: const Offset(0, 4))]),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.1), shape: BoxShape.circle),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(height: 8),
          Text(count.toString(), style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: color)),
          const SizedBox(height: 2),
          Text(label, style: TextStyle(fontSize: 12, color: Colors.grey.shade600, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }

  Widget _buildHistoryCard(Map<String, dynamic> record) {
    final status = record['status'] as String?;
    Color statusColor;
    IconData statusIcon;
    if (status == 'Taken') { statusColor = const Color(0xFF00C16A); statusIcon = Icons.check_circle_rounded; }
    else if (status == 'Skipped') { statusColor = const Color(0xFFFFB800); statusIcon = Icons.remove_circle_rounded; }
    else { statusColor = const Color(0xFFFF6B6B); statusIcon = Icons.cancel_rounded; }

    final takenTime = record['takenTime'] as Timestamp?;
    final method = record['method'] as String?;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 8, offset: const Offset(0, 2))]),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: statusColor.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
            child: Icon(statusIcon, color: statusColor, size: 24),
          ),
          const SizedBox(width: 15),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(record['medicationName'] ?? 'Unknown', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF003366))),
                const SizedBox(height: 4),
                Row(
                  children: [
                    if (takenTime != null) Text(DateFormat('h:mm a').format(takenTime.toDate()), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.grey.shade700)),
                    if (takenTime != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Text("•", style: TextStyle(color: Colors.grey.shade400))),
                    Text(record['dosage'] ?? '', style: TextStyle(fontSize: 13, color: Colors.grey.shade600)),
                  ],
                ),
                if (method != null) ...[
                  const SizedBox(height: 4),
                  Text(method, style: TextStyle(fontSize: 11, color: Colors.grey.shade400, fontStyle: FontStyle.italic)),
                ],
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(border: Border.all(color: statusColor.withValues(alpha: 0.3)), borderRadius: BorderRadius.circular(20)),
            child: Text(status ?? 'Unknown', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: statusColor)),
          ),
        ],
      ),
    );
  }

  String _getDateHeader(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final recordDate = DateTime(date.year, date.month, date.day);

    if (recordDate == today) { return "Today, ${DateFormat('MMM d').format(date)}"; }
    else if (recordDate == yesterday) { return "Yesterday, ${DateFormat('MMM d').format(date)}"; }
    else { return DateFormat('EEEE, MMM d').format(date); }
  }

  Widget _buildBottomNavBar() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.1), blurRadius: 10, offset: const Offset(0, -2))],
      ),
      child: BottomNavigationBar(
        currentIndex: 0,
        onTap: (index) {
          if (index == 0) { return; }
          if (index == 1) { navigateWithLoading(context, const CaregiverProfilePage()); }
        },
        type: BottomNavigationBarType.fixed,
        selectedItemColor: const Color(0xFF0061FF),
        unselectedItemColor: const Color(0xFF6C757D),
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.home_rounded), label: 'Home'),
          BottomNavigationBarItem(icon: Icon(Icons.person_rounded), label: 'Profile'),
        ],
      ),
    );
  }
}