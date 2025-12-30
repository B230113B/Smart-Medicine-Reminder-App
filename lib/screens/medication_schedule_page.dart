import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../utils/navigation_helper.dart';
import 'user_home_page.dart';
import 'user_history_page.dart';
import 'user_profile_page.dart';
import 'edit_medication_page.dart';
import 'role_selection_page.dart';

class MedicationSchedulePage extends StatefulWidget {
  const MedicationSchedulePage({super.key});

  @override
  State<MedicationSchedulePage> createState() => _MedicationSchedulePageState();
}

class UserSchedulePage extends MedicationSchedulePage {
  const UserSchedulePage({super.key});
}

class _MedicationSchedulePageState extends State<MedicationSchedulePage> {
  DateTime _selectedDate = DateTime.now();
  List<Map<String, dynamic>> _medicationsForDate = [];
  bool _isLoading = false;

  void _showSignOutDialog(BuildContext context) {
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
          },
        );
      },
    );
  }

  @override
  void initState() {
    super.initState();
    _loadMedicationsForDate();
  }

  Future<void> _loadMedicationsForDate() async {
    setState(() => _isLoading = true);
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      final medicationsSnapshot = await FirebaseFirestore.instance
          .collection('users account')
          .doc(user.uid)
          .collection('medications')
          .get();

      final List<Map<String, dynamic>> medications = [];
      
      final DateTime selectedDayNormalized = DateTime(
        _selectedDate.year, 
        _selectedDate.month, 
        _selectedDate.day
      );

      for (var doc in medicationsSnapshot.docs) {
        final data = doc.data();
        
        final Timestamp startTs = data['startDate'];
        final DateTime rawStartDate = startTs.toDate();
        final DateTime startDateNormalized = DateTime(
          rawStartDate.year, 
          rawStartDate.month, 
          rawStartDate.day
        );

        DateTime? endDateNormalized;
        if (data['endDate'] != null) {
          final Timestamp endTs = data['endDate'];
          final DateTime rawEndDate = endTs.toDate();
          endDateNormalized = DateTime(
            rawEndDate.year, 
            rawEndDate.month, 
            rawEndDate.day
          );
        }

        if (selectedDayNormalized.isBefore(startDateNormalized)) continue;
        
        if (endDateNormalized != null && selectedDayNormalized.isAfter(endDateNormalized)) continue;

        if (_shouldTakeOnDate(selectedDayNormalized, startDateNormalized, data['frequency'], data['customRepeatDays'])) {
          medications.add({
            'id': doc.id,
            ...data,
          });
        }
      }

      // Sort by reminder time
      medications.sort((a, b) {
        final timeA = a['reminderTime'] as String;
        final timeB = b['reminderTime'] as String;
        return timeA.compareTo(timeB);
      });

      setState(() {
        _medicationsForDate = medications;
        _isLoading = false;
      });
    } catch (e) {
      debugPrint("Error loading medications: $e"); 
      setState(() => _isLoading = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error loading medications: $e')),
        );
      }
    }
  }

  bool _shouldTakeOnDate(DateTime selectedDate, DateTime startDate, String frequency, int? customRepeatDays) {
    final daysDifference = selectedDate.difference(startDate).inDays;

    switch (frequency) {
      case 'Daily':
        return true;
      case 'Every 2 days':
        return daysDifference % 2 == 0;
      case 'Custom':
        if (customRepeatDays == null) return false;
        return daysDifference % customRepeatDays == 0;
      default:
        return false;
    }
  }

  Future<void> _selectDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 365 * 5)),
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
    if (picked != null && picked != _selectedDate) {
      setState(() {
        _selectedDate = picked;
      });
      _loadMedicationsForDate();
    }
  }

  Future<void> _deleteMedication(String medicationId) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text('Delete Medication'),
        content: const Text('Are you sure you want to delete this medication?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text(
              'Cancel',
              style: TextStyle(color: Colors.grey),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      await FirebaseFirestore.instance
          .collection('users account')
          .doc(user.uid)
          .collection('medications')
          .doc(medicationId)
          .delete();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Medication deleted successfully')),
        );
        _loadMedicationsForDate();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error deleting medication: $e')),
        );
      }
    }
  }

  String _getDayOfWeek(DateTime date) {
    const days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    return days[date.weekday - 1];
  }

  String _getFormattedDateInfo(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final selected = DateTime(date.year, date.month, date.day);

    String dayLabel = '';
    if (selected == today) {
      dayLabel = 'Today';
    } else if (selected == today.add(const Duration(days: 1))) {
      dayLabel = 'Tomorrow';
    } else if (selected == today.subtract(const Duration(days: 1))) {
      dayLabel = 'Yesterday';
    }

    final dayOfWeek = _getDayOfWeek(date);
    final monthNames = ['January', 'February', 'March', 'April', 'May', 'June',
        'July', 'August', 'September', 'October', 'November', 'December'];
    final monthName = monthNames[date.month - 1];

    String line1;
    if (dayLabel.isNotEmpty) {
      line1 = '($dayLabel) $dayOfWeek';
    } else {
      line1 = dayOfWeek;
    }

    String line2 = '$monthName ${date.day}, ${date.year}';

    return '$line1\n$line2';
  }

  void _goToPreviousDay() {
    setState(() {
      _selectedDate = _selectedDate.subtract(const Duration(days: 1));
    });
    _loadMedicationsForDate();
  }

  void _goToNextDay() {
    setState(() {
      _selectedDate = _selectedDate.add(const Duration(days: 1));
    });
    _loadMedicationsForDate();
  }

  String _getFrequencyText(String frequency, int? customRepeatDays) {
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
              // Top bar
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Medication Schedule',
                      style: TextStyle(
                        fontSize: 23,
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

              // Date selector
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 23, vertical: 23),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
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
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          // Left arrow
                          GestureDetector(
                            onTap: _goToPreviousDay,
                            child: Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: const Color(0xFF0061FF).withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Icon(
                                Icons.arrow_back_ios_rounded,
                                size: 18,
                                color: Color(0xFF0061FF),
                              ),
                            ),
                          ),
                          // Date info
                          Expanded(
                            child: GestureDetector(
                              onTap: _selectDate,
                              child: Column(
                                children: [
                                  Text(
                                    _getFormattedDateInfo(_selectedDate),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF003366),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          // Right arrow
                          GestureDetector(
                            onTap: _goToNextDay,
                            child: Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: const Color(0xFF0061FF).withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Icon(
                                Icons.arrow_forward_ios_rounded,
                                size: 18,
                                color: Color(0xFF0061FF),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Tap the date to choose a specific day',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 20),

              // Medications list
              Expanded(
                child: _isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : _medicationsForDate.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.medication_liquid_rounded,
                                  size: 64,
                                  color: Colors.grey.shade400,
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  'No medications scheduled',
                                  style: TextStyle(
                                    fontSize: 16,
                                    color: Colors.grey.shade600,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'Add medications to see them here',
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: Colors.grey.shade500,
                                  ),
                                ),
                              ],
                            ),
                          )
                          : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 20),
                                child: const Text(
                                  'Medications for This Day',
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF003366),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                              Expanded(
                                child: ListView.builder(
                                  padding: const EdgeInsets.symmetric(horizontal: 20),
                                  itemCount: _medicationsForDate.length,
                                  itemBuilder: (context, index) {
                                    final medication = _medicationsForDate[index];
                                    return _buildMedicationCard(medication);
                                  },
                                ),
                              ),
                            ],
                          ),
              ),

              // Bottom navigation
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
                  currentIndex: 1,
                  onTap: (index) {
                    if (index == 0) {
                      navigateWithLoading(context, const UserHomePage());
                    } else if (index == 1) {
                      return; 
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

  Widget _buildMedicationCard(Map<String, dynamic> medication) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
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
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF0061FF).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.medication_rounded,
                  color: Color(0xFF0061FF),
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      medication['medicationName'] ?? '',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF003366),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Icon(
                          Icons.access_time_rounded,
                          size: 18,
                          color: Color(0xFF0061FF),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          medication['reminderTime'] ?? '',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF0061FF),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Theme(
                data: Theme.of(context).copyWith(
                  popupMenuTheme: PopupMenuThemeData(
                    color: Colors.white, 
                    elevation: 12,       
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16), 
                    ),
                    shadowColor: Colors.black.withValues(alpha: 0.25), 
                  ),
                ),
                child: PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert, color: Color(0xFF6C757D)),
                  onSelected: (value) {
                    if (value == 'edit') {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => EditMedicationPage(medicationId: medication['id']),
                        ),
                      ).then((_) {
                        _loadMedicationsForDate();
                      });
                    } else if (value == 'delete') {
                      _deleteMedication(medication['id']);
                    }
                  },
                  itemBuilder: (context) => [
                    const PopupMenuItem(
                      value: 'edit',
                      child: Row(
                        children: [
                          Icon(Icons.edit_rounded, size: 20, color: Color(0xFF0061FF)),
                          SizedBox(width: 8),
                          Text('Edit'),
                        ],
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'delete',
                      child: Row(
                        children: [
                          Icon(Icons.delete_rounded, size: 20, color: Colors.red),
                          SizedBox(width: 8),
                          Text('Delete', style: TextStyle(color: Colors.red)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _buildInfoItem(
                  Icons.science_rounded,
                  'Dosage',
                  medication['dosage'] ?? '',
                ),
              ),
              Expanded(
                child: _buildInfoItem(
                  Icons.repeat_rounded,
                  'Frequency',
                  _getFrequencyText(
                    medication['frequency'] ?? '',
                    medication['customRepeatDays'],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildInfoItem(IconData icon, String label, String value) {
    return Row(
      children: [
        Icon(icon, size: 16, color: Colors.grey.shade600),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.grey.shade600,
                ),
              ),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF003366),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
