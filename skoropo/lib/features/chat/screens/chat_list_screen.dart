import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:stream_chat_flutter/stream_chat_flutter.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import 'chat_channel_screen.dart';

class ChatListScreen extends StatefulWidget {
  const ChatListScreen({super.key});

  @override
  State<ChatListScreen> createState() => _ChatListScreenState();
}

class _ChatListScreenState extends State<ChatListScreen> {
  StreamChannelListController? _ctrl;
  StreamSubscription<OwnUser?>? _userSub;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ctrl != null || _userSub != null) return; // already initialised

    final client = StreamChat.of(context).client;

    if (client.state.currentUser != null) {
      // Already connected — init immediately
      _initController(client);
    } else {
      // Wait for connection before initialising the controller
      _userSub = client.state.currentUserStream.listen((user) {
        if (user != null && _ctrl == null && mounted) {
          _initController(client);
        }
      });
    }
  }

  void _initController(StreamChatClient client) {
    final uid = client.state.currentUser!.id;
    _ctrl = StreamChannelListController(
      client: client,
      filter: Filter.and([
        Filter.equal('type', 'messaging'),
        Filter.in_('members', [uid]),
      ]),
      channelStateSort: const [SortOption.desc('last_message_at')],
      limit: 30,
    );
    _ctrl!.doInitialLoad();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _userSub?.cancel();
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor:          Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: AppColors.surfaceBase,
        appBar: AppBar(
          backgroundColor:         Colors.white,
          elevation:               0,
          surfaceTintColor:        Colors.transparent,
          automaticallyImplyLeading: false,
          title: Text('Inbox', style: AppText.title.copyWith(fontSize: 22)),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Container(height: 1, color: AppColors.surfaceMid),
          ),
        ),
        body: _ctrl == null
            ? const Center(
                child: CircularProgressIndicator(
                  color: AppColors.orange, strokeWidth: 2.5,
                ),
              )
            : StreamChannelListView(
          controller: _ctrl!,
          onChannelTap: (channel) => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => StreamChannel(
                channel: channel,
                child:   const ChatChannelScreen(),
              ),
            ),
          ),
          itemBuilder: (ctx, channels, index, defaultWidget) {
            final channel  = channels[index];
            final lastMsg  = channel.state?.messages.isNotEmpty == true
                ? channel.state!.messages.last
                : null;
            final unread   = channel.state?.unreadCount ?? 0;
            final name     = channel.extraData['name'] as String?
                ?? channel.name
                ?? 'Chat';

            return InkWell(
              onTap: () => Navigator.of(ctx).push(
                MaterialPageRoute(
                  builder: (_) => StreamChannel(
                    channel: channel,
                    child:   const ChatChannelScreen(),
                  ),
                ),
              ),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border(
                    bottom: BorderSide(color: AppColors.surfaceMid, width: 0.8),
                  ),
                ),
                child: Row(
                  children: [
                    // Avatar
                    Container(
                      width: 48, height: 48,
                      decoration: BoxDecoration(
                        gradient: AppColors.brandGradient,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Center(
                        child: PhosphorIcon(
                          PhosphorIconsBold.chatCircle,
                          color: Colors.white, size: 22,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),

                    // Text
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: AppText.chip.copyWith(
                              fontSize: 14,
                              color: AppColors.dark,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            lastMsg?.text ?? 'No messages yet',
                            style: AppText.bodySm.copyWith(
                              fontSize: 12,
                              color: unread > 0
                                  ? AppColors.dark
                                  : AppColors.muted,
                              fontWeight: unread > 0
                                  ? FontWeight.w600
                                  : FontWeight.normal,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),

                    // Unread badge
                    if (unread > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color:        AppColors.orange,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          '$unread',
                          style: const TextStyle(
                            color:      Colors.white,
                            fontSize:   11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
          emptyBuilder: (_) => Center(
            child: Padding(
              padding: const EdgeInsets.all(40),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 72, height: 72,
                    decoration: BoxDecoration(
                      color:  AppColors.orange.withValues(alpha: 0.1),
                      shape:  BoxShape.circle,
                    ),
                    child: Center(
                      child: PhosphorIcon(
                        PhosphorIconsBold.chatCircle,
                        color: AppColors.orange, size: 32,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'No messages yet',
                    style: AppText.title.copyWith(fontSize: 20),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Once a provider accepts your job,\nyou can chat with them here.',
                    style:     AppText.bodyMd,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
          loadingBuilder: (_) => const Center(
            child: CircularProgressIndicator(
              color:       AppColors.orange,
              strokeWidth: 2.5,
            ),
          ),
          errorBuilder: (ctx, err) => Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PhosphorIcon(PhosphorIconsBold.wifiX,
                    color: AppColors.error, size: 40),
                  const SizedBox(height: 16),
                  Text('Could not load chats',
                    style: AppText.title.copyWith(fontSize: 18)),
                  const SizedBox(height: 8),
                  Text(
                    err.toString(),
                    style: AppText.bodySm.copyWith(fontSize: 11, color: AppColors.muted),
                    textAlign: TextAlign.center,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 20),
                  ElevatedButton.icon(
                    onPressed: () {
                      _ctrl?.dispose();
                      _ctrl = null;
                      _userSub?.cancel();
                      _userSub = null;
                      setState(() {});
                      // Re-trigger didChangeDependencies logic
                      final client = StreamChat.of(context).client;
                      if (client.state.currentUser != null) {
                        _initController(client);
                      } else {
                        _userSub = client.state.currentUserStream.listen((u) {
                          if (u != null && _ctrl == null && mounted) {
                            _initController(client);
                          }
                        });
                      }
                    },
                    icon: const Icon(Icons.refresh, size: 16),
                    label: const Text('Retry'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.orange,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
