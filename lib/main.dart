import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'fidel_api.dart';
import 'fidel_firestore.dart';
import 'product_images.dart';

const String adminUid = 'mbYMqJC4fHUgf1Mf3IhzyEeOa982';
const Color fidelBlue = Color(0xFF12345A);
const Color fidelGold = Color(0xFFC5A66A);
final db = FidelFirestore.instance;
const List<int> productSizes = [70, 80, 90, 120, 140, 160, 180];

const String _supabaseProjectUrl =
    'https://witawgyxxdxrodaslvbd.supabase.co';
const String _supabasePublishableKey =
    'sb_publishable_vFdq-ETCMyUOG1bi1QhqEg_WBpp0qhd';
const String _videoManagerFunctionUrl =
    '$_supabaseProjectUrl/functions/v1/fidel-video-manager';
const String _videoBucket = 'fidel-videos';
const int _maxVideoBytes = 50 * 1024 * 1024;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  await FidelApi.instance.initialize();
  runApp(const FidelAdminApp());
}

class FidelAdminApp extends StatelessWidget {
  const FidelAdminApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'مدیریت فیدل',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: fidelBlue,
          primary: fidelBlue,
          secondary: fidelGold,
        ),
        scaffoldBackgroundColor: const Color(0xFFF4F6F9),
        appBarTheme: const AppBarTheme(
          backgroundColor: fidelBlue,
          foregroundColor: Colors.white,
          centerTitle: true,
        ),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
          filled: true,
          fillColor: Colors.white,
        ),
        cardTheme: CardThemeData(
          color: Colors.white,
          elevation: 1,
          margin: const EdgeInsets.symmetric(vertical: 6),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(15),
          ),
        ),
      ),
      home: const Directionality(
        textDirection: TextDirection.rtl,
        child: AuthGate(),
      ),
    );
  }
}

String readText(dynamic value, [String fallback = '']) =>
    value == null ? fallback : value.toString();

String normalizeDigits(String value) {
  const persian = '۰۱۲۳۴۵۶۷۸۹';
  const arabic = '٠١٢٣٤٥٦٧٨٩';
  for (int i = 0; i < 10; i++) {
    value = value.replaceAll(persian[i], '$i').replaceAll(arabic[i], '$i');
  }
  return value;
}

int? parseNumber(dynamic value) {
  if (value == null) return null;
  return int.tryParse(
    normalizeDigits(value.toString())
        .replaceAll(',', '')
        .replaceAll('٬', '')
        .replaceAll('تومان', '')
        .replaceAll(' ', '')
        .trim(),
  );
}

String formatPrice(dynamic value) {
  final n = parseNumber(value);
  if (n == null) return 'استعلام';
  final s = n.toString();
  final out = StringBuffer();
  for (int i = 0; i < s.length; i++) {
    out.write(s[i]);
    if (i < s.length - 1 && (s.length - i - 1) % 3 == 0) {
      out.write('٬');
    }
  }
  return normalizeDigits(out.toString());
}

String persianDigits(String value) {
  const english = '0123456789';
  const persian = '۰۱۲۳۴۵۶۷۸۹';
  for (int i = 0; i < 10; i++) {
    value = value.replaceAll(english[i], persian[i]);
  }
  return value;
}

String sizeLabel(int size) {
  final width = persianDigits(size.toString());
  final height = persianDigits(size == 70 ? '130' : size == 80 ? '180' : '200');
  // Keep the dimension sequence in left-to-right order inside Persian text.
  return '\u200E$width×$height\u200E';
}

String productName(Map<String, dynamic> data, String id) {
  final value =
      readText(data['name'] ?? data['نام'] ?? data['نام_محصول']).trim();
  if (value.isNotEmpty) return value;
  return id.replaceAll('_plus', '').replaceAll('_economy', '');
}

String productCategory(Map<String, dynamic> data, String id) {
  final value =
      readText(data['category'] ?? data['دسته‌بندی']).toLowerCase();
  if (value.contains('accessor') ||
      value.contains('لوازم') ||
      value.contains('جانبی') ||
      id.startsWith('accessory_')) {
    return 'ACCESSORIES';
  }
  if (value.contains('plus') ||
      value.contains('پلاس') ||
      id.endsWith('_plus')) {
    return 'PLUS';
  }
  return 'ECONOMY';
}

String productCategoryLabel(String category) {
  switch (category) {
    case 'PLUS':
      return 'پلاس';
    case 'ACCESSORIES':
      return 'لوازم جانبی';
    default:
      return 'اکونومی';
  }
}

String accessoryTypeLabel(String type) {
  switch (type) {
    case 'MATTRESS_PROTECTOR':
      return 'محافظ تشک';
    case 'PAD':
      return 'پد';
    case 'PILLOW':
      return 'بالش';
    default:
      return 'نوع لوازم جانبی مشخص نشده';
  }
}

String productAccessoryType(Map<String, dynamic> data) {
  final value = readText(data['accessoryType'] ?? data['accessory_type']);
  if (value == 'MATTRESS_PROTECTOR' ||
      value == 'PAD' ||
      value == 'PILLOW') {
    return value;
  }
  final legacyName = readText(data['name']).toLowerCase();
  if (legacyName.contains('محافظ')) return 'MATTRESS_PROTECTOR';
  if (legacyName.contains('پد')) return 'PAD';
  if (legacyName.contains('بالش')) return 'PILLOW';
  return 'MATTRESS_PROTECTOR';
}

dynamic findPrice(Map<String, dynamic> data, int size) {
  final prices = data['price'] ?? data['prices'] ?? data['قیمت'];
  if (prices is Map) {
    final value = prices[size.toString()] ??
        prices['${size}cm'] ??
        prices['${size}x200'] ??
        prices['${size}×200'];
    if (value != null) return value;
  }
  return data['price_$size'] ??
      data['price$size'] ??
      data['${size}_price'] ??
      data['$size'] ??
      (prices is num || prices is String ? prices : null);
}

dynamic findQuantity(Map<String, dynamic> data, int size) {
  final quantities =
      data['quantity'] ?? data['quantities'] ?? data['تعداد'];
  if (quantities is Map) {
    final value =
        quantities[size.toString()] ?? quantities['تعداد_$size'];
    if (value != null) return value;
  }
  return data['quantity_$size'] ??
      data['quantity$size'] ??
      data['stock_$size'] ??
      data['تعداد_$size'] ??
      data['موجودی_$size'];
}

Future<void> openFidelLink(
  BuildContext context,
  String rawValue, {
  String? platform,
}) async {
  var value = rawValue.trim();
  if (value.isEmpty) {
    showMessage(context, 'هنوز لینکی ثبت نشده است.');
    return;
  }
  if (platform == 'whatsapp' && RegExp(r'^[+0-9\s()-]+$').hasMatch(value)) {
    var digits = value.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.startsWith('0')) digits = '98${digits.substring(1)}';
    value = 'https://wa.me/$digits';
  } else if (!value.contains('://')) {
    value = 'https://$value';
  }
  final uri = Uri.tryParse(value);
  if (uri == null || !uri.hasScheme) {
    showMessage(context, 'لینک معتبر نیست.');
    return;
  }
  try {
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && context.mounted) {
      showMessage(context, 'باز کردن لینک ممکن نشد.');
    }
  } catch (e) {
    if (context.mounted) showMessage(context, 'خطا در باز کردن لینک: $e');
  }
}

void showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message)));
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  Future<bool> _checkSession() async {
    if (!FidelApi.instance.isLoggedIn) return false;
    try {
      final result = await FidelApi.instance.me();
      if (result['uid']?.toString() == adminUid) return true;
    } catch (_) {}
    await FidelApi.instance.logout();
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _checkSession(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        return snapshot.data == true
            ? const AdminHomePage()
            : const LoginPage();
      },
    );
  }
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final email = TextEditingController();
  final password = TextEditingController();
  bool loading = false;
  bool obscure = true;

  Future<void> login() async {
    if (email.text.trim().isEmpty || password.text.isEmpty) {
      showMessage(context, 'ایمیل و رمز عبور را وارد کنید.');
      return;
    }
    setState(() => loading = true);
    try {
      final result = await FidelApi.instance.login(
        email.text.trim(),
        password.text,
      );
      if (result['uid']?.toString() != adminUid) {
        await FidelApi.instance.logout();
        if (mounted) showMessage(context, 'این حساب مدیر اصلی نیست.');
      } else if (mounted) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const AdminHomePage()),
        );
      }
    } catch (e) {
      if (mounted) showMessage(context, 'ورود ناموفق بود: $e');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> resetPassword() async {
    if (email.text.trim().isEmpty) {
      showMessage(context, 'ابتدا ایمیل را وارد کنید.');
      return;
    }
    try {
      await FidelApi.instance.passwordReset(email.text.trim());
      if (mounted) showMessage(context, 'لینک بازیابی رمز ارسال شد.');
    } catch (e) {
      if (mounted) showMessage(context, 'خطا: $e');
    }
  }

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 430),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Image.asset(
                      'assets/logo.png',
                      height: 76,
                      errorBuilder: (_, __, ___) =>
                          const Icon(Icons.bed, size: 64, color: fidelBlue),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'پنل مدیریت فیدل',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: fidelBlue,
                      ),
                    ),
                    const SizedBox(height: 22),
                    Card(
                      color: Colors.amber.shade50,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'اطلاعات تشخیصی ورود',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 6),
                            const Text('سرور ورود: Fidel Render API'),
                            Text(
                              'وضعیت نشست: ${FidelApi.instance.isLoggedIn ? 'نشست ذخیره شده' : 'بدون نشست'}',
                            ),
                            const Text(
                              'UID مدیر مجاز: $adminUid',
                              textDirection: TextDirection.ltr,
                            ),
                            Text(
                              'ایمیل ورود: ${email.text.trim().isEmpty ? 'وارد نشده' : email.text.trim()}',
                              textDirection: TextDirection.ltr,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: email,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(labelText: 'ایمیل مدیر'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: password,
                      obscureText: obscure,
                      decoration: InputDecoration(
                        labelText: 'رمز عبور',
                        suffixIcon: IconButton(
                          onPressed: () =>
                              setState(() => obscure = !obscure),
                          icon: Icon(obscure
                              ? Icons.visibility
                              : Icons.visibility_off),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: loading ? null : login,
                        child: loading
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text('ورود به مدیریت'),
                      ),
                    ),
                    TextButton(
                      onPressed: resetPassword,
                      child: const Text('فراموشی رمز عبور'),
                    ),
                    StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                      stream:
                          db.collection('app_settings').doc('main').snapshots(),
                      builder: (context, snapshot) => Text(
                        readText(
                          snapshot.data?.data()?['slogan'],
                          'کیفیت رمز ماندگاریست',
                        ),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: fidelBlue,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AdminHomePage extends StatefulWidget {
  const AdminHomePage({super.key});

  @override
  State<AdminHomePage> createState() => _AdminHomePageState();
}

class _AdminHomePageState extends State<AdminHomePage> {
  int selectedIndex = 0;

  late final List<Widget> pages = [
    DashboardPage(
      onNavigate: (index) => setState(() => selectedIndex = index),
    ),
    const ProductManagementPage(),
    const BestSellersPage(),
    const BranchesPage(),
    const ContactSettingsPage(),
    const VideosPage(),
    const HonorsPage(),
    const AboutFidelPage(),
  ];

  final titles = const [
    'داشبورد فیدل',
    'مدیریت محصولات',
    'پرفروش‌ترین محصولات',
    'شعب و نمایندگی‌ها',
    'راه‌های ارتباطی',
    'ویدئوهای فیدل',
    'افتخارات و مجوزها',
    'معرفی فیدل',
  ];

  Future<void> _editSlogan() async {
    final ref = db.collection('app_settings').doc('main');
    final current = await ref.get();
    final controller = TextEditingController(
      text: readText(current.data()?['slogan'], 'کیفیت رمز ماندگاریست'),
    );
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('ویرایش شعار فیدل'),
        content: TextField(
          controller: controller,
          maxLines: 2,
          decoration: const InputDecoration(labelText: 'شعار مجموعه'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('ذخیره'),
          ),
        ],
      ),
    );
    if (result == true && controller.text.trim().isNotEmpty) {
      await ref.set({
        'slogan': controller.text.trim(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      if (mounted) showMessage(context, 'شعار فیدل ذخیره شد.');
    }
    controller.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image.asset(
              'assets/logo.png',
              height: 34,
              width: 42,
              fit: BoxFit.contain,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                titles[selectedIndex],
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'ویرایش شعار',
            onPressed: _editSlogan,
            icon: const Icon(Icons.edit_note),
          ),
          IconButton(
            tooltip: 'خروج از حساب',
            onPressed: () async {
              await FidelApi.instance.logout();
              if (!context.mounted) return;
              Navigator.of(context).pushAndRemoveUntil(
                MaterialPageRoute(builder: (_) => const LoginPage()),
                (route) => false,
              );
            },
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: IndexedStack(index: selectedIndex, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: selectedIndex,
        onDestinationSelected: (value) =>
            setState(() => selectedIndex = value),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard),
            label: 'خانه',
          ),
          NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            selectedIcon: Icon(Icons.inventory_2),
            label: 'محصولات',
          ),
          NavigationDestination(
            icon: Icon(Icons.star_border),
            selectedIcon: Icon(Icons.star),
            label: 'پرفروش‌ها',
          ),
          NavigationDestination(
            icon: Icon(Icons.store_outlined),
            selectedIcon: Icon(Icons.store),
            label: 'شعب',
          ),
          NavigationDestination(
            icon: Icon(Icons.contact_phone_outlined),
            selectedIcon: Icon(Icons.contact_phone),
            label: 'ارتباطات',
          ),
          NavigationDestination(
            icon: Icon(Icons.video_library_outlined),
            selectedIcon: Icon(Icons.video_library),
            label: 'ویدئوها',
          ),
          NavigationDestination(
            icon: Icon(Icons.workspace_premium_outlined),
            selectedIcon: Icon(Icons.workspace_premium),
            label: 'افتخارات',
          ),
          NavigationDestination(
            icon: Icon(Icons.business_outlined),
            selectedIcon: Icon(Icons.business),
            label: 'معرفی',
          ),
        ],
      ),
    );
  }
}

class DashboardPage extends StatelessWidget {
  final ValueChanged<int> onNavigate;

  const DashboardPage({super.key, required this.onNavigate});

  Widget _stat(
    BuildContext context,
    String title,
    IconData icon,
    Stream<int> stream,
    int destination,
  ) {
    return StreamBuilder<int>(
      stream: stream,
      builder: (context, snapshot) {
        return Card(
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => onNavigate(destination),
            child: Padding(
              padding: const EdgeInsets.all(15),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, color: fidelBlue, size: 28),
                  const SizedBox(height: 12),
                  Text(
                    snapshot.hasData ? '${snapshot.data}' : '—',
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                      color: fidelBlue,
                    ),
                  ),
                  Text(title),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _feature({
    required IconData icon,
    required String title,
    required String subtitle,
    required int destination,
    Color color = fidelBlue,
  }) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        leading: Icon(icon, color: color, size: 28),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_left),
        onTap: () => onNavigate(destination),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: const LinearGradient(
              colors: [fidelBlue, Color(0xFF294F73)],
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('خوش آمدید', style: TextStyle(color: fidelGold)),
              const SizedBox(height: 8),
              const Text(
                'مدیریت مجموعه فیدل',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 23,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                stream: db.collection('app_settings').doc('main').snapshots(),
                builder: (context, snapshot) => Text(
                  readText(
                    snapshot.data?.data()?['slogan'],
                    'کیفیت رمز ماندگاریست',
                  ),
                  style: const TextStyle(color: Colors.white70),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          childAspectRatio: 1.5,
          children: [
            _stat(
              context,
              'تعداد محصولات',
              Icons.inventory_2,
              db.collection('products').snapshots().map((s) => s.size),
              1,
            ),
            _stat(
              context,
              'تعداد شعب',
              Icons.store,
              db.collection('branches').snapshots().map((s) => s.size),
              3,
            ),
            _stat(
              context,
              'پرفروش‌ها',
              Icons.star,
              db
                  .collection('products')
                  .where('isBestseller', isEqualTo: true)
                  .snapshots()
                  .map((s) => s.size),
              2,
            ),
            _stat(
              context,
              'راه‌های ارتباطی',
              Icons.link,
              db.collection('contact_settings').snapshots().map((s) => s.size),
              4,
            ),
          ],
        ),
        const SizedBox(height: 18),
        const Text(
          'امکانات پنل',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: fidelBlue,
          ),
        ),
        const SizedBox(height: 8),
        _feature(
          icon: Icons.inventory_2,
          title: 'مدیریت محصولات',
          subtitle: 'ثبت، ویرایش، قیمت، موجودی و تصویر محصولات',
          destination: 1,
        ),
        _feature(
          icon: Icons.star,
          title: 'پرفروش‌ترین‌ها',
          subtitle: 'انتخاب و مرتب‌سازی مستقل محصولات پرفروش',
          destination: 2,
          color: fidelGold,
        ),
        _feature(
          icon: Icons.store,
          title: 'مدیریت شعب',
          subtitle: 'ثبت و ویرایش اطلاعات شعب و نمایندگی‌ها',
          destination: 3,
        ),
        _feature(
          icon: Icons.contact_phone,
          title: 'راه‌های ارتباطی',
          subtitle: 'مدیریت شماره‌ها و لینک شبکه‌های اجتماعی',
          destination: 4,
        ),
        _feature(
          icon: Icons.video_library,
          title: 'ویدئوهای فیدل',
          subtitle: 'افزودن و مدیریت ویدئوهای مجموعه',
          destination: 5,
        ),
        _feature(
          icon: Icons.workspace_premium,
          title: 'افتخارات و مجوزها',
          subtitle: 'مدیریت تصاویر افتخارات، مجوزها و گواهی‌ها',
          destination: 6,
          color: fidelGold,
        ),
        _feature(
          icon: Icons.business,
          title: 'معرفی شرکت فیدل',
          subtitle: 'ویرایش متن معرفی، سابقه مجموعه و تصاویر شرکت',
          destination: 7,
          color: fidelGold,
        ),
      ],
    );
  }
}

// -------------------- معرفی شرکت فیدل --------------------

class AboutFidelPage extends StatefulWidget {
  const AboutFidelPage({super.key});

  @override
  State<AboutFidelPage> createState() => _AboutFidelPageState();
}

class _AboutFidelPageState extends State<AboutFidelPage> {
  final _titleController = TextEditingController();
  final _introController = TextEditingController();
  final _historyController = TextEditingController();
  final _productsController = TextEditingController();

  final List<String> _images = [];
  final List<String> _imagePaths = [];
  final List<String> _pendingDeletePaths = [];
  final List<String> _newlyUploadedPaths = [];

  bool _loading = true;
  bool _saving = false;
  bool _loaded = false;

  DocumentReference<Map<String, dynamic>> get _settings =>
      db.collection('app_settings').doc('main');

  @override
  void initState() {
    super.initState();
    _loadAbout();
  }

