import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../cloud.dart';
import '../password_policy.dart';
import '../password_reset_service.dart';
import '../state.dart';
import 'common.dart';
import 'shell.dart';

// ---------- util navigasi ----------
void _toShell(BuildContext c) => Navigator.pushAndRemoveUntil(c, MaterialPageRoute(builder: (_) => const Shell()), (r) => false);
void toLogin(BuildContext c) => Navigator.pushAndRemoveUntil(c, MaterialPageRoute(builder: (_) => const LoginPage()), (r) => false);
void _toRegister(BuildContext c) => Navigator.pushAndRemoveUntil(c, MaterialPageRoute(builder: (_) => const RegisterPage()), (r) => false);
void _snack(BuildContext c, String t, {int sec = 4}) => ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(t), duration: Duration(seconds: sec)));
final _emailRe = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

// ---------- komponen ----------
class AuthScaffold extends StatelessWidget {
  final Widget card;
  final bool logo;
  const AuthScaffold({super.key, required this.card, this.logo = true});
  /// Isi selalu dimuatkan ke satu layar (diperkecil bila perlu) sehingga tidak perlu di-scroll.
  /// Scroll hanya aktif saat keyboard terbuka agar kolom isian tidak tertutup keyboard.
  @override
  Widget build(BuildContext context) {
    final kb = MediaQuery.of(context).viewInsets.bottom;
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: Stack(fit: StackFit.expand, children: [
        gradientBox(const [Color(0xFFB4CC85), Color(0xFFC3D898), Color(0xFF9CB86A)]),
        const LandingArt(faded: true),
        SafeArea(
          child: LayoutBuilder(
            builder: (_, c) => SingleChildScrollView(
              physics: kb > 0 ? const ClampingScrollPhysics() : const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.only(bottom: kb),
              child: SizedBox(
                height: c.maxHeight,
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: SizedBox(
                      width: c.maxWidth,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          if (logo) Padding(padding: const EdgeInsets.only(bottom: 14), child: Opacity(opacity: .75, child: Image.asset('assets/images/logo.png', width: 200, errorBuilder: (_, __, ___) => const Text('AgroLens', style: TextStyle(fontSize: 32, fontWeight: FontWeight.w900, color: Color(0xFF8DA84F)))))),
                          card,
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

class AuthCard extends StatelessWidget {
  final List<Widget> children;
  const AuthCard(this.children, {super.key});
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 22),
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 18),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(.93),
          borderRadius: BorderRadius.circular(36),
          boxShadow: const [BoxShadow(color: Color(0x66507A3A), offset: Offset(0, 6))],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: children),
      );
}

Widget authTitle(String t, String s) => Column(children: [
      Text(t, textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: Color(0xFF16361F))),
      const SizedBox(height: 6),
      Text(s, textAlign: TextAlign.center, style: const TextStyle(color: Colors.black54, fontSize: 14)),
      const SizedBox(height: 14),
    ]);

class AuthField extends StatelessWidget {
  final String label, hint;
  final IconData icon;
  final TextEditingController ctrl;
  final bool obscure;
  final TextInputType? type;
  final Widget? suffix;
  final ValueChanged<String>? onChanged;
  const AuthField(this.label, this.hint, this.icon, this.ctrl, {super.key, this.obscure = false, this.type, this.suffix, this.onChanged});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: Color(0xFF16361F)))),
          TextField(
            controller: ctrl, obscureText: obscure, keyboardType: type, onChanged: onChanged,
            decoration: InputDecoration(
              hintText: hint, hintStyle: const TextStyle(color: Colors.black38),
              prefixIcon: Icon(icon, color: const Color(0xFF16361F)), suffixIcon: suffix,
              filled: true, fillColor: Colors.white, contentPadding: const EdgeInsets.symmetric(vertical: 15),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: const BorderSide(color: Color(0xFFDDE8C8))),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: const BorderSide(color: kGreen, width: 1.5)),
            ),
          ),
        ]),
      );
}

