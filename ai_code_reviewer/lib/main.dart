import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_highlight/flutter_highlight.dart';
import 'package:flutter_highlight/themes/vs.dart';
import 'package:flutter_highlight/themes/dark.dart';
import 'package:http/http.dart' as http;

// Backend base URL is loaded at runtime from assets/config.json. This makes it
// easy to switch between localhost, emulator, and device without editing code.
// Default fallback is http://localhost:5001.
late String BACKEND_BASE_URL;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final configStr = await rootBundle.loadString('assets/config.json');
    final cfg = jsonDecode(configStr) as Map<String, dynamic>;
    BACKEND_BASE_URL = (cfg['backend_base_url'] ?? 'http://localhost:5001')
        .toString();
  } catch (e) {
    // If anything goes wrong, fall back to localhost
    BACKEND_BASE_URL = 'http://localhost:5001';
  }

  // Print selected backend URL so it's visible in the Flutter run logs.
  // This helps debugging when running on emulators/devices.
  // Example output: "Using backend: http://localhost:5001"
  // (Visible in the terminal where you run `flutter run`)
  //
  // Note: assets/config.json is loaded only at startup; restart the app after editing it.
  //
  // ignore: avoid_print
  print('Using backend: $BACKEND_BASE_URL');

  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  ThemeMode _themeMode = ThemeMode.system;

  void toggleTheme() {
    setState(() {
      if (_themeMode == ThemeMode.dark) {
        _themeMode = ThemeMode.light;
      } else if (_themeMode == ThemeMode.light) {
        _themeMode = ThemeMode.dark;
      } else {
        // If following system, default to opposite of current brightness
        final brightness = MediaQuery.platformBrightnessOf(context);
        _themeMode = brightness == Brightness.dark
            ? ThemeMode.light
            : ThemeMode.dark;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AI Code Reviewer & Debugger',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF6750A4), // Purple primary
          brightness: Brightness.light,
        ),
        useMaterial3: true,
        fontFamily: 'Roboto',
        // Enhance text rendering
        textTheme: const TextTheme(
          bodyLarge: TextStyle(fontSize: 16.0),
          bodyMedium: TextStyle(fontSize: 14.0),
        ),
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF6750A4),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
        fontFamily: 'Roboto',
        // Dark theme specific adjustments
        textTheme: const TextTheme(
          bodyLarge: TextStyle(fontSize: 16.0),
          bodyMedium: TextStyle(fontSize: 14.0),
        ),
      ),
      themeMode: _themeMode,
      home: CodeReviewerPage(
        onThemeToggle: toggleTheme,
        isDarkMode: _themeMode == ThemeMode.dark,
      ),
    );
  }
}

class CodeWithLineNumbers extends StatelessWidget {
  final String code;
  final String language;
  final Map<String, TextStyle> theme;
  final bool isDark;

  const CodeWithLineNumbers({
    super.key,
    required this.code,
    required this.language,
    required this.theme,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final lines = code.split('\n');
    final lineCount = lines.length;
    final lineNumberWidth = (lineCount.toString().length * 14.0) + 24.0;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Line numbers column
        Container(
          width: lineNumberWidth,
          padding: const EdgeInsets.only(right: 8.0),
          decoration: BoxDecoration(
            color: isDark ? Colors.grey[900] : Colors.grey[200],
            border: Border(
              right: BorderSide(
                color: isDark ? Colors.grey[800]! : Colors.grey[300]!,
                width: 1,
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: List.generate(
              lineCount,
              (index) => Container(
                padding: const EdgeInsets.symmetric(vertical: 1.0),
                height: 21.0, // Match the line height of the code
                child: Text(
                  '${index + 1}',
                  style: TextStyle(
                    fontFamily: 'JetBrains Mono',
                    fontSize: 13,
                    color: isDark ? Colors.grey[500] : Colors.grey[600],
                    height: 1.5,
                  ),
                ),
              ),
            ),
          ),
        ),
        // Code content
        Expanded(
          child: HighlightView(
            code,
            language: language.toLowerCase(),
            theme: theme,
            textStyle: const TextStyle(
              fontFamily: 'JetBrains Mono',
              fontSize: 13,
              height: 1.5,
            ),
            padding: EdgeInsets.zero,
          ),
        ),
      ],
    );
  }
}

class CodeReviewerPage extends StatefulWidget {
  final VoidCallback onThemeToggle;
  final bool isDarkMode;

