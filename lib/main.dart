import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_thumbnail/video_thumbnail.dart';

const kBackground = Color(0xFF0F1117);
const kAccent = Color(0xFF6C63FF);

final navigatorKey = GlobalKey<NavigatorState>();

/// True after the correct PIN, until the app goes to the background.
bool gUnlocked = false;

/// The system file picker sends the app to the background; do not lock then.
bool gPickerOpen = false;

void main() {
  // Nothing slow may run before runApp, otherwise the screen stays blank.
  runApp(const GalleryApp());
}

class GalleryApp extends StatefulWidget {
  const GalleryApp({super.key});

  @override
  State<GalleryApp> createState() => _GalleryAppState();
}

class _GalleryAppState extends State<GalleryApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && gUnlocked && !gPickerOpen) {
      gUnlocked = false;
      navigatorKey.currentState?.popUntil((route) => route.isFirst);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: kAccent,
      brightness: Brightness.dark,
    ).copyWith(surface: kBackground);
    return MaterialApp(
      title: 'Notes',
      debugShowCheckedModeBanner: false,
      navigatorKey: navigatorKey,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: kBackground,
        appBarTheme: const AppBarTheme(backgroundColor: kBackground),
        snackBarTheme: const SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
        ),
      ),
      home: const StartScreen(),
    );
  }
}

// ---------------- Start: PIN setup once, then always the notepad -------
class StartScreen extends StatefulWidget {
  const StartScreen({super.key});

  @override
  State<StartScreen> createState() => _StartScreenState();
}

class _StartScreenState extends State<StartScreen> {
  late final Future<Widget> _first = _pick();

  Future<Widget> _pick() async {
    final prefs = await SharedPreferences.getInstance();
    if (!(prefs.getBool('guide_seen') ?? false)) return const GuideScreen();
    await PinStore.migrate();
    return await PinStore.exists()
        ? const NotepadScreen()
        : const PinScreen();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Widget>(
        future: _first,
        builder: (_, snap) => snap.data ?? const Scaffold(),
      );
}

// ---------------- First-run guide (shown only once) -----------------
class GuideScreen extends StatefulWidget {
  const GuideScreen({super.key});

  @override
  State<GuideScreen> createState() => _GuideScreenState();
}

class _GuideScreenState extends State<GuideScreen> {
  static const _pages = [
    (
      Icons.note_alt_outlined,
      'A notepad with a private gallery',
      'The app opens as a normal notepad. You can write and save notes.',
    ),
    (
      Icons.more_vert,
      'Open the gallery',
      'On the Notepad screen, press and HOLD the three dots at the top '
          'right. Then enter your PIN.',
    ),
    (
      Icons.add_photo_alternate_outlined,
      'Add photos and videos',
      'Tap Add in the gallery. The app keeps a copy. The original stays in '
          'your phone gallery until you delete it there.',
    ),
    (
      Icons.warning_amber_rounded,
      'Remember this',
      'A forgotten PIN cannot be recovered. Uninstalling the app or clearing '
          'its data deletes everything saved inside it.',
    ),
  ];

