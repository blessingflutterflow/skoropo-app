import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:stream_chat_flutter/stream_chat_flutter.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/services/video_service.dart';
import '../../call/screens/call_screen.dart';

class ChatChannelScreen extends StatelessWidget {
  const ChatChannelScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final channel = StreamChannel.of(context).channel;
    final chatName = channel.extraData['name'] as String? ?? 'Chat';

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: AppColors.surfaceBase,

        appBar: AppBar(
          backgroundColor: Colors.white,
          elevation: 0,
          surfaceTintColor: Colors.transparent,
          leading: GestureDetector(
            onTap: () => Navigator.of(context).pop(),
            child: const Icon(
              Icons.arrow_back_ios_new,
              size: 18,
              color: AppColors.dark,
            ),
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(chatName, style: AppText.title.copyWith(fontSize: 16)),
              StreamBuilder<List<Member>>(
                stream: channel.state?.membersStream,
                builder: (ctx, snap) {
                  final count = snap.data?.length ?? 0;
                  return Text(
                    '$count participant${count == 1 ? '' : 's'}',
                    style: AppText.bodySm.copyWith(fontSize: 11),
                  );
                },
              ),
            ],
          ),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Container(height: 1, color: AppColors.surfaceMid),
          ),
          actions: [_CallButton(channel: channel)],
        ),

        body: Column(
          children: [
            Expanded(
              child: StreamMessageListView(
                threadBuilder: (_, parent) => _ThreadPage(parent: parent!),
                // Inject location attachment builder before the defaults
                messageBuilder: (ctx, details, messages, defaultWidget) {
                  return defaultWidget.copyWith(
                    attachmentBuilders: [
                      const _LocationAttachmentBuilder(),
                      ...StreamAttachmentWidgetBuilder.defaultBuilders(
                        message: details.message,
                      ),
                    ],
                  );
                },
              ),
            ),
            // Shows "X is typing…" when the other party is typing
            const StreamTypingIndicator(),
            StreamMessageInput(
              sendButtonLocation: SendButtonLocation.inside,
              actionsLocation: ActionsLocation.leftInside,
              showCommandsButton: false,
              // Prepend the location share button before Stream's default actions
              actionsBuilder: (ctx, defaultActions) => [
                _LocationShareButton(channel: channel),
                ...defaultActions,
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ── Call button in app bar ────────────────────────────────
class _CallButton extends StatefulWidget {
  final Channel channel;
  const _CallButton({required this.channel});

  @override
  State<_CallButton> createState() => _CallButtonState();
}

class _CallButtonState extends State<_CallButton> {
  bool _calling = false;

  Future<void> _start() async {
    if (_calling) return;
    setState(() => _calling = true);
    try {
      final myUid = FirebaseAuth.instance.currentUser?.uid ?? '';
      final members = widget.channel.state?.members ?? [];
      final other = members.firstWhere(
        (m) => m.userId != myUid,
        orElse: () => members.first,
      );
      final bookingId = (widget.channel.id ?? '').replaceFirst('booking_', '');
      final call = await VideoService.startCall(bookingId, other.userId ?? '');
      if (!mounted || call == null) return;
      Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => CallScreen(call: call)));
    } catch (_) {
    } finally {
      if (mounted) setState(() => _calling = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: _start,
      child: Container(
        width: 36,
        height: 36,
        margin: const EdgeInsets.only(right: 12),
        decoration: BoxDecoration(
          gradient: _calling ? null : AppColors.brandGradient,
          color: _calling ? AppColors.surfaceMid : null,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Center(
          child: _calling
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.orange,
                  ),
                )
              : PhosphorIcon(
                  PhosphorIconsBold.phone,
                  color: Colors.white,
                  size: 16,
                ),
        ),
      ),
    );
  }
}

// ── Custom attachment builder for location pins ───────────
class _LocationAttachmentBuilder extends StreamAttachmentWidgetBuilder {
  const _LocationAttachmentBuilder();

  @override
  bool canHandle(Message message, Map<String, List<Attachment>> attachments) {
    return attachments.containsKey('location');
  }

  @override
  Widget build(
    BuildContext context,
    Message message,
    Map<String, List<Attachment>> attachments,
  ) {
    final att = attachments['location']!.first;
    final lat = (att.extraData['lat'] as num?)?.toDouble();
    final lng = (att.extraData['lng'] as num?)?.toDouble();
    if (lat == null || lng == null) return const SizedBox.shrink();
    return _LocationCard(lat: lat, lng: lng);
  }
}

// ── Location share action button ──────────────────────────
class _LocationShareButton extends StatefulWidget {
  final Channel channel;
  const _LocationShareButton({required this.channel});

  @override
  State<_LocationShareButton> createState() => _LocationShareButtonState();
}

class _LocationShareButtonState extends State<_LocationShareButton> {
  bool _sending = false;

  Future<void> _share() async {
    if (_sending) return;
    setState(() => _sending = true);
    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
        ),
      ).timeout(const Duration(seconds: 8));

      await widget.channel.sendMessage(
        Message(
          text: '',
          attachments: [
            Attachment(
              type: 'location',
              extraData: {'lat': pos.latitude, 'lng': pos.longitude},
            ),
          ],
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not get location. Try again.')),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _sending
        ? const Padding(
            padding: EdgeInsets.all(10),
            child: SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.orange,
              ),
            ),
          )
        : IconButton(
            icon: PhosphorIcon(
              PhosphorIconsBold.mapPin,
              size: 20,
              color: AppColors.orange,
            ),
            tooltip: 'Share location',
            onPressed: _share,
          );
  }
}

// ── Location attachment card ──────────────────────────────
class _LocationCard extends StatelessWidget {
  final double lat;
  final double lng;
  const _LocationCard({required this.lat, required this.lng});

  Future<void> _openMaps() async {
    final uri = Uri.parse(
      'https://www.google.com/maps/search/?api=1&query=$lat,$lng',
    );
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: _openMaps,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.surfaceMid),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                gradient: AppColors.brandGradient,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Center(
                child: Icon(
                  Icons.location_on_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Shared Location',
                    style: AppText.chip.copyWith(
                      fontSize: 13,
                      color: AppColors.dark,
                    ),
                  ),
                  Text(
                    '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}',
                    style: AppText.bodySm.copyWith(fontSize: 11),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Tap to open in Maps',
                    style: AppText.bodySm.copyWith(
                      fontSize: 10,
                      color: AppColors.orange,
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
}

// ── Thread reply page ─────────────────────────────────────
class _ThreadPage extends StatelessWidget {
  final Message parent;
  const _ThreadPage({required this.parent});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        title: Text('Thread', style: AppText.title.copyWith(fontSize: 18)),
        leading: GestureDetector(
          onTap: () => Navigator.of(context).pop(),
          child: const Icon(
            Icons.arrow_back_ios_new,
            size: 18,
            color: AppColors.dark,
          ),
        ),
      ),
      body: Column(
        children: [
          Expanded(child: StreamMessageListView(parentMessage: parent)),
          StreamMessageInput(sendButtonLocation: SendButtonLocation.inside),
        ],
      ),
    );
  }
}
