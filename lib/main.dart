import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' as intl;
import 'package:url_launcher/url_launcher.dart';

// Read-only connection to the Fidel public API.
class FidelPublicFirestore {
  static const String _host = 'fidel-api-nph9.onrender.com';
  static final HttpClient _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 20);

  FidelCollectionReference collection(String name) =>
      FidelCollectionReference(['public', 'data', name]);

  static Uri _makeUri(List<String> path, [Map<String, String>? query]) {
    return Uri(
      scheme: 'https',
      host: _host,
      pathSegments: path,
      queryParameters: query,
    );
  }

  static Future<dynamic> _request(
    List<String> path, {
    Map<String, String>? query,
    bool allowNotFound = false,
  }) async {
    final request = await _client
        .getUrl(_makeUri(path, query))
        .timeout(const Duration(seconds: 25));
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');

    final response =
        await request.close().timeout(const Duration(seconds: 25));
    final body = await response.transform(utf8.decoder).join();

    if (allowNotFound && response.statusCode == 404) return null;

    if (response.statusCode < 200 || response.statusCode >= 300) {
      var message = 'خطای سرور (${response.statusCode})';
      try {
        final decoded = jsonDecode(body);
        if (decoded is Map && decoded['error'] != null) {
          message = decoded['error'].toString();
        }
      } catch (_) {}
      throw HttpException(message);
    }

    if (body.trim().isEmpty) return <String, dynamic>{};
    return jsonDecode(body);
  }

  static Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    return <String, dynamic>{};
  }

  static Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
      _readCollection(List<String> path, [Map<String, String>? query]) async {
    final result = await _request(path, query: query);
    final raw = result is Map ? result['documents'] : null;
    if (raw is! List) {
      return <QueryDocumentSnapshot<Map<String, dynamic>>>[];
    }

    return raw.map((item) {
      final data = _asMap(item);
      final id = (data.remove('id') ?? '').toString();
      return QueryDocumentSnapshot<Map<String, dynamic>>(
        id,
        Map<String, dynamic>.from(data),
      );
    }).toList();
  }

  static Future<DocumentSnapshot<Map<String, dynamic>>> _readDocument(
      List<String> path) async {
    final result = await _request(path, allowNotFound: true);
    if (result == null) {
      return DocumentSnapshot<Map<String, dynamic>>(path.last, null);
    }
    final data = _asMap(result);
    final id = (data.remove('id') ?? path.last).toString();
    return DocumentSnapshot<Map<String, dynamic>>(
      id,
      Map<String, dynamic>.from(data),
    );
  }

  static Stream<T> _watch<T>(Future<T> Function() load) async* {
    while (true) {
      try {
        yield await load();
      } catch (_) {
        // Retry on the next polling cycle if the server is temporarily unavailable.
      }
      await Future<void>.delayed(const Duration(seconds: 8));
    }
  }
}

class DocumentSnapshot<T> {
  final String id;
  final T? _value;
  const DocumentSnapshot(this.id, this._value);
  T? data() => _value;
}

class QueryDocumentSnapshot<T> extends DocumentSnapshot<T> {
  const QueryDocumentSnapshot(String id, T value) : super(id, value);
  @override
  T data() => super.data() as T;
}

class QuerySnapshot<T> {
  final List<QueryDocumentSnapshot<T>> docs;
  const QuerySnapshot(this.docs);
}

class FidelCollectionReference {
  final List<String> _path;
  final Map<String, String> _query;

  const FidelCollectionReference(
    this._path, {
    Map<String, String> query = const <String, String>{},
  }) : _query = query;

  FidelDocumentReference doc(String id) =>
      FidelDocumentReference([..._path, id]);

  FidelCollectionReference collection(String name) =>
      FidelCollectionReference([..._path, name]);

  FidelCollectionReference where(String field, {required dynamic isEqualTo}) {
    final next = <String, String>{..._query};
    if (field == 'active' && isEqualTo == true) next['active'] = 'true';
    return FidelCollectionReference(_path, query: next);
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> snapshots() {
    return FidelPublicFirestore._watch(() async {
      final docs = await FidelPublicFirestore._readCollection(
        _path,
        _query.isEmpty ? null : _query,
      );
      return QuerySnapshot<Map<String, dynamic>>(docs);
    });
  }
}

class FidelDocumentReference {
  final List<String> _path;
  const FidelDocumentReference(this._path);

