import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:just_audio/just_audio.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'api.dart';
import 'admob_banner.dart';

import 'package:url_launcher/url_launcher.dart';

const gold = Color(0xFFF5C456);
const green = Color(0xFF83D6A5);
const surface = Color(0xFF1B211C);
const directCheckout =
    String.fromEnvironment('CHECKOUT_CHANNEL', defaultValue: 'store') ==
        'direct';
const genres = [
  'All',
  'Afrobeats',
  'Dancehall',
  'Highlife',
  'Amapiano',
  'Hip Hop',
  'Reggae',
];
String money(dynamic cents) =>
    'GHS ${((cents as num? ?? 0) / 100).toStringAsFixed(2)}';
String text(dynamic value) => value?.toString() ?? '';
List<Map<String, dynamic>> maps(dynamic rows) =>
    (rows as List).map((r) => Map<String, dynamic>.from(r as Map)).toList();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await MobileAds.instance.initialize();
  runApp(const GrinoBeatsApp());
}

class GrinoBeatsApp extends StatelessWidget {
  const GrinoBeatsApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'GrinoBeats',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          useMaterial3: true,
          scaffoldBackgroundColor: const Color(0xFF111512),
          colorScheme: ColorScheme.fromSeed(
            seedColor: gold,
            brightness: Brightness.dark,
            primary: gold,
            surface: surface,
          ),
          appBarTheme: const AppBarTheme(backgroundColor: Color(0xFF111512)),
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: const Color(0xFF151B16),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
          filledButtonTheme: FilledButtonThemeData(
            style: FilledButton.styleFrom(
              backgroundColor: gold,
              foregroundColor: const Color(0xFF182016),
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
            ),
          ),
        ),
        home: const Home(),
      );
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  final api = Api();
  final audio = AudioPlayer();
  final search = TextEditingController();
  String page = 'Discover', genre = 'All', playing = '', playingId = '';
  bool loading = true, working = false;
  String? error;
  List<Map<String, dynamic>> rows = [];
  Map<String, dynamic> dashboard = {};
  int loadEpoch = 0, bootEpoch = 0;

  @override
  void initState() {
    super.initState();
    boot();
  }

  Future<void> serverSettings() async {
    final controller = TextEditingController(text: api.base);
    final value = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Connect your test server'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Enter the backend address. For a physical phone on your Wi-Fi, use your computer’s LAN address. Changing servers signs you out.',
            ),
            const SizedBox(height: 16),
            TextField(
              controller: controller,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'Backend origin',
                hintText: 'http://192.168.1.10:8000',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, controller.text),
            child: const Text('Connect'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value != null) {
      try {
        await audio.stop();
        await api.changeServer(value);
        if (!mounted) return;
        setState(() {
          page = 'Discover';
          playing = '';
          playingId = '';
        });
        await boot();
      } catch (e) {
        notice(e.toString());
      }
    }
  }

  Future<void> boot() async {
    final epoch = ++bootEpoch;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      await api.init();
      if (mounted && epoch == bootEpoch) {
        await load();
      }
    } catch (e) {
      if (mounted && epoch == bootEpoch) {
        setState(() {
          error = e.toString();
          loading = false;
        });
      }
    }
  }

  @override
  void dispose() {
    audio.dispose();
    api.dispose();
    search.dispose();
    super.dispose();
  }

  void notice(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> act(Future<void> Function() task) async {
    if (working) return;
    setState(() => working = true);
    try {
      await task();
    } catch (e) {
      notice(e.toString());
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> load() async {
    final epoch = ++loadEpoch;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      List<Map<String, dynamic>> next = [];
      Map<String, dynamic> stats = {};
      if (page == 'Discover') {
        next = maps(
          await api.call(
            'GET',
            '/beats?q=${Uri.encodeQueryComponent(search.text)}&genre=${Uri.encodeQueryComponent(genre == 'All' ? '' : genre)}',
          ),
        );
      } else if (api.user != null && page == 'Favourites') {
        next = maps(await api.call('GET', '/favourites'));
      } else if (api.user != null && page == 'Library') {
        next = maps(await api.call('GET', '/orders'));
      } else if (api.user?['producer'] == 1 && page == 'My Beats') {
        next = maps(await api.call('GET', '/producer/beats'));
      } else if (api.user?['producer'] == 1 && page == 'Dashboard') {
        stats = Map<String, dynamic>.from(
          await api.call('GET', '/producer/dashboard') as Map,
        );
      }
      if (mounted && epoch == loadEpoch) {
        setState(() {
          rows = next;
          dashboard = stats;
          loading = false;
        });
      }
    } catch (e) {
      if (mounted && epoch == loadEpoch) {
        setState(() {
          error = e.toString();
          loading = false;
        });
      }
    }
  }

  void go(String target) {
    Navigator.of(context).maybePop();
    setState(() => page = target);
    load();
  }

  Future<bool> needLogin() async {
    if (api.user != null) return true;
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => AuthScreen(api: api)));
    if (mounted) setState(() {});
    return api.user != null;
  }

  Future<bool> confirm(String title, String message) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Confirm'),
            ),
          ],
        ),
      ) ??
      false;
  Future<String?> prompt(String title) async {
    final controller = TextEditingController();
    final answer = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          maxLines: 4,
          maxLength: 2000,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, controller.text),
            child: const Text('Submit'),
          ),
        ],
      ),
    );
    controller.dispose();
    return answer;
  }

  Future<void> play(Map<String, dynamic> beat) async {
    try {
      if (playingId != beat['id']) {
        await audio.setUrl(api.uri('/media/${beat['id']}/preview').toString());
        if (!mounted) return;
        setState(() {
          playing = text(beat['title']);
          playingId = text(beat['id']);
        });
      }
      if (audio.processingState == ProcessingState.completed) {
        await audio.seek(Duration.zero);
      }
      unawaited(audio.play());
    } catch (_) {
      notice('This preview is unavailable or currently reserved.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image(
              image: AssetImage('assets/icon.png'),
              width: 28,
              height: 28,
            ),
            SizedBox(width: 7),
            Text('GrinoBeats', style: TextStyle(fontWeight: FontWeight.w800)),
          ],
        ),
        actions: [
          if (!kReleaseMode)
            IconButton(
              onPressed: serverSettings,
              icon: const Icon(Icons.dns_outlined),
              tooltip: 'Connect test server',
            ),
          if (working)
            const Padding(
              padding: EdgeInsets.all(16),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          IconButton(
            onPressed: load,
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
          ),
        ],
      ),
      drawer: Drawer(
        child: SafeArea(
          child: ListView(
            children: [
              const Padding(
                padding: EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'GrinoBeats',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                        color: gold,
                      ),
                    ),
                    Text('by GrinoMusic', style: TextStyle(color: green)),
                  ],
                ),
              ),
              ...[
                'Discover',
                'Favourites',
                'Library',
                if (api.user?['producer'] == 1) ...[
                  'Dashboard',
                  'My Beats',
                  'Upload',
                ],
                'Account',
              ].map(
                (name) => ListTile(
                  selected: page == name,
                  title: Text(name),
                  onTap: () => go(name),
                ),
              ),
            ],
          ),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (api.config['demo'] == true)
              Container(
                width: double.infinity,
                color: const Color(0xFF3A301C),
                padding: const EdgeInsets.all(9),
                child: const Text(
                  'DEMO MODE · No real money is charged.',
                  textAlign: TextAlign.center,
                ),
              ),
            Expanded(
              child: loading
                  ? const Center(child: CircularProgressIndicator())
                  : error != null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(error!, textAlign: TextAlign.center),
                                const SizedBox(height: 14),
                                FilledButton(
                                  onPressed: boot,
                                  child: const Text('Try again'),
                                ),
                              ],
                            ),
                          ),
                        )
                      : RefreshIndicator(onRefresh: load, child: pageBody()),
            ),
            const GrinoBeatsAdBanner(),
            if (playing.isNotEmpty) playerBar(),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: [
          'Discover',
          'Favourites',
          'Library',
          'Account',
        ].indexOf(page).clamp(0, 3).toInt(),
        onDestinationSelected: (i) {
          setState(
            () => page = ['Discover', 'Favourites', 'Library', 'Account'][i],
          );
          load();
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.explore_outlined),
            label: 'Discover',
          ),
          NavigationDestination(
            icon: Icon(Icons.favorite_border),
            label: 'Favourites',
          ),
          NavigationDestination(
            icon: Icon(Icons.library_music_outlined),
            label: 'Library',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            label: 'Account',
          ),
        ],
      ),
    );
  }

  Widget pageBody() {
    if (page == 'Discover' || page == 'Favourites') return catalogue();
    if (page == 'Account') return account();
    if (api.user == null) {
      return scroll([
        const SizedBox(height: 70),
        const Text(
          'Sign in to access your account.',
          textAlign: TextAlign.center,
        ),
        FilledButton(
          onPressed: () async {
            if (await needLogin()) load();
          },
          child: const Text('Sign in / Register'),
        ),
      ]);
    }
    if (page == 'Library') return library();
    if (page == 'Dashboard') return producerDashboard();
    if (page == 'My Beats') return producerBeats();
    if (page == 'Upload') {
      return BeatEditor(
        api: api,
        onSaved: () {
          setState(() => page = 'My Beats');
          load();
        },
      );
    }
    return const SizedBox.shrink();
  }

  Widget scroll(List<Widget> children) => ListView(
        padding: const EdgeInsets.all(20),
        physics: const AlwaysScrollableScrollPhysics(),
        children: children,
      );
  Widget title(String value) => Padding(
        padding: const EdgeInsets.only(bottom: 16, top: 8),
        child: Text(
          value,
          style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
        ),
      );
  Widget panel(Widget child) => Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFF334035)),
        ),
        child: child,
      );
  Widget status(dynamic value) => Text(
        text(value).replaceAll('_', ' ').toUpperCase(),
        style: const TextStyle(fontSize: 11, color: green, letterSpacing: 1),
      );
  Widget artwork(Map<String, dynamic> b, {double? height}) => SizedBox(
        height: height,
        child: AspectRatio(
          aspectRatio: 1,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: b['has_artwork'] == true
                ? Image.network(
                    api.uri('/media/${b['id']}/artwork').toString(),
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => artFallback(b),
                  )
                : artFallback(b),
          ),
        ),
      );
  Widget artFallback(Map<String, dynamic> b) => Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF78603B), Color(0xFF254433), Color(0xFF121B15)],
          ),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            const Icon(Icons.album, size: 135, color: Color(0x4483D6A5)),
            Padding(
              padding: const EdgeInsets.all(18),
              child: Text(
                text(b['title']).toUpperCase(),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontWeight: FontWeight.w900,
                  fontSize: 22,
                  letterSpacing: 2,
                ),
              ),
            ),
          ],
        ),
      );
  Widget catalogue() {
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (page == 'Discover') ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      gradient: const LinearGradient(
                        colors: [Color(0xFF24412D), Color(0xFF28291B)],
                      ),
                    ),
                    child: const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'EXCLUSIVE SOUND. ORIGINAL YOU.',
                          style: TextStyle(
                            color: green,
                            fontSize: 10,
                            letterSpacing: 2,
                          ),
                        ),
                        SizedBox(height: 16),
                        Text(
                          'Your next hit\nstarts here.',
                          style: TextStyle(
                            fontSize: 40,
                            height: 1.1,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        SizedBox(height: 16),
                        Text(
                          'Discover your sound. Support independent producers.',
                          style: TextStyle(color: Color(0xFFCAD5C6)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  _grinoMusicPromotion(),
                  const SizedBox(height: 20),
                  TextField(
                    controller: search,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => load(),
                    decoration: InputDecoration(
                      hintText: 'Search beats or producers',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.arrow_forward),
                        onPressed: load,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 43,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: genres.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (_, i) => ChoiceChip(
                        label: Text(genres[i]),
                        selected: genre == genres[i],
                        onSelected: (_) {
                          setState(() => genre = genres[i]);
                          load();
                        },
                      ),
                    ),
                  ),
                ],
                title(
                  page == 'Favourites'
                      ? 'Your favourites'
                      : 'Find your next sound',
                ),
                if (rows.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 40),
                    child: Text(
                      page == 'Favourites' && api.user == null
                          ? 'Sign in to save your favourite beats.'
                          : 'No beats found. Producers can upload from their dashboard.',
                      style: const TextStyle(color: Colors.white60),
                    ),
                  ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 30),
          sliver: SliverLayoutBuilder(
            builder: (_, constraints) {
              final width = constraints.crossAxisExtent;
              final count = width > 900
                  ? 4
                  : width > 600
                      ? 3
                      : width < 310
                          ? 1
                          : 2;
              return SliverGrid(
                delegate: SliverChildBuilderDelegate(
                  (_, i) => beatCard(rows[i]),
                  childCount: rows.length,
                ),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: count,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  mainAxisExtent: width / count + 163,
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _grinoMusicPromotion() => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: const Color(0xFF18251B),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFF3C6144)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.music_note, color: green, size: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'More for your music',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Stream, monetise and sell your finished music on GrinoMusic.',
                    style: TextStyle(color: Colors.white70),
                  ),
                  const SizedBox(height: 10),
                  TextButton(
                    onPressed: () async {
                      final url = text(api.config['grinomusic_url']);
                      if (url.isNotEmpty) {
                        await launchUrl(Uri.parse(url),
                            mode: LaunchMode.externalApplication);
                      }
                    },
                    child: const Text('Visit GrinoMusic'),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  Widget beatCard(Map<String, dynamic> b) => Container(
        decoration: BoxDecoration(
          color: surface,
          border: Border.all(color: const Color(0xFF334035)),
          borderRadius: BorderRadius.circular(14),
        ),
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: InkWell(
                onTap: () => play(b),
                child: Stack(
                  alignment: Alignment.bottomRight,
                  children: [
                    SizedBox.expand(child: artwork(b)),
                    Container(
                      margin: const EdgeInsets.all(6),
                      decoration: const BoxDecoration(
                        color: Color(0xDD17211B),
                        shape: BoxShape.circle,
                      ),
                      child: const Padding(
                        padding: EdgeInsets.all(8),
                        child: Icon(Icons.play_arrow, color: gold),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            status(b['status'] == 'sold' ? 'sold' : 'exclusive'),
            Text(
              text(b['title']),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
            ),
            Text(
              '${b['genre']} · ${b['bpm']} BPM',
              style: const TextStyle(color: Colors.white54, fontSize: 11),
            ),
            Text(
              money(b['price']),
              style: const TextStyle(color: gold, fontWeight: FontWeight.w800),
            ),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () => openBeat(b),
                child: const Text('View beat'),
              ),
            ),
          ],
        ),
      );
  Widget playerBar() => Container(
        color: const Color(0xFF28382B),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Icon(Icons.graphic_eq, color: gold),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    playing,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                StreamBuilder<PlayerState>(
                  stream: audio.playerStateStream,
                  builder: (_, snapshot) => IconButton(
                    tooltip: 'Play or pause',
                    onPressed: () {
                      if (audio.playing) {
                        audio.pause();
                      } else {
                        if (audio.processingState ==
                            ProcessingState.completed) {
                          audio.seek(Duration.zero);
                        }
                        unawaited(audio.play());
                      }
                    },
                    icon: Icon(
                      snapshot.data?.playing == true
                          ? Icons.pause
                          : Icons.play_arrow,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Close player',
                  onPressed: () {
                    audio.pause();
                    setState(() {
                      playing = '';
                    });
                  },
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            StreamBuilder<Duration>(
              stream: audio.positionStream,
              builder: (_, snapshot) {
                final end = audio.duration?.inMilliseconds ?? 0;
                final pos = (snapshot.data?.inMilliseconds ?? 0).clamp(0, end);
                return SizedBox(
                  height: 20,
                  child: Slider(
                    value: pos.toDouble(),
                    max: end > 0 ? end.toDouble() : 1,
                    onChanged: (value) =>
                        audio.seek(Duration(milliseconds: value.toInt())),
                  ),
                );
              },
            ),
          ],
        ),
      );

  Future<void> openBeat(Map<String, dynamic> b) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (detailContext) => Scaffold(
          appBar: AppBar(title: Text(text(b['title']))),
          body: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Center(child: artwork(b, height: 260)),
              const SizedBox(height: 20),
              status(b['status']),
              title(text(b['title'])),
              Text(
                '${b['producer_name']} · ${b['genre']} · ${b['bpm']} BPM · ${b['musical_key']}',
              ),
              const SizedBox(height: 16),
              Text(text(b['description'])),
              const SizedBox(height: 16),
              Text(
                money(b['price']),
                style: const TextStyle(
                  fontSize: 30,
                  color: gold,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Text('Includes WAV master and purchase licence.'),
              const SizedBox(height: 16),
              Text(
                'Rights disclosures: ${text(b['disclosures']).isEmpty ? 'None declared' : b['disclosures']}',
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: () => play(b),
                icon: const Icon(Icons.play_arrow),
                label: const Text('Listen to tagged preview'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  if (await needLogin()) {
                    try {
                      final r = await api.call(
                        'POST',
                        '/favourites/${b['id']}',
                      ) as Map;
                      notice(
                        r['saved'] == true
                            ? 'Saved to favourites'
                            : 'Removed from favourites',
                      );
                    } catch (e) {
                      notice(e.toString());
                    }
                  }
                },
                icon: const Icon(Icons.favorite_border),
                label: const Text('Save / remove favourite'),
              ),
              const SizedBox(height: 16),
              if (api.config['demo'] == true &&
                  !kReleaseMode &&
                  b['status'] != 'sold')
                FilledButton(
                  onPressed: () => act(() async {
                    if (!await needLogin()) return;
                    if (!await confirm(
                      'Exclusive licence',
                      text(api.config['licence']),
                    )) {
                      return;
                    }
                    final order = await api.call('POST', '/checkout', {
                      'beat_id': b['id'],
                      'accept_licence': true,
                      'channel': 'web',
                    }) as Map;
                    await api.call('POST', '/orders/${order['id']}/demo-pay');
                    notice('Demo purchase completed. Open Library.');
                    if (detailContext.mounted) Navigator.pop(detailContext);
                    setState(() => page = 'Library');
                    await load();
                  }),
                  child: const Text('Simulate purchase (development only)'),
                )
              else if (directCheckout &&
                  defaultTargetPlatform == TargetPlatform.android &&
                  api.config['mobile_checkout'] == true &&
                  b['status'] != 'sold')
                FilledButton(
                  onPressed: () => act(() async {
                    if (!await needLogin()) return;
                    if (!await confirm(
                      'Exclusive licence',
                      text(api.config['licence']),
                    )) {
                      return;
                    }
                    final order = await api.call('POST', '/checkout', {
                      'beat_id': b['id'],
                      'accept_licence': true,
                      'channel': 'direct',
                    }) as Map;
                    final destination = order['checkout_url'] as String?;
                    if (destination == null) {
                      notice('Open your Library to review this order.');
                      return;
                    }
                    if (!await launchUrl(
                      Uri.parse(destination),
                      mode: LaunchMode.externalApplication,
                    )) {
                      throw ApiException(
                        'Could not open payment. Your order is retained in Library.',
                      );
                    }
                  }),
                  child: const Text('Buy exclusive'),
                )
              else
                panel(
                  const Text(
                    'Purchasing is not available in this mobile release. You can browse previews, manage your producer account and access completed purchases.',
                  ),
                ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => act(() async {
                  if (!await needLogin()) return;
                  final reason = await prompt(
                    'Report a rights or listing issue',
                  );
                  if (reason != null && reason.length >= 10) {
                    await api.call('POST', '/reports', {
                      'beat_id': b['id'],
                      'reason': reason,
                    });
                    notice('Report submitted');
                  }
                }),
                child: const Text('Report this beat'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget account() {
    final u = api.user;
    if (u == null) {
      return scroll([
        title('Welcome to GrinoBeats'),
        const Text(
          'Find your next sound or start selling your own original beats.',
        ),
        const SizedBox(height: 25),
        FilledButton(
          onPressed: () async {
            if (await needLogin()) load();
          },
          child: const Text('Sign in / Create account'),
        ),
      ]);
    }
    return scroll([
      title('Your account'),
      panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _profileAvatar(u),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    text(u['name']),
                    style: const TextStyle(
                        fontSize: 24, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            Text(text(u['email'])),
            if (text(u['location']).isNotEmpty) ...[
              const SizedBox(height: 6),
              Text('Location shared: ${u['location']}'),
            ],
            const SizedBox(height: 12),
            Text(
              u['producer'] == 1
                  ? 'Producer · ${u['approved'] == 1 ? 'Approved' : 'Awaiting admin approval'}'
                  : 'Artist / buyer',
            ),
            const SizedBox(height: 20),
            if (u['producer'] == 1) ...[
              FilledButton(
                onPressed: () {
                  setState(() => page = 'Dashboard');
                  load();
                },
                child: const Text('Producer dashboard'),
              ),
              TextButton(
                onPressed: () {
                  setState(() => page = 'Upload');
                  load();
                },
                child: const Text('Upload a beat'),
              ),
            ] else
              FilledButton(
                onPressed: () => act(() async {
                  if (!await confirm(
                    'Become a producer',
                    'I control my uploads, will disclose samples and previous licences, and will honour exclusive listings.',
                  )) {
                    return;
                  }
                  await api.call('POST', '/me/producer', {
                    'action': 'accept_rights',
                  });
                  api.user = Map<String, dynamic>.from(
                    await api.call('GET', '/me') as Map,
                  );
                  setState(() => page = 'Dashboard');
                  await load();
                }),
                child: const Text('Become a producer'),
              ),
            TextButton(
              onPressed: () => act(() async {
                await api.logout();
                setState(() => page = 'Discover');
                await load();
              }),
              child: const Text('Sign out'),
            ),
          ],
        ),
      ),
      panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Privacy & account deletion',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            const Text(
              'Your account email, uploads, purchases, reports and payout instructions are stored by GrinoBeats. Payment providers process payment details. Account deletion removes your login and unpublishes unsold beats. Transaction records remain for accounting and disputes.',
            ),
            TextButton(
              onPressed: () => act(() async {
                if (!await confirm(
                  'Delete account permanently?',
                  'Your login will be removed and unsold listings unpublished. Transaction records are retained. Pending orders must be resolved first.',
                )) {
                  return;
                }
                await api.call('POST', '/me/delete', {'action': 'delete'});
                await api.clear();
                setState(() => page = 'Discover');
                await load();
              }),
              child: const Text(
                'Delete my account',
                style: TextStyle(color: Colors.redAccent),
              ),
            ),
          ],
        ),
      ),
      panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'GrinoMusic services',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(
              'Use the main GrinoMusic platform to stream, monetise and sell your finished music.',
            ),
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: () => _openConfigUrl('grinomusic_url'),
                  child: const Text('Open GrinoMusic'),
                ),
                TextButton(
                  onPressed: () => _openConfigUrl('grinomusic_privacy_url'),
                  child: const Text('Privacy'),
                ),
                TextButton(
                  onPressed: () => _openConfigUrl('grinomusic_deletion_url'),
                  child: const Text('Deletion request'),
                ),
              ],
            ),
          ],
        ),
      ),
      if (u['admin'] == 1)
        const Text(
          'Administration is available in the secured web console using this account.',
        ),
    ]);
  }

  Widget _profileAvatar(Map<String, dynamic> u) {
    final path = text(u['profile_image_url']);
    return CircleAvatar(
      radius: 28,
      backgroundImage:
          path.isEmpty ? null : NetworkImage(api.uri(path).toString()),
      child: path.isEmpty ? const Icon(Icons.person_outline, size: 28) : null,
    );
  }

  Future<void> _openConfigUrl(String key) async {
    final value = text(api.config[key]);
    if (value.isNotEmpty) {
      await launchUrl(Uri.parse(value), mode: LaunchMode.externalApplication);
    }
  }

  Widget library() => scroll([
        title('Your library'),
        const Text(
            'Original files and licences from your completed purchases.'),
        const SizedBox(height: 20),
        if (rows.isEmpty) const Text('No purchases yet.'),
        ...rows.map(
          (o) => panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                status(o['status']),
                title(text(o['title'])),
                Text('${money(o['amount'])} · ${o['producer_name']}'),
                const SizedBox(height: 14),
                if (o['status'] == 'paid') ...[
                  FilledButton.icon(
                    onPressed: working
                        ? null
                        : () => act(() async {
                              final bytes = await api.download(text(o['id']));
                              await FilePicker.platform.saveFile(
                                dialogTitle: 'Save your beat',
                                fileName: 'GrinoBeats-${o['id']}.wav',
                                type: FileType.custom,
                                allowedExtensions: ['wav'],
                                bytes: bytes,
                              );
                              notice('Save dialog completed.');
                            }),
                    icon: const Icon(Icons.download),
                    label: const Text('Save WAV master'),
                  ),
                  TextButton(
                    onPressed: () => act(() async {
                      final result = await api.call(
                        'GET',
                        '/orders/${o['id']}/licence',
                      ) as Map;
                      if (!mounted) return;
                      await Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              LicenceScreen(licence: text(result['text'])),
                        ),
                      );
                    }),
                    child: const Text('Read / copy licence'),
                  ),
                  TextButton.icon(
                    onPressed: working
                        ? null
                        : () => act(() async {
                              final bytes = await api.download(
                                text(o['id']),
                                pdf: true,
                              );
                              await FilePicker.platform.saveFile(
                                dialogTitle: 'Save purchase licence',
                                fileName: 'GrinoBeats-${o['id']}.pdf',
                                type: FileType.custom,
                                allowedExtensions: ['pdf'],
                                bytes: bytes,
                              );
                            }),
                    icon: const Icon(Icons.picture_as_pdf),
                    label: const Text('Save licence PDF'),
                  ),
                ] else ...[
                  Text('Order reference: ${o['id']}'),
                  if (directCheckout &&
                      defaultTargetPlatform == TargetPlatform.android &&
                      api.config['mobile_checkout'] == true &&
                      o['checkout_url'] != null &&
                      ['pending', 'initializing'].contains(o['status']))
                    TextButton(
                      onPressed: () => act(() async {
                        await launchUrl(
                          Uri.parse(text(o['checkout_url'])),
                          mode: LaunchMode.externalApplication,
                        );
                      }),
                      child: const Text('Continue payment'),
                    ),
                  if (o['provider'] == 'paystack')
                    TextButton(
                      onPressed: () => act(() async {
                        final r = await api.call(
                          'POST',
                          '/orders/${o['id']}/verify',
                        ) as Map;
                        notice('Payment: ${r['status']}');
                        await load();
                      }),
                      child: const Text('Check payment status'),
                    ),
                ],
              ],
            ),
          ),
        ),
      ]);
  Widget producerDashboard() => scroll([
        title('Your producer dashboard'),
        ...[
          ('Total sales', money(dashboard['total_sales'])),
          ('Available earnings', money(dashboard['available'])),
          ('Pending earnings', money(dashboard['pending'])),
          ('Published beats', text(dashboard['live_beats'])),
        ].map(
          (v) => panel(
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(child: Text(v.$1)),
                Text(
                  v.$2,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: gold,
                    fontSize: 22,
                  ),
                ),
              ],
            ),
          ),
        ),
        FilledButton.icon(
          onPressed: () {
            setState(() => page = 'Upload');
            load();
          },
          icon: const Icon(Icons.add),
          label: const Text('Upload a beat'),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: () => requestPayout(),
          child: const Text('Request payout'),
        ),
        title('Sales'),
        ...maps(dashboard['sales'] ?? []).map(
          (s) => ListTile(
            title: Text(text(s['title'])),
            subtitle: status(s['status']),
            trailing: Text(money(s['amount'])),
          ),
        ),
        title('Withdrawals'),
        ...maps(dashboard['payouts'] ?? []).map(
          (p) => ListTile(
            title: Text(money(p['amount'])),
            subtitle: Text('${p['status']} · ${p['reference']}'),
          ),
        ),
      ]);
  Future<void> requestPayout() async {
    final amount = TextEditingController(), details = TextEditingController();
    final key = GlobalKey<FormState>();
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Request payout'),
        content: SingleChildScrollView(
          child: Form(
            key: key,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: amount,
                  decoration: const InputDecoration(labelText: 'Amount (GHS)'),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  validator: (s) => (double.tryParse(s ?? '') ?? 0) >= 1
                      ? null
                      : 'Enter at least GHS 1',
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: details,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'Bank/Mobile Money details and holder',
                  ),
                  validator: (s) => (s?.length ?? 0) >= 10
                      ? null
                      : 'Provide complete payout instructions',
                ),
                const SizedBox(height: 12),
                const Text(
                  'Admin reviews and sends payouts manually. Your requested amount is reserved.',
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (key.currentState!.validate()) {
                Navigator.pop(c, {
                  'amount': (double.parse(amount.text) * 100).round(),
                  'details': details.text,
                });
              }
            },
            child: const Text('Request'),
          ),
        ],
      ),
    );
    amount.dispose();
    details.dispose();
    if (result != null) {
      await act(() async {
        await api.call('POST', '/producer/payouts', result);
        notice('Payout request submitted');
        await load();
      });
    }
  }

  Widget producerBeats() => scroll([
        title('Your beats'),
        FilledButton(
          onPressed: () {
            setState(() => page = 'Upload');
            load();
          },
          child: const Text('Upload beat'),
        ),
        const SizedBox(height: 20),
        if (rows.isEmpty) const Text('Upload your first original beat.'),
        ...rows.map(
          (b) => panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  text(b['title']),
                  style: const TextStyle(
                      fontSize: 21, fontWeight: FontWeight.bold),
                ),
                status(b['status']),
                Text(money(b['price'])),
                if (text(b['error']).isNotEmpty)
                  Text(
                    text(b['error']),
                    style: const TextStyle(color: Colors.redAccent),
                  ),
                Wrap(
                  spacing: 10,
                  children: [
                    if (!['sold', 'reserved', 'processing']
                        .contains(b['status']))
                      TextButton(
                        onPressed: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => Scaffold(
                                appBar: AppBar(title: const Text('Edit beat')),
                                body: BeatEditor(
                                  api: api,
                                  beat: b,
                                  onSaved: () => Navigator.pop(context),
                                ),
                              ),
                            ),
                          );
                          load();
                        },
                        child: const Text('Edit'),
                      ),
                    if (b['has_preview'] == true &&
                        ['draft', 'rejected'].contains(b['status']))
                      TextButton(
                        onPressed: () => act(() async {
                          await api.call(
                            'POST',
                            '/producer/beats/${b['id']}/submit',
                          );
                          notice('Submitted for moderation');
                          await load();
                        }),
                        child: const Text('Submit for review'),
                      ),
                    if (b['status'] == 'published')
                      TextButton(
                        onPressed: () => act(() async {
                          await api.call(
                            'POST',
                            '/producer/beats/${b['id']}/unpublish',
                          );
                          await load();
                        }),
                        child: const Text('Unpublish'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ]);
}

