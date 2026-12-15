
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'fidel_api.dart';

const Color _fidelBlue = Color(0xFF12345A);
const Color _fidelGold = Color(0xFFC5A66A);

const int _maxImageBytes = 600 * 1024;

/// نمایش تصاویر محصول
class ProductImageWidget extends StatelessWidget {
  final String productId;

  const ProductImageWidget({
    super.key,
    required this.productId,
  });

  Future<List<Uint8List>> _loadImages() async {
    final api = FidelApi.instance;

    try {
      final documents = await api.getProductImages(productId);

      documents.sort((a, b) {
        final ap = a['isPrimary'] == true ? 0 : 1;
        final bp = b['isPrimary'] == true ? 0 : 1;

        if (ap != bp) return ap.compareTo(bp);

        final ao = a['sortOrder'];
        final bo = b['sortOrder'];

        final av = ao is num ? ao : 0;
        final bv = bo is num ? bo : 0;

        return av.compareTo(bv);
      });

      final images = <Uint8List>[];

      for (final document in documents) {
        final encoded = document['base64']?.toString() ?? '';

        if (encoded.isEmpty) continue;

        try {
          images.add(base64Decode(encoded));
        } catch (_) {}
      }

      if (images.isNotEmpty) return images;
    } catch (_) {}

    // سازگاری با تصاویر قدیمی
    try {
      final oldDocument = await api.getDocument(
        'product_images',
        productId,
      );

      final oldBase64 = oldDocument['base64']?.toString() ?? '';

      if (oldBase64.isNotEmpty) {
        try {
          return [base64Decode(oldBase64)];
        } catch (_) {}
      }
    } catch (_) {}

    return [];
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Uint8List>>(
      future: _loadImages(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return _placeholder(
            const CircularProgressIndicator(strokeWidth: 2),
          );
        }

        final images = snapshot.data ?? [];

        if (images.isEmpty) {
          return _placeholder(
            const Icon(
              Icons.image_outlined,
              color: Colors.grey,
              size: 38,
            ),
          );
        }

        return _SwipeProductImages(images: images);
      },
    );
  }

  Widget _placeholder(Widget child) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        borderRadius: BorderRadius.circular(12),
      ),
      alignment: Alignment.center,
      child: child,
    );
  }
}

class _SwipeProductImages extends StatefulWidget {
  final List<Uint8List> images;

  const _SwipeProductImages({
    required this.images,
  });

  @override
  State<_SwipeProductImages> createState() =>
      _SwipeProductImagesState();
}

class _SwipeProductImagesState extends State<_SwipeProductImages> {
  final PageController _controller = PageController();
  int _index = 0;

