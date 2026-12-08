import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart' as intl;
import 'package:url_launcher/url_launcher.dart';

const Color fidelBlue = Color(0xFF12345A);
const Color fidelGold = Color(0xFFC5A66A);
final FirebaseFirestore db = FirebaseFirestore.instance;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  runApp(const FidelCustomerApp());
}

class FidelCustomerApp extends StatelessWidget {
  const FidelCustomerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'فیدل شاپ',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: fidelBlue),
        scaffoldBackgroundColor: const Color(0xFFF7F8FA),
        appBarTheme: const AppBarTheme(
          backgroundColor: fidelBlue,
          foregroundColor: Colors.white,
          centerTitle: true,
        ),
      ),
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child!,
      ),
      home: const CustomerMainPage(),
    );
  }
}

String textOf(dynamic value, [String fallback = '']) {
  if (value == null) return fallback;
  final text = value.toString().trim();
  return text.isEmpty ? fallback : text;
}

String faDigits(String value) {
  const en = '0123456789';
  const fa = '۰۱۲۳۴۵۶۷۸۹';
  for (var i = 0; i < 10; i++) {
    value = value.replaceAll(en[i], fa[i]);
  }
  return value;
}

String enDigits(String value) {
  const fa = '۰۱۲۳۴۵۶۷۸۹';
  const ar = '٠١٢٣٤٥٦٧٨٩';
  for (var i = 0; i < 10; i++) {
    value = value.replaceAll(fa[i], '$i').replaceAll(ar[i], '$i');
  }
  return value;
}

String priceText(dynamic value) {
  if (value == null) return 'قیمت ثبت نشده';
  final raw = enDigits(value.toString())
      .replaceAll(',', '')
      .replaceAll('٬', '')
      .replaceAll('تومان', '')
      .trim();
  final number = num.tryParse(raw);
  if (number == null) return 'قیمت ثبت نشده';
  return '${faDigits(intl.NumberFormat('#,###', 'en_US').format(number))} تومان';
}

String productName(Map<String, dynamic> data, String id) {
  return textOf(
    data['name'] ?? data['نام'] ?? data['نام_محصول'],
    id.replaceAll('_plus', '').replaceAll('_economy', ''),
  );
}

String productCategory(Map<String, dynamic> data, String id) {
  final value = textOf(data['category'] ?? data['دسته‌بندی']).toLowerCase();
  return value.contains('plus') ||
          value.contains('پلاس') ||
          id.toLowerCase().endsWith('_plus')
      ? 'plus'
      : 'economy';
}

String sizeLabel(int size) {
  if (size == 70) return '۷۰ × ۱۳۰';
  if (size == 80) return '۸۰ × ۱۸۰';
  return '${faDigits('$size')} × ۲۰۰';
}

dynamic productPrice(Map<String, dynamic> data, int size) {
  final prices = data['price'] ?? data['prices'] ?? data['قیمت'];
  if (prices is Map) {
    final found = prices['$size'] ??
        prices['${size}cm'] ??
        prices['${size}x200'] ??
        prices['${size}×200'];
    if (found != null) return found;
  }
  return data['price_$size'] ??
      data['price$size'] ??
      data['${size}_price'] ??
      (prices is num || prices is String ? prices : null);
}

void snack(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message)),
  );
}

Future<void> openExternal(BuildContext context, String raw) async {
  var value = raw.trim();
  if (value.isEmpty) {
    snack(context, 'اطلاعات این راه ارتباطی ثبت نشده است.');
    return;
  }
  if (!value.startsWith('http://') &&
      !value.startsWith('https://') &&
      !value.startsWith('tel:') &&
      !value.startsWith('mailto:')) {
    value = 'https://$value';
  }
  try {
    final launched = await launchUrl(
      Uri.parse(value),
      mode: LaunchMode.externalApplication,
    );
    if (!launched && context.mounted) snack(context, 'باز کردن لینک ممکن نشد.');
  } catch (_) {
    if (context.mounted) snack(context, 'لینک معتبر نیست.');
  }
}

String normalizePhone(String value) {
  var number = value.replaceAll(RegExp(r'[^0-9]'), '');
  if (number.startsWith('00')) {
    number = number.substring(2);
  } else if (number.startsWith('0')) {
    number = '98${number.substring(1)}';
  }
  return number;
}

