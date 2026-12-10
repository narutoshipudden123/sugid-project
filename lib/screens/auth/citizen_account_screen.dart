import 'dart:async';

import 'package:flutter/material.dart';
import 'package:pinput/pinput.dart';
import 'package:provider/provider.dart';

import '../../config/constants.dart';
import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../utils/security_validators.dart';

enum _AccountMode {
  signIn,
  signUpPhone,
  signUpDetails,
  resetPasswordPhone,
  resetPasswordCode,
  resetPasswordNew,
}

enum CitizenAccountStart { signIn, signUp, resetPassword }

class CitizenAccountScreen extends StatefulWidget {
  const CitizenAccountScreen({
    super.key,
    this.start = CitizenAccountStart.signIn,
  });

  final CitizenAccountStart start;

  @override
  State<CitizenAccountScreen> createState() => _CitizenAccountScreenState();
}

class _CitizenAccountScreenState extends State<CitizenAccountScreen> {
  final _phoneController = TextEditingController();
  final _codeController = TextEditingController();
  final _nameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  late _AccountMode _mode = switch (widget.start) {
    CitizenAccountStart.signUp => _AccountMode.signUpPhone,
    CitizenAccountStart.resetPassword => _AccountMode.resetPasswordPhone,
    CitizenAccountStart.signIn => _AccountMode.signIn,
  };
  String _barangay = AppConstants.barangays.first;
  bool _codeSent = false;
  bool _phoneVerified = false;
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  AuthProvider? _authProvider;
  int _uiOperationToken = 0;
  bool _otpOperationInFlight = false;
  bool _isHandlingBackExit = false;

  bool get _isInOtpMode =>
      _mode == _AccountMode.signUpPhone ||
      _mode == _AccountMode.signUpDetails ||
      _mode == _AccountMode.resetPasswordPhone ||
      _mode == _AccountMode.resetPasswordCode ||
      _mode == _AccountMode.resetPasswordNew;