  final _controller = PageController();
  int _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('guide_seen', true);
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const StartScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final last = _page == _pages.length - 1;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: PageView.builder(
                controller: _controller,
                onPageChanged: (i) => setState(() => _page = i),
                itemCount: _pages.length,
                itemBuilder: (_, i) {
                  final (icon, title, body) = _pages[i];
                  return Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        children: [
                          Icon(icon, size: 96, color: theme.colorScheme.primary),
                          const SizedBox(height: 32),
                          Text(
                            title,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.headlineSmall,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            body,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyLarge,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            Text('${_page + 1} / ${_pages.length}'),
            Padding(
              padding: const EdgeInsets.all(24),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: last
                      ? _finish
                      : () => _controller.nextPage(
                            duration: const Duration(milliseconds: 250),
                            curve: Curves.easeOut,
                          ),
                  child: Text(last ? 'Get started' : 'Next'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------- PIN storage ----------------
class PinStore {
  static const _hash = 'pin_hash';
  static const _salt = 'pin_salt';
  static const _numeric = 'pin_numeric';
  static const _legacy = 'password';

  static String _digest(String pin, String salt) =>
      sha256.convert(utf8.encode('$salt:$pin')).toString();

  static Future<void> save(String pin) async {
    final prefs = await SharedPreferences.getInstance();
    final random = Random.secure();
    final salt = base64Encode(List.generate(16, (_) => random.nextInt(256)));
    await prefs.setString(_salt, salt);
    await prefs.setString(_hash, _digest(pin, salt));
    await prefs.setBool(_numeric, RegExp(r'^\d+$').hasMatch(pin));
    await prefs.remove(_legacy);
  }

  /// Moves a password saved in plain text by the old version to a hash.
  static Future<void> migrate() async {
    final prefs = await SharedPreferences.getInstance();
    final old = prefs.getString(_legacy);
    if (old != null) await save(old);
  }

  static Future<bool> exists() async =>
      (await SharedPreferences.getInstance()).containsKey(_hash);

  static Future<bool> isNumeric() async =>
      (await SharedPreferences.getInstance()).getBool(_numeric) ?? true;

  /// Seconds left before another attempt is allowed.
  static Future<int> waitSeconds() async {
    final prefs = await SharedPreferences.getInstance();
    final ms = (prefs.getInt('lock_until') ?? 0) -
        DateTime.now().millisecondsSinceEpoch;
    return ms > 0 ? (ms / 1000).ceil() : 0;
  }

  static Future<bool> verify(String pin) async {
    final prefs = await SharedPreferences.getInstance();
    final ok = _digest(pin, prefs.getString(_salt) ?? '') ==
        prefs.getString(_hash);
    if (ok) {
      await prefs.remove('fails');
    } else {
      final fails = (prefs.getInt('fails') ?? 0) + 1;
      await prefs.setInt('fails', fails);
      if (fails % 5 == 0) {
        await prefs.setInt(
          'lock_until',
          DateTime.now().millisecondsSinceEpoch + 30000,
        );
      }
    }
    return ok;
  }
}

// ---------------- PIN screen: unlock, create and change ----------------
enum PinStage { loading, unlock, current, create, confirm }

class PinScreen extends StatefulWidget {
  final bool changing;
  const PinScreen({super.key, this.changing = false});

  @override
  State<PinScreen> createState() => _PinScreenState();
}

class _PinScreenState extends State<PinScreen> {
  final _text = TextEditingController();
  PinStage _stage = PinStage.loading;
  String _entry = '';
  String _first = '';
  String? _error;
  bool _busy = false;
  bool _oldIsNumeric = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    await PinStore.migrate();
    final exists = await PinStore.exists();
    final numeric = await PinStore.isNumeric();
    if (!mounted) return;
    setState(() {
      _oldIsNumeric = numeric;
      _stage = !exists
          ? PinStage.create
          : widget.changing
              ? PinStage.current
              : PinStage.unlock;
    });
  }

  bool get _checkingOld =>
      _stage == PinStage.unlock || _stage == PinStage.current;

  void _reset(PinStage stage, [String? error]) {
    _text.clear();
    setState(() {
      _stage = stage;
      _entry = '';
      _error = error;
    });
  }

  Future<void> _submit() async {
    if (_busy || _entry.isEmpty) return;
    _busy = true;
    try {
      await _handle(_entry);
    } finally {
      _busy = false;
    }
  }

  Future<void> _handle(String pin) async {
    if (_checkingOld) {
      var wait = await PinStore.waitSeconds();
      if (wait > 0) {
        if (mounted) _reset(_stage, 'Too many attempts. Wait $wait seconds.');
        return;
      }
      final ok = await PinStore.verify(pin);
      if (!mounted) return;
      if (!ok) {
        wait = await PinStore.waitSeconds();
        if (!mounted) return;
        HapticFeedback.heavyImpact();
        _reset(
          _stage,
          wait > 0
              ? 'Too many attempts. Wait $wait seconds.'
              : 'Incorrect PIN',
        );
      } else if (_stage == PinStage.current) {
        _reset(PinStage.create);
      } else {
        gUnlocked = true;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const HomeScreen()),
        );
      }
    } else if (_stage == PinStage.create) {
      if (pin.length < 4) {
        _reset(PinStage.create, 'Use at least 4 digits');
        return;
      }
      _first = pin;
      _reset(PinStage.confirm);
    } else if (_stage == PinStage.confirm) {
      if (pin != _first) {
        _reset(PinStage.create, 'PINs did not match. Try again.');
        return;
      }
      await PinStore.save(pin);
      if (!mounted) return;
      if (widget.changing) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('PIN changed')));
        Navigator.pop(context);
      } else {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const NotepadScreen()),
        );
      }
    }
  }