Future<void> orderWhatsApp(BuildContext context, String message) async {
  try {
    var number = '';
    final contact = await db.collection('contact_settings').doc('main').get();
    number = textOf(contact.data()?['whatsapp']);
    if (number.isEmpty) {
      final old = await db.collection('app_settings').doc('contact').get();
      number = textOf(old.data()?['whatsappNumber']);
    }
    number = normalizePhone(number);
    if (number.isEmpty) {
      if (context.mounted) snack(context, 'شماره واتساپ شرکت ثبت نشده است.');
      return;
    }
    final uri = Uri.https('wa.me', '/$number', {'text': message});
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && context.mounted) snack(context, 'باز کردن واتساپ ممکن نشد.');
  } catch (_) {
    if (context.mounted) snack(context, 'ارتباط با سرور برقرار نشد.');
  }
}

Widget imagePlaceholder([double height = 170]) => Container(
  height: height,
  width: double.infinity,
  color: const Color(0xFFF0F2F5),
  alignment: Alignment.center,
  child: const Icon(Icons.bed_outlined, size: 60, color: fidelBlue),
);

// نمایش گالری مطابق ساختار پنل مدیریت:
// product_images/{productId}/images/{imageId}
class ProductGallery extends StatelessWidget {
  final String productId;
  final double height;

  const ProductGallery({
    super.key,
    required this.productId,
    this.height = 200,
  });

  @override
  Widget build(BuildContext context) {
    final ref = db.collection('product_images').doc(productId).collection('images');
    return SizedBox(
      height: height,
      child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: ref.orderBy('sortOrder').snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasData && snapshot.data!.docs.isNotEmpty) {
            final docs = [...snapshot.data!.docs];
            docs.sort((a, b) {
              final ap = a.data()['isPrimary'] == true ? 0 : 1;
              final bp = b.data()['isPrimary'] == true ? 0 : 1;
              if (ap != bp) return ap.compareTo(bp);
              final x = a.data()['sortOrder'];
              final y = b.data()['sortOrder'];
              return ((x is num) ? x : 0).compareTo((y is num) ? y : 0);
            });
            final bytes = <Uint8List>[];
            for (final doc in docs) {
              final encoded = textOf(doc.data()['base64']);
              if (encoded.isEmpty) continue;
              try {
                bytes.add(base64Decode(encoded));
              } catch (_) {}
            }
            if (bytes.isNotEmpty) return _GalleryPager(images: bytes, height: height);
          }
          return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: db.collection('product_images').doc(productId).snapshots(),
            builder: (context, old) {
              final encoded = textOf(old.data?.data()?['base64']);
              if (encoded.isNotEmpty) {
                try {
                  return Image.memory(
                    base64Decode(encoded),
                    height: height,
                    width: double.infinity,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => imagePlaceholder(height),
                  );
                } catch (_) {}
              }
              return imagePlaceholder(height);
            },
          );
        },
      ),
    );
  }
}

class _GalleryPager extends StatefulWidget {
  final List<Uint8List> images;
  final double height;
  const _GalleryPager({required this.images, required this.height});

  @override
  State<_GalleryPager> createState() => _GalleryPagerState();
}