  bool get _hasActiveOtpFlow =>
      _isInOtpMode && (_codeSent || _phoneVerified || _otpOperationInFlight);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _authProvider = context.read<AuthProvider>();
  }

  Future<void> _cancelActiveOtpFlow() async {
    _uiOperationToken++;
    _otpOperationInFlight = false;
    final auth = _authProvider;
    if (auth == null) return;
    await auth.cancelCitizenOtpSession();
  }

  Future<void> _handleBackNavigation() async {
    if (_isHandlingBackExit) return;
    _isHandlingBackExit = true;
    try {
      if (_hasActiveOtpFlow) {
        await _cancelActiveOtpFlow();
        if (!mounted) return;
        setState(() {
          _codeSent = false;
          _phoneVerified = false;
          _codeController.clear();
        });
      }
      if (!mounted) return;
      final navigator = Navigator.of(context);
      if (navigator.canPop()) {
        navigator.pop();
      }
    } finally {
      _isHandlingBackExit = false;
    }
  }

  @override
  void dispose() {
    _uiOperationToken++;
    _otpOperationInFlight = false;
    final auth = _authProvider;
    if (auth != null) {
      unawaited(auth.cancelCitizenOtpSession());
    }
    _phoneController.dispose();
    _codeController.dispose();
    _nameController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  void _showMessage(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? const Color(0xFFDC2626) : const Color(0xFF047857),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _sendCode({required bool isReset}) async {
    final phone = _phoneController.text.trim();
    if (phone.isEmpty) {
      _showMessage('Enter your Philippine mobile number.', isError: true);
      return;
    }

    if (!SecurityValidators.isValidPhMobile(phone)) {
      _showMessage(
        'Enter a valid Philippine mobile number (e.g., 0917 123 4567).',
        isError: true,
      );
      return;
    }

    final auth = _authProvider ?? context.read<AuthProvider>();
    final token = ++_uiOperationToken;
    setState(() => _otpOperationInFlight = true);
    try {
      final sent = isReset
          ? await auth.sendCitizenPasswordResetCode(phone)
          : await auth.sendCitizenPhoneVerification(phone);

      if (!mounted || token != _uiOperationToken) return;
      if (!sent) {
        _showMessage(
          auth.errorMessage ?? 'Could not send a verification code.',
          isError: true,
        );
        return;
      }

      if (auth.hasInstantCitizenPhoneVerification) {
        final verified = isReset
            ? await auth.verifyCitizenPhoneForPasswordReset(
                phoneNumber: phone,
                verificationCode: '',
              )
            : await auth.verifyCitizenPhoneForSignUp(
                phoneNumber: phone,
                verificationCode: '',
              );
        if (!mounted || token != _uiOperationToken) return;
        if (verified) {
          setState(() {
            _phoneVerified = true;
            _mode = isReset
                ? _AccountMode.resetPasswordNew
                : _AccountMode.signUpDetails;
            _codeController.clear();
          });
          _showMessage('Phone number verified automatically.');
          return;
        }
      }

      setState(() {
        _codeSent = true;
        _codeController.clear();
      });
      _showMessage('Verification code sent via SMS to your phone.');
    } finally {
      if (token == _uiOperationToken) {
        if (mounted) {
          setState(() => _otpOperationInFlight = false);
        } else {
          _otpOperationInFlight = false;
        }
      }
    }
  }

  Future<void> _verifyPhone({required bool isReset}) async {
    if (!RegExp(r'^\d{6}$').hasMatch(_codeController.text.trim())) {
      _showMessage('Enter the 6-digit verification code.', isError: true);
      return;
    }

    final auth = _authProvider ?? context.read<AuthProvider>();
    final token = ++_uiOperationToken;
    setState(() => _otpOperationInFlight = true);
    try {
      final verified = isReset
          ? await auth.verifyCitizenPhoneForPasswordReset(
              phoneNumber: _phoneController.text.trim(),
              verificationCode: _codeController.text.trim(),
            )
          : await auth.verifyCitizenPhoneForSignUp(
              phoneNumber: _phoneController.text.trim(),
              verificationCode: _codeController.text.trim(),
            );

      if (!mounted || token != _uiOperationToken) return;
      if (!verified) {
        _showMessage(
          auth.errorMessage ?? 'Phone verification failed.',
          isError: true,
        );
        return;
      }

      setState(() => _phoneVerified = true);
      if (!isReset) {
        setState(() => _mode = _AccountMode.signUpDetails);
      } else {
        setState(() => _mode = _AccountMode.resetPasswordNew);
      }
    } finally {
      if (token == _uiOperationToken) {
        if (mounted) {
          setState(() => _otpOperationInFlight = false);
        } else {
          _otpOperationInFlight = false;
        }
      }
    }
  }

  Future<void> _completeSignUp() async {
    final nameValidation = SecurityValidators.validateName(
      _nameController.text.trim(),
    );
    if (!nameValidation.isValid) {
      _showMessage(nameValidation.firstError, isError: true);
      return;
    }

    final pwdValidation = SecurityValidators.validatePassword(
      _passwordController.text,
    );
    if (!pwdValidation.isValid) {
      _showMessage(pwdValidation.firstError, isError: true);
      return;
    }

    if (_passwordController.text != _confirmPasswordController.text) {
      _showMessage('The passwords do not match.', isError: true);
      return;
    }

    final auth = context.read<AuthProvider>();
    final completed = await auth.completeCitizenSignUp(
      fullName: nameValidation.sanitized,
      barangay: _barangay,
      password: _passwordController.text,
    );

    if (!mounted) return;
    if (!completed) {
      _showMessage(
        auth.errorMessage ?? 'Could not create your account.',
        isError: true,
      );
      return;
    }

    _passwordController.clear();
    _confirmPasswordController.clear();
    setState(() {
      _mode = _AccountMode.signIn;
      _codeSent = false;
      _phoneVerified = false;
      _codeController.clear();
      _nameController.clear();
    });
    _showMessage('Account created. Sign in with your phone number and password.');

    if (mounted) {
      Navigator.of(context)
          .pushNamedAndRemoveUntil('/citizen/login', (route) => false);
    }
  }

  Future<void> _resetPassword() async {
    final pwdValidation = SecurityValidators.validatePassword(
      _passwordController.text,
    );
    if (!pwdValidation.isValid) {
      _showMessage(pwdValidation.firstError, isError: true);
      return;
    }
    if (_passwordController.text != _confirmPasswordController.text) {
      _showMessage('The passwords do not match.', isError: true);
      return;
    }

    final auth = context.read<AuthProvider>();
    final reset = await auth.completeCitizenPasswordReset(
      newPassword: _passwordController.text,
    );

    if (!mounted) return;
    if (!reset) {
      _showMessage(
        auth.errorMessage ?? 'Could not reset your password. Try again.',
        isError: true,
      );
      return;
    }

    _passwordController.clear();
    _confirmPasswordController.clear();
    setState(() {
      _mode = _AccountMode.signIn;
      _codeSent = false;
      _phoneVerified = false;
      _codeController.clear();
    });
    _showMessage(
      'Password updated. Sign in with your mobile number and new password.',
    );
  }

  void _changeMode(_AccountMode mode) {
    _uiOperationToken++;
    _otpOperationInFlight = false;
    final auth = _authProvider ?? context.read<AuthProvider>();
    if ((_mode == _AccountMode.resetPasswordPhone ||
            _mode == _AccountMode.resetPasswordCode ||
            _mode == _AccountMode.resetPasswordNew) &&
        mode != _AccountMode.resetPasswordPhone &&
        mode != _AccountMode.resetPasswordCode &&
        mode != _AccountMode.resetPasswordNew) {
      unawaited(auth.cancelCitizenPasswordReset());
    }
    if ((_mode == _AccountMode.signUpPhone ||
            _mode == _AccountMode.signUpDetails) &&
        mode != _AccountMode.signUpPhone &&
        mode != _AccountMode.signUpDetails) {
      unawaited(auth.cancelCitizenSignUp());
    }
    setState(() {
      _mode = mode;
      _codeSent = false;
      _phoneVerified = false;
      _codeController.clear();
      _passwordController.clear();
      _confirmPasswordController.clear();
      _nameController.clear();
    });
    auth.clearError();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final isSignUp =
        _mode == _AccountMode.signUpPhone ||
        _mode == _AccountMode.signUpDetails;
    final isReset =
        _mode == _AccountMode.resetPasswordPhone ||
        _mode == _AccountMode.resetPasswordCode ||
        _mode == _AccountMode.resetPasswordNew;
    final isSignIn = _mode == _AccountMode.signIn;

    String title;
    String subtitle;
    if (isSignIn) {
      title = 'Citizen sign in';
      subtitle = 'Sign in using your mobile number and password.';
    } else if (_mode == _AccountMode.signUpPhone) {
      title = 'Create citizen account';
      subtitle = 'Verify your phone number to start registration.';
    } else if (_mode == _AccountMode.signUpDetails) {
      title = 'Complete your account';
      subtitle = 'Phone verified. Enter your details to finish.';
    } else if (_mode == _AccountMode.resetPasswordPhone) {
      title = 'Reset password';
      subtitle = 'Verify your phone number to choose a new password.';
    } else if (_mode == _AccountMode.resetPasswordCode) {
      title = 'Reset password';
      subtitle = 'Enter the verification code sent to your phone.';
    } else if (_mode == _AccountMode.resetPasswordNew) {
      title = 'New password';
      subtitle = 'Set your new password.';
    } else {
      title = 'Citizen account';
      subtitle = '';
    }

    return PopScope(
      canPop: !_hasActiveOtpFlow,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          unawaited(_handleBackNavigation());
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFF8FAFC),
        appBar: AppBar(
          title: Text(
            isSignUp
                ? 'Create Account'
                : isReset
                ? 'Reset Password'
                : 'Sign In',
          ),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => unawaited(_handleBackNavigation()),
          ),
        ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      title,
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Text(subtitle),
                    const SizedBox(height: 20),

                    if (isSignIn) ...[
                      _phoneField(),
                      const SizedBox(height: 12),
                      _passwordField(
                        'Password',
                        _passwordController,
                        obscure: true,
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: () =>
                              _changeMode(_AccountMode.resetPasswordPhone),
                          child: const Text('Forgot password?'),
                        ),
                      ),
                      _actionButton(
                        label: 'Sign in',
                        onPressed: _signIn,
                        loading: auth.isLoading,
                      ),
                      const SizedBox(height: 12),
                      TextButton(
                        onPressed: () => _changeMode(_AccountMode.signUpPhone),
                        child: const Text('New to SUGID? Create an account'),
                      ),
                    ] else if (_mode == _AccountMode.signUpPhone) ...[
                      _phoneField(enabled: !_phoneVerified),
                      if (_codeSent) ...[
                        const SizedBox(height: 12),
                        _codeField(),
                        const SizedBox(height: 20),
                        _actionButton(
                          label: 'Verify phone number',
                          onPressed: () => _verifyPhone(isReset: false),
                          loading: auth.isLoading,
                        ),
                        TextButton(
                          onPressed: auth.isLoading
                              ? null
                              : () => setState(() {
                                  _codeSent = false;
                                  _codeController.clear();
                                }),
                          child: const Text(
                            'Change number or request a new code',
                          ),
                        ),
                      ] else ...[
                        const SizedBox(height: 20),
                        _actionButton(
                          label: 'Send verification code',
                          onPressed: () => _sendCode(isReset: false),
                          loading: auth.isLoading,
                        ),
                      ],
                      TextButton(
                        onPressed: () => _changeMode(_AccountMode.signIn),
                        child: const Text('Back to sign in'),
                      ),
                    ] else if (_mode == _AccountMode.signUpDetails) ...[
                      _verifiedNote(
                        'Phone verified: ${_phoneController.text.trim()}',
                      ),
                      const SizedBox(height: 16),
                      _nameField(),
                      const SizedBox(height: 12),
                      _barangayField(),
                      const SizedBox(height: 12),
                      _passwordField(
                        'Create password',
                        _passwordController,
                        obscure: true,
                      ),
                      const SizedBox(height: 12),
                      _passwordField(
                        'Confirm password',
                        _confirmPasswordController,
                        obscure: true,
                      ),
                      const SizedBox(height: 20),
                      _actionButton(
                        label: 'Create account',
                        onPressed: _completeSignUp,
                        loading: auth.isLoading,
                      ),
                      TextButton(
                        onPressed: () => _changeMode(_AccountMode.signIn),
                        child: const Text('Back to sign in'),
                      ),
                    ] else if (_mode == _AccountMode.resetPasswordPhone) ...[
                      _phoneField(),
                      if (_codeSent) ...[
                        const SizedBox(height: 12),
                        _codeField(),
                        const SizedBox(height: 20),
                        _actionButton(
                          label: 'Verify code',
                          onPressed: () => _verifyPhone(isReset: true),
                          loading: auth.isLoading,
                        ),
                        TextButton(
                          onPressed: auth.isLoading
                              ? null
                              : () => setState(() {
                                  _codeSent = false;
                                  _codeController.clear();
                                }),
                          child: const Text(
                            'Change number or request a new code',
                          ),
                        ),
                      ] else ...[
                        const SizedBox(height: 20),
                        _actionButton(
                          label: 'Send verification code',
                          onPressed: () => _sendCode(isReset: true),
                          loading: auth.isLoading,
                        ),
                      ],
                      TextButton(
                        onPressed: () => _changeMode(_AccountMode.signIn),
                        child: const Text('Back to sign in'),
                      ),
                    ] else if (_mode == _AccountMode.resetPasswordNew) ...[
                      _verifiedNote(
                        'Code verified for: ${_phoneController.text.trim()}',
                      ),
                      const SizedBox(height: 16),
                      _passwordField(
                        'New password',
                        _passwordController,
                        obscure: true,
                      ),
                      const SizedBox(height: 12),
                      _passwordField(
                        'Confirm new password',
                        _confirmPasswordController,
                        obscure: true,
                      ),
                      const SizedBox(height: 20),
                      _actionButton(
                        label: 'Reset password',
                        onPressed: _resetPassword,
                        loading: auth.isLoading,
                      ),
                      TextButton(
                        onPressed: () => _changeMode(_AccountMode.signIn),
                        child: const Text('Back to sign in'),
                      ),
                    ],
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

  Widget _verifiedNote(String text) {
    return Row(
      children: [
        const ExcludeSemantics(
          child: Icon(
            Icons.check_circle_rounded,
            color: Color(0xFF047857),
            size: 18,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              color: Color(0xFF047857),
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  Widget _phoneField({bool enabled = true}) {
    return TextField(
      controller: _phoneController,
      enabled: enabled,
      keyboardType: TextInputType.phone,
      decoration: const InputDecoration(
        labelText: 'Philippine mobile number',
        hintText: '0917 123 4567',
        prefixIcon: Icon(Icons.phone_android),
      ),
    );
  }

  Widget _codeField() {
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 8.0;
        final boxWidth = ((constraints.maxWidth - (gap * 5)) / 6)
            .clamp(36.0, 52.0);
        final defaultPinTheme = PinTheme(
          width: boxWidth,
          height: 52,
          textStyle: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: Color(0xFF0F172A),
          ),
          decoration: BoxDecoration(
            color: const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
        );
        final focusedPinTheme = defaultPinTheme.copyDecorationWith(
          border: Border.all(color: const Color(0xFF0066FF), width: 1.5),
          color: const Color(0xFFFFFFFF),
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '6-digit verification code',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            Pinput(
              length: 6,
              controller: _codeController,
              keyboardType: TextInputType.number,
              defaultPinTheme: defaultPinTheme,
              focusedPinTheme: focusedPinTheme,
              separatorBuilder: (_) => const SizedBox(width: gap),
              hapticFeedbackType: HapticFeedbackType.lightImpact,
            ),
          ],
        );
      },
    );
  }

  Widget _nameField() {
    return TextField(
      controller: _nameController,
      textCapitalization: TextCapitalization.words,
      decoration: const InputDecoration(
        labelText: 'Full name',
        prefixIcon: Icon(Icons.person_outline),
      ),
    );
  }

  Widget _barangayField() {
    return DropdownButtonFormField<String>(
      initialValue: _barangay,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Barangay',
        prefixIcon: Icon(Icons.location_on_outlined),
      ),
      items: AppConstants.barangays
          .map(
            (barangay) => DropdownMenuItem(
              value: barangay,
              child: Text(
                barangay,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          )
          .toList(),
      onChanged: (value) {
        if (value != null) {
          setState(() => _barangay = value);
        }
      },
    );
  }

  Widget _passwordField(
    String label,
    TextEditingController controller, {
    required bool obscure,
  }) {
    final isPassword = controller == _passwordController;
    final isConfirm = controller == _confirmPasswordController;
    final obscureText =
        obscure && (isPassword ? _obscurePassword : _obscureConfirmPassword);
    void onToggle() => setState(() {
      if (isPassword) {
        _obscurePassword = !_obscurePassword;
      } else if (isConfirm) {
        _obscureConfirmPassword = !_obscureConfirmPassword;
      }
    });

    return TextField(
      controller: controller,
      obscureText: obscureText,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: const Icon(Icons.lock_outline),
        suffixIcon: obscure
            ? IconButton(
                icon: Icon(
                  obscureText
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  color: const Color(0xFF64748B),
                ),
                onPressed: onToggle,
              )
            : null,
      ),
    );
  }

  Widget _actionButton({
    required String label,
    required Future<void> Function() onPressed,
    required bool loading,
  }) {
    return SizedBox(
      height: 48,
      child: ElevatedButton(
        onPressed: loading ? null : onPressed,
        child: loading
            ? const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Text(label),
      ),
    );
  }

  Future<void> _signIn() async {
    final phoneNumber = _phoneController.text.trim();
    if (phoneNumber.isEmpty ||
        !SecurityValidators.isValidPhMobile(phoneNumber)) {
      _showMessage(
        'Enter a valid Philippine mobile number (e.g., 0917 123 4567).',
        isError: true,
      );
      return;
    }
    if (_passwordController.text.isEmpty) {
      _showMessage('Enter your password.', isError: true);
      return;
    }
    final auth = context.read<AuthProvider>();
    final signedIn = await auth.loginCitizenWithPhonePassword(
      phoneNumber: phoneNumber,
      password: _passwordController.text,
    );
    if (!mounted) return;
    if (!signedIn) {
      _showMessage(auth.errorMessage ?? 'Sign-in failed.', isError: true);
      return;
    }
    Navigator.of(context).pushNamedAndRemoveUntil('/citizen', (route) => false);
  }
}