class DarkButton extends StatelessWidget {
  final String text;
  final IconData? icon;
  final VoidCallback onTap;
  const DarkButton(this.text, this.onTap, {super.key, this.icon});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: 52, width: double.infinity, alignment: Alignment.center,
          decoration: BoxDecoration(color: const Color(0xFF1E4D2B), borderRadius: BorderRadius.circular(20), boxShadow: const [BoxShadow(color: Color(0x66000000), offset: Offset(0, 4))]),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(text, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 17)),
            if (icon != null) ...[const SizedBox(width: 12), Icon(icon, color: Colors.white, size: 22)],
          ]),
        ),
      );
}

class GoogleButton extends StatelessWidget {
  final String text;
  final VoidCallback onTap;
  const GoogleButton(this.text, this.onTap, {super.key});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: 50, width: double.infinity,
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: const Color(0xFFDDE8C8))),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Text('G', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: Color(0xFF4285F4))),
            const SizedBox(width: 30),
            Text(text, style: const TextStyle(fontSize: 15, color: Color(0xFF16361F))),
          ]),
        ),
      );
}

Widget orDivider() => const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('ATAU', style: TextStyle(color: Colors.black45, fontWeight: FontWeight.w700, fontSize: 12)));
Widget errText(String? e) => e == null ? const SizedBox(height: 4) : Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(e, style: const TextStyle(color: Colors.red, fontSize: 13)));

bool _googleBusy = false;

Future<void> _google(BuildContext c) async {
  if (_googleBusy) return;
  _googleBusy = true;
  final err = await app.googleSignIn();
  _googleBusy = false;
  if (!c.mounted) return;
  if (err != null) return _snack(c, err, sec: 6);
  if (!useFirebase) _snack(c, 'Simulasi Google: akun lokal dibuat (versi web).');
  _toShell(c);
}

// ---------- Login ----------
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final id = TextEditingController(), pw = TextEditingController();
  String? err;
  bool busy = false;
  @override
  void dispose() {
    id.dispose();
    pw.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (busy) return;
    if (id.text.trim().isEmpty || pw.text.isEmpty) return setState(() => err = useFirebase ? 'Isi email dan kata sandi.' : 'Isi email/no. ponsel dan kata sandi.');
    setState(() {
      busy = true;
      err = null;
    });
    final e = await app.login(id.text, pw.text);
    if (!mounted) return;
    setState(() => busy = false);
    if (e != null) return setState(() => err = e);
    _toShell(context);
  }

  @override
  Widget build(BuildContext context) => AuthScaffold(
        card: AuthCard([
          authTitle('Selamat Datang Kembali', 'Lanjutkan pemantauan kondisi padi Anda.'),
          AuthField(useFirebase ? 'Email' : 'Email / No. Ponsel', useFirebase ? 'contoh@email.com' : 'Masukkan akun Anda', Icons.person_outline, id, type: TextInputType.emailAddress),
          AuthField('Kata Sandi', '••••••••', Icons.lock_outline, pw, obscure: true),
          Align(alignment: Alignment.centerRight, child: GestureDetector(onTap: () => go(context, const ForgotPage()), child: const Text('Lupa Kata Sandi?', style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF16361F))))),
          const SizedBox(height: 6),
          errText(err),
          DarkButton(busy ? 'Memproses…' : 'Masuk', submit, icon: Icons.arrow_forward),
          orDivider(),
          GoogleButton('Masuk dengan Google', () => _google(context)),
          const SizedBox(height: 12),
          GestureDetector(onTap: () => _toRegister(context), child: const Text('Belum punya akun? Daftar sekarang', style: TextStyle(color: Color(0xFF16361F)))),
          if (!useFirebase) ...[
            const SizedBox(height: 6),
            const Text('Demo: 404notfound@gmail.com / agrolens123', style: TextStyle(fontSize: 11, color: Colors.black38)),
          ],
        ]),
      );
}

