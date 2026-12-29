import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/files/file_place.dart';

/// The folder that is open in one of the two file panes.
class FolderView extends ChangeNotifier {
  FolderView(this.place, this.path);

  final FilePlace place;
  final ScrollController scroll = ScrollController();
  String path;
  List<FileItem> items = const [];
  Set<String> picked = {};

  /// The folder that was clicked. Folders cannot be sent, so it is not one of
  /// the [picked] files.
  String? pickedFolder;
  bool loading = false;
  String? error;

  int _load = 0;
  Timer? _reload;
  bool _disposed = false;

  bool get atRoot => place.isRoot(path);

  List<FileItem> get files => [
    for (final item in items)
      if (!item.isDir) item,
  ];

  List<FileItem> get pickedFiles => [
    for (final item in items)
      if (picked.contains(item.name)) item,
  ];

  String pathOf(FileItem item) => place.join(path, item.name);

  Future<void> list() async {
    final load = ++_load;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final found = await place.list(path);
      if (_disposed || load != _load) return;
      items = found..sort(compareFiles);
      final names = {for (final item in items) item.name};
      picked = picked.intersection(names);
      if (!names.contains(pickedFolder)) pickedFolder = null;
    } catch (e) {
      if (_disposed || load != _load) return;
      error = 'Could not open this folder: ${fileErrorText(e)}';
    }
    loading = false;
    notifyListeners();
  }

  /// Reads the folder again soon; many calls in a row count as one.
  void reload() {
    if (_disposed) return;
    _reload ??= Timer(const Duration(milliseconds: 300), () {
      _reload = null;
      list();
    });
  }

  void go(String to) {
    path = to;
    items = const [];
    picked = {};
    pickedFolder = null;
    if (scroll.hasClients) scroll.jumpTo(0);
    list();
  }

  void open(FileItem folder) => go(pathOf(folder));

  void up() => go(place.parentOf(path));

  /// Picks [item] and nothing else.
  void pickOnly(FileItem item) {
    picked = {if (!item.isDir) item.name};
    pickedFolder = item.isDir ? item.name : null;
    notifyListeners();
  }

  void toggle(FileItem item) {
    pickedFolder = null;
    if (!picked.remove(item.name)) picked.add(item.name);
    notifyListeners();
  }

  void pickAll(bool on) {
    pickedFolder = null;
    picked = {
      if (on)
        for (final item in files) item.name,
    };
    notifyListeners();
  }

  void clearPicked() => pickAll(false);

  @override
  void dispose() {
    _disposed = true;
    _reload?.cancel();
    scroll.dispose();
    super.dispose();
  }
}