  FidelCollectionReference collection(String name) =>
      FidelCollectionReference([..._path, name]);

  Future<DocumentSnapshot<Map<String, dynamic>>> get() =>
      FidelPublicFirestore._readDocument(_path);

  Stream<DocumentSnapshot<Map<String, dynamic>>> snapshots() {
    return FidelPublicFirestore._watch(
      () => FidelPublicFirestore._readDocument(_path),
    );
  }
}

const Color fidelBlue = Color(0xFF12345A);
const Color fidelGold = Color(0xFFC5A66A);
final FidelPublicFirestore db = FidelPublicFirestore();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const FidelCustomerApp());
}

class FidelCustomerApp extends StatelessWidget {
  const FidelCustomerApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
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

String textOf(dynamic value, [String fallback = '']) {
  if (value == null) return fallback;
  final s = value.toString().trim();
  return s.isEmpty ? fallback : s;
}

String faDigits(String value) {
  const en = '0123456789', fa = '۰۱۲۳۴۵۶۷۸۹';
  for (var i = 0; i < 10; i++) {
    value = value.replaceAll(en[i], fa[i]);
  }
  return value;
}

String enDigits(String value) {
  const fa = '۰۱۲۳۴۵۶۷۸۹', ar = '٠١٢٣٤٥٦٧٨٩';
  for (var i = 0; i < 10; i++) {
    value = value.replaceAll(fa[i], '$i').replaceAll(ar[i], '$i');
  }
  return value;
}

String priceText(dynamic value) {
  if (value == null) return 'قیمت ثبت نشده';
  final raw = enDigits(value.toString())
      .replaceAll(',', '').replaceAll('٬', '').replaceAll('تومان', '').trim();
  final n = num.tryParse(raw);
  if (n == null) return 'قیمت ثبت نشده';
  return '${faDigits(intl.NumberFormat('#,###', 'en_US').format(n))} تومان';
}

String productName(Map<String, dynamic> d, String id) =>
    textOf(d['name'] ?? d['نام'] ?? d['نام_محصول'],
        id.replaceAll('_plus', '').replaceAll('_economy', ''));

String productCategory(Map<String, dynamic> d, String id) {
  final v = textOf(d['category'] ?? d['دسته‌بندی']).toLowerCase();
  return v.contains('plus') || v.contains('پلاس') || id.toLowerCase().endsWith('_plus')
      ? 'plus' : 'economy';
}

String sizeLabel(int size) {
  if (size == 70) return '۷۰ × ۱۳۰';
  if (size == 80) return '۸۰ × ۱۸۰';
  return '${faDigits('$size')} × ۲۰۰';
}

dynamic productPrice(Map<String, dynamic> d, int size) {
  final p = d['price'] ?? d['prices'] ?? d['قیمت'];
  if (p is Map) {
    final found = p['$size'] ?? p['${size}cm'] ?? p['${size}x200'] ?? p['${size}×200'];
    if (found != null) return found;
  }
  return d['price_$size'] ?? d['price$size'] ?? d['${size}_price'] ??
      (p is num || p is String ? p : null);
}

void snack(BuildContext c, String m) =>
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));

String contactUrl(String platform, String raw) {
  var value = raw.trim();
  if (value.isEmpty) return '';
  if (value.startsWith('http://') ||
      value.startsWith('https://') ||
      value.contains('://')) {
    return value;
  }

  value = value.replaceFirst(RegExp(r'^@'), '').trim();

  if (RegExp(
    r'^(www\.)?(wa\.me|t\.me|telegram\.me|eitaa\.com|rubika\.ir|ble\.ir|instagram\.com|trustseal\.enamad\.ir)(/|$)',
    caseSensitive: false,
  ).hasMatch(value)) {
    return 'https://$value';
  }

  if (platform == 'whatsapp') {
    final digits = normalizePhone(value);
    if (digits.isNotEmpty) return 'https://wa.me/$digits';
  }
  if (platform == 'telegram') {
    return 'https://t.me/$value';
  }
  if (platform == 'eitaa') {
    return 'https://eitaa.com/$value';
  }
  if (platform == 'rubika') {
    return 'https://rubika.ir/$value';
  }
  if (platform == 'bale') {
    return 'https://ble.ir/$value';
  }
  if (platform == 'instagram') {
    return 'https://www.instagram.com/$value';
  }

  return 'https://$value';
}