// ---------- Daftar ----------
class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key});
  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final n = TextEditingController(), e = TextEditingController(), ph = TextEditingController(), p = TextEditingController(), p2 = TextEditingController();
  String? err;
  bool busy = false;
  @override
  void dispose() {
    for (final c in [n, e, ph, p, p2]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> submit() async {
    if (busy) return;
    if (n.text.trim().isEmpty) return setState(() => err = 'Nama lengkap wajib diisi.');
    if (!_emailRe.hasMatch(e.text.trim())) return setState(() => err = 'Format email tidak valid.');
    if (ph.text.trim().isNotEmpty && !RegExp(r'^\+?[0-9 ()-]{8,16}$').hasMatch(ph.text.trim())) return setState(() => err = 'Format nomor telepon tidak valid.');
    if (!useFirebase && app.userExists(e.text)) return setState(() => err = 'Email sudah terdaftar.');
    final pwErr = passwordPolicyError(p.text);
    if (pwErr != null) return setState(() => err = pwErr);
    if (p.text != p2.text) return setState(() => err = 'Konfirmasi kata sandi tidak sama.');
    final name = n.text, email = e.text, phone = ph.text, pass = p.text;
    if (useFirebase) {
      // Firebase: akun dibuat langsung, tautan verifikasi dikirim ke email.
      setState(() {
        busy = true;
        err = null;
      });
      final res = await app.register(name, email, pass, phone);
      if (!mounted) return;
      setState(() => busy = false);
      if (res != null) return setState(() => err = res);
      _snack(context, 'Akun dibuat. Tautan verifikasi telah dikirim ke $email.');
      return _toShell(context);
    }
    go(context, VerifyPage(email: email.trim(), onVerified: (ctx, _) {
      app.register(name, email, pass, phone);
      _toShell(ctx);
    }));
  }

  @override
  Widget build(BuildContext context) => AuthScaffold(
        card: AuthCard([
          authTitle('Daftar Akun Baru', 'Bergabunglah untuk menjaga kesehatan\npadi dan lahan Anda.'),
          AuthField('Nama Lengkap', 'Masukkan nama lengkap', Icons.person_outline, n),
          AuthField('Email', 'contoh@email.com', Icons.mail_outline, e, type: TextInputType.emailAddress),
          AuthField('No. Telepon (opsional)', '08xxxxxxxxxx', Icons.phone_outlined, ph, type: TextInputType.phone),
          AuthField('Kata Sandi', 'Min. 8 karakter, angka & simbol', Icons.lock_outline, p, obscure: true),
          AuthField('Konfirmasi Kata Sandi', '••••••••', Icons.lock_outline, p2, obscure: true),
          errText(err),
          DarkButton(busy ? 'Memproses…' : 'Daftar Sekarang', submit),
          orDivider(),
          GoogleButton('Daftar dengan Google', () => _google(context)),
          const SizedBox(height: 12),
          GestureDetector(onTap: () => toLogin(context), child: const Text('Sudah punya akun? Masuk di sini', style: TextStyle(color: Color(0xFF16361F)))),
        ]),
      );
}

// ---------- Lupa Kata Sandi ----------
class ForgotPage extends StatefulWidget {
  const ForgotPage({super.key});
  @override
  State<ForgotPage> createState() => _ForgotPageState();
}

class _ForgotPageState extends State<ForgotPage> {
  final e = TextEditingController();
  String? err;
  bool busy = false;
  @override
  void dispose() {
    e.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (busy) return;
    final em = e.text.trim();
    if (!_emailRe.hasMatch(em)) return setState(() => err = 'Format email tidak valid.');
    if (useFirebase) {
      // FR-05: server membuat kode 6 digit, menyimpannya sebagai hash, lalu mengirimkannya ke email.
      setState(() {
        busy = true;
        err = null;
      });
      final r = await passwordResetService.requestCode(em);
      if (!mounted) return;
      setState(() => busy = false);
      if (r.ok || r.error == 'cooldown') {
        if (!r.ok) _snack(context, 'Kode sebelumnya sudah dikirim ke $em. Periksa juga folder spam.', sec: 6);
        go(context, VerifyPage(email: em, remote: true, cooldown: r.retryAfter ?? 60, onVerified: (ctx, token) => Navigator.pushReplacement(ctx, MaterialPageRoute(builder: (_) => NewPasswordPage(email: em, token: token)))));
        return;
      }
      if (r.unavailable) return _offerLink(em);
      return setState(() => err = r.message); // mis. "Email belum terdaftar." (FR-08)
    }
    if (!app.userExists(em)) return setState(() => err = 'Email belum terdaftar.');
    go(context, VerifyPage(email: em, onVerified: (ctx, _) => Navigator.pushReplacement(ctx, MaterialPageRoute(builder: (_) => NewPasswordPage(email: em)))));
  }

  /// Cadangan bila layanan kode (Cloud Functions) belum di-deploy: tautan pemulihan bawaan Firebase.
  Future<void> _offerLink(String em) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Layanan kode belum aktif'),
        content: const Text('Server pengirim kode verifikasi belum tersedia. Kirim tautan pemulihan kata sandi ke email Anda sebagai gantinya?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Kirim tautan')),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => busy = true);
    final res = await app.sendPasswordReset(em);
    if (!mounted) return;
    setState(() => busy = false);
    if (res != null) return setState(() => err = res);
    _snack(context, 'Tautan pemulihan kata sandi dikirim ke $em. Periksa juga folder spam.', sec: 6);
    toLogin(context);
  }

  @override
  Widget build(BuildContext context) => AuthScaffold(
        logo: false,
        card: AuthCard([
          Image.asset('assets/images/logo.png', width: 190, errorBuilder: (_, __, ___) => const SizedBox(height: 40)),
          const SizedBox(height: 8),
          const Text('AgroLens', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Color(0xFF16361F))),
          const SizedBox(height: 22),
          authTitle('Lupa Kata Sandi?', 'Masukkan email Anda yang terdaftar. Kami akan mengirim kode verifikasi 6 digit ke email tersebut.'),
          Align(alignment: Alignment.centerLeft, child: AuthField('ALAMAT EMAIL', 'nama@email.com', Icons.mail_outline, e, type: TextInputType.emailAddress)),
          errText(err),
          DarkButton(busy ? 'Mengirim…' : 'Kirim Kode Verifikasi', submit),
          const SizedBox(height: 22),
          GestureDetector(onTap: () => toLogin(context), child: const Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.arrow_back, size: 18), SizedBox(width: 8), Text('Kembali ke Masuk')])),
        ]),
      );
}

