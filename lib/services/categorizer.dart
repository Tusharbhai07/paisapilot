/// Keyword rules tuned for Australian merchants and Indian bank narrations.
/// Earlier rules win. Users can still change any category by hand.
class Categorizer {
  static const List<(String, List<String>)> _rules = [
    ('Loan repayment', ['credila', ' emi ', 'loan repay', 'education loan', 'hdfc credila']),
    ('Remittance to India', ['wise', 'transferwise', 'remitly', 'western union', 'instarem', 'remit', 'inward remittance', 'sbi remit', 'xoom', 'ofx']),
    ('Income', ['salary', 'payroll', 'wages', 'pay from', 'fortnightly pay', 'stipend', 'scholarship', 'interest credit', 'int.pd', 'interest paid']),
    ('Rent', [' rent', 'realestate', 'real estate', 'property mgmt', 'ray white', 'lj hooker', 'domain', 'bond']),
    ('Groceries', ['woolworths', 'coles', 'aldi', ' iga ', 'harris farm', 'costco', 'indian grocer', 'spice', 'bigbasket', 'dmart']),
    ('Eating out', ['mcdonald', 'kfc', 'hungry jack', 'uber eats', 'ubereats', 'doordash', 'menulog', 'cafe', 'restaurant', 'pizza', 'grill', 'swiggy', 'zomato', 'starbucks', 'guzman']),
    ('Transport', ['opal', 'transport for nsw', 'myki', 'go card', 'uber', 'didi', ' ola ', 'shell', 'bp ', 'ampol', '7-eleven', 'caltex', 'linkt', 'parking', 'petrol']),
    ('Utilities', ['agl', 'origin energy', 'energyaustralia', 'red energy', 'sydney water', 'electricity', 'gas bill']),
    ('Phone & internet', ['telstra', 'optus', 'vodafone', 'tpg', 'aussie broadband', 'belong', 'amaysim', ' boost ', 'jio', 'airtel']),
    ('Health', ['chemist', 'pharmacy', 'priceline', 'medibank', 'bupa', ' nib ', 'allianz care', ' ahm ', 'doctor', 'medical', 'dental', 'physio']),
    ('Subscriptions', ['netflix', 'spotify', 'disney', ' stan ', 'youtube premium', 'apple.com', 'icloud', 'google storage', 'chatgpt', 'anthropic', 'claude.ai', 'prime video', 'binge']),
    ('Shopping', ['amazon', 'kmart', 'target', 'big w', 'jb hi-fi', 'jb hifi', 'officeworks', 'ikea', 'myer', 'david jones', 'uniqlo', 'bunnings', 'flipkart', 'myntra']),
    ('Entertainment', ['cinema', 'hoyts', 'event cinemas', 'ticketek', 'ticketmaster', 'steam', 'playstation']),
    ('Travel', ['qantas', 'virgin australia', 'jetstar', 'air india', 'indigo', 'singapore airlines', 'emirates', 'booking.com', 'airbnb', 'agoda', 'expedia']),
    ('Education', ['university', 'usyd', 'unsw', 'tafe', 'udemy', 'coursera', 'tuition']),
    ('Savings / investment', ['raiz', 'spaceship', 'stake', 'commsec', 'vanguard', 'savings transfer', 'term deposit', 'fixed deposit', ' fd ', 'mutual fund', ' sip ', 'zerodha', 'groww']),
    ('Fees & charges', [' fee', 'charge', 'gst on', 'service tax', 'annual fee', 'overdrawn']),
  ];

  static String categorize(String description, double amount) {
    final d = ' ${description.toLowerCase()} ';
    for (final (cat, words) in _rules) {
      for (final w in words) {
        if (d.contains(w)) {
          // A positive amount matching an expense rule is usually a refund.
          if (amount > 0 && cat != 'Income' && cat != 'Remittance to India') {
            return 'Income';
          }
          return cat;
        }
      }
    }
    return amount > 0 ? 'Income' : 'Other';
  }
}