Future<void> openExternal(BuildContext context, String raw,
    {String platform = 'website'}) async {
  final value = contactUrl(platform, raw);
  if (value.isEmpty) {
    snack(context, 'لینک ثبت نشده است.');
    return;
  }

  final uri = Uri.tryParse(value);
  if (uri == null || !uri.hasScheme) {
    snack(context, 'لینک معتبر نیست.');
    return;
  }

  try {
    var opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened) {
      opened = await launchUrl(uri, mode: LaunchMode.platformDefault);
    }
    if (!opened && context.mounted) {
      snack(context, 'باز کردن لینک ممکن نشد. آدرس ثبت‌شده را بررسی کنید.');
    }
  } catch (_) {
    if (context.mounted) snack(context, 'باز کردن لینک ممکن نشد.');
  }
}

Future<void> openEnamad(BuildContext context) async {
  const verificationUrl =
      'https://trustseal.enamad.ir/?id=390410&Code=WhfHvQ0YvxaEU7loknm6TxXMLPeNI0wM';
  final uri = Uri.parse(verificationUrl);
  try {
    var opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened) {
      opened = await launchUrl(uri, mode: LaunchMode.platformDefault);
    }
    if (!opened && context.mounted) {
      snack(context, 'صفحه استعلام اینماد باز نشد. اتصال اینترنت را بررسی کنید.');
    }
  } catch (_) {
    if (context.mounted) snack(context, 'باز کردن صفحه اینماد ممکن نشد.');
  }
}

String normalizePhone(String value) {
  var n = value.replaceAll(RegExp(r'[^0-9]'), '');
  if (n.startsWith('00')) n = n.substring(2);
  else if (n.startsWith('0')) n = '98${n.substring(1)}';
  return n;
}

Future<void> orderWhatsApp(BuildContext context, String message) async {
  try {
    var number = '';
    final c = await db.collection('contact_settings').doc('main').get();
    number = textOf(c.data()?['whatsapp']);
    if (number.isEmpty) {
      final old = await db.collection('app_settings').doc('contact').get();
      number = textOf(old.data()?['whatsappNumber']);
    }
    number = normalizePhone(number);
    if (number.isEmpty) {
      if (context.mounted) snack(context, 'شماره واتساپ شرکت ثبت نشده است.');
      return;
    }
    final ok = await launchUrl(Uri.https('wa.me', '/$number', {'text': message}),
        mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) snack(context, 'باز کردن واتساپ ممکن نشد.');
  } catch (_) {
    if (context.mounted) snack(context, 'ارتباط با سرور برقرار نشد.');
  }
}

Widget imagePlaceholder([double h = 170]) => Container(
      height: h, width: double.infinity, color: const Color(0xFFF0F2F5),
      alignment: Alignment.center,
      child: const Icon(Icons.bed_outlined, size: 60, color: fidelBlue));

class CustomerMainPage extends StatefulWidget {
  const CustomerMainPage({super.key});
  @override
  State<CustomerMainPage> createState() => _CustomerMainPageState();
}