class AuthScreen extends StatefulWidget {
  final Api api;
  const AuthScreen({super.key, required this.api});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final form = GlobalKey<FormState>();
  final email = TextEditingController(),
      password = TextEditingController(),
      name = TextEditingController(),
      location = TextEditingController();
  bool register = false, producer = false, terms = false, busy = false;
  bool shareLocation = false;
  PlatformFile? profileImage;
  String? error;
  @override
  void dispose() {
    email.dispose();
    password.dispose();
    name.dispose();
    location.dispose();
    super.dispose();
  }

  Future<void> pickProfileImage() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png'],
      );
      if (result != null && mounted) {
        setState(() => profileImage = result.files.single);
      }
    } catch (e) {
      if (mounted) setState(() => error = 'Could not pick profile image: $e');
    }
  }

  Future<void> submit() async {
    if (!form.currentState!.validate()) return;
    if (register && !terms) {
      setState(() => error = 'Accept the terms to continue.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.api.signIn({
        'email': email.text.trim(),
        'password': password.text,
        if (register) ...{
          'name': name.text.trim(),
          'producer': producer,
          'accept_terms': terms,
          'location': location.text.trim(),
          'share_location': shareLocation,
        },
      }, register: register);
      if (register && profileImage != null) {
        try {
          await widget.api.uploadProfileImage(profileImage!);
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                  content:
                      Text('Account created. Profile image was not saved: $e')),
            );
          }
        }
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('GrinoBeats')),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                const Image(
                  image: AssetImage('assets/icon.png'),
                  width: 82,
                  height: 82,
                ),
                const SizedBox(height: 25),
                Text(
                  register ? 'Create your account' : 'Welcome back',
                  style: const TextStyle(
                      fontSize: 30, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 24),
                Form(
                  key: form,
                  child: Column(
                    children: [
                      if (register) ...[
                        TextFormField(
                          controller: name,
                          decoration: const InputDecoration(
                            labelText: 'Display name',
                          ),
                          maxLength: 80,
                          validator: (v) => (v?.trim().length ?? 0) >= 2
                              ? null
                              : 'Enter your name',
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: location,
                          decoration: const InputDecoration(
                            labelText: 'Location (optional)',
                            hintText: 'City or region, not your exact address',
                          ),
                          maxLength: 160,
                        ),
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text(
                              'Share this location on my producer profile'),
                          subtitle: const Text(
                              'Use a city or region only; never enter a private address.'),
                          value: shareLocation,
                          onChanged: (v) =>
                              setState(() => shareLocation = v ?? false),
                        ),
                        OutlinedButton.icon(
                          onPressed: busy ? null : pickProfileImage,
                          icon: const Icon(Icons.add_a_photo_outlined),
                          label: Text(profileImage?.name ??
                              'Add profile image (optional)'),
                        ),
                        const SizedBox(height: 12),
                      ],
                      TextFormField(
                        controller: email,
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.email],
                        decoration: const InputDecoration(labelText: 'Email'),
                        validator: (v) => RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                                .hasMatch(v ?? '')
                            ? null
                            : 'Enter a valid email',
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: password,
                        obscureText: true,
                        maxLength: 200,
                        decoration: const InputDecoration(
                          labelText: 'Password (10+ characters)',
                        ),
                        validator: (v) => (v?.length ?? 0) >= 10
                            ? null
                            : 'Use at least 10 characters',
                      ),
                      if (register) ...[
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('I want to sell beats'),
                          value: producer,
                          onChanged: (v) =>
                              setState(() => producer = v ?? false),
                        ),
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text(
                            'I accept the terms and privacy information',
                          ),
                          value: terms,
                          onChanged: (v) => setState(() => terms = v ?? false),
                        ),
                        TextButton(
                          onPressed: () => showDialog<void>(
                            context: context,
                            builder: (c) => AlertDialog(
                              title: const Text('Terms & privacy'),
                              content: SingleChildScrollView(
                                child: Text(
                                  '${widget.api.config['licence']}\n\nYour email, uploads, transaction records and payout instructions are stored to provide the service. You can delete your account in Account settings; accounting records may be retained. Producers must own their uploads, disclose prior licences and honour exclusive sales.',
                                ),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(c),
                                  child: const Text('Close'),
                                ),
                              ],
                            ),
                          ),
                          child: const Text('Read terms and privacy'),
                        ),
                      ],
                      if (error != null)
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(
                            error!,
                            style: const TextStyle(color: Colors.redAccent),
                          ),
                        ),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: busy ? null : submit,
                          child: Text(
                            busy
                                ? 'Please wait…'
                                : register
                                    ? 'Create account'
                                    : 'Sign in',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () => setState(() {
                            register = !register;
                            error = null;
                          }),
                  child: Text(
                    register
                        ? 'Already registered? Sign in'
                        : 'New here? Register',
                  ),
                ),
                if (!register)
                  TextButton(
                    onPressed: busy
                        ? null
                        : () async {
                            setState(() => busy = true);
                            try {
                              final result = await widget.api.call(
                                'POST',
                                '/auth/reset-request',
                                {'email': email.text},
                              ) as Map;
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                      content: Text(text(result['message']))),
                                );
                              }
                            } catch (e) {
                              if (mounted) setState(() => error = e.toString());
                            } finally {
                              if (mounted) setState(() => busy = false);
                            }
                          },
                    child: const Text('Send password reset email'),
                  ),
              ],
            ),
          ),
        ),
      );
}

