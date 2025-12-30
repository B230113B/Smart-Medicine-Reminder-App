import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../utils/navigation_helper.dart';
import 'caregiver_home_page.dart';
import 'role_selection_page.dart';

class CaregiverProfilePage extends StatefulWidget {
  const CaregiverProfilePage({super.key});

  @override
  State<CaregiverProfilePage> createState() => _CaregiverProfilePageState();
}

class _CaregiverProfilePageState extends State<CaregiverProfilePage> {
  Map<String, dynamic>? _caregiverData;
  final User? _currentUser = FirebaseAuth.instance.currentUser;

  List<Map<String, dynamic>> _approvedPatients = [];
  List<Map<String, dynamic>> _pendingPatients = [];
  List<Map<String, dynamic>> _rejectedPatients = [];
  
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadCaregiverProfile();
    _loadPatients();
  }

  Future<void> _loadCaregiverProfile() async {
    if (_currentUser == null) return;
    try {
      final doc = await FirebaseFirestore.instance
          .collection('caregivers account')
          .doc(_currentUser.uid)
          .get();
      
      if (mounted && doc.exists) {
        setState(() {
          _caregiverData = doc.data();
        });
      }
    } catch (e) {
      debugPrint("Error loading profile: $e");
    }
  }

  Future<void> _loadPatients() async {
    if (_currentUser == null) return;
    setState(() => _isLoading = true);

    try {
      final querySnapshot = await FirebaseFirestore.instance
          .collectionGroup('caregiverRequests')
          .where('caregiverUid', isEqualTo: _currentUser.uid)
          .get();

      List<Map<String, dynamic>> approved = [];
      List<Map<String, dynamic>> pending = [];
      List<Map<String, dynamic>> rejected = [];

      for (var doc in querySnapshot.docs) {
        final connectionData = doc.data();
        final status = connectionData['status'] ?? 'pending';
        
        // Get user data
        final userDocRef = doc.reference.parent.parent;
        
        if (userDocRef != null) {
          final userSnapshot = await userDocRef.get();
          if (userSnapshot.exists) {
            final userData = userSnapshot.data() as Map<String, dynamic>;
            
            final mergedData = {
              'uid': userSnapshot.id,
              'connectionPath': doc.reference.path, 
              'realName': userData['fullName'] ?? userData['username'] ?? 'User',
              'email': userData['email'] ?? '',
              'accessCode': userData['caregiverAccessCode'] ?? 'Unknown',
              ...connectionData, 
            };

            if (status == 'approved') {
              approved.add(mergedData);
            } else if (status == 'pending') {
              pending.add(mergedData);
            } else if (status == 'rejected') {
              rejected.add(mergedData);
            }
          }
        }
      }

      if (mounted) {
        setState(() {
          _approvedPatients = approved;
          _pendingPatients = pending;
          _rejectedPatients = rejected;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint("Error loading patients: $e");
      if (mounted) setState(() => _isLoading = false);
    }
  }

  String _getInitials(String name) {
    if (name.isEmpty) return "C";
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

  Future<void> _showEditNameDialog(String currentName) async {
    final nameController = TextEditingController(text: currentName);
    await showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text("Edit Name", style: TextStyle(color: Color(0xFF003366), fontWeight: FontWeight.bold)),
        content: TextField(
          controller: nameController,
          decoration: const InputDecoration(labelText: "Full Name", border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text("Cancel")),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0061FF)),
            onPressed: () async {
              if (nameController.text.trim().isNotEmpty && _currentUser != null) {
                await FirebaseFirestore.instance
                    .collection('caregivers account')
                    .doc(_currentUser.uid)
                    .update({'fullName': nameController.text.trim()});
                
                if (!mounted) return;

                Navigator.of(context).pop(); 
                _loadCaregiverProfile();
              }
            },
            child: const Text("Save", style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Future<void> _showEditPatientDialog(Map<String, dynamic> patient) async {
    final nicknameController = TextEditingController(text: patient['nickname']);
    final phoneController = TextEditingController(text: patient['phoneNumber']);

    await showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text("Edit Patient Info", style: TextStyle(color: Color(0xFF003366), fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nicknameController,
              decoration: const InputDecoration(labelText: "Nickname (Optional)", border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: phoneController,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: "Phone Number (Optional)", border: OutlineInputBorder()),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text("Cancel")),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0061FF)),
            onPressed: () async {
              final docPath = patient['connectionPath'];
              await FirebaseFirestore.instance.doc(docPath).update({
                'nickname': nicknameController.text.trim(),
                'phoneNumber': phoneController.text.trim(),
              });
              
              if (!mounted) return;

              Navigator.of(context).pop();
              _loadPatients(); 
            },
            child: const Text("Save", style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _showDeletePatientDialog(Map<String, dynamic> patient) {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text("Remove Patient", style: TextStyle(color: Color(0xFF003366), fontWeight: FontWeight.bold)),
        content: const Text("Are you sure you want to remove this patient from your list?\n\nYou can reconnect later if you have their access code."),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text("Cancel")),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD32F2F)),
            onPressed: () async {
              await FirebaseFirestore.instance.doc(patient['connectionPath']).delete();
              
              if (!mounted) return;

              Navigator.of(context).pop();
              _loadPatients();
            },
            child: const Text("Remove", style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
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
              child: Text("Cancel", style: TextStyle(color: isSigningOut ? Colors.grey.shade300 : Colors.grey)),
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
                      // Top Bar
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
                      
                      // Patient Lists
                      _buildPatientSection("Approved Patients", _approvedPatients, isApproved: true),
                      const SizedBox(height: 20),
                      if (_pendingPatients.isNotEmpty) ...[
                        _buildPatientSection("Pending Requests", _pendingPatients, isPending: true),
                        const SizedBox(height: 20), 
                      ],
                      if (_rejectedPatients.isNotEmpty) ...[
                        _buildPatientSection("Rejected Requests", _rejectedPatients, isRejected: true),
                        const SizedBox(height: 20), 
                      ],
                        
                      const SizedBox(height: 20),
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
    String displayName = _caregiverData?['fullName'] ?? _currentUser?.displayName ?? _currentUser?.email?.split('@').first ?? 'Caregiver';
    final String email = _currentUser?.email ?? 'Loading...';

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
          child: ClipOval(child: _buildDefaultAvatar(displayName, fontSize: 45)),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(displayName, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Color(0xFF003366))),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: () => _showEditNameDialog(displayName),
              child: const Icon(Icons.edit_rounded, size: 18, color: Color(0xFF0061FF)),
            ),
          ],
        ),
        Text(email, style: TextStyle(fontSize: 14, color: Colors.grey.shade600)),
      ],
    );
  }

  Widget _buildDefaultAvatar(String name, {double fontSize = 20}) {
    return Container(
      color: _getAvatarColor(name),
      child: Center(
        child: Text(
          _getInitials(name),
          style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.bold, color: Colors.white),
        ),
      ),
    );
  }

  Widget _buildPatientSection(String title, List<Map<String, dynamic>> patients, {bool isApproved = false, bool isPending = false, bool isRejected = false}) {
    if (patients.isEmpty && !isApproved) return const SizedBox.shrink(); 

    Color headerColor = const Color(0xFF003366);
    if (isPending) headerColor = const Color(0xFFFFB800);
    if (isRejected) headerColor = Colors.redAccent;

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
            children: [
              Icon(
                isApproved ? Icons.check_circle : (isPending ? Icons.access_time_filled : Icons.cancel),
                color: headerColor,
              ),
              const SizedBox(width: 10),
              Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: headerColor)),
            ],
          ),
          const Divider(height: 25),
          
          if (_isLoading)
            const Center(child: Padding(padding: EdgeInsets.all(10), child: CircularProgressIndicator()))
          else if (patients.isEmpty)
            const Padding(padding: EdgeInsets.all(10), child: Text("No patients found.", style: TextStyle(color: Colors.grey)))
          else
            ...patients.map((p) => _buildPatientCard(p, isApproved, isPending, isRejected)),
        ],
      ),
    );
  }

  Widget _buildPatientCard(Map<String, dynamic> patient, bool isApproved, bool isPending, bool isRejected) {
    final displayName = (patient['nickname'] != null && patient['nickname'].toString().isNotEmpty) 
        ? patient['nickname'] 
        : patient['realName'];
    
    final realName = patient['realName'];
    final phone = patient['phoneNumber'];
    final accessCode = patient['accessCode'];

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF9F9F9),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        children: [
          Row(
            children: [
              SizedBox(
                width: 40, height: 40,
                child: ClipOval(child: _buildDefaultAvatar(displayName, fontSize: 16)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(displayName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Color(0xFF003366))),
                    if (patient['nickname'] != null && patient['nickname'].toString().isNotEmpty)
                      Text("($realName)", style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                    Text(patient['email'], style: TextStyle(fontSize: 12, color: Colors.grey.shade500)),
                  ],
                ),
              ),
              if (isApproved)
                Row(
                  children: [
                    InkWell(
                      onTap: () => _showEditPatientDialog(patient),
                      child: const Padding(padding: EdgeInsets.all(4), child: Icon(Icons.edit, size: 20, color: Color(0xFF0061FF))),
                    ),
                    InkWell(
                      onTap: () => _showDeletePatientDialog(patient),
                      child: const Padding(padding: EdgeInsets.all(4), child: Icon(Icons.delete_outline, size: 22, color: Colors.red)),
                    ),
                  ],
                ),
            ],
          ),
          
          if (isApproved) ...[
            const SizedBox(height: 10),
            const Divider(height: 10),
            const SizedBox(height: 5),
            
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (phone != null && phone.toString().isNotEmpty)
                      Row(
                        children: [
                          const Icon(Icons.phone, size: 14, color: Colors.green),
                          const SizedBox(width: 4),
                          Text(phone, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.black87)),
                        ],
                      ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Icon(Icons.key, size: 14, color: Colors.orange),
                        const SizedBox(width: 4),
                        Text("Code: $accessCode", style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.black87)),
                      ],
                    ),
                  ],
                ),
                ElevatedButton.icon(
                  onPressed: () {
                    navigateWithLoading(context, CaregiverHomePage(autoConnectCode: accessCode));
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0061FF),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  icon: const Icon(Icons.medical_services_outlined, size: 16, color: Colors.white),
                  label: const Text("View Record", style: TextStyle(fontSize: 12, color: Colors.white)),
                ),
              ],
            ),
          ],
          
          if (isPending)
            Padding(
              padding: const EdgeInsets.only(top: 8.0),
              child: Text("Waiting for $realName to approve.", style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: Colors.orange)),
            ),
            
          if (isRejected)
             Padding(
              padding: const EdgeInsets.only(top: 8.0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text("Request rejected.", style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: Colors.red)),
                  InkWell(
                    onTap: () => _showDeletePatientDialog(patient), 
                    child: const Text("Dismiss", style: TextStyle(fontSize: 12, color: Colors.red, fontWeight: FontWeight.bold)),
                  )
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBottomNavBar() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.1), blurRadius: 10, offset: const Offset(0, -2))],
      ),
      child: BottomNavigationBar(
        currentIndex: 1, 
        onTap: (index) {
          if (index == 0) {
            navigateWithLoading(context, const CaregiverHomePage());
          } else if (index == 1) {
            return;
          }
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