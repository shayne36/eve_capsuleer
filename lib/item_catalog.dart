import 'dart:convert';
import 'dart:io' show zlib;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart' show rootBundle;

class ItemType {
  ItemType(this.id, this.name, this.category, this.group, this.index)
    : search = name.toLowerCase();
  final int id, index;
  final String name, category, group, search;
}

class ItemDetails {
  ItemDetails(Map<String, dynamic> data)
    : description = data['description'] as String? ?? '',
      requirements = {
        for (final e in (data['skills'] as Map? ?? {}).entries)
          int.parse(e.key): e.value as int,
      },
      traits = {
        for (final e in (data['traits'] as Map? ?? {}).entries)
          e.key as String: (e.value as List).cast<String>(),
      },
      sections = {
        for (final e in data.entries)
          if (!const {'description', 'skills', 'traits'}.contains(e.key) &&
              (e.value as Map).isNotEmpty)
            e.key: (e.value as Map).cast<String, String>(),
      };
  final String description;
  final Map<int, int> requirements;
  final Map<String, List<String>> traits;
  final Map<String, Map<String, String>> sections;
}

class ItemCatalog {
  ItemCatalog._(this.build, this._data, this._offsets, this._pageSize);

  final int build, _pageSize;
  final Uint8List _data;
  final List<int> _offsets;
  final byId = <int, ItemType>{};
  final categories = <String, List<ItemType>>{};

  // Share the parsed catalog between routes while letting Android reclaim it
  // after the last database or item screen closes.
  static WeakReference<ItemCatalog>? _last;
  static Future<ItemCatalog>? _loading;
  static Future<ItemCatalog> load() async {
    final loaded = _last?.target;
    if (loaded != null) return loaded;
    return _loading ??= _read().whenComplete(() {
      _loading = null;
    });
  }

  static Future<ItemCatalog> _read() async {
    final bytes = await rootBundle.load('assets/item_database.bin');
    final catalog = await compute(decode, bytes, debugLabel: 'Read item index');
    _last = WeakReference(catalog);
    return catalog;
  }

  static ItemCatalog decode(ByteData bytes) {
    final start = 4 + bytes.getUint32(0);
    final header = jsonDecode(
      utf8.decode(zlib.decode(Uint8List.sublistView(bytes, 4, start))),
    );
    final catalog = ItemCatalog._(
      header['build'],
      Uint8List.sublistView(bytes, start),
      List<int>.from(header['offsets']),
      header['pageSize'],
    );
    final groups = header['groups'] as Map;
    for (final row in header['items']) {
      final group = groups[row[2].toString()];
      final item = ItemType(
        row[0],
        row[1],
        group[0],
        group[1],
        catalog.byId.length,
      );
      catalog.byId[item.id] = item;
      (catalog.categories[item.category] ??= []).add(item);
    }
    return catalog;
  }

  ItemDetails details(ItemType item) {
    final page = item.index ~/ _pageSize;
    final compressed = Uint8List.sublistView(
      _data,
      _offsets[page],
      _offsets[page + 1],
    );
    final rows = jsonDecode(utf8.decode(zlib.decode(compressed))) as List;
    return ItemDetails(rows[item.index % _pageSize]);
  }

  List<ItemType> search(String text, {String? category, String? group}) {
    final input = text.trim().toLowerCase();
    final source = category == null
        ? byId.values
        : categories[category] ?? const <ItemType>[];
    final words = input.split(RegExp(r'\s+'));
    final id = int.tryParse(input);
    final exact = <ItemType>[], prefix = <ItemType>[], matches = <ItemType>[];
    for (final item in source) {
      if (group != null && item.group != group) continue;
      if (item.id == id || item.search == input) {
        exact.add(item);
      } else if (item.search.startsWith(input)) {
        prefix.add(item);
      } else if (words.every(item.search.contains)) {
        matches.add(item);
      }
    }
    return [...exact, ...prefix, ...matches];
  }
}