class _CustomerMainPageState extends State<CustomerMainPage> {
  int selected = 0;
  final pages = const [
    HomePage(), ProductsPage(), VideosPage(), HonorsPage(), BranchesPage(), ContactPage()
  ];
  final titles = const [
    'معرفی شرکت فیدل', 'محصولات', 'ویدئوهای فیدل',
    'مجوزها و افتخارات', 'شعب و نمایندگی‌ها', 'ارتباط با فیدل'
  ];
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(titles[selected],
            style: const TextStyle(fontWeight: FontWeight.bold))),
        body: IndexedStack(index: selected, children: pages),
        bottomNavigationBar: NavigationBar(
          selectedIndex: selected,
          onDestinationSelected: (v) => setState(() => selected = v),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'خانه'),
            NavigationDestination(icon: Icon(Icons.bed_outlined), selectedIcon: Icon(Icons.bed), label: 'محصولات'),
            NavigationDestination(icon: Icon(Icons.play_circle_outline), selectedIcon: Icon(Icons.play_circle), label: 'ویدئوها'),
            NavigationDestination(icon: Icon(Icons.verified_outlined), selectedIcon: Icon(Icons.verified), label: 'مجوزها'),
            NavigationDestination(icon: Icon(Icons.store_outlined), selectedIcon: Icon(Icons.store), label: 'شعب'),
            NavigationDestination(icon: Icon(Icons.support_agent_outlined), selectedIcon: Icon(Icons.support_agent), label: 'ارتباط'),
          ],
        ),
      );
}

class HomePage extends StatelessWidget {
  const HomePage({super.key});
  @override
  Widget build(BuildContext context) =>
      StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: db.collection('app_settings').doc('main').snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'دریافت معرفی شرکت و شعار ممکن نیست. دسترسی خواندن app_settings/main در قوانین فایربیس باید برای کاربران اپ مشتری فعال باشد.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final d = snapshot.data?.data() ?? {};
          final slogan = textOf(d['slogan'], 'کیفیت رمز ماندگاریست');
          final title = textOf(d['aboutTitle'], 'درباره شرکت فیدل');
          final description = textOf(d['aboutDescription']);
          final history = textOf(d['aboutHistory']);
          final products = textOf(d['aboutProducts']);
          final intro = textOf(d['homeDescription'] ?? d['intro']);
          final logo = textOf(d['logoUrl']);
          final images = d['aboutImages'] is List ? List<String>.from(d['aboutImages']) : <String>[];
          return ListView(padding: const EdgeInsets.all(14), children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(color: fidelBlue, borderRadius: BorderRadius.circular(20)),
              child: Column(children: [
                if (logo.isNotEmpty)
                  Image.network(logo, height: 75,
                      errorBuilder: (_, __, ___) => Image.asset('assets/logo.png', height: 75))
                else
                  Image.asset('assets/logo.png', height: 75,
                      errorBuilder: (_, __, ___) => const Icon(Icons.bed, size: 60, color: Colors.white)),
                const SizedBox(height: 12),
                Text(slogan, textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
                if (intro.isNotEmpty) ...[
                  const SizedBox(height: 9),
                  Text(intro, textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white70, height: 1.8))
                ]
              ]),
            ),
            const SizedBox(height: 18),
            Text(title, style: const TextStyle(color: fidelBlue, fontSize: 22, fontWeight: FontWeight.bold)),
            if (description.isNotEmpty) _aboutCard('معرفی فیدل', description),
            if (history.isNotEmpty) _aboutCard('تاریخچه', history),
            if (products.isNotEmpty) _aboutCard('محصولات فیدل', products),
            if (images.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text('تصاویر فیدل', style: TextStyle(color: fidelBlue, fontSize: 19, fontWeight: FontWeight.bold)),
              ...images.map((u) => Padding(
                padding: const EdgeInsets.only(top: 10),
                child: ClipRRect(borderRadius: BorderRadius.circular(14),
                    child: Image.network(u, fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => imagePlaceholder())),
              ))
            ],
            if (description.isEmpty && history.isEmpty && products.isEmpty && images.isEmpty && intro.isEmpty)
              const Padding(padding: EdgeInsets.all(18),
                  child: Text('اطلاعات معرفی شرکت هنوز در پنل مدیریت ثبت نشده است.'))
          ]);
        },
      );
}

Widget _aboutCard(String title, String value) => Card(
      color: Colors.white, margin: const EdgeInsets.only(top: 10),
      child: Padding(padding: const EdgeInsets.all(15),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(color: fidelBlue, fontWeight: FontWeight.bold, fontSize: 17)),
          const SizedBox(height: 8), Text(value, style: const TextStyle(height: 1.9))
        ])));