// ---------- Verifikasi Kode ----------
class VerifyPage extends StatefulWidget {
  final String email;

  /// Dipanggil setelah kode benar. [token] = sesi ganti kata sandi dari server (null pada mode lokal).
  final void Function(BuildContext, String? token) onVerified;

  /// true = kode dibuat & diperiksa server (Android, FR-05/FR-06); false = mode lokal versi web.
  final bool remote;

  /// Detik sebelum "Kirim ulang kode" aktif (jeda dari server).
  final int cooldown;
  const VerifyPage({super.key, required this.email, required this.onVerified, this.remote = false, this.cooldown = 60});
  @override
  State<VerifyPage> createState() => _VerifyPageState();
}

class _VerifyPageState extends State<VerifyPage> {
  static const _localTtl = Duration(minutes: 10); // sama dengan server (functions/reset_logic.js)
  String code = '', real = '';
  DateTime? _expires;
  late int secs;
  bool busy = false;
  String? err;
  Timer? t;

  @override
  void initState() {
    super.initState();
    secs = widget.cooldown;
    if (!widget.remote) _gen();
    t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (secs > 0 && mounted) setState(() => secs--);
    });
  }

  @override
  void dispose() {
    t?.cancel();
    super.dispose();
  }

  void _gen() {
    real = (100000 + math.Random().nextInt(900000)).toString();
    _expires = DateTime.now().add(_localTtl);
    // DEMO: tanpa server email, kode ditampilkan di sini. Ganti dengan pengiriman email/OTP (Firebase) kelak.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _snack(context, 'Kode verifikasi (demo): $real', sec: 15);
    });
  }

  void _tap(String d) {
    if (code.length < 6) setState(() { code += d; err = null; });
  }

  /// FR-06: kirim ulang kode setelah jeda waktu.
  Future<void> _resend() async {
    if (secs > 0 || busy) return;
    if (!widget.remote) {
      setState(() {
        secs = widget.cooldown;
        code = '';
        err = null;
        _gen();
      });
      return;
    }
    setState(() => busy = true);
    final r = await passwordResetService.requestCode(widget.email);
    if (!mounted) return;
    setState(() {
      busy = false;
      code = '';
      secs = r.retryAfter ?? (r.ok ? widget.cooldown : 0);
      err = r.ok ? null : r.message;
    });
    if (r.ok) _snack(context, 'Kode baru dikirim ke ${widget.email}.');
  }

  /// FR-06: kode salah atau kedaluwarsa ditolak; kode hanya bisa dipakai sekali.
  Future<void> _verify() async {
    if (busy) return;
    if (code.length < 6) return setState(() => err = 'Masukkan 6 digit kode.');
    if (!widget.remote) {
      if (_expires == null || DateTime.now().isAfter(_expires!)) return setState(() { err = 'Kode sudah kedaluwarsa. Kirim ulang kode.'; code = ''; });
      if (code != real) return setState(() { err = 'Kode salah, coba lagi.'; code = ''; });
      real = '';
      _expires = null; // sekali pakai
      return widget.onVerified(context, null);
    }
    setState(() {
      busy = true;
      err = null;
    });
    final r = await passwordResetService.verifyCode(widget.email, code);
    if (!mounted) return;
    setState(() => busy = false);
    if (!r.ok || r.token == null) {
      return setState(() {
        err = (r.error == 'wrong' && r.remaining != null) ? '${r.message} Sisa ${r.remaining} percobaan.' : r.message;
        code = '';
      });
    }
    widget.onVerified(context, r.token);
  }

  Widget _key(String d, [String sub = '']) => Expanded(
        child: GestureDetector(
          onTap: () => _tap(d),
          child: Container(
            height: 76, margin: const EdgeInsets.all(5), alignment: Alignment.center,
            decoration: BoxDecoration(color: const Color(0xFF2E5E3A).withOpacity(.78), borderRadius: BorderRadius.circular(18)),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(d, style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w600)),
              if (sub.isNotEmpty) Text(sub, style: const TextStyle(color: Colors.white70, fontSize: 9)),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => AuthScaffold(
        card: Column(mainAxisSize: MainAxisSize.min, children: [
          AuthCard([
            authTitle('Verifikasi Kode', 'Masukkan 6 digit kode verifikasi yang telah kami kirimkan ke ${widget.email}.'),
            Row(children: [
              for (var i = 0; i < 6; i++)
                Expanded(
                  child: Container(
                    height: 62, margin: const EdgeInsets.symmetric(horizontal: 3), alignment: Alignment.center,
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: i == code.length ? kGreen : Colors.black87, width: i == code.length ? 2 : 1.4)),
                    child: Text(i < code.length ? code[i] : '', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
                  ),
                ),
            ]),
            const SizedBox(height: 14),
            errText(err),
            const Text('Tidak menerima kode?', style: TextStyle(color: Colors.black54)),
            GestureDetector(
              onTap: secs == 0 && !busy ? _resend : null,
              child: Text(secs == 0 ? 'Kirim ulang kode' : 'Kirim ulang kode (00:${two(secs)})', style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF16361F))),
            ),
            const SizedBox(height: 16),
            DarkButton(busy ? 'Memeriksa…' : 'Verifikasi', _verify, icon: Icons.check_circle_outline),
            const SizedBox(height: 12),
            GestureDetector(
              onTap: () => Navigator.pop(context),
              child: Container(height: 50, width: double.infinity, alignment: Alignment.center, decoration: BoxDecoration(color: Colors.white.withOpacity(.7), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFDDE8C8))), child: const Text('Ganti Email')),
            ),
          ]),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Column(children: [
              Row(children: [_key('1'), _key('2', 'ABC'), _key('3', 'DEF')]),
              Row(children: [_key('4', 'GHI'), _key('5', 'JKL'), _key('6', 'MNO')]),
              Row(children: [_key('7', 'PQRS'), _key('8', 'TUV'), _key('9', 'WXYZ')]),
              Row(children: [
                Expanded(child: Container(height: 76, margin: const EdgeInsets.all(5), decoration: BoxDecoration(color: const Color(0xFF2E5E3A).withOpacity(.3), borderRadius: BorderRadius.circular(18)))),
                _key('0'),
                Expanded(
                  child: GestureDetector(
                    onTap: () { if (code.isNotEmpty) setState(() => code = code.substring(0, code.length - 1)); },
                    child: Container(height: 76, margin: const EdgeInsets.all(5), decoration: BoxDecoration(color: const Color(0xFF2E5E3A).withOpacity(.78), borderRadius: BorderRadius.circular(18)), child: const Icon(Icons.backspace_outlined, color: Colors.white)),
                  ),
                ),
              ]),
            ]),
          ),
        ]),
      );
}