class _GalleryPagerState extends State<_GalleryPager> {
  int index = 0;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        PageView.builder(
          itemCount: widget.images.length,
          onPageChanged: (value) => setState(() => index = value),
          itemBuilder: (_, i) => Image.memory(
            widget.images[i],
            width: double.infinity,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => imagePlaceholder(widget.height),
          ),
        ),
        if (widget.images.length > 1)
          Positioned(
            bottom: 8,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '${faDigits('${index + 1}')} / ${faDigits('${widget.images.length}')}', 
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class CustomerMainPage extends StatefulWidget {
  const CustomerMainPage({super.key});

  @override
  State<CustomerMainPage> createState() => _CustomerMainPageState();
}

class _CustomerMainPageState extends State<CustomerMainPage> {
  int selected = 0;
  final pages = const [
    HomePage(),
    ProductsPage(),
    AboutPage(),
    BranchesPage(),
    ContactPage(),
  ];
  final titles = const ['فیدل شاپ', 'محصولات', 'درباره فیدل', 'شعب و نمایندگی‌ها', 'ارتباط با ما'];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(titles[selected], style: const TextStyle(fontWeight: FontWeight.bold))),
      body: IndexedStack(index: selected, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: selected,
        onDestinationSelected: (value) => setState(() => selected = value),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'خانه'),
          NavigationDestination(icon: Icon(Icons.bed_outlined), selectedIcon: Icon(Icons.bed), label: 'محصولات'),
          NavigationDestination(icon: Icon(Icons.info_outline), selectedIcon: Icon(Icons.info), label: 'درباره ما'),
          NavigationDestination(icon: Icon(Icons.store_outlined), selectedIcon: Icon(Icons.store), label: 'شعب'),
          NavigationDestination(icon: Icon(Icons.support_agent_outlined), selectedIcon: Icon(Icons.support_agent), label: 'ارتباط'),
        ],
      ),
    );
  }
}

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: db.collection('app_settings').doc('main').snapshots(),
      builder: (context, snapshot) {
        final data = snapshot.data?.data() ?? {};
        final slogan = textOf(data['slogan'], 'کیفیت رمز ماندگاریست');
        final intro = textOf(data['homeDescription'] ?? data['intro'],
            'با محصولات فیدل، انتخابی مطمئن برای خوابی آسوده داشته باشید.');
        final logo = textOf(data['logoUrl']);
        return ListView(
          padding: const EdgeInsets.all(14),
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(color: fidelBlue, borderRadius: BorderRadius.circular(20)),
              child: Column(
                children: [
                  if (logo.isNotEmpty)
                    Image.network(logo, height: 75, errorBuilder: (_, __, ___) => Image.asset('assets/logo.png', height: 75))
                  else
                    Image.asset('assets/logo.png', height: 75,
                        errorBuilder: (_, __, ___) => const Icon(Icons.bed, size: 60, color: Colors.white)),
                  const SizedBox(height: 12),
                  Text(slogan, textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 9),
                  Text(intro, textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white70, height: 1.8)),
                ],
              ),
            ),
            const SizedBox(height: 22),
            const Text('پرفروش‌های فیدل', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: fidelBlue)),
            const SizedBox(height: 10),
            StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: db.collection('products').where('isBestseller', isEqualTo: true).snapshots(),
              builder: (context, products) {
                if (products.hasError) return const Text('دریافت پرفروش‌ها با مشکل مواجه شد.');
                if (!products.hasData) return const Center(child: CircularProgressIndicator());
                final docs = [...products.data!.docs];
                docs.sort((a, b) {
                  final x = a.data()['bestsellerOrder'];
                  final y = b.data()['bestsellerOrder'];
                  if (x is num && y is num) return x.compareTo(y);
                  if (x is num) return -1;
                  if (y is num) return 1;
                  return productName(a.data(), a.id).compareTo(productName(b.data(), b.id));
                });
                if (docs.isEmpty) {
                  return const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('هنوز محصولی به فهرست پرفروش‌ها اضافه نشده است.')));
                }
                return Column(children: docs.map((doc) => ProductCard(productId: doc.id, data: doc.data())).toList());
              },
            ),
          ],
        );
      },
    );
  }
}

class ProductsPage extends StatefulWidget {
  const ProductsPage({super.key});
  @override
  State<ProductsPage> createState() => _ProductsPageState();
}

class _ProductsPageState extends State<ProductsPage> {
  String category = 'economy';

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'economy', label: Text('اکونومی'), icon: Icon(Icons.bed_outlined)),
              ButtonSegment(value: 'plus', label: Text('پلاس'), icon: Icon(Icons.star_outline)),
            ],
            selected: {category},
            onSelectionChanged: (values) => setState(() => category = values.first),
          ),
        ),
        Expanded(
          child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: db.collection('products').snapshots(),
            builder: (context, snapshot) {
              if (snapshot.hasError) return const Center(child: Text('دریافت محصولات با خطا مواجه شد.'));
              if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
              final docs = snapshot.data!.docs.where((doc) => productCategory(doc.data(), doc.id) == category).toList();
              docs.sort((a, b) {
                final x = a.data()['sortOrder'];
                final y = b.data()['sortOrder'];
                if (x is num && y is num) return x.compareTo(y);
                if (x is num) return -1;
                if (y is num) return 1;
                return productName(a.data(), a.id).compareTo(productName(b.data(), b.id));
              });
              if (docs.isEmpty) return const Center(child: Text('در این گروه محصولی ثبت نشده است.'));
              return ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: docs.length,
                itemBuilder: (_, i) => ProductCard(productId: docs[i].id, data: docs[i].data()),
              );
            },
          ),
        ),
      ],
    );
  }
}

