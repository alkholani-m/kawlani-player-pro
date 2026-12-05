import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/services/app_lock_service.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _isAppLocked = false;

  @override
  void initState() {
    super.initState();
    _loadLockState();
  }

  Future<void> _loadLockState() async {
    final enabled = await AppLockService.isLockEnabled();
    if (mounted) setState(() => _isAppLocked = enabled);
  }

  Future<void> _openPortfolio() async {
    final uri = Uri.parse('https://alkawlani.com');
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  void _showSetPinDialog() {
    final controller = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF151B19),
        title: const Text('Set 4-Digit App PIN',
            style: TextStyle(color: Colors.white)),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          maxLength: 4,
          obscureText: true,
          style: const TextStyle(
              color: Colors.white, letterSpacing: 8, fontSize: 22),
          decoration: const InputDecoration(
            hintText: '••••',
            hintStyle: TextStyle(color: Colors.white38),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child:
                const Text('Cancel', style: TextStyle(color: Colors.white60)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF10B981)),
            onPressed: () async {
              if (controller.text.length == 4) {
                await AppLockService.setPin(controller.text);
                if (mounted) setState(() => _isAppLocked = true);
                if (ctx.mounted) Navigator.pop(ctx);
              }
            },
            child:
                const Text('Save PIN', style: TextStyle(color: Colors.black)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'SECURITY & PRIVACY',
          style: TextStyle(
            color: Color(0xFF10B981),
            fontWeight: FontWeight.bold,
            fontSize: 12,
            letterSpacing: 1.1,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
            color: const Color(0xFF151B19),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white10),
          ),
          child: Column(
            children: [
              SwitchListTile(
                activeThumbColor: const Color(0xFF10B981),
                secondary: const Icon(Icons.lock_outline_rounded,
                    color: Color(0xFF10B981)),
                title: const Text('App Lock',
                    style: TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w600)),
                subtitle: const Text(
                  'Protect KAWLANI Player with PIN or Fingerprint',
                  style: TextStyle(color: Colors.white60, fontSize: 12),
                ),
                value: _isAppLocked,
                onChanged: (val) async {
                  if (val) {
                    _showSetPinDialog();
                  } else {
                    await AppLockService.disableLock();
                    setState(() => _isAppLocked = false);
                  }
                },
              ),
              if (_isAppLocked) ...[
                const Divider(height: 1, color: Colors.white10),
                ListTile(
                  leading: const Icon(Icons.password_rounded,
                      color: Color(0xFF10B981)),
                  title: const Text('Change PIN',
                      style: TextStyle(color: Colors.white)),
                  trailing: const Icon(Icons.chevron_right_rounded,
                      color: Colors.white38),
                  onTap: _showSetPinDialog,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 24),
        const Text(
          'PLAYBACK ENGINE',
          style: TextStyle(
            color: Color(0xFF10B981),
            fontWeight: FontWeight.bold,
            fontSize: 12,
            letterSpacing: 1.1,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
            color: const Color(0xFF151B19),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white10),
          ),
          child: const ListTile(
            leading:
                Icon(Icons.memory_rounded, color: Color(0xFF10B981)),
            title: Text('Hardware Acceleration (HW+)',
                style: TextStyle(
                    color: Colors.white, fontWeight: FontWeight.w600)),
            subtitle: Text(
              'libmpv GPU decoding enabled for ultra-fast 4K/MKV playback',
              style: TextStyle(color: Colors.white60, fontSize: 12),
            ),
          ),
        ),
        const SizedBox(height: 24),
        const Text(
          'ABOUT DEVELOPER',
          style: TextStyle(
            color: Color(0xFF10B981),
            fontWeight: FontWeight.bold,
            fontSize: 12,
            letterSpacing: 1.1,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: const Color(0xFF151B19),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
                color: const Color(0xFF10B981).withValues(alpha: 0.35)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(Icons.code_rounded,
                        color: Color(0xFF10B981), size: 28),
                  ),
                  const SizedBox(width: 14),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'MOHAMMED ALKAWLANI',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            letterSpacing: 0.5,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'Full-Stack Web & Flutter Developer',
                          style: TextStyle(color: Colors.white70, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Text(
                'KAWLANI Player is crafted for ultra-fast local video and audio playback with hardware acceleration, gesture controls, picture-in-picture mode, and built-in privacy lock.',
                style: TextStyle(
                    color: Colors.white60, fontSize: 13, height: 1.5),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _openPortfolio,
                  icon: const Icon(Icons.language_rounded, size: 20),
                  label: const Text(
                    'Visit Official Website (alkawlani.com)',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
