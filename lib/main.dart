// ignore_for_file: use_build_context_synchronously, use_key_in_widget_constructors, library_private_types_in_public_api, deprecated_member_use, depend_on_referenced_packages, use_super_parameters

import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_thumbnail/video_thumbnail.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:file/local.dart';
import 'package:file_picker/file_picker.dart';

// media_kit imports
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    MediaKit.ensureInitialized();
  } catch (e) {
    debugPrint('MediaKit.ensureInitialized error: $e');
  }
  runApp(MyApp());
}

class MyApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Private Video & Photo Gallery',
      theme: ThemeData(primarySwatch: Colors.blue),
      debugShowCheckedModeBanner: false,
      home: FutureBuilder<bool>(
        future: _checkPasswordSet(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.done) {
            if (snapshot.data == true) {
              return LoginScreen();
            } else {
              return SetPasswordScreen();
            }
          }
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        },
      ),
    );
  }

  static Future<bool> _checkPasswordSet() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.containsKey('password');
  }
}

// ---------------- Set Password Screen ----------------
class SetPasswordScreen extends StatefulWidget {
  @override
  _SetPasswordScreenState createState() => _SetPasswordScreenState();
}

class _SetPasswordScreenState extends State<SetPasswordScreen> {
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmController = TextEditingController();

  Future<void> _setPassword() async {
    if (_passwordController.text.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Please enter a password')));
      return;
    }
    if (_passwordController.text != _confirmController.text) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Passwords do not match')));
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('password', _passwordController.text);

    Navigator.of(
      context,
    ).pushReplacement(MaterialPageRoute(builder: (context) => LoginScreen()));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Set Password')),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            TextField(
              keyboardType: TextInputType.number,
              controller: _passwordController,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Enter Password',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              keyboardType: TextInputType.number,
              controller: _confirmController,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Confirm Password',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: _setPassword,
              child: const Text('Set Password'),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------- Login Screen ----------------
class LoginScreen extends StatefulWidget {
  @override
  _LoginScreenState createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _passwordController = TextEditingController();

  Future<void> _login() async {
    final prefs = await SharedPreferences.getInstance();
    final savedPassword = prefs.getString('password') ?? '';

    if (_passwordController.text == savedPassword) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (context) => const SecretDummyScreen()),
      );
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Incorrect password')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Login')),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            TextField(
              keyboardType: TextInputType.number,
              controller: _passwordController,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Password',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 20),
            ElevatedButton(onPressed: _login, child: const Text('Login')),
          ],
        ),
      ),
    );
  }
}

// ---------------- Secret Dummy Screen ----------------
class SecretDummyScreen extends StatelessWidget {
  const SecretDummyScreen({super.key});

  void _openRealHome(BuildContext context) {
    Navigator.of(
      context,
    ).pushReplacement(MaterialPageRoute(builder: (_) => HomeWithTabs()));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: GestureDetector(
        onLongPress: () => _openRealHome(context),
        child: const Center(
          child: Text(
            "Nothing here",
            style: TextStyle(fontSize: 24, color: Colors.grey),
          ),
        ),
      ),
    );
  }
}

// ---------------- Home with Bottom Tabs ----------------
class HomeWithTabs extends StatefulWidget {
  @override
  _HomeWithTabsState createState() => _HomeWithTabsState();
}

class _HomeWithTabsState extends State<HomeWithTabs> {
  int _selectedIndex = 0;
  final pages = [VideoGalleryPage(), PhotoGalleryPage()];

  void _onItemTapped(int idx) {
    setState(() {
      _selectedIndex = idx;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: pages[_selectedIndex],
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _selectedIndex,
        onTap: _onItemTapped,
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.video_library),
            label: 'Videos',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.photo_library),
            label: 'Photos',
          ),
        ],
      ),
    );
  }
}

// ---------------- Shared models ----------------
class MediaItem {
  final String id;
  final String path;
  final DateTime modified;
  MediaItem({required this.id, required this.path, required this.modified});
}

// ---------------- Video Gallery Page ----------------
class VideoGalleryPage extends StatefulWidget {
  @override
  _VideoGalleryPageState createState() => _VideoGalleryPageState();
}

