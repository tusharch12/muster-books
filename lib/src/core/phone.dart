/// Turns a stored phone number into the exact digit string a `wa.me` link
/// needs, or `null` when the number cannot be used at all.
///
/// Three places in this app store a bare, locally-formatted phone number
/// with no country code - `Worker.phone`, `LedgerParty.phone` and
/// `Bill.customerPhone` for a walk-in sale - and all three need the same
/// answer to "is this usable, and if so what does the international form
/// look like." Before this function existed that question would have been
/// answered three times, in three screens, with three chances to disagree
/// on what "malformed" means. One function, one house rule: strip whatever
/// punctuation the owner typed (spaces, hyphens, parentheses, a leading
/// `+`), and the result must be exactly 10 digits - no more, no less - or
/// this returns `null` and the caller is expected to block the action
/// rather than guess at a fixed-up number. A `wa.me` link built from a
/// wrong-length number either opens the wrong chat or no chat at all, which
/// is a worse failure than refusing to build the link.
///
/// See `docs/messaging-requirements.md` §4 - this is the "single shared
/// phone-formatting function" that section calls for, so a raise in strictness
/// here (or a future second country code) only ever needs to change in one
/// place.
String? toWhatsAppNumber(String? raw, {String countryCode = '91'}) {
  if (raw == null) return null;
  final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.length != 10) return null;
  return '$countryCode$digits';
}