  Future<void> _loadAbout() async {
    try {
      final snapshot = await _settings.get();
      final data = snapshot.data() ?? <String, dynamic>{};

      _titleController.text =
          readText(data['aboutTitle'], 'درباره شرکت فیدل');
      _introController.text = readText(data['aboutDescription']);
      _historyController.text = readText(data['aboutHistory']);
      _productsController.text = readText(data['aboutProducts']);

      _images
        ..clear()
        ..addAll((data['aboutImages'] as List? ?? [])
            .map((item) => readText(item).trim())
            .where((item) => item.isNotEmpty));

      _imagePaths
        ..clear()
        ..addAll((data['aboutImagePaths'] as List? ?? [])
            .map((item) => readText(item).trim()));

      while (_imagePaths.length < _images.length) {
        _imagePaths.add('');
      }

      _loaded = true;
    } catch (e) {
      if (mounted) {
        showMessage(context, 'دریافت اطلاعات معرفی ناموفق بود: $e');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<String> _adminToken() async {
    if (!FidelApi.instance.isLoggedIn) {
      throw Exception('فقط مدیر برنامه اجازه بارگذاری تصاویر را دارد.');
    }
    await FidelApi.instance.me();
    final token = FidelApi.instance.idToken;
    if (token == null || token.isEmpty) {
      throw Exception('دریافت مجوز مدیر ناموفق بود. دوباره وارد پنل شوید.');
    }
    return token;
  }

  Future<Map<String, dynamic>> _callImageManager(
    Map<String, dynamic> body,
  ) async {
    final token = await _adminToken();
    final client = HttpClient();

    try {
      final request =
          await client.postUrl(Uri.parse(_videoManagerFunctionUrl));
      request.headers.set('apikey', _supabasePublishableKey);
      request.headers.set('Authorization', 'Bearer $token');
      request.headers.set('Content-Type', 'application/json');
      request.add(utf8.encode(jsonEncode(body)));

      final response = await request.close();
      final responseText = await response.transform(utf8.decoder).join();

      Map<String, dynamic> decoded = {};
      try {
        final value = jsonDecode(responseText);
        if (value is Map<String, dynamic>) decoded = value;
      } catch (_) {}

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception(
          readText(
            decoded['error'],
            'خطای سرور ذخیره تصاویر (${response.statusCode}): $responseText',
          ),
        );
      }
      return decoded;
    } finally {
      client.close(force: true);
    }
  }

  String _encodeImagePath(String path) =>
      path.split('/').map(Uri.encodeComponent).join('/');

  String _imageContentType(String filename) {
    final extension = filename.split('.').last.toLowerCase();
    switch (extension) {
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      case 'gif':
        return 'image/gif';
      case 'heic':
        return 'image/heic';
      case 'heif':
        return 'image/heif';
      case 'jpg':
      case 'jpeg':
      default:
        return 'image/jpeg';
    }
  }

  String _publicImageUrl(String path) =>
      '$_supabaseProjectUrl/storage/v1/object/public/'
      '$_videoBucket/${_encodeImagePath(path)}';

  Future<String> _uploadImageToSupabase(XFile image, int index) async {
    final file = File(image.path);
    if (!await file.exists()) {
      throw Exception('فایل تصویر ${image.name} پیدا نشد.');
    }

    final length = await file.length();
    if (length <= 0) throw Exception('فایل تصویر ${image.name} خالی است.');
    if (length > 15 * 1024 * 1024) {
      throw Exception('حجم هر تصویر نباید بیشتر از ۱۵ مگابایت باشد.');
    }

    final contentType = _imageContentType(image.name);
    final safeName = image.name.replaceAll(
      RegExp(r'[^a-zA-Z0-9._-]'),
      '_',
    );
    final filename =
        'about_${DateTime.now().microsecondsSinceEpoch}_${index}_$safeName';

    // همان Edge Function و همان روش آپلود امضاشده بخش ویدئوها استفاده می‌شود.
    final signed = await _callImageManager({
      'action': 'create-upload',
      'filename': filename,
      'contentType': contentType,
    });

    final path = readText(signed['path']);
    final uploadToken = readText(signed['token']);
    if (path.isEmpty || uploadToken.isEmpty) {
      throw Exception('نشانی امن آپلود تصویر از سرور دریافت نشد.');
    }

    final bytes = await file.readAsBytes();
    final uri = Uri.parse(
      '$_supabaseProjectUrl/storage/v1/object/upload/sign/'
      '$_videoBucket/${_encodeImagePath(path)}',
    ).replace(queryParameters: {'token': uploadToken});

    final client = HttpClient();
    try {
      final request = await client.putUrl(uri);
      request.headers.set('apikey', _supabasePublishableKey);
      request.headers.set('Content-Type', contentType);
      request.headers.set('Content-Length', bytes.length);
      request.add(bytes);

      final response = await request.close();
      final responseText = await response.transform(utf8.decoder).join();

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('آپلود تصویر ناموفق بود: $responseText');
      }
    } finally {
      client.close(force: true);
    }

    _newlyUploadedPaths.add(path);
    return path;
  }

  Future<void> _addImages() async {
    if (_saving) return;

    try {
      final picked = await ImagePicker().pickMultiImage(
        imageQuality: 82,
      );
      if (picked.isEmpty || !mounted) return;

      setState(() => _saving = true);

      var uploaded = 0;
      final failures = <String>[];

      for (var i = 0; i < picked.length; i++) {
        try {
          final path = await _uploadImageToSupabase(picked[i], i);
          _imagePaths.add(path);
          _images.add(_publicImageUrl(path));
          uploaded++;
          if (mounted) setState(() {});
        } catch (e) {
          failures.add('${picked[i].name}: $e');
        }
      }

      if (!mounted) return;

      if (failures.isEmpty) {
        showMessage(
          context,
          '$uploaded تصویر بارگذاری شد. برای ثبت نهایی، «ذخیره اطلاعات معرفی» را بزن.',
        );
      } else {
        showMessage(
          context,
          '$uploaded تصویر از ${picked.length} تصویر بارگذاری شد. '
          'موارد ناموفق: ${failures.join(' | ')}',
        );
      }
    } catch (e) {
      if (mounted) {
        showMessage(context, 'انتخاب یا بارگذاری تصاویر ناموفق بود: $e');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _removeImage(int index) {
    if (_saving || index < 0 || index >= _images.length) return;

    final path = index < _imagePaths.length ? _imagePaths[index] : '';
    if (path.isNotEmpty) _pendingDeletePaths.add(path);

    _images.removeAt(index);
    if (index < _imagePaths.length) _imagePaths.removeAt(index);
    setState(() {});
  }

  Future<void> _deleteSupabaseImage(String path) async {
    if (path.isEmpty || path.contains('..') || path.startsWith('/')) return;
    await _callImageManager({'action': 'delete', 'path': path});
  }

  Future<void> _save() async {
    if (_saving) return;

    if (_titleController.text.trim().isEmpty) {
      showMessage(context, 'عنوان صفحه معرفی را وارد کنید.');
      return;
    }

    setState(() => _saving = true);

    try {
      await _settings.set({
        'aboutTitle': _titleController.text.trim(),
        'aboutDescription': _introController.text.trim(),
        'aboutHistory': _historyController.text.trim(),
        'aboutProducts': _productsController.text.trim(),
        'aboutImages': List<String>.from(_images),
        'aboutImagePaths': List<String>.from(_imagePaths),
        'aboutImageStorageProvider': 'supabase',
        'aboutUpdatedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      var cleanupFailed = false;
      for (final path in _pendingDeletePaths) {
        try {
          await _deleteSupabaseImage(path);
        } catch (_) {
          cleanupFailed = true;
        }
      }
      _pendingDeletePaths.clear();
      _newlyUploadedPaths.clear();

      if (mounted) {
        showMessage(
          context,
          cleanupFailed
              ? 'اطلاعات معرفی ذخیره شد؛ اما پاک‌سازی بعضی تصاویر قبلی کامل نشد.'
              : 'اطلاعات معرفی فیدل ذخیره شد.',
        );
      }
    } catch (e) {
      if (mounted) {
        showMessage(context, 'ذخیره اطلاعات معرفی ناموفق بود: $e');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _introController.dispose();
    _historyController.dispose();
    _productsController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (!_loaded) {
      return Center(
        child: ElevatedButton(
          onPressed: _loadAbout,
          child: const Text('تلاش دوباره برای دریافت اطلاعات'),
        ),
      );
    }

    return Stack(
      children: [
        ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: fidelBlue,
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Row(
                children: [
                  Icon(Icons.business, color: fidelGold, size: 34),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'معرفی شرکت فیدل',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'متن‌ها و تصاویر این بخش در تنظیمات معرفی ذخیره می‌شوند. '
              'تصاویر از مسیر امن Supabase بارگذاری می‌شوند.',
              style: TextStyle(color: Colors.black54, height: 1.7),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _titleController,
              textDirection: TextDirection.rtl,
              textAlign: TextAlign.right,
              decoration: const InputDecoration(labelText: 'عنوان صفحه معرفی'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _introController,
              minLines: 4,
              maxLines: 8,
              textDirection: TextDirection.rtl,
              textAlign: TextAlign.right,
              decoration: const InputDecoration(
                labelText: 'متن اصلی معرفی شرکت',
                hintText: 'درباره فیدل، فعالیت و ویژگی‌های مجموعه بنویسید...',
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _historyController,
              minLines: 3,
              maxLines: 6,
              textDirection: TextDirection.rtl,
              textAlign: TextAlign.right,
              decoration: const InputDecoration(
                labelText: 'سابقه و تجربه مجموعه',
                hintText: 'برای مثال: حدود ۲۸ سال تجربه در تولید تشک...',
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _productsController,
              minLines: 3,
              maxLines: 6,
              textDirection: TextDirection.rtl,
              textAlign: TextAlign.right,
              decoration: const InputDecoration(
                labelText: 'درباره محصولات و کیفیت فیدل',
                hintText: 'توضیحات مربوط به محصولات، مواد اولیه، ضمانت و کیفیت...',
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'تصاویر معرفی شرکت',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: fidelBlue,
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _saving ? null : _addImages,
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: const Text('افزودن چند عکس'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              'هر بار می‌توانی چند تصویر انتخاب کنی و در دفعات بعد هم عکس‌های بیشتری اضافه کنی.',
              style: TextStyle(color: Colors.black54, fontSize: 12),
            ),
            const SizedBox(height: 8),
            if (_images.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(22),
                  child: Center(
                    child: Text('هنوز تصویری برای معرفی ثبت نشده است.'),
                  ),
                ),
              )
            else
              ..._images.asMap().entries.map((entry) {
                return Card(
                  child: ListTile(
                    contentPadding: const EdgeInsets.all(8),
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.network(
                        entry.value,
                        width: 76,
                        height: 76,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox(
                          width: 76,
                          height: 76,
                          child: Icon(Icons.broken_image_outlined),
                        ),
                      ),
                    ),
                    title: Text('تصویر ${entry.key + 1}'),
                    subtitle: const Text('تصویر صفحه معرفی فیدل'),
                    trailing: IconButton(
                      tooltip: 'حذف تصویر',
                      onPressed:
                          _saving ? null : () => _removeImage(entry.key),
                      icon: const Icon(
                        Icons.delete_outline,
                        color: Colors.red,
                      ),
                    ),
                  ),
                );
              }),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.save_outlined),
              label: const Text('ذخیره اطلاعات معرفی'),
              style: FilledButton.styleFrom(
                backgroundColor: fidelBlue,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
            const SizedBox(height: 30),
          ],
        ),
        if (_saving)
          Positioned.fill(
            child: Container(
              color: Colors.black26,
              child: const Center(child: CircularProgressIndicator()),
            ),
          ),
      ],
    );
  }
}


class ProductManagementPage extends StatefulWidget {
  const ProductManagementPage({super.key});

  @override
  State<ProductManagementPage> createState() =>
      _ProductManagementPageState();
}

class _ProductManagementPageState extends State<ProductManagementPage> {
  String categoryFilter = 'ALL';
  String searchText = '';

  Future<void> _editProduct({
    String? id,
    Map<String, dynamic>? data,
  }) async {
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => ProductEditorDialog(
        documentId: id,
        initialData: data ?? {},
      ),
    );
  }

  Future<void> _moveProduct(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
    int index,
    int direction,
  ) async {
    final target = index + direction;
    if (target < 0 || target >= docs.length) return;
    final batch = db.batch();
    batch.set(
      docs[index].reference,
      {'sortOrder': target},
      SetOptions(merge: true),
    );
    batch.set(
      docs[target].reference,
      {'sortOrder': index},
      SetOptions(merge: true),
    );
    await batch.commit();
  }

  Future<void> _toggleBestSeller(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
  ) async {
    final enabled = doc.data()['isBestseller'] == true;
    await doc.reference.set({
      'isBestseller': !enabled,
      'bestsellerOrder': enabled
          ? FieldValue.delete()
          : DateTime.now().microsecondsSinceEpoch,
    }, SetOptions(merge: true));
  }

  Future<void> _deleteProduct(String id, String name) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('حذف محصول'),
        content: Text('محصول «$name» حذف شود؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final batch = db.batch();
      batch.delete(db.collection('products').doc(id));
      batch.delete(db.collection('product_images').doc(id));
      await batch.commit();
      if (mounted) showMessage(context, 'محصول حذف شد.');
    } catch (e) {
      if (mounted) showMessage(context, 'خطا در حذف: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'فهرست محصولات',
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                    color: fidelBlue,
                  ),
                ),
              ),
              FilledButton.icon(
                onPressed: () => _editProduct(),
                icon: const Icon(Icons.add),
                label: const Text('محصول جدید'),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: TextField(
            onChanged: (value) =>
                setState(() => searchText = value.trim().toLowerCase()),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'جستجوی نام محصول',
            ),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            children: [
              _filterChip('همه', 'ALL'),
              const SizedBox(width: 8),
              _filterChip('اکونومی', 'ECONOMY'),
              const SizedBox(width: 8),
              _filterChip('پلاس', 'PLUS'),
              const SizedBox(width: 8),
              _filterChip('لوازم جانبی', 'ACCESSORIES'),
            ],
          ),
        ),
        Expanded(
          child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: db.collection('products').snapshots(),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(child: Text('خطا: ${snapshot.error}'));
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final docs = snapshot.data!.docs.where((doc) {
                final data = doc.data();
                final category = productCategory(data, doc.id);
                return (categoryFilter == 'ALL' ||
                        category == categoryFilter) &&
                    productName(data, doc.id)
                        .toLowerCase()
                        .contains(searchText);
              }).toList();
              docs.sort((a, b) {
                final x = a.data()['sortOrder'];
                final y = b.data()['sortOrder'];
                if (x is num && y is num) return x.compareTo(y);
                if (x is num) return -1;
                if (y is num) return 1;
                return productName(a.data(), a.id)
                    .compareTo(productName(b.data(), b.id));
              });
              if (docs.isEmpty) {
                return const Center(child: Text('محصولی پیدا نشد.'));
              }
              return ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: docs.length,
                itemBuilder: (context, index) {
                  final doc = docs[index];
                  final data = doc.data();
                  final name = productName(data, doc.id);
                  final category = productCategory(data, doc.id);
                  final best = data['isBestseller'] == true;
                  return Card(
                    child: ExpansionTile(
                      leading: SizedBox(
                        width: 54,
                        height: 68,
                        child: ProductImageWidget(productId: doc.id),
                      ),
                      title: Directionality(
                        textDirection: TextDirection.rtl,
                        child: SizedBox(
                          width: double.infinity,
                          child: Text(
                            name,
                            textAlign: TextAlign.right,
                            softWrap: true,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                              height: 1.5,
                            ),
                          ),
                        ),
                      ),
                      subtitle: Text(
                        '${productCategoryLabel(category)}'
                        '${category == 'ACCESSORIES' ? ' • ${accessoryTypeLabel(productAccessoryType(data))}' : ''}'
                        '${best ? '  ★ پرفروش' : ''}',
                        textDirection: TextDirection.rtl,
                        textAlign: TextAlign.right,
                      ),
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            children: [
                              Wrap(
                                spacing: 8,
                                children: [
                                  Chip(
                                    label: Text(
                                      'ضمانت: ${readText(data['warranty'], '—')}',
                                    ),
                                  ),
                                  Chip(
                                    label: Text(
                                      'ارتفاع: ${readText(data['height'], '—')}',
                                    ),
                                  ),
                                ],
                              ),
                              if (readText(data['type']).trim().isNotEmpty ||
                                  readText(data['description'])
                                      .trim()
                                      .isNotEmpty) ...[
                                const SizedBox(height: 8),
                                if (readText(data['type']).trim().isNotEmpty)
                                  ListTile(
                                    dense: true,
                                    leading: const Icon(
                                      Icons.layers_outlined,
                                      color: fidelBlue,
                                    ),
                                    title: const Text('نوع ساخت و ویژگی‌ها'),
                                    subtitle: Text(readText(data['type'])),
                                  ),
                                if (readText(data['description'])
                                    .trim()
                                    .isNotEmpty)
                                  ListTile(
                                    dense: true,
                                    leading: const Icon(
                                      Icons.description_outlined,
                                      color: fidelBlue,
                                    ),
                                    title: const Text('توضیحات محصول'),
                                    subtitle:
                                        Text(readText(data['description'])),
                                  ),
                              ],
                              if (category == 'ACCESSORIES' &&
                                  productAccessoryType(data) == 'PILLOW')
                                ListTile(
                                  dense: true,
                                  leading: const Icon(Icons.sell_outlined),
                                  title: const Text('قیمت مستقل بالش'),
                                  subtitle: Text(
                                    readText(data['price']).isEmpty
                                        ? 'قیمت ثبت نشده'
                                        : '${formatPrice(data['price'])} تومان',
                                  ),
                                )
                              else
                                ...productSizes.map((size) {
                                  final price = findPrice(data, size);
                                  final quantity = findQuantity(data, size);
                                  if (price == null && quantity == null) {
                                    return const SizedBox.shrink();
                                  }
                                  return ListTile(
                                    dense: true,
                                    title: Text('سایز ${sizeLabel(size)}'),
                                    subtitle: Text(
                                      price == null
                                          ? 'قیمت ثبت نشده'
                                          : 'قیمت: ${formatPrice(price)} تومان',
                                    ),
                                    trailing: Text(
                                      'موجودی: ${quantity == null ? '—' : persianDigits(quantity.toString())}',
                                    ),
                                  );
                                }),
                              const Divider(),
                              Wrap(
                                alignment: WrapAlignment.center,
                                children: [
                                  IconButton(
                                    tooltip: 'انتقال به بالا',
                                    onPressed: index == 0
                                        ? null
                                        : () => _moveProduct(docs, index, -1),
                                    icon: const Icon(Icons.arrow_upward),
                                  ),
                                  IconButton(
                                    tooltip: 'انتقال به پایین',
                                    onPressed: index == docs.length - 1
                                        ? null
                                        : () => _moveProduct(docs, index, 1),
                                    icon: const Icon(Icons.arrow_downward),
                                  ),
                                  TextButton.icon(
                                    onPressed: () => _toggleBestSeller(doc),
                                    icon: Icon(
                                      best ? Icons.star : Icons.star_border,
                                    ),
                                    label: Text(
                                      best
                                          ? 'حذف از پرفروش‌ها'
                                          : 'افزودن به پرفروش‌ها',
                                    ),
                                  ),
                                  TextButton.icon(
                                    onPressed: () => _editProduct(
                                      id: doc.id,
                                      data: data,
                                    ),
                                    icon: const Icon(Icons.edit),
                                    label: const Text('ویرایش'),
                                  ),
                                  TextButton.icon(
                                    onPressed: () => showDialog(
                                      context: context,
                                      builder: (_) => ProductImageEditorDialog(
                                        productId: doc.id,
                                        productName: name,
                                      ),
                                    ),
                                    icon: const Icon(Icons.photo),
                                    label: const Text('مدیریت عکس'),
                                  ),
                                  TextButton.icon(
                                    onPressed: () =>
                                        _deleteProduct(doc.id, name),
                                    icon: const Icon(
                                      Icons.delete_outline,
                                      color: Colors.red,
                                    ),
                                    label: const Text('حذف'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _filterChip(String label, String value) {
    return ChoiceChip(
      label: Text(label),
      selected: categoryFilter == value,
      onSelected: (_) => setState(() => categoryFilter = value),
    );
  }
}

class ProductEditorDialog extends StatefulWidget {
  final String? documentId;
  final Map<String, dynamic> initialData;

  const ProductEditorDialog({
    super.key,
    this.documentId,
    required this.initialData,
  });

  @override
  State<ProductEditorDialog> createState() => _ProductEditorDialogState();
}

class _ProductEditorDialogState extends State<ProductEditorDialog> {
  late final TextEditingController name;
  late final TextEditingController warranty;
  late final TextEditingController height;
  late final TextEditingController type;
  late final TextEditingController description;
  final Map<int, TextEditingController> prices = {};
  final Map<int, TextEditingController> quantities = {};
  late final TextEditingController standalonePrice;
  String category = 'ECONOMY';
  String accessoryType = 'MATTRESS_PROTECTOR';
  bool saving = false;

  @override
  void initState() {
    super.initState();
    final data = widget.initialData;
    name = TextEditingController(
      text: productName(data, widget.documentId ?? ''),
    );
    warranty = TextEditingController(text: readText(data['warranty']));
    height = TextEditingController(text: readText(data['height']));
    type = TextEditingController(text: readText(data['type']));
    description = TextEditingController(text: readText(data['description']));
    category = productCategory(data, widget.documentId ?? '');
    accessoryType = productAccessoryType(data);
    standalonePrice = TextEditingController(text: readText(data['price']));
    for (final size in productSizes) {
      prices[size] =
          TextEditingController(text: readText(findPrice(data, size)));
      quantities[size] =
          TextEditingController(text: readText(findQuantity(data, size)));
    }
  }

  Future<void> saveProduct() async {
    if (name.text.trim().isEmpty) {
      showMessage(context, 'نام محصول را وارد کنید.');
      return;
    }
    setState(() => saving = true);
    try {
      final ref = widget.documentId == null
          ? db.collection('products').doc()
          : db.collection('products').doc(widget.documentId);
      final data = <String, dynamic>{
        'name': name.text.trim(),
        'category': category,
        if (category == 'ACCESSORIES') 'accessoryType': accessoryType,
        if (category != 'ACCESSORIES') 'accessoryType': FieldValue.delete(),
        'warranty': warranty.text.trim(),
        'height': height.text.trim(),
        'type': type.text.trim(),
        'description': description.text.trim(),
        'updatedAt': FieldValue.serverTimestamp(),
      };
      if (widget.documentId == null) {
        data['createdAt'] = FieldValue.serverTimestamp();
        data['sortOrder'] = DateTime.now().millisecondsSinceEpoch;
        data['isBestseller'] = false;
      }
      final isPillow =
          category == 'ACCESSORIES' && accessoryType == 'PILLOW';
      if (isPillow) {
        final priceText = standalonePrice.text.trim();
        if (priceText.isEmpty) {
          showMessage(context, 'قیمت مستقل بالش را وارد کنید.');
          setState(() => saving = false);
          return;
        }
        data['price'] = parseNumber(priceText) ?? priceText;
        // بالش سایزبندی ندارد؛ مقادیر سایزهای قدیمی نیز از سند پاک می‌شوند.
        for (final size in productSizes) {
          if (widget.initialData.containsKey('price_$size')) {
            data['price_$size'] = FieldValue.delete();
          }
          if (widget.initialData.containsKey('quantity_$size')) {
            data['quantity_$size'] = FieldValue.delete();
          }
        }
      } else {
        if (widget.initialData.containsKey('price')) {
          data['price'] = FieldValue.delete();
        }
        for (final size in productSizes) {
          final priceText = prices[size]!.text.trim();
          final quantityText = quantities[size]!.text.trim();
          if (priceText.isNotEmpty) {
            data['price_$size'] = parseNumber(priceText) ?? priceText;
          } else if (widget.initialData.containsKey('price_$size')) {
            data['price_$size'] = FieldValue.delete();
          }
          if (quantityText.isNotEmpty) {
            data['quantity_$size'] =
                parseNumber(quantityText) ?? quantityText;
          } else if (widget.initialData.containsKey('quantity_$size')) {
            data['quantity_$size'] = FieldValue.delete();
          }
        }
      }
      await ref.set(data, SetOptions(merge: true));
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) showMessage(context, 'خطا در ذخیره محصول: $e');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    int lines = 1,
    TextInputType? keyboardType,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: controller,
        maxLines: lines,
        keyboardType: keyboardType,
        textDirection: TextDirection.rtl,
        textAlign: TextAlign.right,
        decoration: InputDecoration(labelText: label),
      ),
    );
  }

  @override
  void dispose() {
    name.dispose();
    warranty.dispose();
    height.dispose();
    type.dispose();
    description.dispose();
    standalonePrice.dispose();
    for (final controller in prices.values) {
      controller.dispose();
    }
    for (final controller in quantities.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(12),
      child: SizedBox(
        width: 620,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.documentId == null
                          ? 'افزودن محصول'
                          : 'ویرایش محصول',
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                        color: fidelBlue,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: saving ? null : () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  _field(name, 'نام محصول'),
                  DropdownButtonFormField<String>(
                    value: category,
                    decoration: const InputDecoration(labelText: 'گروه محصول'),
                    items: const [
                      DropdownMenuItem(
                        value: 'ECONOMY',
                        child: Text('اکونومی'),
                      ),
                      DropdownMenuItem(
                        value: 'PLUS',
                        child: Text('پلاس'),
                      ),
                      DropdownMenuItem(
                        value: 'ACCESSORIES',
                        child: Text('لوازم جانبی'),
                      ),
                    ],
                    onChanged: saving
                        ? null
                        : (value) => setState(() {
                              category = value ?? 'ECONOMY';
                            }),
                  ),
                  const SizedBox(height: 10),
                  if (category == 'ACCESSORIES') ...[
                    DropdownButtonFormField<String>(
                      value: accessoryType,
                      decoration: const InputDecoration(
                        labelText: 'نوع لوازم جانبی',
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'MATTRESS_PROTECTOR',
                          child: Text('محافظ تشک'),
                        ),
                        DropdownMenuItem(
                          value: 'PAD',
                          child: Text('پد'),
                        ),
                        DropdownMenuItem(
                          value: 'PILLOW',
                          child: Text('بالش'),
                        ),
                      ],
                      onChanged: saving
                          ? null
                          : (value) => setState(() {
                                accessoryType = value ?? 'MATTRESS_PROTECTOR';
                              }),
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (category != 'ACCESSORIES' ||
                      accessoryType != 'PILLOW') ...[
                    _field(warranty, 'مدت ضمانت'),
                    _field(height, 'ارتفاع محصول'),
                    _field(type, 'نوع ساخت و ویژگی‌ها', lines: 2),
                  ],
                  _field(description, 'توضیحات محصول', lines: 3),
                  const SizedBox(height: 8),
                  if (category == 'ACCESSORIES' &&
                      accessoryType == 'PILLOW') ...[
                    const Text(
                      'قیمت مستقل بالش (بدون سایزبندی)',
                      style: TextStyle(
                        color: fidelBlue,
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    _field(
                      standalonePrice,
                      'قیمت بالش به تومان',
                      keyboardType: TextInputType.number,
                    ),
                  ] else ...[
                    const Text(
                      'قیمت و موجودی هر سایز',
                      style: TextStyle(
                        color: fidelBlue,
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...productSizes.map(
                    (size) => Card(
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'سایز ${sizeLabel(size)}',
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 8),
                            _field(
                              prices[size]!,
                              'قیمت به تومان',
                              keyboardType: TextInputType.number,
                            ),
                            _field(
                              quantities[size]!,
                              'موجودی انبار',
                              keyboardType: TextInputType.number,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  ],
                ],
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: saving ? null : saveProduct,
                  child: saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('ذخیره محصول'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class BestSellersPage extends StatelessWidget {
  const BestSellersPage({super.key});

  Future<void> _move(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
    int index,
    int direction,
  ) async {
    final target = index + direction;
    if (target < 0 || target >= docs.length) return;
    final batch = db.batch();
    batch.set(
      docs[index].reference,
      {'bestsellerOrder': target},
      SetOptions(merge: true),
    );
    batch.set(
      docs[target].reference,
      {'bestsellerOrder': index},
      SetOptions(merge: true),
    );
    await batch.commit();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const Padding(
          padding: EdgeInsets.all(16),
          child: Align(
            alignment: Alignment.centerRight,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'پرفروش‌ترین محصولات',
                  style: TextStyle(
                    color: fidelBlue,
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text('انتخاب و مرتب‌سازی این بخش از قسمت محصولات انجام می‌شود.'),
              ],
            ),
          ),
        ),
        Expanded(
          child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: db
                .collection('products')
                .where('isBestseller', isEqualTo: true)
                .snapshots(),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(child: Text('خطا: ${snapshot.error}'));
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final docs = snapshot.data!.docs.toList();
              docs.sort((a, b) {
                final x = a.data()['bestsellerOrder'];
                final y = b.data()['bestsellerOrder'];
                if (x is num && y is num) return x.compareTo(y);
                if (x is num) return -1;
                if (y is num) return 1;
                return 0;
              });
              if (docs.isEmpty) {
                return const Center(
                  child: Text('هنوز محصولی به پرفروش‌ها اضافه نشده است.'),
                );
              }
              return ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: docs.length,
                itemBuilder: (context, index) {
                  final doc = docs[index];
                  final data = doc.data();
                  return Card(
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: const Color(0xFFF3EBDD),
                        child: Text('${index + 1}'),
                      ),
                      title: Text(
                        productName(data, doc.id),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: Text(
                        productCategoryLabel(productCategory(data, doc.id)) +
                            (productCategory(data, doc.id) == 'ACCESSORIES'
                                ? ' • ${accessoryTypeLabel(productAccessoryType(data))}'
                                : ''),
                      ),
                      trailing: Wrap(
                        children: [
                          IconButton(
                            onPressed: index == 0
                                ? null
                                : () => _move(docs, index, -1),
                            icon: const Icon(Icons.keyboard_arrow_up),
                          ),
                          IconButton(
                            onPressed: index == docs.length - 1
                                ? null
                                : () => _move(docs, index, 1),
                            icon: const Icon(Icons.keyboard_arrow_down),
                          ),
                          IconButton(
                            tooltip: 'حذف از پرفروش‌ها',
                            onPressed: () => doc.reference.set({
                              'isBestseller': false,
                              'bestsellerOrder': FieldValue.delete(),
                            }, SetOptions(merge: true)),
                            icon: const Icon(Icons.star, color: fidelGold),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

final List<Map<String, dynamic>> defaultBranches = [
  {
    'id': 'branch1',
    'name': 'شعبه اول فیدل',
    'address':
        'تهران، شهرک صنعتی چهاردانگه، خیابان ۲۴، بلوار صنایع شمالی، پلاک ۲۳، تشک فیدل',
    'phones': ['09331109969', '55264000', '55261436', '55261437'],
    'active': true,
  },
  {
    'id': 'branch2',
    'name': 'شعبه دوم فیدل',
    'address':
        'تهران، شهرک صنعتی چهاردانگه، خیابان رحیمی، بین خیابان اول و دوم، آلومینیوم‌کاران، پلاک ۷',
    'phones': ['09054206338', '55282990', '55282991'],
    'active': true,
  },
  {
    'id': 'factory',
    'name': 'کارخانه فیدل',
    'address':
        'تهران، کمربندی دوم تهران، واوان به سمت کهریزک، بعد از میدان عشقی، پلاک ۷',
    'phones': ['55277905'],
    'active': true,
  },
];

class BranchesPage extends StatelessWidget {
  const BranchesPage({super.key});

  Future<void> _saveDefaults(BuildContext context) async {
    try {
      final batch = db.batch();
      for (final branch in defaultBranches) {
        final data = Map<String, dynamic>.from(branch);
        final id = data.remove('id') as String;
        batch.set(
          db.collection('branches').doc(id),
          data,
          SetOptions(merge: true),
        );
      }
      await batch.commit();
      if (context.mounted) showMessage(context, 'شعب اولیه ثبت شدند.');
    } catch (e) {
      if (context.mounted) showMessage(context, 'خطا: $e');
    }
  }

  Future<void> _editBranch(
    BuildContext context, {
    String? id,
    Map<String, dynamic>? old,
  }) async {
    final name = TextEditingController(text: readText(old?['name']));
    final address = TextEditingController(text: readText(old?['address']));
    final phones = TextEditingController(
      text: (old?['phones'] as List? ?? []).join('\n'),
    );
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(id == null ? 'افزودن شعبه' : 'ویرایش شعبه'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                decoration: const InputDecoration(labelText: 'نام شعبه'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: address,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'آدرس'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: phones,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: 'شماره‌ها؛ هر شماره در یک خط',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('ذخیره'),
          ),
        ],
      ),
    );
    if (result == true &&
        name.text.trim().isNotEmpty &&
        address.text.trim().isNotEmpty) {
      final ref = id == null
          ? db.collection('branches').doc()
          : db.collection('branches').doc(id);
      await ref.set({
        'name': name.text.trim(),
        'address': address.text.trim(),
        'phones': phones.text
            .split('\n')
            .map((value) => value.trim())
            .where((value) => value.isNotEmpty)
            .toList(),
        'active': old?['active'] ?? true,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }
    name.dispose();
    address.dispose();
    phones.dispose();
  }

  Future<void> _pickBranchImage(
    BuildContext context,
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
  ) async {
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1000,
        maxHeight: 1000,
        imageQuality: 55,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (bytes.isEmpty || bytes.length > 450 * 1024) {
        if (context.mounted) {
          showMessage(context, 'حجم عکس باید کمتر از ۴۵۰ کیلوبایت باشد.');
        }
        return;
      }
      await doc.reference.set({
        'imageBase64': base64Encode(bytes),
        'imageUpdatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      if (context.mounted) showMessage(context, 'عکس شعبه ذخیره شد.');
    } catch (e) {
      if (context.mounted) showMessage(context, 'خطا در ثبت عکس شعبه: $e');
    }
  }

  Future<void> _deleteBranch(
    BuildContext context,
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('حذف شعبه'),
        content: Text('«${readText(doc.data()['name'])}» حذف شود؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (confirmed == true) await doc.reference.delete();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: db.collection('branches').snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: Text('خطا: ${snapshot.error}'));
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final docs = snapshot.data!.docs;
        return ListView(
          padding: const EdgeInsets.all(14),
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'شعب و کارخانه فیدل',
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                      color: fidelBlue,
                    ),
                  ),
                ),
                FilledButton.icon(
                  onPressed: () => _editBranch(context),
                  icon: const Icon(Icons.add),
                  label: const Text('افزودن'),
                ),
              ],
            ),
            if (docs.isEmpty) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => _saveDefaults(context),
                icon: const Icon(Icons.download),
                label: const Text('ثبت شعب اولیه فیدل'),
              ),
            ],
            const SizedBox(height: 8),
            ...docs.map((doc) {
              final data = doc.data();
              final active = data['active'] != false;
              final phones = (data['phones'] as List? ?? []).join(' - ');
              return Card(
                child: ExpansionTile(
                  leading: Icon(
                    Icons.store,
                    color: active ? fidelBlue : Colors.grey,
                  ),
                  title: Text(
                    readText(data['name']),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text(active ? 'فعال' : 'غیرفعال'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: readText(data['imageBase64']).isEmpty
                            ? 'افزودن عکس شعبه'
                            : 'تغییر عکس شعبه',
                        onPressed: () => _pickBranchImage(context, doc),
                        icon: const Icon(Icons.add_photo_alternate_outlined),
                      ),
                      const Icon(Icons.expand_more),
                    ],
                  ),
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (readText(data['imageBase64']).isNotEmpty)
                            ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Image.memory(
                                base64Decode(readText(data['imageBase64'])),
                                width: double.infinity,
                                height: 170,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) =>
                                    const SizedBox.shrink(),
                              ),
                            ),
                          const SizedBox(height: 8),
                          Text(readText(data['address'])),
                          const SizedBox(height: 8),
                          Text('تماس: $phones'),
                          Wrap(
                            children: [
                              TextButton.icon(
                                onPressed: () => _pickBranchImage(context, doc),
                                icon: const Icon(
                                  Icons.add_photo_alternate_outlined,
                                ),
                                label: Text(
                                  readText(data['imageBase64']).isEmpty
                                      ? 'افزودن عکس شعبه'
                                      : 'تغییر عکس شعبه',
                                ),
                              ),
                              if (readText(data['imageBase64']).isNotEmpty)
                                TextButton.icon(
                                  onPressed: () => doc.reference.set({
                                    'imageBase64': FieldValue.delete(),
                                  }, SetOptions(merge: true)),
                                  icon: const Icon(
                                    Icons.delete_outline,
                                    color: Colors.red,
                                  ),
                                  label: const Text('حذف عکس'),
                                ),
                              TextButton.icon(
                                onPressed: () => _editBranch(
                                  context,
                                  id: doc.id,
                                  old: data,
                                ),
                                icon: const Icon(Icons.edit),
                                label: const Text('ویرایش'),
                              ),
                              TextButton.icon(
                                onPressed: () => doc.reference.set({
                                  'active': !active,
                                }, SetOptions(merge: true)),
                                icon: Icon(
                                  active
                                      ? Icons.visibility_off
                                      : Icons.visibility,
                                ),
                                label: Text(
                                  active ? 'غیرفعال کردن' : 'فعال کردن',
                                ),
                              ),
                              TextButton.icon(
                                onPressed: () => _deleteBranch(context, doc),
                                icon: const Icon(
                                  Icons.delete_outline,
                                  color: Colors.red,
                                ),
                                label: const Text('حذف'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        );
      },
    );
  }
}

// -------------------- مدیریت ویدئوها --------------------

class VideosPage extends StatefulWidget {
  const VideosPage({super.key});

  @override
  State<VideosPage> createState() => _VideosPageState();
}

class _VideosPageState extends State<VideosPage> {
  bool uploading = false;
  double uploadProgress = 0;

  Future<void> _editVideo({
    String? id,
    Map<String, dynamic>? old,
  }) async {
    final title = TextEditingController(text: readText(old?['title']));
    final description =
        TextEditingController(text: readText(old?['description']));
    XFile? selectedVideo;

    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text(id == null ? 'افزودن ویدئو' : 'ویرایش ویدئو'),
              content: SizedBox(
                width: 480,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(
                        controller: title,
                        decoration: const InputDecoration(
                          labelText: 'عنوان ویدئو',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: description,
                        maxLines: 3,
                        decoration: const InputDecoration(
                          labelText: 'توضیحات ویدئو (اختیاری)',
                        ),
                      ),
                      const SizedBox(height: 16),
                      OutlinedButton.icon(
                        onPressed: () async {
                          try {
                            final picked = await ImagePicker().pickVideo(
                              source: ImageSource.gallery,
                              maxDuration: const Duration(minutes: 10),
                            );
                            if (picked != null) {
                              setDialogState(() => selectedVideo = picked);
                            }
                          } catch (e) {
                            if (context.mounted) {
                              showMessage(context, 'انتخاب ویدئو ناموفق بود: $e');
                            }
                          }
                        },
                        icon: const Icon(Icons.video_library),
                        label: Text(
                          selectedVideo == null
                              ? (id == null
                                  ? 'انتخاب ویدئو از گالری'
                                  : 'انتخاب ویدئوی جایگزین')
                              : 'ویدئوی انتخاب‌شده: ${selectedVideo!.name}',
                        ),
                      ),
                      if (id != null && selectedVideo == null)
                        const Padding(
                          padding: EdgeInsets.only(top: 8),
                          child: Text(
                            'اگر ویدئوی جدید انتخاب نکنید، ویدئوی قبلی حفظ می‌شود.',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.black54,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('انصراف'),
                ),
                FilledButton(
                  onPressed: () {
                    if (title.text.trim().isEmpty) {
                      showMessage(context, 'عنوان ویدئو را وارد کنید.');
                      return;
                    }
                    if (id == null && selectedVideo == null) {
                      showMessage(context, 'ابتدا یک ویدئو از گالری انتخاب کنید.');
                      return;
                    }
                    Navigator.pop(dialogContext, true);
                  },
                  child: const Text('ادامه و ذخیره'),
                ),
              ],
            );
          },
        );
      },
    );

    if (result == true) {
      await _saveVideo(
        id: id,
        old: old,
        title: title.text.trim(),
        description: description.text.trim(),
        selectedVideo: selectedVideo,
      );
    }

    title.dispose();
    description.dispose();
  }

  String _videoContentType(String path) {
    final extension = path.split('.').last.toLowerCase();
    switch (extension) {
      case 'mov':
        return 'video/quicktime';
      case 'webm':
        return 'video/webm';
      case '3gp':
        return 'video/3gpp';
      case 'mkv':
        return 'video/x-matroska';
      case 'avi':
        return 'video/x-msvideo';
      case 'm4v':
        return 'video/x-m4v';
      case 'mpeg':
      case 'mpg':
        return 'video/mpeg';
      default:
        return 'video/mp4';
    }
  }

  Future<String> _firebaseAdminToken() async {
    if (!FidelApi.instance.isLoggedIn) {
      throw Exception('فقط مدیر برنامه اجازه مدیریت ویدئوها را دارد.');
    }
    await FidelApi.instance.me();
    final token = FidelApi.instance.idToken;
    if (token == null || token.isEmpty) {
      throw Exception('دریافت مجوز مدیر ناموفق بود. دوباره وارد پنل شوید.');
    }
    return token;
  }

  Future<Map<String, dynamic>> _callVideoManager(
    Map<String, dynamic> body,
  ) async {
    final token = await _firebaseAdminToken();
    final client = HttpClient();
    try {
      final request = await client.postUrl(Uri.parse(_videoManagerFunctionUrl));
      request.headers.set('apikey', _supabasePublishableKey);
      request.headers.set('Authorization', 'Bearer $token');
      request.headers.set('Content-Type', 'application/json');
      request.add(utf8.encode(jsonEncode(body)));
      final response = await request.close();
      final responseText = await response.transform(utf8.decoder).join();
      Map<String, dynamic> decoded = {};
      try {
        final value = jsonDecode(responseText);
        if (value is Map<String, dynamic>) decoded = value;
      } catch (_) {}
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception(
          readText(decoded['error'], 'خطای سرور ویدئو (${response.statusCode})'),
        );
      }
      return decoded;
    } finally {
      client.close(force: true);
    }
  }

  String _encodeStoragePath(String path) =>
      path.split('/').map(Uri.encodeComponent).join('/');

  Future<void> _deleteSupabaseVideo(String path) async {
    if (path.isEmpty || path.contains('..') || path.startsWith('/')) return;
    await _callVideoManager({'action': 'delete', 'path': path});
  }

  String _supabasePublicVideoUrl(String path) =>
      '$_supabaseProjectUrl/storage/v1/object/public/'
      '$_videoBucket/${_encodeStoragePath(path)}';

  Future<void> _deletePreviousVideo(
    Map<String, dynamic>? old,
    String newPath,
  ) async {
    if (old == null) return;
    final oldPath = readText(old['storagePath']);
    if (oldPath.isEmpty || oldPath == newPath) return;
    try {
      if (readText(old['storageProvider']) == 'supabase') {
        await _deleteSupabaseVideo(oldPath);
      } else {
        // فایل‌های قدیمی Firebase هنگام جایگزینی، پاک‌سازی می‌شوند.
        await FirebaseStorage.instance.ref().child(oldPath).delete();
      }
    } catch (_) {
      // پاک‌سازی فایل قبلی نباید ذخیره ویدئوی جدید را ناموفق کند.
    }
  }

  Future<void> _saveVideo({
    String? id,
    Map<String, dynamic>? old,
    required String title,
    required String description,
    XFile? selectedVideo,
  }) async {
    if (uploading) return;

    setState(() {
      uploading = true;
      uploadProgress = 0;
    });

    String? newStoragePath;

    try {
      final docRef = id == null
          ? db.collection('videos').doc()
          : db.collection('videos').doc(id);

      String videoUrl = readText(old?['url']);
      String storagePath = readText(old?['storagePath']);
      String storageProvider = readText(old?['storageProvider']);

      if (selectedVideo != null) {
        final contentType = _videoContentType(selectedVideo.name);
        final signed = await _callVideoManager({
          'action': 'create-upload',
          'filename': selectedVideo.name,
          'contentType': contentType,
        });
        final path = readText(signed['path']);
        final uploadToken = readText(signed['token']);
        if (path.isEmpty || uploadToken.isEmpty) {
          throw Exception('نشانی امن آپلود از سرور دریافت نشد.');
        }
        newStoragePath = path;

        final file = File(selectedVideo.path);
        if (!await file.exists()) {
          throw Exception('فایل انتخاب‌شده پیدا نشد.');
        }
        final length = await file.length();
        if (length <= 0) throw Exception('فایل ویدئو خالی است.');
        if (length > _maxVideoBytes) {
          throw Exception('حجم ویدئو نباید بیشتر از ۵۰ مگابایت باشد.');
        }
        final bytes = await file.readAsBytes();
        final uri = Uri.parse(
          '$_supabaseProjectUrl/storage/v1/object/upload/sign/'
          '$_videoBucket/${_encodeStoragePath(path)}',
        ).replace(queryParameters: {'token': uploadToken});
        final client = HttpClient();
        try {
          final request = await client.putUrl(uri);
          request.headers.set('apikey', _supabasePublishableKey);
          request.headers.set('Content-Type', contentType);
          request.headers.set('Content-Length', bytes.length);
          request.add(bytes);
          if (mounted) setState(() => uploadProgress = 0.35);
          final response = await request.close();
          final responseText = await response.transform(utf8.decoder).join();
          if (response.statusCode < 200 || response.statusCode >= 300) {
            throw Exception('آپلود ویدئو ناموفق بود: $responseText');
          }
        } finally {
          client.close(force: true);
        }
        if (mounted) setState(() => uploadProgress = 0.85);
        videoUrl = _supabasePublicVideoUrl(path);
        storagePath = path;
        storageProvider = 'supabase';
      }

      await docRef.set({
        'title': title,
        'description': description,
        'url': videoUrl,
        'storagePath': storagePath,
        'storageProvider': storageProvider,
        'updatedAt': FieldValue.serverTimestamp(),
        if (id == null) 'createdAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (selectedVideo != null) {
        await _deletePreviousVideo(old, newStoragePath ?? '');
      }
      if (mounted) showMessage(context, 'ویدئو با موفقیت ذخیره شد.');
    } catch (e) {
      if (newStoragePath != null) {
        try {
          await _deleteSupabaseVideo(newStoragePath);
        } catch (_) {}
      }
      if (mounted) showMessage(context, 'خطا در ذخیره ویدئو: $e');
    } finally {
      if (mounted) {
        setState(() {
          uploading = false;
          uploadProgress = 0;
        });
      }
    }
  }

  Future<void> _deleteVideo(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
  ) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('حذف ویدئو'),
        content: Text('«${readText(doc.data()['title'])}» حذف شود؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );

    if (yes != true) return;

    try {
      final data = doc.data();
      final path = readText(data['storagePath']);
      if (path.isNotEmpty) {
        if (readText(data['storageProvider']) == 'supabase') {
          await _deleteSupabaseVideo(path);
        } else {
          try {
            await FirebaseStorage.instance.ref().child(path).delete();
          } on FirebaseException catch (e) {
            if (e.code != 'object-not-found') rethrow;
          }
        }
      }
      await doc.reference.delete();
      if (mounted) showMessage(context, 'ویدئو حذف شد.');
    } catch (e) {
      if (mounted) showMessage(context, 'خطا در حذف ویدئو: $e');
    }
  }

  Future<void> _openVideo(
    BuildContext context,
    Map<String, dynamic> data,
  ) async {
    final url = readText(data['url']);
    if (url.isNotEmpty) {
      await openFidelLink(context, url);
    } else {
      showMessage(context, 'آدرس ویدئو ثبت نشده است.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: db.collection('videos').snapshots(),
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(child: Text('خطا: ${snapshot.error}'));
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }

            final docs = [...snapshot.data!.docs];
            docs.sort((a, b) {
              final at = a.data()['createdAt'];
              final bt = b.data()['createdAt'];
              if (at is Timestamp && bt is Timestamp) {
                return bt.compareTo(at);
              }
              return 0;
            });

            return ListView(
              padding: const EdgeInsets.all(14),
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'ویدئوهای فیدل',
                        style: TextStyle(
                          color: fidelBlue,
                          fontSize: 19,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: uploading ? null : () => _editVideo(),
                      icon: const Icon(Icons.add),
                      label: const Text('افزودن ویدئو'),
                    ),
                  ],
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'ویدئو را مستقیماً از گالری گوشی انتخاب و در فضای ذخیره‌سازی فیدل بارگذاری کنید.',
                  ),
                ),
                if (docs.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(
                      child: Text('هنوز ویدئویی ثبت نشده است.'),
                    ),
                  ),
                ...docs.map((doc) {
                  final data = doc.data();
                  final hasFile =
                      readText(data['storagePath']).isNotEmpty;
                  return Card(
                    child: ListTile(
                      leading: Icon(
                        hasFile
                            ? Icons.video_file
                            : Icons.play_circle_outline,
                        color: fidelBlue,
                        size: 34,
                      ),
                      title: Text(
                        readText(data['title']),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: Text(
                        [
                          readText(data['description']),
                          hasFile
                              ? 'فایل در فضای ذخیره‌سازی فیدل'
                              : 'ویدئوی قدیمی با لینک',
                        ].where((s) => s.isNotEmpty).join('\n'),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                      isThreeLine:
                          readText(data['description']).isNotEmpty,
                      onTap: () => _openVideo(context, data),
                      trailing: PopupMenuButton<String>(
                        onSelected: (value) {
                          if (value == 'edit') {
                            _editVideo(id: doc.id, old: data);
                          }
                          if (value == 'delete') {
                            _deleteVideo(doc);
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: 'edit',
                            child: Text('ویرایش / جایگزینی ویدئو'),
                          ),
                          PopupMenuItem(
                            value: 'delete',
                            child: Text('حذف ویدئو'),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ],
            );
          },
        ),
        if (uploading)
          Positioned.fill(
            child: Container(
              color: Colors.black26,
              child: Center(
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'در حال بارگذاری ویدئو...',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 16),
                        SizedBox(
                          width: 220,
                          child: LinearProgressIndicator(
                            value: uploadProgress > 0
                                ? uploadProgress
                                : null,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          uploadProgress > 0
                              ? '${(uploadProgress * 100).toStringAsFixed(0)}٪'
                              : 'لطفاً صبر کنید',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}



// -------------------- افتخارات و مجوزهای فیدل --------------------

class HonorsPage extends StatefulWidget {
  const HonorsPage({super.key});

  @override
  State<HonorsPage> createState() => _HonorsPageState();
}

class _HonorsPageState extends State<HonorsPage> {
  bool saving = false;

  Widget _imageWidget(
    Map<String, dynamic> image, {
    double? width,
    double? height,
    BoxFit fit = BoxFit.cover,
  }) {
    final encoded = readText(image['base64']);
    if (encoded.isNotEmpty) {
      try {
        return Image.memory(
          base64Decode(encoded),
          width: width,
          height: height,
          fit: fit,
          errorBuilder: (_, __, ___) => const Icon(Icons.broken_image),
        );
      } catch (_) {
        return const Icon(Icons.broken_image);
      }
    }
    // سازگاری با عکس‌های قدیمی که قبلاً در Storage ذخیره شده‌اند.
    final url = readText(image['url']);
    if (url.isNotEmpty) {
      return Image.network(
        url,
        width: width,
        height: height,
        fit: fit,
        errorBuilder: (_, __, ___) => const Icon(Icons.broken_image),
      );
    }
    return const Icon(Icons.image_not_supported_outlined);
  }

  Future<void> _editHonor({
    String? id,
    Map<String, dynamic>? old,
  }) async {
    final title = TextEditingController(text: readText(old?['title']));
    final description =
        TextEditingController(text: readText(old?['description']));
    final oldImages = (old?['images'] as List? ?? [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    final selectedImages = <XFile>[];

    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text(
                id == null ? 'افزودن افتخار یا مجوز' : 'ویرایش افتخار یا مجوز',
              ),
              content: SizedBox(
                width: 520,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(
                        controller: title,
                        decoration: const InputDecoration(
                          labelText: 'عنوان افتخار یا مجوز',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: description,
                        maxLines: 3,
                        decoration: const InputDecoration(
                          labelText: 'توضیحات (اختیاری)',
                        ),
                      ),
                      const SizedBox(height: 14),
                      Align(
                        alignment: Alignment.centerRight,
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            try {
                              final picked = await ImagePicker().pickMultiImage(
                                imageQuality: 45,
                                maxWidth: 1000,
                                maxHeight: 1000,
                              );
                              if (picked.isNotEmpty) {
                                setDialogState(() => selectedImages.addAll(picked));
                              }
                            } catch (e) {
                              if (context.mounted) {
                                showMessage(context, 'انتخاب عکس ناموفق بود: $e');
                              }
                            }
                          },
                          icon: const Icon(Icons.add_photo_alternate_outlined),
                          label: const Text('افزودن عکس از گالری'),
                        ),
                      ),
                      const Padding(
                        padding: EdgeInsets.only(bottom: 8),
                        child: Text(
                          'عکس‌ها بدون Firebase Storage در Firestore ذخیره می‌شوند. برای هر مجوز، حجم کل عکس‌ها باید کمتر از ۷۰۰ کیلوبایت باشد.',
                          style: TextStyle(fontSize: 11, color: Colors.black54),
                        ),
                      ),
                      if (oldImages.isEmpty && selectedImages.isEmpty)
                        const Text(
                          'هنوز عکسی برای این مورد انتخاب نشده است.',
                          style: TextStyle(color: Colors.black54),
                        ),
                      ...oldImages.asMap().entries.map((entry) {
                        final image = entry.value;
                        return Card(
                          child: ListTile(
                            leading: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: _imageWidget(
                                image,
                                width: 54,
                                height: 54,
                              ),
                            ),
                            title: Text('تصویر ثبت‌شده ${entry.key + 1}'),
                            subtitle: Text(
                              readText(image['base64']).isNotEmpty
                                  ? 'ذخیره‌شده در Firestore'
                                  : 'تصویر قدیمی',
                            ),
                            trailing: IconButton(
                              tooltip: 'حذف تصویر',
                              onPressed: () {
                                setDialogState(() => oldImages.removeAt(entry.key));
                              },
                              icon: const Icon(
                                Icons.delete_outline,
                                color: Colors.red,
                              ),
                            ),
                          ),
                        );
                      }),
                      ...selectedImages.asMap().entries.map((entry) {
                        return Card(
                          child: ListTile(
                            leading: const Icon(
                              Icons.image_outlined,
                              color: fidelBlue,
                            ),
                            title: Text(
                              entry.value.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: const Text('پس از ذخیره در Firestore ثبت می‌شود'),
                            trailing: IconButton(
                              tooltip: 'حذف از فهرست',
                              onPressed: () => setDialogState(
                                () => selectedImages.removeAt(entry.key),
                              ),
                              icon: const Icon(Icons.close, color: Colors.red),
                            ),
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('انصراف'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: const Text('ذخیره'),
                ),
              ],
            );
          },
        );
      },
    );

    if (result == true) {
      if (title.text.trim().isEmpty) {
        if (mounted) showMessage(context, 'عنوان را وارد کنید.');
      } else {
        setState(() => saving = true);
        try {
          final images = List<Map<String, dynamic>>.from(oldImages);
          var totalBytes = 0;
          for (final image in images) {
            totalBytes += readText(image['base64']).length;
          }
          for (final file in selectedImages) {
            final bytes = await file.readAsBytes();
            if (bytes.isEmpty || bytes.length > 300 * 1024) {
              throw Exception('هر عکس باید کمتر از ۳۰۰ کیلوبایت باشد.');
            }
            totalBytes += base64Encode(bytes).length;
            if (totalBytes > 700 * 1024) {
              throw Exception('حجم کل عکس‌های این مجوز زیاد است؛ چند عکس را حذف کنید.');
            }
            images.add({
              'base64': base64Encode(bytes),
              'name': file.name,
            });
          }

          final ref = id == null
              ? db.collection('honors').doc()
              : db.collection('honors').doc(id);
          await ref.set({
            'title': title.text.trim(),
            'description': description.text.trim(),
            'images': images,
            'updatedAt': FieldValue.serverTimestamp(),
            if (id == null) 'createdAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
          if (mounted) showMessage(context, 'اطلاعات افتخار یا مجوز ذخیره شد.');
        } catch (e) {
          if (mounted) showMessage(context, 'خطا در ذخیره: $e');
        } finally {
          if (mounted) setState(() => saving = false);
        }
      }
    }

    title.dispose();
    description.dispose();
  }

  Future<void> _deleteHonor(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('حذف افتخار یا مجوز'),
        content: Text('«${readText(doc.data()['title'])}» حذف شود؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await doc.reference.delete();
      if (mounted) showMessage(context, 'مورد انتخاب‌شده حذف شد.');
    } catch (e) {
      if (mounted) showMessage(context, 'خطا در حذف: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: db.collection('honors').snapshots(),
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(child: Text('خطا: ${snapshot.error}'));
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final docs = snapshot.data!.docs.toList()
              ..sort((a, b) {
                final aTime = a.data()['createdAt'];
                final bTime = b.data()['createdAt'];
                if (aTime is Timestamp && bTime is Timestamp) {
                  return bTime.compareTo(aTime);
                }
                return 0;
              });

            return ListView(
              padding: const EdgeInsets.all(14),
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'افتخارات و مجوزهای فیدل',
                        style: TextStyle(
                          color: fidelBlue,
                          fontSize: 19,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: saving ? null : () => _editHonor(),
                      icon: const Icon(Icons.add),
                      label: const Text('افزودن'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'عنوان، توضیحات و چند تصویر برای هر افتخار یا مجوز ثبت کنید.',
                  style: TextStyle(color: Colors.black54),
                ),
                const SizedBox(height: 10),
                if (docs.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(
                        child: Text('هنوز افتخار یا مجوزی ثبت نشده است.'),
                      ),
                    ),
                  ),
                ...docs.map((doc) {
                  final data = doc.data();
                  final images = (data['images'] as List? ?? [])
                      .whereType<Map>()
                      .map((item) => Map<String, dynamic>.from(item))
                      .toList();
                  return Card(
                    child: ExpansionTile(
                      leading: const Icon(
                        Icons.workspace_premium,
                        color: fidelGold,
                        size: 30,
                      ),
                      title: Text(
                        readText(data['title'], 'بدون عنوان'),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: Text('${images.length} تصویر'),
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (readText(data['description']).isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: Text(readText(data['description'])),
                                ),
                              if (images.isNotEmpty)
                                SizedBox(
                                  height: 145,
                                  child: ListView.separated(
                                    scrollDirection: Axis.horizontal,
                                    itemCount: images.length,
                                    separatorBuilder: (_, __) =>
                                        const SizedBox(width: 8),
                                    itemBuilder: (context, index) {
                                      return ClipRRect(
                                        borderRadius: BorderRadius.circular(10),
                                        child: _imageWidget(
                                          images[index],
                                          width: 120,
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              const SizedBox(height: 8),
                              Wrap(
                                children: [
                                  TextButton.icon(
                                    onPressed: saving
                                        ? null
                                        : () => _editHonor(id: doc.id, old: data),
                                    icon: const Icon(Icons.edit),
                                    label: const Text('ویرایش و تصاویر'),
                                  ),
                                  TextButton.icon(
                                    onPressed: saving
                                        ? null
                                        : () => _deleteHonor(doc),
                                    icon: const Icon(
                                      Icons.delete_outline,
                                      color: Colors.red,
                                    ),
                                    label: const Text('حذف'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ],
            );
          },
        ),
        if (saving)
          Positioned.fill(
            child: Container(
              color: Colors.black26,
              child: const Center(
                child: Card(
                  child: Padding(
                    padding: EdgeInsets.all(22),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 12),
                        Text('در حال ذخیره افتخار یا مجوز...'),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

// -------------------- تنظیمات ارتباطی --------------------

class ContactSettingsPage extends StatefulWidget {
  const ContactSettingsPage({super.key});

  @override
  State<ContactSettingsPage> createState() => _ContactSettingsPageState();
}

class _ContactSettingsPageState extends State<ContactSettingsPage> {
  static const Map<String, String> fields = {
    'whatsapp': 'شماره یا لینک واتساپ',
    'eitaa': 'لینک ایتا',
    'rubika': 'لینک روبیکا',
    'bale': 'لینک بله',
    'telegram': 'لینک تلگرام',
    'website': 'آدرس وب‌سایت',
    'instagram': 'آدرس اینستاگرام',
  };

  Future<void> _edit(Map<String, dynamic> old) async {
    final controllers = <String, TextEditingController>{
      for (final entry in fields.entries)
        entry.key: TextEditingController(text: readText(old[entry.key])),
    };
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('ویرایش راه‌های ارتباطی'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: fields.entries.map((entry) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: TextField(
                    controller: controllers[entry.key],
                    decoration: InputDecoration(labelText: entry.value),
                  ),
                );
              }).toList(),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('ذخیره'),
          ),
        ],
      ),
    );
    if (result == true) {
      final data = <String, dynamic>{
        for (final entry in controllers.entries)
          entry.key: entry.value.text.trim(),
        'updatedAt': FieldValue.serverTimestamp(),
      };
      await db
          .collection('contact_settings')
          .doc('main')
          .set(data, SetOptions(merge: true));
      if (mounted) showMessage(context, 'اطلاعات ارتباطی ذخیره شد.');
    }
    for (final controller in controllers.values) {
      controller.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: db.collection('contact_settings').doc('main').snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: Text('خطا: ${snapshot.error}'));
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final data = snapshot.data!.data() ?? {};
        return ListView(
          padding: const EdgeInsets.all(14),
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'راه‌های ارتباطی فیدل',
                    style: TextStyle(
                      color: fidelBlue,
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                FilledButton.icon(
                  onPressed: () => _edit(data),
                  icon: const Icon(Icons.edit),
                  label: const Text('ویرایش'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ...fields.entries.map((entry) {
              final value = readText(data[entry.key]);
              return Card(
                child: ListTile(
                  leading: const Icon(Icons.link, color: fidelBlue),
                  title: Text(entry.value),
                  subtitle: Text(
                    value.isEmpty ? 'ثبت نشده' : value,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: value.isEmpty
                      ? null
                      : () => openFidelLink(
                            context,
                            value,
                            platform: entry.key,
                          ),
                ),
              );
            }),
            const Padding(
              padding: EdgeInsets.all(8),
              child: Text(
                'این اطلاعات در مسیر contact_settings/main ذخیره می‌شود. برای نمایش تغییرات در اپ مشتری، اپ مشتری نیز باید همین مسیر را بخواند.',
                style: TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ),
          ],
        );
      },
    );
  }
}