class ProductsPage extends StatefulWidget {
  const ProductsPage({super.key});
  @override
  State<ProductsPage> createState() => _ProductsPageState();
}
class _ProductsPageState extends State<ProductsPage> {
  String category = 'economy';
  @override
  Widget build(BuildContext context) => Column(children: [
    Padding(padding: const EdgeInsets.all(12),
      child: SegmentedButton<String>(
        segments: const [
          ButtonSegment(value: 'economy', label: Text('اکونومی'), icon: Icon(Icons.bed_outlined)),
          ButtonSegment(value: 'plus', label: Text('پلاس'), icon: Icon(Icons.star_outline))
        ],
        selected: {category}, onSelectionChanged: (v) => setState(() => category = v.first))),
    Expanded(child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: db.collection('products').snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) return const Center(child: Text('دریافت محصولات با خطا مواجه شد.'));
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        final docs = snapshot.data!.docs.where((x) => productCategory(x.data(), x.id) == category).toList();
        docs.sort((a,b) {
          final x=a.data()['sortOrder'], y=b.data()['sortOrder'];
          if (x is num && y is num) return x.compareTo(y);
          if (x is num) return -1; if (y is num) return 1;
          return productName(a.data(),a.id).compareTo(productName(b.data(),b.id));
        });
        if (docs.isEmpty) return const Center(child: Text('در این گروه محصولی ثبت نشده است.'));
        return ListView.builder(padding: const EdgeInsets.all(12), itemCount: docs.length,
          itemBuilder: (_,i) => ProductCard(productId: docs[i].id, data: docs[i].data()));
      }))
  ]);
}

class ProductCard extends StatefulWidget {
  final String productId;
  final Map<String,dynamic> data;
  const ProductCard({super.key, required this.productId, required this.data});
  @override
  State<ProductCard> createState() => _ProductCardState();
}
class _ProductCardState extends State<ProductCard> {
  final sizes = const [70,80,90,120,140,160,180];
  int selectedSize = 90;
  @override
  Widget build(BuildContext context) {
    final d=widget.data, name=productName(d,widget.productId);
    final price=productPrice(d,selectedSize);
    final warranty=textOf(d['warranty'] ?? d['گارانتی'],'ثبت نشده');
    final height=textOf(d['height']), type=textOf(d['type']), description=textOf(d['description']);
    return Card(color: Colors.white, margin: const EdgeInsets.only(bottom:14),
      clipBehavior: Clip.antiAlias, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ProductGallery(productId: widget.productId),
        Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(name, style: const TextStyle(color:fidelBlue,fontSize:20,fontWeight:FontWeight.bold)),
          if (type.isNotEmpty) _info('نوع تشک',type),
          if (height.isNotEmpty) _info('ارتفاع',height),
          _info('ضمانت',warranty),
          if (description.isNotEmpty) Padding(padding: const EdgeInsets.only(top:7), child: Text(description)),
          const Divider(height:25),
          const Text('انتخاب سایز',style:TextStyle(fontWeight:FontWeight.bold)),
          const SizedBox(height:8),
          DropdownButtonFormField<int>(
            value:selectedSize, isExpanded:true,
            decoration: const InputDecoration(border:OutlineInputBorder()),
            items:sizes.map((s)=>DropdownMenuItem(value:s,child:Text('${sizeLabel(s)} سانتی‌متر'))).toList(),
            onChanged:(v){if(v!=null)setState(()=>selectedSize=v);}),
          const SizedBox(height:12),
          Container(width:double.infinity,padding:const EdgeInsets.all(13),
            decoration:BoxDecoration(color:const Color(0xFFEAF0F7),borderRadius:BorderRadius.circular(12)),
            child:Column(children:[
              const Text('قیمت محصول',style:TextStyle(color:fidelBlue)),
              Text(priceText(price),style:const TextStyle(color:fidelBlue,fontWeight:FontWeight.bold,fontSize:19))
            ])),
          const SizedBox(height:12),
          SizedBox(width:double.infinity,child:ElevatedButton.icon(
            style:ElevatedButton.styleFrom(backgroundColor:fidelBlue,foregroundColor:Colors.white),
            onPressed:()=>orderWhatsApp(context,'سلام، برای سفارش محصول فیدل راهنمایی می‌خواستم.\nنام محصول: $name\nسایز: ${sizeLabel(selectedSize)}\nلطفاً راهنمایی بفرمایید.'),
            icon:const Icon(Icons.shopping_cart_outlined),label:const Text('سفارش از طریق واتساپ')))
        ]))
      ]));
  }
  Widget _info(String a,String b)=>Padding(padding:const EdgeInsets.only(top:7),
    child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('$a: ',style:const TextStyle(fontWeight:FontWeight.bold)),Expanded(child:Text(b))]));
}

