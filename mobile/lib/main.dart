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

const gold = Color(0xFFD79A2B);
const terracotta = Color(0xFFC4532D);
const terracottaDark = Color(0xFF9D3F24);
const green = Color(0xFF1E7656);
const forest = Color(0xFF1E5A44);
const ink = Color(0xFF2E211C);
const mutedInk = Color(0xFF75665E);
const pageBackground = Color(0xFFF7F0E7);
const surface = Color(0xFFFFFFFF);
const surfaceAlt = Color(0xFFF0E4D5);
const cardBorder = Color(0xFFE2D2C3);
const directCheckout =
    String.fromEnvironment('CHECKOUT_CHANNEL', defaultValue: 'store') ==
        'direct';
const genres = [
  'All',
  'Instrumentals',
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
  runApp(const GrinoBeatsApp());
  // Ads must never block the first frame or the landing page. This is
  // especially important on emulators and offline networks.
  unawaited(MobileAds.instance.initialize());
}

class GrinoBeatsApp extends StatelessWidget {
  const GrinoBeatsApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'GrinoBeats',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.light,
          useMaterial3: true,
          scaffoldBackgroundColor: pageBackground,
          colorScheme: ColorScheme.fromSeed(
            seedColor: terracotta,
            brightness: Brightness.light,
            primary: terracotta,
            onPrimary: Colors.white,
            onSurface: ink,
            surface: surface,
          ),
          appBarTheme: const AppBarTheme(
            toolbarHeight: 64,
            backgroundColor: surface,
            foregroundColor: ink,
            titleTextStyle: TextStyle(
              color: ink,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: surfaceAlt,
            hintStyle: const TextStyle(color: mutedInk),
            labelStyle: const TextStyle(color: mutedInk),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: cardBorder),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: cardBorder),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: terracotta, width: 2),
            ),
          ),
          filledButtonTheme: FilledButtonThemeData(
            style: FilledButton.styleFrom(
              backgroundColor: terracotta,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          navigationBarTheme: const NavigationBarThemeData(
            backgroundColor: surface,
            indicatorColor: Color(0xFFF4D9C8),
            labelTextStyle: WidgetStatePropertyAll(
              TextStyle(color: ink, fontWeight: FontWeight.w700),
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
  String? marketplaceNotice;
  List<Map<String, dynamic>> rows = [];
  List<Map<String, dynamic>> grinoMusicRows = [];
  List<Map<String, dynamic>> spotlightRows = [];
  Map<String, dynamic> dashboard = {};
  int loadEpoch = 0, bootEpoch = 0;
  bool audiencePromptShown = false;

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
      await api.init().timeout(const Duration(seconds: 12));
      if (mounted && epoch == bootEpoch) {
        // Do not hold the whole app on the splash screen while the listing
        // endpoints are slow or unavailable. The landing page is useful on
        // its own and the marketplace can populate in the background.
        setState(() {
          loading = false;
          marketplaceNotice = 'Loading marketplace…';
        });
        unawaited(load(showLoading: false));
        unawaited(maybeShowAudiencePrompt());
      }
    } catch (e) {
      if (mounted && epoch == bootEpoch) {
        setState(() {
          // Keep the marketplace landing page usable when the API is offline.
          // Listing, account, and payment actions remain unavailable until the
          // user retries with a working backend connection.
          error = null;
          loading = false;
          marketplaceNotice =
              'Could not connect to GrinoBeats. The landing page is available offline; retry when the marketplace backend is reachable.';
          rows = [];
          grinoMusicRows = [];
          spotlightRows = [];
        });
      }
    }
  }

  Future<void> maybeShowAudiencePrompt() async {
    if (!mounted) return;
    final seen = await api.storage.read(key: 'grinobeats_audience_prompt_seen');
    if (audiencePromptShown || !mounted) return;

    Map<String, dynamic> settings = {
      'enabled': true,
      'title': 'Welcome to GrinoBeats',
      'message':
          'Are you looking for beats to buy, or do you produce beats to sell?',
      'producer_guide':
          'Create a producer account to upload original beats, submit them for review and receive earnings from sales.',
      'frequency': 'once',
    };
    try {
      final configured = api.config['onboarding_notification'];
      if (configured is Map) {
        settings.addAll(Map<String, dynamic>.from(configured));
      } else {
        settings = await api.initialNotification();
      }
    } catch (_) {
      // Keep the first-run guidance useful when the admin notification API is
      // temporarily unavailable. The CMS can change it for the next install.
    }
    if (settings['enabled'] != true || !mounted) return;
    final frequency = text(settings['frequency']).isEmpty
        ? 'once'
        : text(settings['frequency']);
    if (frequency == 'once' && seen == '1') return;

    final choice = await showDialog<String>(
      context: context,
      barrierDismissible: true,
      builder: (c) => AlertDialog(
        title: Text(text(settings['title']).isEmpty
            ? 'Welcome to GrinoBeats'
            : text(settings['title'])),
        content: Text(text(settings['message'])),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, 'searcher'),
            child: const Text('I am buying beats'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, 'producer'),
            child: const Text('I am a producer'),
          ),
        ],
      ),
    );
    audiencePromptShown = true;
    if (frequency == 'once') {
      await api.storage
          .write(key: 'grinobeats_audience_prompt_seen', value: '1');
    }
    if (!mounted || choice != 'producer') return;

    final openRegistration = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Create your producer account'),
            content: Text(text(settings['producer_guide'])),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Later'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Create account'),
              ),
            ],
          ),
        ) ??
        false;
    if (openRegistration && mounted) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => AuthScreen(api: api, initialRegister: true),
        ),
      );
      if (mounted) setState(() {});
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

  Future<void> load({bool showLoading = true}) async {
    final epoch = ++loadEpoch;
    if (showLoading) {
      setState(() {
        loading = true;
        error = null;
      });
    }
    try {
      List<Map<String, dynamic>> next = [];
      List<Map<String, dynamic>> syncedMusic = [];
      List<Map<String, dynamic>> syncedSpotlight = [];
      Map<String, dynamic> stats = {};
      String? nextMarketplaceNotice;
      if (page == 'Discover') {
        try {
          next = maps(
            await api.call(
              'GET',
              '/beats?q=${Uri.encodeQueryComponent(search.text)}&genre=${Uri.encodeQueryComponent(genre == 'All' ? '' : genre)}',
            ),
          );
        } catch (_) {
          nextMarketplaceNotice =
              'Buyable marketplace listings are temporarily unavailable. Public GrinoMusic previews remain available below.';
        }
        try {
          syncedMusic = await api.nativeInstrumentals(query: search.text);
        } catch (_) {}
        try {
          syncedSpotlight = await api.nativeInstrumentalSpotlight();
        } catch (_) {}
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
          grinoMusicRows = syncedMusic;
          spotlightRows = syncedSpotlight;
          dashboard = stats;
          marketplaceNotice = nextMarketplaceNotice;
          loading = false;
        });
      }
    } catch (e) {
      if (mounted && epoch == loadEpoch) {
        if (page == 'Discover') {
          setState(() {
            error = null;
            loading = false;
            marketplaceNotice =
                'Could not connect to GrinoBeats. Public previews and marketplace listings will appear after the connection is restored.';
            rows = [];
            grinoMusicRows = [];
            spotlightRows = [];
          });
        } else {
          setState(() {
            error = e.toString();
            loading = false;
          });
        }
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
        await audio.setAudioSource(
          AudioSource.uri(
            api.uri('/media/${beat['id']}/preview'),
          ),
        );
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
    } catch (e) {
      if (kDebugMode) {
        debugPrint('GrinoBeats preview load failed: $e');
      }
      notice('Preview could not be loaded. Please try again.');
    }
  }

  Future<void> playGrinoMusic(Map<String, dynamic> track) async {
    final stream = text(track['stream_url']).trim();
    if (stream.isEmpty) {
      notice('This GrinoMusic track is not currently streamable.');
      return;
    }
    try {
      final parsed = Uri.tryParse(stream);
      final streamUri = parsed != null && parsed.hasScheme
          ? parsed
          : api.grinoMusicUri(stream.startsWith('/') ? stream : '/$stream');
      await audio.setAudioSource(
        AudioSource.uri(
          streamUri,
          headers: const {'Accept': 'audio/mpeg'},
        ),
      );
      if (!mounted) return;
      setState(() {
        playing = text(track['title']);
        playingId = 'grinomusic:${text(track['id'])}';
      });
      unawaited(audio.play());
    } catch (_) {
      notice('This GrinoMusic track is unavailable right now.');
    }
  }

  Future<void> buyBeat(Map<String, dynamic> beat) async {
    if (text(beat['status']) == 'sold') {
      notice('This beat has already been sold.');
      return;
    }
    if (!await needLogin()) return;
    if (!mounted) return;

    final direct = directCheckout &&
        defaultTargetPlatform == TargetPlatform.android &&
        api.config['mobile_checkout'] == true;
    if (!direct) {
      final webCheckout = api.config['web_checkout'] == true;
      final message = webCheckout
          ? 'This store build keeps payment on the secure web checkout. Open it in your browser to complete the purchase.'
          : 'The Buy button is ready, but payment is not enabled for this mobile distribution yet. An administrator must configure the production payment provider on the GrinoBeats backend.';
      final openWeb = await showDialog<bool>(
            context: context,
            builder: (c) => AlertDialog(
              title: const Text('Secure checkout'),
              content: Text(message),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(c, false),
                  child: const Text('Close'),
                ),
                if (webCheckout)
                  FilledButton(
                    onPressed: () => Navigator.pop(c, true),
                    child: const Text('Open web checkout'),
                  ),
              ],
            ),
          ) ??
          false;
      if (openWeb) {
        final opened = await launchUrl(
          api.uri('/'),
          mode: LaunchMode.externalApplication,
        );
        if (!opened) notice('Could not open the secure web checkout.');
      }
      return;
    }

    if (!await confirm('Exclusive licence', text(api.config['licence']))) {
      return;
    }
    await act(() async {
      final order = await api.call('POST', '/checkout', {
        'beat_id': beat['id'],
        'accept_licence': true,
        'channel': 'direct',
      }) as Map;
      final destination = order['checkout_url'] as String?;
      if (destination == null || destination.isEmpty) {
        notice('Order reserved. Open Library to review its status.');
        return;
      }
      final opened = await launchUrl(
        Uri.parse(destination),
        mode: LaunchMode.externalApplication,
      );
      if (!opened) {
        throw ApiException(
          'Payment could not be opened. Your order remains in Library.',
        );
      }
    });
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
              width: 34,
              height: 34,
            ),
            SizedBox(width: 9),
            Text('GrinoBeats'),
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
          IconButton(
            onPressed: () => go('Account'),
            icon: const Icon(Icons.account_circle_outlined),
            tooltip: 'Account',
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
                color: const Color(0xFFFFE7C7),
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
        padding: const EdgeInsets.only(bottom: 14, top: 10),
        child: Text(
          value,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
        ),
      );
  Widget panel(Widget child) => Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: cardBorder),
          boxShadow: const [
            BoxShadow(
              color: Color(0x1F2E211C),
              blurRadius: 14,
              offset: Offset(0, 6),
            ),
          ],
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
            colors: [Color(0xFFE16B3A), Color(0xFF1E7656), Color(0xFF2E211C)],
          ),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            const Icon(Icons.album, size: 135, color: Color(0x66FFFFFF)),
            Padding(
              padding: const EdgeInsets.all(18),
              child: Text(
                text(b['title']).toUpperCase(),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 22,
                  letterSpacing: 2,
                ),
              ),
            ),
          ],
        ),
      );
  Future<void> _startSelling() async {
    if (api.user == null) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => AuthScreen(api: api, initialRegister: true),
        ),
      );
      if (mounted) setState(() {});
      return;
    }
    setState(() => page = api.user?['producer'] == 1 ? 'Upload' : 'Account');
    await load();
  }

  Widget _landingHero() => Container(
        width: double.infinity,
        constraints: const BoxConstraints(minHeight: 224),
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: terracotta),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFFFE4BE), Color(0xFFF3C7A0)],
          ),
          image: const DecorationImage(
            image: AssetImage('assets/marketplace_hero.png'),
            fit: BoxFit.cover,
            alignment: Alignment.centerRight,
            opacity: 0.18,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'THE PRODUCER MARKETPLACE',
              style: TextStyle(
                color: gold,
                fontSize: 12,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Find Your Next Hit.',
              style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 7),
            const Text(
              'Discover, license and sell original beats.',
              style: TextStyle(color: ink, fontSize: 14),
            ),
            const SizedBox(height: 22),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                FilledButton(
                  onPressed: () => setState(() => page = 'Discover'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 46),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                  ),
                  child: const Text('Explore beats'),
                ),
                OutlinedButton(
                  onPressed: _startSelling,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: terracottaDark,
                    side: const BorderSide(color: terracotta),
                    minimumSize: const Size(0, 46),
                  ),
                  child: const Text('Sell beats'),
                ),
              ],
            ),
          ],
        ),
      );

  Widget _trendingBeatCard(Map<String, dynamic> b) => SizedBox(
        width: 310,
        child: Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: cardBorder),
            boxShadow: const [
              BoxShadow(
                color: Color(0x1F2E211C),
                blurRadius: 12,
                offset: Offset(0, 5),
              ),
            ],
          ),
          child: Row(
            children: [
              SizedBox(
                width: 96,
                height: 112,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: artwork(b),
                    ),
                    Positioned(
                      right: 5,
                      bottom: 5,
                      child: Material(
                        color: const Color(0xDD2E211C),
                        shape: const CircleBorder(),
                        child: IconButton(
                          tooltip: 'Play preview',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => play(b),
                          icon: const Icon(Icons.play_arrow, color: gold),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const SizedBox(height: 4),
                    Text(
                      text(b['title']),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      '${text(b['genre'])} · ${text(b['bpm'])} BPM',
                      style: const TextStyle(color: mutedInk, fontSize: 11),
                    ),
                    Text(
                      money(b['price']),
                      style: const TextStyle(
                        color: gold,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 4),
                    SizedBox(
                      width: double.infinity,
                      height: 34,
                      child: OutlinedButton(
                        onPressed: text(b['status']) == 'sold'
                            ? null
                            : () => buyBeat(b),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: gold,
                          side: const BorderSide(color: gold),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            text(b['status']) == 'sold' ? 'Sold' : 'Buy beat',
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );

  Widget _trendingBeats() {
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            title('Trending beats'),
            TextButton(onPressed: load, child: const Text('See all')),
          ],
        ),
        SizedBox(
          height: 130,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: rows.take(4).length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (_, i) => _trendingBeatCard(rows[i]),
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }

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
                  _landingHero(),
                  const SizedBox(height: 16),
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
                  const SizedBox(height: 10),
                  _trendingBeats(),
                ],
                if (page == 'Discover') ...[
                  const SizedBox(height: 14),
                  _checkoutNotice(),
                ],
                title(
                  page == 'Favourites'
                      ? 'Your favourites'
                      : 'Buy beats from producers',
                ),
                if (marketplaceNotice != null)
                  _marketplaceStatusPanel()
                else if (rows.isEmpty)
                  _emptyMarketplaceState(),
                if (page == 'Discover' &&
                    rows.isEmpty &&
                    marketplaceNotice != null)
                  _emptyMarketplaceActions(),
                if (page == 'Discover' && rows.isEmpty) _howItWorks(),
              ],
            ),
          ),
        ),
        if (rows.isNotEmpty)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 30),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                (_, i) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: beatCard(rows[i]),
                ),
                childCount: rows.length,
              ),
            ),
          ),
        if (page == 'Discover' && rows.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 30),
              child: _landingBottomPanel(),
            ),
          ),
        if (page == 'Discover' && rows.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 30),
              child: _landingClosingPanel(),
            ),
          ),
        if (page == 'Discover' &&
            (spotlightRows.isNotEmpty || grinoMusicRows.isNotEmpty))
          SliverToBoxAdapter(child: grinoMusicSection()),
      ],
    );
  }

  Widget _emptyMarketplaceState() {
    final signedOutFavourites = page == 'Favourites' && api.user == null;
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 16),
      child: panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: const Color(0x1FC4532D),
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Icon(
                    signedOutFavourites
                        ? Icons.favorite_border
                        : Icons.graphic_eq,
                    color: green,
                    size: 27,
                  ),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        signedOutFavourites
                            ? 'Your saved beats will appear here.'
                            : marketplaceNotice != null
                                ? 'The marketplace is getting ready.'
                                : 'No buyable beats are listed yet.',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        signedOutFavourites
                            ? 'Sign in to keep beats you want to revisit.'
                            : marketplaceNotice != null
                                ? 'Public previews and producer listings will appear here when the connection is available.'
                                : 'Producers can publish instrumentals here, and artists can preview and buy them with a licence.',
                        style: const TextStyle(
                          color: mutedInk,
                          fontSize: 13,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              'Fresh instrumentals. Clear licences. More room to create.',
              style: TextStyle(
                color: gold,
                fontWeight: FontWeight.w800,
                fontSize: 12,
                letterSpacing: 0.2,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _marketplaceStatusPanel() => Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 16),
        child: panel(
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: const Color(0x26D79A2B),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: const Icon(Icons.sync_rounded, color: gold),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Marketplace connection',
                      style:
                          TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
                    ),
                    SizedBox(height: 5),
                    Text(
                      'Listings will appear here as soon as the marketplace is available. You can still explore GrinoMusic or set up your producer profile.',
                      style: TextStyle(
                          color: mutedInk, fontSize: 12, height: 1.35),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );

  Widget _emptyMarketplaceActions() => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Row(
          children: [
            Expanded(
              child: _quickAction(
                Icons.refresh,
                'Retry marketplace',
                'Check for new listings',
                load,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _quickAction(
                Icons.open_in_new,
                'Browse GrinoMusic',
                'Hear public previews',
                _openGrinoMusic,
              ),
            ),
          ],
        ),
      );

  Widget _quickAction(
    IconData icon,
    String heading,
    String caption,
    VoidCallback onPressed,
  ) =>
      OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.all(14),
          side: const BorderSide(color: cardBorder),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: gold, size: 20),
            const SizedBox(height: 8),
            Text(heading, style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 3),
            Text(
              caption,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: mutedInk, fontSize: 11),
            ),
          ],
        ),
      );

  Widget _howItWorks() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          title('How GrinoBeats works'),
          SizedBox(
            height: 144,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: 3,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (_, i) {
                const steps = [
                  ('01', 'Preview', 'Listen to a tagged beat preview.'),
                  ('02', 'Choose', 'Buy an exclusive licence securely.'),
                  ('03', 'Create', 'Release your music with confidence.'),
                ];
                final step = steps[i];
                return SizedBox(
                  width: 174,
                  child: Container(
                    padding: const EdgeInsets.all(15),
                    decoration: BoxDecoration(
                      color: surfaceAlt,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: cardBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(step.$1, style: const TextStyle(color: gold)),
                        const SizedBox(height: 8),
                        Text(
                          step.$2,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          step.$3,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: mutedInk,
                            fontSize: 12,
                            height: 1.25,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      );

  Widget _landingBottomPanel() => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: const LinearGradient(
            colors: [Color(0xFFFFE8D5), Color(0xFFF4D9C8)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          border: Border.all(color: cardBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Made for the next release',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 5),
            const Text(
              'Find the sound or put your own instrumentals in front of artists.',
              style: TextStyle(color: mutedInk, fontSize: 13, height: 1.35),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _landingRoleCard(
                    Icons.mic_none,
                    'For artists',
                    'Preview and license your next beat.',
                    () => setState(() => page = 'Discover'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _landingRoleCard(
                    Icons.upload_file,
                    'For producers',
                    'Upload beats and build your catalogue.',
                    _startSelling,
                  ),
                ),
              ],
            ),
          ],
        ),
      );

  Widget _landingRoleCard(
    IconData icon,
    String heading,
    String caption,
    VoidCallback onPressed,
  ) =>
      InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          constraints: const BoxConstraints(minHeight: 112),
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: cardBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: gold, size: 22),
              const SizedBox(height: 9),
              Text(heading,
                  style: const TextStyle(fontWeight: FontWeight.w900)),
              const SizedBox(height: 4),
              Text(
                caption,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: mutedInk, fontSize: 11, height: 1.25),
              ),
            ],
          ),
        ),
      );

  Widget _landingClosingPanel() => Container(
        width: double.infinity,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: surface,
          border: Border.all(color: cardBorder),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 62,
              height: 62,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0x26D79A2B),
                border: Border.all(color: gold),
              ),
              child: const Icon(Icons.graphic_eq, color: gold, size: 34),
            ),
            const SizedBox(height: 14),
            const Text(
              'Your next release starts here.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 7),
            const Text(
              'Explore public music on GrinoMusic, or return when new producer listings are ready.',
              textAlign: TextAlign.center,
              style: TextStyle(color: mutedInk, fontSize: 13, height: 1.35),
            ),
            const SizedBox(height: 18),
            const Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Shop by sound',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
              ),
            ),
            const SizedBox(height: 9),
            Wrap(
              spacing: 9,
              runSpacing: 9,
              children: [
                _soundCategoryCard(
                    Icons.waves, 'Afrobeats', 'Warm, rhythmic energy.'),
                _soundCategoryCard(
                    Icons.nightlife, 'Dancehall', 'Bass-forward movement.'),
                _soundCategoryCard(
                    Icons.piano, 'Highlife', 'Guitar-led melodies.'),
                _soundCategoryCard(Icons.graphic_eq, 'Instrumentals',
                    'Ready for your vocals.'),
              ],
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: _openGrinoMusic,
              icon: const Icon(Icons.open_in_new, size: 17),
              label: const Text('Explore GrinoMusic'),
              style: OutlinedButton.styleFrom(
                foregroundColor: gold,
                side: const BorderSide(color: gold),
                minimumSize: const Size(0, 44),
              ),
            ),
          ],
        ),
      );

  Widget _soundCategoryCard(IconData icon, String heading, String caption) =>
      SizedBox(
        width: 150,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: cardBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: gold, size: 20),
              const SizedBox(height: 7),
              Text(heading,
                  style: const TextStyle(fontWeight: FontWeight.w900)),
              const SizedBox(height: 3),
              Text(
                caption,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: mutedInk, fontSize: 11),
              ),
            ],
          ),
        ),
      );

  Future<void> _openGrinoMusic() async {
    final configured = text(api.config['grinomusic_url']).trim();
    final uri = Uri.tryParse(
      configured.isEmpty ? 'https://grinomusic.org' : configured,
    );
    if (uri == null || !uri.hasScheme) {
      notice('GrinoMusic could not be opened right now.');
      return;
    }
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened) notice('GrinoMusic could not be opened right now.');
  }

  Widget grinoMusicSection() => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 30),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (spotlightRows.isNotEmpty) ...[
              title('Spotlight instrumental beats'),
              SizedBox(
                height: 210,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: spotlightRows.take(8).length,
                  separatorBuilder: (_, __) => const SizedBox(width: 12),
                  itemBuilder: (_, i) => grinoMusicCard(spotlightRows[i]),
                ),
              ),
              const SizedBox(height: 20),
            ],
            if (grinoMusicRows.isNotEmpty) ...[
              title(
                  'Instrumental previews from Ranking Family and Grino Music'),
              const Text(
                'These are public instrumental previews posted by the approved Ranking Family and Grino Music accounts. Buyable beat listings appear in the marketplace above; ordinary songs remain on GrinoMusic.',
                style: TextStyle(color: mutedInk),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 210,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: grinoMusicRows.take(8).length,
                  separatorBuilder: (_, __) => const SizedBox(width: 12),
                  itemBuilder: (_, i) => grinoMusicCard(grinoMusicRows[i]),
                ),
              ),
            ],
          ],
        ),
      );

  Widget grinoMusicCard(Map<String, dynamic> track) => SizedBox(
        width: 190,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => playGrinoMusic(track),
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: cardBorder),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x1F2E211C),
                  blurRadius: 12,
                  offset: Offset(0, 5),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: text(track['image']).isEmpty
                        ? Container(
                            color: forest,
                            child: const Center(
                              child: Icon(Icons.music_note,
                                  color: green, size: 42),
                            ),
                          )
                        : Image.network(
                            text(track['image']),
                            width: double.infinity,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Container(
                              color: forest,
                              child: const Center(
                                child: Icon(Icons.music_note,
                                    color: green, size: 42),
                              ),
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  text(track['title']),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                Text(
                  '${text(track['artist'])} · ${text(track['genre'])}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: mutedInk, fontSize: 11),
                ),
                const Text(
                  'Preview only - buyable listings appear above',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: mutedInk, fontSize: 10),
                ),
                const SizedBox(height: 4),
                SizedBox(
                  width: double.infinity,
                  height: 28,
                  child: TextButton(
                    onPressed: () {
                      setState(() => genre = 'Instrumentals');
                      load();
                    },
                    child: const Text('Find buyable beats'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _checkoutNotice() => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: surfaceAlt,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: cardBorder),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              api.config['web_checkout'] == true
                  ? Icons.lock_outline
                  : Icons.info_outline,
              color: gold,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                api.config['web_checkout'] == true
                    ? 'Secure payment is available through the web checkout. Buy buttons appear on every listed beat.'
                    : 'Buy buttons are ready on listed beats. Secure checkout will appear when store payments are connected.',
                style: const TextStyle(color: mutedInk, fontSize: 12),
              ),
            ),
          ],
        ),
      );

  Widget beatCard(Map<String, dynamic> b) => Container(
        decoration: BoxDecoration(
          color: surface,
          border: Border.all(color: cardBorder),
          boxShadow: const [
            BoxShadow(
              color: Color(0x1F2E211C),
              blurRadius: 12,
              offset: Offset(0, 5),
            ),
          ],
          borderRadius: BorderRadius.circular(14),
        ),
        padding: const EdgeInsets.all(10),
        child: Row(
          children: [
            SizedBox(
              width: 92,
              height: 92,
              child: InkWell(
                onTap: () => play(b),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: artwork(b),
                    ),
                    Align(
                      alignment: Alignment.bottomRight,
                      child: Container(
                        margin: const EdgeInsets.all(5),
                        decoration: const BoxDecoration(
                          color: Color(0xDD2E211C),
                          shape: BoxShape.circle,
                        ),
                        child: const Padding(
                          padding: EdgeInsets.all(7),
                          child: Icon(Icons.play_arrow, color: gold, size: 20),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  status(b['status'] == 'sold' ? 'sold' : 'exclusive'),
                  Text(
                    text(b['title']),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 17),
                  ),
                  Text(
                    '${b['genre']} · ${b['bpm']} BPM',
                    style: const TextStyle(color: mutedInk, fontSize: 11),
                  ),
                  Text(
                    money(b['price']),
                    style: const TextStyle(
                        color: gold, fontWeight: FontWeight.w800),
                  ),
                  Row(
                    children: [
                      SizedBox(
                        width: 38,
                        height: 36,
                        child: OutlinedButton(
                          onPressed: () => play(b),
                          style: OutlinedButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            side: const BorderSide(color: gold),
                            foregroundColor: gold,
                          ),
                          child: const Icon(Icons.play_arrow, size: 19),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: SizedBox(
                          height: 36,
                          child: FilledButton.icon(
                            onPressed: text(b['status']) == 'sold'
                                ? null
                                : () => buyBeat(b),
                            style: FilledButton.styleFrom(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 8),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            icon: const Icon(Icons.shopping_bag_outlined,
                                size: 16),
                            label: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                text(b['status']) == 'sold'
                                    ? 'Sold'
                                    : 'Buy beat',
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(
                    width: double.infinity,
                    height: 30,
                    child: TextButton(
                      onPressed: () => openBeat(b),
                      child: const Text('View details'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
  Widget playerBar() => Container(
        color: surfaceAlt,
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
            if (u['grino_music_linked'] == true) ...[
              Text(
                  'Connected to GrinoMusic${text(u['grino_music_name']).isEmpty ? '' : ' · ${text(u['grino_music_name'])}'}'),
              const SizedBox(height: 10),
            ] else if (api.config['grinomusic_link_enabled'] == true)
              OutlinedButton.icon(
                onPressed: () => act(() async {
                  final result = await api.call(
                    'POST',
                    '/integrations/grinomusic/start',
                  ) as Map;
                  final value = result['authorization_url'];
                  if (value is! String || value.isEmpty) {
                    throw ApiException('GrinoMusic linking is not configured.');
                  }
                  final opened = await launchUrl(
                    Uri.parse(value),
                    mode: LaunchMode.externalApplication,
                  );
                  if (!opened) throw ApiException('Could not open GrinoMusic.');
                  notice(
                      'Sign in to your existing GrinoMusic account, approve the connection, then return here.');
                }),
                icon: const Icon(Icons.link),
                label: const Text('Connect existing GrinoMusic account'),
              ),
            if (u['grino_music_linked'] != true &&
                api.config['grinomusic_link_enabled'] != true)
              panel(
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'GrinoMusic account sync is not enabled yet',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    SizedBox(height: 6),
                    Text(
                      'Your GrinoBeats account is active. An administrator must configure the secure GrinoMusic bridge before you can link the same account. No automatic email matching is used.',
                      style: TextStyle(color: mutedInk, fontSize: 12),
                    ),
                  ],
                ),
              ),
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
                  Text(
                    ['sent', 'sent_cleanup_pending']
                            .contains(text(o['delivery_status']))
                        ? 'Master emailed after payment.'
                        : 'Payment confirmed. Send the private master to your email now.',
                  ),
                  if (!['sent', 'sent_cleanup_pending']
                      .contains(text(o['delivery_status'])))
                    FilledButton.icon(
                      onPressed: working
                          ? null
                          : () => act(() async {
                                final result = await api.call(
                                  'POST',
                                  '/orders/${o['id']}/resend',
                                ) as Map;
                                notice(
                                    'Email delivery: ${result['delivery_status']}');
                                await load();
                              }),
                      icon: const Icon(Icons.email_outlined),
                      label: const Text('Email my master'),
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
                  if (api.config['licence_pdf'] == true)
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
  final bool initialRegister;
  const AuthScreen(
      {super.key, required this.api, this.initialRegister = false});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final form = GlobalKey<FormState>();
  final email = TextEditingController(),
      password = TextEditingController(),
      passwordConfirmation = TextEditingController(),
      name = TextEditingController(),
      location = TextEditingController();
  bool register = false, producer = false, terms = false, busy = false;
  bool shareLocation = false;
  PlatformFile? profileImage;
  String? error;
  @override
  void initState() {
    super.initState();
    register = widget.initialRegister;
  }

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    passwordConfirmation.dispose();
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
    if (register && password.text != passwordConfirmation.text) {
      setState(() => error = 'Passwords do not match.');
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
        backgroundColor: pageBackground,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          titleSpacing: 0,
          title: const Text('GrinoBeats'),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(36, 14, 36, 32),
              children: [
                const Center(
                  child: Image(
                    image: AssetImage('assets/icon.png'),
                    width: 124,
                    height: 124,
                  ),
                ),
                const SizedBox(height: 32),
                Text(
                  register ? 'Create your account' : 'Welcome back',
                  style: const TextStyle(
                      fontSize: 32, fontWeight: FontWeight.w800),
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
                            labelStyle: TextStyle(color: gold),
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
                            labelStyle: TextStyle(color: gold),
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
                        decoration: const InputDecoration(
                          labelText: 'Email',
                          labelStyle: TextStyle(color: gold),
                        ),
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
                          labelStyle: TextStyle(color: gold),
                        ),
                        validator: (v) => (v?.length ?? 0) >= 10
                            ? null
                            : 'Use at least 10 characters',
                      ),
                      if (register) ...[
                        TextFormField(
                          controller: passwordConfirmation,
                          obscureText: true,
                          maxLength: 200,
                          decoration: const InputDecoration(
                            labelText: 'Confirm password',
                            labelStyle: TextStyle(color: gold),
                          ),
                          validator: (v) => v == password.text
                              ? null
                              : 'Passwords do not match',
                        ),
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
                          padding: const EdgeInsets.fromLTRB(0, 14, 0, 4),
                          child: Text(
                            error!,
                            style: const TextStyle(color: Colors.redAccent),
                          ),
                        ),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: busy ? null : submit,
                          style: FilledButton.styleFrom(
                            backgroundColor: terracotta,
                            foregroundColor: Colors.white,
                            minimumSize: const Size.fromHeight(58),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(30),
                            ),
                            textStyle: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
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
                    style: const TextStyle(
                      color: gold,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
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
                    child: const Text(
                      'Send password reset email',
                      style: TextStyle(color: gold),
                    ),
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
        allowedExtensions: isMaster ? ['mp3', 'wav'] : ['jpg', 'jpeg', 'png'],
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
      updateProgress(
          'Select an MP3 or WAV master. A tagged preview is generated automatically.');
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
      updateProgress('Checking submission…');
      var completed = false;
      for (var i = 0; i < 15; i++) {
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
      if (!completed) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Upload received. Preview processing continues in the background. Refresh My Beats shortly.',
            ),
          ),
        );
        widget.onSaved();
        return;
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
            'Upload a private MP3 or PCM WAV master. GrinoBeats generates a tagged preview automatically; the master stays private after sale.',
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
                  label: Text(master?.name ?? 'Select MP3 or WAV master'),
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
