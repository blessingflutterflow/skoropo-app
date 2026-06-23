import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';

/// Hosts Paystack's checkout page in a WebView.
/// Pops with [true] on payment success, [false] on cancel/failure.
class PaymentScreen extends StatefulWidget {
  final String authorizationUrl;
  final String reference;
  final String bookingId;
  final double amountRands;

  const PaymentScreen({
    super.key,
    required this.authorizationUrl,
    required this.reference,
    required this.bookingId,
    required this.amountRands,
  });

  @override
  State<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends State<PaymentScreen> {
  late final WebViewController _ctrl;
  bool _loading = true;
  bool _finished = false;

  // Paystack redirects to these after checkout (intercepted before loading)
  static const _successHosts = ['pay.skoropo.app'];
  static const _cancelPaths  = ['/cancelled', '/close'];

  @override
  void initState() {
    super.initState();
    _ctrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onPageStarted:  (_) => setState(() => _loading = true),
        onPageFinished: (_) => setState(() => _loading = false),
        onNavigationRequest: _handleNavigation,
      ))
      ..loadRequest(Uri.parse(widget.authorizationUrl));
  }

  NavigationDecision _handleNavigation(NavigationRequest req) {
    final uri = Uri.tryParse(req.url);
    if (uri == null) return NavigationDecision.navigate;

    // Paystack redirects to our callback_url with trxref on success
    final onSuccess = _successHosts.any((h) => uri.host.contains(h)) &&
                      uri.path.contains('/done');

    if (onSuccess && !_finished) {
      _finished = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).pop(true);
      });
      return NavigationDecision.prevent;
    }

    // Paystack's own close/cancel redirect
    final onCancel = _cancelPaths.any((p) => uri.path.contains(p));
    if (onCancel && !_finished) {
      _finished = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).pop(false);
      });
      return NavigationDecision.prevent;
    }

    return NavigationDecision.navigate;
  }

  Future<bool> _onWillPop() async {
    if (_finished) return true;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Cancel payment?',
          style: AppText.title.copyWith(fontSize: 18)),
        content: Text(
          'Your payment has not been processed yet. Cancel anyway?',
          style: AppText.bodySm,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Continue paying',
              style: AppText.chip.copyWith(color: AppColors.orange)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Yes, cancel',
              style: AppText.chip.copyWith(color: AppColors.error)),
          ),
        ],
      ),
    );
    if (confirm == true) {
      _finished = true;
      if (mounted) Navigator.of(context).pop(false);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor:          Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
      ),
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) async {
          if (!didPop) await _onWillPop();
        },
        child: Scaffold(
          backgroundColor: Colors.white,
          appBar: AppBar(
            backgroundColor:          Colors.white,
            elevation:                0,
            surfaceTintColor:         Colors.transparent,
            automaticallyImplyLeading: false,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Secure Payment',
                  style: AppText.title.copyWith(fontSize: 17)),
                Text(
                  'R${widget.amountRands.toStringAsFixed(0)} · Ref: ${widget.reference.length > 16 ? widget.reference.substring(0, 16) : widget.reference}',
                  style: AppText.bodySm.copyWith(fontSize: 11),
                ),
              ],
            ),
            actions: [
              GestureDetector(
                onTap: _onWillPop,
                child: Padding(
                  padding: const EdgeInsets.only(right: 16),
                  child: PhosphorIcon(PhosphorIconsBold.x,
                    color: AppColors.dark, size: 20),
                ),
              ),
            ],
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(1),
              child: Container(height: 1, color: AppColors.surfaceMid),
            ),
          ),
          body: Stack(
            children: [
              WebViewWidget(controller: _ctrl),
              if (_loading)
                const Center(child: CircularProgressIndicator()),
            ],
          ),
        ),
      ),
    );
  }
}