class ProductGallery extends StatelessWidget {
  final String productId;
  const ProductGallery({super.key,required this.productId});
  @override
  Widget build(BuildContext context) => SizedBox(height:200,
    child:StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
      stream:db.collection('product_images').doc(productId).collection('images').snapshots(),
      builder:(context,snapshot){
        if(snapshot.hasData && snapshot.data!.docs.isNotEmpty){
          final docs=[...snapshot.data!.docs];
          docs.sort((a,b){
            final ap=a.data()['isPrimary']==true?0:1, bp=b.data()['isPrimary']==true?0:1;
            if(ap!=bp)return ap.compareTo(bp);
            final x=a.data()['sortOrder'],y=b.data()['sortOrder'];
            return ((x is num)?x:0).compareTo((y is num)?y:0);
          });
          final images=<Uint8List>[];
          for(final doc in docs){
            final s=textOf(doc.data()['base64']);
            if(s.isNotEmpty){try{images.add(base64Decode(s));}catch(_){}}
          }
          if(images.isNotEmpty)return _GalleryPager(images:images);
        }
        return StreamBuilder<DocumentSnapshot<Map<String,dynamic>>>(
          stream:db.collection('product_images').doc(productId).snapshots(),
          builder:(context,old){
            final s=textOf(old.data?.data()?['base64']);
            if(s.isNotEmpty){try{return Image.memory(base64Decode(s),width:double.infinity,fit:BoxFit.contain);}catch(_){}}
            return imagePlaceholder();
          });
      }));
}
class _GalleryPager extends StatefulWidget {
  final List<Uint8List> images;
  const _GalleryPager({required this.images});
  @override
  State<_GalleryPager> createState()=>_GalleryPagerState();
}
class _GalleryPagerState extends State<_GalleryPager>{
  int index=0;
  @override
  Widget build(BuildContext context)=>Stack(children:[
    PageView.builder(itemCount:widget.images.length,onPageChanged:(v)=>setState(()=>index=v),
      itemBuilder:(_,i)=>Image.memory(widget.images[i],width:double.infinity,fit:BoxFit.contain)),
    if(widget.images.length>1) Positioned(bottom:8,left:0,right:0,
      child:Center(child:Container(padding:const EdgeInsets.symmetric(horizontal:11,vertical:4),
        decoration:BoxDecoration(color:Colors.black54,borderRadius:BorderRadius.circular(20)),
        child:Text('${faDigits('${index+1}')} / ${faDigits('${widget.images.length}')}',style:const TextStyle(color:Colors.white)))))
  ]);
}

class VideosPage extends StatelessWidget {
  const VideosPage({super.key});
  @override
  Widget build(BuildContext context)=>StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
    stream:db.collection('videos').snapshots(),
    builder:(context,snapshot){
      if(snapshot.hasError)return const Center(child:Text('دریافت ویدئوها ممکن نیست.'));
      if(!snapshot.hasData)return const Center(child:CircularProgressIndicator());
      if(snapshot.data!.docs.isEmpty)return const Center(child:Text('هنوز ویدئویی ثبت نشده است.'));
      return ListView(padding:const EdgeInsets.all(12),children:snapshot.data!.docs.map((doc){
        final d=doc.data(),url=textOf(d['url']);
        return Card(color:Colors.white,child:ListTile(
          leading:const CircleAvatar(backgroundColor:fidelBlue,child:Icon(Icons.play_arrow,color:Colors.white)),
          title:Text(textOf(d['title'],'ویدئوی فیدل'),style:const TextStyle(fontWeight:FontWeight.bold)),
          subtitle:textOf(d['description']).isEmpty?null:Text(textOf(d['description'])),
          trailing:const Icon(Icons.open_in_new,color:fidelBlue),
          onTap:url.isEmpty?null:()=>openExternal(context,url)));
      }).toList());
    });
}