  void _press(String digit) {
    if (_entry.length >= 12) return;
    HapticFeedback.selectionClick();
    setState(() {
      _entry += digit;
      _error = null;
    });
  }

  String get _title {
    switch (_stage) {
      case PinStage.current:
        return 'Enter current PIN';
      case PinStage.create:
        return 'Create a PIN';
      case PinStage.confirm:
        return 'Confirm your PIN';
      default:
        return 'Enter PIN';
    }
  }

  Widget _key(Widget child, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.all(8),
        child: SizedBox(
          width: 72,
          height: 72,
          child: FilledButton.tonal(
            style: FilledButton.styleFrom(
              shape: const CircleBorder(),
              padding: EdgeInsets.zero,
            ),
            onPressed: onTap,
            child: child,
          ),
        ),
      );

  Widget _digit(String d) =>
      _key(Text(d, style: const TextStyle(fontSize: 26)), () => _press(d));

  Widget _keypad() => Column(
        children: [
          for (final row in const [
            ['1', '2', '3'],
            ['4', '5', '6'],
            ['7', '8', '9'],
          ])
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [for (final d in row) _digit(d)],
            ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _key(const Icon(Icons.backspace_outlined), () {
                if (_entry.isNotEmpty) {
                  setState(
                    () => _entry = _entry.substring(0, _entry.length - 1),
                  );
                }
              }),
              _digit('0'),
              _key(const Icon(Icons.check), _submit),
            ],
          ),
        ],
      );

  /// For old passwords that contain something other than digits.
  Widget _textEntry() => SizedBox(
        width: 260,
        child: TextField(
          controller: _text,
          obscureText: true,
          autofocus: true,
          onChanged: (value) => _entry = value,
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              icon: const Icon(Icons.arrow_forward),
              onPressed: _submit,
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (_stage == PinStage.loading) return const Scaffold();
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: Navigator.of(context).canPop() ? AppBar() : null,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            child: Column(
              children: [
                Icon(Icons.lock_outline, size: 48, color: colors.primary),
                const SizedBox(height: 16),
                Text(_title, style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 16),
                if (_checkingOld && !_oldIsNumeric)
                  _textEntry()
                else
                  Text(
                    '●' * _entry.length,
                    style: TextStyle(
                      fontSize: 20,
                      letterSpacing: 8,
                      color: colors.primary,
                    ),
                  ),
                SizedBox(
                  height: 40,
                  child: Center(
                    child: Text(
                      _error ?? '',
                      style: TextStyle(color: colors.error),
                    ),
                  ),
                ),
                if (!(_checkingOld && !_oldIsNumeric)) _keypad(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------- Notepad (long press the three dots for the gallery) ----
final _noteTheme = ThemeData(useMaterial3: true, colorSchemeSeed: Colors.amber);

class NotepadScreen extends StatefulWidget {
  const NotepadScreen({super.key});

  @override
  State<NotepadScreen> createState() => _NotepadScreenState();
}

class _NotepadScreenState extends State<NotepadScreen> {
  List<String> _notes = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() => _notes = prefs.getStringList('notes') ?? []);
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('notes', _notes);
  }

  Future<void> _edit([int? index]) async {
    final text = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => NoteEditor(text: index == null ? '' : _notes[index]),
      ),
    );
    if (text == null || !mounted) return;
    setState(() {
      if (index != null) _notes.removeAt(index);
      if (text.trim().isNotEmpty) _notes.insert(0, text);
    });
    await _save();
  }

  void _openGallery() {
    HapticFeedback.mediumImpact();
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const PinScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: _noteTheme,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Notepad'),
          actions: [
            // Looks like an ordinary menu icon; only a long press works.
            InkResponse(
              onTap: () {},
              onLongPress: _openGallery,
              child: const Padding(
                padding: EdgeInsets.all(12),
                child: Icon(Icons.more_vert),
              ),
            ),
          ],
        ),
        body: _notes.isEmpty
            ? const Center(child: Text('No notes yet'))
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 88),
                itemCount: _notes.length,
                itemBuilder: (_, i) => Card(
                  child: ListTile(
                    title: Text(
                      _notes[i],
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => _edit(i),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () {
                        final removed = _notes[i];
                        setState(() => _notes.removeAt(i));
                        _save();
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: const Text('Note deleted'),
                            action: SnackBarAction(
                              label: 'Undo',
                              onPressed: () {
                                setState(() => _notes.insert(0, removed));
                                _save();
                              },
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
        floatingActionButton: FloatingActionButton(
          onPressed: _edit,
          child: const Icon(Icons.add),
        ),
      ),
    );
  }
}

/// Returns the text to the notepad when closed with back or the tick.
class NoteEditor extends StatefulWidget {
  final String text;
  const NoteEditor({super.key, required this.text});

  @override
  State<NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends State<NoteEditor> {
  late final _text = TextEditingController(text: widget.text);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: _noteTheme,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) Navigator.pop(context, _text.text);
        },
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Note'),
            actions: [
              IconButton(
                icon: const Icon(Icons.check),
                onPressed: () => Navigator.pop(context, _text.text),
              ),
            ],
          ),
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: _text,
              autofocus: true,
              expands: true,
              maxLines: null,
              textAlignVertical: TextAlignVertical.top,
              decoration: const InputDecoration(
                border: InputBorder.none,
                hintText: 'Start writing...',
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String text;
  const EmptyState({super.key, required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 64, color: color),
        const SizedBox(height: 12),
        Text(text, style: TextStyle(color: color, fontSize: 16)),
      ],
    );
  }
}

