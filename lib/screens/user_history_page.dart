import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart'; 
import '../utils/navigation_helper.dart';
import 'user_home_page.dart';
import 'user_profile_page.dart';
import 'medication_schedule_page.dart';
import 'role_selection_page.dart';

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  String _selectedRange = 'Last 7 Days';
  DateTime? _customStartDate;
  DateTime? _customEndDate;
  List<Map<String, dynamic>> _historyRecords = [];
  bool _isLoading = false;
  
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
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    setState(() => _isLoading = true);
    
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        setState(() => _isLoading = false);
        return;
      }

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
              _takenCount = 0;
              _skippedCount = 0;
              _missedCount = 0;
              _isLoading = false;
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
          .doc(user.uid)
          .collection('history')
          .where('takenTime', isGreaterThanOrEqualTo: Timestamp.fromDate(startDate))
          .where('takenTime', isLessThanOrEqualTo: Timestamp.fromDate(endDate))
          .orderBy('takenTime', descending: true)
          .get();

      final List<Map<String, dynamic>> records = [];
      int taken = 0, skipped = 0, missed = 0;

      for (var doc in historySnapshot.docs) {
        final data = doc.data();
        records.add({
          'id': doc.id,
          ...data,
        });

        final status = data['status'] as String?;
        if (status == 'Taken') {
          taken++;
        } else if (status == 'Skipped') {
          skipped++;
        } else if (status == 'Missed') {
          missed++;
        }
      }

      setState(() {
        _historyRecords = records;
        _takenCount = taken;
        _skippedCount = skipped;
        _missedCount = missed;
        _isLoading = false;
      });
    } catch (e) {
      setState(() => _isLoading = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error loading history: $e')),
        );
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
        _loadHistory();
      }
    }
  }

  // Sign Out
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
                  
                  if (!context.mounted) return;
                  
                  Navigator.of(dialogContext).pop();
                  
                  if (!mounted) return;
                  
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

  String _getDateHeader(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final recordDate = DateTime(date.year, date.month, date.day);

    if (recordDate == today) {
      return "Today, ${DateFormat('MMM d').format(date)}";
    } else if (recordDate == yesterday) {
      return "Yesterday, ${DateFormat('MMM d').format(date)}";
    } else {
      return DateFormat('EEEE, MMM d').format(date); 
    }
  }

  String _formatTime(Timestamp timestamp) {
    final date = timestamp.toDate();
    return DateFormat('h:mm a').format(date); 
  }

  Color _getStatusColor(String? status) {
    switch (status) {
      case 'Taken': return const Color(0xFF00C16A);
      case 'Skipped': return const Color(0xFFFFB800);
      case 'Missed': return const Color(0xFFFF6B6B);
      default: return Colors.grey;
    }
  }

  IconData _getStatusIcon(String? status) {
    switch (status) {
      case 'Taken': return Icons.check_circle_rounded;
      case 'Skipped': return Icons.remove_circle_rounded;
      case 'Missed': return Icons.cancel_rounded;
      default: return Icons.help_outline_rounded;
    }
  }

  Map<String, List<Map<String, dynamic>>> _groupRecordsByDate() {
    Map<String, List<Map<String, dynamic>>> grouped = {};
    for (var record in _historyRecords) {
      final timestamp = record['takenTime'] as Timestamp?;
      if (timestamp == null) continue;
      
      final dateHeader = _getDateHeader(timestamp.toDate());
      if (!grouped.containsKey(dateHeader)) {
        grouped[dateHeader] = [];
      }
      grouped[dateHeader]!.add(record);
    }
    return grouped;
  }

  @override
  Widget build(BuildContext context) {
    final groupedRecords = _groupRecordsByDate();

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
                    const Text(
                      'Medication History',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF003366),
                      ),
                    ),
                    GestureDetector(
                      onTap: () => _showSignOutDialog(context),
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

              const SizedBox(height: 2),

              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Container(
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
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Filter by Date',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF003366),
                            ),
                          ),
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
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(color: Colors.grey.shade300),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(color: Colors.grey.shade300),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(color: Color(0xFF0061FF)),
                            ),
                          ),
                          items: _rangeOptions.map((String option) {
                            return DropdownMenuItem<String>(
                              value: option,
                              child: Text(option),
                            );
                          }).toList(),
                          onChanged: (String? newValue) {
                            if (newValue != null) {
                              setState(() {
                                _selectedRange = newValue;
                                if (newValue != 'Custom Range') {
                                  _customStartDate = null;
                                  _customEndDate = null;
                                }
                              });
                              _loadHistory();
                            }
                          },
                          icon: const Icon(Icons.keyboard_arrow_down, color: Color(0xFF0061FF)),
                          dropdownColor: Colors.white,
                        ),
                        
                        // Custom Date Picker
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

              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Summary Stats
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

                      // History List 
                      _isLoading
                          ? const Center(child: Padding(
                              padding: EdgeInsets.all(40.0),
                              child: CircularProgressIndicator(),
                            ))
                          : _historyRecords.isEmpty
                              ? Center(
                                  child: Padding(
                                    padding: const EdgeInsets.only(top: 40),
                                    child: Column(
                                      children: [
                                        Icon(Icons.history_toggle_off_rounded, size: 60, color: Colors.grey.shade300),
                                        const SizedBox(height: 10),
                                        Text(
                                          'No records found',
                                          style: TextStyle(color: Colors.grey.shade500),
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                              : Column(
                                  children: groupedRecords.entries.map((entry) {
                                    return Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Padding(
                                          padding: const EdgeInsets.symmetric(vertical: 12),
                                          child: Text(
                                            entry.key, 
                                            style: TextStyle(
                                              fontSize: 14, 
                                              fontWeight: FontWeight.bold, 
                                              color: Colors.grey.shade600,
                                              letterSpacing: 0.5,
                                            ),
                                          ),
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

              // Bottom Navigation
              Container(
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
                  currentIndex: 2,
                  onTap: (index) {
                    if (index == 0) {
                      navigateWithLoading(context, const UserHomePage());
                    } else if (index == 1) {
                      navigateWithLoading(context, const MedicationSchedulePage());
                    } else if (index == 2) {
                      return; 
                    } else if (index == 3) {
                      navigateWithLoading(context, const ProfilePage());
                    }
                  },
                  type: BottomNavigationBarType.fixed,
                  selectedItemColor: const Color(0xFF0061FF),
                  unselectedItemColor: const Color(0xFF6C757D),
                  items: const [
                    BottomNavigationBarItem(icon: Icon(Icons.home_rounded), label: 'Home'),
                    BottomNavigationBarItem(icon: Icon(Icons.calendar_today_rounded), label: 'Schedule'),
                    BottomNavigationBarItem(icon: Icon(Icons.history_rounded), label: 'History'),
                    BottomNavigationBarItem(icon: Icon(Icons.person_rounded), label: 'Profile'),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCustomDateBtn(bool isStart) {
    final date = isStart ? _customStartDate : _customEndDate;
    final label = isStart ? 'Start Date' : 'End Date';
    
    return GestureDetector(
      onTap: () => _selectCustomDate(isStart),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.grey.shade50,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.grey.shade300),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              date == null ? label : DateFormat('MM/dd').format(date),
              style: TextStyle(
                color: date == null ? Colors.grey : Colors.black,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
            Icon(Icons.calendar_today_rounded, color: const Color(0xFF0061FF), size: 16),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryCard(String label, int count, Color color, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(height: 8),
          Text(
            count.toString(),
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: Colors.grey.shade600,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHistoryCard(Map<String, dynamic> record) {
    final status = record['status'] as String?;
    final statusColor = _getStatusColor(status);
    final statusIcon = _getStatusIcon(status);
    final takenTime = record['takenTime'] as Timestamp?;
    final method = record['method'] as String?;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(statusIcon, color: statusColor, size: 24),
          ),
          const SizedBox(width: 15),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  record['medicationName'] ?? 'Unknown',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF003366),
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    if (takenTime != null)
                      Text(
                        _formatTime(takenTime),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Colors.grey.shade700,
                        ),
                      ),
                    if (takenTime != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Text("•", style: TextStyle(color: Colors.grey.shade400)),
                      ),
                    Text(
                      record['dosage'] ?? '',
                      style: TextStyle(
                        fontSize: 13,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
                if (method != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    method,
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.grey.shade400,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ],
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              border: Border.all(color: statusColor.withValues(alpha: 0.3)),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              status ?? 'Unknown',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: statusColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}