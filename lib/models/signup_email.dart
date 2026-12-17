/// Email domains that can create a TripMate account.
const allowedSignUpDomains = ['gmail.com', 'sabanciuniv.edu'];

/// Whether [email] ends with one of [allowedSignUpDomains]. Case and
/// surrounding spaces are ignored.
bool isAllowedSignUpEmail(String email) {
  final at = email.trim().lastIndexOf('@');
  if (at < 1) return false;
  final domain = email.trim().substring(at + 1).toLowerCase();
  return allowedSignUpDomains.contains(domain);
}

/// Shown when a sign-up email uses another domain.
const signUpDomainMessage = 'Use a @gmail.com or @sabanciuniv.edu address';