  @override
  void didUpdateWidget(covariant _SwipeProductImages oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (_index >= widget.images.length) {
      _index = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Stack(
        fit: StackFit.expand,
        children: [
          PageView.builder(
            controller: _controller,
            itemCount: widget.images.length,
            onPageChanged: (index) {
              setState(() => _index = index);
            },
            itemBuilder: (context, index) {
              return Image.memory(
                widget.images[index],
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) =>
                    const Icon(Icons.broken_image_outlined),
              );
            },
          ),
          if (widget.images.length > 1)
            Positioned(
              bottom: 3,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${_index + 1}/${widget.images.length}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// مدیریت گالری تصاویر محصول
class ProductImageEditorDialog extends StatefulWidget {
  final String productId;
  final String productName;

  const ProductImageEditorDialog({
    super.key,
    required this.productId,
    required this.productName,
  });

  @override
  State<ProductImageEditorDialog> createState() =>
      _ProductImageEditorDialogState();
}

class _ProductImageEditorDialogState
    extends State<ProductImageEditorDialog> {
  final ImagePicker _picker = ImagePicker();

  final FidelApi _api = FidelApi.instance;

  List<Map<String, dynamic>> _images = [];

  bool _loading = true;
  bool _saving = false;
  double _progress = 0;

  @override
  void initState() {
    super.initState();
    _loadImages();
  }

  Future<void> _loadImages() async {
    try {
      final documents = await _api.getProductImages(
        widget.productId,
      );

      final loaded = <Map<String, dynamic>>[];

      for (final document in documents) {
        final encoded = document['base64']?.toString() ?? '';

        if (encoded.isEmpty) continue;

        try {
          loaded.add({
            'id': document['id']?.toString(),
            'key': document['id']?.toString(),
            'bytes': base64Decode(encoded),
            'isPrimary': document['isPrimary'] == true,
            'sortOrder': document['sortOrder'] ?? 0,
          });
        } catch (_) {}
      }

      if (loaded.isNotEmpty) {
        loaded.sort((a, b) {
          final av = a['sortOrder'];
          final bv = b['sortOrder'];

          return (av is num ? av : 0)
              .compareTo(bv is num ? bv : 0);
        });

        if (mounted) {
          setState(() => _images = loaded);
        }
      } else {
        // خواندن عکس قدیمی از سند اصلی
        try {
          final oldDocument = await _api.getDocument(
            'product_images',
            widget.productId,
          );

          final oldBase64 =
              oldDocument['base64']?.toString() ?? '';

          if (oldBase64.isNotEmpty) {
            try {
              final bytes = base64Decode(oldBase64);

              if (mounted) {
                setState(() {
                  _images = [
                    {
                      'id': 'legacy',
                      'key': 'legacy',
                      'bytes': bytes,
                      'isPrimary': true,
                      'sortOrder': 0,
                    },
                  ];
                });
              }
            } catch (_) {}
          }
        } catch (_) {}
      }
    } catch (e) {
      _message('خطا در دریافت تصاویر: $e');
    }

    if (mounted) {
      setState(() => _loading = false);
    }
  }

  Future<void> _pickImages() async {
    try {
      final files = await _picker.pickMultiImage(
        maxWidth: 800,
        maxHeight: 800,
        imageQuality: 50,
      );

      if (files.isEmpty) return;

      int added = 0;

      for (final file in files) {
        final bytes = await file.readAsBytes();

        if (bytes.isEmpty) continue;

        if (bytes.length > _maxImageBytes) {
          _message(
            'حجم یکی از تصاویر بیشتر از ۶۰۰ کیلوبایت است؛ '
            'لطفاً تصویر کم‌حجم‌تری انتخاب کن.',
          );
          continue;
        }

        final key =
            'new_${DateTime.now().microsecondsSinceEpoch}_$added';

        if (!mounted) return;

        setState(() {
          _images.add({
            'id': null,
            'key': key,
            'bytes': bytes,
            'isPrimary': _images.isEmpty,
            'sortOrder': _images.length,
          });
        });

        added++;
      }
    } catch (e) {
      _message('خطا در انتخاب تصاویر: $e');
    }
  }

  void _removeImage(int index) {
    setState(() {
      _images.removeAt(index);

      if (_images.isNotEmpty &&
          !_images.any((image) => image['isPrimary'] == true)) {
        _images[0]['isPrimary'] = true;
      }

      _updateOrders();
    });
  }

  void _setPrimary(int index) {
    setState(() {
      for (int i = 0; i < _images.length; i++) {
        _images[i]['isPrimary'] = i == index;
      }
    });
  }

  void _updateOrders() {
    for (int i = 0; i < _images.length; i++) {
      _images[i]['sortOrder'] = i;
    }
  }

  void _reorder(int oldIndex, int newIndex) {
    setState(() {
      if (newIndex > oldIndex) newIndex--;

      final item = _images.removeAt(oldIndex);
      _images.insert(newIndex, item);

      _updateOrders();
    });
  }

  Future<void> _saveImages() async {
    if (_saving || _loading) return;

    setState(() {
      _saving = true;
      _progress = 0;
    });

    try {
      final existing = await _api.getProductImages(
        widget.productId,
      );

      final retainedIds = <String>{};

      if (_images.isEmpty) {
        for (final document in existing) {
          final id = document['id']?.toString();

          if (id == null || id.isEmpty) continue;

          await _api.deleteProductImage(
            widget.productId,
            id,
          );
        }

        // حذف عکس قدیمی و اطلاعات گالری
        await _api.deleteDocument(
          'product_images',
          widget.productId,
        );
      } else {
        if (!_images.any((image) => image['isPrimary'] == true)) {
          _images[0]['isPrimary'] = true;
        }

        for (int i = 0; i < _images.length; i++) {
          final image = _images[i];
          final bytes = image['bytes'] as Uint8List;

          if (bytes.isEmpty || bytes.length > _maxImageBytes) {
            throw Exception(
              'حجم یکی از تصاویر بیشتر از حد مجاز است.',
            );
          }

          String? id = image['id']?.toString();

          if (id == null || id.isEmpty || id == 'legacy') {
            id = 'img_${DateTime.now().microsecondsSinceEpoch}_$i';
          }

          retainedIds.add(id);

          await _api.putProductImage(
            widget.productId,
            id,
            {
              'base64': base64Encode(bytes),
              'isPrimary': image['isPrimary'] == true,
              'sortOrder': i,
              'productName': widget.productName,
              'updatedAt': FidelApi.serverTimestamp(),
            },
          );

          if (mounted) {
            setState(() {
              _progress = (i + 1) / _images.length;
            });
          }
        }

        // حذف عکس‌هایی که از گالری برداشته شده‌اند
        for (final document in existing) {
          final id = document['id']?.toString();

          if (id != null &&
              id.isNotEmpty &&
              !retainedIds.contains(id)) {
            await _api.deleteProductImage(
              widget.productId,
              id,
            );
          }
        }

        // ثبت اطلاعات گالری و حذف Base64 قدیمی
        await _api.patchDocument(
          'product_images',
          widget.productId,
          {
            'productName': widget.productName,
            'imageCount': _images.length,
            'updatedAt': FidelApi.serverTimestamp(),
            'base64': FidelApi.deleteField(),
          },
        );
      }

      if (!mounted) return;

      Navigator.pop(context);

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('گالری تصاویر ذخیره شد'),
        ),
      );
    } catch (e) {
      _message('خطا در ذخیره تصاویر: $e');

      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  void _message(String text) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text)),
    );
  }

  Widget _imagePreview(Map<String, dynamic> image) {
    final bytes = image['bytes'] as Uint8List;

    return Image.memory(
      bytes,
      fit: BoxFit.contain,
      errorBuilder: (_, __, ___) =>
          const Icon(Icons.broken_image_outlined),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
      ),
      child: SizedBox(
        width: 520,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.photo_library_outlined,
                    color: _fidelBlue,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'گالری تصاویر ${widget.productName}',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color: _fidelBlue,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: _saving
                        ? null
                        : () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const Divider(),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.all(35),
                  child: CircularProgressIndicator(),
                )
              else ...[
                const Text(
                  'برای تغییر ترتیب، تصاویر را جابه‌جا کن. '
                  'با انتخاب ستاره، عکس اصلی مشخص می‌شود.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 14),
                Flexible(
                  child: SizedBox(
                    height: 340,
                    child: _images.isEmpty
                        ? const Center(
                            child: Text('هنوز تصویری ثبت نشده است'),
                          )
                        : ReorderableListView.builder(
                            itemCount: _images.length,
                            onReorder: _reorder,
                            itemBuilder: (context, index) {
                              final image = _images[index];
                              final isPrimary =
                                  image['isPrimary'] == true;

                              return Card(
                                key: ValueKey(image['key']),
                                margin: const EdgeInsets.only(
                                  bottom: 9,
                                ),
                                child: ListTile(
                                  leading: SizedBox(
                                    width: 65,
                                    height: 65,
                                    child: ClipRRect(
                                      borderRadius:
                                          BorderRadius.circular(8),
                                      child: _imagePreview(image),
                                    ),
                                  ),
                                  title: Text(
                                    isPrimary
                                        ? 'عکس اصلی'
                                        : 'تصویر ${index + 1}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: isPrimary
                                          ? _fidelGold
                                          : _fidelBlue,
                                    ),
                                  ),
                                  subtitle: const Text(
                                    'برای جابه‌جایی نگه دار',
                                    style: TextStyle(fontSize: 10),
                                  ),
                                  trailing: Wrap(
                                    spacing: 0,
                                    children: [
                                      IconButton(
                                        tooltip: 'انتخاب عکس اصلی',
                                        onPressed: _saving
                                            ? null
                                            : () => _setPrimary(index),
                                        icon: Icon(
                                          isPrimary
                                              ? Icons.star
                                              : Icons.star_border,
                                          color: _fidelGold,
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'حذف تصویر',
                                        onPressed: _saving
                                            ? null
                                            : () => _removeImage(index),
                                        icon: const Icon(
                                          Icons.delete_outline,
                                          color: Colors.red,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _saving ? null : _pickImages,
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: const Text('افزودن تصاویر جدید'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _fidelBlue,
                    side: const BorderSide(color: _fidelBlue),
                    minimumSize: const Size(double.infinity, 46),
                  ),
                ),
                if (_saving) ...[
                  const SizedBox(height: 14),
                  LinearProgressIndicator(value: _progress),
                  const SizedBox(height: 6),
                  const Text(
                    'در حال ذخیره تصاویر...',
                    style: TextStyle(fontSize: 12),
                  ),
                ],
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _saving
                            ? null
                            : () => Navigator.pop(context),
                        child: const Text('انصراف'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: _saving || _loading
                            ? null
                            : _saveImages,
                        icon: const Icon(Icons.save_outlined),
                        label: const Text('ذخیره گالری'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _fidelBlue,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 46),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
