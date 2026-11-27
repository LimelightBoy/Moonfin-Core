import 'package:flutter/material.dart';

import '../../data/services/plus_vpn.dart';

/// Moonfin Plus: the country the connection shows up in, with its flag.
/// Selecting it opens ExpressVPN to change server.
class PlusVpnChip extends StatefulWidget {
  const PlusVpnChip({super.key});

  @override
  State<PlusVpnChip> createState() => _PlusVpnChipState();
}

class _PlusVpnChipState extends State<PlusVpnChip> {
  final _vpn = PlusVpn.instance;

  @override
  void initState() {
    super.initState();
    _vpn.refresh();
  }

  Future<void> _open() async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final opened = await _vpn.openExpressVpn();
    if (!opened) {
      messenger?.showSnackBar(
        const SnackBar(content: Text("ExpressVPN isn't installed on this device")),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<PlusConnection?>(
      valueListenable: _vpn.connection,
      builder: (context, connection, _) {
        final flag = connection?.flag ?? '';
        final where = connection?.country ?? connection?.countryCode;
        final label = where == null
            ? 'Checking connection'
            : '${flag.isEmpty ? '' : '$flag '}$where'
                  '${connection?.vpn == true ? ' · VPN' : ''}';
        return Tooltip(
          message: 'Change ExpressVPN server',
          child: ActionChip(
            avatar: const Icon(Icons.vpn_lock, size: 18),
            label: Text(label),
            onPressed: _open,
          ),
        );
      },
    );
  }
}