class _VideoGalleryPageState extends State<VideoGalleryPage> {
  List<MediaItem> videoItems = [];
  Set<String> selectedIds = {};
  bool selectionMode = false;
  final LocalFileSystem localFileSystem = LocalFileSystem();

  @override
  void initState() {
    super.initState();
    _loadVideos();
  }

  Future<Directory> _videosDir() async {
    final appDir = await getApplicationDocumentsDirectory();
    final dir = localFileSystem.directory('${appDir.path}/videos');
    return Directory(dir.path);
  }

  Future<void> _loadVideos() async {
    final dir = await _videosDir();
    if (await dir.exists()) {
      final entries = dir.listSync();
      final List<MediaItem> items = [];
      for (final entry in entries) {
        final pth = entry.path.toLowerCase();
        if (pth.endsWith('.mp4') ||
            pth.endsWith('.mov') ||
            pth.endsWith('.avi')) {
          try {
            final f = File(entry.path);
            final modified = await f.lastModified();
            final id = '${f.path}_${modified.millisecondsSinceEpoch}';
            items.add(MediaItem(id: id, path: f.path, modified: modified));
          } catch (_) {}
        }
      }
      items.sort((a, b) => b.modified.compareTo(a.modified));
      setState(() {
        videoItems = items;
      });
    } else {
      setState(() => videoItems = []);
    }
  }

