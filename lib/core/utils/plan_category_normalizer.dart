class PlanCategoryNormalizer {
  static String normalize(String rawCategory) {
    final trimmed = rawCategory.trim();
    final lower = trimmed.toLowerCase();

    if (lower.contains('recommended')) return 'Recommended';
    if (lower.contains('truly unlimited') || lower.contains('fully unlimited')) return 'Truly Unlimited';
    if (lower.contains('unlimited 5g')) return '5G';
    if (lower.contains('top data') || lower == 'data' || lower.contains('data packs')) return 'Data';
    if (lower.contains('topup') || lower.contains('top up') || lower.contains('talktime')) return 'Top Up';
    if (lower.contains('romaing') || lower.contains('roaming')) return 'Roaming';
    if (lower.contains('content')) return 'Content Packs';
    if (lower.contains('inflight')) return 'Inflight Roaming';
    if (lower.contains('app exclusive')) return 'App Exclusive';
    if (lower.contains('plan vouchers') || lower == 'plan voucher') return 'Plan Vouchers';
    if (lower.contains('other')) return 'Other Packs';

    // Capitalize words nicely if unknown category
    return trimmed.split(' ').map((w) {
      if (w.isEmpty) return w;
      return w[0].toUpperCase() + w.substring(1).toLowerCase();
    }).join(' ');
  }
}
