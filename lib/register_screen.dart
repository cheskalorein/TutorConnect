import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart'; // Import Firestore
import 'dart:io' show Platform; // Import Platform to detect OS
import 'dashboard_screen.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  bool _isLoading = false;
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  String _selectedRole = 'Student'; // Default role
  bool _showVerification = false;
  String _generatedCode = '';
  
  // Controllers
  final _nameController = TextEditingController(); // Controller for Full Name
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _teacherCodeController = TextEditingController();

  Future<void> _handleRegister() async {
    // If we are in verification mode, validation was already done.
    // If we are in normal mode (Student), we need to validate.
    if (_showVerification || _formKey.currentState!.validate()) {
      setState(() => _isLoading = true);
      
      try {
        // 1. Create Authentication User
        debugPrint('Creating user...');
        final userCredential = await FirebaseAuth.instance.createUserWithEmailAndPassword(
          email: _emailController.text.trim(),
          password: _passwordController.text.trim(),
        ).timeout(const Duration(seconds: 15), onTimeout: () {
          throw TimeoutException("Auth creation timed out. Check internet connection.");
        });

        // 2. Update Display Name in Auth (Optional, but good for redundancy)
        await userCredential.user?.updateDisplayName(_nameController.text.trim());

        // 3. Send Email Verification
        await userCredential.user?.sendEmailVerification();

        // 4. Store Full Name and other details in Firestore
        // This is the critical part that fixes your issue
        debugPrint('Saving to Firestore...');
        
        final String role = _selectedRole.toUpperCase();
        final Map<String, dynamic> userData = {
          'fullName': _nameController.text.trim(),
          'email': _emailController.text.trim(),
          'createdAt': FieldValue.serverTimestamp(),
          'role': role,
        };

        // Save to master 'users' collection (keeps Dashboard working)
        await FirebaseFirestore.instance.collection('users').doc(userCredential.user!.uid).set(userData);

        // Save to separated collection ('students' or 'tutors')
        await FirebaseFirestore.instance.collection(role == 'TUTOR' ? 'tutors' : 'students').doc(userCredential.user!.uid).set(userData).timeout(const Duration(seconds: 15), onTimeout: () {
          throw TimeoutException("Firestore save timed out. Check database rules or connection.");
        });

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Registration successful! Please check your email to verify.')),
          );
          // Navigate to Dashboard and remove back stack
          Navigator.of(context).pushAndRemoveUntil(
            MaterialPageRoute(builder: (_) => const DashboardScreen()),
            (route) => false,
          );
        }
      } on FirebaseAuthException catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(e.message ?? 'Registration failed')),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('An error occurred: $e')),
          );
        }
      } finally {
        if (mounted) setState(() => _isLoading = false);
      }
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _teacherCodeController.dispose();
    super.dispose();
  }

  Future<void> _onRegisterPressed() async {
    if (_formKey.currentState!.validate()) {
      if (_selectedRole == 'Tutor') {
        // Generate a random 6-digit code
        final code = (100000 + Random.secure().nextInt(900000)).toString();
        debugPrint('VERIFICATION CODE: $code');
        
        setState(() => _isLoading = true);

        // Call Node.js Backend to send email
        // Call EmailJS API to send email (No backend required)
        try {
          // TODO: Replace these with your actual keys from EmailJS dashboard
          const serviceId = 'service_ka4of6f';
          const templateId = 'template_jqxgjr8';
          const userId = 'RPD1xL5thBNXjtoUM'; // Found in Account > API Keys
          
          final response = await http.post(
            Uri.parse('https://api.emailjs.com/api/v1.0/email/send'),
            headers: {
              'origin': 'http://localhost',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'service_id': serviceId,
              'template_id': templateId,
              'user_id': userId,
              'template_params': {
                'from_name': 'TutorConnect',
                'to_email': _emailController.text.trim(),
                'email': _emailController.text.trim(),
                'reply_to': _emailController.text.trim(),
                'to_name': _nameController.text.trim(),
                'code': code,
                'message': code, // Fallback if template uses {{message}}
                'otp': code,     // Fallback if template uses {{otp}}
                'passcode': code, // Matches your template variable {{passcode}}
                'verification_code': code,
                'time': '15 minutes',
              },
            }),
          );

          if (response.statusCode != 200) {
            debugPrint('EMAILJS ERROR: ${response.statusCode} - ${response.body}');
          } else {
            debugPrint('✅ EMAIL SENT SUCCESSFULLY - Check your inbox or spam folder');
          }
        } catch (e) {
          debugPrint('Failed to send email via EmailJS: $e');
          // We continue anyway so you can still test the app even if the server is off
        }

        setState(() {
          _isLoading = false;
          _generatedCode = code;
          _showVerification = true;
          _teacherCodeController.clear();
        });
      } else {
        _handleRegister();
      }
    }
  }

  Future<void> _verifyAndRegister() async {
    if (_teacherCodeController.text.trim() != _generatedCode) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Incorrect security code. Please try again.')),
      );
      return;
    }
    await _handleRegister();
  }

  @override
  Widget build(BuildContext context) {
    if (_showVerification) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Verify Tutor Access'),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => setState(() => _showVerification = false),
          ),
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.security, size: 64, color: Colors.blue),
                const SizedBox(height: 24),
                const Text(
                  'Security Verification',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                Text(
                  'A verification code has been sent to ${_emailController.text}.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 16),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Please enter the code below to verify your Tutor account.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, color: Colors.grey),
                ),
                const SizedBox(height: 32),
                TextFormField(
                  controller: _teacherCodeController,
                  decoration: const InputDecoration(
                    labelText: 'Enter Security Code',
                    prefixIcon: Icon(Icons.lock_outline),
                    border: OutlineInputBorder(),
                  ),
                  keyboardType: TextInputType.number,
                ),
                const SizedBox(height: 24),
                ElevatedButton(
                  onPressed: _isLoading ? null : _verifyAndRegister,
                  style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
                  child: _isLoading
                      ? const SizedBox(height: 24, width: 24, child: CircularProgressIndicator(strokeWidth: 2.5))
                      : const Text('VERIFY & REGISTER'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text("Create Account")),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24.0),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.person_add_outlined, size: 56, color: Color(0xFFD32F2F)),
                  const SizedBox(height: 24),
                  Text(
                    'Join Tutor Connect',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  const SizedBox(height: 32),

                  // Full Name Field
                  TextFormField(
                    controller: _nameController,
                    decoration: const InputDecoration(
                      labelText: 'Full Name',
                      prefixIcon: Icon(Icons.person_outline),
                    ),
                    textInputAction: TextInputAction.next,
                    validator: (value) {
                      if (value == null || value.isEmpty) return 'Please enter your full name';
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),

                  // Email Field
                  TextFormField(
                    controller: _emailController,
                    decoration: const InputDecoration(
                      labelText: 'Email Address',
                      prefixIcon: Icon(Icons.email_outlined),
                    ),
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    validator: (value) {
                      if (value == null || value.isEmpty) return 'Please enter your email';
                      if (!value.contains('@')) return 'Please enter a valid email';
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),

                  // Password Field
                  TextFormField(
                    controller: _passwordController,
                    obscureText: _obscurePassword,
                    decoration: InputDecoration(
                      labelText: 'Password',
                      prefixIcon: const Icon(Icons.lock_outline),
                      suffixIcon: IconButton(
                        icon: Icon(_obscurePassword ? Icons.visibility_off : Icons.visibility),
                        onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                      ),
                    ),
                    textInputAction: TextInputAction.next,
                    validator: (value) {
                      if (value == null || value.isEmpty) return 'Please enter a password';
                      if (value.length < 6) return 'Password must be at least 6 characters';
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),

                  // Confirm Password Field
                  TextFormField(
                    controller: _confirmPasswordController,
                    obscureText: _obscureConfirmPassword,
                    decoration: InputDecoration(
                      labelText: 'Confirm Password',
                      prefixIcon: const Icon(Icons.lock_outline),
                      suffixIcon: IconButton(
                        icon: Icon(_obscureConfirmPassword ? Icons.visibility_off : Icons.visibility),
                        onPressed: () => setState(() => _obscureConfirmPassword = !_obscureConfirmPassword),
                      ),
                    ),
                    textInputAction: TextInputAction.done,
                    onFieldSubmitted: (_) => _handleRegister(),
                    validator: (value) {
                      if (value != _passwordController.text) return 'Passwords do not match';
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),

                  // Role Selection
                  DropdownButtonFormField<String>(
                    initialValue: _selectedRole,
                    decoration: const InputDecoration(
                      labelText: 'I am a...',
                      prefixIcon: Icon(Icons.school_outlined),
                    ),
                    items: ['Student', 'Tutor'].map((role) {
                      return DropdownMenuItem(value: role, child: Text(role));
                    }).toList(),
                    onChanged: (value) => setState(() => _selectedRole = value!),
                  ),
                  const SizedBox(height: 16),

                  ElevatedButton(
                    onPressed: _isLoading ? null : _onRegisterPressed,
                    child: _isLoading
                        ? const SizedBox(
                            height: 24,
                            width: 24,
                            child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                          )
                        : Text(_selectedRole == 'Tutor' ? 'NEXT' : 'REGISTER'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}