// ---------------- Home ----------------
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _index = 0;

  @override
  void dispose() {
    // Leaving the gallery locks it again.
    gUnlocked = false;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: const [
          GalleryPage(isVideo: true),
          GalleryPage(isVideo: false),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.video_library_outlined),
            selectedIcon: Icon(Icons.video_library),
            label: 'Videos',
          ),
          NavigationDestination(
            icon: Icon(Icons.photo_library_outlined),
            selectedIcon: Icon(Icons.photo_library),
            label: 'Photos',
          ),
        ],
      ),
    );
  }
}

// ---------------- Gallery (used for both videos and photos) ------------
class GalleryPage extends StatefulWidget {
  final bool isVideo;
  const GalleryPage({super.key, required this.isVideo});

  @override
  State<GalleryPage> createState() => _GalleryPageState();
}

class _GalleryPageState extends State<GalleryPage> {
  static const _videoTypes = {
    '.mp4', '.mov', '.avi', '.mkv', '.webm', '.3gp', '.m4v', //
  };
  static const _photoTypes = {
    '.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp', '.heic', //
  };

  List<File> _files = [];
  final Set<String> _selected = {};
  final Map<String, Future<Uint8List?>> _thumbs = {};
  bool _loading = true;
  String? _progress;

  String get _noun => widget.isVideo ? 'video' : 'photo';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<Directory> _dir() async {
    final root = await getApplicationDocumentsDirectory();
    // Same folders as the old version, so existing files stay visible.
    return Directory('${root.path}/${_noun}s').create(recursive: true);
  }