  Future<void> _pickVideos() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.video,
        allowMultiple: true,
      );
      if (result != null && result.files.isNotEmpty) {
        final dir = await _videosDir();
        if (!await dir.exists()) await dir.create(recursive: true);

        for (var f in result.files) {
          if (f.path == null) continue;
          try {
            final original = File(f.path!);
            final fileName =
                '${DateTime.now().millisecondsSinceEpoch}_${path.basename(original.path)}';
            final newPath = '${dir.path}/$fileName';
            await original.copy(newPath);
          } catch (e) {
            debugPrint("Video copy error: $e");
          }
        }
        await _loadVideos();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${result.files.length} videos added')),
        );
      }
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Error picking video: $e')));
    }
  }

  Future<String?> _generateVideoThumbnailPath(String videoPath) async {
    try {
      final tempDir = await getTemporaryDirectory();
      return await VideoThumbnail.thumbnailFile(
        video: videoPath,
        thumbnailPath: tempDir.path,
        imageFormat: ImageFormat.PNG,
        maxWidth: 300,
        quality: 75,
      );
    } catch (e) {
      debugPrint('Thumbnail error: $e');
      return null;
    }
  }

  Future<void> _deleteSelected() async {
    final itemsToDelete = videoItems
        .where((it) => selectedIds.contains(it.id))
        .toList();
    for (final it in itemsToDelete) {
      try {
        final file = File(it.path);
        if (await file.exists()) await file.delete();
      } catch (e) {
        debugPrint("Delete error: $e");
      }
    }
    await _loadVideos();
    setState(() {
      selectedIds.clear();
      selectionMode = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          selectionMode ? '${selectedIds.length} selected' : 'My Videos',
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.lock_reset),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => ChangePasswordScreen()),
              );
            },
          ),

          if (selectionMode)
            IconButton(
              icon: const Icon(Icons.delete),
              onPressed: _deleteSelected,
            ),
        ],
      ),
      body: videoItems.isEmpty
          ? const Center(child: Text("No videos yet"))
          : Padding(
              padding: const EdgeInsets.all(8.0),
              child: GridView.builder(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 6,
                  mainAxisSpacing: 6,
                ),
                itemCount: videoItems.length,
                itemBuilder: (context, index) {
                  final item = videoItems[index];
                  return FutureBuilder<String?>(
                    future: _generateVideoThumbnailPath(item.path),
                    builder: (context, snapshot) {
                      final thumb = snapshot.data;
                      return GestureDetector(
                        onTap: () {
                          if (selectionMode) {
                            setState(() {
                              if (selectedIds.contains(item.id)) {
                                selectedIds.remove(item.id);
                                if (selectedIds.isEmpty) selectionMode = false;
                              } else {
                                selectedIds.add(item.id);
                              }
                            });
                          } else {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => VideoSwiperScreen(
                                  videos: videoItems,
                                  initialIndex: index,
                                ),
                              ),
                            );
                          }
                        },
                        onLongPress: () => setState(() {
                          selectionMode = true;
                          selectedIds.add(item.id);
                        }),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            thumb != null
                                ? Image.file(File(thumb), fit: BoxFit.cover)
                                : const Center(
                                    child: CircularProgressIndicator(),
                                  ),
                            if (selectedIds.contains(item.id))
                              Container(
                                color: Colors.black54,
                                child: const Icon(
                                  Icons.check,
                                  color: Colors.white,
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
      floatingActionButton: FloatingActionButton(
        onPressed: _pickVideos,
        child: const Icon(Icons.add),
      ),
    );
  }
}

// ---------------- Photo Gallery Page ----------------
class PhotoGalleryPage extends StatefulWidget {
  @override
  _PhotoGalleryPageState createState() => _PhotoGalleryPageState();
}

class _PhotoGalleryPageState extends State<PhotoGalleryPage> {
  List<MediaItem> photoItems = [];
  Set<String> selectedIds = {};
  bool selectionMode = false;

  @override
  void initState() {
    super.initState();
    _loadPhotos();
  }

  Future<Directory> _photosDir() async {
    final appDir = await getApplicationDocumentsDirectory();
    return Directory('${appDir.path}/photos');
  }

  Future<void> _loadPhotos() async {
    final dir = await _photosDir();
    if (await dir.exists()) {
      final List<MediaItem> items = [];
      for (final entry in dir.listSync()) {
        final lower = entry.path.toLowerCase();
        if (lower.endsWith('.png') ||
            lower.endsWith('.jpg') ||
            lower.endsWith('.jpeg') ||
            lower.endsWith('.webp')) {
          try {
            final f = File(entry.path);
            final modified = await f.lastModified();
            final id = '${f.path}_${modified.millisecondsSinceEpoch}';
            items.add(MediaItem(id: id, path: f.path, modified: modified));
          } catch (_) {}
        }
      }
      items.sort((a, b) => b.modified.compareTo(a.modified));
      setState(() => photoItems = items);
    } else {
      setState(() => photoItems = []);
    }
  }

  Future<void> _pickPhoto() async {
    try {
      final picker = ImagePicker();
      final pickedFile = await picker.pickImage(source: ImageSource.gallery);
      if (pickedFile != null) {
        final dir = await _photosDir();
        if (!await dir.exists()) await dir.create(recursive: true);

        final fileName =
            '${DateTime.now().millisecondsSinceEpoch}_${path.basename(pickedFile.path)}';
        final newPath = '${dir.path}/$fileName';

        await File(pickedFile.path).copy(newPath);

        await _loadPhotos();
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Photo added')));
      }
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Error picking photo: $e')));
    }
  }

  Future<void> _deleteSelectedPhotos() async {
    final itemsToDelete = photoItems
        .where((it) => selectedIds.contains(it.id))
        .toList();
    for (final it in itemsToDelete) {
      try {
        final file = File(it.path);
        if (await file.exists()) await file.delete();
      } catch (e) {
        debugPrint("Delete photo error: $e");
      }
    }
    await _loadPhotos();
    setState(() {
      selectedIds.clear();
      selectionMode = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          selectionMode ? '${selectedIds.length} selected' : 'My Photos',
        ),
        actions: [
          if (selectionMode)
            IconButton(
              icon: const Icon(Icons.delete),
              onPressed: _deleteSelectedPhotos,
            ),
        ],
      ),
      body: photoItems.isEmpty
          ? const Center(child: Text("No photos yet"))
          : Padding(
              padding: const EdgeInsets.all(8.0),
              child: GridView.builder(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 6,
                  mainAxisSpacing: 6,
                ),
                itemCount: photoItems.length,
                itemBuilder: (context, index) {
                  final item = photoItems[index];
                  return GestureDetector(
                    onTap: () {
                      if (selectionMode) {
                        setState(() {
                          if (selectedIds.contains(item.id)) {
                            selectedIds.remove(item.id);
                            if (selectedIds.isEmpty) selectionMode = false;
                          } else {
                            selectedIds.add(item.id);
                          }
                        });
                      } else {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => PhotoViewScreen(
                              photos: photoItems,
                              initialIndex: index,
                            ),
                          ),
                        );
                      }
                    },
                    onLongPress: () => setState(() {
                      selectionMode = true;
                      selectedIds.add(item.id);
                    }),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Image.file(File(item.path), fit: BoxFit.cover),
                        if (selectedIds.contains(item.id))
                          Container(
                            color: Colors.black54,
                            child: const Icon(Icons.check, color: Colors.white),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
      floatingActionButton: FloatingActionButton(
        onPressed: _pickPhoto,
        child: const Icon(Icons.add),
      ),
    );
  }
}

// ---------------- Video Swiper (TikTok style) ----------------
class VideoSwiperScreen extends StatefulWidget {
  final List<MediaItem> videos;
  final int initialIndex;
  const VideoSwiperScreen({required this.videos, required this.initialIndex});

  @override
  _VideoSwiperScreenState createState() => _VideoSwiperScreenState();
}

class _VideoSwiperScreenState extends State<VideoSwiperScreen> {
  late PageController _pageController;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: widget.initialIndex);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        iconTheme: IconThemeData(color: Colors.white),
      ),
      body: PageView.builder(
        controller: _pageController,
        scrollDirection: Axis.vertical, // vertical swipe like TikTok
        itemCount: widget.videos.length,
        itemBuilder: (context, index) {
          final video = widget.videos[index];
          return VideoPlayerItem(videoPath: video.path);
        },
      ),
    );
  }
}