class BeatEditor extends StatefulWidget {
  final Api api;
  final Map<String, dynamic>? beat;
  final VoidCallback onSaved;
  const BeatEditor({
    super.key,
    required this.api,
    this.beat,
    required this.onSaved,
  });
  @override
  State<BeatEditor> createState() => _BeatEditorState();
}

class _BeatEditorState extends State<BeatEditor> {
  final form = GlobalKey<FormState>();
  late final TextEditingController title,
      description,
      bpm,
      musicalKey,
      price,
      disclosures;
  String genre = 'Afrobeats', progress = '';
  String? beatId;
  bool rights = false, busy = false;
  PlatformFile? master, artwork;
  @override
  void initState() {
    super.initState();
    final b = widget.beat ?? {};
    title = TextEditingController(text: text(b['title']));
    description = TextEditingController(text: text(b['description']));
    bpm = TextEditingController(text: text(b['bpm'] ?? 100));
    musicalKey = TextEditingController(text: text(b['musical_key']));
    price = TextEditingController(
      text: b['price'] == null
          ? '300'
          : ((b['price'] as num) / 100).toStringAsFixed(2),
    );
    disclosures = TextEditingController(text: text(b['disclosures']));
    genre = text(b['genre'] ?? 'Afrobeats');
    rights = b['rights'] == 1;
    beatId = b['id'] as String?;
  }