class ProductCard extends StatefulWidget {
  final String productId;
  final Map<String, dynamic> data;
  const ProductCard({super.key, required this.productId, required this.data});

  @override
  State<ProductCard> createState() => _ProductCardState();
}

class _ProductCardState extends State<ProductCard> {
  final sizes = const [70, 80, 90, 120, 140, 160, 180];
  int selectedSize = 90;

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final name = productName(data, widget.productId);
    final price = productPrice(data, selectedSize);
    final warranty = textOf(data['warranty'], 'ثبت نشده');
    final height = textOf(data['height']);
    final type = textOf(data['type']);
    final description = textOf(data['description']);

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      color: Colors.white,
      clipBehavior: Clip.antiAlias,
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ProductGallery(productId: widget.productId),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: const TextStyle(color: fidelBlue, fontSize: 20, fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                if (type.isNotEmpty) _info('نوع تشک', type),
                if (height.isNotEmpty) _info('ارتفاع', height),
                _info('ضمانت', warranty),
                if (description.isNotEmpty) Padding(
                  padding: const EdgeInsets.only(top: 7),
                  child: Text(description, style: const TextStyle(height: 1.8)),
                ),
                const Divider(height: 25),
                const Text('انتخاب سایز', style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                DropdownButtonFormField<int>(
                  value: selectedSize,
                  isExpanded: true,
                  decoration: const InputDecoration(border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8)),
                  items: sizes.map((size) => DropdownMenuItem(value: size, child: Text('${sizeLabel(size)} سانتی‌متر'))).toList(),
                  onChanged: (value) { if (value != null) setState(() => selectedSize = value); },
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(color: const Color(0xFFEAF0F7), borderRadius: BorderRadius.circular(12)),
                  child: Column(children: [
                    const Text('قیمت محصول', style: TextStyle(color: fidelBlue)),
                    const SizedBox(height: 5),
                    Text(priceText(price), style: const TextStyle(color: fidelBlue, fontWeight: FontWeight.bold, fontSize: 19)),
                  ]),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(backgroundColor: fidelBlue, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 14)),
                    onPressed: () => orderWhatsApp(context,
                        'سلام، برای سفارش محصول فیدل راهنمایی می‌خواستم.\nنام محصول: $name\nسایز: ${sizeLabel(selectedSize)}\nلطفاً راهنمایی بفرمایید.'),
                    icon: const Icon(Icons.shopping_cart_outlined),
                    label: const Text('سفارش از طریق واتساپ'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _info(String title, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 7),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('$title: ', style: const TextStyle(fontWeight: FontWeight.bold)),
      Expanded(child: Text(value)),
    ]),
  );
}

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: db.collection('app_settings').doc('main').snapshots(),
      builder: (context, snapshot) {
        final data = snapshot.data?.data() ?? {};
        final title = textOf(data['aboutTitle'], 'درباره شرکت فیدل');
        final description = textOf(data['aboutDescription']);
        final history = textOf(data['aboutHistory']);
        final products = textOf(data['aboutProducts']);
        final images = data['aboutImages'] is List ? List<String>.from(data['aboutImages']) : <String>[];
        return ListView(
          padding: const EdgeInsets.all(14),
          children: [
            Text(title, style: const TextStyle(color: fidelBlue, fontSize: 22, fontWeight: FontWeight.bold)),
            if (description.isNotEmpty) _aboutSection('معرفی فیدل', description),
            if (history.isNotEmpty) _aboutSection('تاریخچه', history),
            if (products.isNotEmpty) _aboutSection('محصولات فیدل', products),
            if (images.isNotEmpty) ...[
              const SizedBox(height: 10),
              const Text('تصاویر فیدل', style: TextStyle(color: fidelBlue, fontSize: 19, fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              ...images.map((url) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Image.network(url, width: double.infinity, fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => imagePlaceholder()),
                ),
              )),
            ],
            const SizedBox(height: 12),
            const Text('افتخارات و دستاوردها', style: TextStyle(color: fidelBlue, fontSize: 19, fontWeight: FontWeight.bold)),
            const HonorsList(),
            const SizedBox(height: 16),
            const Text('ویدئوهای فیدل', style: TextStyle(color: fidelBlue, fontSize: 19, fontWeight: FontWeight.bold)),
            const VideosList(),
          ],
        );
      },
    );
  }

  Widget _aboutSection(String title, String value) => Card(
    color: Colors.white,
    margin: const EdgeInsets.only(top: 12),
    child: Padding(
      padding: const EdgeInsets.all(15),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(color: fidelBlue, fontWeight: FontWeight.bold, fontSize: 17)),
        const SizedBox(height: 8),
        Text(value, style: const TextStyle(height: 1.9)),
      ]),
    ),
  );
}