  Future<void> _load() async {
    final types = widget.isVideo ? _videoTypes : _photoTypes;
    final dir = await _dir();
    final files = await dir
        .list()
        .where((e) =>
            e is File && types.contains(p.extension(e.path).toLowerCase()))
        .cast<File>()
        .toList();
    final dates = {for (final f in files) f.path: f.lastModifiedSync()};
    files.sort((a, b) => dates[b.path]!.compareTo(dates[a.path]!));
    if (!mounted) return;
    setState(() {
      _files = files;
      _loading = false;
    });
  }

  Future<void> _import() async {
    FilePickerResult? result;
    gPickerOpen = true;
    try {
      result = await FilePicker.platform.pickFiles(
        type: widget.isVideo ? FileType.video : FileType.image,
        allowMultiple: true,
        // Keep the original quality.
        allowCompression: false,
        compressionQuality: 0,
      );
    } catch (e) {
      _message('Could not open the picker: $e');
    } finally {
      gPickerOpen = false;
    }
    if (result == null) return;

    final dir = await _dir();
    var added = 0;
    for (var i = 0; i < result.files.length; i++) {
      final picked = result.files[i];
      if (picked.path == null) continue;
      if (mounted) {
        setState(() => _progress = 'Adding ${i + 1} of ${result!.files.length}');
      }
      final name = '${DateTime.now().microsecondsSinceEpoch}_${picked.name}';
      final partial = File('${dir.path}/$name.part');
      try {
        await File(picked.path!).copy(partial.path);
        await partial.rename('${dir.path}/$name');
        added++;
      } catch (e) {
        debugPrint('Import error: $e');
        if (await partial.exists()) await partial.delete();
      }
    }
    // Remove the picker's temporary copies from the cache.
    await FilePicker.platform.clearTemporaryFiles();
    if (!mounted) return;
    setState(() => _progress = null);
    await _load();
    final failed = result.files.length - added;
    _message(failed == 0
        ? '$added added. The originals are still in your phone gallery.'
        : '$added added, $failed failed. Check free storage.');
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _delete() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${_selected.length} $_noun(s)?'),
        content: const Text('This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    for (final path in _selected) {
      try {
        await File(path).delete();
        _thumbs.remove(path);
      } catch (e) {
        debugPrint('Delete error: $e');
      }
    }
    _selected.clear();
    await _load();
  }

  void _toggle(String path) => setState(() {
        if (!_selected.remove(path)) _selected.add(path);
      });