  @override
  void dispose() {
    for (final c in [title, description, bpm, musicalKey, price, disclosures]) {
      c.dispose();
    }
    super.dispose();
  }

  void updateProgress(String value) {
    if (mounted) setState(() => progress = value);
  }

  Future<void> pick(bool isMaster) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: isMaster ? ['wav'] : ['jpg', 'jpeg', 'png'],
      );
      if (result != null && mounted) {
        setState(() {
          if (isMaster) {
            master = result.files.single;
          } else {
            artwork = result.files.single;
          }
        });
      }
    } catch (e) {
      updateProgress('Could not pick file: $e');
    }
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    if (!rights) {
      updateProgress('Confirm your exclusive listing rights first.');
      return;
    }
    if (beatId == null && master == null) {
      updateProgress('Select a WAV master.');
      return;
    }
    final limit = (widget.api.config['max_upload_mb'] as num? ?? 100).toInt() *
        1024 *
        1024;
    if (master != null && master!.size > limit) {
      updateProgress('Master exceeds the server upload limit.');
      return;
    }
    setState(() => busy = true);
    try {
      updateProgress('Saving beat…');
      final body = {
        'title': title.text.trim(),
        'description': description.text.trim(),
        'genre': genre,
        'bpm': int.parse(bpm.text),
        'musical_key': musicalKey.text.trim(),
        'price': (double.parse(price.text) * 100).round(),
        'rights': rights,
        'disclosures': disclosures.text.trim(),
      };
      if (beatId == null) {
        final result =
            await widget.api.call('POST', '/producer/beats', body) as Map;
        beatId = result['id'] as String;
      } else {
        await widget.api.call('PUT', '/producer/beats/$beatId', body);
      }
      if (artwork != null) {
        updateProgress('Uploading artwork…');
        await widget.api.upload(beatId!, 'artwork', artwork!);
        artwork = null;
      }
      if (master != null) {
        updateProgress('Uploading master…');
        await widget.api.upload(beatId!, 'master', master!);
        master = null;
      }
      updateProgress('Generating spoken-tag preview…');
      var completed = false;
      for (var i = 0; i < 90; i++) {
        final beats = maps(await widget.api.call('GET', '/producer/beats'));
        final b = beats.firstWhere((b) => b['id'] == beatId);
        if (b['status'] == 'processing_failed') {
          throw ApiException(text(b['error']));
        }
        if (b['status'] != 'processing') {
          completed = true;
          break;
        }
        await Future<void>.delayed(const Duration(seconds: 2));
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            completed
                ? 'Saved. Submit your beat for review from My Beats.'
                : 'Still processing. Refresh My Beats shortly.',
          ),
        ),
      );
      widget.onSaved();
    } catch (e) {
      updateProgress(e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.all(22),
        children: [
          const Text(
            'Upload your next hit',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          const Text(
            'PCM WAV master, 5 seconds to 15 minutes. Originals stay private; your public preview is tagged.',
          ),
          const SizedBox(height: 22),
          Form(
            key: form,
            child: Column(
              children: [
                TextFormField(
                  controller: title,
                  decoration: const InputDecoration(labelText: 'Beat title'),
                  maxLength: 100,
                  validator: (v) =>
                      (v?.trim().length ?? 0) >= 2 ? null : 'Enter a title',
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: genres.contains(genre) ? genre : 'Afrobeats',
                  decoration: const InputDecoration(labelText: 'Genre'),
                  items: genres
                      .skip(1)
                      .map((g) => DropdownMenuItem(value: g, child: Text(g)))
                      .toList(),
                  onChanged: busy ? null : (v) => setState(() => genre = v!),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: bpm,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'BPM'),
                        validator: (v) {
                          final n = int.tryParse(v ?? '') ?? 0;
                          return n >= 30 && n <= 300 ? null : '30–300';
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: musicalKey,
                        decoration: const InputDecoration(
                          labelText: 'Key, e.g. A minor',
                        ),
                        maxLength: 20,
                        validator: (v) =>
                            v?.trim().isNotEmpty == true ? null : 'Enter key',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: price,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Exclusive price (GHS)',
                  ),
                  validator: (v) {
                    final n = double.tryParse(v ?? '') ?? 0;
                    return n >= 1 && n <= 1000000
                        ? null
                        : 'Enter GHS 1–1,000,000';
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: description,
                  maxLines: 3,
                  maxLength: 3000,
                  decoration: const InputDecoration(labelText: 'Description'),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: disclosures,
                  maxLines: 3,
                  maxLength: 3000,
                  decoration: const InputDecoration(
                    labelText: 'Samples, collaborators and previous licences',
                  ),
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: busy ? null : () => pick(false),
                  icon: const Icon(Icons.image_outlined),
                  label: Text(artwork?.name ?? 'Select artwork (optional)'),
                ),
                OutlinedButton.icon(
                  onPressed: busy ? null : () => pick(true),
                  icon: const Icon(Icons.audio_file_outlined),
                  label: Text(master?.name ?? 'Select WAV master'),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: rights,
                  onChanged:
                      busy ? null : (v) => setState(() => rights = v ?? false),
                  title: const Text(
                    'I control these rights, have disclosed other rights holders, samples and prior licences, and will not sell this exclusive listing elsewhere.',
                  ),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: busy ? null : save,
                    child: Text(busy ? 'Uploading…' : 'Save & upload'),
                  ),
                ),
                if (busy)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: LinearProgressIndicator(),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Text(progress, style: const TextStyle(color: green)),
                ),
              ],
            ),
          ),
        ],
      );
}

class LicenceScreen extends StatelessWidget {
  final String licence;
  const LicenceScreen({super.key, required this.licence});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Purchase licence'),
          actions: [
            IconButton(
              tooltip: 'Copy licence',
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: licence));
                if (context.mounted) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(
                      const SnackBar(content: Text('Licence copied')));
                }
              },
              icon: const Icon(Icons.copy),
            ),
          ],
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: SelectableText(licence),
        ),
      );
}