class HonorsList extends StatelessWidget {
  const HonorsList({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: db.collection('honors').snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) return const Text('دریافت افتخارات ممکن نیست.');
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        if (snapshot.data!.docs.isEmpty) return const Padding(padding: EdgeInsets.only(top: 8), child: Text('موردی ثبت نشده است.'));
        return Column(children: snapshot.data!.docs.map((doc) {
          final data = doc.data();
          final title = textOf(data['title'], 'افتخار فیدل');
          final description = textOf(data['description']);
          final images = data['images'] is List ? data['images'] as List : const [];
          return Card(
            color: Colors.white,
            margin: const EdgeInsets.only(top: 9),
            child: Padding(
              padding: const EdgeInsets.all(13),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(color: fidelBlue, fontWeight: FontWeight.bold)),
                if (description.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 7), child: Text(description)),
                ...images.map((entry) {
                  if (entry is! Map) return const SizedBox.shrink();
                  final encoded = textOf(entry['base64']);
                  final url = textOf(entry['url']);
                  if (encoded.isNotEmpty) {
                    try {
                      return Padding(padding: const EdgeInsets.only(top: 10), child: Image.memory(base64Decode(encoded), fit: BoxFit.contain));
                    } catch (_) { return const SizedBox.shrink(); }
                  }
                  if (url.isNotEmpty) return Padding(padding: const EdgeInsets.only(top: 10), child: Image.network(url, fit: BoxFit.contain, errorBuilder: (_, __, ___) => imagePlaceholder()));
                  return const SizedBox.shrink();
                }),
              ]),
            ),
          );
        }).toList());
      },
    );
  }
}

class VideosList extends StatelessWidget {
  const VideosList({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: db.collection('videos').snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) return const Text('دریافت ویدئوها ممکن نیست.');
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        if (snapshot.data!.docs.isEmpty) return const Padding(padding: EdgeInsets.only(top: 8), child: Text('هنوز ویدئویی ثبت نشده است.'));
        return Column(children: snapshot.data!.docs.map((doc) {
          final data = doc.data();
          final title = textOf(data['title'], 'ویدئوی فیدل');
          final description = textOf(data['description']);
          final url = textOf(data['url']);
          return Card(
            color: Colors.white,
            margin: const EdgeInsets.only(top: 8),
            child: ListTile(
              leading: const CircleAvatar(backgroundColor: fidelBlue, child: Icon(Icons.play_arrow, color: Colors.white)),
              title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: description.isEmpty ? null : Text(description),
              trailing: const Icon(Icons.open_in_new, color: fidelBlue),
              onTap: url.isEmpty ? null : () => openExternal(context, url),
            ),
          );
        }).toList());
      },
    );
  }
}