  void _view(int index) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ViewerScreen(
          files: List.of(_files),
          initialIndex: index,
          isVideo: widget.isVideo,
        ),
      ),
    );
  }

  Widget _tile(int index) {
    final file = _files[index];
    final selected = _selected.contains(file.path);
    const broken = Center(child: Icon(Icons.broken_image_outlined));

    final Widget image = widget.isVideo
        ? FutureBuilder<Uint8List?>(
            future: _thumbs.putIfAbsent(
              file.path,
              () => VideoThumbnail.thumbnailData(
                video: file.path,
                imageFormat: ImageFormat.JPEG,
                maxWidth: 300,
                quality: 75,
              ),
            ),
            builder: (_, snap) {
              if (snap.data != null) {
                return Image.memory(snap.data!, fit: BoxFit.cover);
              }
              if (snap.connectionState == ConnectionState.done) return broken;
              return const Center(child: CircularProgressIndicator());
            },
          )
        : Image.file(
            file,
            fit: BoxFit.cover,
            cacheWidth: 400,
            errorBuilder: (_, __, ___) => broken,
          );

    return GestureDetector(
      key: ValueKey(file.path),
      onTap: () => _selected.isEmpty ? _view(index) : _toggle(file.path),
      onLongPress: () => _toggle(file.path),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: ColoredBox(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: Stack(
            fit: StackFit.expand,
            children: [
              image,
              if (widget.isVideo)
                const Center(
                  child: Icon(Icons.play_circle_fill, color: Colors.white70),
                ),
              if (selected)
                const ColoredBox(
                  color: Colors.black54,
                  child: Icon(Icons.check_circle, color: Colors.white),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selecting = _selected.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        leading: selecting
            ? IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => setState(_selected.clear),
              )
            : null,
        title: Text(
          selecting
              ? '${_selected.length} selected'
              : widget.isVideo
                  ? 'My Videos (${_files.length})'
                  : 'My Photos (${_files.length})',
        ),
        actions: selecting
            ? [
                IconButton(
                  tooltip: 'Select all',
                  icon: const Icon(Icons.select_all),
                  onPressed: () => setState(
                    () => _selected.addAll(_files.map((f) => f.path)),
                  ),
                ),
                IconButton(
                  tooltip: 'Delete',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: _delete,
                ),
              ]
            : [
                IconButton(
                  tooltip: 'Change PIN',
                  icon: const Icon(Icons.lock_reset),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const PinScreen(changing: true),
                    ),
                  ),
                ),
              ],
      ),
      body: Column(
        children: [
          if (_progress != null) ...[
            const LinearProgressIndicator(),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(_progress!),
            ),
          ],
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _files.isEmpty
                    ? Center(
                        child: EmptyState(
                          icon: widget.isVideo
                              ? Icons.video_library_outlined
                              : Icons.photo_library_outlined,
                          text: 'No ${_noun}s yet. Tap Add to start.',
                        ),
                      )
                    : GridView.builder(
                        padding: const EdgeInsets.fromLTRB(8, 8, 8, 88),
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 140,
                          crossAxisSpacing: 6,
                          mainAxisSpacing: 6,
                        ),
                        itemCount: _files.length,
                        itemBuilder: (_, i) => _tile(i),
                      ),
          ),
        ],
      ),
      floatingActionButton: _progress != null || selecting
          ? null
          : FloatingActionButton.extended(
              // Two pages are alive at once, so each needs its own tag.
              heroTag: _noun,
              onPressed: _import,
              icon: const Icon(Icons.add),
              label: const Text('Add'),
            ),
    );
  }
}

// ---------------- Full screen viewer ----------------
class ViewerScreen extends StatefulWidget {
  final List<File> files;
  final int initialIndex;
  final bool isVideo;
  const ViewerScreen({
    super.key,
    required this.files,
    required this.initialIndex,
    required this.isVideo,
  });

  @override
  State<ViewerScreen> createState() => _ViewerScreenState();
}

class _ViewerScreenState extends State<ViewerScreen> {
  late final PageController _controller =
      PageController(initialPage: widget.initialIndex);
  late int _index = widget.initialIndex;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        title: Text('${_index + 1} / ${widget.files.length}'),
      ),
      body: PageView.builder(
        controller: _controller,
        // Videos swipe up and down, photos left and right.
        scrollDirection: widget.isVideo ? Axis.vertical : Axis.horizontal,
        itemCount: widget.files.length,
        onPageChanged: (i) => setState(() => _index = i),
        itemBuilder: (_, i) => widget.isVideo
            ? VideoPage(path: widget.files[i].path, active: i == _index)
            : InteractiveViewer(
                maxScale: 5,
                child: Center(child: Image.file(widget.files[i])),
              ),
      ),
    );
  }
}

class VideoPage extends StatefulWidget {
  final String path;
  final bool active;
  const VideoPage({super.key, required this.path, required this.active});

  @override
  State<VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends State<VideoPage> with WidgetsBindingObserver {
  static bool _ready = false;
  late final Player _player;
  late final VideoController _controller;

  @override
  void initState() {
    super.initState();
    // Loaded on first playback so it does not slow down app start.
    if (!_ready) {
      MediaKit.ensureInitialized();
      _ready = true;
    }
    _player = Player();
    _controller = VideoController(_player);
    _player.setPlaylistMode(PlaylistMode.loop);
    _player.open(Media(widget.path), play: widget.active);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didUpdateWidget(VideoPage old) {
    super.didUpdateWidget(old);
    if (widget.active != old.active) {
      widget.active ? _player.play() : _player.pause();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _player.pause();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Video(controller: _controller);
}