class VideoPlayerItem extends StatefulWidget {
  final String videoPath;
  const VideoPlayerItem({required this.videoPath});

  @override
  _VideoPlayerItemState createState() => _VideoPlayerItemState();
}

class _VideoPlayerItemState extends State<VideoPlayerItem> {
  late final Player _player;
  late final VideoController _controller;

  @override
  void initState() {
    super.initState();
    _player = Player();
    _controller = VideoController(_player);
    _player.open(Media(widget.videoPath));
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 15),
      child: Center(
        child: Video(controller: _controller, fit: BoxFit.contain),
      ),
    );
  }
}

// ---------------- Photo Swiper (horizontal) ----------------
class PhotoViewScreen extends StatefulWidget {
  final List<MediaItem> photos;
  final int initialIndex;
  const PhotoViewScreen({required this.photos, required this.initialIndex});

  @override
  _PhotoViewScreenState createState() => _PhotoViewScreenState();
}

class _PhotoViewScreenState extends State<PhotoViewScreen> {
  late PageController _pageController;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: widget.initialIndex);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(title: const Text("Photo Viewer")),
      body: PageView.builder(
        controller: _pageController,
        itemCount: widget.photos.length,
        itemBuilder: (context, index) {
          final photo = widget.photos[index];
          return InteractiveViewer(
            child: Image.file(File(photo.path), fit: BoxFit.contain),
          );
        },
      ),
    );
  }
}

class ChangePasswordScreen extends StatefulWidget {
  @override
  _ChangePasswordScreenState createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  final _oldPasswordController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  String? _savedPassword;

  @override
  void initState() {
    super.initState();
    _loadSavedPassword();
  }

  Future<void> _loadSavedPassword() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _savedPassword = prefs.getString("password");
    });
  }

  Future<void> _changePassword() async {
    final oldPass = _oldPasswordController.text.trim();
    final newPass = _newPasswordController.text.trim();
    final confirmPass = _confirmPasswordController.text.trim();

    if (oldPass != _savedPassword) {
      _showMessage("❌ Old password is incorrect");
      return;
    }

    if (newPass.isEmpty || confirmPass.isEmpty) {
      _showMessage("⚠️ Please fill all fields");
      return;
    }

    if (newPass != confirmPass) {
      _showMessage("❌ New passwords do not match");
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString("password", newPass);

    _showMessage("✅ Password changed successfully!");
    Navigator.pop(context);
  }

  void _showMessage(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Change Password")),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            TextField(
              keyboardType: TextInputType.number,
              controller: _oldPasswordController,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: "Old Password",
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 15),
            TextField(
              keyboardType: TextInputType.number,
              controller: _newPasswordController,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: "New Password",
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 15),
            TextField(
              keyboardType: TextInputType.number,
              controller: _confirmPasswordController,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: "Confirm New Password",
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 25),
            ElevatedButton(
              onPressed: _changePassword,
              child: const Text("Change Password"),
            ),
          ],
        ),
      ),
    );
  }
}
