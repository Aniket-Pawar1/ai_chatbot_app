import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:flutter_tts/flutter_tts.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:google_fonts/google_fonts.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Voice Assistant',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1A73E8),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
        textTheme: GoogleFonts.figtreeTextTheme(),
        scaffoldBackgroundColor: Colors.white,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF8AB4F8),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
        textTheme: GoogleFonts.figtreeTextTheme(ThemeData.dark().textTheme),
        scaffoldBackgroundColor: const Color(0xFF1F1F1F),
      ),
      themeMode: ThemeMode.light,
      home: const VoiceAssistantPage(),
    );
  }
}

class ChatMessage {
  final String text;
  final bool isUser;
  final DateTime timestamp;

  ChatMessage({
    required this.text,
    required this.isUser,
    required this.timestamp,
  });
}

class VoiceAssistantPage extends StatefulWidget {
  const VoiceAssistantPage({super.key});

  @override
  State<VoiceAssistantPage> createState() => _VoiceAssistantPageState();
}

class _VoiceAssistantPageState extends State<VoiceAssistantPage>
    with TickerProviderStateMixin {
  late stt.SpeechToText _speech;
  late FlutterTts _flutterTts;

  bool _isListening = false;
  bool _isSpeaking = false;
  bool _isProcessing = false;
  String _currentSpeech = '';
  bool _autoListenEnabled = true;
  bool _shouldSpeakResponse = true; // Track if response should be spoken

  final String _apiUrl = 'https://school.157-20-215-17.nip.io/chat';

  List<ChatMessage> _messages = [];
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _textController = TextEditingController();
  late AnimationController _pulseController;
  late AnimationController _waveController;

  @override
  void initState() {
    super.initState();
    _initializeServices();

    _pulseController = AnimationController(
      duration: const Duration(milliseconds: 1500),
      vsync: this,
    )..repeat(reverse: true);

    _waveController = AnimationController(
      duration: const Duration(milliseconds: 2000),
      vsync: this,
    )..repeat();
  }

  void _initializeServices() async {
    _speech = stt.SpeechToText();
    _flutterTts = FlutterTts();

    await _flutterTts.setLanguage("en-IN");
    await _flutterTts.setSpeechRate(0.5);
    await _flutterTts.setVolume(1.0);
    await _flutterTts.setPitch(0.85);

    if (await _flutterTts.isLanguageAvailable("en-IN")) {
      var voices = await _flutterTts.getVoices;
      var indianMaleVoice = voices.firstWhere(
        (voice) =>
            voice['locale'].toString().contains('en-IN') &&
            (voice['name'].toString().toLowerCase().contains('male') ||
                voice['name'].toString().toLowerCase().contains('man')),
        orElse: () => voices.firstWhere(
          (voice) => voice['locale'].toString().contains('en-IN'),
          orElse: () => voices.first,
        ),
      );
      await _flutterTts.setVoice({
        "name": indianMaleVoice['name'],
        "locale": indianMaleVoice['locale'],
      });
    }

    await _speech.initialize(
      onStatus: (status) {
        print('Speech status: $status');
        if (status == 'done' && _isListening && _currentSpeech.isNotEmpty) {
          _handleSpeechComplete();
        }
      },
      onError: (error) => print('Speech error: $error'),
    );
  }

  void _startListening() async {
    // If speaking, stop TTS immediately and start listening
    if (_isSpeaking) {
      await _flutterTts.stop();
      setState(() {
        _isSpeaking = false;
      });
    }

    if (!_isListening && !_isProcessing) {
      bool available = await _speech.initialize();
      if (available) {
        setState(() {
          _isListening = true;
          _currentSpeech = '';
        });

        _speech.listen(
          onResult: (result) {
            setState(() {
              _currentSpeech = result.recognizedWords;
            });
          },
          listenFor: const Duration(seconds: 60),
          pauseFor: const Duration(seconds: 4),
          partialResults: true,
          cancelOnError: true,
          listenMode: stt.ListenMode.confirmation,
        );
      }
    }
  }

  void _handleSpeechComplete() async {
    if (_isListening && _currentSpeech.isNotEmpty) {
      final speechToProcess = _currentSpeech;

      _speech.stop();
      setState(() {
        _isListening = false;
      });

      await _processUserInput(speechToProcess, shouldSpeak: true);
    }
  }

  void _stopListening() async {
    if (_isListening) {
      _speech.stop();
      setState(() {
        _isListening = false;
      });
    }
  }

  Future<void> _processUserInput(String input, {bool shouldSpeak = false}) async {
    if (input.isEmpty) return;
    setState(() {
      _isProcessing = true;
      _messages.add(
        ChatMessage(text: input, isUser: true, timestamp: DateTime.now()),
      );
    });

    _scrollToBottom();

    try {
      final response = await http.post(
        Uri.parse(_apiUrl),
        headers: {
          'accept': 'application/json',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'query': input}),
      );

      if (response.statusCode == 200) {
        final responseData = jsonDecode(response.body);
        String aiResponse =
            responseData['answer'] ?? 'Sorry, I couldn\'t get a response.';

        setState(() {
          _messages.add(
            ChatMessage(
              text: aiResponse,
              isUser: false,
              timestamp: DateTime.now(),
            ),
          );
          _isProcessing = false;
        });

        _scrollToBottom();
        
        // Only speak the response if input was from voice
        if (shouldSpeak) {
          await _speakResponse(aiResponse);
        }
      } else {
        throw Exception('API returned status code: ${response.statusCode}');
      }
    } catch (e) {
      String errorMessage = 'Error: ${e.toString()}';
      setState(() {
        _messages.add(
          ChatMessage(
            text: errorMessage,
            isUser: false,
            timestamp: DateTime.now(),
          ),
        );
        _isProcessing = false;
      });
      _scrollToBottom();
    }
  }

  Future<void> _speakResponse(String text) async {
    setState(() {
      _isSpeaking = true;
    });

    await _flutterTts.speak(text);

    _flutterTts.setCompletionHandler(() {
      setState(() {
        _isSpeaking = false;
      });
      if (_autoListenEnabled) {
        Future.delayed(const Duration(milliseconds: 500), () {
          _startListening();
        });
      }
    });
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _clearChat() {
    setState(() {
      _messages.clear();
    });
  }

  void _toggleAutoListen() {
    setState(() {
      _autoListenEnabled = !_autoListenEnabled;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _autoListenEnabled ? 'Auto-listen enabled' : 'Auto-listen disabled',
        ),
        duration: const Duration(milliseconds: 1000),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _sendTextMessage() async {
    final text = _textController.text.trim();
    if (text.isEmpty || _isProcessing) return;

    _textController.clear();
    
    // Send text message without voice response
    await _processUserInput(text, shouldSpeak: false);
  }

  @override
  void dispose() {
    _speech.stop();
    _flutterTts.stop();
    _pulseController.dispose();
    _waveController.dispose();
    _scrollController.dispose();
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Column(
          children: [
            _buildAppBar(),
            Expanded(
              child: _messages.isEmpty
                  ? _buildWelcomeScreen()
                  : _buildChatList(),
            ),
            if (_currentSpeech.isNotEmpty && _isListening)
              _buildCurrentSpeechDisplay(),
            _buildInputArea(),
          ],
        ),
      ),
    );
  }

  Widget _buildAppBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          // Gemini-style gradient logo
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [
                  Color(0xFF4285F4),
                  Color(0xFF9B72CB),
                  Color(0xFFD96570),
                ],
              ),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(
              Icons.auto_awesome,
              color: Colors.white,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          const Text(
            'Shanti Vidya Mandir',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w500,
              color: Color(0xFF1F1F1F),
              letterSpacing: -0.5,
              overflow: TextOverflow.ellipsis,
            ),
            maxLines: 2,
          ),
          // const Spacer(),
          // IconButton(
          //   icon: const Icon(Icons.keyboard, color: Color(0xFF5F6368)),
          //   onPressed: () {
          //     Navigator.push(
          //       context,
          //       MaterialPageRoute(builder: (context) => const TextChatScreen()),
          //     );
          //   },
          //   tooltip: 'Text Chat',
          // ),
          // IconButton(
          //   icon: Icon(
          //     _autoListenEnabled ? Icons.autorenew : Icons.sync_disabled,
          //     color: const Color(0xFF5F6368),
          //   ),
          //   onPressed: _toggleAutoListen,
          //   tooltip: _autoListenEnabled
          //       ? 'Disable Auto-Listen'
          //       : 'Enable Auto-Listen',
          // ),
          // IconButton(
          //   icon: const Icon(Icons.more_vert, color: Color(0xFF5F6368)),
          //   onPressed: () {
          //     showModalBottomSheet(
          //       context: context,
          //       builder: (context) => Container(
          //         padding: const EdgeInsets.symmetric(vertical: 20),
          //         child: Column(
          //           mainAxisSize: MainAxisSize.min,
          //           children: [
          //             ListTile(
          //               leading: const Icon(Icons.delete_outline),
          //               title: const Text('Clear chat'),
          //               onTap: () {
          //                 Navigator.pop(context);
          //                 _clearChat();
          //               },
          //             ),
          //           ],
          //         ),
          //       ),
          //     );
          //   },
          // ),
        ],
      ),
    );
  }

  Widget _buildWelcomeScreen() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // Gemini-style animated gradient circle
          AnimatedBuilder(
            animation: _pulseController,
            builder: (context, child) {
              return Container(
                width: 120 + (_pulseController.value * 20),
                height: 120 + (_pulseController.value * 20),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      const Color(0xFF4285F4).withOpacity(0.2),
                      const Color(0xFF9B72CB).withOpacity(0.2),
                      const Color(0xFFD96570).withOpacity(0.2),
                    ],
                  ),
                ),
                child: Center(
                  child: Container(
                    width: 100,
                    height: 100,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Color(0xFF4285F4),
                          Color(0xFF9B72CB),
                          Color(0xFFD96570),
                        ],
                      ),
                    ),
                    child: const Icon(Icons.mic, size: 48, color: Colors.white),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 32),
          const Text(
            'Hi, how can I help you?',
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w400,
              color: Color(0xFF1F1F1F),
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 12),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 48.0),
            child: Text(
              'Tap the mic and start speaking',
              style: TextStyle(
                fontSize: 16,
                color: Color(0xFF5F6368),
                fontWeight: FontWeight.w400,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCurrentSpeechDisplay() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      margin: const EdgeInsets.only(left: 16, right: 16, bottom: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF8F9FA),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: const Color(0xFF4285F4).withOpacity(0.3),
          width: 1.5,
        ),
      ),
      child: Row(
        children: [
          AnimatedBuilder(
            animation: _waveController,
            builder: (context, child) {
              return Row(
                children: List.generate(3, (index) {
                  final delay = index * 0.2;
                  final value = ((_waveController.value + delay) % 1.0);
                  final height = 4 + (value * 12);
                  return Container(
                    width: 3,
                    height: height,
                    margin: const EdgeInsets.only(right: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFF4285F4),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  );
                }),
              );
            },
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              _currentSpeech,
              style: const TextStyle(
                color: Color(0xFF1F1F1F),
                fontSize: 16,
                fontWeight: FontWeight.w400,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChatList() {
    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      itemCount: _messages.length + (_isProcessing ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == _messages.length && _isProcessing) {
          return _buildLoadingMessage();
        }
        final message = _messages[index];
        return _buildMessageBubble(message);
      },
    );
  }

  Widget _buildLoadingMessage() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [
                  Color(0xFF4285F4),
                  Color(0xFF9B72CB),
                  Color(0xFFD96570),
                ],
              ),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(
              Icons.auto_awesome,
              color: Colors.white,
              size: 16,
            ),
          ),
          const SizedBox(width: 12),
          AnimatedBuilder(
            animation: _waveController,
            builder: (context, child) {
              return Row(
                children: List.generate(3, (index) {
                  final delay = index * 0.3;
                  final value = ((_waveController.value + delay) % 1.0);
                  final opacity = 0.3 + (value * 0.7);
                  return Container(
                    width: 8,
                    height: 8,
                    margin: const EdgeInsets.only(right: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF4285F4).withOpacity(opacity),
                      shape: BoxShape.circle,
                    ),
                  );
                }),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildMessageBubble(ChatMessage message) {
    final isUser = message.isUser;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!isUser) ...[
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [
                    Color(0xFF4285F4),
                    Color(0xFF9B72CB),
                    Color(0xFFD96570),
                  ],
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.auto_awesome,
                color: Colors.white,
                size: 16,
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: isUser
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                if (isUser)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE3F2FD),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      message.text,
                      style: const TextStyle(
                        color: Color(0xFF1F1F1F),
                        fontSize: 16,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  )
                else
                  Text(
                    message.text,
                    style: const TextStyle(
                      color: Color(0xFF1F1F1F),
                      fontSize: 16,
                      fontWeight: FontWeight.w400,
                      height: 1.5,
                    ),
                  ),
              ],
            ),
          ),
          if (isUser) ...[
            const SizedBox(width: 12),
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: const Color(0xFF4285F4),
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Icon(Icons.person, color: Colors.white, size: 18),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildInputArea() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFFF8F9FA),
                borderRadius: BorderRadius.circular(28),
              ),
              child: TextField(
                controller: _textController,
                decoration: InputDecoration(
                  hintText: _isListening
                      ? 'Listening...'
                      : _isSpeaking
                          ? 'Speaking...'
                          : _isProcessing
                              ? 'Processing...'
                              : 'Type a message or tap mic...',
                  hintStyle: TextStyle(
                    color: _isListening || _isSpeaking || _isProcessing
                        ? const Color(0xFF4285F4)
                        : const Color(0xFF80868B),
                    fontSize: 16,
                    fontWeight: FontWeight.w400,
                  ),
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 16,
                  ),
                ),
                enabled: !_isListening && !_isSpeaking && !_isProcessing,
                maxLines: null,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (text) {
                  // Trigger rebuild to show/hide send button
                  setState(() {});
                },
                onSubmitted: (text) {
                  if (!_isProcessing) {
                    _sendTextMessage();
                  }
                },
              ),
            ),
          ),
          const SizedBox(width: 12),
          // Show send button if there's text, otherwise show mic button
          if (_textController.text.trim().isNotEmpty)
            GestureDetector(
              onTap: _isProcessing ? null : _sendTextMessage,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  gradient: _isProcessing
                      ? LinearGradient(
                          colors: [Colors.grey.shade400, Colors.grey.shade500],
                        )
                      : const LinearGradient(
                          colors: [Color(0xFF4285F4), Color(0xFF1A73E8)],
                        ),
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF4285F4).withOpacity(0.3),
                      blurRadius: 8,
                      spreadRadius: 1,
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.send,
                  color: Colors.white,
                  size: 24,
                ),
              ),
            )
          else
            GestureDetector(
              onTap: _isProcessing
                  ? null
                  : (_isListening ? _stopListening : _startListening),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  gradient: _isListening
                      ? const LinearGradient(
                          colors: [Color(0xFFEF5350), Color(0xFFE53935)],
                        )
                      : _isSpeaking
                          ? const LinearGradient(
                              colors: [Color(0xFFFF9800), Color(0xFFF57C00)],
                            )
                          : _isProcessing
                              ? LinearGradient(
                                  colors: [
                                    Colors.grey.shade400,
                                    Colors.grey.shade500
                                  ],
                                )
                              : const LinearGradient(
                                  colors: [Color(0xFF4285F4), Color(0xFF1A73E8)],
                                ),
                  shape: BoxShape.circle,
                  boxShadow: _isListening
                      ? [
                          BoxShadow(
                            color: const Color(0xFFEF5350).withOpacity(0.4),
                            blurRadius: 12,
                            spreadRadius: 2,
                          ),
                        ]
                      : _isSpeaking
                          ? [
                              BoxShadow(
                                color: const Color(0xFFFF9800).withOpacity(0.4),
                                blurRadius: 12,
                                spreadRadius: 2,
                              ),
                            ]
                          : [
                              BoxShadow(
                                color: const Color(0xFF4285F4).withOpacity(0.3),
                                blurRadius: 8,
                                spreadRadius: 1,
                              ),
                            ],
                ),
                child: Icon(
                  _isListening ? Icons.stop : Icons.mic,
                  color: Colors.white,
                  size: 24,
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _formatTime(DateTime time) {
    return '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
  }
}
