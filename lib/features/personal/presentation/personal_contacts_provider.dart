import 'package:flutter/foundation.dart';
import 'package:flutter_contacts/flutter_contacts.dart' hide PermissionStatus;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/providers/core_providers.dart';
import '../../../core/utils/operator_formatter.dart';
import '../../history/presentation/history_providers.dart';
import '../../wallet/domain/models/wallet_transaction.dart';
import 'personal_providers.dart';

enum ContactPermissionState {
  unknown,
  notGranted,
  granted,
  permanentlyDenied,
  unsupported,
}

class DeviceContact {
  const DeviceContact({
    required this.id,
    required this.displayName,
    required this.phoneNumber,
  });

  final String id;
  final String displayName;
  final String phoneNumber;

  String get initials {
    final parts = displayName.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '#';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }
}

class PersonalRecentContact {
  const PersonalRecentContact({
    required this.displayName,
    required this.mobileNumber,
    required this.operatorCode,
    required this.operatorName,
    this.circleCode,
    this.isPhoneContactMatched = false,
  });

  final String displayName;
  final String mobileNumber;
  final String operatorCode;
  final String operatorName;
  final String? circleCode;
  final bool isPhoneContactMatched;

  String get initials {
    final parts = displayName.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '#';
    if (RegExp(r'^\d').hasMatch(parts.first)) return '#';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }
}

class PersonalContactsState {
  const PersonalContactsState({
    this.permission = ContactPermissionState.unknown,
    this.contacts = const [],
    this.contactsByNumber = const {},
    this.isLoading = false,
    this.hasAskedInSession = false,
    this.error,
  });

  final ContactPermissionState permission;
  final List<DeviceContact> contacts;
  final Map<String, DeviceContact> contactsByNumber;
  final bool isLoading;
  final bool hasAskedInSession;
  final String? error;

  bool get isGranted => permission == ContactPermissionState.granted;

