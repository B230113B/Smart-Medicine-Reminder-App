import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class EditMedicationPage extends StatefulWidget {
  final String medicationId;

  const EditMedicationPage({super.key, required this.medicationId});

  @override
  State<EditMedicationPage> createState() => _EditMedicationPageState();
}

class _EditMedicationPageState extends State<EditMedicationPage> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _medicationNameController = TextEditingController();
  final TextEditingController _dosageController = TextEditingController();
  final TextEditingController _reminderTimeController = TextEditingController();
  final TextEditingController _customDaysController = TextEditingController();
  final FocusNode _customFocus = FocusNode();

  String _selectedFrequency = 'Daily';
  DateTime? _startDate;
  DateTime? _endDate;
  TimeOfDay? _reminderTime;
  bool _isLoading = false;
  bool _isLoadingData = true;

  @override
  void initState() {
    super.initState();
    _loadMedicationData();
  }

  Future<void> _loadMedicationData() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      final doc = await FirebaseFirestore.instance
          .collection('users account')
          .doc(user.uid)
          .collection('medications')
          .doc(widget.medicationId)
          .get();

      if (!doc.exists) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Medication not found')),
          );
          Navigator.of(context).pop();
        }
        return;
      }

      final data = doc.data()!;
      
      setState(() {
        _medicationNameController.text = data['medicationName'] ?? '';
        _dosageController.text = data['dosage'] ?? '';
        _selectedFrequency = data['frequency'] ?? 'Daily';
        _reminderTimeController.text = data['reminderTime'] ?? '';
        
        if (data['reminderTime'] != null) {
          final timeParts = data['reminderTime'].split(':');
          _reminderTime = TimeOfDay(
            hour: int.parse(timeParts[0]),
            minute: int.parse(timeParts[1]),
          );
        }

        if (data['startDate'] != null) {
          _startDate = (data['startDate'] as Timestamp).toDate();
        }
        if (data['endDate'] != null) {
          _endDate = (data['endDate'] as Timestamp).toDate();
        }
        if (data['customRepeatDays'] != null) {
          _customDaysController.text = data['customRepeatDays'].toString();
        }
        
        _isLoadingData = false;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error loading medication: $e')),
        );
        Navigator.of(context).pop();
      }
    }
  }

  @override
  void dispose() {
    _medicationNameController.dispose();
    _dosageController.dispose();
    _reminderTimeController.dispose();
    _customDaysController.dispose();
    _customFocus.dispose();
    super.dispose();
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _reminderTime ?? TimeOfDay.now(),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: ColorScheme.light(
              surface: Colors.white,
              primary: Colors.blue,
              onSurface: Colors.black,
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null) {
      setState(() {
        _reminderTime = picked;
        _reminderTimeController.text =
            '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
      });
    }
  }

  Future<void> _pickDate(bool isStart) async {
    final initial = isStart ? (_startDate ?? DateTime.now()) : (_endDate ?? DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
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
    if (picked != null) {
      setState(() {
        if (isStart) {
          _startDate = picked;
        } else {
          _endDate = picked;
        }
      });
    }
  }

  String _formatDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  Widget _label(String text) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: Color(0xFF003366),
      ),
    );
  }

  Future<void> _updateMedication() async {
    if (!_formKey.currentState!.validate()) return;

    if (_startDate == null) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Please select a start date")));
      return;
    }

    if (_reminderTime == null) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Please select reminder time")));
      return;
    }

    if (_selectedFrequency == 'Custom') {
      final val = int.tryParse(_customDaysController.text.trim());
      if (val == null || val < 1) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Please enter a valid number of days for custom repeat')));
        return;
      }
    }

    setState(() => _isLoading = true);

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('User not logged in')));
        return;
      }

      final data = {
        'medicationName': _medicationNameController.text.trim(),
        'dosage': _dosageController.text.trim(),
        'frequency': _selectedFrequency,
        'customRepeatDays': _selectedFrequency == 'Custom' ? int.parse(_customDaysController.text.trim()) : null,
        'reminderTime': _reminderTimeController.text.trim(),
        'startDate': Timestamp.fromDate(_startDate!),
        'endDate': _endDate != null ? Timestamp.fromDate(_endDate!) : null,
        'updatedAt': FieldValue.serverTimestamp(),
      };

      await FirebaseFirestore.instance
          .collection('users account')
          .doc(user.uid)
          .collection('medications')
          .doc(widget.medicationId)
          .update(data);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Medication updated successfully!")));
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: ${e.toString()}')));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Widget _inputCard({required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(20),
      margin: const EdgeInsets.only(bottom: 22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 10,
              offset: const Offset(0, 4))
        ],
      ),
      child: child,
    );
  }

  Widget _pickerBox({required String text, required IconData icon}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        color: const Color.fromARGB(255, 246, 248, 255),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color.fromARGB(255, 150, 192, 255),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 10,
              offset: const Offset(0, 4))
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(text, style: TextStyle(color: text.contains("/") ? Colors.black87 : Colors.grey.shade500)),
          Icon(icon, color: const Color(0xFF0061FF)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoadingData) {
      return Scaffold(
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFFEAF4FF), Color(0xFFE9FFF5)],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
          ),
          child: const Center(child: CircularProgressIndicator()),
        ),
      );
    }

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFFEAF4FF), Color(0xFFE9FFF5)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top bar
                Row(
                  children: [
                    InkWell(
                      onTap: () => Navigator.of(context).pop(),
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          border: Border.all(color: const Color(0xFFBFD9FF)),
                          borderRadius: BorderRadius.circular(14),
                          color: Colors.white,
                        ),
                        child: const Icon(Icons.arrow_back, color: Color(0xFF0061FF)),
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Text(
                      "Edit Medication",
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF003366),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 20),

                // Form
                Form(
                  key: _formKey,
                  child: Column(
                    children: [
                      // Medication Name
                      _inputCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _label("Medication Name"),
                            const SizedBox(height: 8),
                            TextFormField(
                              controller: _medicationNameController,
                              decoration: InputDecoration(
                                hintText: "Enter medication name",
                                hintStyle: const TextStyle(color: Colors.grey),
                                filled: true,
                                fillColor: const Color.fromARGB(255, 246, 248, 255),
                                contentPadding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: const BorderSide(color: Color.fromARGB(255, 150, 192, 255)),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: const BorderSide(color: Color.fromARGB(255, 194, 194, 196), width: 5),
                                ),
                              ),
                              validator: (v) => v == null || v.trim().isEmpty ? 'Please enter medication name' : null,
                            ),
                          ],
                        ),
                      ),

                      // Dosage
                      _inputCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _label("Dosage"),
                            const SizedBox(height: 8),
                            TextFormField(
                              controller: _dosageController,
                              decoration: InputDecoration(
                                hintText: "e.g., 100mg, 1 tablet",
                                hintStyle: const TextStyle(color: Colors.grey),
                                filled: true,
                                fillColor: const Color.fromARGB(255, 246, 248, 255),
                                contentPadding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: const BorderSide(color: Color.fromARGB(255, 150, 192, 255)),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: const BorderSide(color: Color.fromARGB(255, 194, 194, 196), width: 5),
                                ),
                              ),
                              validator: (v) => v == null || v.trim().isEmpty ? 'Please enter dosage' : null,
                            ),
                          ],
                        ),
                      ),

                      // Frequency
                      _inputCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _label("Frequency"),
                            const SizedBox(height: 8),
                            DropdownButtonFormField<String>(
                              initialValue: _selectedFrequency,
                              items: ["Daily", "Every 2 days", "Custom"]
                                  .map((freq) => DropdownMenuItem(
                                        value: freq,
                                        child: Text(freq, style: const TextStyle(fontSize: 15)),
                                      ))
                                  .toList(),
                              onChanged: (value) {
                                setState(() {
                                  _selectedFrequency = value!;
                                });
                                if (value == "Custom") {
                                  _customFocus.requestFocus();
                                }
                              },
                              decoration: InputDecoration(
                                filled: true,
                                fillColor: const Color.fromARGB(255, 246, 248, 255),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: const BorderSide(color: Color.fromARGB(255, 150, 192, 255)),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: const BorderSide(color: Color.fromARGB(255, 150, 192, 255)),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: const BorderSide(color: Color.fromARGB(255, 150, 192, 255)),
                                ),
                              ),
                              icon: const Icon(Icons.keyboard_arrow_down, color: Colors.grey),
                              dropdownColor: Colors.white,
                            ),
                          ],
                        ),
                      ),

                      // Frequency (Custom)
                      if (_selectedFrequency == "Custom")
                        _inputCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _label("Repeat every"),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  SizedBox(
                                    width: 110,
                                    child: TextFormField(
                                      focusNode: _customFocus,
                                      controller: _customDaysController,
                                      keyboardType: TextInputType.number,
                                      decoration: InputDecoration(
                                        hintText: "e.g., 3",
                                        hintStyle: const TextStyle(color: Colors.grey),
                                        filled: true,
                                        fillColor: const Color.fromARGB(255, 246, 248, 255),
                                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                                        enabledBorder: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(14),
                                          borderSide: const BorderSide(color: Color.fromARGB(255, 150, 192, 255)),
                                        ),
                                        focusedBorder: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(14),
                                          borderSide: const BorderSide(color: Color.fromARGB(255, 194, 194, 196), width: 5),
                                        ),
                                      ),
                                      validator: (v) {
                                        if (_selectedFrequency == 'Custom') {
                                          final n = int.tryParse(v ?? '');
                                          if (n == null || n < 1) return 'Enter a number ≥1';
                                        }
                                        return null;
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  const Text('days', style: TextStyle(fontSize: 15)),
                                ],
                              ),
                              const SizedBox(height: 6),
                              const Text('Example: 3 → repeat every 3 days', style: TextStyle(color: Colors.grey, fontSize: 12)),
                            ],
                          ),
                        ),

                      // Reminder Time
                      _inputCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _label("Reminder Time"),
                            const SizedBox(height: 8),
                            GestureDetector(
                              onTap: _pickTime,
                              child: _pickerBox(
                                text: _reminderTimeController.text.isEmpty ? "--:--" : _reminderTimeController.text,
                                icon: Icons.access_time,
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Start Date
                      _inputCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _label("Start Date"),
                            const SizedBox(height: 8),
                            GestureDetector(
                              onTap: () => _pickDate(true),
                              child: _pickerBox(
                                text: _startDate == null ? "dd/mm/yyyy" : _formatDate(_startDate!),
                                icon: Icons.calendar_month,
                              ),
                            ),
                          ],
                        ),
                      ),

                      // End Date
                      _inputCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _label("End Date (Optional)"),
                            const SizedBox(height: 8),
                            GestureDetector(
                              onTap: () => _pickDate(false),
                              child: _pickerBox(
                                text: _endDate == null ? "dd/mm/yyyy" : _formatDate(_endDate!),
                                icon: Icons.calendar_month,
                              ),
                            ),
                            const SizedBox(height: 10),
                            const Text(
                              "Leave empty for ongoing medication",
                              style: TextStyle(
                                fontSize: 12,
                                color: Color.fromARGB(255, 114, 114, 114),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 18),

                // SAVE BUTTON
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF0061FF), Color(0xFF1EC98A)],
                      ),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: ElevatedButton(
                      onPressed: _isLoading ? null : _updateMedication,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        shadowColor: Colors.transparent,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20),
                        ),
                      ),
                      child: _isLoading
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                          : const Text(
                              "Update Medication",
                              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                            ),
                    ),
                  ),
                ),

                const SizedBox(height: 12),

                // CANCEL BUTTON
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text("Cancel", style: TextStyle(color: Colors.grey, fontWeight: FontWeight.w500)),
                  ),
                ),

                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

