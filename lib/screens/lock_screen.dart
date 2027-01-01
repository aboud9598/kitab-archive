import 'package:material_ui/material_ui.dart';

import '../services/app_lock_service.dart';

enum LockScreenMode { unlock, setup }

/// Private PIN / biometric lock screen (used for both unlocking and setting a new PIN).
class LockScreen extends StatefulWidget {
  const LockScreen({
    super.key,
    required this.appLockService,
    this.mode = LockScreenMode.unlock,
    this.allowBiometrics = true,
    this.onUnlocked,
  });

  final AppLockService appLockService;
  final LockScreenMode mode;
  final bool allowBiometrics;
  final VoidCallback? onUnlocked;

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  static const int _pinLength = 4;

  String _entered = '';
  String? _firstSetupPin;
  String? _errorText;
  bool _busy = false;
  bool _biometricsAvailable = false;

  @override
  void initState() {
    super.initState();
    if (widget.mode == LockScreenMode.unlock && widget.allowBiometrics) {
      _checkAndTriggerBiometrics();
    }
  }

  Future<void> _checkAndTriggerBiometrics() async {
    final available = await widget.appLockService.canUseBiometrics();
    if (!mounted) return;
    setState(() => _biometricsAvailable = available);
    if (available) {
      await _tryBiometrics();
    }
  }

  Future<void> _tryBiometrics() async {
    if (_busy) return;
    setState(() => _busy = true);
    final ok = await widget.appLockService.authenticateWithBiometrics();
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      widget.onUnlocked?.call();
    }
  }

  void _onDigit(String digit) {
    if (_busy || _entered.length >= _pinLength) return;
    setState(() {
      _errorText = null;
      _entered += digit;
    });
    if (_entered.length == _pinLength) {
      _submitPin();
    }
  }

  void _onBackspace() {
    if (_busy || _entered.isEmpty) return;
    setState(() {
      _errorText = null;
      _entered = _entered.substring(0, _entered.length - 1);
    });
  }

  Future<void> _submitPin() async {
    setState(() => _busy = true);
    if (widget.mode == LockScreenMode.setup) {
      if (_firstSetupPin == null) {
        setState(() {
          _firstSetupPin = _entered;
          _entered = '';
          _busy = false;
        });
        return;
      }
      if (_entered != _firstSetupPin) {
        setState(() {
          _firstSetupPin = null;
          _entered = '';
          _errorText = 'الرمز غير متطابق، حاول من جديد.';
          _busy = false;
        });
        return;
      }
      await widget.appLockService.setPin(_entered);
      if (!mounted) return;
      Navigator.pop(context, true);
      return;
    }

    final ok = await widget.appLockService.verifyPin(_entered);
    if (!mounted) return;
    if (ok) {
      setState(() => _busy = false);
      widget.onUnlocked?.call();
    } else {
      setState(() {
        _entered = '';
        _errorText = 'رمز الدخول غير صحيح.';
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isSetup = widget.mode == LockScreenMode.setup;
    final title = isSetup
        ? (_firstSetupPin == null
            ? 'إنشاء رمز قفل خاص'
            : 'تأكيد رمز القفل')
        : 'أرشيف الكتب الخاص';
    final subtitle = isSetup
        ? (_firstSetupPin == null
            ? 'أدخل رمز PIN من 4 أرقام لحماية كتبك الرسمية'
            : 'أعد إدخال نفس الرمز للتأكيد')
        : 'أدخل رمز الدخول لفتح التطبيق';

    return Scaffold(
      backgroundColor: const Color(0xFF0B3540),
      appBar: isSetup
          ? AppBar(
              backgroundColor: Colors.transparent,
              foregroundColor: Colors.white,
              elevation: 0,
            )
          : null,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.14),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.lock_outline_rounded,
                        size: 32,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 21,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      subtitle,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.8),
                        fontSize: 13.5,
                      ),
                    ),
                    const SizedBox(height: 22),
                    // PIN dots
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List.generate(_pinLength, (index) {
                          final filled = index < _entered.length;
                          return AnimatedContainer(
                            duration: const Duration(milliseconds: 140),
                            margin: const EdgeInsets.symmetric(horizontal: 10),
                            width: 18,
                            height: 18,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: filled
                                  ? Colors.white
                                  : Colors.white.withValues(alpha: 0.2),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.85),
                                width: 1.5,
                              ),
                            ),
                          );
                        }),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 20,
                      child: _errorText == null
                          ? null
                          : Text(
                              _errorText!,
                              style: const TextStyle(
                                color: Color(0xFFFCA5A5),
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                    ),
                    const SizedBox(height: 18),
                    // Keypad
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Column(
                        children: [
                          _buildKeyRow(['1', '2', '3']),
                          const SizedBox(height: 10),
                          _buildKeyRow(['4', '5', '6']),
                          const SizedBox(height: 10),
                          _buildKeyRow(['7', '8', '9']),
                          const SizedBox(height: 10),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              if (!isSetup && _biometricsAvailable)
                                _PadIconButton(
                                  icon: Icons.fingerprint_rounded,
                                  onTap: _tryBiometrics,
                                  tooltip: 'الفتح بالبصمة',
                                )
                              else
                                const SizedBox(width: 68, height: 68),
                              _buildDigitButton('0'),
                              _PadIconButton(
                                icon: Icons.backspace_outlined,
                                onTap: _onBackspace,
                                tooltip: 'مسح',
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildKeyRow(List<String> digits) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: digits.map(_buildDigitButton).toList(),
    );
  }

  Widget _buildDigitButton(String digit) {
    return Material(
      color: Colors.white.withValues(alpha: 0.12),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () => _onDigit(digit),
        child: SizedBox(
          width: 68,
          height: 68,
          child: Center(
            child: Text(
              digit,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 26,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PadIconButton extends StatelessWidget {
  const _PadIconButton({
    required this.icon,
    required this.onTap,
    required this.tooltip,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 74,
            height: 74,
            child: Icon(icon, color: Colors.white, size: 30),
          ),
        ),
      ),
    );
  }
}