// ---------- Kata Sandi Baru ----------
class NewPasswordPage extends StatefulWidget {
  final String email;

  /// Sesi dari server setelah kode benar (Android). null = mode lokal versi web.
  final String? token;
  const NewPasswordPage({super.key, required this.email, this.token});
  @override
  State<NewPasswordPage> createState() => _NewPasswordPageState();
}

class _NewPasswordPageState extends State<NewPasswordPage> {
  final p = TextEditingController(), p2 = TextEditingController();
  bool s1 = true, s2 = true, busy = false;
  String? err;
  @override
  void dispose() {
    p.dispose();
    p2.dispose();
    super.dispose();
  }

  bool get lenOk => pwLengthOk(p.text);
  bool get symOk => pwComboOk(p.text);

  /// FR-07: kata sandi baru minimal 8 karakter, kombinasi angka & simbol, dan dikonfirmasi.
  Future<void> save() async {
    if (busy) return;
    final e = passwordPolicyError(p.text);
    if (e != null) return setState(() => err = e);
    if (p.text != p2.text) return setState(() => err = 'Konfirmasi kata sandi tidak sama.');
    final token = widget.token;
    if (token == null) {
      app.setPassword(widget.email, p.text);
      _snack(context, 'Kata sandi berhasil diubah. Silakan masuk.');
      return toLogin(context);
    }
    setState(() {
      busy = true;
      err = null;
    });
    final r = await passwordResetService.resetPassword(widget.email, token, p.text);
    if (!mounted) return;
    setState(() => busy = false);
    if (!r.ok) return setState(() => err = r.message);
    _snack(context, r.message);
    toLogin(context);
  }