class BranchesPage extends StatelessWidget {
  const BranchesPage({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: db.collection('branches').where('active', isEqualTo: true).snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) return const Center(child: Text('دریافت اطلاعات شعب ممکن نیست.'));
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        final docs = snapshot.data!.docs;
        if (docs.isEmpty) return const Center(child: Text('شعبه فعالی ثبت نشده است.'));
        return ListView.builder(
          padding: const EdgeInsets.all(12),
          itemCount: docs.length,
          itemBuilder: (context, index) {
            final data = docs[index].data();
            final name = textOf(data['name'], 'شعبه فیدل');
            final address = textOf(data['address']);
            final phones = data['phones'] is List ? List<String>.from(data['phones']) : <String>[];
            final encoded = textOf(data['imageBase64']);
            Widget branchImage = imagePlaceholder(165);
            if (encoded.isNotEmpty) {
              try {
                branchImage = Image.memory(base64Decode(encoded), height: 165, width: double.infinity, fit: BoxFit.cover);
              } catch (_) {}
            }
            return Card(
              color: Colors.white,
              margin: const EdgeInsets.only(bottom: 13),
              clipBehavior: Clip.antiAlias,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                branchImage,
                Padding(
                  padding: const EdgeInsets.all(15),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name, style: const TextStyle(color: fidelBlue, fontSize: 18, fontWeight: FontWeight.bold)),
                    if (address.isNotEmpty) Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Icon(Icons.location_on_outlined, color: fidelBlue),
                        const SizedBox(width: 7),
                        Expanded(child: Text(address, style: const TextStyle(height: 1.8))),
                      ]),
                    ),
                    if (phones.isNotEmpty) ...[
                      const Divider(height: 25),
                      const Text('شماره‌های تماس', style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      ...phones.map((phone) => InkWell(
                        onTap: () async { await launchUrl(Uri(scheme: 'tel', path: phone)); },
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 9),
                          child: Row(children: [
                            const Icon(Icons.phone, color: fidelBlue, size: 19),
                            const SizedBox(width: 8),
                            Text(faDigits(phone), style: const TextStyle(color: fidelBlue, fontWeight: FontWeight.w600)),
                          ]),
                        ),
                      )),
                    ],
                  ]),
                ),
              ]),
            );
          },
        );
      },
    );
  }
}

class ContactPage extends StatelessWidget {
  const ContactPage({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: db.collection('contact_settings').doc('main').snapshots(),
      builder: (context, snapshot) {
        final data = snapshot.data?.data() ?? {};
        final items = <_ContactItem>[
          _ContactItem('واتساپ', Icons.chat, textOf(data['whatsapp'])),
          _ContactItem('روبیکا', Icons.forum_outlined, textOf(data['rubika'])),
          _ContactItem('ایتا', Icons.send_outlined, textOf(data['eitaa'])),
          _ContactItem('بله', Icons.message_outlined, textOf(data['bale'])),
          _ContactItem('تلگرام', Icons.telegram, textOf(data['telegram'])),
          _ContactItem('وب‌سایت', Icons.language, textOf(data['website'])),
          _ContactItem('اینستاگرام', Icons.camera_alt_outlined, textOf(data['instagram'])),
        ];
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const SizedBox(height: 10),
            const Icon(Icons.support_agent, size: 85, color: fidelBlue),
            const SizedBox(height: 14),
            const Text('ارتباط با فیدل', textAlign: TextAlign.center,
                style: TextStyle(fontSize: 23, color: fidelBlue, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            const Text('برای دریافت مشاوره، راهنمایی انتخاب تشک و ثبت سفارش از راه‌های ارتباطی زیر استفاده کنید.',
                textAlign: TextAlign.center, style: TextStyle(height: 1.9)),
            const SizedBox(height: 22),
            if (snapshot.hasError) const Text('دریافت اطلاعات تماس با مشکل مواجه شد.'),
            ...items.map((item) => Card(
              color: Colors.white,
              margin: const EdgeInsets.only(bottom: 9),
              child: ListTile(
                leading: CircleAvatar(backgroundColor: const Color(0xFFEAF0F7), child: Icon(item.icon, color: fidelBlue)),
                title: Text(item.title, style: const TextStyle(fontWeight: FontWeight.bold)),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16, color: fidelBlue),
                onTap: item.value.isEmpty
                    ? () => snack(context, 'اطلاعات این راه ارتباطی هنوز ثبت نشده است.')
                    : () => openExternal(context, item.value),
              ),
            )),
            const SizedBox(height: 15),
            const Text('کیفیت رمز ماندگاریست', textAlign: TextAlign.center,
                style: TextStyle(color: fidelBlue, fontWeight: FontWeight.bold, fontSize: 17)),
          ],
        );
      },
    );
  }
}

class _ContactItem {
  final String title;
  final IconData icon;
  final String value;
  const _ContactItem(this.title, this.icon, this.value);
}
