import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_database/firebase_database.dart'; 
import 'package:firebase_core/firebase_core.dart';
import '../utils/navigation_helper.dart';
import 'user_home_page.dart';
import 'medication_schedule_page.dart';
import 'user_history_page.dart';
import 'role_selection_page.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  Map<String, dynamic>? _userData;
  
  // Caregiver data
  List<Map<String, dynamic>> _pendingRequests = [];
  List<Map<String, dynamic>> _connectedCaregivers = [];
  
  // Device connecting state
  bool _isConnectingDevice = false;
  final TextEditingController _deviceIdController = TextEditingController();

  final FirebaseDatabase _database = FirebaseDatabase.instanceFor(
    app: Firebase.app(),
    databaseURL: 'https://smart-medicine-reminder-2ae74-default-rtdb.asia-southeast1.firebasedatabase.app', 
  );

  final User? _currentUser = FirebaseAuth.instance.currentUser;

  @override
  void initState() {
    super.initState();
    _loadUserProfile();
  }

  @override
  void dispose() {
    _deviceIdController.dispose();
    super.dispose();
  }

  Future<void> _loadUserProfile() async {
    try {
      if (_currentUser == null) return;

      final userDocRef = FirebaseFirestore.instance.collection('users account').doc(_currentUser.uid);
      final userDoc = await userDocRef.get();

      if (userDoc.exists) {
        Map<String, dynamic> data = userDoc.data() as Map<String, dynamic>;

        // Access Code Check
        if (data['caregiverAccessCode'] == null) {
          String newCode = _generateRandomCode();
          await userDocRef.update({'caregiverAccessCode': newCode});
          data['caregiverAccessCode'] = newCode;
        }

        // Load Caregiver Requests
        final requestsSnapshot = await userDocRef.collection('caregiverRequests').get();
        List<Map<String, dynamic>> pending = [];
        List<Map<String, dynamic>> connected = [];

        for (var doc in requestsSnapshot.docs) {
          var reqData = doc.data();
          reqData['id'] = doc.id;
          if (reqData['status'] == 'pending') {
            pending.add(reqData);
          } else if (reqData['status'] == 'approved') {
            connected.add(reqData);
          }
        }

        if (mounted) {
          setState(() {
            _userData = data;
            _pendingRequests = pending;
            _connectedCaregivers = connected;
          });
        }
      }
    } catch (e) {
      debugPrint("Error loading profile: $e");
    }
  }

  String _generateRandomCode() {
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    Random rnd = Random();
    return String.fromCharCodes(Iterable.generate(
        6, (_) => chars.codeUnitAt(rnd.nextInt(chars.length))));
  }

  String _getInitials(String name) {
    if (name.isEmpty) return "U";
    return name[0].toUpperCase();
  }

  Color _getAvatarColor(String name) {
    final List<Color> colors = [
      const Color(0xFFF44336), const Color(0xFFE91E63), const Color(0xFF9C27B0),
      const Color(0xFF673AB7), const Color(0xFF3F51B5), const Color(0xFF2196F3),
      const Color(0xFF03A9F4), const Color(0xFF00BCD4), const Color(0xFF009688),
      const Color(0xFF4CAF50), const Color(0xFF8BC34A), const Color(0xFFFF9800),
      const Color(0xFFFF5722), const Color(0xFF795548), const Color(0xFF607D8B),
    ];
    return colors[name.hashCode.abs() % colors.length];
  }

  Future<void> _approveCaregiver(String caregiverId) async {
    try {
      if (_currentUser == null) return;

      await FirebaseFirestore.instance
          .collection('users account')
          .doc(_currentUser.uid)
          .collection('caregiverRequests')
          .doc(caregiverId)
          .update({'status': 'approved'});

      _loadUserProfile();
      
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Caregiver connected successfully!"), backgroundColor: Color(0xFF00C16A)),
        );
      }
    } catch (e) {
      debugPrint("Error approving: $e");
    }
  }

  Future<void> _removeCaregiver(String caregiverId, {bool isReject = false}) async {
    try {
      if (_currentUser == null) return;

      final docRef = FirebaseFirestore.instance
          .collection('users account')
          .doc(_currentUser.uid)
          .collection('caregiverRequests')
          .doc(caregiverId);

      if (isReject) {
        await docRef.update({'status': 'rejected'});
      } else {
        await docRef.delete();
      }

      _loadUserProfile();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(isReject ? "Request rejected" : "Caregiver removed"), 
            backgroundColor: Colors.redAccent,
            duration: const Duration(seconds: 3)
          ),
        );
      }
    } catch (e) {
      debugPrint("Error removing: $e");
    }
  }

  void _showRemoveConfirmationDialog(String caregiverId, String caregiverName) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text("Remove Caregiver", style: TextStyle(color: Color(0xFF003366), fontWeight: FontWeight.bold)),
        content: Text("Are you sure you want to remove access for $caregiverName?\n\nThey will no longer be able to view your medication history."),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("Cancel", style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFD32F2F), 
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: () {
              Navigator.pop(context); 
              _removeCaregiver(caregiverId); 
            },
            child: const Text("Remove", style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Future<void> _showEditNameDialog(String currentName) async {
    final nameController = TextEditingController(text: currentName);
    await showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text("Edit Name", style: TextStyle(color: Color(0xFF003366), fontWeight: FontWeight.bold)),
        content: TextField(
          controller: nameController,
          decoration: const InputDecoration(
            labelText: "Full Name",
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text("Cancel"),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0061FF)),
            onPressed: () async {
              if (nameController.text.trim().isNotEmpty && _currentUser != null) {
                await FirebaseFirestore.instance
                    .collection('users account')
                    .doc(_currentUser.uid)
                    .update({'fullName': nameController.text.trim()});
                
                if (!mounted) return;

                Navigator.of(context).pop();
                _loadUserProfile(); 
              }
            },
            child: const Text("Save", style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Future<void> _showEditCaregiverInfoDialog(String caregiverId, String? currentNickname, String? currentPhone) async {
    final nicknameController = TextEditingController(text: currentNickname);
    final phoneController = TextEditingController(text: currentPhone);

    await showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text("Caregiver Details", style: TextStyle(color: Color(0xFF003366), fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nicknameController,
              decoration: const InputDecoration(
                labelText: "Nickname (Optional)",
                hintText: "e.g. Mom, Nurse Joy",
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: phoneController,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: "Phone Number (Optional)",
                hintText: "e.g. +60123456789",
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text("Cancel"),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0061FF)),
            onPressed: () async {
              if (_currentUser != null) {
                await FirebaseFirestore.instance
                    .collection('users account')
                    .doc(_currentUser.uid)
                    .collection('caregiverRequests')
                    .doc(caregiverId)
                    .update({
                      'nickname': nicknameController.text.trim(),
                      'phoneNumber': phoneController.text.trim(),
                    });
                
                if (!mounted) return;

                Navigator.of(context).pop();
                _loadUserProfile(); 
              }
            },
            child: const Text("Save", style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  // Connect Device 
  Future<void> _connectDevice() async {
    final deviceId = _deviceIdController.text.trim();
    if (deviceId.isEmpty) return;

    setState(() => _isConnectingDevice = true);

    try {
      final snapshot = await _database.ref('devices/$deviceId').get();

      if (snapshot.exists) {
        if (_currentUser != null) {
          await FirebaseFirestore.instance
              .collection('users account')
              .doc(_currentUser.uid)
              .update({'deviceId': deviceId});
          
          _deviceIdController.clear();
          await _loadUserProfile(); 
          
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text("Device connected successfully!"), backgroundColor: Color(0xFF00C16A)),
            );
          }
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text("Invalid Device ID. Please check and try again."), backgroundColor: Colors.redAccent),
          );
        }
      }
    } catch (e) {
      debugPrint("Device connection error: $e");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Error: $e")));
      }
    } finally {
      if (mounted) setState(() => _isConnectingDevice = false);
    }
  }

  // Confirm Disconnect 
  void _showDisconnectDeviceDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text("Disconnect Device", style: TextStyle(color: Color(0xFF003366), fontWeight: FontWeight.bold)),
        content: const Text("Are you sure you want to disconnect this device?\n\nYou will need to reconnect it manually if you want to use it again."),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("Cancel", style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFD32F2F), 
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: () {
              Navigator.pop(context); 
              _disconnectDevice();
            },
            child: const Text("Disconnect", style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Future<void> _disconnectDevice() async {
    try {
      if (_currentUser != null) {
        await FirebaseFirestore.instance
            .collection('users account')
            .doc(_currentUser.uid)
            .update({'deviceId': ""}); 
        
        await _loadUserProfile();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
             const SnackBar(content: Text("Device disconnected."), backgroundColor: Colors.orange),
          );
        }
      }
    } catch (e) {
      debugPrint("Disconnect error: $e");
    }
  }

  // Health Info Dialog
  Future<void> _showEditHealthDialog() async {
    final GlobalKey<FormState> formKey = GlobalKey<FormState>(); 

    final ageController = TextEditingController(text: _userData?['age'] ?? '');
    final heightController = TextEditingController(text: _userData?['height'] ?? '');
    final weightController = TextEditingController(text: _userData?['weight'] ?? '');
    
    String? selectedBloodType = _userData?['bloodType'];
    final List<String> bloodTypes = ['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'];
    if (selectedBloodType != null && !bloodTypes.contains(selectedBloodType)) {
      selectedBloodType = null; 
    }

    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text("Update Health Info", style: TextStyle(color: Color(0xFF003366), fontWeight: FontWeight.bold)),
        content: SingleChildScrollView(
          child: Form( 
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildTextFormField(
                  controller: ageController,
                  label: "Age",
                  hint: "e.g. 25",
                  keyboardType: TextInputType.number,
                  validator: (value) {
                    if (value == null || value.isEmpty) return null;
                    if (!RegExp(r'^\d+$').hasMatch(value)) {
                      return 'Please enter numbers only';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: selectedBloodType, 
                  decoration: InputDecoration(
                    labelText: "Blood Type",
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  ),
                  items: bloodTypes.map((type) => DropdownMenuItem(
                    value: type,
                    child: Text(type),
                  )).toList(),
                  onChanged: (value) => selectedBloodType = value,
                ),
                const SizedBox(height: 10),
                _buildTextFormField(
                  controller: heightController,
                  label: "Height",
                  hint: "e.g. 175cm",
                  validator: (value) {
                    if (value == null || value.isEmpty) return null;
                    if (!RegExp(r'^\d+cm$').hasMatch(value)) {
                      return 'Must be number + cm (e.g. 175cm)';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 10),
                _buildTextFormField(
                  controller: weightController,
                  label: "Weight",
                  hint: "e.g. 70kg",
                  validator: (value) {
                    if (value == null || value.isEmpty) return null;
                    if (!RegExp(r'^\d+kg$').hasMatch(value)) {
                      return 'Must be number + kg (e.g. 70kg)';
                    }
                    return null;
                  },
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("Cancel"),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0061FF)),
            onPressed: () async {
              if (formKey.currentState!.validate()) {
                if (_currentUser != null) {
                  await FirebaseFirestore.instance.collection('users account').doc(_currentUser.uid).update({
                    'age': ageController.text,
                    'bloodType': selectedBloodType ?? '', 
                    'height': heightController.text,
                    'weight': weightController.text,
                  });
                  if (context.mounted) {
                    Navigator.pop(context);
                    _loadUserProfile(); 
                  }
                }
              }
            },
            child: const Text("Save", style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Widget _buildTextFormField({
    required TextEditingController controller,
    required String label,
    required String hint,
    TextInputType? keyboardType,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      ),
      validator: validator,
    );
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
              child: Text("Cancel", style: TextStyle(color: isSigningOut ? Colors.grey : Colors.grey.shade700)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFD32F2F),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                minimumSize: const Size(100, 40),
              ),
              onPressed: isSigningOut ? null : () async {
                setDialogState(() => isSigningOut = true); 
                try {
                  await FirebaseAuth.instance.signOut();
                  await Future.delayed(const Duration(milliseconds: 1800));
                  if (!context.mounted) return;
                  Navigator.of(dialogContext).pop();
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text("Signed out successfully"), duration: Duration(seconds: 3)),
                  );
                  navigateWithLoading(context, const RoleSelectionPage());
                } catch (e) {
                  setDialogState(() => isSigningOut = false);
                }
              },
              child: isSigningOut
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Text("Sign Out", style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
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
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('My Profile', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Color(0xFF003366))),
                            GestureDetector(
                              onTap: () => _showSignOutDialog(context),
                              child: Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.1), blurRadius: 8, offset: const Offset(0, 2))]),
                                child: const Icon(Icons.logout_rounded, color: Color(0xFF0061FF), size: 24),
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 10),
                      _buildProfileHeader(),
                      const SizedBox(height: 25),
                      _buildCaregiverSection(),
                      const SizedBox(height: 20),
                      _buildDeviceSection(),
                      const SizedBox(height: 20),
                      _buildHealthInfoSection(),
                      const SizedBox(height: 40),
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

  Widget _buildProfileHeader() {
    String displayName;
    if (_userData != null && _userData!['fullName'] != null) {
      displayName = _userData!['fullName'];
    } else {
      displayName = _currentUser?.email?.split('@')[0] ?? 'User';
    }
    final String email = _userData?['email'] ?? _currentUser?.email ?? 'Loading...';

    return Column(
      children: [
        Container(
          width: 110, height: 110,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white,
            border: Border.all(color: const Color(0xFF0061FF), width: 3),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.1), blurRadius: 10, offset: const Offset(0, 5))],
          ),
          child: ClipOval(
            child: _buildDefaultAvatar(displayName, fontSize: 45),
          ),
        ),
        const SizedBox(height: 12),
        
        // User Name 
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              displayName,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Color(0xFF003366)),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: () => _showEditNameDialog(displayName),
              child: const Icon(Icons.edit_rounded, size: 18, color: Color(0xFF0061FF)),
            ),
          ],
        ),
        
        Text(
          email,
          style: TextStyle(fontSize: 14, color: Colors.grey.shade600),
        ),
      ],
    );
  }

  Widget _buildDefaultAvatar(String name, {double fontSize = 20}) {
    return Container(
      color: _getAvatarColor(name),
      child: Center(
        child: Text(
          _getInitials(name),
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
      ),
    );
  }

  Widget _buildCaregiverSection() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 10, offset: const Offset(0, 4))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.family_restroom_rounded, color: Color(0xFF0061FF)),
              SizedBox(width: 10),
              Text("Caregiver Access", style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF003366))),
            ],
          ),
          const Divider(height: 25),
          
          const Text("Share this code with your caregiver:", style: TextStyle(fontSize: 12, color: Colors.grey)),
          const SizedBox(height: 8),

          GestureDetector(
            onTap: () {
              final code = _userData?['caregiverAccessCode'];
              if (code != null && code.toString().isNotEmpty) {
                Clipboard.setData(ClipboardData(text: code));
                
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text("Access Code copied to clipboard!"),
                    duration: Duration(seconds: 2),
                  ),
                );
              }
            },
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 15),
              decoration: BoxDecoration(
                color: const Color(0xFFF0F4FF),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFF0061FF).withValues(alpha: 0.3)),
              ),
              child: Row( 
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    _userData?['caregiverAccessCode'] ?? '...',
                    style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold, letterSpacing: 2, color: Color(0xFF0061FF)),
                  ),
                  const SizedBox(width: 10),
                  const Icon(Icons.copy_rounded, size: 20, color: Color(0xFF0061FF)),
                ],
              ),
            ),
          ),

          if (_pendingRequests.isNotEmpty) ...[
            const SizedBox(height: 20),
            const Text("Pending Requests", style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFFFFB800))),
            const SizedBox(height: 10),
            ..._pendingRequests.map((req) => _buildRequestItem(req)),
          ],

          if (_connectedCaregivers.isNotEmpty) ...[
            const SizedBox(height: 20),
            const Text("Connected Caregivers", style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF00C16A))),
            const SizedBox(height: 10),
            ..._connectedCaregivers.map((cg) => _buildConnectedItem(cg)),
          ],
        ],
      ),
    );
  }

  Widget _buildRequestItem(Map<String, dynamic> req) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade200),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 4)],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(req['caregiverName'] ?? 'Unknown', style: const TextStyle(fontWeight: FontWeight.bold)),
              Text(req['caregiverEmail'] ?? '', style: const TextStyle(fontSize: 10, color: Colors.grey)),
            ],
          ),
          Row(
            children: [
              InkWell(
                onTap: () => _removeCaregiver(req['id'], isReject: true),
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(color: Colors.red.withValues(alpha: 0.1), shape: BoxShape.circle),
                  child: const Icon(Icons.close, size: 18, color: Colors.red),
                ),
              ),
              const SizedBox(width: 10),
              InkWell(
                onTap: () => _approveCaregiver(req['id']),
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(color: Colors.green.withValues(alpha: 0.1), shape: BoxShape.circle),
                  child: const Icon(Icons.check, size: 18, color: Colors.green),
                ),
              ),
            ],
          )
        ],
      ),
    );
  }

  // Nickname and Phone
  Widget _buildConnectedItem(Map<String, dynamic> cg) {
    final displayName = (cg['nickname'] != null && cg['nickname'].toString().isNotEmpty) 
        ? cg['nickname'] 
        : (cg['caregiverName'] ?? 'Caregiver');
    
    final phoneNumber = cg['phoneNumber'] as String?;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.green.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 36, height: 36,
            child: ClipOval(child: _buildDefaultAvatar(displayName, fontSize: 14)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(displayName, style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF003366))),
                
                if (phoneNumber != null && phoneNumber.isNotEmpty)
                  Text(phoneNumber, style: const TextStyle(fontSize: 11, color: Colors.green)),
                
                if (cg['caregiverEmail'] != null)
                   Text(cg['caregiverEmail'], style: const TextStyle(fontSize: 10, color: Colors.grey)),
              ],
            ),
          ),
          // Edit Button
          InkWell(
            onTap: () => _showEditCaregiverInfoDialog(cg['id'], cg['nickname'], cg['phoneNumber']),
            child: Padding(
              padding: const EdgeInsets.all(6.0),
              child: const Icon(Icons.edit, color: Color(0xFF0061FF), size: 18),
            ),
          ),
          const SizedBox(width: 4),
          InkWell(
            onTap: () => _showRemoveConfirmationDialog(cg['id'], displayName),
            child: Padding(
              padding: const EdgeInsets.all(6.0),
              child: const Icon(Icons.delete_outline, color: Colors.red, size: 20),
            ),
          )
        ],
      ),
    );
  }

  // Smart Device 
  Widget _buildDeviceSection() {
    final connectedDeviceId = _userData?['deviceId'] as String?;
    final isConnected = connectedDeviceId != null && connectedDeviceId.isNotEmpty;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 10, offset: const Offset(0, 4))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.devices_other_rounded, color: Color(0xFF0061FF)),
              SizedBox(width: 10),
              Text("Smart Device", style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF003366))),
            ],
          ),
          const Divider(height: 25),

          if (isConnected)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFE8FFF4),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF00C16A).withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.check_circle, color: Color(0xFF00C16A)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text("Connected", style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF00C16A))),
                        Text("ID: $connectedDeviceId", style: const TextStyle(fontSize: 12, color: Colors.grey)),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () => _showDisconnectDeviceDialog(context),
                    child: const Text("Disconnect", style: TextStyle(color: Colors.red)),
                  ),
                ],
              ),
            )
          else
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _deviceIdController,
                    decoration: InputDecoration(
                      hintText: "Enter Device ID",
                      hintStyle: TextStyle(fontSize: 14, color: Colors.grey.shade400),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                ElevatedButton(
                  onPressed: _isConnectingDevice ? null : _connectDevice,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0061FF),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  child: _isConnectingDevice 
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                    : const Text("Connect", style: TextStyle(color: Colors.white)),
                ),
              ],
            ),
        ],
      ),
    );
  }

  // Health Information 
  Widget _buildHealthInfoSection() {
    bool hasData = (_userData?['age'] != null && _userData!['age'].toString().isNotEmpty) || (_userData?['bloodType'] != null && _userData!['bloodType'].toString().isNotEmpty);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 10, offset: const Offset(0, 4))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Row(
                children: [
                  Icon(Icons.medical_information_rounded, color: Color(0xFF0061FF)),
                  SizedBox(width: 10),
                  Text("Health Information", style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF003366))),
                ],
              ),
              GestureDetector(
                onTap: _showEditHealthDialog,
                child: const Icon(Icons.edit_rounded, size: 20, color: Color(0xFF0061FF)),
              ),
            ],
          ),
          const Divider(height: 25),
          
          if (!hasData)
            GestureDetector(
              onTap: _showEditHealthDialog,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFFEAF4FF),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF0061FF).withValues(alpha: 0.3)),
                ),
                child: Column(
                  children: [
                    const Icon(Icons.add_circle_outline_rounded, color: Color(0xFF0061FF), size: 30),
                    const SizedBox(height: 8),
                    const Text(
                      "Add your health details",
                      style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF003366)),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      "Age, Blood Type, Height, Weight",
                      style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                    ),
                  ],
                ),
              ),
            )
          else
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _buildInfoChip("Age", _userData?['age'] ?? '-'),
                _buildInfoChip("Blood", _userData?['bloodType'] ?? '-'),
                _buildInfoChip("Height", _userData?['height'] ?? '-'),
                _buildInfoChip("Weight", _userData?['weight'] ?? '-'),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildInfoChip(String label, String value) {
    return Column(
      children: [
        Text(value, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Color(0xFF003366))),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(fontSize: 11, color: Colors.grey)),
      ],
    );
  }

  Widget _buildBottomNavBar() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.1), blurRadius: 10, offset: const Offset(0, -2))],
      ),
      child: BottomNavigationBar(
        currentIndex: 3,
        onTap: (index) {
          if (index == 0) {
            navigateWithLoading(context, const UserHomePage());
          } else if (index == 1) {
            navigateWithLoading(context, const MedicationSchedulePage());
          } else if (index == 2) {
            navigateWithLoading(context, const HistoryPage());
          } else if (index == 3) {
            return; 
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
    );
  }
}