class HonorsPage extends StatelessWidget {
  const HonorsPage({super.key});
  @override
  Widget build(BuildContext context)=>StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
    stream:db.collection('honors').snapshots(),
    builder:(context,snapshot){
      if(snapshot.hasError)return const Center(child:Text('دریافت مجوزها و افتخارات ممکن نیست.'));
      if(!snapshot.hasData)return const Center(child:CircularProgressIndicator());
      if(snapshot.data!.docs.isEmpty)return const Center(child:Text('هنوز مجوز یا افتخاری ثبت نشده است.'));
      return ListView(padding:const EdgeInsets.all(12),children:snapshot.data!.docs.map((doc){
        final d=doc.data(), entries=d['images'] is List?d['images'] as List:[];
        return Card(color:Colors.white,margin:const EdgeInsets.only(bottom:12),
          child:Padding(padding:const EdgeInsets.all(13),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(textOf(d['title'],'مجوز یا افتخار فیدل'),style:const TextStyle(color:fidelBlue,fontWeight:FontWeight.bold,fontSize:17)),
            if(textOf(d['description']).isNotEmpty)Padding(padding:const EdgeInsets.only(top:7),child:Text(textOf(d['description']))),
            ...entries.map((e){
              if(e is! Map)return const SizedBox.shrink();
              final b=textOf(e['base64']),u=textOf(e['url']);
              if(b.isNotEmpty){try{return Padding(padding:const EdgeInsets.only(top:10),child:Image.memory(base64Decode(b),fit:BoxFit.contain));}catch(_){}}
              if(u.isNotEmpty)return Padding(padding:const EdgeInsets.only(top:10),child:Image.network(u,fit:BoxFit.contain,errorBuilder:(_,__,___)=>imagePlaceholder()));
              return const SizedBox.shrink();
            })
          ])));
      }).toList());
    });
}

class BranchesPage extends StatelessWidget {
  const BranchesPage({super.key});
  @override
  Widget build(BuildContext context)=>StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
    stream:db.collection('branches').where('active',isEqualTo:true).snapshots(),
    builder:(context,snapshot){
      if(snapshot.hasError)return const Center(child:Text('دریافت اطلاعات شعب ممکن نیست.'));
      if(!snapshot.hasData)return const Center(child:CircularProgressIndicator());
      final docs=snapshot.data!.docs;
      if(docs.isEmpty)return const Center(child:Text('شعبه فعالی ثبت نشده است.'));
      return ListView.builder(padding:const EdgeInsets.all(12),itemCount:docs.length,itemBuilder:(context,i){
        final d=docs[i].data(),phones=d['phones'] is List?List<String>.from(d['phones']):<String>[];
        final encoded=textOf(d['imageBase64']);
        Widget photo=imagePlaceholder(165);
        if(encoded.isNotEmpty){try{photo=Image.memory(base64Decode(encoded),height:165,width:double.infinity,fit:BoxFit.cover);}catch(_){}}
        return Card(color:Colors.white,clipBehavior:Clip.antiAlias,margin:const EdgeInsets.only(bottom:13),
          child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            photo,Padding(padding:const EdgeInsets.all(15),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(textOf(d['name'],'شعبه فیدل'),style:const TextStyle(color:fidelBlue,fontSize:18,fontWeight:FontWeight.bold)),
              if(textOf(d['address']).isNotEmpty)Padding(padding:const EdgeInsets.only(top:10),child:Text(textOf(d['address']))),
              ...phones.map((p)=>TextButton.icon(
                onPressed:()=>launchUrl(Uri(scheme:'tel',path:p)),
                icon:const Icon(Icons.phone),label:Text(faDigits(p))))
            ]))
          ]));
      });
    });
}

