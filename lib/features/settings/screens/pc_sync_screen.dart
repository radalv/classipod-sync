import 'package:classipod/core/navigation/routes.dart';
import 'package:classipod/core/sync/pc_sync_controller.dart';
import 'package:classipod/core/sync/sync_engine.dart';
import 'package:classipod/features/custom_screen_elements/custom_screen.dart';
import 'package:classipod/features/settings/widgets/settings_list_tile.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum _PcSyncItems { syncNow, musicFolder, pair, forget }

/// Sync with the iTunes Bridge app on the PC (iTunes): songs, playlists,
/// and play counts, skips and ratings both ways.
class PcSyncScreen extends ConsumerStatefulWidget {
  const PcSyncScreen({super.key});

  @override
  ConsumerState<PcSyncScreen> createState() => _PcSyncScreenState();
}

class _PcSyncScreenState extends ConsumerState<PcSyncScreen>
    with CustomScreen {
  bool _handling = false;

  @override
  String get routeName => Routes.pcSync.name;

  @override
  List<_PcSyncItems> get displayItems => [
    _PcSyncItems.syncNow,
    _PcSyncItems.musicFolder,
    _PcSyncItems.pair,
    if (ref.read(pcSyncProvider).paired) _PcSyncItems.forget,
  ];

  @override
  Future<void> onSelectPressed() =>
      _action(displayItems[selectedDisplayItem]);

  Future<void> _action(_PcSyncItems item) async {
    if (_handling) return;
    _handling = true;
    final sync = ref.read(pcSyncProvider.notifier);
    try {
      setState(() => selectedDisplayItem = displayItems.indexOf(item));
      switch (item) {
        case _PcSyncItems.syncNow:
          if (ref.read(pcSyncProvider).busy) {
            sync.cancel();
          } else {
            await sync.syncNow();
          }
        case _PcSyncItems.musicFolder:
          await sync.chooseMusicFolder();
        case _PcSyncItems.pair:
          await showCupertinoDialog<void>(
            context: context,
            builder: (_) => const PairPcDialog(),
          );
        case _PcSyncItems.forget:
          final ok = await showCupertinoDialog<bool>(
            context: context,
            builder: (context) => CupertinoAlertDialog(
              title: const Text('Forget this PC?'),
              content: const Text(
                'Music already copied stays on the phone. Plays not yet '
                'sent to the PC are dropped. You can pair again later.',
              ),
              actions: [
                CupertinoDialogAction(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: const Text('Cancel'),
                ),
                CupertinoDialogAction(
                  isDestructiveAction: true,
                  onPressed: () => Navigator.of(context).pop(true),
                  child: const Text('Forget'),
                ),
              ],
            ),
          );
          if (ok == true) {
            await sync.forgetPc();
            setState(() => selectedDisplayItem = 0);
          }
      }
    } finally {
      _handling = false;
    }
  }

  String _title(_PcSyncItems item, PcSyncView v) => switch (item) {
    _PcSyncItems.syncNow => v.busy ? 'Cancel sync' : 'Sync Now',
    _PcSyncItems.musicFolder => 'Music Folder',
    _PcSyncItems.pair => v.paired ? 'Pair Again' : 'Pair with PC',
    _PcSyncItems.forget => 'Forget PC',
  };

  String? _value(_PcSyncItems item, PcSyncView v) => switch (item) {
    _PcSyncItems.syncNow => _progressText(v),
    _PcSyncItems.musicFolder =>
      v.musicFolder == null ? 'Not set' : v.musicFolder!.split('/').last,
    _PcSyncItems.pair => v.paired ? v.pcName : null,
    _PcSyncItems.forget => null,
  };

  static String? _progressText(PcSyncView v) {
    final p = v.progress;
    if (p == null) return null;
    return switch (p.stage) {
      'files' => '${p.done}/${p.total}',
      'stats' => 'Plays',
      'manifest' => 'List',
      'playlists' => 'Playlists',
      _ => '…',
    };
  }

  static String _status(PcSyncView v) {
    if (!v.ready) return '';
    if (!v.paired) {
      return 'Not paired. In iTunes Bridge on the PC, open Phones, click '
          '"Pair a phone", then choose Pair with PC here.';
    }
    final where = v.connected
        ? 'Connected${v.viaUsb ? ' by USB' : ' on Wi-Fi'}'
        : 'PC not found';
    final last = v.lastSync == null ? 'never synced' : 'last ${_ago(v.lastSync!)}';
    final current = v.progress?.current;
    return [
      '${v.pcName ?? 'PC'}: $where, $last. '
          '${v.songsFromPc} songs and ${v.playlistsFromPc} playlists '
          'from the PC'
          '${v.pendingStats > 0 ? ', ${v.pendingStats} with plays to send' : ''}.',
      if (current != null) current,
      if (v.message != null && v.message != 'ok') v.message!,
    ].join('\n');
  }

  static String _ago(DateTime t) {
    final d = DateTime.now().toUtc().difference(t);
    if (d.inMinutes < 1) return 'just now';
    if (d.inHours < 1) return '${d.inMinutes} min ago';
    if (d.inDays < 1) return '${d.inHours} h ago';
    return '${d.inDays} days ago';
  }

  @override
  Widget build(BuildContext context) {
    final v = ref.watch(pcSyncProvider);
    final items = displayItems;
    if (selectedDisplayItem >= items.length) selectedDisplayItem = 0;
    return CupertinoPageScaffold(
      resizeToAvoidBottomInset: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: CupertinoScrollbar(
              controller: scrollController,
              child: ListView.builder(
                controller: scrollController,
                shrinkWrap: true,
                itemCount: items.length,
                itemBuilder: (context, index) => SettingsListTile(
                  text: _title(items[index], v),
                  value: _value(items[index], v),
                  isSelected: selectedDisplayItem == index,
                  onTap: () async => _action(items[index]),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 6, 4),
            child: Text(
              _status(v),
              maxLines: 6,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: v.messageIsError
                    ? CupertinoColors.systemRed
                    : CupertinoColors.secondaryLabel.resolveFrom(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class PairPcDialog extends ConsumerStatefulWidget {
  const PairPcDialog({super.key});

  @override
  ConsumerState<PairPcDialog> createState() => _PairPcDialogState();
}

class _PairPcDialogState extends ConsumerState<PairPcDialog> {
  final _code = TextEditingController();
  final _address = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _pair() async {
    final code = _code.text.replaceAll(RegExp(r'\D'), '');
    if (code.length != 6) {
      setState(() => _error = 'Enter the 6-digit code shown on the PC.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final sync = ref.read(pcSyncProvider.notifier);
    try {
      final pcs = await sync.findPcs(address: _address.text);
      final open = pcs.where((p) => p.pairing).toList();
      if (open.isEmpty) {
        throw SyncException(
          pcs.isEmpty
              ? 'No PC found. Plug in USB with USB debugging on, or turn on '
                    'Wi-Fi sync on the PC (or type its address below).'
              : 'Found ${pcs.first.name}, but pairing is not open there. '
                    'Click "Pair a phone" on the PC.',
        );
      }
      await sync.pair(open.first, code);
      if (mounted) Navigator.of(context).pop();
    } on SyncException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'Pairing failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return CupertinoAlertDialog(
      title: const Text('Pair with PC'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 8),
          const Text(
            'On the PC, open iTunes Bridge > Phones > "Pair a phone" and type '
            'the code it shows.',
          ),
          const SizedBox(height: 10),
          CupertinoTextField(
            controller: _code,
            placeholder: '6-digit code',
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            autofocus: true,
            maxLength: 7,
            enabled: !_busy,
            onSubmitted: (_) => _pair(),
          ),
          const SizedBox(height: 8),
          CupertinoTextField(
            controller: _address,
            placeholder: 'PC address (optional)',
            keyboardType: TextInputType.url,
            enabled: !_busy,
          ),
          if (_busy) ...[
            const SizedBox(height: 10),
            const CupertinoActivityIndicator(),
          ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: const TextStyle(color: CupertinoColors.systemRed),
            ),
          ],
        ],
      ),
      actions: [
        CupertinoDialogAction(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        CupertinoDialogAction(
          isDefaultAction: true,
          onPressed: _busy ? null : _pair,
          child: const Text('Pair'),
        ),
      ],
    );
  }
}