  PersonalContactsState copyWith({
    ContactPermissionState? permission,
    List<DeviceContact>? contacts,
    Map<String, DeviceContact>? contactsByNumber,
    bool? isLoading,
    bool? hasAskedInSession,
    String? error,
    bool clearError = false,
  }) {
    return PersonalContactsState(
      permission: permission ?? this.permission,
      contacts: contacts ?? this.contacts,
      contactsByNumber: contactsByNumber ?? this.contactsByNumber,
      isLoading: isLoading ?? this.isLoading,
      hasAskedInSession: hasAskedInSession ?? this.hasAskedInSession,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

abstract class ContactsDataSource {
  Future<ContactPermissionState> checkPermission();
  Future<ContactPermissionState> requestPermission();
  Future<List<DeviceContact>> loadContacts();
  Future<bool> openSettings();
}

class FlutterContactsDataSource implements ContactsDataSource {
  @override
  Future<ContactPermissionState> checkPermission() async {
    if (kIsWeb) return ContactPermissionState.unsupported;
    try {
      final status = await Permission.contacts.status;
      return _mapPermissionStatus(status);
    } catch (_) {
      return ContactPermissionState.unsupported;
    }
  }

  @override
  Future<ContactPermissionState> requestPermission() async {
    if (kIsWeb) return ContactPermissionState.unsupported;
    try {
      final status = await Permission.contacts.request();
      return _mapPermissionStatus(status);
    } catch (_) {
      return ContactPermissionState.unsupported;
    }
  }

  ContactPermissionState _mapPermissionStatus(PermissionStatus status) {
    if (status.isGranted || status.isLimited) {
      return ContactPermissionState.granted;
    }
    if (status.isPermanentlyDenied || status.isRestricted) {
      return ContactPermissionState.permanentlyDenied;
    }
    return ContactPermissionState.notGranted;
  }

  @override
  Future<List<DeviceContact>> loadContacts() async {
    if (kIsWeb) return const [];
    final rawContacts = await FlutterContacts.getAll(
      properties: {ContactProperty.name, ContactProperty.phone},
    );

    final byNumber = <String, DeviceContact>{};
    for (final c in rawContacts) {
      final name = (c.displayName ?? '').trim();
      for (final p in c.phones) {
        final normalized = normalizeIndianMobile(p.number);
        if (normalized == null) continue;
        byNumber.putIfAbsent(
          normalized,
          () => DeviceContact(
            id: c.id ?? normalized,
            displayName: name.isNotEmpty ? name : normalized,
            phoneNumber: normalized,
          ),
        );
      }
    }

    final list = byNumber.values.toList()
      ..sort((a, b) => a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()));
    return list;
  }

  @override
  Future<bool> openSettings() => openAppSettings();
}

/// Normalizes a phone string into a valid 10-digit Indian mobile number, or null.
String? normalizeIndianMobile(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  var digits = raw.replaceAll(RegExp(r'\D'), '');
  if (digits.length == 12 && digits.startsWith('91')) {
    digits = digits.substring(2);
  } else if (digits.length == 11 && digits.startsWith('0')) {
    digits = digits.substring(1);
  } else if (digits.length > 10) {
    digits = digits.substring(digits.length - 10);
  }
  if (digits.length != 10) return null;
  if (!RegExp(r'^[6-9]\d{9}$').hasMatch(digits)) return null;
  return digits;
}

final contactsDataSourceProvider = Provider<ContactsDataSource>((ref) {
  return FlutterContactsDataSource();
});

class PersonalContactsNotifier extends Notifier<PersonalContactsState> {
  bool _hasLoadedOnce = false;

  @override
  PersonalContactsState build() {
    final isPersonal = ref.watch(sessionProvider).valueOrNull?.isPersonal ?? false;
    if (!isPersonal) {
      _hasLoadedOnce = false;
      return const PersonalContactsState();
    }
    Future.microtask(checkPermissionStatus);
    return const PersonalContactsState();
  }

  Future<void> checkPermissionStatus() async {
    final isPersonal = ref.read(sessionProvider).valueOrNull?.isPersonal ?? false;
    if (!isPersonal) return;

    final source = ref.read(contactsDataSourceProvider);
    final status = await source.checkPermission();

    if (status != ContactPermissionState.granted) {
      _hasLoadedOnce = false;
      state = state.copyWith(
        permission: status,
        contacts: const [],
        contactsByNumber: const {},
      );
      return;
    }

    state = state.copyWith(permission: status);
    if (!_hasLoadedOnce) {
      await _loadContactsInternal();
    }
  }

  Future<ContactPermissionState> requestPermissionAndLoad() async {
    final isPersonal = ref.read(sessionProvider).valueOrNull?.isPersonal ?? false;
    if (!isPersonal) return ContactPermissionState.unsupported;

    final source = ref.read(contactsDataSourceProvider);
    final status = await source.requestPermission();
    state = state.copyWith(permission: status, hasAskedInSession: true, clearError: true);

    if (status == ContactPermissionState.granted) {
      await _loadContactsInternal(force: true);
    }
    return status;
  }

  Future<void> refreshContacts() async {
    await checkPermissionStatus();
    if (state.isGranted) {
      await _loadContactsInternal(force: true);
    }
  }

  Future<void> openDeviceSettings() async {
    await ref.read(contactsDataSourceProvider).openSettings();
  }

  Future<void> _loadContactsInternal({bool force = false}) async {
    if (state.isLoading || (_hasLoadedOnce && !force)) return;
    state = state.copyWith(isLoading: true, clearError: true);

    try {
      final list = await ref.read(contactsDataSourceProvider).loadContacts();
      final byNumber = <String, DeviceContact>{
        for (final c in list) c.phoneNumber: c,
      };
      _hasLoadedOnce = true;
      state = state.copyWith(
        contacts: list,
        contactsByNumber: byNumber,
        isLoading: false,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: 'Unable to load contacts.',
      );
    }
  }

  List<DeviceContact> search(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return state.contacts;
    final digitsQuery = q.replaceAll(RegExp(r'\D'), '');

    return state.contacts.where((c) {
      if (c.displayName.toLowerCase().contains(q)) return true;
      if (digitsQuery.isNotEmpty && c.phoneNumber.contains(digitsQuery)) return true;
      return c.phoneNumber.contains(q);
    }).toList();
  }
}

final personalContactsProvider = NotifierProvider<PersonalContactsNotifier, PersonalContactsState>(
  PersonalContactsNotifier.new,
);

/// Combines recent mobile recharges & frequent numbers, resolving names locally
/// from the device phonebook when contact permission is granted.
final personalRecentContactsProvider = Provider.autoDispose<List<PersonalRecentContact>>((ref) {
  final isPersonal = ref.watch(sessionProvider).valueOrNull?.isPersonal ?? false;
  if (!isPersonal) return const [];

  final phoneContactsMap = ref.watch(personalContactsProvider.select((s) => s.contactsByNumber));
  final frequent = ref.watch(frequentNumbersProvider).valueOrNull ?? const <FrequentNumber>[];
  final txns = ref.watch(historyTransactionsProvider).valueOrNull ?? const <WalletTransaction>[];

  final seenNumbers = <String>{};
  final result = <PersonalRecentContact>[];

  void addEntry({
    required String rawNumber,
    required String operatorCode,
    required String operatorName,
    String? circleCode,
  }) {
    final mobile = normalizeIndianMobile(rawNumber);
    if (mobile == null || !seenNumbers.add(mobile)) return;
    final matched = phoneContactsMap[mobile];
    result.add(
      PersonalRecentContact(
        displayName: matched?.displayName ?? mobile,
        mobileNumber: mobile,
        operatorCode: operatorCode,
        operatorName: OperatorFormatter.getDisplayOperatorName(
          operatorName.isNotEmpty ? operatorName : operatorCode,
        ),
        circleCode: circleCode,
        isPhoneContactMatched: matched != null,
      ),
    );
  }

  // Prioritize most recent mobile recharge transactions first
  for (final txn in txns) {
    if (txn.serviceType.toLowerCase().contains('mobile') ||
        txn.category == TransactionCategory.recharge) {
      addEntry(
        rawNumber: txn.customerIdentifier,
        operatorCode: '',
        operatorName: txn.operatorName,
      );
    }
  }

  // Then add frequent numbers from backend history
  for (final freq in frequent) {
    addEntry(
      rawNumber: freq.mobileNumber,
      operatorCode: freq.operatorCode,
      operatorName: freq.operatorName,
      circleCode: freq.circleCode,
    );
  }

  return result;
});