class ContactPage extends StatelessWidget {
  const ContactPage({super.key});
  @override
  Widget build(BuildContext context)=>StreamBuilder<DocumentSnapshot<Map<String,dynamic>>>(
    stream:db.collection('contact_settings').doc('main').snapshots(),
    builder:(context,snapshot){
      final d=snapshot.data?.data()??{};
      if (snapshot.hasError) {
        return const Center(child: Text('دریافت اطلاعات ارتباطی ممکن نیست.'));
      }
      if (!snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final items=<_ContactItem>[
        _ContactItem('واتساپ',Icons.chat,'whatsapp',textOf(d['whatsapp'])),
        _ContactItem('روبیکا',Icons.forum_outlined,'rubika',textOf(d['rubika'])),
        _ContactItem('ایتا',Icons.send_outlined,'eitaa',textOf(d['eitaa'])),
        _ContactItem('بله',Icons.message_outlined,'bale',textOf(d['bale'])),
        _ContactItem('تلگرام',Icons.send_outlined,'telegram',textOf(d['telegram'])),
        _ContactItem('وب‌سایت',Icons.language,'website',textOf(d['website'])),
        _ContactItem('اینستاگرام',Icons.camera_alt_outlined,'instagram',textOf(d['instagram']))
      ];
      return ListView(padding:const EdgeInsets.all(20),children:[
        const SizedBox(height:10),const Icon(Icons.support_agent,size:85,color:fidelBlue),
        const SizedBox(height:14),const Text('ارتباط با فیدل',textAlign:TextAlign.center,
          style:TextStyle(fontSize:23,color:fidelBlue,fontWeight:FontWeight.bold)),
        const SizedBox(height:10),const Text('برای دریافت مشاوره، راهنمایی انتخاب تشک و ثبت سفارش از راه‌های ارتباطی زیر استفاده کنید.',
          textAlign:TextAlign.center,style:TextStyle(height:1.9)),
        const SizedBox(height:22),
        ...items.map((item)=>Card(color:Colors.white,margin:const EdgeInsets.only(bottom:9),
          child:ListTile(
            leading:CircleAvatar(backgroundColor:const Color(0xFFEAF0F7),child:Icon(item.icon,color:fidelBlue)),
            title:Text(item.title,style:const TextStyle(fontWeight:FontWeight.bold)),
            trailing:const Icon(Icons.arrow_forward_ios,size:16,color:fidelBlue),
            onTap:item.value.isEmpty?()=>snack(context,'اطلاعات این راه ارتباطی ثبت نشده است.'):()=>openExternal(context,item.value,platform:item.platform)))),
        const SizedBox(height:20),
        InkWell(
          onTap: () => openEnamad(context),
          borderRadius: BorderRadius.circular(12),
          child: Card(
            color: Colors.white,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Image.network(
                    'https://trustseal.enamad.ir/logo.aspx?id=390410&Code=WhfHvQ0YvxaEU7loknm6TxXMLPeNI0wM',
                    height: 110,
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stackTrace) => const Icon(
                      Icons.verified_user_outlined,
                      size: 72,
                      color: fidelBlue,
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'برای مشاهده و استعلام اعتبار نماد فیدل لمس کنید.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: fidelBlue,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height:14),
        StreamBuilder<DocumentSnapshot<Map<String,dynamic>>>(
          stream:db.collection('app_settings').doc('main').snapshots(),
          builder:(context,s)=>Text(textOf(s.data?.data()?['slogan'],'کیفیت رمز ماندگاریست'),
            textAlign:TextAlign.center,style:const TextStyle(color:fidelBlue,fontWeight:FontWeight.bold,fontSize:17)))
      ]);
    });
}
class _ContactItem {
  final String title;
  final IconData icon;
  final String platform;
  final String value;
  const _ContactItem(this.title, this.icon, this.platform, this.value);
}
