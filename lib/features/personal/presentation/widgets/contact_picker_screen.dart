import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../personal_contacts_provider.dart';
import '../personal_design_system.dart';

/// Shows the permission explanation dialog if needed, requests contacts permission,
/// and opens [ContactPickerScreen] when granted. Returns the selected [DeviceContact] or null.
Future<DeviceContact?> ensureContactsAccessAndPick(
  BuildContext context,
  WidgetRef ref,
) async {
  final notifier = ref.read(personalContactsProvider.notifier);
  await notifier.checkPermissionStatus();
  if (!context.mounted) return null;

  var current = ref.read(personalContactsProvider);

  if (current.permission == ContactPermissionState.unsupported) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Contacts access is not supported on this device. Please type the number.'),
      ),
    );
    return null;
  }

  if (current.permission == ContactPermissionState.permanentlyDenied) {
    await _showOpenSettingsDialog(context, notifier);
    return null;
  }

  if (!current.isGranted) {
    final allow = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: PersonalTheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Row(
          children: [
            Icon(Icons.contacts_rounded, color: PersonalTheme.primary, size: 24),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'Access Contacts',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: PersonalTheme.textPrimary,
                ),
              ),
            ),
          ],
        ),
        content: const Text(
          'Find and recharge your contacts easily. Allow A1 Recharge to access your contacts so you can select a mobile number without typing it manually.',
          style: TextStyle(
            fontSize: 15,
            height: 1.45,
            color: PersonalTheme.textSecondary,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            style: TextButton.styleFrom(minimumSize: const Size(48, 44)),
            child: const Text(
              'Not Now',
              style: TextStyle(fontWeight: FontWeight.w600, color: PersonalTheme.textMuted),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: PersonalTheme.primary,
              foregroundColor: Colors.white,
              elevation: 0,
              minimumSize: const Size(48, 44),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: const Text(
              'Allow Contacts',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );

    if (allow != true || !context.mounted) return null;

    final result = await notifier.requestPermissionAndLoad();
    if (!context.mounted) return null;

    if (result == ContactPermissionState.permanentlyDenied) {
      await _showOpenSettingsDialog(context, notifier);
      return null;
    }
    if (result != ContactPermissionState.granted) {
      return null;
    }
  }

  return Navigator.of(context).push<DeviceContact>(
    MaterialPageRoute(builder: (_) => const ContactPickerScreen()),
  );
}

Future<void> _showOpenSettingsDialog(
  BuildContext context,
  PersonalContactsNotifier notifier,
) async {
  await showDialog<void>(
    context: context,
    builder: (dialogCtx) => AlertDialog(
      backgroundColor: PersonalTheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: const Text(
        'Contacts Permission Needed',
        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
      ),
      content: const Text(
        'Contacts permission was turned off. You can enable it in Android App Settings to pick contacts directly.',
        style: TextStyle(fontSize: 15, height: 1.45, color: PersonalTheme.textSecondary),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogCtx).pop(),
          child: const Text('Not Now'),
        ),
        ElevatedButton(
          onPressed: () {
            Navigator.of(dialogCtx).pop();
            notifier.openDeviceSettings();
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: PersonalTheme.primary,
            foregroundColor: Colors.white,
            elevation: 0,
          ),
          child: const Text('Open Settings'),
        ),
      ],
    ),
  );
}

class ContactPickerScreen extends ConsumerStatefulWidget {
  const ContactPickerScreen({super.key});

  @override
  ConsumerState<ContactPickerScreen> createState() => _ContactPickerScreenState();
}

class _ContactPickerScreenState extends ConsumerState<ContactPickerScreen>
    with WidgetsBindingObserver {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(personalContactsProvider.notifier).refreshContacts();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final contactsState = ref.watch(personalContactsProvider);
    final filtered = ref.read(personalContactsProvider.notifier).search(_query);

    return Scaffold(
      backgroundColor: PersonalTheme.background,
      appBar: AppBar(
        backgroundColor: PersonalTheme.surface,
        foregroundColor: PersonalTheme.textPrimary,
        elevation: 0,
        title: const Text(
          'Select Contact',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Container(
              color: PersonalTheme.surface,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
              child: TextField(
                controller: _searchController,
                onChanged: (val) => setState(() => _query = val),
                style: const TextStyle(fontSize: 16),
                decoration: InputDecoration(
                  hintText: 'Search by name or mobile number',
                  hintStyle: const TextStyle(fontSize: 15, color: PersonalTheme.textMuted),
                  prefixIcon: const Icon(Icons.search_rounded, color: PersonalTheme.textMuted),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _query = '');
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: PersonalTheme.background,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: PersonalTheme.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: PersonalTheme.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: PersonalTheme.primary, width: 1.5),
                  ),
                ),
              ),
            ),
            const Divider(height: 1, color: PersonalTheme.divider),
            Expanded(
              child: _buildBody(contactsState, filtered),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(PersonalContactsState state, List<DeviceContact> filtered) {
    if (!state.isGranted && !state.isLoading) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.contacts_outlined, size: 48, color: PersonalTheme.primary),
              const SizedBox(height: 12),
              const Text(
                'Contacts access is required to browse your phonebook.',
                textAlign: TextAlign.center,
                style: PersonalTheme.itemSubtitle,
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () async {
                  final notifier = ref.read(personalContactsProvider.notifier);
                  if (state.permission == ContactPermissionState.permanentlyDenied) {
                    await notifier.openDeviceSettings();
                  } else {
                    await notifier.requestPermissionAndLoad();
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: PersonalTheme.primary,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(160, 48),
                ),
                child: Text(
                  state.permission == ContactPermissionState.permanentlyDenied
                      ? 'Open Settings'
                      : 'Allow Contacts',
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (state.isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: PersonalTheme.primary),
      );
    }

    if (filtered.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _query.isEmpty
                ? 'No contacts with valid 10-digit mobile numbers found.'
                : 'No contacts match "$_query".',
            textAlign: TextAlign.center,
            style: PersonalTheme.itemSubtitle,
          ),
        ),
      );
    }

    return Scrollbar(
      child: ListView.separated(
        itemCount: filtered.length,
        separatorBuilder: (_, __) => const Divider(height: 1, color: PersonalTheme.divider),
        itemBuilder: (context, index) {
          final contact = filtered[index];
          return ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            minVerticalPadding: 10,
            leading: CircleAvatar(
              radius: 22,
              backgroundColor: PersonalTheme.primarySoft,
              child: Text(
                contact.initials,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: PersonalTheme.primary,
                ),
              ),
            ),
            title: Text(
              contact.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PersonalTheme.itemTitle,
            ),
            subtitle: Text(
              contact.phoneNumber,
              style: PersonalTheme.itemSubtitle,
            ),
            trailing: const Icon(Icons.chevron_right_rounded, color: PersonalTheme.textMuted),
            onTap: () => Navigator.of(context).pop(contact),
          );
        },
      ),
    );
  }
}