  Widget _rule(String t, bool ok) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: const Color(0xFFDDE8C8))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(ok ? Icons.check_circle : Icons.check_circle_outline, size: 18, color: ok ? kGreen : Colors.black87),
          const SizedBox(width: 8),
          Text(t, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
        ]),
      );

  @override
  Widget build(BuildContext context) => AuthScaffold(
        card: AuthCard([
          Container(width: 100, height: 100, decoration: const BoxDecoration(color: Color(0xFF1E4D2B), shape: BoxShape.circle), child: const Icon(Icons.restart_alt, color: Colors.white, size: 50)),
          const SizedBox(height: 18),
          authTitle('Kata Sandi Baru', 'Silakan masukkan kata sandi baru Anda untuk mengamankan akun.'),
          AuthField('Kata Sandi Baru', 'Min. 8 karakter', Icons.lock_outline, p, obscure: s1, onChanged: (_) => setState(() {}), suffix: IconButton(icon: Icon(s1 ? Icons.visibility_outlined : Icons.visibility_off_outlined), onPressed: () => setState(() => s1 = !s1))),
          AuthField('Konfirmasi Kata Sandi Baru', 'Ulangi kata sandi', Icons.lock_outline, p2, obscure: s2, suffix: IconButton(icon: Icon(s2 ? Icons.visibility_outlined : Icons.visibility_off_outlined), onPressed: () => setState(() => s2 = !s2))),
          Align(alignment: Alignment.centerLeft, child: Wrap(spacing: 10, runSpacing: 8, children: [_rule('8+ Karakter', lenOk), _rule('Angka & Simbol', symOk)])),
          const SizedBox(height: 14),
          errText(err),
          DarkButton(busy ? 'Menyimpan…' : 'Simpan Kata Sandi', save),
          const SizedBox(height: 18),
          GestureDetector(
            onTap: () => showDialog(context: context, builder: (_) => AlertDialog(title: const Text('Support'), content: const Text('Fitur dukungan belum tersambung ke server. Hubungi admin aplikasi Anda.'), actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup'))])),
            child: const Text('Butuh bantuan? Hubungi Support', style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF16361F), fontSize: 13)),
          ),
        ]),
      );
}