  const CodeReviewerPage({
    super.key,
    required this.onThemeToggle,
    required this.isDarkMode,
  });

  @override
  State<CodeReviewerPage> createState() => _CodeReviewerPageState();
}

class _CodeReviewerPageState extends State<CodeReviewerPage> {
  final TextEditingController _codeController = TextEditingController();
  String _language = 'Python';
  bool _isLoading = false;
  String? _error;
  bool _showCopied = false;

  String? _analysis;
  String? _fixedCode;
  String? _documentation;

  final List<String> _languages = const [
    'Python',
    'Java',
    'C++',
    'JavaScript',
    'TypeScript',
    'Go',
    'C#',
    'Ruby',
    'PHP',
  ];

  Future<void> _copyToClipboard(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    setState(() => _showCopied = true);
    await Future.delayed(const Duration(seconds: 2));
    if (mounted) setState(() => _showCopied = false);
  }

  Future<void> _submit() async {
    final code = _codeController.text.trim();
    if (code.isEmpty) {
      setState(() => _error = 'Please paste or type your source code.');
      return;
    }
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final uri = Uri.parse('$BACKEND_BASE_URL/review_code');
      final resp = await http.post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'code': code, 'language': _language}),
      );
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        setState(() {
          _analysis = (data['analysis'] ?? '').toString();
          _fixedCode = (data['fixed_code'] ?? '').toString();
          _documentation = (data['documentation'] ?? '').toString();
        });
      } else {
        setState(() {
          _error = 'Server error (${resp.statusCode}). Please try again.';
        });
      }
    } catch (e) {
      setState(() {
        _error = 'Network error: $e';
      });
    } finally {
      setState(() {
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('AI Code Reviewer & Debugger'),
          actions: [
            IconButton(
              icon: Icon(
                widget.isDarkMode ? Icons.light_mode : Icons.dark_mode,
              ),
              onPressed: widget.onThemeToggle,
              tooltip: widget.isDarkMode
                  ? 'Switch to light theme'
                  : 'Switch to dark theme',
            ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Original Code', icon: Icon(Icons.code)),
              Tab(text: 'Error Analysis', icon: Icon(Icons.search)),
              Tab(text: 'Fixed Code', icon: Icon(Icons.build)),
              Tab(text: 'Documentation', icon: Icon(Icons.description)),
            ],
          ),
        ),
        body: Column(
          children: [
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: 1,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 16,
                            runSpacing: 8,
                            children: [
                              SizedBox(
                                width: 220,
                                child: DropdownButtonFormField<String>(
                                  initialValue: _language,
                                  items: _languages
                                      .map(
                                        (l) => DropdownMenuItem(
                                          value: l,
                                          child: Text(l),
                                        ),
                                      )
                                      .toList(),
                                  onChanged: (v) => setState(
                                    () => _language = v ?? _language,
                                  ),
                                  decoration: const InputDecoration(
                                    labelText: 'Language',
                                  ),
                                ),
                              ),
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 300),
                                curve: Curves.easeInOut,
                                child: FilledButton.icon(
                                  onPressed: _isLoading ? null : _submit,
                                  icon: AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 300),
                                    child: _isLoading
                                        ? const SizedBox(
                                            width: 24,
                                            height: 24,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Icon(Icons.auto_fix_high),
                                  ),
                                  label: Text(
                                    _isLoading
                                        ? 'Analyzing...'
                                        : 'Review & Fix',
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 300),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              boxShadow: [
                                BoxShadow(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.shadow.withOpacity(0.1),
                                  blurRadius: 10,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: TextField(
                              controller: _codeController,
                              minLines: 12,
                              maxLines: null,
                              keyboardType: TextInputType.multiline,
                              style: TextStyle(
                                fontFamily: 'JetBrains Mono',
                                fontSize: 13,
                                height: 1.5,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                              decoration: InputDecoration(
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.outline,
                                  ),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.primary,
                                    width: 2,
                                  ),
                                ),
                                labelText: 'Paste or type your source code',
                                alignLabelWithHint: true,
                                floatingLabelStyle: TextStyle(
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                                filled: true,
                                fillColor: Theme.of(
                                  context,
                                ).colorScheme.surface,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          AnimatedSize(
                            duration: const Duration(milliseconds: 300),
                            child: _error != null
                                ? Container(
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.errorContainer,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.error_outline,
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.error,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            _error!,
                                            style: TextStyle(
                                              color: Theme.of(
                                                context,
                                              ).colorScheme.error,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(
                    flex: 1,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 300),
                      child: _isLoading
                          ? const Center(child: CircularProgressIndicator())
                          : TabBarView(
                              children: [
                                _buildCodePane(
                                  _codeController.text,
                                  label: 'Original Code',
                                ),
                                _buildTextPane(
                                  _analysis,
                                  placeholder: 'Analysis will appear here.',
                                ),
                                _buildCodePane(_fixedCode, label: 'Fixed Code'),
                                _buildTextPane(
                                  _documentation,
                                  placeholder:
                                      'Documentation will appear here.',
                                ),
                              ],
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
  }

  Widget _buildCodePane(String? text, {required String label}) {
    final content = (text ?? '').isEmpty
        ? '// $label will appear here.'
        : text!;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Card(
      elevation: 2,
      margin: const EdgeInsets.all(16.0),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.all(16.0),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: Theme.of(context).colorScheme.surface,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                // Language indicator and copy button
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (label == 'Fixed Code' || label == 'Original Code')
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          _language,
                          style: TextStyle(
                            color: Theme.of(
                              context,
                            ).colorScheme.onPrimaryContainer,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    if (label == 'Fixed Code' &&
                        content.isNotEmpty &&
                        content != '// Fixed Code will appear here.')
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => _copyToClipboard(content),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: _showCopied
                                    ? Theme.of(
                                        context,
                                      ).colorScheme.secondaryContainer
                                    : Theme.of(context)
                                          .colorScheme
                                          .primaryContainer
                                          .withOpacity(0.5),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _showCopied ? Icons.check : Icons.copy_all,
                                    size: 16,
                                    color: _showCopied
                                        ? Theme.of(
                                            context,
                                          ).colorScheme.onSecondaryContainer
                                        : Theme.of(
                                            context,
                                          ).colorScheme.onPrimaryContainer,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    _showCopied ? 'Copied!' : 'Copy code',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: _showCopied
                                          ? Theme.of(
                                              context,
                                            ).colorScheme.onSecondaryContainer
                                          : Theme.of(
                                              context,
                                            ).colorScheme.onPrimaryContainer,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ShaderMask(
                shaderCallback: (Rect bounds) {
                  return LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Theme.of(context).colorScheme.surface,
                      Theme.of(context).colorScheme.surface.withOpacity(0.0),
                      Theme.of(context).colorScheme.surface.withOpacity(0.0),
                      Theme.of(context).colorScheme.surface,
                    ],
                    stops: const [0.0, 0.05, 0.95, 1.0],
                  ).createShader(bounds);
                },
                blendMode: BlendMode.dstOut,
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: label == 'Fixed Code' || label == 'Original Code'
                      ? CodeWithLineNumbers(
                          code: content,
                          language: _language,
                          theme: isDark ? darkTheme : vsTheme,
                          isDark: isDark,
                        )
                      : SelectableText(
                          content,
                          style: TextStyle(
                            fontFamily: 'JetBrains Mono',
                            fontSize: 13,
                            height: 1.5,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTextPane(String? text, {required String placeholder}) {
    final content = (text ?? '').isEmpty ? placeholder : text!;
    return Card(
      elevation: 2,
      margin: const EdgeInsets.all(16.0),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.all(16.0),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: Theme.of(context).colorScheme.surface,
        ),
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: SelectableText(
            content,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(height: 1.6),
          ),
        ),
      ),
    );
  }
}